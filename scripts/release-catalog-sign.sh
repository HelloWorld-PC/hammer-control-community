#!/bin/sh
# Sign the release catalog with an offline release key and verify it.
#
# Usage: scripts/release-catalog-sign.sh <private-key> <public-key> [output]
#
# The committed catalog/catalog.json is the development catalog. This writes a
# release-signed copy elsewhere (dist/catalog.json by default) so the repo's
# development trust root is not replaced.
set -eu

KEY=${1:-}
PUB=${2:-}
OUT=${3:-dist/catalog.json}

mkdir -p "$(dirname "$OUT")"

if [ -n "${PQ_KEY:-}" ]; then
  if [ -z "${PQ_PUB:-}" ]; then
    echo "PQ_KEY is set but PQ_PUB is not" >&2
    exit 1
  fi

  cargo run -q -p hammer-control -- catalog build catalog --out "$OUT" --pq-key "$PQ_KEY"
  cargo run -q -p hammer-control -- catalog verify "$OUT" --pq-key "$PQ_PUB"
else
  if [ -z "$KEY" ] || [ ! -f "$KEY" ]; then
    echo "missing private key, or set PQ_KEY" >&2
    exit 1
  fi
  if [ -z "$PUB" ] || [ ! -f "$PUB" ]; then
    echo "missing public key, or set PQ_KEY" >&2
    exit 1
  fi

  cargo run -q -p hammer-control -- catalog build catalog --out "$OUT" --key "$KEY"
  cargo run -q -p hammer-control -- catalog verify "$OUT" --key "$PUB"
fi

echo
echo "signed release catalog: $OUT"
shasum -a 256 "$OUT"
echo
echo "Publish it at the profile catalog_url, then verify a release binary with:"
echo "  hammer-control catalog verify <downloaded-catalog.json> --key $PUB"
