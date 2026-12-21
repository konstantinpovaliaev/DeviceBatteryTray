#!/usr/bin/env bash
# Security layer 2 of the macOS plan: inspects a signed app, once per architecture, for what its binary can
# reach: entitlements, linked frameworks, imported C symbols, Objective-C classes and selectors, and
# Swift-native Foundation API. Phase 0: report-only (prints findings, exits 0). From Phase 1, --fail makes
# findings fail the build.
#
# Usage: bash macos/Scripts/check-binary.sh [--fail] --profile maccheck|product <App.app> [<App.app> ...]
#
# The "maccheck" profile is for the diagnostic tool: it may write its recording, run ditto for the update
# test, open the issue page and use Bluetooth. The "product" profile denies all of that.
set -euo pipefail

FAIL=0
PROFILE=""
APPS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --fail) FAIL=1; shift ;;
    --profile) PROFILE="$2"; shift 2 ;;
    *) APPS+=("$1"); shift ;;
  esac
done
[ "$PROFILE" = "maccheck" ] || [ "$PROFILE" = "product" ] || { echo "--profile maccheck|product" >&2; exit 2; }
[ "${#APPS[@]}" -gt 0 ] || { echo "no app given" >&2; exit 2; }

# Frameworks and libraries that may be linked (otool -L), as extended regular expressions on the path.
FRAMEWORKS_COMMON='/(Foundation|CoreFoundation|AppKit|IOKit|CoreAudio|GameController|UserNotifications|ServiceManagement|CoreServices|Combine|CoreGraphics|CoreText|QuartzCore|Security|ApplicationServices)\.framework/|/usr/lib/(libSystem|libobjc|libc\+\+|libswift[A-Za-z_]*)\.|/usr/lib/swift/libswift'
FRAMEWORKS_MACCHECK='/(CoreBluetooth|CryptoKit)\.framework/'

# Imported C symbols denied everywhere (nm -m -u). Network, process launch, dynamic loading, writes to
# devices, string-based class and selector lookup.
DENY_SYMBOLS_COMMON='^_(socket|connect|getaddrinfo|nw_[a-z_]+|CFSocket[A-Za-z]*|CFStream[A-Za-z]*|CFReadStream[A-Za-z]*|CFWriteStream[A-Za-z]*|fork|vfork|execv[a-z]*|execl[a-z]*|system|popen|dlopen|dlsym|IOHIDDeviceSetReport[A-Za-z]*|IOHIDDeviceSetValue[A-Za-z]*|IOHIDDeviceOpen|IOServiceOpen|IOConnectCall[A-Za-z]*|IORegistryEntrySetCFPropert[a-z]*|NSClassFromString|NSSelectorFromString|objc_getClass|sel_registerName)$'
# Denied in the product only: process launch and file writes (MacCheck runs ditto and writes its recording).
DENY_SYMBOLS_PRODUCT='^_(posix_spawn[a-z_]*|open|fopen|creat|write|pwrite)$'

# Objective-C classes (imported _OBJC_CLASS_$_ symbols).
DENY_CLASSES_COMMON='^_OBJC_CLASS_\$_(NSURLSession|NSURLConnection|NSStream|NSInputStream|NSOutputStream|NSNetService|NSNetServiceBrowser|NSAppleScript|NSUserAppleScriptTask|WKWebView|NSXPCConnection)$'
DENY_CLASSES_PRODUCT='^_OBJC_CLASS_\$_(NSTask|CBCentralManager|CBPeripheral|CBPeripheralManager|NSPasteboard|NSFileHandle)$'

# Selectors the binary calls (__objc_selrefs).
DENY_SELECTORS_COMMON='^(performSelector:.*|valueForKey:|setValue:forKey:|setPlayerIndex:|setColor:|createEngineWithLocality:|setSensorsActive:|setModeOffWithResistiveStrength:|setModeFeedbackWithStartPosition:.*|setModeWeaponWithStartPosition:.*|setModeVibrationWithStartPosition:.*|setModeSlopeFeedbackWithStartPosition:.*|startWirelessControllerDiscoveryWithCompletionHandler:|setShouldMonitorBackgroundEvents:)$'
DENY_SELECTORS_PRODUCT='^(writeToURL:.*|writeToFile:.*|createFileAtPath:.*|openURL:|openApplicationAtURL:.*|launchApplication.*|setString:forType:|terminate|forceTerminate)$'

# Swift-native Foundation API (nm -u | swift demangle).
DENY_SWIFT_COMMON='Foundation\.URLSession|Foundation\.URLRequest'
DENY_SWIFT_PRODUCT='Foundation\.Process|Foundation\.Data\.write\(to:|\(extension in Foundation\):Swift\.StringProtocol\.write\(to:|Foundation\.Data\.init\(contentsOf:|Foundation\.FileHandle\.init\(forWritingTo:'

if [ "$PROFILE" = "product" ]; then
  FRAMEWORKS="$FRAMEWORKS_COMMON"
  DENY_SYMBOLS="$DENY_SYMBOLS_COMMON|$DENY_SYMBOLS_PRODUCT"
  DENY_CLASSES="$DENY_CLASSES_COMMON|$DENY_CLASSES_PRODUCT"
  DENY_SELECTORS="$DENY_SELECTORS_COMMON|$DENY_SELECTORS_PRODUCT"
  DENY_SWIFT="$DENY_SWIFT_COMMON|$DENY_SWIFT_PRODUCT"
else
  FRAMEWORKS="$FRAMEWORKS_COMMON|$FRAMEWORKS_MACCHECK"
  DENY_SYMBOLS="$DENY_SYMBOLS_COMMON"
  DENY_CLASSES="$DENY_CLASSES_COMMON"
  DENY_SELECTORS="$DENY_SELECTORS_COMMON"
  DENY_SWIFT="$DENY_SWIFT_COMMON"
fi

FINDINGS=0
finding() {
  FINDINGS=$((FINDINGS + 1))
  echo "  FINDING: $*"
}

for app in "${APPS[@]}"; do
  executable="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app/Contents/Info.plist")"
  binary="$app/Contents/MacOS/$executable"
  echo "== $app ($PROFILE)"

  echo "-- entitlements"
  entitlements="$(codesign -d --entitlements - --xml "$app" 2>/dev/null || true)"
  echo "${entitlements:-<none>}" | plutil -p - 2>/dev/null || echo "  <none>"
  if echo "$entitlements" | grep -q 'com.apple.security.network'; then finding "network entitlement"; fi
  if [ "$PROFILE" = "product" ] && echo "$entitlements" | grep -q 'com.apple.security.device.bluetooth'; then
    finding "Bluetooth entitlement"
  fi

  for arch in $(lipo -archs "$binary"); do
    echo "-- $arch: linked frameworks"
    otool -arch "$arch" -L "$binary" | tail -n +2 | awk '{print $1}' | while read -r lib; do
      if echo "$lib" | grep -Eq "$FRAMEWORKS"; then echo "  ok $lib"; else echo "  FINDING: framework $lib"; fi
    done

    undefined="$(nm -arch "$arch" -u "$binary")"
    echo "-- $arch: imported C symbols ($(echo "$undefined" | grep -vc '^_\$s\|^_OBJC_' || true) non-Swift)"
    while read -r symbol; do finding "$arch symbol $symbol"; done < <(echo "$undefined" | grep -E "$DENY_SYMBOLS" || true)

    echo "-- $arch: Objective-C classes"
    echo "$undefined" | grep '^_OBJC_CLASS_\$_' | sed 's/^_OBJC_CLASS_\$_/  /' | sort -u | tr '\n' ' '
    echo
    while read -r class; do finding "$arch class $class"; done < <(echo "$undefined" | grep -E "$DENY_CLASSES" || true)

    echo "-- $arch: selectors"
    selectors="$(otool -arch "$arch" -v -s __DATA __objc_selrefs "$binary" 2>/dev/null \
      | sed -n 's/.*__TEXT:__objc_methname:\(.*\)$/\1/p' | sort -u || true)"
    echo "  $(echo "$selectors" | grep -c . || true) selectors"
    while read -r selector; do finding "$arch selector $selector"; done < <(echo "$selectors" | grep -E "$DENY_SELECTORS" || true)

    echo "-- $arch: Swift API"
    demangled="$(echo "$undefined" | grep '^_\$s' | xcrun swift-demangle 2>/dev/null || true)"
    while read -r api; do finding "$arch Swift ${api:0:200}"; done < <(echo "$demangled" | grep -E "$DENY_SWIFT" || true)
  done
done

echo "== $FINDINGS finding(s)"
if [ "$FINDINGS" -gt 0 ] && [ "$FAIL" = 1 ]; then exit 1; fi
exit 0
