#!/usr/bin/env bash
# Security layers 3 and 4 of the macOS plan, on the sources (runs anywhere, also on Ubuntu):
#   - the package has no dependencies, no Package.resolved, no binary targets and no plugins;
#   - BatteryCore imports nothing (Swift standard library only);
#   - no networking, process launch, dynamic loading or string-based lookups in the sources, with the few
#     MacCheck exceptions named below;
#   - CIOKitPrivate is used only by the accessory power-source reader.
# Exits 1 on any finding.
#
# Usage: bash macos/Scripts/check-package.sh
set -euo pipefail

cd "$(dirname "$0")/.."
FINDINGS=0
finding() {
  FINDINGS=$((FINDINGS + 1))
  echo "FINDING: $*"
}

# grep_sources <regex> [allowed file ...]: findings for every match outside the allowed files.
grep_sources() {
  local pattern="$1"
  shift
  local match file
  while IFS= read -r match; do
    file="${match%%:*}"
    local allowed=0
    for ok in "$@"; do [ "$file" = "$ok" ] && allowed=1; done
    [ "$allowed" = 1 ] || finding "$match"
  done < <(grep -rnE --include='*.swift' --include='*.h' --include='*.c' "$pattern" Sources Tests || true)
}

# Layer 4: the package itself.
if grep -vE '^[[:space:]]*//' Package.swift | grep -nE '\.package\(|binaryTarget|\.plugin\(|plugins:'; then
  finding "Package.swift declares a dependency, binary target or plugin"
fi
if [ -n "$(find . -name Package.resolved -not -path './.build/*')" ]; then finding "Package.resolved present"; fi

# Layer 3: BatteryCore uses the Swift standard library only.
while IFS= read -r match; do finding "BatteryCore imports a module: $match"; done \
  < <(grep -rnE '^[[:space:]]*(@_exported[[:space:]]+)?import[[:space:]]' Sources/BatteryCore || true)

# Layer 3: no networking, dynamic loading or string-based lookups anywhere.
grep_sources '^[[:space:]]*import[[:space:]]+(Network|WebKit)\b'
grep_sources '\bURLSession\b|\bNSURLConnection\b|\bCFSocket|\bCFStream'
grep_sources '\bdlopen\b|\bdlsym\b|@_silgen_name|@_cdecl|\bNSClassFromString\b|\bNSSelectorFromString\b|\bobjc_getClass\b'
grep_sources '\bperform\(|\bperformSelector\b|\bvalue\(forKey:|\bsetValue\(_?[^)]*forKey:'

# Process launch: only MacCheck's update test runs /usr/bin/ditto.
grep_sources '\bProcess\(\)|\bNSTask\b|\bposix_spawn|\bsystem\(|\bpopen\(' Sources/MacCheck/UpdateTest.swift

# Selectors: only menu code (the menu bar delegates of the app and of MacCheck).
grep_sources '#selector|\bSelector\(' Sources/MacCheck/AppDelegate.swift Sources/DeviceBatteryTray/AppDelegate.swift

# CIOKitPrivate: only the accessory power-source reader.
grep_sources '^[[:space:]]*import[[:space:]]+CIOKitPrivate\b' Sources/MacSources/AccessoryPowerSource.swift

# GameController output: never set lights, player index, haptics, motion or triggers; no discovery.
grep_sources '\.(playerIndex|light|haptics|motion|adaptiveTrigger)\b[[:space:]]*[.=]|startWirelessControllerDiscovery|shouldMonitorBackgroundEvents'

echo "$FINDINGS finding(s)"
[ "$FINDINGS" -eq 0 ]
