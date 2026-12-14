# hammer-control

[![CI](https://github.com/HelloWorld-PC/hammer-control-community/actions/workflows/ci.yml/badge.svg)](https://github.com/HelloWorld-PC/hammer-control-community/actions/workflows/ci.yml)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/HelloWorld-PC/hammer-control-community/badge)](https://scorecard.dev/viewer/?uri=github.com/HelloWorld-PC/hammer-control-community)
[![Docs](https://img.shields.io/badge/docs-helloworld--pc.github.io%2Fhammer--control--community-0ea5e9)](https://helloworld-pc.github.io/hammer-control-community/)
[![crates.io](https://img.shields.io/crates/v/hammer-control.svg)](https://crates.io/crates/hammer-control)
[![Licence: MIT OR Apache-2.0](https://img.shields.io/badge/licence-MIT%20OR%20Apache--2.0-blue.svg)](#licence)

hammer-control is an open source engine that keeps Mac apps up to date. You
describe each app in a small TOML catalog entry (bundle ID, Apple Team ID,
download URL) and deploy the engine with Jamf. It is built to check versions,
prompt users with [swiftDialog](https://github.com/swiftDialog/swiftDialog) and
install updates with as little root as possible. It is written in Rust with an OS agnostic core,
so Windows and Linux can follow the Mac version through their own adapters.

> **Status: 0.1.8.** The reference catalog is signed and checked: Slack, Chrome,
> Brave, Claude, Cursor, Grok Bot, Google Drive, Gemini, Firefox, Edge, Arc,
> Python 3.14/3.15, Node LTS and Java 25 (Temurin). `check`, `plan`, `run` with
> swiftDialog deferrals, `status --json`, user-mode and helper installs, the
> managed profile, the Jamf pkg/launchd packaging, the `doctor` command, JSON
> output, `--app` scoping, file logging and a bounded run history all work. The
> signed/notarized pkg pipeline is in place and the two-Mac pilot remains. Safari
> is intentionally excluded; it updates with macOS.

## Hammer Control for macOS

End users install one `HammerControl.pkg`. It contains the native SwiftUI menu
bar app, the Rust engine, the root helper, the launchd jobs and a private
swiftDialog copy. The app is the front end; the engine stays open source. See
[the menu bar app](apps/HammerMenu/README.md).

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
cd hammer-control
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
    Jamf[Jamf policy] --> Engine["hammer-control (runs as user)"]
    Catalog[catalog/*.toml] --> Engine
    Engine -->|prompt| Dialog[swiftDialog]
    Engine -->|install request| Helper["hammer-control-helper (root LaunchDaemon)"]
    Helper -->|verify Team ID, install| App["/Applications"]
```

The engine reads a signed catalog manifest and decides what needs updating.
The small root helper listens on a Unix socket, accepts only the signed engine,
copies the artifact into a root-owned staging path and re-verifies it before
installing. `plan` and `run` add swiftDialog prompts, deferrals, deadlines,
quiet hours and blocking-process handling; `status --json` feeds the Jamf EAs.
See
[Security model](https://helloworld-pc.github.io/hammer-control-community/concepts/security-model/)
for what runs as root.

| Path | What |
| --- | --- |
| `crates/core` | `hammer-control-core`: catalog, signed manifest, version sources, check, download and SHA-256, version compare, policy/state, extension traits |
| `crates/protocol` | `hammer-control-protocol`: report and helper formats |
| `crates/adapter-macos` | `hammer-control-macos`: installed version lookup, signature checks, installers, swiftDialog, console/process helpers |
| `crates/helper` | `hammer-control-helper`: root helper with peer/signature auth, staging and root installs |
| `crates/cli` | `hammer-control`: the binary admins run, `status`, profile and run orchestration |
| `catalog/` | one TOML file per app |
| `packaging/` | pkg/launchd plists, postinstall and Jamf EA scripts |
| `docs/` | Astro Starlight documentation site |

Commercial extensions build on the core traits; the open build works on its own.

## Docs

Full docs: <https://helloworld-pc.github.io/hammer-control-community/>

- [Quickstart](https://helloworld-pc.github.io/hammer-control-community/getting-started/quickstart/)
- [Install](https://helloworld-pc.github.io/hammer-control-community/getting-started/install/)
- [CLI](https://helloworld-pc.github.io/hammer-control-community/reference/cli/)
- [Catalog format](https://helloworld-pc.github.io/hammer-control-community/reference/catalog-format/)
- [No-root mode](https://helloworld-pc.github.io/hammer-control-community/guides/no-root/)
- [Jamf deployment](https://helloworld-pc.github.io/hammer-control-community/guides/jamf/)
- [Troubleshooting](https://helloworld-pc.github.io/hammer-control-community/troubleshooting/)
- [Security model](https://helloworld-pc.github.io/hammer-control-community/concepts/security-model/)
- [Architecture](https://helloworld-pc.github.io/hammer-control-community/reference/architecture/)

Build them locally with `cd docs && npm ci && npm run build` (Node 22, output in `docs/dist`).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Report security problems privately as
described in [SECURITY.md](SECURITY.md).

## Licence

Dual licensed under [MIT](LICENSE-MIT) or [Apache-2.0](LICENSE-APACHE), at your option.
