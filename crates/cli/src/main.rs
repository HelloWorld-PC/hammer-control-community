#[cfg(target_os = "macos")]
mod actions_cmd;
mod catalog_cmd;
mod catalog_load;
mod catalog_report;
mod check_cmd;
mod doctor_cmd;
mod install_cmd;
mod license_cmd;
mod logging;
mod os;
#[cfg(target_os = "macos")]
mod pq_attest_cmd;
mod pq_cmd;
#[cfg(target_os = "macos")]
mod pq_report_cmd;
#[cfg(target_os = "macos")]
mod profile;
mod report_cmd;
#[cfg(target_os = "macos")]
mod resolve;
mod run_cmd;
#[cfg(target_os = "macos")]
mod schedule;
mod snapshots;
#[cfg(target_os = "macos")]
mod status_cmd;

use clap::{Parser, Subcommand, ValueEnum};
use hammer_control_core::Result;

#[derive(Debug, Clone, Copy, ValueEnum)]
enum DeferWhen {
    #[value(name = "1h")]
    Hour,
    #[value(name = "4h")]
    FourHours,
    #[value(name = "tomorrow")]
    Tomorrow,
}

impl From<DeferWhen> for hammer_control_core::DeferChoice {
    fn from(value: DeferWhen) -> Self {
        match value {
            DeferWhen::Hour => Self::Hour,
            DeferWhen::FourHours => Self::FourHours,
            DeferWhen::Tomorrow => Self::Tomorrow,
        }
    }
}

#[derive(Parser)]
#[command(version, about)]
struct Cli {
    /// Catalog directory, signed manifest file, or URL
    #[arg(long, global = true, value_name = "PATH|URL")]
    catalog: Option<String>,

    /// Look for apps under ~/Applications instead of /Applications
    #[arg(long, global = true)]
    user_mode: bool,

    /// Show what would happen without changing anything
    #[arg(long, global = true)]
    dry_run: bool,

    /// Verbose logging
    #[arg(long, global = true)]
    verbose: bool,

    /// ML-DSA-65 public key for signed catalogs when the build has no embedded key
    #[arg(long, global = true, value_name = "PATH")]
    catalog_key: Option<std::path::PathBuf>,

    #[command(subcommand)]
    command: Command,
}

#[derive(Subcommand)]
enum Command {
    /// Check installed apps against the latest catalog versions
    Check {
        /// Print the rows as JSON
        #[arg(long)]
        json: bool,
    },
    /// Show what run would do without prompting or installing
    Plan {
        /// Only consider this app id or name; repeatable
        #[arg(long = "app", value_name = "ID")]
        app: Vec<String>,
        /// Print the plan as JSON
        #[arg(long)]
        json: bool,
    },
    /// Prompt for and install all pending updates
    Run {
        /// Ignore the managed check interval and check now
        #[arg(long)]
        force: bool,
        /// Only consider this app id or name; repeatable
        #[arg(long = "app", value_name = "ID")]
        app: Vec<String>,
    },
    /// Report the last run as JSON for Jamf Extension Attributes
    Status {
        /// Print the protocol JSON
        #[arg(long)]
        json: bool,
    },
    /// Diagnose the engine, helper, catalog, dialog and profile
    Doctor {
        /// Print the diagnostics as JSON
        #[arg(long)]
        json: bool,
    },
    /// Install one app from the catalog
    Install {
        /// App id or name
        app: String,
    },
    /// Defer pending updates without prompting
    Defer {
        /// Only defer this app id or name; repeatable
        #[arg(long = "app", value_name = "ID")]
        app: Vec<String>,
        /// How long to defer
        #[arg(long = "for", value_enum)]
        when: DeferWhen,
    },
    /// Report the local status to the configured Hammer Control organization
    Report {
        /// Send even when the configured interval has not elapsed
        #[arg(long)]
        force: bool,
    },
    /// Push a pq-doctor post-quantum report to the control plane
    PqReport {
        #[arg(long)]
        force: bool,
    },
    /// Sign and upload a pq-doctor readiness attestation for this Mac
    PqAttest {
        /// How many days the attestation is valid
        #[arg(long, default_value_t = 90, value_parser = clap::value_parser!(u16).range(1..=3650))]
        valid_days: u16,
        /// Optional verifier challenge nonce
        #[arg(long)]
        nonce: Option<String>,
        /// Subject asset name; defaults to this Mac's hostname
        #[arg(long)]
        asset: Option<String>,
        /// Supplier label
        #[arg(long)]
        supplier: Option<String>,
        /// Owner label
        #[arg(long)]
        owner: Option<String>,
        /// Environment label
        #[arg(long)]
        environment: Option<String>,
        /// Also probe an endpoint; repeatable
        #[arg(long = "target", value_name = "TARGET")]
        targets: Vec<String>,
        /// Output attestation pack; defaults to pq-attestation.zip in the state directory
        #[arg(long, value_name = "FILE")]
        output: Option<std::path::PathBuf>,
    },
    /// Verify an enterprise license signature with ML-DSA-65
    LicenseVerify {
        /// Signed payload string, exactly as the issuer built it
        #[arg(long)]
        payload: String,
        /// Base64 ML-DSA-65 signature
        #[arg(long)]
        signature: String,
        /// ML-DSA-65 public key, hex
        #[arg(long, value_name = "HEX")]
        key: String,
    },
    /// Post-quantum signing: keys, sign, verify
    Pq {
        #[command(subcommand)]
        command: pq_cmd::PqCommand,
    },
    /// Catalog maintenance: keys, build, verify
    Catalog {
        #[command(subcommand)]
        command: catalog_cmd::CatalogCommand,
    },
}

#[tokio::main]
async fn main() {
    let cli = Cli::parse();
    logging::init(cli.verbose);
    tracing::info!(
        version = env!("CARGO_PKG_VERSION"),
        "hammer-control starting"
    );

    if let Err(error) = run(cli).await {
        eprintln!("error: {error}");
        std::process::exit(1);
    }
}

async fn run(cli: Cli) -> Result<()> {
    let catalog_key = cli.catalog_key.as_deref();
    match cli.command {
        Command::Check { json } => {
            if cli.dry_run {
                tracing::debug!("dry run: check is read-only");
            }

            check_cmd::run(
                cli.catalog.as_deref().unwrap_or("catalog"),
                cli.user_mode,
                catalog_key,
                json,
            )
            .await
        }
        Command::Install { app } => {
            install_cmd::run(
                cli.catalog.as_deref().unwrap_or("catalog"),
                &app,
                cli.user_mode,
                cli.dry_run,
                catalog_key,
            )
            .await
        }
        Command::Defer { app, when } => {
            #[cfg(target_os = "macos")]
            {
                run_cmd::defer(&app, when.into(), cli.dry_run)
            }
            #[cfg(not(target_os = "macos"))]
            {
                let _ = (app, when);
                Err("defer is macOS-only".into())
            }
        }
        Command::Report { force } => report_cmd::run(cli.dry_run, force).await,
        Command::PqReport { force } => {
            #[cfg(target_os = "macos")]
            {
                pq_report_cmd::run(cli.dry_run, force)
            }
            #[cfg(not(target_os = "macos"))]
            {
                let _ = force;
                Err("pq-report is macOS-only".into())
            }
        }
        Command::PqAttest {
            valid_days,
            nonce,
            asset,
            supplier,
            owner,
            environment,
            targets,
            output,
        } => {
            #[cfg(target_os = "macos")]
            {
                pq_attest_cmd::run(
                    pq_attest_cmd::Options {
                        valid_days,
                        nonce,
                        asset,
                        supplier,
                        owner,
                        environment,
                        targets,
                        output,
                    },
                    cli.dry_run,
                )
            }
            #[cfg(not(target_os = "macos"))]
            {
                let _ = (
                    valid_days,
                    nonce,
                    asset,
                    supplier,
                    owner,
                    environment,
                    targets,
                    output,
                );
                Err("pq-attest is macOS-only".into())
            }
        }
        Command::Plan { app, json } => {
            run_cmd::plan(
                cli.catalog.as_deref(),
                cli.user_mode,
                catalog_key,
                &app,
                json,
            )
            .await
        }
        Command::Run { force, app } => {
            run_cmd::run(
                cli.catalog.as_deref(),
                cli.user_mode,
                cli.dry_run,
                force,
                catalog_key,
                &app,
                false,
            )
            .await
        }
        Command::Status { json } => {
            #[cfg(target_os = "macos")]
            {
                status_cmd::run(json)
            }
            #[cfg(not(target_os = "macos"))]
            {
                let _ = json;
                Err("status is macOS-only".into())
            }
        }
        Command::LicenseVerify {
            payload,
            signature,
            key,
        } => license_cmd::verify(&payload, &signature, &key),
        Command::Pq { command } => pq_cmd::run(command),
        Command::Catalog { command } => {
            catalog_cmd::run(command, cli.catalog.as_deref(), catalog_key).await
        }
        Command::Doctor { json } => {
            let healthy =
                doctor_cmd::run(cli.catalog.as_deref(), cli.user_mode, catalog_key, json).await?;
            if !healthy {
                std::process::exit(1);
            }
            Ok(())
        }
    }
}
