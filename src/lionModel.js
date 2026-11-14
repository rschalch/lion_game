// Procedural male lion: sculpted body, strand mane, fangs, claws, broken collar chain.
// Facing +z, feet on y=0. Returns the joints the AI animates.
import * as THREE from 'three';
import { mergeGeometries } from 'three/addons/utils/BufferGeometryUtils.js';
import { glowTexture } from './textures.js';
import { mulberry32 } from './util.js';

const rng = mulberry32(7);
const R = (a, b) => a + rng() * (b - a);

function furTexture() {
  const c = document.createElement('canvas'); c.width = c.height = 256;
  const g = c.getContext('2d');
  g.fillStyle = '#d8d0c4'; g.fillRect(0, 0, 256, 256);
  for (let i = 0; i < 5000; i++) {
    const x = Math.random() * 256, y = Math.random() * 256, l = 3 + Math.random() * 7;
    const v = 150 + Math.random() * 105;
    g.strokeStyle = `rgba(${v},${v * 0.95},${v * 0.88},0.55)`; g.lineWidth = 0.6 + Math.random();
    g.beginPath(); g.moveTo(x, y); g.lineTo(x + (Math.random() - 0.5) * 2, y + l); g.stroke();
  }
  const t = new THREE.CanvasTexture(c); t.wrapS = t.wrapT = THREE.RepeatWrapping; t.repeat.set(3, 3);
  t.colorSpace = THREE.SRGBColorSpace;
  return t;
}

// piecewise-linear curve through [u, v] keys
const curve = (keys) => (u) => {
  if (u <= keys[0][0]) return keys[0][1];
  for (let i = 1; i < keys.length; i++) {
    if (u <= keys[i][0]) {
      const [u0, v0] = keys[i - 1], [u1, v1] = keys[i], k = (u - u0) / (u1 - u0);
      const s = k * k * (3 - 2 * k);
      return v0 + (v1 - v0) * s;
    }
  }
  return keys[keys.length - 1][1];
};

// colour each vertex: darker on top, pale belly, optional tint function
function paint(geo, base, belly, back, extra) {
  const p = geo.attributes.position, n = geo.attributes.normal, col = new Float32Array(p.count * 3);
  const c = new THREE.Color(), cb = new THREE.Color(belly), ck = new THREE.Color(back), c0 = new THREE.Color(base);
  for (let i = 0; i < p.count; i++) {
    const ny = n.getY(i);
    c.copy(c0);
    if (ny < 0) c.lerp(cb, Math.min(1, -ny * 1.3)); else c.lerp(ck, ny * 0.6);
    const j = 0.92 + rng() * 0.16; c.multiplyScalar(j);
    if (extra) extra(c, p.getX(i), p.getY(i), p.getZ(i));
    col[i * 3] = c.r; col[i * 3 + 1] = c.g; col[i * 3 + 2] = c.b;
  }
  geo.setAttribute('color', new THREE.BufferAttribute(col, 3));
  return geo;
}

function ellipsoid(rx, ry, rz, w = 20, h = 14) {
  const g = new THREE.SphereGeometry(1, w, h); g.scale(rx, ry, rz); return g;
}

// cone strand from base point along dir
function strand(base, dir, len, r) {
  const g = new THREE.ConeGeometry(r, len, 5, 1);
  g.translate(0, len / 2, 0);
  const q = new THREE.Quaternion().setFromUnitVectors(new THREE.Vector3(0, 1, 0), dir.clone().normalize());
  g.applyQuaternion(q); g.translate(base.x, base.y, base.z);
  return g;
}
function colorAll(geo, color) {
  const n = geo.attributes.position.count, col = new Float32Array(n * 3), c = new THREE.Color(color);
  for (let i = 0; i < n; i++) {
    const y = i / n; // strands: vary a bit
    col[i * 3] = c.r; col[i * 3 + 1] = c.g; col[i * 3 + 2] = c.b;
  }
  geo.setAttribute('color', new THREE.BufferAttribute(col, 3));
  return geo;
}
function prep(geo) { // merge-compatible: non-indexed, position/normal/uv/color
  let g = geo.index ? geo.toNonIndexed() : geo;
  if (!g.attributes.uv) g.setAttribute('uv', new THREE.BufferAttribute(new Float32Array(g.attributes.position.count * 2), 2));
  if (!g.attributes.normal) g.computeVertexNormals();
  for (const k of Object.keys(g.attributes)) if (!['position', 'normal', 'uv', 'color'].includes(k)) g.deleteAttribute(k);
  return g;
}

export function buildLionModel() {
  const fur = furTexture();
  const furMat = new THREE.MeshStandardMaterial({ map: fur, vertexColors: true, roughness: 0.95 });
  const maneMat = new THREE.MeshStandardMaterial({ vertexColors: true, roughness: 1, flatShading: true });
  const dark = new THREE.MeshStandardMaterial({ color: 0x150d09, roughness: 0.7 });
  const mouthMat = new THREE.MeshStandardMaterial({ color: 0x4a0d0d, roughness: 0.6 });
  const tongueMat = new THREE.MeshStandardMaterial({ color: 0x5a181c, roughness: 0.45 });
  const ivory = new THREE.MeshStandardMaterial({ color: 0xe8dcc0, roughness: 0.35 });
  const clawMat = new THREE.MeshStandardMaterial({ color: 0x2a2420, roughness: 0.4 });
  const eyeMat = new THREE.MeshStandardMaterial({ color: 0x4a3008, emissive: 0xb0d040, emissiveIntensity: 0.3, roughness: 0.15 });
  const steel = new THREE.MeshStandardMaterial({ color: 0x5c5f66, metalness: 0.85, roughness: 0.35 });
  const leather = new THREE.MeshStandardMaterial({ color: 0x24170f, roughness: 0.8 });

  const parts = new Map(); // group -> material -> [geos]
  const add = (group, mat, geo) => {
    if (!parts.has(group)) parts.set(group, new Map());
    const m = parts.get(group);
    if (!m.has(mat)) m.set(mat, []);
    m.get(mat).push(prep(geo));
  };
  const TAWNY = 0x86643f, BELLY = 0xb39a74, BACK = 0x5e4429;

  const root = new THREE.Group(); root.scale.setScalar(1.1); // 10% bigger than a real lion: ~3.6 m nose to tail tip
  const torso = new THREE.Group(); torso.position.y = 0.98; root.add(torso);

  // ---- body: sculpted ellipsoid (heavy shoulders, deep chest, tucked waist)
  {
    const L = 0.92;
    const W = curve([[-1, 0.12], [-0.7, 0.28], [-0.15, 0.24], [0.45, 0.33], [0.85, 0.28], [1, 0.12]]);
    const T = curve([[-1, 0.1], [-0.65, 0.3], [-0.1, 0.27], [0.5, 0.37], [0.9, 0.3], [1, 0.1]]);
    const B = curve([[-1, 0.12], [-0.65, 0.3], [-0.15, 0.19], [0.45, 0.46], [0.9, 0.36], [1, 0.1]]);
    const g = new THREE.SphereGeometry(1, 32, 22);
    const p = g.attributes.position;
    for (let i = 0; i < p.count; i++) {
      const x = p.getX(i), y = p.getY(i), z = p.getZ(i);
      let yy = y >= 0 ? y * T(z) : y * B(z);
      // spine ridge + shoulder blades
      if (y > 0.6) yy += 0.025 * Math.max(0, 1 - Math.abs(x) * 6);
      const sb = Math.exp(-((z - 0.5) ** 2) / 0.012) * Math.exp(-((Math.abs(x) - 0.45) ** 2) / 0.03);
      if (y > 0.2) yy += 0.06 * sb;
      p.setXYZ(i, x * W(z), yy, z * L);
    }
    g.computeVertexNormals();
    add(torso, furMat, paint(g, TAWNY, BELLY, BACK));
  }

  // ---- neck + head
  const neck = new THREE.Group(); neck.position.set(0, 0.16, 0.72); torso.add(neck);
  { const g = ellipsoid(0.23, 0.27, 0.36); g.translate(0, 0.07, 0.22); add(neck, furMat, paint(g, TAWNY, BELLY, BACK)); }
  const head = new THREE.Group(); head.position.set(0, 0.16, 0.56); neck.add(head);
  {
    // skull: broad, flat-topped
    const g = new THREE.SphereGeometry(1, 24, 18); const p = g.attributes.position;
    for (let i = 0; i < p.count; i++) {
      let x = p.getX(i), y = p.getY(i), z = p.getZ(i);
      if (y > 0.5) y = 0.5 + (y - 0.5) * 0.5;
      p.setXYZ(i, x * 0.2, y * 0.175, z * 0.25 + (z > 0 ? 0 : z * 0.03));
    }
    g.computeVertexNormals();
    add(head, furMat, paint(g, TAWNY, BELLY, BACK));
    // heavy brow ridges -> permanent frown
    for (const sx of [-1, 1]) {
      const b = ellipsoid(0.08, 0.022, 0.05); b.rotateZ(sx * 0.4); b.rotateX(-0.3); b.translate(sx * 0.085, 0.07, 0.2);
      add(head, furMat, paint(b, BACK, TAWNY, 0x4d3218));
      const ch = ellipsoid(0.05, 0.075, 0.11); ch.translate(sx * 0.12, -0.07, 0.15); // cheeks
      add(head, furMat, paint(ch, TAWNY, BELLY, TAWNY));
    }
    // muzzle with blood stains around the mouth
    const blood = (c, x, y, z) => { if (y < -0.07 && z > 0.25) c.lerp(new THREE.Color(0x3a0806), 0.55 * Math.random() + 0.2); };
    const mz = ellipsoid(0.125, 0.115, 0.15); mz.translate(0, -0.065, 0.26);
    add(head, furMat, paint(mz, 0xb48c5a, BELLY, 0x8a6236, blood));
    for (const sx of [-1, 1]) {
      const wp = ellipsoid(0.055, 0.05, 0.05); wp.translate(sx * 0.045, -0.095, 0.365);
      add(head, furMat, paint(wp, 0xb8a07c, 0xb09878, 0xa88e6a, blood));
    }
    // nose leather + bridge
    const nose = ellipsoid(0.05, 0.028, 0.03); nose.translate(0, -0.03, 0.418);
    add(head, dark, nose);
    const br = ellipsoid(0.05, 0.035, 0.16); br.translate(0, 0.02, 0.31);
    add(head, furMat, paint(br, 0x7a5228, 0x7a5228, 0x6a4420));
    // upper fangs + teeth row
    for (const sx of [-1, 1]) {
      const f = new THREE.ConeGeometry(0.014, 0.085, 6); f.rotateX(Math.PI); f.translate(sx * 0.05, -0.17, 0.37);
      add(head, ivory, f);
      for (let k = 0; k < 3; k++) { const t = new THREE.ConeGeometry(0.008, 0.03, 4); t.rotateX(Math.PI); t.translate(sx * (0.06 + k * 0.012), -0.155, 0.33 - k * 0.04); add(head, ivory, t); }
    }
    const mouth = ellipsoid(0.095, 0.04, 0.14); mouth.translate(0, -0.13, 0.25); add(head, mouthMat, mouth);
    // eye sockets (dark) + whisker dots
    for (const sx of [-1, 1]) {
      const s = ellipsoid(0.04, 0.024, 0.02); s.translate(sx * 0.092, 0.035, 0.212); add(head, dark, s);
      // scar across the left eye
      if (sx < 0) { const sc = new THREE.BoxGeometry(0.012, 0.13, 0.01); sc.rotateZ(0.4); sc.translate(-0.1, 0.04, 0.232); add(head, mouthMat, sc); }
    }
  }
  // ears as separate groups so they can flatten
  const ears = [];
  for (const sx of [-1, 1]) {
    const eg = new THREE.Group(); eg.position.set(sx * 0.13, 0.12, -0.06); head.add(eg);
    const e = new THREE.CylinderGeometry(0.04, 0.04, 0.02, 12, 1, false, -Math.PI / 2, Math.PI);
    e.rotateX(-Math.PI / 2); e.scale(1, sx < 0 ? 0.75 : 1, 1);
    add(eg, furMat, paint(e, 0x3a2614, 0x6a4a2a, 0x24170c));
    ears.push(eg);
  }
  // jaw
  const jaw = new THREE.Group(); jaw.position.set(0, -0.12, 0.1); head.add(jaw);
  {
    const lj = ellipsoid(0.1, 0.045, 0.17); lj.translate(0, -0.03, 0.15);
    add(jaw, furMat, paint(lj, 0xcab48e, 0xd8c6a4, 0xb08a5a, (c, x, y, z) => { if (z > 0.15) c.lerp(new THREE.Color(0x3a0806), 0.4); }));
    const tg = ellipsoid(0.055, 0.012, 0.11); tg.translate(0, 0.0, 0.13); add(jaw, tongueMat, tg);
    for (const sx of [-1, 1]) {
      const f = new THREE.ConeGeometry(0.012, 0.065, 6); f.translate(sx * 0.045, 0.03, 0.27); add(jaw, ivory, f);
      for (let k = 0; k < 3; k++) { const t = new THREE.ConeGeometry(0.007, 0.025, 4); t.translate(sx * (0.055 + k * 0.008), 0.02, 0.23 - k * 0.04); add(jaw, ivory, t); }
    }
  }
  // eyes
  for (const sx of [-1, 1]) {
    const g = new THREE.SphereGeometry(0.019, 10, 8); g.scale(1.2, 0.75, 0.6); g.translate(sx * 0.092, 0.035, 0.218); add(head, eyeMat, g);
    const pu = new THREE.SphereGeometry(0.012, 8, 6); pu.scale(0.6, 1, 0.5); pu.translate(sx * 0.092, 0.035, 0.229); add(head, dark, pu);
  }
  const eyeSprites = [];
  const eyeSpriteMat = new THREE.SpriteMaterial({ map: glowTexture(), color: 0xd8ff7a, transparent: true, opacity: 0, depthWrite: false, blending: THREE.AdditiveBlending, fog: false });
  for (const sx of [-1, 1]) {
    const s = new THREE.Sprite(eyeSpriteMat); s.position.set(sx * 0.095, 0.03, 0.26); s.scale.setScalar(0.2); head.add(s); eyeSprites.push(s);
  }

  // ---- mane: hundreds of strands, dark core, shaggy and ragged
  const maneCols = [0x2a170b, 0x3a2210, 0x1a0f08, 0x4a2c14, 0x5c3a1c, 0x231409];
  const maneStrand = (group, base, dir, len, r, tint = null) => {
    const col = tint ?? maneCols[Math.floor(rng() * maneCols.length)];
    add(group, maneMat, colorAll(strand(base, dir, len, r), col));
  };
  const v = (x, y, z) => new THREE.Vector3(x, y, z);
  // solid shaggy mass under the strands so the mane reads as a volume, not spikes
  {
    const g = new THREE.IcosahedronGeometry(1, 4); const p = g.attributes.position;
    for (let i = 0; i < p.count; i++) {
      const x = p.getX(i), y = p.getY(i), z = p.getZ(i);
      const k = 1 + 0.16 * Math.sin(x * 11 + y * 7) * Math.cos(z * 9 - y * 5) + 0.08 * Math.sin(x * 23 + z * 19);
      p.setXYZ(i, x * 0.4 * k, y * 0.43 * k + (y < 0 ? y * 0.08 : 0), z * 0.42 * k);
    }
    g.computeVertexNormals(); g.translate(0, 0.08, 0.2);
    const col = new Float32Array(p.count * 3), c = new THREE.Color();
    for (let i = 0; i < p.count; i++) { c.set(maneCols[Math.floor(rng() * 4)]); col.set([c.r, c.g, c.b], i * 3); }
    g.setAttribute('color', new THREE.BufferAttribute(col, 3));
    add(neck, maneMat, g);
  }
  // layered tufts lying back over the mass (outward + backward + down), dark core, lighter tips
  for (let i = 0; i < 520; i++) {
    const a = rng() * Math.PI * 2, zz = R(-0.12, 0.5);
    const rr = 0.36 + 0.04 * Math.sin(a * 3) - Math.max(0, zz - 0.35) * 0.6;
    const bx = Math.cos(a) * rr, by = 0.08 + Math.sin(a) * rr * 1.08;
    const out = v(Math.cos(a), Math.sin(a), 0);
    const dir = out.multiplyScalar(0.55).add(v(0, -0.3, -1)).add(v(R(-0.2, 0.2), R(-0.2, 0.2), R(-0.1, 0.1)));
    if (Math.sin(a) < -0.4) dir.set(R(-0.2, 0.2), -1, R(-0.4, 0));          // throat/chest fringe hangs
    const len = R(0.14, 0.3) * (Math.sin(a) < -0.4 ? 1.4 : 1);
    maneStrand(neck, v(bx, by, zz), dir, len, R(0.06, 0.095), rng() < 0.25 ? 0x6a4422 : null);
  }
  // ruff framing the face: short, swept back
  for (let i = 0; i < 160; i++) {
    const a = rng() * Math.PI * 2, rr = R(0.2, 0.24);
    const bx = Math.cos(a) * rr * 1.1, by = Math.sin(a) * rr - 0.03;
    if (by < -0.13 && Math.abs(bx) < 0.13) continue; // keep the chin clear
    const dir = v(Math.cos(a) * 0.6, Math.sin(a) * 0.5 - 0.15, -1);
    maneStrand(head, v(bx, by, R(-0.04, 0.06)), dir, R(0.1, 0.2), R(0.045, 0.07), i % 3 === 0 ? 0x7a5028 : null);
  }
  // chest + belly fringe
  for (let i = 0; i < 70; i++) {
    const z = R(0.35, 0.9), x = R(-0.22, 0.22);
    maneStrand(torso, v(x, -0.3 - (z - 0.35) * 0.12, z), v(R(-0.2, 0.2), -1, R(-0.4, 0.1)), R(0.15, 0.32), R(0.04, 0.06));
  }
  for (let i = 0; i < 40; i++) {
    const z = R(-0.5, 0.3), x = R(-0.16, 0.16);
    maneStrand(torso, v(x, -0.2 - (z + 0.5) * 0.05, z), v(R(-0.3, 0.3), -1, -0.3), R(0.08, 0.18), R(0.03, 0.045), 0x5c3a1c);
  }

  // ---- broken collar + dangling chain from the cage
  {
    const collar = new THREE.TorusGeometry(0.27, 0.025, 6, 20); collar.scale(1, 1.15, 1); collar.translate(0, 0.06, 0.25);
    add(neck, leather, collar);
  }
  const chain = new THREE.Group(); chain.position.set(0, -0.24, 0.3); neck.add(chain);
  const chainLinks = [];
  { let par = chain;
    for (let i = 0; i < 6; i++) {
      const lg = new THREE.Group(); lg.position.y = i === 0 ? 0 : -0.07; par.add(lg);
      const l = new THREE.TorusGeometry(0.03, 0.009, 5, 10); l.scale(1, 1.4, 1); if (i % 2) l.rotateY(Math.PI / 2); l.translate(0, -0.035, 0);
      add(lg, steel, l); chainLinks.push(lg); par = lg;
    }
  }

  // ---- legs: shoulder/hip -> elbow/stifle -> wrist/hock -> paw (with claws)
  const limb = (group, a, b, r0, r1, mat = furMat, color = TAWNY) => {
    const d = new THREE.Vector3().subVectors(b, a), len = d.length();
    const g = new THREE.CylinderGeometry(r1, r0, len, 12, 1); g.translate(0, len / 2, 0);
    g.applyQuaternion(new THREE.Quaternion().setFromUnitVectors(v(0, 1, 0), d.normalize()));
    g.translate(a.x, a.y, a.z);
    add(group, mat, paint(g, color, BELLY, BACK));
  };
  const claws = [];
  const paw = (group) => {
    const p = ellipsoid(0.105, 0.06, 0.14); p.translate(0, -0.005, 0.05); add(group, furMat, paint(p, 0x7a5c3a, 0x8a6c48, 0x6a4e30));
    const cg = new THREE.Group(); cg.position.set(0, -0.03, 0.15); group.add(cg);
    for (let k = 0; k < 4; k++) {
      const x = (k - 1.5) * 0.045;
      const toe = ellipsoid(0.026, 0.026, 0.03); toe.translate(x, -0.02, 0.13); add(group, furMat, paint(toe, 0x6e5234, 0x7a5c3a, 0x5e4429));
      const c = new THREE.ConeGeometry(0.01, 0.06, 5); c.rotateX(Math.PI / 2 + 0.6); c.translate(x, -0.015, 0.035); add(cg, clawMat, c);
    }
    cg.scale.setScalar(0.4); claws.push(cg);
  };
  const legs = [];
  for (const sx of [-1, 1]) {
    // front
    const hip = new THREE.Group(); hip.position.set(sx * 0.2, 0.1, 0.56); torso.add(hip);
    { const g = ellipsoid(0.15, 0.32, 0.19); g.translate(0, -0.2, 0.02); add(hip, furMat, paint(g, TAWNY, BELLY, BACK)); }
    const knee = new THREE.Group(); knee.position.set(0, -0.5, -0.03); hip.add(knee);
    limb(knee, v(0, 0.05, 0), v(0, -0.42, 0.01), 0.11, 0.08);
    const ankle = new THREE.Group(); ankle.position.set(0, -0.44, 0.01); knee.add(ankle);
    paw(ankle);
    legs.push({ hip, knee, ankle, front: true, side: sx });
  }
  for (const sx of [-1, 1]) {
    // rear: big haunch, stifle forward, hock back
    const hip = new THREE.Group(); hip.position.set(sx * 0.19, 0.08, -0.6); torso.add(hip);
    { const g = ellipsoid(0.16, 0.34, 0.25); g.rotateX(-0.25); g.translate(0, -0.16, 0.04); add(hip, furMat, paint(g, TAWNY, BELLY, BACK)); }
    const knee = new THREE.Group(); knee.position.set(0, -0.42, 0.13); hip.add(knee);
    limb(knee, v(0, 0.04, 0.02), v(0, -0.36, -0.2), 0.1, 0.065);
    const ankle = new THREE.Group(); ankle.position.set(0, -0.36, -0.2); knee.add(ankle);
    limb(ankle, v(0, 0.02, 0), v(0, -0.26, 0.03), 0.06, 0.055);
    const foot = new THREE.Group(); foot.position.set(0, -0.28, 0.03); ankle.add(foot);
    paw(foot);
    legs.push({ hip, knee, ankle, front: false, side: sx });
  }

  // ---- tail: long, tapering, black tuft
  const tail = [];
  { let par = torso;
    for (let i = 0; i < 11; i++) {
      const seg = new THREE.Group(); seg.position.set(0, i === 0 ? 0.18 : 0, i === 0 ? -0.86 : -0.1); par.add(seg);
      const r = 0.05 - i * 0.0028;
      limb(seg, v(0, 0, 0), v(0, 0, -0.11), r, r - 0.003, furMat, i > 8 ? 0x5a3a1a : TAWNY);
      tail.push(seg); par = seg;
    }
    for (let i = 0; i < 26; i++) maneStrand(par, v(0, 0, -0.08), v(R(-0.5, 0.5), R(-0.5, 0.5), -1), R(0.09, 0.17), R(0.025, 0.04), 0x120a05);
  }

  // ---- merge per group/material
  for (const [group, mats] of parts) {
    for (const [mat, geos] of mats) {
      const merged = mergeGeometries(geos, false);
      const mesh = new THREE.Mesh(merged, mat);
      mesh.castShadow = true;
      group.add(mesh);
    }
  }
  return { root, torso, neck, head, jaw, ears, legs, tail, claws, chain, chainLinks, eyeMat, eyeSpriteMat, eyeSprites };
}
