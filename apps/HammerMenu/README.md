# Hammer Control menu bar app

The menu bar app for the end user. It reads `patch-engine status --json` and
offers the actions a person needs without opening a terminal.

The app ships as **Hammer Control**. The executable and package stay
`HammerMenu` so existing packaging and login items keep working.

## Requirements

- macOS 13 or newer
- Swift 5.9+
- `patch-engine` installed (default `/usr/local/bin/patch-engine`)

## Build

```sh
cd apps/HammerMenu
swift build -c release
.build/release/HammerMenu
```

To build the signed `.app` and pkg:

```sh
CODESIGN_IDENTITY='Developer ID Application: HelloWorld P.C. (PU4229499S)' \
INSTALLER_IDENTITY='Developer ID Installer: HelloWorld P.C. (PU4229499S)' \
NOTARY_PROFILE=patch-engine-notary \
../../packaging/build-menu-pkg.sh 0.2.2
```

The script writes `build/HammerMenu-<version>.pkg`. The release workflow builds
and notarizes it when `PATCH_ENGINE_PKG_SIGNING=true`.

The app registers itself as a login item when it runs from an `.app` bundle.

## Configuration

The app reads `~/Library/Application Support/hammer-control/report.env`:

```sh
PATCH_ENGINE_BIN=/usr/local/bin/patch-engine
HAMMER_URL=https://app.hammercontrol.com
```

`HAMMER_URL` is used for the dashboard action. It defaults to the hosted control
plane. The app makes no network requests of its own.

Settings inside the app edit the same file and can toggle the login item.

## Views

- **Overview**: current state, pending count, deferrals, next updates and the
  last run.
- **Updates**: every pending app with installed and approved versions.
- **Activity**: recent runs with outcome, installed and failed counts.
- **Settings**: engine path, control plane URL, login item and the config folder.
- **About**: version, copyright, docs, privacy and source links.

The menu has Open Hammer Control, Run update, Refresh, Open logs, Copy
diagnostics, Settings, About and Quit.

## Actions

- **Run update** runs `patch-engine run` and refreshes afterwards.
- **Dashboard** opens the configured control plane.
- **Refresh** re-reads the local status.
- **Logs** opens `~/Library/Logs/hammer-control`.

Pending updates show the installed and latest version plus remaining
deferrals. The footer shows the app version and copyright.
