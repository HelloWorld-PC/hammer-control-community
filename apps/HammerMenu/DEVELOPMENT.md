# Local development

The macOS app is a native SwiftUI menu bar app. The engine and helper are Rust.
There is no Electron or Tauri layer.

- App: `apps/HammerMenu`, Swift 5.9+, SwiftUI + AppKit, macOS 13+
- Engine: `crates/cli`, Rust
- Root helper: `crates/helper`, Rust, runs as a LaunchDaemon
- Prompts: swiftDialog, bundled inside the Hammer Control pkg
- Installer: one signed and notarized macOS pkg

## Run the app from source

Build the engine once:

```sh
cargo build -p hammer-control
```

Point the app at that binary. The app reads
`~/Library/Application Support/hammer-control/report.env`:

```sh
HAMMER_CONTROL_BIN=/Users/you/Development/hammer-control/target/debug/hammer-control
HAMMER_URL=https://app.hammercontrol.com
```

Then run the menu bar app:

```sh
cd apps/HammerMenu
swift build
swift run
```

To see the full interface with sample pending updates, deferrals and doctor
output, launch demo mode:

```sh
swift run HammerMenu --demo
# or from the built app
open "build/Hammer Control Community.app" --args --demo
```

Demo mode never runs the engine. It is for screenshots and layout feedback.

The app has no Dock icon. Look for the Hammer Control icon in the menu bar and
click it. To stop it:

```sh
killall HammerMenu
```

## Debug in Xcode

```sh
cd apps/HammerMenu
xed .
```

1. Select the `HammerMenu` scheme.
2. Run.
3. Set breakpoints in `StatusModel`, `ProcessRunner`, `ContentView`, or any view.
4. Use the Xcode console for Swift and app output.

The app is an accessory app, so it will not appear in the Dock. It prints to the
Xcode console normally.

Useful shell logs:

```sh
log stream --predicate 'process == "HammerMenu"' --level debug
```

Engine logs are under:

```sh
~/Library/Logs/hammer-control
```

## Test deferrals

Build the engine first. Then use a temporary state file so you do not change
your real deferrals:

```sh
mkdir -p /tmp/hc-defer-home/Library/Application\ Support/hammer-control
cat > "/tmp/hc-defer-home/Library/Application Support/hammer-control/state.json" <<'JSON'
{"apps":{"slack":{"app_name":"Slack","installed_version":"4.41.0","latest_version":"4.41.98","deferrals":0}}}
JSON

HOME=/tmp/hc-defer-home target/debug/hammer-control defer --for 4h
HOME=/tmp/hc-defer-home target/debug/hammer-control defer --app slack --for tomorrow
```

The app calls the same command from the Defer menus.

## Test the update manifest

The update checker reads `HAMMER_UPDATE_MANIFEST_URL` in development:

```sh
cd /tmp
python3 -m http.server 8099
```

Create `/tmp/HammerControl-latest.json` with a higher version and a real pkg
URL, then run the app with:

```sh
HAMMER_UPDATE_MANIFEST_URL=http://localhost:8099/HammerControl-latest.json \
  swift run
```

The install step verifies the pkg SHA-256 and signature. To test it end to end,
use a Developer ID signed and notarized pkg. The local ad-hoc pkg is intentionally
rejected by `spctl`.

## Tests

```sh
cd apps/HammerMenu
swift test

cargo test --workspace
```

The Swift tests cover config parsing, status decoding, formatting and process
execution. Add a test here for any non-UI behavior.

## Build the real app bundle

From the repo root:

```sh
UNIVERSAL=1 packaging/build-hammer-control-pkg.sh 0.3.5
open "build/Hammer Control Community.app"
```

The script builds the app, stages the engine, helper, LaunchDaemons, the bundled
swiftDialog copy, signs the app and binaries, and writes one pkg at
`build/HammerControl-Community-0.3.5.pkg`.

If swiftDialog is not installed locally, set `DIALOG_APP` to a `Dialog.app`
bundle. The release workflow downloads a pinned swiftDialog 2.5.6 build.

## Install the one pkg locally

```sh
sudo installer -pkg build/HammerControl-Community-0.3.5.pkg -target /
```

This installs:

- `/Applications/Hammer Control Community.app`
- `/usr/local/bin/hammer-control`
- `/usr/local/libexec/hammer-control-helper`
- the helper LaunchDaemon and engine LaunchAgent
- `/Library/Application Support/Hammer Control/Dialog.app`

The preinstall quits the running menu bar app, and the postinstall opens the new build once for the logged-in user.

To remove everything:

```sh
sudo packaging/uninstall.sh
```

## Common issues

- **The icon is not in the menu bar**: check Activity Monitor for `HammerMenu`.
  It may be in a hidden menu bar section. `killall HammerMenu` and run again.
- **hammer-control not found**: set `HAMMER_CONTROL_BIN` in `report.env` or use Setup
  to choose the binary.
- **Login item does not work**: `SMAppService` requires a signed app bundle in
  `/Applications`. It will fail from `swift run` or an ad-hoc build.
- **Notifications do not appear**: they require the installed app bundle and
  permission in System Settings. `swift run` has no bundle identifier.
- **Two Hammer Control icons**: quit the old `/Applications/HammerMenu.app` and
  use the new `/Applications/Hammer Control Community.app`.

## Feedback loop

1. Pull the latest `hammer-control` main branch.
2. Run `swift run` or the app bundle.
3. Send a screenshot, the exact click path, and any console or engine log lines.
4. For behavior bugs, include the current `status --json` output with secrets
   removed.
