---
title: Post-quantum signatures
description: ML-DSA-65 release signing with the Rust toolchain, and what macOS already covers.
---

Transport is already hybrid post-quantum. Release signatures are migrating from
Ed25519 to ML-DSA-65 (FIPS 204).

## What is already post-quantum

- TLS to `api.hammercontrol.com`, `app.hammercontrol.com` and
  `hammercontrol.com` negotiates `X25519MLKEM768`.
- macOS CryptoKit exposes X-Wing ML-KEM-768 for HPKE, so key establishment can
  use a hybrid KEM.
- API tokens are random secrets stored as SHA-256 hashes. AES-256 and SHA-256
  keep their effective security under Grover's algorithm.

## What is not post-quantum yet

CryptoKit does not expose ML-DSA on current macOS. Catalog, update manifest,
license and evidence signatures are Ed25519 today. Those move to ML-DSA-65 in
Rust, which already ships in the package as `patch-engine`.

## Generate a key pair

```sh
patch-engine pq keygen --out release/pq
```

This writes `release/pq.key` (32-byte seed, mode 0600) and `release/pq.pub`.
Store the private key in the release secret store. Publish only the public key.

## Sign and verify

```sh
patch-engine pq sign \
  --key release/pq.key \
  --file HammerControl-latest.json \
  --out HammerControl-latest.json.mldsa

patch-engine pq verify \
  --key release/pq.pub \
  --file HammerControl-latest.json \
  --signature HammerControl-latest.json.mldsa
```

Signatures are 3309 bytes and public keys are 1952 bytes for ML-DSA-65.

## Migration order

1. Publish a second signature next to each artifact. Keep Ed25519 for old
   clients.
2. Update the verifier to require both signatures for new payload versions.
3. Rotate the ML-DSA key with an overlap window, embedding the old and new
   public keys in one release.
4. Drop Ed25519 only when every supported client verifies ML-DSA.

Artifacts migrate in this order:

1. software catalog, because it decides what can be installed
2. update manifest, because it decides what can replace the app
3. enterprise license
4. evidence packs

## Verify the toolchain

```sh
cargo test -p patch-engine-pq
```

The tests cover key generation, a valid signature, a tampered message, and bad
key or signature lengths.

## Limits

ML-DSA protects authenticity, not confidentiality. Secrets still need hybrid
TLS, encrypted storage and rotation. A signature proves the artifact came from
the holder of the private key; it does not make the artifact safe.
