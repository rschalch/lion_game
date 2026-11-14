// A fixed pool of point lights that follows the player. The mall has 100+ light sources;
// only the nearest few on the player's floor are real lights at any time (keeps shaders cheap).
import * as THREE from 'three';

export class LightPool {
  constructor(scene, sources, n = 8) {
    this.sources = sources;
    this.lights = [];
    for (let i = 0; i < n; i++) {
      const l = new THREE.PointLight(0xffffff, 0, 12, 1.6);
      l.userData = { src: null, fade: 0 };
      scene.add(l);
      this.lights.push(l);
    }
    this.timer = 0;
    for (const s of sources) { s.flick = 1; s.flickT = Math.random() * 5; }
  }
  update(dt, px, py, pz, floor, powerFloors) {
    // flicker state for every source (cheap)
    for (const s of this.sources) {
      if (!s.flicker) continue;
      s.flickT -= dt;
      if (s.flickT <= 0) {
        if (s.flicker === 'dying') { // mostly dark; a stutter of flashes now and then, like a dying tube
          if (s.flick > 0.5 || Math.random() < 0.55) { s.flick = Math.random() < 0.2 ? 0.05 : 0; s.flickT = Math.random() < 0.3 ? 0.05 + Math.random() * 0.1 : 1 + Math.random() * 5; }
          else { s.flick = 0.6 + Math.random() * 0.4; s.flickT = 0.03 + Math.random() * 0.12; }
        } else if (s.flicker === 'strobe') { // bursts of rapid blinking, then steady for a while
          s.burstN = s.burstN > 0 ? s.burstN - 1 : (Math.random() < 0.35 ? 4 + Math.floor(Math.random() * 10) : 0);
          if (s.burstN > 0) { s.flick = s.flick > 0.5 ? 0 : 1; s.flickT = 0.04 + Math.random() * 0.07; }
          else { s.flick = Math.random() < 0.3 ? 0 : 1; s.flickT = 0.5 + Math.random() * 3; }
        } else {
          const burst = Math.random() < 0.25;
          s.flick = burst ? Math.random() * 0.3 : 0.8 + Math.random() * 0.2;
          s.flickT = burst ? 0.04 + Math.random() * 0.12 : 0.3 + Math.random() * 4;
        }
        if (s.signMat) { if (!s.signBase) s.signBase = s.signMat.color.clone(); s.signMat.color.copy(s.signBase).multiplyScalar(0.12 + s.flick * 0.88); }
      }
    }
    this.timer -= dt;
    if (this.timer <= 0) {
      this.timer = 0.2;
      const cand = [];
      for (const s of this.sources) {
        const on = s.power ? powerFloors[s.f] : s.on;
        if (!on || s.f !== floor) continue;
        const d = Math.hypot(s.x - px, s.y - py, s.z - pz);
        if (d > s.distance + (s.power ? 18 : 34)) continue;
        cand.push([d - s.intensity * 0.2, s]);
      }
      cand.sort((a, b) => a[0] - b[0]);
      const chosen = new Set(cand.slice(0, this.lights.length).map((c) => c[1]));
      const free = [];
      for (const l of this.lights) {
        if (l.userData.src && chosen.has(l.userData.src)) chosen.delete(l.userData.src);
        else free.push(l);
      }
      for (const l of free) {
        const s = chosen.values().next().value;
        if (s) {
          chosen.delete(s);
          l.userData.src = s; l.userData.fade = 0;
          l.position.set(s.x, s.y, s.z); l.color.copy(s.color); l.distance = s.distance;
        } else l.userData.src = null;
      }
    }
    for (const l of this.lights) {
      const s = l.userData.src;
      if (!s) { l.intensity = Math.max(0, l.intensity - dt * 40); continue; }
      const on = s.power ? powerFloors[s.f] : s.on;
      l.userData.fade = Math.min(1, l.userData.fade + dt * 3);
      l.intensity = on ? s.intensity * (s.flicker ? s.flick : 1) * l.userData.fade : 0;
    }
  }
  isLitAt(x, z, floor) {
    for (const l of this.lights) {
      const s = l.userData.src;
      if (!s || l.intensity < 1 || s.f !== floor) continue;
      if (Math.hypot(s.x - x, s.z - z) < s.distance * 0.45) return true;
    }
    return false;
  }
}
