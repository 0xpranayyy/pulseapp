#!/bin/bash
set -uo pipefail
mkdir -p shots build_logs
exec > >(tee build_logs/device.log) 2>&1
xcodebuild -version
xcrun simctl list runtimes
xcrun simctl list devicetypes | grep -E 'Duo|iPad Pro 13|Watch Ultra|46mm'
choose() {
 xcrun simctl list runtimes -j | python3 -c '
import sys,json,re
matches=[]
for r in json.load(sys.stdin)["runtimes"]:
 if not r["isAvailable"]:continue
 for t in r.get("supportedDeviceTypes",[]):
  name=t["name"]
  if re.search(sys.argv[1],name):
   matches.append((tuple(map(int,r["version"].split("."))),("46mm" in name,"13-inch" in name,"Ultra" in name),r["identifier"],t["identifier"]))
if matches:print(*max(matches)[-2:])' "$1"
}
if [ -z "$(choose 'Apple Watch')" ]; then
 xcodebuild -downloadPlatform watchOS >build_logs/watchruntime.log 2>&1 &
 download=$!
fi
xcodebuild build -project Pulse.xcodeproj -scheme Pulse -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath build/dd -skipPackagePluginValidation -skipMacroValidation CODE_SIGNING_ALLOWED=NO >build_logs/compile.log 2>&1 || { tail -20 build_logs/compile.log; exit 1; }
APP=$(find build/dd/Build/Products -maxdepth 2 -name Pulse.app -path '*iphonesimulator*'|head -1)
WATCH=$(find build/dd/Build/Products -name PulseWatch.app -path '*watchsimulator*'|head -1)
echo "$APP / $WATCH"
take(){
 local kind=$1 pattern=$2 app=$3 bundle=$4
 read -r runtime device <<<"$(choose "$pattern")"
 echo "$kind $runtime $device"
 [ -n "$device" ] || return 0
 udid=$(xcrun simctl create "Pulse-$kind" "$device" "$runtime") || return 0
 xcrun simctl boot "$udid" || return 0
 xcrun simctl bootstatus "$udid" -b >/dev/null
 xcrun simctl help ui 2>&1 || true
 if [ "$kind" = duo ]; then
   xcrun simctl io "$udid" screenConfig --display=3 help || true
   xcrun simctl help 2>&1 | grep -Ei "duo|fold|posture|display|rotate|hinge" || true
   xcrun simctl ui "$udid" foldState unfolded || xcrun simctl ui "$udid" posture unfolded || xcrun simctl io "$udid" screenConfig --display=3 activate || true
 fi
 xcrun simctl help io 2>&1 | grep -Ei "fold|posture|display|rotate" || true
 xcrun simctl install "$udid" "$app" || return 0
 xcrun simctl status_bar "$udid" override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
 if [ "$kind" = watch ]; then
  for index in list 0 1 2 3 4 5 6; do
   xcrun simctl launch --terminate-running-process "$udid" "$bundle" -MarketIndex "$index" || break
   sleep 10
   xcrun simctl io "$udid" screenshot "shots/watch-$index.png"
  done
 else
  screens=(live market)
  if [ "$kind" = duo ]; then screens=(market live home search); fi
  for screen in "${screens[@]}"; do
   args=(-PulseScreen "$screen")
   case "$screen" in home|market|result-bought) mode=dark;; *) mode=light;; esac
   case "$screen" in result-*) args+=(-PulseData ticket);; esac
   xcrun simctl ui "$udid" appearance "$mode"
   xcrun simctl launch --terminate-running-process "$udid" "$bundle" "${args[@]}" || break
   sleep 48
   if [ "$kind" = duo ]; then
    xcrun simctl io "$udid" screenshot --display=1 "shots/outer-$screen.png"
    xcrun simctl io "$udid" screenshot --display=3 "shots/inner-$screen.png"
   else
    xcrun simctl io "$udid" screenshot "shots/$kind-$screen.png"
   fi
  done
 fi
 xcrun simctl shutdown "$udid"
}
take ipad 'iPad Pro 13|iPad Pro \(13|iPad Pro.*12.9' "$APP" com.pulse.polymarket
take duo 'iPhone Duo' "$APP" com.pulse.polymarket
if [ -n "${download:-}" ];then wait "$download"; fi
ls -lh shots
