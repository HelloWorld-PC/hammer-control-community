//! `pq-report`: push a pq-doctor post-quantum report to the control plane.
//!
//! Hammer Control owns the hourly schedule. pq-doctor is the scanner, so this
//! command only resolves the enrolled control plane and token, then runs its
//! native push endpoint. A missing pq-doctor is reported and the schedule
//! retries on the next interval.

use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};

use hammer_control_core::{clock, Result, State};

use crate::profile::Profile;

pub fn run(dry_run: bool, force: bool) -> Result<()> {
    let profile = Profile::load()?;
    let state_path = hammer_control_macos::state_path()?;
    let mut state = State::load(&state_path)?;
    let now = clock::now().timestamp().as_second();

    if !force && !pq_report_is_due(state.last_pq_report, state.pq_report_interval_minutes, now) {
        println!("pq report is not due yet");
        return Ok(());
    }
    let target = crate::report_cmd::resolve_target(
        profile.control_plane_url.clone(),
        profile.ingest_token.clone(),
        std::env::var("HAMMER_URL").ok(),
        std::env::var("HAMMER_INGEST_TOKEN").ok(),
    )?
    .or_else(crate::report_cmd::enrollment_target);

    let pq_doctor = find_pq_doctor()?;
    let local_report = local_report_path()?;
    let target = target
        .map(|(base, token)| crate::report_cmd::normalize_base(base).map(|base| (base, token)))
        .transpose()?;

    if dry_run {
        println!(
            "would run {} scan --json -o {}",
            pq_doctor.display(),
            local_report.display()
        );
        if let Some((base, _)) = &target {
            println!("would push the report to {base}/v1/reports");
        }
        return Ok(());
    }

    let scan = std::process::Command::new(&pq_doctor)
        .arg("scan")
        .arg("--json")
        .arg("-o")
        .arg(&local_report)
        .status()
        .map_err(|error| format!("running {} scan: {error}", pq_doctor.display()))?;

    if !scan.success() {
        return Err(format!("pq-doctor scan exited with {scan}").into());
    }

    enrich_report(&local_report)?;

    let Some((base, token)) = target else {
        println!("saved local pq-doctor report to {}", local_report.display());
        return Ok(());
    };

    let endpoint = format!("{base}/v1/reports");
    let push = std::process::Command::new(&pq_doctor)
        .arg("push")
        .arg(&endpoint)
        .arg("--file")
        .arg(&local_report)
        .env("PQ_DOCTOR_TOKEN", token)
        .status()
        .map_err(|error| format!("running {} push: {error}", pq_doctor.display()))?;

    if !push.success() {
        return Err(format!("pq-doctor push exited with {push}").into());
    }

    state.last_pq_report = Some(now);
    state.save(&state_path)?;

    println!("pushed {} to {endpoint}", local_report.display());

    Ok(())
}

/// Whether the configured PQ report interval has elapsed.
///
/// A missing last report or interval means the agent should report, so a fresh
/// install checks in immediately. The default is one hour.
fn pq_report_is_due(last: Option<i64>, interval_minutes: Option<u32>, now: i64) -> bool {
    let Some(last) = last else {
        return true;
    };

    let interval = i64::from(interval_minutes.unwrap_or(60).clamp(5, 1440)) * 60;

    now >= last + interval
}

/// pq-doctor reports its own hash as `machine_id` and does not include the
/// hardware serial. Add the agent identity so the control plane merges the PQ
/// report into the same asset as the patch report instead of creating a
/// duplicate.
fn enrich_report(path: &Path) -> Result<()> {
    let identity = hammer_control_macos::machine_identity()?;
    let bytes =
        std::fs::read(path).map_err(|error| format!("reading {}: {error}", path.display()))?;
    let mut report: serde_json::Value = serde_json::from_slice(&bytes)
        .map_err(|error| format!("parsing {}: {error}", path.display()))?;

    apply_identity(&mut report, &identity)?;

    let bytes = serde_json::to_vec_pretty(&report)?;
    std::fs::write(path, bytes).map_err(|error| format!("writing {}: {error}", path.display()))?;

    Ok(())
}

fn apply_identity(
    report: &mut serde_json::Value,
    identity: &hammer_control_core::AssetIdentity,
) -> Result<()> {
    let Some(object) = report.as_object_mut() else {
        return Err("the pq-doctor report is not a JSON object".into());
    };

    object.insert("machine_id".into(), serde_json::json!(identity.machine_id));
    object.insert("hostname".into(), serde_json::json!(identity.hostname));
    object.insert("os".into(), serde_json::json!(identity.os));

    if let Some(serial) = &identity.serial {
        object.insert("serial".into(), serde_json::json!(serial));
    }

    if let Some(model) = &identity.model {
        object.insert("model".into(), serde_json::json!(model));
    }

    Ok(())
}

fn local_report_path() -> Result<PathBuf> {
    let state = hammer_control_macos::state_path()?;
    let directory = state
        .parent()
        .map(Path::to_path_buf)
        .ok_or("cannot find the Hammer Control state directory")?;

    std::fs::create_dir_all(&directory)
        .map_err(|error| format!("creating {}: {error}", directory.display()))?;

    Ok(directory.join("pq-report.json"))
}

/// Prefer the explicit override, the binary bundled with this edition, then
/// Homebrew and the scheduler's PATH.
pub(crate) fn find_pq_doctor() -> Result<PathBuf> {
    if let Some(path) = std::env::var_os("HAMMER_PQ_DOCTOR") {
        let path = PathBuf::from(path);
        if is_executable(&path) {
            return Ok(path);
        }

        return Err(format!("HAMMER_PQ_DOCTOR is not executable: {}", path.display()).into());
    }

    for path in bundled_candidates() {
        if is_executable(&path) {
            return Ok(path);
        }
    }

    for candidate in [
        "/opt/homebrew/bin/pq-doctor",
        "/usr/local/bin/pq-doctor",
        "/opt/local/bin/pq-doctor",
    ] {
        let path = PathBuf::from(candidate);
        if is_executable(&path) {
            return Ok(path);
        }
    }

    if let Some(paths) = std::env::var_os("PATH") {
        for directory in std::env::split_paths(&paths) {
            let path = directory.join("pq-doctor");
            if is_executable(&path) {
                return Ok(path);
            }
        }
    }

    Err(
        "pq-doctor is not installed; reinstall Hammer Control or install it with brew install pq-doctor"
            .into(),
    )
}

fn bundled_candidates() -> Vec<PathBuf> {
    let mut candidates = Vec::new();

    if let Ok(exe) = std::env::current_exe() {
        if let Some(directory) = exe.parent() {
            candidates.push(directory.join("pq-doctor"));
        }
    }

    let edition = hammer_control_core::edition::edition();
    candidates.push(PathBuf::from(format!(
        "/usr/local/libexec/hammer-control-{edition}/pq-doctor"
    )));

    candidates
}

fn is_executable(path: &Path) -> bool {
    path.metadata()
        .map(|metadata| metadata.is_file() && metadata.permissions().mode() & 0o111 != 0)
        .unwrap_or(false)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::fs::PermissionsExt;

    #[test]
    fn adds_the_agent_identity_to_a_pq_report() {
        let identity = hammer_control_core::AssetIdentity {
            machine_id: "sha256:agent".into(),
            hostname: "warship".into(),
            os: "macOS 27.2.1".into(),
            serial: Some("H52DT2XGHL".into()),
            model: Some("MacBook Pro".into()),
            model_detail: Some("14-inch, 2021".into()),
            model_identifier: Some("MacBookPro18,3".into()),
            chip: Some("Apple M1 Pro".into()),
            memory: Some("16 GB".into()),
            startup_disk: Some("Macintosh HD".into()),
            posture: None,
            health: None,
        };
        let mut report = serde_json::json!({
            "tool": "pq-doctor",
            "machine_id": "dda8260b",
            "hostname": "warship",
        });

        apply_identity(&mut report, &identity).unwrap();

        assert_eq!(report["machine_id"], "sha256:agent");
        assert_eq!(report["serial"], "H52DT2XGHL");
        assert_eq!(report["model"], "MacBook Pro");
        assert_eq!(report["os"], "macOS 27.2.1");
    }

    #[test]
    fn includes_the_edition_bundled_pq_doctor_path() {
        let candidates = bundled_candidates();
        let edition = hammer_control_core::edition::edition();
        let expected = PathBuf::from(format!(
            "/usr/local/libexec/hammer-control-{edition}/pq-doctor"
        ));

        assert!(candidates.contains(&expected));
    }

    #[test]
    fn detects_an_executable_file() {
        let directory = std::env::temp_dir().join(format!("pq-doctor-test-{}", std::process::id()));
        std::fs::create_dir_all(&directory).unwrap();
        let binary = directory.join("pq-doctor");
        std::fs::write(&binary, b"#!/bin/sh\n").unwrap();
        std::fs::set_permissions(&binary, std::fs::Permissions::from_mode(0o755)).unwrap();

        assert!(is_executable(&binary));

        std::fs::set_permissions(&binary, std::fs::Permissions::from_mode(0o644)).unwrap();
        assert!(!is_executable(&binary));

        let _ = std::fs::remove_dir_all(directory);
    }

    #[test]
    fn a_missing_pq_report_is_due() {
        assert!(pq_report_is_due(None, None, 1_000));
    }

    #[test]
    fn waits_for_the_pq_interval() {
        let last = 1_000;
        let interval = Some(30);

        assert!(!pq_report_is_due(Some(last), interval, last + 29 * 60));
        assert!(pq_report_is_due(Some(last), interval, last + 30 * 60));
    }

    #[test]
    fn the_pq_interval_defaults_to_one_hour_and_is_clamped() {
        let last = 1_000;

        assert!(!pq_report_is_due(Some(last), None, last + 59 * 60));
        assert!(pq_report_is_due(Some(last), None, last + 60 * 60));

        assert!(!pq_report_is_due(Some(last), Some(1), last + 4 * 60));
        assert!(pq_report_is_due(Some(last), Some(1), last + 5 * 60));
    }
}
