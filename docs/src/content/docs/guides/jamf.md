---
title: Jamf deployment
description: "Build the pkg, load the launchd jobs, deliver the managed profile and collect Extension Attributes."
---

:::note[Using Jamf Now?]
Jamf Now uses **Blueprints** and custom profiles, not Jamf Pro's Configuration Profiles. See [Jamf Now setup](/guides/jamf-now/).
:::


This page covers the packaging path: pkg layout, launchd jobs, the managed profile, Extension Attributes and signing.

## Build the pkg

Run from the repo root on a Mac:

```sh
cargo build --release -p hammer-control -p hammer-control-helper
UNIVERSAL=1 packaging/fetch-pq-doctor.sh
UNIVERSAL=1 packaging/build-hammer-control-pkg.sh 0.4.11
```

`packaging/fetch-pq-doctor.sh` downloads the pinned pq-doctor macOS releases,
verifies both SHA-256 checksums and combines them into one universal binary at
`build/pq-doctor-universal`. Pass `PQ_DOCTOR_BIN=/path/to/pq-doctor` to use a
local build instead.

The script produces one `HammerControl-Community-0.4.11.pkg` with:

| Path on the Mac | What |
| --- | --- |
| `/Applications/Hammer Control Community.app` | The Community menu bar app |
| `/usr/local/bin/hammer-control-community` | The CLI and agent |
| `/usr/local/libexec/hammer-control-community/hammer-control` | The engine and agent binary |
| `/usr/local/libexec/hammer-control-community/hammer-control-helper` | The root helper |
| `/usr/local/libexec/hammer-control-community/pq-doctor` | Bundled universal pq-doctor 0.29.0 |
| `/Library/LaunchDaemons/com.helloworldpc.hammer-control.community.helper.plist` | Helper daemon, `RunAtLoad` |
| `/Library/LaunchAgents/com.helloworldpc.hammer-control.community.agent.plist` | Per-user `run` agent, at login and every 4 hours |
| `/Library/LaunchAgents/com.helloworldpc.hammer-control.community.report.plist` | Per-user reporting agent |
| `/Library/LaunchAgents/com.helloworldpc.hammer-control.community.pq-report.plist` | Per-user post-quantum reporting agent |
| `/usr/local/libexec/hammer-control-community/pq-doctor` | Bundled pq-doctor binary used by `pq-report` and `pq-attest` |
| `/Library/Application Support/Hammer Control Community/Dialog.app` | Private, signed swiftDialog used by prompts |

Add `FLAVOR=enterprise` for the Enterprise build. It uses the same paths with
`enterprise` in place of `community` and installs `Hammer Control Enterprise.app`.

The engine-only `packaging/build-pkg.sh` path remains for a headless Mac or a
policy that must not install the menu bar app.

The pkg postinstall loads the helper with `launchctl bootstrap system`. The agent is loaded by launchd at the next login; if the user is already logged in, bootstrap it for that session with:

```sh
launchctl bootstrap gui/$(id -u) /Library/LaunchAgents/com.helloworldpc.hammer-control.community.agent.plist
```

The pkg does not install a catalog. A release build refuses an unsigned TOML directory, so set `catalog_url` in the profile or pass `--catalog` to a signed manifest.

## Managed profile

Domain: `com.helloworldpc.hammer-control.community`, read from `/Library/Managed Preferences/com.helloworldpc.hammer-control.community.plist`. Enterprise uses `com.helloworldpc.hammer-control.enterprise`.

The profile carries the policy, the allowed apps and the catalog URL. The full key list is in [Managed profile](/guides/profile/).

## `status --json`

The agent writes `~/Library/Application Support/hammer-control-community/state.json`; `status --json` reads it without network access. The shape is documented in [Status JSON](/reference/status-json/).

```json
{
  "engine_version": "0.4.11",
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
packaging/build-hammer-control-pkg.sh 0.4.11
```

The script signs the app, engine and helper, calls `productsign`, submits with
`notarytool --wait` and staples the result. The release workflow builds and
notarizes `HammerControl-Community.pkg` on every tagged release.

## Upgrade

The pkg is an in-place upgrade. It replaces the binaries and plists, and the postinstall boots the helper out before bootstrapping it again, so there is no double-load. State and logs are untouched.

1. Build and sign the new pkg.
2. Upload it to Jamf and point the policy at the new version.
3. Run the policy on a test Mac.
4. Confirm the version, the daemon and the preserved deferrals:

```sh
/usr/local/bin/hammer-control-community --version
launchctl print system/com.helloworldpc.hammer-control.community.helper
/usr/local/bin/hammer-control-community status --json
```

## Uninstall

`packaging/uninstall.sh` returns a Mac to its pre-install state. It must run as root; `--dry-run` works without root.

```sh
sudo packaging/uninstall.sh --edition community --dry-run
sudo packaging/uninstall.sh --edition community
sudo packaging/uninstall.sh --edition community --keep-state --keep-logs --keep-profile
```

It boots out the helper daemon and the console user's agents, removes the edition binary, helper, app and launchd plists, and removes the console user's state and logs unless the matching `--keep-*` flag is set.

| Data | Default | Keep with |
| --- | --- | --- |
| `~/Library/Application Support/hammer-control-community/` | removed | `--keep-state` |
| `~/Library/Logs/hammer-control-community/` | removed | `--keep-logs` |
| `/Library/Managed Preferences/com.helloworldpc.hammer-control.enterprise.plist` | removed (Enterprise profile only) | `--keep-profile` |

For a Jamf uninstall policy, upload the script and run it from **Files and Processes > Execute Command** as root. If the profile is still scoped to the Mac, Jamf delivers it again; remove it from the configuration profile scope separately.

The script removes user data for the user at the console. If nobody is logged in it cannot resolve a home directory and leaves state and logs in place; log in as the user and run it again, or remove those directories manually.

## Trying it from Jamf Pro

1. Upload the signed pkg under **Settings > Computer management > Packages**.
2. Create a policy that installs it, scoped to a test group.
3. Deliver the profile in the same policy or a separate configuration profile.
4. Add a second policy with **Files and Processes > Execute Command**: `/usr/local/bin/hammer-control-community status --json`.
5. Check the EA values after an inventory update.

## Known limits

- The profile is read from the managed preferences path; local `defaults write` testing is not supported.
- The Extension Attribute scripts default to the Enterprise CLI path and fall back to the Community CLI. Set `HAMMER_CONTROL_BIN` to force a specific binary.

## Next

- [Managed profile](/guides/profile/) for every key.
- [Status JSON](/reference/status-json/) for the EA shape.
- [Troubleshooting](/troubleshooting/) when the helper or EA is empty.
