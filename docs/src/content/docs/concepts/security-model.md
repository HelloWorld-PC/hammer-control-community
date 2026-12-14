---
title: Security model
description: "What runs as root, what the helper refuses, how the catalog is signed, and what is still on the roadmap."
---

:::note[Status]
hammer-control is at 0.2.5. The helper, the Jamf pkg, `run`, deferrals, `status --json` and protected release catalog signing are implemented. Developer ID signing, notarization and the real `sudo` helper validation are complete; the two-Mac pilot acceptance is the remaining PoC step.
:::

## Privilege boundary

The design splits the work in two:

- **`hammer-control`** runs unprivileged. It reads the catalog, compares versions, decides what to update and talks to the user.
- **`hammer-control-helper`** is a small root LaunchDaemon (`com.helloworldpc.hammer-control.<edition>.helper`). Its only job is to verify an app's signature against the Team ID in the catalog and install it.

Keeping the root side tiny keeps the code that can harm the machine small and easy to review.

## What runs as root today

- **`hammer-control` never needs root.** `check` reads the catalog, local `Info.plist` files and the version-source URLs. It writes nothing. A signed manifest is verified before any entry is used.
- **`install --user-mode`** downloads to `~/Library/Caches/hammer-control-<edition>/downloads`, verifies the SHA-256 when the catalog pins one, checks the app or installer signature and Team ID with `codesign`, `pkgutil` and `spctl`, and writes only to `~/Applications`. `pkg` apps are verified and reported, not installed. User mode fails closed when `HOME` is unset; it never falls back to `/Applications` or `/tmp`.
- **`install` without `--user-mode`** downloads and verifies as the user, then asks the helper to install. The engine sends the signed catalog and the app id. The helper verifies the catalog signature with its own embedded key and derives the install spec from the signed entry. The request cannot choose the Team ID or path.
- **`hammer-control-helper`** listens on `/var/run/hammer-control-<edition>/helper.sock`. It checks `getpeereid` and `LOCAL_PEERPID`, refuses root peers, resolves the caller with `proc_pidpath`, and requires the engine's code-signing identifier and (in release builds) Team ID. It copies the artifact into a root-owned staging directory with `O_NOFOLLOW`, verifies it against the signed catalog entry, installs it with the root installers, cleans up, and logs every request to `/var/log/hammer-control-<edition>-helper.log`. The socket directory must be root-owned and not a symlink. The pre-auth read timeout is 5 seconds and at most 16 connections are handled at once.

## Catalog signing

The catalog is compiled to JSON and signed with Ed25519. The repo commits the signed `catalog/catalog.json` and the public `catalog/catalog.pub`; the development private key stays outside the repo at `~/.config/hammer-control/catalog/catalog.key`.

A release build embeds the public key with `HAMMER_CONTROL_CATALOG_PUBKEY`. An unsigned or tampered manifest is refused. A directory of TOML files is accepted only in debug builds. A runtime `--catalog-key` is accepted only when the build has no embedded key, so a GitHub release binary cannot be redirected; a `cargo install` build can be given the published key.

:::caution[The committed key is a development key]
The committed key and manifest are the development trust root. CI verifies the committed catalog for drift; it cannot detect rotation of the committed key. Production releases must embed the release public key from a protected variable or secret, never read `catalog/catalog.pub` as the trust root. The release workflow refuses to run when `HAMMER_CONTROL_CATALOG_PUBKEY` is missing or is the development key.
:::

`HAMMER_CONTROL_CATALOG_PUBKEY` accepts one or more hex public keys separated by commas or newlines. A manifest is accepted if any trusted key verifies it. `scripts/release-build.sh` refuses to build when the value includes the committed development key.

`hammer-control-helper` embeds the same key. It verifies the signed catalog attached to each install request, so a request cannot supply its own Team ID or install path.

## Post-quantum signatures

TLS is hybrid post-quantum (`X25519MLKEM768`). Release signatures are
ML-DSA-65:

- release catalogs carry only an `ml_dsa_65` signature
- the helper requires it when the build embeds `HAMMER_CONTROL_PQ_PUBKEY`
- the update manifest publishes `.sig.mldsa` and the app verifies it through the
  engine
- Ed25519 remains only for local development catalogs
- the license and evidence packs still use Ed25519 until the control plane has a
  Rust ML-DSA signer

See [Post-quantum signatures](/hammer-control/guides/post-quantum/).

## Update manifest signing

`HammerControl-latest.json` is signed with a dedicated Ed25519 key, separate from the catalog key. The release publishes `HammerControl-latest.json.sig`. The app verifies the signature over the exact manifest bytes before reading the version, URL or checksum. It then verifies the SHA-256, the exact signing team, notarization and the version inside the package.

Sign a manifest with the release CLI:

```sh
hammer-control catalog sign-manifest   --key "$HOME/.config/hammer-control/update.key"   --file HammerControl-latest.json   --out HammerControl-latest.json.sig
```

The public key is embedded in the app. The private key exists only in the release secret store.

### Release key storage

- Generate the release key pair once on an offline or access-controlled Mac with `hammer-control catalog keygen`.
- Store the private key in the organisation's secret manager, not in the repo. Only release managers should be able to read it.
- Put the public key in the protected release workflow variable or environment, not in a PR-controlled file.
- The repo commits only the development public key and catalog.

### Rotation

Rotation uses an overlap release so existing clients are not stranded:

1. Generate key B and store it.
2. Publish release N+1 with `HAMMER_CONTROL_CATALOG_PUBKEY=A,B`.
3. Sign the catalog with B and publish it. Clients on N+1 accept it; clients on N cannot until they receive N+1.
4. Publish release N+2 with `HAMMER_CONTROL_CATALOG_PUBKEY=B`.
5. Retire key A after the fleet is on N+1 or later.

The multi-key path is covered by the `release-catalog` CI job: a catalog signed with either throwaway key passes, and a catalog signed with an untrusted or development key is refused.

## Helper validation

Validated on a real Mac on 2026-12-10 with the signed `0.1.8` pkg plus the fixes from `#16`:

| Check | Result |
| --- | --- |
| `pkg` install (`java-25`) | Installed to `/Library/Java/JavaVirtualMachines/temurin-25.jdk` |
| `pkg_in_dmg` install (`google-drive`) | Installed to `/Applications/Google Drive.app` |
| Non-engine caller (`nc`) | Refused: identity `com.apple.nc` is not the engine |
| Tampered pkg | Refused and logged by the helper |
| Root staging | `0700`, not writable by the user |
| Helper log | Records request id, app, uid, pid and result |

The validation found and fixed three real bugs: the root staging copy had no `.pkg` extension, the DMG scan followed `.TemporaryItems`, and the helper had no `HOME` for the DMG mount cache. All three have regression tests.

The tamper test used a temporary harness signed with the engine identifier. It was deleted after the run and is not distributed.

## Not yet implemented

- **Protected release catalog key.** The release workflow reads `vars.HAMMER_CONTROL_CATALOG_PUBKEY` when set, but the protected key ceremony has not been performed. See [Release key ceremony](/hammer-control/guides/release-key/). Until it is, the release falls back to the committed development key.
- **Developer ID signing and notarization in CI.** Planned for deployment.
- **Two-Mac Jamf pilot (`#21`).** Apple silicon and Intel, with a 48-hour unattended run.

## No-root mode

`dmg` and `zip` apps install into `~/Applications` without the helper. `pkg` apps and root installs into `/Applications` use the helper, which re-downloads nothing: the engine hands it the already downloaded artifact, the helper copies it into its root-owned staging path and re-verifies it there.

## Signing and notarization

The private enterprise release workflow signs and notarizes the pkg with the Developer ID certificates and notary key. The public release workflow does the same when package signing is enabled. Local development builds remain ad hoc signed.

**Your own Macs.** An ad hoc signature is enough. The engine must carry the identifier the helper expects:

```sh
codesign --force --sign - --identifier com.helloworldpc.hammer-control \
  /usr/local/bin/hammer-control-<edition>
codesign --force --sign - --identifier com.helloworldpc.hammer-control.<edition>.helper \
  /usr/local/libexec/hammer-control-helper
```

A debug helper accepts an ad-hoc engine with that identifier. A release helper must be built with `HAMMER_CONTROL_TEAM_ID` and requires the matching Team ID.

If macOS blocks a binary you downloaded in a browser, remove the quarantine flag:

```sh
xattr -d com.apple.quarantine <file>
```

**Managed fleets.** Use Developer ID and notarize, so Gatekeeper and MDM trust the package:

```sh
codesign --force --options runtime --timestamp \
  --sign "Developer ID Application: <Your Org> (<TEAMID>)" \
  hammer-control hammer-control-helper
# build the pkg with the signed binaries, then:
productsign --sign "Developer ID Installer: <Your Org> (<TEAMID>)" \
  hammer-control-0.2.5.pkg hammer-control-0.2.5-signed.pkg
xcrun notarytool submit hammer-control-0.2.5-signed.pkg \
  --keychain-profile <profile> --wait
xcrun stapler staple hammer-control-0.2.5-signed.pkg
```

## Reporting a vulnerability

Do not open a public issue. Use GitHub's [private vulnerability reporting](https://github.com/HelloWorld-PC/hammer-control-community/security/advisories/new).
