//! Hardware identity for fleet reports.
//!
//! The report carries a hashed hardware identifier, not the raw serial, plus
//! the hostname and OS version a control plane needs to label the device.

use std::process::Command;

use hammer_control_core::{
    hash_machine_id, AssetHealth, AssetIdentity, BatteryHealth, Posture, Result, StorageHealth,
};

/// Collect the identity for this Mac.
pub fn machine_identity() -> Result<AssetIdentity> {
    let ioreg =
        command_output("ioreg", &["-rd1", "-c", "IOPlatformExpertDevice"]).unwrap_or_default();
    let hardware = command_output("system_profiler", &["SPHardwareDataType"]).unwrap_or_default();
    let storage = command_output("diskutil", &["info", "/"]).unwrap_or_default();

    let serial = ioreg_value(&ioreg, "IOPlatformSerialNumber")
        .or_else(|| system_profiler_value(&hardware, "Serial Number (system)"))
        .ok_or("cannot read the hardware serial number")?;

    let posture = collect_posture();
    let health = collect_health(&storage);
    let model_identifier = system_profiler_value(&hardware, "Model Identifier");

    Ok(AssetIdentity {
        machine_id: hash_machine_id(&serial),
        hostname: computer_name(),
        os: os_version(),
        serial: Some(serial),
        model: system_profiler_value(&hardware, "Model Name"),
        model_detail: model_identifier.as_deref().and_then(model_detail),
        model_identifier,
        chip: system_profiler_value(&hardware, "Chip")
            .or_else(|| system_profiler_value(&hardware, "Processor Name")),
        memory: system_profiler_value(&hardware, "Memory"),
        startup_disk: diskutil_value(&storage, "Volume Name"),
        posture: (!posture.is_empty()).then_some(posture),
        health,
    })
}

fn collect_health(storage: &str) -> Option<AssetHealth> {
    let battery = command_output("ioreg", &["-rn", "AppleSmartBattery"])
        .and_then(|output| battery_health(&output));
    let profiler = command_output("system_profiler", &["SPPowerDataType"])
        .and_then(|output| profiler_battery(&output));
    let battery = merge_battery(battery, profiler);
    let (total, free) = command_output("df", &["-k", "/"])
        .and_then(|output| parse_df(&output))
        .unwrap_or((None, None));
    let smart = diskutil_value(storage, "SMART Status");

    if battery.is_none() && total.is_none() && smart.is_none() {
        return None;
    }

    Some(AssetHealth {
        battery,
        storage: Some(StorageHealth {
            total_bytes: total,
            free_bytes: free,
            smart_status: smart,
        }),
    })
}

/// system_profiler carries the real Maximum Capacity on Apple silicon, where
/// ioreg only exposes MaxCapacity = 100.
fn profiler_battery(output: &str) -> Option<BatteryHealth> {
    let cycle_count =
        system_profiler_value(output, "Cycle Count").and_then(|value| value.parse::<u32>().ok());
    let max_capacity_percent = system_profiler_value(output, "Maximum Capacity")
        .and_then(|value| value.trim_end_matches('%').trim().parse::<u8>().ok());
    let condition = system_profiler_value(output, "Condition");

    if cycle_count.is_none() && max_capacity_percent.is_none() && condition.is_none() {
        return None;
    }

    Some(BatteryHealth {
        max_capacity_percent,
        cycle_count,
        condition,
    })
}

fn merge_battery(
    base: Option<BatteryHealth>,
    profiler: Option<BatteryHealth>,
) -> Option<BatteryHealth> {
    match (base, profiler) {
        (Some(mut base), Some(profiler)) => {
            base.max_capacity_percent = profiler.max_capacity_percent.or(base.max_capacity_percent);
            base.cycle_count = profiler.cycle_count.or(base.cycle_count);
            base.condition = profiler.condition.or(base.condition);
            Some(base)
        }
        (None, Some(profiler)) => Some(profiler),
        (base, None) => base,
    }
}

fn battery_health(output: &str) -> Option<BatteryHealth> {
    let installed = ioreg_value(output, "BatteryInstalled")
        .map(|value| value.eq_ignore_ascii_case("yes"))
        .unwrap_or(true);

    if !installed {
        return None;
    }

    let cycle_count = ioreg_value(output, "CycleCount").and_then(|value| value.parse::<u32>().ok());
    let design = ioreg_value(output, "DesignCapacity").and_then(|value| value.parse::<u64>().ok());
    let nominal =
        ioreg_value(output, "NominalChargeCapacity").and_then(|value| value.parse::<u64>().ok());
    let max_capacity =
        ioreg_value(output, "MaxCapacity").and_then(|value| value.parse::<u64>().ok());
    let failure = ioreg_value(output, "PermanentFailureStatus")
        .and_then(|value| value.parse::<u64>().ok())
        .unwrap_or(0);

    let percent = if let (Some(design), Some(nominal)) = (design, nominal) {
        (design > 0).then(|| {
            ((nominal as f64 / design as f64) * 100.0)
                .round()
                .clamp(0.0, 100.0) as u8
        })
    } else if let Some(max) = max_capacity {
        if max <= 100 {
            Some(max as u8)
        } else if let Some(design) = design {
            (design > 0).then(|| {
                ((max as f64 / design as f64) * 100.0)
                    .round()
                    .clamp(0.0, 100.0) as u8
            })
        } else {
            None
        }
    } else {
        None
    };

    let condition = ioreg_value(output, "Condition").or_else(|| {
        if failure != 0 || percent.is_some_and(|value| value < 80) {
            Some("Service recommended".to_string())
        } else {
            Some("Normal".to_string())
        }
    });

    Some(BatteryHealth {
        max_capacity_percent: percent,
        cycle_count,
        condition,
    })
}

fn parse_df(output: &str) -> Option<(Option<u64>, Option<u64>)> {
    let line = output.lines().find(|line| {
        line.split_whitespace()
            .next()
            .is_some_and(|first| first.starts_with('/'))
    })?;

    let columns: Vec<&str> = line.split_whitespace().collect();

    if columns.len() < 4 {
        return None;
    }

    let total = columns[1].parse::<u64>().ok().map(|value| value * 1024);
    let free = columns[3].parse::<u64>().ok().map(|value| value * 1024);

    Some((total, free))
}

fn command_output(program: &str, args: &[&str]) -> Option<String> {
    let output = Command::new(program).args(args).output().ok()?;
    output
        .status
        .success()
        .then(|| String::from_utf8_lossy(&output.stdout).into_owned())
}

fn computer_name() -> String {
    command_output("scutil", &["--get", "ComputerName"])
        .map(|name| name.trim().to_string())
        .filter(|name| !name.is_empty())
        .or_else(|| {
            command_output("hostname", &[])
                .map(|name| name.trim().to_string())
                .filter(|name| !name.is_empty())
        })
        .unwrap_or_else(|| "Mac".into())
}

fn os_version() -> String {
    command_output("sw_vers", &["-productVersion"])
        .map(|version| version.trim().to_string())
        .filter(|version| !version.is_empty())
        .map(|version| format!("macOS {version}"))
        .unwrap_or_else(|| "macOS unknown".into())
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PostureSnapshot {
    pub os_current: bool,
    pub os_installed: String,
    pub os_update: Option<String>,
    pub filevault: bool,
    pub firewall: bool,
    pub sip: bool,
}

/// Read the local posture once for both the fleet report and the app UI.
pub fn posture_snapshot() -> PostureSnapshot {
    let software = command_output("softwareupdate", &["--list", "--no-scan"]);
    let (os_current, os_update) = software_update(software.as_deref());

    PostureSnapshot {
        os_current,
        os_installed: os_version(),
        os_update,
        filevault: command_output("fdesetup", &["status"])
            .map(|output| output.contains("FileVault is On"))
            .unwrap_or(false),
        firewall: command_output(
            "/usr/libexec/ApplicationFirewall/socketfilterfw",
            &["--getglobalstate"],
        )
        .map(|output| output.contains("enabled") || output.contains("State = 1"))
        .unwrap_or(false),
        sip: command_output("csrutil", &["status"])
            .map(|output| output.contains("System Integrity Protection status: enabled"))
            .unwrap_or(false),
    }
}

fn software_update(output: Option<&str>) -> (bool, Option<String>) {
    let Some(output) = output else {
        return (false, None);
    };

    let update = output
        .lines()
        .filter_map(|line| line.trim().strip_prefix("Title:").map(str::trim))
        .filter_map(|rest| rest.split(',').next())
        .map(str::trim)
        .find(|title| title.to_lowercase().contains("macos"))
        .map(str::to_string);

    // App updates such as Safari do not make the macOS version stale.
    (update.is_none(), update)
}

fn collect_posture() -> Posture {
    let snapshot = posture_snapshot();

    Posture {
        os_current: Some(snapshot.os_current),
        apps_current: None,
        os_installed: Some(snapshot.os_installed),
        os_update: snapshot.os_update,
        filevault: Some(snapshot.filevault),
        firewall: Some(snapshot.firewall),
        sip: Some(snapshot.sip),
    }
}

fn ioreg_value(output: &str, key: &str) -> Option<String> {
    output.lines().find_map(|line| {
        let (name, value) = line.split_once('=')?;
        let name = name.trim().trim_start_matches('|').trim().trim_matches('"');

        if name != key {
            return None;
        }

        let value = value.trim().trim_matches('"').trim();
        (!value.is_empty()).then(|| value.to_string())
    })
}

fn diskutil_value(output: &str, key: &str) -> Option<String> {
    output.lines().find_map(|line| {
        let (name, value) = line.split_once(':')?;

        (name.trim() == key)
            .then(|| value.trim().to_string())
            .filter(|value| !value.is_empty())
    })
}

fn model_detail(identifier: &str) -> Option<String> {
    let detail = match identifier {
        "MacBookPro18,3" | "MacBookPro18,4" => "14-inch, 2021",
        "MacBookPro18,1" | "MacBookPro18,2" => "16-inch, 2021",
        "MacBookPro17,1" => "13-inch, 2020",
        "Mac14,2" | "Mac14,3" => "13-inch, 2022",
        "Mac14,15" => "15-inch, 2023",
        "Mac15,3" | "Mac15,4" | "Mac15,5" | "Mac15,6" | "Mac15,7" | "Mac15,8" | "Mac15,9"
        | "Mac15,10" | "Mac15,11" => "14-inch, 2023",
        "Mac15,12" | "Mac15,13" => "13-inch, 2024",
        "Mac16,1" | "Mac16,2" | "Mac16,3" | "Mac16,5" | "Mac16,6" | "Mac16,7" | "Mac16,8" => {
            "14-inch, 2024"
        }
        _ => return None,
    };

    Some(detail.into())
}

fn system_profiler_value(output: &str, key: &str) -> Option<String> {
    output.lines().find_map(|line| {
        let value = line.trim().strip_prefix(key)?.strip_prefix(':')?.trim();
        (!value.is_empty()).then(|| value.to_string())
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_battery_health() {
        let output = r#"
            "BatteryInstalled" = Yes
            "CycleCount" = 640
            "DesignCapacity" = 5000
            "NominalChargeCapacity" = 3600
            "MaxCapacity" = 100
            "PermanentFailureStatus" = 0
        "#;

        let battery = battery_health(output).expect("battery");

        assert_eq!(battery.max_capacity_percent, Some(72));
        assert_eq!(battery.cycle_count, Some(640));
        assert_eq!(battery.condition.as_deref(), Some("Service recommended"));
    }

    #[test]
    fn parses_ioreg_lines_with_the_tree_prefix() {
        let output = r#"
            |   "BatteryInstalled" = Yes
            |   "CycleCount" = 371
            |   "MaxCapacity" = 100
        "#;

        assert_eq!(
            ioreg_value(output, "BatteryInstalled").as_deref(),
            Some("Yes")
        );
        assert_eq!(ioreg_value(output, "CycleCount").as_deref(), Some("371"));
    }

    #[test]
    fn system_profiler_values_override_the_iokit_fallback() {
        let profiler = profiler_battery(
            r#"
                      Cycle Count: 371
                      Condition: Normal
                      Maximum Capacity: 83%
            "#,
        )
        .expect("profiler");

        assert_eq!(profiler.max_capacity_percent, Some(83));
        assert_eq!(profiler.cycle_count, Some(371));
        assert_eq!(profiler.condition.as_deref(), Some("Normal"));

        let merged = merge_battery(
            Some(BatteryHealth {
                max_capacity_percent: Some(100),
                cycle_count: Some(1),
                condition: Some("Normal".into()),
            }),
            Some(profiler),
        )
        .expect("merged");

        assert_eq!(merged.max_capacity_percent, Some(83));
        assert_eq!(merged.cycle_count, Some(371));
    }

    #[test]
    fn parses_df_capacity() {
        let output = "Filesystem 1024-blocks Used Available Capacity iused ifree %iused Mounted on\n/dev/disk3s1s1 500000000 100000000 200000000 34% 0 0 0% /\n";

        let (total, free) = parse_df(output).expect("df");

        assert_eq!(total, Some(500_000_000 * 1024));
        assert_eq!(free, Some(200_000_000 * 1024));
    }

    #[test]
    fn parses_the_platform_serial() {
        let output = r#"
+-o IOPlatformExpertDevice  <class IOPlatformExpertDevice, id 0x100000100>
    {
      "IOPlatformSerialNumber" = "H52DT2XGHL"
      "IOPlatformUUID" = "00000000-0000-0000-0000-000000000000"
    }
"#;
        assert_eq!(
            ioreg_value(output, "IOPlatformSerialNumber").as_deref(),
            Some("H52DT2XGHL")
        );
        assert_eq!(
            ioreg_value(output, "IOPlatformUUID").as_deref(),
            Some("00000000-0000-0000-0000-000000000000")
        );
    }

    #[test]
    fn parses_the_hardware_profile() {
        let output = r#"Hardware:

    Hardware Overview:

      Model Name: MacBook Pro
      Model Identifier: MacBookPro18,3
      Serial Number (system): H52DT2XGHL
"#;
        assert_eq!(
            system_profiler_value(output, "Model Name").as_deref(),
            Some("MacBook Pro")
        );
        assert_eq!(
            system_profiler_value(output, "Serial Number (system)").as_deref(),
            Some("H52DT2XGHL")
        );
    }

    #[test]
    fn ignores_missing_values() {
        assert!(ioreg_value("", "IOPlatformSerialNumber").is_none());
        assert!(system_profiler_value("      Model Name:\n", "Model Name").is_none());
    }

    #[test]
    fn software_update_ignores_non_macos_titles() {
        let output = "Software Update found the following new or updated software:\n* Label: Safari-18.2\n    Title: Safari, Version: 18.2, Size: 1, Recommended: YES,\n* Label: macOS Sequoia 15.2\n    Title: macOS Sequoia 15.2, Version: 15.2, Size: 2, Recommended: YES,";

        let (current, update) = software_update(Some(output));

        assert!(!current);
        assert_eq!(update.as_deref(), Some("macOS Sequoia 15.2"));
    }

    #[test]
    fn software_update_treats_only_app_updates_as_current_macos() {
        let output = "Software Update found the following new or updated software:\n* Label: Safari-18.2\n    Title: Safari, Version: 18.2, Size: 1, Recommended: YES,";

        let (current, update) = software_update(Some(output));

        assert!(current);
        assert_eq!(update, None);
    }
}
