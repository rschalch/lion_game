// Sound engine (Web Audio): real recordings for the lion, footsteps and break-ins; the small effects are synthesized.
// Positional sounds use HRTF panning; a big convolution reverb makes the mall echo, and
// far-away sounds are mostly reverb, so you hear the lion "somewhere" before you can place it.
// Lion recordings by kind (see audio/CREDITS.md for where each comes from).
const LION = {
  bout: ['roar_seq_a', 'roar_seq_b'],
  grunts: ['grunts', 'grunts2'],
  roar: ['roar1', 'roar2', 'roar3', 'roar4', 'roar5', 'roar6', 'roar7', 'roar8', 'roar9'],
  snarl: ['snarl1', 'snarl2', 'snarl3', 'snarl4', 'snarl5', 'snarl6', 'snarl7'],
  growl: ['growl1', 'growl2', 'growl3', 'growl4', 'growl5', 'growl6', 'growl10', 'moan3', 'moan4', 'moan5', 'moan6', 'moan7'],
  growlLong: ['moan1', 'moan2', 'growl1', 'growl3', 'growl5', 'growl6', 'growl7', 'growl8', 'growl9'],
  huff: ['huff1', 'huff2', 'huff3'],
};
export class AudioEngine {
  constructor() { this.ctx = null; this.listener = { x: 0, y: 1.6, z: 0 }; this.hbT = 0; }

  init() {
    if (this.ctx) { this.ctx.resume(); return; }
    const ctx = (this.ctx = new (window.AudioContext || window.webkitAudioContext)());
    const comp = ctx.createDynamicsCompressor();
    comp.threshold.value = -16; comp.knee.value = 10; comp.ratio.value = 5; comp.attack.value = 0.004; comp.release.value = 0.25;
    comp.connect(ctx.destination);
    this.out = ctx.createGain(); this.out.gain.value = 1; this.out.connect(comp);
    this.master = ctx.createGain(); this.master.gain.value = 0.9; this.master.connect(this.out);
    this.reverb = ctx.createConvolver(); this.reverb.buffer = this._impulse(4.5, 2.4);
    const rg = ctx.createGain(); rg.gain.value = 0.55; this.reverb.connect(rg); rg.connect(this.master);
    this.noiseBuf = this._noise(2);
    this._ambience();
    this._loadSamples();
  }
  // Real lion recordings (CC0, Wikimedia Commons — see audio/CREDITS.md), cut into clips.
  _loadSamples() {
    this.samples = {};
    const names = [...Object.values(LION).flat(), 'roar_far'].filter((n, i, a) => a.indexOf(n) === i);
    for (const n of names) {
      fetch(`audio/lion/${n}.mp3`).then((r) => r.arrayBuffer()).then((b) => this.ctx.decodeAudioData(b))
        .then((buf) => { this.samples[n] = buf; }).catch(() => {});
    }
    // Break-in sounds: Kenney "Impact Sounds" (CC0)
    this.sfx = {};
    for (const n of ['impactGlass_heavy', 'impactGlass_medium', 'impactMetal_heavy', 'impactSoft_heavy', 'impactSoft_medium', 'impactPunch_medium']) {
      this.sfx[n] = [];
      for (let i = 0; i < 5; i++) fetch(`audio/sfx/${n}_${i}.mp3`).then((r) => r.arrayBuffer()).then((b) => this.ctx.decodeAudioData(b)).then((buf) => this.sfx[n].push(buf)).catch(() => {});
    }
    // Real footstep recordings (Red Library / USC Cinema, CC0; metal: OpenGameArt, CC BY 3.0)
    this.steps = {};
    const counts = { tile: 11, store: 12, metal: 8, gravel: 12 };
    for (const [k, n] of Object.entries(counts)) {
      this.steps[k] = [];
      for (let i = 0; i < n; i++) {
        fetch(`audio/steps/${k}/${i}.mp3`).then((r) => r.arrayBuffer()).then((b) => this.ctx.decodeAudioData(b))
          .then((buf) => this.steps[k].push(buf)).catch(() => {});
      }
    }
  }
  // Play a recorded clip at a 3D position. Slight pitch variation so repeats don't sound identical.
  _clip(names, pos, power, { when = 0, maxDur = 0, rate = [0.92, 1.05], route = {} } = {}) {
    const name = this._pick(names);
    if (!name) return 0;
    const buf = this.samples[name];
    const t = this.ctx.currentTime + 0.02 + when;
    const src = this.ctx.createBufferSource(); src.buffer = buf;
    src.playbackRate.value = rate[0] + Math.random() * (rate[1] - rate[0]);
    const g = this._gain(power);
    const dur = Math.min(buf.duration / src.playbackRate.value, maxDur || 1e9);
    if (maxDur) { g.gain.setValueAtTime(power, t + dur - 0.3); g.gain.linearRampToValueAtTime(0.0001, t + dur); }
    src.connect(g); this._lionRoute(g, pos, power, route);
    src.start(t); src.stop(t + dur + 0.05);
    return dur;
  }
  // A clip from the pool, avoiding the ones played most recently from it (so it never sounds
  // like the same recording twice in a row).
  _pick(names) {
    const list = names.filter((n) => this.samples?.[n]);
    if (!list.length) return null;
    const key = names.join(), recent = (this._recent ||= {})[key] ||= [];
    const fresh = list.filter((n) => !recent.includes(n));
    const pool = fresh.length ? fresh : list;
    const n = pool[Math.floor(Math.random() * pool.length)];
    recent.push(n); while (recent.length > Math.min(3, list.length - 1)) recent.shift();
    return n;
  }
  _lionDist(pos) { const L = this.listener; return Math.hypot(pos.x - L.x, (pos.y - L.y) * 1.5, pos.z - L.z); }
  suspend() { this.ctx?.suspend(); }
  resume() { this.ctx?.resume(); }

  // ---------- helpers
  _noise(sec) {
    const b = this.ctx.createBuffer(1, Math.floor(this.ctx.sampleRate * sec), this.ctx.sampleRate);
    const d = b.getChannelData(0);
    for (let i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1;
    return b;
  }
  _impulse(sec, decay) {
    const ctx = this.ctx, n = Math.floor(ctx.sampleRate * sec), b = ctx.createBuffer(2, n, ctx.sampleRate);
    const pre = Math.floor(ctx.sampleRate * 0.02);
    for (let ch = 0; ch < 2; ch++) {
      const d = b.getChannelData(ch);
      for (let i = pre; i < n; i++) d[i] = (Math.random() * 2 - 1) * Math.pow(1 - i / n, decay);
    }
    return b;
  }
  _curve(k) {
    const n = 1024, c = new Float32Array(n);
    for (let i = 0; i < n; i++) { const x = (i * 2) / n - 1; c[i] = Math.tanh(k * x) / Math.tanh(k); }
    return c;
  }
  _src() { const s = this.ctx.createBufferSource(); s.buffer = this.noiseBuf; s.loop = true; return s; }
  _osc(type, f) { const o = this.ctx.createOscillator(); o.type = type; o.frequency.value = f; return o; }
  _gain(v = 1) { const g = this.ctx.createGain(); g.gain.value = v; return g; }
  _filter(type, f, q = 1) { const b = this.ctx.createBiquadFilter(); b.type = type; b.frequency.value = f; b.Q.value = q; return b; }
  _env(g, t, a, peak, hold, rel) {
    g.gain.setValueAtTime(0.0001, t);
    g.gain.linearRampToValueAtTime(peak, t + a);
    g.gain.setValueAtTime(peak, t + a + hold);
    g.gain.exponentialRampToValueAtTime(0.0001, t + a + hold + rel);
  }
  _setPos(p, pos) {
    if (p.positionX) { p.positionX.value = pos.x; p.positionY.value = pos.y; p.positionZ.value = pos.z; }
    else p.setPosition(pos.x, pos.y, pos.z);
  }
  // pos = null -> non-positional (the player's own sounds)
  _route(node, pos, wet = 0.4) {
    if (pos) {
      const p = this.ctx.createPanner();
      p.panningModel = 'HRTF'; p.distanceModel = 'inverse'; p.refDistance = 3; p.rolloffFactor = 1.15; p.maxDistance = 300;
      this._setPos(p, pos);
      node.connect(p); p.connect(this.master);
      const L = this.listener, d = Math.hypot(pos.x - L.x, (pos.y - L.y) * 1.5, pos.z - L.z);
      const w = this._gain(wet * (0.35 + 0.65 * Math.min(1, d / 30)) * (3 / (3 + d * 0.1)));
      node.connect(w); w.connect(this.reverb);
    } else {
      node.connect(this.master);
      const w = this._gain(wet); node.connect(w); w.connect(this.reverb);
    }
  }
  _play(nodes, t, dur) { for (const n of nodes) { n.start(t); n.stop(t + dur + 0.05); } }

  setListener(pos, fwd) {
    if (!this.ctx) return;
    const l = this.ctx.listener;
    this.listener = { x: pos.x, y: pos.y, z: pos.z };
    if (l.positionX) {
      l.positionX.value = pos.x; l.positionY.value = pos.y; l.positionZ.value = pos.z;
      l.forwardX.value = fwd.x; l.forwardY.value = fwd.y; l.forwardZ.value = fwd.z;
      l.upX.value = 0; l.upY.value = 1; l.upZ.value = 0;
    } else {
      l.setPosition(pos.x, pos.y, pos.z);
      l.setOrientation(fwd.x, fwd.y, fwd.z, 0, 1, 0);
    }
  }

  // ---------- lion
  // Lion sounds carry far: gentler distance rolloff and a low-pass when they come through floors
  // (this.lionOccl 0..1 is set by the lion every frame). Distance shapes everything else:
  //  - close (inside ~14 m): louder than the rolloff alone, chest-deep lows and the rasp on top,
  //    and almost no reverb: a lion next to you sounds next to you, not down a hall;
  //  - far: the air takes the highs, and more and more of what you hear is the mall's echo.
  _lionRoute(node, pos, power, { ref = 10, roll = 0.7, boom = 0.35 } = {}) {
    const occ = this.lionOccl || 0, d = this._lionDist(pos);
    const near = Math.max(0, Math.min(1, 1 - d / 14)) * (1 - occ);
    const lo = this._filter('lowshelf', 170); lo.gain.value = 6 * near;
    const hi = this._filter('highshelf', 2600); hi.gain.value = 3.5 * near;
    const air = Math.min(12000, 2800 + 9200 * Math.max(0, 1 - d / 70));
    const lp = this._filter('lowpass', air * (1 - occ) + 700 * occ, 0.7);
    node.connect(lo); lo.connect(hi); hi.connect(lp);
    const boost = this._gain(1 + 1.1 * Math.max(0, Math.min(1, (ref - d) / ref)) * (1 - occ));
    const p = this.ctx.createPanner();
    p.panningModel = 'HRTF'; p.distanceModel = 'inverse'; p.refDistance = ref; p.rolloffFactor = roll; p.maxDistance = 400;
    this._setPos(p, pos);
    lp.connect(boost); boost.connect(p); p.connect(this.master);
    const t = Math.max(0, Math.min(1, (d - 5) / 40)), far = t * t * (3 - 2 * t);
    const wet = Math.max(0.03 + 0.97 * far, 0.85 * occ);
    const w = this._gain(boom * power * wet);
    lp.connect(w); w.connect(this.reverb);
  }
  // One vocal burst. pitch/amp: [[t, value], ...] relative to t0. Rich harmonics, jittered pitch,
  // rough amplitude and three formants so it reads on laptop speakers, not just subwoofers.
  _voice(t0, dur, pitch, amp, { rough = 0.5, noise = 0.35, f1 = 480, f2 = 1050, f3 = 2300, drive = 3 } = {}) {
    const ctx = this.ctx, out = this._gain(0);
    out.gain.setValueAtTime(0.0001, t0);
    for (const [t, v] of amp) out.gain.linearRampToValueAtTime(Math.max(0.0001, v), t0 + t);
    out.gain.linearRampToValueAtTime(0.0001, t0 + dur);
    const src = this._gain(1);
    const oscs = [this._osc('sawtooth', 100), this._osc('sawtooth', 100), this._osc('square', 50)];
    const mult = [1, 1.012, 0.5], lvl = [0.5, 0.4, 0.22];
    oscs.forEach((o, i) => {
      for (const [t, f] of pitch) o.frequency.linearRampToValueAtTime(f * mult[i], t0 + t);
      o.frequency.setValueAtTime(pitch[0][1] * mult[i], t0);
      const g = this._gain(lvl[i]); o.connect(g); g.connect(src);
    });
    // pitch jitter (vocal-fold chaos)
    const jn = this._src(), jl = this._filter('lowpass', 35), jg = this._gain(90 * rough);
    jn.connect(jl); jl.connect(jg); oscs.forEach((o) => jg.connect(o.detune));
    // rough AM
    const am = this._gain(1 - 0.4 * rough), an = this._src(), al = this._filter('lowpass', 70), ag = this._gain(0.9 * rough);
    an.connect(al); al.connect(ag); ag.connect(am.gain);
    // breath / rasp
    const bn = this._src(), bb = this._filter('bandpass', 1400, 0.6), bg = this._gain(noise);
    bn.connect(bb); bb.connect(bg); bg.connect(am);
    src.connect(am);
    const sh = ctx.createWaveShaper(); sh.curve = this._curve(drive); sh.oversample = '2x';
    am.connect(sh);
    const body = this._filter('lowpass', 900, 0.8), bodyG = this._gain(0.7);
    sh.connect(body); body.connect(bodyG); bodyG.connect(out);
    for (const [f, q, g] of [[f1, 3, 0.9], [f2, 4, 0.55], [f3, 5, 0.25]]) {
      const bp = this._filter('bandpass', f, q), gg = this._gain(g);
      bp.frequency.setValueAtTime(f * 0.8, t0); bp.frequency.linearRampToValueAtTime(f, t0 + dur * 0.25);
      bp.frequency.linearRampToValueAtTime(f * 0.75, t0 + dur);
      sh.connect(bp); bp.connect(gg); gg.connect(out);
    }
    this._play([...oscs, jn, an, bn], t0, dur);
    return out;
  }
  // Full roar: one huge call, then the trailing series of grunts lions are known for.
  roar(pos, power = 1, grunts = true) {
    if (!this.ctx) return;
    if (grunts) {
      // far off, sometimes a whole roaring bout recorded in the wild at a distance (its grunts included)
      if (this._lionDist(pos) > 45 && Math.random() < 0.45 && this._clip(['roar_far'], pos, power * 1.1, { maxDur: 26 + Math.random() * 16, route: { boom: 0.55 } })) return;
      const d = this._clip(LION.bout, pos, power, { route: { boom: 0.6 } });
      if (d) { this._clip(LION.grunts, pos, power * 0.8, { when: d + 0.4, maxDur: 9 + Math.random() * 10, route: { boom: 0.5 } }); return; }
    } else if (this._clip(LION.roar, pos, power, { route: { boom: 0.55 } })) return;
    const t = this.ctx.currentTime + 0.03, dur = 2.8;
    const main = this._voice(t, dur, [[0, 120], [0.35, 235], [1.1, 205], [2.0, 150], [2.8, 95]],
      [[0.25, power], [1.2, power * 0.9], [2.2, power * 0.55]], { rough: 0.7, noise: 0.45, drive: 4 });
    this._lionRoute(main, pos, power, { boom: 0.55 });
    // sub thump under the onset so it hits the chest on headphones
    const sub = this._osc('sine', 60), sg = this._gain(0);
    sub.frequency.setValueAtTime(70, t); sub.frequency.linearRampToValueAtTime(45, t + 1.6);
    this._env(sg, t, 0.2, power * 0.5, 0.8, 0.8); sub.connect(sg); this._lionRoute(sg, pos, power * 0.3);
    this._play([sub], t, 2);
    if (!grunts) return;
    let gt = t + dur + 0.25, gap = 1.05, v = power * 0.75;
    const n = 6 + Math.floor(Math.random() * 4);
    for (let i = 0; i < n; i++) {
      const d = 0.42 - i * 0.015;
      const g = this._voice(gt, d, [[0, 150], [0.08, 175], [d, 95]], [[0.05, v], [d * 0.6, v * 0.6]], { rough: 0.6, noise: 0.5, f1: 420, drive: 3.5 });
      this._lionRoute(g, pos, v, { boom: 0.45 });
      gt += gap; gap = Math.max(0.55, gap * 0.9); v *= 0.86;
    }
  }
  // Close-range aggressive snarl: higher, raspier, lots of air.
  snarl(pos, power = 0.8) {
    if (!this.ctx) return;
    if (this._clip(LION.snarl, pos, power, { route: { ref: 6, roll: 1, boom: 0.25 } })) return;
    const t = this.ctx.currentTime + 0.02, dur = 1.1 + Math.random() * 0.5;
    const s = this._voice(t, dur, [[0, 140], [0.15, 260], [dur * 0.6, 230], [dur, 160]],
      [[0.08, power], [dur * 0.7, power * 0.8]], { rough: 0.9, noise: 0.9, f1: 650, f2: 1500, f3: 3000, drive: 5 });
    this._lionRoute(s, pos, power, { ref: 6, roll: 1, boom: 0.25 });
  }
  growl(pos, power = 0.6, dur = 1.8) {
    if (!this.ctx) return;
    const pool = dur > 2.5 ? LION.growlLong : LION.growl;
    if (this._clip(pool, pos, power, { maxDur: dur + 1.5, route: { ref: 6, roll: 0.9, boom: 0.25 } })) return;
    const t = this.ctx.currentTime + 0.02;
    const g = this._voice(t, dur, [[0, 75], [dur * 0.5, 95], [dur, 70]], [[0.3, power], [dur - 0.4, power * 0.85]],
      { rough: 0.95, noise: 0.3, f1: 380, f2: 820, f3: 1900, drive: 4 });
    this._lionRoute(g, pos, power, { ref: 6, roll: 0.9, boom: 0.25 });
  }
  // charging: hard rasping huffs
  huff(pos, power = 0.8) {
    if (!this.ctx) return;
    this._clip(LION.huff, pos, power, { route: { ref: 6, roll: 1, boom: 0.2 }, rate: [0.95, 1.08] });
  }
  sniff(pos, vol = 0.4) { // quick nasal inhales
    if (!this.ctx) return;
    const t0 = this.ctx.currentTime + 0.02, n = 3 + Math.floor(Math.random() * 3);
    for (let i = 0; i < n; i++) {
      const t = t0 + i * 0.16, s = this._src(), b = this._filter('bandpass', 2600 + Math.random() * 600, 2.5), g = this._gain(0);
      this._env(g, t, 0.03, vol, 0.03, 0.07);
      s.connect(b); b.connect(g); this._lionRoute(g, pos, vol, { ref: 4, roll: 1.3, boom: 0.1 }); this._play([s], t, 0.2);
    }
  }
  chain(pos, vol = 0.3) { // the broken chain still hanging from its collar
    if (!this.ctx) return;
    const t = this.ctx.currentTime + 0.01;
    for (let i = 0; i < 3; i++) {
      const tt = t + i * (0.05 + Math.random() * 0.06);
      const out = this._gain(vol * (1 - i * 0.25)), nodes = [];
      for (const f of [2900, 4100, 5600, 7300]) {
        const o = this._osc('sine', f * (0.95 + Math.random() * 0.1)), g = this._gain(0);
        this._env(g, tt, 0.001, 0.2, 0, 0.08 + Math.random() * 0.1); o.connect(g); g.connect(out); nodes.push(o);
      }
      this._lionRoute(out, pos, vol, { ref: 4, roll: 1.2, boom: 0.15 }); this._play(nodes, tt, 0.3);
    }
  }
  pant(pos, vol = 0.35) {
    if (!this.ctx) return;
    const t0 = this.ctx.currentTime + 0.02;
    for (const [dt, f] of [[0, 520], [0.42, 760]]) {
      const t = t0 + dt, n = this._src(), b = this._filter('bandpass', f, 1.3), g = this._gain(0);
      this._env(g, t, 0.06, vol, 0.08, 0.2);
      n.connect(b); b.connect(g); this._route(g, pos, 0.4); this._play([n], t, 0.4);
    }
  }
  thump(pos, vol = 0.4) {
    if (!this.ctx) return;
    const t = this.ctx.currentTime + 0.01;
    const o = this._osc('sine', 80), g = this._gain(0);
    o.frequency.setValueAtTime(85, t); o.frequency.exponentialRampToValueAtTime(35, t + 0.14);
    this._env(g, t, 0.005, vol, 0.02, 0.13);
    const n = this._src(), lp = this._filter('lowpass', 260), ng = this._gain(0);
    this._env(ng, t, 0.003, vol * 0.5, 0.01, 0.06);
    o.connect(g); n.connect(lp); lp.connect(ng); ng.connect(g);
    this._route(g, pos, 0.35); this._play([o, n], t, 0.25);
  }
  scratch(pos, vol = 0.4) { // claws on a metal shutter
    if (!this.ctx) return;
    const t = this.ctx.currentTime + 0.02, dur = 0.9 + Math.random() * 0.6;
    const n = this._src(), b = this._filter('bandpass', 2600, 4), g = this._gain(0);
    b.frequency.setValueAtTime(3200, t); b.frequency.linearRampToValueAtTime(1800, t + dur);
    this._env(g, t, 0.05, vol, dur - 0.3, 0.25);
    const am = this._gain(0.4), lfo = this._osc('sawtooth', 22), lg = this._gain(0.6);
    lfo.connect(lg); lg.connect(am.gain);
    n.connect(b); b.connect(am); am.connect(g); this._route(g, pos, 0.8); this._play([n, lfo], t, dur);
  }
  crash(pos, vol = 0.5) { // something knocked over
    if (!this.ctx) return;
    const t = this.ctx.currentTime + 0.02;
    for (let i = 0; i < 4; i++) this.clank(pos, vol * (1 - i * 0.2), t + i * (0.08 + Math.random() * 0.1));
    const n = this._src(), lp = this._filter('lowpass', 1200), g = this._gain(0);
    this._env(g, t, 0.005, vol * 0.8, 0.05, 0.4);
    n.connect(lp); lp.connect(g); this._route(g, pos, 0.8); this._play([n], t, 0.6);
  }
  clank(pos, vol = 0.4, when = null) {
    if (!this.ctx) return;
    const t = when ?? this.ctx.currentTime + 0.01;
    const out = this._gain(vol);
    const parts = [523, 1380, 2210, 3310].map((f) => f * (0.9 + Math.random() * 0.2));
    const nodes = [];
    for (const f of parts) {
      const o = this._osc('sine', f), g = this._gain(0);
      this._env(g, t, 0.002, 0.25, 0, 0.25 + Math.random() * 0.3);
      o.connect(g); g.connect(out); nodes.push(o);
    }
    this._route(out, pos, 0.8); this._play(nodes, t, 0.7);
  }
  canThrow(pos) {
    if (!this.ctx) return;
    const t = this.ctx.currentTime;
    this.clank(pos, 0.6, t + 0.01); this.clank(pos, 0.35, t + 0.24); this.clank(pos, 0.18, t + 0.41);
  }

  _sfx(name, pos, vol, when = 0, rate = 1) {
    const list = this.sfx?.[name];
    if (!list || !list.length) return;
    const src = this.ctx.createBufferSource(); src.buffer = list[Math.floor(Math.random() * list.length)];
    src.playbackRate.value = rate * (0.92 + Math.random() * 0.16);
    const g = this._gain(vol); src.connect(g); this._route(g, pos, 0.8);
    src.start(this.ctx.currentTime + 0.01 + when);
  }
  // your weight hitting the floor or a counter top (jump landings, climbing)
  thud(pos, k = 0.6) {
    if (!this.ctx) return;
    this._sfx('impactSoft_heavy', pos, 0.7 * k, 0, 0.6);
  }
  // a pack of raw meat slapping onto the floor
  meatLand(pos) {
    if (!this.ctx) return;
    this._sfx('impactSoft_heavy', pos, 0.9, 0, 0.75);
    this._sfx('impactSoft_medium', pos, 0.35, 0.16, 0.8);
  }
  // the lion tearing at its food: wet thuds and rips, with a low growl now and then
  feeding(pos, k = 1) {
    if (!this.ctx) return;
    const n = 2 + Math.floor(Math.random() * 3);
    for (let i = 0; i < n; i++) {
      const name = Math.random() < 0.5 ? 'impactPunch_medium' : Math.random() < 0.5 ? 'impactSoft_heavy' : 'impactSoft_medium';
      this._sfx(name, pos, (0.55 + Math.random() * 0.3) * k, i * (0.18 + Math.random() * 0.25), 0.55 + Math.random() * 0.25);
    }
  }
  // smashing a glass door: a heavy impact, the pane bursting, then shards raining down
  glassBreak(pos) {
    if (!this.ctx) return;
    this._sfx('impactGlass_heavy', pos, 1.0, 0, 0.85);
    this._sfx('impactGlass_heavy', pos, 0.9, 0.04, 1.0);
    for (let i = 0; i < 9; i++) this._sfx(i < 4 ? 'impactGlass_medium' : 'impactGlass_heavy', pos, 0.55 - i * 0.04, 0.12 + i * (0.06 + Math.random() * 0.08), 1.1 + Math.random() * 0.4);
  }
  // forcing a shutter: one strained metal hit (call repeatedly while prying)
  shutterStrain(pos, k = 0.6) {
    if (!this.ctx) return;
    this._sfx('impactMetal_heavy', pos, k, 0, 0.7 + Math.random() * 0.2);
  }
  shutterOpen(pos) {
    if (!this.ctx) return;
    this._sfx('impactMetal_heavy', pos, 1.0, 0, 0.6);
    for (let i = 1; i < 5; i++) this._sfx('impactMetal_heavy', pos, 0.5 - i * 0.07, i * 0.14, 0.8 + i * 0.08);
    this.creak(pos);
  }

  // running fountain (synthesized water: layered filtered noise). Returns a handle with stop().
  fountain(pos) {
    if (!this.ctx) return null;
    const n = this._src(), bp = this._filter('bandpass', 1800, 0.4), lp = this._filter('lowpass', 5200), g = this._gain(0);
    const am = this._gain(0.7), lfo = this._osc('sine', 0.37), lg = this._gain(0.25); lfo.connect(lg); lg.connect(am.gain);
    const n2 = this._src(), bp2 = this._filter('bandpass', 420, 0.7), g2 = this._gain(0.5);
    n.connect(bp); bp.connect(lp); lp.connect(am); am.connect(g); n2.connect(bp2); bp2.connect(g2); g2.connect(g);
    const p = this.ctx.createPanner(); p.panningModel = 'HRTF'; p.distanceModel = 'inverse'; p.refDistance = 4; p.rolloffFactor = 1.3;
    this._setPos(p, pos); g.connect(p); p.connect(this.master);
    n.start(); n2.start(); lfo.start();
    g.gain.setTargetAtTime(0.22, this.ctx.currentTime, 1.5);
    return { stop: () => { g.gain.setTargetAtTime(0, this.ctx.currentTime, 0.6); setTimeout(() => { n.stop(); n2.stop(); lfo.stop(); }, 3000); } };
  }

  // ---------- player
  footstep(kind, surface) {
    if (!this.ctx) return;
    const set = { tile: 'tile', store: 'store', metal: 'metal', roof: 'gravel' }[surface] || 'tile';
    const bufs = this.steps?.[set];
    if (bufs && bufs.length) {
      let i = Math.floor(Math.random() * bufs.length);
      if (bufs.length > 1 && i === this._lastStep) i = (i + 1) % bufs.length;
      this._lastStep = i;
      const t = this.ctx.currentTime + 0.005, src = this.ctx.createBufferSource();
      src.buffer = bufs[i];
      src.playbackRate.value = (kind === 'sprint' ? 1.04 : kind === 'crouch' ? 0.94 : 1) * (0.96 + Math.random() * 0.08);
      const vol = { crouch: 0.16, walk: 0.42, sprint: 0.85 }[kind] ?? 0.42;
      const g = this._gain(vol * (set === 'store' ? 0.8 : set === 'gravel' ? 0.9 : 1) * (0.85 + Math.random() * 0.3));
      const f = this._filter('lowpass', kind === 'crouch' ? 2200 : 14000, 0.7);
      src.connect(f); f.connect(g);
      this._route(g, null, set === 'store' ? 0.1 : set === 'gravel' ? 0.05 : 0.3);
      src.start(t);
      return;
    }
    const vol = { crouch: 0.07, walk: 0.2, sprint: 0.42 }[kind] ?? 0.2;
    const t = this.ctx.currentTime + 0.005;
    const n = this._src(), g = this._gain(0);
    let filt;
    if (surface === 'roof') { filt = this._filter('bandpass', 2400, 0.6); this._env(g, t, 0.004, vol * 0.9, 0.03, 0.12); }
    else if (surface === 'store') { filt = this._filter('lowpass', 700, 0.7); this._env(g, t, 0.004, vol * 0.8, 0.0, 0.09); }
    else if (surface === 'metal') {
      filt = this._filter('bandpass', 1500, 3); this._env(g, t, 0.002, vol, 0.0, 0.12);
      this.clank(null, vol * 0.25, t);
    } else { filt = this._filter('bandpass', 1300 + Math.random() * 700, 0.9); this._env(g, t, 0.003, vol, 0.0, 0.08); }
    const o = this._osc('sine', 120), og = this._gain(0);
    o.frequency.exponentialRampToValueAtTime(55, t + 0.08);
    this._env(og, t, 0.003, vol * 0.6, 0, 0.08);
    n.connect(filt); filt.connect(g); o.connect(og); og.connect(g);
    this._route(g, null, surface === 'store' ? 0.1 : 0.28);
    this._play([n, o], t, 0.25);
  }
  ladderRung() { this.clank(null, 0.14); this.footstep('walk', 'metal'); }
  breath(vol = 0.2) {
    if (!this.ctx) return;
    const t = this.ctx.currentTime + 0.01, n = this._src(), b = this._filter('bandpass', 900, 0.8), g = this._gain(0);
    this._env(g, t, 0.12, vol, 0.12, 0.3);
    n.connect(b); b.connect(g); this._route(g, null, 0.05); this._play([n], t, 0.7);
  }
  heartbeat(dt, danger) {
    if (!this.ctx || danger < 0.12) { this.hbT = 0; return; }
    this.hbT -= dt;
    if (this.hbT > 0) return;
    const bpm = 62 + 95 * danger;
    this.hbT = 60 / bpm;
    const t = this.ctx.currentTime + 0.01;
    for (const [d, v] of [[0, 1], [0.17, 0.65]]) {
      const o = this._osc('sine', 52), g = this._gain(0), lp = this._filter('lowpass', 120);
      o.frequency.setValueAtTime(60, t + d); o.frequency.exponentialRampToValueAtTime(38, t + d + 0.12);
      this._env(g, t + d, 0.01, 0.55 * danger * v, 0.02, 0.12);
      o.connect(lp); lp.connect(g); g.connect(this.master); this._play([o], t + d, 0.2);
    }
  }
  blip(up = true) {
    if (!this.ctx) return;
    const t = this.ctx.currentTime + 0.01, o = this._osc('sine', up ? 660 : 440), g = this._gain(0);
    o.frequency.exponentialRampToValueAtTime(up ? 1100 : 300, t + 0.12);
    this._env(g, t, 0.005, 0.12, 0.03, 0.12); o.connect(g); g.connect(this.master); this._play([o], t, 0.2);
  }
  ding(pos) {
    if (!this.ctx) return;
    const t = this.ctx.currentTime + 0.01;
    for (const [f, d] of [[1318, 0], [1046, 0.35]]) {
      const o = this._osc('sine', f), g = this._gain(0);
      this._env(g, t + d, 0.004, 0.35, 0.02, 1.2); o.connect(g); this._route(g, pos, 0.9); this._play([o], t + d, 1.4);
    }
  }
  chime(pos) { // PA announcement chime + garbled voice
    if (!this.ctx) return;
    const t = this.ctx.currentTime + 0.02;
    [784, 988, 1175, 1568].forEach((f, i) => {
      const o = this._osc('triangle', f), g = this._gain(0);
      this._env(g, t + i * 0.32, 0.01, 0.5, 0.05, 0.9); o.connect(g); this._route(g, pos, 1.0); this._play([o], t + i * 0.32, 1.1);
    });
    const vt = t + 1.6, dur = 3.5;
    const o = this._osc('sawtooth', 140), f1 = this._filter('bandpass', 800, 4), g = this._gain(0), lfo = this._osc('sine', 4.5), lg = this._gain(250);
    lfo.connect(lg); lg.connect(f1.frequency);
    const am = this._gain(0.5), al = this._osc('square', 6), ag = this._gain(0.5); al.connect(ag); ag.connect(am.gain);
    this._env(g, vt, 0.05, 0.6, dur - 0.3, 0.2);
    o.connect(f1); f1.connect(am); am.connect(g); this._route(g, pos, 1.0); this._play([o, lfo, al], vt, dur);
  }
  hum(pos, dur = 3) { // elevator motor
    if (!this.ctx) return;
    const t = this.ctx.currentTime + 0.01;
    const o = this._osc('sawtooth', 70), lp = this._filter('lowpass', 300), g = this._gain(0);
    this._env(g, t, 0.4, 0.22, dur - 0.8, 0.4); o.connect(lp); lp.connect(g); this._route(g, pos, 0.3); this._play([o], t, dur);
  }
  powerUp() {
    if (!this.ctx) return;
    const t = this.ctx.currentTime + 0.01;
    const o = this._osc('sawtooth', 40), lp = this._filter('lowpass', 200, 4), g = this._gain(0);
    o.frequency.exponentialRampToValueAtTime(120, t + 2.5); lp.frequency.exponentialRampToValueAtTime(1500, t + 2.5);
    this._env(g, t, 1.5, 0.35, 1.0, 1.5); o.connect(lp); lp.connect(g); this._route(g, null, 0.6); this._play([o], t, 4.2);
    for (let i = 0; i < 6; i++) this.clank(null, 0.25, t + 0.3 + i * 0.35);
  }
  flare(pos) {
    if (!this.ctx) return;
    const t = this.ctx.currentTime + 0.01;
    const n = this._src(), hp = this._filter('highpass', 900), g = this._gain(0);
    this._env(g, t, 0.01, 0.9, 0.05, 0.6); n.connect(hp); hp.connect(g); this._route(g, pos, 0.5); this._play([n], t, 0.8);
    const n2 = this._src(), bp = this._filter('bandpass', 3000, 0.5), g2 = this._gain(0);
    this._env(g2, t + 0.2, 0.2, 0.12, 4, 2); n2.connect(bp); bp.connect(g2); this._route(g2, pos, 0.2); this._play([n2], t + 0.2, 6.5);
  }

  // Helicopter: returns a handle whose volume/position can be updated.
  helicopter() {
    if (!this.ctx) return null;
    const n = this._src(), lp = this._filter('lowpass', 500), am = this._gain(0.3), lfo = this._osc('sine', 15), lg = this._gain(0.7);
    lfo.connect(lg); lg.connect(am.gain);
    const g = this._gain(0);
    const p = this.ctx.createPanner(); p.panningModel = 'HRTF'; p.distanceModel = 'inverse'; p.refDistance = 15; p.rolloffFactor = 1;
    n.connect(lp); lp.connect(am); am.connect(g); g.connect(p); p.connect(this.master);
    n.start(); lfo.start();
    return { setPos: (pos) => this._setPos(p, pos), setVol: (v) => g.gain.setTargetAtTime(v, this.ctx.currentTime, 0.3), stop: () => { n.stop(); lfo.stop(); } };
  }

  // ---------- ambience: room tone, HVAC hum, distant creaks and drips
  _ambience() {
    const ctx = this.ctx;
    const b = ctx.createBuffer(1, ctx.sampleRate * 4, ctx.sampleRate), d = b.getChannelData(0);
    let last = 0;
    for (let i = 0; i < d.length; i++) { last = (last + 0.02 * (Math.random() * 2 - 1)) / 1.02; d[i] = last * 3.5; }
    const s = ctx.createBufferSource(); s.buffer = b; s.loop = true;
    const lp = this._filter('lowpass', 220), g = this._gain(0.09);
    s.connect(lp); lp.connect(g); g.connect(this.master); s.start();
    const h = this._osc('sine', 50), hg = this._gain(0.012); h.connect(hg); hg.connect(this.master); h.start();
    const h2 = this._osc('sine', 100), hg2 = this._gain(0.005); h2.connect(hg2); hg2.connect(this.master); h2.start();
    this.ambGain = g;
  }
  creak(pos) {
    if (!this.ctx) return;
    const t = this.ctx.currentTime + 0.02, dur = 0.6 + Math.random() * 0.8;
    const o = this._osc('sawtooth', 120 + Math.random() * 120), lfo = this._osc('sine', 5 + Math.random() * 6), lg = this._gain(25);
    lfo.connect(lg); lg.connect(o.frequency);
    const bp = this._filter('bandpass', 900 + Math.random() * 600, 9), g = this._gain(0);
    this._env(g, t, 0.1, 0.22, dur - 0.3, 0.2);
    o.connect(bp); bp.connect(g); this._route(g, pos, 0.9); this._play([o, lfo], t, dur);
  }
  drip(pos) {
    if (!this.ctx) return;
    const t = this.ctx.currentTime + 0.02, o = this._osc('sine', 1700), g = this._gain(0);
    o.frequency.exponentialRampToValueAtTime(650, t + 0.07);
    this._env(g, t, 0.002, 0.18, 0, 0.12); o.connect(g); this._route(g, pos, 0.9); this._play([o], t, 0.2);
  }
}
