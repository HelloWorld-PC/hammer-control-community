//! Fleet reporting contract.
//!
//! The open build only needs [`crate::Reporter`], which receives one app
//! outcome. A control plane needs the whole status snapshot plus enough
//! identity to attribute it to a device, without the reporter re-deriving the
//! host identity. [`FleetReporter`] is that optional extension point.

use serde::{Deserialize, Serialize};

use hammer_control_protocol::StatusReport;

use crate::Result;

/// Security posture reported by the agent, when the platform can read it.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Posture {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub os_current: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub apps_current: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub os_installed: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub os_update: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub filevault: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub firewall: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sip: Option<bool>,
}

impl Posture {
    pub fn is_empty(&self) -> bool {
        self.os_current.is_none()
            && self.apps_current.is_none()
            && self.os_installed.is_none()
            && self.os_update.is_none()
            && self.filevault.is_none()
            && self.firewall.is_none()
            && self.sip.is_none()
    }
}

/// Stable identity for the Mac that produced a report.
///
/// The struct deliberately has no user name, home directory, file path or
/// installed-app inventory. A fleet reporter sends only these fields plus the
/// [`StatusReport`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AssetIdentity {
    /// `sha256:<hex>` of the hardware identifier, never the raw serial.
    pub machine_id: String,
    pub hostname: String,
    /// Human-readable OS version, such as `macOS 15.2`.
    pub os: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub serial: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub model: Option<String>,
    /// Marketing model detail, such as `14-inch, 2021`.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub model_detail: Option<String>,
    /// Hardware model identifier, such as `MacBookPro18,3`.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub model_identifier: Option<String>,
    /// Processor or Apple silicon chip, such as `Apple M1 Pro`.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub chip: Option<String>,
    /// Installed memory, such as `16 GB`.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub memory: Option<String>,
    /// Startup volume name, such as `Macintosh HD`.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub startup_disk: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub posture: Option<Posture>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub health: Option<AssetHealth>,
}

/// Battery and storage health reported with the hardware identity.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
pub struct AssetHealth {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub battery: Option<BatteryHealth>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub storage: Option<StorageHealth>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BatteryHealth {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub max_capacity_percent: Option<u8>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub cycle_count: Option<u32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub condition: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct StorageHealth {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub total_bytes: Option<u64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub free_bytes: Option<u64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub smart_status: Option<String>,
}

/// Collection metadata for one fleet report.
///
/// A report id is generated once with [`ReportContext::new`]. Reuse the same
/// context when retrying so the control plane can deduplicate the write.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReportContext {
    pub report_id: String,
    /// RFC 3339 collection time, in UTC.
    pub collected_at: String,
    pub asset: AssetIdentity,
}

impl ReportContext {
    /// Build a new context with a fresh UUIDv4 report id and the current time.
    pub fn new(asset: AssetIdentity) -> Self {
        Self {
            report_id: new_report_id(),
            collected_at: jiff::Timestamp::now().to_string(),
            asset,
        }
    }

    /// Build a context with a fixed collection time.
    pub fn at(asset: AssetIdentity, collected_at: impl Into<String>) -> Self {
        Self {
            report_id: new_report_id(),
            collected_at: collected_at.into(),
            asset,
        }
    }

    /// Keep a report id across retries of the same collection.
    pub fn with_report_id(mut self, report_id: impl Into<String>) -> Self {
        self.report_id = report_id.into();
        self
    }
}

/// One complete status snapshot plus the context needed to attribute it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FleetReport {
    pub context: ReportContext,
    pub status: StatusReport,
}

impl FleetReport {
    pub fn new(context: ReportContext, status: StatusReport) -> Self {
        Self { context, status }
    }
}

/// Receives the full status report for a fleet.
pub trait FleetReporter {
    fn report_status(&self, report: &FleetReport) -> Result<()>;
}

/// Discards fleet reports.
#[derive(Debug, Default)]
pub struct NoopFleetReporter;

impl FleetReporter for NoopFleetReporter {
    fn report_status(&self, _report: &FleetReport) -> Result<()> {
        Ok(())
    }
}

/// Hash a hardware identifier for use as `machine_id`.
///
/// The raw serial or hardware UUID never leaves the Mac.
pub fn hash_machine_id(hardware_id: &str) -> String {
    format!(
        "sha256:{}",
        crate::download::sha256_hex(hardware_id.trim().as_bytes())
    )
}

fn new_report_id() -> String {
    let mut bytes = [0u8; 16];
    getrandom::fill(&mut bytes).expect("operating system randomness");
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    let hex = crate::hex::encode(&bytes);
    format!(
        "{}-{}-{}-{}-{}",
        &hex[0..8],
        &hex[8..12],
        &hex[12..16],
        &hex[16..20],
        &hex[20..32]
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    fn identity() -> AssetIdentity {
        AssetIdentity {
            machine_id: hash_machine_id("H52DT2XGHL"),
            hostname: "warship".into(),
            os: "macOS 15.2".into(),
            serial: Some("H52DT2XGHL".into()),
            model: Some("MacBook Pro".into()),
            model_detail: Some("14-inch, 2021".into()),
            model_identifier: Some("MacBookPro18,3".into()),
            chip: Some("Apple M1 Pro".into()),
            memory: Some("16 GB".into()),
            startup_disk: Some("Macintosh HD".into()),
            posture: None,
            health: None,
        }
    }

    #[test]
    fn machine_id_is_prefixed_and_stable() {
        let first = hash_machine_id(" H52DT2XGHL ");
        assert_eq!(first, hash_machine_id("H52DT2XGHL"));
        assert!(first.starts_with("sha256:"));
        assert_eq!(first.len(), "sha256:".len() + 64);
        assert!(!first.contains("H52DT2XGHL"));
    }

    #[test]
    fn report_id_is_a_uuid_v4() {
        let context = ReportContext::new(identity());
        assert_eq!(context.report_id.len(), 36);
        assert_eq!(context.report_id.as_bytes()[14], b'4');
        assert!(matches!(
            context.report_id.as_bytes()[19],
            b'8' | b'9' | b'a' | b'b'
        ));
    }

    #[test]
    fn a_retry_keeps_the_report_id() {
        let context = ReportContext::at(identity(), "2026-12-11T15:00:00Z")
            .with_report_id("00000000-0000-4000-8000-000000000000");
        assert_eq!(context.report_id, "00000000-0000-4000-8000-000000000000");
        assert_eq!(context.collected_at, "2026-12-11T15:00:00Z");
    }

    #[test]
    fn the_context_round_trips_through_json() {
        let context = ReportContext::at(identity(), "2026-12-11T15:00:00Z");
        let json = serde_json::to_value(&context).unwrap();
        assert_eq!(json["asset"]["hostname"], "warship");
        assert_eq!(json["asset"]["os"], "macOS 15.2");
        assert_eq!(
            serde_json::from_value::<ReportContext>(json).unwrap(),
            context
        );
    }

    #[test]
    fn a_noop_reporter_accepts_a_report() {
        let context = ReportContext::at(identity(), "2026-12-11T15:00:00Z");
        let report = FleetReport::new(context, StatusReport::default());
        assert!(NoopFleetReporter.report_status(&report).is_ok());
    }
}
