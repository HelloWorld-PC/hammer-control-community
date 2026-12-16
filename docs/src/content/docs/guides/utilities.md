---
title: Utilities
description: "Clean up a Mac, inspect Docker, find large files, check battery and storage health, remove apps and review startup items from the Hammer Control app."
---

Utilities are part of the Hammer Control macOS app in both editions. They run on this Mac only. Nothing leaves the Mac, and files are removed permanently instead of moving to the Trash unless a category says otherwise.

## Blind cleanup

Blind cleanup is the light and safe pass. It clears:

- App caches and logs older than a week.
- Xcode DerivedData.
- Package caches from Homebrew, npm, Yarn, pip, Cargo, Gradle, Maven, nvm and rustup.
- OpenCode workspaces in the user temp folder that have not been touched for seven days.

Trash, simulators, Docker, node_modules, Xcode archives and personal files are never touched.

## Manual cleanup

Manual cleanup groups categories into System, Developer and Trash. Every category opens to show its items before anything is selected.

| Category | What it removes |
| --- | --- |
| Docker | Opens the Docker deep dive instead of deleting the raw disk image. |
| node_modules | Dependencies inside projects. |
| Rust build folders | Cargo `target` folders marked by `.rustc_info.json`. Cargo rebuilds them. |
| Old OpenCode workspaces | Temp working folders older than three days. Active sessions are kept. |
| Old JetBrains IDEs | Previous Toolbox builds. The newest build per product and channel stays. |
| Claude sandbox | The local Claude VM bundle. Claude downloads it again when needed. |
| Old Node versions | Versions other than the nvm default alias and the newest install. |
| Old Rust toolchains | Toolchains other than the default, stable, beta, nightly and the newest version. |
| Podcast downloads | Media files over 10 MB inside the Podcasts container. The library is not touched. |
| Xcode archives, device support, simulators | Xcode data that can be downloaded or rebuilt. |
| Trash | Items already in the Trash. Emptying it is permanent. |

## Docker deep dive

The Docker category reads the Docker CLI and lists images, containers, volumes and build cache, grouped by Compose project. Images and stopped containers are selected by default. Volumes and build cache are not, because volumes can hold database data. Running containers are read-only. Removing shows progress and reports any resource that is still in use.

If Docker is not running, the view offers to open Docker Desktop and try again.

## Large files

Large files finds the biggest files in the home folder and shows a type breakdown. The thresholds are 512 MB, 1 GB, 2 GB and 5 GB. Selected files are removed with confirmation, progress and a toast.

## Device health and the uninstaller

Device health shows battery condition, maximum capacity, cycle count, temperature, storage use and SMART status, with a copyable report. The uninstaller removes an app and its leftovers, with a review step and a running-app guard. Startup items lists user and system agents, daemons and Apple items, and disables user agents in place.
