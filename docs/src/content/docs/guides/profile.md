---
title: Managed profile
description: "Every key in the Hammer Control configuration profiles, with the per-edition domains and an example payload."
---

Each edition reads its own profile domain:

| Edition | Domain | File |
| --- | --- | --- |
| Community | `com.helloworldpc.hammer-control.community` | `/Library/Managed Preferences/com.helloworldpc.hammer-control.community.plist` |
| Enterprise | `com.helloworldpc.hammer-control.enterprise` | `/Library/Managed Preferences/com.helloworldpc.hammer-control.enterprise.plist` |

The domain matches the app bundle, engine, helper, socket and support folder for
that edition, so a Mac can carry both profiles without either build reading the
other's keys.

The profile is optional. Missing keys keep their defaults.

## Keys

| Key | Type | Default | Meaning |
| --- | --- | --- | --- |
| `deferrals` | integer | `3` | Deferrals allowed per update |
| `deadline_days` | integer | `5` | Days after the first prompt before the countdown |
| `countdown_minutes` | integer | `5` | Countdown length before a forced update |
| `quiet_hours_start` | integer 0–23 | `19` | Quiet-hours start (local time) |
| `quiet_hours_end` | integer 0–23 | `8` | Quiet-hours end (local time) |
| `allowed_apps` | array of strings | all | Catalog ids or names to manage |
| `blocked_apps` | array of strings | none | Catalog ids or names the engine must refuse |
| `app_overrides` | dictionary | none | Per-app deferral, deadline, countdown and quiet-hour overrides |
| `catalog_url` | string | CLI default | Signed manifest URL used by `run` |
| `catalog_pq_public_key` | string | none | ML-DSA-65 public key for a per-environment catalog |
| `check_interval_hours` | integer 1–24 | `4` | Managed fleet check interval |
| `control_plane_url` | string | none | Hammer Control base URL for status reporting |
| `ingest_token` | string | none | API token with the `ingest` scope, bound to the environment |

`allowed_apps` and `blocked_apps` match ids or display names, case-insensitively. A blocked app always wins over an allowed one. `catalog_url` is used only when `--catalog` is omitted; an explicitly passed `--catalog` wins. When `control_plane_url` and `ingest_token` are also set, `run` asks the control plane for the catalog for this Mac's ring first and falls back to `catalog_url` when the answer is unavailable.

`catalog_pq_public_key` is trusted like the embedded release key because the profile is root-owned and managed by the MDM. It lets the control plane publish a per-environment catalog with approved versions and rollbacks. The key is added to the trusted set, so the embedded key still verifies the upstream catalog. Both the engine and the root helper read it from the managed profile.

## Check interval

The LaunchAgent wakes every hour. `run` reads `check_interval_hours` and exits before any catalog or vendor request when the last successful check is newer than the interval. `1` means hourly, `24` means daily, and a missing key means four hours.

`check_interval_hours` is managed-only. There is no user profile or environment override, so a local file cannot slow a managed fleet down. Values outside 1–24, floats and strings are rejected: the engine logs the reason and uses four hours.

A stable per-Mac jitter of up to five minutes is added to the next check so a fleet does not hit the catalog at the same second. `run --force` checks immediately, `plan` always checks, and a manual run scoped with `--app` is not gated.

## Fleet reporting

`control_plane_url` and `ingest_token` let the `hammer-control report` agent send
the local status snapshot to the organization. The token should be scoped to the
environment and the `patch` module. Both keys are read from the root-owned
profile; do not put a production token in a user-writable file.

The report agent runs at login and every four hours. It sends a hashed
`machine_id`, hostname, OS, model and, when available, the serial number for
asset matching. It does not send user names, home paths or installed-app
inventory.

## Example payload

```xml
<key>deferrals</key><integer>2</integer>
<key>deadline_days</key><integer>7</integer>
<key>countdown_minutes</key><integer>3</integer>
<key>quiet_hours_start</key><integer>20</integer>
<key>quiet_hours_end</key><integer>7</integer>
<key>check_interval_hours</key><integer>1</integer>
<key>allowed_apps</key>
<array><string>slack</string><string>chrome</string></array>
<key>blocked_apps</key>
<array><string>Brave Browser</string><string>teamviewer</string></array>
<key>app_overrides</key>
<dict>
  <key>slack</key>
  <dict>
    <key>deferrals</key><integer>1</integer>
    <key>deadline_days</key><integer>2</integer>
    <key>countdown_minutes</key><integer>2</integer>
    <key>quiet_hours_start</key><integer>22</integer>
    <key>quiet_hours_end</key><integer>6</integer>
  </dict>
</dict>
<key>catalog_url</key>
<string>https://example.com/catalog.json</string>
<key>control_plane_url</key>
<string>https://api.hammercontrol.com</string>
<key>ingest_token</key>
<string>hc_...</string>
```

As a `.mobileconfig`, wrap the keys in a `PayloadContent` dictionary with the edition domain as `PayloadType`, such as `com.helloworldpc.hammer-control.community`, and a unique `PayloadIdentifier`.

## Blocked apps

`blocked_apps` is a defence-in-depth deny list for apps that must never be installed or updated by the engine, even if the signed catalog contains them.

- Matching is case-insensitive by catalog id or display name.
- `plan` shows the app as `blocked`; `run` prints the skip; `install <app>` refuses with a clear error.
- A malformed value fails the profile read instead of silently disabling the list.
- Jamf or another MDM remains the primary block. This list protects against a mis-scoped blueprint or a stale catalog.

## Per-app overrides

`app_overrides` is a dictionary keyed by catalog id or display name. Each value can set any of:

| Key | Type | Meaning |
| --- | --- | --- |
| `deferrals` | integer | Deferrals allowed for this app |
| `deadline_days` | integer | Days before the countdown |
| `countdown_minutes` | integer | Countdown length |
| `quiet_hours_start` | integer 0–23 | Quiet-hours start for this app |
| `quiet_hours_end` | integer 0–23 | Quiet-hours end for this app |

Missing fields fall back to the global policy. Matching is case-insensitive by id or name. An unknown key, an hour above 23 or a negative deadline fails the profile read instead of silently applying a partial override. A key that matches no catalog app is ignored, so a typo falls back silently to the global policy. A `countdown_minutes` of zero is clamped to a one-second countdown.

`plan --json` includes the effective `policy` on every app entry. `run` uses the effective policy for due checks, deferrals, quiet hours and the prompt. When one prompt covers apps with different countdowns, the shortest countdown applies; quiet hours are evaluated per app, so a quiet app can be skipped while an active one proceeds.

## How precedence works

1. Command-line flags (`--catalog`) win over the profile.
2. A per-app override wins over the global profile policy.
3. The profile wins over built-in defaults.
4. A missing profile means all defaults.

`run` and `plan` apply the policy and filter the catalog to `allowed_apps`. `install` and `run` refuse anything in `blocked_apps`; `plan` shows it as blocked and `run` skips it. `check` also marks blocked rows. `status` reads state but does not apply the prompt policy.

## Deploying with Jamf

1. Create a **Configuration Profile** with a custom payload for `com.helloworldpc.hammer-control.community` (or `com.helloworldpc.hammer-control.enterprise`).
2. Scope it to the same computers as the pkg policy.
3. Deliver the catalog at `catalog_url`, or let the pkg include a signed manifest.
4. Run `hammer-control-community plan` or `hammer-control-enterprise plan` once on a test Mac to confirm the profile is visible.

:::note[Local testing]
The profile is read from the managed preferences path only. `defaults write` is not supported; use a real MDM profile or pass the flags explicitly for a local test.
:::

## Next

- [Deferrals and policy](/concepts/policy/) for what the values do.
- [Jamf deployment](/guides/jamf/) for the pkg and Extension Attributes.
- [CLI](/reference/cli/) for the flags that override the profile.
