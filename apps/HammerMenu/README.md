# Hammer Control menu bar app

The native menu bar app for the open patch engine. It reads
`hammer-control status --json`, shows the fleet state and runs updates without a
terminal.

The app ships as **Hammer Control**. The executable and package stay
`HammerMenu` so existing packaging and login items keep working.

## Which persona?

The same app runs in every persona. The profile changes what it can see:

- **Local Mac**: one Mac, no account, no control plane. The app uses the signed
  public catalog and keeps status local.
- **Pilot and Fleet**: a control plane URL and an ingest token in the managed
  profile. The app shows **Last report**, policy state and updates.
- **Private deployment**: the control plane runs inside the customer perimeter.
  The app is the same; the profile points at the private control plane.

See the [persona guide](https://hammercontrol.com/docs/personas/overview/)
and the [capability matrix](https://hammercontrol.com/docs/personas/capabilities/).

## Install

Download and install one `HammerControl-Community.pkg`. It writes the menu bar app, the
Rust engine, the root helper, the LaunchDaemons and the bundled swiftDialog copy
in one pass. The app opens in the menu bar; no engine path or second package is
needed.

To preview the full interface with sample data, launch with `--demo`:

```sh
open "/Applications/Hammer Control Community.app" --args --demo
```

For development you need macOS 13 or newer and Swift 5.9+.

## What it does

- **Overview**: fleet state, pending updates, deferrals, next check, catalog
  identity, managed apps and the last run.
- **Updates**: every pending app with installed and approved versions,
  deferrals and a filter.
- **Activity**: recent runs and per-app history.
- **Setup**: detects or locates `hammer-control` on first launch instead of
  failing silently.
- **Settings**: engine path validation, control plane URL, login item,
  notifications, logs and diagnostics.
- **About**: version, documentation, source, privacy and support.

The menu bar icon is a template image and shows a small badge when updates are
ready. The app refreshes while the menu is open and notifies on new updates or a
finished run when notifications are enabled.

## Build and test

```sh
cd apps/HammerMenu
swift build
swift test
swift build -c release
.build/release/HammerMenu
```

To build the signed `.app` and pkg:

```sh
CODESIGN_IDENTITY='Developer ID Application: HelloWorld P.C. (PU4229499S)' \
INSTALLER_IDENTITY='Developer ID Installer: HelloWorld P.C. (PU4229499S)' \
NOTARY_PROFILE=hammer-control-notary \
UNIVERSAL=1 \
../../packaging/build-hammer-control-pkg.sh 0.4.11
```

The script writes `build/HammerControl-Community-<version>.pkg` with the app icon and
`LSUIElement` set. The release workflow builds and notarizes it when
`HAMMER_CONTROL_PKG_SIGNING=true`.

The app registers as a login item only when the person turns it on in Settings.
It no longer registers itself on first launch.

## Configuration

The app reads `~/Library/Application Support/hammer-control-community/report.env` (Enterprise uses `hammer-control-enterprise`):

```sh
HAMMER_CONTROL_BIN=/usr/local/bin/hammer-control-community
HAMMER_URL=https://app.hammercontrol.com
```

Settings edit the same file and preserve comments and unrelated keys.

## Updates and versioning

The app, engine, helper and pkg share one semantic version. The build script
refuses to package a mismatched engine.

The app checks the `HammerControl-latest.json` release manifest at launch and
at most once every 24 hours. Automatic checks can be turned off. A manual check
always runs.

When an update is available, the app downloads the pkg, verifies its SHA-256
and notarized signature, then opens Installer for the administrator prompt. It
never installs silently. See [Versioning and releases](https://helloworld-pc.github.io/hammer-control-community/reference/versioning/).

## Privacy

Status and update runs stay local. The Dashboard action opens the configured
control plane URL in the browser. Update checks contact GitHub and can be turned
off in Settings.

## Layout

- `Sources/HammerMenuCore`: config, status models, process runner and formatting
- `Sources/HammerMenu`: SwiftUI views, menu bar app and status model
- `Tests/HammerMenuCoreTests`: config, status decoding, formatting and process tests
- `Resources`: app icon
- `scripts/make-icon.swift <output> <community|enterprise>`: reproducible edition-specific icon renderer
