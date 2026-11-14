// The city around the Halvorsen Galleria: the mall's own car parks between the wings, a boulevard
// all the way round, a ring of city blocks cut by cross streets, an outer street, and police
// roadblocks where the cross streets leave the district. Beyond that the city is scenery.
// Everything here is drawn at all times (you see it from every floor and the roof); its colliders
// join the ground floor's, which is street level.
import * as THREE from 'three';
import {
  H, GROUND, ROOF, TOP, EXT, CEIL, CITY, CROSS, CROSS_HW, CROSS_RHW, FOOTPRINT, GROUNDS, rotPt, inCourtyard, outdoors,
} from './config.js';
import * as T from './textures.js';
import { FloorBuilder, Frame, rectMinus, bar, car, bench, plainSign, isCurtain, exitsOn } from './world.js';

const R = (minX, maxX, minZ, maxZ) => ({ minX, maxX, minZ, maxZ });
// side q (0 E, 1 S, 2 W, 3 N): local r = distance outward, u = along the side
const sp = (q, r, u) => { const [x, z] = rotPt(q, r, u); return { x, z }; };
const sideRect = (q, r0, r1, u0, u1) => {
  const [a, b] = rotPt(q, r0, u0), [c, d] = rotPt(q, r1, u1);
  return R(Math.min(a, c), Math.max(a, c), Math.min(b, d), Math.max(b, d));
};
// facing outward from side q (plane +z rotated): yaw that makes a +z normal point along +r
const OUT_RY = [Math.PI / 2, 0, -Math.PI / 2, Math.PI];
const nearCross = (u, d) => CROSS.some((c) => Math.abs(u - c) < d);

const FAC_TILE_W = 24, FAC_TILE_H = 28, SHOP_H = 4.5;

function cityMats() {
  const std = (o) => new THREE.MeshStandardMaterial(o);
  const tex = (t, rx = 1, ry = 1) => { t.repeat.set(rx, ry); return t; };
  const C = {
    road: std({ map: T.asphaltTexture(), roughness: 0.95 }),
    lot: std({ map: T.asphaltTexture(), color: 0x9a9a9a, roughness: 0.95 }),
    walk: std({ map: T.pavingTexture(), roughness: 0.9 }),
    grass: std({ map: T.grassTexture(), roughness: 1 }),
    line: std({ color: 0xcfcbc0, roughness: 0.7 }),
    lineY: std({ color: 0xc89a24, roughness: 0.7 }),
    pole: std({ color: 0x2a2e33, roughness: 0.5, metalness: 0.6 }),
    lens: new THREE.MeshBasicMaterial({ color: 0xffc98a, toneMapped: false }),
    lensLed: new THREE.MeshBasicMaterial({ color: 0xe8f0ff, toneMapped: false }),
    lensOff: std({ color: 0x3a3a38, roughness: 0.4 }),
    leaf2: std({ color: 0x18301c, roughness: 1, flatShading: true }),
    pine: std({ color: 0x142818, roughness: 1, flatShading: true }),
    hedge: std({ color: 0x1a2e1a, roughness: 1 }),
    stone: std({ color: 0x8e887c, roughness: 0.8 }),
    bronze: std({ color: 0x4a3a26, roughness: 0.4, metalness: 0.8 }),
    globe: new THREE.MeshBasicMaterial({ color: 0xffe0b0, toneMapped: false }),
    pool: new THREE.MeshBasicMaterial({ map: T.glowTexture(), color: 0xff9a40, transparent: true, opacity: 0.28, blending: THREE.AdditiveBlending, depthWrite: false }),
    parkPool: new THREE.MeshBasicMaterial({ map: T.glowTexture(), color: 0xffa860, transparent: true, opacity: 0.4, blending: THREE.AdditiveBlending, depthWrite: false }),
    poolLed: new THREE.MeshBasicMaterial({ map: T.glowTexture(), color: 0x9ab8ff, transparent: true, opacity: 0.22, blending: THREE.AdditiveBlending, depthWrite: false }),
    roofTop: std({ color: 0x1c1d1f, roughness: 1 }),
    mallSkin: std({ map: tex(T.plainNoiseTexture('#7a766e', 12, 4000)), roughness: 0.85 }),
    spandrel: std({ color: 0x23272c, roughness: 0.45, metalness: 0.5 }),
    jersey: std({ color: 0xb0aca2, roughness: 0.9 }),
    stripe: std({ color: 0xc83a1c, roughness: 0.6 }),
    fence: std({ color: 0x9aa0a6, roughness: 0.5, metalness: 0.6, transparent: true, opacity: 0.35, depthWrite: false, side: THREE.DoubleSide }),
    hydrant: std({ color: 0xa02018, roughness: 0.6 }),
    mailbox: std({ color: 0x1c3a7a, roughness: 0.5, metalness: 0.3 }),
    grate: std({ color: 0x141414, roughness: 0.8, metalness: 0.5 }),
    shelter: std({ color: 0x9fc0dd, transparent: true, opacity: 0.18, roughness: 0.05, metalness: 0.5, depthWrite: false, side: THREE.DoubleSide }),
    ad: new THREE.MeshBasicMaterial({ color: 0xd8e6ff, toneMapped: false }),
    bus: std({ color: 0x245a8c, roughness: 0.4, metalness: 0.4 }),
    police: std({ color: 0x14161a, roughness: 0.35, metalness: 0.6 }),
    policeWhite: std({ color: 0xe8e8e8, roughness: 0.35, metalness: 0.4 }),
    amber: new THREE.MeshBasicMaterial({ color: 0xffa020, toneMapped: false }),
    sigRed: std({ color: 0x3a0806, roughness: 0.4 }),
    sigGreen: std({ color: 0x06240c, roughness: 0.4 }),
    sigBox: std({ color: 0x1a1c1a, roughness: 0.6 }),
    barRed: new THREE.MeshBasicMaterial({ color: 0xff2020, toneMapped: false }),
    barBlue: new THREE.MeshBasicMaterial({ color: 0x2050ff, toneMapped: false }),
    aviation: new THREE.SpriteMaterial({ map: T.glowTexture(), color: 0xff2020, transparent: true, depthWrite: false, blending: THREE.AdditiveBlending }),
  };
  C.facade = [];
  for (const kind of [0, 1, 2]) for (const seed of [1, 2]) {
    const { map, emissiveMap } = T.facadeTextures(kind, seed + kind * 7);
    C.facade.push(std({ map, emissiveMap, emissive: 0xffffff, emissiveIntensity: 1.15, roughness: kind === 0 ? 0.35 : 0.85, metalness: kind === 0 ? 0.45 : 0.05 }));
  }
  const sf = T.shopfrontTextures(5);
  C.shop = std({ map: sf.map, emissiveMap: sf.emissiveMap, emissive: 0xffffff, emissiveIntensity: 1.0, roughness: 0.6 });
  const sf2 = T.shopfrontTextures(11);
  C.shop2 = std({ map: sf2.map, emissiveMap: sf2.emissiveMap, emissive: 0xffffff, emissiveIntensity: 1.0, roughness: 0.6 });
  return C;
}

export function buildCity(W, M, rng, root, edges) {
  const B = new FloorBuilder(GROUND, root);
  const F = new Frame(B);
  const C = cityMats();
  const city = { blink: [], glows: [], B, mapRoads: [], mapWalks: [], mapBlocks: [], mapPark: [] };
  const rr = (a, b) => a + rng() * (b - a);

  // ---------------------------------------------------------------- ground surfaces
  const plane = (r, mat, y, tile) => B.floorPlane(r, mat, y, tile);
  // the road surface everywhere outside the mall square (also under the scenery)
  const FAR = 1700;
  for (const r of rectMinus(R(-FAR, FAR, -FAR, FAR), [R(-EXT, EXT, -EXT, EXT)])) plane(r, C.road, -0.1, 10);
  // the mall's grounds: car parks; the enclosed light courts are gardens
  for (const r of rectMinus(R(-EXT, EXT, -EXT, EXT), FOOTPRINT)) {
    const cx = (r.minX + r.maxX) / 2, cz = (r.minZ + r.maxZ) / 2;
    plane(r, inCourtyard(cx, cz) ? C.grass : C.lot, 0, inCourtyard(cx, cz) ? 6 : 12);
    if (!inCourtyard(cx, cz)) city.mapWalks.push(r);
  }
  // roads, blocks and the sidewalks between them
  const roads = [], blocks = [], cont = [];
  for (let q = 0; q < 4; q++) {
    roads.push(sideRect(q, CITY.road0, CITY.road1, -CITY.road1, CITY.road1));
    roads.push(sideRect(q, CITY.oroad0, CITY.oroad1, -CITY.oroad1, CITY.oroad1));
    for (const c of CROSS) {
      roads.push(sideRect(q, CITY.road1, CITY.oroad0, c - CROSS_RHW, c + CROSS_RHW));
      cont.push({ q, c });
      roads.push(sideRect(q, CITY.oroad1, FAR, c - CROSS_RHW, c + CROSS_RHW));
    }
    // blocks between the cross streets, and one at each corner
    const cuts = [-CITY.blk0, ...CROSS.flatMap((c) => [c - CROSS_HW, c + CROSS_HW]), CITY.blk0];
    for (let i = 0; i < cuts.length; i += 2) {
      if (cuts[i + 1] - cuts[i] < 5) continue;
      blocks.push({ q, r0: CITY.blk0, r1: CITY.blk1, u0: cuts[i], u1: cuts[i + 1] });
    }
    blocks.push({ q, r0: CITY.blk0, r1: CITY.blk1, u0: CITY.blk0, u1: CITY.blk1, corner: true });
  }
  const blockRects = blocks.map((b) => sideRect(b.q, b.r0, b.r1, b.u0, b.u1));
  city.mapRoads = roads.map((r) => R(Math.max(r.minX, -CITY.block - 6), Math.min(r.maxX, CITY.block + 6), Math.max(r.minZ, -CITY.block - 6), Math.min(r.maxZ, CITY.block + 6)));
  city.mapBlocks = blockRects;
  const S0 = CITY.side0;
  const ring = [R(S0, CITY.lim, -CITY.lim, CITY.lim), R(-CITY.lim, -S0, -CITY.lim, CITY.lim), R(-S0, S0, S0, CITY.lim), R(-S0, S0, -CITY.lim, -S0)];
  const walkBox = (r) => {
    const w = r.maxX - r.minX, d = r.maxZ - r.minZ;
    const g = new THREE.BoxGeometry(w, 0.12, d), uv = g.attributes.uv;
    for (let i = 0; i < uv.count; i++) uv.setXY(i, uv.getX(i) * w / 6, uv.getY(i) * d / 6);
    B.geo(g, C.walk, (r.minX + r.maxX) / 2, -0.06, (r.minZ + r.maxZ) / 2, { cast: false });
  };
  for (const rg of ring) for (const r of rectMinus(rg, [...roads, ...blockRects])) { walkBox(r); city.mapWalks.push(r); }
  // sidewalks of the cross streets beyond the outer street (scenery, behind the roadblocks)
  for (const { q, c } of cont) for (const s of [-1, 1]) walkBox(sideRect(q, CITY.lim, CITY.outer1 + 380, c + s * CROSS_RHW, c + s * CROSS_HW));

  // ---------------------------------------------------------------- road markings
  const paintR = (q, r0, r1, u0, u1, mat = C.line) => {
    const r = sideRect(q, r0, r1, u0, u1);
    B.geo(new THREE.PlaneGeometry(r.maxX - r.minX, r.maxZ - r.minZ), mat, (r.minX + r.maxX) / 2, -0.088, (r.minZ + r.maxZ) / 2, { rx: -Math.PI / 2, cast: false });
  };
  const runs = (u0, u1, skip) => { // [u0,u1] minus the cross street mouths
    const out = []; let a = u0;
    for (const c of CROSS) { const lo = c - skip, hi = c + skip; if (hi < u0 || lo > u1) continue; if (lo > a) out.push([a, lo]); a = Math.max(a, hi); }
    if (a < u1) out.push([a, u1]);
    return out;
  };
  for (let q = 0; q < 4; q++) {
    const mid = (CITY.road0 + CITY.road1) / 2, omid = (CITY.oroad0 + CITY.oroad1) / 2;
    for (const [a, b] of runs(-CITY.road0 + 1, CITY.road0 - 1, CROSS_HW + 1)) {
      for (const d of [-0.16, 0.16]) paintR(q, mid + d - 0.06, mid + d + 0.06, a, b, C.lineY);
      for (const lane of [CITY.road0 + 4.5, CITY.road1 - 4.5]) for (let u = a + 2; u + 3 < b; u += 9) paintR(q, lane - 0.07, lane + 0.07, u, u + 3);
    }
    for (const [a, b] of runs(-CITY.oroad0 + 1, CITY.oroad0 - 1, CROSS_HW + 1)) for (const d of [-0.16, 0.16]) paintR(q, omid + d - 0.06, omid + d + 0.06, a, b, C.lineY);
    for (const c of CROSS) {
      for (let r = CITY.road1 + 7; r + 3 < CITY.oroad0 - 6; r += 9) paintR(q, r, r + 3, c - 0.07, c + 0.07, C.lineY);
      // zebra crossings over the cross street at both ends, and over both ring roads beside it
      for (const [r0, r1] of [[CITY.road1 + 1.2, CITY.road1 + 4.6], [CITY.blk1 + 0.6, CITY.oroad0 - 0.8]]) for (let u = c - CROSS_RHW + 0.8; u < c + CROSS_RHW - 0.5; u += 1.1) paintR(q, r0, r1, u, u + 0.55);
      for (const [r0, r1] of [[CITY.road0, CITY.road1], [CITY.oroad0, CITY.oroad1]]) for (const s of [-1, 1]) {
        const u0 = c + s * (CROSS_RHW + 0.8), u1 = c + s * (CROSS_HW - 0.2);
        for (let r = r0 + 0.6; r < r1 - 0.5; r += 1.1) paintR(q, r, r + 0.55, Math.min(u0, u1), Math.max(u0, u1));
        paintR(q, r0 + 0.3, r1 - 0.3, c + s * (CROSS_HW + 0.6) - 0.15, c + s * (CROSS_HW + 0.6) + 0.15); // stop line
      }
    }
  }

  // ---------------------------------------------------------------- buildings
  const facadePlane = (mat, cx, cy, cz, w, h, ry, u0, v0, su, sv) => {
    const g = new THREE.PlaneGeometry(w, h), uv = g.attributes.uv;
    for (let i = 0; i < uv.count; i++) uv.setXY(i, u0 + uv.getX(i) * su, v0 + uv.getY(i) * sv);
    B.geo(g, mat, cx, cy, cz, { ry, cast: false });
  };
  // a box-shaped building on world rect r, from y0 up to h; shop band at street level if shops
  const building = (r, h, y0 = 0, shops = true, mat = null) => {
    const m = mat || C.facade[Math.floor(rng() * C.facade.length)];
    const shop = rng() < 0.5 ? C.shop : C.shop2;
    const w = r.maxX - r.minX, d = r.maxZ - r.minZ, cx = (r.minX + r.maxX) / 2, cz = (r.minZ + r.maxZ) / 2;
    const fy0 = shops && y0 === 0 ? SHOP_H : y0;
    const vOff = Math.floor(rng() * 8) / 8;
    for (const [fx, fz, len, ry] of [[cx, r.maxZ, w, 0], [cx, r.minZ, w, Math.PI], [r.maxX, cz, d, Math.PI / 2], [r.minX, cz, d, -Math.PI / 2]]) {
      const u0 = Math.floor(rng() * 8) / 8;
      if (h - fy0 > 0.5) facadePlane(m, fx, (fy0 + h) / 2, fz, len, h - fy0, ry, u0, vOff, len / FAC_TILE_W, (h - fy0) / FAC_TILE_H);
      if (shops && y0 === 0) facadePlane(shop, fx, SHOP_H / 2, fz, len, SHOP_H, ry, rng(), 0, len / FAC_TILE_W, 1);
    }
    B.geo(new THREE.PlaneGeometry(w, d), C.roofTop, cx, h, cz, { rx: -Math.PI / 2, cast: false });
    // parapet lip
    for (const [x, z, bw, bd] of [[cx, r.minZ, w, 0.3], [cx, r.maxZ, w, 0.3], [r.minX, cz, 0.3, d], [r.maxX, cz, 0.3, d]]) B.box(x, h + 0.45, z, bw, 0.9, bd, C.roofTop, { collide: false, cast: false });
    return m;
  };
  const roofStuff = (r, h) => {
    const w = r.maxX - r.minX, d = r.maxZ - r.minZ, cx = (r.minX + r.maxX) / 2, cz = (r.minZ + r.maxZ) / 2;
    for (let i = 0; i < Math.min(4, Math.floor(w * d / 300)); i++) {
      B.box(cx + rr(-w / 3, w / 3), h + 1, cz + rr(-d / 3, d / 3), rr(2, 5), 2, rr(2, 4), M.hvac, { collide: false, cast: false });
    }
    if (rng() < 0.25) {
      const t = new THREE.Mesh(new THREE.CylinderGeometry(1.6, 1.6, 3.2, 12), M.wood);
      t.position.set(cx + rr(-w / 4, w / 4), h + 3.4, cz + rr(-d / 4, d / 4)); F.add(t);
      for (const [dx, dz] of [[-1, -1], [1, -1], [-1, 1], [1, 1]]) B.box(t.position.x + dx, h + 0.9, t.position.z + dz, 0.15, 1.8, 0.15, C.pole, { collide: false, cast: false });
    }
    if (h > 70) {
      const m = new THREE.Mesh(new THREE.CylinderGeometry(0.1, 0.25, 14, 6), M.steel); m.position.set(cx, h + 7, cz); F.add(m);
      city.glows.push({ x: cx, y: h + 14.2, z: cz, aviation: true });
    }
  };
  const height = (far = 0) => {
    const r = rng();
    const h = r < 0.62 ? rr(12, 32) : r < 0.9 ? rr(32, 66) : rr(66, 120 + far);
    return SHOP_H + Math.round((h - SHOP_H) / 3.5) * 3.5;
  };
  const split = (r, max, out) => {
    const w = r.maxX - r.minX, d = r.maxZ - r.minZ;
    if (w <= max && d <= max) { out.push(r); return out; }
    const t = rr(0.35, 0.65);
    if (w >= d) { const x = r.minX + w * t; split(R(r.minX, x, r.minZ, r.maxZ), max, out); split(R(x, r.maxX, r.minZ, r.maxZ), max, out); }
    else { const z = r.minZ + d * t; split(R(r.minX, r.maxX, r.minZ, z), max, out); split(R(r.minX, r.maxX, z, r.maxZ), max, out); }
    return out;
  };
  const fillBlock = (r, maxPart, far = 0, shops = true) => {
    for (const p of split(r, maxPart, [])) {
      const h = height(far), w = p.maxX - p.minX, d = p.maxZ - p.minZ;
      if (h > 50 && w > 24 && d > 24) { // podium and a tower set back on it
        const ph = SHOP_H + 3.5 * Math.floor(rr(2, 5));
        building(p, ph, 0, shops);
        const t = R(p.minX + 4, p.maxX - 4, p.minZ + 4, p.maxZ - 4);
        building(t, h, ph, false);
        roofStuff(t, h);
      } else { building(p, h, 0, shops); roofStuff(p, h); }
    }
  };
  // the city blocks: solid to the touch, never climbable
  blocks.forEach((b, i) => { fillBlock(blockRects[i], b.corner ? 40 : 46); const c = bar(B.collider(blockRects[i].minX, blockRects[i].maxX, blockRects[i].minZ, blockRects[i].maxZ, 300, true)); void c; });
  // the outer ring of buildings (gaps where the cross streets leave)
  for (let q = 0; q < 4; q++) {
    const ext = q % 2 === 0 ? CITY.outer1 : CITY.lim;
    const cuts = [-ext, ...CROSS.flatMap((c) => [c - CROSS_HW, c + CROSS_HW]), ext];
    for (let i = 0; i < cuts.length; i += 2) {
      const r = sideRect(q, CITY.lim, CITY.outer1, cuts[i], cuts[i + 1]);
      fillBlock(r, 44, 20);
      bar(B.collider(r.minX, r.maxX, r.minZ, r.maxZ, 300, true));
    }
  }
  // scenery: the rest of the city, out into the fog
  const O = CITY.outer1;
  for (let q = 0; q < 4; q++) for (const [r0, r1] of [[O + 16, O + 110], [O + 130, O + 230], [O + 252, O + 370]]) {
    const ulim = q % 2 === 0 ? r1 : r0 - 16;
    const cuts = [-ulim];
    for (const c of [-760, -620, -470, ...CROSS, 470, 620, 760]) if (Math.abs(c) < ulim - 20) cuts.push(c - CROSS_HW, c + CROSS_HW);
    cuts.push(ulim);
    for (let i = 0; i < cuts.length; i += 2) if (cuts[i + 1] - cuts[i] > 8) fillBlock(sideRect(q, r0, r1, cuts[i], cuts[i + 1]), 50, 60, r0 < O + 120);
  }

  // ---------------------------------------------------------------- the mall's outside
  mallFacade(B, F, C, edges, city);

  // ---------------------------------------------------------------- street furniture
  const lamps = [];
  const lamp = (q, r, u, armDir, led = false) => {
    const p = sp(q, r, u), a = sp(q, armDir[0], armDir[1]); // arm direction in world (rotation of a local vector)
    const ax = a.x, az = a.z, hx = p.x + ax * 2.1, hz = p.z + az * 2.1;
    B.geo(new THREE.CylinderGeometry(0.08, 0.13, 8, 8), C.pole, p.x, 4, p.z, { cast: false });
    B.box(p.x + ax * 1.05, 7.95, p.z + az * 1.05, Math.abs(ax) > 0.5 ? 2.1 : 0.1, 0.1, Math.abs(az) > 0.5 ? 2.1 : 0.1, C.pole, { collide: false, cast: false });
    B.box(hx, 7.9, hz, Math.abs(ax) > 0.5 ? 0.9 : 0.4, 0.18, Math.abs(az) > 0.5 ? 0.9 : 0.4, C.pole, { collide: false, cast: false });
    B.collider(p.x - 0.15, p.x + 0.15, p.z - 0.15, p.z + 0.15, 8, false);
    const broken = rng() < 0.06, dying = !broken && rng() < 0.05;
    B.geo(new THREE.PlaneGeometry(Math.abs(ax) > 0.5 ? 0.8 : 0.32, Math.abs(az) > 0.5 ? 0.8 : 0.32), broken ? C.lensOff : led ? C.lensLed : C.lens, hx, 7.8, hz, { rx: Math.PI / 2, cast: false });
    if (broken) return;
    B.geo(new THREE.PlaneGeometry(13, 13), led ? C.poolLed : C.pool, hx, 0.03, hz, { rx: -Math.PI / 2, cast: false });
    city.glows.push({ x: hx, y: 7.6, z: hz, led });
    W.lightSources.push({ f: GROUND, x: hx, y: GROUND * H + 7.5, z: hz, color: new THREE.Color(led ? 0xdfe8ff : 0xffb060), intensity: led ? 18 : 22, distance: 26, on: true, flicker: dying ? 'dying' : false });
    W.litZones.push({ f: GROUND, x: hx, z: hz, r: 5.5 });
    lamps.push({ x: p.x, z: p.z });
  };
  const tree = (x, z) => {
    B.geo(new THREE.PlaneGeometry(1.6, 1.6), C.grate, x, 0.012, z, { rx: -Math.PI / 2, cast: false });
    const t = new THREE.Mesh(new THREE.CylinderGeometry(0.14, 0.2, 4, 6), M.trunk); t.position.set(x, 2, z); t.castShadow = true; F.add(t);
    for (let i = 0; i < 3; i++) {
      const c = new THREE.Mesh(new THREE.IcosahedronGeometry(rr(1.3, 1.9), 1), M.plant);
      c.position.set(x + rr(-0.9, 0.9), rr(4.3, 5.6), z + rr(-0.9, 0.9)); c.castShadow = true; F.add(c);
    }
    B.collider(x - 0.25, x + 0.25, z - 0.25, z + 0.25, 4, false);
  };
  const hydrant = (x, z) => {
    B.geo(new THREE.CylinderGeometry(0.15, 0.18, 0.7, 8), C.hydrant, x, 0.35, z, { cast: false });
    B.geo(new THREE.SphereGeometry(0.16, 8, 6), C.hydrant, x, 0.72, z, { cast: false });
    B.collider(x - 0.22, x + 0.22, z - 0.22, z + 0.22, 0.85, 'low');
  };
  const bin = (x, z) => { B.box(x, 0.5, z, 0.6, 1, 0.6, M.bin, { opaque: 'low', cast: false }); };
  const mailbox = (x, z) => { B.box(x, 0.6, z, 0.55, 1.2, 0.55, C.mailbox, { opaque: 'low', cast: false }); B.box(x, 1.25, z, 0.6, 0.12, 0.6, C.mailbox, { collide: false, cast: false }); };
  const signal = (q, r, u) => {
    const p = sp(q, r, u);
    B.geo(new THREE.CylinderGeometry(0.08, 0.1, 3.4, 8), C.pole, p.x, 1.7, p.z, { cast: false });
    B.box(p.x, 3.9, p.z, 0.36, 1.05, 0.36, C.sigBox, { collide: false, cast: false });
    for (const [dx, dz, ry] of [[0.185, 0, Math.PI / 2], [-0.185, 0, -Math.PI / 2], [0, 0.185, 0], [0, -0.185, Math.PI]]) {
      for (const [y, mat] of [[4.25, C.sigRed], [3.9, C.amber], [3.55, C.sigGreen]]) {
        B.geo(new THREE.CircleGeometry(0.11, 12), mat, p.x + dx, y, p.z + dz, { ry, cast: false });
      }
    }
    B.collider(p.x - 0.15, p.x + 0.15, p.z - 0.15, p.z + 0.15, 4.4, false);
    city.glows.push({ x: p.x, y: 3.9, z: p.z, amber: true });
  };
  for (let q = 0; q < 4; q++) {
    const carRy = q % 2, crossRy = 1 - carRy, inward = [-1, 0], outward = [1, 0];
    // boulevard: lamps on both sidewalks, trees, cars along both curbs
    for (let u = -CITY.road0 + 12; u <= CITY.road0 - 12; u += 30) {
      if (!nearCross(u, CROSS_HW + 3)) lamp(q, CITY.road1 + 0.6, u, inward);
      if (!nearCross(u, CROSS_HW + 3) && Math.abs(u) > 40) lamp(q, CITY.road0 - 0.6, u, outward);
    }
    for (let u = -CITY.road0 + 27; u <= CITY.road0 - 12; u += 30) {
      if (nearCross(u, CROSS_HW + 4)) continue;
      tree(sp(q, CITY.blk0 - 1.8, u).x, sp(q, CITY.blk0 - 1.8, u).z);
      if (Math.abs(u) > 40) { const p = sp(q, CITY.side0 + 2.6, u); tree(p.x, p.z); }
    }
    for (let u = -CITY.road0 + 6; u <= CITY.road0 - 6; u += 6.4) {
      if (nearCross(u, CROSS_HW + 5)) continue;
      if (q === 2 && u > 26 && u < 50) continue; // bus stop
      if (rng() < 0.42) { const p = sp(q, CITY.road1 - 1.25, u); car(B, p.x, p.z, carRy, M, rng); }
      if (Math.abs(u) > 44 && rng() < 0.22) { const p = sp(q, CITY.road0 + 1.25, u); car(B, p.x, p.z, carRy, M, rng); }
    }
    // the outer street
    for (let u = -CITY.oroad0 + 14; u <= CITY.oroad0 - 14; u += 32) {
      if (nearCross(u, CROSS_HW + 3)) continue;
      lamp(q, CITY.oroad0 - 0.6, u, outward, true);
      lamp(q, CITY.oroad1 + 0.6, u + 16, inward, true);
    }
    for (let u = -CITY.oroad0 + 6; u <= CITY.oroad0 - 6; u += 6.4) {
      if (nearCross(u, CROSS_HW + 5)) continue;
      if (rng() < 0.35) { const p = sp(q, CITY.oroad0 + 1.25, u); car(B, p.x, p.z, carRy, M, rng); }
      if (rng() < 0.35) { const p = sp(q, CITY.oroad1 - 1.25, u); car(B, p.x, p.z, carRy, M, rng); }
    }
    // cross streets
    for (const c of CROSS) {
      for (let r = CITY.blk0 + 10; r < CITY.blk1 - 4; r += 26) {
        lamp(q, r, c - CROSS_RHW - 0.6, [0, 1], true);
        lamp(q, r + 13, c + CROSS_RHW + 0.6, [0, -1], true);
      }
      for (let r = CITY.blk0 + 4; r < CITY.blk1 - 4; r += 6.4) for (const s of [-1, 1]) {
        if (rng() < 0.3) { const p = sp(q, r, c + s * (CROSS_RHW - 1.25)); car(B, p.x, p.z, crossRy, M, rng); }
      }
      // signals at the junctions with both ring roads
      for (const s of [-1, 1]) {
        signal(q, CITY.road1 + 0.7, c + s * (CROSS_RHW + 0.6));
        signal(q, CITY.blk1 + 0.5, c + s * (CROSS_RHW + 0.6));
      }
      if (Math.abs(c) > 10) signal(q, CITY.road0 - 0.7, c);
      { const p = sp(q, CITY.road1 + 2.2, c + CROSS_HW + 2); hydrant(p.x, p.z); }
      { const p = sp(q, CITY.blk1 + 2.5, c - CROSS_HW - 2.5); mailbox(p.x, p.z); }
      { const p = sp(q, CITY.road1 + 4.2, c - CROSS_HW - 4); bin(p.x, p.z); }
      roadblock(B, F, C, M, q, c, city, rng);
    }
    // a few benches along the boulevard
    for (let u = -CITY.road0 + 30; u <= CITY.road0 - 30; u += 57) {
      if (nearCross(u, CROSS_HW + 4)) continue;
      const p = sp(q, CITY.blk0 - 0.9, u + 7);
      bench(F, p.x, p.z, M, q % 2 === 1);
    }
  }
  // the bus stop opposite the main entrance (West side), with a bus that never left
  {
    const q = 2, u0 = 38, p = sp(q, CITY.road1 - 1.5, u0);
    B.box(p.x, 1.9, p.z, 12, 3.0, 2.55, C.bus, { opaque: true, cast: false });
    B.box(p.x, 2.2, p.z, 11.4, 1.0, 2.6, M.carGlass, { collide: false, cast: false });
    for (const dx of [-3.8, 3.8]) for (const dz of [-1.15, 1.15]) {
      const w = new THREE.Mesh(new THREE.CylinderGeometry(0.5, 0.5, 0.3, 10), M.tyre); w.rotation.x = Math.PI / 2; w.position.set(p.x + dx, 0.5, p.z + dz); F.add(w);
    }
    plainSign(F, p.x - 5.9, 3.1, p.z, -Math.PI / 2, '42  CENTRAL', '#ffb030', 2.1, 0.32);
    const s = sp(q, CITY.blk0 - 3, u0 + 1);
    B.box(s.x, 2.5, s.z, 0.12, 0.1, 5, M.frame, { collide: false, cast: false });
    B.box(s.x + 0.9, 1.25, s.z, 0.05, 2.4, 4.6, C.shelter, { collide: false, cast: false });
    B.box(s.x, 2.55, s.z, 2.0, 0.08, 5.2, M.frame, { collide: false, cast: false });
    B.box(s.x + 0.85, 1.3, s.z - 2.2, 0.15, 2.0, 1.2, C.ad, { collide: false, cast: false });
    B.collider(s.x + 0.8, s.x + 1.0, s.z - 2.6, s.z + 2.6, 2.6, false);
    bench(F, s.x + 0.35, s.z + 0.6, M, false);
    W.lightSources.push({ f: GROUND, x: s.x + 0.4, y: GROUND * H + 1.4, z: s.z - 2.2, color: new THREE.Color(0xcfe0ff), intensity: 5, distance: 7, on: true });
  }

  // ---------------------------------------------------------------- the mall's car parks, the park
  carParks(W, B, F, C, M, rng, city);
  park(W, B, F, C, M, rng, city);

  // light glows (lamps, signals, aviation lights) as one cloud of sprites
  glowPoints(B, city);
  city.blink.push({ mat: C.amber, on: 0xffa020, off: 0x1a0c02, period: 1.2, duty: 0.5 });
  city.blink.push({ mat: C.barRed, on: 0xff2020, off: 0x1a0202, period: 0.7, duty: 0.5 });
  city.blink.push({ mat: C.barBlue, on: 0x2050ff, off: 0x02041a, period: 0.7, duty: 0.5, phase: 0.35 });
  B.finish();
  W.floors[GROUND].colliders.push(...B.colliders);
  return city;
}

// ------------------------------------------------------------------------------------------------
function glowPoints(B, city) {
  const groups = [
    ['warm', (g) => !g.led && !g.amber && !g.aviation, 0xffc080, 2.6, 0.75],
    ['led', (g) => g.led, 0xd8e4ff, 2.4, 0.7],
    ['amber', (g) => g.amber, 0xffa020, 1.4, 0.9],
    ['aviation', (g) => g.aviation, 0xff2020, 6, 1.0],
  ];
  for (const [name, test, color, size, op] of groups) {
    const list = city.glows.filter(test);
    if (!list.length) continue;
    const pos = new Float32Array(list.length * 3);
    list.forEach((g, i) => { pos[i * 3] = g.x; pos[i * 3 + 1] = g.y; pos[i * 3 + 2] = g.z; });
    const geo = new THREE.BufferGeometry(); geo.setAttribute('position', new THREE.BufferAttribute(pos, 3));
    const mat = new THREE.PointsMaterial({ size, color, map: T.glowTexture(), transparent: true, opacity: op, depthWrite: false, blending: THREE.AdditiveBlending, sizeAttenuation: true });
    const pts = new THREE.Points(geo, mat);
    B.add(pts);
    if (name === 'amber') city.blink.push({ mat, on: op, off: 0.05, period: 1.2, duty: 0.5, opacity: true });
    if (name === 'aviation') city.blink.push({ mat, on: 1, off: 0, period: 2.4, duty: 0.25, opacity: true });
  }
}

// The outside of the mall: stone cladding over solid walls, dark spandrel bands across the glass
// curtain walls at every slab, the main entrance canopy, and the name over each court.
function mallFacade(B, F, C, edges, city) {
  const TOPY = (ROOF - GROUND) * H + 1.1; // parapet top above street level
  for (const s of edges) {
    const len = s.b - s.a, mid = (s.a + s.b) / 2;
    const pos = (along, off) => (s.axis === 'x' ? [along, s.at + off * s.inside] : [s.at + off * s.inside, along]);
    const slab = (a, b, y0, y1, mat) => {
      if (b - a < 0.05 || y1 - y0 < 0.02) return;
      const l = b - a, [x, z] = pos((a + b) / 2, -0.45);
      B.box(x, (y0 + y1) / 2, z, s.axis === 'x' ? l : 0.3, y1 - y0, s.axis === 'x' ? 0.3 : l, mat, { collide: false, cast: false });
    };
    const a = s.a - 0.6, b = s.b + 0.6;
    if (!isCurtain(s)) {
      slab(a, b, -0.1, TOPY, C.mallSkin);
      // a dark band at every slab and a pilaster every 12 m, so the long blank walls read as a building
      const band = (u0, u1, y0, y1) => { const [x, z] = pos((u0 + u1) / 2, -0.66); B.box(x, (y0 + y1) / 2, z, s.axis === 'x' ? u1 - u0 : 0.12, y1 - y0, s.axis === 'x' ? 0.12 : u1 - u0, C.spandrel, { collide: false, cast: false }); };
      for (let f = GROUND + 1; f <= ROOF; f++) band(a, b, (f - GROUND) * H - 0.35, (f - GROUND) * H + 0.25);
      band(a, b, TOPY - 0.5, TOPY);
      if (len > 14) for (let u = Math.ceil((s.a + 3) / 12) * 12; u < s.b - 3; u += 12) {
        const [x, z] = pos(u, -0.75);
        B.box(x, TOPY / 2, z, s.axis === 'x' ? 0.8 : 0.3, TOPY, s.axis === 'x' ? 0.3 : 0.8, C.mallSkin, { collide: false, cast: false });
      }
      continue;
    }
    const main = s.axis === 'z' && s.at === -EXT; // West Court: the main entrance
    for (let f = GROUND; f <= TOP; f++) {
      const lf = (f - GROUND) * H;
      slab(a, b, lf + CEIL - 0.4, f === TOP ? TOPY : lf + H + 0.5, C.spandrel);
    }
    if (main) {
      slab(a, -8, -0.1, CEIL - 0.4, C.mallSkin); slab(8, b, -0.1, CEIL - 0.4, C.mallSkin);
      const [x, z] = pos(0, -0.62);
      B.box(x, 2.6, z, 0.06, 5.2, 16, M_SHUTTER(), { collide: false, cast: false });
    } else {
      // street-level plinth under the glass, broken by the exit doors
      let u0 = a;
      for (const e of exitsOn(s)) { const u = s.axis === 'x' ? e.x : e.z; slab(u0, u - e.w / 2 - 0.1, -0.1, 0.5, C.spandrel); u0 = u + e.w / 2 + 0.1; }
      slab(u0, b, -0.1, 0.5, C.spandrel);
    }
    // vertical mullions on the outside
    const gaps = exitsOn(s);
    for (let u = s.a + 2; u < s.b - 1; u += 4) {
      const inGap = gaps.some((e) => Math.abs(u - (s.axis === 'x' ? e.x : e.z)) < e.w / 2 + 0.3) || (main && Math.abs(u) < 8.5);
      const [x, z] = pos(u, -0.4);
      B.box(x, inGap ? (CEIL + TOPY) / 2 : TOPY / 2, z, 0.14, inGap ? TOPY - CEIL : TOPY + 0.1, 0.14, C.spandrel, { collide: false, cast: false });
    }
    // the mall's name on the parapet over each court
    if (Math.abs(s.at) === EXT && len >= 50) {
      const [x, z] = pos(mid, -1.0);
      const ry = s.axis === 'x' ? (s.inside > 0 ? Math.PI : 0) : (s.inside > 0 ? -Math.PI / 2 : Math.PI / 2);
      plainSign(F, x, TOPY + 3.4, z, ry, 'HALVORSEN GALLERIA', '#ffe2b0', 36, 5.1);
      const [bx, bz] = pos(mid, -0.85);
      B.box(bx, TOPY + 3.4, bz, s.axis === 'x' ? 37 : 0.25, 5.6, s.axis === 'x' ? 0.25 : 37, C.spandrel, { collide: false, cast: false });
      for (const d of [-14, 0, 14]) { const [px, pz] = pos(mid + d, -0.6); B.box(px, TOPY + 0.6, pz, 0.3, 1.4, 0.3, C.spandrel, { collide: false, cast: false }); }
    }
  }
  // main entrance canopy (West Court)
  const cx = -EXT - 3.6;
  B.box(cx, 5.9, 0, 6.6, 0.45, 26, C.spandrel, { collide: false, cast: false });
  for (const z of [-12, 12]) { B.box(cx - 2.8, 2.85, z, 0.4, 5.7, 0.4, C.spandrel, { cast: false }); }
  plainSign(F, cx - 3.31, 5.9, 0, -Math.PI / 2, 'MAIN ENTRANCE', '#cfe6ff', 9, 0.45 * 1.0);
  void city;
}
let _shutter = null;
function M_SHUTTER() {
  if (!_shutter) _shutter = new THREE.MeshStandardMaterial({ map: T.shutterTexture(), metalness: 0.55, roughness: 0.45 });
  return _shutter;
}

// Police roadblock across cross street c of side q, where it leaves the district: concrete
// barriers, a fence, flashing lamps and an empty patrol car with its light bar going.
function roadblock(B, F, C, M, q, c, city, rng) {
  const r = CITY.block;
  for (let u = c - CROSS_HW + 1.5; u <= c + CROSS_HW - 1.4; u += 3.05) {
    const p = sp(q, r, u), along = q % 2 === 0; // barrier length runs along u
    const [w, d] = along ? [0.6, 3] : [3, 0.6];
    B.box(p.x, 0.25, p.z, w + 0.2, 0.5, d, C.jersey, { collide: false, cast: false });
    B.box(p.x, 0.65, p.z, w * 0.5, 0.4, d, C.jersey, { collide: false, cast: false });
    B.box(p.x, 0.58, p.z, along ? w + 0.21 : d - 0.1, 0.12, along ? d - 0.1 : w + 0.21, C.stripe, { collide: false, cast: false });
    city.glows.push({ x: p.x, y: 1.05, z: p.z, amber: true });
    B.box(p.x, 0.95, p.z, 0.16, 0.16, 0.16, C.amber, { collide: false, cast: false });
  }
  // chain-link fence behind
  const f0 = sideRect(q, r + 1.4, r + 1.45, c - CROSS_HW, c + CROSS_HW);
  B.box((f0.minX + f0.maxX) / 2, 1.3, (f0.minZ + f0.maxZ) / 2, f0.maxX - f0.minX, 2.6, f0.maxZ - f0.minZ, C.fence, { collide: false, cast: false });
  for (let u = c - CROSS_HW; u <= c + CROSS_HW + 0.01; u += 3.67) { const p = sp(q, r + 1.42, u); B.box(p.x, 1.35, p.z, 0.08, 2.7, 0.08, C.pole, { collide: false, cast: false }); }
  const sg = sp(q, r - 0.4, c);
  plainSign(F, sg.x, 1.9, sg.z, OUT_RY[q] + Math.PI, 'POLICE LINE · ROAD CLOSED', '#ffd040', 5.2, 0.75);
  // never crossable: a barrier from the kerbs up
  const rb = sideRect(q, r - 0.5, r + 1.6, c - CROSS_HW - 1, c + CROSS_HW + 1);
  bar(B.collider(rb.minX, rb.maxX, rb.minZ, rb.maxZ, 4, false));
  // the patrol car beyond the fence
  const pc = sp(q, r + 7, c + rr(rng, -3, 3));
  const Fp = new Frame(B, pc.x, pc.z, q % 2 === 0 ? 1 : 0);
  Fp.box(0, 0.62, 0, 1.85, 0.7, 4.6, C.policeWhite, { collide: false, cast: false });
  Fp.box(0, 0.98, 1.7, 1.86, 0.03, 1.2, C.police, { collide: false, cast: false });
  Fp.box(0, 1.2, -0.2, 1.65, 0.55, 2.4, M.carGlass, { collide: false, cast: false });
  Fp.box(-0.35, 1.53, -0.2, 0.62, 0.12, 0.3, C.barRed, { collide: false, cast: false });
  Fp.box(0.35, 1.53, -0.2, 0.62, 0.12, 0.3, C.barBlue, { collide: false, cast: false });
  const lp = Fp.pt(0, -0.2);
  city.police = city.police || [];
  city.police.push({ x: lp.x, z: lp.z });
}
const rr = (rng, a, b) => a + rng() * (b - a);

// The mall's surface car parks between the wings: bays in double rows, a few cars left overnight,
// light masts (off: they run on the mall's power), trees along the boulevard.
function carParks(W, B, F, C, M, rng, city) {
  const ok = (x, z) => outdoors(x, z) && Math.max(Math.abs(x), Math.abs(z)) < EXT - 7;
  const clear = (x, z, hw, hd) => ok(x - hw, z - hd) && ok(x + hw, z - hd) && ok(x - hw, z + hd) && ok(x + hw, z + hd) && ok(x, z)
    && ok(x - hw - 2, z) && ok(x + hw + 2, z) && ok(x, z - hd - 2) && ok(x, z + hd + 2);
  for (let q = 0; q < 4; q++) {
    // this side's wedge only (so the four lattices never overlap)
    const mine = (r, u) => r >= Math.abs(u);
    for (let base = EXT - 12; base > 60; base -= 18) {
      for (const rowR of [base, base - 5.2]) {
        for (let u = -EXT + 4; u <= EXT - 4; u += 2.7) {
          if (!mine(rowR, u)) continue;
          const p = sp(q, rowR, u), alongX = q % 2 === 1;
          const [hw, hd] = alongX ? [1.35, 2.5] : [2.5, 1.35];
          if (!clear(p.x, p.z, hw, hd)) continue;
          // the bay's side line
          const l = sp(q, rowR, u - 1.35);
          B.geo(new THREE.PlaneGeometry(alongX ? 0.1 : 5, alongX ? 5 : 0.1), C.line, l.x, 0.008, l.z, { rx: -Math.PI / 2, cast: false });
          if (rng() < 0.12) car(B, p.x, p.z, alongX ? 0 : 1, M, rng);
        }
      }
      // light masts down the middle of each double row
      for (let u = -EXT + 20; u <= EXT - 20; u += 32) {
        const rM = base - 2.6;
        if (!mine(rM, u)) continue;
        const p = sp(q, rM, u);
        if (!clear(p.x, p.z, 1.5, 1.5)) continue;
        B.geo(new THREE.CylinderGeometry(0.12, 0.18, 10, 8), C.pole, p.x, 5, p.z, { cast: false });
        B.box(p.x, 10.1, p.z, 2.4, 0.25, 0.5, C.pole, { collide: false, cast: false });
        B.box(p.x, 9.97, p.z, 2.2, 0.02, 0.4, M.fixtures[GROUND], { collide: false, cast: false });
        B.box(p.x, 0.3, p.z, 0.7, 0.6, 0.7, M.concrete, { collide: false, cast: false });
        B.collider(p.x - 0.35, p.x + 0.35, p.z - 0.35, p.z + 0.35, 10, false);
        W.lightSources.push({ f: GROUND, x: p.x, y: GROUND * H + 9.8, z: p.z, color: new THREE.Color(0xf4f0e8), intensity: 30, distance: 30, on: false, power: true });
      }
    }
    // trees between the car parks and the boulevard sidewalk
    for (let u = -EXT + 9; u <= EXT - 9; u += 16) {
      const p = sp(q, EXT - 3, u);
      if (!mine(EXT - 3, u) || !ok(p.x, p.z) || !outdoors(p.x + 3, p.z + 3) || !outdoors(p.x - 3, p.z - 3)) continue;
      const t = new THREE.Mesh(new THREE.CylinderGeometry(0.14, 0.2, 4, 6), M.trunk); t.position.set(p.x, 2, p.z); t.castShadow = true; F.add(t);
      for (let i = 0; i < 3; i++) { const c = new THREE.Mesh(new THREE.IcosahedronGeometry(1.4 + rng() * 0.5, 1), M.plant); c.position.set(p.x + (rng() - 0.5) * 1.6, 4.4 + rng(), p.z + (rng() - 0.5) * 1.6); c.castShadow = true; F.add(c); }
      B.geo(new THREE.CylinderGeometry(1.3, 1.3, 0.3, 12), M.planter, p.x, 0.15, p.z, { cast: false });
      B.collider(p.x - 0.3, p.x + 0.3, p.z - 0.3, p.z + 0.3, 4, false);
    }
  }
  // the enclosed light courts between the gallery rings: gardens seen through the glass
  for (let x = -EXT + 3; x < EXT; x += 9) for (let z = -EXT + 3; z < EXT; z += 9) {
    if (!inCourtyard(x, z) || !inCourtyard(x + 4, z + 4) || !inCourtyard(x - 4, z - 4) || rng() < 0.55) continue;
    const t = new THREE.Mesh(new THREE.CylinderGeometry(0.14, 0.2, 4, 6), M.trunk); t.position.set(x, 2, z); t.castShadow = true; F.add(t);
    const c = new THREE.Mesh(new THREE.IcosahedronGeometry(1.6 + rng() * 0.6, 1), M.plant); c.position.set(x, 4.8, z); c.castShadow = true; F.add(c);
  }
  void city; void GROUNDS;
}

// The park between the mall and the city: lawns and groves, two promenades round the mall joined
// by paths that line up with the cross streets (and the courts' exits), lamps along the paths,
// ponds, a bandstand, a monument on each side, and a fountain on the main entrance's axis.
function park(W, B, F, C, M, rng, city) {
  const r0 = EXT, r1 = CITY.side0;
  const A0 = EXT + 2, A1 = EXT + 8, B0 = r1 - 12, B1 = r1 - 6; // the two promenades
  const PATH_HW = 2.5;
  const mid = (A1 + B0) / 2, MID_HW = 2; // a third, narrower ring path through the middle of the park
  const POND = [mid - 11, mid + 11, -95, -57]; // r0, r1, u0, u1
  // lawns
  const lawn = [R(r0, r1, -r1, r1), R(-r1, -r0, -r1, r1), R(-r0, r0, r0, r1), R(-r0, r0, -r1, -r0)];
  for (const r of lawn) { B.floorPlane(r, C.grass, 0, 6); city.mapPark.push(r); }
  const pathPlane = (r, y) => { B.floorPlane(r, C.walk, y, 6); city.mapWalks.push(r); };
  const feats = []; // things the trees keep clear of: {q, r, u, rad}
  for (let q = 0; q < 4; q++) {
    const wide = q % 2 === 0;
    pathPlane(sideRect(q, A0, A1, wide ? -A1 : -A0, wide ? A1 : A0), 0.012);
    pathPlane(sideRect(q, B0, B1, wide ? -B1 : -B0, wide ? B1 : B0), 0.012);
    for (const c of CROSS) pathPlane(sideRect(q, A1, B0, c - PATH_HW, c + PATH_HW), 0.015);
    // the middle ring stops at the pond, which gets a paved lakeside walk instead
    const me = wide ? mid + MID_HW : mid - MID_HW;
    pathPlane(sideRect(q, mid - MID_HW, mid + MID_HW, -me, POND[2] - 2), 0.013);
    pathPlane(sideRect(q, mid - MID_HW, mid + MID_HW, POND[3] + 2, me), 0.013);
    pathPlane(sideRect(q, POND[0] - 3, POND[1] + 3, POND[2] - 3, POND[3] + 3), 0.011);
  }
  const onPath = (q, r, u, pad) => (r > A0 - pad && r < A1 + pad) || (r > B0 - pad && r < B1 + pad) || (r > mid - MID_HW - pad && r < mid + MID_HW + pad) || CROSS.some((c) => Math.abs(u - c) < PATH_HW + pad);
  // park lamps: short posts with a glowing globe
  const lampAt = (x, z) => {
    B.geo(new THREE.CylinderGeometry(0.06, 0.09, 3.6, 8), C.pole, x, 1.8, z, { cast: false });
    B.collider(x - 0.12, x + 0.12, z - 0.12, z + 0.12, 3.6, false);
    if (rng() < 0.04) { B.geo(new THREE.SphereGeometry(0.28, 10, 8), C.lensOff, x, 3.85, z, { cast: false }); return; }
    B.geo(new THREE.SphereGeometry(0.28, 10, 8), C.globe, x, 3.85, z, { cast: false });
    B.geo(new THREE.PlaneGeometry(17, 17), C.parkPool, x, 0.03, z, { rx: -Math.PI / 2, cast: false });
    city.glows.push({ x, y: 3.85, z });
    W.lightSources.push({ f: GROUND, x, y: GROUND * H + 3.7, z, color: new THREE.Color(0xffc890), intensity: 13, distance: 20, on: true, flicker: rng() < 0.04 ? 'dying' : false });
    W.litZones.push({ f: GROUND, x, z, r: 4.5 });
  };
  const lampQ = (q, r, u) => { const p = sp(q, r, u); lampAt(p.x, p.z); };
  for (let q = 0; q < 4; q++) {
    // promenades: a lamp every 14 m, alternating between the two edges
    for (const [ra, rb, ext] of [[A0 - 0.5, A1 + 0.5, A1], [B0 - 0.5, B1 + 0.5, B1]]) {
      let k = 0;
      for (let u = -ext + 7; u <= ext - 7; u += 14) {
        if (CROSS.some((c) => Math.abs(u - c) < 5)) continue;
        lampQ(q, k++ % 2 ? ra : rb, u);
      }
    }
    // the radial paths: every 12 m, alternating sides
    for (const c of CROSS) { let k = 0; for (let r = A1 + 8; r < B0 - 4; r += 12) { if (Math.abs(r - mid) < 6) continue; lampQ(q, r, c + (k++ % 2 ? -1 : 1) * (PATH_HW + 0.5)); } }
    // the middle ring: every 16 m, alternating sides, clear of the crossings and the features
    {
      const me = q % 2 === 0 ? mid + MID_HW : mid - MID_HW;
      let k = 0;
      for (let u = -me + 6; u <= me - 6; u += 16) {
        if (CROSS.some((c) => Math.abs(u - c) < 5) || (u > POND[2] - 4 && u < POND[3] + 4) || Math.abs(u - 76) < 10 || Math.abs(u) < 17) continue;
        lampQ(q, mid + (k++ % 2 ? -1 : 1) * (MID_HW + 0.5), u);
      }
    }
    // lamps out on the lawns, halfway between the ring paths, so the groves aren't pitch black
    for (const rl of [(A1 + mid) / 2, (mid + B0) / 2]) {
      let k = 0;
      for (let u = -rl + 10; u <= rl - 10; u += 20) {
        const ru = rl + (k++ % 2 ? -4 : 4);
        if (onPath(q, ru, u, 2) || feats.some((f) => f.q === q && Math.hypot(ru - f.r, u - f.u) < f.rad + 2)) continue;
        lampQ(q, ru, u); feats.push({ q, r: ru, u, rad: 2.5 });
      }
    }
    // round the pond, the bandstand and the monument
    for (const [r, u] of [[POND[0] - 1.8, POND[2] - 1.8], [POND[0] - 1.8, POND[3] + 1.8], [POND[1] + 1.8, POND[2] - 1.8], [POND[1] + 1.8, POND[3] + 1.8], [POND[0] - 1.8, (POND[2] + POND[3]) / 2], [POND[1] + 1.8, (POND[2] + POND[3]) / 2]]) lampQ(q, r, u);
    for (const a of [Math.PI / 2 + 0.5, -Math.PI / 2 - 0.5, Math.PI / 2 - 0.5, -Math.PI / 2 + 0.5]) lampQ(q, mid + Math.cos(a) * 7.5, 76 + Math.sin(a) * 7.5);
    for (let i = 0; i < 4; i++) { const a = (i / 4) * Math.PI * 2 + Math.PI / 4; lampQ(q, mid + Math.cos(a) * 13.5, Math.sin(a) * 13.5); }
    // benches along the promenades, facing the path
    for (const [rb, ext] of [[A1 + 1.2, A1], [B0 - 1.2, B1]]) for (let u = -ext + 30; u <= ext - 30; u += 41) {
      if (CROSS.some((c) => Math.abs(u - c) < 8)) continue;
      const p = sp(q, rb, u); bench(F, p.x, p.z, M, q % 2 === 1);
    }
    // a hedge between the park and the boulevard, with gaps at the paths
    for (let u = -CITY.side0 + 6; u < CITY.side0 - 6; u += 12) {
      if (CROSS.some((c) => Math.abs(u + 6 - c) < 8) || Math.abs(u) > (q % 2 === 0 ? r1 : r1 - 4)) continue;
      const h = sideRect(q, r1 - 3.6, r1 - 2.2, u + 0.5, u + 11.5);
      B.box((h.minX + h.maxX) / 2, 0.55, (h.minZ + h.maxZ) / 2, h.maxX - h.minX, 1.1, h.maxZ - h.minZ, C.hedge, { opaque: 'low', cast: false });
    }
    // a pond
    {
      const pr = sideRect(q, POND[0], POND[1], POND[2], POND[3]), w = pr.maxX - pr.minX, d = pr.maxZ - pr.minZ, cx = (pr.minX + pr.maxX) / 2, cz = (pr.minZ + pr.maxZ) / 2;
      B.geo(new THREE.PlaneGeometry(w - 1, d - 1), M.water, cx, 0.05, cz, { rx: -Math.PI / 2, cast: false });
      for (const [x, z, bw, bd] of [[cx, pr.minZ, w, 0.8], [cx, pr.maxZ, w, 0.8], [pr.minX, cz, 0.8, d], [pr.maxX, cz, 0.8, d]]) B.box(x, 0.22, z, bw, 0.44, bd, C.stone, { collide: false, cast: false });
      bar(B.collider(pr.minX - 0.4, pr.maxX + 0.4, pr.minZ - 0.4, pr.maxZ + 0.4, 0.45, false));
      feats.push({ q, r: mid, u: -76, rad: 26 });
    }
    // a bandstand
    {
      const p = sp(q, mid, 76);
      const deck = B.collider(p.x - 4.6, p.x + 4.6, p.z - 4.6, p.z + 4.6, 0.36, false); deck.walk = true;
      B.geo(new THREE.CylinderGeometry(5.2, 5.4, 0.36, 8), C.stone, p.x, 0.18, p.z, { cast: false });
      for (let i = 0; i < 8; i++) {
        const a = (i / 8) * Math.PI * 2 + Math.PI / 8, x = p.x + Math.cos(a) * 4.6, z = p.z + Math.sin(a) * 4.6;
        if (i === 0 || i === 4) continue; // ways in
        B.geo(new THREE.CylinderGeometry(0.12, 0.12, 3.3, 8), M.frame, x, 2.0, z, { cast: false });
        B.collider(x - 0.15, x + 0.15, z - 0.15, z + 0.15, 3.5, false);
      }
      B.geo(new THREE.ConeGeometry(6.4, 2.2, 8), C.bronze, p.x, 4.75, p.z, { cast: false });
      feats.push({ q, r: mid, u: 76, rad: 12 });
    }
    // the monument (or, on the main entrance's side, a fountain) where the middle path crosses
    {
      const p = sp(q, mid, 0);
      B.geo(new THREE.CircleGeometry(15, 40), C.walk, p.x, 0.018, p.z, { rx: -Math.PI / 2, cast: false });
      if (q === 2) {
        B.geo(new THREE.CylinderGeometry(8.5, 8.8, 0.55, 40), C.stone, p.x, 0.27, p.z, { cast: false });
        B.geo(new THREE.CircleGeometry(8.0, 40), M.water, p.x, 0.5, p.z, { rx: -Math.PI / 2, cast: false });
        B.geo(new THREE.CylinderGeometry(1.0, 1.4, 2.2, 16), C.stone, p.x, 1.1, p.z, { cast: false });
        B.geo(new THREE.CylinderGeometry(2.4, 0.6, 0.4, 24), C.stone, p.x, 2.3, p.z, { cast: false });
        bar(B.collider(p.x - 6.5, p.x + 6.5, p.z - 6.5, p.z + 6.5, 0.6, false));
      } else {
        B.box(p.x, 0.6, p.z, 3.4, 1.2, 3.4, C.stone, { cast: false });
        const ob = new THREE.Mesh(new THREE.CylinderGeometry(0.45, 1.1, 13, 4), C.stone); ob.rotation.y = Math.PI / 4; ob.position.set(p.x, 7.7, p.z); F.add(ob);
        B.collider(p.x - 1.7, p.x + 1.7, p.z - 1.7, p.z + 1.7, 14, true);
      }
      for (let i = 0; i < 4; i++) { const a = (i / 4) * Math.PI * 2 + Math.PI / 4; bench(F, p.x + Math.cos(a) * 11, p.z + Math.sin(a) * 11, M, Math.abs(Math.cos(a + Math.PI / 4)) < 0.5); }
      feats.push({ q, r: mid, u: 0, rad: 17 });
    }
  }
  // groves and meadows: tree density follows a slow wave over the park
  const leaf = [M.plant, C.leaf2];
  const blob = new THREE.IcosahedronGeometry(1, 0);
  for (let q = 0; q < 4; q++) for (let r = A1 + 4; r < B0 - 3; r += 7) for (let u = -r1 + 4; u < r1 - 4; u += 7) {
    if (Math.abs(u) > r) continue; // this side's wedge only
    const ru = r + (rng() - 0.5) * 5, uu = u + (rng() - 0.5) * 5;
    if (onPath(q, ru, uu, 3.2) || feats.some((f) => f.q === q && Math.hypot(ru - f.r, uu - f.u) < f.rad)) continue;
    const p = sp(q, ru, uu);
    const dens = 0.5 + 0.5 * Math.sin(p.x * 0.029 + 1.3) * Math.cos(p.z * 0.023 - 0.7);
    if (rng() > Math.pow(dens, 1.6) * 0.95) continue;
    const s = 0.8 + rng() * 0.6;
    if (rng() < 0.28) { // conifer
      const t = new THREE.Mesh(new THREE.ConeGeometry(1.9 * s, 7 * s, 7), C.pine); t.position.set(p.x, 1.2 + 3.5 * s, p.z); t.castShadow = true; F.add(t);
      B.geo(new THREE.CylinderGeometry(0.15, 0.2, 1.4, 6), M.trunk, p.x, 0.7, p.z, { cast: false });
    } else {
      const t = new THREE.Mesh(new THREE.CylinderGeometry(0.13 * s, 0.22 * s, 4 * s, 6), M.trunk); t.position.set(p.x, 2 * s, p.z); t.castShadow = true; F.add(t);
      const lm = leaf[rng() < 0.5 ? 0 : 1];
      for (let i = 0; i < 3; i++) {
        const c = new THREE.Mesh(blob, lm); const k = (1.5 + rng() * 0.8) * s;
        c.scale.set(k, k * 0.85, k); c.position.set(p.x + (rng() - 0.5) * 1.8 * s, (4.2 + rng() * 1.4) * s, p.z + (rng() - 0.5) * 1.8 * s); c.rotation.y = rng() * 3; c.castShadow = true; F.add(c);
      }
    }
    const tc = B.collider(p.x - 0.25, p.x + 0.25, p.z - 0.25, p.z + 0.25, 4, false); tc.tree = true;
  }
}
