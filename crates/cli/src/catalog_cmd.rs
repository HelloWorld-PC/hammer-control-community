use std::path::{Path, PathBuf};

use clap::Subcommand;
use hammer_control_core::{catalog, manifest, Result};

use crate::catalog_report::{self, ReportFormat};

#[derive(Subcommand)]
pub enum CatalogCommand {
    /// Generate an Ed25519 signing key pair
    Keygen {
        /// Directory for catalog.key and catalog.pub
        #[arg(long, default_value = "keys")]
        out: PathBuf,
    },
    /// Compile TOML entries into a JSON manifest, optionally signed
    Build {
        /// Directory with one TOML file per app
        dir: PathBuf,
        /// Output manifest path
        #[arg(long, short)]
        out: PathBuf,
        /// Sign with this private key
        #[arg(long)]
        key: Option<PathBuf>,
        /// Also sign with this ML-DSA-65 private key
        #[arg(long)]
        pq_key: Option<PathBuf>,
    },
    /// Lint TOML entries for catalog hygiene
    Lint {
        /// Directory with one TOML file per app
        dir: PathBuf,
        /// Print JSON
        #[arg(long)]
        json: bool,
    },
    /// Sign an arbitrary release file, such as the update manifest
    SignManifest {
        /// Private key file
        #[arg(long)]
        key: PathBuf,
        /// File to sign
        #[arg(long)]
        file: PathBuf,
        /// Output signature path
        #[arg(long)]
        out: PathBuf,
    },
    /// Verify a signed manifest
    Verify {
        /// Signed manifest JSON
        manifest: PathBuf,
        /// Public key file for an Ed25519-signed manifest
        #[arg(long)]
        key: Option<PathBuf>,
        /// Also verify this ML-DSA-65 public key
        #[arg(long)]
        pq_key: Option<PathBuf>,
    },
    /// Export the current catalog as Markdown or JSON
    Export {
        /// Output format
        #[arg(long, value_enum, default_value = "markdown")]
        format: ReportFormat,
        /// Write to this file instead of stdout
        #[arg(long, short)]
        out: Option<PathBuf>,
    },
    /// Compare two catalogs, or the current catalog with an earlier point in time
    Diff {
        /// Earlier catalog path or URL
        #[arg(long)]
        from: Option<String>,
        /// Newer catalog path or URL; defaults to --catalog or the repo catalog
        #[arg(long)]
        to: Option<String>,
        /// Earlier point in time: date, yesterday, 24h or 7d
        #[arg(long)]
        since: Option<String>,
        /// Output format
        #[arg(long, value_enum, default_value = "markdown")]
        format: ReportFormat,
        /// Write to this file instead of stdout
        #[arg(long, short)]
        out: Option<PathBuf>,
    },
}

pub async fn run(
    command: CatalogCommand,
    catalog: Option<&str>,
    catalog_key: Option<&Path>,
) -> Result<()> {
    match command {
        CatalogCommand::Keygen { out } => keygen(&out),
        CatalogCommand::Build {
            dir,
            out,
            key,
            pq_key,
        } => build(&dir, &out, key.as_deref(), pq_key.as_deref()),
        CatalogCommand::Lint { dir, json } => lint(&dir, json),
        CatalogCommand::SignManifest { key, file, out } => sign_file(&key, &file, &out),
        CatalogCommand::Verify {
            manifest,
            key,
            pq_key,
        } => verify(&manifest, key.as_deref(), pq_key.as_deref()),
        CatalogCommand::Export { format, out } => {
            let source = catalog.unwrap_or("catalog");
            catalog_report::export(source, catalog_key, format, out.as_deref()).await
        }
        CatalogCommand::Diff {
            from,
            to,
            since,
            format,
            out,
        } => {
            let to = to.as_deref().or(catalog).unwrap_or("catalog");
            catalog_report::diff(
                to,
                catalog_key,
                from.as_deref(),
                since.as_deref(),
                format,
                out.as_deref(),
            )
            .await
        }
    }
}

fn sign_file(key: &Path, file: &Path, out: &Path) -> Result<()> {
    let signing = manifest::read_signing_key(key)?;
    let bytes = std::fs::read(file).map_err(|e| format!("{}: {e}", file.display()))?;
    let signature = manifest::sign_bytes(&bytes, &signing);
    std::fs::write(out, format!("{signature}\n")).map_err(|e| format!("{}: {e}", out.display()))?;
    println!("wrote {}", out.display());
    Ok(())
}

fn read_pq_seed(path: &Path) -> Result<Vec<u8>> {
    let text = std::fs::read_to_string(path).map_err(|e| format!("{}: {e}", path.display()))?;
    let seed = hammer_control_core::pq::decode_hex(&text)?;

    if seed.len() != hammer_control_core::pq::SEED_LEN {
        return Err(format!("{}: seed must be 32 bytes", path.display()).into());
    }

    Ok(seed)
}

fn read_pq_public(path: &Path) -> Result<Vec<u8>> {
    let text = std::fs::read_to_string(path).map_err(|e| format!("{}: {e}", path.display()))?;
    let public = hammer_control_core::pq::decode_hex(&text)?;

    if public.len() != hammer_control_core::pq::PUBLIC_KEY_LEN {
        return Err(format!("{}: public key must be 1952 bytes", path.display()).into());
    }

    Ok(public)
}

fn keygen(out: &Path) -> Result<()> {
    let key_path = out.join("catalog.key");
    let pub_path = out.join("catalog.pub");
    if key_path.exists() || pub_path.exists() {
        return Err(format!("refusing to overwrite an existing key in {}", out.display()).into());
    }

    std::fs::create_dir_all(out).map_err(|e| format!("{}: {e}", out.display()))?;
    let (signing, verifying) = manifest::generate_keypair();

    write_private_key(
        &key_path,
        &format!("{}\n", manifest::encode_signing_key(&signing)),
    )?;
    std::fs::write(
        &pub_path,
        format!("{}\n", manifest::encode_verifying_key(&verifying)),
    )
    .map_err(|e| format!("{}: {e}", pub_path.display()))?;

    println!("wrote {}", key_path.display());
    println!("wrote {}", pub_path.display());
    Ok(())
}

fn build(dir: &Path, out: &Path, key: Option<&Path>, pq_key: Option<&Path>) -> Result<()> {
    let apps = catalog::load_dir(dir)?;
    let manifest = manifest::Manifest::from_apps(apps);

    let (json, signed) = match (key, pq_key) {
        (Some(key_path), Some(pq_path)) => {
            let signing = manifest::read_signing_key(key_path)?;
            let pq_seed = read_pq_seed(pq_path)?;
            let generated_at = jiff::Timestamp::now().to_string();
            let signed = manifest::sign_at_dual(&manifest, &signing, &pq_seed, Some(generated_at))?;
            (signed.to_pretty_json()?, true)
        }
        (Some(key_path), None) => {
            let signing = manifest::read_signing_key(key_path)?;
            let generated_at = jiff::Timestamp::now().to_string();
            let signed = manifest::sign_at(&manifest, &signing, Some(generated_at))?;
            (signed.to_pretty_json()?, true)
        }
        (None, Some(pq_path)) => {
            let pq_seed = read_pq_seed(pq_path)?;
            let generated_at = jiff::Timestamp::now().to_string();
            let signed = manifest::sign_pq(&manifest, &pq_seed, Some(generated_at))?;
            (signed.to_pretty_json()?, true)
        }
        (None, None) => (manifest.to_pretty_json()?, false),
    };

    if let Some(parent) = out.parent().filter(|parent| !parent.as_os_str().is_empty()) {
        std::fs::create_dir_all(parent).map_err(|e| format!("{}: {e}", parent.display()))?;
    }
    std::fs::write(out, format!("{json}\n")).map_err(|e| format!("{}: {e}", out.display()))?;
    println!(
        "wrote {} ({} apps, {})",
        out.display(),
        manifest.apps.len(),
        if signed { "signed" } else { "unsigned" }
    );
    if !signed {
        eprintln!("warning: unsigned manifests are for development; release builds refuse them");
    }
    Ok(())
}

#[derive(Debug, PartialEq, Eq, serde::Serialize)]
struct LintIssue {
    level: &'static str,
    app_id: String,
    message: String,
}

fn lint(dir: &Path, json_output: bool) -> Result<()> {
    let apps = catalog::load_dir(dir)?;
    let issues = lint_apps(&apps);
    let errors = issues.iter().filter(|issue| issue.level == "error").count();
    let warnings = issues.len() - errors;

    if json_output {
        println!(
            "{}",
            serde_json::to_string_pretty(&serde_json::json!({
                "apps": apps.len(),
                "errors": errors,
                "warnings": warnings,
                "issues": issues,
            }))?
        );
    } else {
        println!(
            "catalog lint: {} apps, {} warnings, {} errors",
            apps.len(),
            warnings,
            errors
        );

        for issue in &issues {
            println!("  {} {}: {}", issue.level, issue.app_id, issue.message);
        }
    }

    if errors > 0 {
        return Err(format!("{errors} catalog lint error(s)").into());
    }

    Ok(())
}

fn lint_apps(apps: &[catalog::App]) -> Vec<LintIssue> {
    lint_apps_at(apps, jiff::Timestamp::now())
}

fn lint_apps_at(apps: &[catalog::App], now: jiff::Timestamp) -> Vec<LintIssue> {
    let mut issues = Vec::new();

    for app in apps {
        let mut issue = |level: &'static str, message: String| {
            issues.push(LintIssue {
                level,
                app_id: app.id.clone(),
                message,
            });
        };

        let team = app.expected_team_id.trim();

        if app.managed_by.is_none()
            && (team.len() != 10
                || !team
                    .chars()
                    .all(|character| character.is_ascii_alphanumeric()))
        {
            issue(
                "error",
                "expected_team_id must be 10 alphanumeric characters".into(),
            );
        }

        if !app.bundle_id.contains('.') || app.bundle_id.chars().any(char::is_whitespace) {
            issue(
                "error",
                "bundle_id must look like a reverse-DNS name".into(),
            );
        }

        if !app.install_path.starts_with("/Applications/") {
            issue("warning", "install_path is outside /Applications".into());
        }

        if let Some(min_os) = &app.min_os {
            if !valid_min_os(min_os) {
                issue(
                    "error",
                    format!("min_os {min_os:?} must look like 13.0 or 13.0.1"),
                );
            }
        }

        if !app.has_pinned_digest() && app.managed_by.is_none() {
            issue("warning", "no pinned digest for any architecture".into());
        }

        for (field, value) in [
            ("sha256", app.sha256.as_deref()),
            ("sha256_arm64", app.sha256_arm64.as_deref()),
            ("sha256_x86_64", app.sha256_x86_64.as_deref()),
            ("sha256_universal", app.sha256_universal.as_deref()),
        ] {
            if let Some(value) = value {
                if !valid_hash(value) {
                    issue("error", format!("{field} must be 64 hex characters"));
                }
            }
        }

        for (field, value) in [
            ("published_at", app.published_at.as_deref()),
            ("last_verified_at", app.last_verified_at.as_deref()),
            ("eol_date", app.eol_date.as_deref()),
        ] {
            if let Some(value) = value {
                if !valid_date(value) {
                    issue("error", format!("{field} must look like YYYY-MM-DD"));
                }
            }
        }

        match (&app.logo_url, &app.logo_sha256) {
            (None, _) => issue("warning", "logo_url is not set".into()),
            (Some(_), None) => issue("warning", "logo_sha256 is not set".into()),
            _ => {}
        }

        match &app.last_verified_at {
            None => issue("warning", "last_verified_at is not set".into()),
            Some(value) => {
                if let Some(days) = days_since(value, now) {
                    if days > 7 {
                        issue("warning", format!("last verified {days} days ago"));
                    }
                }
            }
        }

        if app
            .blocking_processes
            .iter()
            .any(|process| process.trim().is_empty())
        {
            issue(
                "warning",
                "blocking_processes contains an empty name".into(),
            );
        }

        for (architecture, url) in [
            ("universal", app.download_url.universal.as_deref()),
            ("arm64", app.download_url.arm64.as_deref()),
            ("x86_64", app.download_url.x86_64.as_deref()),
        ] {
            if let Some(url) = url {
                check_url(&mut issue, &format!("download_url.{architecture}"), url);
            }
        }

        if let Some(source) = &app.version_source {
            let url = match source {
                catalog::VersionSource::VendorJson { url, .. }
                | catalog::VersionSource::SparkleFeed { url, .. }
                | catalog::VersionSource::RedirectHeader { url, .. }
                | catalog::VersionSource::FixedUrl { url } => Some(url),
                catalog::VersionSource::FixedVersion { .. } => None,
            };

            if let Some(url) = url {
                check_url(&mut issue, "version_source.url", url);
            }
        }
    }

    issues
}

fn days_since(value: &str, now: jiff::Timestamp) -> Option<i64> {
    let timestamp = format!("{value}T00:00:00Z")
        .parse::<jiff::Timestamp>()
        .ok()?;
    Some((now.as_second() - timestamp.as_second()) / 86_400)
}

fn valid_hash(value: &str) -> bool {
    value.len() == 64 && value.bytes().all(|byte| byte.is_ascii_hexdigit())
}

fn valid_date(value: &str) -> bool {
    if value.len() != 10 || &value[4..5] != "-" || &value[7..8] != "-" {
        return false;
    }
    let parts: Vec<&str> = value.split('-').collect();
    if parts.len() != 3
        || parts
            .iter()
            .any(|part| part.is_empty() || !part.chars().all(|c| c.is_ascii_digit()))
    {
        return false;
    }
    let year = parts[0].parse::<u32>().unwrap_or(0);
    let month = parts[1].parse::<u32>().unwrap_or(0);
    let day = parts[2].parse::<u32>().unwrap_or(0);
    year >= 1970 && (1..=12).contains(&month) && (1..=31).contains(&day)
}

fn check_url(issue: &mut impl FnMut(&'static str, String), field: &str, url: &str) {
    let trimmed = url.trim();

    if trimmed != url || trimmed.chars().any(char::is_whitespace) {
        issue("error", format!("{field} contains whitespace"));
        return;
    }

    if trimmed.starts_with("https://") {
        return;
    }

    if trimmed.starts_with("http://") {
        issue("warning", format!("{field} uses http, not https"));
        return;
    }

    issue("error", format!("{field} must use http or https"));
}

fn valid_min_os(value: &str) -> bool {
    let parts: Vec<&str> = value.split('.').collect();

    (parts.len() == 2 || parts.len() == 3)
        && parts.iter().all(|part| {
            !part.is_empty() && part.chars().all(|character| character.is_ascii_digit())
        })
}

fn verify(path: &Path, key_path: Option<&Path>, pq_key: Option<&Path>) -> Result<()> {
    let signed = manifest::read_signed_manifest(path)?;

    if let Some(key_path) = key_path {
        let key = manifest::read_verifying_key(key_path)?;
        signed.verify(&key)?;
    }

    if let Some(pq_path) = pq_key {
        let public = read_pq_public(pq_path)?;
        signed.verify_pq_any(&[public])?;
    }

    if key_path.is_none() && pq_key.is_none() {
        return Err("pass --key, --pq-key or both".into());
    }
    println!(
        "ok: {} apps, schema version {}",
        signed.manifest.apps.len(),
        signed.manifest.schema_version
    );
    println!("digest: {}", signed.manifest.digest()?);
    println!("short digest: {}", signed.manifest.short_digest()?);
    match &signed.generated_at {
        Some(generated_at) => println!("generated_at: {generated_at}"),
        None => println!("generated_at: not recorded"),
    }
    Ok(())
}

#[cfg(unix)]
fn write_private_key(path: &Path, contents: &str) -> Result<()> {
    use std::io::Write;
    use std::os::unix::fs::OpenOptionsExt;

    let mut file = std::fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(path)
        .map_err(|e| format!("{}: {e}", path.display()))?;
    file.write_all(contents.as_bytes())
        .map_err(|e| format!("{}: {e}", path.display()).into())
}

#[cfg(not(unix))]
fn write_private_key(path: &Path, contents: &str) -> Result<()> {
    use std::io::Write;

    let mut file = std::fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(path)
        .map_err(|e| format!("{}: {e}", path.display()))?;
    file.write_all(contents.as_bytes())
        .map_err(|e| format!("{}: {e}", path.display()).into())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn app(toml: &str) -> catalog::App {
        toml::from_str(toml).expect("valid toml")
    }

    #[test]
    fn a_clean_entry_has_no_issues() {
        let apps = vec![app(r#"
            id = "slack"
            name = "Slack"
            bundle_id = "com.tinyspeck.slackmacgap"
            install_path = "/Applications/Slack.app"
            installer_type = "pkg"
            expected_team_id = "BQR82RBBHL"
            sha256 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
            last_verified_at = "2026-12-13"
            logo_url = "https://example.test/slack.png"
            logo_sha256 = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
            blocking_processes = ["Slack"]
            min_os = "13.0"

            [download_url]
            universal = "https://downloads.example.test/slack.pkg"

            [version_source]
            type = "vendor_json"
            url = "https://downloads.example.test/version.json"
            json_pointer = "/version"
            "#)];

        let now = "2026-12-13T12:00:00Z".parse::<jiff::Timestamp>().unwrap();
        assert!(lint_apps_at(&apps, now).is_empty());
    }

    #[test]
    fn missing_and_stale_verification_stamps_warn() {
        let base = r#"
            id = "slack"
            name = "Slack"
            bundle_id = "com.tinyspeck.slackmacgap"
            install_path = "/Applications/Slack.app"
            installer_type = "pkg"
            expected_team_id = "BQR82RBBHL"
            sha256 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
            last_verified_at = "VALUE"

            [download_url]
            universal = "https://downloads.example.test/slack.pkg"

            [version_source]
            type = "vendor_json"
            url = "https://downloads.example.test/version.json"
            json_pointer = "/version"
            "#;
        let now = "2026-12-13T12:00:00Z".parse::<jiff::Timestamp>().unwrap();

        let missing = app(&base.replace(r#"last_verified_at = "VALUE""#, ""));
        assert!(lint_apps_at(&[missing], now)
            .iter()
            .any(|issue| issue.message.contains("last_verified_at is not set")));

        let stale = app(&base.replace("VALUE", "2026-11-01"));
        assert!(lint_apps_at(&[stale], now)
            .iter()
            .any(|issue| issue.message.contains("last verified")));
    }

    #[test]
    fn invalid_hashes_and_dates_are_errors() {
        let apps = vec![app(r#"
            id = "broken"
            name = "Broken"
            bundle_id = "com.example.broken"
            install_path = "/Applications/Broken.app"
            installer_type = "dmg"
            expected_team_id = "BQR82RBBHL"
            sha256 = "not-a-hash"
            last_verified_at = "13-12-2026"

            [download_url]
            universal = "https://downloads.example.test/broken.dmg"

            [version_source]
            type = "fixed_url"
            url = "https://downloads.example.test/broken-1.2.3.dmg"
            "#)];
        let issues = lint_apps_at(&apps, "2026-12-13T12:00:00Z".parse().unwrap());
        assert!(issues
            .iter()
            .any(|issue| issue.level == "error" && issue.message.contains("sha256")));
        assert!(issues
            .iter()
            .any(|issue| issue.level == "error" && issue.message.contains("last_verified_at")));
    }

    #[test]
    fn logo_metadata_warns_when_missing_or_unpinned() {
        let missing = app(r#"
            id = "missing-logo"
            name = "Missing Logo"
            bundle_id = "com.example.missing-logo"
            install_path = "/Applications/Missing Logo.app"
            installer_type = "dmg"
            expected_team_id = "BQR82RBBHL"
            sha256 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
            last_verified_at = "2026-12-13"

            [download_url]
            universal = "https://downloads.example.test/app.dmg"

            [version_source]
            type = "fixed_url"
            url = "https://downloads.example.test/app-1.2.3.dmg"
            "#);
        let unpinned = app(r#"
            id = "unpinned-logo"
            name = "Unpinned Logo"
            bundle_id = "com.example.unpinned-logo"
            install_path = "/Applications/Unpinned Logo.app"
            installer_type = "dmg"
            expected_team_id = "BQR82RBBHL"
            sha256 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
            last_verified_at = "2026-12-13"
            logo_url = "https://example.test/logo.png"

            [download_url]
            universal = "https://downloads.example.test/app.dmg"

            [version_source]
            type = "fixed_url"
            url = "https://downloads.example.test/app-1.2.3.dmg"
            "#);
        let now = "2026-12-13T12:00:00Z".parse::<jiff::Timestamp>().unwrap();
        assert!(lint_apps_at(&[missing], now)
            .iter()
            .any(|issue| issue.message.contains("logo_url is not set")));
        assert!(lint_apps_at(&[unpinned], now)
            .iter()
            .any(|issue| issue.message.contains("logo_sha256 is not set")));
    }

    #[test]
    fn bad_entries_report_errors_and_warnings() {
        let apps = vec![app(r#"
            id = "broken"
            name = "Broken"
            bundle_id = "broken"
            install_path = "/tmp/Broken.app"
            expected_team_id = "SHORT"
            blocking_processes = [""]

            [download_url]
            universal = "http://downloads.example.test/broken.dmg"

            [version_source]
            type = "fixed_url"
            url = "https://downloads.example.test/broken-1.2.3.dmg"
            "#)];

        let issues = lint_apps(&apps);

        assert!(issues
            .iter()
            .any(|issue| issue.level == "error" && issue.message.contains("expected_team_id")));
        assert!(issues
            .iter()
            .any(|issue| issue.level == "error" && issue.message.contains("bundle_id")));
        assert!(issues
            .iter()
            .any(|issue| issue.level == "warning" && issue.message.contains("install_path")));
        assert!(issues
            .iter()
            .any(|issue| issue.level == "warning" && issue.message.contains("http")));
        assert!(issues
            .iter()
            .any(|issue| issue.level == "warning" && issue.message.contains("pinned digest")));
        assert!(issues
            .iter()
            .any(|issue| issue.level == "warning" && issue.message.contains("blocking_processes")));
    }

    #[test]
    fn min_os_validation() {
        assert!(valid_min_os("13.0"));
        assert!(valid_min_os("13.0.1"));
        assert!(!valid_min_os("13"));
        assert!(!valid_min_os("13."));
        assert!(!valid_min_os("13.0 beta"));
    }
}
