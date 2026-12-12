const RES = (typeof GetParentResourceName === 'function') ? GetParentResourceName() : 'dansknpc_fivem';
const $ = id => document.getElementById(id);
let ws = null, ready = false, cfg = null, triedReserve = false;
let actx = null, capCtx = null, micStream = null, proc = null, gain = null, nextT = 0, sources = [];
let subTimer = null, subText = '', heardText = '';

// mikrofon-tilstand
let talking = false, tail = false, started = false, wantEnd = false;
let ring = [], ringLen = 0, queue = [], sbuf = [], sbufLen = 0;
const PREROLL = 8000;    // 0,5 s før tasten blev trykket (så første ord ikke klippes)
const TAIL_MS = 450;     // efter tasten slippes (så sidste ord ikke klippes)

const post = (ev, data) => fetch(`https://${RES}/${ev}`, { method: 'POST', body: JSON.stringify(data || {}) }).catch(() => {});

window.addEventListener('message', e => {
  const d = e.data;
  if (d.type === 'start') start(d);
  else if (d.type === 'ptt') setTalk(d.down);
  else if (d.type === 'narrator') sendText(d.text);
  else if (d.type === 'stop') stop();
});

function b64(buf) { let s = '', b = new Uint8Array(buf); for (let i = 0; i < b.length; i += 0x8000) s += String.fromCharCode.apply(null, b.subarray(i, i + 0x8000)); return btoa(s); }

function toPCM(inp) {
  const ratio = capCtx.sampleRate / 16000, n = Math.floor(inp.length / ratio);
  const out = new Int16Array(n);
  for (let i = 0; i < n; i++) { const v = Math.max(-1, Math.min(1, inp[Math.floor(i * ratio)])); out[i] = v < 0 ? v * 0x8000 : v * 0x7fff; }
  return out;
}
function flushSend() {
  if (!sbufLen || !ws || ws.readyState !== 1) { sbuf = []; sbufLen = 0; return; }
  const all = new Int16Array(sbufLen); let o = 0;
  for (const c of sbuf) { all.set(c, o); o += c.length; }
  sbuf = []; sbufLen = 0;
  ws.send(JSON.stringify({ realtimeInput: { audio: { data: b64(all.buffer), mimeType: 'audio/pcm;rate=16000' } } }));
}
function sendAudio(out) { sbuf.push(out); sbufLen += out.length; if (sbufLen >= 1600) flushSend(); }

function feed(inp) {
  const out = toPCM(inp);
  if (talking || tail) {
    if (ready && started) sendAudio(out);
    else { queue.push(out); if (queue.length > 2500) queue.shift(); }
  } else {
    ring.push(out); ringLen += out.length;
    while (ringLen > PREROLL && ring.length > 1) ringLen -= ring.shift().length;
  }
}

async function ensureAudio() {
  if (!actx) actx = new AudioContext({ sampleRate: 24000 });
  if (!capCtx) capCtx = new AudioContext({ sampleRate: 16000 });
  if (actx.state === 'suspended') await actx.resume();
  if (capCtx.state === 'suspended') await capCtx.resume();
  if (!micStream) {
    micStream = await navigator.mediaDevices.getUserMedia({ audio: { channelCount: 1, echoCancellation: true, noiseSuppression: false, autoGainControl: true } });
    const src = capCtx.createMediaStreamSource(micStream);
    const mute = capCtx.createGain(); mute.gain.value = 0;
    let done = false;
    try {
      const code = "class P extends AudioWorkletProcessor{process(i){const c=i[0]&&i[0][0];if(c)this.port.postMessage(c.slice(0));return true}}registerProcessor('mic-proc',P)";
      const url = URL.createObjectURL(new Blob([code], { type: 'application/javascript' }));
      await capCtx.audioWorklet.addModule(url);
      proc = new AudioWorkletNode(capCtx, 'mic-proc');
      proc.port.onmessage = e => feed(e.data);
      done = true;
    } catch (e) { console.warn('AudioWorklet fejlede, bruger fallback', e); }
    if (!done) {
      proc = capCtx.createScriptProcessor(4096, 1, 1);
      proc.onaudioprocess = ev => feed(new Float32Array(ev.inputBuffer.getChannelData(0)));
    }
    src.connect(proc); proc.connect(mute); mute.connect(capCtx.destination);
  }
  if (!gain) { gain = actx.createGain(); gain.connect(actx.destination); }
  gain.gain.value = cfg ? cfg.volume : 0.9;
}

function declarations(types) {
  return [{ functionDeclarations: [{
    name: 'handling',
    description: 'Udfør en fysisk handling.',
    parameters: { type: 'OBJECT', properties: { type: { type: 'STRING', enum: types } }, required: ['type'] }
  }] }];
}

async function start(d) {
  stop(); cfg = d; triedReserve = false;
  try { await ensureAudio(); } catch (e) { console.error('Mikrofon fejlede', e); show('sub', 'Mikrofon fejlede: ' + (e.name || e)); return; }
  connect(d.model);
}

function connect(model) {
  if (!cfg.key) { show('sub', 'Mangler Gemini-nøgle (setr dansknpc_gemini_key)'); return; }
  ready = false; started = false;
  ws = new WebSocket('wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent?key=' + cfg.key);
  const mine = ws;
  ws.onerror = () => show('sub', 'Forbindelse til Gemini fejlede (tjek nøgle/model)');
  ws.onopen = () => ws.send(JSON.stringify({ setup: {
    model: 'models/' + model,
    generationConfig: { responseModalities: ['AUDIO'], temperature: 0.7, speechConfig: { voiceConfig: { prebuiltVoiceConfig: { voiceName: cfg.voice } } } },
    systemInstruction: { parts: [{ text: cfg.prompt }] },
    tools: declarations(cfg.tools),
    realtimeInputConfig: cfg.manual ? { automaticActivityDetection: { disabled: true } } : undefined,
    inputAudioTranscription: {}, outputAudioTranscription: {}
  } }));
  ws.onmessage = async ev => {
    const txt = typeof ev.data === 'string' ? ev.data : await ev.data.text();
    handle(JSON.parse(txt));
  };
  ws.onclose = () => {
    if (mine !== ws) return;
    if (!ready && !triedReserve && cfg.reserve) { triedReserve = true; connect(cfg.reserve); }
    ready = false;
  };
}

function handle(m) {
  if (m.setupComplete) { ready = true; onReady(); return; }
  const sc = m.serverContent;
  if (sc) {
    if (sc.interrupted) { sources.forEach(s => { try { s.stop(); } catch (e) {} }); sources = []; nextT = 0; }
    if (sc.modelTurn) for (const p of sc.modelTurn.parts || []) if (p.inlineData) play(p.inlineData.data);
    if (sc.inputTranscription && cfg.heard) { heardText += sc.inputTranscription.text; show('heard', heardText); }
    if (sc.outputTranscription && cfg.subtitles) { subText += sc.outputTranscription.text; show('sub', subText); }
    if (sc.turnComplete) { subText = ''; heardText = ''; clearTimeout(subTimer); subTimer = setTimeout(() => { hide('sub'); hide('heard'); }, 2500); }
  }
  if (m.toolCall) {
    const resp = [];
    for (const fc of m.toolCall.functionCalls || []) {
      post('action', { type: fc.args && fc.args.type });
      resp.push({ id: fc.id, name: fc.name, response: { result: 'ok' } });
    }
    ws.send(JSON.stringify({ toolResponse: { functionResponses: resp } }));
  }
}

function play(b64data) {
  const bin = atob(b64data), n = bin.length / 2, f = new Float32Array(n);
  for (let i = 0; i < n; i++) { let v = bin.charCodeAt(2 * i) | (bin.charCodeAt(2 * i + 1) << 8); if (v & 0x8000) v -= 0x10000; f[i] = v / 32768; }
  const buf = actx.createBuffer(1, n, 24000); buf.copyToChannel(f, 0);
  const s = actx.createBufferSource(); s.buffer = buf; s.connect(gain);
  nextT = Math.max(nextT, actx.currentTime + 0.03); s.start(nextT); nextT += buf.duration;
  sources.push(s); s.onended = () => { sources = sources.filter(x => x !== s); };
}

// ---- push-to-talk med manuel aktivitet ----
function begin() {
  if (started || !ws || ws.readyState !== 1 || !ready) return;
  if (cfg.manual) ws.send(JSON.stringify({ realtimeInput: { activityStart: {} } }));
  started = true;
  for (const q of queue) sendAudio(q);
  queue = [];
}
function finish() {
  if (!ready) { wantEnd = true; return; }
  if (!started && queue.length === 0) return;
  begin(); flushSend();
  if (ws && ws.readyState === 1) ws.send(JSON.stringify({ realtimeInput: cfg.manual ? { activityEnd: {} } : { audioStreamEnd: true } }));
  started = false;
}
function onReady() {
  if (talking || tail || queue.length) begin();
  if (wantEnd && !talking && !tail) { wantEnd = false; finish(); }
}
function setTalk(down) {
  $('mic').className = down ? 'on' : '';
  if (down) {
    talking = true; tail = false; wantEnd = false; started = false;
    sources.forEach(s => { try { s.stop(); } catch (e) {} }); sources = []; nextT = 0;
    queue = ring.splice(0); ringLen = 0; heardText = '';
    if (ready) begin();
  } else if (talking) {
    talking = false; tail = true;
    setTimeout(() => { tail = false; finish(); }, TAIL_MS);
  }
}
function sendText(t) { if (ws && ws.readyState === 1 && ready) ws.send(JSON.stringify({ realtimeInput: { text: t } })); }
function stop() {
  talking = false; tail = false; started = false; wantEnd = false; ready = false; queue = []; sbuf = []; sbufLen = 0;
  $('mic').className = '';
  if (ws) { const w = ws; ws = null; try { w.close(); } catch (e) {} }
  sources.forEach(s => { try { s.stop(); } catch (e) {} }); sources = []; nextT = 0;
  hide('sub'); hide('heard'); subText = ''; heardText = '';
}
function show(id, t) { const e = $(id); e.textContent = t; e.style.display = 'block'; }
function hide(id) { $(id).style.display = 'none'; }
