// World layout constants. Units are meters. Floor f sits at y = f * H.
//
// The Halvorsen Galleria is a cross: a Grand Atrium plaza in the middle, four long wings of
// stores (E, W, N, S) and a themed court at the end of each wing. Between every two wings there
// are two rings of L-shaped galleries (inner and outer) with little corner plazas, glass
// passages linking the rings, and on each side of every wing a big department store (some floors
// use those spots for a supermarket, cinemas, an arcade or a food hall). Staff corridors run
// behind the wing shops. Below everything: an underground car park (B1) as big as the mall.
//
//                         N court
//              outer gal. |N wing| outer gal.
//                inner gal.  |  inner gal.
//   W court ----- W wing --- PLAZA --- E wing ----- E court
//                inner gal.  |  inner gal.
//              outer gal. |S wing| outer gal.
//                         S court
export const H = 7;               // floor-to-floor height
export const FLOORS = 8;          // indoor floors: B1 (parking), G, 1..6
export const ROOF = 8;            // the roof is "floor 8"
export const GROUND = 1;          // the ground (street) floor
export const TOP = FLOORS - 1;    // Level 6
export const FLOOR_SHORT = ['B1', 'G', '1', '2', '3', '4', '5', '6', 'R'];
export const FLOOR_NAME = ['Parking B1', 'Ground Floor', 'Level 1', 'Level 2', 'Level 3', 'Level 4', 'Level 5', 'Level 6', 'Roof'];
export const levelOf = (f) => f - GROUND;   // 0 = ground floor shops ... 6 = Level 6

export const SW = 12;                  // store slot width
export const COR = 11;                 // wing corridor half-width (22 m wide)
export const DEPTH = 15;               // wing depth behind the corridor (shops + staff corridor)
export const SHOP_D = 12;              // wing shop depth; behind it a 3 m staff corridor
export const BACK = COR + DEPTH;       // wing half-width (26)
export const GAL_COR = 6, GAL_DEPTH = 12; // galleries: 12 m corridor, 12 m deep shops
export const STORE_CEIL = 5.0;
export const CEIL = H - 0.3;           // corridor ceiling (underside of the next slab)

export const PLAZA = 36;               // Grand Atrium plaza: x,z in [-36, 36]
export const WING_SLOTS = 12;          // stores per side per wing
export const WING_END = PLAZA + WING_SLOTS * SW;   // 180
export const COURT_D = 44, COURT_HW = 32;         // courts: 44 deep, 64 wide
export const EXT = WING_END + COURT_D;            // 224: outer extent
export const XMIN = -EXT, XMAX = EXT, ZMIN = -EXT, ZMAX = EXT;

// rot k: world = R_k(local) + origin (90-degree steps)
export const rotPt = (rot, x, z) => [[x, z], [-z, x], [-x, -z], [z, -x]][((rot % 4) + 4) % 4];
const R = (minX, maxX, minZ, maxZ) => ({ minX, maxX, minZ, maxZ });
const rotRect = (q, r) => {
  const [a, b] = rotPt(q, r.minX, r.minZ), [c, d] = rotPt(q, r.maxX, r.maxZ);
  return R(Math.min(a, c), Math.max(a, c), Math.min(b, d), Math.max(b, d));
};

// The four wings as frames: origin at the plaza edge, local +x runs outward along the wing,
// local z is across it.
export const WINGS = {
  E: { ox: PLAZA, oz: 0, rot: 0 },
  S: { ox: 0, oz: PLAZA, rot: 1 },
  W: { ox: -PLAZA, oz: 0, rot: 2 },
  N: { ox: 0, oz: -PLAZA, rot: 3 },
};
const WING_BY_ROT = ['E', 'S', 'W', 'N'];
export const wingPt = (w, x, z) => { const W = WINGS[w], [a, b] = rotPt(W.rot, x, z); return { x: W.ox + a, z: W.oz + b }; };
const wingRect = (w, x0, x1, z0, z1) => { const a = wingPt(w, x0, z0), b = wingPt(w, x1, z1); return R(Math.min(a.x, b.x), Math.max(a.x, b.x), Math.min(a.z, b.z), Math.max(a.z, b.z)); };

// Galleries: two rings per corner between two wings. Defined for the NE corner (q = 0) and
// rotated. Arm A leaves the wing with rot q (from its north-ish side) and runs outward; arm B
// leaves the next wing counter-clockwise (rot q+3, its east-ish side); they meet at a corner plaza.
// ring 0 (inner): passage at wing slot 3; ring 1 (outer): passage at wing slot 8.
export const RING_SLOTS = [3, 8];
const GAL_SHAPE = [{ out: 4, inn: 2 }, { out: 9, inn: 7 }];
export const GALLERIES = [];
for (const ring of [0, 1]) for (const q of [0, 1, 2, 3]) {
  const slot = RING_SLOTS[ring], GX = PLAZA + slot * SW + SW / 2, GA = GX + GAL_COR + GAL_DEPTH; // 78/96, 138/156
  const { out, inn } = GAL_SHAPE[ring];
  const fr = (ox, oz, rot) => { const [a, b] = rotPt(q, ox, oz); return { ox: a, oz: b, rot: (rot + q) % 4 }; };
  GALLERIES.push({
    q, ring,
    armA: { ...fr(GX, -BACK, 3), slots: { 1: out, [-1]: inn }, len: out * SW + 10 },
    armB: { ...fr(BACK, -GX, 0), slots: { [-1]: out, 1: inn }, len: out * SW },
    corner: rotRect(q, R(GX - GAL_COR, GA, -GA, -(GX - GAL_COR + 2))),
    cornerC: (() => { const [a, b] = rotPt(q, GX + 10, -(GX + 10)); return { x: a, z: b }; })(),
    rects: [
      R(GX - GAL_COR, GA, -(GX - GAL_COR + 2), -BACK),                  // arm A corridor + outer shops
      R(GX - GAL_COR - GAL_DEPTH, GX - GAL_COR, -(BACK + inn * SW), -BACK), // arm A inner shops
      R(BACK, GX - GAL_COR, -GA, -(GX - GAL_COR)),                      // arm B corridor + outer shops
      R(BACK, BACK + inn * SW, -(GX - GAL_COR), -(GX - GAL_COR - GAL_DEPTH)), // arm B inner shops
    ].map((r) => rotRect(q, r)),
    passages: [{ wing: WING_BY_ROT[q], side: -1, slot }, { wing: WING_BY_ROT[(q + 3) % 4], side: 1, slot }],
  });
}
// Glass passages from each inner corner plaza to the outer ring (through inner slot 4 of its arms).
export const LINK_SLOT = 4;
export const LINKS = [0, 1, 2, 3].flatMap((q) => [
  { q, arm: 'A', rect: rotRect(q, R(96, 120, -86, -74)), axis: rotPt(q, 1, 0) },
  { q, arm: 'B', rect: rotRect(q, R(74, 86, -120, -96)), axis: rotPt(q, 0, -1) },
]);

// Department stores: wing slots 5-6 on both sides of every wing, running 63 m deep (to z = 74).
// k = 0..7. Each one has one internal escalator per floor pair (alternating floors).
export const ANCHOR_SLOT = 5, ANCHOR_W = 2 * SW, ANCHOR_D = 63;
export const ANCHORS = [];
for (const w of ['E', 'S', 'W', 'N']) for (const s of [-1, 1]) {
  const x0 = ANCHOR_SLOT * SW, x1 = x0 + ANCHOR_W, k = ANCHORS.length;
  ANCHORS.push({ k, wing: w, side: s, x0, x1, rect: wingRect(w, x0, x1, s * COR, s * (COR + ANCHOR_D)), back: wingRect(w, x0, x1, s * BACK, s * (COR + ANCHOR_D)) });
}
// anchor-local point: lx across the 24 m front (0..24), ld depth from the corridor (0..63)
export const anchorPt = (a, lx, ld) => wingPt(a.wing, a.side > 0 ? a.x0 + lx : a.x1 - lx, a.side * (COR + ld));
export const ANCHOR_BRANDS = ['HALVORSEN & SONS', 'MAISON BLANC', 'NORDHAUS', 'GALERIE ÉTOILE', 'BRISTOL & CO', 'MERIDIAN', 'THE EMPORIUM', 'VALENTINE & GREY'];
// what each anchor is on each floor
export function anchorType(f, k) {
  if (f === TOP) return k % 2 === 1 ? 'cinema' : k === 0 ? 'arcade' : k === 6 ? 'foodhall' : 'dept';
  if (f === TOP - 1 && k === 5) return 'arcade';
  if (f === GROUND && k === 2) return 'market';
  if (f === GROUND && k === 6) return 'foodhall';
  if (f === GROUND + 3 && k === 4) return 'foodhall';
  return 'dept';
}

// Footprint of the shopping floors: rectangles (plaza, wings, courts, galleries, anchors, links)
const FP = [
  [R(-PLAZA, PLAZA, -PLAZA, PLAZA), 'plaza'],
  [R(PLAZA, WING_END, -BACK, BACK), 'wing'], [R(-WING_END, -PLAZA, -BACK, BACK), 'wing'],
  [R(-BACK, BACK, PLAZA, WING_END), 'wing'], [R(-BACK, BACK, -WING_END, -PLAZA), 'wing'],
  [R(WING_END, EXT, -COURT_HW, COURT_HW), 'court'], [R(-EXT, -WING_END, -COURT_HW, COURT_HW), 'court'],
  [R(-COURT_HW, COURT_HW, WING_END, EXT), 'court'], [R(-COURT_HW, COURT_HW, -EXT, -WING_END), 'court'],
  ...GALLERIES.flatMap((g) => [...g.rects.map((r) => [r, 'gallery']), [g.corner, 'corner']]),
  ...ANCHORS.map((a) => [a.back, 'anchor']),
  ...LINKS.map((l) => [l.rect, 'link']),
];
export const FOOTPRINT = FP.map((e) => e[0]);
export const FOOTPRINT_KIND = FP.map((e) => e[1]);
// The car park runs under the whole mall.
export const PARK_FOOTPRINT = FOOTPRINT;
const inRects = (rs, x, z) => rs.some((r) => x >= r.minX && x <= r.maxX && z >= r.minZ && z <= r.maxZ);
export const inFootprint = (x, z) => inRects(FOOTPRINT, x, z);
export const inPark = inFootprint;
export const footprintFor = () => FOOTPRINT;
export const insideFor = () => inFootprint;
export const COURTS = {
  E: R(WING_END, EXT, -COURT_HW, COURT_HW), W: R(-EXT, -WING_END, -COURT_HW, COURT_HW),
  S: R(-COURT_HW, COURT_HW, WING_END, EXT), N: R(-COURT_HW, COURT_HW, -EXT, -WING_END),
};

// Open voids through the shopping floors (skylights on the roof): the Grand Atrium and a light
// well per court. On Levels 1-6 a bridge crosses the atrium (alternating direction by floor).
export const ATRIUM = R(-18, 18, -12, 12);
const CC = WING_END + COURT_D / 2; // court centre distance (140)
export const WELLS = [R(CC - 10, CC + 10, -9, 9), R(-CC - 10, -CC + 10, -9, 9), R(-9, 9, CC - 10, CC + 10), R(-9, 9, -CC - 10, -CC + 10)];
export const VOIDS = [ATRIUM, ...WELLS];
export function voidsFor(f) {
  if (f <= GROUND) return [];
  const atrium = f % 2 === 0
    ? [R(ATRIUM.minX, ATRIUM.maxX, ATRIUM.minZ, -2.2), R(ATRIUM.minX, ATRIUM.maxX, 2.2, ATRIUM.maxZ)]
    : [R(ATRIUM.minX, -2.2, ATRIUM.minZ, ATRIUM.maxZ), R(2.2, ATRIUM.maxX, ATRIUM.minZ, ATRIUM.maxZ)];
  return [...atrium, ...WELLS];
}

// Stopped escalators. axis: 'x' or 'z' (direction of travel), c: the fixed other coordinate,
// low: where it starts on floor f, high: where it arrives on floor f+1. Two in the Grand Atrium
// (crisscrossing by floor) and one in each of the E and W courts, all the way from the car park;
// plus one inside every department store between alternating pairs of floors.
export const ESC_W = 1.1; // half width
const RUN = H * 2;
export const RAMPS = [];
for (let f = 0; f < FLOORS - 1; f++) {
  const e = f % 2 === 0 ? 1 : -1;
  RAMPS.push({ f, axis: 'x', c: -24, low: 4 * e, high: (4 + RUN) * e }, { f, axis: 'z', c: 26 * e, low: -4 * e, high: -(4 + RUN) * e });
  RAMPS.push({ f, axis: 'z', c: CC, low: 13 * e, high: (13 + RUN) * e }, { f, axis: 'z', c: -CC, low: -13 * e, high: -(13 + RUN) * e });
  if (f >= GROUND) for (const a of ANCHORS) {
    if ((f + a.k) % 2 !== 0) continue;
    const p = anchorPt(a, 12, 34), q = anchorPt(a, 12, 48), ax = Math.abs(q.x - p.x) > 1 ? 'x' : 'z';
    RAMPS.push({ f, axis: ax, c: ax === 'x' ? p.z : p.x, low: ax === 'x' ? p.x : p.z, high: ax === 'x' ? q.x : q.z, anchor: a.k });
  }
}

// Panoramic glass elevator on the south edge of the atrium void; doors face south. Stops at B1 too.
export const ELEV = {
  car: R(-2.8, 2.8, 12.6, 17.4),
  door: { minX: -1.4, maxX: 1.4, z: 17.7 },
  call: { x: 0, z: 19.5 },
};

// Service room with the ladder (shopping floors): E wing, north side (local z < 0), last slot.
export const SERVICE = { wing: 'E', side: -1, slot: WING_SLOTS - 1 };
const LX = wingPt('E', (WING_SLOTS - 1) * SW + 9.5, 0).x;
export const LADDER = { x: LX, z: -(BACK - 0.8), spotZ: -(BACK - 2.3), rect: R(LX - 0.7, LX + 0.7, -BACK, -(BACK - 1.2)) };

// Operations room: Level 2, W wing, north side, slot 1. The start store is under it on the ground floor.
export const OPS_SLOT = { wing: 'W', side: 1, slot: 1 };
export const START_SLOT = { wing: 'W', side: 1, slot: 1 };
const slotPt = (S, lx, ld) => wingPt(S.wing, S.slot * SW + lx, S.side * (COR + ld));
const opsR = (() => {
  const a = slotPt(OPS_SLOT, 0, 0), b = slotPt(OPS_SLOT, SW, DEPTH);
  return R(Math.min(a.x, b.x), Math.max(a.x, b.x), Math.min(a.z, b.z), Math.max(a.z, b.z));
})();
export const OPS = {
  f: GROUND + 2, rect: opsR,
  console: slotPt(OPS_SLOT, 6, DEPTH - 2.1),
  breaker: slotPt(OPS_SLOT, 0.9, 5),
  door: slotPt(OPS_SLOT, 6, 0.6),
  inside: slotPt(OPS_SLOT, 6, 5),
};
const _sd = rotPt(WINGS[START_SLOT.wing].rot, 0, -START_SLOT.side); // facing the store's door
export const START = { f: GROUND, ...slotPt(START_SLOT, 6, DEPTH - 1.35), yaw: Math.atan2(-_sd[0], -_sd[1]) };
export const HELIPAD = { ...wingPt('E', 50, 0), r: 7 };
export const ENTRANCE = { x: -EXT + 1.6, z: 0 };
export const CLIMB = { x: EXT - 3.5, z: 0 }; // where the lion goes out a broken top-floor window to scale the facade
// human-readable area of the mall for a point (used by the security cameras)
export function areaName(x, z, f = GROUND) {
  if (f === 0) return 'the car park';
  if (f === GROUND && outdoors(x, z)) { const c = Math.max(Math.abs(x), Math.abs(z)); return c < EXT ? 'the parking lots outside' : c < CITY.side0 ? 'the park outside' : 'the streets outside'; }
  if (Math.abs(x) <= PLAZA && Math.abs(z) <= PLAZA) return 'the Grand Atrium';
  const an = ANCHORS.find((a) => x >= a.rect.minX && x <= a.rect.maxX && z >= a.rect.minZ && z <= a.rect.maxZ && (Math.abs(x) > BACK - 14 || Math.abs(z) > BACK - 14) && !(Math.abs(x) < COR || Math.abs(z) < COR));
  if (an && f >= GROUND && f < FLOORS) return { cinema: 'the cinema', arcade: 'the arcade', foodhall: 'the food hall', market: 'the supermarket', dept: ANCHOR_BRANDS[an.k] }[anchorType(f, an.k)];
  const ax = Math.abs(x) > Math.abs(z), d = ax ? Math.abs(x) : Math.abs(z), side = ax ? (x > 0 ? 'East' : 'West') : (z > 0 ? 'South' : 'North');
  if (Math.abs(x) > BACK && Math.abs(z) > BACK) return `the ${Math.max(Math.abs(x), Math.abs(z)) > 112 ? 'outer ' : ''}${z < 0 ? 'North' : 'South'}-${x > 0 ? 'East' : 'West'} gallery`;
  return d > WING_END ? `the ${side} Court` : `the ${side} wing`;
}

// Store fronts per street side. g gated shutter | w glass, closed, dark | L glass, closed, lit (neon)
// O open, dark | P open, lit (neon) | T outdoor & torch shop (open, lit, flashlights inside)
// F start store | S service/ladder | C operations | X open passage to a gallery
// D department store (2 slots) | R restrooms | B staff door to the corridor behind the shops
function makeLayout() {
  let seed = 90210;
  const rnd = () => { seed = (seed * 1664525 + 1013904223) >>> 0; return seed / 4294967296; };
  const pickCode = () => { const r = rnd(); return r < 0.28 ? 'g' : r < 0.5 ? 'w' : r < 0.68 ? 'L' : r < 0.86 ? 'O' : 'P'; };
  const out = [null];
  for (let f = GROUND; f < FLOORS; f++) {
    const fl = {};
    for (const w of ['E', 'W', 'N', 'S']) for (const side of [-1, 1]) {
      const a = []; for (let i = 0; i < WING_SLOTS; i++) a.push(pickCode());
      if (w === SERVICE.wing && side === SERVICE.side) a[SERVICE.slot] = 'S';
      if (f === GROUND && w === START_SLOT.wing && side === START_SLOT.side) a[START_SLOT.slot] = 'F';
      if (f === OPS.f && w === OPS_SLOT.wing && side === OPS_SLOT.side) a[OPS_SLOT.slot] = 'C';
      for (const g of GALLERIES) for (const p of g.passages) if (p.wing === w && p.side === side) a[p.slot] = 'X';
      a[ANCHOR_SLOT] = a[ANCHOR_SLOT + 1] = 'D';
      const restroomSide = (w === 'E' && side === -1) || (w === 'W' && side === 1) || (w === 'N' && side === 1) || (w === 'S' && side === -1);
      a[10] = restroomSide ? 'R' : 'B';
      if (!/[SFC]/.test(a[1])) a[1] = 'B';
      fl[w + side] = a.join('');
    }
    GALLERIES.forEach((g, gi) => {
      for (const arm of ['A', 'B']) for (const side of [-1, 1]) {
        const n = g['arm' + arm].slots[side], a = [];
        for (let i = 0; i < n; i++) a.push(pickCode());
        // the inner ring's corner plaza opens into the outer ring through inner slot 4
        if (g.ring === 1 && side === (arm === 'A' ? -1 : 1)) a[LINK_SLOT] = 'X';
        fl[`G${gi}${arm}${side}`] = a.join('');
      }
    });
    // one outdoor & torch shop per floor, at a different place each floor (galleries and wings)
    const keys = Object.keys(fl).filter((k) => /[gwLOP]/.test(fl[k]));
    const key = keys[Math.floor(rnd() * keys.length)], row = fl[key].split('');
    const idx = row.findIndex((c) => /[gwLOP]/.test(c));
    row[idx] = 'T'; fl[key] = row.join('');
    out.push(fl);
  }
  return out;
}
export const LAYOUT = makeLayout();

export const FLOOR_THEME = ['Market & Café', 'Fashion', 'Tech & Services', 'Home & Toys', 'Beauty & Wellness', 'Sports & Outdoors', 'Food Court & Cinema'];
// per-floor look: corridor floor tint, wall tint, ceiling fixture colour, corridor decor theme
export const LEVEL_STYLE = [
  { floor: [168, 150, 128], wall: 0x8c8278, fix: 0xffe2b8, decor: 'market' },
  { floor: [214, 210, 206], wall: 0x9a96a0, fix: 0xfff4f0, decor: 'fashion' },
  { floor: [70, 76, 88], wall: 0x4c5562, fix: 0xd8f0ff, decor: 'tech' },
  { floor: [150, 112, 78], wall: 0x8a7a68, fix: 0xffdcae, decor: 'home' },
  { floor: [178, 196, 182], wall: 0x8a9a8e, fix: 0xeefff4, decor: 'wellness' },
  { floor: [92, 120, 158], wall: 0x6a7686, fix: 0xf0f6ff, decor: 'sports' },
  { floor: [158, 120, 102], wall: 0x8e6e62, fix: 0xffd6a8, decor: 'food' },
];
export const TORCH_SHOPS = ['BRIGHT IDEAS', 'TORCH & TRAIL', 'NIGHT OWL OUTDOORS', 'LUMEN GEAR', 'BEACON SUPPLY', 'TRAILHEAD', 'FIREFLY TORCHES'];
export const STORE_NAMES = [
  ['BREW & BEAN', 'OKRA GROCER', 'POLAR ICE CREAM', 'EMBER GRILL', 'PRESSA CAFÉ', 'SALT & CO', 'NORI SUSHI', 'GOLDEN CRUST', 'PHARMA+', 'LUMEN LAMPS', 'BLOOM FLOWERS', 'FRESCA', 'MERCATO', 'TEA HOUSE', 'CHOCO LAB', 'DAILY NEWS', 'CORNER DELI', 'OLIVE TREE', 'BAKERY 7', 'HONEY & OATS', 'SPICE MARKET', 'JUICE BAR', 'GELATO MIO', 'THE BUTCHER', 'FISH MARKET', 'CHEESE CAVE', 'BAGEL BOX', 'MATCHA', 'WINE CELLAR', 'FARM STAND', 'NUT HOUSE', 'CANDY CO', 'SOUP KITCHEN', 'CREPE CORNER', 'FRUIT LAB', 'COFFEE LAB', 'ROAST HOUSE', 'BIO MARKET', 'TAPAS', 'DUMPLING'],
  ['ATLAS SPORTS', 'NORTE SHOES', 'MAISON LUNE', 'TIDAL SWIM', 'VELVET OPTICS', 'GEMMA JEWELRY', 'ROSA DENIM', 'KIWI KIDS', 'LINEN LANE', 'STRIDE', 'AURA BEAUTY', 'NOIR', 'COTTON & CO', 'MODA 9', 'SILK ROAD', 'BOLT', 'URBAN THREADS', 'LACE & LEATHER', 'VOGUE ST', 'MINT', 'PRISM', 'ONYX', 'BLUEBIRD', 'FOOTWORK', 'HAT TRICK', 'SCARF CO', 'DENIM DEPOT', 'ATELIER', 'TAILOR MADE', 'SPORTLINE', 'RUNWAY', 'LUXE', 'PEARL', 'KIDS CORNER', 'WOOL & WIND', 'LEVEL UP', 'SNEAKS', 'BELLA', 'GENTLEMEN', 'SWIFT'],
  ['PIXELHUT', 'VOLT MOBILE', 'ORBIT GAMES', 'VINYL VAULT', 'SOL BOOKS', 'CAMERA OBSCURA', 'BYTE REPAIR', 'POST & PARCEL', 'TRAVEL DESK', 'SOUNDWAVE', 'CHIP CITY', 'PRINT SHOP', 'NETCAFÉ', 'GADGETRY', 'MEGABYTE', 'PHONE DOCTOR', 'LENS & LIGHT', 'DRONE ZONE', 'HI-FI', 'CODE CAFÉ', 'QUANTUM', 'PLUG IN', 'SCREEN SHOP', 'GAME VAULT', 'COMIC BAY', 'PRINT & COPY', 'BANK 24', 'OPTICAL', 'WATCH WORKS', 'KEY CUTTER', 'LOCKSMITH', 'TRAVEL CO', 'INK & PAPER', 'STUDIO 5', 'RADIO SHACKLE', 'CABLE CO', 'MAKERSPACE', 'ROBOTICS'],
  ['TOY HARBOR', 'FERRO TOOLS', 'CASA NOVA', 'LINENS & CO', 'PAPER MOON', 'PET PLANET', 'HOBBY HALL', 'GLOW LIGHTING', 'KITCHEN ARTS', 'GARDEN ROOM', 'BRICK WORLD', 'SLEEPWELL', 'ART SUPPLY', 'FRAME IT', 'BED & BATH', 'LAMP LIGHT', 'RUG ROOM', 'CLOCK SHOP', 'POTTERY', 'CHINA CABINET', 'TOOL TIME', 'PAINT POT', 'BABY LAND', 'PUZZLE PALACE', 'KITE SHOP', 'FURNI', 'SOFA CITY', 'CANDLE CO', 'TILE & STONE', 'PLANT HOUSE', 'DOLL HOUSE', 'TRAIN SET', 'CRAFT CORNER', 'AQUARIUM', 'PET GROOM', 'BIKE SHOP', 'CAMPING', 'OUTDOORS'],
  ['AURA SPA', 'GLOW BAR', 'LUSH LEAF', 'BELLA NAILS', 'ZEN YOGA', 'VITA PHARMA', 'SCENT CO', 'BARBER 1920', 'LASH LAB', 'SKIN DEEP', 'HAIR STUDIO', 'MINT DENTAL', 'OPTIMA', 'PURE OILS', 'SALT CAVE', 'BLOSSOM', 'VELVET', 'COCO SPA', 'IRIS EYEWEAR', 'TEA & HERB', 'MASSAGE 9', 'PERFUMERIE', 'BEAUTY BOX', 'NAIL ART', 'BALANCE', 'MOON SPA', 'HAMMAM', 'FRESH FACE'],
  ['PEAK OUTDOORS', 'SURF SHACK', 'GOLF PRO', 'TENNIS CLUB', 'CLIMB CO', 'RUNNER', 'BIKE HUB', 'SKATE PARK', 'FIT GEAR', 'TREK', 'SNOW LINE', 'ANGLER', 'ARCHERY', 'BOXING CLUB', 'DIVE SHOP', 'TEAM STORE', 'GYM 24', 'YOGA MATS', 'HIKE & CO', 'CAMP FIRE', 'KAYAK', 'SKI CHALET', 'BALL ZONE', 'MARATHON', 'SUMMIT', 'WAVE', 'TRAIL', 'ATHLETE'],
  ['STARLIGHT CINEMA', 'NOODLE BAR', 'TACO LOCO', 'BURGER BAY', 'PIZZA FORNO', 'ARCADE ZONE', 'BUBBLE TEA', 'SWEET SPOT', 'WOK & ROLL', 'GRILL HOUSE', 'SALAD CO', 'DONUT DEN', 'KEBAB KING', 'POPCORN', 'SUSHI TRAIN', 'CURRY HOUSE', 'PHO NOW', 'RAMEN YA', 'FALAFEL', 'STEAK HOUSE', 'CREPES', 'PANCAKE CO', 'WAFFLE', 'SMOOTHIE', 'BOWLING', 'LASER TAG', 'VR ARENA', 'KARAOKE', 'PRETZEL', 'HOT DOG', 'CHICKEN SHACK', 'GYRO', 'POKE BOWL', 'MILKSHAKE', 'FROZEN YO', 'BBQ PIT', 'TEA ROOM', 'CHURROS'],
];
export const STORE_STYLE = ['shelves', 'racks', 'shelves', 'shelves', 'racks', 'racks', 'tables'];

export const LIT_COLORS = [0xffb36b, 0xff3fa4, 0x3fd8ff, 0xa070ff, 0xffd27a, 0x8ff0ff, 0x9cff8a, 0xff6a3d];

// ---- the city around the mall --------------------------------------------------------------------
// Street level is the ground floor's level. Distances are measured outward from the centre along
// each side (Chebyshev rings): the mall's own grounds (car parks between the wings) run to EXT, then
// a boulevard (sidewalk, 18 m road, sidewalk), a ring of city blocks cut by cross streets, an outer
// street, and an outer ring of buildings. Cross streets carry on past the outer street to roadblocks.
export const PARK = 110;          // a park all round the mall, between its car parks and the city
export const CITY = {
  side0: EXT + PARK,      // boulevard: inner sidewalk 334-341
  road0: EXT + PARK + 7,  // road 341-359
  road1: EXT + PARK + 25,
  blk0: EXT + PARK + 31,  // blocks 365-445 (sidewalk 359-365 in front)
  blk1: EXT + PARK + 111,
  oroad0: EXT + PARK + 116, // outer road 450-464 (sidewalks 445-450, 464-469)
  oroad1: EXT + PARK + 130,
  lim: EXT + PARK + 135,  // building line of the outer ring; nothing walkable beyond (but the roadblocks)
  block: EXT + PARK + 139, // roadblocks across the cross streets
  outer1: EXT + PARK + 196, // outer ring of buildings ends; the rest of the city is scenery
};
export const CROSS = [-300, -150, 0, 150, 300]; // cross streets: centre along each side
export const CROSS_HW = 11, CROSS_RHW = 7;        // half width (with sidewalks) / of the roadway
export const CITY_EXT = CITY.block + 4;           // ground-floor nav / map extent
// Emergency exits: glass doors in the far walls of the East, North and South courts (ground floor).
// n points into the mall, t along the wall.
export const EXITS = [
  { x: EXT, z: 0, n: { x: -1, z: 0 }, t: { x: 0, z: 1 }, axis: 'z', w: 3.8, name: 'East' },
  { x: 0, z: EXT, n: { x: 0, z: -1 }, t: { x: 1, z: 0 }, axis: 'x', w: 3.8, name: 'South' },
  { x: 0, z: -EXT, n: { x: 0, z: 1 }, t: { x: 1, z: 0 }, axis: 'x', w: 3.8, name: 'North' },
];
// 1 m raster of the mall square: 1 = mall, 2 = outdoor grounds reachable from the street,
// 0 = enclosed light courts between the gallery rings (gardens you only see through the glass).
const GN = EXT * 2;
export const GROUNDS = new Uint8Array(GN * GN);
{
  const q = [];
  for (let j = 0; j < GN; j++) for (let i = 0; i < GN; i++) {
    const k = j * GN + i;
    if (inFootprint(-EXT + i + 0.5, -EXT + j + 0.5)) GROUNDS[k] = 1;
    else if (i === 0 || j === 0 || i === GN - 1 || j === GN - 1) { GROUNDS[k] = 2; q.push(k); }
  }
  while (q.length) {
    const k = q.pop(), i = k % GN, j = (k - i) / GN;
    for (const [di, dj] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
      const a = i + di, b = j + dj;
      if (a < 0 || b < 0 || a >= GN || b >= GN) continue;
      const n = b * GN + a;
      if (GROUNDS[n] === 0 && !inFootprint(-EXT + a + 0.5, -EXT + b + 0.5)) { GROUNDS[n] = 2; q.push(n); }
    }
  }
}
const groundsAt = (x, z) => {
  const i = Math.floor(x + EXT), j = Math.floor(z + EXT);
  return i < 0 || j < 0 || i >= GN || j >= GN ? -1 : GROUNDS[j * GN + i];
};
// out in the open air (ground floor only)
export const outdoors = (x, z) => {
  const c = Math.max(Math.abs(x), Math.abs(z));
  if (c > CITY_EXT) return false;
  if (c >= EXT) return true;
  return groundsAt(x, z) === 2;
};
export const inCourtyard = (x, z) => groundsAt(x, z) === 0;
// ground floor: the mall plus the streets
export const walkGround = (x, z) => {
  const g = groundsAt(x, z);
  return g === 1 || g === 2 || (g === -1 && Math.max(Math.abs(x), Math.abs(z)) <= CITY_EXT);
};
