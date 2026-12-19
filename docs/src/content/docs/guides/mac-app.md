---
title: Mac app
description: "Use the Hammer Control menu bar app for updates, activity, apps, health, utilities, settings and device details."
---

The Hammer Control app ships in both editions. It reads the local engine state
and runs updates without a terminal. The Community app opens a compact popover
from the menu bar item; the Enterprise app opens a full window with a sidebar.

## Views

- **Overview**: fleet and local state, pending updates, deferrals, next check,
  catalog identity, managed apps, last run and fleet report status.
- **Updates**: pending apps with installed and approved versions, deferrals,
  filters and per-app detail.
- **Activity**: recent runs and per-app history.
- **Apps**: every known app with its manager badge.
- **Utilities**: blind cleanup, manual cleanup, Docker, large files, device
  health, the uninstaller and startup items. See [Utilities](/guides/utilities/).
- **Health**: engine and helper diagnostics from the `doctor` checks.
- **This Mac**: edition, organization, connection, license and device details.
- **Settings**: engine path, dashboard URL, login item, notifications, update
  checks, logs and diagnostics.
- **About**: version, changelog, documentation, source, privacy and support.

## Updates

The app checks the signed update manifest at launch and at most once every 24
hours. Automatic checks can be turned off in Settings; a manual check always
runs.

When an update is available, the app shows the release notes, downloads the
package, verifies its SHA-256, signature, notarization and package version, and
opens Installer for the administrator prompt. It never installs an update
silently.

Enterprise can also receive `hammer.update` through approved Fleet Actions. The
agent downloads and installs the signed Enterprise package at its next check-in
and reports the result.

## Deferrals and reports

The app can defer every pending update or one app for 1 hour, 4 hours or
tomorrow. The engine enforces the policy cap and deadline. Fleet reporting is
configured by the managed profile; the Overview shows **Last report** when it is
configured. See [Connect to your organization](/guides/organization/).

## Edition paths

| Edition | CLI | State |
| --- | --- | --- |
| Community | `/usr/local/bin/hammer-control-community` | `~/Library/Application Support/hammer-control-community/state.json` |
| Enterprise | `/usr/local/bin/hammer-control-enterprise` | `~/Library/Application Support/hammer-control-enterprise/state.json` |

Both editions keep separate logs, caches, sockets, launchd labels and managed
profile domains. See [Managed profile](/guides/profile/) and
[Security model](/concepts/security-model/).
