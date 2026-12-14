#!/usr/bin/env bash
# Rebuild and re-sign the committed catalog with the development key.
set -euo pipefail

cd "$(dirname "$0")/.."
key="${HAMMER_CONTROL_CATALOG_PQ_KEY:-${HAMMER_CONTROL_CATALOG_KEY:-$HOME/.config/hammer-control/catalog/pq.key}}"

if [[ ! -f "$key" ]]; then
  echo "catalog key not found: $key" >&2
  echo 'set HAMMER_CONTROL_CATALOG_PQ_KEY or keep the dev seed at the default path' >&2
  exit 1
fi

out="catalog/catalog.json.tmp"
trap 'rm -f "$out"' EXIT

cargo run -q -p hammer-control -- catalog build catalog --out "$out" --pq-key "$key"
cargo run -q -p hammer-control -- catalog verify "$out" --pq-key catalog/catalog.pub
mv "$out" catalog/catalog.json
trap - EXIT
echo "rebuilt and verified catalog/catalog.json"
