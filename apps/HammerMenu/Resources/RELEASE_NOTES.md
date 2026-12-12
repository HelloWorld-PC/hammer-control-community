# Hammer Control 0.2.5

## One install

`HammerControl.pkg` installs the menu bar app, engine, root helper, launchd jobs
and the private swiftDialog copy in one pass.

## Menu bar overview

- Fleet state, pending updates, deferrals and next check.
- Catalog identity, managed apps and per-app history.
- Last run, failures and the engine's reported issue.

## Updates and activity

- Install all pending updates with confirmation, progress and cancel.
- Open one app for its versions, deferrals, history and a per-app update.
- Filter large update lists.
- See per-app history and recent runs.

## Setup, health and help

- Detect or locate `patch-engine` on first launch.
- Run the engine doctor from Health.
- Copy diagnostics, open logs and reveal the config file.
- Sending diagnostics is always a manual action.

## Settings

- Validated engine path and control plane URL.
- Opt-in login item.
- Opt-in notifications.
- Check for app updates and read the release notes.

## Privacy

Status and updates stay local. The Dashboard action opens the configured control
plane in your browser. Checking for updates contacts GitHub only when you ask.
