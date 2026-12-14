#!/usr/bin/env bash
# Yank every published version of the retired patch-engine-* crates.
#
# Run after `cargo login <token>` and only once the hammer-control-* crates
# are published and working. Pass --yes to skip the confirmation.
set -euo pipefail

cd "$(dirname "$0")/.."

if [ "${1:-}" != "--yes" ]; then
  printf 'Yank every version of patch-engine-*, patch-engine-core, patch-engine-protocol, patch-engine-macos and patch-engine-helper? [y/N] '
  read -r answer
  [ "$answer" = "y" ] || exit 1
fi

for crate in \
  patch-engine \
  patch-engine-core \
  patch-engine-protocol \
  patch-engine-macos \
  patch-engine-helper
do
  versions=$(curl -fsS -A "hammer-control-release (hello@hammercontrol.com)" \
    "https://crates.io/api/v1/crates/$crate/versions" |
    python3 -c 'import json,sys; print(" ".join(v["num"] for v in json.load(sys.stdin).get("versions",[]) if not v.get("yanked")))')

  for version in $versions; do
    echo "yanking $crate $version"
    cargo yank --version "$version" "$crate"
  done
done
