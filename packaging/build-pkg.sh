#!/bin/sh
# Build an installer pkg for Jamf.
# Usage: packaging/build-pkg.sh <version>
#
# Optional:
#   HAMMER_CONTROL_INSTALLER_IDENTITY  Developer ID Installer identity for productsign
#   HAMMER_CONTROL_NOTARY_PROFILE     keychain profile for notarytool
set -eu

VERSION="${1:?usage: build-pkg.sh <version>}"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT

for binary in target/release/hammer-control target/release/hammer-control-helper; do
  if [ ! -x "$binary" ]; then
    echo "missing $binary; run cargo build --release -p hammer-control -p hammer-control-helper" >&2
    exit 1
  fi
done

mkdir -p \
  "$ROOT/usr/local/bin" \
  "$ROOT/usr/local/libexec" \
  "$ROOT/Library/LaunchDaemons" \
  "$ROOT/Library/LaunchAgents"
cp target/release/hammer-control "$ROOT/usr/local/bin/"
cp target/release/hammer-control-helper "$ROOT/usr/local/libexec/"
cp packaging/com.helloworldpc.hammer-control.helper.plist "$ROOT/Library/LaunchDaemons/"
cp packaging/com.helloworldpc.hammer-control.agent.plist "$ROOT/Library/LaunchAgents/"
cp packaging/com.helloworldpc.hammer-control.report.plist "$ROOT/Library/LaunchAgents/"

OUT="hammer-control-$VERSION.pkg"
pkgbuild \
  --root "$ROOT" \
  --scripts packaging/scripts \
  --identifier com.helloworldpc.hammer-control \
  --version "$VERSION" \
  "$OUT"

if [ -n "${HAMMER_CONTROL_INSTALLER_IDENTITY:-}" ]; then
  productsign --sign "$HAMMER_CONTROL_INSTALLER_IDENTITY" "$OUT" "$OUT.signed"
  mv "$OUT.signed" "$OUT"
fi

if [ -n "${HAMMER_CONTROL_NOTARY_PROFILE:-}" ]; then
  xcrun notarytool submit "$OUT" --keychain-profile "$HAMMER_CONTROL_NOTARY_PROFILE" --wait
  xcrun stapler staple "$OUT"
fi

echo "built $OUT"
