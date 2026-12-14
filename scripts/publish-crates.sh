#!/usr/bin/env bash
# First publish of the hammer-control crates.
#
# Run after `cargo login <token>`. Crates must exist before GitHub OIDC
# trusted publishing can release them.
set -euo pipefail

cd "$(dirname "$0")/.."

for crate in \
  hammer-control-protocol \
  hammer-control-core \
  hammer-control-macos \
  hammer-control-helper \
  hammer-control
do
  echo "publishing $crate"
  cargo publish --locked -p "$crate" "$@"
  # Give the crates.io index a moment so the next crate can depend on it.
  sleep 30
done
