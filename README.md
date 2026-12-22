# hammer-control

[![CI](https://github.com/HelloWorld-PC/hammer-control-community/actions/workflows/ci.yml/badge.svg)](https://github.com/HelloWorld-PC/hammer-control-community/actions/workflows/ci.yml)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/HelloWorld-PC/hammer-control-community/badge)](https://scorecard.dev/viewer/?uri=github.com/HelloWorld-PC/hammer-control-community)
[![Docs](https://img.shields.io/badge/docs-docs.hammercontrol.com-0ea5e9)](https://docs.hammercontrol.com/)
[![crates.io](https://img.shields.io/crates/v/hammer-control.svg)](https://crates.io/crates/hammer-control)
[![Licence: MIT OR Apache-2.0](https://img.shields.io/badge/licence-MIT%20OR%20Apache--2.0-blue.svg)](#licence)

Hammer Control Community is the open source engine behind Hammer Control for
macOS. It keeps Mac apps current from a signed catalog: one small TOML entry per
app with the bundle ID, Apple Team ID and download URL. It checks versions,
prompts with [swiftDialog](https://github.com/swiftDialog/swiftDialog) and
installs updates with as little root as possible. The core is OS agnostic, so
Windows and Linux can follow the Mac through their own adapters.

> **Status.** The catalog is ML-DSA-65 signed and covers more than 750 Mac
> apps. `check`, `plan`, `run` with swiftDialog deferrals, `status --json`,
> `report`, `pq-report`, `pq-attest`, posture and device activity, the MacBook handoff link,
> user-mode and helper installs, the managed profile, Jamf Pro and Jamf Now
> packaging, the `doctor` command and a bounded run history work. The pkg is
> Developer ID signed and notarized. Safari is intentionally excluded; it updates
> with macOS.

## Two editions

| Edition | What it is |
| --- | --- |
| **Community** | The public free download. Native SwiftUI menu bar app, local catalog, no control plane. |
| **Enterprise** | The same engine and app plus the control plane: fleet enrollment, policy, posture, post-quantum reports, audit evidence and managed updates. Installed from the control plane or MDM. |

## Hammer Control for macOS

Community installs one `HammerControl-Community-<version>.pkg`. It contains the
native SwiftUI menu bar app, the Rust engine, the root helper, the launchd jobs
and a private swiftDialog copy. Enterprise ships the same pieces under its own
app, helper, sockets, launch agents and profile domain. The app is the front end;
the engine stays open source. See [the menu bar app](apps/HammerMenu/README.md).

## Quick start

From crates.io (needs Rust 1.88 or newer):

```sh
cargo install hammer-control
hammer-control --help
```

Or download the macOS universal binaries (Apple Silicon and Intel) from
[GitHub Releases](https://github.com/HelloWorld-PC/hammer-control-community/releases). Each
release has a `hammer-control-<tag>-macos-universal.tar.gz` holding
`hammer-control` and `hammer-control-helper`.

From source:

```sh
git clone https://github.com/HelloWorld-PC/hammer-control-community
cd hammer-control-community
cargo run -p hammer-control -- check --catalog catalog
# APP            INSTALLED       LATEST         STATUS
# Google Chrome  158.0.8127.108  159.0.8154.59  update
# Slack          4.53.292        4.53.304       update

cargo run -p hammer-control -- install chrome --user-mode --dry-run
```

Catalog signing:

```sh
cargo run -p hammer-control -- pq keygen --out keys
cargo run -p hammer-control -- catalog build catalog --out catalog.json --pq-key keys/pq.key
cargo run -p hammer-control -- catalog verify catalog.json --pq-key keys/pq.pub
```

## How it works

```mermaid
flowchart LR
    Deploy[MDM or control plane] --> Engine["hammer-control (runs as user)"]
    Catalog[signed catalog] --> Engine
    Engine -->|prompt| Dialog[swiftDialog]
    Engine -->|install request| Helper["hammer-control-helper (root LaunchDaemon)"]
    Helper -->|verify Team ID, install| App["/Applications"]
    Engine -->|status, posture, PQ| Control[Control plane]
```

The engine reads a signed catalog manifest and decides what needs updating.
The small root helper listens on a Unix socket, accepts only the signed engine,
copies the artifact into a root-owned staging path and re-verifies it before
installing. `plan` and `run` add swiftDialog prompts, deferrals, deadlines,
quiet hours and blocking-process handling; `status --json` feeds the Jamf EAs.
See
[Security model](https://docs.hammercontrol.com/concepts/security-model/)
for what runs as root.

| Path | What |
| --- | --- |
| `crates/core` | `hammer-control-core`: catalog, signed manifest, version sources, check, download and SHA-256, version compare, policy/state, extension traits |
| `crates/protocol` | `hammer-control-protocol`: report and helper formats |
| `crates/adapter-macos` | `hammer-control-macos`: installed version lookup, signature checks, installers, swiftDialog, console/process helpers |
| `crates/helper` | `hammer-control-helper`: root helper with peer/signature auth, staging and root installs |
| `crates/cli` | `hammer-control`: the binary admins run, `check`, `plan`, `run`, `status`, `report`, `pq-report`, `pq-attest`, profile and doctor |
| `catalog/` | one TOML file per app |
| `packaging/` | pkg/launchd plists, postinstall, Jamf Now and Jamf Pro helpers |
| `docs/` | Astro Starlight documentation site |

Enterprise builds on the same core and adapter traits. The Community engine works on its own.

## Docs

Full docs: <https://docs.hammercontrol.com/>

- [Quickstart](https://docs.hammercontrol.com/getting-started/quickstart/)
- [Install](https://docs.hammercontrol.com/getting-started/install/)
- [CLI](https://docs.hammercontrol.com/reference/cli/)
- [Catalog format](https://docs.hammercontrol.com/reference/catalog-format/)
- [No-root mode](https://docs.hammercontrol.com/guides/no-root/)
- [Jamf deployment](https://docs.hammercontrol.com/guides/jamf/)
- [Mac app](https://docs.hammercontrol.com/guides/mac-app/)
- [Utilities](https://docs.hammercontrol.com/guides/utilities/)
- [Troubleshooting](https://docs.hammercontrol.com/troubleshooting/)
- [Security model](https://docs.hammercontrol.com/concepts/security-model/)
- [Architecture](https://docs.hammercontrol.com/reference/architecture/)

Build them locally with `cd docs && npm ci && npm run build` (Node 22, output in `docs/dist`).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Report security problems privately as
described in [SECURITY.md](SECURITY.md).

## Licence

Dual licensed under [MIT](LICENSE-MIT) or [Apache-2.0](LICENSE-APACHE), at your option.
