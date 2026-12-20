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
// Use a PCM fixture only in the test bundle. Exercise WebKit playback,
 // seek, pause, fold, process death and resume independently of the music CDN.
const samples=90*8000, pcm=new ArrayBuffer(44+samples*2),v=new DataView(pcm);
const tag=(at,s)=>[...s].forEach((c,i)=>v.setUint8(at+i,c.charCodeAt(0)));
tag(0,'RIFF');v.setUint32(4,pcm.byteLength-8,true);tag(8,'WAVEfmt ');
for(const [i,n] of [[16,16],[24,8000],[28,16000],[40,pcm.byteLength-44]])v.setUint32(i,n,true);
for(const [i,n] of [[20,1],[22,1],[32,2],[34,16]])v.setUint16(i,n,true);
tag(36,'data');
const fixture=URL.createObjectURL(new Blob([pcm],{type:'audio/wav'}));
const src=Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype,'src');
Object.defineProperty(HTMLAudioElement.prototype,'src',{get:src.get,set(url){
 src.set.call(this,String(url).startsWith('/api/music/audio?')?fixture:url)
}});
const timer = setInterval(()=>{
 const root=document.querySelector('#mfMusicRoot').shadowRoot;
 const b=root.querySelector('.track .song');
 if(!b && root.querySelector('#compact').hidden)return;
 clearInterval(timer);
 if(!root.querySelector('#compact').hidden){
   const old=root.querySelector('#songAudio');
   // The new document may expose readyState before loadedmetadata has
   // dispatched the pending seek. Require the media clock to settle.
   const target=window.mfSaved?.seconds;
   let samples=0;
   const check=setInterval(()=>{
    if(old.readyState<2 || old.seeking || !Number.isFinite(target) || Math.abs(old.currentTime-target)>.5){samples=0;return}
    if(++samples<3)return;
    clearInterval(check);
    window.webkit.messageHandlers.smoke.postMessage([old.currentTime,old.paused]);
   },150);
   return;
 }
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
pre=s.index('// Use a PCM fixture')
end=s.index('const timer = setInterval',pre)
test=s[pre:end]
s=s[:pre]+s[end:]
s=s.replace('  restoreSession();', '  {\n'+test+'  }\n  restoreSession();')
assert s.index('const fixture=')<s.index('  restoreSession();')
p.write_text(s)
PY
# Listen to the actual media clock after relaunch, not just preferences.
python3 - <<'PY'
from pathlib import Path
p=Path("ManiFlix/Music/ManiFlixMusicView.swift")
s=p.read_text().replace('scripts.add(self, name: "musicSnapshot")','scripts.add(self, name: "musicSnapshot")\n        scripts.add(self, name: "smoke")')
s=s.replace('guard message.frameInfo.isMainFrame,','''
        if message.name == "smoke", let values = message.body as? [Any] {
            let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("resume.json")
            try? JSONSerialization.data(withJSONObject: values).write(to: url)
            return
        }
        guard message.frameInfo.isMainFrame,''')
Path("MusicPreview.swift").write_text(s)
PY
sdk="$(xcrun --sdk iphonesimulator --show-sdk-path)"
xcrun --sdk iphonesimulator swiftc -parse-as-library -target "$(uname -m)-apple-ios17.0-simulator" -sdk "$sdk" Preview.swift MusicPreview.swift -o Preview.app/Preview
codesign -s - --force Preview.app
for type in "$1"; do
 model="${type/-/ }"
 device=$(xcrun simctl list devices available -j | python3 -c 'import json,sys;print(next(d["udid"] for k,ds in sorted(json.load(sys.stdin)["devices"].items(), reverse=True) if "iOS" in k for d in ds if d["name"].startswith(sys.argv[1]) and "mini" not in d["name"] and ("Duo" in d["name"])==("Duo" in sys.argv[1])))' "$model")
 echo "Booting $type on $device"
 xcrun simctl boot "$device" || true
 for attempt in $(seq 1 80); do
   if xcrun simctl getenv "$device" HOME >/dev/null 2>&1; then break; fi
   sleep 2
 done
 xcrun simctl bootstatus "$device" -b > "$RUNNER_TEMP/boot.log"
 sleep 5
 capture() {
   if [[ "$type" == iPhone-Duo ]]; then
     local display=1
     if [[ "$1" == "inside" || "$1" == "lyrics" ]]; then display=3; fi
     xcrun simctl io "$device" screenshot --display="$display" "Shots/$type-$1.png"
   else
     xcrun simctl io "$device" screenshot "Shots/$type-$1.png"
   fi
 }
 if [[ "$type" == iPhone-Duo ]]; then
   export HINGE_DEVICE="$device"
   .hinge/bin/hinge -t 12 close
   sleep 3
   capture system
 fi
 xcrun simctl install "$device" Preview.app
 xcrun simctl launch "$device" bond.maniakov.musicpreview
 sleep 20
 capture cover
 if [[ "$type" == iPhone-Duo ]]; then
   .hinge/bin/hinge -t 12 open
   sleep 5
   capture inside
 fi
 sleep 24
 capture lyrics
 if [[ "$type" == iPhone-Duo ]]; then
   .hinge/bin/hinge -t 12 close
   sleep 4
   capture folded
 fi
 sleep 33
 capture mini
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
 for step in {1..30}; do
   if [[ -s "$data/Documents/resume.json" ]]; then break; fi
   sleep 1
 done
 capture restored
 data=$(xcrun simctl get_app_container "$device" bond.maniakov.musicpreview data)
 python3 - "$data" <<'PY'
import plistlib,json,sys,pathlib
p=pathlib.Path(sys.argv[1])/'Library/Preferences/bond.maniakov.musicpreview.plist'
state=json.loads(plistlib.loads(p.read_bytes())["mf.music.snapshot.v1"])
assert state["current"]["id"] in [t["id"] for t in state["queue"]]
print("Saved position",state["seconds"])
playhead,paused=json.loads((pathlib.Path(sys.argv[1])/"Documents/resume.json").read_text())
print("WebKit clock",playhead,"paused",paused)
assert paused and abs(playhead-state["seconds"])<1
assert 37.9 <= state["seconds"] and abs(float(pathlib.Path("position").read_text())-state["seconds"])<1
PY
 xcrun simctl shutdown "$device"
done
