---
title: Data boundary
description: Every network request hammer-control makes, and what it never sends.
---

The open build has no account and no default backend. Every request it makes is declared by the catalog, configured by the profile, or started by you.

## Every outbound request

| Request | When | Destination |
| --- | --- | --- |
| Catalog manifest | `check`, `plan`, `run`, `install`, `doctor` load the catalog | The `--catalog` URL, or the profile `catalog_url`, or a local file/directory |
| Latest version | Once per app per `check`/`plan`/`run` | The app's `version_source` URL (`vendor_json`, `sparkle_feed`, `redirect_header`) |
| Artifact download | When an install actually runs | The app's `download_url` |
| Fleet status report | `report` at login and every four hours, when configured | The profile `control_plane_url` plus `/v1/ingest/patch` |

`fixed_url` version sources do not make a request; the version is parsed from the URL.

There is no vendor telemetry, analytics, crash reporting, licence check, account sync or update ping. Fleet reporting is off unless your organization puts a control plane URL and ingest token in the root-owned managed profile.

## What is sent

A standard HTTPS request to the catalog or vendor host:

- the host and path from the catalog,
- the user agent `hammer-control/<version>`,
- normal HTTP headers and the source IP.

Vendor requests do **not** send the app inventory, installed versions, user name,
hostname, serial number, state file or a device identifier. The vendor sees the
request it would see from a browser or its own updater.

The fleet report is different. When the profile configures reporting, it sends:

- a hashed `machine_id` (`sha256:...`) and a new report ID,
- hostname, OS version, model and, when available, the serial number for asset
  matching,
- engine version, pending updates, deferrals, managed apps, app history and the
  last run.

It does not send user names, home directories, file paths, installed-app
inventory or file contents. The serial is never used as the machine ID.

## What stays local

- Catalog signature verification.
- The state file, deferrals and history.
- The managed profile from `/Library/Managed Preferences`.
- The helper Unix socket at `/var/run/hammer-control-<edition>/helper.sock`; the helper never listens on the network.
- Logs under `~/Library/Logs/hammer-control-<edition>/`.
- `status --json` reads the state file only.

## TLS and proxies

The engine uses the macOS trust store through native root certificates. A TLS-inspecting proxy sees the request; install its root CA in the System keychain so `check` can reach vendor endpoints.

## The catalog is the allowlist

If an entry is not in the signed catalog, the engine cannot contact it. An empty or restricted catalog means no vendor requests. The profile `allowed_apps` list narrows the check/run set further.

The daily catalog refresh runs in GitHub Actions, not on the fleet. The Mac only contacts the catalog URL and the vendor endpoints in the manifest.

## How to verify

```sh
hammer-control catalog verify catalog/catalog.json --pq-key catalog/catalog.pub
hammer-control plan --verbose
hammer-control report --dry-run
```

`report --dry-run` prints the fleet envelope without sending it. With no
control plane configured, the report command exits without sending anything.

`plan` is read-only and prints the catalog it loaded. Use a network monitor or a proxy to observe the requests; they should match the table above.

## Next

- [Security model](/hammer-control/concepts/security-model/) for the privilege boundary.
- [Connect to your organization](/hammer-control/guides/organization/) for reporting setup.
- [Catalog trust](/hammer-control/concepts/catalog-trust/) for the signed catalog.
- [No-root mode](/hammer-control/guides/no-root/) for the helper-free path.
