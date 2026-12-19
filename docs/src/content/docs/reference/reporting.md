---
title: Reporting contract
description: How a fleet reporter receives device identity, collection metadata and the full status snapshot.
---

# Reporting contract

The open build keeps the small per-app [`Reporter`](#the-app-reporter) trait. A control plane needs more: the whole status snapshot and enough identity to attribute it to a device. That is the optional `FleetReporter` extension point.

## The app reporter

`Reporter` receives one `Report` for one app:

```rust
pub trait Reporter {
    fn report(&self, report: &Report) -> Result<()>;
}
```

`NoopReporter` keeps a single Mac working with no control plane.

## Fleet reports

```rust
pub trait FleetReporter {
    fn report_status(&self, report: &FleetReport) -> Result<()>;
}
```

`FleetReport` bundles:

- `ReportContext` — report ID, collected-at time and `AssetIdentity`
- `StatusReport` — pending updates, deferrals, managed apps, app history and recent runs

`NoopFleetReporter` discards the report for builds that do not need a fleet. `hammer-control report` builds the envelope directly and uses the managed profile.

### Asset identity

```rust
pub struct AssetIdentity {
    pub machine_id: String,   // sha256:<hex>, never the raw serial
    pub hostname: String,
    pub os: String,           // e.g. "macOS 15.2"
    pub serial: Option<String>,
    pub model: Option<String>,
    pub model_detail: Option<String>,     // e.g. "14-inch, 2021"
    pub model_identifier: Option<String>, // e.g. "MacBookPro18,3"
    pub chip: Option<String>,             // e.g. "Apple M1 Pro"
    pub memory: Option<String>,           // e.g. "16 GB"
    pub startup_disk: Option<String>,     // e.g. "Macintosh HD"
}
```

`hash_machine_id` hashes a hardware identifier with SHA-256. The raw serial or hardware UUID never leaves the Mac in `machine_id`.

On macOS, `hammer-control-macos::machine_identity()` reads the platform serial, hostname and OS version and returns an `AssetIdentity`. It falls back to `system_profiler` when `ioreg` does not expose the serial.

### Report context

```rust
pub struct ReportContext {
    pub report_id: String,    // UUIDv4
    pub collected_at: String, // RFC 3339, UTC
    pub asset: AssetIdentity,
}
```

`ReportContext::new(asset)` creates a fresh report ID and the current time. Reuse the same context when retrying a collection so ingestion stays idempotent:

```rust
let context = ReportContext::new(identity);
// Retry the same collection with the same context.report_id.
```

`ReportContext::at(asset, collected_at)` is useful when the collector has its own timestamp. `with_report_id` keeps an existing ID.

## Hammer Control envelope

A `patch-pro` reporter can build the ingestion envelope without re-deriving host identity:

```json
{
  "report_id": "0190d3d2-4a0e-4f2a-9f4e-6a1f5a8b9c10",
  "module": "patch",
  "asset": {
    "machine_id": "sha256:…",
    "hostname": "mac-01",
    "os": "macOS 15.2",
    "serial": "C02…",
    "model": "MacBook Pro",
    "model_detail": "14-inch, 2021",
    "model_identifier": "MacBookPro18,3",
    "chip": "Apple M1 Pro",
    "memory": "16 GB",
    "startup_disk": "Macintosh HD"
  },
  "collected_at": "2026-12-11T15:00:00Z",
  "schema": "patch-status/v1",
  "payload": {
    "engine_version": "0.4.11",
    "pending_count": 2,
    "pending_updates": []
  }
}
```

The control plane deduplicates on `(organization, module, report_id)`.

## Privacy

`hammer-control report` builds the envelope and posts it to
`<control_plane_url>/v1/ingest/patch` with the profile's `ingest_token`.
`hammer-control report --dry-run` prints the envelope without sending it. The
report agent runs at login and every four hours when the profile configures a
control plane.

The context deliberately contains no user name, home directory, file path,
installed-app inventory or file contents. `machine_id` is a hash. The optional
`serial` is sent for asset matching and is never used as the machine ID. The
status payload is the same data already exposed by `status --json`.

If no `control_plane_url` or `ingest_token` is present, the report command does
nothing and exits successfully. The agent can run on every Mac without
reporting errors.
