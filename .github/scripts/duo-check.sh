#!/bin/bash
set -euo pipefail
mkdir -p Shots
xcodegen generate
device=$(xcrun simctl list devices available -j | python3 -c 'import json,sys;print(next(d["udid"] for k,ds in sorted(json.load(sys.stdin)["devices"].items(), reverse=True) if "iOS" in k for d in ds if d["name"]=="iPhone Duo"))')
export HINGE_DEVICE="$device"
echo "Booting iPhone Duo"
xcrun simctl boot "$device"
xcrun simctl bootstatus "$device" -b > "$RUNNER_TEMP/boot.log" &
boot=$!
xcodebuild build -project ManiFlix.xcodeproj -scheme ManiFlix -configuration Debug -destination "id=$device" -derivedDataPath "$RUNNER_TEMP/BuildDuo" IPHONEOS_DEPLOYMENT_TARGET=17.0 CODE_SIGNING_ALLOWED=NO > "$RUNNER_TEMP/build.log" || { grep -m10 'error:' "$RUNNER_TEMP/build.log"; exit 1; }
echo "Built app. Waiting for boot"
wait "$boot"
app="$RUNNER_TEMP/BuildDuo/Build/Products/Debug-iphonesimulator/ManiFlix.app"
xcrun simctl ui "$device" appearance dark
xcrun simctl install "$device" "$app"
capture(){
  sleep 8
  local display=3
  if [[ "$1" == Outer ]]; then display=1; fi
  xcrun simctl io "$device" screenshot --display="$display" "Shots/$1.png"
}
.hinge/bin/hinge -t 15 open
capture Home
xcrun simctl launch "$device" bond.maniakov.maniflix -pref.hasCompletedLanguageSetup YES -pref.uiLanguage vi -pref.autoSeasonalIconEnabled NO -pref.themeMode dark
sleep 18
capture Discover
.hinge/bin/hinge -t 15 close
capture Outer
.hinge/bin/hinge -t 15 open
capture Reopen
xcrun simctl terminate "$device" bond.maniakov.maniflix
echo "HINGE_DEVICE=$device" >> "$GITHUB_ENV"
