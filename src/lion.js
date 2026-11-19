// The lion: procedural model + multi-floor hunting AI.
import * as THREE from 'three';
import { H, FLOORS, ROOF, ATRIUM, LADDER } from './config.js';
import { planRoute, LION_LEAP } from './nav.js';
import { resolveCircle, supportAt } from './physics.js';
import { buildLionModel } from './lionModel.js';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { approach, clamp, lerp, rand, pick, wrapAngle, mulberry32 as mulberry } from './util.js';

export const ST = {
  WANDER: 'wander', INVESTIGATE: 'investigate', ALERT: 'alert', STALK: 'stalk', CHARGE: 'charge',
  TIRED: 'tired', SEARCH: 'search', MENACE: 'menace', LADDER: 'ladder', FRENZY: 'frenzy', KILL: 'kill', RELOCATE: 'relocate', FLEE: 'flee', IDLE: 'idle',
  FORAGE: 'forage', FEED: 'feed', REST: 'rest',
};

export class Lion {
  constructor(scene, world, navs, audio, music, hooks) {
    this.world = world; this.navs = navs; this.audio = audio; this.music = music; this.hooks = hooks;
    this.m = buildLionModel(); scene.add(this.m.root);
    this._loadGltf();
    this.pos = new THREE.Vector3();
    this.t = 0; this.gait = 0; this.ampS = 0; this.posture = 0; this.jawT = 0; this.headDown = 0;
    this.hunger = 0.3; this.aggression = 0; this.sated = 0; this.feed = null; this.meats = []; this.foodT = 2; this.knows = false; this.allowRoof = false;
    this.eyeShine = 0; this.dormant = false; this.trail = []; this.trailT = 0; this.sniffT = 4; this.chainT = 0;
    this.roarPose = 0; this.smell = 0; this.snarlT = 3;
    this.reset({ f: 4, x: 92, z: 4 }); // Level 3, East wing
  }
  reset(spawn) {
    this.floor = spawn.f; this.pos.set(spawn.x, spawn.f * H, spawn.z);
    this.heading = -Math.PI / 2; this.curSpeed = 0;
    this.path = null; this.route = []; this.trav = null; this.goal = null;
    this.awareness = 0; this.lastSeen = null; this.lostTime = 99; this.vis = 0;
    this.pauseT = 3; this.roarT = 9; this.ambT = 6; this.breathT = 2; this.growlT = 3; this.stepAcc = 0;
    this.huntT = 45; this.repathT = 0; this.searchLeft = 0;
    this.state = ST.WANDER; this.stateTime = 0; this.feed = null;
  }
  // A downloaded rigged lion (models/lion/scene.gltf, Sketchfab's glTF export) replaces the
  // procedural meshes when present. The procedural rig keeps driving posture; the glTF plays its clip.
  _loadGltf() {
    const loader = new GLTFLoader();
    const tryLoad = (urls) => {
      if (!urls.length) return;
      loader.load(urls[0], (g) => this._useGltf(g), undefined, () => tryLoad(urls.slice(1)));
    };
    tryLoad(['models/lion.glb', 'models/lion/scene.gltf']);
  }
  _useGltf(g) {
    const model = g.scene;
    model.traverse((o) => {
      if (o.isMesh) {
        o.castShadow = true; o.frustumCulled = false;
        // mane/fur cards: cut-out instead of blended so they sort correctly in the dark
        const m = o.material; m.transparent = false; m.alphaTest = 0.45; m.depthWrite = true; m.side = THREE.DoubleSide;
        if (m.map) { m.emissive = new THREE.Color(0x8fa0c0); m.emissiveMap = m.map; m.emissiveIntensity = 0.07; this.sheenMats = (this.sheenMats || []).concat(m); }
      }
    });
    // normalise: longest horizontal axis -> 2.6 m nose-to-rump, feet on the floor, facing +z
    const box = new THREE.Box3().setFromObject(model), size = box.getSize(new THREE.Vector3());
    const wrap = new THREE.Group(), inner = new THREE.Group();
    inner.add(model); wrap.add(inner);
    if (size.x > size.z) inner.rotation.y = -Math.PI / 2;
    const k = 3.3 / Math.max(size.x, size.z); // nose to tail tip (the whole rig is then scaled by LION_SCALE)
    inner.scale.setScalar(k);
    const b2 = new THREE.Box3().setFromObject(wrap), c = b2.getCenter(new THREE.Vector3());
    inner.position.set(-c.x, -b2.min.y, -c.z);
    if (this.gltfFlip) wrap.rotation.y = Math.PI;
    // hide the procedural meshes, keep its groups (and the eye glow) for the AI's posture logic
    this.m.root.traverse((o) => { if (o.isMesh) o.visible = false; });
    this.m.root.add(wrap);
    this.gltf = { wrap, mixer: new THREE.AnimationMixer(model), clips: g.animations };
    if (g.animations.length) {
      this.gltf.action = this.gltf.mixer.clipAction(g.animations[0]);
      this.gltf.action.play();
    }
    // Map the AI's procedural joints onto the skeleton. For each bone we precompute the lion's
    // side axis (x) and up axis (y) in the bone's own frame, so the same angles work on any rig.
    this.m.root.updateMatrixWorld(true);
    const rootQ = this.m.root.getWorldQuaternion(new THREE.Quaternion()).invert();
    const bones = {};
    model.traverse((o) => { if (o.isBone) bones[o.name.replace(/_\d+$/, '')] = o; });
    const animated = new Set((g.animations[0]?.tracks || []).map((t) => t.name.split('.')[0]));
    const bind = (name) => {
      const b = bones[name]; if (!b) return null;
      const q = rootQ.clone().multiply(b.getWorldQuaternion(new THREE.Quaternion())).invert();
      return { b, rest: b.quaternion.clone(), animated: animated.has(b.name),
        side: new THREE.Vector3(1, 0, 0).applyQuaternion(q), up: new THREE.Vector3(0, 1, 0).applyQuaternion(q),
        fwd: new THREE.Vector3(0, 0, 1).applyQuaternion(q) };
    };
    const P = 'Bip01-';
    this.gltf.joints = {
      legs: [[`${P}L-UpperArm`, `${P}L-Forearm`, `${P}L-Hand`], [`${P}R-UpperArm`, `${P}R-Forearm`, `${P}R-Hand`],
        [`${P}L-Thigh`, `${P}L-Calf`, `${P}L-HorseLink`], [`${P}R-Thigh`, `${P}R-Calf`, `${P}R-HorseLink`]].map((l) => l.map(bind)),
      neck: bind(`${P}Neck`), neck1: bind(`${P}Neck1`), head: bind(`${P}Head`), jaw: bind('BN_Mouth_01'),
      spine: bind(`${P}Spine1`), tail: ['BN_Tail_01', 'BN_Tail_02', 'BN_Tail_03', 'BN_Tail_04'].map(bind),
    };
    this._bloodyMuzzle(model);
    { const hp = this.gltf.joints.head?.b.getWorldPosition(new THREE.Vector3());
      if (hp) { const rp = this.m.root.getWorldPosition(new THREE.Vector3()); this.headReach = Math.hypot(hp.x - rp.x, hp.z - rp.z) + 0.25; } }
    // move the eye-shine sprites onto the real head bone
    const hb = this.gltf.joints.head?.b;
    if (hb) {
      const hp = hb.getWorldPosition(new THREE.Vector3());
      const rq = this.m.root.getWorldQuaternion(new THREE.Quaternion());
      const fwd = new THREE.Vector3(0, 0, 1).applyQuaternion(rq), side = new THREE.Vector3(1, 0, 0).applyQuaternion(rq);
      const ws = hb.getWorldScale(new THREE.Vector3()).x;
      const [f, u, sx] = this.eyeOffset || [0.27, 0.075, 0.07];
      for (const [i, spr] of this.m.eyeSprites.entries()) {
        const sgn = i ? 1 : -1;
        const wp = hp.clone().addScaledVector(fwd, f).addScaledVector(side, sgn * sx).add(new THREE.Vector3(0, u, 0));
        hb.add(spr); spr.position.copy(hb.worldToLocal(wp)); spr.scale.setScalar(0.18 / ws);
      }
    }
    console.log('lion glTF loaded', size.toArray().map((v) => v.toFixed(2)), g.animations.map((a) => `${a.name} ${a.duration.toFixed(2)}s`));
  }
  _bloodyMuzzle(model) {
    model.traverse((o) => {
      if (!o.isSkinnedMesh || !o.material.map?.image) return;
      const bones = o.skeleton.bones, jawI = bones.findIndex((b) => /Mouth/.test(b.name));
      const headI = bones.findIndex((b) => /Head$|Head_\d+$/.test(b.name) && !/Nub/.test(b.name));
      if (jawI < 0) return;
      const img = o.material.map.image, W = img.width, Hh = img.height;
      const cv = document.createElement('canvas'); cv.width = W; cv.height = Hh;
      const g = cv.getContext('2d'); g.drawImage(img, 0, 0);
      const uv = o.geometry.attributes.uv, si = o.geometry.attributes.skinIndex, sw = o.geometry.attributes.skinWeight;
      const pts = [];
      for (let i = 0; i < uv.count; i++) {
        let wj = 0, wh = 0;
        for (let k = 0; k < 4; k++) {
          const bi = si.getComponent(i, k), w = sw.getComponent(i, k);
          if (bi === jawI) wj += w; else if (bi === headI) wh += w;
        }
        if (wj > 0.25 || (wj > 0.05 && wh > 0.3)) pts.push([uv.getX(i) * W, uv.getY(i) * Hh, wj]);
      }
      g.globalCompositeOperation = 'multiply';
      const rnd = mulberry(11);
      for (const [x, y, w] of pts) {
        if (rnd() > 0.55) continue;
        const r = (6 + rnd() * 14) * (W / 1024);
        const gr = g.createRadialGradient(x, y, 0, x, y, r);
        const a = 0.35 + 0.4 * Math.min(1, w);
        gr.addColorStop(0, `rgba(95,8,6,${a})`); gr.addColorStop(1, 'rgba(255,255,255,0)');
        g.fillStyle = gr; g.beginPath(); g.arc(x, y, r, 0, Math.PI * 2); g.fill();
      }
      const tex = new THREE.CanvasTexture(cv);
      tex.flipY = o.material.map.flipY; tex.colorSpace = o.material.map.colorSpace; tex.wrapS = o.material.map.wrapS; tex.wrapT = o.material.map.wrapT;
      o.material.map = tex; o.material.needsUpdate = true;
      console.log('blood painted on', pts.length, 'muzzle vertices');
    });
  }
  get nav() { return this.navs[this.floor]; }
  headPos() {
    const hb = this.gltf?.joints?.head?.b;
    if (hb) { const v = hb.getWorldPosition(this._hp || (this._hp = new THREE.Vector3())); return { x: v.x, y: v.y, z: v.z }; }
    return { x: this.pos.x + Math.sin(this.heading) * 1.38, y: this.pos.y + 1.48, z: this.pos.z + Math.cos(this.heading) * 1.38 };
  }
  // sounds from the lion get quieter (but never silent) through floors
  _vol(v, player) { return v * Math.pow(0.55, Math.abs(this.floor - player.floor)); }

  roarCall(power = 1, grunts = true) {
    this.audio.roar(this.headPos(), power, grunts); this.jawT = 2.6; this.roarPose = 2.8;
    if (!this.trav) { this.pauseT = Math.max(this.pauseT, 3); }
  }
  setState(s) {
    this.state = s; this.stateTime = 0; this.looking = 0; this.headDown = 0;
    this.path = null; this.route = []; this.goal = null;
    if (s !== ST.FORAGE && s !== ST.FEED) this.feed = null;
    switch (s) {
      case ST.CHARGE:
        this.burst = 4.5 + 2.5 * this.hunger + 2 * this.aggression;
        this.roarCall(1.2, false);
        this.aggression = Math.min(1, this.aggression + 0.06);
        this.music.stinger();
        break;
      case ST.MENACE:
        this.lastMenace = this.t;
        this.men = { t: 0, dur: rand(7, 12) * (1 - 0.3 * this.aggression), dir: Math.random() < 0.5 ? 1 : -1, r: rand(5.5, 7),
          lunge: 0, lungeT: rand(2.5, 4), growlT: 3, nerve: 0, lost: 0 };
        this.roarCall(1.3, false); this.music.stinger();
        this.aggression = Math.min(1, this.aggression + 0.03);
        break;
      case ST.ALERT: this.audio.snarl(this.headPos(), 0.8); this.jawT = 1.0; break;
      case ST.SEARCH: this.searchLeft = 3 + Math.round(this.aggression * 2); this.pauseT = 0; break;
      case ST.TIRED: this.tiredT = 3.5 - this.aggression * 1.5; break;
      case ST.STALK:
        if (!this.knows) {
          this.knows = true; this.aggression = Math.max(this.aggression, 0.35);
          this.hooks.onFirstSpotted?.();
        }
        break;
    }
  }

  // ---- movement ----
  // Speeds: it walks everywhere (1.3-2.8 m/s). It only runs to attack: the charge and the bluff lunge.----------------------------------------------------------------------
  canUse(link) {
    if (link.type === 'climb') return this.allowRoof;
    if (link.type === 'ladder') return false; // lions don't climb ladders: escalators, or the facade to the roof
    return true;
  }
  goTo(target) {
    this.goal = target; this.trav = null;
    if (target.f === this.floor) { this.route = []; this.path = this._find(this.pos.x, this.pos.z, target.x, target.z, target.y); return !!this.path; }
    const r = planRoute(this.world.links, { f: this.floor, x: this.pos.x, z: this.pos.z }, target, (l) => this.canUse(l));
    if (!r || !r.length) { this.route = []; this.path = null; return false; }
    this.route = r; this._pathToEntry();
    return !!this.path;
  }
  // Mezzanines: the nav grid is flat, so a deck and the floor under it share cells. Paths
  // between the two levels go by the deck's stairs; on the deck it walks straight.
  _deckAt(x, z, y) {
    for (const k of this.world.floors[this.floor].decks || []) {
      const r = k.rect;
      if (x > r.minX && x < r.maxX && z > r.minZ && z < r.maxZ && y > k.top - 0.7) return k;
    }
    return null;
  }
  _stairAt(x, z) {
    for (const k of this.world.floors[this.floor].decks || []) {
      const r = k.stair;
      if (x > r.minX - 0.3 && x < r.maxX + 0.3 && z > r.minZ - 0.3 && z < r.maxZ + 0.3) return k;
    }
    return null;
  }
  _find(sx, sz, tx, tz, ty) {
    const decks = this.world.floors[this.floor].decks;
    if (!decks || !decks.length) return this.nav.findPath(sx, sz, tx, tz);
    const P = this.player, L = this._deckAt(sx, sz, this.hopY || 0);
    let T = ty != null ? this._deckAt(tx, tz, ty) : null;
    if (ty == null && P && P.floor === this.floor && Math.hypot(P.pos.x - tx, P.pos.z - tz) < 8) T = this._deckAt(tx, tz, P.lift);
    const S = L ? null : this._stairAt(sx, sz);
    if (S) { // on a flight of stairs: carry on up or down it, whichever way the target lies
      if (S === T) return [{ ...S.head }, { x: tx, z: tz }];
      const g = T ? null : this.nav.findPath(S.foot.x, S.foot.z, tx, tz);
      if (!T) return [{ ...S.foot }, ...(g || [])];
    }
    if (L === T) return L ? [{ x: tx, z: tz }] : this.nav.findPath(sx, sz, tx, tz);
    const out = [];
    let x = sx, z = sz;
    if (L || S) { const k = L || S; if (L) out.push({ ...k.head }); out.push({ ...k.foot }); x = k.foot.x; z = k.foot.z; }
    const gx = T ? T.foot.x : tx, gz = T ? T.foot.z : tz;
    const g = this.nav.findPath(x, z, gx, gz);
    if (!g) return null;
    out.push(...g);
    if (T) out.push({ ...T.foot }, { ...T.head }, { x: tx, z: tz });
    return out;
  }
  _pathToEntry() {
    const step = this.route[0];
    const entry = step.forward ? step.link.a : step.link.b;
    this.path = this._find(this.pos.x, this.pos.z, entry.x, entry.z) || [{ x: entry.x, z: entry.z }];
  }
  turnToward(want, dt, rate) {
    const diff = wrapAngle(want - this.heading);
    this.heading = wrapAngle(this.heading + clamp(diff, -rate * dt, rate * dt));
    return wrapAngle(want - this.heading);
  }
  // returns true when the final destination has been reached
  follow(dt, speed, accel = 4) {
    if (this.trav) { this._traverse(dt, speed); return false; }
    if (!this.path || !this.path.length) {
      if (this.route.length) {
        const step = this.route.shift();
        const pts = step.forward ? step.link.pts : step.link.pts.slice().reverse();
        const endF = step.forward ? step.link.b.f : step.link.a.f;
        let len = 0; for (let i = 1; i < pts.length; i++) len += Math.hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y, pts[i].z - pts[i - 1].z);
        this.trav = { pts, len, d: 0, endF, link: step.link };
        if (step.link.type !== 'esc') this.audio.scratch(this.pos, 0.5);
        return false;
      }
      this.curSpeed = approach(this.curSpeed, 0, dt * 8);
      return true;
    }
    const p = this.path[0];
    const dx = p.x - this.pos.x, dz = p.z - this.pos.z, d = Math.hypot(dx, dz);
    if (d < 0.35) { this.path.shift(); return false; }
    const diff = this.turnToward(Math.atan2(dx, dz), dt, speed > 5 ? 6 : 3.4);
    const align = Math.max(0.15, Math.cos(diff));
    this.curSpeed = approach(this.curSpeed, speed * align, dt * accel * (speed > 5 ? 2.5 : 1));
    const step = Math.min(d, this.curSpeed * dt);
    this.pos.x += (dx / d) * step; this.pos.z += (dz / d) * step;
    resolveCircle(this.pos, 0.5, this.world.floors[this.floor].colliders, (this.walkY || 0) + LION_LEAP, this.hopY || 0);
    this.pos.y = this.floor * H + (this.hopY || 0);
    return false;
  }
  _traverse(dt, speed) {
    const tr = this.trav;
    const v = Math.max(1.3, speed * tr.link.speed);
    this.curSpeed = v;
    tr.d = Math.min(tr.len, tr.d + v * dt);
    let rem = tr.d;
    for (let i = 1; i < tr.pts.length; i++) {
      const a = tr.pts[i - 1], b = tr.pts[i];
      const seg = Math.hypot(b.x - a.x, b.y - a.y, b.z - a.z);
      if (rem <= seg || i === tr.pts.length - 1) {
        const u = seg > 0 ? Math.min(1, rem / seg) : 1;
        this.pos.set(a.x + (b.x - a.x) * u, a.y + (b.y - a.y) * u, a.z + (b.z - a.z) * u);
        if (Math.hypot(b.x - a.x, b.z - a.z) > 0.2) this.turnToward(Math.atan2(b.x - a.x, b.z - a.z), dt, 6);
        break;
      }
      rem -= seg;
    }
    this.floor = clamp(Math.round(this.pos.y / H), 0, ROOF);
    if (tr.d >= tr.len) {
      this.floor = tr.endF; this.pos.y = this.floor * H; this.trav = null;
      if (this.route.length) this._pathToEntry();
      else if (this.goal) this.path = this._find(this.pos.x, this.pos.z, this.goal.x, this.goal.z, this.goal.y) || [];
    }
  }

  // ---- perception ------------------------------------------------------------------------
  visibility(player, d, env, dx, dz) {
    if (this.trav || player.script || player.floor !== this.floor || player.ramp && this.floor !== player.floor) return 0;
    // in the dark with the torch off it only makes you out up close; smell does the rest (_scent)
    const range = env.flashOnLion ? 60 : player.flashlight ? 45 : env.playerLit ? 24 : 6;
    const dull = this.state === ST.FEED ? 0.45 : this.state === ST.REST ? 0.7 : 1; // head down in its meal
    if (d > range * dull * (1 + 0.3 * this.aggression)) return 0;
    if (d > 3 && this.state !== ST.MENACE) {
      const fx = Math.sin(this.heading), fz = Math.cos(this.heading);
      if ((dx * fx + dz * fz) / d < Math.cos(1.25)) return 0; // ~145 degree field of view
    }
    const grid = player.crouching && !(player.lift > 0.4) ? this.nav.opaqueLow : this.nav.opaque;
    if (!this.nav.lineClear(this.pos.x, this.pos.z, player.pos.x, player.pos.z, grid)) return 0;
    let v = 0.25;
    if (env.playerLit) v = 0.8;
    if (player.flashlight) v = Math.max(v, 1.0);
    if (env.flashOnLion) v = 1.7;
    if (player.crouching) v *= 0.45;
    if (player.speed > 0.5) v *= 1.25;
    return v;
  }
  hearNoise(f, x, z, radius) {
    if ([ST.CHARGE, ST.KILL, ST.FLEE, ST.TIRED, ST.RELOCATE, ST.MENACE, ST.LADDER, ST.FRENZY].includes(this.state)) return false;
    if (f === ROOF && !this.allowRoof) return false;
    if (this.dormant && f !== this.floor) return false;
    if (this.confusedT > 0 && f !== this.floor) return false; // lost you up a ladder: doesn't know how to follow
    const nearA = (px, pz) => Math.hypot(px - (ATRIUM.minX + ATRIUM.maxX) / 2, pz) < 18;
    const floorPen = Math.abs(f - this.floor) * (nearA(x, z) && nearA(this.pos.x, this.pos.z) ? 5 : 11);
    const d = Math.hypot(x - this.pos.x, z - this.pos.z) + floorPen;
    if (d > radius * (1 + 0.8 * this.aggression + 0.3 * this.hunger) * (this.state === ST.FEED ? 0.4 : this.state === ST.REST ? 0.7 : 1)) return false;
    if (this.state === ST.FEED) { // lifts its head, growls toward the sound, keeps eating
      if (this.headUpT > 0) { this.awareness = Math.min(0.9, this.awareness + 0.05); return true; }
      this.turnToward(Math.atan2(x - this.pos.x, z - this.pos.z), 1, 1.5);
      this.audio.growl(this.headPos(), 0.6, 1.4); this.jawT = 0.8; this.headUpT = 2.5;
      this.awareness = Math.min(0.9, this.awareness + 0.15);
      return true;
    }
    if (this.state === ST.STALK || this.state === ST.ALERT) {
      this.lastSeen = { f, x, z }; this.lostTime = Math.min(this.lostTime, 1);
      if (this.state === ST.ALERT) this.awareness += 0.2;
      return true;
    }
    const err = Math.min(4, d * 0.1 * (1 - 0.5 * this.aggression));
    const wasInvestigating = this.state === ST.INVESTIGATE;
    this.setState(ST.INVESTIGATE);
    const g = this.navs[f].randomPointNear(x + rand(-err, err), z + rand(-err, err), 1.5) || { x, z };
    this.investigate = { f, x: g.x, z: g.z };
    this.goTo(this.investigate);
    if (d < 9) this.awareness = Math.max(this.awareness, 0.45);
    if (!wasInvestigating && Math.random() < 0.5) this.audio.growl(this.headPos(), 0.45, 1.3);
    return true;
  }
  // Ops room switched the lights on: a nervous animal bolts for the dark.
  lightsOn(f, litFloors) {
    if (this.floor !== f || [ST.CHARGE, ST.KILL, ST.FLEE].includes(this.state)) return;
    this.roarCall(1.0, false);
    const dark = [];
    for (let k = 0; k < FLOORS; k++) if (!litFloors[k] && k !== f) dark.push(k);
    const tf = dark.length ? pick(dark) : (f + 2) % FLOORS;
    this.setState(ST.RELOCATE);
    const wp = pick(this.world.floors[tf].wanderPoints);
    this.goTo({ f: tf, x: wp.x, z: wp.z, y: wp.y });
  }
  forceHunt(player) {
    this.knows = true;
    this.lastSeen = { f: player.floor, x: player.pos.x, z: player.pos.z };
    this.setState(ST.INVESTIGATE);
    this.investigate = { ...this.lastSeen };
    this.goTo(this.investigate);
  }

  // ---- main update -----------------------------------------------------------------------
  update(dt, player, env) {
    this.t += dt; this.stateTime += dt;
    if (this.confusedT > 0) this.confusedT -= dt;
    if (!this.dormant && this.state !== ST.FEED) this.hunger = Math.min(1, this.hunger + dt / 600);
    if (this.sated > 0) this.sated -= dt;
    // speed multiplier: the hunt grows wilder; a full belly makes it lazy
    const sm = (1 + 0.25 * this.aggression + 0.1 * this.hunger) * (this.sated > 0 ? 0.85 : 1);
    const dx = player.pos.x - this.pos.x, dz = player.pos.z - this.pos.z;
    this.player = player;
    const same = player.floor === this.floor && !this.trav;
    // on a mezzanine above it (or below it) you're not "right there", even straight overhead; but
    // anything you can climb onto (up to ~2.05 m) it can jump onto too (B22)
    const dy = Math.abs(player.pos.y - this.pos.y);
    const d = Math.hypot(dx, dz) + (same && dy > 2.2 ? dy * 1.5 : 0);
    this.dist = same ? d : d + Math.abs(player.pos.y - this.pos.y) * 2;
    const vis = [ST.FLEE, ST.KILL, ST.RELOCATE].includes(this.state) ? 0 : this.visibility(player, d, env, dx, dz);
    this.vis = vis;
    if (vis > 0) {
      this.lastSeen = { f: player.floor, x: player.pos.x, z: player.pos.z }; this.lostTime = 0;
      const rate = vis * (1.5 - Math.min(1.2, d / 25)) * (this.state === ST.SEARCH ? 2 : 1) * (1 + this.aggression);
      this.awareness = Math.min(1.5, this.awareness + rate * dt);
      if (d < 2.8) this.awareness = 1.5;
    } else {
      this.lostTime += dt;
      const hot = this.state === ST.CHARGE || this.state === ST.STALK || this.state === ST.MENACE;
      this.awareness = Math.max(0, this.awareness - dt * (hot ? 0.05 : 0.1));
    }

    // sound through floors: quieter and muffled
    const fd = Math.abs(player.floor - this.floor);
    this.audio.lionOccl = Math.min(1, fd * 0.4 + (this.dist > 60 ? 0.15 : 0));
    this._scent(dt, player, same, d);
    this._beamCue(dt, player, same, d, env, vis);

    // perception-driven transitions
    this._foodCheck(dt);
    if (this.state === ST.WANDER || this.state === ST.INVESTIGATE || this.state === ST.SEARCH || this.state === ST.IDLE || this.state === ST.FORAGE || this.state === ST.REST) {
      if (this.awareness >= 1 && (vis > 0 || this.smell > 0.55)) this.setState(ST.STALK);
      else if (vis > 0 && this.awareness > 0.35) this.setState(ST.ALERT);
    } else if (this.state === ST.FEED) {
      // busy eating: it only drops its meal when it is sure you're there
      if (this.awareness >= 1 && (vis > 0 || this.smell > 0.7)) { this.audio.snarl(this.headPos(), 0.9); this.setState(ST.STALK); }
      else if (vis > 0 && this.awareness > 0.7) this.setState(ST.ALERT);
    }
    if (same && this.state !== ST.FLEE && this.state !== ST.KILL && !player.script && d < (this.headReach || 1.3) + (this.state === ST.CHARGE ? 0.9 : 0.5)) {
      this.setState(ST.KILL);
      this.hooks.onKill?.();
    }

    switch (this.state) {
      case ST.WANDER: this._wander(dt, sm, player); break;
      case ST.INVESTIGATE: this._investigate(dt, sm); break;
      case ST.ALERT: this._alert(dt, player, vis, d); break;
      case ST.STALK: this._stalk(dt, sm, player, vis, d, env); break;
      case ST.MENACE: this._menace(dt, sm, player, vis, d, env); break;
      case ST.LADDER: this._ladder(dt, sm, player, vis, d); break;
      case ST.FRENZY: this._frenzy(dt, sm, player, vis, d); break;
      case ST.CHARGE: this._charge(dt, sm, player, vis); break;
      case ST.TIRED: this._tired(dt, vis); break;
      case ST.SEARCH: this._search(dt, sm); break;
      case ST.RELOCATE: if (this.follow(dt, 2.6)) { this.setState(ST.WANDER); this.pauseT = 2; } break;
      case ST.KILL: this._kill(dt, player, dx, dz, d); break;
      case ST.FLEE: if (this.follow(dt, 2.8)) { this.setState(ST.IDLE); } break;
      case ST.IDLE: this.curSpeed = approach(this.curSpeed, 0, dt * 6); this.posture = approach(this.posture, 1, dt); break;
      case ST.FORAGE: this._forageStep(dt, sm); break;
      case ST.FEED: this._feedStep(dt); break;
      case ST.REST: this._restStep(dt); break;
    }
    if (this.state !== ST.KILL && this.state !== ST.FLEE && this.state !== ST.IDLE) this._ambient(dt, player);
    this._hop(dt, player, same, d);
    this._animate(dt, player);
  }

  // Smell + close-range hearing. The closer it is, the surer it gets — darkness and crouching
  // don't hide your scent or your breathing. It also follows the trail you leave behind.
  _scent(dt, player, same, d) {
    this.trailT -= dt;
    if (this.trailT <= 0 && !player.script) {
      this.trailT = 1.5;
      const last = this.trail[this.trail.length - 1];
      if (!last || last.f !== player.floor || Math.hypot(last.x - player.pos.x, last.z - player.pos.z) > 1.5) {
        this.trail.push({ f: player.floor, x: player.pos.x, z: player.pos.z, t: this.t });
        if (this.trail.length > 50) this.trail.shift();
      }
    }
    this.smell = 0;
    if (this.dormant || this.trav || [ST.KILL, ST.FLEE, ST.RELOCATE].includes(this.state)) return;
    // smell + breathing: ~10 m (the meat in its jaws masks your scent while it eats)
    const range = (10 + 3 * this.hunger + 2 * this.aggression) * (this.state === ST.FEED ? 0.5 : 1);
    if (same && d < range) {
      const prox = 1 - d / range;
      this.smell = prox;
      const moving = player.speed > 0.5 ? (player.crouching ? 1.2 : 2) : 1;
      this.awareness = Math.min(1.5, this.awareness + (0.35 + 0.65 * prox) * 0.45 * moving * (1 + this.aggression) * dt);
      if (prox > 0.35) {
        const err = (1 - prox) * 4;
        this.lastSeen = { f: player.floor, x: player.pos.x + rand(-err, err) * dt * 10, z: player.pos.z + rand(-err, err) * dt * 10 };
        if (this.state !== ST.STALK && this.state !== ST.CHARGE) this.lostTime = Math.min(this.lostTime, 1.5);
        else this.lostTime = 0;
      }
      this.sniffT -= dt * (1 + prox * 2);
      if (this.sniffT <= 0) { this.sniffT = rand(2.5, 4.5); this.audio.sniff(this.headPos(), 0.35 + 0.4 * prox); this.headDown = 1; }
      if ((this.state === ST.WANDER || this.state === ST.SEARCH || this.state === ST.REST) && this.awareness > 0.3 && this.stateTime > 1.5) {
        this.setState(ST.INVESTIGATE);
        const err = (1 - prox) * 7;
        const g = this.nav.randomPointNear(player.pos.x + rand(-err, err), player.pos.z + rand(-err, err), 1.5) || { x: player.pos.x, z: player.pos.z };
        this.investigate = { f: player.floor, x: g.x, z: g.z }; this.goTo(this.investigate);
      }
      return;
    }
    // trail: crossing a fresh scent line makes it follow toward the newest point it can find
    if ((this.state === ST.WANDER || this.state === ST.SEARCH) && this.stateTime > 2) {
      for (let i = this.trail.length - 1; i >= 0; i--) {
        const p = this.trail[i];
        if (this.t - p.t > 50 + 40 * this.hunger) break;
        if (p.f === this.floor && Math.hypot(p.x - this.pos.x, p.z - this.pos.z) < 2.5) {
          const newer = this.trail.slice(i).filter((q) => q.f === this.floor);
          const tgt = newer[Math.min(newer.length - 1, 4)];
          this.audio.sniff(this.headPos(), 0.45);
          this.setState(ST.INVESTIGATE); this.investigate = { f: tgt.f, x: tgt.x, z: tgt.z }; this.goTo(this.investigate);
          break;
        }
      }
    }
  }

  // A flashlight in a dark mall is a beacon: even facing away, it notices the light moving on
  // walls and floor and comes to see what it is. Shining it right at it is faster.
  _beamCue(dt, player, same, d, env, vis) {
    const calm = [ST.WANDER, ST.INVESTIGATE, ST.SEARCH, ST.IDLE].includes(this.state);
    if (!player.flashlight || !same || this.dormant || !calm || vis > 0 || d > 50 + 15 * this.aggression) { this.beamT = Math.max(0, (this.beamT || 0) - dt); return; }
    if (!this.nav.lineClear(this.pos.x, this.pos.z, player.pos.x, player.pos.z, this.nav.opaque)) { this.beamT = Math.max(0, (this.beamT || 0) - dt); return; }
    this.beamT = (this.beamT || 0) + dt * (env.flashOnLion ? 3 : 1) * (1 + this.aggression);
    if (this.beamT < 1.4) return;
    this.beamT = 0;
    if (this.state === ST.INVESTIGATE && this.investigate && Math.hypot(this.investigate.x - player.pos.x, this.investigate.z - player.pos.z) < 6) return;
    const err = Math.min(8, d * 0.15);
    const g = this.nav.randomPointNear(player.pos.x + rand(-err, err), player.pos.z + rand(-err, err), 2) || { x: player.pos.x, z: player.pos.z };
    this.setState(ST.INVESTIGATE);
    this.heading = Math.atan2(player.pos.x - this.pos.x, player.pos.z - this.pos.z) * 0.5 + this.heading * 0.5;
    this.investigate = { f: player.floor, x: g.x, z: g.z }; this.goTo(this.investigate);
    this.awareness = Math.max(this.awareness, 0.25);
    if (Math.random() < 0.6) { this.audio.growl(this.headPos(), 0.6, 1.6); this.jawT = 0.8; }
  }
  // The man went up (or down) the service ladder. A lion can't climb a ladder and doesn't know
  // the building, so it can't simply take the escalators to where he went: it tries the
  // ladder, fails, and loses it.
  onPlayerLadder(f) {
    if (this.dormant || this.floor !== f || this.trav) return;
    const hunting = [ST.STALK, ST.CHARGE, ST.MENACE, ST.ALERT, ST.TIRED].includes(this.state) ||
      (this.knows && [ST.INVESTIGATE, ST.SEARCH].includes(this.state) && this.dist < 35);
    this.confusedT = 35;
    if (!hunting) return;
    const base = this.nav.randomPointNear(LADDER.x, LADDER.spotZ + 1.4, 0.6) || { x: LADDER.x, z: LADDER.spotZ + 1.4 };
    this.setState(ST.LADDER);
    this.lad = { phase: 'run', base, tries: 0, tryT: 0, sndT: 0 };
    this.lastSeen = { f: this.floor, x: base.x, z: base.z };
    if (!this.goTo({ f: this.floor, ...base })) this.setState(ST.FRENZY);
  }
  _ladder(dt, sm, player, vis, d) {
    const Lr = this.lad;
    if (vis > 0 && player.floor === this.floor) { this.awareness = 1.2; this.setState(ST.STALK); return; }
    if (Lr.phase === 'run') {
      const arrived = this.follow(dt, 7.2 * sm, 6);
      if (arrived || Math.hypot(this.pos.x - Lr.base.x, this.pos.z - Lr.base.z) < 0.8 || this.stateTime > 25) { Lr.phase = 'try'; Lr.tryT = 0; this.curSpeed = 0; }
      return;
    }
    // trying to climb: rear up against the ladder, claw at the rungs, slide back down
    this.curSpeed = approach(this.curSpeed, 0, dt * 10);
    this.turnToward(Math.atan2(LADDER.x - this.pos.x, LADDER.z - this.pos.z), dt, 6);
    Lr.tryT += dt;
    const T = 1.7, ph = Lr.tryT / T;
    if (ph < 0.3) this.rear = ph / 0.3;
    else if (ph < 0.75) this.rear = 1;
    else this.rear = Math.max(0.15, 1 - (ph - 0.75) / 0.25);
    Lr.sndT -= dt;
    if (ph > 0.3 && ph < 0.75 && Lr.sndT <= 0) {
      Lr.sndT = 0.35;
      const lp = { x: LADDER.x, y: this.floor * H + 2.2, z: LADDER.z };
      this.audio.scratch(lp, 0.8); this.audio.clank(lp, 0.5);
    }
    if (Lr.tryT >= T) {
      Lr.tryT = 0; Lr.tries++;
      this.audio.thump({ x: this.pos.x, y: this.pos.y, z: this.pos.z }, 0.7);
      if (Lr.tries === 1 || Lr.tries === 3) { this.audio.snarl(this.headPos(), 0.95); this.jawT = 1.2; }
      if (Lr.tries >= 3 + (Math.random() < 0.5 ? 1 : 0)) {
        this.rear = 0; this.roarCall(1.25, false);
        this.setState(ST.FRENZY);
      }
    }
  }
  // Frustrated: tears around the floor blindly, roaring and knocking things over, then gives up.
  _frenzy(dt, sm, player, vis, d) {
    if (!this.fz) this.fz = {};
    if (this.stateTime < dt * 1.5) { this.fz.dur = rand(9, 14); this.fz.sndT = 1.5; this.path = null; }
    if (vis > 0 && player.floor === this.floor && d < 15) { this.awareness = 1.3; this.setState(ST.CHARGE); return; }
    this.rear = 0;
    if (!this.path || !this.path.length) {
      const p = this.nav.randomPointNear(this.pos.x + rand(-22, 22), this.pos.z + rand(-10, 10), 6);
      if (p) this.path = this._find(this.pos.x, this.pos.z, p.x, p.z);
      this.route = [];
    }
    if (this.follow(dt, 6.2 * sm, 5)) this.path = null;
    this.fz.sndT -= dt;
    if (this.fz.sndT <= 0) {
      this.fz.sndT = rand(1.4, 2.6);
      const r = Math.random(), pos = { x: this.pos.x, y: this.pos.y + 1, z: this.pos.z };
      if (r < 0.3) this.roarCall(1.0, false);
      else if (r < 0.6) { this.audio.snarl(this.headPos(), 0.9); this.jawT = 1.1; }
      else this.audio.crash(pos, 0.7);
    }
    if (this.stateTime > this.fz.dur) {
      // lost him: search this floor around the ladder, and don't pick up his trail upstairs for a while
      this.lastSeen = { f: this.floor, x: LADDER.x, z: LADDER.spotZ + 4 };
      this.huntT = Math.max(this.huntT, 60);
      this.awareness = 0.3;
      this.setState(ST.SEARCH); this.searchLeft = 2;
    }
  }

  _pickWander(player) {
    const huntBias = this.knows ? (0.3 + 0.45 * this.aggression) * (this.sated > 0 ? 0.3 : 1) : 0;
    let f = this.floor;
    if (this.dormant) { const wp = pick(this.world.floors[f].wanderPoints.filter((w) => w.x > 10)) || pick(this.world.floors[f].wanderPoints); return { f, x: wp.x, z: wp.z }; }
    const playerFloorOk = player.floor < ROOF || this.allowRoof;
    if (Math.random() < huntBias && playerFloorOk) {
      f = player.floor;
      const p = this.navs[f].randomPointNear(player.pos.x, player.pos.z, lerp(22, 8, this.aggression));
      if (p) return { f, ...p };
    } else if (Math.random() < 0.35) {
      f = Math.floor(Math.random() * FLOORS);
      if (this.world.litFloors[f]) f = this.floor;
    }
    if (f === ROOF && !this.allowRoof) f = FLOORS - 1;
    const wp = pick(this.world.floors[f].wanderPoints);
    return { f, x: wp.x, z: wp.z, y: wp.y };
  }
  _wander(dt, sm, player) {
    this.posture = approach(this.posture, 0, dt);
    this.roarT -= dt;
    if (this.roarT <= 0) {
      this.roarT = rand(28, 50) * (1 - 0.5 * this.aggression) * (this.sated > 0 ? 1.6 : 1);
      if (!this.dormant) { this.roarCall(1.1, true); this.pauseT = 4; this.path = null; this.route = []; this.trav = null; }
    }
    if (this.knows && !this.trav) {
      this.huntT -= dt * (this.sated > 0 ? 0.4 : 1);
      if (this.huntT <= 0) { // picks up the scent
        this.huntT = lerp(70, 22, this.aggression);
        if (player.floor < ROOF || this.allowRoof) {
          const err = lerp(16, 4, this.aggression);
          const p = this.navs[player.floor].randomPointNear(player.pos.x + rand(-err, err), player.pos.z + rand(-err, err), 3);
          if (p) { this.setState(ST.INVESTIGATE); this.investigate = { f: player.floor, ...p }; this.goTo(this.investigate); return; }
        }
      }
    }
    if (this.pauseT > 0 && !this.trav) {
      this.pauseT -= dt; this.curSpeed = approach(this.curSpeed, 0, dt * 6); this.headDown = 1;
      return;
    }
    this.headDown = 0;
    if (!this.path && !this.trav && !this.route.length) {
      if (!this.goTo(this._pickWander(player))) this.pauseT = 1;
      return;
    }
    if (this.follow(dt, 1.6 * sm)) { this.path = null; this.route = []; this.pauseT = rand(1.5, 5) * (1 - 0.5 * this.aggression); }
  }
  _investigate(dt, sm) {
    this.posture = approach(this.posture, 0.3, dt);
    if (!this.looking) {
      if (!this.path && !this.trav && !this.route.length && this.investigate) this.goTo(this.investigate);
      // in the finale it's coming for you on the roof: a fast hunting lope; otherwise it walks
      const hunting = this.allowRoof && this.investigate?.f === ROOF;
      if (this.follow(dt, (hunting ? 4.2 : 2.1) * sm)) { this.looking = 4; }
    } else {
      this.looking -= dt; this.headDown = 1;
      this.curSpeed = approach(this.curSpeed, 0, dt * 6);
      this.heading = wrapAngle(this.heading + Math.sin(this.t * 1.3) * dt * 1.4);
      if (this.looking <= 0) { this.looking = 0; this.setState(ST.WANDER); this.pauseT = 1; }
    }
  }
  _alert(dt, player, vis, d) {
    this.looking = 0;
    this.curSpeed = approach(this.curSpeed, 0, dt * 6);
    this.posture = approach(this.posture, 0.5, dt * 2);
    if (this.lastSeen) this.turnToward(Math.atan2(this.lastSeen.x - this.pos.x, this.lastSeen.z - this.pos.z), dt, 2.5);
    if (this.awareness >= 1) this.setState(ST.STALK);
    else if (vis > 0 && player.sprinting && d < 16) this.setState(ST.CHARGE);
    else if (this.lostTime > 2.5 && this.lastSeen) { this.setState(ST.INVESTIGATE); this.investigate = this.lastSeen; this.goTo(this.lastSeen); }
    else if (vis > 0 && this.awareness < 0.15) this.setState(ST.WANDER);
  }
  _stalk(dt, sm, player, vis, d, env) {
    this.looking = 0;
    this.posture = approach(this.posture, 1, dt * 2);
    this.repathT -= dt;
    if (this.lastSeen && (this.repathT <= 0 || (!this.path && !this.trav))) { this.goTo(this.lastSeen); this.repathT = this.dist > 80 ? 1.6 : 0.6; }
    this.follow(dt, (1.3 + 0.6 * this.aggression) * sm);
    this.growlT -= dt;
    if (this.growlT <= 0) {
      this.growlT = rand(3, 6);
      if (d < 12 && Math.random() < 0.5) { this.audio.snarl(this.headPos(), 0.7); this.jawT = 1.1; }
      else { this.audio.growl(this.headPos(), 0.6, rand(1.4, 2.4)); this.jawT = 0.7; }
    }
    const chargeDist = 10 + 6 * this.aggression;
    if (vis > 0 && (d < chargeDist || player.sprinting || (env.flashOnLion && d < 18))) {
      // it doesn't always attack at once: often it circles you first, roaring with rage
      const pMenace = 0.8 - 0.45 * this.aggression - 0.2 * this.hunger + (this.sated > 0 ? 0.2 : 0);
      if (!player.sprinting && d > 4 && this.t - (this.lastMenace ?? -99) > 25 && Math.random() < pMenace) this.setState(ST.MENACE);
      else this.setState(ST.CHARGE);
    }
    else if (this.lostTime > 3.5) this.setState(ST.SEARCH);
  }
  // Menace: pace a circle around the man, head low, eyes on him, snarling; bluff lunges.
  // Running or stepping in -> real charge. Holding your ground with the light in its eyes may
  // make it back off (less likely as the hunt grows wilder).
  _menace(dt, sm, player, vis, d, env) {
    const M = this.men;
    this.posture = approach(this.posture, 0.6, dt * 2);
    M.t += dt;
    if (vis > 0) M.lost = 0; else M.lost += dt;
    if (env.flashOnLion && !player.sprinting && d < 9) M.nerve += dt; else M.nerve = Math.max(0, M.nerve - dt * 0.5);
    // exits
    if (player.sprinting && vis > 0) { this.setState(ST.CHARGE); return; }
    if (d < 3.2 && !M.lunge) { this.setState(ST.CHARGE); return; }
    if (M.lost > 2.5) { this.setState(ST.SEARCH); return; }
    if (M.nerve > 1.5) M.dur = Math.max(M.dur, M.t + 1.5); // a stare-down holds it in place
    if (M.nerve > 5 && !M.decided) { M.decided = true; if (Math.random() >= 0.6 - 0.5 * this.aggression - 0.3 * this.hunger + (this.sated > 0 ? 0.3 : 0)) { this.setState(ST.CHARGE); return; } }
    if (M.decided && M.nerve > 5) {
      this.audio.growl(this.headPos(), 0.8, 2.2); this.jawT = 1.2;
      // cowed: slinks away out of sight (ignores you while retreating), then resumes hunting
      const ax = this.pos.x - player.pos.x, az = this.pos.z - player.pos.z, al = Math.hypot(ax, az) || 1;
      const away = this.navs[this.floor].randomPointNear(this.pos.x + ax / al * 18, this.pos.z + az / al * 18, 6);
      this.setState(ST.RELOCATE);
      if (!away || !this.goTo({ f: this.floor, ...away })) this.goTo(pick(this.world.floors[this.floor].wanderPoints) && { f: this.floor, ...pick(this.world.floors[this.floor].wanderPoints) });
      this.awareness = 0.3; this.lastMenace = this.t; return;
    }
    if (M.t > M.dur) { this.setState(ST.CHARGE); return; }
    // bluff lunge: a few fast steps at you, then stop dead and snarl
    if (M.lunge) {
      M.lunge -= dt;
      const dx = player.pos.x - this.pos.x, dz = player.pos.z - this.pos.z;
      this.turnToward(Math.atan2(dx, dz), dt, 8);
      if (d > 3.6) { this.path = [{ x: player.pos.x, z: player.pos.z }]; this.route = []; this.follow(dt, 6.5 * sm, 8); }
      else this.curSpeed = approach(this.curSpeed, 0, dt * 14);
      if (M.lunge <= 0) { M.lunge = 0; this.audio.snarl(this.headPos(), 0.95); this.jawT = 1.3; M.growlT = 2; }
      return;
    }
    M.lungeT -= dt;
    if (M.lungeT <= 0 && d > 4.5 && d < 9) { M.lunge = 0.55; M.lungeT = rand(3.5, 6); return; }
    // circle: aim for a point on the ring a little ahead of the current angle
    let ang = Math.atan2(this.pos.z - player.pos.z, this.pos.x - player.pos.x) + M.dir * 0.55;
    let tx = player.pos.x + Math.cos(ang) * M.r, tz = player.pos.z + Math.sin(ang) * M.r;
    if (!this.nav.free(tx, tz) || !this.nav.lineClear(this.pos.x, this.pos.z, tx, tz, this.nav.blocked, 0.5)) {
      M.dir = -M.dir; M.blockT = (M.blockT || 0) + dt;
      ang = Math.atan2(this.pos.z - player.pos.z, this.pos.x - player.pos.x) + M.dir * 0.55;
      tx = player.pos.x + Math.cos(ang) * M.r; tz = player.pos.z + Math.sin(ang) * M.r;
    }
    this.path = [{ x: tx, z: tz }]; this.route = [];
    this.follow(dt, 1.5 * sm, 3);
    M.growlT -= dt;
    if (M.growlT <= 0) {
      M.growlT = rand(2.2, 4);
      const r = Math.random();
      if (r < 0.45) { this.audio.snarl(this.headPos(), 0.85); this.jawT = 1.2; }
      else if (r < 0.85) { this.audio.growl(this.headPos(), 0.8, rand(1.6, 2.6)); this.jawT = 0.9; }
      else { this.roarCall(1.1, false); }
    }
  }
  _charge(dt, sm, player, vis) {
    this.posture = approach(this.posture, 0, dt * 4);
    this.repathT -= dt;
    const tgt = vis > 0 ? { f: player.floor, x: player.pos.x, z: player.pos.z } : this.lastSeen;
    if (tgt && (this.repathT <= 0 || (!this.path && !this.trav))) { this.goTo(tgt); this.repathT = this.dist > 60 ? 1 : 0.25; }
    if (vis > 0 && !this.trav && this.nav.lineClear(this.pos.x, this.pos.z, player.pos.x, player.pos.z, this.nav.blocked, 0.3)) {
      this.route = []; this.path = [{ x: player.pos.x, z: player.pos.z }];
    }
    const arrived = this.follow(dt, 8.6 * sm, 6);
    this.burst -= dt;
    if (this.burst <= 0) this.setState(ST.TIRED);
    else if (vis === 0 && arrived) this.setState(ST.SEARCH);
  }
  _tired(dt, vis) {
    this.tiredT -= dt;
    if (this.lastSeen && !this.path && !this.trav) this.goTo(this.lastSeen);
    this.follow(dt, 1.6);
    if (this.tiredT <= 0) {
      if (vis > 0) { this.awareness = 1.2; this.setState(ST.STALK); } else this.setState(ST.SEARCH);
    }
  }
  _search(dt, sm) {
    this.posture = approach(this.posture, 0.3, dt);
    if (this.pauseT > 0) { this.pauseT -= dt; this.curSpeed = approach(this.curSpeed, 0, dt * 6); this.headDown = 1; return; }
    this.headDown = 0;
    if (!this.path && !this.trav && !this.route.length) {
      if (this.searchLeft <= 0) { this.awareness = Math.min(this.awareness, 0.3); this.setState(ST.WANDER); this.pauseT = 1; return; }
      const c = this.lastSeen || { f: this.floor, x: this.pos.x, z: this.pos.z };
      const p = this.navs[c.f].randomPointNear(c.x, c.z, 8) || c;
      this.goTo({ f: c.f, x: p.x, z: p.z }); this.searchLeft--;
      if (!this.path && !this.route.length) this.pauseT = 1;
      return;
    }
    if (this.follow(dt, 1.9 * sm)) { this.path = null; this.route = []; this.pauseT = rand(0.8, 2); }
  }
  _kill(dt, player, dx, dz, d) {
    this.turnToward(Math.atan2(dx, dz), dt, 10);
    const stop = (this.headReach || 1.3) + 0.45;
    if (d > stop) {
      const s = Math.min(d - stop, 5 * dt);
      this.pos.x += (dx / d) * s; this.pos.z += (dz / d) * s; this.curSpeed = 5;
    } else this.curSpeed = approach(this.curSpeed, 0, dt * 10);
    this.jawT = 1;
  }
  flee(target) { this.setState(ST.FLEE); this.goTo(target); }

  // It bounds onto low furniture in its way, and if you climb onto something to get away it
  // simply jumps up after you (a lion clears 2 m without trying).
  _hop(dt, player, same, d) {
    if (this.trav) { this.hopY = 0; this.walkY = 0; return; }
    const cols = this.world.floors[this.floor].colliders;
    // the walkable level it's on (stairs, cinema tiers, a mezzanine deck); it leaps from there
    this.walkY = supportAt(this.pos.x, this.pos.z, (this.hopY || 0) + 0.45, cols, 0.25, true);
    let target = supportAt(this.pos.x, this.pos.z, this.walkY + LION_LEAP + 0.05, cols, 0.25);
    if (same && player.lift > 0.3 && d < 2.4 && (this.state === ST.CHARGE || this.state === ST.KILL)) target = Math.max(target, Math.min(player.lift, 2.1));
    const prev = this.hopY || 0;
    this.hopY = target > prev ? Math.min(target, prev + dt * 7) : Math.max(target, prev - dt * 6);
    if (this.hopY - prev > 0.02 && prev < 0.05 && this.dist < 30) this.audio.thump({ x: this.pos.x, y: this.pos.y, z: this.pos.z }, 0.4);
    this.pos.y = this.floor * H + this.hopY;
  }

  // ---- hunger & food ----------------------------------------------------------------------
  // It escaped from the show hungry. Hunger builds slowly (it never goes down on its own); when
  // it's hungry enough and not busy with you it goes looking for food: butchers and grills, the
  // food court kitchens, the food trucks... or the raw meat you throw. While it eats its senses
  // are dulled (head down, mouth full); after a real meal it's sated for a few minutes: lazier,
  // less curious, more likely to bluff than to charge.
  _foodCheck(dt) {
    this.foodT -= dt;
    if (this.foodT > 0) return;
    this.foodT = 1;
    if (this.dormant || this.trav) return;
    const calm = [ST.WANDER, ST.INVESTIGATE, ST.SEARCH, ST.IDLE, ST.REST].includes(this.state);
    // thrown meat: a strong, fresh smell that carries between floors
    let best = null, bd = Infinity;
    for (const m of this.meats) {
      if (m.eaten || !m.landed || (m.f === ROOF && !this.allowRoof)) continue;
      const d = Math.hypot(m.x - this.pos.x, m.z - this.pos.z) + Math.abs(m.f - this.floor) * 12;
      if (d < (30 + 30 * this.hunger) * (this.sated > 0 ? 0.5 : 1) && d < bd) { best = m; bd = d; }
    }
    if (best && this.feed?.meat !== best) {
      // even mid-hunt a hungry lion can be bought off with meat, if you're not right in front of it
      const tempted = calm || this.state === ST.FORAGE ||
        ([ST.ALERT, ST.STALK, ST.SEARCH].includes(this.state) && this.hunger > 0.45 && this.dist > 7);
      if (tempted && (this.state !== ST.FORAGE || !this.feed?.meat)) { this._forage({ f: best.f, x: best.x, z: best.z, meat: best, dur: rand(12, 18), meal: 0.45 }); return; }
    }
    if (this.state === ST.WANDER && this.hunger > 0.5 && this.sated <= 0 && this.stateTime > 3 && Math.random() < 0.12) {
      let sp = null, sd = Infinity;
      for (const s of this.world.foodSpots) {
        if (s.left <= 0 || s.f === ROOF) continue;
        const d = (Math.hypot(s.x - this.pos.x, s.z - this.pos.z) + Math.abs(s.f - this.floor) * 40) * rand(0.6, 1.4);
        if (d < sd) { sd = d; sp = s; }
      }
      if (sp) this._forage({ f: sp.f, x: sp.x, z: sp.z, spot: sp, dur: rand(25, 40), meal: 0.75 });
    }
  }
  _forage(target) {
    const p = this.navs[target.f]?.randomPointNear(target.x, target.z, 1.5);
    if (p) { target.ex = p.x; target.ez = p.z; } else { target.ex = target.x; target.ez = target.z; }
    this.setState(ST.FORAGE); this.feed = target;
    if (!this.goTo({ f: target.f, x: target.ex, z: target.ez })) { this.feed = null; this.setState(ST.WANDER); this.pauseT = 1; return; }
    this.audio.sniff(this.headPos(), 0.5); this.headDown = 1;
  }
  _forageStep(dt, sm) {
    const F = this.feed;
    if (!F || F.meat?.eaten) { this.feed = null; this.setState(ST.WANDER); return; }
    this.posture = approach(this.posture, 0.2, dt);
    if (this.stateTime > 1.5) this.headDown = 0;
    if (!this.path && !this.trav && !this.route.length) this.goTo({ f: F.f, x: F.ex, z: F.ez });
    const near = this.floor === F.f && !this.trav && Math.hypot(F.ex - this.pos.x, F.ez - this.pos.z) < 1.2;
    // it trots to fresh meat; it strolls to the kitchens
    if (this.follow(dt, (F.meat ? 2.8 : 2.1) * sm) || near) {
      this.setState(ST.FEED); this.feed = F; this.feedT = F.dur; this.chewT = 0.6; this.headUpT = 0;
      this.hooks.onFeed?.(this, F);
      return;
    }
    if (this.stateTime > 150) { this.feed = null; this.setState(ST.WANDER); }
  }
  _feedStep(dt) {
    const F = this.feed;
    this.curSpeed = approach(this.curSpeed, 0, dt * 8);
    this.posture = approach(this.posture, 0.85, dt * 2);
    this.headUpT = (this.headUpT || 0) - dt;
    this.headDown = this.headUpT > 0 ? 0 : 1;
    if (!F) { this.setState(ST.WANDER); return; }
    if (this.stateTime < 1) this.turnToward(Math.atan2(F.x - this.pos.x, F.z - this.pos.z), dt, 3);
    if (F.meat && !F.meat.eaten && this.stateTime > 0.8) { F.meat.eaten = true; this.hooks.onMeatEaten?.(F.meat); }
    if (!F.placed && this.stateTime > 1) { // what it's tearing at ends up on the floor under its jaws
      F.placed = true;
      this.hooks.onRemains?.({ f: this.floor, x: this.pos.x + Math.sin(this.heading) * 1.2, z: this.pos.z + Math.cos(this.heading) * 1.2, big: !F.meat });
    }
    this.chewT -= dt;
    if (this.chewT <= 0 && this.headUpT <= 0) {
      this.chewT = rand(1.0, 2.4);
      this.audio.feeding(this.headPos(), this.dist < 50 ? 1 : 0.6); this.jawT = 0.45;
      if (Math.random() < 0.25) this.audio.growl(this.headPos(), 0.35, 1.2);
    }
    this.hunger = Math.max(0, this.hunger - (F.meal / F.dur) * dt);
    this.feedT -= dt;
    if (this.feedT <= 0) {
      if (F.spot) F.spot.left--;
      this.sated = F.meat ? 60 : rand(150, 210);
      this.feed = null;
      this.setState(ST.REST); this.restT = F.meat ? rand(3, 6) : rand(15, 25);
      if (!F.meat && Math.random() < 0.6) this.audio.growl(this.headPos(), 0.5, 3); // a long contented rumble
    }
  }
  _restStep(dt) {
    this.curSpeed = approach(this.curSpeed, 0, dt * 6);
    this.posture = approach(this.posture, 1, dt);
    this.restT -= dt;
    if (this.restT <= 0) { this.setState(ST.WANDER); this.pauseT = 2; }
  }

  // The lion is never silent for long: breathing, growls, claws on shutters, things knocked over.
  _ambient(dt, player) {
    const pos = { x: this.pos.x, y: this.pos.y + 1, z: this.pos.z };
    if (this.curSpeed > 0.3) {
      this.stepAcc += this.curSpeed * dt;
      const stride = this.curSpeed > 4.5 ? 1.6 : 0.9;
      if (this.stepAcc > stride) {
        this.stepAcc = 0;
        if (this.dist < 40) this.audio.thump({ ...pos, y: this.pos.y }, this._vol(this.curSpeed > 4.5 ? 0.9 : 0.22, player));
        if (this.dist < 30 && Math.random() < (this.curSpeed > 4.5 ? 0.8 : 0.3)) this.audio.chain(pos, this._vol(this.curSpeed > 4.5 ? 0.35 : 0.16, player));
      }
    }
    // charging: hard, rasping huffs between the roars
    this.huffT = (this.huffT || 0) - dt;
    if (this.state === ST.CHARGE && this.stateTime > 1.6 && this.huffT <= 0 && this.dist < 45) {
      this.huffT = rand(3.2, 4.5); this.audio.huff(this.headPos(), this._vol(0.85, player)); this.jawT = 0.9;
    }
    this.breathT -= dt;
    if (this.breathT <= 0) {
      this.breathT = this.state === ST.TIRED ? 0.9 : rand(2.2, 3.6);
      if (this.dist < 16 || this.state === ST.TIRED) this.audio.pant(this.headPos(), this.state === ST.TIRED ? 0.6 : 0.3);
    }
    this.ambT -= dt;
    if (this.ambT <= 0 && (this.dormant || this.state === ST.FEED || this.state === ST.REST)) { this.ambT = rand(10, 20); return; }
    if (this.ambT <= 0) {
      this.ambT = rand(6, 14) * (1 - 0.5 * this.aggression);
      const r = Math.random(), v = this._vol(1, player);
      if (r < 0.3) { this.audio.growl(this.headPos(), 0.55 * v + 0.05, rand(1.2, 2.2)); this.jawT = 0.8; }
      else if (r < 0.5) this.audio.scratch(pos, 0.45 * v + 0.05);
      else if (r < 0.65) this.audio.crash(pos, 0.5 * v + 0.05);
      else if (r < 0.85) this.audio.pant(this.headPos(), 0.4 * v + 0.05);
      else this.audio.thump(pos, 0.5 * v + 0.05);
    }
  }

  _animate(dt, player) {
    const m = this.m;
    m.root.position.copy(this.pos);
    m.root.rotation.y = this.heading;
    const sp = this.curSpeed, st = this.state;
    const gallop = sp > 4.5;
    // stride frequency: walk ~0.9 Hz, gallop ~2.3 Hz
    this.gait += dt * (gallop ? 2.3 + sp * 0.08 : sp > 0.05 ? 0.35 + sp * 0.33 : 0) * Math.PI * 2;
    const amp = sp > 0.05 ? Math.min(gallop ? 0.95 : 0.55, 0.15 + sp * 0.17) : 0;
    this.ampS = approach(this.ampS, amp, dt * 4);
    const c = this.posture;                         // 0 upright .. 1 crouched stalk
    const kill = st === ST.KILL;
    const killT = kill ? Math.min(1, this.stateTime * 4) : 0;
    const off = gallop ? [0.5, 0.6, 0, 0.1] : [0.25, 0.75, 0, 0.5]; // LF RF LH RH (cycle fractions)
    m.legs.forEach((leg, i) => {
      const p = this.gait + off[i] * Math.PI * 2;
      const sw = Math.sin(p) * this.ampS;          // + = foot back
      const lift = Math.max(0, -Math.cos(p)) * this.ampS; // swing phase lift
      if (leg.front) {
        leg.hip.rotation.x = sw + 0.45 * c - 1.3 * killT;
        leg.knee.rotation.x = lift * 1.4 - 0.9 * c + 0.2 * killT;
        leg.ankle.rotation.x = -lift * 0.8 + 0.45 * c - 0.6 * killT;
      } else {
        leg.hip.rotation.x = sw * 0.9 - 0.35 * c - 0.25 * killT;
        leg.knee.rotation.x = -lift * 0.8 + 0.7 * c - 0.3 * killT;
        leg.ankle.rotation.x = lift * 1.2 - 0.35 * c + 0.4 * killT;
      }
    });
    m.claws.forEach((cg) => { cg.scale.setScalar(approach(cg.scale.x, kill || st === ST.CHARGE ? 1 : 0.4, dt * 6)); });
    // body: lowered in the stalk, rocking spine in the gallop, rearing in the pounce
    const bob = gallop ? Math.sin(this.gait * 2) * 0.06 : Math.abs(Math.sin(this.gait)) * 0.025 * (sp > 0.05 ? 1 : 0);
    const breathe = Math.sin(this.t * (st === ST.TIRED ? 9 : 2.0));
    this.rearS = approach(this.rearS || 0, st === ST.LADDER ? (this.rear || 0) : 0, dt * 5);
    const rear = this.rearS, scrab = rear > 0.6 ? Math.sin(this.t * 22) * 0.25 : 0;
    m.torso.position.y = 0.98 - 0.28 * c + bob + 0.25 * killT + 0.55 * rear;
    m.torso.position.z = 0.4 * killT;
    m.torso.rotation.x = gallop ? Math.sin(this.gait) * 0.09 : -0.55 * killT + 0.04 * c - 1.0 * rear;
    m.torso.rotation.z = gallop ? 0 : Math.sin(this.gait) * 0.025 * this.ampS;
    m.torso.scale.set(1 + breathe * 0.012, 1 + breathe * 0.018, 1);
    // head + neck
    this.roarPose -= dt;
    let look = 0;
    if ([ST.ALERT, ST.STALK, ST.CHARGE, ST.KILL, ST.MENACE].includes(st) && player.floor === this.floor) {
      look = clamp(wrapAngle(Math.atan2(player.pos.x - this.pos.x, player.pos.z - this.pos.z) - this.heading), st === ST.MENACE ? -1.5 : -0.9, st === ST.MENACE ? 1.5 : 0.9);
    } else if (sp < 0.3) look = Math.sin(this.t * 0.4) * 0.6; // scanning
    let neckX = 0.12 + Math.sin(this.gait) * 0.04 * (sp > 0.05 ? 1 : 0);
    if (this.headDown) neckX = 0.55 + Math.sin(this.t * 7) * 0.05;        // sniffing the floor
    if (st === ST.FEED && !(this.headUpT > 0)) neckX = 0.7 + Math.max(0, Math.sin(this.t * 3.1)) * 0.14 + Math.sin(this.t * 11) * 0.03; // tearing at the meat
    if (c > 0.3) neckX = lerp(neckX, 0.42, c);                              // head low, level with the shoulders
    if (gallop) neckX = 0.25;
    if (this.roarPose > 0) neckX = -0.35;                                   // head thrown up to roar
    if (kill) neckX = 0.1;
    m.neck.rotation.x = approach(m.neck.rotation.x, neckX, dt * 3);
    m.neck.rotation.y = approach(m.neck.rotation.y, look * 0.5, dt * 3);
    m.head.rotation.y = approach(m.head.rotation.y, look * 0.5, dt * 4);
    m.head.rotation.x = approach(m.head.rotation.x, this.roarPose > 0 ? -0.1 : c * 0.1, dt * 3);
    this.jawT -= dt;
    const jawOpen = this.jawT > 0 ? (this.roarPose > 0 || kill ? 0.75 : 0.5) : st === ST.STALK || st === ST.CHARGE ? 0.12 + 0.05 * Math.sin(this.t * 3) : 0.03;
    m.jaw.rotation.x = approach(m.jaw.rotation.x, jawOpen, dt * 7);
    const flat = [ST.STALK, ST.CHARGE, ST.KILL, ST.ALERT, ST.MENACE, ST.LADDER, ST.FRENZY].includes(st) ? 1 : 0;
    m.ears.forEach((e, i) => {
      e.rotation.x = approach(e.rotation.x, flat * 0.9, dt * 5);
      e.rotation.z = approach(e.rotation.z, (i ? -1 : 1) * (flat * 0.6 + 0.1 * Math.sin(this.t * 0.7 + i)), dt * 5);
    });
    // tail: lazy sway, lashing when agitated, tip flicks
    const agit = [ST.STALK, ST.CHARGE, ST.ALERT, ST.MENACE, ST.LADDER, ST.FRENZY].includes(st) ? 1 : 0;
    m.tail.forEach((sg, i) => {
      const k = i / m.tail.length;
      sg.rotation.x = i === 0 ? (gallop ? -0.2 : -0.75 + 0.3 * agit) : 0.12 + 0.05 * Math.sin(this.t * 2 + i) + (i > 7 ? -0.15 : 0);
      sg.rotation.y = Math.sin(this.t * (1.2 + agit * 4) - i * 0.5) * (0.06 + 0.12 * agit) * (0.5 + k);
    });
    // the chain swings with the stride
    m.chainLinks.forEach((l, i) => {
      l.rotation.x = Math.sin(this.gait * 2 + i * 0.6) * 0.25 * this.ampS - (sp * 0.05) * (i === 0 ? 1 : 0);
      l.rotation.z = Math.sin(this.gait + i) * 0.15 * this.ampS;
    });
    if (this.gltf) {
      const gl = this.gltf;
      // moonlit sheen grows with distance so its silhouette reads far down a dark corridor
      const sheen = 0.06 + 0.3 * clamp((this.dist - 10) / 35, 0, 1) * (player.floor === this.floor ? 1 : 0);
      for (const sm2 of this.sheenMats || []) sm2.emissiveIntensity = sheen;
      if (gl.action) gl.action.timeScale = 1;
      gl.mixer.update(dt);
      const J = gl.joints, _q = this._q || (this._q = new THREE.Quaternion());
      const turn = (j, side, up = 0, roll = 0) => {
        if (!j) return;
        if (!j.animated) j.b.quaternion.copy(j.rest);
        if (side) j.b.quaternion.multiply(_q.setFromAxisAngle(j.side, side));
        if (up) j.b.quaternion.multiply(_q.setFromAxisAngle(j.up, up));
        if (roll) j.b.quaternion.multiply(_q.setFromAxisAngle(j.fwd, roll));
      };
      // legs order in the procedural rig: LF, RF, LH, RH (same as J.legs)
      m.legs.forEach((leg, i) => {
        const [a, b, cc] = J.legs[i];
        if (rear > 0.05) { // reared up on the ladder: forepaws high on the rungs, scrabbling
          if (leg.front) { turn(a, -1.5 * rear + scrab * (leg.side > 0 ? 1 : -1)); turn(b, 0.5 * rear); turn(cc, -0.4 * rear); }
          else { turn(a, 0.5 * rear); turn(b, -0.2 * rear); turn(cc, 0.3 * rear); }
          return;
        }
        if (kill) { // forelegs reach out to the sides, claws first; hind legs bunched to spring
          const kt = killT;
          if (leg.front) { turn(a, -0.75 * kt, 0, leg.side * 0.35 * kt); turn(b, 0.25 * kt); turn(cc, -0.5 * kt); }
          else { turn(a, -0.35 * kt); turn(b, 0.55 * kt); turn(cc, -0.3 * kt); }
          return;
        }
        turn(a, leg.hip.rotation.x); turn(b, leg.knee.rotation.x); turn(cc, leg.ankle.rotation.x);
      });
      turn(J.spine, kill ? 0 : m.torso.rotation.x * 0.5);
      turn(J.neck, (m.neck.rotation.x - 0.12) * 0.6, m.neck.rotation.y * 0.6);
      turn(J.neck1, (m.neck.rotation.x - 0.12) * 0.4, m.neck.rotation.y * 0.4);
      // attack face: snarling jaw on the charge; on the kill a wide gape, then snapping bites,
      // head cocked and thrashing
      let jaw = m.jaw.rotation.x * 0.9, hx = m.head.rotation.x, hy = m.head.rotation.y, roll = 0;
      if (st === ST.CHARGE) {
        jaw = Math.max(jaw, 0.4 + 0.12 * Math.sin(this.t * 11) + 0.08 * Math.sin(this.t * 23));
        hx -= 0.12; roll = Math.sin(this.t * 1.7) * 0.08; // head up, face to you
      } else if (kill) {
        const kt = this.stateTime;
        jaw = kt < 0.75 ? Math.min(1.05, kt * 3) : 0.25 + 0.8 * Math.abs(Math.sin((kt - 0.75) * 9));
        hx += -0.3 * Math.min(1, kt * 2);
        roll = 0.3 * Math.min(1, kt * 3) + (kt > 0.75 ? Math.sin(kt * 31) * 0.12 : 0);
        hy += kt > 0.75 ? Math.sin(kt * 23) * 0.1 : 0;
      } else if (st === ST.LADDER && rear > 0.05) {
        hx -= 0.35 * rear; jaw = Math.max(jaw, 0.35 + 0.15 * Math.sin(this.t * 9));
      } else if (st === ST.FRENZY) {
        jaw = Math.max(jaw, 0.3 + 0.1 * Math.sin(this.t * 7));
      } else if (st === ST.MENACE) {
        jaw = Math.max(jaw, 0.28 + 0.1 * Math.sin(this.t * 5)); hx -= 0.05;
      } else if (st === ST.STALK && this.dist < 10) {
        jaw = Math.max(jaw, 0.18 + 0.06 * Math.sin(this.t * 4)); // lips parted, fangs showing
      }
      turn(J.head, hx, hy, roll);
      turn(J.jaw, jaw);
      J.tail.forEach((j, i) => { const sg = m.tail[Math.min(m.tail.length - 1, i * 2 + 1)]; turn(j, (sg.rotation.x - 0.12) * 0.5, sg.rotation.y * 1.6); });
      // rearing pivots about the hind feet (~1 m behind centre): lift and pull back to keep them planted
      const ra = 0.95 * rear;
      gl.wrap.position.y = -0.22 * c + bob * 0.5 + 0.12 * killT + 1.0 * Math.sin(ra);
      gl.wrap.rotation.x = -0.12 * killT - ra;
      gl.wrap.position.z = -1.0 * (1 - Math.cos(ra));
    }
    m.eyeMat.emissiveIntensity = 0.3 + 6 * this.eyeShine;
    const rage = st === ST.CHARGE || kill || st === ST.MENACE ? 1 : st === ST.STALK ? 0.35 : 0;
    this.rageS = approach(this.rageS || 0, rage, dt * 3);
    m.eyeSpriteMat.color.setRGB(0.85 + 0.15 * this.rageS, 1 - 0.6 * this.rageS, 0.48 - 0.4 * this.rageS);
    const facing = clamp((Math.sin(this.heading) * (player.pos.x - this.pos.x) + Math.cos(this.heading) * (player.pos.z - this.pos.z)) / Math.max(0.1, this.dist), 0, 1);
    m.eyeSpriteMat.depthTest = !this.gltf;
    m.eyeSpriteMat.opacity = Math.min(1, 0.06 * (player.floor === this.floor ? 1 : 0) + this.eyeShine + 0.75 * this.rageS) * (this.gltf ? facing : 1);
  }
}
