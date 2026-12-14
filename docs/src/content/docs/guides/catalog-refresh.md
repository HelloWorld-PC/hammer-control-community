---
title: Catalog refresh
description: "The daily job that updates moving vendor targets, signs the catalog and opens a review PR."
---

The catalog is not static. Python, Node and Cursor publish moving targets whose version and installer URL change without a hammer-control release.

The `catalog refresh` workflow checks them daily and opens or updates a PR. Routine URL and version changes auto-merge after a verification gate; anything unusual waits for a human.

## Schedule

- **Cron:** every day at `00:17 UTC` (02:17 or 03:17 in Europe/Athens, depending on DST).
- **Manual:** `gh workflow run catalog-refresh.yml`.

## What it does

1. Checks out the repo with a token that can push and open PRs.
2. Runs `hammer-control check --json` over every signed catalog entry. The report is passed to the refresh script and is the source of truth for "verified".
3. Runs `scripts/refresh-catalog.py`, which:
   - updates Python, Node, Cursor, Sublime, draw.io and Homebrew-backed URLs,
   - writes per-architecture `sha256_*` values from the Homebrew cask API,
   - records `published_at` from draw.io and Sparkle appcasts,
   - stamps `last_verified_at` on entries that changed or are more than seven days old.
4. Detects whether `catalog/` changed.
5. Signs the refreshed catalog with `CATALOG_SIGNING_KEY` and verifies it against `catalog/catalog.pub`.
6. Runs a live `check` against the signed manifest and fails on any error row.
7. Runs `scripts/verify_catalog_refresh.py`, which compares the refreshed catalog with the pre-refresh commit.
8. Force-pushes the `catalog-refresh` branch and opens or updates the PR.
9. If the gate passed, `CATALOG_AUTO_MERGE` is `true` and `CATALOG_REFRESH_TOKEN` is set, enables auto-merge. GitHub merges when every required check is green.
10. Without a PAT, dispatches `ci.yml` on the branch as a fallback, because a `GITHUB_TOKEN` push does not trigger `pull_request` workflows.

The script prints a summary — updated, verified only, failed and stale. An entry
that cannot be verified keeps its old `last_verified_at`; after 14 days it is
listed in a rolling **Catalog freshness report** issue.

## Auto-merge and the verification gate

A routine refresh merges itself; anything else waits for a human. The gate allows:

- `download_url` values,
- `version_source.url` when the source type is unchanged,
- `sha256`, `sha256_arm64`, `sha256_x86_64` and `sha256_universal`,
- `published_at` and `last_verified_at`,
- a version that moves forward.

It refuses:

- an app added or removed,
- `expected_team_id`, `bundle_id`, `install_path`, `installer_type`, `install_mode`, `managed_by`, `installed_version_key`, `min_os`, `blocking_processes`, `vendor`, `homepage_url`, `support_url`, `release_notes_url`, `category`, `tags`, `channel`, `self_updating`, `pkg_receipt_id`, `requires_restart`, `relaunch_apps` or `eol_date` changed,
- a `version_source.type` change or a different set of download URL keys,
- a version regression,
- a URL host change, a non-HTTPS URL or a live check that does not return a file,
- a missing signature.

Metadata is deliberately review-only. The nightly job updates freshness,
digests and URLs; it does not silently rewrite policy or identity.

Auto-merge needs three things:

| Setting | Value |
| --- | --- |
| Repository variable `CATALOG_AUTO_MERGE` | `true`; unset or `false` disables merging |
| Secret `CATALOG_REFRESH_TOKEN` | fine-grained PAT with `contents`, `pull-requests` and `actions` write |
| Repository setting | auto-merge enabled |

Without the PAT, GitHub leaves a bot-authored PR's checks at `action_required`, so the workflow does not attempt a merge. The gate never bypasses branch protection: it uses native auto-merge, so every required check still runs. A refused refresh is still pushed, and the PR body names the reason. The PAT needs commit-status write access so the gate result can be published.

A gate-passed commit carries a `catalog-gate` commit status with state `success`. The status is bound to the refreshed head SHA, not to the editable PR body. Because `main` requires branches to be up to date, a push to `main` while a refresh PR is open triggers `catalog-refresh-keep-current.yml`: it reads the status for the current head, updates the branch unconditionally and re-arms auto-merge. A refused PR is left for review and is never armed.

## The signing secret

`CATALOG_SIGNING_KEY` holds the private catalog key. The workflow writes it to a temp file with mode `0600`, signs, verifies and removes the file.

The public half is `catalog/catalog.pub`, the development key committed to the repo. A production deployment should move this job to the protected release key after the ceremony described in [Catalog trust](/hammer-control/concepts/catalog-trust/).

:::caution[Do not rotate the key by accident]
Rotating the committed key strands clients that embed the old public key. Follow the overlap sequence in [Catalog trust](/hammer-control/concepts/catalog-trust/#rotation), and never replace `catalog/catalog.pub` in a PR that only means to refresh versions.
:::

## Discovering new apps

The daily job only refreshes entries that already exist. New applications come from the weekly [Installomator discovery](/hammer-control/guides/installomator/) job, which compares upstream labels with `catalog/`, ranks the gap and opens a review PR with a bounded batch of drafts.

## What is automated

The refresh script updates entries with a moving vendor target and verifies
everything else without rewriting it. Claude and Grok remain pinned and need
manual review when their feeds change. The PR reports "verified only" separately
from "updated", so the catalog does not claim URL automation it does not have.

For the vendor-specific entries the script cannot update, the next step is a
per-vendor adapter for the largest vendors. A `download_url_template` with
`{version}` can follow for simple version-in-URL cases, rather than a larger
pile of one-off Python.

## Inspecting the diff

Every successful catalog load writes a bounded snapshot under
`~/Library/Caches/hammer-control/catalog/` (30 files or seven days). Review a
refresh before merging:

```sh
hammer-control catalog diff --since yesterday --format markdown --out catalog-diff.md
hammer-control catalog diff --from ./previous-catalog.json --to catalog/catalog.json --format json
hammer-control catalog export --format markdown --out catalog-export.md
```

`--since` checks the local snapshots first, then falls back to
`git rev-list --before` for `catalog/catalog.json`. `--from` and `--to` accept a
path or URL. The report calls out Team ID changes separately from version and
URL changes, and the full catalog appendix makes it self-contained.

The refresh workflow attaches `catalog-diff.md` and `catalog-diff.json` to the
run as the `catalog-diff` artifact and puts the summary in the PR body.

## Making the fleet check now

The LaunchAgent wakes hourly and respects `check_interval_hours`. To force a
check after a refresh, run as the logged-in user, not as root:

```sh
launchctl asuser "$(stat -f%u /dev/console)" \
  /usr/local/bin/hammer-control run --force
```

Verify the Mac saw the new catalog:

```sh
hammer-control status --json | jq '.catalog, .next_check'
```

## Running it locally

```sh
python3 scripts/refresh-catalog.py
git diff -- catalog
scripts/resign-catalog.sh
hammer-control catalog verify catalog/catalog.json --pq-key catalog/catalog.pub
```

`scripts/resign-catalog.sh` uses `HAMMER_CONTROL_CATALOG_KEY` or the default development key path.

## Next

- [Catalog signing](/hammer-control/guides/signing/) for the key commands.
- [Catalog trust](/hammer-control/concepts/catalog-trust/) for the trust model.
- [Catalog format](/hammer-control/reference/catalog-format/) for the fields the script edits.
