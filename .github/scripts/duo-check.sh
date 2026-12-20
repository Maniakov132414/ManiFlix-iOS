#!/bin/bash
set -euo pipefail
mkdir -p Shots
xcodegen generate
device=$(xcrun simctl list devices available -j | python3 -c 'import json,sys;print(next(d["udid"] for k,ds in sorted(json.load(sys.stdin)["devices"].items(), reverse=True) if "iOS" in k for d in ds if d["name"]=="iPhone Duo"))')
export HINGE_DEVICE="$device"
xcrun simctl boot "$device"
xcrun simctl bootstatus "$device" -b > "$RUNNER_TEMP/boot.log" &
boot=$!
xcodebuild build -project ManiFlix.xcodeproj -scheme ManiFlix -configuration Debug -destination "id=$device" -derivedDataPath "$RUNNER_TEMP/BuildDuo" IPHONEOS_DEPLOYMENT_TARGET=17.0 CODE_SIGNING_ALLOWED=NO > "$RUNNER_TEMP/build.log" || { grep -m10 'error:' "$RUNNER_TEMP/build.log"; exit 1; }
wait "$boot"
app="$RUNNER_TEMP/BuildDuo/Build/Products/Debug-iphonesimulator/ManiFlix.app"
xcrun simctl install "$device" "$app"
capture(){
  sleep 4
  .hinge/bin/hinge screenshot "Shots/$1.png"
}
.hinge/bin/hinge open
capture Home
xcrun simctl launch "$device" bond.maniakov.maniflix -pref.hasCompletedLanguageSetup YES -pref.uiLanguage vi
sleep 18
capture Discover
.hinge/bin/hinge close
capture Outer
.hinge/bin/hinge open
capture Reopen
xcrun simctl terminate "$device" bond.maniakov.maniflix
# Check the real player against the live catalog with no PCM substitution.
python3 - <<'PY'
from pathlib import Path
s=Path('.github/scripts/music-smoke.sh').read_text()
s=s[:s.index('for type in "$1"')]
s=s[:s.index("pre=s.index(")]+'s=s[:s.index("// Use a PCM fixture")]+s[s.index("const timer = setInterval"):]\n'+s[s.index("p.write_text(s)"):]
s=s.replace("if(!audio||audio.readyState<2)return;",'''if(!audio)return;
   if(audio.readyState<2){
     if(!audio.getAttribute('src') && !moved){
       const next=root.querySelector('#next');
       if(!next.disabled)next.click()
     }
     return;
   }''')
s=s.replace("window.mfCheckpoint();","window.mfCheckpoint();window.webkit.messageHandlers.smoke.postMessage([audio.currentTime,audio.paused,audio.duration]);")
s=s.replace('43000','12000').replace('78000','180000')
Path('live-test.sh').write_text(s)
PY
bash live-test.sh
xcrun simctl install "$device" Preview.app
xcrun simctl launch "$device" bond.maniakov.musicpreview
data=$(xcrun simctl get_app_container "$device" bond.maniakov.musicpreview data)
for i in {1..50}; do
  if [[ -e "$data/Documents/resume.json" ]]; then break; fi
  sleep 2
done
capture Live
python3 - "$data/Documents/resume.json" <<'PY'
import json,sys
at,paused,duration=json.load(open(sys.argv[1]))
print('Live clock, paused, duration',at,paused,duration)
assert at>=38 and paused and duration>at
PY
xcrun simctl shutdown "$device"
