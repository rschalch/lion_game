import * as THREE from 'three';

function makeCanvas(w, h) {
  const c = document.createElement('canvas');
  c.width = w; c.height = h;
  return [c, c.getContext('2d')];
}
function toTexture(c, { repeat = true, srgb = true } = {}) {
  const t = new THREE.CanvasTexture(c);
  if (srgb) t.colorSpace = THREE.SRGBColorSpace;
  t.wrapS = t.wrapT = repeat ? THREE.RepeatWrapping : THREE.ClampToEdgeWrapping;
  t.anisotropy = 8;
  return t;
}

// 4m x 4m patch of polished stone tiles (2x2 tiles of 2m).
export function floorTexture(tint = [150, 146, 140]) {
  const [c, g] = makeCanvas(512, 512);
  for (let ty = 0; ty < 2; ty++) for (let tx = 0; tx < 2; tx++) {
    const v0 = Math.floor(Math.random() * 16), [r0, g0, b0] = tint;
    const b = r0 + v0;
    g.fillStyle = `rgb(${r0 + v0},${g0 + v0},${b0 + v0})`;
    g.fillRect(tx * 256, ty * 256, 256, 256);
    for (let i = 0; i < 1400; i++) {
      const v = Math.floor(Math.random() * 50 - 25);
      g.fillStyle = `rgba(${r0 + v0 + v},${g0 + v0 + v},${b0 + v0 + v},0.35)`;
      g.fillRect(tx * 256 + Math.random() * 256, ty * 256 + Math.random() * 256, 1 + Math.random() * 4, 1 + Math.random() * 2);
    }
  }
  g.fillStyle = '#4a4741';
  for (let k = 0; k <= 2; k++) { g.fillRect(k * 256 - 2, 0, 4, 512); g.fillRect(0, k * 256 - 2, 512, 4); }
  return toTexture(c);
}

export function plainNoiseTexture(base, spread = 20, dots = 3000) {
  const [c, g] = makeCanvas(256, 256);
  g.fillStyle = base; g.fillRect(0, 0, 256, 256);
  for (let i = 0; i < dots; i++) {
    const v = Math.random() * spread * 2 - spread;
    g.fillStyle = v > 0 ? `rgba(255,255,255,${v / 255})` : `rgba(0,0,0,${-v / 255})`;
    g.fillRect(Math.random() * 256, Math.random() * 256, 2, 2);
  }
  return toTexture(c);
}

export function shutterTexture() {
  const [c, g] = makeCanvas(256, 256);
  for (let y = 0; y < 256; y += 16) {
    const grd = g.createLinearGradient(0, y, 0, y + 16);
    grd.addColorStop(0, '#9a9ea4'); grd.addColorStop(0.5, '#7d8187');
    grd.addColorStop(0.9, '#4d5055'); grd.addColorStop(1, '#2b2d30');
    g.fillStyle = grd; g.fillRect(0, y, 256, 16);
  }
  for (let i = 0; i < 300; i++) {
    g.fillStyle = `rgba(30,25,20,${Math.random() * 0.15})`;
    g.fillRect(Math.random() * 256, Math.random() * 256, Math.random() * 3, Math.random() * 30);
  }
  const t = toTexture(c); t.repeat.set(3, 1); return t;
}

export function stepsTexture() {
  const [c, g] = makeCanvas(64, 256);
  g.fillStyle = '#2a2c30'; g.fillRect(0, 0, 64, 256);
  g.fillStyle = '#4d5157';
  for (let y = 0; y < 256; y += 8) g.fillRect(0, y, 64, 3);
  g.fillStyle = '#b8a028'; g.fillRect(0, 0, 4, 256); g.fillRect(60, 0, 4, 256);
  const t = toTexture(c); t.repeat.set(1, 3); return t;
}

export function signTexture(text, { fg = '#fff', bg = '#111', glow = null, size = 92 } = {}) {
  const [c, g] = makeCanvas(768, 108);
  g.fillStyle = bg; g.fillRect(0, 0, 768, 108);
  g.font = `700 ${Math.round(size * 0.75)}px "Oswald", "Helvetica Neue", Arial, sans-serif`;
  g.textAlign = 'center'; g.textBaseline = 'middle';
  if (glow) { g.shadowColor = glow; g.shadowBlur = 20; }
  g.fillStyle = fg; g.fillText(text, 384, 57, 720);
  return toTexture(c, { repeat: false });
}

let _glow = null;
export function glowTexture() {
  if (_glow) return _glow;
  const [c, g] = makeCanvas(128, 128);
  const grd = g.createRadialGradient(64, 64, 0, 64, 64, 64);
  grd.addColorStop(0, 'rgba(255,255,255,1)');
  grd.addColorStop(0.22, 'rgba(255,255,255,0.45)');
  grd.addColorStop(1, 'rgba(255,255,255,0)');
  g.fillStyle = grd; g.fillRect(0, 0, 128, 128);
  _glow = toTexture(c, { repeat: false });
  return _glow;
}

// Night sky + city skyline seen through the end windows.
export function windowTexture(moon) {
  const [c, g] = makeCanvas(512, 256);
  const grd = g.createLinearGradient(0, 0, 0, 256);
  grd.addColorStop(0, '#050a18'); grd.addColorStop(0.7, '#16264a'); grd.addColorStop(1, '#2c3f6b');
  g.fillStyle = grd; g.fillRect(0, 0, 512, 256);
  for (let i = 0; i < 140; i++) {
    g.fillStyle = `rgba(255,255,255,${Math.random() * 0.8})`;
    g.fillRect(Math.random() * 512, Math.random() * 150, 1.3, 1.3);
  }
  if (moon) {
    const mg = g.createRadialGradient(380, 62, 0, 380, 62, 70);
    mg.addColorStop(0, 'rgba(210,225,255,0.5)'); mg.addColorStop(1, 'rgba(210,225,255,0)');
    g.fillStyle = mg; g.fillRect(300, 0, 160, 140);
    g.fillStyle = '#e9eefc'; g.beginPath(); g.arc(380, 62, 20, 0, Math.PI * 2); g.fill();
    g.fillStyle = 'rgba(160,170,200,0.4)'; g.beginPath(); g.arc(374, 56, 5, 0, Math.PI * 2); g.fill();
  }
  let x = 0;
  while (x < 512) {
    const w = 20 + Math.random() * 50, h = 30 + Math.random() * 90;
    g.fillStyle = '#03050b'; g.fillRect(x, 256 - h, w, h);
    for (let wy = 256 - h + 6; wy < 250; wy += 10)
      for (let wx = x + 4; wx < x + w - 4; wx += 8)
        if (Math.random() < 0.08) { g.fillStyle = 'rgba(255,200,120,0.6)'; g.fillRect(wx, wy, 3, 4); }
    x += w + 2;
  }
  return toTexture(c, { repeat: false });
}

export function helipadTexture() {
  const [c, g] = makeCanvas(512, 512);
  g.fillStyle = '#26282c'; g.fillRect(0, 0, 512, 512);
  g.strokeStyle = '#d9d2b0'; g.lineWidth = 18;
  g.beginPath(); g.arc(256, 256, 220, 0, Math.PI * 2); g.stroke();
  g.fillStyle = '#d9d2b0'; g.font = '900 300px Arial'; g.textAlign = 'center'; g.textBaseline = 'middle';
  g.fillText('H', 256, 270);
  return toTexture(c, { repeat: false });
}

export function screenTexture() {
  const [c, g] = makeCanvas(256, 160);
  g.fillStyle = '#04121c'; g.fillRect(0, 0, 256, 160);
  g.strokeStyle = 'rgba(80,190,255,0.5)'; g.lineWidth = 2;
  for (let i = 0; i < 4; i++) g.strokeRect(6 + (i % 2) * 124, 6 + Math.floor(i / 2) * 76, 118, 70);
  g.fillStyle = 'rgba(120,220,255,0.7)'; g.font = '12px monospace';
  g.fillText('CAM 0' + 1, 12, 22); g.fillText('CAM 07', 136, 22); g.fillText('CAM 12', 12, 98); g.fillText('NO SIGNAL', 150, 120);
  return toTexture(c, { repeat: false });
}

export function exitTexture() {
  const [c, g] = makeCanvas(256, 96);
  g.fillStyle = '#063a18'; g.fillRect(0, 0, 256, 96);
  g.fillStyle = '#7dffaa'; g.font = '700 64px Arial'; g.textAlign = 'center'; g.textBaseline = 'middle';
  g.fillText('EXIT', 128, 52);
  return toTexture(c, { repeat: false });
}

// Polished marble for the plaza and courts: large slabs with soft veins and a darker inlay border.
export function marbleTexture(tint = [210, 204, 194]) {
  const [c, g] = makeCanvas(1024, 1024);
  const [r0, g0, b0] = tint;
  for (let ty = 0; ty < 2; ty++) for (let tx = 0; tx < 2; tx++) {
    const v = Math.floor(Math.random() * 14 - 7);
    g.fillStyle = `rgb(${r0 + v},${g0 + v},${b0 + v})`; g.fillRect(tx * 512, ty * 512, 512, 512);
    // veins
    for (let k = 0; k < 7; k++) {
      g.strokeStyle = `rgba(${r0 - 70},${g0 - 70},${b0 - 60},${0.08 + Math.random() * 0.12})`;
      g.lineWidth = 0.6 + Math.random() * 2.2;
      g.beginPath();
      let x = tx * 512 + Math.random() * 512, y = ty * 512;
      g.moveTo(x, y);
      for (let s = 0; s < 18; s++) { x += (Math.random() - 0.45) * 50; y += 512 / 18; g.lineTo(x, y); }
      g.stroke();
    }
    for (let i = 0; i < 2500; i++) {
      const d = Math.floor(Math.random() * 30 - 15);
      g.fillStyle = `rgba(${r0 + d},${g0 + d},${b0 + d},0.25)`;
      g.fillRect(tx * 512 + Math.random() * 512, ty * 512 + Math.random() * 512, 2, 2);
    }
  }
  g.fillStyle = 'rgba(40,36,32,0.85)';
  for (let k = 0; k <= 2; k++) { g.fillRect(k * 512 - 3, 0, 6, 1024); g.fillRect(0, k * 512 - 3, 1024, 6); }
  g.fillStyle = 'rgba(120,90,60,0.6)'; // brass inlay
  for (let k = 0; k <= 2; k++) { g.fillRect(k * 512 - 1, 0, 2, 1024); g.fillRect(0, k * 512 - 1, 1024, 2); }
  return toTexture(c);
}

// Rippled water normal-ish texture (used as a colour + roughness pattern; offset is animated).
export function waterTexture() {
  const [c, g] = makeCanvas(256, 256);
  g.fillStyle = '#0d2a3a'; g.fillRect(0, 0, 256, 256);
  for (let i = 0; i < 260; i++) {
    const x = Math.random() * 256, y = Math.random() * 256, r = 6 + Math.random() * 26;
    g.strokeStyle = `rgba(140,200,230,${0.04 + Math.random() * 0.08})`; g.lineWidth = 1 + Math.random() * 1.5;
    g.beginPath(); g.ellipse(x, y, r, r * 0.6, Math.random() * 3, 0, Math.PI * 2); g.stroke();
  }
  return toTexture(c);
}

// Neon sign: glowing tube lettering on a dark backing, with an optional icon. Drawn as bright
// cores with coloured halos, so with bloom it reads as real neon.
const ICONS = {
  cup(g, s) { g.moveTo(-0.5 * s, -0.3 * s); g.lineTo(-0.4 * s, 0.45 * s); g.lineTo(0.35 * s, 0.45 * s); g.lineTo(0.45 * s, -0.3 * s); g.closePath();
    g.moveTo(0.45 * s, -0.15 * s); g.arc(0.55 * s, 0.05 * s, 0.18 * s, -Math.PI / 2, Math.PI / 2);
    g.moveTo(-0.2 * s, -0.5 * s); g.quadraticCurveTo(-0.05 * s, -0.7 * s, -0.2 * s, -0.9 * s); g.moveTo(0.1 * s, -0.5 * s); g.quadraticCurveTo(0.25 * s, -0.7 * s, 0.1 * s, -0.9 * s); },
  glass(g, s) { g.moveTo(-0.55 * s, -0.6 * s); g.lineTo(0.55 * s, -0.6 * s); g.lineTo(0, 0.05 * s); g.closePath(); g.moveTo(0, 0.05 * s); g.lineTo(0, 0.6 * s); g.moveTo(-0.3 * s, 0.6 * s); g.lineTo(0.3 * s, 0.6 * s);
    g.moveTo(0.25 * s, -0.6 * s); g.lineTo(0.55 * s, -0.95 * s); },
  cone(g, s) { g.moveTo(-0.35 * s, -0.1 * s); g.lineTo(0, 0.8 * s); g.lineTo(0.35 * s, -0.1 * s); g.moveTo(0.38 * s, -0.15 * s); g.arc(0, -0.15 * s, 0.38 * s, 0, Math.PI, true); g.moveTo(0.3 * s, -0.5 * s); g.arc(0, -0.5 * s, 0.3 * s, 0, Math.PI, true); },
  star(g, s) { for (let i = 0; i < 11; i++) { const a = -Math.PI / 2 + i * Math.PI / 5, r = (i % 2 ? 0.38 : 0.9) * s; i ? g.lineTo(Math.cos(a) * r, Math.sin(a) * r) : g.moveTo(Math.cos(a) * r, Math.sin(a) * r); } },
  heart(g, s) { g.moveTo(0, 0.7 * s); g.bezierCurveTo(-1.1 * s, -0.1 * s, -0.5 * s, -0.9 * s, 0, -0.35 * s); g.bezierCurveTo(0.5 * s, -0.9 * s, 1.1 * s, -0.1 * s, 0, 0.7 * s); },
  bolt(g, s) { g.moveTo(0.2 * s, -0.9 * s); g.lineTo(-0.35 * s, 0.1 * s); g.lineTo(0.05 * s, 0.1 * s); g.lineTo(-0.2 * s, 0.9 * s); g.lineTo(0.4 * s, -0.2 * s); g.lineTo(0, -0.2 * s); g.closePath(); },
  note(g, s) { g.moveTo(-0.2 * s, 0.5 * s); g.arc(-0.35 * s, 0.5 * s, 0.17 * s, 0, Math.PI * 2); g.moveTo(-0.18 * s, 0.5 * s); g.lineTo(-0.18 * s, -0.7 * s); g.lineTo(0.45 * s, -0.85 * s); g.lineTo(0.45 * s, 0.35 * s); g.moveTo(0.45 * s, 0.35 * s); g.arc(0.3 * s, 0.35 * s, 0.16 * s, 0, Math.PI * 2); },
  fork(g, s) { for (const x of [-0.25, 0, 0.25]) { g.moveTo(x * s, -0.9 * s); g.lineTo(x * s, -0.35 * s); } g.moveTo(-0.25 * s, -0.35 * s); g.quadraticCurveTo(0, -0.1 * s, 0.25 * s, -0.35 * s); g.moveTo(0, -0.2 * s); g.lineTo(0, 0.9 * s); },
  eye(g, s) { g.moveTo(-0.9 * s, 0); g.quadraticCurveTo(0, -0.75 * s, 0.9 * s, 0); g.quadraticCurveTo(0, 0.75 * s, -0.9 * s, 0); g.moveTo(0.28 * s, 0); g.arc(0, 0, 0.28 * s, 0, Math.PI * 2); },
  diamond(g, s) { g.moveTo(-0.7 * s, -0.25 * s); g.lineTo(-0.35 * s, -0.7 * s); g.lineTo(0.35 * s, -0.7 * s); g.lineTo(0.7 * s, -0.25 * s); g.lineTo(0, 0.8 * s); g.closePath(); g.moveTo(-0.7 * s, -0.25 * s); g.lineTo(0.7 * s, -0.25 * s); },
};
export const NEON_FONTS = ['"Pacifico"', '"Yellowtail"', '"Monoton"', '"Tilt Neon"', '"Kaushan Script"', '"Righteous"'];
export function neonSignTexture(text, color, { font = NEON_FONTS[0], icon = null, w = 1024, h = 256, frame = true } = {}) {
  const [c, g] = makeCanvas(w, h);
  g.fillStyle = 'rgba(6,6,10,1)'; g.fillRect(0, 0, w, h);
  const glowPass = (draw) => {
    g.save(); g.shadowColor = color; g.strokeStyle = color; g.fillStyle = color;
    g.shadowBlur = h * 0.18; g.globalAlpha = 0.9; draw(true);
    g.shadowBlur = h * 0.07; draw(true);
    g.restore();
    g.save(); g.shadowColor = '#ffffff'; g.shadowBlur = h * 0.02; g.strokeStyle = '#fff8f0'; g.fillStyle = '#fff8f0'; draw(false); g.restore();
  };
  const iconW = icon ? h * 0.75 : 0;
  let size = Math.round(h * (font.includes('Monoton') ? 0.42 : 0.56));
  g.font = `${size}px ${font}, "Oswald", sans-serif`;
  while (g.measureText(text).width > w - iconW - h * 0.4 && size > 12) { size -= 2; g.font = `${size}px ${font}, "Oswald", sans-serif`; }
  const tw = g.measureText(text).width, total = tw + iconW, x0 = (w - total) / 2;
  g.textAlign = 'left'; g.textBaseline = 'middle';
  if (frame) {
    glowPass((halo) => { g.lineWidth = halo ? h * 0.03 : h * 0.012; const p = h * 0.08; g.beginPath(); g.roundRect(p, p, w - 2 * p, h - 2 * p, h * 0.12); g.stroke(); });
  }
  if (icon && ICONS[icon]) {
    glowPass((halo) => { g.lineWidth = halo ? h * 0.045 : h * 0.018; g.lineJoin = g.lineCap = 'round'; g.save(); g.translate(x0 + iconW * 0.45, h / 2); g.beginPath(); ICONS[icon](g, h * 0.28); g.stroke(); g.restore(); });
  }
  glowPass((halo) => {
    g.lineWidth = halo ? Math.max(3, size * 0.09) : Math.max(1.5, size * 0.035); g.lineJoin = 'round';
    g.strokeText(text, x0 + iconW, h * 0.54);
    if (!halo) { g.globalAlpha = 0.85; g.fillText(text, x0 + iconW, h * 0.54); }
  });
  return toTexture(c, { repeat: false });
}

// Plain (unlit) store names share one atlas canvas per floor to keep textures and draw calls down.
export class SignAtlas {
  constructor(cols = 4, rows = 32, cw = 512, ch = 64) {
    [this.c, this.g] = makeCanvas(cols * cw, rows * ch);
    this.cols = cols; this.rows = rows; this.cw = cw; this.ch = ch; this.n = 0;
    this.g.fillStyle = '#18181a'; this.g.fillRect(0, 0, this.c.width, this.c.height);
    this.tex = toTexture(this.c, { repeat: false });
  }
  add(text) {
    const i = this.n++ % (this.cols * this.rows), cx = (i % this.cols) * this.cw, cy = Math.floor(i / this.cols) * this.ch;
    const g = this.g;
    g.fillStyle = '#18181a'; g.fillRect(cx, cy, this.cw, this.ch);
    g.font = `600 ${Math.round(this.ch * 0.62)}px "Oswald", "Helvetica Neue", Arial, sans-serif`;
    g.textAlign = 'center'; g.textBaseline = 'middle'; g.fillStyle = '#cfc6b4';
    g.fillText(text, cx + this.cw / 2, cy + this.ch * 0.54, this.cw - 24);
    this.tex.needsUpdate = true;
    const W = this.c.width, Hh = this.c.height;
    return { u0: cx / W, u1: (cx + this.cw) / W, v0: 1 - (cy + this.ch) / Hh, v1: 1 - cy / Hh };
  }
}

// ---- the city -----------------------------------------------------------------------------------
// Building facade: one tile = 8 x 8 window bays (each 3 m wide, 3.5 m tall). Returns a colour map
// and an emissive map (the lit windows). kind 0: glass office, 1: brick flats, 2: concrete offices.
export function facadeTextures(kind, seed = 1) {
  let s = seed * 9301 + 49297;
  const rnd = () => { s = (s * 9301 + 49297) % 233280; return s / 233280; };
  const S = 512, N = 8, cw = S / N, rh = S / N;
  const [c, g] = makeCanvas(S, S), [e, ge] = makeCanvas(S, S);
  const base = ['#20262e', '#4a2c24', '#55534e'][kind];
  g.fillStyle = base; g.fillRect(0, 0, S, S);
  for (let i = 0; i < 2500; i++) {
    const v = rnd() * 30 - 15;
    g.fillStyle = v > 0 ? `rgba(255,255,255,${v / 255})` : `rgba(0,0,0,${-v / 255})`;
    g.fillRect(rnd() * S, rnd() * S, 2, 2);
  }
  if (kind === 1) { // brick courses
    g.fillStyle = 'rgba(0,0,0,0.18)';
    for (let y = 0; y < S; y += 4) g.fillRect(0, y, S, 1);
  }
  ge.fillStyle = '#000'; ge.fillRect(0, 0, S, S);
  const warm = ['#ffd9a0', '#ffc37a', '#ffe7c4', '#ffb35c'], cool = ['#cfe4ff', '#a9c8ff', '#e8f0ff'];
  const pLit = [0.18, 0.3, 0.14][kind];
  for (let r = 0; r < N; r++) {
    // a whole floor of an office left lit now and then
    const floorLit = kind !== 1 && rnd() < 0.08;
    for (let k = 0; k < N; k++) {
      let x, y, w, h;
      if (kind === 0) { x = k * cw + 3; y = r * rh + 6; w = cw - 6; h = rh - 12; }
      else if (kind === 1) { x = k * cw + 18; y = r * rh + 14; w = cw - 36; h = rh - 26; }
      else { x = k * cw; y = r * rh + 18; w = cw; h = rh - 34; }
      g.fillStyle = kind === 0 ? '#0d1520' : '#10141a'; g.fillRect(x, y, w, h);
      if (kind === 0) { g.fillStyle = 'rgba(120,150,190,0.12)'; g.fillRect(x, y, w, h * 0.4); }
      const lit = floorLit ? rnd() < 0.8 : rnd() < pLit;
      if (lit) {
        const col = kind === 1 ? warm[Math.floor(rnd() * warm.length)] : (rnd() < 0.6 ? cool : warm)[Math.floor(rnd() * 3)];
        const dim = 0.35 + rnd() * 0.65;
        ge.globalAlpha = dim; ge.fillStyle = col; ge.fillRect(x + 1, y + 1, w - 2, h - 2);
        g.globalAlpha = 0.5 * dim; g.fillStyle = col; g.fillRect(x + 1, y + 1, w - 2, h - 2);
        if (rnd() < 0.5) { // blinds or curtains
          const bh = h * (0.2 + rnd() * 0.6);
          ge.globalAlpha = 1; ge.fillStyle = 'rgba(0,0,0,0.65)'; ge.fillRect(x + 1, y + 1, w - 2, bh);
          if (kind !== 1) { ge.fillStyle = 'rgba(0,0,0,0.5)'; for (let yy = y + 3; yy < y + bh; yy += 4) ge.fillRect(x + 1, yy, w - 2, 1); }
        }
        if (kind === 1 && rnd() < 0.4) { ge.globalAlpha = 1; ge.fillStyle = 'rgba(0,0,0,0.55)'; ge.fillRect(x + 1, y + 1, w * 0.3, h - 2); ge.fillRect(x + w * 0.7, y + 1, w * 0.3 - 1, h - 2); }
        ge.globalAlpha = 1; g.globalAlpha = 1;
      }
      if (kind === 1) { g.fillStyle = '#8a7a6a'; g.fillRect(x - 3, y + h, w + 6, 4); g.fillStyle = '#3a2a24'; g.fillRect(x + w / 2 - 1, y, 2, h); }
      if (kind === 0) { g.fillStyle = '#3a434e'; g.fillRect(k * cw, r * rh, 3, rh); g.fillRect(k * cw, r * rh, cw, 6); }
      if (kind === 2) { g.fillStyle = '#2a2c30'; g.fillRect(k * cw, y, 2, h); }
    }
  }
  const map = toTexture(c), em = toTexture(e);
  return { map, emissiveMap: em };
}
// Ground floor shopfronts: one tile = 4 shops of 6 m, 4.5 m tall: shutters, dark windows, a few lit.
export function shopfrontTextures(seed = 3) {
  let s = seed * 7919 + 13;
  const rnd = () => { s = (s * 9301 + 49297) % 233280; return s / 233280; };
  const W = 1024, Hh = 192, sw = W / 4;
  const [c, g] = makeCanvas(W, Hh), [e, ge] = makeCanvas(W, Hh);
  g.fillStyle = '#2a2826'; g.fillRect(0, 0, W, Hh); ge.fillStyle = '#000'; ge.fillRect(0, 0, W, Hh);
  const NAMES = ['PHARMACY', 'DELI', 'LAUNDRY', 'BAR', 'BAKERY', 'NAILS', 'PIZZA', 'OPTICIAN', 'BOOKS', 'FLORIST', 'BANK', 'NEWS', 'DINER', 'HOTEL', 'GYM', 'SHOES', 'TAILOR', 'CAFÉ', 'LIQUOR', '24/7 MARKET', 'KEYS', 'TATTOO', 'RAMEN', 'TAXI'];
  for (let i = 0; i < 4; i++) {
    const x0 = i * sw, r = rnd();
    g.fillStyle = '#1a1a1c'; g.fillRect(x0, 0, sw, 34); // fascia
    const name = NAMES[Math.floor(rnd() * NAMES.length)], lit = r < 0.22, neon = r >= 0.22 && r < 0.42;
    g.font = 'bold 22px sans-serif'; g.textAlign = 'center'; g.textBaseline = 'middle';
    g.fillStyle = '#9a948a'; g.fillText(name, x0 + sw / 2, 17);
    if (lit || neon) {
      const col = ['#ff4fa8', '#4fe0ff', '#ffd27a', '#9cff8a', '#ff6a3d'][Math.floor(rnd() * 5)];
      ge.font = 'bold 22px sans-serif'; ge.textAlign = 'center'; ge.textBaseline = 'middle';
      ge.shadowColor = col; ge.shadowBlur = 10; ge.fillStyle = col; ge.fillText(name, x0 + sw / 2, 17); ge.shadowBlur = 0;
    }
    if (r > 0.55) { // rolled-down shutter
      for (let y = 40; y < Hh - 4; y += 6) { g.fillStyle = y % 12 ? '#5c5e62' : '#46484c'; g.fillRect(x0 + 8, y, sw - 16, 6); }
      if (rnd() < 0.5) { g.fillStyle = 'rgba(200,60,60,0.35)'; g.font = 'bold 30px sans-serif'; g.fillText(['CLOSED', 'NO PARKING', '♥', 'TAG'][Math.floor(rnd() * 4)], x0 + sw / 2, 110); }
    } else {
      g.fillStyle = '#0c1016'; g.fillRect(x0 + 8, 40, sw - 16, Hh - 44);
      g.fillStyle = '#30343a'; g.fillRect(x0 + sw * 0.62, 40, 4, Hh - 44); // door frame
      if (lit) {
        const grd = ge.createLinearGradient(0, 40, 0, Hh);
        grd.addColorStop(0, '#7a6a52'); grd.addColorStop(1, '#343c48');
        ge.fillStyle = grd; ge.fillRect(x0 + 10, 42, sw - 20, Hh - 48);
        ge.fillStyle = 'rgba(255,248,230,0.35)'; ge.fillRect(x0 + 10, 42, sw - 20, 8); // ceiling tubes
        ge.fillStyle = 'rgba(0,0,0,0.5)'; // shelves inside
        for (let y = 70; y < Hh - 10; y += 26) ge.fillRect(x0 + 16, y, sw * 0.5, 5);
      } else if (rnd() < 0.5) { // a night light at the back
        ge.fillStyle = 'rgba(120,140,170,0.25)'; ge.fillRect(x0 + 30, 60, 40, 30);
      }
    }
    g.fillStyle = '#3a3a3c'; g.fillRect(x0, 0, 6, Hh); // pilaster
  }
  return { map: toTexture(c), emissiveMap: toTexture(e) };
}
export function asphaltTexture() {
  const [c, g] = makeCanvas(512, 512);
  g.fillStyle = '#2a2b2d'; g.fillRect(0, 0, 512, 512);
  for (let i = 0; i < 14000; i++) {
    const v = Math.random() * 40 - 20;
    g.fillStyle = v > 0 ? `rgba(255,255,255,${v / 300})` : `rgba(0,0,0,${-v / 200})`;
    g.fillRect(Math.random() * 512, Math.random() * 512, 1 + Math.random() * 2, 1 + Math.random() * 2);
  }
  for (let i = 0; i < 6; i++) { // cracks and patches
    g.strokeStyle = 'rgba(0,0,0,0.35)'; g.lineWidth = 1;
    g.beginPath(); let x = Math.random() * 512, y = Math.random() * 512; g.moveTo(x, y);
    for (let k = 0; k < 8; k++) { x += Math.random() * 30 - 15; y += Math.random() * 30 - 15; g.lineTo(x, y); }
    g.stroke();
    g.fillStyle = 'rgba(0,0,0,0.12)'; g.fillRect(Math.random() * 450, Math.random() * 450, 30 + Math.random() * 60, 20 + Math.random() * 40);
  }
  return toTexture(c);
}
// sidewalk: 1.5 m concrete flags (tile = 6 m)
export function pavingTexture() {
  const [c, g] = makeCanvas(256, 256);
  g.fillStyle = '#6e6c68'; g.fillRect(0, 0, 256, 256);
  for (let ty = 0; ty < 4; ty++) for (let tx = 0; tx < 4; tx++) {
    const v = Math.floor(Math.random() * 14 - 7);
    g.fillStyle = `rgb(${110 + v},${108 + v},${104 + v})`; g.fillRect(tx * 64 + 1, ty * 64 + 1, 62, 62);
    for (let i = 0; i < 60; i++) { g.fillStyle = `rgba(0,0,0,${Math.random() * 0.12})`; g.fillRect(tx * 64 + Math.random() * 62, ty * 64 + Math.random() * 62, 2, 2); }
  }
  return toTexture(c);
}
export function grassTexture() {
  const [c, g] = makeCanvas(256, 256);
  g.fillStyle = '#2f4626'; g.fillRect(0, 0, 256, 256);
  for (let i = 0; i < 6000; i++) {
    g.fillStyle = Math.random() < 0.5 ? 'rgba(80,115,55,0.5)' : 'rgba(18,32,14,0.5)';
    g.fillRect(Math.random() * 256, Math.random() * 256, 1, 2 + Math.random() * 3);
  }
  return toTexture(c);
}
