#!/bin/sh
# Sign the release catalog with the protected ML-DSA-65 release key.
#
# Usage: PQ_KEY=<seed file> PQ_PUB=<public key file> \
#        scripts/release-catalog-sign.sh [output]
set -eu

OUT=${1:-dist/catalog.json}

if [ -z "${PQ_KEY:-}" ] || [ ! -f "${PQ_KEY:-}" ]; then
  echo "PQ_KEY must point to the release ML-DSA-65 seed" >&2
  exit 1
fi
if [ -z "${PQ_PUB:-}" ] || [ ! -f "${PQ_PUB:-}" ]; then
  echo "PQ_PUB must point to the release ML-DSA-65 public key" >&2
  exit 1
fi

mkdir -p "$(dirname "$OUT")"

cargo run -q -p hammer-control -- catalog build catalog --out "$OUT" --pq-key "$PQ_KEY"
cargo run -q -p hammer-control -- catalog verify "$OUT" --pq-key "$PQ_PUB"

echo
echo "signed release catalog: $OUT"
shasum -a 256 "$OUT"
echo
echo "Verify a release binary with:"
echo "  hammer-control catalog verify <downloaded-catalog.json> --pq-key catalog.pub"
