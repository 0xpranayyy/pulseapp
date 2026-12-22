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
def rank(t):
    name = t["name"]
    if not name.startswith("iPhone") or re.search(r"Max|Plus|mini|SE|Air|Duo|Fold|Flip", name):
        return None
    number = re.search(r"\d+", name)
    return (1 if "Pro" in name else 0, int(number.group()) if number else 0)
# The newest runtime that runs a standard iPhone: some machines also carry
# device-specific runtimes (a foldable only), which sort newest.
best = None
for r in json.load(sys.stdin)["runtimes"]:
    if r["platform"] != "iOS" or not r["isAvailable"]:
        continue
    for t in r["supportedDeviceTypes"]:
        k = rank(t)
        if k is None:
            continue
        key = ([int(p) for p in r["version"].split(".")], k)
        if best is None or key > best[0]:
            best = (key, r["identifier"], t["identifier"], t["name"])
print("Chose:", best[3], file=sys.stderr)
print(best[1], best[2])')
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

if [ "${ONLY:-}" = taps ]; then
  # Add a simulator-only UI test target in the disposable CI checkout.
  ruby -rxcodeproj - <<'RUBY' || exit 1
project = Xcodeproj::Project.open('Pulse.xcodeproj')
app = project.targets.find { |t| t.name == 'Pulse' }
tests = project.new_target(:ui_test_bundle, 'HomeTests', :ios, '26.0')
tests.add_dependency(app)
tests.add_file_references([project.main_group.new_file('Supporting/screenshots/HomeTests.swift')])
tests.build_configurations.each do |config|
  config.build_settings.merge!('PRODUCT_NAME'=>'HomeTests', 'TEST_TARGET_NAME'=>'Pulse', 'PRODUCT_BUNDLE_IDENTIFIER'=>'com.pulse.HomeTests', 'GENERATE_INFOPLIST_FILE'=>'YES', 'SWIFT_VERSION'=>'5.0')
end
project.save
scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(app)
scheme.add_test_target(tests)
scheme.set_launch_target(app)
scheme.save_as(project.path, 'HomeTests', true)
RUBY
  xcodebuild test -project Pulse.xcodeproj -scheme HomeTests -destination "id=$UDID" \
    -derivedDataPath build/dd -skipPackagePluginValidation -skipMacroValidation \
    -parallel-testing-enabled NO 2>&1 | tee build_logs/taps.log
  exit $?
fi

xcodebuild build \
  -project Pulse.xcodeproj -scheme Pulse -configuration Debug \
  -destination "id=$UDID" -derivedDataPath build/dd \
  -skipPackagePluginValidation -skipMacroValidation \
  CODE_SIGNING_ALLOWED=NO 2>&1 | tee build_logs/screenshots-build.log | grep -E "error:|\*\* BUILD"
APP=$(find build/dd/Build/Products -maxdepth 2 -name "Pulse.app" -path "*iphonesimulator*" | head -1)
[ -n "$APP" ] || { echo "No Pulse.app built"; exit 1; }
xcrun simctl install "$UDID" "$APP"

# DATA (stress, offline) and PREFIX are set by the stress runs below.
shoot() { # appearance screen seconds
  local name="${PREFIX:-}$1-$2"
  xcrun simctl ui "$UDID" appearance "$1"
  xcrun simctl terminate "$UDID" "$BUNDLE" > /dev/null 2>&1 || true
  if [ -n "${DATA:-}" ]; then
    xcrun simctl launch "$UDID" "$BUNDLE" -PulseScreen "$2" -PulseData "$DATA" > /dev/null
  else
    xcrun simctl launch "$UDID" "$BUNDLE" -PulseScreen "$2" > /dev/null
  fi
  sleep "$3"
  # Read the whole list before matching: grep -q would close the pipe early.
  RUNNING=$(xcrun simctl spawn "$UDID" launchctl list 2>/dev/null)
  if grep -q "$BUNDLE" <<< "$RUNNING"; then
    if xcrun simctl io "$UDID" screenshot --type=png "$OUT/$name.png" > /dev/null 2>&1; then
      echo "ok      $name"
    else
      echo "NO SHOT $name"
    fi
  else
    echo "CRASHED $name"
  fi
}
DATA=ticket
shoot dark trade 35
for shot in result-review result-bought result-sold result-partial result-failed result-processing share-preview redeem-preview; do
 shoot dark "$shot" 14
done
shoot light result-bought 14
shoot light result-failed 14
