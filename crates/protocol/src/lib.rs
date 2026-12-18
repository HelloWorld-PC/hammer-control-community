//! Report format sent by the agent and read by dashboards.

pub mod helper;

use serde::{Deserialize, Serialize};

/// Outcome of a patch run for one app.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Status {
    UpToDate,
    UpdateAvailable,
    Deferred,
    Updated,
    Failed,
}

/// One app's state on one machine.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Report {
    pub hostname: String,
    pub app: String,
    pub installed_version: Option<String>,
    pub latest_version: Option<String>,
    pub status: Status,
}

/// One pending update shown by `status --json`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PendingUpdate {
    pub app: String,
    pub app_id: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub logo_url: Option<String>,
    pub installed_version: Option<String>,
    pub latest_version: Option<String>,
    pub deferrals_left: u32,
    pub defer_until: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub deferral_owner: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub deferral_reason: Option<String>,
    /// Why the update is waiting now: app_running, call, screen_sharing or focus.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub blocker: Option<String>,
}

/// One app owned by an MDM, App Store or softwareupdate.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ManagedApp {
    pub app: String,
    pub app_id: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub logo_url: Option<String>,
    pub manager: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub installed_version: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub install_source: Option<String>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub duplicate_paths: Vec<String>,
}

/// One recent per-app outcome.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AppHistoryEntry {
    pub at: i64,
    pub outcome: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub version: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub detail: Option<String>,
}

/// Bounded history for one app.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AppHistory {
    pub app: String,
    pub app_id: String,
    pub entries: Vec<AppHistoryEntry>,
}

/// One completed run in the bounded history.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RunSummary {
    pub at: i64,
    pub outcome: String,
    #[serde(default)]
    pub installed: u32,
    #[serde(default)]
    pub failed: u32,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub detail: Option<String>,
}

/// Identity of the catalog the agent last loaded.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CatalogStatus {
    pub source: String,
    /// Full `sha256:<hex>` of the canonical manifest bytes.
    pub digest: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub generated_at: Option<String>,
    pub schema_version: u32,
    /// Unix time when the agent loaded this catalog.
    pub loaded_at: i64,
}

/// Fleet check schedule derived from the managed profile and the state file.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ScheduleStatus {
    pub effective_interval_hours: u32,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub last_check: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub next_check: Option<i64>,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct PostureStatus {
    pub os_current: bool,
    pub os_installed: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub os_update: Option<String>,
    pub apps_current: bool,
    pub pending_apps: u32,
    pub filevault: bool,
    pub firewall: bool,
    pub sip: bool,
}

/// One app the agent knows about, with the manager that owns it.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AppSummary {
    pub app: String,
    pub app_id: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub logo_url: Option<String>,
    /// `hammer`, `jamf`, `app_store`, `softwareupdate` or another manager.
    pub manager: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub installed_version: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub latest_version: Option<String>,
    /// `up_to_date`, `update_available`, `not_installed` or `failed`.
    pub status: String,
    /// `mdm`, `app_store`, `manual`, `vendor_updater` or `unknown`.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub install_source: Option<String>,
    /// Other copies of the same bundle identifier found on disk.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub duplicate_paths: Vec<String>,
}

/// Snapshot read by the Jamf Extension Attributes.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct StatusReport {
    pub engine_version: String,
    pub last_run: Option<i64>,
    pub pending_updates: Vec<PendingUpdate>,
    pub pending_count: u32,
    pub deferrals_left: u32,
    pub last_error: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub last_report: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub last_report_error: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub catalog: Option<CatalogStatus>,
    #[serde(default)]
    pub effective_interval_hours: u32,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub last_check: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub next_check: Option<i64>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub apps: Vec<AppSummary>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub managed_apps: Vec<ManagedApp>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub app_history: Vec<AppHistory>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub recent_runs: Vec<RunSummary>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub posture: Option<PostureStatus>,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn round_trips_through_json() {
        let report = Report {
            hostname: "mac-01".into(),
            app: "Slack".into(),
            installed_version: Some("4.0.0".into()),
            latest_version: Some("4.1.0".into()),
            status: Status::UpdateAvailable,
        };
        let json = serde_json::to_string(&report).unwrap();
        assert_eq!(serde_json::from_str::<Report>(&json).unwrap(), report);
    }

    #[test]
    fn status_report_round_trips() {
        let report = StatusReport {
            engine_version: "0.1.0".into(),
            last_run: Some(1_700_000_000),
            pending_updates: vec![PendingUpdate {
                app: "Slack".into(),
                app_id: "slack".into(),
                logo_url: None,
                installed_version: Some("4.0.0".into()),
                latest_version: Some("4.1.0".into()),
                deferrals_left: 2,
                defer_until: Some(1_700_003_600),
                deferral_owner: None,
                deferral_reason: None,
                blocker: None,
            }],
            pending_count: 1,
            deferrals_left: 2,
            last_error: None,
            last_report: None,
            last_report_error: None,
            catalog: None,
            effective_interval_hours: 4,
            last_check: None,
            next_check: None,
            apps: vec![AppSummary {
                app: "Slack".into(),
                app_id: "slack".into(),
                logo_url: None,
                manager: "hammer".into(),
                installed_version: Some("4.0.0".into()),
                latest_version: Some("4.1.0".into()),
                status: "update_available".into(),
                install_source: Some("manual".into()),
                duplicate_paths: Vec::new(),
            }],
            managed_apps: Vec::new(),
            app_history: Vec::new(),
            recent_runs: Vec::new(),
            posture: None,
        };
        let json = serde_json::to_string(&report).unwrap();
        assert_eq!(serde_json::from_str::<StatusReport>(&json).unwrap(), report);
    }
}
