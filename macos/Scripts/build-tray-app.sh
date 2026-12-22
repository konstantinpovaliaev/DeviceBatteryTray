#!/usr/bin/env bash
# Builds the macOS app (beta) and zips it:
#   DeviceBatteryTray.app  universal (arm64 + x86_64), ad-hoc signed with the hardened runtime, no sandbox,
#                          no entitlements. Not notarized: macOS asks once to "Open Anyway".
#
# Usage (on macOS, from any folder):
#   bash macos/Scripts/build-tray-app.sh --version 0.1.0 --build-tag 2026.12.21_01 --build-number 42 --out dist
# Output: <out>/DeviceBatteryTray-macOS-<build-tag>.zip, <out>/SHA256SUMS.txt and the app in <out>/app/
set -euo pipefail

VERSION=""
BUILD_TAG="local"
BUILD_NUMBER="1"
OUT="dist"
while [ $# -gt 0 ]; do
  case "$1" in
    --version) VERSION="$2"; shift 2 ;;
    --build-tag) BUILD_TAG="$2"; shift 2 ;;
    --build-number) BUILD_NUMBER="$2"; shift 2 ;;
    --out) OUT="$2"; shift 2 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "--version must look like 1.2.3" >&2; exit 2; }
[[ "$BUILD_NUMBER" =~ ^[0-9]+$ ]] || { echo "--build-number must be a number" >&2; exit 2; }
[[ "$BUILD_TAG" =~ ^[A-Za-z0-9._-]+$ ]] || { echo "--build-tag has unexpected characters" >&2; exit 2; }

PACKAGE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"

# One build per architecture, joined with lipo. "swift build --arch arm64 --arch x86_64" goes through
# Xcode's build system, which in Xcode 16 rejects targets with .swiftLanguageMode(.v5).
echo "::group::swift build (arm64 and x86_64)"
for arch in arm64 x86_64; do
  (cd "$PACKAGE_DIR" && swift build -c release --arch "$arch" --product DeviceBatteryTray)
done
BINARY="$(mktemp -d)/DeviceBatteryTray"
lipo -create -output "$BINARY" \
  "$PACKAGE_DIR/.build/arm64-apple-macosx/release/DeviceBatteryTray" \
  "$PACKAGE_DIR/.build/x86_64-apple-macosx/release/DeviceBatteryTray"
lipo -archs "$BINARY"
echo "::endgroup::"

APP="$OUT/app/DeviceBatteryTray.app"
rm -rf "$OUT/app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARY" "$APP/Contents/MacOS/DeviceBatteryTray"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>DeviceBatteryTray</string>
    <key>CFBundleIdentifier</key>
    <string>io.github.konstantinpovaliaev.DeviceBatteryTray</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>DeviceBatteryTray</string>
    <key>CFBundleDisplayName</key>
    <string>DeviceBatteryTray</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$BUILD_NUMBER</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSHumanReadableCopyright</key>
    <string>MIT License</string>
    <key>DeviceBatteryTrayBuildTag</key>
    <string>$BUILD_TAG</string>
</dict>
</plist>
PLIST
plutil -lint "$APP/Contents/Info.plist" >/dev/null
printf 'APPL????' > "$APP/Contents/PkgInfo"

codesign --force --sign - --options runtime --timestamp=none "$APP"
codesign --verify --strict --verbose=2 "$APP"
codesign --display --verbose=2 "$APP" 2>&1 | grep -E '^(Identifier|Signature|CodeDirectory)' || true

ZIP="DeviceBatteryTray-macOS-$BUILD_TAG.zip"
rm -f "$OUT/$ZIP" "$OUT/SHA256SUMS.txt"
(cd "$OUT/app" && ditto -c -k --keepParent DeviceBatteryTray.app "$OUT/$ZIP")
(cd "$OUT" && shasum -a 256 "$ZIP" > SHA256SUMS.txt)
ls -l "$OUT/$ZIP"
cat "$OUT/SHA256SUMS.txt"
