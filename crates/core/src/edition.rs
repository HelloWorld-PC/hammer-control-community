//! Which Hammer Control edition is running.
//!
//! One binary is installed under both editions. The launch agents set
//! `HAMMER_CONTROL_EDITION`, and a manually invoked CLI falls back to the
//! install path. The edition decides the managed profile domain and the
//! support folder, so Community never reads Enterprise policy.

pub const COMMUNITY: &str = "community";
pub const ENTERPRISE: &str = "enterprise";

/// The running edition, inferred from the environment or the executable path.
pub fn edition() -> &'static str {
    if let Ok(value) = std::env::var("HAMMER_CONTROL_EDITION") {
        match value.trim().to_ascii_lowercase().as_str() {
            ENTERPRISE => return ENTERPRISE,
            COMMUNITY => return COMMUNITY,
            _ => {}
        }
    }

    match std::env::current_exe() {
        Ok(path) if path.to_string_lossy().contains("hammer-control-enterprise") => ENTERPRISE,
        _ => COMMUNITY,
    }
}

/// Title-cased edition for user-visible paths.
pub fn display_name() -> &'static str {
    if edition() == ENTERPRISE {
        "Enterprise"
    } else {
        "Community"
    }
}

/// The managed profile domain for this edition.
pub fn domain() -> String {
    format!("com.helloworldpc.hammer-control.{}", edition())
}

/// The edition support folder under `/Library/Application Support`.
pub fn support_dir() -> String {
    format!(
        "/Library/Application Support/Hammer Control {}",
        display_name()
    )
}
