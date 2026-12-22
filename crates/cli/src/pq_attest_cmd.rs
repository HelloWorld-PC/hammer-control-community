//! `pq-attest`: build and upload a signed pq-doctor readiness attestation.
//!
//! The first run creates the Ed25519 and ML-DSA-65 signing keys in the user's
//! state directory with mode 0600. Later runs reuse them so the operator
//! fingerprint stays stable across attestations.

use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::process::Command;

use hammer_control_core::Result;

use crate::profile::Profile;

pub struct Options {
    pub valid_days: u16,
    pub nonce: Option<String>,
    pub asset: Option<String>,
    pub supplier: Option<String>,
    pub owner: Option<String>,
    pub environment: Option<String>,
    pub targets: Vec<String>,
    pub output: Option<PathBuf>,
}

pub fn run(options: Options, dry_run: bool) -> Result<()> {
    let state_path = hammer_control_macos::state_path()?;
    let support_dir = state_path
        .parent()
        .ok_or("cannot find the Hammer Control state directory")?
        .to_path_buf();
    let output = options
        .output
        .clone()
        .unwrap_or_else(|| support_dir.join("pq-attestation.zip"));

    let profile = Profile::load()?;
    let target = crate::report_cmd::resolve_target(
        profile.control_plane_url.clone(),
        profile.ingest_token.clone(),
        std::env::var("HAMMER_URL").ok(),
        std::env::var("HAMMER_INGEST_TOKEN").ok(),
    )?
    .or_else(crate::report_cmd::enrollment_target);
    let target = target
        .map(|(base, token)| crate::report_cmd::normalize_base(base).map(|base| (base, token)))
        .transpose()?;

    let pq_doctor = crate::pq_report_cmd::find_pq_doctor()?;

    if dry_run {
        let (ed_key, pq_key) = key_paths(&support_dir);
        println!(
            "would run {} attest {} --sign-key {} --sign-pq-key {} -o {} --valid-days {}",
            pq_doctor.display(),
            support_dir.display(),
            ed_key.display(),
            pq_key.display(),
            output.display(),
            options.valid_days
        );
        if let Some((base, _)) = &target {
            println!("would push the attestation to {base}/v1/attestations");
        }
        return Ok(());
    }

    ensure_support_dir(&support_dir)?;
    let (ed_key, pq_key) = ensure_key_pair(&support_dir)?;
    let source_dir = support_dir.join("pq-attestation-source");
    std::fs::create_dir_all(&source_dir)
        .map_err(|error| format!("creating {}: {error}", source_dir.display()))?;

    let mut command = Command::new(&pq_doctor);
    command
        .arg("attest")
        .arg(&source_dir)
        .arg("--sign-key")
        .arg(&ed_key)
        .arg("--sign-pq-key")
        .arg(&pq_key)
        .arg("-o")
        .arg(&output)
        .arg("--valid-days")
        .arg(options.valid_days.to_string());

    if let Some(nonce) = options
        .nonce
        .as_deref()
        .filter(|value| !value.trim().is_empty())
    {
        command.arg("--nonce").arg(nonce.trim());
    }
    if let Some(asset) = options
        .asset
        .as_deref()
        .filter(|value| !value.trim().is_empty())
    {
        command.arg("--asset").arg(asset.trim());
    }
    if let Some(supplier) = options
        .supplier
        .as_deref()
        .filter(|value| !value.trim().is_empty())
    {
        command.arg("--supplier").arg(supplier.trim());
    }
    if let Some(owner) = options
        .owner
        .as_deref()
        .filter(|value| !value.trim().is_empty())
    {
        command.arg("--owner").arg(owner.trim());
    }
    if let Some(environment) = options
        .environment
        .as_deref()
        .filter(|value| !value.trim().is_empty())
    {
        command.arg("--environment").arg(environment.trim());
    }
    for target in &options.targets {
        if !target.trim().is_empty() {
            command.arg("--target").arg(target.trim());
        }
    }

    let status = command
        .status()
        .map_err(|error| format!("running {} attest: {error}", pq_doctor.display()))?;

    if !status.success() {
        return Err(format!("pq-doctor attest exited with {status}").into());
    }

    let Some((base, token)) = target else {
        println!("saved local pq-doctor attestation to {}", output.display());
        return Ok(());
    };

    let endpoint = format!("{base}/v1/attestations");
    let push = Command::new(&pq_doctor)
        .arg("push-attestation")
        .arg(&endpoint)
        .arg("--file")
        .arg(&output)
        .env("PQ_DOCTOR_TOKEN", token.trim())
        .status()
        .map_err(|error| format!("running {} push-attestation: {error}", pq_doctor.display()))?;

    if !push.success() {
        return Err(format!("pq-doctor push-attestation exited with {push}").into());
    }

    println!(
        "uploaded pq-doctor attestation {} to {endpoint}",
        output.display()
    );

    Ok(())
}

fn key_paths(support_dir: &Path) -> (PathBuf, PathBuf) {
    (
        support_dir.join("pq-attestation-ed25519.der"),
        support_dir.join("pq-attestation-mldsa65.der"),
    )
}

fn ensure_support_dir(support_dir: &Path) -> Result<()> {
    std::fs::create_dir_all(support_dir)
        .map_err(|error| format!("creating {}: {error}", support_dir.display()))?;
    std::fs::set_permissions(support_dir, std::fs::Permissions::from_mode(0o700))
        .map_err(|error| format!("securing {}: {error}", support_dir.display()))?;
    Ok(())
}

fn ensure_key_pair(support_dir: &Path) -> Result<(PathBuf, PathBuf)> {
    let (ed_key, pq_key) = key_paths(support_dir);

    match (ed_key.exists(), pq_key.exists()) {
        (true, true) => Ok((ed_key, pq_key)),
        (false, false) => {
            let (ed_der, pq_der) = hammer_control_core::pq::generate_attestation_keys()?;
            write_private(&ed_key, &ed_der)?;
            write_private(&pq_key, &pq_der)?;
            println!("generated pq-doctor attestation keys in {}", support_dir.display());
            Ok((ed_key, pq_key))
        }
        _ => Err(
            "only one pq-doctor attestation key exists in the Hammer Control state directory; restore the pair or remove both to generate new keys"
                .into(),
        ),
    }
}

fn write_private(path: &Path, bytes: &[u8]) -> Result<()> {
    std::fs::write(path, bytes).map_err(|error| format!("writing {}: {error}", path.display()))?;
    std::fs::set_permissions(path, std::fs::Permissions::from_mode(0o600))
        .map_err(|error| format!("securing {}: {error}", path.display()))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn key_paths_live_in_the_state_directory() {
        let (ed, pq) = key_paths(Path::new("/tmp/hammer-control-test"));

        assert_eq!(
            ed,
            PathBuf::from("/tmp/hammer-control-test/pq-attestation-ed25519.der")
        );
        assert_eq!(
            pq,
            PathBuf::from("/tmp/hammer-control-test/pq-attestation-mldsa65.der")
        );
    }

    #[test]
    fn key_pair_is_generated_once_with_private_permissions() {
        let directory =
            std::env::temp_dir().join(format!("hammer-control-attest-keys-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&directory);
        ensure_support_dir(&directory).unwrap();

        let (ed, pq) = ensure_key_pair(&directory).unwrap();
        let first_ed = std::fs::read(&ed).unwrap();
        let first_pq = std::fs::read(&pq).unwrap();
        assert!(!first_ed.is_empty());
        assert!(!first_pq.is_empty());
        assert_eq!(
            std::fs::metadata(&ed).unwrap().permissions().mode() & 0o777,
            0o600
        );
        assert_eq!(
            std::fs::metadata(&pq).unwrap().permissions().mode() & 0o777,
            0o600
        );

        let (again_ed, again_pq) = ensure_key_pair(&directory).unwrap();
        assert_eq!(again_ed, ed);
        assert_eq!(again_pq, pq);
        assert_eq!(std::fs::read(&again_ed).unwrap(), first_ed);

        let _ = std::fs::remove_file(&pq);
        assert!(ensure_key_pair(&directory).is_err());

        let _ = std::fs::remove_dir_all(&directory);
    }
}
