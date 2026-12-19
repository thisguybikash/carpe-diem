#!/bin/bash
# Builds build/Carpe Diem.saver: Apple Silicon only, ad-hoc signed.
#   scripts/build.sh            release build
#   VERSION=1.0.0 scripts/build.sh
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-$(tr -d "[:space:]" < VERSION)}"
BUILD="$(git rev-list --count HEAD 2>/dev/null || echo 1)"

swift build -c release --arch arm64 --product CarpeDiemSaver
BIN="$(swift build -c release --arch arm64 --show-bin-path)"

SAVER="build/Carpe Diem.saver"
rm -rf "$SAVER"
mkdir -p "$SAVER/Contents/MacOS" "$SAVER/Contents/Resources"
cp "$BIN/libCarpeDiemSaver.dylib" "$SAVER/Contents/MacOS/CarpeDiem"
install_name_tool -id "@loader_path/CarpeDiem" "$SAVER/Contents/MacOS/CarpeDiem"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Resources/Info.plist > "$SAVER/Contents/Info.plist"
cp Resources/thumbnail.png Resources/thumbnail@2x.png "$SAVER/Contents/Resources/" 2>/dev/null || true

codesign --force --sign - --timestamp=none "$SAVER"
codesign --verify --strict "$SAVER"

ARCHS="$(lipo -archs "$SAVER/Contents/MacOS/CarpeDiem")"
if [ "$ARCHS" != "arm64" ]; then
	echo "error: expected arm64 only, got: $ARCHS" >&2
	exit 1
fi

echo "Built $SAVER $VERSION ($BUILD), $ARCHS, ad-hoc signed"
