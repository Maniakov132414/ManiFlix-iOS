// Integration test only. Read the actual player and use its normal controls.
const fixtures = window.testRecordings;
const report = x => window.webkit.messageHandlers.smoke.postMessage(JSON.parse(JSON.stringify(x)));
const begin = performance.now();
let seeked = false, tap = false, mixed = 0, ready = false, checked = false;
const elapsed = () => Math.round((performance.now()-begin)/1000);
let jumpedAt=0, mixedAudio=null, lastPosition=0;
const samplesNearMix=[];
const log = setInterval(() => {
  const deck=standby;
  const snapshot = [elapsed(),current?.id || '',clock.currentTime,clock.readyState,
    clock.error?.code||0,deck?.scanning||false,deck?.reason||'',deck?.plan?.start||0,
    audioContext?.state||'',deck?.audio.readyState||0,deck?.audio.currentTime||0,
    mixed, tap, clock.duration||0,deck?.audio.duration||0,deck?.audio.seeking||false,deck?.cued||false,deck?.active||false,deck?.failed||false,root.querySelectorAll('#lines .active .letter-word span').length];
  if (!ready) {
    ready = true;
    try { choose(fixtures[0],fixtures); } catch (e) { clearInterval(log); report(["INCOMPLETE", String(e)]); }
  } else if (current?.id === fixtures[0].id) {
    if (clock.paused && clock.readyState>=2 && !checked) {
      checked=true;
      toggle.click();
    }
    if (!tap && clock.currentTime>0.2 && !seeked) {
      if (dialog.classList.contains('cover-only')) root.querySelector('#fullMic:enabled')?.click();
      const line = root.querySelectorAll('#lines button[data-timed]:not(.breath)')[5];
      if (line) {
        line.click();
        tap = clock.currentTime>5;
      }
    }
    if (deck?.plan && !seeked && clock.currentTime>0 && (tap||elapsed()>=15)) {
      seeked=true; jumpedAt=elapsed();
      clock.currentTime=mediaLength(clock,current.duration)-30;
    }
    if (mixedAudio && !deck?.active) { mixed=0; mixedAudio=null; lastPosition=0; }
    if (deck?.active && !deck.audio.paused && dialog.classList.contains('mixing')) {
      const levels=[clock,deck.audio].map(a=>{
        const g=mixGraphs.get(a);
        return [g.gain.gain.value,g.eq.gain.value];
      });
      if (levels.every(([gain])=>gain>.025 && gain<.998) && levels.some(([,db])=>Math.abs(db)>1)) { mixed++; mixedAudio=deck.audio; lastPosition=deck.audio.currentTime; }
      snapshot.push(levels);
    }
  } else if (current?.id===fixtures[1].id && !clock.paused && clock.currentTime>1) {
    clearInterval(log);
    report([mixed>=3 && tap && clock===mixedAudio && lastPosition>.6 && clock.currentTime>=lastPosition-.05 ? 'PASS' : 'INCOMPLETE',...snapshot,samplesNearMix]);
    return;
  }
  if (elapsed()>(jumpedAt?jumpedAt+75:155)) {clearInterval(log);report(['TIMEOUT',...snapshot,samplesNearMix]);return}
  if (seeked && deck?.plan && clock.currentTime > deck.plan.start - 5) { samplesNearMix.push(snapshot); if(samplesNearMix.length>32)samplesNearMix.shift(); }
  report(['STEP',...snapshot]);
},300);
