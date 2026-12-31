---
title: Contributing a catalog entry
description: "How to add, verify and deprecate an app in the signed catalog."
---

# Contributing a catalog entry

One app is one TOML file in `catalog/`. The id is the file stem.

## Add an entry

```toml
id = "slack"
name = "Slack"
bundle_id = "com.tinyspeck.slackmacgap"
install_path = "/Applications/Slack.app"
installer_type = "pkg"
expected_team_id = "BQR82RBBHL"
blocking_processes = ["Slack"]
min_os = "13.0"
vendor = "Salesforce"
category = "communication"
self_updating = false
last_verified_at = "2026-12-13"

[download_url]
universal = "https://downloads.slack-edge.com/mac_releases/Slack.pkg"

[version_source]
type = "vendor_json"
url = "https://downloads.slack-edge.com/mac_releases/latest-mac.yml"
json_pointer = "/version"
```

When a vendor publishes separate artifacts, pin one hash per artifact:

```toml
sha256_arm64 = "…"
sha256_x86_64 = "…"
```

The engine prefers the architecture-specific hash, then
`sha256_universal`, then the legacy `sha256`. A single `sha256` remains valid
for old entries.

Every entry also needs a logo tile:

```toml
logo_url = "https://raw.githubusercontent.com/HelloWorld-PC/hammer-control-community/main/catalog/logos/<id>.png"
logo_sha256 = "…64 hex…"
```

The checked-in tiles are the real app icons extracted from the vendor
installers by `scripts/fetch_catalog_logos.py`. `scripts/logo-sources.json`
records the source URL and hash. For a runtime tool without an app bundle, use
the vendor's official logo. `scripts/normalize_logo.swift` centers vendor
artwork in the same 204×204 rounded tile with a 26px transparent margin and
RGBA alpha as the app icons. A generated monogram is only a fallback when no
official icon is reachable, and uses the same tile geometry. Run
`python3 scripts/catalog_logos.py update-hashes` after replacing a tile and
rebuild the signed catalog.

The reference catalog fills `vendor`, `homepage_url`, `category`, `tags`,
`channel` and `self_updating` where the publisher or Homebrew gives a
high-confidence value. `support_url`, `release_notes_url`, `pkg_receipt_id`,
`requires_restart` and `relaunch_apps` are filled only where the value is
reliable. `eol_date` stays empty until a vendor lifecycle date is curated.

## Verify before opening a PR

```bash
hammer-control catalog lint catalog
hammer-control catalog build catalog --out /tmp/catalog.json
hammer-control catalog verify /tmp/catalog.json --pq-key catalog/catalog.pub
hammer-control catalog export --format markdown
```

`catalog lint` reports warnings for entries that are valid but weakly pinned.
Errors block the build. The warnings include a missing pinned digest, a missing
`last_verified_at`, and a stamp older than seven days.

## What the nightly job does

The `catalog refresh` workflow runs at `00:17 UTC` every day. It first runs
`hammer-control check` over the signed catalog, then:

- refreshes Python, Node, Cursor, Sublime, draw.io and Homebrew-backed URLs,
- writes `sha256_arm64`, `sha256_x86_64` and `sha256_universal` when the Homebrew
  cask publishes a 64-hex digest; `no_check` is skipped,
- records `published_at` from draw.io's GitHub release and from Sparkle
  appcasts,
- stamps `last_verified_at` on every entry the check resolved, but only when the
  entry changed or the existing stamp is more than seven days old.

The remaining vendor-specific entries are **verified only**. They are not
URL-automated by this script. The job reports them separately instead of
claiming full automation. The next step for those apps is a per-vendor adapter for the largest
vendors; a `download_url_template` can follow for simple version-in-URL cases.

The refreshed catalog is signed, diffed, gated and opened as a PR. The gate
allows URL, version, digest and freshness-date changes. Metadata, policy, Team
ID and app-set changes still require review.

## `last_verified_at`

`last_verified_at` means the version source and catalog metadata resolved on
that date. It does **not** mean the artifact was downloaded or installed. A
failed check leaves the old stamp in place, and an entry with no successful
check for more than 14 days is listed as stale in the refresh issue.

## Review rules

- the URL must serve the artifact without a login
- `expected_team_id` must match the signed app
- `bundle_id` must match the app bundle
- `install_path` must be under `/Applications` (or `/Applications/Utilities` for a system app bundle) unless the app is a CLI tool or system-level package installed under `/Library`, `/usr`, or `/opt`
- `min_os` is the oldest macOS the current artifact supports
- blocked and managed apps keep their entry, but must not be installed
- `logo_url` must be HTTPS and `logo_sha256` must match the checked-in 256x256 PNG
- official vendor artwork needs redistribution permission; otherwise use the generated monogram

## Deprecation

- removing an app takes a deprecation note in the changelog first
- the entry stays for two minor releases with `install_mode = "unsupported"`
- after that it is removed and the removal is listed in the changelog
- a rename keeps the old id as an alias in the control plane until the next major
