//! Compare installed versions with the latest catalog versions.

use std::fmt;
use std::sync::Arc;
use std::time::Duration;

use tokio::sync::Semaphore;
use tokio::time::{timeout_at, Instant};

use crate::catalog::{App, InstallMode, ManagedBy};
use crate::version::compare;
use crate::version_source::Fetcher;
use crate::Result;

/// Overall budget for one `check` run, so one slow vendor cannot stall it.
pub const CHECK_DEADLINE: Duration = Duration::from_secs(60);

/// The nightly job raises this for large catalogs. Keep the short default for
/// interactive runs so one slow vendor cannot stall a user's prompt.
fn check_deadline() -> Duration {
    std::env::var("HAMMER_CONTROL_CHECK_DEADLINE_SECS")
        .ok()
        .and_then(|value| value.parse::<u64>().ok())
        .map(Duration::from_secs)
        .unwrap_or(CHECK_DEADLINE)
}

/// Outcome of checking one app.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CheckStatus {
    UpToDate,
    Update,
    NotInstalled,
    Blocked,
    ManagedElsewhere,
    UnsupportedOs,
    Error,
}

impl fmt::Display for CheckStatus {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(match self {
            Self::UpToDate => "up-to-date",
            Self::Update => "update",
            Self::NotInstalled => "not installed",
            Self::Blocked => "blocked",
            Self::ManagedElsewhere => "managed elsewhere",
            Self::UnsupportedOs => "unsupported OS",
            Self::Error => "error",
        })
    }
}

/// One row of `hammer-control check`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CheckRow {
    pub app_id: String,
    pub app_name: String,
    pub logo_url: Option<String>,
    pub installed: Option<String>,
    pub latest: Option<String>,
    pub status: CheckStatus,
    pub install_mode: InstallMode,
    pub managed_by: Option<ManagedBy>,
    pub error: Option<String>,
}

impl CheckRow {
    /// Whether `run` should try to install this app.
    ///
    /// An absent `update_only` app is not scheduled: it is reported as not
    /// installed but must never be installed on a clean Mac.
    pub fn needs_update(&self) -> bool {
        match self.status {
            CheckStatus::Update => true,
            CheckStatus::NotInstalled => self.install_mode == InstallMode::Install,
            CheckStatus::UpToDate
            | CheckStatus::Blocked
            | CheckStatus::ManagedElsewhere
            | CheckStatus::UnsupportedOs
            | CheckStatus::Error => false,
        }
    }

    /// Whether this row is an `update_only` app that is absent.
    pub fn is_update_only_absent(&self) -> bool {
        self.status == CheckStatus::NotInstalled && self.install_mode == InstallMode::UpdateOnly
    }

    /// Whether another manager owns this app.
    pub fn is_managed_elsewhere(&self) -> bool {
        self.status == CheckStatus::ManagedElsewhere
    }
}

/// Build a row from an installed version and a latest-version result.
pub fn evaluate(
    app: &App,
    installed: Option<String>,
    latest: Result<String>,
    current_os: Option<&str>,
) -> CheckRow {
    if let Some(managed_by) = app.managed_by {
        return CheckRow {
            app_id: app.id.clone(),
            app_name: app.name.clone(),
            logo_url: app.logo_url.clone(),
            installed,
            latest: None,
            status: CheckStatus::ManagedElsewhere,
            install_mode: app.install_mode,
            managed_by: Some(managed_by),
            error: None,
        };
    }

    if let (Some(min_os), Some(current_os)) = (app.min_os.as_deref(), current_os) {
        if compare(current_os, min_os).is_lt() {
            return CheckRow {
                app_id: app.id.clone(),
                app_name: app.name.clone(),
                logo_url: app.logo_url.clone(),
                installed,
                latest: None,
                status: CheckStatus::UnsupportedOs,
                install_mode: app.install_mode,
                managed_by: None,
                error: Some(format!("requires macOS {min_os} or later")),
            };
        }
    }

    match latest {
        Ok(latest) => {
            let status = match installed.as_deref() {
                None => CheckStatus::NotInstalled,
                Some(current) if compare(current, &latest).is_lt() => CheckStatus::Update,
                Some(_) => CheckStatus::UpToDate,
            };
            CheckRow {
                app_id: app.id.clone(),
                app_name: app.name.clone(),
                logo_url: app.logo_url.clone(),
                installed,
                latest: Some(latest),
                status,
                install_mode: app.install_mode,
                managed_by: None,
                error: None,
            }
        }
        Err(error) => CheckRow {
            app_id: app.id.clone(),
            app_name: app.name.clone(),
            logo_url: app.logo_url.clone(),
            installed,
            latest: None,
            status: CheckStatus::Error,
            install_mode: app.install_mode,
            managed_by: None,
            error: Some(error.to_string()),
        },
    }
}

/// Check every app within [`CHECK_DEADLINE`]. An app-level error becomes an
/// `Error` row. Version lookups run concurrently so the large catalog does not
/// spend its whole deadline waiting on slow vendors one by one.
pub async fn check_apps(
    apps: &[App],
    fetcher: &Fetcher,
    installed_version: impl Fn(&App) -> Result<Option<String>>,
    current_os: Option<&str>,
) -> Vec<CheckRow> {
    let installed: Vec<Result<Option<String>>> = apps.iter().map(installed_version).collect();
    let mut rows: Vec<Option<CheckRow>> = (0..apps.len()).map(|_| None).collect();
    let deadline = Instant::now() + check_deadline();
    let current_os = current_os.map(str::to_string);
    let permits = Arc::new(Semaphore::new(24));
    let mut handles = Vec::new();

    for (index, app) in apps.iter().enumerate() {
        if let Some(managed_by) = app.managed_by {
            let current_installed = installed[index].as_ref().ok().cloned().flatten();
            rows[index] = Some(CheckRow {
                app_id: app.id.clone(),
                app_name: app.name.clone(),
                logo_url: app.logo_url.clone(),
                installed: current_installed,
                latest: None,
                status: CheckStatus::ManagedElsewhere,
                install_mode: app.install_mode,
                managed_by: Some(managed_by),
                error: None,
            });
            continue;
        }

        let current_installed = match &installed[index] {
            Ok(version) => version.clone(),
            Err(error) => {
                rows[index] = Some(CheckRow {
                    app_id: app.id.clone(),
                    app_name: app.name.clone(),
                    logo_url: app.logo_url.clone(),
                    installed: None,
                    latest: None,
                    status: CheckStatus::Error,
                    install_mode: app.install_mode,
                    managed_by: None,
                    error: Some(format!("installed version: {error}")),
                });
                continue;
            }
        };

        let app = app.clone();
        let fetcher = fetcher.clone();
        let permits = permits.clone();
        let current_os = current_os.clone();
        let handle = tokio::spawn(async move {
            let _permit = permits.acquire_owned().await.ok();
            let latest = match &app.version_source {
                Some(source) if Instant::now() < deadline => {
                    match timeout_at(deadline, fetcher.latest(source)).await {
                        Ok(result) => result,
                        Err(_) => Err(deadline_error()),
                    }
                }
                Some(_) => Err(deadline_error()),
                None => Err(format!("{}: version_source is required", app.id).into()),
            };
            evaluate(&app, current_installed, latest, current_os.as_deref())
        });
        handles.push((index, handle));
    }

    for (index, handle) in handles {
        match handle.await {
            Ok(row) => rows[index] = Some(row),
            Err(error) => {
                let app = &apps[index];
                rows[index] = Some(CheckRow {
                    app_id: app.id.clone(),
                    app_name: app.name.clone(),
                    logo_url: app.logo_url.clone(),
                    installed: installed[index].as_ref().ok().cloned().flatten(),
                    latest: None,
                    status: CheckStatus::Error,
                    install_mode: app.install_mode,
                    managed_by: None,
                    error: Some(format!("check task failed: {error}")),
                });
            }
        }
    }

    rows.into_iter()
        .map(|row| row.expect("every catalog row is populated"))
        .collect()
}

fn deadline_error() -> Box<dyn std::error::Error + Send + Sync> {
    format!("check deadline of {}s exceeded", check_deadline().as_secs()).into()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalog::{DownloadUrls, InstallerType, ManagedBy, VersionSource};

    fn app() -> App {
        App {
            id: "slack".into(),
            name: "Slack".into(),
            bundle_id: "com.tinyspeck.slackmacgap".into(),
            install_path: "/Applications/Slack.app".into(),
            version_source: Some(VersionSource::FixedUrl {
                url: "https://example.com/Slack-1.2.4.pkg".into(),
            }),
            download_url: DownloadUrls {
                universal: Some("https://example.com/Slack-1.2.4.pkg".into()),
                ..DownloadUrls::default()
            },
            installer_type: InstallerType::Pkg,
            install_mode: InstallMode::Install,
            managed_by: None,
            expected_team_id: "BQR82RBBHL".into(),
            installed_version_key: Default::default(),
            version_command: None,
            sha256: None,
            blocking_processes: Vec::new(),
            min_os: None,
            ..App::default()
        }
    }

    #[test]
    fn marks_an_older_installed_version_as_update() {
        let row = evaluate(&app(), Some("1.2.3".into()), Ok("1.2.4".into()), None);
        assert_eq!(row.status, CheckStatus::Update);
        assert!(row.needs_update());
    }

    #[test]
    fn marks_the_same_version_as_up_to_date() {
        let row = evaluate(&app(), Some("1.2.4".into()), Ok("1.2.4".into()), None);
        assert_eq!(row.status, CheckStatus::UpToDate);
        assert!(!row.needs_update());
    }

    #[test]
    fn does_not_downgrade() {
        let row = evaluate(&app(), Some("2.0.0".into()), Ok("1.2.4".into()), None);
        assert_eq!(row.status, CheckStatus::UpToDate);
    }

    #[test]
    fn marks_a_missing_app_as_not_installed() {
        let row = evaluate(&app(), None, Ok("1.2.4".into()), None);
        assert_eq!(row.status, CheckStatus::NotInstalled);
        assert!(row.needs_update());
        assert_eq!(row.install_mode, InstallMode::Install);
    }

    fn update_only_app() -> App {
        App {
            install_mode: InstallMode::UpdateOnly,
            ..app()
        }
    }

    #[test]
    fn update_only_absent_is_not_installed_and_not_scheduled() {
        let row = evaluate(&update_only_app(), None, Ok("1.2.4".into()), None);
        assert_eq!(row.status, CheckStatus::NotInstalled);
        assert!(!row.needs_update());
        assert!(row.is_update_only_absent());
        assert_eq!(row.install_mode, InstallMode::UpdateOnly);
    }

    #[test]
    fn update_only_present_and_outdated_is_updated() {
        let row = evaluate(
            &update_only_app(),
            Some("1.2.3".into()),
            Ok("1.2.4".into()),
            None,
        );
        assert_eq!(row.status, CheckStatus::Update);
        assert!(row.needs_update());
        assert!(!row.is_update_only_absent());
    }

    #[test]
    fn update_only_present_and_current_is_up_to_date() {
        let row = evaluate(
            &update_only_app(),
            Some("1.2.4".into()),
            Ok("1.2.4".into()),
            None,
        );
        assert_eq!(row.status, CheckStatus::UpToDate);
        assert!(!row.needs_update());
    }

    #[test]
    fn keeps_the_latest_error_on_the_row() {
        let row = evaluate(
            &app(),
            Some("1.2.3".into()),
            Err("https://example.com: HTTP 503".into()),
            None,
        );
        assert_eq!(row.status, CheckStatus::Error);
        assert_eq!(row.error.as_deref(), Some("https://example.com: HTTP 503"));
    }

    #[test]
    fn managed_elsewhere_rows_are_not_scheduled() {
        let mut app = app();
        app.managed_by = Some(ManagedBy::AppStore);
        let row = evaluate(&app, Some("1.2.3".into()), Ok("1.2.4".into()), None);
        assert_eq!(row.status, CheckStatus::ManagedElsewhere);
        assert_eq!(row.managed_by, Some(ManagedBy::AppStore));
        assert!(row.installed.is_some());
        assert!(row.latest.is_none());
        assert!(!row.needs_update());
        assert!(row.is_managed_elsewhere());
    }

    #[test]
    fn blocked_rows_are_not_scheduled() {
        let mut row = evaluate(&app(), Some("1.2.3".into()), Ok("1.2.4".into()), None);
        row.status = CheckStatus::Blocked;
        assert!(!row.needs_update());
        assert!(!row.is_update_only_absent());
    }

    #[tokio::test]
    async fn check_apps_preserves_order_and_managed_rows() {
        let mut fixed = app();
        fixed.id = "fixed".into();
        fixed.version_source = Some(VersionSource::FixedVersion {
            version: "1.2.3".into(),
        });
        let mut managed = app();
        managed.id = "managed".into();
        managed.managed_by = Some(ManagedBy::AppStore);

        let fetcher = Fetcher::new().unwrap();
        let rows = check_apps(&[fixed, managed], &fetcher, |_| Ok(None), None).await;

        assert_eq!(rows.len(), 2);
        assert_eq!(rows[0].app_id, "fixed");
        assert_eq!(rows[0].status, CheckStatus::NotInstalled);
        assert_eq!(rows[1].app_id, "managed");
        assert_eq!(rows[1].status, CheckStatus::ManagedElsewhere);
        assert!(rows[1].latest.is_none());
    }
}

#[cfg(test)]
mod min_os_tests {
    use super::*;
    use crate::catalog::{DownloadUrls, InstallerType, VersionSource};

    fn app(min_os: &str) -> App {
        App {
            id: "slack".into(),
            name: "Slack".into(),
            bundle_id: "com.tinyspeck.slackmacgap".into(),
            install_path: "/Applications/Slack.app".into(),
            version_source: Some(VersionSource::FixedUrl {
                url: "https://example.com/Slack-1.2.4.pkg".into(),
            }),
            download_url: DownloadUrls {
                universal: Some("https://example.com/Slack-1.2.4.pkg".into()),
                ..DownloadUrls::default()
            },
            installer_type: InstallerType::Pkg,
            install_mode: InstallMode::Install,
            managed_by: None,
            expected_team_id: "BQR82RBBHL".into(),
            installed_version_key: Default::default(),
            version_command: None,
            sha256: None,
            blocking_processes: Vec::new(),
            min_os: Some(min_os.into()),
            ..App::default()
        }
    }

    #[test]
    fn an_older_macos_is_unsupported() {
        let row = evaluate(
            &app("15.0"),
            Some("1.2.3".into()),
            Ok("1.2.4".into()),
            Some("14.6"),
        );

        assert_eq!(row.status, CheckStatus::UnsupportedOs);
        assert!(!row.needs_update());
        assert_eq!(row.error.as_deref(), Some("requires macOS 15.0 or later"));
    }

    #[test]
    fn a_supported_macos_is_checked_normally() {
        let row = evaluate(
            &app("15.0"),
            Some("1.2.3".into()),
            Ok("1.2.4".into()),
            Some("15.2"),
        );

        assert_eq!(row.status, CheckStatus::Update);
    }
}
