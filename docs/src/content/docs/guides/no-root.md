---
title: No-root mode
description: "Install dmg and zip apps into ~/Applications with no helper and no root."
---

`--user-mode` keeps the engine away from `/Applications` and the root helper. It is useful for a single Mac, a test account or a fleet where the pkg path is not available yet.

```sh
hammer-control check --user-mode --catalog catalog/catalog.json --catalog-key catalog/catalog.pub
hammer-control install chrome --user-mode --catalog catalog/catalog.json --catalog-key catalog/catalog.pub
hammer-control plan --user-mode --catalog catalog/catalog.json --catalog-key catalog/catalog.pub
hammer-control run --user-mode --catalog catalog/catalog.json --catalog-key catalog/catalog.pub
```

## What works

- `dmg` and `zip` apps install into `~/Applications`.
- Downloads stay in `~/Library/Caches/hammer-control/downloads`.
- Signatures and Team IDs are verified before the copy.
- `run` uses the same deferrals, deadlines, quiet hours and dialogs as root mode, but installs into the user's home.
- State is still under `~/Library/Application Support/hammer-control-<edition>/state.json` for an installed pkg, or `hammer-control/` for a standalone CLI build.

`HOME` must be set. Without it the engine fails closed instead of falling back to `/Applications` or a shared temporary directory.

## What does not

- `pkg` and `pkg_in_dmg` apps are downloaded and verified, then reported as not installed because they need the helper. They are not installed in user mode. This includes Slack, Firefox, Edge, Google Drive, Java and the upstream Python and Node pkg entries. The message names the fix: run the same command without `--user-mode` to use the root helper. A `run` records that as a failed update and retries it on the next run; a single `install` reports the same reason without a retry.
- User-level Python and Node managers (`uv` and `fnm`) are not managed in this PoC. The catalog targets the python.org and nodejs.org pkg layouts, and a `uv`- or `fnm`-managed interpreter is reported as not installed rather than overwritten.
- The root helper and `/Applications` are not touched.
- Homebrew and nvm installs are not managed by this catalog. The entries target the upstream python.org and nodejs.org pkg layouts; a Homebrew Python or an nvm Node is a different install and is reported as not installed.

## Filtering apps

```sh
hammer-control run --user-mode --app chrome \
  --catalog catalog/catalog.json --catalog-key catalog/catalog.pub
```

A user-mode run with the full catalog reports the pkg-only apps as not installed because they need the helper, then retries them next run. For a quiet single-app test, scope the run with `--app` (repeatable) or use the profile `allowed_apps` list.

## Next

- [Install](/getting-started/install/) for the pkg path.
- [Deferrals and policy](/concepts/policy/) for the prompt behaviour.
- [Security model](/concepts/security-model/) for what user mode verifies.
