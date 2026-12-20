#!/bin/bash
set -euo pipefail
mkdir -p Preview.app Shots
cp ManiFlix/Music/Music.html Preview.app/
cat > Preview.app/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>bond.maniakov.musicpreview</string>
<key>CFBundleName</key><string>Preview</string>
<key>CFBundleExecutable</key><string>Preview</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>UILaunchScreen</key><dict/>
<key>UIDeviceFamily</key><array><integer>1</integer><integer>2</integer></array>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
</dict></plist>
PLIST
cat > Preview.swift <<'SWIFT'
import SwiftUI
import WebKit
final class AppPreferences: ObservableObject {
    static let shared = AppPreferences()
    func tr(_ vi:String,_ en:String) -> String { vi }
}
final class AppState {
    static let shared = AppState()
    var activeEngine: Int? = nil
    func stopPlaybackCompletely() {}
}
@main struct Preview: App {
    var body: some Scene { WindowGroup { NavigationStack { ManiFlixMusicView() }.preferredColorScheme(.dark) } }
}
SWIFT
python3 - <<'PY'
from pathlib import Path
p=Path("Preview.app/Music.html")
s=p.read_text().replace("openMusic();\n</script>", """openMusic();
const timer = setInterval(()=>{
 const root=document.querySelector('#mfMusicRoot').shadowRoot;
 const b=root.querySelector('.track .song');
 if(!b)return;
 clearInterval(timer);
 if(!root.querySelector('#compact').hidden)return;
 b.click();
 let moved=false;
 const playing=setInterval(()=>{
   const audio=root.querySelector('#songAudio');
   if(!audio||audio.readyState<2)return;
   if(!moved){moved=true;audio.currentTime=36;audio.play().catch(()=>{});return}
   if(audio.currentTime>=38){
     clearInterval(playing);
     audio.pause();
     window.mfCheckpoint();
   }
 },250);
},200);
setTimeout(()=>{if(!window.mfSaved)document.querySelector('#mfMusicRoot').shadowRoot.querySelector('#fullMic').click()},43000);
setTimeout(()=>{if(!window.mfSaved)document.querySelector('#mfMusicRoot').shadowRoot.querySelector('#closeLyrics').click()},78000);
</script>""")
p.write_text(s)
PY
sdk="$(xcrun --sdk iphonesimulator --show-sdk-path)"
xcrun --sdk iphonesimulator swiftc -parse-as-library -target "$(uname -m)-apple-ios17.0-simulator" -sdk "$sdk" Preview.swift ManiFlix/Music/ManiFlixMusicView.swift -o Preview.app/Preview
codesign -s - --force Preview.app
for type in "$1"; do
 device=$(xcrun simctl list devices available -j | python3 -c 'import json,sys;print(next(d["udid"] for k,ds in sorted(json.load(sys.stdin)["devices"].items(), reverse=True) if "iOS" in k for d in ds if d["name"].startswith(sys.argv[1]) and "mini" not in d["name"]))' "$type")
 echo "Booting $type on $device"
 xcrun simctl boot "$device" || true
 for attempt in $(seq 1 80); do
   if xcrun simctl getenv "$device" HOME >/dev/null 2>&1; then break; fi
   sleep 2
 done
 sleep 12
 xcrun simctl install "$device" Preview.app
 xcrun simctl launch "$device" bond.maniakov.musicpreview
 sleep 7
 xcrun simctl io "$device" screenshot "Shots/$type-cover.png"
 sleep 34
 xcrun simctl io "$device" screenshot "Shots/$type-lyrics.png"
 sleep 32
 xcrun simctl io "$device" screenshot "Shots/$type-mini.png"
 data=$(xcrun simctl get_app_container "$device" bond.maniakov.musicpreview data)
 python3 - "$data" <<'PY'
import plistlib,json,sys,pathlib
p=pathlib.Path(sys.argv[1])/'Library/Preferences/bond.maniakov.musicpreview.plist'
state=json.loads(plistlib.loads(p.read_bytes())["mf.music.snapshot.v1"])
print("Before restart",state["seconds"])
pathlib.Path('position').write_text(str(state["seconds"]))
PY
 xcrun simctl terminate "$device" bond.maniakov.musicpreview
 xcrun simctl launch "$device" bond.maniakov.musicpreview
 sleep 5
 xcrun simctl io "$device" screenshot "Shots/$type-restored.png"
 data=$(xcrun simctl get_app_container "$device" bond.maniakov.musicpreview data)
 python3 - "$data" <<'PY'
import plistlib,json,sys,pathlib
p=pathlib.Path(sys.argv[1])/'Library/Preferences/bond.maniakov.musicpreview.plist'
state=json.loads(plistlib.loads(p.read_bytes())["mf.music.snapshot.v1"])
assert state["current"]["id"] in [t["id"] for t in state["queue"]]
print("Saved position",state["seconds"])
assert 37.9 <= state["seconds"] and abs(float(pathlib.Path("position").read_text())-state["seconds"])<1
PY
 xcrun simctl shutdown "$device"
done
