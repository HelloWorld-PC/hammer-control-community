# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- `regex` version sources fetch a page and extract the latest version with a regular expression capture group, optionally following `download_url_template` or per-architecture `download_url_templates` during the nightly refresh.
- Catalog entries can set `[download_headers]` for vendor artifact downloads that require request headers such as `Referer`.

## [0.4.12] - 2026-12-22

### Added

- The macOS package bundles pq-doctor 0.29.0, and `doctor` reports it as a check.
- `hammer-control pq-attest` creates a signed Ed25519 and ML-DSA-65 pq-doctor readiness attestation for this Mac, saves `pq-attestation.zip` and uploads it to `/v1/attestations` when a target is configured.
- The Hammer Control menu app Post-quantum panel has a **Create attestation** action.
- The catalog adds the latest Installomator entries and supports vendor JSON download URL pointers during refresh.

### Changed

- `pq-report` and `pq-attest` prefer the bundled pq-doctor binary, then `HAMMER_PQ_DOCTOR`, Homebrew and `PATH`.

## [0.4.11] - 2026-12-18

### Added

- Status reports carry the install source per app (`mdm`, `app_store`, `manual`, `vendor_updater`, `unknown`) and list duplicate bundle copies found on disk.
- Status reports carry the current blocker per pending update: app running, call active, screen sharing or Focus.
- The updater reports the underlying reason when a package version cannot be read, instead of only the generic message.

## [0.4.10] - 2026-12-18

### Fixed

- In-app Enterprise updates can read the package version again. The expand destination's parent folder was missing, so `pkgutil` failed and the update stopped with "The Enterprise package version could not be read."

## [0.4.9] - 2026-12-18

### Added

- The agent asks the control plane which ring the Mac belongs to before a check and uses the catalog approved for that ring. When the control plane cannot answer, it uses the profile catalog as before.
- Status reports carry the deferral owner and reason, so the control plane shows who deferred an update and why.
- The macOS Apps tab lists every known app with its manager badge.
- The catalog adds 48 apps, including verified apps that were deferred earlier.

### Fixed

- Cleanup lists keep their dividers between rows instead of under the last one.

## [0.4.8] - 2026-12-16

### Fixed

- The updater lets `pkgutil` create the expand destination. Creating it first made every Enterprise package version unreadable, so in-app updates failed with "The Enterprise package version could not be read."
- The enrollment organization name refreshes from the signed license after a workspace rename.

### Changed

- The Utilities storage card shows occupied, reclaimable and free as a stacked bar with GB and percentage rows.

## [0.4.7] - 2026-12-16

### Added

- Old JetBrains, Node and Rust version rows show the newer build that stays installed.
- Blind cleanup categories open their detail view, and partially selected categories show a minus.
- Utilities use brand marks for Docker, Node, npm, Rust, JetBrains, Claude and OpenCode, with a broom, washing machine and spy for Cleanup, Deep clean and Startup.
- A blocked-folder card explains when macOS privacy settings hide Desktop, Documents or Downloads.
- The Enterprise sidebar shows the current and target version and checks for a release.

### Changed

- Every Enterprise window section sits in a centred 720-point container.
- The Enterprise window opens at 960 by 720.
- The Uninstaller shows its list immediately and measures only visible app sizes.
- The Docker deep dive reads large inventories without deadlocking and shows the Docker.raw size when Docker is closed.
- The battery card reads Maximum capacity, Cycle count and Condition from system_profiler.

### Fixed

- The agent reports the real battery capacity and cycle count instead of 100 and missing values.
- The last divider in cleanup lists is gone.

## [0.4.6] - 2026-12-16

### Added

- The agent fetches approved Fleet Actions after each report and runs health checks and Hammer Control updates. A Hammer Control update downloads the signed Enterprise package through the control plane, verifies its SHA-256 and installs it with Installer.
- The Enterprise sidebar shows the current and target version and the refresh action checks for a release.
- Fleet Actions reports a clear failure for kinds the agent cannot run yet.

### Fixed

- A newer Enterprise package is accepted when the control plane download header lags behind the cached package. An actually older package tells the user to retry instead of failing silently.

## [0.4.5] - 2026-12-16

### Added

- The Utilities home uses six large gradient tiles and shows the reclaimable size on both cleanup tiles.
- Docker becomes a deep dive: images, containers, volumes and build cache, grouped by Compose project, with sizes and removal progress.
- Manual cleanup adds old OpenCode workspaces, Rust build folders, old JetBrains Toolbox builds, Claude sandbox, podcast downloads and old Node and Rust toolchains. nvm and rustup download caches join package caches.
- Large file thresholds are 512 MB, 1 GB, 2 GB and 5 GB.

### Changed

- Send a report replaces Check now in the Enterprise sidebar.
- The app drops dashboard, evidence and control-plane internals. This Mac keeps organization, connection, license and device details.
- The overview says Everything is up to date and shows managed apps without catalog schema or digest.
- Old JetBrains builds keep the newest build per product and channel.
- Old Node versions keep the nvm default and the newest install. Old Rust toolchains keep the default, the release channels and the newest version.

### Fixed

- Utility tile labels no longer clip.
- The menu bar icon is upright.
- A network block page, such as Cloudflare WARP, produces an actionable reporting error instead of storing the HTML.
- The licensed organization name comes from the signed license rather than the workspace name.

## [0.4.4] - 2026-12-16

### Fixed

- The updater reads the version from a product archive's `Distribution` file and falls back to the nested component package. The Enterprise package has no top-level `PackageInfo`, so the version check failed and the update stopped with a generic error.

## [0.4.3] - 2026-12-16

### Changed

- The update window, release notes and changelog render Markdown headings, bullets and inline styles instead of raw text.
- The update window uses forge orange for the release notes link, download button, progress bar, percentage and error message, with a soft glow and animated progress.

### Fixed

- Update failures show the real message instead of `HammerMenu.UpdateInstallError error 1`.

## [0.4.2] - 2026-12-16

### Added

- Utilities in Community and Enterprise: light and deep cleanup, a reclaimable projection, large files, device health, an uninstaller and startup items.
- The agent executes approved fleet actions after a report. A Hammer Control update downloads the signed Enterprise package from the control plane, verifies its SHA-256 and installs it, then reports the result.

### Fixed

- The package is built unsigned and then signed with `productsign`. `productbuild --sign` waited forever for keychain access on the headless release runner because the installer certificate ACL only trusts `productsign`. This is the real cause of the stuck pkg jobs.

## [0.4.1] - 2026-12-16

### Added

- The agent executes approved fleet actions after a report. It acknowledges `hammer.update` as running, downloads the signed Enterprise package from the control plane, verifies its SHA-256 and installs it, then reports the result. Health checks report success; cleanup and uninstall report that the agent does not support them yet.

### Fixed

- The package build now gives notarization a 30-minute timeout and logs the commands around it, so a stuck notarization fails with a useful log instead of hanging.

## [0.4.0] - 2026-12-15

### Added

- Utilities in Community and Enterprise with a reclaimable projection in GB and as a percentage of the disk.
- Blind cleanup, the light and safe pass, clears app caches, logs, Xcode build data and package caches older than a week, including Homebrew, npm, Yarn, pip, Cargo, Gradle and Maven.
- Manual cleanup, the deep and thorough pass, is grouped into System, Developer and Trash and includes simulator devices, simulator runtimes, Docker data, node_modules, Xcode archives, iOS device support and Trash.
- Large files finds the biggest files in the home folder, shows a type breakdown and removes selected files with confirmation, progress and a toast.
- Device health shows battery condition, maximum capacity, cycle count, temperature, storage use and SMART status, with a copyable report.
- Uninstaller removes an app and its leftovers, with a review step and a running-app guard.
- Startup items lists user agents, system agents, system daemons and Apple items, and disables user agents in place.

### Fixed

- Only a macOS update is treated as the OS target, so third-party app updates are no longer counted as OS updates.

## [0.3.7] - 2026-12-14

### Added

- The agent reports FileVault, firewall, SIP, cached macOS update state and whether managed apps are current. The control plane stores those checks and shows severity, description and remediation for each posture row.

## [0.3.6] - 2026-12-14

### Added

- App logos from the signed catalog appear in the menu bar update list, overview, app detail and MDM list. Each is a small rounded tile with a symbol fallback.
- Enterprise adds a version row with a refresh action in the sidebar, plus Download latest version in Settings and the menu. Both open the control plane Enterprise package for the enrolled workspace.
- The Overview gains a This Mac panel with license, engine, control plane, login item, notifications and the full copyable catalog digest. Check now lives there and in onboarding.
- Jamf Now and Connect a Mac use numbered onboarding steps.

### Changed

- Enterprise no longer opens the compact popover. The menu bar icon and its Open, Settings and Check Status actions bring the big window forward. Community keeps the popover.
- Onboarding is narrower: it keeps the license, connect flow, Check now and Start action. The readiness dashboard moves to Overview.
- The Enterprise sidebar keeps Overview, Updates, Activity, Apps and Settings. Changelog and About move behind the About view.
- The catalog card shows Local signed catalog or Signed release catalog instead of a temporary path and digest prefix.
- Updates, Apps and Activity empty states use dashboard-style facts and a Check now action.
- Card and window surfaces use a forge glow, gradient fills, a top highlight and a soft shadow.

## [0.3.5] - 2026-12-14

### Changed

- Catalog signing, catalog verification and update-manifest signing are ML-DSA-65 only. The `catalog keygen`, `catalog build --key`, `catalog verify --key` and `catalog sign-manifest` paths are removed in favour of `pq keygen`, `catalog build --pq-key`, `catalog verify --pq-key` and `pq sign`.
- The development catalog is signed with ML-DSA-65, and CI builds and verifies with throwaway PQ keys.
- The enterprise license verifier accepts ML-DSA-65 only. The temporary Ed25519 fallback is removed.
- The root helper accepts only an ML-DSA-65 catalog signature. The Ed25519 request field is removed.
- The engine selects its managed profile domain and support folder from the running edition, so Community never reads Enterprise policy.
- Licenses and evidence packs are ML-DSA-65 only in the control plane.
- The managed profile guide documents both edition domains, and the catalog docs no longer describe an Ed25519 manifest.

## [0.3.4] - 2026-12-14

### Added

- Community and Enterprise install into separate namespaces: app bundle, engine, helper, socket, launchd labels, support folder, state, logs and cache. Both can live on one Mac.
- The menu bar icon has a right-click menu with open, settings, check status, check for updates and quit. Uninstall appears only in Community.
- The Community overview links to the Enterprise landing page.
- The pkg opens on the Install pane instead of walking through Introduction, Destination Select and Installation Type.

### Changed

- The project, repository, crates, binaries and environment variables are renamed to Hammer Control. Installed CLIs are `hammer-control-community` and `hammer-control-enterprise`.
- The edition chip sits next to the Hammer Control name and no longer carries an icon.
- Refresh switches to Overview so the check status is visible.
- Community hides the fleet catalog section and says "Everything is up to date".
- The Enterprise managed profile domain is `com.helloworldpc.hammer-control.enterprise`.

## [0.3.3] - 2026-12-14

### Added

- The managed profile can carry an ML-DSA-65 `catalog_pq_public_key`. The engine and the root helper trust it for the per-environment catalog, so organization catalogs with approved versions work on PQ builds.
- The root helper reads the environment key from the root-owned managed profile and never from an install request.
- A self-serve Mac writes the environment key to a root-owned file that the helper trusts, so root installs work without MDM.
- `hammer-control license-verify` verifies an enterprise license with ML-DSA-65, which lets the app verify licenses on macOS 13 where CryptoKit has no FIPS 204 support.
- The app also accepts a legacy 64-byte Ed25519 license while the fleet moves to ML-DSA. Remove that path once every Mac is on 0.3.3.

### Changed

- The profile `catalog_public_key` field is removed. Environment catalogs are ML-DSA-65 only.

## [0.3.2] - 2026-12-14

### Added

- One `HammerControl.pkg` installs the SwiftUI menu bar app, the engine, the root helper, the launchd jobs and a private swiftDialog copy. The user no longer installs the engine, the app and the prompt component separately.
- The menu bar app now has onboarding and repair, validated settings, login item and notification opt-ins, auto-refresh, install confirmation, cancellation, diagnostics, a custom app icon and a template menu bar icon.
- The app shows catalog identity, schedule, managed apps and per-app history from `status --json`.
- Deferrals can be applied from the menu bar for every pending update or from one app's detail view: 1 hour, 4 hours or tomorrow. The engine still enforces the deferral cap and deadline.
- `hammer-control defer --for 1h|4h|tomorrow` applies a deferral without showing the prompt. `--app` scopes it to one app.
- Automatic app update checks at most once a day, with an opt-out in Settings.
- A `HammerControl-latest.json` manifest with version, pkg URL, SHA-256, release URL and notes.
- The app verifies the installer SHA-256 and signature before opening Installer.
- Health runs `hammer-control doctor --json`; Help covers deferrals, updates and privacy.
- Swift core tests cover config parsing, status decoding, doctor decoding, version comparison, formatting and process execution.
- A weekly Installomator discovery job reads upstream labels and Homebrew cask metadata, measures coverage against the catalog, ranks the gap by cask install popularity and opens a review PR with bounded draft batches. It never executes upstream label code.
- `scripts/installomator_coverage.py` writes a deterministic `coverage/installomator.json` snapshot, reports covered, ready, missing-metadata and unsupported apps, and verifies draft download URLs before a PR is opened.
- `scripts/installomator-overrides.json` records aliases, duplicate labels, ignored labels, preferred casks, bundle-ID overrides and update-only apps.
- Catalog entries can carry optional publisher, category, tag, channel, self-updating, pkg-receipt, restart, relaunch, EOL, published-date and verification-date metadata. The fields are additive, so old agents ignore them.
- Per-architecture `sha256_arm64`, `sha256_x86_64` and `sha256_universal` fields fix integrity checks for apps that publish separate artifacts. The installer prefers the architecture-specific hash, then the universal hash, then the legacy `sha256`.
- The 128-app reference catalog now records vendor, homepage, support and release-note URLs, category, tags, release channel, self-updating, package receipt, restart and relaunch metadata where the publisher or Homebrew provides a high-confidence value. `eol_date` is intentionally left empty until a vendor lifecycle date is curated.
- Each catalog entry now pins a 256x256 logo with `logo_url` and `logo_sha256`. The signed catalog authenticates the URL; the hash verifies the image bytes. The reference tiles are the real app icons extracted from vendor installers, with vendor brand logos for runtime tools and a monogram fallback only when no official icon is reachable.
- The nightly catalog job now verifies every entry with `hammer-control check --json` before refreshing URLs. It records `last_verified_at` only when an entry changed or the stamp is more than seven days old, captures `published_at` from draw.io and Sparkle feeds, and writes per-architecture hashes from Homebrew cask metadata.
- `catalog lint` warns on a missing pinned digest, a missing or older-than-seven-day `last_verified_at`, and invalid hash or date values.
- The refresh workflow now runs at `00:17 UTC`, reports updated, verified-only, failed and stale counts in the PR, and opens a rolling catalog freshness issue after 14 stale days.
- Catalog coverage batch 8 (Installomator top 100): Ghostty, OrbStack, Stats, ChatGPT, Blender, Zed, Warp, Android Studio, Raycast, Discord, VLC, Spotify, OpenCode, Ollama, BetterDisplay, WhatsApp, IINA, Antigravity, Notion, LM Studio, Bitwarden, OBS, Telegram, Hammerspoon, Ice, Vorssaint, Godot, calibre, Inkscape, LinearMouse, pgAdmin 4, DB Browser for SQLite, GIMP, Podman Desktop, Signal, RustDesk, VSCodium, Hidden Bar, Alfred, Thaw, MongoDB Compass, MonitorControl, KeePassXC, JetBrains Toolbox, Caffeine, Unity Hub, TablePlus, Shottr, Rancher Desktop, Handy, TigerVNC, Tor Browser, The Unarchiver, Thunderbird, ProtonVPN, WeChat, Sequel Ace, LuLu, Xcodes and XQuartz. Top-100 coverage is now 95/100; the five remaining labels are system-level or CLI tools (macFUSE, MacTeX Basic, MacTeX Full, Miniconda and multipass).

### Changed

- Release catalogs and update manifests are ML-DSA-65 only. Ed25519 remains only for local development catalogs. A PQ build no longer requires a dual signature.
- The PQ primitives ship inside `hammer-control-core` instead of a new crate, so the release does not need a manual first publish.

### Security

- Breaking: release builds embed an ML-DSA-65 public key and refuse an Ed25519-only catalog or update manifest. Existing Ed25519-only catalogs must be dual-signed.
- Catalogs carry an optional `ml_dsa_65` signature next to Ed25519. Update manifests publish `.sig.mldsa`, and the app verifies it through the engine.
- The engine and helper verify both signatures when a PQ key is embedded. The `hammer-control pq` command generates keys and signs or verifies files.
- The Enterprise app checks `GET /v1/license` at launch and refresh. A deleted organization returns 401 and locks the app; a renewed license is signature-verified before it is stored.
- The issued license lifetime is 30 days and renews on every online check, so an offline Mac stops being licensed after a month.
- Organization deletion removes the Jamf managed profile by name before deleting the connection, best effort.

### Changed

- `HAMMER_CONTROL_DIALOG` is honoured by release builds so the unified installer can point at its private prompt copy.
- The release workflow publishes one notarized `HammerControl.pkg` instead of separate engine and menu app packages.

### Fixed

- The unified `HammerControl.pkg` is now published as a release asset, so the download page, the in-app update manifest and the Jamf Now deployment guide resolve to the installer instead of a missing file.

## [0.2.5] - 2026-12-12

### Added

- Catalog coverage: 1Password, AppCleaner, iTerm2, Nudge and Rectangle, with verified Team IDs and installer types. Sparkle feeds now pick the highest version across all items instead of the first item.
- Catalog coverage batch 2: Postman, VS Code, Docker Desktop, Grammarly Desktop, draw.io, Keka and Sublime Text.
- Catalog coverage batch 3: PyCharm, WebStorm, IntelliJ IDEA, Java 21, AnyDesk, Obsidian, Typora and Maccy.
- Catalog coverage batch 4: AltTab, Browserosaurus, Privileges, SceneBuilder, Bruno, DBeaver, Figma, UTM, Wireshark, LibreOffice, DbVisualizer, Webex, Zoom, Microsoft Teams, Windows App, OneDrive, Citrix Workspace, Adobe Acrobat Reader, GPG Suite, Tableau Desktop, CleanShot X and Audacity.
- Catalog coverage batch 5: Duo Desktop, Sourcetree, swiftDialog, Oracle VirtualBox and Xmind.
- Catalog coverage batch 6: Cyberduck, coconutBattery, Eclipse IDE for Java Developers and DisplayLink Manager.
- `vendor_json` supports `leading_version = true`, which compares the dotted version and drops build or channel suffixes such as `9.6.0,46406`.
- Catalog coverage batch 7: Java 8 (Temurin) and AWS CLI.
- Installed version probes: `java8` normalises `1.8.0_514` to `8.0.514`; `command` runs `version_command` and reads the first dotted version from its output.
- `catalog export` and `catalog diff --from/--since`, with Markdown and JSON reports, a bounded snapshot store and a Team ID change call-out. The refresh workflow attaches the diff report and puts its summary in the PR body.

### Changed

- 1Password now uses the vendor JSON update feed with a stable pkg URL, so a new release is detected without repinning the catalog.
- The daily refresh updates Homebrew-backed pinned download URLs from the cask API.

## [0.2.4] - 2026-12-11

### Added

- Managed `check_interval_hours` (1–24, default 4): the hourly LaunchAgent wake exits before any catalog or vendor request until the interval elapses, with deterministic per-Mac jitter. `run --force` checks immediately; `status --json` and `doctor` report the interval, last check and next check.
- Catalog identity and freshness: `catalog build` records `generated_at`, `catalog verify` prints the full and short SHA-256 digest, and `status --json` / `doctor` report the loaded catalog's source, digest, timestamp, schema version and age. The digest is stable across whitespace and key-order changes.

### Changed

- User-mode pkg messages now say to run without `--user-mode` to use the root helper instead of referring to a stale phase.

## [0.2.3] - 2026-12-11

### Added

- Stable `hammer-control.pkg` and checksum release assets alongside the versioned pkg, for Jamf Now and landing downloads.

## [0.2.2] - 2026-12-11

### Added

- Open `HammerMenu` macOS menu bar app: local status, pending updates, deferrals, run update, Hammer Control and logs.
- Signed and notarized `HammerMenu.pkg` release asset, plus a stable `HammerMenu.pkg` alias.
- CI builds the menu app and an ad-hoc pkg on pull requests.

## [0.2.1] - 2026-12-11

### Added

- Fleet reporting contract: `AssetIdentity`, `ReportContext`, `FleetReport`, `FleetReporter` and `NoopFleetReporter`.
- Stable UUIDv4 report ids and SHA-256 machine identifiers.
- `hammer-control-macos::machine_identity()` for serial, hostname, OS version and model.
- Reporting contract reference for `patch-pro`.

## [0.2.0] - 2026-12-11

### Added

- Bounded per-app history (`app_history`, 10 entries per app) for installed, failed, deferred and skipped outcomes, shown by `status` and `status --json`.
- Protected `workflow_dispatch` job for signing and uploading the release catalog, with a manual-approval environment and no development-key fallback.
- Per-app `app_overrides` profile policy for deferrals, deadline, countdown and quiet hours, with the effective policy in `plan --json`.
- `managed_by` catalog entries for MDM, App Store and softwareupdate apps: `check` reports the manager, `plan`/`run` skip them, `install` refuses, and `status --json` lists them under `managed_apps`.
- `blocked_apps` profile deny list: `check` reports blocked rows, `plan` shows the block, `run` skips the app, and `install` refuses it. Matching is case-insensitive by id or display name and a malformed value fails closed.
- `install_mode = "update_only"` catalog entries: update an installed app but never install it when absent. `check`/`plan` JSON report the mode, `plan` and `run` show the skip, and `install` refuses the app.

### Fixed

- Root helper staging keeps `.pkg`, `.dmg` and `.zip` extensions, so `installer` accepts the staged artifact.
- DMG discovery skips hidden mount metadata such as `.TemporaryItems`.
- `pkg_in_dmg` resolves its mount cache from a root-owned cache directory when the helper has no `HOME`.

## [0.1.8] - 2026-12-10

### Added

- Catalog coverage model and a read-only app inventory script.
- Data boundary, private catalog and pilot demo guides; the Jamf Now guide is marked verified.
- A runtime `--catalog-key` for builds without an embedded key (such as `cargo install`); release binaries with an embedded key reject it.
- Gated Developer ID signing and notarized pkg release workflow.

### Fixed

- `check --user-mode` reports pkg entries outside `/Applications` (Java, Node, Python) as not installed instead of error rows.

## [0.1.7] - 2026-12-10

### Added

- `check --json` and `plan --json` machine-readable output for automation.
- `run --app` and `plan --app` (repeatable) for pilot-sized runs; an app that is not in the catalog or is filtered out by the profile is rejected.
- `hammer-control doctor` (with `--json`): environment, catalog, dialog, console-user, helper, state, profile and code-signature diagnostics.
- `scripts/release-keygen.sh`, `scripts/release-catalog-sign.sh` and the release-key ceremony guide.
- `packaging/uninstall.sh` with `--dry-run` and `--keep-state` / `--keep-logs` / `--keep-profile`, plus the documented in-place upgrade path.
- File logging to `~/Library/Logs/hammer-control/` with daily rotation and seven files kept, plus a bounded 20-run history in the state file and the last five runs in `status --json`.

### Changed

- The documentation site moved from mdBook to Astro Starlight, with a new landing page, grouped navigation, full-text search and dark mode.

## [0.1.6] - 2026-12-10

### Added

- `cargo-fuzz` targets for the catalog and manifest parsers, plus a weekly fuzz workflow.

### Security

- Replaced the unmaintained `chrono` crate with `jiff` (RUSTSEC-2026-0543).
- Upgraded `ed25519-dalek` to 3.0 and `curve25519-dalek` to 5.1, which fixes the AVX-512 scalar-multiplication bug (RUSTSEC-2026-0620).

## [0.1.5] - 2026-12-09

### Added

- Signed release assets and a CycloneDX SBOM: checksums, cosign `.sigstore`, build provenance and `.intoto.jsonl` are attached to each release.
- Repo posture: OpenSSF Scorecard, zizmor, CodeQL for Rust, SHA-pinned actions and a Dependabot cooldown.
- `oc` v0.2.0 with base sync, stale-thread resolution and `oc help`.

- Python and Node installed-version probes: `installed_version_key = "python"` runs the python.org framework binary, and `"node"` runs `/usr/local/bin/node --version`.
- Java 25 LTS (Temurin) catalog entry with a live Adoptium installer redirect and a `release`-file version probe; pkg installs now allow the managed `/Library` and `/usr/local` paths.
- Daily catalog refresh workflow: updates Python, Node and Cursor, signs with `CATALOG_SIGNING_KEY`, opens/updates a review PR and runs a live catalog check.
- New docs landing page and custom mdBook theme with a quickstart, grouped guides/reference navigation, install tabs and a hero terminal.
- No-root mode guide, troubleshooting page and the v0.1 release checklist.
- `status --json` and the protocol `StatusReport`: engine version, last run, pending updates, deferrals left and last error, read from the state file without network access.
- Managed profile support for `com.helloworldpc.hammer-control`: deferrals, deadline, countdown, quiet hours, allowed apps and catalog URL.
- Jamf packaging: engine/helper/LaunchDaemon/LaunchAgent pkg, postinstall daemon bootstrap, optional Developer ID signing and notarization, and Extension Attribute scripts.
- `plan` and `run` commands: one prompt for pending apps, 1 hour / 4 hours / tomorrow deferrals, a five-day deadline, a five-minute countdown, and Cmd+Q as a one-hour deferral.
- Silent installs for closed apps and for runs with no console user, with a swiftDialog banner after a silent install.
- Quiet hours, best-effort Focus/presentation suppression, and blocking-process quit/force-quit before install.
- Atomic state in `~/Library/Application Support/hammer-control/state.json` for deferrals, deadlines, last run and last error, plus `HAMMER_CONTROL_NOW_UNIX` and shortened-countdown test overrides.
- swiftDialog JSON/command-file driver, console-user detection, and process helpers in the macOS adapter.
- Brave compares `CFBundleVersion` and the Sparkle build number, avoiding the mismatched short-version schemes.
- `installed_version_key` and `sparkle_feed.prefer_build_version` catalog options, plus `scripts/resign-catalog.sh` for the pinned-feed re-sign step.
- Multi-key release trust roots: `HAMMER_CONTROL_CATALOG_PUBKEY` accepts comma-separated keys for rotation, and a catalog is accepted if any key verifies it.
- `scripts/release-build.sh` refuses to build a release that trusts the committed dev catalog key.
- CI release gate checks that a dev-signed, untrusted-key, unsigned-directory or tampered catalog is refused.
- Full catalog schema and loader: per-arch download URLs, installer types, expected Team ID, optional SHA-256, blocking processes, minimum macOS, and four version sources.
- Ed25519-signed catalog manifests with `catalog keygen`, `catalog build` and `catalog verify`. Release builds embed the public key and refuse unsigned or tampered manifests.
- `check` command: installed vs latest version, per-app status, and a working Slack entry.
- macOS installed version lookup from `Contents/Info.plist`.
- Universal macOS build and `mdbook build docs` in CI.
- Catalog, signing and CLI documentation.
- Downloads stream to `~/Library/Caches/hammer-control/downloads` with SHA-256 and a size cap.
- User-mode `dmg` and `zip` installers with atomic replacement in `~/Applications`.
- `codesign`, `pkgutil` and `spctl` verification with Team ID and optional SHA-256 enforcement.
- `pkg` and `pkg in dmg` verification, reported as needing the root helper instead of installing.
- `install <app>` with `--user-mode` and `--dry-run`, plus a Chrome dmg reference entry.
- Downloads use a dedicated client with no total timeout; connections and reads are bounded instead.
- User mode fails closed when `HOME` is unset, and catalog paths containing `..` are rejected.
- Copied app bundles are re-verified before replacement; failed copies are cleaned up.
- Added installer rejection, copy-cleanup and SHA-256 mismatch tests.
- Added the root helper: Unix socket, `getpeereid`/`LOCAL_PEERPID` peer checks, engine code-signature checks, root-owned staging with `O_NOFOLLOW`, request logging and root installers.
- Added the engine-to-helper client; `install` without `--user-mode` now installs through the helper.
- Added the helper request/response protocol, root `pkg`, `pkg in dmg`, `dmg` and `zip` installers, and helper peer/staging tests.
- Added the full PoC catalog: Brave, Claude, Cursor, Grok Bot, Google Drive, Gemini, Firefox, Edge, Arc, Python 3.14/3.15 and Node LTS.
- Added a signed catalog manifest and public key, a per-entry catalog/signature test, and CI verification that the committed manifest matches the TOMLs.
- Added optional POST support to `vendor_json`, including Google's `)]}'` response prefix, for the Drive and Gemini update APIs.

### Security

- The security policy links to GitHub private vulnerability reporting.

### Changed

- Replaced the `list` command with `check` and expanded the catalog format.
- `install` and `run` now share one download/verify/install path.
- `Result` is now `Box<dyn Error + Send + Sync>`, so implementors of the core traits must return a `Send + Sync` error.
- Release builds refuse unsigned catalog directories and require an embedded public key.
- Catalog schema versions are checked on load, and signed manifests run the same validation as directory entries.
- `check` uses native root certificates, a 60 second deadline and a 10 MiB response cap.

## [0.0.1] - 2026-12-08

### Added

- Initial workspace scaffold: core, protocol, macOS adapter, helper and CLI stubs.
- Example catalog entry, packaging stubs and mdBook docs.

[Unreleased]: https://github.com/HelloWorld-PC/hammer-control-community/compare/v0.0.1...HEAD
[0.0.1]: https://github.com/HelloWorld-PC/hammer-control-community/releases/tag/v0.0.1
