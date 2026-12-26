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
s=p.read_text().replace("</script>", """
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

const check=()=>{
 const samples=[];
 let sought=false;
 const collect=setInterval(()=>{
  const deck=standby;
  const info=[current?.id,clock.currentTime,clock.playbackRate,clock.paused,deck?.audio.currentTime||0,!!deck?.started,audioContext?.state||'none',clock.readyState,deck?.audio.readyState||0,deck?.scanning||false,deck?.plan?.cue||0,deck?.failed||false];
  if(deck?.started){
    for(const media of [clock,deck.audio]){
      const graph=mixGraphs.get(media);
      if(!graph.meter){
        graph.meter=audioContext.createAnalyser();
        graph.gain.connect(graph.meter);
      }
      const data=new Float32Array(1024);
      graph.meter.getFloatTimeDomainData(data);
      info.push(graph.gain.gain.value,Math.max(...data));
    }
  }
  samples.push(info);
  if(samples.length%4===0)window.webkit.messageHandlers.smoke.postMessage(samples);
  if(!sought&&clock.currentTime>.6&&deck&&(!deck.scanning||clock.currentTime>3)){
    sought=true;clock.currentTime=69;
  }
 },250);
 queue=[111111,222222].map(i=>({id:'apple:'+i,title:'Test '+i,artist:'Testing',duration:90}));
 savedLRC.set('apple:222222',{rows:[{start:17,parts:[{time:17,end:20,value:'Test'}]}],provider:'test'});
 showSong(queue[0]);
};
setTimeout(check,700);
</script>""")
pre=s.index('// Use a PCM fixture')
end=s.index('</script>',pre)
test=s[pre:end]
s=s[:pre]+s[end:]
s=s.replace('  restoreSession();', '  {\n'+test+'  }\n  restoreSession();')
s=s.replace("const fixture=URL",'''for(let j=0;j<samples;j++)v.setInt16(44+2*j,Math.sin(j*.15)*500,true);
window.fetch=async url=>String(url).startsWith('/api/music/audio?')?new Response(pcm.slice(0),{headers:{'Content-Type':'audio/wav'}}):Response.json({items:[]});
const fixture=URL''')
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

 sleep 49
 data=$(xcrun simctl get_app_container "$device" bond.maniakov.musicpreview data)
 python3 - "$data" <<'PY'
import json,sys,pathlib
rows=json.loads((pathlib.Path(sys.argv[1])/'Documents/resume.json').read_text())
for row in rows[::4]: print(row)
assert any(len(r)>15 and min(r[12],r[14])>.15 and min(r[13],r[15])>0 for r in rows), 'missing simultaneous samples'
assert all(r[2]==1 for r in rows)
after=[r for r in rows if r[0]=='apple:222222']
assert after and after[0][1]>17 and not any(r[3] for r in after)
assert after[-1][1]>after[0][1]+1
PY
done
