---
title: Connect to your organization
description: "Wire the menu bar app and the engine to a Hammer Control organization, environment and ingest token."
---

Hammer Control splits the local app from the web control plane:

- The menu bar app reads local engine status and opens the web dashboard.
- The engine reports status to the organization when the managed profile sets a
  control plane URL and ingest token.
- The web control plane owns members, environments, policies, billing and
  evidence.

The app does not sign in to the organization. The org admin configures the
profile and deploys it with the pkg.

## 1. Prepare the organization

In Hammer Control:

1. Open the organization.
2. Use the **Test** environment for the first connection.
3. Create an API token with the `ingest` scope, bound to that environment and optionally the `patch` module.
4. Copy the token once and store it in the managed profile, not in a user file.

The token needs the `ingest` ability. A module-scoped token can only write to
that module.

## 2. Build the managed profile

Domain: `com.helloworldpc.hammer-control.community` (Enterprise uses `com.helloworldpc.hammer-control.enterprise`).

```xml
<key>control_plane_url</key>
<string>https://api.hammercontrol.com</string>
<key>ingest_token</key>
<string>hc_...</string>
<key>catalog_url</key>
<string>https://api.hammercontrol.com/v1/catalog/...</string>
<key>check_interval_hours</key>
<integer>4</integer>
<key>deferrals</key>
<integer>3</integer>
<key>deadline_days</key>
<integer>5</integer>
```

The profile is root-owned and delivered by Jamf. Do not put a production ingest
token in `~/Library/Application Support/hammer-control-community/report.env`; that file
is user-writable and meant for local development.

The app's dashboard URL is separate:

```sh
HAMMER_URL=https://app.hammercontrol.com
```

## 3. Deploy

Deploy one `HammerControl-Community.pkg` (or the Enterprise package) and the profile to a smart group with one test
Mac. The pkg installs the app, engine, helper, launchd jobs and the prompt
component. The report agent runs at login and every four hours.

## 4. Verify

On the Mac:

```sh
hammer-control-community doctor
hammer-control-community report --dry-run
hammer-control-community report
```

`--dry-run` prints the envelope without sending it. The real command prints the
report ID and endpoint.

In the web app, confirm:

- The asset appears in the Test environment.
- The report time and engine version are current.
- The asset source is `agent`.

In the menu bar app:

- Overview shows **Last report**.
- Health shows the engine and helper checks.
- This Mac shows the organization, connection and license.
- The Updates view shows the same pending updates as `status --json`.

## 5. Test deferrals

```sh
hammer-control-community defer --for 4h
hammer-control-community defer --app slack --for tomorrow
```

The menu bar Defer menu calls the same command. The policy cap and deadline are
still enforced by the engine.

## 6. Fleet actions

Fleet actions queue work from the web app instead of reaching into the Mac. Open
**Fleet actions** in the control plane, choose an action and approve it. The agent
fetches approved, due actions after its next report and reports each result back.
Only the asset that owns an action can update it.

Only the Hammer Control update is destructive today and waits for approval.
Cleanup and uninstall actions will appear once the agent can run them. The list
shows queued, approved, running and finished actions with their result and audit
trail.

## 7. Security checks

- The token is read from the root-owned profile.
- The token has the `ingest` scope and is bound to one environment and optionally the `patch` module.
- Revoke the token and confirm the next report fails.
- `control_plane_url` must be HTTPS. HTTP is accepted only for localhost.
- `machine_id` is a SHA-256 hash. The optional serial is sent for asset
  matching and is never used as the machine ID.
- The report contains hostname, OS, model, model detail, chip, memory, startup
  disk, engine version, pending updates, managed apps and app history. It does
  not contain user names, home paths or installed-app inventory.
- Check network traffic with Little Snitch or `nettop` during one report.
- Verify the pkg and app signatures with the commands in
  [Verify a release](/getting-started/verify/).

## Troubleshooting

| Symptom | Check |
| --- | --- |
| `control plane returned 401` | Token revoked or wrong environment |
| `control plane returned 403` | Token lacks the ingest scope or is scoped to another module |
| No asset in the web app | Look in the token's environment, then the Test environment |
| Last report is stale | `launchctl print gui/$(id -u)/com.helloworldpc.hammer-control.community.report` |
