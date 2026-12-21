#!/usr/bin/env bash
# Builds the two MacCheck copies for testers (Phase 0 of the macOS plan) and zips them:
#   MacCheck.app          ad-hoc signed, no sandbox; runs the Bluetooth and update tests
#   MacCheck Sandbox.app  App Sandbox, signed with a self-signed certificate made in this run (no secret)
# Each app carries its own next version (generation 2: same code and identity, higher build number) as
# Contents/Resources/Update.zip for the "Test an update" menu item.
#
# Usage (on macOS, from any folder):
#   bash macos/Scripts/build-app.sh --version 1.3.1 --build-tag 2026.12.05_01 --build-number 42 --out dist
# Output: <out>/MacCheck-<build-tag>.zip and <out>/SHA256SUMS.txt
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
WORK="$(mktemp -d)"
KEYCHAIN="$WORK/signing.keychain-db"
cleanup() {
  if [ -f "$KEYCHAIN" ]; then security delete-keychain "$KEYCHAIN" >/dev/null 2>&1 || true; fi
  rm -rf "$WORK"
}
trap cleanup EXIT

echo "::group::swift build (universal)"
(cd "$PACKAGE_DIR" && swift build -c release --arch arm64 --arch x86_64 --product MacCheck)
BINARY="$PACKAGE_DIR/.build/apple/Products/Release/MacCheck"
lipo -archs "$BINARY"
echo "::endgroup::"

# A self-signed code-signing identity for the sandboxed copy, valid only in this run's temporary keychain.
# The sandbox ties the container to the signing identity; a stable identity across N and N+1 is what the
# update test checks. The private key never leaves the runner and is deleted with the keychain.
make_identity() {
  local password
  password="$(openssl rand -hex 16)"
  # A config file instead of -subj/-addext: works with both LibreSSL (/usr/bin) and OpenSSL 3 (Homebrew).
  cat > "$WORK/openssl.cnf" <<'CNF'
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = DeviceBatteryTray MacCheck test signing
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
  openssl req -x509 -newkey rsa:2048 -nodes -days 30 -config "$WORK/openssl.cnf" \
    -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null
  # 3DES/SHA-1 PKCS#12: the format `security import` reads (OpenSSL 3 defaults to AES, which it cannot).
  openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -out "$WORK/identity.p12" \
    -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 -passout "pass:$password"
  security create-keychain -p "$password" "$KEYCHAIN"
  security set-keychain-settings "$KEYCHAIN"
  security unlock-keychain -p "$password" "$KEYCHAIN"
  security import "$WORK/identity.p12" -k "$KEYCHAIN" -P "$password" -T /usr/bin/codesign >/dev/null
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$KEYCHAIN" >/dev/null
  # Make the temporary keychain searchable, keeping the existing ones.
  local existing
  existing="$(security list-keychains -d user | tr -d '"' | xargs)"
  # shellcheck disable=SC2086
  security list-keychains -d user -s "$KEYCHAIN" $existing
  rm -f "$WORK/key.pem" "$WORK/identity.p12"
  # Signed by SHA-1 so that codesign does not need the certificate to be trusted. Written to a file, not
  # printed: a function run inside $(...) would not stop on errors under set -e.
  openssl x509 -in "$WORK/cert.pem" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g' > "$WORK/identity.sha1"
}

# write_info_plist <plist> <name> <bundle id> <generation> <bluetooth: yes|no>
write_info_plist() {
  local bluetooth=""
  if [ "$5" = "yes" ]; then
    bluetooth="    <key>NSBluetoothAlwaysUsageDescription</key>
    <string>MacCheck listens for 10 seconds to Bluetooth advertisements of AirPods and Beats, to check how macOS reports their battery. Nothing is connected or sent.</string>"
  fi
  cat > "$1" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>MacCheck</string>
    <key>CFBundleIdentifier</key>
    <string>$3</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$2</string>
    <key>CFBundleDisplayName</key>
    <string>$2</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$BUILD_NUMBER.$4</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>MacCheckGeneration</key>
    <string>$4</string>
    <key>DeviceBatteryTrayBuildTag</key>
    <string>$BUILD_TAG</string>
$bluetooth
</dict>
</plist>
PLIST
  plutil -lint "$1" >/dev/null
}

# make_app <dest dir> <name> <bundle id> <generation> <bluetooth> <identity> <entitlements or "">
make_app() {
  local app="$1/$2.app"
  rm -rf "$app"
  mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
  cp "$BINARY" "$app/Contents/MacOS/MacCheck"
  write_info_plist "$app/Contents/Info.plist" "$2" "$3" "$4" "$5"
  printf 'APPL????' > "$app/Contents/PkgInfo"
  if [ "$4" = "1" ]; then
    # The next version, made just before, travels inside as a zip (see Variant.embeddedUpdate).
    cp "$WORK/update/$2.zip" "$app/Contents/Resources/Update.zip"
  fi
  local entitlements=()
  if [ -n "$7" ]; then entitlements=(--entitlements "$7"); fi
  # ${a[@]+...}: an empty array is "unbound" under set -u in bash 3.2 (macOS /bin/bash).
  codesign --force --sign "$6" --options runtime --timestamp=none ${entitlements[@]+"${entitlements[@]}"} "$app"
  codesign --verify --strict --verbose=2 "$app"
}

# build_variant <name> <bundle id> <bluetooth> <identity> <entitlements or "">
build_variant() {
  echo "::group::$1"
  mkdir -p "$WORK/gen2" "$WORK/update" "$WORK/MacCheck"
  make_app "$WORK/gen2" "$1" "$2" 2 "$3" "$4" "$5"
  (cd "$WORK/gen2" && ditto -c -k --keepParent "$1.app" "$WORK/update/$1.zip")
  make_app "$WORK/MacCheck" "$1" "$2" 1 "$3" "$4" "$5"
  codesign --display --verbose=2 "$WORK/MacCheck/$1.app" 2>&1 | grep -E '^(Identifier|Authority|Signature|CodeDirectory|TeamIdentifier)' || true
  echo "::endgroup::"
}

make_identity
SANDBOX_IDENTITY="$(cat "$WORK/identity.sha1")"
[[ "$SANDBOX_IDENTITY" =~ ^[0-9A-F]{40}$ ]] || { echo "no signing identity" >&2; exit 1; }
build_variant "MacCheck" "io.github.konstantinpovaliaev.DeviceBatteryTray.MacCheck" yes "-" ""
build_variant "MacCheck Sandbox" "io.github.konstantinpovaliaev.DeviceBatteryTray.MacCheckSandbox" no \
  "$SANDBOX_IDENTITY" "$PACKAGE_DIR/Resources/MacCheckSandbox.entitlements"

ZIP="MacCheck-$BUILD_TAG.zip"
rm -f "$OUT/$ZIP" "$OUT/SHA256SUMS.txt"
rm -rf "$OUT/MacCheck"
ditto "$WORK/MacCheck" "$OUT/MacCheck"
(cd "$OUT" && ditto -c -k --keepParent MacCheck "$ZIP" && shasum -a 256 "$ZIP" > SHA256SUMS.txt)
ls -l "$OUT/$ZIP"
cat "$OUT/SHA256SUMS.txt"
