//! Helper socket server: peer auth, staged copy, root install.

use std::io::Write;
use std::os::unix::fs::MetadataExt;
use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};
use std::os::unix::io::AsRawFd;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use hammer_control_core::{
    manifest, InstalledVersionKey, InstallerType, Manifest, Result, SignedManifest,
};
use hammer_control_macos::{install_root, InstallOutcome, InstallSpec};
use hammer_control_protocol::helper::{InstallRequest, InstallResponse};
use tokio::io::{AsyncBufReadExt, AsyncReadExt, AsyncWriteExt, BufReader};
use tokio::net::{UnixListener, UnixStream};
use tokio::sync::Semaphore;
use tokio::time::timeout;

use crate::peer;

const DEFAULT_SOCKET: &str = "/var/run/hammer-control/helper.sock";
const DEFAULT_STAGING: &str = "/var/run/hammer-control/staging";
const DEFAULT_LOG: &str = "/var/log/hammer-control-helper.log";
const MAX_REQUEST: u64 = 2 * 1024 * 1024;
const READ_TIMEOUT: Duration = Duration::from_secs(5);

pub async fn run() -> Result<()> {
    if unsafe { libc::geteuid() } != 0 {
        return Err("hammer-control-helper must run as root".into());
    }
    if cfg!(not(debug_assertions)) && peer::ENGINE_TEAM_ID.is_none() {
        return Err("release helper built without HAMMER_CONTROL_TEAM_ID".into());
    }

    let socket = socket_path();
    let staging = staging_dir();
    if let Some(parent) = socket.parent() {
        std::fs::create_dir_all(parent).map_err(|e| format!("{}: {e}", parent.display()))?;
        let meta =
            std::fs::symlink_metadata(parent).map_err(|e| format!("{}: {e}", parent.display()))?;
        if !meta.is_dir() || meta.uid() != 0 {
            return Err(format!(
                "{} must be a root-owned directory, not a symlink",
                parent.display()
            )
            .into());
        }
        set_mode(parent, 0o755)?;
    }
    std::fs::create_dir_all(&staging).map_err(|e| format!("{}: {e}", staging.display()))?;
    set_mode(&staging, 0o700)?;
    let cache = staging.join("cache");
    std::fs::create_dir_all(&cache).map_err(|e| format!("{}: {e}", cache.display()))?;
    set_mode(&cache, 0o700)?;

    let _ = std::fs::remove_file(&socket);
    let listener = UnixListener::bind(&socket).map_err(|e| format!("{}: {e}", socket.display()))?;
    set_mode(&socket, 0o666)?;
    log(&format!("listening on {}", socket.display()));

    // Bound the number of concurrent unauthenticated connections. Each one
    // spawns a root codesign check, so an unbounded accept loop is a local DoS.
    let limiter = Arc::new(Semaphore::new(16));

    loop {
        let permit = limiter
            .clone()
            .acquire_owned()
            .await
            .map_err(|e| format!("connection limiter: {e}"))?;
        let (stream, _) = listener
            .accept()
            .await
            .map_err(|e| format!("accept: {e}"))?;
        let staging = staging.clone();
        let cache = cache.clone();

        tokio::spawn(async move {
            let _permit = permit;
            if let Err(error) = handle_connection(stream, &staging, &cache).await {
                log(&format!("request rejected: {error}"));
            }
        });
    }
}

async fn handle_connection(stream: UnixStream, staging: &Path, cache: &Path) -> Result<()> {
    let fd = stream.as_raw_fd();
    let peer = peer::verify_peer(fd)?;

    let (read_half, mut write_half) = stream.into_split();
    let mut reader = BufReader::new(read_half.take(MAX_REQUEST));
    let mut line = String::new();
    match timeout(READ_TIMEOUT, reader.read_line(&mut line)).await {
        Ok(Ok(_)) => {}
        Ok(Err(error)) => return Err(format!("request read: {error}").into()),
        Err(_) => return Err("request read timed out".into()),
    }
    if line.trim().is_empty() {
        return Err("empty request".into());
    }
    if line.len() as u64 >= MAX_REQUEST {
        return Err("request too large".into());
    }

    let request: InstallRequest = serde_json::from_str(&line)?;
    request.validate()?;

    // Re-check after reading, so an exec between accept and request is caught.
    peer::verify_peer(fd)?;

    log(&format!(
        "request={} app={} uid={} pid={}",
        request.request_id, request.app_id, peer.uid, peer.pid
    ));

    let response = match process_request(&request, staging, cache) {
        Ok((message, installed_path)) => {
            InstallResponse::success(&request.request_id, message, installed_path)
        }
        Err(error) => InstallResponse::failure(&request.request_id, error.to_string()),
    };

    let mut bytes = serde_json::to_vec(&response)?;
    bytes.push(b'\n');
    write_half
        .write_all(&bytes)
        .await
        .map_err(|e| format!("response write: {e}"))?;
    write_half
        .flush()
        .await
        .map_err(|e| format!("response flush: {e}"))?;
    log(&format!(
        "request={} ok={} message={}",
        response.request_id, response.ok, response.message
    ));
    Ok(())
}

fn install_spec(request: &InstallRequest, pq_keys: &[Vec<u8>]) -> Result<InstallSpec> {
    // The request is not the trust anchor. Verify the signed catalog and take
    // the install spec from the catalog entry, not from the caller.
    let manifest = Manifest::from_hex(&request.catalog_manifest_hex)?;
    let signed = SignedManifest {
        manifest,
        signature: None,
        generated_at: None,
        ml_dsa_65: Some(request.catalog_ml_dsa_65.clone()),
    };

    signed.verify_pq_any(pq_keys)?;

    let entry = signed
        .manifest
        .apps
        .iter()
        .find(|app| app.id == request.app_id)
        .ok_or_else(|| format!("app {:?} is not in the signed catalog", request.app_id))?;

    if entry.bundle_id != request.bundle_id
        || entry.install_path != request.install_path
        || entry.expected_team_id != request.expected_team_id
        || entry.installer_type.as_str() != request.installer_type
        || entry.installed_version_key.as_str() != request.installed_version_key
        || entry.name != request.app_name
    {
        return Err("the request does not match the signed catalog entry".into());
    }

    let installed_version_key = InstalledVersionKey::parse(entry.installed_version_key.as_str())
        .ok_or_else(|| {
            format!(
                "unsupported installed_version_key {:?}",
                entry.installed_version_key.as_str()
            )
        })?;

    Ok(InstallSpec {
        app_id: entry.id.clone(),
        app_name: entry.name.clone(),
        bundle_id: entry.bundle_id.clone(),
        install_path: entry.install_path.clone(),
        expected_team_id: entry.expected_team_id.clone(),
        installer_type: entry.installer_type,
        installed_version_key,
    })
}

fn process_request(
    request: &InstallRequest,
    staging: &Path,
    cache: &Path,
) -> Result<(String, Option<String>)> {
    // The managed profile is root-owned, so its ML-DSA key is trusted for the
    // per-environment catalog exactly like the embedded release key.
    let mut pq_keys = manifest::embedded_pq_public_keys()?;

    for key in manifest::managed_pq_public_keys()? {
        if !pq_keys.iter().any(|existing| existing == &key) {
            pq_keys.push(key);
        }
    }

    if pq_keys.is_empty() {
        return Err("the helper was built without a catalog public key".into());
    }

    let spec = install_spec(request, &pq_keys)?;
    spec.validate()?;

    let request_dir = staging.join(&request.request_id);
    let _ = std::fs::remove_dir_all(&request_dir);
    std::fs::create_dir_all(&request_dir).map_err(|e| format!("{}: {e}", request_dir.display()))?;
    set_mode(&request_dir, 0o700)?;
    let staged = request_dir.join(staged_name(spec.installer_type));

    let result = (|| -> Result<(String, Option<String>)> {
        copy_nofollow(Path::new(&request.artifact_path), &staged)?;
        match install_root(&spec, &staged, cache)? {
            InstallOutcome::Installed { path, version } => {
                let message = match version {
                    Some(version) => format!(
                        "installed {} {} at {}",
                        spec.app_name,
                        version,
                        path.display()
                    ),
                    None => format!("installed {} at {}", spec.app_name, path.display()),
                };
                Ok((message, Some(path.display().to_string())))
            }
            InstallOutcome::RequiresHelper { reason } => Err(reason.into()),
        }
    })();

    let _ = std::fs::remove_dir_all(&request_dir);
    result
}

fn staged_name(installer_type: InstallerType) -> &'static str {
    match installer_type {
        InstallerType::Pkg => "artifact.pkg",
        InstallerType::Dmg | InstallerType::PkgInDmg => "artifact.dmg",
        InstallerType::Zip => "artifact.zip",
        InstallerType::TarGz => "artifact.tar.gz",
        InstallerType::PkgInZip => "artifact.zip",
        InstallerType::Tar => "artifact.tar",
        InstallerType::AppInDmgInZip | InstallerType::PkgInDmgInZip => "artifact.zip",
    }
}

fn copy_nofollow(source: &Path, dest: &Path) -> Result<()> {
    let mut source_file = std::fs::OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_NOFOLLOW)
        .open(source)
        .map_err(|e| format!("{}: {e}", source.display()))?;
    if !source_file
        .metadata()
        .map_err(|e| format!("{}: {e}", source.display()))?
        .file_type()
        .is_file()
    {
        return Err(format!("{}: artifact is not a regular file", source.display()).into());
    }

    let mut dest_file = std::fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(dest)
        .map_err(|e| format!("{}: {e}", dest.display()))?;
    std::io::copy(&mut source_file, &mut dest_file)
        .map_err(|e| format!("{}: {e}", dest.display()))?;
    dest_file
        .sync_all()
        .map_err(|e| format!("{}: {e}", dest.display()))?;
    Ok(())
}

fn set_mode(path: &Path, mode: u32) -> Result<()> {
    let mut permissions = std::fs::metadata(path)
        .map_err(|e| format!("{}: {e}", path.display()))?
        .permissions();
    permissions.set_mode(mode);
    std::fs::set_permissions(path, permissions)
        .map_err(|e| format!("{}: {e}", path.display()).into())
}

fn socket_path() -> PathBuf {
    std::env::var_os("HAMMER_CONTROL_HELPER_SOCKET")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from(DEFAULT_SOCKET))
}

fn staging_dir() -> PathBuf {
    std::env::var_os("HAMMER_CONTROL_HELPER_STAGING")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from(DEFAULT_STAGING))
}

fn log_path() -> PathBuf {
    std::env::var_os("HAMMER_CONTROL_HELPER_LOG")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from(DEFAULT_LOG))
}

fn log(message: &str) {
    let stamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs();
    let line = format!("{stamp} {message}\n");
    eprint!("{line}");
    let path = log_path();
    if let Some(parent) = path.parent() {
        let _ = std::fs::create_dir_all(parent);
    }
    if let Ok(mut file) = std::fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(&path)
    {
        let _ = file.write_all(line.as_bytes());
    }
}

#[cfg(test)]
mod tests {
    use std::fs;
    use std::os::unix::fs::symlink;

    use super::*;

    fn temp_dir(name: &str) -> PathBuf {
        let stamp = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        std::env::temp_dir().join(format!(
            "hammer-control-helper-{name}-{}-{stamp}",
            std::process::id()
        ))
    }

    #[test]
    fn copies_a_regular_file() {
        let root = temp_dir("copy");
        fs::create_dir_all(&root).unwrap();
        let source = root.join("source");
        let dest = root.join("dest");
        fs::write(&source, b"artifact").unwrap();

        copy_nofollow(&source, &dest).unwrap();
        assert_eq!(fs::read(&dest).unwrap(), b"artifact");

        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn refuses_a_symlink() {
        let root = temp_dir("symlink");
        fs::create_dir_all(&root).unwrap();
        let source = root.join("source");
        let link = root.join("link");
        let dest = root.join("dest");
        fs::write(&source, b"artifact").unwrap();
        symlink(&source, &link).unwrap();

        assert!(copy_nofollow(&link, &dest).is_err());
        assert!(!dest.exists());

        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn install_spec_comes_from_the_signed_catalog() {
        use hammer_control_core::manifest::sign_pq;

        let app = hammer_control_core::App {
            id: "slack".into(),
            name: "Slack".into(),
            bundle_id: "com.tinyspeck.slackmacgap".into(),
            install_path: "/Applications/Slack.app".into(),
            installer_type: InstallerType::Pkg,
            expected_team_id: "BQR82RBBHL".into(),
            download_url: hammer_control_core::DownloadUrls {
                universal: Some("https://example.com/Slack-1.2.3.pkg".into()),
                ..Default::default()
            },
            version_source: Some(hammer_control_core::VersionSource::FixedUrl {
                url: "https://example.com/Slack-1.2.3.pkg".into(),
            }),
            ..Default::default()
        };
        let manifest = Manifest::from_apps(vec![app.clone()]);
        let (seed, public) = hammer_control_core::pq::generate_keypair();
        let signed = sign_pq(&manifest, &seed, None).unwrap();

        let request = InstallRequest {
            request_id: "42-1".into(),
            app_id: app.id.clone(),
            app_name: app.name.clone(),
            bundle_id: app.bundle_id.clone(),
            install_path: app.install_path.clone(),
            installer_type: app.installer_type.as_str().into(),
            installed_version_key: app.installed_version_key.as_str().into(),
            expected_team_id: app.expected_team_id.clone(),
            artifact_path: "/Users/me/Library/Caches/hammer-control/slack.pkg".into(),
            catalog_manifest_hex: manifest.to_hex().unwrap(),
            catalog_ml_dsa_65: signed.ml_dsa_65.clone().unwrap(),
        };

        let spec = install_spec(&request, std::slice::from_ref(&public)).unwrap();
        assert_eq!(spec.app_id, "slack");
        assert_eq!(spec.install_path, "/Applications/Slack.app");

        // A different path in the request cannot change the signed entry.
        let mut tampered = request.clone();
        tampered.install_path = "/usr/local/Slack.app".into();
        assert!(install_spec(&tampered, std::slice::from_ref(&public)).is_err());

        // A bad signature is rejected before any comparison.
        let mut unsigned = request;
        unsigned.catalog_ml_dsa_65 = "00".repeat(3309);
        assert!(install_spec(&unsigned, std::slice::from_ref(&public)).is_err());
    }

    #[test]
    fn staging_name_preserves_the_installer_extension() {
        assert_eq!(staged_name(InstallerType::Pkg), "artifact.pkg");
        assert_eq!(staged_name(InstallerType::Dmg), "artifact.dmg");
        assert_eq!(staged_name(InstallerType::PkgInDmg), "artifact.dmg");
        assert_eq!(staged_name(InstallerType::Zip), "artifact.zip");
        assert_eq!(staged_name(InstallerType::TarGz), "artifact.tar.gz");
        assert_eq!(staged_name(InstallerType::PkgInZip), "artifact.zip");
        assert_eq!(staged_name(InstallerType::Tar), "artifact.tar");
        assert_eq!(staged_name(InstallerType::AppInDmgInZip), "artifact.zip");
        assert_eq!(staged_name(InstallerType::PkgInDmgInZip), "artifact.zip");
    }
}
