---
title: Installomator discovery
description: "How the weekly job tracks Installomator labels, measures coverage and proposes new catalog entries."
---

Installomator maintains the largest public set of macOS app install recipes. hammer-control uses it as a **discovery source**, not as a runtime dependency. The weekly job reads the labels, ranks the apps, compares them with `catalog/` and opens a review PR with a bounded batch of new entries.

## What runs

The `installomator coverage` workflow runs every Monday at `07:41 UTC`, and can be started by hand:

```sh
gh workflow run installomator-coverage.yml -f drafts=20 -f max_rank=500
```

It reads three public inputs:

| Input | Why |
| --- | --- |
| Installomator `fragments/labels/*.sh` | The upstream app list, installer type, Team ID and blocking processes |
| Homebrew `cask.json` | Bundle ID hints, install path, download URLs and architecture variants |
| Homebrew cask analytics (365d) | A popularity proxy for ranking the apps |

The label tarball is parsed as text. **No Installomator code is executed.** Only static fields such as `name`, `type`, `expectedTeamID` and `blockingProcesses` are read.

## What it produces

- `coverage/installomator.json` — a deterministic snapshot of every label, its rank, status and the catalog id that covers it.
- A Markdown report in the workflow summary and as the `installomator-coverage` artifact.
- A review PR on the `installomator-coverage` branch with up to `drafts` new TOML entries.
- A rolling issue titled **Installomator coverage report** so the gap is visible without reading a workflow log.

The report separates:

| Status | Meaning |
| --- | --- |
| `covered` | A catalog entry already matches the label, by alias, bundle ID or name. |
| `candidate` | Metadata is complete; a draft can be generated. |
| `needs_metadata` | A bundle ID, Team ID, URL or supported installer type is missing. |
| `unsupported` | The installer type is outside the catalog (for example `tar.xz`). |
| `ignored` | Explicitly out of scope: CLI tools, reset tools, pre-release channels or duplicates. |

## The top-500 target

`--max-rank 500` drafts only apps inside the first 500 by the popularity proxy. The report prints the same number, for example:

```text
Top 500 coverage: 44/500 (8.8%)
```

Homebrew install counts are a **developer-skewed proxy**, not a market ranking. The ordering lives in one function (`classify` and `summarize`) and can be replaced with a private fleet ranking without changing the rest of the pipeline.

## Promoting a draft

The workflow adds drafts to `catalog/` and signs the manifest when `CATALOG_SIGNING_KEY` is available. Without the secret it writes them to `catalog-drafts/` instead. Either way, a new app needs a human review before merge.

Review checklist:

- `bundle_id` matches the app bundle. Homebrew's `uninstall.quit` is a strong hint, not proof; Office suites and updater bundles are rejected automatically.
- `expected_team_id` matches a signed build. The value comes from the Installomator label; spot-check it with `codesign -dv --verbose=4`.
- `install_path` is the real app location, normally under `/Applications`.
- `download_url` serves a file, not an HTML page. The workflow checks drafts with `--verify-urls`.
- `installer_type` matches the served artifact. A `.zip` URL is not installed as a `dmg`.
- `install_mode = "update_only"` for licensed or paid apps that must not be installed on a clean Mac.
- The entry is valid:

```sh
cargo run -p hammer-control -- catalog lint catalog
cargo run -p hammer-control -- catalog build catalog --out /tmp/catalog.json
cargo run -p hammer-control -- catalog check catalog
```

## Running it locally

```sh
python3 scripts/installomator_coverage.py \
  --state coverage/installomator.json \
  --report coverage-report.md \
  --drafts /tmp/drafts \
  --draft-limit 20 \
  --max-rank 500 \
  --verify-urls
```

Useful flags:

| Flag | Purpose |
| --- | --- |
| `--labels-dir` | Read a local Installomator checkout instead of downloading it. |
| `--casks-json`, `--analytics-json` | Read local snapshots for offline runs. |
| `--no-network` | Fail instead of fetching; requires local inputs. |
| `--max-rank` | Limit drafts to the most popular apps. |
| `--verify-urls` | Drop draft URLs that return HTML or a broken response. |
| `--update-homebrew-map` | Add new `id → cask` pairs so the daily refresh keeps their URLs current. |

## Overrides

`scripts/installomator-overrides.json` is the human-maintained part:

- `aliases` maps a label to an existing catalog id.
- `duplicate_of` collapses channel and variant labels onto one app.
- `ignore` records why a label is out of scope.
- `preferred_casks` resolves ambiguous app names.
- `bundle_ids` supplies a bundle ID when Homebrew does not expose one.
- `update_only` marks licensed apps that must not be installed where absent.
- `id_overrides`, `name_overrides` and `install_path_overrides` tune generated drafts.

Every override is a reviewed change. That is where the judgment lives; the script only automates discovery.

## Relationship to the daily refresh

The daily [`catalog refresh`](/hammer-control/guides/catalog-refresh/) job keeps existing entries' download URLs current. This job grows the catalog. New entries use the Homebrew cask API as a moving version source, and the coverage job adds them to `scripts/homebrew-casks.json` so the daily refresh can update their URLs.

## Next

- [Catalog refresh](/hammer-control/guides/catalog-refresh/) for the daily URL/version job.
- [Catalog format](/hammer-control/reference/catalog-format/) for every field in a draft.
- [Catalog coverage](/hammer-control/guides/coverage/) for the private fleet matrix.
