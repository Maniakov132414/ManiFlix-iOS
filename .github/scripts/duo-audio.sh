#!/bin/bash
set -euo pipefail
device=$(xcrun simctl list devices available -j | python3 -c 'import json,sys;print(next(d["udid"] for k,ds in sorted(json.load(sys.stdin)["devices"].items(), reverse=True) if "iOS" in k for d in ds if d["name"]=="iPhone Duo"))')
# Check the real player against the live catalog with no PCM substitution.
python3 - <<'PY'
from pathlib import Path
s=Path('.github/scripts/music-smoke.sh').read_text()
s=s[:s.index('for type in "$1"')]
s=s[:s.index("pre=s.index(")]+'s=s[:s.index("// Use a PCM fixture")]+s[s.index("const timer = setInterval"):]\n'+s[s.index("p.write_text(s)"):]
s=s.replace("let moved=false;", "let moved=false,waited=0;")
s=s.replace("if(!audio||audio.readyState<2)return;",'''if(!audio)return;
   if(audio.readyState<2){
     if(!moved && ++waited>72){
       waited=0;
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
echo "Preview built. Starting Duo."
xcrun simctl boot "$device"
xcrun simctl bootstatus "$device" -b > "$RUNNER_TEMP/boot.log"
sleep 6
xcrun simctl install "$device" Preview.app
xcrun simctl launch "$device" bond.maniakov.musicpreview
data=$(xcrun simctl get_app_container "$device" bond.maniakov.musicpreview data)
for i in {1..65}; do
  if [[ -e "$data/Documents/resume.json" ]]; then break; fi
  sleep 2
done
xcrun simctl io "$device" screenshot --display=1 "Live.png"
python3 - "$data/Documents/resume.json" <<'PY'
import json,sys
at,paused,duration=json.load(open(sys.argv[1]))
print('Live clock, paused, duration',at,paused,duration)
assert at>=38 and paused and duration>at
PY
xcrun simctl shutdown "$device"
