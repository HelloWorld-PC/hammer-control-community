---
title: Post-quantum signatures
description: ML-DSA-65 release signing with the Rust toolchain, and what macOS already covers.
---

Transport is already hybrid post-quantum. Release signatures are ML-DSA-65
(FIPS 204), with no Ed25519 path left in the product.

## What is already post-quantum

- TLS to `api.hammercontrol.com`, `app.hammercontrol.com` and
  `hammercontrol.com` negotiates `X25519MLKEM768`.
- macOS CryptoKit exposes X-Wing ML-KEM-768 for HPKE, so key establishment can
  use a hybrid KEM.
- API tokens are random secrets stored as SHA-256 hashes. AES-256 and SHA-256
  keep their effective security under Grover's algorithm.

## Why the app verifies through the engine

CryptoKit does not expose ML-DSA on current macOS. The app therefore asks the
bundled `hammer-control` engine to verify the update manifest and the enterprise
license. The engine is Rust and carries the ML-DSA-65 verifier.

## Generate a key pair

```sh
hammer-control pq keygen --out release/pq
```

This writes `release/pq.key` (32-byte seed, mode 0600) and `release/pq.pub`.
Store the private key in the release secret store. Publish only the public key.

## Sign and verify

```sh
hammer-control pq sign \
  --key release/pq.key \
  --file HammerControl-latest.json \
  --out HammerControl-latest.json.sig.mldsa

hammer-control pq verify \
  --key release/pq.pub \
  --file HammerControl-latest.json \
  --signature HammerControl-latest.json.sig.mldsa
```

Signatures are 3309 bytes and public keys are 1952 bytes for ML-DSA-65.

## Current status

Implemented in Rust:

- ML-DSA-65 primitives and the `hammer-control pq` commands
- the catalog carries an `ml_dsa_65` signature and no Ed25519 signature
- the engine and helper require ML-DSA whenever `HAMMER_CONTROL_PQ_PUBKEY` is
  embedded; there is no Ed25519 fallback
- the release signs the update manifest with ML-DSA only
- licenses and evidence packs are ML-DSA only, both in the issuer and in the app
- the development catalog is ML-DSA-65 as well

Release configuration:

- `HAMMER_CONTROL_PQ_PUBKEY` is a build variable with one or more hex public keys
- `HAMMER_CONTROL_PQ_KEY` is the release secret with the hex private seed
- the release signing script writes the `ml_dsa_65` signature

Remaining:

- rotate the PQ key with an overlap release before relying on it alone.

## Migration order

1. Publish the ML-DSA signature and require it in the verifier.
2. Rotate the ML-DSA key with an overlap window, embedding the old and new
   public keys in one release.
3. The development catalog is ML-DSA-65. Do not reintroduce an Ed25519
   path.

Artifacts migrate in this order:

1. software catalog, because it decides what can be installed
2. update manifest, because it decides what can replace the app
3. enterprise license
4. evidence packs

## Verify the toolchain

```sh
cargo test -p hammer-control-core pq
```

The tests cover key generation, a valid signature, a tampered message, and bad
key or signature lengths.

## Limits

ML-DSA protects authenticity, not confidentiality. Secrets still need hybrid
TLS, encrypted storage and rotation. A signature proves the artifact came from
the holder of the private key; it does not make the artifact safe.
