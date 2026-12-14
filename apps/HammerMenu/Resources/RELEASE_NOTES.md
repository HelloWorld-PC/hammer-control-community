# Hammer Control 0.3.5

### Changed

- Catalog signing, catalog verification and update-manifest signing are ML-DSA-65 only. The `catalog keygen`, `catalog build --key`, `catalog verify --key` and `catalog sign-manifest` paths are removed in favour of `pq keygen`, `catalog build --pq-key`, `catalog verify --pq-key` and `pq sign`.
- The development catalog is signed with ML-DSA-65, and CI builds and verifies with throwaway PQ keys.
- The enterprise license verifier accepts ML-DSA-65 only. The temporary Ed25519 fallback is removed.
- The root helper accepts only an ML-DSA-65 catalog signature. The Ed25519 request field is removed.
- The engine selects its managed profile domain and support folder from the running edition, so Community never reads Enterprise policy.
- Licenses and evidence packs are ML-DSA-65 only in the control plane.
- The managed profile guide documents both edition domains, and the catalog docs no longer describe an Ed25519 manifest.
