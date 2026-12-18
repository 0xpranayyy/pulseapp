#!/bin/bash
# Builds Pulse for the iPhone Simulator, launches it on each screen through
# the Debug-only `-PulseScreen` launch argument (Pulse/App/ScreenshotRoute.swift)
# and saves a screenshot of each, in light and dark. Run on a Mac with Xcode;
# Codemagic's `ios-screenshots` workflow runs it. Output: shots/*.png
set -uo pipefail

OUT=${OUT:-shots}
BUNDLE=${BUNDLE:-com.pulse.polymarket}
mkdir -p "$OUT" build_logs

# The newest iOS runtime, and the newest standard iPhone Pro it supports:
# no Max, Plus, mini, SE, Air or foldable, so screenshots are one display at
# the usual 6.3-inch size.
read -r RUNTIME TYPE < <(xcrun simctl list runtimes -j | python3 -c '
import json, re, sys
runtimes = [r for r in json.load(sys.stdin)["runtimes"]
            if r["platform"] == "iOS" and r["isAvailable"]]
runtime = max(runtimes, key=lambda r: [int(p) for p in r["version"].split(".")])
types = runtime["supportedDeviceTypes"]
print("Supported:", ", ".join(t["name"] for t in types), file=sys.stderr)
def rank(t):
    name = t["name"]
    if not name.startswith("iPhone") or re.search(r"Max|Plus|mini|SE|Air|Duo|Fold|Flip", name):
        return (-1, -1)
    number = re.search(r"\d+", name)
    return (1 if "Pro" in name else 0, int(number.group()) if number else 0)
best = max(types, key=rank)
print(runtime["identifier"], best["identifier"])')
echo "Runtime: $RUNTIME"
echo "Device type: $TYPE"
UDID=$(xcrun simctl create PulseShots "$TYPE" "$RUNTIME") || exit 1
echo "Simulator: $UDID"
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b > /dev/null
# The 9:41, full-battery status bar of Apple's own screenshots.
xcrun simctl status_bar "$UDID" override --time 9:41 --dataNetwork wifi \
  --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 \
  --batteryState charged --batteryLevel 100

xcodebuild build \
  -project Pulse.xcodeproj -scheme Pulse -configuration Debug \
  -destination "id=$UDID" -derivedDataPath build/dd \
  -skipPackagePluginValidation -skipMacroValidation \
  CODE_SIGNING_ALLOWED=NO 2>&1 | tee build_logs/screenshots-build.log | grep -E "error:|\*\* BUILD"
APP=$(find build/dd/Build/Products -maxdepth 2 -name "Pulse.app" -path "*iphonesimulator*" | head -1)
[ -n "$APP" ] || { echo "No Pulse.app built"; exit 1; }
xcrun simctl install "$UDID" "$APP"

shoot() { # appearance screen seconds
  xcrun simctl ui "$UDID" appearance "$1"
  xcrun simctl terminate "$UDID" "$BUNDLE" > /dev/null 2>&1
  xcrun simctl launch "$UDID" "$BUNDLE" -PulseScreen "$2" > /dev/null
  sleep "$3"
  # Read the whole list before matching: grep -q would close the pipe early.
  RUNNING=$(xcrun simctl spawn "$UDID" launchctl list 2>/dev/null)
  if grep -q "$BUNDLE" <<< "$RUNNING"; then
    if xcrun simctl io "$UDID" screenshot --type=png "$OUT/$1-$2.png" > /dev/null 2>&1; then
      echo "ok      $1 $2"
    else
      echo "NO SHOT $1 $2"
    fi
  else
    echo "CRASHED $1 $2"
  fi
}

# A first launch is slow (caches, fonts, network); warm up so the first
# screenshot isn't taken mid-launch.
xcrun simctl launch "$UDID" "$BUNDLE" -PulseScreen home > /dev/null
sleep 20

# Onboarding is always light.
for n in 1 2 3 4 5; do shoot light "onboarding-$n" 7; done
for mode in light dark; do
  shoot "$mode" splash 4
  for screen in home search portfolio activity profile signin keysafety legal; do shoot "$mode" "$screen" 9; done
  shoot "$mode" market 14
  shoot "$mode" trade 18
done

# The opening animation, as a burst of screenshots from a cold launch in
# each appearance (simctl's video only writes frames when the screen
# changes, so its timing can't be trusted). Each file name carries the
# milliseconds since launch.
for mode in light dark; do
  xcrun simctl ui "$UDID" appearance "$mode"
  xcrun simctl terminate "$UDID" "$BUNDLE" > /dev/null 2>&1
  sleep 2
  START=$(python3 -c 'import time; print(int(time.time()*1000))')
  xcrun simctl launch "$UDID" "$BUNDLE" -PulseScreen opening > /dev/null
  for i in $(seq 1 28); do
    NOW=$(python3 -c 'import time; print(int(time.time()*1000))')
    xcrun simctl io "$UDID" screenshot --type=png "$OUT/opening-$mode-$(printf %05d $((NOW - START))).png" > /dev/null 2>&1
  done
  echo "ok      $mode opening burst"
done

# The app's own log, for anything that crashed.
xcrun simctl spawn "$UDID" log show --last 15m --style compact \
  --predicate 'process == "Pulse"' > build_logs/app.log 2>/dev/null || true
ls "$OUT"
