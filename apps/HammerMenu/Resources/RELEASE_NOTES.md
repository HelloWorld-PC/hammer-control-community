# Hammer Control 0.4.5

### Cleanup

- The Utilities home is now six large tiles, with the reclaimable size on the two cleanup tiles.
- Docker is a deep dive: images, containers, volumes and build cache, grouped by Compose project, with sizes and removal progress.
- Manual cleanup also finds old OpenCode workspaces, Rust build folders, old JetBrains Toolbox builds, Claude sandbox, podcast downloads, and old Node and Rust toolchains.
- Large files uses 512 MB, 1 GB, 2 GB and 5 GB thresholds.

### This Mac

- Send a report replaces Check now in the Enterprise sidebar.
- The app focuses on this Mac. Dashboard, evidence and control-plane internals are gone, and the This Mac page keeps organization, connection, license and device details.
- The overview says Everything is up to date and shows managed apps without catalog internals.
- The licensed organization name comes from the signed license.

### Fixed

- Utility tile labels no longer clip.
- The menu bar icon is upright.
- A network block page, such as Cloudflare WARP, now produces an actionable reporting error instead of storing the HTML.
