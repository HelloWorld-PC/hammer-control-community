# Hammer Control menu bar app

The native menu bar app for the open patch engine. It reads
`patch-engine status --json`, shows the fleet state and runs updates without a
terminal.

The app ships as **Hammer Control**. The executable and package stay
`HammerMenu` so existing packaging and login items keep working.

## Install

Download and install one `HammerControl.pkg`. It writes the menu bar app, the
Rust engine, the root helper, the LaunchDaemons and the bundled swiftDialog copy
in one pass. The app opens in the menu bar; no engine path or second package is
needed.

For development you need macOS 13 or newer and Swift 5.9+.

## What it does

- **Overview**: fleet state, pending updates, deferrals, next check, catalog
  identity, managed apps and the last run.
- **Updates**: every pending app with installed and approved versions,
  deferrals and a filter.
- **Activity**: recent runs and per-app history.
- **Setup**: detects or locates `patch-engine` on first launch instead of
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
NOTARY_PROFILE=patch-engine-notary \
UNIVERSAL=1 \
../../packaging/build-hammer-control-pkg.sh 0.2.5
```

The script writes `build/HammerControl-<version>.pkg` with the app icon and
`LSUIElement` set. The release workflow builds and notarizes it when
`PATCH_ENGINE_PKG_SIGNING=true`.

The app registers as a login item only when the person turns it on in Settings.
It no longer registers itself on first launch.

## Configuration

The app reads `~/Library/Application Support/hammer-control/report.env`:

```sh
PATCH_ENGINE_BIN=/usr/local/bin/patch-engine
HAMMER_URL=https://app.hammercontrol.com
```

Settings edit the same file and preserve comments and unrelated keys.

## Privacy

The app makes no network requests for status or updates. Everything is read
from the local engine. Only the Dashboard action opens the configured control
plane URL in the browser.

## Layout

- `Sources/HammerMenuCore`: config, status models, process runner and formatting
- `Sources/HammerMenu`: SwiftUI views, menu bar app and status model
- `Tests/HammerMenuCoreTests`: config, status decoding, formatting and process tests
- `Resources`: app icon
- `scripts/make-icon.swift`: reproducible icon renderer
