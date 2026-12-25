#!/bin/bash
# Builds the preview app, runs the engine's self test and takes the screenshots into the folder given.
set -euo pipefail
cd "$(dirname "$0")"
out=${1:-shots}; mkdir -p "$out"; out=$(cd "$out" && pwd)
build=$(mktemp -d)
xcodegen generate --quiet
device=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
found = [(k, d) for k, v in json.load(sys.stdin)["devices"].items() if "iOS" in k for d in v if d["name"].startswith("iPhone")]
found.sort(key=lambda x: ([int(n) for n in x[0].split("iOS-")[1].split("-")], x[1]["name"].endswith("Pro")))
print(found[-1][1]["udid"])')
xcodebuild -project Preview.xcodeproj -scheme Preview -sdk iphonesimulator -destination "id=$device" \
  -derivedDataPath "$build" build > "$out/build.log" 2>&1 || { grep -E "error:|BUILD" "$out/build.log" | sort -u | head -60; exit 1; }
grep -E "warning: .*(Overlay)" "$out/build.log" | sort -u | head -20 || true
xcrun simctl boot "$device" 2>/dev/null || true
xcrun simctl bootstatus "$device" >/dev/null
app="$build/Build/Products/Debug-iphonesimulator/Preview.app"
id=com.claudedev.preview
xcrun simctl install "$device" "$app"
xcrun simctl launch --console-pty "$device" $id selftest | tee "$out/selftest.log" || true
passed=0; grep -q "SELFTEST OK" "$out/selftest.log" || passed=1
xcrun simctl uninstall "$device" $id; xcrun simctl install "$device" "$app" # nothing left over from the test
xcrun simctl status_bar "$device" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
# The app's clock to about 9 in the morning, like the status bar's. (Etc/GMT-8 is UTC+8.)
off=$(( (9 - 10#$(date -u +%H) + 36) % 24 - 12 )); morning="Etc/GMT$([ $off -ge 0 ] && echo "-$off" || echo "+$((-off))")"
shot() { # scene, appearance
  xcrun simctl ui "$device" appearance "$2"
  xcrun simctl terminate "$device" $id 2>/dev/null || true
  ready="$(xcrun simctl get_app_container "$device" $id data)/Documents/ready"; rm -f "$ready"
  SIMCTL_CHILD_TZ="$morning" xcrun simctl launch "$device" $id "$1" -AppleLanguages "(de)" -AppleLocale de_DE -claudedev.name "" >/dev/null
  for _ in $(seq 60); do [ -e "$ready" ] && break; sleep 1; done
  xcrun simctl io "$device" screenshot "$out/$1-$2.png" >/dev/null 2>&1
}
shot empty dark
shot empty light; shot chat dark; shot table dark; shot allowall dark; shot crash dark; shot chat light; shot permission dark; shot permission light
shot plan light; shot question dark; shot drawer dark; shot settings light; shot workspace dark; shot setup dark
ls "$out"
exit $passed
