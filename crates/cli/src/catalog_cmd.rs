use std::path::{Path, PathBuf};

use clap::Subcommand;
use hammer_control_core::{catalog, manifest, Result};

use crate::catalog_report::{self, ReportFormat};

#[derive(Subcommand)]
pub enum CatalogCommand {
    /// Compile TOML entries into a JSON manifest, optionally signed
    Build {
        /// Directory with one TOML file per app
        dir: PathBuf,
        /// Output manifest path
        #[arg(long, short)]
        out: PathBuf,
        /// Sign with this ML-DSA-65 private key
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
    /// Verify a signed manifest
    Verify {
        /// Signed manifest JSON
        manifest: PathBuf,
        /// Verify this ML-DSA-65 public key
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
        CatalogCommand::Build { dir, out, pq_key } => build(&dir, &out, pq_key.as_deref()),
        CatalogCommand::Lint { dir, json } => lint(&dir, json),
        CatalogCommand::Verify { manifest, pq_key } => verify(&manifest, pq_key.as_deref()),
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

fn build(dir: &Path, out: &Path, pq_key: Option<&Path>) -> Result<()> {
    let apps = catalog::load_dir(dir)?;
    let manifest = manifest::Manifest::from_apps(apps);

    let (json, signed) = match pq_key {
        Some(pq_path) => {
            let pq_seed = read_pq_seed(pq_path)?;
            let generated_at = jiff::Timestamp::now().to_string();
            let signed = manifest::sign_pq(&manifest, &pq_seed, Some(generated_at))?;
            (signed.to_pretty_json()?, true)
        }
        None => (manifest.to_pretty_json()?, false),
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

        if app.bundle_id.trim().is_empty() || app.bundle_id.chars().any(char::is_whitespace) {
            issue(
                "error",
                "bundle_id must match the app's CFBundleIdentifier".into(),
            );
        }

        let standard_install_path = app.install_path.starts_with("/Applications/")
            || app.install_path.starts_with("/Library/")
            || app.install_path.starts_with("/usr/")
            || app.install_path.starts_with("/opt/");
        if !standard_install_path {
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
                | catalog::VersionSource::Regex { url, .. }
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

fn verify(path: &Path, pq_key: Option<&Path>) -> Result<()> {
    let signed = manifest::read_signed_manifest(path)?;

    let pq_path = pq_key.ok_or("pass --pq-key")?;
    let public = read_pq_public(pq_path)?;
    signed.verify_pq_any(&[public])?;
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
            bundle_id = "broken app"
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
    fn cli_and_system_install_paths_do_not_warn() {
        let base = r#"
            id = "op"
            name = "1Password CLI"
            bundle_id = "com.1password.op"
            install_path = "PATH"
            installer_type = "pkg"
            expected_team_id = "2BUA8C4S2C"
            sha256 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
            last_verified_at = "2026-12-13"
            installed_version_key = "command"
            version_command = ["/usr/local/bin/op", "-v"]

            [download_url]
            universal = "https://downloads.example.test/op.pkg"

            [version_source]
            type = "fixed_url"
            url = "https://downloads.example.test/op-2.44.0.pkg"
            "#;
        let now = "2026-12-13T12:00:00Z".parse::<jiff::Timestamp>().unwrap();
        for path in [
            "/usr/local/bin/op",
            "/Library/Java/JavaVirtualMachines/temurin-21.jdk",
            "/opt/osquery/lib/osquery.app",
        ] {
            let entry = app(&base.replace("PATH", path));
            assert!(
                !lint_apps_at(&[entry], now)
                    .iter()
                    .any(|issue| issue.message.contains("install_path")),
                "{path} should be accepted"
            );
        }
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
