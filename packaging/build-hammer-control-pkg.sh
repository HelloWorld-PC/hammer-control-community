#!/bin/sh
# Build one Hammer Control installer for macOS.
#
# Usage:
#   packaging/build-hammer-control-pkg.sh <version> [community|enterprise]
#
# The community build is the public open-source app. The enterprise build adds
# the control plane views and requires a signed enterprise license at runtime.
# Set FLAVOR instead of the second argument if you prefer.
#
# Optional:
#   PATCH_ENGINE_BIN    path to the signed patch-engine binary
#   PATCH_ENGINE_HELPER path to the signed patch-engine-helper binary
#   DIALOG_APP          path to a swiftDialog Dialog.app bundle
#   UNIVERSAL=1         build the menu bar app for arm64 and x86_64
#   CODESIGN_IDENTITY   Developer ID Application identity
#   INSTALLER_IDENTITY  Developer ID Installer identity
#   NOTARY_PROFILE      notarytool keychain profile
#
# The resulting pkg installs the app, engine, helper, LaunchDaemon,
# LaunchAgent and the private swiftDialog copy in one pass.
set -eu

VERSION="${1:?usage: build-hammer-control-pkg.sh <version> [community|enterprise]}"
FLAVOR="${2:-${FLAVOR:-community}}"

case "$FLAVOR" in
    community)
        FLAVOR_TITLE="Community"
        PKG_ID="com.helloworldpc.hammer-control.community"
        APP_NAME="Hammer Control"
        BUNDLE_ID="com.helloworldpc.hammer-control.community"
        SWIFT_FLAGS=""
        ;;
    enterprise)
        FLAVOR_TITLE="Enterprise"
        PKG_ID="com.helloworldpc.hammer-control.enterprise"
        APP_NAME="Hammer Control Enterprise"
        BUNDLE_ID="com.helloworldpc.hammer-control.enterprise"
        SWIFT_FLAGS="-Xswiftc -DENTERPRISE"
        ;;
    *)
        echo "unknown flavour: $FLAVOR (use community or enterprise)" >&2
        exit 1
        ;;
esac

ROOT_DIR=$(cd "$(dirname "$0")/.." && pwd)
PACKAGE="$ROOT_DIR/apps/HammerMenu"
BUILD="$ROOT_DIR/build"
APP="$BUILD/$APP_NAME.app"
PKG="$BUILD/HammerControl-$FLAVOR_TITLE-$VERSION.pkg"
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT

ENGINE_BIN="${PATCH_ENGINE_BIN:-$ROOT_DIR/target/release/patch-engine}"
HELPER_BIN="${PATCH_ENGINE_HELPER:-$ROOT_DIR/target/release/patch-engine-helper}"
DIALOG_APP="${DIALOG_APP:-/Library/Application Support/Dialog/Dialog.app}"

for binary in "$ENGINE_BIN" "$HELPER_BIN"; do
    if [ ! -x "$binary" ]; then
        echo "missing executable: $binary" >&2
        echo "run cargo build --release -p patch-engine -p patch-engine-helper first" >&2
        exit 1
    fi
done

engine_version=$("$ENGINE_BIN" --version 2>/dev/null | awk '{print $2}')
if [ "$engine_version" != "$VERSION" ]; then
    echo "engine version $engine_version does not match pkg version $VERSION" >&2
    echo "rebuild patch-engine and patch-engine-helper for $VERSION" >&2
    exit 1
fi

if [ ! -d "$DIALOG_APP" ]; then
    echo "missing Dialog.app: $DIALOG_APP" >&2
    echo "set DIALOG_APP to a swiftDialog 2.5.6 Dialog.app bundle" >&2
    exit 1
fi

cd "$PACKAGE"

if [ "${UNIVERSAL:-0}" = "1" ]; then
    swift build -c release --arch arm64 --arch x86_64 $SWIFT_FLAGS
    bin_path=$(swift build -c release --arch arm64 --arch x86_64 $SWIFT_FLAGS --show-bin-path)
else
    swift build -c release $SWIFT_FLAGS
    bin_path=$(swift build -c release $SWIFT_FLAGS --show-bin-path)
fi

APP_BIN="$bin_path/HammerMenu"

if [ ! -x "$APP_BIN" ]; then
    echo "missing app binary: $APP_BIN" >&2
    exit 1
fi

rm -rf "$APP" "$PKG"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$BUILD"

cp "$APP_BIN" "$APP/Contents/MacOS/HammerMenu"
cp "$PACKAGE/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
NOTES="${RELEASE_NOTES:-$PACKAGE/Resources/RELEASE_NOTES.md}"
if [ ! -f "$NOTES" ]; then
    echo "missing release notes: $NOTES" >&2
    exit 1
fi
cp "$NOTES" "$APP/Contents/Resources/RELEASE_NOTES.md"
cp "$ROOT_DIR/packaging/uninstall.sh" "$APP/Contents/Resources/uninstall.sh"
chmod +x "$APP/Contents/Resources/uninstall.sh"

LSUI_VALUE="true"
if [ "$FLAVOR" = "enterprise" ]; then
    LSUI_VALUE="false"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleExecutable</key><string>HammerMenu</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>$APP_NAME</string>
    <key>CFBundleDisplayName</key><string>$APP_NAME</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>NSHumanReadableCopyright</key><string>© 2026 HelloWorld PC</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>HammerControlEdition</key><string>$FLAVOR</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><$LSUI_VALUE/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

if [ -n "${CODESIGN_IDENTITY:-}" ]; then
    codesign --force --options runtime --timestamp \
        --sign "$CODESIGN_IDENTITY" "$APP"
    codesign --verify --strict --verbose=2 "$APP"
else
    codesign --force --sign - "$APP"
fi

mkdir -p \
    "$STAGE/Applications" \
    "$STAGE/usr/local/bin" \
    "$STAGE/usr/local/libexec" \
    "$STAGE/Library/LaunchDaemons" \
    "$STAGE/Library/LaunchAgents" \
    "$STAGE/Library/Application Support/Hammer Control"

ditto "$APP" "$STAGE/Applications/$APP_NAME.app"
install -m 755 "$ENGINE_BIN" "$STAGE/usr/local/bin/patch-engine"
install -m 755 "$HELPER_BIN" "$STAGE/usr/local/libexec/patch-engine-helper"
cp "$ROOT_DIR/packaging/com.helloworldpc.patch-engine.helper.plist" \
    "$STAGE/Library/LaunchDaemons/"
cp "$ROOT_DIR/packaging/com.helloworldpc.patch-engine.agent-unified.plist" \
    "$STAGE/Library/LaunchAgents/com.helloworldpc.patch-engine.agent.plist"
cp "$ROOT_DIR/packaging/com.helloworldpc.patch-engine.report.plist" \
    "$STAGE/Library/LaunchAgents/com.helloworldpc.patch-engine.report.plist"
ditto "$DIALOG_APP" "$STAGE/Library/Application Support/Hammer Control/Dialog.app"
cp "$ROOT_DIR/packaging/THIRD_PARTY_NOTICES.md" \
    "$STAGE/Library/Application Support/Hammer Control/THIRD_PARTY_NOTICES.md"
printf '%s\n' "$VERSION" \
    > "$STAGE/Library/Application Support/Hammer Control/VERSION"

for binary in "$STAGE/usr/local/bin/patch-engine" "$STAGE/usr/local/libexec/patch-engine-helper"; do
    if [ -n "${CODESIGN_IDENTITY:-}" ]; then
        codesign --force --options runtime --timestamp \
            --sign "$CODESIGN_IDENTITY" \
            --identifier "$(basename "$binary" | sed 's/^patch-engine-helper$/com.helloworldpc.patch-engine.helper/; s/^patch-engine$/com.helloworldpc.patch-engine/')" \
            "$binary"
    else
        codesign --force --sign - \
            --identifier "$(basename "$binary" | sed 's/^patch-engine-helper$/com.helloworldpc.patch-engine.helper/; s/^patch-engine$/com.helloworldpc.patch-engine/')" \
            "$binary"
    fi
done

find "$STAGE" -name '._*' -delete
find "$STAGE" -name '.DS_Store' -delete

pkgbuild \
    --root "$STAGE" \
    --scripts "$ROOT_DIR/packaging/scripts" \
    --ownership recommended \
    --identifier "$PKG_ID" \
    --version "$VERSION" \
    "$PKG"

# Wrap the component package in a minimal distribution. A single hidden
# choice and a fixed system-volume destination means Installer opens straight
# on the Install pane instead of Introduction, Destination Select and
# Installation Type.
DIST="$BUILD/HammerControl-$FLAVOR_TITLE-$VERSION-distribution.xml"
PRODUCT="$BUILD/HammerControl-$FLAVOR_TITLE-$VERSION-product.pkg"
cat > "$DIST" <<DIST_EOF
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
  <title>Hammer Control</title>
  <domains enable_anywhere="false" enable_currentUserHome="false" enable_localSystem="true"/>
  <options customize="never" require-scripts="false"/>
  <choices-outline>
    <line choice="default"/>
  </choices-outline>
  <choice id="default" visible="false">
    <pkg-ref id="$PKG_ID"/>
  </choice>
  <pkg-ref id="$PKG_ID" version="$VERSION" onConclusion="none">$(basename "$PKG")</pkg-ref>
</installer-gui-script>
DIST_EOF

if [ -n "${INSTALLER_IDENTITY:-}" ]; then
    productbuild --distribution "$DIST" --package-path "$BUILD" \
        --sign "$INSTALLER_IDENTITY" "$PRODUCT"
else
    productbuild --distribution "$DIST" --package-path "$BUILD" "$PRODUCT"
fi
mv "$PRODUCT" "$PKG"

if [ -n "${NOTARY_PROFILE:-}" ] && [ -n "${INSTALLER_IDENTITY:-}" ]; then
    xcrun notarytool submit "$PKG" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$PKG"
fi

echo "Built $APP ($FLAVOR)"
echo "Built $PKG"
