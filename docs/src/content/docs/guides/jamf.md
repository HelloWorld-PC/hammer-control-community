---
title: Jamf deployment
description: "Build the pkg, load the launchd jobs, deliver the managed profile and collect Extension Attributes."
---

:::note[Using Jamf Now?]
Jamf Now uses **Blueprints** and custom profiles, not Jamf Pro's Configuration Profiles. See [Jamf Now setup](/hammer-control/guides/jamf-now/).
:::


This page covers the packaging path: pkg layout, launchd jobs, the managed profile, Extension Attributes and signing.

## Build the pkg

Run from the repo root on a Mac:

```sh
cargo build --release -p hammer-control -p hammer-control-helper
UNIVERSAL=1 packaging/build-hammer-control-pkg.sh 0.3.7
```

The script produces one `HammerControl-0.3.7.pkg` with:

| Path on the Mac | What |
| --- | --- |
| `/Applications/Hammer Control Community.app` | The Community menu bar app |
| `/Applications/Hammer Control Enterprise.app` | The Enterprise app |
| `/usr/local/bin/hammer-control` | The CLI and agent |
| `/usr/local/libexec/hammer-control-helper` | The root helper |
| `/Library/LaunchDaemons/com.helloworldpc.hammer-control.helper.plist` | Helper daemon, `RunAtLoad` |
| `/Library/LaunchAgents/com.helloworldpc.hammer-control.agent.plist` | Per-user `run` agent, at login and every 4 hours |
| `/Library/Application Support/Hammer Control/Dialog.app` | Private, signed swiftDialog used by prompts |

The engine-only `packaging/build-pkg.sh` path remains for a headless Mac or a
policy that must not install the menu bar app.

The pkg postinstall loads the helper with `launchctl bootstrap system`. The agent is loaded by launchd at the next login; if the user is already logged in, bootstrap it for that session with:

```sh
launchctl bootstrap gui/$(id -u) /Library/LaunchAgents/com.helloworldpc.hammer-control.agent.plist
```

The pkg does not install a catalog. A release build refuses an unsigned TOML directory, so set `catalog_url` in the profile or pass `--catalog` to a signed manifest.

## Managed profile

Domain: `com.helloworldpc.hammer-control`, read from `/Library/Managed Preferences/com.helloworldpc.hammer-control.plist`.

The profile carries the policy, the allowed apps and the catalog URL. The full key list is in [Managed profile](/hammer-control/guides/profile/).

## `status --json`

The agent writes `~/Library/Application Support/hammer-control/state.json`; `status --json` reads it without network access. The shape is documented in [Status JSON](/hammer-control/reference/status-json/).

```json
{
  "engine_version": "0.3.7",
  "last_run": 1700000000,
  "pending_updates": [
    {
      "app": "Slack",
      "app_id": "slack",
      "installed_version": "4.53.292",
      "latest_version": "4.53.304",
      "deferrals_left": 2,
      "defer_until": null
    }
  ],
  "pending_count": 1,
  "deferrals_left": 2,
  "last_error": null
}
```

## Extension Attributes

The scripts in `packaging/ea/` call `status --json` and extract one field:

| Script | EA value |
| --- | --- |
| `version.sh` | Engine version |
| `last-run.sh` | Last run Unix time, or `never` |
| `pending.sh` | Number of pending updates |
| `deferrals.sh` | Fewest deferrals left across pending updates |
| `last-error.sh` | Last run error, or `none` |

Upload each script as a Jamf Computer Extension Attribute. They use `/usr/bin/plutil`, which is present on macOS, and fall back to a stable value when the agent has not run yet.

## Signing and notarization

Set the identity and notary profile when building the pkg:

```sh
CODESIGN_IDENTITY="Developer ID Application: <Your Org> (<TEAMID>)" \
INSTALLER_IDENTITY="Developer ID Installer: <Your Org> (<TEAMID>)" \
NOTARY_PROFILE=<keychain-profile> \
UNIVERSAL=1 \
packaging/build-hammer-control-pkg.sh 0.3.7
```

The script signs the app, engine and helper, calls `productsign`, submits with
`notarytool --wait` and staples the result. The release workflow builds and
notarizes `HammerControl.pkg` on every tagged release.

## Upgrade

The pkg is an in-place upgrade. It replaces the binaries and plists, and the postinstall boots the helper out before bootstrapping it again, so there is no double-load. State and logs are untouched.

1. Build and sign the new pkg.
2. Upload it to Jamf and point the policy at the new version.
3. Run the policy on a test Mac.
4. Confirm the version, the daemon and the preserved deferrals:

```sh
/usr/local/bin/hammer-control --version
launchctl print system/com.helloworldpc.hammer-control.helper
/usr/local/bin/hammer-control status --json
```

## Uninstall

`packaging/uninstall.sh` returns a Mac to its pre-install state. It must run as root; `--dry-run` works without root.

```sh
sudo packaging/uninstall.sh --dry-run
sudo packaging/uninstall.sh
sudo packaging/uninstall.sh --keep-state --keep-logs --keep-profile
```

It boots out the helper daemon and the console user's agent, removes `/usr/local/bin/hammer-control`, `/usr/local/libexec/hammer-control-helper` and both plists, and removes the console user's state, logs and the local managed profile unless the matching `--keep-*` flag is set.

| Data | Default | Keep with |
| --- | --- | --- |
| `~/Library/Application Support/hammer-control/` | removed | `--keep-state` |
| `~/Library/Logs/hammer-control/` | removed | `--keep-logs` |
| `/Library/Managed Preferences/com.helloworldpc.hammer-control.plist` | removed | `--keep-profile` |

For a Jamf uninstall policy, upload the script and run it from **Files and Processes > Execute Command** as root. If the profile is still scoped to the Mac, Jamf delivers it again; remove it from the configuration profile scope separately.

The script removes user data for the user at the console. If nobody is logged in it cannot resolve a home directory and leaves state and logs in place; log in as the user and run it again, or remove those directories manually.

## Trying it from Jamf Pro

1. Upload the signed pkg under **Settings > Computer management > Packages**.
2. Create a policy that installs it, scoped to a test group.
3. Deliver the profile in the same policy or a separate configuration profile.
4. Add a second policy with **Files and Processes > Execute Command**: `/usr/local/bin/hammer-control status --json`.
5. Check the EA values after an inventory update.

## Known limits

- The root helper still needs the `#16` real `sudo` end-to-end validation before a production fleet trusts the install path.
- The profile is read from the managed preferences path; local `defaults write` testing is not supported.
- Per-app outcomes are in `status --json` (`app_history`); file logging is not implemented yet.
- The two-Mac Jamf pilot (`#21`) and the 48-hour unattended run are still open.

## Next

- [Managed profile](/hammer-control/guides/profile/) for every key.
- [Status JSON](/hammer-control/reference/status-json/) for the EA shape.
- [Troubleshooting](/hammer-control/troubleshooting/) when the helper or EA is empty.
