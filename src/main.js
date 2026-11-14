import * as THREE from 'three';
import {
  H, FLOORS, ROOF, TOP, GROUND, FLOOR_NAME, FLOOR_SHORT, LADDER, ELEV, OPS, START, HELIPAD, ENTRANCE, XMIN, XMAX, ZMIN, ZMAX, COR,
  inFootprint, wingPt, WING_SLOTS, SW, areaName, VOIDS, CITY, CITY_EXT, CROSS, CROSS_HW, EXT, walkGround, outdoors,
} from './config.js';
import { createPipeline, makeEnvironment, enhanceMaterials, torchCookie, Quality, TorchBeam } from './gfx.js';
import { buildWorld } from './world.js';
import { NavGrid } from './nav.js';
import { Player } from './player.js';
import { CameraRig } from './cameraRig.js';
import { LightPool } from './lights.js';
import { AudioEngine } from './audio.js';
import { Music } from './music.js';
import { Lion, ST } from './lion.js';
import { Input } from './input.js';
import { Hud } from './hud.js';
import { pointBlocked } from './physics.js';
import { glowTexture } from './textures.js';
import { clamp, rand, pick, shuffle, inRect, lerp } from './util.js';

// ------------------------------------------------------------------ renderer / scene
const canvas = document.getElementById('game');
const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, powerPreference: 'high-performance' });
renderer.setPixelRatio(Math.min(devicePixelRatio, 1.5));
renderer.setSize(innerWidth, innerHeight);
renderer.shadowMap.enabled = true;
renderer.shadowMap.type = THREE.PCFSoftShadowMap;
renderer.toneMapping = THREE.ACESFilmicToneMapping;
renderer.toneMappingExposure = 1.3;

const scene = new THREE.Scene();
scene.background = new THREE.Color(0x03050b);
scene.fog = new THREE.FogExp2(0x02040a, 0.05);
const camera = new THREE.PerspectiveCamera(60, innerWidth / innerHeight, 0.05, 2000);
// post: MSAA, ambient occlusion, bloom on neon/lamps/flares, tone mapping, colour grade
const pipe = createPipeline(renderer, scene, camera);
const composer = pipe.composer;
const quality = new Quality(renderer, pipe, (name) => hud?.toast(`Graphics lowered to ${name} to keep the frame rate up (P to change)`));
addEventListener('resize', () => {
  quality.resize();
  camera.aspect = innerWidth / innerHeight; camera.updateProjectionMatrix();
});

// neon signs are drawn with web fonts: make sure they're loaded before the mall is built
await Promise.race([
  Promise.all(['Pacifico', 'Yellowtail', 'Monoton', 'Tilt Neon', 'Kaushan Script', 'Righteous', 'Oswald']
    .map((f) => document.fonts.load(`64px "${f}"`).catch(() => null))),
  new Promise((r) => setTimeout(r, 4000)),
]);
const _t0 = performance.now();
const world = buildWorld(scene);
enhanceMaterials(scene, renderer, makeEnvironment(renderer));
const _t1 = performance.now();
world.litFloors = new Array(ROOF + 1).fill(false);
world.hatchOpen = false;
const navs = world.floors.map((B, f) => {
  // the ground floor is street level: its grid covers the city around the mall
  const n = f === GROUND ? new NavGrid(-CITY_EXT - 1, -CITY_EXT - 1, CITY_EXT + 1, CITY_EXT + 1, 0.5) : new NavGrid(XMIN - 1, ZMIN - 1, XMAX + 1, ZMAX + 1, 0.5);
  n.build(B.colliders, B.navBlocks, 0.5, f === GROUND ? walkGround : inFootprint);
  return n;
});
const floorColliders = world.floors.map((B) => B.colliders);
// street level: inside and outside are joined only by the emergency exits, once they're smashed
navs[GROUND].setRegions((x, z) => (outdoors(x, z) ? 2 : 1), world.doors.filter((d) => d.exit).map((d) => ({ x: d.x, z: d.z, n: d.n, open: () => d.broken })));
console.log(`mall built in ${Math.round(_t1 - _t0)} ms, nav grids in ${Math.round(performance.now() - _t1)} ms`);

// ------------------------------------------------------------------ lights
const hemi = new THREE.HemisphereLight(0x5a6c98, 0x14100c, 0.2); scene.add(hemi);
const moonShaft = new THREE.SpotLight(0x8aa6ff, 5, 0, 0.17, 0.6, 0);
moonShaft.position.set(0, 34, 0); moonShaft.target.position.set(0.5, 0, 0.3); scene.add(moonShaft, moonShaft.target);
const moonDir = new THREE.DirectionalLight(0x9fb4ff, 0);
moonDir.position.set(-60, 90, -50); moonDir.target.position.set(0, 30, 0); scene.add(moonDir, moonDir.target);
const flashlight = new THREE.SpotLight(0xfff0d8, 0, 60, 0.48, 0.55, 0.7); // slow fall-off: a strong torch that throws down a corridor
flashlight.map = torchCookie(); flashlight.castShadow = true; flashlight.shadow.mapSize.set(1024, 1024);
flashlight.shadow.camera.near = 0.2; flashlight.shadow.camera.far = 58; flashlight.shadow.bias = -0.0004;
scene.add(flashlight, flashlight.target);
const beam = new TorchBeam(scene, 0.48);
// moonlight casts shadows outdoors and on the roof (trees, lamp posts, the lion, you)
moonDir.castShadow = true; moonDir.shadow.mapSize.set(2048, 2048);
Object.assign(moonDir.shadow.camera, { left: -55, right: 55, top: 55, bottom: -55, near: 1, far: 420 });
moonDir.shadow.bias = -0.0006; moonDir.shadow.normalBias = 0.04; moonDir.shadow.autoUpdate = false;
const spill = new THREE.PointLight(0xffe8c8, 0, 5, 2); scene.add(spill);
const heliSpot = new THREE.SpotLight(0xffffff, 0, 80, 0.3, 0.4, 1); scene.add(heliSpot, heliSpot.target);
const pool = new LightPool(scene, world.lightSources, 10);
// moonlight shafts through the atrium and every court light well (visual, additive)
for (const v of VOIDS) {
  const w = v.maxX - v.minX, d = v.maxZ - v.minZ, r = Math.min(w, d) * 0.28;
  const shaft = new THREE.Mesh(new THREE.CylinderGeometry(r * 0.55, r * 1.25, ROOF * H, 24, 1, true),
    new THREE.MeshBasicMaterial({ color: 0x6f8cff, transparent: true, opacity: v === VOIDS[0] ? 0.02 : 0.016, blending: THREE.AdditiveBlending, depthWrite: false, side: THREE.DoubleSide, fog: false }));
  shaft.position.set((v.minX + v.maxX) / 2 + 0.25, ROOF * H / 2, (v.minZ + v.maxZ) / 2 + 0.15);
  scene.add(shaft);
}

// ------------------------------------------------------------------ systems
const input = new Input(canvas);
const audio = new AudioEngine();
const music = new Music(audio);
const hud = new Hud();
hud.buildMaps(world); hud.showMap = false;
const player = new Player(START);
scene.add(player.body);
const rig = new CameraRig(camera, world);
hud.mode(rig.mode);

const G = {
  phase: 'intro', time: 0, step: 0, debug: false,
  power: false, elevatorOn: false, radioDone: false, inserted: 0,
  camCooldown: 0, paCooldown: 0, camInfo: '', lionTrackT: 0,
  surviveT: 0, checkpoint: { ...START }, deathT: 0, deaths: 0, wonT: 0,
  fuseFloors: [], ambT: 8, hasMap: false, pro: { stage: 0, t: 0, cage: false, total: 0 }, consoleUnlock: false, heliT: 0, flareT: 0,
};

const lion = new Lion(scene, world, navs, audio, music, {
  onFirstSpotted: () => {
    music.stinger();
    hud.say([['you', 'It saw me. It <b>knows</b> I\'m here.'], ['you', 'Break line of sight. Crouch. Stay out of the light.']]);
  },
  onKill: () => startDeath(),
  onMeatEaten: (m) => { scene.remove(m.mesh); },
  onRemains: ({ f, x, z, big }) => {
    // blood pool + torn meat: it stays, so you can tell where it has been feeding
    const g = new THREE.Group();
    const pool = new THREE.Mesh(new THREE.CircleGeometry(big ? 0.9 : 0.5, 18), new THREE.MeshStandardMaterial({ color: 0x1e0203, roughness: 0.3, metalness: 0.05, polygonOffset: true, polygonOffsetFactor: -2 }));
    pool.rotation.x = -Math.PI / 2; pool.scale.set(1, rand(0.6, 0.9), 1); pool.position.y = 0.012; g.add(pool);
    for (let i = 0; i < (big ? 5 : 2); i++) {
      const c = new THREE.Mesh(new THREE.SphereGeometry(rand(0.08, 0.16), 7, 5), meatMats.meat);
      c.scale.set(rand(1, 1.8), rand(0.3, 0.5), rand(0.7, 1.1)); c.position.set(rand(-0.5, 0.5), 0.04, rand(-0.4, 0.4)); c.rotation.y = rand(0, 6); g.add(c);
    }
    if (big) { const bone = new THREE.Mesh(new THREE.CylinderGeometry(0.03, 0.03, 0.5, 6), meatMats.fat); bone.rotation.z = Math.PI / 2; bone.rotation.y = rand(0, 3); bone.position.y = 0.04; g.add(bone); }
    g.position.set(x, f * H, z); scene.add(g);
  },
  onFeed: (l, F) => {
    // the first time you're close enough to hear it eat, you understand what you're hearing
    if (G.heardFeed || player.floor !== l.floor || l.dist > 45) return;
    G.heardFeed = true;
    setTimeout(() => hud.say([['you', 'That sound… tearing. Wet. It\'s <b>eating</b>.'], ['you', 'Whatever it found, it\'s busy with it. Now\'s my chance to slip past.']]), 2500);
  },
});
lion.dormant = true;

// ------------------------------------------------------------------ pickups
// a butcher's tray of raw meat in cling film
const meatMats = { tray: new THREE.MeshStandardMaterial({ color: 0xe8e4dc, roughness: 0.8 }), meat: new THREE.MeshStandardMaterial({ color: 0x9a1e22, roughness: 0.45, emissive: 0x2a0000 }), fat: new THREE.MeshStandardMaterial({ color: 0xf0d8c8, roughness: 0.6 }) };
function meatMesh() {
  const g = new THREE.Group();
  const tray = new THREE.Mesh(new THREE.BoxGeometry(0.34, 0.03, 0.24), meatMats.tray); g.add(tray);
  const m = new THREE.Mesh(new THREE.SphereGeometry(0.13, 10, 6), meatMats.meat); m.scale.set(1.15, 0.38, 0.8); m.position.y = 0.05; g.add(m);
  const fat = new THREE.Mesh(new THREE.TorusGeometry(0.1, 0.012, 4, 14, Math.PI * 1.2), meatMats.fat); fat.rotation.x = Math.PI / 2; fat.position.y = 0.075; g.add(fat);
  return g;
}
const pickups = [];
const glowMat = (c) => new THREE.SpriteMaterial({ map: glowTexture(), color: c, transparent: true, opacity: 0.5, depthWrite: false, blending: THREE.AdditiveBlending });
function makePickup(type, f, x, y, z) {
  const g = new THREE.Group();
  if (type === 'fuse') {
    const body = new THREE.Mesh(new THREE.CylinderGeometry(0.045, 0.045, 0.16, 10), new THREE.MeshStandardMaterial({ color: 0x552200, emissive: 0xff8a2a, emissiveIntensity: 1.6 }));
    body.rotation.z = Math.PI / 2; g.add(body);
    for (const sx of [-0.09, 0.09]) { const cap = new THREE.Mesh(new THREE.CylinderGeometry(0.05, 0.05, 0.03, 10), new THREE.MeshStandardMaterial({ color: 0xb0b0b0, metalness: 0.9, roughness: 0.3 })); cap.rotation.z = Math.PI / 2; cap.position.x = sx; g.add(cap); }
    const s = new THREE.Sprite(glowMat(0xff8a2a)); s.scale.setScalar(0.8); g.add(s);
  } else if (type === 'battery') {
    g.add(new THREE.Mesh(new THREE.BoxGeometry(0.08, 0.16, 0.08), new THREE.MeshStandardMaterial({ color: 0x111111, emissive: 0x4aff6a, emissiveIntensity: 0.6 })));
    const s = new THREE.Sprite(glowMat(0x6aff7a)); s.scale.setScalar(0.5); g.add(s);
  } else if (type === 'torch') {
    const body = new THREE.Mesh(new THREE.CylinderGeometry(0.045, 0.06, 0.36, 10), new THREE.MeshStandardMaterial({ color: 0x222222, metalness: 0.6, roughness: 0.4 }));
    body.rotation.z = Math.PI / 2; g.add(body);
    const s = new THREE.Sprite(glowMat(0xffe8a0)); s.scale.setScalar(0.7); s.position.x = 0.2; g.add(s);
  } else if (type === 'meat') {
    g.add(meatMesh());
    const s = new THREE.Sprite(glowMat(0xff6a5a)); s.material.opacity = 0.22; s.scale.setScalar(0.6); g.add(s);
  } else if (type === 'map') {
    const tex = new THREE.CanvasTexture(hud.floorMaps[0]); tex.colorSpace = THREE.SRGBColorSpace;
    const board = new THREE.Mesh(new THREE.PlaneGeometry(1.5, 0.62), new THREE.MeshStandardMaterial({ map: tex, emissive: 0xffffff, emissiveMap: tex, emissiveIntensity: 0.25 }));
    board.rotation.y = Math.PI / 2; g.add(board);
    const frame = new THREE.Mesh(new THREE.BoxGeometry(0.04, 0.78, 1.66), new THREE.MeshStandardMaterial({ color: 0x8a1c1c }));
    frame.position.x = -0.03; g.add(frame);
    const s = new THREE.Sprite(glowMat(0xffe0a0)); s.material.opacity = 0.25; s.scale.setScalar(1.6); s.position.x = 0.1; g.add(s);
  } else {
    g.add(new THREE.Mesh(new THREE.CylinderGeometry(0.035, 0.035, 0.12, 10), new THREE.MeshStandardMaterial({ color: 0xaa2222, metalness: 0.7, roughness: 0.35 })));
    const s = new THREE.Sprite(glowMat(0xffffff)); s.material.opacity = 0.18; s.scale.setScalar(0.35); g.add(s);
  }
  g.position.set(x, f * H + y + 0.1, z);
  scene.add(g);
  pickups.push({ type, f, x, z, y: f * H + y + 0.1, mesh: g, taken: false });
}
{
  const stores = world.openStores.filter((s) => !s.start);
  const floorsWith = [...Array(FLOORS).keys()].filter((f) => f !== OPS.f).filter((f) => stores.some((s) => s.f === f));
  G.fuseFloors = shuffle(floorsWith.slice()).slice(0, 3).sort();
  const used = new Set();
  for (const f of G.fuseFloors) {
    const st = pick(stores.filter((s) => s.f === f));
    used.add(st);
    makePickup('fuse', f, st.counter.x, st.counter.y, st.counter.z);
  }
  const rest = shuffle(stores.filter((s) => !used.has(s)));
  rest.slice(0, 4).forEach((st) => makePickup('battery', st.f, st.counter.x, st.counter.y, st.counter.z));
  { const mp = wingPt('W', WING_SLOTS * SW + 6, 19.5); makePickup('map', GROUND, mp.x, 1.5, mp.z); }
  // two flashlights on the display case of every torch shop
  for (const t of world.torchShops) {
    const along = Math.abs(t.door.z - t.z) > Math.abs(t.door.x - t.x) ? [1, 0] : [0, 1];
    for (const k of [-0.7, 0.7]) makePickup('torch', t.f, t.x + along[0] * k, 1.12, t.z + along[1] * k);
  }
  // supplies behind locked doors: worth breaking in for (but breaking in is loud)
  const locked = shuffle(world.closedStores.slice());
  locked.slice(0, 7).forEach((st) => makePickup('battery', st.f, st.counter.x, st.counter.y, st.counter.z));
  locked.slice(7, 22).forEach((st) => makePickup('can', st.f, st.counter.x, st.counter.y, st.counter.z));
  for (const st of world.openStores) {
    if (Math.random() < 0.7) { const sp = pick(st.spots); makePickup('can', st.f, sp.x, 0, sp.z); }
  }
  // raw meat on the counters of butchers, grills, delis and food court kitchens
  // (six in all: enough to buy time, not enough to stop worrying)
  const ms = shuffle(world.meatStores.slice());
  [...ms.filter((st) => st.f === GROUND).slice(0, 3), ...ms.filter((st) => st.f !== GROUND).slice(0, 3)]
    .forEach((st) => makePickup('meat', st.f, st.counter.x + rand(-0.5, 0.5), st.counter.y, st.counter.z));
}

// ------------------------------------------------------------------ elevator
const elev = { floor: GROUND, door: 0, state: 'idle', target: GROUND, t: 0, openT: 0 };
function elevUpdate(dt) {
  const doorTarget = elev.state === 'open' || elev.state === 'opening' ? 1 : 0;
  elev.door += clamp(doorTarget - elev.door, -dt * 1.2, dt * 1.2);
  if (elev.state === 'opening' && elev.door >= 1) { elev.state = 'open'; elev.openT = 7; }
  if (elev.state === 'open') {
    const inside = playerInCar();
    if (!inside) elev.openT -= dt;
    if (elev.openT <= 0) elev.state = 'closing';
  }
  if (elev.state === 'closing' && elev.door <= 0) {
    if (elev.target !== elev.floor) {
      elev.state = 'moving';
      const dur = 2 + Math.abs(elev.target - elev.floor) * 1.6;
      elev.t = dur;
      audio.hum({ x: ELEV.call.x, y: elev.floor * H + 2, z: (ELEV.car.minZ + ELEV.car.maxZ) / 2 }, dur);
      if (playerInCar()) {
        const p = player.pos;
        player.startScript([{ x: p.x, y: p.y, z: p.z }, { x: p.x, y: elev.target * H, z: p.z }], dur, elev.target);
      }
    } else elev.state = 'idle';
  }
  if (elev.state === 'moving') {
    elev.t -= dt;
    if (elev.t <= 0) {
      elev.floor = elev.target; elev.state = 'opening';
      const pos = { x: ELEV.call.x, y: elev.floor * H + 2.5, z: ELEV.door.z - 0.5 };
      audio.ding(pos); emitNoise(elev.floor, ELEV.call.x, ELEV.call.z, 26);
    }
  }
  world.elevator.doors.forEach((d, f) => {
    const o = f === elev.floor ? elev.door : 0;
    d.left.position.x = d.baseL - o * 1.3; d.right.position.x = d.baseR + o * 1.3;
    d.collider.off = o > 0.85;
    d.lampMat.color.setHex(!G.power || !G.elevatorOn ? 0x331111 : f === elev.floor ? 0x22ff66 : 0xff8822);
  });
}
function playerInCar() { return player.floor === elev.floor && inRect(player.pos.x, player.pos.z, ELEV.car); }
function elevCall(f) {
  if (!G.power || !G.elevatorOn) { hud.toast('No power to the elevator.'); return; }
  if (elev.state === 'moving') return;
  if (elev.floor === f) { elev.state = 'opening'; elev.target = f; return; }
  elev.target = f; elev.state = elev.door > 0 ? 'closing' : 'closing';
  audio.blip();
}

// ------------------------------------------------------------------ noise
const rings = [];
function emitNoise(f, x, z, radius) {
  lion.hearNoise(f, x, z, radius);
  if (rig.mode === 'top' && f === player.floor) {
    const m = new THREE.Mesh(new THREE.RingGeometry(0.92, 1, 40), new THREE.MeshBasicMaterial({ color: 0xffffff, transparent: true, opacity: 0.4, depthWrite: false }));
    m.rotation.x = -Math.PI / 2; m.position.set(x, f * H + 0.06, z); scene.add(m);
    rings.push({ m, t: 0, r: radius });
  }
}
function onStep(kind, surface) {
  const pos = { x: player.pos.x, y: player.pos.y, z: player.pos.z };
  if (kind === 'jump') audio.footstep('walk', surface);
  else if (kind === 'land' || kind === 'landHard') {
    audio.footstep('sprint', surface); setTimeout(() => audio.footstep('walk', surface), 60);
    audio.thud(pos, kind === 'landHard' ? 0.9 : 0.5);
    rig.addShake(kind === 'landHard' ? 0.25 : 0.08);
  } else if (kind === 'climb') { audio.thud(pos, 0.35); audio.footstep('crouch', surface); }
  else audio.footstep(kind, surface);
  // landing is loud; climbing and taking off a little less than walking
  const radius = { crouch: 1.5, walk: 6, sprint: 17, jump: 4, climb: 5, land: 10, landHard: 16 }[kind] * (surface === 'metal' ? 1.6 : surface === 'store' ? 0.7 : 1);
  emitNoise(player.floor, player.pos.x, player.pos.z, radius);
}

// ------------------------------------------------------------------ cans & meat
const projectiles = [];
const thrownMeat = lion.meats;
function throwMeat() {
  if (!player.meat) { hud.toast('No meat. Butchers, grills and food court kitchens have some.'); return; }
  player.meat--;
  const dir = player.lookDir(), hl = Math.hypot(dir.x, dir.z) || 1;
  const maxD = clamp(9 + dir.y * 8, 3, 14);
  let dist = maxD;
  const cols = floorColliders[player.floor];
  for (let s = 0.6; s <= maxD; s += 0.25) {
    const x = player.pos.x + (dir.x / hl) * s, z = player.pos.z + (dir.z / hl) * s;
    if (pointBlocked(x, z, 1.0, cols) || !navs[player.floor].free(x, z) && !navs[player.floor].free(x + 0.3, z + 0.3)) { dist = Math.max(0.5, s - 0.4); break; }
  }
  const eye = player.eye();
  const end = new THREE.Vector3(player.pos.x + (dir.x / hl) * dist, player.floor * H + 0.02, player.pos.z + (dir.z / hl) * dist);
  const mesh = meatMesh(); mesh.position.copy(eye); scene.add(mesh);
  projectiles.push({ mesh, start: eye.clone(), end, t: 0, dur: 0.35 + dist * 0.05, dist, f: player.floor, meat: true });
}
function throwCan() {
  if (player.cans <= 0) { hud.toast('No cans left. Look in the open stores.'); return; }
  player.cans--;
  const dir = player.lookDir(), hl = Math.hypot(dir.x, dir.z) || 1;
  const maxD = clamp(11 + dir.y * 10, 4, 18);
  let dist = maxD;
  const cols = floorColliders[player.floor];
  for (let s = 0.6; s <= maxD; s += 0.25) {
    const x = player.pos.x + (dir.x / hl) * s, z = player.pos.z + (dir.z / hl) * s;
    if (pointBlocked(x, z, 1.0, cols) || !navs[player.floor].free(x, z) && !navs[player.floor].free(x + 0.3, z + 0.3)) { dist = Math.max(0.5, s - 0.4); break; }
  }
  const eye = player.eye();
  const end = new THREE.Vector3(player.pos.x + (dir.x / hl) * dist, player.floor * H + 0.06, player.pos.z + (dir.z / hl) * dist);
  const mesh = new THREE.Mesh(new THREE.CylinderGeometry(0.035, 0.035, 0.12, 8), new THREE.MeshStandardMaterial({ color: 0xaa2222, metalness: 0.7, roughness: 0.4 }));
  mesh.position.copy(eye); scene.add(mesh);
  projectiles.push({ mesh, start: eye.clone(), end, t: 0, dur: 0.3 + dist * 0.045, dist, f: player.floor });
}
function updateProjectiles(dt) {
  for (let i = projectiles.length - 1; i >= 0; i--) {
    const p = projectiles[i];
    p.t += dt / p.dur;
    const t = Math.min(1, p.t);
    p.mesh.position.lerpVectors(p.start, p.end, t);
    p.mesh.position.y += Math.sin(Math.PI * t) * p.dist * 0.18;
    p.mesh.rotation.x += dt * 14;
    if (p.t >= 1 && p.meat) {
      p.mesh.rotation.set(0, rand(0, 6), 0); p.mesh.position.copy(p.end);
      audio.meatLand({ x: p.end.x, y: p.end.y + 0.2, z: p.end.z });
      emitNoise(p.f, p.end.x, p.end.z, 5);
      thrownMeat.push({ f: p.f, x: p.end.x, z: p.end.z, mesh: p.mesh, landed: true, eaten: false });
      projectiles.splice(i, 1);
      continue;
    }
    if (p.t >= 1) {
      p.mesh.rotation.set(Math.PI / 2, rand(0, 6), 0);
      audio.canThrow({ x: p.end.x, y: p.end.y + 0.2, z: p.end.z });
      emitNoise(p.f, p.end.x, p.end.z, 26);
      projectiles.splice(i, 1);
    }
  }
}

// ------------------------------------------------------------------ helicopter (finale)
const heli = (() => {
  const g = new THREE.Group();
  const dark = new THREE.MeshStandardMaterial({ color: 0x1c2026, roughness: 0.6, metalness: 0.4 });
  const body = new THREE.Mesh(new THREE.CapsuleGeometry(1.3, 3.2, 6, 12), dark); body.rotation.z = Math.PI / 2; g.add(body);
  const tail = new THREE.Mesh(new THREE.BoxGeometry(5, 0.4, 0.4), dark); tail.position.set(4, 0.3, 0); g.add(tail);
  const rotor = new THREE.Mesh(new THREE.BoxGeometry(11, 0.05, 0.3), dark); rotor.position.y = 1.6; g.add(rotor);
  const rotor2 = rotor.clone(); rotor2.rotation.y = Math.PI / 2; rotor.add(rotor2);
  for (const z of [-1, 1]) { const sk = new THREE.Mesh(new THREE.BoxGeometry(3.5, 0.1, 0.12), dark); sk.position.set(0, -1.6, z); g.add(sk); }
  const blink = new THREE.Sprite(new THREE.SpriteMaterial({ map: glowTexture(), color: 0xff3030, depthWrite: false, blending: THREE.AdditiveBlending, fog: false }));
  blink.scale.setScalar(2.5); blink.position.set(6.5, 0.4, 0); g.add(blink);
  g.visible = false; scene.add(g);
  return { g, rotor, blink, sound: null };
})();

// ------------------------------------------------------------------ story
const opsDoor = { f: OPS.f, x: OPS.door.x, z: OPS.door.z };
function setStep(s) {
  G.step = s;
  if (s === 1) G.checkpoint = { ...START };
}
function objectiveText() {
  switch (G.step) {
    case 0: return 'Find a way out. Try the <b>main entrance</b> — Ground Floor, west end.';
    case 1: return 'Reach the <b>Operations Room</b> — Level 2, west wing (north side).';
    case 2: {
      const left = 3 - G.inserted - player.fuses;
      if (left > 0) return `Find <b>${left} breaker fuse${left > 1 ? 's' : ''}</b> in the open stores (kits logged on floors ${G.fuseFloors.map((f) => FLOOR_SHORT[f]).join(', ')}).${player.fuses ? ' Then install them at the breaker box in Ops.' : ''}`;
      return 'Install the fuses in the <b>breaker box</b> — Operations Room, Level 2.';
    }
    case 3: return 'Call for help on the <b>emergency radio</b> — Ops console.';
    case 4: return world.hatchOpen ? `Climb the <b>service ladder</b> to the roof — ${FLOOR_NAME[TOP]}, east wing (north side), by the East Court.` : 'Release the <b>roof hatch</b> lock at the Ops console.';
    case 5: return 'Fire the <b>signal flare</b> at the helipad — east end of the roof.';
    case 6: return 'Survive until the helicopter lands.';
    case 7: return '<b>Get to the helipad!</b>';
  }
  return '';
}
function markers() {
  const m = [];
  switch (G.step) {
    case 0: m.push({ f: GROUND, x: ENTRANCE.x, z: 0, label: 'Exit', primary: true }); break;
    case 1: m.push({ ...opsDoor, label: 'Ops', primary: true }); break;
    case 2:
      for (const p of pickups) if (p.type === 'fuse' && !p.taken) m.push({ f: p.f, x: p.x, z: p.z, label: 'Fuse', primary: !player.fuses });
      if (player.fuses) m.push({ f: OPS.f, x: OPS.breaker.x, z: OPS.breaker.z, label: 'Breaker', primary: true, color: '#7fd0ff' });
      break;
    case 3: m.push({ f: OPS.f, x: OPS.console.x, z: OPS.console.z, label: 'Radio', primary: true }); break;
    case 4:
      if (!world.hatchOpen) m.push({ f: OPS.f, x: OPS.console.x, z: OPS.console.z, label: 'Console', primary: true });
      else for (let f = GROUND; f < FLOORS; f++) m.push({ f, x: LADDER.x, z: LADDER.spotZ, label: 'Ladder', primary: f === FLOORS - 1 });
      break;
    default: m.push({ f: ROOF, x: HELIPAD.x, z: HELIPAD.z, label: 'Helipad', primary: true });
      for (let f = GROUND; f < FLOORS; f++) m.push({ f, x: LADDER.x, z: LADDER.spotZ, label: 'Ladder', primary: false });
  }
  // torch shops are always marked once you have the map
  for (const t of world.torchShops) m.push({ f: t.f, x: t.door.x, z: t.door.z, label: 'Torch', color: '#ffe08a' });
  for (const p of pickups) if (p.type === 'meat' && !p.taken) m.push({ f: p.f, x: p.x, z: p.z, label: 'Meat', color: '#ff7a6a' });
  return m;
}

// ------------------------------------------------------------------ interactions
function nearXZ(f, x, z, r) { return player.floor === f && !player.ramp && Math.hypot(player.pos.x - x, player.pos.z - z) < r; }
function currentInteraction() {
  if (player.script) return null;
  for (const p of pickups) {
    if (p.taken || p.f !== player.floor) continue;
    if (Math.hypot(player.pos.x - p.x, player.pos.z - p.z) < 1.6) {
      const name = { fuse: 'breaker fuse', battery: 'flashlight battery', can: 'empty can', map: 'the evacuation map off the wall', torch: 'a new flashlight' }[p.type];
      return { text: `<kbd>E</kbd> Take ${name}`, e: () => takePickup(p) };
    }
  }
  const door = nearDoor();
  if (door) {
    if (door.type === 'glass') return { text: '<kbd>E</kbd> Smash the glass door <small>(loud)</small>', e: () => breakDoor(door) };
    const pct = Math.round(100 * (G.forceT || 0) / FORCE_TIME);
    return { text: G.forceT > 0 ? `Forcing the shutter… ${pct}%` : 'Hold <kbd>E</kbd> to force the shutter up <small>(loud)</small>', hold: door };
  }
  if (G.step === 0 && nearXZ(GROUND, ENTRANCE.x, 0, 2.6)) return { text: '<kbd>E</kbd> Try the main doors', e: tryEntrance };
  if (nearXZ(OPS.f, OPS.console.x, OPS.console.z, 1.7)) return { text: '<kbd>E</kbd> Use the operations console', e: openConsole };
  if (nearXZ(OPS.f, OPS.breaker.x, OPS.breaker.z, 1.7)) {
    if (player.fuses > 0) return { text: `<kbd>E</kbd> Install ${player.fuses} fuse${player.fuses > 1 ? 's' : ''}`, e: installFuses };
    return { text: G.power ? 'Breaker box — all circuits closed' : `Breaker box — ${G.inserted}/3 fuses`, e: null };
  }
  if (player.floor >= GROUND && player.floor < FLOORS && nearXZ(player.floor, LADDER.x, LADDER.spotZ, 1.3)) {
    const up = player.floor < FLOORS - 1 || world.hatchOpen;
    const t = [up ? '<kbd>E</kbd> Climb up' : 'Roof hatch locked', player.floor > GROUND ? '<kbd>R</kbd> Climb down' : ''].filter(Boolean).join(' &nbsp; ');
    return { text: t, e: up ? () => climb(1) : () => hud.toast('The roof hatch is locked electronically.'), r: player.floor > GROUND ? () => climb(-1) : null };
  }
  if (player.floor === ROOF && nearXZ(ROOF, LADDER.x, LADDER.spotZ, 1.6)) return { text: '<kbd>R</kbd> Climb down the hatch', e: null, r: () => climb(-1) };
  if (player.floor < FLOORS && nearXZ(player.floor, ELEV.call.x, ELEV.call.z, 1.6) && !playerInCar()) {
    return { text: G.power && G.elevatorOn ? '<kbd>E</kbd> Call the elevator' : 'Elevator — no power', e: () => elevCall(player.floor) };
  }
  if (playerInCar() && elev.state !== 'moving') {
    return { text: G.power && G.elevatorOn ? 'Elevator: ' + FLOOR_SHORT.slice(0, FLOORS).map((n, i) => `<kbd>${i + 1}</kbd> ${n}`).join(' · ') : 'Elevator — no power', e: null, car: true };
  }
  if (G.step === 5 && nearXZ(ROOF, HELIPAD.x, HELIPAD.z, 3.5)) return { text: '<kbd>E</kbd> Fire the signal flare', e: fireFlare };
  return null;
}
// ------------------------------------------------------------------ breaking into stores
const FORCE_TIME = 2.6;
const shards = [];
function nearDoor() {
  for (const d of world.doors) {
    if (d.broken || d.f !== player.floor) continue;
    // door frame: n = normal (toward the corridor), t = along the storefront
    const rx = player.pos.x - d.x, rz = player.pos.z - d.z;
    if (Math.abs(rx * d.n.x + rz * d.n.z) < 1.7 && Math.abs(rx * d.t.x + rz * d.t.z) < d.width / 2 + 0.2) return d;
  }
  return null;
}
function rebuildNav(f) { navs[f].rebuild(world.floors[f].colliders, world.floors[f].navBlocks, 0.5); }
function breakDoor(d) {
  if (d.broken) return;
  d.broken = true; d.collider.off = true;
  const pos = { x: d.x, y: d.f * H + 1.5, z: d.z };
  if (d.type === 'glass') {
    d.hidden = true; world.applyDoor(d);
    audio.glassBreak(pos); emitNoise(d.f, d.x, d.z, 40);
    rig.addShake(0.25);
    // shards: a burst of glass bits that fall and settle on the floor
    const mat = new THREE.MeshStandardMaterial({ color: 0xbfe0ff, transparent: true, opacity: 0.5, roughness: 0.05, metalness: 0.6, side: THREE.DoubleSide });
    for (let i = 0; i < 40; i++) {
      const m = new THREE.Mesh(new THREE.PlaneGeometry(0.05 + Math.random() * 0.14, 0.05 + Math.random() * 0.18), mat);
      const a = (Math.random() - 0.5) * (d.width - 0.4), o = (Math.random() - 0.5) * 0.2;
      m.position.set(d.x + d.t.x * a + d.n.x * o, d.f * H + 0.4 + Math.random() * 3.4, d.z + d.t.z * a + d.n.z * o);
      m.rotation.set(Math.random() * 6, Math.random() * 6, Math.random() * 6);
      scene.add(m);
      const side = (Math.random() - 0.5) * 2, fwd = -(0.5 + Math.random() * 2.5); // into the store
      shards.push({ m, vy: Math.random() * 1.5, vx: d.t.x * side + d.n.x * fwd, vz: d.t.z * side + d.n.z * fwd, floor: d.f * H + 0.012 });
    }
    hud.say([['you', pick(['That was loud. Too loud.', 'If it didn\'t know where I was… it does now.', 'Inside. Quickly.'])]]);
  } else {
    d.raise = 0; audio.shutterOpen(pos); emitNoise(d.f, d.x, d.z, 32);
  }
  rebuildNav(d.f);
}
function updateDoors(dt, it) {
  // hold E to pry a shutter up; every strain makes noise
  if (it?.hold && input.down('KeyE')) {
    const d = it.hold;
    G.forceT = (G.forceT || 0) + dt; G.strainT = (G.strainT || 0) - dt;
    if (G.strainT <= 0) { G.strainT = 0.55; audio.shutterStrain({ x: d.x, y: d.f * H + 1, z: d.z }, 0.5 + 0.4 * G.forceT / FORCE_TIME); emitNoise(d.f, d.x, d.z, 18); rig.addShake(0.08); }
    if (G.forceT >= FORCE_TIME) { G.forceT = 0; breakDoor(d); }
  } else G.forceT = Math.max(0, (G.forceT || 0) - dt * 2);
  for (const d of world.doors) if (d.type === 'shutter' && d.broken && d.raise < 1) {
    d.raise = Math.min(1, d.raise + dt * 1.8);
    d.lift = 2.4 * (1 - Math.pow(1 - d.raise, 3)); world.applyDoor(d);
  }
  for (let i = shards.length - 1; i >= 0; i--) {
    const p = shards[i], m = p.m;
    if (m.position.y <= p.floor) continue;
    p.vy -= 9.8 * dt; m.position.x += p.vx * dt; m.position.y += p.vy * dt; m.position.z += p.vz * dt;
    m.rotation.x += dt * 8; m.rotation.z += dt * 5;
    if (m.position.y <= p.floor) { m.position.y = p.floor; m.rotation.set(-Math.PI / 2, 0, Math.random() * 6); }
  }
}
function takePickup(p) {
  p.taken = true; scene.remove(p.mesh); audio.blip();
  emitNoise(p.f, p.x, p.z, 4);
  if (p.type === 'fuse') {
    player.fuses++;
    hud.toast('Breaker fuse');
    if (G.step < 2) hud.say([['you', 'A breaker fuse… This could get the power back. The breakers must be in Operations.']]);
  } else if (p.type === 'battery') { player.battery = Math.min(1, player.battery + 0.6); hud.toast('Flashlight battery +60%'); }
  else if (p.type === 'torch') {
    player.battery = 1; player.flashlight = true;
    hud.toast('New flashlight — battery 100%');
    hud.say([['you', 'A fresh one. Full charge. Bright.']]);
  } else if (p.type === 'map') {
    G.hasMap = true; hud.showMap = true;
    hud.toast('Now you can use the M key to use the map');
    hud.say([['you', 'Evacuation plan. Every floor, every exit. Finally I know where I am.']]);
  } else if (p.type === 'meat') {
    player.meat = (player.meat || 0) + 1;
    hud.toast('Raw meat — press G to throw it');
    if (!G.meatHint) { G.meatHint = true; hud.say([['you', 'Raw meat. Still cold.'], ['you', 'If that thing is as hungry as it sounds, it would follow this smell anywhere. Throw it, then go the other way.']]); }
  } else { player.cans++; hud.toast('Empty can — press Q to throw a distraction'); }
}
function tryEntrance() {
  audio.clank({ x: ENTRANCE.x - 1.1, y: 1.5, z: 0 }, 0.8);
  emitNoise(GROUND, ENTRANCE.x, 0, 18);
  G.triedEntrance = true;
  hud.say([['you', 'Locked down. Steel shutters, all the way.'], ['you', 'There\'s an operations room on Level 2. Security, power… a phone, maybe.'],
    ...(G.hasMap ? [] : [['you', 'I don\'t know this place at night. There\'s usually an evacuation plan by the elevators.']])]);
  setStep(1);
}
function climb(dir) {
  const f = player.floor;
  const link = world.links.find((l) => l.type === 'ladder' && l.a.f === (dir > 0 ? f : f - 1));
  if (!link) return;
  const pts = dir > 0 ? link.pts : link.pts.slice().reverse();
  const endF = f + dir;
  lion.onPlayerLadder(f); // it can try to follow up the ladder, but it can't climb
  player.startScript(pts, 3.4, endF, {
    tickEvery: 0.34,
    onTick: () => { audio.ladderRung(); emitNoise(f, LADDER.x, LADDER.spotZ, 9); emitNoise(endF, LADDER.x, LADDER.spotZ, 9); },
    onDone: () => onArrive(endF),
  });
}
function onArrive(f) {
  if (f === ROOF && G.step === 4) {
    setStep(5); G.checkpoint = { f: 4, x: LADDER.x, z: LADDER.spotZ + 1, yaw: Math.PI };
    hud.say([['you', 'Fresh air. City lights everywhere… and no one can hear me.'], ['you', 'The helipad is at the east end.']]);
  }
}
function installFuses() {
  G.inserted += player.fuses; player.fuses = 0;
  audio.clank({ x: OPS.breaker.x, y: 2 * H + 1.5, z: OPS.breaker.z }, 0.6);
  world.breakerLamps.forEach((m, i) => m.color.setHex(i < G.inserted ? 0x22ff66 : 0xff2a1a));
  if (G.inserted >= 3) powerOn();
  else hud.say([['you', `${G.inserted} of 3. Need ${3 - G.inserted} more.`]]);
}
function powerOn() {
  G.power = true; G.elevatorOn = true;
  audio.powerUp(); music.stinger('good');
  rig.addShake(0.5);
  setStep(3); G.checkpoint = { f: OPS.f, x: OPS.inside.x, z: OPS.inside.z, yaw: 0 };
  lion.aggression = Math.min(1, lion.aggression + 0.25); lion.knows = true;
  endPrologue();
  setTimeout(() => lion.roarCall(1.3, true), 2600);
  hud.say([['you', 'Power\'s back! The console is fully online.'], ['you', '…and that roar. It heard the generators kick in. It\'s angry now.'], ['sys', 'New: floor lights, elevator, roof hatch and the radio are available at the console.']]);
}

// ------------------------------------------------------------------ console
function consoleState() {
  return {
    power: G.power, camCooldown: G.camCooldown, paCooldown: G.paCooldown, camInfo: G.camInfo,
    lit: world.litFloors, elevator: G.elevatorOn, hatch: world.hatchOpen, radioDone: G.radioDone,
  };
}
function openConsole() {
  G.phase = 'console'; G.consoleUnlock = true;
  input.unlock(); player.frozen = true;
  hud.openConsole(consoleState(), consoleAction);
  if (G.step === 2 && G.inserted === 0 && !G.opsSeen) {
    G.opsSeen = true;
  }
}
function closeConsole(relock = true) {
  hud.closeConsole(); player.frozen = false;
  G.phase = 'playing';
  if (relock) input.lock();
}
function consoleAction(act) {
  audio.blip();
  if (act === 'cams') {
    G.camCooldown = 40; G.lionTrackT = 18;
    const wing = areaName(lion.pos.x, lion.pos.z);
    G.camInfo = `Movement: <b>${FLOOR_NAME[lion.floor]}</b>, ${wing}. (Shown on your map for 18s.)`;
  } else if (act.startsWith('pa')) {
    const f = +act.slice(2);
    G.paCooldown = 35;
    const pos = { x: 0, y: f * H + 4, z: 6 };
    audio.chime(pos);
    setTimeout(() => emitNoise(f, 0, 6, 90), 400);
    G.camInfo = `Announcement playing on ${FLOOR_NAME[f]}.`;
  } else if (act.startsWith('light')) {
    const f = +act.slice(5);
    world.litFloors[f] = !world.litFloors[f];
    world.M.fixtures[f].emissiveIntensity = world.litFloors[f] ? 0.8 : 0;
    if (world.litFloors[f]) { audio.clank({ x: 0, y: f * H + 5, z: 0 }, 0.4); lion.lightsOn(f, world.litFloors); }
  } else if (act === 'elev') G.elevatorOn = !G.elevatorOn;
  else if (act === 'hatch') {
    world.hatchOpen = true; world.hatch.lampMat.color.setHex(0x22ff66); world.hatch.lid.rotation.x = -1.9;
    if (G.step === 4) hud.say([['you', `Hatch released. ${FLOOR_NAME[TOP]}, east wing — the service ladder by the East Court.`]]);
  } else if (act === 'radio') {
    G.radioDone = true; setStep(4);
    hud.clearSubs();
    hud.say([
      ['radio', 'Emergency services, go ahead.', 2.5],
      ['you', 'I\'m trapped inside the Halvorsen Galleria. Everything\'s locked. There\'s a lion loose in here. A real lion.', 4.5],
      ['radio', '…Copy. We had a report from the show organizers. Ground units can\'t get through the lockdown shutters.', 4.5],
      ['radio', 'We\'re sending a helicopter. Get to the roof and fire a flare from the helipad box so the pilot can find you.', 5],
      ['radio', 'Release the roof hatch from that console. And keep moving. Do not let it corner you.', 4],
    ]);
  }
  hud.renderConsole(consoleState());
}

// ------------------------------------------------------------------ finale
function fireFlare() {
  setStep(6); G.surviveT = 100; G.flareT = 0;
  G.checkpoint = { f: ROOF, x: HELIPAD.x - 8, z: 0, yaw: Math.PI / 2 };
  audio.flare({ x: HELIPAD.x, y: ROOF * H + 1, z: HELIPAD.z });
  world.helipadLamps.color.setHex(0x33ff66);
  flare.visible = true; flare.position.set(HELIPAD.x, ROOF * H + 0.3, HELIPAD.z);
  emitNoise(ROOF, HELIPAD.x, HELIPAD.z, 30);
  lion.allowRoof = true;
  hud.say([['radio', 'We see your flare! ETA a minute and a half. Hold on.', 3.5]]);
  setTimeout(() => {
    if (G.step < 6) return;
    lion.forceHunt(player);
    audio.scratch({ x: XMAX, y: ROOF * H - 3, z: 0 }, 0.8);
    hud.say([['you', 'Scratching… on the outside wall. It\'s climbing.'], ['you', 'Lions can climb. Of course lions can climb.']]);
  }, 9000);
}
const flare = new THREE.Group();
{
  const fl = new THREE.PointLight(0xff3020, 0, 26, 1.6); flare.add(fl);
  const s = new THREE.Sprite(new THREE.SpriteMaterial({ map: glowTexture(), color: 0xff4020, depthWrite: false, blending: THREE.AdditiveBlending })); s.scale.setScalar(2.2); flare.add(s);
  flare.userData.light = fl; flare.visible = false; scene.add(flare);
}

// ------------------------------------------------------------------ prologue
// You don't know about the lion yet. Distant roars once you're out in the corridors, growing
// clearer; the empty cage in the atrium tells you what's going on. Only then does it start roaming.
function endPrologue() {
  if (G.pro.stage >= 9) return;
  G.pro.stage = 9; lion.dormant = false; lion.roarT = rand(25, 40);
}
function updatePrologue(dt) {
  const P = G.pro;
  if (P.stage >= 9) return;
  P.t += dt; if (P.stage > 0) P.total += dt;
  const atCage = player.floor === GROUND && Math.hypot(player.pos.x, player.pos.z) < 11;
  if (atCage && !P.cage) {
    P.cage = true;
    if (P.stage >= 2) hud.say([['you', 'The show cage… the bars are bent <i>outwards</i>.'], ['you', 'Claw marks. Blood on the floor. That roar was a <b>lion</b> — and it\'s loose in here with me.'], ['you', 'Quiet. Stay out of sight. Find a way out.']]);
    else hud.say([['you', '"Wild Nights — exotic animal show". The cage is empty.'], ['you', 'The bars are bent outwards. What the hell was in here?']]);
    if (P.stage >= 2) { P.stage = 8; P.t = 0; }
  }
  switch (P.stage) {
    case 0: // wait until you're out of the store and in the corridor
      if ((player.floor === GROUND && Math.abs(player.pos.z) < COR - 0.5) || G.time > 70) { P.stage = 1; P.t = 0; }
      break;
    case 1:
      if (P.t > 5) {
        lion.roarCall(1.2, true); P.stage = 2; P.t = 0;
        setTimeout(() => hud.say([['you', '…What was that?'], ['you', 'Thunder? No. That came from <i>inside</i> the building.']]), 3500);
      }
      break;
    case 2:
      if (P.t > 42 || (G.triedEntrance && P.t > 12)) {
        lion.roarCall(1.35, true); P.stage = 3; P.t = 0;
        setTimeout(() => hud.say(P.cage
          ? [['you', 'That\'s it. That\'s what was in the cage.'], ['you', 'A lion. Somewhere upstairs. And it\'s hungry.']]
          : [['you', 'Again. That\'s an animal. Something <b>big</b>.'], ['you', 'There was a show in the atrium tonight… animals.']]), 4000);
        if (P.cage) { P.stage = 8; P.t = 0; }
      }
      break;
    case 3: // no visit to the cage yet: something moves upstairs, then it wakes for good
      if (P.t > 35 && !P.crash) {
        P.crash = true; const q = { x: lion.pos.x, y: lion.pos.y + 1, z: lion.pos.z };
        audio.lionOccl = 0.5; audio.crash(q, 0.9); setTimeout(() => audio.growl(q, 0.9, 2.2), 900);
        hud.say([['you', 'Something just knocked a display over. Up there. Heavy.']]);
      }
      if (P.t > 80) endPrologue();
      break;
    case 8: if (P.t > 20) endPrologue(); break;
  }
  if (G.step >= 2 || P.total > 200) endPrologue();
}

// ------------------------------------------------------------------ death / win / respawn
function startDeath() {
  if (G.phase !== 'playing' && G.phase !== 'console') return;
  if (hud.consoleOpen) closeConsole(false);
  G.phase = 'dying'; G.deathT = 0; G.deaths++;
  if (rig.mode !== 'first') rig.setMode('first');
  audio.lionOccl = 0; audio.roar({ x: lion.pos.x, y: lion.pos.y + 1.3, z: lion.pos.z }, 1.5, false);
  music.stinger(); hud.flash(); rig.addShake(1.2);
}
function respawn() {
  player.reset(G.checkpoint);
  player.battery = Math.max(player.battery, 0.35); player.flashlight = true;
  const far = G.step >= 6 ? { f: GROUND + 3, x: 80, z: 4 } : (() => {
    const f = (G.checkpoint.f + 2) % FLOORS;
    const wp = pick(world.floors[f].wanderPoints.filter((p) => Math.abs(p.x - G.checkpoint.x) > 60)) || world.floors[f].wanderPoints[0];
    return { f, x: wp.x, z: wp.z };
  })();
  lion.reset(far); lion.dormant = G.pro.stage < 9;
  if (G.step >= 6) { setTimeout(() => G.step >= 6 && lion.forceHunt(player), 8000); }
  hud.show('end', false); hud.show('hud', true);
  G.phase = 'playing';
  input.lock();
  hud.say([['you', G.deaths > 2 ? 'Again. Slower this time. Use the dark.' : 'Not like that. Think. Stay hidden.']]);
}
function win() {
  G.phase = 'won'; G.wonT = 0;
  music.set({ dread: 0.3, tension: 0, chase: 0 }); music.stinger('good');
  hud.say([['radio', 'We\'ve got you. Hold on!', 3]]);
}

// ------------------------------------------------------------------ input bindings
input.onLockChange = (locked) => {
  if (locked) {
    if (G.phase === 'paused') { G.phase = 'playing'; hud.show('pause', false); audio.resume(); }
    return;
  }
  if (G.consoleUnlock) { G.consoleUnlock = false; return; }
  if (G.phase === 'playing') { G.phase = 'paused'; hud.show('pause', true); audio.suspend(); }
};
document.getElementById('startBtn').onclick = () => {
  audio.init(); music.start();
  hud.show('intro', false); hud.show('hud', true);
  G.phase = 'playing';
  input.lock();
  setTimeout(() => hud.toast('00:07 · Halvorsen Galleria · closed'), 600);
  hud.say([
    ['you', '…How long was I out?', 3],
    ['you', 'The lights are off. Everything\'s closed. Hello? Anybody?', 3.5],
  ]);
};
document.getElementById('resumeBtn').onclick = () => input.lock();
document.getElementById('pause').onclick = (e) => { if (e.target.id !== 'restartBtn') input.lock(); };
document.getElementById('retryBtn').onclick = () => respawn();
document.getElementById('restartBtn').onclick = () => location.reload();
document.getElementById('againBtn').onclick = () => location.reload();
addEventListener('keydown', (e) => {
  if (G.phase === 'console' && (e.code === 'KeyE' || e.code === 'Escape')) { e.preventDefault(); closeConsole(e.code === 'KeyE'); if (e.code === 'Escape') { G.phase = 'paused'; hud.show('pause', true); } }
});

// ------------------------------------------------------------------ decor: floors in view, fountains, neon
const _jet = new THREE.Vector3();
function updateDecor(dt) {
  // only draw floors near the player (the dark and fog hide the rest); top-down view handles its own
  if (rig.mode !== 'top') world.floors.forEach((B, f) => {
    const vis = Math.abs(f - player.floor) <= 2 || (f === ROOF && player.floor >= TOP - 1);
    B.group.visible = vis; B.ceilGroup.visible = vis;
  });
  world.M.water.map.offset.x += dt * 0.012; world.M.water.map.offset.y += dt * 0.007;
  for (const ft of world.fountains) {
    const on = !!world.litFloors[ft.f];
    if (on !== ft.on) {
      ft.on = on; ft.jets.visible = on;
      if (on) { ft.sound = audio.fountain?.({ x: ft.x, y: ft.y + 1, z: ft.z }); } else { ft.sound?.stop(); ft.sound = null; }
    }
    if (!on || Math.abs(ft.f - player.floor) > 1) continue;
    const pos = ft.jets.geometry.attributes.position, T = G.time;
    for (let i = 0; i < ft.seeds.length; i++) {
      const sd = ft.seeds[i], u = (T * 0.55 + sd.ph) % 1;
      if (sd.ring) { // arcs from the basin rim toward the centre
        const a = sd.a, r0 = ft.r * 0.95, d = r0 * 0.75 * u;
        _jet.set(ft.x + Math.cos(a) * (r0 - d), ft.y + 0.6 + 4.2 * u * (1 - u) * 1.6, ft.z + Math.sin(a) * (r0 - d));
      } else { // spray up from the top bowl and fall back
        const v = 5.2, t = u * 1.1, a = sd.a, spread = 0.35 * t;
        _jet.set(ft.x + Math.cos(a) * spread, ft.y + ft.top + v * t - 4.9 * t * t, ft.z + Math.sin(a) * spread);
        if (_jet.y < ft.y + 0.55) _jet.y = ft.y + 0.55;
      }
      pos.setXYZ(i, _jet.x, _jet.y, _jet.z);
    }
    pos.needsUpdate = true;
  }
  // the city: amber signals blinking, aviation lights, police light bars
  for (const b of world.city.blink) {
    const on = ((G.time + (b.phase || 0)) % b.period) / b.period < b.duty;
    if (b.opacity) b.mat.opacity = on ? b.on : b.off;
    else b.mat.color.setHex(on ? b.on : b.off);
  }
  // neon: a few tubes buzz and stutter
  for (const n of world.neonMats) {
    if (!n.flicker) continue;
    if (!n.base) n.base = n.mat.color.clone();
    const r = Math.random();
    if (n.off > 0) { n.off -= dt; if (n.off <= 0) n.mat.color.copy(n.base); continue; }
    if (r < dt * 0.25) { n.off = 0.05 + Math.random() * 0.25; n.mat.color.copy(n.base).multiplyScalar(0.15); }
  }
}

// ------------------------------------------------------------------ main loop
const _v1 = new THREE.Vector3(), _v2 = new THREE.Vector3(), _v3 = new THREE.Vector3(), _fd = new THREE.Vector3(0, 0, -1);
let last = performance.now(), fpsAcc = 0, fpsN = 0, fps = 0;
function frame(now) {
  requestAnimationFrame(frame);
  const dt = Math.min(0.05, (now - last) / 1000); last = now;
  fpsAcc += dt; fpsN++; if (fpsAcc > 0.5) { fps = Math.round(fpsN / fpsAcc); fpsAcc = 0; fpsN = 0; }
  const active = G.phase === 'playing' || G.phase === 'console' || G.phase === 'dying' || G.phase === 'won';
  if (active) { update(dt); if (G.phase === 'playing') quality.tick(dt); }
  else if (G.phase === 'intro') { rig.update(player, dt); updateLights(dt); }
  hud.tick(G.phase === 'paused' ? 0 : dt);
  composer.render();
  input.endFrame();
}

function update(dt) {
  G.time += dt;
  const playing = G.phase === 'playing';
  if (playing) {
    if (input.consume('KeyV')) { hud.mode(rig.cycle()); }
    if (input.consume('KeyP')) hud.toast(`Graphics: ${quality.cycle()}`);
    if (input.consume('Backquote')) G.debug = !G.debug;
    if (input.consume('KeyM') || input.consume('Tab')) {
      if (G.hasMap) hud.cycleMap();
      else hud.toast('You don\'t have a map of the mall yet');
    }
    if (input.consume('KeyQ')) throwCan();
    if (input.consume('KeyG')) throwMeat();
  }
  if (G.phase === 'dying') {
    // turn to face the lion
    const h = lion.headPos();
    const e = player.eye(_v1);
    const ty = Math.atan2(-(h.x - e.x), -(h.z - e.z)), tp = Math.atan2(h.y - e.y, Math.hypot(h.x - e.x, h.z - e.z));
    player.yaw += Math.atan2(Math.sin(ty - player.yaw), Math.cos(ty - player.yaw)) * Math.min(1, dt * 8);
    player.pitch += (tp - player.pitch) * Math.min(1, dt * 8);
    G.deathT += dt;
    hud.danger(0.6);
    if (G.deathT > 1.9) {
      G.phase = 'dead'; input.unlock();
      document.getElementById('endTitle').textContent = 'CAUGHT';
      document.getElementById('endText').innerHTML = `It found you on <b>${FLOOR_NAME[player.floor]}</b>.<br>Lions hunt by sight and sound — the dark, the quiet and crouching behind cover are your friends.`;
      document.getElementById('retryBtn').classList.remove('hidden');
      hud.show('end', true); hud.show('hud', false);
    }
  } else {
    player.update(dt, input, floorColliders, playing ? 0.0022 : 0, onStep);
  }
  if (playing) {
    const it = currentInteraction();
    hud.prompt(it?.text || null);
    updateDoors(dt, it);
    if (it && input.consume('KeyE') && it.e) it.e();
    if (it && input.consume('KeyR') && it.r) it.r();
    if (it?.car && G.power && G.elevatorOn) {
      for (let k = 1; k <= FLOORS; k++) if (input.consume('Digit' + k)) {
        const f = k - 1;
        if (f !== elev.floor) { elev.target = f; elev.state = 'closing'; audio.blip(); }
      }
    }
    // story triggers
    if (G.step === 0 && G.time > 75) { hud.say([['you', 'The main doors would have been sealed anyway. Operations, Level 2 — that\'s where the controls are.']]); setStep(1); }
    if (G.step <= 1 && player.floor === OPS.f && inRect(player.pos.x, player.pos.z, OPS.rect)) {
      setStep(2); G.checkpoint = { f: OPS.f, x: OPS.inside.x, z: OPS.inside.z, yaw: 0 };
      hud.say([
        ['sys', 'OPERATIONS — running on emergency battery.'],
        ['you', 'Main breaker\'s blown. Three fuse slots, all burnt out.'],
        ['you', `Maintenance log: spare fuse kits left in open stores on floors ${G.fuseFloors.map((f) => FLOOR_SHORT[f]).join(', ')}.`],
        ['you', 'The console still has cameras and the PA on battery. That could help.'],
      ]);
    }
    if (G.step >= 2 && G.step < 4 && G.inserted < 3 && player.fuses === 0 && pickups.every((p) => p.type !== 'fuse' || p.taken) && G.inserted < 3) { /* nothing */ }
  }
  if (G.step === 1 || G.step === 0) { if (player.fuses > 0 && G.step === 0) setStep(1); }

  rig.update(player, dt);
  updateDecor(dt);
  elevUpdate(dt);
  updateFlashlight(dt);
  updateLights(dt);

  // lion
  const env = computeEnv();
  if (G.phase !== 'dying') lion.update(dt, player, env);
  else lion._animate(dt, player);
  if (G.phase === 'playing') updatePrologue(dt);

  // finale
  if (G.step >= 6) updateFinale(dt);
  if (G.phase === 'won') {
    G.wonT += dt;
    if (G.wonT > 4 && G.phase === 'won') {
      G.phase = 'over'; input.unlock();
      document.getElementById('endTitle').textContent = 'YOU MADE IT';
      const m = Math.floor(G.time / 60), s = Math.floor(G.time % 60);
      document.getElementById('endText').innerHTML = `Rescued from the roof of the Halvorsen Galleria after <b>${m}m ${s}s</b>${G.deaths ? ` and ${G.deaths} close call${G.deaths > 1 ? 's' : ''}` : ''}.<br>Animal control found the lion asleep in the cinema at dawn.`;
      document.getElementById('retryBtn').classList.add('hidden');
      hud.show('end', true); hud.show('hud', false);
    }
  }

  // cooldowns
  G.camCooldown = Math.max(0, G.camCooldown - dt); G.paCooldown = Math.max(0, G.paCooldown - dt);
  G.lionTrackT = Math.max(0, G.lionTrackT - dt);
  if (G.phase === 'console' && Math.floor(G.time * 2) !== Math.floor((G.time - dt) * 2)) hud.renderConsole(consoleState());

  // audio + music + danger
  const eye = player.eye(_v1);
  audio.setListener(eye, player.lookDir(_v2));
  const chase = lion.state === ST.CHARGE || lion.state === ST.TIRED;
  const same = lion.floor === player.floor;
  let danger = same ? clamp(1 - lion.dist / 28, 0, 1) : clamp(1 - lion.dist / 24, 0, 1) * 0.5;
  if (lion.state === ST.ALERT) danger = Math.max(danger, 0.5);
  if (lion.state === ST.STALK) danger = Math.max(danger, 0.7);
  if (lion.state === ST.MENACE) danger = Math.max(danger, 0.95);
  if (chase) danger = 1;
  if (G.phase === 'won') danger = 0;
  audio.heartbeat(dt, danger);
  music.set({ dread: 0.75, tension: G.phase === 'won' ? 0 : clamp(danger * 1.1 + (lion.knows ? 0.12 : 0) + (G.step >= 6 ? 0.3 : 0), 0, 1) * (chase ? 0.35 : 1), chase: chase && G.phase !== 'won' ? 1 : 0 });
  music.update();
  if (G.phase !== 'dying') hud.danger(chase ? 0.3 + 0.1 * Math.sin(G.time * 12) : danger * 0.14);
  pipe.grade.uniforms.danger.value += ((chase ? 1 : danger) - pipe.grade.uniforms.danger.value) * Math.min(1, dt * 3);
  if (player.stamina < 0.35 && Math.floor(G.time / 0.9) !== Math.floor((G.time - dt) / 0.9)) audio.breath(0.08 + (0.35 - player.stamina) * 0.5);

  // outside: the first breath of air, and the police cordon at the edge of the district
  if (playing && player.floor === GROUND && outdoors(player.pos.x, player.pos.z)) {
    if (!G.wentOut) {
      G.wentOut = true;
      hud.say([['you', 'Outside. Air. Streetlights.'], ['you', 'And nobody. Not a car moving, not a single person. Where did everyone go?']]);
    }
    const c = Math.max(Math.abs(player.pos.x), Math.abs(player.pos.z));
    if (!G.sawCordon && c > CITY.oroad0 - 2) {
      G.sawCordon = true;
      hud.say([['you', 'Police barricades across every street. Lights going, nobody behind them.'], ['you', 'They\'ve sealed off the whole district… because of it. I\'m not walking out of here.'], G.radioDone ? ['you', 'The helicopter. The roof. That\'s the only way out.'] : ['you', 'I need help from outside. The operations room on Level 2 — security has a radio.']]);
    }
  }
  // ambient creaks/drips around the player
  G.ambT -= dt;
  if (G.ambT <= 0 && player.floor === GROUND && outdoors(player.pos.x, player.pos.z)) G.ambT = 6;
  if (G.ambT <= 0) {
    G.ambT = rand(5, 14);
    const a = rand(0, Math.PI * 2), r = rand(8, 30);
    const pos = { x: player.pos.x + Math.cos(a) * r, y: player.pos.y + rand(1, 5), z: player.pos.z + Math.sin(a) * r };
    (Math.random() < 0.6 ? audio.creak : audio.drip).call(audio, pos);
  }

  // world bits
  updateProjectiles(dt);
  for (let i = rings.length - 1; i >= 0; i--) {
    const r = rings[i]; r.t += dt / 0.7;
    r.m.scale.setScalar(Math.max(0.01, r.r * r.t)); r.m.material.opacity = 0.4 * (1 - r.t);
    if (r.t >= 1) { scene.remove(r.m); rings.splice(i, 1); }
  }
  for (const p of pickups) if (!p.taken && p.type !== 'map') { p.mesh.rotation.y += dt * 1.5; p.mesh.position.y = p.y + Math.sin(G.time * 2 + p.x) * 0.03; }
  world.beacon.opacity = Math.sin(G.time * 3) > 0.6 ? 1 : 0.05;

  // HUD
  hud.objective(objectiveText());
  hud.bars(player.stamina, player.battery);
  hud.inventory(player, G.inserted);
  hud.floor(player.floor);
  hud.drawMap(player, markers(), G.lionTrackT > 0 ? { f: lion.floor, x: lion.pos.x, z: lion.pos.z } : null);
  hud.debug(G.debug ? `fps ${fps}\nlion ${lion.state} f${lion.floor} aware ${lion.awareness.toFixed(2)} aggr ${lion.aggression.toFixed(2)} hunger ${lion.hunger.toFixed(2)}\ndist ${lion.dist?.toFixed(1)} vis ${lion.vis.toFixed(2)}\nplayer f${player.floor} (${player.pos.x.toFixed(1)}, ${player.pos.z.toFixed(1)})` : '');
}

function computeEnv() {
  const env = { playerLit: false, flashOnLion: false };
  const pf = player.floor;
  if (pf === ROOF || world.litFloors[pf]) env.playerLit = true;
  else {
    for (const z of world.litZones) if (z.f === pf && Math.hypot(z.x - player.pos.x, z.z - player.pos.z) < z.r) { env.playerLit = true; break; }
    if (!env.playerLit && pool.isLitAt(player.pos.x, player.pos.z, pf)) env.playerLit = true;
    if (!env.playerLit && Math.hypot(player.pos.x, player.pos.z) < 4 && pf === GROUND) env.playerLit = true; // moon pool on the stage
  }
  let shine = 0;
  if (player.flashlight && flashlight.intensity > 0 && lion.floor === pf) {
    const head = lion.headPos(), eye = player.eye(_v1);
    const to = _v2.set(head.x - eye.x, head.y - eye.y, head.z - eye.z);
    const d = to.length(); to.divideScalar(d);
    const dot = to.dot(player.lookDir(_v3));
    if (d < 55 && dot > Math.cos(0.4) && navs[pf].lineClear(eye.x, eye.z, head.x, head.z, navs[pf].opaque)) {
      env.flashOnLion = true;
      const facing = -(Math.sin(lion.heading) * to.x + Math.cos(lion.heading) * to.z);
      shine = clamp((dot - Math.cos(0.4)) / (1 - Math.cos(0.4)), 0, 1) * Math.max(0, facing);
    }
  }
  lion.eyeShine += (shine - lion.eyeShine) * 0.3;
  return env;
}

const _flashDir = new THREE.Vector3(0, 0, -1);
function updateFlashlight(dt) {
  const eye = player.eye(_v1), dir = player.lookDir(_v2);
  _flashDir.lerp(dir, Math.min(1, dt * 14)).normalize();
  const rx = Math.cos(player.yaw), rz = -Math.sin(player.yaw);
  flashlight.position.set(eye.x + rx * 0.18, eye.y - 0.16, eye.z + rz * 0.18);
  flashlight.target.position.set(eye.x + _flashDir.x * 8, eye.y + _flashDir.y * 8, eye.z + _flashDir.z * 8);
  let I = player.flashlight ? 18 : 0;
  if (player.flashlight && player.battery < 0.2) {
    I *= 0.35 + player.battery * 3;
    if (Math.random() < (0.2 - player.battery) * 0.5) I *= Math.random() * 0.3;
  }
  flashlight.intensity = I;
  spill.intensity = I > 0 ? 0.5 : 0;
  spill.position.set(eye.x + _flashDir.x * 1.2, eye.y, eye.z + _flashDir.z * 1.2);
  beam.update(flashlight.position, _flashDir, I / 18, camera.position, G.time, scene.fog.density);
}

const _fogC = new THREE.Color();
function updateLights(dt) {
  const pf = player.floor;
  pool.update(dt, player.pos.x, player.pos.y + 1.5, player.pos.z, pf, world.litFloors);
  const lit = world.litFloors[pf];
  const roof = pf === ROOF;
  const out = pf === GROUND && outdoors(player.pos.x, player.pos.z);
  hemi.intensity += ((lit ? 0.85 : out ? 0.68 : roof ? 0.55 : rig.mode === "top" ? 0.6 : 0.6) - hemi.intensity) * Math.min(1, dt * 2);
  moonDir.intensity = roof || out ? 0.9 : 0;
  // the shadow box follows the player (snapped to texels so the edges don't crawl)
  const moonOn = (roof || out) && quality.level < 2;
  moonDir.shadow.autoUpdate = moonOn;
  if (moonOn) {
    const tx = 110 / 2048, px = Math.round(player.pos.x / tx) * tx, pz = Math.round(player.pos.z / tx) * tx, py = pf * H;
    moonDir.position.set(px - 120, py + 180, pz - 100); moonDir.target.position.set(px, py, pz); moonDir.target.updateMatrixWorld();
  }
  const fogD = rig.mode === 'top' ? 0.012 : roof ? 0.007 : out ? 0.0085 : lit ? 0.014 : 0.017;
  // outdoors the fog takes the colour of the city-lit haze
  _fogC.setHex(roof || out ? 0x0d0b0c : 0x02040a);
  scene.fog.color.lerp(_fogC, Math.min(1, dt * 2));
  scene.fog.density += (fogD - scene.fog.density) * Math.min(1, dt * 2);
  if (flare.visible) flare.userData.light.intensity = 30 + Math.random() * 15;
}

function updateFinale(dt) {
  if (G.step === 6) {
    G.surviveT -= dt;
    const s = Math.max(0, Math.ceil(G.surviveT));
    hud.timer(`HELICOPTER ETA ${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`);
    if (G.surviveT < 35 && !heli.g.visible) {
      heli.g.visible = true; heli.sound = audio.helicopter();
      hud.say([['you', 'I hear it! Rotors!']]);
    }
    if (G.surviveT <= 0) {
      setStep(7); hud.timer('');
      hud.say([['radio', 'We\'re down! Get on the pad, NOW!', 3]]);
      if (lion.floor === ROOF) lion.flee({ f: TOP - 2, x: 60, z: 0 });
    }
  }
  if (heli.g.visible) {
    G.heliT += dt;
    const k = G.step >= 7 ? 1 : clamp(1 - G.surviveT / 35, 0, 1);
    const hover = { x: HELIPAD.x + 8, y: ROOF * H + 16, z: HELIPAD.z };
    const from = { x: 380, y: 140, z: -120 };
    const e = 1 - Math.pow(1 - k, 2);
    const x = lerp(from.x, hover.x, e), z = lerp(from.z, hover.z, e);
    let y = lerp(from.y, hover.y, e);
    if (G.step >= 7) { G.landT = (G.landT || 0) + dt; y = lerp(hover.y, ROOF * H + 1.8, clamp(G.landT / 5, 0, 1)); }
    heli.g.position.set(G.step >= 7 ? lerp(hover.x, HELIPAD.x, clamp((G.landT || 0) / 5, 0, 1)) : x, y + Math.sin(G.time * 1.3) * 0.3, z);
    heli.rotor.rotation.y += dt * 30;
    heli.blink.material.opacity = Math.sin(G.time * 6) > 0.5 ? 1 : 0.1;
    heli.sound?.setPos({ x: heli.g.position.x, y: heli.g.position.y, z: heli.g.position.z });
    heli.sound?.setVol(0.9);
    heliSpot.intensity = 400;
    heliSpot.position.copy(heli.g.position);
    const sweep = G.time * 0.7;
    heliSpot.target.position.set(HELIPAD.x + Math.cos(sweep) * 10, ROOF * H, HELIPAD.z + Math.sin(sweep * 1.3) * 12);
    // the searchlight spooks the lion
    if (lion.floor === ROOF && lion.state !== ST.FLEE && lion.state !== ST.KILL && lion.state !== ST.IDLE) {
      const t = heliSpot.target.position;
      if (Math.hypot(lion.pos.x - t.x, lion.pos.z - t.z) < 5) {
        lion.roarCall(0.9, false);
        lion.flee({ f: TOP - 2, x: 60, z: 0 });
        hud.say([['you', 'The searchlight — it\'s backing off!']]);
      }
    }
  }
  if (G.step === 7 && G.phase === 'playing' && player.floor === ROOF && Math.hypot(player.pos.x - HELIPAD.x, player.pos.z - HELIPAD.z) < HELIPAD.r) win();
}

// first frame: show the intro behind the overlay
rig.update(player, 0.016);
requestAnimationFrame(frame);
window.__game = { G, input, player, lion, world, navs, elev, rig, hud, renderer, pipe, quality, flashlight, setStep, powerOn, consoleAction, fireFlare, pickups, throwMeat };
// test hook: advance the simulation without rendering
window.__game.sim = (seconds, dt = 1 / 30) => { for (let t = 0; t < seconds; t += dt) { update(dt); input.pressed.clear(); } };
