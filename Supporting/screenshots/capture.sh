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
import json, os, re, sys
small = os.environ.get("SMALL")
def rank(t):
    name = t["name"]
    if small:
        # The narrowest first: the SE, then a mini, then the "e" models.
        for n, pattern in enumerate([r"SE", r"mini", r"\d+e$"]):
            if name.startswith("iPhone") and re.search(pattern, name):
                return (3 - n, int((re.search(r"\d+", name) or [0])[0]))
        return None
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
        version = [int(p) for p in r["version"].split(".")]
        # For a small phone the size matters more than the newest iOS.
        if small and version[0] < 26:
            continue
        key = (k, version) if small else (version, k)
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

# ONLY=studio: the trade sheet, every order result and the share and redeem
# previews, dark, on the ticket fixture (from the qa/pulse-studio branch).
if [ "${ONLY:-}" = studio ]; then
  DATA=ticket
  shoot dark trade 35
  for shot in result-review result-bought result-sold result-partial result-failed result-processing share-preview share-ink share-market redeem-preview; do
    shoot dark "$shot" 14
  done
  shoot light result-bought 14
  shoot light result-failed 14
  unset DATA
  ls "$OUT"
  exit 0
fi

# ONLY=share: the share card in each style, dark and light.
if [ "${ONLY:-}" = share ]; then
  for shot in share-preview share-ink share-market; do
    shoot dark "$shot" 14
  done
  shoot light share-preview 14
  ls "$OUT"
  exit 0
fi

# ONLY=back: films a market opened and left, by the back button and by a
# swipe, to see that the tab bar returns together with the page.
if [ "${ONLY:-}" = back ]; then
  ruby -rxcodeproj - <<'RUBY' || exit 1
project = Xcodeproj::Project.open('Pulse.xcodeproj')
app = project.targets.find { |t| t.name == 'Pulse' }
tests = project.new_target(:ui_test_bundle, 'BackTests', :ios, '26.0')
tests.add_dependency(app)
tests.add_file_references([project.main_group.new_file('Supporting/screenshots/BackTests.swift')])
tests.build_configurations.each do |config|
  config.build_settings.merge!('PRODUCT_NAME'=>'BackTests', 'TEST_TARGET_NAME'=>'Pulse', 'PRODUCT_BUNDLE_IDENTIFIER'=>'com.pulse.BackTests', 'GENERATE_INFOPLIST_FILE'=>'YES', 'SWIFT_VERSION'=>'5.0')
end
project.save
scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(app)
scheme.add_test_target(tests)
scheme.set_launch_target(app)
scheme.save_as(project.path, 'BackTests', true)
RUBY
  COMMON=(-project Pulse.xcodeproj -scheme BackTests -destination "id=$UDID" -derivedDataPath build/dd
          -skipPackagePluginValidation -skipMacroValidation -parallel-testing-enabled NO)
  xcodebuild build-for-testing "${COMMON[@]}" > build_logs/back-build.log 2>&1
  grep -E "error:|\*\* " build_logs/back-build.log | sort -u | head -40
  grep -q "BUILD SUCCEEDED" build_logs/back-build.log || exit 1
  xcrun simctl ui "$UDID" appearance dark
  xcrun simctl io "$UDID" recordVideo --codec=h264 "$OUT/back.mp4" &
  recorder=$!
  xcodebuild test-without-building "${COMMON[@]}" > build_logs/back.log 2>&1
  result=$?
  kill -INT "$recorder"; wait "$recorder"
  grep -E "error:|Executed|passed|failed" build_logs/back.log | sort -u | tail -20
  ls -la "$OUT"
  exit $result
fi

# ONLY=hunt: looks for crashes, freezes and growing memory. An optimised
# build of the app is used at random, then for trades, then to save a card,
# with a record of the main thread's stalls, memory and busiest code.
# HUNT_CODE=<commit> uses an earlier version of the app, to look for what
# its users met.
if [ "${ONLY:-}" = hunt ]; then
  LOGS=$PWD/build_logs
  if [ -n "${HUNT_CODE:-}" ]; then
    git cat-file -e "$HUNT_CODE^{commit}" 2>/dev/null || git fetch -q origin "$HUNT_CODE" || exit 1
    git rm -rq --cached Pulse PulseCore && rm -rf Pulse PulseCore
    git checkout -q "$HUNT_CODE" -- Pulse PulseCore Supporting/Info.plist || exit 1
    echo "Using the app as of $HUNT_CODE"
  fi
  SDK=$(xcrun --sdk iphoneos --show-sdk-path)
  { xcodebuild -version; swift --version 2>/dev/null | head -1
    grep -n -B1 -A1 "ResetHandler\|StoppedHandler" "$SDK/System/Library/Frameworks/CoreHaptics.framework/Headers/CHHapticEngine.h"; } > "$LOGS/toolchain.log" 2>&1
  ruby -rxcodeproj - <<'RUBY' || exit 1
project = Xcodeproj::Project.open('Pulse.xcodeproj')
app = project.targets.find { |t| t.name == 'Pulse' }
tests = project.new_target(:ui_test_bundle, 'HuntTests', :ios, '26.0')
tests.add_dependency(app)
tests.add_file_references([project.main_group.new_file('Supporting/screenshots/HuntTests.swift')])
tests.build_configurations.each do |config|
  config.build_settings.merge!('PRODUCT_NAME'=>'HuntTests', 'TEST_TARGET_NAME'=>'Pulse', 'PRODUCT_BUNDLE_IDENTIFIER'=>'com.pulse.HuntTests', 'GENERATE_INFOPLIST_FILE'=>'YES', 'SWIFT_VERSION'=>'5.0')
end
project.save
scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(app)
scheme.add_test_target(tests)
scheme.set_launch_target(app)
scheme.save_as(project.path, 'HuntTests', true)
RUBY
  COMMON=(-project Pulse.xcodeproj -scheme HuntTests -destination "id=$UDID" -derivedDataPath build/dd
          -skipPackagePluginValidation -skipMacroValidation -parallel-testing-enabled NO)
  xcodebuild build-for-testing "${COMMON[@]}" SWIFT_OPTIMIZATION_LEVEL=-O SWIFT_COMPILATION_MODE=wholemodule \
    > "$LOGS/hunt-build.log" 2>&1
  grep -E "error:|\*\* " "$LOGS/hunt-build.log" | sort -u | head -40
  grep -q "BUILD SUCCEEDED" "$LOGS/hunt-build.log" || exit 1
  APP=$(find build/dd/Build/Products -maxdepth 2 -name "Pulse.app" -path "*iphonesimulator*" | head -1)
  touch "$LOGS/started"
  hunt() { # test, log name
    xcodebuild test-without-building "${COMMON[@]}" -only-testing:"HuntTests/HuntTests/$1" > "$LOGS/$2.log" 2>&1
    grep -E "HUNT|error:|Executed|passed|failed" "$LOGS/$2.log" | sort -u | tail -30
  }
  # Memory every 5 seconds, and where the time goes, every 40.
  ( n=0; while true; do
      pid=$(pgrep -f "Pulse.app/Pulse" | head -1)
      if [ -n "$pid" ]; then
        echo "$(date +%s) $pid $(ps -o rss=,%cpu= -p "$pid")" >> "$LOGS/memory.log"
        [ $((n % 8)) = 0 ] && sample "$pid" 3 -mayDie -file "$LOGS/sample-$n.log" > /dev/null 2>&1
      fi
      n=$((n + 1)); sleep 5
    done ) &
  WATCH=$!
  hunt testBrowsing browsing
  hunt testTrading trading
  hunt testSavingACard saving
  kill "$WATCH"
  for f in /tmp/pulse-hangs-*.txt; do [ -f "$f" ] && cp "$f" "$LOGS/$(basename "$f" .txt).log"; done
  find ~/Library/Logs/DiagnosticReports -name "Pulse*" -newer "$LOGS/started" -print 2>/dev/null | while read -r f; do
    cp "$f" "$LOGS/crash-$(basename "$f").log"; done
  ls "$LOGS"
  exit 0
fi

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
  CODE_SIGNING_ALLOWED=NO ${PULSE_APP_STORE:+PULSE_FEATURES=} 2>&1 | tee build_logs/screenshots-build.log | grep -E "error:|\*\* BUILD"
# A failed build must stop the run: capturing would only film the last
# good app, or nothing.
grep -q "\*\* BUILD SUCCEEDED \*\*" build_logs/screenshots-build.log || { echo "Build failed"; exit 1; }
APP=$(find build/dd/Build/Products -maxdepth 2 -name "Pulse.app" -path "*iphonesimulator*" | head -1)
[ -n "$APP" ] || { echo "No Pulse.app built"; exit 1; }
bash Supporting/check_perps.sh "$APP" || exit 1
xcrun simctl install "$UDID" "$APP"

# DATA (stress, offline) and PREFIX are set by the stress runs below.
shoot() { # appearance screen seconds
  local name="${PREFIX:-}$1-$2"
  xcrun simctl ui "$UDID" appearance "$1"
  xcrun simctl terminate "$UDID" "$BUNDLE" > /dev/null 2>&1 || true
  local extra=()
  [ -n "${DATA:-}" ] && extra+=(-PulseData "$DATA")
  [ -n "${AMOUNT:-}" ] && extra+=(-PulseAmount "$AMOUNT")
  [ -n "${DEMOCALLS:-}" ] && extra+=(-PulseDemoCalls YES)
  xcrun simctl launch "$UDID" "$BUNDLE" -PulseScreen "$2" ${extra[@]+"${extra[@]}"} > /dev/null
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

# A first launch is slow (caches, fonts, network); warm up so the first
# screenshot isn't taken mid-launch.
xcrun simctl launch "$UDID" "$BUNDLE" -PulseScreen home > /dev/null
sleep 20

if [ "${ONLY:-}" = orders ]; then
  set -e
  DATA=ticket
  for mode in dark light; do
    for screen in trade result-review result-processing result-bought result-sold result-partial result-delayed result-placed result-unfilled result-uncertain result-failed; do
      if [[ "$mode" = dark && ( "$screen" = result-bought || "$screen" = result-sold ) ]]; then
        xcrun simctl io "$UDID" recordVideo --codec=h264 "$OUT/$screen.mp4" &
        recorder=$!
        sleep 1
        shoot "$mode" "$screen" 22
        kill -INT "$recorder"
        wait "$recorder" || test -s "$OUT/$screen.mp4"
      else
        # A cold launch can take most of ten seconds on a busy runner; the
        # result routes then need about four more to reach their screen.
        shoot "$mode" "$screen" 18
      fi
      test -s "$OUT/$mode-$screen.png"
    done
  done
  xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
  DATA=stress PREFIX=large- shoot dark result-failed 12
  test -s "$OUT/large-dark-result-failed.png"
  ls "$OUT"
  exit 0
fi

# ONLY=trade: the buy and sell sheets on the demo account, empty and with
# an amount typed, both appearances and the largest text size, then the
# signed-out sheet.
if [ "${ONLY:-}" = trade ]; then
  DATA=demo
  for mode in dark light; do
    AMOUNT= shoot "$mode" portfolio-buy 16
    AMOUNT=10 PREFIX=typed- shoot "$mode" portfolio-buy 16
    AMOUNT=5 PREFIX=typed- shoot "$mode" portfolio-sell 16
  done
  AMOUNT= shoot dark portfolio-sell-small 16
  xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
  AMOUNT=10 PREFIX=large- shoot dark portfolio-buy 16
  xcrun simctl ui "$UDID" content_size large
  unset DATA
  shoot dark trade 16
  ls "$OUT"
  exit 0
fi

# ONLY=demo: every signed-in screen on a made-up account built from live
# markets (Pulse/App/DemoAccount.swift): Portfolio and its filters, a
# holding, the sell and buy sheets (including a holding worth under $1),
# Activity's orders and history, the account sheet and Settings. Light and
# dark, then the largest text size.
if [ "${ONLY:-}" = demo ]; then
  DATA=demo
  for mode in dark light; do
    for screen in portfolio portfolio-lower portfolio-redeemable portfolio-lost portfolio-holding \
                  portfolio-sell portfolio-sell-small portfolio-buy activity activity-history drawer profile; do
      shoot "$mode" "$screen" 16
    done
  done
  xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
  PREFIX=large-
  for screen in portfolio portfolio-sell activity; do shoot dark "$screen" 16; done
  xcrun simctl ui "$UDID" content_size large
  unset DATA PREFIX
  xcrun simctl spawn "$UDID" log show --last 15m --style compact \
    --predicate 'process == "Pulse"' > build_logs/app.log 2>/dev/null || true
  ls "$OUT"
  exit 0
fi

# ONLY=scenes: the live scene of a big game in each sport, driven by a
# scripted replay (Pulse/Features/MarketDetail/SceneReplay.swift): a video
# of each in dark, a still in light, then the largest text size and Reduce
# Motion's still scene.
# ONLY=plays: real games from last night, read through the live relay's
# /sports/plays, their plays fed in one by one (SceneReplay.replay).
# ONLY=receipt: the printed receipts in both appearances, a video of one
# printing, and the largest text size.
if [ "${ONLY:-}" = receipt ]; then
  xcrun simctl ui "$UDID" appearance dark
  xcrun simctl io "$UDID" recordVideo --codec=h264 "$OUT/receipt-print.mp4" &
  recorder=$!
  sleep 1
  shoot dark result-bought 22
  kill -INT "$recorder"
  wait "$recorder" || test -s "$OUT/receipt-print.mp4"
  for screen in result-sold result-placed result-partial; do shoot dark "$screen" 20; done
  for screen in result-bought result-sold result-placed; do shoot light "$screen" 20; done
  xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
  PREFIX=large- shoot light result-bought 22
  xcrun simctl ui "$UDID" content_size large
  ls "$OUT"
  exit 0
fi

if [ "${ONLY:-}" = plays ]; then
  for sport in hockey basketball football; do
    xcrun simctl ui "$UDID" appearance dark
    xcrun simctl io "$UDID" recordVideo --codec=h264 "$OUT/plays-$sport.mp4" &
    recorder=$!
    sleep 1
    shoot dark "plays-$sport" 34
    kill -INT "$recorder"
    wait "$recorder" || test -s "$OUT/plays-$sport.mp4"
    shoot light "plays-$sport" 30
  done
  xcrun simctl spawn "$UDID" log show --last 20m --style compact \
    --predicate 'process == "Pulse"' > build_logs/app.log 2>/dev/null || true
  ls "$OUT"
  exit 0
fi

if [ "${ONLY:-}" = scenes ] || [ "${ONLY:-}" = match ]; then
  for sport in soccer basketball tennis football hockey; do
    xcrun simctl ui "$UDID" appearance dark
    xcrun simctl io "$UDID" recordVideo --codec=h264 "$OUT/scene-$sport.mp4" &
    recorder=$!
    sleep 1
    shoot dark "scene-$sport" 24
    kill -INT "$recorder"
    wait "$recorder" || test -s "$OUT/scene-$sport.mp4"
    shoot light "scene-$sport" 18
  done
  xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
  PREFIX=large- shoot dark scene-basketball 18
  xcrun simctl ui "$UDID" content_size large
  xcrun simctl spawn "$UDID" defaults write com.apple.Accessibility ReduceMotionEnabled -bool true || true
  PREFIX=still- shoot light scene-tennis 18
  xcrun simctl spawn "$UDID" defaults write com.apple.Accessibility ReduceMotionEnabled -bool false || true
  unset PREFIX
  xcrun simctl spawn "$UDID" log show --last 20m --style compact \
    --predicate 'process == "Pulse"' > build_logs/app.log 2>/dev/null || true
  ls "$OUT"
  exit 0
fi

# ONLY=receipts: the bought and sold receipts, light and dark.
if [ "${ONLY:-}" = receipts ]; then
  for mode in light dark; do
    for screen in result-bought result-sold; do
      shoot "$mode" "$screen" 18
      test -s "$OUT/$mode-$screen.png" || exit 1
    done
  done
  exit 0
fi

# ONLY=stability: keep each process alive through repeated quote and score refreshes.
if [ "${ONLY:-}" = stability ]; then
  set -e
  for screen in home game; do
    xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
    launch=$(xcrun simctl launch "$UDID" "$BUNDLE" -PulseScreen "$screen")
    pid=${launch##*: }
    [[ "$pid" =~ ^[0-9]+$ ]] || exit 1
    for step in {1..12}; do
      sleep 15
      if ! xcrun simctl spawn "$UDID" launchctl list | awk -v pid="$pid" '$1 == pid { found=1 } END { exit !found }'; then
        echo "Pulse exited on $screen by $((15 * step)) seconds"
        exit 1
      fi
      if [ "$step" = 2 ] || [ "$step" = 12 ]; then
        xcrun simctl io "$UDID" screenshot --type=png "$OUT/$screen-$step.png"
      fi
    done
    echo "Pulse stayed running on $screen for 180 seconds"
  done
  exit 0
fi

# ONLY=audit: every screen including the lower parts of Home and the market
# page, in light and dark; bursts of shots of idle screens, to find anything
# that moves when it shouldn't (diff the frames); and shots in the first
# seconds after launch, to find layout that jumps as data lands.
if [ "${ONLY:-}" = audit ]; then
  for mode in light dark; do
    for screen in home home-lower home-bottom search market market-lower market-bottom \
                  game game-lines trade result-bought portfolio activity profile signin legal withdrawn; do
      shoot "$mode" "$screen" 14
    done
  done
  xcrun simctl ui "$UDID" appearance light
  for screen in market game home search; do
    xcrun simctl terminate "$UDID" "$BUNDLE" > /dev/null 2>&1
    xcrun simctl launch "$UDID" "$BUNDLE" -PulseScreen "$screen" > /dev/null
    sleep 16
    for i in $(seq -w 1 30); do
      xcrun simctl io "$UDID" screenshot --type=png "$OUT/burst-$screen-$i.png" > /dev/null 2>&1
    done
    echo "ok      burst $screen"
  done
  # Tab icon effects: the bar stepping through its tabs.
  xcrun simctl terminate "$UDID" "$BUNDLE" > /dev/null 2>&1
  xcrun simctl launch "$UDID" "$BUNDLE" -PulseScreen tabmotion > /dev/null
  sleep 1.2
  for i in $(seq -w 1 60); do
    xcrun simctl io "$UDID" screenshot --type=png "$OUT/tabs-$i.png" > /dev/null 2>&1
  done
  echo "ok      tab motion"
  # Category switches in Search: nothing above the list may move.
  xcrun simctl terminate "$UDID" "$BUNDLE" > /dev/null 2>&1
  xcrun simctl launch "$UDID" "$BUNDLE" -PulseScreen search-switch > /dev/null
  sleep 9
  for i in $(seq -w 1 45); do
    xcrun simctl io "$UDID" screenshot --type=png "$OUT/switch-search-$i.png" > /dev/null 2>&1
  done
  echo "ok      switch search"
  for screen in home market search; do
    xcrun simctl terminate "$UDID" "$BUNDLE" > /dev/null 2>&1
    sleep 1
    START=$(python3 -c 'import time; print(int(time.time()*1000))')
    xcrun simctl launch "$UDID" "$BUNDLE" -PulseScreen "$screen" > /dev/null
    for i in $(seq 1 24); do
      NOW=$(python3 -c 'import time; print(int(time.time()*1000))')
      xcrun simctl io "$UDID" screenshot --type=png "$OUT/load-$screen-$(printf %05d $((NOW - START))).png" > /dev/null 2>&1
    done
    echo "ok      load $screen"
  done
  DATA=stress PREFIX="stress-"
  for screen in home search market game trade; do shoot light "$screen" 10; done
  xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
  PREFIX="stress-a11y-"
  for screen in home search market trade; do shoot light "$screen" 10; done
  xcrun simctl ui "$UDID" content_size large
  exit 0
fi

# ONLY=profile: Settings and the watchlist page, light and dark.
if [ "${ONLY:-}" = profile ]; then
  for mode in light dark; do
    for screen in profile watchlist; do shoot "$mode" "$screen" 14; done
  done
  exit 0
fi

# ONLY=shell: the front of the app: Home, Live, the account sheet, Settings,
# sign-in and a game, light and dark.
if [ "${ONLY:-}" = shell ]; then
  for mode in light dark; do
    for screen in home live drawer profile signin search; do shoot "$mode" "$screen" 16; done
    shoot "$mode" home-lower 18
  done
  exit 0
fi

# ONLY=home: Home with its match cards, each of its tabs and the folded
# header, dark and light, with the longest names and at the largest text.
if [ "${ONLY:-}" = home ]; then
  for screen in home home-folded home-new home-live home-sports home-crypto home-politics home-lower home-bottom; do
    shoot dark "$screen" 13
  done
  for screen in home home-folded home-new home-sports home-crypto; do shoot light "$screen" 13; done
  DATA=stress PREFIX=stress-
  for screen in home home-live home-sports; do shoot dark "$screen" 10; done
  unset DATA
  PREFIX=large-
  xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
  for screen in home home-new home-sports home-crypto; do shoot dark "$screen" 13; done
  xcrun simctl ui "$UDID" content_size large
  unset PREFIX
  ls "$OUT"
  exit 0
fi

# ONLY=market: the market page from top to bottom, dark, light, at the
# largest text and with the longest names.
if [ "${ONLY:-}" = market ]; then
  for look in dark light; do
    for screen in market market-dates market-lower market-trades market-holders market-bottom game; do
      shoot "$look" "$screen" 14
    done
  done
  DATA=stress PREFIX=stress-
  for screen in market-dates market-lower market-trades market-holders; do shoot light "$screen" 12; done
  unset DATA
  PREFIX=large-
  xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
  for screen in market-dates market-lower market-trades market-holders market-bottom; do shoot light "$screen" 14; done
  xcrun simctl ui "$UDID" content_size large
  unset PREFIX
  ls "$OUT"
  exit 0
fi

# ONLY=side: taking the other side of a friend's pick, dark, light and at
# the largest text.
if [ "${ONLY:-}" = side ]; then
  for look in dark light; do
    for screen in side-send side-take side-taken side-friends side-result side-lost; do shoot "$look" "$screen" 14; done
  done
  PREFIX=large-
  xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
  for screen in side-send side-take side-taken side-friends side-result; do shoot dark "$screen" 14; done
  xcrun simctl ui "$UDID" content_size large
  unset PREFIX
  ls "$OUT"
  exit 0
fi

# ONLY=paper: the daily paper's card on Home and each of its six pages,
# dark, light and at the largest text.
if [ "${ONLY:-}" = paper ]; then
  for look in dark light; do
    for screen in home paper-1 paper-2 paper-3 paper-4 paper-5 paper-6; do shoot "$look" "$screen" 16; done
  done
  PREFIX=large-
  xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
  for screen in paper-1 paper-2 paper-3 paper-4 paper-5 paper-6; do shoot dark "$screen" 16; done
  xcrun simctl ui "$UDID" content_size large
  unset PREFIX
  ls "$OUT"
  exit 0
fi

# ONLY=tour: one dark shot of every main screen, signed out and on the
# demo account, to compare the app against the design boards.
if [ "${ONLY:-}" = tour ]; then
  for screen in home home-lower search live onboarding-2 onboarding-3 onboarding-4 onboarding-5 onboarding-6 signin; do
    shoot dark "$screen" 12
  done
  DATA=demo
  for screen in portfolio portfolio-holding portfolio-buy activity activity-history drawer profile; do
    shoot dark "$screen" 16
  done
  unset DATA
  exit 0
fi

# ONLY=pip: Pip and the daily call. Home's call card before and after a
# call, goals and stickers, a pack being opened, the year's recap, Pip in
# empty states, trade results and onboarding; dark and light, and the
# largest text size. A made-up journal gives goals something to show.
if [ "${ONLY:-}" = pip ]; then
  DEMOCALLS=1
  for mode in dark light; do
    shoot $mode home 14
    shoot $mode call-made 14
    shoot $mode goals 10
  done
  shoot dark unlock 6
  PREFIX=opening- shoot dark unlock-open 2
  PREFIX=opened- shoot dark unlock-open 5
  for page in 1 2 3; do shoot dark recap-$page 8; done
  shoot dark watchlist 8
  shoot light watchlist 8
  DATA=stress shoot dark result-failed 12
  DATA=stress shoot dark result-bought 14
  for step in 3 6; do shoot dark onboarding-$step 10; done
  xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
  PREFIX=large- shoot dark home 14
  PREFIX=large- shoot dark goals 10
  xcrun simctl ui "$UDID" content_size large
  unset DEMOCALLS
  exit 0
fi

# ONLY=gallery: the screens listed in gallery.json, dark and light, for
# docs/SCREENS.md. Then run gallery.py on the pictures. SCREENS="home market"
# takes just those, four shots of each, for one that caught a number mid-roll.
if [ "${ONLY:-}" = gallery ]; then
  LIST=$(python3 -c 'import json; [print(x["id"], x.get("data") or "-", int(x.get("calls", False))) for s in json.load(open("Supporting/screenshots/gallery.json"))["sections"] for x in s["screens"]]')
  for mode in dark light; do
    while read -r screen data calls <&3; do
      [[ -z "${SCREENS:-}" || " $SCREENS " == *" $screen "* ]] || continue
      unset DATA DEMOCALLS
      [ "$data" = - ] || DATA=$data
      [ "$calls" = 1 ] && DEMOCALLS=1
      shoot "$mode" "$screen" 13
      if [ -n "${SCREENS:-}" ]; then
        for take in 2 3 4; do
          sleep 0.7
          xcrun simctl io "$UDID" screenshot --type=png "$OUT/$mode-$screen-take$take.png" > /dev/null 2>&1
        done
      fi
    done 3<<< "$LIST"
  done
  unset DATA DEMOCALLS
  ls "$OUT"
  exit 0
fi

# ONLY=welcome: the story welcome alone, first story and the next.
if [ "${ONLY:-}" = welcome ]; then
  shoot dark onboarding-1 8
  PREFIX=later- shoot dark onboarding-1 14
  PREFIX=third- shoot dark onboarding-1 19
  exit 0
fi

# ONLY=quiet: the story welcome (first story, then the next one after it
# turns) and the market pages with the picture glow, light and dark.
if [ "${ONLY:-}" = quiet ]; then
  shoot dark onboarding-1 7
  PREFIX=later- shoot dark onboarding-1 13
  shoot light onboarding-2 9
  for mode in dark light; do
    for screen in market game market-lower; do shoot $mode "$screen" 12; done
  done
  exit 0
fi

# ONLY=onboarding: every onboarding step and sign-in, light and dark.
if [ "${ONLY:-}" = onboarding ]; then
  for mode in light dark; do
    for n in 1 2 3 4 5 6; do shoot $mode "onboarding-$n" 9; done
    shoot $mode signin 12
    shoot $mode home 14
  done
  exit 0
fi

# ONLY=accounts: the account flow: onboarding's account and ready steps,
# linking an existing Polymarket account, Activity and Portfolio.
if [ "${ONLY:-}" = accounts ]; then
  for n in 4 5 6; do shoot light "onboarding-$n" 9; done
  for mode in light dark; do
    for screen in link drawer activity portfolio signin; do shoot "$mode" "$screen" 12; done
  done
  exit 0
fi

# ONLY=link: linking an existing account by private key or recovery
# phrase, and the protection page.
if [ "${ONLY:-}" = link ]; then
  for mode in light dark; do
    for screen in link-key link-phrase link-phrase-full keysafety avatars; do shoot "$mode" "$screen" 10; done
  done
  exit 0
fi

# ONLY=tabs: the tab icon effects alone, light and dark.
if [ "${ONLY:-}" = tabs ]; then
  for mode in light dark; do
    xcrun simctl ui "$UDID" appearance "$mode"
    xcrun simctl terminate "$UDID" "$BUNDLE" > /dev/null 2>&1
    xcrun simctl launch "$UDID" "$BUNDLE" -PulseScreen tabmotion > /dev/null
    sleep 1.2
    for i in $(seq -w 1 60); do
      xcrun simctl io "$UDID" screenshot --type=png "$OUT/tabs-$mode-$i.png" > /dev/null 2>&1
    done
    echo "ok      tab motion $mode"
  done
  exit 0
fi

# ONLY=combos: building, pricing, buying and holding a combo on the demo
# account, dark and light, then the largest text and the longest names.
if [ "${ONLY:-}" = combos ]; then
  DATA=demo
  for mode in dark light; do
    for screen in combo combo-game combo-conflict combo-review combo-market combo-held; do shoot "$mode" "$screen" 14; done
  done
  for screen in combo-world combo-props combo-moved combo-failed combo-done home game portfolio-lower; do shoot dark "$screen" 14; done
  xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
  PREFIX=large-
  for screen in combo combo-conflict combo-review combo-market search; do shoot dark "$screen" 14; done
  xcrun simctl ui "$UDID" content_size large
  DATA=stress PREFIX=stress-
  for screen in combo combo-review; do shoot dark "$screen" 11; done
  unset DATA PREFIX
  ls "$OUT"
  exit 0
fi

# ONLY=leagues: choosing a sport and a league in Home, Live and Search.
# sports-sea is Serie A, which can be on a break with only its season open.
if [ "${ONLY:-}" = leagues ]; then
  for screen in home-sports sports-soccer sports-epl sports-sea sports-basketball sports-nba sports-football sports-esports sports-cs2 \
                sports-golf sports-list live live-tennis live-esports live-basketball search-sports-soccer search-sports-sea \
                search-sports-football market; do shoot dark "$screen" 14; done
  for screen in home-sports sports-soccer sports-epl sports-list search-sports-soccer; do shoot light "$screen" 14; done
  xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
  PREFIX=large-
  for screen in sports-epl sports-list; do shoot dark "$screen" 14; done
  xcrun simctl ui "$UDID" content_size large
  unset PREFIX
  ls "$OUT"
  exit 0
fi

# ONLY=store: every screen that perps touch. With PULSE_APP_STORE=1 it shows
# the App Store version, where none of them may appear.
if [ "${ONLY:-}" = store ]; then
  DATA=demo
  for screen in home home-live home-crypto home-sports home-new home-lower portfolio portfolio-lower portfolio-money drawer delete profile \
                market game search live activity combo-review; do shoot dark "$screen" 13; done
  for screen in home portfolio drawer; do shoot light "$screen" 13; done
  xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
  PREFIX=large-
  for screen in home portfolio drawer; do shoot dark "$screen" 13; done
  xcrun simctl ui "$UDID" content_size large
  unset DATA PREFIX
  ls "$OUT"
  exit 0
fi

# ONLY=perps: finding, opening, watching and closing a perps position on the
# demo account, dark and light, then the largest text.
if [ "${ONLY:-}" = perps ]; then
  DATA=demo
  for mode in dark light; do
    for screen in home-perps perp-market perp-ticket perp-position perp-danger portfolio; do shoot "$mode" "$screen" 13; done
  done
  for screen in perp-company perp-fee perp-short perp-keypad perp-risky perp-held perp-stop perp-add perp-close perp-basics home; do shoot dark "$screen" 13; done
  xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
  PREFIX=large-
  for screen in home-perps perp-market perp-ticket perp-position; do shoot dark "$screen" 13; done
  xcrun simctl ui "$UDID" content_size large
  unset DATA PREFIX
  ls "$OUT"
  exit 0
fi

# ONLY=review: every screen of the app, for an end-to-end look: signed in on
# the demo account, signed out, light, the largest text and offline. With
# SMALL=1 it runs the main screens on the smallest iPhone instead.
# Only the screens the review's second pass changed, on either phone.
if [ "${ONLY:-}" = recheck ]; then
  # SCREENS names just a few instead, at the largest text on the full-size phone.
  if [ -n "${SCREENS:-}" ]; then
    if [ -n "${SMALL:-}" ]; then
      PREFIX=small-
      for screen in $SCREENS; do shoot dark "$screen" 17; done
    else
      for screen in onboarding-1 trade; do PREFIX=out- shoot dark "$screen" 17; done
      xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
      for screen in $SCREENS; do DATA=demo PREFIX=large- shoot dark "$screen" 17; done
    fi
    ls "$OUT"
    exit 0
  fi
  [ -n "${SMALL:-}" ] && PREFIX=small-
  DATA=demo
  if [ -n "${SMALL:-}" ]; then
    for screen in portfolio-buy portfolio-sell game combo drawer portfolio; do shoot dark "$screen" 17; done
    unset DATA
    for screen in onboarding-5 onboarding-4 trade link-phrase; do shoot dark "$screen" 17; done
    ls "$OUT"
    exit 0
  fi
  for screen in portfolio-buy portfolio-sell drawer portfolio search delete; do shoot dark "$screen" 16; done
  shoot light portfolio-buy 16
  xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
  PREFIX=large-
  for screen in search watchlist activity profile portfolio-buy drawer home-lower; do shoot dark "$screen" 16; done
  xcrun simctl ui "$UDID" content_size large
  unset DATA PREFIX
  for screen in trade link-phrase onboarding-5; do PREFIX=out- shoot dark "$screen" 17; done
  ls "$OUT"
  exit 0
fi

if [ "${ONLY:-}" = review ]; then
  DATA=demo
  if [ -n "${SMALL:-}" ]; then
    PREFIX=small-
    for screen in home home-lower home-sports search market market-lower game portfolio portfolio-holding portfolio-buy portfolio-sell \
                  activity live drawer profile deposit withdraw goals combo combo-review combo-market home-perps perp-market perp-ticket perp-position; do
      shoot dark "$screen" 13
    done
    unset DATA
    for screen in onboarding-1 onboarding-2 onboarding-3 onboarding-4 onboarding-5 onboarding-6 signin link-key link-phrase result-bought; do shoot dark "$screen" 13; done
    ls "$OUT"
    exit 0
  fi
  for screen in home home-folded home-lower home-bottom home-new home-live home-sports home-crypto home-politics home-perps \
                search search-results search-empty filters live watchlist most-traded league \
                market market-lower market-bottom rules game game-lines \
                portfolio portfolio-lower portfolio-holding portfolio-redeemable portfolio-lost portfolio-buy portfolio-sell portfolio-money \
                activity activity-history drawer profile profile-lower goals deposit withdraw delete combo combo-review; do
    shoot dark "$screen" 12
  done
  for screen in home home-lower home-sports search search-results live watchlist market market-lower game portfolio portfolio-holding portfolio-buy \
                activity drawer profile deposit withdraw goals; do
    shoot light "$screen" 12
  done
  xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
  PREFIX=large-
  for screen in home home-sports search filters live watchlist market market-lower rules portfolio portfolio-holding portfolio-buy activity drawer profile \
                deposit withdraw delete goals; do
    shoot dark "$screen" 12
  done
  xcrun simctl ui "$UDID" content_size large
  unset DATA PREFIX
  for screen in portfolio activity trade signin link-key link-phrase legal onboarding-1 onboarding-2 onboarding-3 onboarding-4 onboarding-5 onboarding-6; do
    PREFIX=out- shoot dark "$screen" 11
  done
  DATA=offline PREFIX=offline-
  for screen in home search live market portfolio activity; do shoot dark "$screen" 10; done
  unset DATA PREFIX
  ls "$OUT"
  exit 0
fi

# ONLY=logos: black team logos in dark and light mode, then the live lists.
if [ "${ONLY:-}" = logos ]; then
  for mode in dark light; do
    for screen in logos home live; do shoot "$mode" "$screen" 14; done
  done
  exit 0
fi
# ONLY=reports: the question after a crash, and its switch in Settings.
if [ "${ONLY:-}" = reports ]; then
  shoot dark crash-note 14
  shoot light crash-note 14
  xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
  PREFIX=large- shoot dark crash-note 14
  ls "$OUT"
  exit 0
fi

# ONLY=nav: the tab bar with its Search orb and the held-position strip
# (demo account), the bar minimised on a scrolled Home, and a market's
# back orb beside the Buy dock.
if [ "${ONLY:-}" = nav ]; then
  DATA=demo
  for mode in dark light; do
    shoot "$mode" home 12
    shoot "$mode" home-lower 12
    shoot "$mode" portfolio 12
    shoot "$mode" market 14
  done
  xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
  PREFIX="large-"
  shoot dark home 12
  shoot dark market 14
  xcrun simctl ui "$UDID" content_size large
  unset DATA PREFIX
  exit 0
fi

# ONLY=market shoots the market screens alone, normal and stressed.
if [ "${ONLY:-}" = market ]; then
  for mode in light dark; do
    for screen in market game game-lines trade; do shoot "$mode" "$screen" 16; done
  done
  for screen in result-bought result-sold result-placed result-failed; do shoot light "$screen" 18; done
  # The welcome's pictures, sharp, across two stories.
  shoot dark onboarding-1 8
  PREFIX=later- shoot dark onboarding-1 14
  unset PREFIX
  shoot light search 12
  shoot dark search 12
  shoot dark result-bought 18
  DATA=stress PREFIX="stress-"
  shoot light market 10
  xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
  PREFIX="stress-a11y-"
  shoot light market 10
  xcrun simctl ui "$UDID" content_size large
  unset DATA PREFIX
  exit 0
fi

# ONLY=stress skips straight to the stress runs.
if [ "${ONLY:-}" != stress ]; then
# Onboarding is always light.
for n in 1 2 3 4 5 6; do shoot light "onboarding-$n" 7; done
for mode in light dark; do
  shoot "$mode" splash 4
  for screen in home live drawer search portfolio activity profile signin keysafety legal; do shoot "$mode" "$screen" 9; done
  shoot "$mode" market 14
  shoot "$mode" game 16
  shoot "$mode" game-lines 18
  shoot "$mode" trade 18
  for screen in result-bought result-sold result-placed result-failed; do shoot "$mode" "$screen" 18; done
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
fi

# Try to break it: worst-case content (Pulse/App/StressData.swift) at the
# default text size and at the largest accessibility size, then offline.
for size in large accessibility-extra-extra-extra-large; do
  xcrun simctl ui "$UDID" content_size "$size"
  DATA=stress PREFIX="stress-$size-"
  for screen in home search market trade; do shoot light "$screen" 8; done
  shoot dark home 8
done
xcrun simctl ui "$UDID" content_size large
DATA=offline PREFIX="offline-"
for screen in home search market portfolio activity; do shoot light "$screen" 8; done
unset DATA PREFIX

# The app's own log, for anything that crashed.
xcrun simctl spawn "$UDID" log show --last 15m --style compact \
  --predicate 'process == "Pulse"' > build_logs/app.log 2>/dev/null || true
ls "$OUT"
