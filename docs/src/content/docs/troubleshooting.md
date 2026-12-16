---
title: Troubleshooting
description: "Fix the signature, swiftDialog, console-user, helper and state problems that cause most first-day failures."
---

Start with `hammer-control doctor`, then `hammer-control plan --verbose` and `hammer-control status --json`. Most first-day failures are a missing catalog key, a missing swiftDialog or the helper not running.

## Catalog signature

```text
catalog signature does not match any trusted key
```

- Debug builds need `--catalog-key <public-key>` or an embedded key.
- Release builds embed `HAMMER_CONTROL_PQ_PUBKEY` at build time.
- Check the file with `hammer-control catalog verify catalog/catalog.json --pq-key catalog/catalog.pub`. The `catalog verify` command takes `--pq-key`; `check`, `install`, `plan` and `run` take `--catalog-key`, which is an ML-DSA-65 public key.
- A TOML directory is accepted only in debug builds.
- After editing a TOML entry, re-sign with `scripts/resign-catalog.sh`; a stale `catalog.json` fails the drift check.

## swiftDialog

```text
swiftDialog not found
```

Install swiftDialog at `/usr/local/bin/dialog` (or the `/Library/Application Support/Dialog/Dialog.app` bundle), or set `HAMMER_CONTROL_DIALOG` to a bundled copy. The unified Hammer Control installer does the latter. `plan` does not need swiftDialog; `run` does when a prompt is due.

## No console user

If `stat -f%Su /dev/console` says `root` or `loginwindow`, `run` installs silently. That is expected at the login window. A LaunchAgent needs a logged-in Aqua session.

## Helper

```text
helper refused: ...
connection refused
```

- The helper socket is `/var/run/hammer-control-<edition>/helper.sock`.
- The daemon label is `com.helloworldpc.hammer-control.<edition>.helper`.
- Check it with `launchctl print system/com.helloworldpc.hammer-control.<edition>.helper`.
- The engine must carry `com.helloworldpc.hammer-control.enterprise` and the expected Team ID; a debug helper accepts an ad-hoc engine with that identifier.
- Root installs require the helper; `--user-mode` does not.
- If the helper log is empty, the daemon never started. Check the pkg postinstall and the LaunchDaemon plist.

## Quiet hours, Focus and presentations

`run` skips prompts during 19:00–08:00, in Focus, or while a known presentation app holds a display assertion. Closed apps still install silently. Use `plan` to see the reason, or shorten quiet hours in the profile.

## State

A malformed `state.json` is an error rather than a reset, so deferrals are not silently lost. Inspect or move the file:

```sh
plutil -p "$HOME/Library/Application Support/hammer-control/state.json"
```

## Cloudflare WARP says Access restricted

The agent reports to `api.hammercontrol.com`. A Zero Trust gateway or a proxy can
return an HTML block page even when the service is reachable from other networks.

Check from the Mac:

```sh
curl -i https://api.hammercontrol.com/v1/ingest/patch
```

A JSON response or a `401` is fine. An HTML page with "This site is blocked" comes
from the network, not from Hammer Control.

Ask the network administrator to add an Allow policy for the control plane host
before any Block policy in Cloudflare Gateway. Allow `api.hammercontrol.com` and
`app.hammercontrol.com`. If the policy blocks newly seen or uncategorized
domains, allow the host there too. Reporting resumes on the next check-in, or
immediately from **Send a report** in the app.

## Jamf Extension Attributes are empty

`status --json` reads the state file written by `run`. Before the first run, the report is empty and the EA scripts return `unknown`, `never`, `0` and `none`. Run the agent once and refresh inventory.

## The update is stuck

Check the state and the policy:

```sh
hammer-control status --json
hammer-control plan --verbose
```

If the deadline passed, `run` should be in `countdown`. If a blocking process keeps running, quit it or let the engine force-quit it after the wait.

## Debug logging

`--verbose` logs to stderr. The engine also appends to `~/Library/Logs/hammer-control-<edition>/hammer-control.log.<date>`, with daily rotation and seven files kept; `HAMMER_CONTROL_LOG_DIR` overrides the directory. launchd also keeps the agent's stderr in the unified log.

## Docs or release verification

- [Verify a release](/hammer-control/getting-started/verify/) for checksum, cosign, provenance and SBOM commands.
- [Catalog trust](/hammer-control/concepts/catalog-trust/) for key and rotation problems.
- [FAQ](/hammer-control/faq/) for scope questions.
