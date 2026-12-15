# Hammer Control 0.4.0

### Utilities

- A new Utilities tab in both editions, with a reclaimable projection in GB and as a percentage of the disk.
- Blind cleanup is the light, safe pass. It clears app caches, logs, Xcode build data and package caches older than a week, including Homebrew, npm, Yarn, pip, Cargo, Gradle and Maven. Trash, simulators, Docker, node_modules, archives and personal files stay untouched.
- Manual cleanup is the deep, thorough pass. The list is grouped into System, Developer and Trash and includes simulator devices, simulator runtimes, Docker data, node_modules, Xcode archives, iOS device support and Trash. Every category opens to show its items before anything is removed.
- Large files finds the biggest files in the home folder, shows a type breakdown, and removes the ones you select with a confirmation, progress and a toast.
- Device health shows battery condition, maximum capacity, cycle count, temperature, storage use and SMART status as colour-coded rings, with a one-click Copy report.
- Uninstaller removes an app and its leftovers in Application Support, Caches, Preferences, Saved State, Logs, Containers, HTTP storage, WebKit, Cookies, Application Scripts and LaunchAgents. Running apps must be quit first.
- Startup items lists user agents, system agents, system daemons and Apple items, and lets you disable user agents in place.

### Fixed

- Only a macOS update is treated as the OS target, so third-party app updates are no longer counted as OS updates.

### Also in Community 0.4.0

- A MacBook handoff link can be bound to one Mac by serial, so only that Mac can claim it.
- The agent reports the chip, memory, startup disk, model detail and macOS version.
- Onboarding is a single connect screen with no sidebar. Explore without connecting opens the full app.
- Release notes render as Markdown, and closing the Enterprise window keeps the app running in the Dock.
- Enterprise shows the update window with download and install progress, and Profile has a reconnect panel.
- The agent honours the managed report and PQ intervals from the control plane and keeps report and check intervals separate.
- Posture shows the full PQ report with fleet prevalence.
