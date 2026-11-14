import * as THREE from 'three';
import { H, RAMPS, ESC_W, ROOF, COR, GROUND, outdoors } from './config.js';
import { resolveCircle, supportAt, obstacleAt } from './physics.js';
import { clamp } from './util.js';

export const P = { walk: 4.3, sprint: 7.4, crouch: 2.0, eye: 1.74, eyeCrouch: 1.0, radius: 0.35 };
// Jumping and climbing: a ~1 m jump; you can pull yourself up onto anything up to ~2 m
// (counters, tables, benches, shelving, cars, kiosks). Railings, void edges and parapets can't be climbed.
export const JUMP = { v: 5.3, g: 14, reach: 1.05, maxTop: 2.05, stamina: 0.05 };
// stairs, cinema tiers and raised floors: you walk up and down steps this high without jumping
export const STEP = 0.38;

function buildBody() {
  const g = new THREE.Group();
  const jacket = new THREE.MeshStandardMaterial({ color: 0x2c3440, roughness: 0.9 });
  const pants = new THREE.MeshStandardMaterial({ color: 0x1b1d22, roughness: 0.9 });
  const skin = new THREE.MeshStandardMaterial({ color: 0xc89a7a, roughness: 0.8 });
  const torso = new THREE.Mesh(new THREE.CapsuleGeometry(0.22, 0.55, 4, 10), jacket); torso.position.y = 1.2;
  const head = new THREE.Mesh(new THREE.SphereGeometry(0.13, 12, 10), skin); head.position.y = 1.68;
  const legs = new THREE.Mesh(new THREE.BoxGeometry(0.34, 0.8, 0.2), pants); legs.position.y = 0.42;
  const torch = new THREE.Mesh(new THREE.CylinderGeometry(0.03, 0.04, 0.22, 8), new THREE.MeshStandardMaterial({ color: 0x111111 }));
  torch.rotation.x = Math.PI / 2; torch.position.set(0.22, 1.25, -0.25);
  for (const m of [torso, head, legs, torch]) { m.castShadow = true; g.add(m); }
  g.visible = false;
  return g;
}

export class Player {
  constructor(spawn) {
    this.body = buildBody();
    this.pos = new THREE.Vector3();
    this.vel = new THREE.Vector2();
    this.reset(spawn);
    this.flashlight = true; this.battery = 1; this.cans = 2; this.fuses = 0; this.meat = 0;
  }
  reset({ f, x, z, yaw }) {
    this.floor = f; this.pos.set(x, f * H, z);
    this.yaw = yaw; this.pitch = 0; this.vel.set(0, 0);
    this.stamina = 1; this.exhausted = false; this.staminaDelay = 0;
    this.crouching = false; this.eyeH = P.eye; this.ramp = null; this.script = null;
    this.lift = 0; this.vy = 0; this.air = false; this.mantle = null;
    this.speed = 0; this.sprinting = false; this.bobPhase = 0; this.stepDist = 0; this.frozen = false;
  }
  lookDir(out = new THREE.Vector3()) {
    const cp = Math.cos(this.pitch);
    return out.set(-Math.sin(this.yaw) * cp, Math.sin(this.pitch), -Math.cos(this.yaw) * cp);
  }
  get bobY() {
    const amp = Math.min(this.speed / P.sprint, 1) * (this.sprinting ? 0.09 : 0.06);
    return (Math.abs(Math.sin(this.bobPhase)) - 0.5) * amp;
  }
  eye(out = new THREE.Vector3()) { return out.set(this.pos.x, this.pos.y + this.eyeH + this.bobY, this.pos.z); }
  get surface() {
    if (this.ramp) return 'metal';
    if (this.floor === ROOF || (this.floor === GROUND && outdoors(this.pos.x, this.pos.z))) return 'roof';
    return Math.abs(this.pos.z) > COR + 0.2 ? 'store' : 'tile';
  }
  // Scripted movement along a polyline (ladders, elevator rides). pts: [{x,y,z}]
  startScript(pts, duration, endFloor, { onTick = null, tickEvery = 0.35, onDone = null } = {}) {
    let len = 0;
    for (let i = 1; i < pts.length; i++) len += pts[i - 1] instanceof Object ? Math.hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y, pts[i].z - pts[i - 1].z) : 0;
    this.script = { pts, len, t: 0, duration, endFloor, onTick, tickEvery, tickAcc: 0, onDone };
    this.ramp = null; this.vel.set(0, 0); this.crouching = false;
    this.lift = 0; this.vy = 0; this.air = false; this.mantle = null;
  }
  _updateScript(dt) {
    const s = this.script;
    s.t = Math.min(1, s.t + dt / s.duration);
    let target = s.t * s.len;
    for (let i = 1; i < s.pts.length; i++) {
      const a = s.pts[i - 1], b = s.pts[i];
      const seg = Math.hypot(b.x - a.x, b.y - a.y, b.z - a.z);
      if (target <= seg || i === s.pts.length - 1) {
        const u = seg > 0 ? Math.min(1, target / seg) : 1;
        this.pos.set(a.x + (b.x - a.x) * u, a.y + (b.y - a.y) * u, a.z + (b.z - a.z) * u);
        break;
      }
      target -= seg;
    }
    s.tickAcc += dt;
    if (s.onTick && s.tickAcc > s.tickEvery) { s.tickAcc = 0; s.onTick(); }
    this.floor = Math.round(this.pos.y / H);
    if (s.t >= 1) {
      this.floor = s.endFloor; this.pos.y = s.endFloor * H;
      this.script = null;
      s.onDone?.();
    }
  }
  update(dt, input, floorColliders, sens, onStep) {
    this.yaw -= input.dx * sens;
    this.pitch = clamp(this.pitch - input.dy * sens, -1.45, 1.45);
    if (input.consume('KeyF') && this.battery > 0) this.flashlight = !this.flashlight;
    if (this.flashlight) {
      this.battery = Math.max(0, this.battery - dt / 4500); // ~75 minutes on a full battery
      if (this.battery <= 0) this.flashlight = false;
    }
    if (this.script) { this.speed = 0; this.sprinting = false; this._updateScript(dt); return; }
    if (this.mantle) { this._updateMantle(dt, onStep); return; }
    if (input.consume('KeyC')) this.crouching = !this.crouching;

    let f = 0, r = 0;
    if (!this.frozen) {
      if (input.down('KeyW') || input.down('ArrowUp')) f += 1;
      if (input.down('KeyS') || input.down('ArrowDown')) f -= 1;
      if (input.down('KeyD') || input.down('ArrowRight')) r += 1;
      if (input.down('KeyA') || input.down('ArrowLeft')) r -= 1;
    }
    const wants = f !== 0 || r !== 0;
    let sprint = (input.down('ShiftLeft') || input.down('ShiftRight')) && wants && f >= 0 && !this.exhausted;
    if (sprint && this.crouching) this.crouching = false;
    const target = this.crouching ? P.crouch : sprint ? P.sprint : P.walk;
    const fx = -Math.sin(this.yaw), fz = -Math.cos(this.yaw), rx = Math.cos(this.yaw), rz = -Math.sin(this.yaw);
    let mx = fx * f + rx * r, mz = fz * f + rz * r;
    const ml = Math.hypot(mx, mz);
    if (ml > 0) { mx /= ml; mz /= ml; }
    const k = Math.min(1, (wants ? 10 : 12) * dt);
    this.vel.x += (mx * target - this.vel.x) * k;
    this.vel.y += (mz * target - this.vel.y) * k;

    const cols = floorColliders[this.floor];
    // jump / climb (Space). In front of something climbable you pull yourself up onto it.
    if (input.consume('Space') && !this.ramp && !this.frozen) {
      const yawF = ml > 0 ? Math.atan2(-mx, -mz) : this.yaw;
      if (!this._tryMantle(cols, yawF, this.air ? JUMP.reach : JUMP.reach + 0.25) && !this.air && this.stamina > JUMP.stamina) {
        this.vy = JUMP.v; this.air = true; this.crouching = false;
        this.stamina -= JUMP.stamina; this.staminaDelay = 0.6;
        onStep('jump', this.surface);
      }
    }
    // in the air, pushing forward into a ledge you can reach: grab it and climb
    if (this.air && f > 0 && this._tryMantle(cols, Math.atan2(-mx, -mz), JUMP.reach)) return;

    const ox = this.pos.x, oz = this.pos.z;
    this.pos.x += this.vel.x * dt; this.pos.z += this.vel.y * dt;
    if (this.ramp) {
      const rp = this.ramp, lim = ESC_W - P.radius, ax = rp.axis === 'x';
      if (ax) this.pos.z = clamp(this.pos.z, rp.c - lim, rp.c + lim); else this.pos.x = clamp(this.pos.x, rp.c - lim, rp.c + lim);
      const t = ((ax ? this.pos.x : this.pos.z) - rp.low) / (rp.high - rp.low);
      if (t <= 0) { this.floor = rp.f; this.ramp = null; this.pos.y = rp.f * H; }
      else if (t >= 1) { this.floor = rp.f + 1; this.ramp = null; this.pos.y = (rp.f + 1) * H; }
      else this.pos.y = (rp.f + t) * H;
    } else {
      const stepY = this.air ? 0.05 : STEP;
      resolveCircle(this.pos, P.radius, cols, this.lift + stepY, this.lift);
      // standing on things, stepping up and down stairs, walking off edges, falling and landing
      const sup = supportAt(this.pos.x, this.pos.z, this.lift + stepY, cols);
      if (!this.air && sup > this.lift + 0.01) { this.eyeH -= sup - this.lift; this.lift = sup; }
      else if (!this.air && sup < this.lift - 0.02 && this.lift - sup <= STEP) { this.eyeH += this.lift - sup; this.lift = sup; }
      if (!this.air && sup < this.lift - 0.02) { this.air = true; this.vy = 0; }
      if (this.air) {
        this.vy -= JUMP.g * dt; this.lift += this.vy * dt;
        if (this.lift <= sup) {
          const hard = -this.vy;
          this.lift = sup; this.vy = 0; this.air = false;
          if (hard > 2.5) { onStep(hard > 5 ? 'landHard' : 'land', this.surface); this.landDip = Math.min(0.35, hard * 0.05); }
        }
      }
      for (const rp of RAMPS) {
        if (this.lift > 0.05) break;
        if (rp.f !== this.floor && rp.f + 1 !== this.floor) continue;
        const ax = rp.axis === 'x', along = ax ? this.pos.x : this.pos.z, across = ax ? this.pos.z : this.pos.x;
        const lo = Math.min(rp.low, rp.high), hi = Math.max(rp.low, rp.high);
        if (along > lo && along < hi && Math.abs(across - rp.c) < ESC_W) { this.ramp = rp; break; }
      }
      if (!this.ramp) this.pos.y = this.floor * H + this.lift;
    }
    let moved = Math.hypot(this.pos.x - ox, this.pos.z - oz);
    this.speed = moved / Math.max(dt, 1e-4);
    this.sprinting = sprint && this.speed > 5.5;

    if (this.sprinting) {
      this.stamina -= dt / 14; this.staminaDelay = 0.8; // ~14 s of sprinting
      if (this.stamina <= 0) { this.stamina = 0; this.exhausted = true; }
    } else {
      this.staminaDelay -= dt;
      if (this.staminaDelay <= 0) this.stamina = Math.min(1, this.stamina + dt / 6);
      if (this.exhausted && this.stamina > 0.35) this.exhausted = false;
    }
    this.landDip = Math.max(0, (this.landDip || 0) - dt * 1.2);
    const eyeT = (this.crouching ? P.eyeCrouch : P.eye) - (this.landDip || 0);
    this.eyeH += (eyeT - this.eyeH) * Math.min(1, dt * 8);

    // ~2 steps/s walking, ~2.8 sprinting: long, natural strides at game speed
    const stride = this.crouching ? 1.2 : this.sprinting ? 2.6 : 2.0;
    if (this.air) moved = 0; // no footsteps in mid-air
    this.stepDist += moved;
    this.bobPhase += (moved / stride) * Math.PI;
    if (this.stepDist >= stride) {
      this.stepDist -= stride;
      onStep(this.crouching ? 'crouch' : this.sprinting ? 'sprint' : 'walk', this.surface);
    }
  }
  // Pull up onto the obstacle just ahead if it's low enough to reach and there's room on top.
  _tryMantle(cols, yaw, reach) {
    const fx = -Math.sin(yaw), fz = -Math.cos(yaw);
    for (const ahead of [P.radius + 0.25, P.radius + 0.55]) {
      const x = this.pos.x + fx * ahead, z = this.pos.z + fz * ahead;
      const o = obstacleAt(x, z, cols, this.lift);
      if (o.barrier || o.top <= this.lift + 0.3 || o.top - this.lift > Math.min(reach, JUMP.maxTop)) continue;
      // land a bit further in so you're standing on it, not on its edge
      const tx = this.pos.x + fx * (ahead + 0.25), tz = this.pos.z + fz * (ahead + 0.25);
      const land = supportAt(tx, tz, o.top + 0.01, cols) >= o.top - 0.01 ? { x: tx, z: tz } : { x, z };
      const dh = o.top - this.lift;
      this.mantle = { t: 0, dur: 0.3 + dh * 0.22, y0: this.lift, y1: o.top, x0: this.pos.x, z0: this.pos.z, x1: land.x, z1: land.z };
      this.vel.set(0, 0); this.vy = 0; this.air = false; this.crouching = false;
      return true;
    }
    return false;
  }
  _updateMantle(dt, onStep) {
    const m = this.mantle;
    m.t = Math.min(1, m.t + dt / m.dur);
    const up = Math.min(1, m.t / 0.7), fw = Math.max(0, (m.t - 0.45) / 0.55); // up first, then over the edge
    const e = (u) => u * u * (3 - 2 * u);
    this.lift = m.y0 + (m.y1 - m.y0) * e(up);
    this.pos.x = m.x0 + (m.x1 - m.x0) * e(fw); this.pos.z = m.z0 + (m.z1 - m.z0) * e(fw);
    this.pos.y = this.floor * H + this.lift;
    this.speed = 0; this.sprinting = false;
    this.eyeH += (P.eye - 0.25 * Math.sin(Math.PI * m.t) - this.eyeH) * Math.min(1, dt * 10);
    if (m.t >= 1) { this.mantle = null; onStep('climb', this.surface); }
  }
  syncBody() {
    this.body.position.copy(this.pos);
    this.body.rotation.y = this.yaw;
    this.body.scale.y = this.eyeH / P.eye;
  }
}
