#!/bin/sh
# Download the pinned pq-doctor macOS releases and build one universal binary.
#
# Output: build/pq-doctor-universal
# Override SOURCE_DATE? No. To update pq-doctor, change VERSION and both checksums.
set -eu

VERSION="0.29.0"
ARM_SHA256="046dee406e66e0323e619de7481cf345db04d17e895137cbf3e67e771edc4db3"
X64_SHA256="b0223eca0615882c552ae83fb4a8141788dd66f06e1d0f9aa32a09c9def442f8"

if [ "$(uname -s)" != "Darwin" ]; then
    echo "pq-doctor macOS binaries can only be combined on macOS" >&2
    exit 1
fi

for command in curl shasum tar lipo; do
    if ! command -v "$command" >/dev/null 2>&1; then
        echo "missing required command: $command" >&2
        exit 1
    fi
done

ROOT_DIR=$(cd "$(dirname "$0")/.." && pwd)
BUILD="$ROOT_DIR/build"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$BUILD"

fetch() {
    architecture="$1"
    expected="$2"
    archive="$TMP/pq-doctor-$architecture.tar.gz"
    url="https://github.com/fakiolinho/pq-doctor/releases/download/v${VERSION}/pq-doctor-${architecture}.tar.gz"

    curl -fsSL -o "$archive" "$url"
    actual=$(shasum -a 256 "$archive" | awk '{print $1}')
    if [ "$actual" != "$expected" ]; then
        echo "checksum mismatch for $url" >&2
        echo "expected: $expected" >&2
        echo "actual:   $actual" >&2
        exit 1
    fi

    mkdir -p "$TMP/$architecture"
    tar -xzf "$archive" -C "$TMP/$architecture"
    if [ ! -f "$TMP/$architecture/pq-doctor" ]; then
        echo "pq-doctor binary missing from $url" >&2
        exit 1
    fi
}

fetch "aarch64-apple-darwin" "$ARM_SHA256"
fetch "x86_64-apple-darwin" "$X64_SHA256"

lipo -create \
    "$TMP/aarch64-apple-darwin/pq-doctor" \
    "$TMP/x86_64-apple-darwin/pq-doctor" \
    -output "$BUILD/pq-doctor-universal"
chmod 755 "$BUILD/pq-doctor-universal"

version=$("$BUILD/pq-doctor-universal" --version | awk '{print $2}')
if [ "$version" != "$VERSION" ]; then
    echo "pq-doctor version mismatch: expected $VERSION, got $version" >&2
    exit 1
fi

cp "$TMP/aarch64-apple-darwin/LICENSE" "$BUILD/pq-doctor-LICENSE"
lipo -info "$BUILD/pq-doctor-universal"
echo "pq-doctor $VERSION ready at $BUILD/pq-doctor-universal"
