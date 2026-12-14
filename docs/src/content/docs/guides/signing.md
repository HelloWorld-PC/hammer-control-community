---
title: Catalog signing
description: "Generate keys, sign and verify the catalog, embed a release key and rotate trust roots."
---

## Generate a key pair

```sh
hammer-control catalog keygen --out keys
```

```text
wrote keys/catalog.key
wrote keys/catalog.pub
```

`catalog.key` is written with mode `0600` on Unix. The command refuses to overwrite an existing key pair.

Keep the private key out of the repo. The development key lives at `~/.config/hammer-control/catalog/catalog.key`; a release key belongs in a secret manager.

## Build and sign

```sh
hammer-control catalog build catalog --out catalog.json --key keys/catalog.key
```

```text
wrote catalog.json (15 apps, signed)
```

Without `--key`, the output is an unsigned manifest for inspection. Release builds refuse unsigned manifests.

## Verify

```sh
hammer-control catalog verify catalog.json --key keys/catalog.pub
```

```text
ok: 15 apps, schema version 1
```

Exits non-zero if the signature is missing or does not match. Verification also checks the schema version and runs the same entry validation as the directory loader.

## Debug builds

Debug builds can use the committed catalog directly:

```sh
hammer-control check --catalog catalog/catalog.json --catalog-key catalog/catalog.pub
```

A TOML directory is accepted only in debug builds:

```sh
hammer-control check --catalog catalog
```

## Release builds

Release builds embed the public key at compile time:

```sh
HAMMER_CONTROL_CATALOG_PUBKEY="$(cat catalog/catalog.pub)" \
  cargo build --release -p hammer-control -p hammer-control-helper
```

Then a released binary needs only the manifest:

```sh
hammer-control check --catalog catalog/catalog.json
```

:::caution[The committed key is a development key]
Do not ship `catalog/catalog.pub` as the release trust root. Use a separate release key and follow the [release key ceremony](/hammer-control/guides/release-key/). `scripts/release-build.sh` refuses to build when `HAMMER_CONTROL_CATALOG_PUBKEY` contains the development key.
:::

## Multiple keys and rotation

`HAMMER_CONTROL_CATALOG_PUBKEY` accepts one or more hex public keys separated by commas or newlines. A manifest is accepted if any trusted key verifies it.

## Sign the update manifest

The app checks `HammerControl-latest.json` before an update. Sign the exact bytes with a dedicated key, not the catalog key:

```sh
hammer-control catalog sign-manifest \
  --key release/update.key \
  --file HammerControl-latest.json \
  --out HammerControl-latest.json.sig
```

The release publishes both files. The app embeds the public key and refuses a manifest without a valid signature.

The overlap sequence:

1. Generate key B and store it.
2. Publish release N+1 with `HAMMER_CONTROL_CATALOG_PUBKEY=A,B`.
3. Sign the catalog with B and publish it.
4. Publish release N+2 with `HAMMER_CONTROL_CATALOG_PUBKEY=B`.
5. Retire key A.

[Catalog trust](/hammer-control/concepts/catalog-trust/) explains why the overlap is necessary.

## Re-sign the committed catalog

After editing a TOML entry, rebuild and replace the committed manifest:

```sh
scripts/resign-catalog.sh
hammer-control catalog verify catalog/catalog.json --key catalog/catalog.pub
```

The script uses `HAMMER_CONTROL_CATALOG_KEY` or the default development key path. CI's catalog-drift job fails when `catalog/catalog.json` does not match the TOML entries.

## The daily refresh key

The refresh workflow signs with `CATALOG_SIGNING_KEY` and verifies against `catalog/catalog.pub`. The secret holds the private half of the development key. A production deployment should move this job to the release key after the ceremony. See [Catalog refresh](/hammer-control/guides/catalog-refresh/).

## Next

- [Catalog format](/hammer-control/reference/catalog-format/) for the entry fields.
- [Catalog trust](/hammer-control/concepts/catalog-trust/) for the trust model.
- [Security model](/hammer-control/concepts/security-model/) for the release-key ceremony.
