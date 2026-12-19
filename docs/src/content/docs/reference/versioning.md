---
title: Versioning and releases
description: "How Hammer Control versions the app, engine, helper and pkg, publishes release notes and ships updates."
---

Hammer Control uses one product version across the menu bar app, the Rust
engine, the root helper and the installer pkg.

## Semantic versioning

`MAJOR.MINOR.PATCH`

| Change | Version |
| --- | --- |
| Incompatible state, policy, protocol or API change | Major |
| New feature, backward compatible | Minor |
| Fix, documentation or catalog-only change | Patch |

The app, engine, helper and pkg always share the same version. A `HammerControl-Community.pkg`
built for `0.4.11` contains a `0.4.11` app and a `0.4.11` engine. The build script
refuses a mismatch.

Separate schema versions cover data formats:

- catalog `schema_version`
- status JSON fields
- state file fields, which are extended with serde defaults and never silently
  reset
- API paths such as `/v1` and `/v1/compliance`

## Changelog

`CHANGELOG.md` is the source of release notes. Every release has a section:

```markdown
## [0.4.11] - 2026-12-18

### Added
- Status reports carry the install source per app and list duplicate bundle copies found on disk.
```

The release workflow extracts the section for the tag and uses it in two places:

- the app bundle, for **What's new**
- the update manifest, so an available update can show its notes before install

## Release assets

A tagged release publishes:

| Asset | Purpose |
| --- | --- |
| `HammerControl-Community-<version>.pkg` | Community installer |
| `HammerControl-Community.pkg` | Community installer alias for the latest release |
| `HammerControl-latest.json` | Community update manifest |
| `HammerControl-latest.json.sig.mldsa` | ML-DSA-65 signature over the manifest |
| `hammer-control-<tag>-macos-universal.tar.gz` | Engine archive for advanced users |
| `catalog.json`, `catalog.pub` | Signed release catalog and public key |
| `sbom.cdx.json`, `.sigstore`, `.intoto.jsonl` | Supply-chain evidence |

Enterprise packages are published by the private release workflow from the control plane.

Manifest shape:

```json
{
  "version": "0.4.11",
  "min_macos": "13.0",
  "channel": "stable",
  "edition": "community",
  "pkg_url": "https://github.com/HelloWorld-PC/hammer-control-community/releases/download/v0.4.11/HammerControl-Community.pkg",
  "pkg_sha256": "<sha256>",
  "release_url": "https://github.com/HelloWorld-PC/hammer-control-community/releases/tag/v0.4.11",
  "published_at": "2026-12-18T00:00:00Z",
  "notes": "## What's new ..."
}
```

The app fetches the manifest from the latest release. It never trusts the
download alone:

1. Compare the manifest version with the installed version.
2. Download the pkg into the user cache.
3. Verify the SHA-256 from the manifest.
4. Verify the pkg signature and notarization with `pkgutil` and `spctl`.
5. Open the pkg in Installer for the administrator prompt.

The app does not install a pkg silently.

## Update behavior

- **Check automatically** is on by default and can be turned off in Settings.
- The check runs at launch and at most once every 24 hours.
- A manual **Check for updates** always runs.
- The app shows the new version and its notes before install.
- The installed app and engine must match. A mismatch shows a warning in Health
  and Settings and points to the matching `HammerControl-Community.pkg` or Enterprise pkg.

## Release checklist

1. Update `CHANGELOG.md` under `[Unreleased]` while developing.
2. Move the section to `[x.y.z]` for the release.
3. Run `cargo fmt`, `cargo clippy`, `cargo test --workspace`.
4. Run `swift test` and `swift build -c release`.
5. Build one pkg with the release notes and verify the engine version matches.
6. Tag `vX.Y.Z`.
7. The release workflow signs, notarizes and staples the pkg, generates the
   manifest and uploads both.
8. Install the pkg on a clean Mac, check Health and the update check.

## Compatibility promise

- Patch releases do not change the state file shape in a way that loses
  deferrals or history.
- Minor releases add fields with defaults and keep old state readable.
- Major releases may require a migration and will say so in the release notes.
- The menu bar app refuses to claim a different engine version is installed.
