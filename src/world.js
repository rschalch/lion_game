// Builds the Halvorsen Galleria: a cross-shaped, seven-floor mall with a Grand Atrium plaza,
// four wings of stores and a themed court at the end of each wing. Static geometry is merged
// per floor and material to keep draw calls low; store doors are instanced so they can break.
import * as THREE from 'three';
import { mergeGeometries } from 'three/addons/utils/BufferGeometryUtils.js';
import * as T from './textures.js';
import {
  H, FLOORS, ROOF, TOP, GROUND, levelOf, COR, BACK, DEPTH, SHOP_D, GAL_COR, GAL_DEPTH, SW, STORE_CEIL, CEIL, PLAZA, WING_SLOTS, WING_END, COURT_D, COURT_HW, EXT,
  WINGS, GALLERIES, LINKS, ANCHORS, ANCHOR_D, ANCHOR_BRANDS, anchorType, rotPt, FOOTPRINT, FOOTPRINT_KIND, PARK_FOOTPRINT, inFootprint, inPark, ATRIUM, WELLS, VOIDS, voidsFor, ESC_W, RAMPS, LADDER, ELEV, OPS, HELIPAD, CLIMB,
  LAYOUT, STORE_NAMES, STORE_STYLE, LIT_COLORS, LEVEL_STYLE, TORCH_SHOPS, EXITS,
} from './config.js';
import { mulberry32 } from './util.js';
import { buildCity } from './city.js';

const RY = [0, -Math.PI / 2, Math.PI, Math.PI / 2];
// current street: corridor half-width and shop depth (wings 11/15, galleries 6/12)
let SC = COR, SD = DEPTH;
const _m = new THREE.Matrix4(), _q = new THREE.Quaternion(), _e = new THREE.Euler(), _p = new THREE.Vector3(), _one = new THREE.Vector3(1, 1, 1);
const geoCache = new Map();
function boxGeo(w, h, d) {
  const k = `${w.toFixed(3)}|${h.toFixed(3)}|${d.toFixed(3)}`;
  let g = geoCache.get(k);
  if (!g) { g = new THREE.BoxGeometry(w, h, d); geoCache.set(k, g); }
  return g;
}
export function scaleUV(g, su, sv) {
  const uv = g.attributes.uv;
  for (let i = 0; i < uv.count; i++) uv.setXY(i, uv.getX(i) * su, uv.getY(i) * sv);
  uv.needsUpdate = true;
  return g;
}

class Batch {
  constructor() { this.groups = new Map(); }
  add(geo, mat, matrix, cast) {
    // geometries only merge with others that have the same attributes and indexing
    const key = mat.uuid + (cast ? ':c' : ':n') + (geo.index ? ':i' : ':u') + Object.keys(geo.attributes).sort().join(',');
    let e = this.groups.get(key);
    if (!e) { e = { mat, cast, geos: [] }; this.groups.set(key, e); }
    e.geos.push(geo.clone().applyMatrix4(matrix));
  }
  build(parent) {
    for (const e of this.groups.values()) {
      const merged = mergeGeometries(e.geos, false);
      e.geos.forEach((g) => g.dispose());
      if (!merged) continue;
      const mesh = new THREE.Mesh(merged, e.mat);
      mesh.castShadow = e.cast; mesh.receiveShadow = true;
      mesh.matrixAutoUpdate = false; mesh.updateMatrix();
      parent.add(mesh);
    }
    this.groups.clear();
  }
}

export class FloorBuilder {
  constructor(f, root) {
    this.f = f; this.y0 = f * H;
    this.main = new Batch(); this.ceil = new Batch();
    this.group = new THREE.Group(); this.ceilGroup = new THREE.Group();
    root.add(this.group, this.ceilGroup);
    this.colliders = []; this.navBlocks = []; this.wanderPoints = []; this.decks = [];
    this.doorSpecs = [];
  }
  geo(geometry, mat, x, y, z, { rx = 0, ry = 0, rz = 0, ceil = false, cast = true } = {}) {
    _e.set(rx, ry, rz, 'YXZ'); _q.setFromEuler(_e); _p.set(x, y + this.y0, z);
    _m.compose(_p, _q, _one);
    (ceil ? this.ceil : this.main).add(geometry, mat, _m, cast);
  }
  box(x, y, z, w, h, d, mat, o = {}) {
    const { collide = true, opaque = true, ceil = false, cast = true, visible = true, rx = 0, ry = 0, rz = 0 } = o;
    if (visible) this.geo(boxGeo(w, h, d), mat, x, y, z, { ceil, cast, rx, ry, rz });
    if (collide) return this.collider(x - w / 2, x + w / 2, z - d / 2, z + d / 2, y + h / 2, opaque);
    return null;
  }
  collider(minX, maxX, minZ, maxZ, top = 3, opaque = true) {
    const c = { minX: Math.min(minX, maxX), maxX: Math.max(minX, maxX), minZ: Math.min(minZ, maxZ), maxZ: Math.max(minZ, maxZ), top, opaque };
    this.colliders.push(c);
    return c;
  }
  floorPlane(r, mat, y = 0, tile = 4) {
    const w = r.maxX - r.minX, d = r.maxZ - r.minZ;
    const g = scaleUV(new THREE.PlaneGeometry(w, d), w / tile, d / tile);
    this.geo(g, mat, (r.minX + r.maxX) / 2, y, (r.minZ + r.maxZ) / 2, { rx: -Math.PI / 2, cast: false });
  }
  ceilPlane(r, mat, y) {
    const w = r.maxX - r.minX, d = r.maxZ - r.minZ;
    this.geo(new THREE.PlaneGeometry(w, d), mat, (r.minX + r.maxX) / 2, y, (r.minZ + r.maxZ) / 2, { rx: Math.PI / 2, cast: false, ceil: true });
  }
  // Static meshes are merged into the floor's batches (one draw call per material); anything that
  // moves or is swapped later must be flagged obj.userData.dynamic = true.
  add(obj, ceil = false) {
    obj.position.y += this.y0;
    if (obj.isMesh && !obj.isInstancedMesh && !obj.userData.dynamic && !Array.isArray(obj.material)) {
      obj.updateMatrix();
      (ceil ? this.ceil : this.main).add(obj.geometry, obj.material, obj.matrix, obj.castShadow);
      return obj;
    }
    (ceil ? this.ceilGroup : this.group).add(obj);
    return obj;
  }
  finish() { this.main.build(this.group); this.ceil.build(this.ceilGroup); }
}

// A rotated/translated view of a FloorBuilder: build in local coordinates (wing along +x),
// everything lands in world space. Rotations are multiples of 90 degrees, so boxes and
// colliders stay axis-aligned.
export class Frame {
  constructor(B, ox = 0, oz = 0, rot = 0) { this.B = B; this.f = B.f; this.ox = ox; this.oz = oz; this.rot = rot; }
  pt(x, z) { const [a, b] = rotPt(this.rot, x, z); return { x: this.ox + a, z: this.oz + b }; }
  dir(x, z) { const [a, b] = rotPt(this.rot, x, z); return { x: a, z: b }; }
  rect(minX, maxX, minZ, maxZ) {
    const p = this.pt(minX, minZ), q = this.pt(maxX, maxZ);
    return { minX: Math.min(p.x, q.x), maxX: Math.max(p.x, q.x), minZ: Math.min(p.z, q.z), maxZ: Math.max(p.z, q.z) };
  }
  box(x, y, z, w, h, d, mat, o = {}) {
    const p = this.pt(x, z), odd = this.rot % 2;
    return this.B.box(p.x, y, p.z, odd ? d : w, h, odd ? w : d, mat, o);
  }
  collider(minX, maxX, minZ, maxZ, top, opaque) { const r = this.rect(minX, maxX, minZ, maxZ); return this.B.collider(r.minX, r.maxX, r.minZ, r.maxZ, top, opaque); }
  floorPlane(r, mat, y, tile) { this.B.floorPlane(this.rect(r.minX, r.maxX, r.minZ, r.maxZ), mat, y, tile); }
  ceilPlane(r, mat, y) { this.B.ceilPlane(this.rect(r.minX, r.maxX, r.minZ, r.maxZ), mat, y); }
  geo(geometry, mat, x, y, z, o = {}) { const p = this.pt(x, z); this.B.geo(geometry, mat, p.x, y, p.z, { ...o, ry: (o.ry || 0) + RY[this.rot] }); }
  add(obj, ceil = false) {
    const p = this.pt(obj.position.x, obj.position.z);
    obj.position.x = p.x; obj.position.z = p.z;
    obj.rotation.order = 'YXZ'; obj.rotation.y += RY[this.rot];
    return this.B.add(obj, ceil);
  }
  wander(x, z) { this.B.wanderPoints.push(this.pt(x, z)); }
  navBlock(minX, maxX, minZ, maxZ) { this.B.navBlocks.push(this.rect(minX, maxX, minZ, maxZ)); }
}

// Split rectangle r minus holes into axis-aligned rectangles.
export function rectMinus(r, holes) {
  const xs = new Set([r.minX, r.maxX]), zs = new Set([r.minZ, r.maxZ]);
  for (const h of holes) {
    xs.add(Math.max(r.minX, Math.min(r.maxX, h.minX))); xs.add(Math.max(r.minX, Math.min(r.maxX, h.maxX)));
    zs.add(Math.max(r.minZ, Math.min(r.maxZ, h.minZ))); zs.add(Math.max(r.minZ, Math.min(r.maxZ, h.maxZ)));
  }
  const X = [...xs].sort((a, b) => a - b), Z = [...zs].sort((a, b) => a - b);
  const out = [];
  for (let j = 0; j < Z.length - 1; j++) {
    let run = null;
    for (let i = 0; i < X.length - 1; i++) {
      const cx = (X[i] + X[i + 1]) / 2, cz = (Z[j] + Z[j + 1]) / 2;
      const hole = holes.some((h) => cx > h.minX && cx < h.maxX && cz > h.minZ && cz < h.maxZ);
      if (!hole) {
        if (run) run.maxX = X[i + 1];
        else run = { minX: X[i], maxX: X[i + 1], minZ: Z[j], maxZ: Z[j + 1] };
      } else if (run) { out.push(run); run = null; }
    }
    if (run) out.push(run);
  }
  return out.filter((q) => q.maxX - q.minX > 0.01 && q.maxZ - q.minZ > 0.01);
}

export const rampRect = (r) => {
  const a = Math.min(r.low, r.high), b = Math.max(r.low, r.high), w = ESC_W + 0.15;
  return r.axis === 'x' ? { minX: a, maxX: b, minZ: r.c - w, maxZ: r.c + w } : { minX: r.c - w, maxX: r.c + w, minZ: a, maxZ: b };
};

// Outline of the footprint as wall segments (computed once on a 1 m raster).
// Each segment: { axis: 'x'|'z', at, a, b, inside: +1|-1 } — a wall on the line axis=at from a to b;
// `inside` is the side (sign along the normal) where the building is.
export function footprintEdges(inFn = inFootprint) {
  const N = EXT * 2, inside = (i, j) => i >= 0 && j >= 0 && i < N && j < N && inFn(-EXT + i + 0.5, -EXT + j + 0.5);
  const segs = [];
  // walls parallel to x (constant z)
  for (let j = 0; j <= N; j++) {
    let run = null;
    for (let i = 0; i <= N; i++) {
      const a = i < N ? inside(i, j - 1) : false, b = i < N ? inside(i, j) : false;
      const edge = a !== b ? (b ? 1 : -1) : 0;
      if (edge && run && run.inside === edge) run.b = -EXT + i + 1;
      else { if (run) segs.push(run); run = edge ? { axis: 'x', at: -EXT + j, a: -EXT + i, b: -EXT + i + 1, inside: edge } : null; }
    }
  }
  for (let i = 0; i <= N; i++) {
    let run = null;
    for (let j = 0; j <= N; j++) {
      const a = j < N ? inside(i - 1, j) : false, b = j < N ? inside(i, j) : false;
      const edge = a !== b ? (b ? 1 : -1) : 0;
      if (edge && run && run.inside === edge) run.b = -EXT + j + 1;
      else { if (run) segs.push(run); run = edge ? { axis: 'z', at: -EXT + i, a: -EXT + j, b: -EXT + j + 1, inside: edge } : null; }
    }
  }
  return segs;
}

function makeMaterials() {
  const std = (o) => new THREE.MeshStandardMaterial(o);
  const M = {
    floor: std({ map: T.floorTexture(), roughness: 0.32, metalness: 0.05 }),
    marble: std({ map: T.marbleTexture(), roughness: 0.18, metalness: 0.08 }),
    marbleWarm: std({ map: T.marbleTexture([214, 196, 170]), roughness: 0.22, metalness: 0.06 }),
    storeFloor: [0x4a3b2e, 0x3a3d42, 0x5a5048].map((c) => std({ color: c, roughness: 0.85 })),
    wall: std({ color: 0x8c8780, roughness: 0.92 }),
    wallDark: std({ color: 0x2e2d2b, roughness: 0.95 }),
    stone: std({ color: 0xb8ad9c, roughness: 0.7 }),
    concrete: std({ map: T.plainNoiseTexture('#6a6762', 18), roughness: 0.95 }),
    pillar: std({ color: 0xa29d94, roughness: 0.6 }),
    ceiling: std({ color: 0x232325, roughness: 1 }),
    shutter: std({ map: T.shutterTexture(), metalness: 0.55, roughness: 0.45 }),
    glass: std({ color: 0x9fc0dd, transparent: true, opacity: 0.12, roughness: 0.05, metalness: 0.6, depthWrite: false }),
    doorGlass: std({ color: 0xa8c8e8, transparent: true, opacity: 0.2, roughness: 0.04, metalness: 0.7, depthWrite: false }),
    railGlass: std({ color: 0xa8c8e0, transparent: true, opacity: 0.2, roughness: 0.05, metalness: 0.5, depthWrite: false }),
    frame: std({ color: 0x24262a, metalness: 0.6, roughness: 0.4 }),
    brass: std({ color: 0xb08d57, metalness: 0.9, roughness: 0.3 }),
    shelf: std({ color: 0x3b3f46, roughness: 0.7, metalness: 0.2 }),
    counter: std({ color: 0x5b4636, roughness: 0.6 }),
    products: [0x8a2f2f, 0x2f5f8a, 0xb3a23a, 0x3a8a55, 0x7a4a8a, 0xcc7a33, 0xdedede, 0x222222].map((c) => std({ color: c, roughness: 0.75 })),
    planter: std({ color: 0x4a4640, roughness: 0.8 }),
    plant: std({ color: 0x1f3a22, roughness: 1, flatShading: true }),
    palm: std({ color: 0x2a4a26, roughness: 0.9, flatShading: true, side: THREE.DoubleSide }),
    trunk: std({ color: 0x5a4632, roughness: 1 }),
    wood: std({ color: 0x6b4a2f, roughness: 0.7 }),
    sofa: [0x5a2a30, 0x2f4a5a, 0x4a4a2a, 0x3a2a4a].map((c) => std({ color: c, roughness: 0.95 })),
    play: [0xd8423a, 0x2f8fd8, 0xf2c230, 0x3ab05a, 0xa050d0].map((c) => std({ color: c, roughness: 0.6 })),
    kiosk: std({ color: 0x3c4a55, roughness: 0.5, metalness: 0.3 }),
    metal: std({ color: 0x5a5f66, roughness: 0.45, metalness: 0.7 }),
    steel: std({ color: 0x8d949c, roughness: 0.3, metalness: 0.85 }),
    steps: std({ map: T.stepsTexture(), roughness: 0.5, metalness: 0.6 }),
    stage: std({ color: 0x4a1012, roughness: 0.9 }),
    bars: std({ color: 0x9a9a9a, metalness: 0.8, roughness: 0.35 }),
    hay: std({ color: 0x8a7238, roughness: 1 }),
    roof: std({ map: T.plainNoiseTexture('#3e3d3a', 26, 6000), roughness: 1 }),
    hvac: std({ color: 0x777b80, roughness: 0.6, metalness: 0.4 }),
    water: std({ map: T.waterTexture(), color: 0x6a8a9a, roughness: 0.05, metalness: 0.5, transparent: true, opacity: 0.92 }),
    screen: new THREE.MeshBasicMaterial({ map: T.screenTexture(), color: 0x7f93a8 }),
    // curtain walls: real glass now (the city outside is real)
    window: std({ color: 0x8aa4c0, transparent: true, opacity: 0.1, roughness: 0.05, metalness: 0.7, depthWrite: false, side: THREE.DoubleSide }),
    exit: new THREE.MeshBasicMaterial({ map: T.exitTexture() }),
    helipad: std({ map: T.helipadTexture(), roughness: 0.9 }),
    redLamp: new THREE.MeshBasicMaterial({ color: 0xff2a1a }),
    fabric: std({ color: 0x5a2230, roughness: 1, side: THREE.DoubleSide }),
    poster: [0x6a1a2a, 0x1a3a6a, 0x5a4a1a, 0x2a5a3a].map((c) => std({ color: c, roughness: 0.6 })),
    fixtures: [],
  };
  M.water.map.repeat.set(2, 2);
  M.floorL = LEVEL_STYLE.map((st) => std({ map: T.floorTexture(st.floor), roughness: 0.3, metalness: 0.05 }));
  M.wallL = LEVEL_STYLE.map((st) => std({ color: st.wall, roughness: 0.9 }));
  M.park = std({ map: T.plainNoiseTexture('#55534f', 14, 5000), roughness: 0.95 });
  M.paint = new THREE.MeshBasicMaterial({ color: 0xcfcab8 });
  M.yellow = std({ color: 0xd8b02a, roughness: 0.6 });
  M.cars = [0x8a1c1c, 0x1c3a6a, 0x2a2a2a, 0xb8b8b8, 0xe0e0e0, 0x2a4a2a, 0x5a4a2a, 0x3a3a5a].map((c) => std({ color: c, roughness: 0.35, metalness: 0.6 }));
  M.carGlass = std({ color: 0x0c1218, roughness: 0.1, metalness: 0.8 });
  M.tyre = std({ color: 0x111111, roughness: 0.9 });
  M.torch = new THREE.MeshBasicMaterial({ color: 0xfff2c8, toneMapped: false });
  M.fruit = [0xd83a2a, 0xf2a030, 0xf2d830, 0x4ab040, 0x8a3ab0].map((c) => std({ color: c, roughness: 0.6 }));
  M.mannequin = std({ color: 0xd8d0c8, roughness: 0.4, metalness: 0.1 });
  M.rug = [0x6a2a2a, 0x2a4a6a, 0x5a5a2a].map((c) => std({ color: c, roughness: 1 }));
  M.tile = std({ map: T.floorTexture([206, 212, 214]), roughness: 0.25, metalness: 0.05 });
  M.mirror = std({ color: 0x9aa8b8, roughness: 0.04, metalness: 1 });
  M.stall = std({ color: 0x4a5866, roughness: 0.5, metalness: 0.3 });
  M.porcelain = std({ color: 0xe6e8ea, roughness: 0.15 });
  M.bin = std({ color: 0x2a3a30, roughness: 0.6, metalness: 0.3 });
  M.paper = std({ color: 0xd8d2c4, roughness: 1, side: THREE.DoubleSide });
  M.cartMetal = std({ color: 0xa0a8b0, roughness: 0.3, metalness: 0.9, transparent: true, opacity: 0.55, depthWrite: false });
  M.vend = [0xa82020, 0x2050a8, 0x1c1c1c].map((c) => std({ color: c, roughness: 0.4, metalness: 0.4 }));
  M.carpet = std({ map: T.plainNoiseTexture('#3a1420', 14, 777), roughness: 1 });
  M.carpetArcade = std({ map: T.plainNoiseTexture('#141030', 22, 778), roughness: 1 });
  M.seat = std({ color: 0x5a1420, roughness: 0.9 });
  M.cabinet = [0x161616, 0x24123a, 0x10263a, 0x3a1010].map((c) => std({ color: c, roughness: 0.5, metalness: 0.2 }));
  for (let f = 0; f <= ROOF; f++) M.fixtures.push(std({ color: 0x3a3a3a, emissive: f >= GROUND && f < FLOORS ? LEVEL_STYLE[levelOf(f)].fix : 0xe8fff0, emissiveIntensity: 0, roughness: 0.6 }));
  return M;
}
const litCache = new Map();
function litMat(color) {
  if (!litCache.has(color)) litCache.set(color, new THREE.MeshBasicMaterial({ color }));
  return litCache.get(color);
}
// neon tube colour: bright, not tone-mapped, so bloom picks it up
const neonCache = new Map();
function neonMat(color) {
  if (!neonCache.has(color)) neonCache.set(color, new THREE.MeshBasicMaterial({ color: new THREE.Color(color).multiplyScalar(1.6), toneMapped: false }));
  return neonCache.get(color);
}
const NEON_ICON_BY_FLOOR = [['cup', 'cone', 'glass', 'fork'], ['heart', 'diamond', 'star'], ['bolt', 'note', 'eye'], ['star', 'heart'], ['diamond', 'eye', 'heart'], ['bolt', 'star'], ['fork', 'cup', 'glass', 'cone', 'note']];
const ICON_RULES = [
  ['cup', /CAF|COFFEE|TEA|BREW|BEAN|ROAST|MATCHA|PRESSA/], ['cone', /ICE|GELATO|SWEET|CANDY|CHOCO|DONUT|CREPE|WAFFLE|PANCAKE|CHURRO|FROZEN|MILKSHAKE|SMOOTHIE|JUICE|BUBBLE/],
  ['glass', /BAR$|BAR |WINE|COCKTAIL|PUB|CELLAR|TAPAS/], ['fork', /GRILL|BURGER|PIZZA|NOODLE|SUSHI|TACO|WOK|KEBAB|RAMEN|PHO|CURRY|STEAK|BBQ|DELI|KITCHEN|DUMPLING|FALAFEL|GYRO|CHICKEN|POKE|HOT DOG|SALAD|SOUP|BAKERY|CRUST|BAGEL/],
  ['diamond', /JEWEL|GEMMA|DIAMOND|PEARL|LUXE|GOLD|WATCH|ONYX/], ['eye', /OPTIC|EYE|LENS|CAMERA|VISION|IRIS|OBSCURA/],
  ['note', /MUSIC|VINYL|SOUND|HI-FI|RADIO|KARAOKE|STUDIO/], ['bolt', /VOLT|BYTE|CHIP|PIXEL|PLUG|BOLT|GADGET|QUANTUM|ROBOT|DRONE|CODE|CABLE|PHONE|GAME|ARCADE|LASER|VR/],
  ['heart', /BEAUTY|SPA|AURA|BLOOM|FLOWER|BELLA|NAIL|LASH|SKIN|SCENT|PERFUM|KIDS|BABY|DOLL|LOVE|ROSA/],
];
function iconFor(text, rng) {
  for (const [icon, re] of ICON_RULES) if (re.test(text)) return icon;
  return rng() < 0.35 ? 'star' : null;
}
function neonSign(rng, f, text, color, { w = 6.4, h = 1.6, icon } = {}) {
  const fonts = T.NEON_FONTS;
  const tex = T.neonSignTexture(text, '#' + new THREE.Color(color).getHexString(), {
    font: fonts[Math.floor(rng() * fonts.length)], icon: icon === undefined ? iconFor(text, rng) : icon,
  });
  const mat = new THREE.MeshBasicMaterial({ map: tex, toneMapped: false, color: new THREE.Color(1.35, 1.35, 1.35) });
  return { mesh: new THREE.Mesh(new THREE.PlaneGeometry(w, h), mat), mat };
}

// ---------------------------------------------------------------------------------------------
// barriers (void edges, escalator sides, parapets): never climbable, so you can't vault into a drop
export const bar = (c) => { if (c) c.barrier = true; return c; };
const MEAT_RE = /BUTCHER|GRILL|FISH|DELI|SUSHI|TAPAS|DUMPLING|ROAST|BURGER|STEAK|KEBAB|TACO|WOK|NOODLE/;
export function buildWorld(scene) {
  const rng = mulberry32(20261112);
  const root = new THREE.Group();
  scene.add(root);
  const M = makeMaterials();
  const W = {
    root, M, floors: [], links: [], lightSources: [], litZones: [], openStores: [], closedStores: [], doors: [], fountains: [],
    elevator: { doors: [] }, breakerLamps: [], hatch: null, helipadLamps: null, beacon: null, neonMats: [], torchShops: [], foodSpots: [], meatStores: [],
  };
  const edges = footprintEdges();
  for (let f = 0; f <= ROOF; f++) W.floors.push(new FloorBuilder(f, root));
  const parkEdges = footprintEdges(inPark);
  buildParking(W, M, rng, parkEdges);
  for (let f = GROUND; f < FLOORS; f++) buildFloor(W, f, M, rng, edges);
  buildEscalators(W, M);
  buildElevator(W, M);
  buildRoof(W, M, rng, edges);
  buildLinks(W);
  buildOutside(scene);
  // the city: always drawn (it's seen from every floor and the roof); its colliders join the ground floor
  W.city = buildCity(W, M, mulberry32(777), root, edges);
  for (const B of W.floors) { B.finish(); buildDoors(W, B, M); }
  W.applyDoor = applyDoor;
  // Where a hungry lion finds food: butchers, grills and delis (open ones; it can't open doors),
  // plus the food court kitchens and the food trucks (added while building those).
  for (const st of W.openStores.concat(W.closedStores)) {
    if (!MEAT_RE.test(st.name || '')) continue;
    W.meatStores.push(st);
    if (W.openStores.includes(st)) W.foodSpots.push({ f: st.f, x: st.spots[0].x, z: st.spots[0].z, name: st.name, left: 2 });
  }
  return W;
}

function buildFloor(W, f, M, rng, edges) {
  const B = W.floors[f], P = new Frame(B), lv = levelOf(f), style = LEVEL_STYLE[lv];
  const atlas = new T.SignAtlas();
  const atlasMat = new THREE.MeshStandardMaterial({ map: atlas.tex, roughness: 0.7 });
  const voids = voidsFor(f);

  // ---- floor slab (its underside is the ceiling of the floor below) and floor finish
  const holes = [...voids, ...RAMPS.filter((r) => r.f === f - 1).map(rampRect), ...(f > GROUND ? [LADDER.rect] : [])];
  FOOTPRINT.forEach((fr, i) => {
    const kind = FOOTPRINT_KIND[i];
    const mat = kind === 'plaza' ? M.marble : kind === 'court' || kind === 'corner' || kind === 'link' ? M.marbleWarm : M.floorL[lv];
    const tile = mat === M.floorL[lv] ? 4 : 8;
    for (const r of rectMinus(fr, holes)) {
      B.box((r.minX + r.maxX) / 2, -0.16, (r.minZ + r.maxZ) / 2, r.maxX - r.minX, 0.3, r.maxZ - r.minZ, M.ceiling, { collide: false, cast: false });
      B.floorPlane(r, mat, 0.002, tile);
    }
  });
  for (const v of voids) { bar(B.collider(v.minX, v.maxX, v.minZ, v.maxZ, 1.1, false)); railing(B, v, M); }
  // moonlight falling through the skylights
  for (const v of VOIDS) {
    W.lightSources.push({ f, x: (v.minX + v.maxX) / 2, y: f * H + 3.5, z: (v.minZ + v.maxZ) / 2, color: new THREE.Color(0x6f8cff), intensity: v === ATRIUM ? 9 : 6, distance: 24, on: true });
    W.litZones.push({ f, x: (v.minX + v.maxX) / 2, z: (v.minZ + v.maxZ) / 2, r: v === ATRIUM ? 5 : 3.5 });
  }

  // ---- outer walls (with tall windows on the far walls of the courts)
  outerWalls(W, B, f, edges, M.wallL[lv], M);

  // ---- the four wings and the four galleries
  const names = STORE_NAMES[lv].slice();
  for (let i = names.length - 1; i > 0; i--) { const j = Math.floor(rng() * (i + 1)); [names[i], names[j]] = [names[j], names[i]]; }
  const ctx = { W, B, f, lv, style, M, rng, atlas, atlasMat, names, ni: 0, li: lv * 3 };
  for (const [wk, wf] of Object.entries(WINGS)) {
    const F = new Frame(B, wf.ox, wf.oz, wf.rot);
    buildStreet(ctx, F, { cor: COR, depth: DEPTH, slots: { [-1]: WING_SLOTS, 1: WING_SLOTS }, codes: (s) => LAYOUT[f][wk + s], len: WING_SLOTS * SW, big: true, service: true });
    buildCourt(W, F, B, f, wk, M, rng, atlas, atlasMat);
  }
  GALLERIES.forEach((g, gi) => {
    for (const arm of ['A', 'B']) {
      const a = g['arm' + arm], F = new Frame(B, a.ox, a.oz, a.rot);
      buildStreet(ctx, F, { cor: GAL_COR, depth: GAL_DEPTH, slots: a.slots, codes: (s) => LAYOUT[f][`G${gi}${arm}${s}`], len: a.len, big: false });
    }
    buildCorner(ctx, g);
  });
  for (const l of LINKS) buildLink(ctx, l);
  for (const a of ANCHORS) buildAnchor(ctx, a);

  buildPlaza(W, P, B, f, M, rng);
  if (f === GROUND) buildStage(W, B, M, rng);
}

function outerWalls(W, B, f, edges, wallMat, M) {
  for (const s of edges) {
    const len = s.b - s.a, mid = (s.a + s.b) / 2;
    const outer = Math.abs(s.at) === EXT;
    const pos = (along, off) => (s.axis === 'x' ? [along, s.at + off * s.inside] : [s.at + off * s.inside, along]);
    const [wx, wz] = pos(mid, -0.15);
    const dims = s.axis === 'x' ? [len + 0.3, 0.3] : [0.3, len + 0.3];
    if (outer && f === GROUND && s.axis === 'z' && s.at === -EXT) {
      // West Court: the main entrance. Locked shutters across glass doors.
      B.box(wx, CEIL / 2, wz, dims[0], CEIL, dims[1], wallMat);
      const [ex, ez] = pos(0, 0.08);
      B.box(ex, 2.6, ez, 0.1, 5.2, 16, M.shutter, { collide: false });
      const sg = new THREE.Mesh(new THREE.PlaneGeometry(1.4, 0.5), M.exit); sg.position.set(ex + 0.07, 5.8, ez); sg.rotation.y = Math.PI / 2; B.add(sg);
      const top = new THREE.Mesh(new THREE.PlaneGeometry(16, 1.0), M.window); top.position.set(ex - 0.04, 6.25, ez); top.rotation.y = Math.PI / 2; B.add(top);
      continue;
    }
    if (f > 0 && isCurtain(s)) {
      // curtain wall: glass from 0.5 m to the ceiling, mullions every 4 m; emergency exits cut doors into it
      const gaps = f === GROUND ? exitsOn(s) : [];
      const pieces = [];
      let a0 = s.a;
      for (const e of gaps) { const u = s.axis === 'x' ? e.x : e.z; pieces.push([a0, u - e.w / 2]); a0 = u + e.w / 2; }
      pieces.push([a0, s.b]);
      const ry = s.axis === 'x' ? (s.inside > 0 ? 0 : Math.PI) : (s.inside > 0 ? Math.PI / 2 : -Math.PI / 2);
      const pane = (a, b, y0, y1) => {
        if (b - a < 0.05) return;
        const [gx, gz] = pos((a + b) / 2, -0.02);
        const win = new THREE.Mesh(new THREE.PlaneGeometry(b - a, y1 - y0), M.window);
        win.position.set(gx, (y0 + y1) / 2, gz); win.rotation.y = ry; B.add(win);
      };
      for (const [a, b] of pieces) {
        if (b - a < 0.05) continue;
        const l = b - a, [px, pz] = pos((a + b) / 2, -0.15);
        B.box(px, CEIL / 2, pz, s.axis === 'x' ? l + (gaps.length ? 0 : 0.3) : 0.3, CEIL, s.axis === 'x' ? 0.3 : l + (gaps.length ? 0 : 0.3), wallMat, { visible: false });
        B.box(px, 0.25, pz, s.axis === 'x' ? l : 0.3, 0.5, s.axis === 'x' ? 0.3 : l, wallMat, { collide: false });
        pane(a + (a === s.a ? 0.5 : 0), b - (b === s.b ? 0.5 : 0), 0.5, CEIL - 0.4);
      }
      for (const e of gaps) {
        const u = s.axis === 'x' ? e.x : e.z;
        pane(u - e.w / 2, u + e.w / 2, DOOR_H + 0.15, CEIL - 0.4);
        const [hx, hz] = pos(u, -0.08);
        B.box(hx, DOOR_H + 0.07, hz, s.axis === 'x' ? e.w : 0.16, 0.16, s.axis === 'x' ? 0.16 : e.w, M.frame, { collide: false });
        for (const d of [-1, 1]) { const [fx, fz] = pos(u + d * (e.w / 2 + 0.06), -0.08); B.box(fx, CEIL / 2, fz, 0.2, CEIL, 0.2, M.frame, { collide: false }); }
        exitDoor(W, B, e);
        const [sx, sz] = pos(u, 0.12);
        const sg = new THREE.Mesh(new THREE.PlaneGeometry(1.4, 0.5), M.exit); sg.position.set(sx, DOOR_H + 0.55, sz); sg.rotation.y = ry; B.add(sg);
      }
      for (let a = s.a + 0.5; a <= s.b - 0.5 + 0.01; a += (len - 1) / Math.round((len - 1) / 4)) {
        if (gaps.some((e) => Math.abs(a - (s.axis === 'x' ? e.x : e.z)) < e.w / 2 + 0.4)) continue;
        const [mx, mz] = pos(a, -0.08);
        B.box(mx, CEIL / 2, mz, 0.18, CEIL, 0.18, M.frame, { collide: false });
      }
      const [lx, lz] = pos(mid, -3);
      W.lightSources.push({ f, x: lx, y: f * H + 3.4, z: lz, color: new THREE.Color(0x6f8cff), intensity: 6, distance: 22, on: true });
      W.litZones.push({ f, x: lx, z: lz, r: 4 });
    } else B.box(wx, CEIL / 2, wz, dims[0], CEIL, dims[1], wallMat);
  }
}

// Which outline segments are glass curtain walls: the far walls of the courts and the walls of the
// gallery corner plazas and glass passages (the same on every shopping floor).
export function isCurtain(s) {
  const len = s.b - s.a, mid = (s.a + s.b) / 2;
  const cx0 = s.axis === 'x' ? mid : s.at - s.inside, cz0 = s.axis === 'x' ? s.at - s.inside : mid;
  const inR = (r) => cx0 > r.minX && cx0 < r.maxX && cz0 > r.minZ && cz0 < r.maxZ;
  const cornerWall = GALLERIES.some((g) => inR(g.corner)) || LINKS.some((l) => inR(l.rect));
  return (Math.abs(s.at) === EXT && len >= 20) || (cornerWall && len >= 10);
}
export function exitsOn(s) {
  return EXITS.filter((e) => (s.axis === 'x' ? Math.abs(e.z - s.at) < 0.01 && e.x > s.a && e.x < s.b : Math.abs(e.x - s.at) < 0.01 && e.z > s.a && e.z < s.b));
}
// an emergency exit: a pair of glass doors, locked by the lockdown; smash them to get out
function exitDoor(W, B, e) {
  const hw = e.axis === 'x' ? e.w / 2 : 0.15, hd = e.axis === 'x' ? 0.15 : e.w / 2;
  const cx = e.x + e.n.x * -0.15, cz = e.z + e.n.z * -0.15;
  const coll = B.collider(cx - hw, cx + hw, cz - hd, cz + hd, DOOR_H, false);
  const d = { type: 'glass', f: B.f, x: cx, z: cz, n: e.n, t: e.t, s: 1, width: e.w, collider: coll, broken: false, lift: 0, hidden: false, yaw: e.axis === 'x' ? 0 : Math.PI / 2, exit: e.name };
  B.doorSpecs.push(d); W.doors.push(d);
}

// A street: a corridor along local +x with shops on both sides (wings and gallery arms).
// Wings (o.service) have a 3 m staff corridor behind their shops: shops are 12 m deep, many have a
// back door into it, staff doors (B) lead in from the mall, and it dead-ends at the full-depth
// rooms (service, operations, restrooms, the start store) and at the department stores.
function buildStreet(ctx, F, o) {
  const { W, B, f, lv, M, rng, atlas, atlasMat } = ctx;
  SC = o.cor;
  const back = SC + o.depth;
  for (const s of [-1, 1]) {
    const n = o.slots[s], codes = o.codes(s);
    const isD = (i) => codes[i] === 'D';
    const svc = (i) => !!o.service && i >= 0 && i < n && !/[CFSRD]/.test(codes[i]);
    const sZ = (d) => s * (SC + d), zr = (a, b) => [Math.min(sZ(a), sZ(b)), Math.max(sZ(a), sZ(b))];
    for (let k = 0; k <= n; k++) {
      const x = k * SW;
      F.box(x, CEIL / 2, s * SC, 0.9, CEIL, 0.9, M.pillar);
      if (isD(k - 1) || isD(k)) continue; // the department store builds its own walls
      const shopD = svc(k - 1) || svc(k) ? SHOP_D : o.depth;
      F.box(x, STORE_CEIL / 2, s * (SC + shopD / 2), 0.3, STORE_CEIL, shopD, M.wallL[lv]);
      // across the staff corridor: a wall unless the corridor continues on both sides
      if (shopD < o.depth && !(svc(k - 1) && svc(k))) F.box(x, STORE_CEIL / 2, s * (SC + (SHOP_D + o.depth) / 2), 0.3, STORE_CEIL, o.depth - SHOP_D, M.concrete);
    }
    for (let i = 0; i < n; i++) {
      const code = codes[i], x0 = i * SW, cx = x0 + 6, fz = s * SC;
      if (code === 'D') continue;
      SD = svc(i) ? SHOP_D : o.depth;
      F.ceilPlane({ minX: x0, maxX: x0 + SW, minZ: Math.min(s * SC, s * back), maxZ: Math.max(s * SC, s * back) }, M.ceiling, STORE_CEIL);
      if (svc(i)) staffCorridor(ctx, F, x0, s, back, rng);
      if (code === 'X') { // open passage through to a gallery
        F.box(cx, (STORE_CEIL + CEIL) / 2, fz, 11.1, CEIL - STORE_CEIL, 0.3, M.wallDark, { collide: false, ceil: true });
        plainSign(F, cx, (STORE_CEIL + CEIL) / 2, s * (SC - 0.17), s < 0 ? 0 : Math.PI, o.big ? 'GALLERY  ›' : 'PASSAGE  ›', '#ffd27a', 4, 0.7);
        exitSign(F, cx, STORE_CEIL - 0.4, s * (SC - 0.2), s < 0 ? 0 : Math.PI, M);
        F.wander(cx, s * (SC + SD / 2));
        continue;
      }
      // every shop has its own back wall (neighbouring galleries back onto the wings); in the
      // wings some of them have a back door into the staff corridor
      if (code !== 'S') {
        const bz = s * (SC + SD - 0.05);
        const door = svc(i) && (code === 'B' || /[OP]/.test(code) || rng() < 0.4);
        if (!door) F.box(cx, STORE_CEIL / 2, bz, SW - 0.3, STORE_CEIL, 0.1, M.wallL[lv]);
        else {
          const [d0, d1] = code === 'B' ? [x0 + 4.5, x0 + 7.5] : [x0 + 1.1, x0 + 2.6];
          F.box((x0 + 0.15 + d0) / 2, STORE_CEIL / 2, bz, d0 - x0 - 0.15, STORE_CEIL, 0.1, M.wallL[lv]);
          F.box((d1 + x0 + SW - 0.15) / 2, STORE_CEIL / 2, bz, x0 + SW - 0.15 - d1, STORE_CEIL, 0.1, M.wallL[lv]);
          F.box((d0 + d1) / 2, (2.3 + STORE_CEIL) / 2, bz, d1 - d0, STORE_CEIL - 2.3, 0.1, M.wallL[lv], { collide: false });
          if (code !== 'B') F.box((d0 + d1) / 2, 2.45, s * (SC + SD + 0.02), 0.5, 0.18, 0.02, M.exit, { collide: false, cast: false });
        }
      }
      if (code !== 'S' && code !== 'C' && code !== 'R' && code !== 'B')
        F.box(cx, (STORE_CEIL + CEIL) / 2, fz, 11.1, CEIL - STORE_CEIL, 0.3, M.wallDark, { collide: false, ceil: true });
      const lit = code === 'L' || code === 'P' || code === 'T';
      const color = code === 'T' ? 0xffe08a : lit ? LIT_COLORS[ctx.li++ % LIT_COLORS.length] : null;
      switch (code) {
        case 'g': {
          const gname = ctx.names[ctx.ni++ % ctx.names.length];
          sign(W, F, f, rng, cx, s, gname, null, atlas, atlasMat);
          F.box(cx, 0.1, fz, 11.1, 0.2, 0.3, M.frame, { collide: false });
          F.box(cx, (DOOR_H + STORE_CEIL) / 2, fz, 11.1, STORE_CEIL - DOOR_H, 0.3, M.frame, { collide: false });
          addDoor(W, F, f, 'shutter', cx, s, 11.1);
          furnish(W, F, f, x0, s, STORE_STYLE[lv], M, rng, false, gname);
          break;
        }
        case 'w': case 'L': case 'O': case 'P': case 'F': case 'T': {
          const open = code === 'O' || code === 'P' || code === 'F' || code === 'T';
          const name = code === 'F' ? 'ATLAS SPORTS' : code === 'T' ? TORCH_SHOPS[lv % TORCH_SHOPS.length] : ctx.names[ctx.ni++ % ctx.names.length];
          const signMat = sign(W, F, f, rng, cx, s, name, color, atlas, atlasMat, code === 'T' ? 'bolt' : undefined);
          glassFront(W, F, f, x0, s, M, open);
          const style = code === 'F' ? 'start' : code === 'T' ? 'torch' : STORE_STYLE[lv] === 'tables' && rng() < 0.4 ? 'shelves' : STORE_STYLE[lv];
          furnish(W, F, f, x0, s, style, M, rng, open, name);
          if (lit) { storeLight(W, F, f, cx, s, color, code !== 'T' && rng() < 0.4, signMat); neonTrim(F, x0, s, color); }
          if (code === 'T') torchShop(W, F, f, x0, s, M, name);
          break;
        }
        case 'S': buildService(W, F, B, f, x0, s, M, atlas, atlasMat, rng); break;
        case 'C': buildOps(W, F, f, x0, s, M, rng); break;
        case 'R': buildRestrooms(ctx, F, x0, s); break;
        case 'B': buildStaffDoor(ctx, F, x0, s); break;
      }
      void zr;
    }
  }
  SD = o.depth;
  // corridor: ceiling fixtures (dark until power; a few faulty ones stutter on their own),
  // themed decor islands, benches, and the clutter of a mall evacuated in a hurry
  for (let x = 6; x < o.len; x += 12) {
    const faulty = rng() < (o.big ? 0.07 : 0.1);
    for (const z of [-(SC - 1.6), SC - 1.6]) {
      if (faulty) {
        const mat = new THREE.MeshBasicMaterial({ color: 0xdfe8ff, toneMapped: false });
        F.box(x, CEIL - 0.05, z, 2.2, 0.08, 0.5, mat, { collide: false, ceil: true, cast: false });
        const p = F.pt(x, z);
        W.lightSources.push({ f, x: p.x, y: f * H + CEIL - 0.6, z: p.z, color: new THREE.Color(0xdfe8ff), intensity: 16, distance: 16, on: true, flicker: rng() < 0.5 ? 'dying' : 'strobe', signMat: mat });
      } else F.box(x, CEIL - 0.05, z, 2.2, 0.08, 0.5, M.fixtures[f], { collide: false, ceil: true, cast: false });
    }
    const p = F.pt(x, 0);
    W.lightSources.push({ f, x: p.x, y: f * H + CEIL - 0.6, z: p.z, color: new THREE.Color(ctx.style.fix), intensity: 30, distance: 24, on: false, power: true });
  }
  const passage = (x) => o.big && [3, 8].some((sl) => x > sl * SW - 5 && x < sl * SW + SW + 5);
  if (o.big) {
    for (let x = 14, k = 0; x < o.len - 6; x += 24, k++) {
      if (passage(x)) continue; // keep the gallery passages clear
      decor(ctx, F, x, 0, k);
      for (const bz of [-(SC - 2.2), SC - 2.2]) bench(F, x + 12, bz, M, true);
    }
    if (ctx.style.decor === 'food') stringLights(F, o.len, SC, M);
    if (ctx.style.decor === 'tech') for (const z of [-3.2, 3.2]) F.box(o.len / 2, 0.012, z, o.len - 4, 0.02, 0.08, neonMat(0x3fd8ff), { collide: false, cast: false });
    directory(F, 30, -(SC - 3.5), M, f);
  } else {
    for (let x = 12; x < o.len - 6; x += 24) bench(F, x, 0, M, true);
  }
  clutter(ctx, F, o, passage);
  for (let x = 8; x < o.len; x += 16) { F.wander(x, -(SC - 3)); F.wander(x, SC - 3); }
  SC = COR; SD = DEPTH;
}

// ---- back of house ---------------------------------------------------------------------------
// The staff corridor behind a shop slot: bare concrete, pipes, an emergency lamp now and then,
// carts and boxes left where the staff dropped them.
function staffCorridor(ctx, F, x0, s, back, rng) {
  const { W, f, M } = ctx, z0 = SC + SHOP_D, zc = s * (z0 + (back - z0) / 2);
  F.floorPlane({ minX: x0, maxX: x0 + SW, minZ: Math.min(s * z0, s * back), maxZ: Math.max(s * z0, s * back) }, M.concrete, 0.012, 3);
  for (const dz of [-0.7, 0.4]) F.box(x0 + 6, STORE_CEIL - 0.35 + dz * 0.2, s * (back - 0.6) + dz * 0.3 * s, SW, 0.22, 0.22, M.metal, { collide: false, cast: false, ceil: true });
  const r = rng();
  if (r < 0.35) {
    const mat = new THREE.MeshBasicMaterial({ color: r < 0.15 ? 0xff3020 : 0xe8f0ff, toneMapped: false });
    F.box(x0 + 6, STORE_CEIL - 0.1, zc, r < 0.15 ? 0.3 : 1.6, 0.08, r < 0.15 ? 0.3 : 0.2, mat, { collide: false, ceil: true, cast: false });
    const p = F.pt(x0 + 6, zc);
    W.lightSources.push({ f, x: p.x, y: f * H + STORE_CEIL - 0.5, z: p.z, color: new THREE.Color(r < 0.15 ? 0xff2a1a : 0xdfe8ff), intensity: r < 0.15 ? 5 : 9, distance: 10, on: true, flicker: r < 0.15 ? (rng() < 0.4 ? 'strobe' : false) : 'dying', signMat: mat });
  }
  const c = rng();
  if (c < 0.22) F.box(x0 + 2 + rng() * 8, 0.45, s * (back - 0.55), 1.3, 0.9, 0.8, M.wood, { opaque: 'low' });           // crates
  else if (c < 0.36) { F.box(x0 + 3 + rng() * 6, 0.55, s * (back - 0.6), 1.6, 1.1, 0.9, M.metal, { opaque: 'low' }); }   // a laundry cart
  else if (c < 0.46) F.box(x0 + 3 + rng() * 6, 0.6, s * (back - 0.5), 0.7, 1.2, 0.7, M.play[1], { opaque: 'low' });     // a bin
  if (rng() < 0.3) F.wander(x0 + 6, zc);
}
function buildStaffDoor(ctx, F, x0, s) {
  const { W, f, M, rng, atlas, atlasMat } = ctx, cx = x0 + 6, Z = (d) => s * (SC + d);
  wallFront(F, x0, s, M, 2.2);
  sign(W, F, f, rng, cx, s, 'STAFF ONLY · NO ENTRY', null, atlas, atlasMat);
  F.floorPlane({ minX: x0 + 0.15, maxX: x0 + 11.85, minZ: Math.min(Z(0), Z(SD)), maxZ: Math.max(Z(0), Z(SD)) }, M.concrete, 0.01, 3);
  // a storeroom: shelving with boxes along both sides, a pallet, a cage trolley
  for (const rx of [x0 + 1.0, x0 + 11.0]) {
    F.box(rx, 1.1, Z(6), 1.2, 2.2, 8.5, M.shelf);
    for (let k = 0; k < 6; k++) F.box(rx, 0.5 + (k % 3) * 0.7, Z(2.6 + Math.floor(k / 3) * 4 + rng()), 0.9, 0.5, 1.1, M.wood, { collide: false });
  }
  F.box(x0 + 5, 0.3, Z(5.5), 1.4, 0.6, 1.2, M.wood, { opaque: 'low' });
  const mat = new THREE.MeshBasicMaterial({ color: 0xff3020, toneMapped: false });
  F.box(cx, STORE_CEIL - 0.1, Z(3), 0.3, 0.1, 0.3, mat, { collide: false, ceil: true });
  const p = F.pt(cx, Z(3));
  W.lightSources.push({ f, x: p.x, y: f * H + STORE_CEIL - 0.5, z: p.z, color: new THREE.Color(0xff2a1a), intensity: 4, distance: 9, on: true, flicker: rng() < 0.5 ? 'strobe' : false, signMat: mat });
  F.wander(cx, Z(6));
}
// Restrooms: women's and men's, tiled, mirrors over the sinks, a row of stalls with doors ajar.
// One fluorescent tube in each still works, more or less.
function buildRestrooms(ctx, F, x0, s) {
  const { W, f, M, rng } = ctx, Z = (d) => s * (SC + d), D = SD;
  const fz = s * SC;
  // front wall with two doorways, partition down the middle
  const segs = [[x0 + 0.15, x0 + 1.6], [x0 + 3.2, x0 + 8.8], [x0 + 10.4, x0 + 11.85]];
  for (const [a, b] of segs) F.box((a + b) / 2, STORE_CEIL / 2, fz, b - a, STORE_CEIL, 0.3, M.wallL[ctx.lv]);
  for (const [a, b] of [[x0 + 1.6, x0 + 3.2], [x0 + 8.8, x0 + 10.4]]) F.box((a + b) / 2, (2.4 + STORE_CEIL) / 2, fz, b - a, STORE_CEIL - 2.4, 0.3, M.wallL[ctx.lv], { collide: false });
  F.box(x0 + 6, (STORE_CEIL + CEIL) / 2, fz, 11.1, CEIL - STORE_CEIL, 0.3, M.wallDark, { collide: false, ceil: true });
  F.box(x0 + 6, STORE_CEIL / 2, s * (SC + D / 2), 0.2, STORE_CEIL, D - 0.3, M.tile);
  for (const [cx, txt] of [[x0 + 2.4, 'WOMEN'], [x0 + 9.6, 'MEN']]) plainSign(F, cx, 3.0, s * (SC - 0.17), s < 0 ? 0 : Math.PI, txt, '#cfe8ff', 1.6, 0.45);
  for (const half of [0, 1]) {
    const hx0 = x0 + half * 6, men = half === 1;
    F.floorPlane({ minX: hx0 + 0.15, maxX: hx0 + 5.9, minZ: Math.min(Z(0.15), Z(D - 0.15)), maxZ: Math.max(Z(0.15), Z(D - 0.15)) }, M.tile, 0.012, 1);
    // an inner screen wall so you can't see in from the corridor
    F.box(hx0 + 3, 1.2, Z(2.2), 2.6, 2.4, 0.12, M.tile);
    // sinks + mirror along the partition-side wall
    const wx = men ? hx0 + 0.45 : hx0 + 5.55;
    F.box(wx, 0.85, Z(5.5), 0.6, 0.2, 4.2, M.stone, { opaque: 'low' });
    F.box(wx + (men ? -0.28 : 0.28), 1.9, Z(5.5), 0.02, 1.2, 4.0, M.mirror, { collide: false });
    // stalls at the back
    const n = 4;
    for (let k = 0; k <= n; k++) F.box(hx0 + 0.6 + k * 1.2, 1.1, Z(D - 1.0), 0.05, 2.0, 1.7, M.stall, { collide: k === 0 || k === n });
    for (let k = 0; k < n; k++) {
      const open = rng() < 0.6, dx = hx0 + 1.2 + k * 1.2;
      const door = new THREE.Mesh(new THREE.BoxGeometry(1.1, 1.9, 0.04), M.stall);
      door.position.set(dx, 1.1, Z(D - 1.85)); door.rotation.y = open ? 0.9 + rng() * 0.6 : 0; F.add(door);
      F.box(dx, 0.4, Z(D - 0.45), 0.4, 0.4, 0.55, M.porcelain, { collide: false });
    }
    F.collider(hx0 + 0.6, hx0 + 0.6 + n * 1.2, Math.min(Z(D - 1.9), Z(D - 0.15)), Math.max(Z(D - 1.9), Z(D - 0.15)), 2.1, false);
    if (men) for (let k = 0; k < 3; k++) F.box(hx0 + 5.6, 0.9, Z(4.2 + k * 1.1), 0.3, 0.6, 0.4, M.porcelain, { collide: false });
    // the light: a tube that barely works
    const mat = new THREE.MeshBasicMaterial({ color: 0xe8fff4, toneMapped: false });
    F.box(hx0 + 3, STORE_CEIL - 0.06, Z(6.5), 1.6, 0.06, 0.25, mat, { collide: false, ceil: true, cast: false });
    const p = F.pt(hx0 + 3, Z(6.5));
    W.lightSources.push({ f, x: p.x, y: f * H + STORE_CEIL - 0.4, z: p.z, color: new THREE.Color(0xe0fff0), intensity: 10, distance: 10, on: true, flicker: rng() < 0.5 ? 'dying' : 'strobe', signMat: mat });
    F.wander(hx0 + 3, Z(5));
  }
}
function exitSign(F, x, y, z, ry, M) {
  const m = new THREE.Mesh(new THREE.PlaneGeometry(1.0, 0.38), M.exit); m.position.set(x, y, z); m.rotation.y = ry; F.add(m, true);
}
// a mall directory totem with a glowing (dead) screen
function directory(F, x, z, M, f) {
  F.box(x, 1.3, z, 1.1, 2.6, 0.5, M.frame);
  for (const d of [-0.26, 0.26]) F.box(x, 1.5, z + d, 0.9, 1.6, 0.02, M.screen, { collide: false, cast: false });
  void f;
}
// Street furniture: bins, a few abandoned trolleys, vending machines,
// fire extinguishers on the pillars, CCTV domes. Placed only where nothing else is.
function clutter(ctx, F, o, passage) {
  const { M, rng, B } = ctx;
  const free = (lx, lz, r) => {
    const p = F.pt(lx, lz);
    for (const c of B.colliders) if (p.x > c.minX - r && p.x < c.maxX + r && p.z > c.minZ - r && p.z < c.maxZ + r) return false;
    return !RAMPS.some((q) => (q.f === B.f || q.f === B.f - 1) && (() => { const rr = rampRect(q); return p.x > rr.minX - r && p.x < rr.maxX + r && p.z > rr.minZ - r && p.z < rr.maxZ + r; })());
  };
  // the floors are clean: only bins, the odd trolley left by a shopper, vending machines
  const n = Math.round(o.len / (o.big ? 9 : 12));
  for (let i = 0; i < n; i++) {
    const lx = 3 + rng() * (o.len - 6), side = rng() < 0.5 ? -1 : 1, lz = side * (SC - 1.3 - rng() * (o.big ? 6 : 2.5));
    if (passage(lx)) continue;
    const k = rng();
    if (k < 0.1) { if (!free(lx, lz, 0.9)) continue; cart(F, lx, lz, M, rng); }
    else if (k < 0.45) { // a bin against the storefront
      const bz = side * (SC - 0.8);
      if (!free(lx, bz, 0.5)) continue;
      F.box(lx, 0.5, bz, 0.6, 1.0, 0.6, M.bin, { opaque: 'low' }); F.box(lx, 1.02, bz, 0.64, 0.05, 0.64, M.steel, { collide: false });
    } else if (k < 0.6 && o.big) { // vending machine against a storefront pillar
      const vx = Math.round(lx / SW) * SW + 1.3, vz = side * (SC - 0.9);
      if (!free(vx, vz, 0.3)) continue;
      vending(ctx, F, vx, vz, side);
    }
  }
  // fire extinguishers on every other storefront pillar, CCTV domes down the corridor
  for (let x = 0; x <= o.len; x += SW * 2) for (const side of [-1, 1]) {
    F.box(x, 1.0, side * (SC - 0.52), 0.18, 0.5, 0.14, M.redLamp, { collide: false });
  }
  for (let x = 18; x < o.len; x += 36) {
    const dome = new THREE.Mesh(new THREE.SphereGeometry(0.16, 10, 6, 0, Math.PI * 2, 0, Math.PI / 2), M.frame); dome.rotation.x = Math.PI;
    dome.position.set(x, CEIL - 0.02, 0); F.add(dome, true);
    F.box(x, CEIL - 0.14, 0.1, 0.03, 0.03, 0.03, M.redLamp, { collide: false, ceil: true, cast: false });
  }
}
function cart(F, x, z, M, rng) {
  const ry = rng() * Math.PI * 2;
  const g = new THREE.Mesh(new THREE.BoxGeometry(0.6, 0.55, 0.95), M.cartMetal); g.position.set(x, 0.75, z); g.rotation.y = ry; F.add(g);
  const h = new THREE.Mesh(new THREE.BoxGeometry(0.6, 0.04, 0.04), M.play[0]); h.position.set(x + Math.sin(ry) * 0.5, 1.05, z + Math.cos(ry) * 0.5); h.rotation.y = ry; F.add(h);
  F.collider(x - 0.55, x + 0.55, z - 0.55, z + 0.55, 1.0, false);
}
function vending(ctx, F, x, z, side) {
  const { W, f, M, rng } = ctx;
  F.box(x, 0.95, z, 1.0, 1.9, 0.8, M.vend[Math.floor(rng() * M.vend.length)]);
  const mat = new THREE.MeshBasicMaterial({ color: 0xbfe0ff, toneMapped: false });
  F.box(x - 0.12, 1.15, z - side * 0.41, 0.6, 1.3, 0.02, mat, { collide: false, cast: false });
  const p = F.pt(x, z - side * 0.9);
  W.lightSources.push({ f, x: p.x, y: f * H + 1.2, z: p.z, color: new THREE.Color(0x9fd0ff), intensity: 3, distance: 6, on: true, flicker: rng() < 0.4 ? 'dying' : false, signMat: mat });
}

// ---- split levels and mezzanines ---------------------------------------------------------------
// Walkable raised surfaces (stairs, cinema tiers, platforms, decks) are colliders flagged `walk`:
// you step up and down them, and they don't block the lion's floor paths. A mezzanine deck also has
// a `bot`: the floor under it stays open, and only things up at its level collide with it.
const walkC = (c, o = {}) => { c.walk = true; c.opaque = false; return Object.assign(c, o); };
// A straight flight of steps in frame A, travelling along ax ('x' or 'z') from a0 (at height h0)
// to a1 (at h1), across c0..c1, with handrails on both sides.
function stairs(A, M, ax, a0, a1, c0, c1, h0, h1, mat, rails = true) {
  const n = Math.max(1, Math.ceil((h1 - h0) / 0.27)), rise = (h1 - h0) / n, run = (a1 - a0) / n;
  const R = (s0, s1, t0, t1) => (ax === 'z' ? [t0, t1, s0, s1] : [s0, s1, t0, t1]);
  for (let i = 0; i < n; i++) {
    const s0 = a0 + run * i, top = h0 + rise * (i + 1), [x0, x1, z0, z1] = R(s0, s0 + run, c0, c1);
    A.box((x0 + x1) / 2, top / 2, (z0 + z1) / 2, Math.abs(x1 - x0), top, Math.abs(z1 - z0), mat, { collide: false });
    const e = s0 + Math.sign(run) * 0.04, [nx, nz] = ax === 'z' ? [(x0 + x1) / 2, e] : [e, (z0 + z1) / 2]; // brass nosing
    A.box(nx, top + 0.006, nz, ax === 'z' ? Math.abs(x1 - x0) : 0.07, 0.012, ax === 'z' ? 0.07 : Math.abs(z1 - z0), M.brass, { collide: false, cast: false });
    walkC(A.collider(x0, x1, z0, z1, top, false));
  }
  if (!rails) return;
  const len = Math.abs(a1 - a0), mid = (a0 + a1) / 2, slope = Math.atan2(h1 - h0, len) * Math.sign(a1 - a0);
  for (const c of [c0 - 0.05, c1 + 0.05]) {
    const [x, z] = ax === 'z' ? [c, mid] : [mid, c], hm = (h0 + h1) / 2;
    // tilted in the frame's own axes (stairs are built along local x or z)
    const L = Math.hypot(len, h1 - h0), rx = ax === 'z' ? -slope : 0, rz = ax === 'z' ? 0 : slope;
    A.geo(boxGeo(ax === 'z' ? 0.05 : L, 1.0, ax === 'z' ? L : 0.05), M.railGlass, x, hm + 0.5, z, { rx, rz, cast: false });
    A.geo(boxGeo(ax === 'z' ? 0.07 : L, 0.06, ax === 'z' ? L : 0.07), M.brass, x, hm + 1.02, z, { rx, rz });
    // the side of the flight: a solid stringer from the floor (you can't duck under the stairs)
    const [sx0, sx1, sz0, sz1] = R(Math.min(a0, a1), Math.max(a0, a1), c - 0.05, c + 0.05);
    bar(A.collider(sx0, sx1, sz0, sz1, h1 + 1.1, false));
  }
}
// A mezzanine deck in frame A over r = {x0, x1, z0, z1} (local), walking surface at `top`.
// rails: edge segments [[xa, za, xb, zb], ...] that get a glass balustrade; posts: column spots;
// stair: { ax, a0, a1, c0, c1 } climbing from the floor to the deck edge (a1 at the deck).
function mezzanine(A, B, M, r, top, { rails = [], posts = [], stair, floorMat, stairMat }) {
  const w = r.x1 - r.x0, d = r.z1 - r.z0, cx = (r.x0 + r.x1) / 2, cz = (r.z0 + r.z1) / 2;
  A.box(cx, top - 0.16, cz, w, 0.32, d, M.pillar, { collide: false });
  A.floorPlane({ minX: r.x0, maxX: r.x1, minZ: r.z0, maxZ: r.z1 }, floorMat, top + 0.004, 3);
  walkC(A.collider(r.x0, r.x1, r.z0, r.z1, top, false), { bot: top - 0.32 });
  for (const [x, z] of posts) A.box(x, (top - 0.32) / 2, z, 0.34, top - 0.32, 0.34, M.frame);
  for (const [xa, za, xb, zb] of rails) {
    const len = Math.hypot(xb - xa, zb - za), along = Math.abs(xb - xa) > Math.abs(zb - za);
    const [bw, bd] = along ? [len, 0.05] : [0.05, len], mx = (xa + xb) / 2, mz = (za + zb) / 2;
    A.box(mx, top + 0.52, mz, bw, 1.0, bd, M.railGlass, { collide: false, cast: false });
    A.box(mx, top + 1.04, mz, along ? len : 0.08, 0.07, along ? 0.08 : len, M.brass, { collide: false });
    A.box(mx, top - 0.16, mz, along ? len : 0.34, 0.34, along ? 0.34 : len, M.frame, { collide: false });
    const c = A.collider(Math.min(xa, xb) - 0.06, Math.max(xa, xb) + 0.06, Math.min(za, zb) - 0.06, Math.max(za, zb) + 0.06, top + 1.1, false);
    bar(c); c.bot = top - 0.32;
  }
  const s = stair, dir = Math.sign(s.a1 - s.a0), cm = (s.c0 + s.c1) / 2;
  stairs(A, M, s.ax, s.a0, s.a1, s.c0, s.c1, 0, top, stairMat || M.pillar);
  const [lx0, lx1, lz0, lz1] = s.ax === 'z' ? [s.c0, s.c1, s.a0, s.a1] : [s.a0, s.a1, s.c0, s.c1];
  A.navBlock(Math.min(lx0, lx1), Math.max(lx0, lx1), Math.min(lz0, lz1), Math.max(lz0, lz1));
  const at = (a, c) => (s.ax === 'z' ? A.pt(c, a) : A.pt(a, c));
  const deck = { rect: A.rect(r.x0, r.x1, r.z0, r.z1), top, foot: at(s.a0 - dir * 0.9, cm), head: at(s.a1 + dir * 1.0, cm),
    stair: A.rect(Math.min(lx0, lx1), Math.max(lx0, lx1), Math.min(lz0, lz1), Math.max(lz0, lz1)) };
  B.decks.push(deck);
  return deck;
}
// something standing on a deck: it collides only up there
function onDeck(A, top, x, y, z, w, h, dd, mat, o = {}) {
  A.box(x, top + y, z, w, h, dd, mat, { ...o, collide: false });
  if (o.collide === false) return null;
  const c = A.collider(x - w / 2, x + w / 2, z - dd / 2, z + dd / 2, top + y + h / 2, false);
  c.bot = top; return c;
}

// The little plaza where a gallery turns: a tree, benches and a neon. On the outer ring it's a
// café corner: a food kiosk and tables.
const CORNER_NEONS = [['Corner Café', 0xffb36b, 'cup'], ['Tea Garden', 0x9cff8a, 'heart'], ['Juice Bar', 0xff3fa4, 'cone'], ['Night Owl', 0x3fd8ff, 'star']];
const KIOSK_NEONS = [['Hot Dog Hut', 0xffb36b, 'fork'], ['Kebab Corner', 0xff6a3d, 'fork'], ['Crêpes', 0xff3fa4, 'cone'], ['Burger Stop', 0xffd27a, 'fork'], ['Noodle Box', 0x9cff8a, 'fork']];
function buildCorner(ctx, g) {
  const { W, B, f, M, rng } = ctx, P = new Frame(B), c = g.cornerC;
  const r = g.corner;
  const ox = Math.abs(r.maxX) > Math.abs(r.minX) ? r.maxX - 0.2 : r.minX + 0.2, oz = Math.abs(r.maxZ) > Math.abs(r.minZ) ? r.maxZ - 0.2 : r.minZ + 0.2;
  P.box(c.x, CEIL - 0.05, c.z, 2.4, 0.08, 2.4, M.fixtures[f], { collide: false, ceil: true, cast: false });
  W.lightSources.push({ f, x: c.x, y: f * H + CEIL - 0.6, z: c.z, color: new THREE.Color(ctx.style.fix), intensity: 30, distance: 22, on: false, power: true });
  let name, color, icon;
  if (g.ring === 0) {
    // a raised stone dais, three steps up all round, the palm on top
    for (const [hw, top] of [[4.5, 0.25], [3.7, 0.5], [2.9, 0.75]]) {
      P.box(c.x, top / 2, c.z, hw * 2, top, hw * 2, M.stone, { collide: false });
      walkC(P.collider(c.x - hw, c.x + hw, c.z - hw, c.z + hw, top, false));
    }
    planterTree(P, c.x, c.z, M, rng, true, 0.75);
    for (const [dx, dz, along] of [[0, -5, true], [0, 5, true], [-5, 0, false], [5, 0, false]]) bench(P, c.x + dx, c.z + dz, M, along);
    [name, color, icon] = CORNER_NEONS[(g.q + f) % CORNER_NEONS.length];
  } else {
    // food kiosk against the outer corner, tables around it
    [name, color, icon] = KIOSK_NEONS[(g.q + f) % KIOSK_NEONS.length];
    const kx = ox - Math.sign(ox) * 2.2, kz = c.z;
    P.box(kx, 0.55, kz, 1.4, 1.1, 5, M.counter, { opaque: 'low' });
    P.box(kx + Math.sign(ox) * 1.0, 1.6, kz, 0.6, 3.2, 5, M.wallDark);
    for (const [dx, dz] of [[-6, -5], [-6, 5], [-2, -5.5], [-2, 5.5], [-9, 0]]) cafeTable(P, c.x + dx * Math.sign(ox), c.z + dz, M, rng);
    planterTree(P, c.x - Math.sign(ox) * 6, c.z - Math.sign(oz) * 8, M, rng, true);
    if (/Hot Dog|Kebab|Burger|Noodle/.test(name)) {
      const fp = { x: kx - Math.sign(ox) * 1.6, z: kz };
      W.foodSpots.push({ f, x: fp.x, z: fp.z, name, left: 1 });
      W.meatStores.push({ f, name, counter: { x: kx, y: 1.12, z: kz + 1.2 } });
    }
  }
  const { mesh, mat } = neonSign(rng, f, name, color, { w: 6, h: 1.5, icon });
  mesh.position.set(ox, 3.4, c.z); mesh.rotation.y = ox > 0 ? -Math.PI / 2 : Math.PI / 2; B.add(mesh);
  W.neonMats.push({ mat, f, flicker: rng() < 0.3 });
  W.lightSources.push({ f, x: ox - Math.sign(ox) * 2, y: f * H + 3.4, z: c.z, color: new THREE.Color(color), intensity: 7, distance: 11, on: true });
  B.wanderPoints.push({ x: c.x + 6, z: c.z + 6 }, { x: oz > 0 ? c.x - 6 : c.x + 6, z: c.z - 6 });
}

// The glass passage from an inner corner plaza to the outer ring: moonlight through one long
// window, planters, a row of hanging lamps (dead).
function buildLink(ctx, l) {
  const { W, B, f, M, rng } = ctx, P = new Frame(B), r = l.rect;
  const cx = (r.minX + r.maxX) / 2, cz = (r.minZ + r.maxZ) / 2, along = Math.abs(l.axis[0]) > 0.5;
  for (const t of [-7, 0, 7]) {
    const [x, z] = along ? [cx + t, cz] : [cx, cz + t];
    if (t !== 0) planterTree(P, x + (along ? 0 : 3.2), z + (along ? 3.2 : 0), M, rng);
    P.box(x, CEIL - 0.9, z, 0.5, 0.5, 0.5, M.fixtures[f], { collide: false, ceil: true, cast: false });
    P.box(x, CEIL - 0.35, z, 0.03, 0.7, 0.03, M.frame, { collide: false, ceil: true, cast: false });
    W.lightSources.push({ f, x, y: f * H + CEIL - 1.2, z, color: new THREE.Color(ctx.style.fix), intensity: 18, distance: 14, on: false, power: true });
  }
  bench(P, cx, cz, M, along);
  W.lightSources.push({ f, x: cx, y: f * H + 3.5, z: cz, color: new THREE.Color(0x6f8cff), intensity: 5, distance: 16, on: true });
  W.litZones.push({ f, x: cx, z: cz, r: 3 });
  B.wanderPoints.push({ x: cx + (along ? 6 : 0), z: cz + (along ? 0 : 6) });
}

// ---- department stores (and the big spaces that take their place on some floors) --------------
// Built in the anchor's own frame: x' 0..24 across the front, z' 0..63 into the store.
const DEPT_NAMES = [['COSMETICS', 'PERFUMERY', 'ACCESSORIES'], ['WOMEN', 'MEN', 'SHOES'], ['TV & AUDIO', 'COMPUTERS', 'GAMING'],
  ['LIVING', 'BEDROOM', 'LIGHTING'], ['BEAUTY', 'SPA', 'FRAGRANCE'], ['FITNESS', 'OUTDOOR', 'TEAM SPORTS'], ['TOYS', 'KIDS', 'GAMES']];
function buildAnchor(ctx, a) {
  const { W, B, f, lv, M, rng } = ctx;
  const wf = WINGS[a.wing], o = a.side > 0 ? { x: a.x0, z: COR } : { x: a.x1, z: -COR };
  const [px, pz] = rotPt(wf.rot, o.x, o.z);
  const A = new Frame(B, wf.ox + px, wf.oz + pz, (wf.rot + (a.side > 0 ? 0 : 2)) % 4);
  const type = anchorType(f, a.k), Wd = 24, D = ANCHOR_D;
  const clear = (x, z, pad = 1.5) => clearOfRamps(f, A.pt(x, z), pad);
  // walls: sides and back full height, front with three tall openings
  for (const x of [0.15, Wd - 0.15]) A.box(x, CEIL / 2, D / 2, 0.3, CEIL, D, M.wallL[lv]);
  A.box(Wd / 2, CEIL / 2, D - 0.15, Wd, CEIL, 0.3, M.wallL[lv]);
  const gaps = [[2, 7], [9.5, 14.5], [17, 22]];
  let gx = 0.3;
  for (const [g0, g1] of gaps) { A.box((gx + g0) / 2, CEIL / 2, 0.15, g0 - gx, CEIL, 0.3, M.wallDark); gx = g1; }
  A.box((gx + Wd - 0.3) / 2, CEIL / 2, 0.15, Wd - 0.3 - gx, CEIL, 0.3, M.wallDark);
  for (const [g0, g1] of gaps) A.box((g0 + g1) / 2, (4.6 + CEIL) / 2, 0.15, g1 - g0, CEIL - 4.6, 0.3, M.wallDark, { collide: false });
  const brand = { cinema: 'Starlight Cinemas', arcade: f === TOP ? 'Pixel Palace' : 'Game On Arcade', foodhall: 'The Food Hall', market: 'Fresh Mart', dept: ANCHOR_BRANDS[a.k] }[type];
  const bcol = { cinema: 0xff3fa4, arcade: 0x3fd8ff, foodhall: 0xffcc55, market: 0x9cff8a, dept: [0xffd27a, 0xff3fa4, 0x3fd8ff, 0xffb36b, 0xa070ff, 0x9cff8a, 0xff6a3d, 0x8ff0ff][a.k] }[type];
  const sg = neonSign(rng, f, brand, bcol, { w: 14, h: 2.2, icon: type === 'cinema' ? 'star' : type === 'arcade' ? 'bolt' : type === 'foodhall' ? 'fork' : undefined });
  sg.mesh.position.set(Wd / 2, 5.65, -0.05); sg.mesh.rotation.y = Math.PI; A.add(sg.mesh, true);
  W.neonMats.push({ mat: sg.mat, f, flicker: rng() < 0.3 });
  W.lightSources.push({ f, ...A.pt(Wd / 2, -3), y: f * H + 5, color: new THREE.Color(bcol), intensity: 10, distance: 14, on: true });
  // power lights, a couple of display lights left on, one dying tube
  for (let z = 8; z < (type === 'cinema' ? 16 : D); z += 13) for (const x of [6, 18]) {
    A.box(x, CEIL - 0.05, z, 2.4, 0.08, 0.6, M.fixtures[f], { collide: false, ceil: true, cast: false });
    W.lightSources.push({ f, ...A.pt(x, z), y: f * H + CEIL - 0.6, color: new THREE.Color(ctx.style.fix), intensity: 28, distance: 22, on: false, power: true });
  }
  if (type !== 'cinema') { const mat = new THREE.MeshBasicMaterial({ color: 0xe8f0ff, toneMapped: false }), z = 20 + rng() * 30, x = rng() < 0.5 ? 6 : 18;
    A.box(x, CEIL - 0.1, z, 2.2, 0.06, 0.3, mat, { collide: false, ceil: true, cast: false });
    W.lightSources.push({ f, ...A.pt(x, z), y: f * H + CEIL - 0.7, color: new THREE.Color(0xe0ecff), intensity: 14, distance: 15, on: true, flicker: rng() < 0.5 ? 'dying' : 'strobe', signMat: mat }); }
  // columns
  if (type !== 'cinema') for (const z of [16, 30, 52]) for (const x of [7, 17]) if (clear(x, z, 0.8)) A.box(x, CEIL / 2, z, 0.8, CEIL, 0.8, M.pillar);
  for (const [x, z] of [[12, 6], [4, 26], [20, 26], [4, 56], [20, 56], [12, 58]]) A.wander(x, z);
  const store = { f, cx: 0, s: a.side, counter: { ...A.pt(12, 8), y: 1.12 }, spots: [A.pt(5, 20), A.pt(19, 40), A.pt(12, 55)], name: brand, k: a.k };
  const H2 = { A, W, B, f, lv, M, rng, clear, Wd, D };
  if (type === 'cinema') cinemaInside(H2, store);
  else if (type === 'arcade') arcadeInside(H2, store);
  else if (type === 'foodhall') foodHallInside(H2, store);
  else if (type === 'market') marketInside(H2, store);
  else deptInside(H2, a, store);
  W.openStores.push(store);
}
// hanging department sign
function hangSign(A, x, z, text, ry = Math.PI) {
  for (const r of [ry, ry + Math.PI]) plainSign(A, x, 4.6, z + (r === ry ? -0.03 : 0.03), r, text, '#e8dcc0', 4.2, 0.7);
}
function mannequin(A, x, z, M, rng) {
  const body = new THREE.Mesh(new THREE.CapsuleGeometry(0.2, 0.95, 4, 10), M.mannequin), head = new THREE.Mesh(new THREE.SphereGeometry(0.13, 10, 8), M.mannequin);
  body.position.set(x, 1.15, z); head.position.set(x, 1.95, z);
  A.box(x, 1.3, z, 0.48, 0.65, 0.3, M.products[Math.floor(rng() * M.products.length)], { collide: false });
  A.box(x, 0.05, z, 0.5, 0.1, 0.5, M.frame, { opaque: false });
  A.add(body); A.add(head);
}
function deptInside(H2, a, store) {
  const { A, M, rng, clear, lv, D, W, f } = H2;
  const names = DEPT_NAMES[lv];
  hangSign(A, 12, 10, names[0]); hangSign(A, 12, 30, names[1]); hangSign(A, 12, 54, names[2]);
  // the front hall: a ring of glass counters around a display under a spotlight
  for (const [x, z, w, d] of [[5, 7, 5, 0.8], [19, 7, 5, 0.8], [5, 12, 0.8, 4], [19, 12, 0.8, 4]]) {
    A.box(x, 0.5, z, w, 1.0, d, M.counter, { opaque: 'low' });
    A.box(x, 1.05, z, w, 0.1, d, M.glass, { collide: false });
  }
  for (let i = 0; i < 6; i++) mannequin(A, 10 + (i % 3) * 2, 11 + Math.floor(i / 3) * 1.8, M, rng);
  W.lightSources.push({ f, ...A.pt(12, 12), y: f * H + 4.5, color: new THREE.Color(0xffe2b8), intensity: 7, distance: 9, on: true });
  // sections down both sides; around the escalator the middle stays open
  for (let z = 18; z < D - 4; z += 4.5) for (const side of [0, 1]) {
    const x0 = side ? 15.5 : 1.5;
    if (!clear(x0 + 3.5, z, 2.2)) continue;
    const k = (lv + Math.floor(z / 9) + side) % 4;
    if (lv === 2) { // electronics: display tables with screens, a TV wall on the side walls
      A.box(x0 + 3.5, 0.45, z, 5, 0.9, 1.4, M.kiosk, { opaque: 'low' });
      for (let j = 0; j < 3; j++) A.box(x0 + 1.8 + j * 1.7, 1.2, z, 1.2, 0.7, 0.05, M.screen, { collide: false });
    } else if (lv === 3) { // furniture: sofas, beds, lamps on rugs
      A.box(x0 + 3.5, 0.01, z, 6, 0.02, 3.6, M.rug[(k + side) % M.rug.length], { collide: false, cast: false });
      if (k % 2) A.box(x0 + 3.5, 0.3, z, 3.2, 0.6, 2.0, M.sofa[k % M.sofa.length], { opaque: 'low' });
      else sofa(A, x0 + 3.5, z, M, rng, side ? -Math.PI / 2 : Math.PI / 2);
    } else if (k === 0 || lv === 1) { // clothing racks
      for (const dz of [-1, 1]) {
        A.box(x0 + 3.5, 1.4, z + dz, 5.5, 0.04, 0.04, M.steel, { collide: false });
        for (let j = 0; j < 9; j++) A.box(x0 + 1 + j * 0.62, 0.95, z + dz, 0.08, 0.9, 0.5, M.products[(j + k) % M.products.length], { collide: false });
      }
      A.collider(x0 + 0.7, x0 + 6.3, z - 1.3, z + 1.3, 1.5, 'low');
      if (rng() < 0.4) mannequin(A, x0 + 6.8, z, M, rng);
    } else if (k === 1) { // shelving
      A.box(x0 + 3.5, 0.95, z, 5.5, 1.9, 0.9, M.shelf);
      for (const sd of [-1, 1]) for (const y of [0.5, 1.1, 1.6]) A.box(x0 + 3.5, y, z + sd * 0.47, 5.2, 0.28, 0.05, M.products[(k + Math.floor(y * 3)) % M.products.length], { collide: false, cast: false });
    } else { // display table
      A.box(x0 + 3.5, 0.4, z, 3.5, 0.8, 1.8, M.wood, { opaque: 'low' });
      for (let j = 0; j < 5; j++) A.box(x0 + 2 + j * 0.75, 0.9, z + (j % 2 ? 0.3 : -0.3), 0.4, 0.2, 0.5, M.products[(j + k) % M.products.length], { collide: false });
    }
  }
  if (lv === 2) for (const x of [0.32, 23.68]) for (let z = 20; z < 50; z += 2.2) for (const y of [1.2, 2.3]) { // TV wall
    const mat = new THREE.MeshBasicMaterial({ color: new THREE.Color().setHSL(0.55 + rng() * 0.1, 0.3, 0.25 + rng() * 0.25), toneMapped: false });
    A.box(x, y, z, 0.04, 1.0, 1.9, mat, { collide: false, cast: false });
    if (rng() < 0.3) W.neonMats.push({ mat, f, flicker: true });
  }
  // fitting rooms at the back
  for (let i = 0; i < 5; i++) {
    const x = 2 + i * 2.2;
    A.box(x - 1.05, 1.1, D - 2.2, 0.06, 2.2, 3.4, M.wood);
    A.box(x, 1.2, D - 3.9, 2.0, 2.0, 0.03, M.fabric, { collide: false });
  }
  A.box(11.95, 1.1, D - 2.2, 0.06, 2.2, 3.4, M.wood);
  A.collider(1, 12, D - 3.9, D - 0.5, 2.2, true);
  store.counter = { ...A.pt(5, 7), y: 1.12 };
  // a mezzanine gallery down the right-hand side, over the racks, with a stair up from the front hall
  const { B } = H2, MZ = 3.3, mz0 = 18.2;
  mezzanine(A, B, M, { x0: 15.5, x1: 23.7, z0: mz0, z1: D - 0.3 }, MZ, {
    rails: [[15.5, mz0, 23.7, mz0], [15.5, mz0 + 2.1, 15.5, D - 0.3]],
    posts: [26, 34, 42, 50, 58].map((z) => [15.7, z]),
    stair: { ax: 'x', a0: 10.4, a1: 15.5, c0: mz0 + 0.05, c1: mz0 + 2.05 },
    floorMat: M.wood, stairMat: M.pillar,
  });
  hangSign(A, 19.6, mz0 + 0.4, 'MEZZANINE · ' + ['JEWELLERY', 'DESIGNER', 'HOME CINEMA', 'ART & DECOR', 'SALON', 'SNEAKERS', 'BOOKS'][lv]);
  for (let z = mz0 + 5; z < D - 3; z += 6.5) {
    const k = Math.floor(z) % 3;
    if (k === 0) { // glass display cases
      onDeck(A, MZ, 20.5, 0.5, z, 4.5, 1.0, 1.2, M.counter);
      onDeck(A, MZ, 20.5, 1.05, z, 4.5, 0.1, 1.2, M.glass, { collide: false });
    } else if (k === 1) { // a rack of coats
      onDeck(A, MZ, 20, 1.4, z, 5, 0.04, 0.04, M.steel, { collide: false });
      for (let j = 0; j < 8; j++) onDeck(A, MZ, 17.8 + j * 0.62, 0.95, z, 0.08, 0.9, 0.5, M.products[(j + lv) % M.products.length], { collide: false });
      onDeck(A, MZ, 20, 0.6, z, 5.2, 1.2, 0.9, M.steel, { visible: false }); // low enough for the lion to bound over
    } else { // a sofa set on a rug
      onDeck(A, MZ, 20, 0.01, z, 5, 0.02, 3, M.rug[lv % M.rug.length], { collide: false });
      onDeck(A, MZ, 20.5, 0.25, z, 3, 0.5, 1.0, M.sofa[lv % M.sofa.length]);
    }
  }
  W.lightSources.push({ f, ...A.pt(20, 40), y: f * H + MZ + 2.4, color: new THREE.Color(0xffd8a8), intensity: 6, distance: 12, on: true, flicker: rng() < 0.35 ? 'dying' : false });
  W.lightSources.push({ f, ...A.pt(19, 30), y: f * H + 2.4, color: new THREE.Color(0x9fb4ff), intensity: 2.5, distance: 8, on: true });
  B.wanderPoints.push({ ...A.pt(19.6, 40), y: MZ }, { ...A.pt(19.6, 55), y: MZ });
}
function marketInside(H2, store) {
  const { A, M, rng, D, W, f } = H2;
  // checkouts at the front
  for (let x = 3; x <= 21; x += 4.5) { A.box(x, 0.45, 5, 1.0, 0.9, 3.2, M.kiosk, { opaque: 'low' }); A.box(x, 0.92, 5.6, 0.8, 0.04, 1.6, M.frame, { collide: false }); }
  for (let i = 0; i < 5; i++) cart(A, 4 + rng() * 16, 9 + rng() * 2, M, rng);
  // aisles of shelving
  for (const x of [3.5, 8.5, 15.5, 20.5]) for (const [z0, z1] of [[13, 33], [37, 55]]) {
    A.box(x, 0.95, (z0 + z1) / 2, 1.0, 1.9, z1 - z0, M.shelf);
    for (const sd of [-1, 1]) for (const y of [0.5, 1.1, 1.6]) A.box(x + sd * 0.52, y, (z0 + z1) / 2, 0.05, 0.28, z1 - z0 - 0.3, M.products[Math.floor(rng() * M.products.length)], { collide: false, cast: false });
  }
  hangSign(A, 6, 20, 'BAKERY'); hangSign(A, 18, 20, 'DAIRY'); hangSign(A, 6, 45, 'FROZEN'); hangSign(A, 18, 45, 'PANTRY');
  // freezers along the back wall, glowing cold
  for (let x = 2; x < 22; x += 2.5) {
    A.box(x, 1.0, D - 1.0, 2.3, 2.0, 1.2, M.steel);
    const mat = new THREE.MeshBasicMaterial({ color: 0x6ab8ff, toneMapped: false });
    A.box(x, 1.1, D - 1.62, 2.0, 1.6, 0.02, mat, { collide: false, cast: false });
    W.neonMats.push({ mat, f, flicker: rng() < 0.35 });
  }
  W.lightSources.push({ f, ...A.pt(8, D - 4), y: f * H + 1.6, color: new THREE.Color(0x6ab8ff), intensity: 8, distance: 12, on: true, flicker: 'dying' });
  // the butcher counter
  A.box(12, 0.6, D - 6.5, 6, 1.2, 1.0, M.steel, { opaque: 'low' });
  A.box(12, 1.25, D - 6.5, 5.8, 0.1, 0.9, M.glass, { collide: false });
  plainSign(A, 12, 3.2, D - 0.35, Math.PI, 'BUTCHER · FRESH MEAT', '#ff8a7a', 4.2, 0.6);
  const fp = A.pt(12, D - 8.2), cp = A.pt(12, D - 6.4);
  W.foodSpots.push({ f, x: fp.x, z: fp.z, name: 'BUTCHER COUNTER', left: 3 });
  W.meatStores.push({ f, name: 'FRESH MART BUTCHER', counter: { x: cp.x, y: 1.32, z: cp.z } });
  store.counter = { ...A.pt(3, 5), y: 0.95 };
}
function foodHallInside(H2, store) {
  const { A, M, rng, D, W, f, clear } = H2;
  const stalls = [['GRILL HOUSE', 0xff6a3d], ['RAMEN YA', 0xff3fa4], ['TACO LOCO', 0xffb36b], ['PIZZA FORNO', 0xffd27a], ['SUSHI TRAIN', 0x8ff0ff], ['BBQ PIT', 0xff8a3d], ['DUMPLING', 0x9cff8a], ['WAFFLE', 0xa070ff]];
  let i = 0;
  for (let z = 10; z < D - 6; z += 13) for (const side of [0, 1]) {
    const [name, color] = stalls[(i++ + f) % stalls.length];
    const x = side ? 22.3 : 1.7;
    A.box(x, 0.55, z, 1.4, 1.1, 8, M.counter, { opaque: 'low' });
    A.box(side ? 23.4 : 0.6, 2.4, z, 0.4, 4.8, 8, M.wallDark);
    const sg = neonSign(rng, f, name, color, { w: 5.5, h: 1.4 });
    sg.mesh.position.set(side ? 23.15 : 0.85, 3.9, z); sg.mesh.rotation.y = side ? -Math.PI / 2 : Math.PI / 2; A.add(sg.mesh);
    W.neonMats.push({ mat: sg.mat, f, flicker: rng() < 0.35 });
    const lp = A.pt(side ? 20 : 4, z);
    W.lightSources.push({ f, x: lp.x, y: f * H + 3, z: lp.z, color: new THREE.Color(color), intensity: 7, distance: 9, on: rng() < 0.6, flicker: rng() < 0.3 });
    if (MEAT_RE.test(name) || /BBQ/.test(name)) {
      const fp = A.pt(side ? 20.3 : 3.7, z), cp = A.pt(x, z + 2);
      W.foodSpots.push({ f, x: fp.x, z: fp.z, name, left: 2 });
      W.meatStores.push({ f, name, counter: { x: cp.x, y: 1.12, z: cp.z } });
    }
  }
  // split level: a raised seating terrace across the back, broad steps up from the hall
  const TT = 1.2, tz0 = 52;
  A.box(12, TT / 2, (tz0 + D - 0.3) / 2, 14.8, TT, D - 0.3 - tz0, M.stone, { collide: false });
  A.floorPlane({ minX: 4.6, maxX: 19.4, minZ: tz0, maxZ: D - 0.3 }, M.wood, TT + 0.004, 3);
  walkC(A.collider(4.6, 19.4, tz0, D - 0.3, TT, false));
  stairs(A, M, 'z', tz0 - 2.4, tz0, 7, 17, 0, TT, M.stone, false);
  for (const x of [5.8, 18.2]) planterTree(A, x, tz0 + 0.8, M, rng, false, TT);
  for (const [x, z] of [[8, 55.5], [12, 55.5], [16, 55.5], [8, 59.5], [12, 59.5], [16, 59.5]]) {
    A.box(x, TT + 0.74, z, 1.0, 0.05, 1.0, M.wood, { collide: false });
    A.box(x, TT + 0.37, z, 0.1, 0.74, 0.1, M.steel, { collide: false });
    for (const dx of [-0.8, 0.8]) if (rng() < 0.8) A.box(x + dx, TT + 0.45, z, 0.42, 0.9, 0.42, M.metal, { collide: false });
    walkC(A.collider(x - 1.0, x + 1.0, z - 0.6, z + 0.6, TT + 0.8, false));
  }
  W.lightSources.push({ f, ...A.pt(12, 57), y: f * H + TT + 3.2, color: new THREE.Color(0xffb36b), intensity: 5, distance: 11, on: true, flicker: rng() < 0.4 ? 'dying' : false });
  // long communal tables
  for (let z = 8; z < 47; z += 5) {
    if (!clear(12, z, 2.5)) continue;
    A.box(12, 0.74, z, 8, 0.06, 1.2, M.wood, { collide: false });
    for (const dz of [-0.95, 0.95]) A.box(12, 0.45, z + dz, 7.6, 0.08, 0.4, M.wood, { collide: false });
    A.collider(8, 16, z - 1.2, z + 1.2, 0.8, 'low');
  }
  hangSign(A, 12, 4, 'THE FOOD HALL · ALL DAY');
  store.counter = { ...A.pt(1.7, 12), y: 1.12 };
}
// One big auditorium per cinema: a 17 m screen on the lobby side, stadium seating rising toward
// the back wall, each row a little higher than the one in front. Aisles down both sides and the
// middle, lit by dim step lights. No columns: the roof trusses span it.
function cinemaInside(H2, store) {
  const { A, M, rng, D, W, f, Wd } = H2;
  const LZ = 16; // lobby depth
  // lobby: concessions, popcorn machine, posters, queue posts
  A.box(12, 0.55, 11, 14, 1.1, 1.0, M.counter, { opaque: 'low' });
  A.box(12, 2.7, 12.6, 14, 1.0, 0.1, M.wallDark, { collide: false });
  plainSign(A, 12, 2.7, 12.5, Math.PI, 'POPCORN · SODA · CANDY', '#ffcc55', 6, 0.7);
  const pop = new THREE.MeshBasicMaterial({ color: 0xffd27a, toneMapped: false });
  A.box(18, 1.5, 11, 1.0, 1.0, 0.8, pop, { collide: false }); W.neonMats.push({ mat: pop, f, flicker: true });
  for (const [x, z, k] of [[0.35, 4, 0], [0.35, 8, 1], [23.65, 4, 2], [23.65, 8, 3]]) {
    A.box(x, 2.4, z, 0.08, 3.0, 2.2, M.poster[k], { collide: false });
    A.box(x, 2.4, z, 0.05, 3.2, 2.4, neonMat(0xffd27a), { collide: false, cast: false });
  }
  for (let x = 4; x <= 20; x += 2.4) A.box(x, 0.5, 6.5, 0.12, 1.0, 0.12, M.brass, { collide: false });
  // the auditorium wall, doors at both front corners (you come in beside the screen)
  const doors = [[0.5, 2.7], [21.3, 23.5]];
  A.box((2.7 + 21.3) / 2, CEIL / 2, LZ, 21.3 - 2.7, CEIL, 0.3, M.wallDark);
  for (const [a0, a1] of doors) A.box((a0 + a1) / 2, (2.8 + CEIL) / 2, LZ, a1 - a0, CEIL - 2.8, 0.3, M.wallDark, { collide: false });
  A.collider(0.3, 0.5, LZ - 0.15, LZ + 0.15, CEIL, true); A.collider(23.5, 23.7, LZ - 0.15, LZ + 0.15, CEIL, true);
  plainSign(A, 12, 3.6, LZ - 0.17, Math.PI, 'SCREEN ' + ((store.k + 1) / 2), '#ff6aa8', 3.2, 0.7);
  A.floorPlane({ minX: 0.3, maxX: Wd - 0.3, minZ: LZ + 0.15, maxZ: D - 0.3 }, M.carpet, 0.01, 2);
  // acoustic panels on the side walls
  for (let z = LZ + 3; z < D - 2; z += 4) for (const x of [0.36, Wd - 0.36]) A.box(x, 4.2, z, 0.08, 2.6, 3.2, M.fabric, { collide: false, cast: false });
  // the screen, on a black masking wall: still flickering with the last frame of the film
  A.box(12, CEIL / 2, LZ + 0.35, 17.6, CEIL, 0.1, M.wallDark, { collide: false });
  const mat = new THREE.MeshBasicMaterial({ color: 0x8e9ab0, toneMapped: false, fog: false }); // glows through the dark from the back row
  A.box(12, 3.65, LZ + 0.42, 17, 5.5, 0.04, mat, { collide: false, cast: false });
  W.neonMats.push({ mat, f, flicker: true });
  W.lightSources.push({ f, ...A.pt(12, LZ + 6), y: f * H + 3.5, color: new THREE.Color(0x9fb0d0), intensity: 16, distance: 34, on: true, flicker: true });
  // stadium seating: rows every 1.3 m, each a little higher than the last, more so toward the back
  const Z0 = 27, ROW = 1.3, N = Math.floor((D - 0.3 - Z0) / ROW);
  const hAt = (i) => 0.09 * i + 0.0016 * i * i;
  const led = neonMat(0x3f6aff);
  for (let i = 0; i < N; i++) {
    const z0 = Z0 + i * ROW, z1 = i === N - 1 ? D - 0.3 : z0 + ROW, h = hAt(i + 1);
    A.box(12, h / 2, (z0 + z1) / 2, Wd - 0.6, h, z1 - z0, M.carpet, { collide: false });
    walkC(A.collider(0.3, Wd - 0.3, z0, z1, h, false));
    // seats in two blocks, a seat back on each, aisles at the sides and in the middle
    const sz = z0 + 0.75;
    for (const [x0, x1] of [[2.0, 11.3], [12.7, 22.0]]) {
      A.box((x0 + x1) / 2, h + 0.23, sz, x1 - x0, 0.46, 0.55, M.seat, { collide: false });
      A.box((x0 + x1) / 2, h + 0.62, sz + 0.3, x1 - x0, 0.75, 0.1, M.seat, { collide: false });
      for (let x = x0; x <= x1 + 0.01; x += 0.62) A.box(x, h + 0.6, sz, 0.07, 0.12, 0.5, M.frame, { collide: false, cast: false }); // armrests
      walkC(A.collider(x0, x1, sz - 0.3, sz + 0.4, h + 0.95, false));
    }
    for (const x of [1.15, 12, 22.85]) A.box(x, h + 0.03, z0 + 0.05, 0.3, 0.04, 0.06, led, { collide: false, cast: false }); // step lights
  }
  // the front: a flat strip before the first row, exit signs by the doors, the projection booth window
  for (const [a0, a1] of doors) exitSign(A, (a0 + a1) / 2, 3.1, LZ + 0.17, 0, M);
  const booth = new THREE.MeshBasicMaterial({ color: 0x2a3550, toneMapped: false });
  A.box(12, CEIL - 0.7, D - 0.33, 2.4, 0.8, 0.04, booth, { collide: false, cast: false });
  W.lightSources.push({ f, ...A.pt(12, D - 3), y: f * H + CEIL - 1.2, color: new THREE.Color(0x5a6f9a), intensity: 4, distance: 14, on: true, flicker: 'dying', signMat: booth });
  A.wander(12, LZ + 4); A.wander(1.15, Z0 + 10); A.wander(22.85, D - 6); A.wander(12, D - 8);
  store.counter = { ...A.pt(8, 11), y: 1.12 };
  store.spots = [A.pt(4, 9), A.pt(20, 9), A.pt(12, LZ + 3)];
}
function arcadeInside(H2, store) {
  const { A, M, rng, D, W, f, clear } = H2;
  A.floorPlane({ minX: 0.3, maxX: 23.7, minZ: 0.3, maxZ: D - 0.3 }, M.carpetArcade, 0.01, 3);
  for (const x of [3, 21]) A.box(x, 0.012, D / 2, 0.08, 0.02, D - 4, neonMat(0xff3fa4), { collide: false, cast: false });
  // rows of cabinets, screens facing the aisles, attract modes still running
  for (const x of [1.0, 8.2, 15.8, 23.0]) for (let z = 6; z < D - 4; z += 1.3) {
    if (!clear(x, z, 1.2) || rng() < 0.1) continue;
    const faceX = x < 12 ? (x < 4 ? 1 : -1) : (x > 20 ? -1 : 1);
    A.box(x, 0.95, z, 0.9, 1.9, 1.0, M.cabinet[Math.floor(rng() * M.cabinet.length)]);
    const mat = new THREE.MeshBasicMaterial({ color: new THREE.Color().setHSL(rng(), 0.9, 0.55), toneMapped: false });
    A.box(x + faceX * 0.46, 1.4, z, 0.02, 0.6, 0.75, mat, { collide: false, cast: false });
    A.box(x + faceX * 0.46, 1.85, z, 0.02, 0.18, 0.85, neonMat([0xff3fa4, 0x3fd8ff, 0xffd27a, 0x9cff8a][Math.floor(rng() * 4)]), { collide: false, cast: false });
    if (rng() < 0.35) W.neonMats.push({ mat, f, flicker: true });
    if (rng() < 0.12) W.lightSources.push({ f, ...A.pt(x + faceX * 1.2, z), y: f * H + 1.5, color: mat.color.clone(), intensity: 3, distance: 6, on: true, flicker: 'strobe' });
  }
  // claw machines, air hockey, a dance machine
  for (const [x, z] of [[12, 8], [12, 56]]) {
    if (!clear(x, z, 1.5)) continue;
    A.box(x, 0.5, z, 1.4, 1.0, 1.4, M.cabinet[0]);
    A.box(x, 1.6, z, 1.3, 1.2, 1.3, M.glass, { opaque: false });
    const m = new THREE.MeshBasicMaterial({ color: 0x6a5a38, toneMapped: false }); A.box(x, 2.25, z, 1.0, 0.04, 0.3, m, { collide: false });
    W.neonMats.push({ mat: m, f, flicker: true });
  }
  for (const z of [22, 30]) if (clear(12, z, 2)) {
    A.box(12, 0.45, z, 2.2, 0.9, 1.2, M.kiosk, { opaque: 'low' });
    A.box(12, 0.92, z, 2.0, 0.02, 1.0, neonMat(0x3fd8ff), { collide: false, cast: false });
  }
  W.lightSources.push({ f, ...A.pt(12, 20), y: f * H + 3, color: new THREE.Color(0xa070ff), intensity: 8, distance: 16, on: true, flicker: 'strobe' });
  store.counter = { ...A.pt(12, 8), y: 1.12 };
  void rng;
}

// Themed island in the middle of a wing corridor (one style per floor, so every floor feels different).
function decor(ctx, F, x, z, k) {
  const { M, rng } = ctx, kind = ctx.style.decor;
  if (kind === 'market') { // fruit & flower stalls with awnings
    F.box(x, 0.5, z, 4, 1.0, 2.2, M.wood, { opaque: 'low' });
    for (let i = 0; i < 18; i++) {
      const b = new THREE.Mesh(new THREE.SphereGeometry(0.13, 8, 6), M.fruit[Math.floor(rng() * M.fruit.length)]);
      b.position.set(x - 1.7 + (i % 6) * 0.68, 1.12, z - 0.6 + Math.floor(i / 6) * 0.6); F.add(b);
    }
    for (const dx of [-1.9, 1.9]) F.box(x + dx, 1.4, z, 0.08, 2.8, 0.08, M.steel, { collide: false });
    F.box(x, 2.85, z, 4.4, 0.12, 2.8, M.play[k % M.play.length], { collide: false });
  } else if (kind === 'fashion') { // mannequins on a round podium
    const pod = new THREE.Mesh(new THREE.CylinderGeometry(2, 2, 0.3, 24), M.marble); pod.position.set(x, 0.15, z); F.add(pod);
    F.collider(x - 2, x + 2, z - 2, z + 2, 0.3, 'low');
    for (let i = 0; i < 3; i++) {
      const a = i * 2.1 + k, mx = x + Math.cos(a) * 1.1, mz = z + Math.sin(a) * 1.1;
      const body = new THREE.Mesh(new THREE.CapsuleGeometry(0.22, 1.0, 4, 10), M.mannequin); body.position.set(mx, 1.3, mz); F.add(body);
      const head = new THREE.Mesh(new THREE.SphereGeometry(0.14, 10, 8), M.mannequin); head.position.set(mx, 2.12, mz); F.add(head);
      F.box(mx, 1.45, mz, 0.52, 0.7, 0.32, M.products[Math.floor(rng() * M.products.length)], { collide: false });
    }
    F.collider(x - 1.4, x + 1.4, z - 1.4, z + 1.4, 2.2, true);
  } else if (kind === 'tech') { // video totems
    F.box(x, 2.0, z, 1.2, 4.0, 1.2, M.frame);
    for (const [dx, dz, ry] of [[0, 0.61, 0], [0, -0.61, Math.PI], [0.61, 0, Math.PI / 2], [-0.61, 0, -Math.PI / 2]]) {
      const sc = new THREE.Mesh(new THREE.PlaneGeometry(1.0, 2.4), M.screen); sc.position.set(x + dx, 2.4, z + dz); sc.rotation.y = ry; F.add(sc);
    }
    F.box(x, 0.06, z, 3.2, 0.04, 3.2, neonMat(0x3fd8ff), { collide: false, cast: false });
  } else if (kind === 'home') { // furniture vignette: rug, sofa, lamp
    F.box(x, 0.01, z, 5, 0.02, 3.4, M.rug[k % M.rug.length], { collide: false, cast: false });
    sofa(F, x, z - 1.0, M, rng, 0); sofa(F, x, z + 1.2, M, rng, Math.PI);
    F.box(x + 2.1, 0.8, z, 0.08, 1.6, 0.08, M.brass, { collide: false });
    const shade = new THREE.Mesh(new THREE.CylinderGeometry(0.22, 0.32, 0.4, 12), new THREE.MeshBasicMaterial({ color: 0xffd8a0, toneMapped: false })); shade.position.set(x + 2.1, 1.7, z); F.add(shade);
  } else if (kind === 'wellness') { // reflecting pool with plants
    F.box(x, 0.25, z, 6, 0.5, 2.6, M.stone, { opaque: 'low' });
    F.box(x, 0.51, z, 5.6, 0.02, 2.2, M.water, { collide: false, cast: false });
    for (const dx of [-3.6, 3.6]) planterTree(F, x + dx, z, M, rng);
  } else if (kind === 'sports') { // bikes, a hoop and a punch bag
    for (let i = 0; i < 3; i++) {
      for (const dz of [-0.45, 0.45]) { const w = new THREE.Mesh(new THREE.TorusGeometry(0.33, 0.04, 6, 16), M.tyre); w.position.set(x - 1.5 + i * 1.5, 0.37, z + dz); w.rotation.y = Math.PI / 2; F.add(w); }
      F.box(x - 1.5 + i * 1.5, 0.6, z, 0.06, 0.06, 0.9, M.play[i], { collide: false });
    }
    F.collider(x - 2.2, x + 2.2, z - 0.8, z + 0.8, 1.0, 'low');
    F.box(x + 3.4, 1.7, z, 0.12, 3.4, 0.12, M.steel);
    F.box(x + 3.4, 3.2, z + 0.5, 0.05, 1.0, 1.4, M.glass, { collide: false });
    const ring = new THREE.Mesh(new THREE.TorusGeometry(0.24, 0.02, 6, 16), new THREE.MeshStandardMaterial({ color: 0xff6a2a })); ring.rotation.x = Math.PI / 2; ring.position.set(x + 3.4, 2.95, z + 0.9); F.add(ring);
  } else { // food: a food truck with an awning and a neon
    F.box(x, 1.4, z, 5.5, 2.4, 2.4, M.play[k % M.play.length]);
    { const p = F.pt(x, z + 2.8); ctx.W.foodSpots.push({ f: ctx.f, x: p.x, z: p.z, name: 'food truck', left: 1 }); }
    F.box(x, 2.9, z, 5.6, 0.25, 2.5, M.frame, { collide: false });
    F.box(x, 1.6, z + 1.22, 3, 0.9, 0.04, M.carGlass, { collide: false });
    F.box(x, 2.35, z + 1.6, 3.4, 0.08, 0.9, M.play[(k + 2) % M.play.length], { collide: false });
    for (const dx of [-1.9, 1.9]) { const w = new THREE.Mesh(new THREE.CylinderGeometry(0.4, 0.4, 0.3, 12), M.tyre); w.rotation.x = Math.PI / 2; w.position.set(x + dx, 0.4, z + 1.2); F.add(w); }
  }
}
function stringLights(F, len, sc, M) {
  const bulb = neonMat(0xffd8a0);
  for (let x = 4; x < len; x += 8) for (let i = 0; i <= 14; i++) {
    const t = i / 14, z = -sc + 0.8 + t * (2 * sc - 1.6), y = CEIL - 0.4 - Math.sin(t * Math.PI) * 1.2;
    F.box(x, y, z, 0.1, 0.1, 0.1, bulb, { collide: false, cast: false, ceil: true });
  }
}
// Outdoor & torch shop: shelves of flashlights and a lit display case you can see from the corridor.
function torchShop(W, F, f, x0, s, M, name) {
  const cx = x0 + 6, Z = (d) => s * (SC + d);
  F.box(cx, 0.55, Z(2.2), 4.2, 1.1, 1.1, M.glass, { opaque: false });
  F.box(cx, 0.5, Z(2.2), 4.0, 1.0, 1.0, M.frame, { collide: false });
  for (let i = 0; i < 9; i++) {
    const t = new THREE.Mesh(new THREE.CylinderGeometry(0.045, 0.06, 0.36, 10), M.frame);
    t.rotation.z = Math.PI / 2; t.position.set(cx - 1.6 + i * 0.4, 1.18, Z(2.2) + (i % 2 ? 0.2 : -0.2)); F.add(t);
    const lens = new THREE.Mesh(new THREE.CircleGeometry(0.055, 12), M.torch); lens.position.set(cx - 1.6 + i * 0.4 + 0.185, 1.18, Z(2.2) + (i % 2 ? 0.2 : -0.2)); lens.rotation.y = Math.PI / 2; F.add(lens);
  }
  const p = F.pt(cx, Z(2.2)), q = F.pt(cx, Z(1.0));
  W.lightSources.push({ f, x: p.x, y: f * H + 1.6, z: p.z, color: new THREE.Color(0xfff0c0), intensity: 10, distance: 9, on: true });
  W.torchShops.push({ f, name, x: p.x, z: p.z, door: q });
}

function railing(B, r, M, skip = null) {
  const h = 1.05;
  const sides = [
    ['minZ', (r.minX + r.maxX) / 2, r.minZ, r.maxX - r.minX, 0.06],
    ['maxZ', (r.minX + r.maxX) / 2, r.maxZ, r.maxX - r.minX, 0.06],
    ['minX', r.minX, (r.minZ + r.maxZ) / 2, 0.06, r.maxZ - r.minZ],
    ['maxX', r.maxX, (r.minZ + r.maxZ) / 2, 0.06, r.maxZ - r.minZ],
  ];
  for (const [name, x, z, w, d] of sides) {
    if (name === skip) continue;
    B.box(x, h / 2, z, w, h, d, M.railGlass, { collide: false, cast: false });
    B.box(x, h, z, Math.max(w, 0.08), 0.07, Math.max(d, 0.08), M.brass, { collide: false });
  }
}

// ---- signs ------------------------------------------------------------------------------------
const signGeo = new THREE.PlaneGeometry(6.4, 0.9);
function sign(W, F, f, rng, cx, s, text, color, atlas, atlasMat, icon) {
  const ry = s < 0 ? 0 : Math.PI, y = (STORE_CEIL + CEIL) / 2;
  if (color != null) {
    const { mesh, mat } = neonSign(rng, f, text, color, { icon });
    mesh.position.set(cx, y, s * (SC - 0.17)); mesh.rotation.y = ry;
    F.add(mesh, true);
    W.neonMats.push({ mat, f, flicker: rng() < 0.25 });
    return mat;
  }
  const uv = atlas.add(text), g = signGeo.clone(), a = g.attributes.uv;
  for (let i = 0; i < a.count; i++) a.setXY(i, a.getX(i) ? uv.u1 : uv.u0, a.getY(i) ? uv.v1 : uv.v0);
  F.geo(g, atlasMat, cx, y, s * (SC - 0.17), { ry, ceil: true, cast: false });
  return null;
}
export function plainSign(F, x, y, z, ry, text, color = null, w = 6.4, h = 0.9) {
  const mat = color != null
    ? new THREE.MeshBasicMaterial({ map: T.signTexture(text, { fg: color, bg: '#0a0a0c', glow: color }), toneMapped: false })
    : new THREE.MeshStandardMaterial({ map: T.signTexture(text, { fg: '#cfc6b4', bg: '#18181a' }), roughness: 0.7 });
  const m = new THREE.Mesh(new THREE.PlaneGeometry(w, h), mat); m.position.set(x, y, z); m.rotation.y = ry;
  F.add(m, true);
  return mat;
}
// neon tubes outlining a lit storefront
function neonTrim(F, x0, s, color) {
  const z = s * (SC - 0.22), mat = neonMat(color);
  F.box(x0 + 6, STORE_CEIL + 0.04, z, 11.0, 0.05, 0.05, mat, { collide: false, cast: false, ceil: true });
  F.box(x0 + 6, CEIL - 0.12, z, 11.0, 0.05, 0.05, mat, { collide: false, cast: false, ceil: true });
  for (const x of [x0 + 0.55, x0 + 11.45]) F.box(x, STORE_CEIL / 2 + 0.2, z, 0.05, STORE_CEIL - 0.4, 0.05, mat, { collide: false, cast: false });
}

// ---- storefronts and doors --------------------------------------------------------------------
const DOOR_H = 4.3;
function glassFront(W, F, f, x0, s, M, doorOpen) {
  const fz = s * SC, cx = x0 + 6;
  F.box(cx, 0.1, fz, 11.1, 0.2, 0.3, M.frame, { collide: false });
  F.box(cx, (DOOR_H + STORE_CEIL) / 2, fz, 11.1, STORE_CEIL - DOOR_H, 0.3, M.frame, { collide: false });
  for (const gx of [x0 + 2.25, x0 + 9.75]) F.box(gx, DOOR_H / 2, fz, 3.6, DOOR_H - 0.2, 0.05, M.glass, { opaque: false, cast: false });
  for (const fx of [x0 + 4.05, x0 + 7.95]) F.box(fx, DOOR_H / 2, fz, 0.12, DOOR_H, 0.14, M.frame, { collide: false });
  if (doorOpen) F.box(cx, DOOR_H - 0.25, fz, 3.8, 0.5, 0.3, M.shutter, { collide: false });
  else addDoor(W, F, f, 'glass', cx, s, 3.8);
}
// Closed store doors: instanced per floor (see buildDoors) so they can be smashed or forced.
function addDoor(W, F, f, type, cx, s, width) {
  const c = F.pt(cx, s * SC), n = F.dir(0, -s), t = F.dir(1, 0);
  const coll = F.collider(cx - width / 2, cx + width / 2, s * SC - 0.15, s * SC + 0.15, DOOR_H, type === 'glass' ? false : true);
  const d = { type, f, x: c.x, z: c.z, n, t, s, width, collider: coll, broken: false, lift: 0, hidden: false, yaw: RY[F.rot] };
  F.B.doorSpecs.push(d); W.doors.push(d);
}
function buildDoors(W, B, M) {
  for (const type of ['glass', 'shutter']) {
    const list = B.doorSpecs.filter((d) => d.type === type);
    if (!list.length) continue;
    const geo = type === 'glass' ? new THREE.BoxGeometry(1, 1, 1) : new THREE.BoxGeometry(1, 1, 1);
    const inst = new THREE.InstancedMesh(geo, type === 'glass' ? M.doorGlass : M.shutter, list.length);
    inst.castShadow = type !== 'glass'; inst.receiveShadow = true;
    list.forEach((d, i) => { d.inst = inst; d.idx = i; applyDoor(d); });
    inst.frustumCulled = false;
    B.group.add(inst);
  }
}
const _dq = new THREE.Quaternion(), _dp = new THREE.Vector3(), _ds = new THREE.Vector3(), _dm = new THREE.Matrix4(), _up = new THREE.Vector3(0, 1, 0);
function applyDoor(d) {
  const h = d.type === 'glass' ? DOOR_H - 0.3 : DOOR_H;
  _dq.setFromAxisAngle(_up, d.yaw);
  _dp.set(d.x, d.f * H + h / 2 + (d.type === 'glass' ? 0.1 : 0) + d.lift, d.z);
  _ds.set(d.hidden ? 0.0001 : (d.type === 'glass' ? d.width - 0.1 : d.width), d.hidden ? 0.0001 : h, d.type === 'glass' ? 0.04 : 0.12);
  _dm.compose(_dp, _dq, _ds);
  d.inst.setMatrixAt(d.idx, _dm); d.inst.instanceMatrix.needsUpdate = true;
}

function wallFront(F, x0, s, M, doorW = 2.2) {
  const fz = s * SC, cx = x0 + 6, half = doorW / 2;
  const lw = cx - half - (x0 + 0.45);
  F.box(x0 + 0.45 + lw / 2, STORE_CEIL / 2, fz, lw, STORE_CEIL, 0.3, M.concrete);
  F.box(cx + half + lw / 2, STORE_CEIL / 2, fz, lw, STORE_CEIL, 0.3, M.concrete);
  F.box(cx, (2.4 + STORE_CEIL) / 2, fz, doorW, STORE_CEIL - 2.4, 0.3, M.concrete, { collide: false });
  F.box(cx, (STORE_CEIL + CEIL) / 2, fz, 11.1, CEIL - STORE_CEIL, 0.3, M.wallDark, { collide: false, ceil: true });
}

function storeLight(W, F, f, cx, s, color, flicker, signMat) {
  const p = F.pt(cx, s * (SC + 6));
  W.lightSources.push({ f, x: p.x, y: f * H + STORE_CEIL - 0.7, z: p.z, color: new THREE.Color(color), intensity: 16, distance: 15, flicker, on: true, signMat });
  F.box(cx, STORE_CEIL - 0.06, s * (SC + 6), 3, 0.06, 0.5, litMat(color), { collide: false, ceil: true, cast: false });
  const a = F.pt(cx, s * (SC + 5)), b = F.pt(cx, s * (SC - 1.5));
  W.litZones.push({ f, x: a.x, z: a.z, r: 6.5 }, { f, x: b.x, z: b.z, r: 3.2 });
}

function furnish(W, F, f, x0, s, style, M, rng, open, name = '') {
  const cx = x0 + 6, Z = (d) => s * (SC + d);
  const zr = (a, b) => [Math.min(Z(a), Z(b)), Math.max(Z(a), Z(b))];
  F.floorPlane({ minX: x0 + 0.15, maxX: x0 + 11.85, minZ: zr(0.15, SD - 0.15)[0], maxZ: zr(0.15, SD - 0.15)[1] }, M.storeFloor[Math.floor(rng() * 3)], 0.01);
  const pm = () => M.products[Math.floor(rng() * M.products.length)];
  const spots = [];
  if (style === 'start') {
    for (const rx of [x0 + 2.2, x0 + 9.8]) {
      const [a, b] = zr(4, 10);
      F.collider(rx - 0.35, rx + 0.35, a, b, 1.6, true);
      F.box(rx, 1.55, Z(7), 0.05, 0.05, 6, M.steel, { collide: false });
      for (const e of [4, 10]) F.box(rx, 0.78, Z(e), 0.05, 1.56, 0.05, M.steel, { collide: false });
      for (let k = 0; k < 8; k++) F.box(rx, 1.02, Z(4.4 + k * 0.7), 0.5, 0.95, 0.1, pm(), { collide: false });
    }
    const lp = F.pt(cx, Z(1.2));
    W.lightSources.push({ f, x: lp.x, y: f * H + 3.6, z: lp.z, color: new THREE.Color(0x6aff9a), intensity: 5, distance: 9, on: true });
    const ex = new THREE.Mesh(new THREE.PlaneGeometry(1.0, 0.38), M.exit);
    ex.position.set(cx, 3.6, Z(0.25)); ex.rotation.y = s < 0 ? Math.PI : 0; F.add(ex);
    spots.push({ x: x0 + 4.2, z: Z(8) }, { x: x0 + 7.8, z: Z(6) });
  } else if (style === 'racks') {
    for (const rx of [x0 + 2.4, x0 + 6, x0 + 9.6]) {
      const [a, b] = zr(4, 10.5);
      F.collider(rx - 0.35, rx + 0.35, a, b, 1.6, true);
      F.box(rx, 1.55, Z(7.25), 0.05, 0.05, 6.7, M.steel, { collide: false });
      for (const e of [4, 10.5]) F.box(rx, 0.78, Z(e), 0.05, 1.56, 0.05, M.steel, { collide: false });
      for (let k = 0; k < 9; k++) F.box(rx, 1.02, Z(4.4 + k * 0.7), 0.5, 0.95, 0.1, pm(), { collide: false });
    }
    F.box(cx, 0.4, Z(2.3), 2.4, 0.8, 1.2, M.wood, { opaque: 'low' });
    spots.push({ x: x0 + 4.2, z: Z(8) }, { x: x0 + 7.8, z: Z(6) });
  } else if (style === 'tables') {
    for (const tx of [x0 + 3, x0 + 6, x0 + 9]) for (const td of [4.5, 8.5]) {
      F.box(tx, 0.74, Z(td), 1.2, 0.06, 1.2, M.wood, { collide: false });
      F.box(tx, 0.37, Z(td), 0.12, 0.74, 0.12, M.steel, { collide: false });
      for (const cxo of [-0.85, 0.85]) F.box(tx + cxo, 0.45, Z(td), 0.42, 0.9, 0.42, M.kiosk, { collide: false });
      const [a, b] = zr(td - 0.6, td + 0.6);
      F.collider(tx - 1.05, tx + 1.05, a, b, 0.8, 'low');
    }
    spots.push({ x: x0 + 4.5, z: Z(6.5) }, { x: x0 + 7.5, z: Z(10.6) });
  } else {
    for (const rx of [x0 + 2.6, x0 + 6, x0 + 9.4]) {
      F.box(rx, 0.95, Z(7.5), 0.9, 1.9, 6.5, M.shelf);
      for (const lv of [0.45, 1.0, 1.55]) for (const sd of [-1, 1])
        F.box(rx + sd * 0.47, lv + 0.17, Z(7.5), 0.05, 0.3, 6.2, pm(), { collide: false, cast: false });
    }
    spots.push({ x: x0 + 4.3, z: Z(8) }, { x: x0 + 7.7, z: Z(5.5) });
  }
  let counter;
  if (style === 'start') {
    for (const px of [cx - 3.2, cx - 1.1, cx + 1.1, cx + 3.2]) F.box(px, 1.1, Z(SD - 1.25), 0.08, 2.2, 2.5, M.wood);
    for (const bx of [cx - 2.15, cx + 2.15]) F.box(bx, 1.2, Z(SD - 2.45), 1.95, 2.0, 0.03, M.fabric, { collide: false });
    F.box(cx - 1.0, 2.25, Z(SD - 2.45), 0.25, 0.04, 0.04, M.steel, { collide: false });
    F.box(cx - 0.95, 1.2, Z(SD - 2.4), 0.18, 2.0, 0.06, M.fabric, { collide: false });
    F.box(x0 + 1.5, 0.55, Z(SD - 0.7), 1.8, 1.1, 0.9, M.counter, { opaque: 'low' });
    counter = { lx: x0 + 1.5, lz: Z(SD - 0.7) };
  } else {
    F.box(cx, 0.55, Z(SD - 0.7), 6, 1.1, 0.9, M.counter, { opaque: 'low' });
    counter = { lx: cx + (rng() - 0.5) * 3, lz: Z(SD - 0.7) };
  }
  const cp = F.pt(counter.lx, counter.lz);
  const store = { f, cx, s, counter: { x: cp.x, y: 1.12, z: cp.z }, spots: spots.map((p) => F.pt(p.x, p.z)), start: style === 'start', name };
  if (open) {
    W.openStores.push(store);
    F.wander(cx, Z(6)); F.wander(x0 + 4.3, Z(11.5));
  } else W.closedStores.push(store);
}

function buildService(W, F, B, f, x0, s, M, atlas, atlasMat, rng) {
  const cx = x0 + 6, Z = (d) => s * (SC + d);
  wallFront(F, x0, s, M, 2.2);
  sign(W, F, f, rng, cx, s, 'SERVICE · STAFF ONLY', null, atlas, atlasMat);
  F.floorPlane({ minX: x0 + 0.15, maxX: x0 + 11.85, minZ: Math.min(Z(0), Z(SD)), maxZ: Math.max(Z(0), Z(SD)) }, M.concrete, 0.01, 3);
  // ladder through the floors (world coordinates)
  const lz = LADDER.rect.minZ + 0.2;
  for (const dx of [-0.28, 0.28]) B.box(LADDER.x + dx, H / 2, lz, 0.06, H, 0.06, M.steel, { collide: false });
  for (let y = 0.3; y < H; y += 0.32) B.box(LADDER.x, y, lz, 0.56, 0.04, 0.04, M.steel, { collide: false });
  for (let y = 1.4; y < H; y += 1.2) B.box(LADDER.x, y, LADDER.rect.maxZ - 0.05, 0.9, 0.05, 0.05, M.bars, { collide: false });
  const r = LADDER.rect;
  B.collider(r.minX, r.maxX, r.minZ, r.maxZ, H, false);
  B.box(LADDER.x, 0.05, r.maxZ + 0.6, 1.2, 0.02, 1.0, litMat(0xb8a028), { collide: false, cast: false });
  // clutter (kept away from the ladder end of the room)
  F.box(x0 + 1.4, 1.0, Z(2.5), 1.2, 2.0, 4.0, M.metal);
  F.box(x0 + 3.5, 0.5, Z(9), 1.2, 1.0, 1.2, M.wood);
  F.box(x0 + 3.6, 1.3, Z(9.2), 0.9, 0.6, 0.9, M.wood);
  F.box(x0 + 5.5, 0.9, Z(4), 2.4, 1.8, 2.6, M.hvac);
  F.box(cx, STORE_CEIL - 0.1, Z(7), 0.3, 0.12, 0.3, M.redLamp, { collide: false, ceil: true });
  const lp = F.pt(cx, Z(7));
  W.lightSources.push({ f, x: lp.x, y: f * H + STORE_CEIL - 0.5, z: lp.z, color: new THREE.Color(0xff2a1a), intensity: 6, distance: 11, on: true, flicker: true });
  F.wander(cx - 2, Z(7));
}

function buildOps(W, F, f, x0, s, M, rng) {
  const cx = x0 + 6, Z = (d) => s * (SC + d);
  wallFront(F, x0, s, M, 2.2);
  const ry = s < 0 ? 0 : Math.PI;
  plainSign(F, cx, (STORE_CEIL + CEIL) / 2, s * (SC - 0.17), ry, 'OPERATIONS · SECURITY', '#4aa8ff');
  F.floorPlane({ minX: x0 + 0.15, maxX: x0 + 11.85, minZ: Math.min(Z(0), Z(SD)), maxZ: Math.max(Z(0), Z(SD)) }, M.storeFloor[1], 0.01);
  F.box(cx, 0.4, Z(SD - 1.4), 8, 0.8, 1.2, M.kiosk, { opaque: 'low' });
  for (let k = 0; k < 4; k++) F.box(cx - 3 + k * 2, 1.45, Z(SD - 0.8), 1.7, 1.0, 0.08, M.screen, { collide: false });
  for (let k = 0; k < 3; k++) F.box(cx - 2 + k * 2, 2.6, Z(SD - 0.4), 1.7, 1.0, 0.08, M.screen, { collide: false });
  F.box(x0 + 10.6, 1.1, Z(6), 1.0, 2.2, 3.0, M.metal);
  F.box(x0 + 5, 0.4, Z(5), 2.4, 0.8, 1.0, M.wood, { opaque: 'low' });
  // breaker box on the side wall
  const bx = x0 + 0.4;
  F.box(bx, 1.5, Z(5), 0.3, 1.4, 1.1, M.metal);
  for (let k = 0; k < 3; k++) {
    const mat = new THREE.MeshBasicMaterial({ color: 0xff2a1a });
    const lamp = new THREE.Mesh(new THREE.BoxGeometry(0.04, 0.14, 0.14), mat);
    lamp.position.set(bx + 0.17, 1.75, Z(5) - 0.3 + k * 0.3);
    F.add(lamp);
    W.breakerLamps.push(mat);
  }
  const lp = F.pt(cx, Z(11)), lz = F.pt(cx, Z(11.5));
  W.lightSources.push({ f, x: lp.x, y: f * H + 2, z: lp.z, color: new THREE.Color(0x4aa8ff), intensity: 5, distance: 9, on: true });
  W.litZones.push({ f, x: lz.x, z: lz.z, r: 2.5 });
  F.wander(cx, Z(6));
}

// ---- props -------------------------------------------------------------------------------------
export function bench(F, x, z, M, along = true) {
  const [w, d] = along ? [2.6, 0.7] : [0.7, 2.6];
  F.box(x, 0.45, z, w, 0.1, d, M.wood, { collide: false });
  F.box(x, 0.2, z, along ? 2.2 : 0.5, 0.4, along ? 0.5 : 2.2, M.steel, { collide: false });
  F.collider(x - w / 2, x + w / 2, z - d / 2, z + d / 2, 0.5, 'low');
}
function planterTree(F, x, z, M, rng, palm = false, dy = 0) {
  F.box(x, (0.9 + dy) / 2, z, 2.6, 0.9 + dy, 2.6, M.planter, { opaque: 'low' });
  if (palm) {
    const trunk = new THREE.Mesh(new THREE.CylinderGeometry(0.14, 0.22, 5.5, 7), M.trunk); trunk.position.set(x, 3.6 + dy, z); trunk.castShadow = true; F.add(trunk);
    for (let i = 0; i < 7; i++) {
      const leaf = new THREE.Mesh(new THREE.ConeGeometry(0.35, 3.2, 4, 1, true), M.palm);
      const a = (i / 7) * Math.PI * 2 + rng();
      leaf.position.set(x + Math.cos(a) * 1.1, 6.1 + dy, z + Math.sin(a) * 1.1);
      leaf.rotation.set(Math.PI / 2 - 0.5, 0, 0); leaf.rotation.order = 'YXZ'; leaf.rotation.y = -a + Math.PI / 2;
      leaf.castShadow = true; F.add(leaf);
    }
  } else {
    const bush = new THREE.Mesh(new THREE.IcosahedronGeometry(1.25, 1), M.plant);
    bush.position.set(x, 1.7 + dy, z); bush.scale.set(1, 0.85, 1); bush.castShadow = true; F.add(bush);
  }
}
function tree(F, x, z, M, rng) {
  F.box(x, 0.3, z, 3.2, 0.6, 3.2, M.stone, { opaque: 'low' });
  const trunk = new THREE.Mesh(new THREE.CylinderGeometry(0.2, 0.3, 3.6, 7), M.trunk); trunk.position.set(x, 2.4, z); trunk.castShadow = true; F.add(trunk);
  for (let i = 0; i < 4; i++) {
    const c = new THREE.Mesh(new THREE.IcosahedronGeometry(1.3 + rng() * 0.6, 1), M.plant);
    c.position.set(x + (rng() - 0.5) * 1.6, 4.4 + rng() * 1.2, z + (rng() - 0.5) * 1.6); c.castShadow = true; F.add(c);
  }
}
function kiosk(F, x, z, M) {
  F.box(x, 1.2, z, 3.6, 2.4, 2.4, M.kiosk);
  F.box(x, 2.5, z, 4.0, 0.2, 2.8, M.frame, { collide: false });
}
function sofa(F, x, z, M, rng, ry = 0) {
  const mat = M.sofa[Math.floor(rng() * M.sofa.length)], along = Math.abs(Math.sin(ry)) < 0.5;
  const [w, d] = along ? [2.4, 0.95] : [0.95, 2.4];
  F.box(x, 0.25, z, w, 0.5, d, mat, { opaque: 'low' });
  const bx = along ? 0 : (Math.cos(ry - Math.PI / 2) > 0 ? -0.38 : 0.38), bz = along ? (Math.cos(ry) > 0 ? -0.38 : 0.38) : 0;
  F.box(x + bx, 0.75, z + bz, along ? 2.4 : 0.2, 0.5, along ? 0.2 : 2.4, mat, { collide: false });
}
function cafeTable(F, x, z, M, rng) {
  F.box(x, 0.74, z, 1.0, 0.05, 1.0, M.wood, { collide: false });
  F.box(x, 0.37, z, 0.1, 0.74, 0.1, M.steel, { collide: false });
  for (const [dx, dz] of [[0.8, 0], [-0.8, 0], [0, 0.8], [0, -0.8]]) if (rng() < 0.8) F.box(x + dx, 0.45, z + dz, 0.42, 0.9, 0.42, M.metal, { collide: false });
  F.collider(x - 1.0, x + 1.0, z - 1.0, z + 1.0, 0.8, 'low');
}

// Fountain: basin, still water, tiered column. Jets and underwater lights start with the power.
function fountain(W, F, f, x, z, r, M, rng) {
  const rim = new THREE.Mesh(new THREE.CylinderGeometry(r + 0.35, r + 0.45, 0.7, 40, 1, true), M.stone); rim.position.set(x, 0.35, z); F.add(rim);
  const inner = new THREE.Mesh(new THREE.CylinderGeometry(r, r, 0.7, 40, 1, true), M.stone); inner.position.set(x, 0.35, z); inner.material = M.stone; F.add(inner);
  const cap = new THREE.Mesh(new THREE.RingGeometry(r, r + 0.45, 40), M.stone); cap.rotation.x = -Math.PI / 2; cap.position.set(x, 0.71, z); F.add(cap);
  const water = new THREE.Mesh(new THREE.CircleGeometry(r, 40), M.water); water.rotation.x = -Math.PI / 2; water.position.set(x, 0.55, z); F.add(water);
  for (let k = 0; k < 3; k++) {
    const rr = r * (0.42 - k * 0.12), y = 1.2 + k * 1.15;
    const col = new THREE.Mesh(new THREE.CylinderGeometry(0.22 - k * 0.04, 0.3 - k * 0.05, 1.15, 12), M.stone); col.position.set(x, y - 0.55, z); F.add(col);
    const bowl = new THREE.Mesh(new THREE.CylinderGeometry(rr, rr * 0.55, 0.3, 24), M.stone); bowl.position.set(x, y + 0.05, z); F.add(bowl);
    const bw = new THREE.Mesh(new THREE.CircleGeometry(rr * 0.92, 24), M.water); bw.rotation.x = -Math.PI / 2; bw.position.set(x, y + 0.21, z); F.add(bw);
  }
  const p = F.pt(x, z);
  F.B.collider(p.x - r - 0.45, p.x + r + 0.45, p.z - r - 0.45, p.z + r + 0.45, 0.7, 'low');
  // water jets: points sprayed from the top bowl and a ring of arcs (animated in main.js)
  const N = 700, pos = new Float32Array(N * 3);
  const jg = new THREE.BufferGeometry(); jg.setAttribute('position', new THREE.BufferAttribute(pos, 3));
  const jets = new THREE.Points(jg, new THREE.PointsMaterial({ color: 0x9fd0f0, size: 0.05, transparent: true, opacity: 0.45, depthWrite: false }));
  jets.visible = false; jets.frustumCulled = false; F.B.group.add(jets);
  const seeds = Array.from({ length: N }, (_, i) => ({ ph: rng(), ring: i % 3 !== 0, a: rng() * Math.PI * 2 }));
  W.fountains.push({ f, x: p.x, z: p.z, r, y: f * H, jets, seeds, top: 1.2 + 2 * 1.15 + 0.25, on: false });
  for (const a of [0, Math.PI * 2 / 3, Math.PI * 4 / 3]) W.lightSources.push({ f, x: p.x + Math.cos(a) * r * 0.6, y: f * H + 0.35, z: p.z + Math.sin(a) * r * 0.6, color: new THREE.Color(0x4fb8ff), intensity: 1.6, distance: 7, on: false, power: true });
  W.litZones.push({ f, x: p.x, z: p.z, r: 2 });
}

// ---- Grand Atrium plaza --------------------------------------------------------------------------
function buildPlaza(W, P, B, f, M, rng) {
  // ceiling fixtures + power lights
  for (const [x, z] of [[-24, -24], [0, -24], [24, -24], [-24, 0], [24, 0], [-24, 24], [0, 26], [24, 24]]) {
    P.box(x, CEIL - 0.05, z, 3, 0.08, 3, M.fixtures[f], { collide: false, ceil: true, cast: false });
    W.lightSources.push({ f, x, y: f * H + CEIL - 0.6, z, color: new THREE.Color(0xfff1dd), intensity: 34, distance: 26, on: false, power: true });
  }
  // benches around the void, palms in the corners
  for (const [x, z] of [[-10, -15], [10, -15], [-10, 15], [10, 15]]) bench(P, x, z, M, true);
  for (const [x, z] of [[-21, -6], [-21, 6], [21, -6], [21, 6]]) bench(P, x, z, M, false);
  for (const [x, z] of [[-31, -31], [31, -31], [-31, 31], [31, 31]]) planterTree(P, x, z, M, rng, true);
  for (const [x, z] of [[-30, 0], [30, 0], [0, -30]]) P.wander(x, z);
  P.wander(-12, 20); P.wander(12, -20);
  // giant neon on the plaza corner walls (facing in)
  const neons = [
    ['HALVORSEN', 0xff3fa4, -35.85, -31, Math.PI / 2, '"Monoton"'], ['GALLERIA', 0x3fd8ff, 35.85, 31, -Math.PI / 2, '"Monoton"'],
    ['Since 1987', 0xffd27a, 35.85, -31, -Math.PI / 2, '"Yellowtail"'], ['Open late', 0x9cff8a, -35.85, 31, Math.PI / 2, '"Pacifico"'],
  ];
  if (f % 2 === 0) for (const [text, color, x, z, ry, font] of neons) {
    const tex = T.neonSignTexture(text, '#' + new THREE.Color(color).getHexString(), { font, frame: false });
    const mat = new THREE.MeshBasicMaterial({ map: tex, toneMapped: false, color: new THREE.Color(1.4, 1.4, 1.4) });
    const m = new THREE.Mesh(new THREE.PlaneGeometry(9, 2.25), mat); m.position.set(x, 3.6, z); m.rotation.y = ry; B.add(m);
    W.neonMats.push({ mat, f, flicker: false });
    W.lightSources.push({ f, x: x * 0.95, y: f * H + 3.6, z, color: new THREE.Color(color), intensity: 10, distance: 12, on: true });
  }
}

function buildStage(W, B, M, rng) {
  // "Wild Nights" show stage under the atrium, with the broken cage.
  B.box(0, 0.25, 0, 9, 0.5, 6.4, M.stage, { opaque: 'low' });
  const bars = [];
  const add = (x, z) => bars.push([x, z]);
  for (let x = -2.5; x <= 2.5; x += 0.3) { add(x, -2); add(x, 2); }
  for (let z = -1.7; z <= 1.7; z += 0.3) { if (Math.abs(z) > 0.8) add(-2.5, z); add(2.5, z); }
  const barGeo = new THREE.CylinderGeometry(0.03, 0.03, 3, 6);
  const inst = new THREE.InstancedMesh(barGeo, M.bars, bars.length);
  const m = new THREE.Matrix4();
  bars.forEach(([x, z], i) => { m.makeTranslation(x, 2.0, z); inst.setMatrixAt(i, m); });
  inst.castShadow = true;
  B.add(inst);
  for (const z of [-2, 2]) B.box(0, 3.5, z, 5.1, 0.1, 0.1, M.bars, { collide: false });
  for (const x of [-2.5, 2.5]) B.box(x, 3.5, 0, 0.1, 0.1, 4.1, M.bars, { collide: false });
  B.box(0, 3.55, 0, 5.1, 0.04, 4.1, M.bars, { collide: false, visible: true, cast: true });
  for (let i = 0; i < 3; i++) {
    const b = new THREE.Mesh(barGeo, M.bars);
    b.position.set(-4.8 - rng() * 1.5, 0.05, -1 + i * 0.9); b.rotation.set(Math.PI / 2, 0, rng() * Math.PI); B.add(b);
  }
  for (let i = 0; i < 8; i++) {
    const hay = new THREE.Mesh(new THREE.CircleGeometry(0.5 + rng() * 0.6, 10), M.hay);
    hay.rotation.x = -Math.PI / 2; hay.position.set(-7 + rng() * 14, 0.015, -5 + rng() * 10); B.add(hay);
  }
  for (const ry of [-Math.PI / 2, Math.PI / 2]) {
    const tex = T.neonSignTexture('Wild Nights', '#ff5a2a', { font: '"Kaushan Script"', icon: 'star' });
    const mat = new THREE.MeshBasicMaterial({ map: tex, toneMapped: false, color: new THREE.Color(1.3, 1.3, 1.3) });
    const ban = new THREE.Mesh(new THREE.PlaneGeometry(8, 2), mat);
    ban.position.set(ry < 0 ? -4.6 : 4.6, 5.0, 0); ban.rotation.y = ry; B.add(ban);
    W.neonMats.push({ mat, f: GROUND, flicker: true });
  }
  W.lightSources.push({ f: GROUND, x: 0, y: GROUND * H + 5, z: 0, color: new THREE.Color(0xff6a3a), intensity: 8, distance: 12, on: true, flicker: true });
  B.wanderPoints.push({ x: -8, z: 7 }, { x: 8, z: -7 });
}

// ---- courts ------------------------------------------------------------------------------------
// Built in the wing's frame: local x from WL (wing end) to WL + COURT_D, local z across (-30..30).
function buildCourt(W, F, B, f, wk, M, rng, atlas, atlasMat) {
  const WL = WING_SLOTS * SW, cx = WL + COURT_D / 2, x1 = WL + COURT_D;
  // lights
  for (const [x, z] of [[WL + 6, -18], [WL + 6, 18], [x1 - 6, -18], [x1 - 6, 18], [WL + 4, 0], [x1 - 4, 0]]) {
    F.box(x, CEIL - 0.05, z, 2.4, 0.08, 2.4, M.fixtures[f], { collide: false, ceil: true, cast: false });
    const p = F.pt(x, z);
    W.lightSources.push({ f, x: p.x, y: f * H + CEIL - 0.6, z: p.z, color: new THREE.Color(0xfff1dd), intensity: 30, distance: 24, on: false, power: true });
  }
  for (const [x, z] of [[WL + 6, -22], [WL + 6, 22], [x1 - 6, -22], [x1 - 6, 22], [cx, -20], [cx, 20]]) F.wander(x, z);
  const top = f === TOP, ground = f === GROUND;
  if (wk === 'W') {
    if (ground) {
      fountain(W, F, f, cx, 0, 5.5, M, rng);
      F.box(WL + 8, 0.55, 16, 5, 1.1, 1.6, M.counter, { opaque: 'low' }); // information desk
      plainSign(F, WL + 8, 2.4, 16.85, Math.PI, 'INFORMATION', '#7fd0ff', 3.6, 0.6);
      for (const z of [-24, 24]) { bench(F, cx - 6, z, M); bench(F, cx + 6, z, M); }
      for (const z of [-26, 26]) planterTree(F, x1 - 4, z, M, rng, true);
    } else {
      for (const z of [-20, 20]) { sofa(F, cx - 6, z, M, rng, z > 0 ? Math.PI : 0); sofa(F, cx + 6, z, M, rng, z > 0 ? Math.PI : 0); }
      for (const z of [-26, 26]) planterTree(F, WL + 4, z, M, rng);
    }
  } else if (wk === 'E') {
    if (top) buildFoodCourt(W, F, f, WL, x1, M, rng);
    else if (ground) {
      fountain(W, F, f, cx, 0, 4.5, M, rng);
      for (const [x, z] of [[WL + 6, -22], [WL + 6, 22], [x1 - 7, -22], [x1 - 7, 22], [x1 - 6, -6], [x1 - 6, 6]]) tree(F, x, z, M, rng);
      for (const z of [-11, 11]) { bench(F, cx - 7, z, M); bench(F, cx + 7, z, M); }
    } else {
      for (const z of [-24, 24]) { bench(F, cx - 8, z, M); planterTree(F, x1 - 5, z, M, rng); }
    }
  } else if (wk === 'S') {
    if (top) buildCinema(W, F, f, WL, x1, M, rng);
    else if (ground) {
      fountain(W, F, f, cx, 0, 7, M, rng);
      for (let k = 0; k < 8; k++) {
        const a = (k / 8) * Math.PI * 2 + Math.PI / 8;
        bench(F, cx + Math.cos(a) * 11.5, Math.sin(a) * 11.5, M, Math.abs(Math.cos(a)) < 0.7);
      }
      for (const [x, z] of [[WL + 5, -25], [WL + 5, 25], [x1 - 5, -25], [x1 - 5, 25]]) planterTree(F, x, z, M, rng, true);
    } else {
      for (const [x, z] of [[WL + 7, -16], [WL + 7, 16], [x1 - 7, -16], [x1 - 7, 16], [cx, -23], [cx, 23]]) cafeTable(F, x, z, M, rng);
    }
  } else if (wk === 'N') {
    if (ground) buildPlayZone(W, F, f, WL, x1, M, rng);
    else {
      for (const z of [-21, 21]) for (const dx of [-8, 0, 8]) sofa(F, cx + dx, z, M, rng, z > 0 ? Math.PI : 0);
      for (const z of [-27, 27]) planterTree(F, x1 - 4, z, M, rng);
    }
  }
}

function buildFoodCourt(W, F, f, WL, x1, M, rng) {
  const stalls = [['NOODLE BAR', 0xff3fa4, 'fork'], ['TACO LOCO', 0xffb36b, 'star'], ['BURGER BAY', 0xffd27a, 'fork'], ['PIZZA FORNO', 0xff6a3d, 'heart'],
    ['BUBBLE TEA', 0x8ff0ff, 'cup'], ['SWEET SPOT', 0xff3fa4, 'cone'], ['WOK & ROLL', 0x9cff8a, 'fork'], ['DONUT DEN', 0xa070ff, 'heart'], ['COCKTAILS', 0x3fd8ff, 'glass']];
  // stalls along the far wall and both side walls
  const slots = [];
  for (const z of [-21, -7, 7, 21]) slots.push([x1 - 2.2, z, -Math.PI / 2, true]);
  for (const x of [WL + 9, WL + 21, WL + 33]) { slots.push([x, -28.2, 0, false]); slots.push([x, 28.2, Math.PI, false]); }
  slots.slice(0, stalls.length + 1).forEach(([x, z, ry, far], i) => {
    const [name, color, icon] = stalls[i % stalls.length];
    const [w, d] = far ? [1.4, 9] : [9, 1.4];
    F.box(x, 0.55, z, w, 1.1, d, M.counter, { opaque: 'low' });
    F.box(x + (far ? 1.0 : 0), 2.6, z + (far ? 0 : (z > 0 ? 1.0 : -1.0)), far ? 0.3 : 9, 5.2, far ? 9 : 0.3, M.wallDark, { collide: false });
    const { mesh, mat } = neonSign(rng, f, name, color, { w: 6, h: 1.5, icon });
    mesh.position.set(x + (far ? 0.6 : 0), 3.6, z + (far ? 0 : (z > 0 ? 0.6 : -0.6))); mesh.rotation.y = ry; F.add(mesh);
    W.neonMats.push({ mat, f, flicker: rng() < 0.3 });
    const lp = F.pt(x - (far ? 2 : 0), z + (far ? 0 : (z > 0 ? -2 : 2)));
    W.lightSources.push({ f, x: lp.x, y: f * H + 3.2, z: lp.z, color: new THREE.Color(color), intensity: 9, distance: 10, on: true, flicker: rng() < 0.3 });
    if (MEAT_RE.test(name)) {
      const cp = F.pt(x, z);
      W.foodSpots.push({ f, x: lp.x, z: lp.z, name, left: 2 });
      W.meatStores.push({ f, name, counter: { x: cp.x, y: 1.12, z: cp.z } });
    }
  });
  const big = neonSign(rng, f, 'Food Court', 0xffcc55, { w: 12, h: 3, icon: 'fork' });
  big.mesh.position.set(WL + 0.6, 5.2, 0); big.mesh.rotation.y = Math.PI / 2; // hangs over the wing mouth, facing the court
  F.add(big.mesh, true); W.neonMats.push({ mat: big.mat, f, flicker: false });
  // tables in the open area around the light well (well: local x WL+10..WL+30, z -9..9)
  for (let x = WL + 6; x <= x1 - 8; x += 4.5) for (let z = -24; z <= 24; z += 4.5) {
    if (Math.abs(z) < 11.5 && x > WL + 7.5 && x < WL + 32.5) continue;
    if (rng() < 0.15 || !clearOfRamps(f, F.pt(x, z), 2.2)) continue;
    cafeTable(F, x, z, M, rng);
  }
}

function clearOfRamps(f, p, pad) {
  return !RAMPS.some((r) => (r.f === f || r.f === f - 1) && (() => {
    const q = rampRect(r);
    return p.x > q.minX - pad && p.x < q.maxX + pad && p.z > q.minZ - pad && p.z < q.maxZ + pad;
  })());
}
function buildCinema(W, F, f, WL, x1, M, rng) {
  // marquee on the far wall
  F.box(x1 - 0.6, 3.0, 0, 0.6, 6.0, 24, M.wallDark, { collide: false });
  const t = neonSign(rng, f, 'Starlight Cinema', 0xff3fa4, { w: 16, h: 3.2, icon: 'star' });
  t.mesh.position.set(x1 - 0.95, 4.6, 0); t.mesh.rotation.y = -Math.PI / 2; F.add(t.mesh); W.neonMats.push({ mat: t.mat, f, flicker: false });
  // marquee bulbs
  const bulb = neonMat(0xffe6a0);
  for (let z = -11.5; z <= 11.5; z += 0.7) for (const y of [2.6, 6.4]) F.box(x1 - 0.95, y, z, 0.08, 0.12, 0.12, bulb, { collide: false, cast: false });
  // posters + ticket booth + rope lines
  for (const [z, k] of [[-18, 0], [-14, 1], [14, 2], [18, 3]]) {
    F.box(x1 - 0.7, 2.4, z, 0.1, 3.0, 2.2, M.poster[k], { collide: false });
    F.box(x1 - 0.66, 2.4, z, 0.06, 3.2, 2.4, neonMat(0xffd27a), { collide: false, cast: false });
  }
  F.box(x1 - 6, 1.3, 0, 3, 2.6, 5, M.kiosk);
  plainSign(F, x1 - 7.55, 2.9, 0, -Math.PI / 2, 'TICKETS', '#ffcc55', 3, 0.5);
  for (const z of [-5, 5]) for (let x = WL + 12; x < x1 - 9; x += 2.4) F.box(x, 0.5, z, 0.12, 1.0, 0.12, M.brass, { collide: false });
  W.lightSources.push({ f, ...F.pt(x1 - 4, 0), y: f * H + 4, color: new THREE.Color(0xff6aa8), intensity: 12, distance: 16, on: true, flicker: true });
  W.litZones.push({ f, ...F.pt(x1 - 5, 0), r: 6 });
}

function buildPlayZone(W, F, f, WL, x1, M, rng) {
  const P = M.play, cx = WL + COURT_D / 2;
  // soft floor
  F.floorPlane({ minX: cx - 12, maxX: cx + 12, minZ: -12, maxZ: 12 }, P[1], 0.012, 2);
  // climbing tower + slide
  F.box(cx - 4, 1.5, -4, 3, 3, 3, P[0]);
  F.box(cx - 4, 3.2, -4, 3.4, 0.3, 3.4, P[2], { collide: false });
  const slide = new THREE.Mesh(new THREE.BoxGeometry(1.2, 0.15, 5.4), P[2]); slide.position.set(cx - 4, 1.6, 0.4); slide.rotation.x = 0.55; F.add(slide);
  // tunnels, blocks, swings frame
  for (const [x, z, k] of [[cx + 4, -6, 3], [cx + 7, 4, 4], [cx - 8, 6, 0], [cx + 2, 7, 1]]) {
    const tube = new THREE.Mesh(new THREE.CylinderGeometry(0.9, 0.9, 3, 16, 1, true), P[k]); tube.rotation.z = Math.PI / 2; tube.position.set(x, 0.9, z); F.add(tube);
    F.collider(x - 1.5, x + 1.5, z - 0.9, z + 0.9, 1.8, 'low');
  }
  for (const x of [cx + 6, cx + 10]) F.box(x, 1.6, -10, 0.15, 3.2, 0.15, M.steel);
  F.box(cx + 8, 3.2, -10, 4.3, 0.15, 0.15, M.steel, { collide: false });
  for (let i = 0; i < 26; i++) {
    const b = new THREE.Mesh(new THREE.SphereGeometry(0.18, 8, 6), P[i % P.length]);
    b.position.set(cx - 9 + rng() * 4, 0.18, -10 + rng() * 4); F.add(b);
  }
  const s = neonSign(rng, f, 'Play Zone', 0x9cff8a, { w: 9, h: 2.25, icon: 'star' });
  s.mesh.position.set(x1 - 0.4, 4.0, 0); s.mesh.rotation.y = -Math.PI / 2; F.add(s.mesh); W.neonMats.push({ mat: s.mat, f, flicker: true });
  W.lightSources.push({ f, ...F.pt(x1 - 3, 0), y: 4, color: new THREE.Color(0x9cff8a), intensity: 7, distance: 12, on: true });
}

// ---- B1: underground car park -------------------------------------------------------------------
// It runs under the whole mall: a forest of pillars, rows of parked cars, dead tubes with a few
// still stuttering on emergency power, one car with its hazard lights blinking.
function buildParking(W, M, rng, edges) {
  const B = W.floors[0];
  for (const r of PARK_FOOTPRINT) B.floorPlane(r, M.park, 0.002, 6);
  for (const s of edges) {
    const len = s.b - s.a, mid = (s.a + s.b) / 2;
    const [wx, wz] = s.axis === 'x' ? [mid, s.at - 0.15 * s.inside] : [s.at - 0.15 * s.inside, mid];
    B.box(wx, CEIL / 2, wz, s.axis === 'x' ? len + 0.3 : 0.3, CEIL, s.axis === 'x' ? 0.3 : len + 0.3, M.concrete);
    const [yx, yz] = s.axis === 'x' ? [mid, s.at + 0.02 * s.inside] : [s.at + 0.02 * s.inside, mid];
    B.box(yx, 0.5, yz, s.axis === 'x' ? len : 0.04, 0.3, s.axis === 'x' ? 0.04 : len, M.yellow, { collide: false, cast: false });
  }
  const EXIT = { x: EXT - 9, z: 0 };
  const keep = (x, z, pad) => {
    if (!inPark(x - pad, z - pad) || !inPark(x + pad, z + pad) || !inPark(x - pad, z + pad) || !inPark(x + pad, z - pad)) return false;
    for (const r of RAMPS.filter((q) => q.f === 0)) { const q = rampRect(r); if (x > q.minX - pad - 3 && x < q.maxX + pad + 3 && z > q.minZ - pad - 1 && z < q.maxZ + pad + 1) return false; }
    const c = ELEV.car; if (x > c.minX - pad - 2 && x < c.maxX + pad + 2 && z > c.minZ - pad - 2 && z < c.maxZ + pad + 3) return false;
    if (Math.abs(x - EXIT.x) < 9 + pad && Math.abs(z - EXIT.z) < 6 + pad) return false;
    return true;
  };
  const G = 12, LIM = Math.floor(EXT / G) * G;
  const pillarAt = (x, z) => keep(x, z, 0.6) && !(Math.abs(x) < 8 && Math.abs(z) < 8);
  const ZONES = 'ABCDEFGH';
  const zoneOf = (x, z) => ZONES[Math.floor(((Math.atan2(z, x) + Math.PI) / (Math.PI * 2)) * 8) % 8];
  for (let x = -LIM; x <= LIM; x += G) for (let z = -LIM; z <= LIM; z += G) {
    if (!pillarAt(x, z)) continue;
    B.box(x, CEIL / 2, z, 0.8, CEIL, 0.8, M.concrete);
    B.box(x, 1.0, z, 0.84, 0.5, 0.84, M.yellow, { collide: false });
    if (((x / G) % 4 === 0) && ((z / G) % 4 === 0) && Math.hypot(x, z) > 20) {
      const t = `${zoneOf(x, z)}${Math.abs(x / G) + Math.abs(z / G)}`;
      for (const [dx, dz, ry] of [[0.43, 0, Math.PI / 2], [-0.43, 0, -Math.PI / 2]]) plainSign(new Frame(B), x + dx, 2.6, z + dz, ry, t, '#ffd27a', 0.8, 0.5);
    }
  }
  // ducts, and a fluorescent tube in every bay of the grid
  for (const r of PARK_FOOTPRINT) {
    const w = r.maxX - r.minX, d = r.maxZ - r.minZ, along = w > d;
    if (Math.max(w, d) < 20) continue;
    B.box((r.minX + r.maxX) / 2, CEIL - 0.5, (r.minZ + r.maxZ) / 2 + (along ? 3 : 0), along ? w - 1 : 0.6, 0.6, along ? 0.6 : d - 1, M.metal, { collide: false, cast: false, ceil: true });
  }
  for (let x = -LIM; x < LIM; x += G) for (let z = -LIM; z < LIM; z += G) {
    const lx = x + 6, lz = z + 6;
    if (!inPark(lx, lz)) continue;
    const r = rng(), em = r < 0.1, bad = r > 0.95;
    if (em || bad) {
      const mat = new THREE.MeshBasicMaterial({ color: 0xd8ffe8, toneMapped: false });
      B.box(lx, CEIL - 1.2, lz, 2.2, 0.08, 0.3, mat, { collide: false, ceil: true, cast: false });
      W.lightSources.push({ f: 0, x: lx, y: CEIL - 1.3, z: lz, color: new THREE.Color(0xc8ffd8), intensity: 14, distance: 15, on: true, flicker: bad ? 'dying' : rng() < 0.4 ? 'strobe' : rng() < 0.5, signMat: mat });
      W.litZones.push({ f: 0, x: lx, z: lz, r: 4 });
    } else {
      B.box(lx, CEIL - 1.2, lz, 2.2, 0.08, 0.3, M.fixtures[0], { collide: false, ceil: true, cast: false });
      W.lightSources.push({ f: 0, x: lx, y: CEIL - 1.3, z: lz, color: new THREE.Color(0xf0fff4), intensity: 30, distance: 22, on: false, power: true });
    }
  }
  // parking bays: double rows across each footprint rectangle, cars nose-in
  const nearPillar = (x, z, alongX) => {
    const px = Math.round(x / G) * G, pz = Math.round(z / G) * G;
    return Math.abs(x - px) < (alongX ? 1.4 : 2.7) && Math.abs(z - pz) < (alongX ? 2.7 : 1.4);
  };
  let hazard = 0;
  for (const r of PARK_FOOTPRINT) {
    const w = r.maxX - r.minX, d = r.maxZ - r.minZ, alongX = w >= d;
    const [l0, l1, a0, a1] = alongX ? [r.minX, r.maxX, r.minZ, r.maxZ] : [r.minZ, r.maxZ, r.minX, r.maxX];
    for (let base = a0 + 3.2; base + 2.5 < a1; base += 13) for (const t of [base, base + 5.4]) {
      if (t + 2.5 > a1) continue;
      for (let u = l0 + 2; u <= l1 - 2; u += 2.7) {
        const x = alongX ? u : t, z = alongX ? t : u;
        if (!keep(x, z, 2.4) || nearPillar(x, z, alongX) || (Math.abs(x) < 8 && Math.abs(z) < 8)) continue;
        if (alongX) B.box(x - 1.35, 0.012, z, 0.08, 0.02, 5, M.paint, { collide: false, cast: false });
        else B.box(x, 0.012, z - 1.35, 5, 0.02, 0.08, M.paint, { collide: false, cast: false });
        if (rng() < 0.3) {
          const ry = alongX ? 0 : Math.PI / 2;
          car(B, x, z, ry, M, rng);
          if (hazard < 3 && rng() < 0.004) { // hazard lights still blinking
            hazard++;
            W.lightSources.push({ f: 0, x, y: 0.9, z, color: new THREE.Color(0xffa030), intensity: 6, distance: 9, on: true, flicker: 'strobe' });
          }
        }
      }
    }
  }
  // the car exit: a ramp up to a locked shutter at the far end of the East Court
  const ramp = new THREE.Mesh(new THREE.BoxGeometry(14, 0.3, 8), M.park); ramp.position.set(EXIT.x, 1.0, EXIT.z); ramp.rotation.z = 0.16; B.add(ramp);
  B.collider(EXIT.x - 7, EXIT.x + 7, -4, 4, 1.2, 'low');
  B.box(EXT - 0.4, 2.6, 0, 0.1, 5.2, 8.4, M.shutter, { collide: false });
  plainSign(new Frame(B), EXT - 0.5, 5.6, 0, -Math.PI / 2, 'EXIT · STREET', '#7dff9a', 4, 0.6);
  plainSign(new Frame(B), 0, 5.4, 22.4, Math.PI, 'P · B1  ›  MALL', '#ffd27a', 5, 0.7);
  for (let x = -LIM + 11; x <= LIM; x += 22) for (let z = -LIM + 11; z <= LIM; z += 22) if (keep(x, z, 2)) B.wanderPoints.push({ x, z });
}
const WHEEL = new THREE.CylinderGeometry(0.33, 0.33, 0.24, 14);
const HUB = new THREE.CylinderGeometry(0.2, 0.2, 0.25, 10);
// A car: a rounded body extruded from a side profile, a glasshouse on top, lamps front and back.
// Length runs along z (front at +z), 1.8 m wide. Shared geometry; it's merged per material anyway.
let CAR_GEO = null;
function carGeo() {
  if (CAR_GEO) return CAR_GEO;
  const ext = (pts, w, bevel) => {
    const sh = new THREE.Shape(); sh.moveTo(pts[0][0], pts[0][1]); for (const [a, b] of pts.slice(1)) sh.lineTo(a, b); sh.closePath();
    const g = new THREE.ExtrudeGeometry(sh, { depth: w - bevel * 2, bevelEnabled: true, bevelThickness: bevel, bevelSize: bevel, bevelSegments: 2, curveSegments: 4 });
    g.translate(0, 0, -(w - bevel * 2) / 2); g.rotateY(-Math.PI / 2); // profile x -> world +z (front), extrusion -> width
    return g;
  };
  // side profile, x = along the car (front +), y = height
  const body = [[-2.12, 0.34], [2.08, 0.34], [2.15, 0.55], [2.1, 0.78], [1.95, 0.86], [1.0, 0.98], [-1.25, 1.0], [-2.0, 0.95], [-2.15, 0.8]];
  const cabin = [[-1.28, 0.97], [1.02, 0.97], [0.5, 1.42], [-0.95, 1.45], [-1.3, 1.08]];
  CAR_GEO = {
    body: ext(body, 1.8, 0.07),
    cabin: ext(cabin, 1.62, 0.05),
    roof: (() => { const g = ext([[-0.9, 1.43], [0.45, 1.41], [0.42, 1.47], [-0.88, 1.49]], 1.5, 0.03); return g; })(),
    head: new THREE.BoxGeometry(0.42, 0.13, 0.05),
    tail: new THREE.BoxGeometry(0.4, 0.12, 0.05),
    grille: new THREE.BoxGeometry(0.9, 0.16, 0.04),
    bumper: new THREE.BoxGeometry(1.84, 0.16, 0.12),
  };
  return CAR_GEO;
}
let CAR_LAMPS = null;
export function car(B, x, z, ry, M, rng) {
  const mat = M.cars[Math.floor(rng() * M.cars.length)], F = new Frame(B, x, z, (ry ? 1 : 0) + (rng() < 0.5 ? 2 : 0)), G = carGeo();
  if (!CAR_LAMPS) CAR_LAMPS = {
    head: new THREE.MeshStandardMaterial({ color: 0xd8dde0, roughness: 0.1, metalness: 0.2, emissive: 0x1a1c1e }),
    tail: new THREE.MeshStandardMaterial({ color: 0x5a0a0a, roughness: 0.2, emissive: 0x160202 }),
    trim: new THREE.MeshStandardMaterial({ color: 0x18191b, roughness: 0.55, metalness: 0.3 }),
  };
  const L = CAR_LAMPS;
  F.geo(G.body, mat, 0, 0, 0);
  F.geo(G.cabin, M.carGlass, 0, 0, 0);
  F.geo(G.roof, mat, 0, 0, 0);
  for (const s of [-1, 1]) {
    F.geo(G.head, L.head, s * 0.62, 0.72, 2.12);
    F.geo(G.tail, L.tail, s * 0.64, 0.82, -2.13);
  }
  F.geo(G.grille, L.trim, 0, 0.62, 2.14);
  F.geo(G.bumper, L.trim, 0, 0.4, 2.12);
  F.geo(G.bumper, L.trim, 0, 0.42, -2.14);
  // colliders as before: the body, and the cabin you can climb onto
  F.box(0, 0.62, 0, 1.8, 0.7, 4.3, mat, { opaque: 'low', visible: false });
  F.box(0, 1.2, -0.2, 1.6, 0.55, 2.3, M.carGlass, { opaque: 'low', visible: false });
  for (const [dx, dz] of [[-0.82, 1.35], [0.82, 1.35], [-0.82, -1.35], [0.82, -1.35]]) {
    const w = new THREE.Mesh(WHEEL, M.tyre); w.rotation.z = Math.PI / 2; w.position.set(dx, 0.33, dz); F.add(w);
    const h = new THREE.Mesh(HUB, M.steel); h.rotation.z = Math.PI / 2; h.position.set(dx + Math.sign(dx) * 0.01, 0.33, dz); F.add(h);
  }
}

// ---- escalators ---------------------------------------------------------------------------------
function buildEscalators(W, M) {
  for (const r of RAMPS) {
    const B = W.floors[r.f], U = W.floors[r.f + 1];
    const run = Math.abs(r.high - r.low), L = Math.hypot(run, H), ang = Math.atan2(H, run);
    const dir = Math.sign(r.high - r.low), mid = (r.low + r.high) / 2;
    const ax = r.axis === 'x';
    const at = (along, across) => (ax ? [along, r.c + across] : [r.c + across, along]);
    const rect = rampRect(r);
    const rot = ax ? { rz: dir * ang } : { rx: -dir * ang };
    const bg = (w, h, d) => (ax ? new THREE.BoxGeometry(w, h, d) : new THREE.BoxGeometry(d, h, w));
    let [x, z] = at(mid, 0);
    B.geo(bg(L, 0.4, ESC_W * 2), M.steps, x, H / 2 - 0.22, z, rot);
    for (const side of [-(ESC_W + 0.05), ESC_W + 0.05]) {
      [x, z] = at(mid, side);
      B.geo(bg(L, 1.0, 0.05), M.railGlass, x, H / 2 + 0.5, z, { ...rot, cast: false });
      B.geo(bg(L, 0.08, 0.14), M.frame, x, H / 2 + 1.02, z, rot);
      B.geo(bg(L, 0.9, 0.1), M.metal, x, H / 2 - 0.65, z, rot);
      const c = ax ? [rect.minX, rect.maxX, r.c + side - 0.08, r.c + side + 0.08] : [r.c + side - 0.08, r.c + side + 0.08, rect.minZ, rect.maxZ];
      bar(B.collider(...c, 1.1, false)); bar(U.collider(...c, 1.1, false));
    }
    // caps: under the high end on the lower floor, and at the low end of the hole upstairs
    const cap = (along, F, top) => {
      const c = ax ? [along - 0.3, along + 0.3, rect.minZ, rect.maxZ] : [rect.minX, rect.maxX, along - 0.3, along + 0.3];
      bar(F.collider(c[0], c[1], c[2], c[3], top, false));
    };
    cap(r.high, B, 6); cap(r.low, U, 1.1);
    [x, z] = at(r.high, 0);
    B.box(x, 1.4, z, ax ? 0.3 : ESC_W * 2 + 0.3, 2.8, ax ? ESC_W * 2 + 0.3 : 0.3, M.metal, { collide: false });
    railing(U, rect, M, ax ? (dir > 0 ? 'maxX' : 'minX') : (dir > 0 ? 'maxZ' : 'minZ'));
    B.navBlocks.push(rect); U.navBlocks.push(rect);
  }
}

// ---- panoramic glass elevator beside the atrium void ----------------------------------------------
function buildElevator(W, M) {
  const c = ELEV.car, d = ELEV.door;
  for (let f = 0; f < FLOORS; f++) {
    const B = W.floors[f];
    B.floorPlane(c, M.metal, 0.02, 2);
    // glass on three sides, frame posts
    B.box(c.minX - 0.12, CEIL / 2, (c.minZ + c.maxZ) / 2, 0.06, CEIL, c.maxZ - c.minZ, M.railGlass, { opaque: false, cast: false });
    B.box(c.maxX + 0.12, CEIL / 2, (c.minZ + c.maxZ) / 2, 0.06, CEIL, c.maxZ - c.minZ, M.railGlass, { opaque: false, cast: false });
    B.box((c.minX + c.maxX) / 2, CEIL / 2, c.minZ - 0.12, c.maxX - c.minX + 0.3, CEIL, 0.06, M.railGlass, { opaque: false, cast: false });
    for (const [x, z] of [[c.minX - 0.15, c.minZ - 0.15], [c.maxX + 0.15, c.minZ - 0.15], [c.minX - 0.15, d.z], [c.maxX + 0.15, d.z]]) B.box(x, CEIL / 2, z, 0.2, CEIL, 0.2, M.brass, { collide: false });
    B.box((c.minX + c.maxX) / 2, 0.1, (c.minZ + c.maxZ) / 2, c.maxX - c.minX, 0.06, c.maxZ - c.minZ, M.metal, { collide: false });
    // door wall
    const lw = d.minX - (c.minX - 0.15), rw = c.maxX + 0.15 - d.maxX;
    B.box(c.minX - 0.15 + lw / 2, CEIL / 2, d.z, lw, CEIL, 0.2, M.brass);
    B.box(d.maxX + rw / 2, CEIL / 2, d.z, rw, CEIL, 0.2, M.brass);
    B.box((d.minX + d.maxX) / 2, (2.8 + CEIL) / 2, d.z, d.maxX - d.minX, CEIL - 2.8, 0.2, M.brass, { collide: false });
    const left = new THREE.Mesh(new THREE.BoxGeometry(1.4, 2.8, 0.06), M.steel), right = left.clone();
    left.position.set(d.minX + 0.7, 1.4, d.z + 0.15); right.position.set(d.maxX - 0.7, 1.4, d.z + 0.15);
    left.castShadow = right.castShadow = true; left.userData.dynamic = right.userData.dynamic = true; B.add(left); B.add(right);
    const collider = B.collider(d.minX, d.maxX, d.z - 0.1, d.z + 0.25, 2.8, true); collider.door = true;
    const lampMat = new THREE.MeshBasicMaterial({ color: 0x441111 });
    const lamp = new THREE.Mesh(new THREE.BoxGeometry(0.1, 0.1, 0.03), lampMat); lamp.position.set(d.maxX + 0.45, 1.35, d.z + 0.12); B.add(lamp);
    W.elevator.doors[f] = { left, right, collider, lampMat, baseL: left.position.x, baseR: right.position.x };
    B.navBlocks.push({ ...c });
  }
}

// ---- roof ----------------------------------------------------------------------------------------
function buildRoof(W, M, rng, edges) {
  const B = W.floors[ROOF];
  for (const fr of FOOTPRINT) for (const r of rectMinus(fr, [...VOIDS, LADDER.rect])) {
    B.box((r.minX + r.maxX) / 2, -0.16, (r.minZ + r.maxZ) / 2, r.maxX - r.minX, 0.3, r.maxZ - r.minZ, M.ceiling, { collide: false, cast: false });
    B.floorPlane(r, M.roof, 0.002, 6);
  }
  // parapet around the outline, with a gap at the East Court where the lion climbs over
  const ph = 1.1;
  for (const s of edges) {
    const len = s.b - s.a, mid = (s.a + s.b) / 2;
    const wall = (a, b) => {
      const l = b - a, m = (a + b) / 2;
      if (l < 0.2) return;
      if (s.axis === 'x') bar(B.box(m, ph / 2, s.at - 0.15 * s.inside, l + 0.3, ph, 0.3, M.concrete, { opaque: 'low' }));
      else bar(B.box(s.at - 0.15 * s.inside, ph / 2, m, 0.3, ph, l + 0.3, M.concrete, { opaque: 'low' }));
    };
    if (s.axis === 'z' && s.at === EXT) { wall(s.a, -1.8); wall(1.8, s.b); bar(B.collider(EXT - 0.3, EXT, -1.8, 1.8, ph, false)); }
    else wall(s.a, s.b);
    void len; void mid;
  }
  // skylights over every void
  for (const v of VOIDS) {
    bar(B.collider(v.minX, v.maxX, v.minZ, v.maxZ, 1.0, false));
    const cx = (v.minX + v.maxX) / 2, cz = (v.minZ + v.maxZ) / 2, w = v.maxX - v.minX, d = v.maxZ - v.minZ;
    for (const z of [v.minZ, v.maxZ]) B.box(cx, 0.35, z, w, 0.7, 0.2, M.metal, { collide: false });
    for (const x of [v.minX, v.maxX]) B.box(x, 0.35, cz, 0.2, 0.7, d, M.metal, { collide: false });
    B.box(cx, 0.75, cz, w, 0.04, d, M.railGlass, { collide: false, cast: false });
    for (let x = v.minX + 2.5; x < v.maxX; x += 2.5) B.box(x, 0.77, cz, 0.06, 0.06, d, M.frame, { collide: false });
  }
  // hatch over the ladder
  const r = LADDER.rect;
  B.box(LADDER.x, 0.25, (r.minZ + r.maxZ) / 2, r.maxX - r.minX + 0.2, 0.5, r.maxZ - r.minZ + 0.2, M.metal, { collide: false });
  B.collider(r.minX, r.maxX, r.minZ, r.maxZ, 0.6, false);
  const lid = new THREE.Mesh(new THREE.BoxGeometry(1.3, 0.06, 1.1), M.steel);
  lid.geometry.translate(0, 0, -0.55);
  lid.position.set(LADDER.x, 0.53, r.maxZ + 0.05); lid.castShadow = true; lid.userData.dynamic = true;
  B.add(lid);
  const hatchLamp = new THREE.MeshBasicMaterial({ color: 0xff2a1a });
  const hl = new THREE.Mesh(new THREE.BoxGeometry(0.1, 0.1, 0.1), hatchLamp);
  hl.position.set(LADDER.x + 0.8, 0.6, r.maxZ + 0.1); B.add(hl);
  W.hatch = { lid, lampMat: hatchLamp };
  // elevator machine room on top of the shaft
  const c = ELEV.car;
  B.box((c.minX + c.maxX) / 2, 1.5, (c.minZ + c.maxZ) / 2, c.maxX - c.minX + 0.6, 3, c.maxZ - c.minZ + 0.6, M.hvac);
  // HVAC units along the wings, water tanks, antenna mast
  for (const [wk, wf] of Object.entries(WINGS)) {
    for (const lx of [10, 30, 62, 78, 102, 126, 150, 170]) for (const lz of [-17, 17]) {
      if (wk === 'E' && lx === 62) continue; // helipad area
      if (rng() < 0.35) continue;
      const [a, b] = rotPt(wf.rot, lx, lz), x = wf.ox + a, z = wf.oz + b;
      B.box(x, 1.1, z, 4, 2.2, 2.6, M.hvac);
      for (const fx of [-1, 1]) { const fan = new THREE.Mesh(new THREE.CylinderGeometry(0.7, 0.7, 0.15, 16), M.frame); fan.position.set(x + fx, 2.25, z); B.add(fan); }
    }
  }
  for (const x of [-70, -64]) {
    const tank = new THREE.Mesh(new THREE.CylinderGeometry(1.5, 1.5, 3, 16), M.metal);
    tank.position.set(x, 1.5, 10); tank.castShadow = true; B.add(tank);
    B.collider(x - 1.5, x + 1.5, 8.5, 11.5, 3, true);
  }
  const MX = -EXT + 8, MZ = -18;
  const mast = new THREE.Mesh(new THREE.CylinderGeometry(0.08, 0.15, 14, 6), M.steel);
  mast.position.set(MX, 7, MZ); B.add(mast);
  B.collider(MX - 0.3, MX + 0.3, MZ - 0.3, MZ + 0.3, 14, false);
  const beaconMat = new THREE.SpriteMaterial({ map: T.glowTexture(), color: 0xff2020, transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, fog: false });
  const beacon = new THREE.Sprite(beaconMat); beacon.scale.setScalar(1.6); beacon.position.set(MX, 14.1, MZ); B.add(beacon);
  W.beacon = beaconMat;
  // helipad on the East wing roof
  const pad = new THREE.Mesh(new THREE.CircleGeometry(HELIPAD.r, 40), M.helipad);
  pad.rotation.x = -Math.PI / 2; pad.position.set(HELIPAD.x, 0.02, HELIPAD.z); pad.receiveShadow = true; B.add(pad);
  W.helipadLamps = new THREE.MeshBasicMaterial({ color: 0x113311 });
  for (let i = 0; i < 16; i++) {
    const a = (i / 16) * Math.PI * 2;
    B.geo(new THREE.BoxGeometry(0.25, 0.12, 0.25), W.helipadLamps, HELIPAD.x + Math.cos(a) * (HELIPAD.r + 0.4), 0.06, HELIPAD.z + Math.sin(a) * (HELIPAD.r + 0.4), { cast: false });
  }
  for (let x = -EXT + 14; x < EXT; x += 26) for (let z = -EXT + 14; z < EXT; z += 26) {
    if (!inFootprint(x - 3, z - 3) || !inFootprint(x + 3, z + 3) || VOIDS.some((v) => x > v.minX - 3 && x < v.maxX + 3 && z > v.minZ - 3 && z < v.maxZ + 3)) continue;
    if (B.colliders.some((c) => x > c.minX - 2 && x < c.maxX + 2 && z > c.minZ - 2 && z < c.maxZ + 2)) continue;
    B.wanderPoints.push({ x, z });
  }
}

function buildLinks(W) {
  for (const r of RAMPS) {
    const dir = Math.sign(r.high - r.low), a = r.low - 1.5 * dir, b = r.high + 1.5 * dir;
    const P = (along, y) => (r.axis === 'x' ? { x: along, y, z: r.c } : { x: r.c, y, z: along });
    const pa = P(a, r.f * H), pb = P(b, (r.f + 1) * H);
    W.links.push({
      type: 'esc', a: { f: r.f, x: pa.x, z: pa.z }, b: { f: r.f + 1, x: pb.x, z: pb.z }, cost: 18, speed: 1,
      pts: [pa, P(r.low, r.f * H), P(r.high, (r.f + 1) * H), pb],
    });
  }
  for (let f = GROUND; f < FLOORS; f++) {
    const z0 = LADDER.spotZ, z1 = LADDER.rect.maxZ + 0.35;
    W.links.push({
      type: 'ladder', toRoof: f === FLOORS - 1, a: { f, x: LADDER.x, z: z0 }, b: { f: f + 1, x: LADDER.x, z: z0 }, cost: 26, speed: 0.4,
      pts: [{ x: LADDER.x, y: f * H, z: z0 }, { x: LADDER.x, y: f * H, z: z1 }, { x: LADDER.x, y: (f + 1) * H, z: z1 }, { x: LADDER.x, y: (f + 1) * H, z: z0 }],
    });
  }
  W.links.push({
    type: 'climb', lionOnly: true, a: { f: TOP, x: CLIMB.x, z: CLIMB.z }, b: { f: ROOF, x: EXT - 4.5, z: 0 }, cost: 40, speed: 0.5,
    pts: [{ x: CLIMB.x, y: TOP * H, z: 0 }, { x: EXT - 0.3, y: TOP * H, z: 0 }, { x: EXT + 0.6, y: TOP * H + 2, z: 0 }, { x: EXT + 0.6, y: ROOF * H + 0.3, z: 0 }, { x: EXT - 4.5, y: ROOF * H, z: 0 }],
  });
}

function buildOutside(scene) {
  // the night sky over a city: a sodium glow on the horizon fading to black overhead
  const sky = new THREE.Mesh(new THREE.SphereGeometry(1900, 32, 16), new THREE.ShaderMaterial({
    side: THREE.BackSide, depthWrite: false, fog: false,
    vertexShader: 'varying vec3 vp; void main() { vp = position; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0); }',
    fragmentShader: `varying vec3 vp;
      void main() {
        float h = normalize(vp).y;
        vec3 hor = vec3(0.075, 0.05, 0.034), mid = vec3(0.014, 0.014, 0.022), top = vec3(0.0012, 0.0015, 0.004);
        vec3 c = mix(hor, mid, smoothstep(0.0, 0.14, h));
        c = mix(c, top, smoothstep(0.1, 0.55, h));
        gl_FragColor = vec4(c, 1.0);
      }`,
  }));
  sky.renderOrder = -1; sky.frustumCulled = false; scene.add(sky);
  // city lights far away, stars and the moon
  const N = 5000, pos = new Float32Array(N * 3), col = new Float32Array(N * 3);
  for (let i = 0; i < N; i++) {
    const a = Math.random() * Math.PI * 2, r = 1150 + Math.pow(Math.random(), 0.6) * 700;
    pos[i * 3] = Math.cos(a) * r; pos[i * 3 + 1] = H + (Math.random() < 0.3 ? Math.random() * 90 : 0); pos[i * 3 + 2] = Math.sin(a) * r;
    const warm = Math.random() < 0.7;
    col[i * 3] = warm ? 1 : 0.6; col[i * 3 + 1] = warm ? 0.75 : 0.8; col[i * 3 + 2] = warm ? 0.45 : 1;
  }
  const cg = new THREE.BufferGeometry();
  cg.setAttribute('position', new THREE.BufferAttribute(pos, 3)); cg.setAttribute('color', new THREE.BufferAttribute(col, 3));
  scene.add(new THREE.Points(cg, new THREE.PointsMaterial({ size: 2.4, vertexColors: true, sizeAttenuation: true, fog: false, transparent: true, opacity: 0.85, map: T.glowTexture(), depthWrite: false, blending: THREE.AdditiveBlending })));
  const S = 1500, sp = new Float32Array(S * 3);
  for (let i = 0; i < S; i++) {
    const u = Math.random(), v = Math.random() * 0.9 + 0.1;
    const th = u * Math.PI * 2, ph = Math.acos(v);
    sp[i * 3] = Math.sin(ph) * Math.cos(th) * 1400; sp[i * 3 + 1] = Math.cos(ph) * 1400; sp[i * 3 + 2] = Math.sin(ph) * Math.sin(th) * 1400;
  }
  const sg = new THREE.BufferGeometry(); sg.setAttribute('position', new THREE.BufferAttribute(sp, 3));
  scene.add(new THREE.Points(sg, new THREE.PointsMaterial({ size: 1.6, color: 0xcfd8ff, sizeAttenuation: false, fog: false })));
  const moon = new THREE.Sprite(new THREE.SpriteMaterial({ map: T.glowTexture(), color: 0xdfe8ff, fog: false, depthWrite: false }));
  moon.position.set(-700, 560, -520); moon.scale.setScalar(140); scene.add(moon);
  const disc = new THREE.Mesh(new THREE.CircleGeometry(20, 32), new THREE.MeshBasicMaterial({ color: 0xeef2ff, fog: false }));
  disc.position.copy(moon.position); disc.lookAt(0, 0, 0); scene.add(disc);
}
