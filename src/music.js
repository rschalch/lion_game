// Adaptive score from real recordings (Kevin MacLeod, incompetech.com, CC BY 4.0, see audio/CREDITS.md).
// Three looping layers stream in parallel and crossfade by game state:
//  - dread:   "Lost Frontier", slow, eerie flute-tone violins (exploring in the dark)
//  - tension: "Unseen Horrors", strings, brass and percussion (the lion is close or stalking)
//  - chase:   "Volatile Reaction", full orchestra in 7/4 (it's charging)
// Plus a stinger (the hit from "Hush") when the lion spots you.
const TRACKS = { dread: 'audio/music/dread.mp3', tension: 'audio/music/tension.mp3', chase: 'audio/music/chase.mp3' };
const LEVEL = { dread: 0.55, tension: 0.7, chase: 0.75 };

export class Music {
  constructor(audio) {
    this.a = audio; this.started = false;
    this.target = { dread: 0.7, tension: 0, chase: 0 };
    this.layers = {}; this.chaseQuietT = 99;
  }
  start() {
    if (this.started || !this.a.ctx) return;
    this.started = true;
    const ctx = (this.ctx = this.a.ctx);
    // music bypasses the 3D mix but goes through the master compressor
    this.bus = ctx.createGain(); this.bus.gain.value = 0.8; this.bus.connect(this.a.out);
    for (const [name, url] of Object.entries(TRACKS)) {
      const el = new Audio(url); el.loop = true; el.preload = 'auto'; el.crossOrigin = 'anonymous';
      const src = ctx.createMediaElementSource(el), g = ctx.createGain(); g.gain.value = 0;
      src.connect(g); g.connect(this.bus);
      // start each layer at a different point so the loop seams never line up
      el.addEventListener('loadedmetadata', () => { if (name !== 'chase') el.currentTime = Math.random() * el.duration * 0.5; }, { once: true });
      el.play().catch(() => {});
      this.layers[name] = { el, g };
    }
    fetch('audio/music/sting.mp3').then((r) => r.arrayBuffer()).then((b) => ctx.decodeAudioData(b)).then((buf) => { this.sting = buf; }).catch(() => {});
    this.timer = setInterval(() => this.update(), 100);
  }
  set(state) { Object.assign(this.target, state); }
  update() {
    if (!this.started) return;
    const t = this.ctx.currentTime;
    for (const [name, L] of Object.entries(this.layers)) {
      const v = Math.min(1, this.target[name] || 0) * LEVEL[name];
      const tc = name === 'chase' ? (v > 0.3 ? 0.25 : 1.6) : name === 'tension' ? 1.0 : 2.0;
      L.g.gain.setTargetAtTime(v, t, tc);
    }
    // the chase cue restarts from its opening hit if it has been silent for a while
    const ch = this.layers.chase;
    if (this.target.chase > 0.3) {
      if (this.chaseQuietT > 20 && ch) { ch.el.currentTime = 0; }
      this.chaseQuietT = 0;
    } else this.chaseQuietT += 0.1;
    // keep the elements playing (some browsers pause media when the tab was hidden)
    for (const L of Object.values(this.layers)) if (L.el.paused && this.ctx.state === 'running') L.el.play().catch(() => {});
  }
  stinger(kind = 'spotted') {
    if (!this.started || !this.sting || kind === 'good') return;
    const s = this.ctx.createBufferSource(), g = this.ctx.createGain();
    s.buffer = this.sting; g.gain.value = 0.9;
    s.connect(g); g.connect(this.bus); s.start();
  }
}
