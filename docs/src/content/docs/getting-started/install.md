---
title: Install
description: "Install hammer-control from crates.io, from a signed release, or from source; install the helper and verify the catalog."
---

## Install Hammer Control

For a normal Mac, download and install one package:

```sh
curl -LO https://github.com/HelloWorld-PC/hammer-control-community/releases/latest/download/HammerControl-Community.pkg
sudo installer -pkg HammerControl-Community.pkg -target /
```

That one install writes the menu bar app, the engine, the root helper, the
helper daemon, the per-user agent and the private swiftDialog copy. The app
opens in the menu bar; there is no second package and no engine path setup.

:::note[Network access]
Managed Macs must reach `api.hammercontrol.com` for reporting and Fleet Actions,
and `app.hammercontrol.com` for the web app. Cloudflare WARP and other Zero Trust
gateways need an explicit Allow policy for both hosts. A policy that blocks newly
seen domains will keep blocking them until you add that rule. The app shows a
clear error when a gateway returns a block page.
:::

Use the menu bar app for status, updates and diagnostics. The rest of this page
covers the developer, CLI and headless paths.

## From crates.io

```sh
cargo install hammer-control          # the CLI and agent
cargo install hammer-control-helper   # the root helper
```

Needs Rust 1.88 or newer. The helper is installed separately because it is the only component designed to run as root.

:::note[Catalogs need a key]
A plain `cargo install` has no embedded catalog key. Pass the published release key at runtime:

```sh
curl -LO https://github.com/HelloWorld-PC/hammer-control-community/releases/latest/download/catalog.pub
hammer-control check --catalog <catalog-url> --catalog-key catalog.pub
```

Or embed it at install time:

```sh
HAMMER_CONTROL_PQ_PUBKEY="$(cat catalog.pub)" cargo install hammer-control --locked
```

A GitHub release binary already embeds the release key and does not need the flag.
:::

## Release binaries

Every tagged release on [GitHub](https://github.com/HelloWorld-PC/hammer-control-community/releases) ships a macOS universal archive with both binaries:

```sh
TAG=v0.3.8
curl -LO "https://github.com/HelloWorld-PC/hammer-control-community/releases/download/${TAG}/hammer-control-${TAG}-macos-universal.tar.gz"
curl -LO "https://github.com/HelloWorld-PC/hammer-control-community/releases/download/${TAG}/hammer-control-${TAG}-macos-universal.tar.gz.sha256"
shasum -a 256 -c "hammer-control-${TAG}-macos-universal.tar.gz.sha256"
tar xzf "hammer-control-${TAG}-macos-universal.tar.gz"
./hammer-control --help
```

The archive contains `hammer-control` and `hammer-control-helper`. Releases also carry a cosign `.sigstore` bundle, `.intoto.jsonl` provenance and `sbom.cdx.json`. [Verify a release](/hammer-control/getting-started/verify/) covers those.

:::note[Signed and notarized]
Release binaries are signed with the HelloWorld PC Developer ID (`PU4229499S`) and the pkg is notarized and stapled by the release workflow. Verify the checksum and signatures in [Verify a release](/hammer-control/getting-started/verify/). If macOS quarantines a locally built binary, remove the attribute:

```sh
xattr -d com.apple.quarantine hammer-control
```
:::

## From source

```sh
git clone https://github.com/HelloWorld-PC/hammer-control-community
cd hammer-control
cargo build --release -p hammer-control -p hammer-control-helper
```

The binaries end up in `target/release/`.

For a release-style build, embed the catalog public key:

```sh
HAMMER_CONTROL_PQ_PUBKEY="$(cat catalog/catalog.pub)" \
  cargo build --release -p hammer-control -p hammer-control-helper
```

`scripts/release-build.sh` refuses to build with the committed *development* key, so use it for a real release. See [Catalog signing](/hammer-control/guides/signing/).

## Engine-only install (advanced)

The unified Hammer Control pkg is the normal path. For a headless Mac, a Jamf
policy that must not install the menu bar app, or a custom image, build the
engine-only pkg instead:

```sh
packaging/build-pkg.sh 0.3.8
sudo installer -pkg hammer-control-0.3.8.pkg -target /
launchctl print system/com.helloworldpc.hammer-control.helper
```

The engine-only pkg installs `hammer-control`, the helper, the LaunchDaemon and
the LaunchAgent. It does not install the menu bar app or the bundled
swiftDialog. Use the unified pkg unless you have a reason to omit the app.

To run the helper by hand for development:

```sh
sudo /usr/local/libexec/hammer-control-helper
```

:::note[Helper validated]
The helper's real `sudo` end-to-end validation (`#16`) passed on 2026-12-10: `pkg` and `pkg_in_dmg` installs, non-engine and tampered-artifact refusals, and staging permissions. See [Security model](/hammer-control/concepts/security-model/#helper-validation).
:::

## Proxies and certificates

The engine uses the macOS trust store through native root certificates. If your fleet uses a TLS-inspecting proxy, install its root CA in the System keychain so `check` can reach vendor version endpoints.

## Verify the install

```sh
hammer-control --version
hammer-control catalog verify catalog/catalog.json --pq-key catalog/catalog.pub
```

A debug build takes `--catalog-key` for the committed key. A release build embeds it and does not need the flag.

## Next

- [Quickstart](/hammer-control/getting-started/quickstart/) to plan and install your first app.
- [No-root mode](/hammer-control/guides/no-root/) if you do not want the helper.
- [Troubleshooting](/hammer-control/troubleshooting/) if the helper or signature complains.
