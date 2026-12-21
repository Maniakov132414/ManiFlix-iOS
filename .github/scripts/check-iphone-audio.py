from pathlib import Path
import json
# Reuse the preview-only host, compiling the same WKWebView as in the app.
src=Path(".github/scripts/music-smoke.sh").read_text()
shell=src[:src.index("python3 - <<'PY'")] + src[src.index("# Listen to the actual"):src.index(" sleep 20\n capture cover")]
shell=shell.replace('message.body as? [Any]', 'message.body as? [Any]').replace('.write(to: url)', '.write(to: url, options: .atomic)')
shell+="""
  mkdir -p Shots

  for i in $(seq 1 190); do
    sleep 1
    if [[ -z "${dir:-}" ]]; then dir="$(xcrun simctl get_app_container "$device" bond.maniakov.musicpreview data)"; fi
    report="$dir/Documents/resume.json"
    if [[ ! -f "$report" ]]; then continue; fi
    cat "$report"; echo; cat "$report" >>Shots/trace.txt; echo >>Shots/trace.txt
    if grep -q '"PASS"' "$report"; then
      capture after
      exit 0
    fi
    if grep -Eq '"(INCOMPLETE|TIMEOUT)"' "$report"; then break; fi
    if [[ "$i" == 16 ]]; then capture lyrics; fi
    if grep -q '\\[\\[' "$report" && [[ ! -f "Shots/iPhone-mix.png" ]]; then capture mix; fi
  done
  capture problem
  exit 1
done
"""
p=Path('ManiFlix/Music/Music.html')
s=p.read_text()
assert s.count('  restoreSession();')==1
s=s.replace('  restoreSession();', '{\n'+Path('.github/scripts/recording-test.js').read_text()+'\n}'+'\n  restoreSession();')
s=s.replace('\nopenMusic();','\nwindow.testRecordings='+json.dumps(json.loads(Path('.github/scripts/test-pair.json').read_text()))+';\nopenMusic();')
assert 'window.testRecordings=[' in s
p.write_text(s)
Path("preview.sh").write_text(shell)

