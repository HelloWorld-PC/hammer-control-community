---
title: Environment variables
description: "Every build-time, runtime, helper and packaging environment variable hammer-control reads."
---

## Build time

| Variable | Used by | Effect |
| --- | --- | --- |
| `HAMMER_CONTROL_PQ_PUBKEY` | `hammer-control` build | Public key(s) embedded in the binary. Accepts one or more hex keys separated by commas or newlines |
| `HAMMER_CONTROL_TEAM_ID` | `hammer-control-helper` build | The Team ID the release helper requires from its peer |

A release build fails if `HAMMER_CONTROL_PQ_PUBKEY` is unset. `scripts/release-build.sh` refuses to build when the value includes the committed development key.

## Runtime

| Variable | Used by | Effect |
| --- | --- | --- |
| `HOME` | `--user-mode` | Required for user-mode installs; the command fails closed without it |
| `HAMMER_CONTROL_LOG_DIR` | file logging | Override the log directory (macOS default `~/Library/Logs/hammer-control-<edition>/`) |
| `HAMMER_CONTROL_EDITION` | engine and helper | `community` or `enterprise`; the launch agents set it. Manual runs fall back to the executable path |
| `HAMMER_CONTROL_CATALOG_PQ_KEY` | `scripts/resign-catalog.sh` | Overrides the development ML-DSA seed path |
| `CATALOG_PQ_KEY` | catalog refresh workflow | The ML-DSA seed used to sign the refreshed catalog (a repository secret) |
| `CATALOG_REFRESH_TOKEN` | catalog refresh workflow | Optional token for pushing the refresh branch; falls back to `GITHUB_TOKEN` |

## Helper

| Variable | Default | Effect |
| --- | --- | --- |
| `HAMMER_CONTROL_HELPER_SOCKET` | `/var/run/hammer-control-<edition>/helper.sock` | Unix socket path |
| `HAMMER_CONTROL_HELPER_STAGING` | `/var/run/hammer-control-<edition>/staging/` | Root-owned staging directory |
| `HAMMER_CONTROL_HELPER_LOG` | `/var/log/hammer-control-<edition>-helper.log` | Helper request log |
| `HAMMER_CONTROL_CATALOG_KEY_FILE` | `/Library/Application Support/Hammer Control <Edition>/catalog.pq.pub` | Root-owned environment catalog key written on enrollment |

The helper reads these at startup. Changing them requires restarting the daemon.

## Dialog selection

| Variable | Effect |
| --- | --- |
| `HAMMER_CONTROL_DIALOG` | Use a specific swiftDialog binary instead of `/usr/local/bin/dialog` |

This works in release builds. The unified Hammer Control installer uses it to
point at the private, signed swiftDialog copy it ships.

## Debug and test overrides

These are compiled out of release builds.

| Variable | Effect |
| --- | --- |
| `HAMMER_CONTROL_NOW_UNIX` | Treat this Unix timestamp as the local clock |
| `HAMMER_CONTROL_COUNTDOWN_SECONDS` | Shorten the countdown dialog timer |

## Packaging

| Variable | Effect |
| --- | --- |
| `HAMMER_CONTROL_INSTALLER_IDENTITY` | Developer ID Installer identity for `productsign` |
| `HAMMER_CONTROL_NOTARY_PROFILE` | `notarytool` keychain profile |

See [Jamf deployment](/hammer-control/guides/jamf/#signing-and-notarization) for the packaging flow.

## Next

- [CLI](/hammer-control/reference/cli/) for the flags.
- [Catalog signing](/hammer-control/guides/signing/) for the key variables.
- [Deferrals and policy](/hammer-control/concepts/policy/) for the test overrides.
