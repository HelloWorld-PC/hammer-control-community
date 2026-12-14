# Hammer Control 0.2.5

## One install

`HammerControl.pkg` installs the menu bar app, engine, root helper, launchd jobs
and the private swiftDialog copy in one pass.

## Menu bar overview

- Fleet state, pending updates, deferrals and next check.
- Catalog identity, managed apps and per-app history.
- Last run, failures and the engine's reported issue.

## Updates and deferrals

- Install all pending updates with confirmation, progress and cancel.
- Defer everything for 1 hour, 4 hours or tomorrow.
- Open one app for its versions, deferrals, history and a per-app update or
  deferral.
- Filter large update lists.
- See per-app history and recent runs.

## Setup, health and help

- Detect or locate `hammer-control` on first launch.
- Run the engine doctor from Health.
- Copy diagnostics, open logs and reveal the config file.
- Sending diagnostics is always a manual action.
- Help covers deferrals, failed updates and privacy.

## Settings and updates

- Validated engine path and control plane URL.
- Opt-in login item and notifications.
- Automatic app update checks at most once a day, with an opt-out.
- Manual update check, release notes and a verified installer flow.
- Uninstall from Settings.

## Privacy

Status and update runs stay local. The Dashboard action opens the configured
control plane in your browser. Update checks contact GitHub at most once a day
unless turned off.
