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
#   HAMMER_CONTROL_BIN    path to the signed hammer-control binary
#   HAMMER_CONTROL_HELPER path to the signed hammer-control-helper binary
#   PQ_DOCTOR_BIN       path to the universal pq-doctor binary; defaults to
#                       build/pq-doctor-universal from packaging/fetch-pq-doctor.sh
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
        APP_NAME="Hammer Control Community"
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

ENGINE_BIN="${HAMMER_CONTROL_BIN:-$ROOT_DIR/target/release/hammer-control}"
HELPER_BIN="${HAMMER_CONTROL_HELPER:-$ROOT_DIR/target/release/hammer-control-helper}"
PQ_DOCTOR_BIN="${PQ_DOCTOR_BIN:-$BUILD/pq-doctor-universal}"
DIALOG_APP="${DIALOG_APP:-/Library/Application Support/Dialog/Dialog.app}"

# One namespace per edition: paths, launchd labels and engine state never
# collide, so Community and Enterprise can live on the same Mac.
BASE_ID="$PKG_ID"
SUPPORT_DIR="/Library/Application Support/Hammer Control $FLAVOR_TITLE"
LIBEXEC_DIR="/usr/local/libexec/hammer-control-$FLAVOR"
CLI_BIN="/usr/local/bin/hammer-control-$FLAVOR"
STATE_FOLDER="hammer-control-$FLAVOR"
LOG_FOLDER="hammer-control-$FLAVOR"
SOCKET_DIR="/var/run/hammer-control-$FLAVOR"
HELPER_SOCKET="$SOCKET_DIR/helper.sock"
HELPER_STAGING="$SOCKET_DIR/staging"
HELPER_LOG="/var/log/hammer-control-$FLAVOR-helper.log"
DIALOG_PATH="$SUPPORT_DIR/Dialog.app/Contents/MacOS/Dialog"

for binary in "$ENGINE_BIN" "$HELPER_BIN"; do
    if [ ! -x "$binary" ]; then
        echo "missing executable: $binary" >&2
        echo "run cargo build --release -p hammer-control -p hammer-control-helper first" >&2
        exit 1
    fi
done

if [ ! -x "$PQ_DOCTOR_BIN" ]; then
    echo "missing executable: $PQ_DOCTOR_BIN" >&2
    echo "run packaging/fetch-pq-doctor.sh first or set PQ_DOCTOR_BIN" >&2
    exit 1
fi

engine_version=$("$ENGINE_BIN" --version 2>/dev/null | awk '{print $2}')
if [ "$engine_version" != "$VERSION" ]; then
    echo "engine version $engine_version does not match pkg version $VERSION" >&2
    echo "rebuild hammer-control and hammer-control-helper for $VERSION" >&2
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
cp "$PACKAGE/Resources/AppIcon-$FLAVOR_TITLE.icns" "$APP/Contents/Resources/AppIcon.icns"
NOTES="${RELEASE_NOTES:-$PACKAGE/Resources/RELEASE_NOTES.md}"
if [ ! -f "$NOTES" ]; then
    echo "missing release notes: $NOTES" >&2
    exit 1
fi
cp "$NOTES" "$APP/Contents/Resources/RELEASE_NOTES.md"
cp "$ROOT_DIR/packaging/uninstall.sh" "$APP/Contents/Resources/uninstall.sh"
if [ -d "$PACKAGE/Resources/BrandLogos" ]; then
    cp -R "$PACKAGE/Resources/BrandLogos" "$APP/Contents/Resources/"
fi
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

SCRIPTS=$(mktemp -d)
trap 'rm -rf "$STAGE" "$SCRIPTS"' EXIT
for script in preinstall postinstall; do
    sed -e "s|@BASE_ID@|$BASE_ID|g" -e "s|@APP_NAME@|$APP_NAME|g" \
        "$ROOT_DIR/packaging/scripts/$script" > "$SCRIPTS/$script"
    chmod +x "$SCRIPTS/$script"
done

mkdir -p \
    "$STAGE/Applications" \
    "$STAGE/usr/local/bin" \
    "$STAGE$LIBEXEC_DIR" \
    "$STAGE/Library/LaunchDaemons" \
    "$STAGE/Library/LaunchAgents" \
    "$STAGE$SUPPORT_DIR"

ditto "$APP" "$STAGE/Applications/$APP_NAME.app"
install -m 755 "$ENGINE_BIN" "$STAGE$LIBEXEC_DIR/hammer-control"
install -m 755 "$HELPER_BIN" "$STAGE$LIBEXEC_DIR/hammer-control-helper"
install -m 755 "$PQ_DOCTOR_BIN" "$STAGE$LIBEXEC_DIR/pq-doctor"
ln -s "$LIBEXEC_DIR/hammer-control" "$STAGE$CLI_BIN"

cat > "$STAGE/Library/LaunchDaemons/$BASE_ID.helper.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$BASE_ID.helper</string>
  <key>ProgramArguments</key>
  <array>
    <string>$LIBEXEC_DIR/hammer-control-helper</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>HAMMER_CONTROL_HELPER_SOCKET</key>
    <string>$HELPER_SOCKET</string>
    <key>HAMMER_CONTROL_HELPER_STAGING</key>
    <string>$HELPER_STAGING</string>
    <key>HAMMER_CONTROL_HELPER_LOG</key>
    <string>$HELPER_LOG</string>
    <key>HAMMER_CONTROL_CATALOG_KEY_FILE</key>
    <string>$SUPPORT_DIR/catalog.pq.pub</string>
    <key>HAMMER_CONTROL_EDITION</key>
    <string>$FLAVOR</string>
  </dict>
  <key>RunAtLoad</key>
  <true/>
</dict>
</plist>
PLIST

cat > "$STAGE/Library/LaunchAgents/$BASE_ID.agent.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$BASE_ID.agent</string>
  <key>ProgramArguments</key>
  <array>
    <string>$CLI_BIN</string>
    <string>run</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>HAMMER_CONTROL_DIALOG</key>
    <string>$DIALOG_PATH</string>
    <key>HAMMER_CONTROL_STATE_FOLDER</key>
    <string>$STATE_FOLDER</string>
    <key>HAMMER_CONTROL_LOG_FOLDER</key>
    <string>$LOG_FOLDER</string>
    <key>HAMMER_CONTROL_HELPER_SOCKET</key>
    <string>$HELPER_SOCKET</string>
    <key>HAMMER_CONTROL_EDITION</key>
    <string>$FLAVOR</string>
  </dict>
  <key>RunAtLoad</key>
  <true/>
  <key>StartInterval</key>
  <integer>3600</integer>
  <key>LimitLoadToSessionType</key>
  <string>Aqua</string>
  <key>ProcessType</key>
  <string>Background</string>
</dict>
</plist>
PLIST

cat > "$STAGE/Library/LaunchAgents/$BASE_ID.report.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$BASE_ID.report</string>
  <key>ProgramArguments</key>
  <array>
    <string>$CLI_BIN</string>
    <string>report</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>HAMMER_CONTROL_STATE_FOLDER</key>
    <string>$STATE_FOLDER</string>
    <key>HAMMER_CONTROL_LOG_FOLDER</key>
    <string>$LOG_FOLDER</string>
    <key>HAMMER_CONTROL_HELPER_SOCKET</key>
    <string>$HELPER_SOCKET</string>
    <key>HAMMER_CONTROL_EDITION</key>
    <string>$FLAVOR</string>
  </dict>
  <key>RunAtLoad</key>
  <true/>
  <key>StartInterval</key>
  <integer>60</integer>
  <key>LimitLoadToSessionType</key>
  <string>Aqua</string>
  <key>ProcessType</key>
  <string>Background</string>
</dict>
</plist>
PLIST

cat > "$STAGE/Library/LaunchAgents/$BASE_ID.pq-report.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$BASE_ID.pq-report</string>
  <key>ProgramArguments</key>
  <array>
    <string>$CLI_BIN</string>
    <string>pq-report</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>HAMMER_CONTROL_STATE_FOLDER</key>
    <string>$STATE_FOLDER</string>
    <key>HAMMER_CONTROL_LOG_FOLDER</key>
    <string>$LOG_FOLDER</string>
    <key>HAMMER_CONTROL_HELPER_SOCKET</key>
    <string>$HELPER_SOCKET</string>
    <key>HAMMER_CONTROL_EDITION</key>
    <string>$FLAVOR</string>
  </dict>
  <key>RunAtLoad</key>
  <true/>
  <key>StartInterval</key>
  <integer>60</integer>
  <key>LimitLoadToSessionType</key>
  <string>Aqua</string>
  <key>ProcessType</key>
  <string>Background</string>
</dict>
</plist>
PLIST

ditto "$DIALOG_APP" "$STAGE$SUPPORT_DIR/Dialog.app"
cp "$ROOT_DIR/packaging/THIRD_PARTY_NOTICES.md" "$STAGE$SUPPORT_DIR/THIRD_PARTY_NOTICES.md"
printf '%s\n' "$VERSION" > "$STAGE$SUPPORT_DIR/VERSION"

for binary in "$STAGE$LIBEXEC_DIR/hammer-control" "$STAGE$LIBEXEC_DIR/hammer-control-helper" "$STAGE$LIBEXEC_DIR/pq-doctor"; do
    case "$(basename "$binary")" in
        hammer-control-helper) identifier="$BASE_ID.helper" ;;
        pq-doctor) identifier="com.helloworldpc.hammer-control.pq-doctor" ;;
        *) identifier="com.helloworldpc.hammer-control" ;;
    esac

    if [ -n "${CODESIGN_IDENTITY:-}" ]; then
        codesign --force --options runtime --timestamp \
            --sign "$CODESIGN_IDENTITY" --identifier "$identifier" "$binary"
    else
        codesign --force --sign - --identifier "$identifier" "$binary"
    fi
done

find "$STAGE" -name '._*' -delete
find "$STAGE" -name '.DS_Store' -delete

pkgbuild \
    --root "$STAGE" \
    --scripts "$SCRIPTS" \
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

productbuild --distribution "$DIST" --package-path "$BUILD" "$PRODUCT"

if [ -n "${INSTALLER_IDENTITY:-}" ]; then
    # productsign is the tool the installer certificate is imported for. Using
    # productbuild --sign can wait forever for keychain access on a headless
    # runner because the certificate ACL does not include productbuild.
    productsign --sign "$INSTALLER_IDENTITY" "$PRODUCT" "$PKG"
    rm -f "$PRODUCT"
else
    mv "$PRODUCT" "$PKG"
fi

if [ -n "${NOTARY_PROFILE:-}" ] && [ -n "${INSTALLER_IDENTITY:-}" ]; then
    set -x
    xcrun notarytool submit "$PKG" --keychain-profile "$NOTARY_PROFILE" --wait --timeout 30m
    xcrun stapler staple "$PKG"
    set +x
fi

echo "Built $APP ($FLAVOR)"
echo "Built $PKG"
