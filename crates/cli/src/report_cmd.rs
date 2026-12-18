//! `report`: publish the local status snapshot to a Hammer Control org.
//!
//! The control plane URL and ingest token come from the root-owned managed
//! profile. Environment variables are a development fallback only.

use hammer_control_core::Result;

#[cfg(target_os = "macos")]
use hammer_control_core::{clock, FleetReport, ReportContext, State};
#[cfg(target_os = "macos")]
use hammer_control_protocol::StatusReport;
#[cfg(target_os = "macos")]
use std::time::Duration;

#[cfg(target_os = "macos")]
use crate::actions_cmd;
#[cfg(target_os = "macos")]
use crate::profile::Profile;
#[cfg(target_os = "macos")]
use crate::schedule::Schedule;
#[cfg(target_os = "macos")]
use crate::status_cmd;

pub async fn run(dry_run: bool, force: bool) -> Result<()> {
    #[cfg(not(target_os = "macos"))]
    {
        let _ = (dry_run, force);
        Err("report is macOS-only".into())
    }

    #[cfg(target_os = "macos")]
    {
        run_macos(dry_run, force).await
    }
}

#[cfg(target_os = "macos")]
async fn run_macos(dry_run: bool, force: bool) -> Result<()> {
    let profile = Profile::load()?;
    let state_path = hammer_control_macos::state_path()?;
    let mut state = State::load(&state_path)?;
    let now = clock::now();
    let now_secs = now.timestamp().as_second();

    let Some((base, token)) = resolve_target(
        profile.control_plane_url.clone(),
        profile.ingest_token.clone(),
        std::env::var("HAMMER_URL").ok(),
        std::env::var("HAMMER_INGEST_TOKEN").ok(),
    )?
    .or_else(enrollment_target) else {
        println!("fleet reporting is not configured");
        return Ok(());
    };

    let base = normalize_base(base)?;

    if !force && !report_is_due(state.last_report, state.report_interval_minutes, now_secs) {
        println!("report is not due yet");
        return Ok(());
    }

    let schedule = Schedule::current(&profile, &state, now_secs);
    let mut status = status_cmd::build_report(
        &state,
        &profile.policy,
        env!("CARGO_PKG_VERSION"),
        schedule.status(),
    );
    status_cmd::apply_live_blockers(&mut status, &state);

    let mut identity = hammer_control_macos::machine_identity()?;
    let mut posture = identity.posture.unwrap_or_default();
    posture.apps_current = Some(status.pending_updates.is_empty());
    identity.posture = (!posture.is_empty()).then_some(posture);

    let machine_id = identity.machine_id.clone();
    let context = ReportContext::new(identity);
    let report_id = context.report_id.clone();
    let report = FleetReport::new(context, status);
    let envelope = envelope(&report);

    if dry_run {
        println!("{}", serde_json::to_string_pretty(&envelope)?);
        return Ok(());
    }

    let endpoint = format!("{base}/v1/ingest/patch");
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(15))
        .user_agent(format!("hammer-control/{}", env!("CARGO_PKG_VERSION")))
        .build()
        .map_err(|e| format!("HTTP client: {e}"))?;
    let response = match client
        .post(&endpoint)
        .bearer_auth(token.trim())
        .json(&envelope)
        .send()
        .await
    {
        Ok(response) => response,
        Err(error) => {
            let message = format!("control plane request: {error}");
            state.last_report_error = Some(message.clone());
            state.save(&state_path)?;
            return Err(message.into());
        }
    };

    if !response.status().is_success() {
        let status = response.status();
        let body = response.text().await.unwrap_or_default();
        let message = report_failure(status, &body, &base);
        state.last_report_error = Some(message.clone());
        state.save(&state_path)?;
        return Err(message.into());
    }

    let body = response.text().await.unwrap_or_default();
    if let Ok(value) = serde_json::from_str::<serde_json::Value>(&body) {
        if let Some(minutes) = value
            .get("report_interval_minutes")
            .and_then(|value| value.as_u64())
        {
            state.report_interval_minutes = Some(minutes.clamp(1, 1440) as u32);
        }

        if let Some(minutes) = value
            .get("pq_report_interval_minutes")
            .and_then(|value| value.as_u64())
        {
            state.pq_report_interval_minutes = Some(minutes.clamp(5, 1440) as u32);
        }
    }

    state.last_report = Some(now_secs);
    state.last_report_error = None;
    state.save(&state_path)?;

    if let Err(error) = actions_cmd::run_due(&base, token.trim(), &machine_id).await {
        tracing::warn!(%error, "fleet actions poll failed");
    }

    println!("reported {report_id} to {endpoint}");

    Ok(())
}

/// Whether the configured report interval has elapsed.
///
/// A missing last report or interval means the agent should report, so a fresh
/// install checks in immediately. The small tolerance covers launchd firing a
/// few seconds early.
#[cfg(target_os = "macos")]
fn report_is_due(last_report: Option<i64>, interval_minutes: Option<u32>, now: i64) -> bool {
    let (Some(last), Some(minutes)) = (last_report, interval_minutes) else {
        return true;
    };

    now + 15 >= last + i64::from(minutes) * 60
}

#[cfg(target_os = "macos")]
fn envelope(report: &FleetReport) -> serde_json::Value {
    let status: &StatusReport = &report.status;

    serde_json::json!({
        "report_id": report.context.report_id,
        "module": "patch",
        "asset": report.context.asset,
        "collected_at": report.context.collected_at,
        "schema": "patch-status/v1",
        "payload": status,
    })
}

#[cfg(target_os = "macos")]
pub(crate) fn normalize_base(raw: String) -> Result<String> {
    let trimmed = raw.trim().trim_end_matches('/').to_string();
    let url = reqwest::Url::parse(&trimmed).map_err(|e| format!("control plane URL: {e}"))?;

    match url.scheme() {
        "https" => {}
        "http" if matches!(url.host_str(), Some("localhost" | "127.0.0.1")) => {}
        _ => return Err("control plane URL must use https, or http on localhost".into()),
    }

    Ok(trimmed)
}

/// A network gateway such as Cloudflare WARP returns an HTML block page with a
/// normal HTTP status. Keep a short, actionable message instead of storing the
/// whole document in the state file and the app.
#[cfg(target_os = "macos")]
fn report_failure(status: reqwest::StatusCode, body: &str, base: &str) -> String {
    let lower = body.to_ascii_lowercase();
    let blocked = lower.contains("access restricted")
        || lower.contains("this site is blocked")
        || lower.contains("cloudflare")
        || lower.contains("<!doctype html")
        || lower.contains("<html");

    if blocked {
        let host = reqwest::Url::parse(base)
            .ok()
            .and_then(|url| url.host_str().map(str::to_string))
            .unwrap_or_else(|| "the control plane".to_string());

        return format!(
            "control plane returned {status}: the network returned a block page. Ask your administrator to allow {host} in Cloudflare Gateway or the proxy."
        );
    }

    let snippet: String = body.trim().chars().take(240).collect();

    if snippet.is_empty() {
        format!("control plane returned {status}")
    } else {
        format!("control plane returned {status}: {snippet}")
    }
}

/// The app writes enrollment.json for a self-serve Mac. The LaunchAgents run
/// without the app, so they read the same file before reporting.
#[cfg(target_os = "macos")]
pub(crate) fn enrollment_target() -> Option<(String, String)> {
    let state = hammer_control_macos::state_path().ok()?;
    let path = state.parent()?.join("enrollment.json");
    let bytes = std::fs::read(path).ok()?;
    let value: serde_json::Value = serde_json::from_slice(&bytes).ok()?;
    let url = value.get("control_plane_url")?.as_str()?.trim();
    let token = value.get("ingest_token")?.as_str()?.trim();

    (!url.is_empty() && !token.is_empty()).then(|| (url.to_string(), token.to_string()))
}

/// A managed profile must supply both values. Falling back to the environment
/// for only one of them would let a local user redirect the profile token.
#[cfg_attr(not(target_os = "macos"), allow(dead_code))]
pub(crate) fn resolve_target(
    profile_url: Option<String>,
    profile_token: Option<String>,
    env_url: Option<String>,
    env_token: Option<String>,
) -> crate::Result<Option<(String, String)>> {
    let clean = |value: Option<String>| value.filter(|text| !text.trim().is_empty());

    match (clean(profile_url), clean(profile_token)) {
        (Some(url), Some(token)) => Ok(Some((url, token))),
        (None, None) => Ok(clean(env_url).zip(clean(env_token))),
        _ => Err("the managed profile must set both control_plane_url and ingest_token".into()),
    }
}

#[cfg(all(test, target_os = "macos"))]
mod tests {
    use super::*;
    use hammer_control_core::{AssetIdentity, ReportContext};

    fn report() -> FleetReport {
        let context = ReportContext::at(
            AssetIdentity {
                machine_id: "sha256:test".into(),
                hostname: "mac-01".into(),
                os: "macOS 15.2".into(),
                serial: Some("C02TEST".into()),
                model: Some("MacBook Pro".into()),
                model_detail: Some("14-inch, 2021".into()),
                model_identifier: Some("MacBookPro18,3".into()),
                chip: Some("Apple M1 Pro".into()),
                memory: Some("16 GB".into()),
                startup_disk: Some("Macintosh HD".into()),
                posture: None,
                health: None,
            },
            "2026-12-12T00:00:00Z",
        );

        FleetReport::new(context, StatusReport::default())
    }

    #[test]
    fn envelope_has_the_ingest_shape() {
        let envelope = envelope(&report());

        assert_eq!(envelope["module"], "patch");
        assert_eq!(envelope["schema"], "patch-status/v1");
        assert_eq!(envelope["asset"]["machine_id"], "sha256:test");
        assert_eq!(envelope["asset"]["serial"], "C02TEST");
        assert!(envelope["report_id"].as_str().is_some());
    }

    #[test]
    fn a_fresh_install_reports_immediately() {
        assert!(report_is_due(None, Some(5), 1_000));
        assert!(report_is_due(Some(1_000), None, 1_000));
    }

    #[test]
    fn the_interval_gates_the_next_report() {
        assert!(!report_is_due(Some(1_000), Some(5), 1_000 + 5 * 60 - 20));
        assert!(report_is_due(Some(1_000), Some(5), 1_000 + 5 * 60 - 10));
        assert!(report_is_due(Some(1_000), Some(1), 1_000 + 60));
    }

    #[test]
    fn managed_profile_requires_both_values() {
        assert!(resolve_target(
            Some("https://cp".into()),
            None,
            Some("https://env".into()),
            Some("t".into())
        )
        .is_err());
        assert!(resolve_target(
            None,
            Some("t".into()),
            Some("https://env".into()),
            Some("t".into())
        )
        .is_err());
    }

    #[test]
    fn environment_is_only_used_without_a_profile() {
        let target = resolve_target(None, None, Some("https://env".into()), Some("t".into()))
            .unwrap()
            .unwrap();
        assert_eq!(target, ("https://env".into(), "t".into()));

        let target = resolve_target(
            Some("https://cp".into()),
            Some("profile-token".into()),
            Some("https://env".into()),
            Some("env-token".into()),
        )
        .unwrap()
        .unwrap();
        assert_eq!(target, ("https://cp".into(), "profile-token".into()));
    }

    #[test]
    fn control_plane_urls_require_https_or_localhost() {
        assert!(normalize_base("https://api.hammercontrol.com".into()).is_ok());
        assert!(normalize_base("http://localhost:8000".into()).is_ok());
        assert!(normalize_base("http://127.0.0.1:8000".into()).is_ok());
        assert!(normalize_base("http://api.hammercontrol.com".into()).is_err());
        assert!(normalize_base("ftp://api.hammercontrol.com".into()).is_err());
    }

    #[test]
    fn a_gateway_block_page_becomes_an_actionable_error() {
        let message = report_failure(
            reqwest::StatusCode::FORBIDDEN,
            "<!DOCTYPE html><html><body>Access restricted. This site is blocked.</body></html>",
            "https://api.hammercontrol.com",
        );

        assert!(message.contains("403"));
        assert!(message.contains("allow api.hammercontrol.com"));
        assert!(message.contains("Cloudflare Gateway"));
        assert!(!message.contains("DOCTYPE"));
    }

    #[test]
    fn other_failures_keep_a_short_snippet() {
        let message = report_failure(
            reqwest::StatusCode::UNAUTHORIZED,
            "{\"message\":\"Invalid token\"}",
            "https://api.hammercontrol.com",
        );

        assert_eq!(
            message,
            "control plane returned 401 Unauthorized: {\"message\":\"Invalid token\"}"
        );
    }
}
