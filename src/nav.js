// Low furniture the lion simply leaps onto / over (m).
export const LION_LEAP = 1.25;
// Grid navigation per floor + a small cross-floor route planner over "links"
// (escalators, ladders, the facade climb).
import { inRect } from './util.js';

class Heap {
  constructor() { this.k = []; this.p = []; }
  get size() { return this.k.length; }
  clear() { this.k.length = 0; this.p.length = 0; }
  push(key, pri) {
    const k = this.k, p = this.p;
    let i = k.length; k.push(key); p.push(pri);
    while (i > 0) {
      const j = (i - 1) >> 1;
      if (p[j] <= pri) break;
      k[i] = k[j]; p[i] = p[j]; i = j;
    }
    k[i] = key; p[i] = pri;
  }
  pop() {
    const k = this.k, p = this.p, top = k[0];
    const lk = k.pop(), lp = p.pop();
    if (k.length) {
      let i = 0; const n = k.length;
      while (true) {
        let c = 2 * i + 1;
        if (c >= n) break;
        if (c + 1 < n && p[c + 1] < p[c]) c++;
        if (p[c] >= lp) break;
        k[i] = k[c]; p[i] = p[c]; i = c;
      }
      k[i] = lk; p[i] = lp;
    }
    return top;
  }
}

const DIRS = [[1, 0, 1], [-1, 0, 1], [0, 1, 1], [0, -1, 1], [1, 1, 1.4142], [1, -1, 1.4142], [-1, 1, 1.4142], [-1, -1, 1.4142]];

export class NavGrid {
  constructor(minX, minZ, maxX, maxZ, cell = 0.5) {
    this.minX = minX; this.minZ = minZ; this.cell = cell;
    this.w = Math.ceil((maxX - minX) / cell); this.h = Math.ceil((maxZ - minZ) / cell);
    const n = this.w * this.h;
    this.blocked = new Uint8Array(n);
    this.opaque = new Uint8Array(n);     // blocks sight of a standing player
    this.opaqueLow = new Uint8Array(n);  // blocks sight of a crouching player
    // A* scratch: entries are only valid where stamp === the current search (no clearing per search)
    this.g = new Float32Array(n); this.came = new Int32Array(n); this.st = new Uint32Array(n); this.stamp = new Uint32Array(n); this.gen = 0;
    this.heap = new Heap();
  }
  // after a door is broken (or any collider switched off): recompute walkability and sight lines
  rebuild(colliders, extraBlocks, inflate) {
    this.blocked.fill(0); this.opaque.fill(0); this.opaqueLow.fill(0);
    this.build(colliders.filter((c) => !c.off), extraBlocks, inflate, this.mask);
  }
  build(colliders, extraBlocks, inflate, mask = null) {
    this.mask = mask;
    if (mask) {
      if (!this.maskArr) { // evaluated once: rebuilds (broken doors) reuse it
        this.maskArr = new Uint8Array(this.w * this.h);
        for (let k = 0; k < this.w * this.h; k++) this.maskArr[k] = mask(this.cx(k), this.cz(k)) ? 0 : 1;
      }
      this.blocked.set(this.maskArr);
    }
    for (const c of colliders) {
      // the lion bounds over anything low (counters, tables, benches): only taller things and barriers block its paths
      // walkable surfaces (stairs, tiers, decks) and anything up on a deck don't block the floor's paths
      if (!(c.top <= LION_LEAP && !c.barrier && !c.door) && !c.walk && c.bot === undefined) this._center(this.blocked, c, inflate);
      if (c.opaque === true) this._overlap(this.opaque, c, 0.02);
      if (c.opaque) this._overlap(this.opaqueLow, c, 0.02);
    }
    for (const b of extraBlocks) this._center(this.blocked, b, 0.3);
  }
  _center(arr, c, pad) {
    const cs = this.cell;
    const i0 = Math.max(0, Math.ceil((c.minX - pad - this.minX) / cs - 0.5));
    const i1 = Math.min(this.w - 1, Math.floor((c.maxX + pad - this.minX) / cs - 0.5));
    const j0 = Math.max(0, Math.ceil((c.minZ - pad - this.minZ) / cs - 0.5));
    const j1 = Math.min(this.h - 1, Math.floor((c.maxZ + pad - this.minZ) / cs - 0.5));
    for (let j = j0; j <= j1; j++) for (let i = i0; i <= i1; i++) arr[j * this.w + i] = 1;
  }
  _overlap(arr, c, pad) {
    const cs = this.cell;
    const i0 = Math.max(0, Math.floor((c.minX - pad - this.minX) / cs));
    const i1 = Math.min(this.w - 1, Math.floor((c.maxX + pad - this.minX) / cs));
    const j0 = Math.max(0, Math.floor((c.minZ - pad - this.minZ) / cs));
    const j1 = Math.min(this.h - 1, Math.floor((c.maxZ + pad - this.minZ) / cs));
    for (let j = j0; j <= j1; j++) for (let i = i0; i <= i1; i++) arr[j * this.w + i] = 1;
  }
  idx(x, z) {
    const i = Math.floor((x - this.minX) / this.cell), j = Math.floor((z - this.minZ) / this.cell);
    if (i < 0 || j < 0 || i >= this.w || j >= this.h) return -1;
    return j * this.w + i;
  }
  cx(k) { return this.minX + ((k % this.w) + 0.5) * this.cell; }
  cz(k) { return this.minZ + (Math.floor(k / this.w) + 0.5) * this.cell; }
  free(x, z) { const k = this.idx(x, z); return k >= 0 && !this.blocked[k]; }
  // Samples the segment; ignores `trim` meters at both ends (agents may stand right next to walls).
  lineClear(x0, z0, x1, z1, arr, trim = 0.45) {
    const dx = x1 - x0, dz = z1 - z0, d = Math.hypot(dx, dz);
    if (d < trim * 2) return true;
    const step = this.cell * 0.4;
    for (let s = trim; s <= d - trim; s += step) {
      const k = this.idx(x0 + (dx * s) / d, z0 + (dz * s) / d);
      if (k < 0 || arr[k]) return false;
    }
    return true;
  }
  nearestFree(k) {
    if (k >= 0 && !this.blocked[k]) return k;
    if (k < 0) return -1;
    const ci = k % this.w, cj = Math.floor(k / this.w);
    for (let r = 1; r < 14; r++) {
      for (let dj = -r; dj <= r; dj++) for (let di = -r; di <= r; di++) {
        if (Math.max(Math.abs(di), Math.abs(dj)) !== r) continue;
        const i = ci + di, j = cj + dj;
        if (i < 0 || j < 0 || i >= this.w || j >= this.h) continue;
        const n = j * this.w + i;
        if (!this.blocked[n]) return n;
      }
    }
    return -1;
  }
  // Regions (the ground floor only): 1 = inside the mall, 2 = outdoors, joined by portals (the
  // emergency exits, once smashed). A path between regions is searched as two legs through the
  // best open exit; a path within one region never leaves it. That keeps every search small: a
  // plain A* from one side of the mall to the other would flood the whole building first.
  setRegions(fn, portals) {
    this.regionOf = fn; this.portals = portals;
    this.region = new Uint8Array(this.w * this.h);
    for (let k = 0; k < this.w * this.h; k++) this.region[k] = fn(this.cx(k), this.cz(k));
  }
  findPath(sx, sz, tx, tz) {
    if (!this.region) return this._astar(sx, sz, tx, tz, 0);
    const rs = this.regionOf(sx, sz), rt = this.regionOf(tx, tz);
    if (rs === rt) return this._astar(sx, sz, tx, tz, rs);
    let best = null, bd = Infinity;
    for (const p of this.portals) {
      if (!p.open()) continue;
      const d = Math.hypot(p.x - sx, p.z - sz) + Math.hypot(p.x - tx, p.z - tz);
      if (d < bd) { bd = d; best = p; }
    }
    if (!best) return null;
    const inP = { x: best.x + best.n.x * 1.3, z: best.z + best.n.z * 1.3 }, outP = { x: best.x - best.n.x * 1.3, z: best.z - best.n.z * 1.3 };
    const [a, b] = rs === 1 ? [inP, outP] : [outP, inP];
    const p1 = this._astar(sx, sz, a.x, a.z, rs);
    if (!p1) return null;
    const p2 = this._astar(b.x, b.z, tx, tz, rt);
    if (!p2) return null;
    return [...p1, b, ...p2];
  }
  _astar(sx, sz, tx, tz, region) {
    const s = this.nearestFree(this.idx(sx, sz)), t = this.nearestFree(this.idx(tx, tz));
    if (s < 0 || t < 0) return null;
    const RG = region ? this.region : null;
    // outdoors: a greedier search (paths a little longer than optimal, searches far smaller)
    const HW = region === 2 ? 2.2 : 1;
    const W = this.w, Hh = this.h, g = this.g, came = this.came, st = this.st, B = this.blocked, heap = this.heap, stamp = this.stamp;
    const gen = ++this.gen;
    heap.clear();
    const ti = t % W, tj = Math.floor(t / W);
    const heur = (k) => {
      const dx = Math.abs((k % W) - ti), dz = Math.abs(Math.floor(k / W) - tj);
      return (dx + dz - 0.5858 * Math.min(dx, dz)) * HW;
    };
    g[s] = 0; came[s] = -1; stamp[s] = gen; heap.push(s, heur(s));
    let found = s === t, iter = 0;
    while (heap.size && !found && iter++ < 700000) {
      const cur = heap.pop();
      if (st[cur] === gen) continue;
      st[cur] = gen;
      if (cur === t) { found = true; break; }
      const ci = cur % W, cj = Math.floor(cur / W);
      for (const [di, dj, cost] of DIRS) {
        const ni = ci + di, nj = cj + dj;
        if (ni < 0 || nj < 0 || ni >= W || nj >= Hh) continue;
        const nk = nj * W + ni;
        if (B[nk] || st[nk] === gen || (RG && RG[nk] !== region)) continue;
        if (di && dj && (B[cj * W + ni] || B[nj * W + ci])) continue;
        const ng = g[cur] + cost;
        if (stamp[nk] !== gen || ng < g[nk]) { g[nk] = ng; came[nk] = cur; stamp[nk] = gen; heap.push(nk, ng + heur(nk)); }
      }
    }
    if (!found) return null;
    const cells = [];
    for (let k = t; k !== -1 && k !== s; k = came[k]) cells.push(k);
    cells.reverse();
    const pts = cells.map((k) => ({ x: this.cx(k), z: this.cz(k) }));
    if (this.free(tx, tz) && pts.length) pts[pts.length - 1] = { x: tx, z: tz };
    // string-pulling
    const out = [];
    let ax = sx, az = sz, i = 0;
    while (i < pts.length) {
      let j = Math.min(pts.length - 1, i + 40);
      while (j > i && !this.lineClear(ax, az, pts[j].x, pts[j].z, B, 0.2)) j--;
      out.push(pts[j]); ax = pts[j].x; az = pts[j].z; i = j + 1;
    }
    return out;
  }
  randomPointNear(x, z, r, tries = 30) {
    for (let n = 0; n < tries; n++) {
      const a = Math.random() * Math.PI * 2, d = Math.random() * r;
      const px = x + Math.cos(a) * d, pz = z + Math.sin(a) * d;
      if (this.free(px, pz)) return { x: px, z: pz };
    }
    return null;
  }
}

// Plan which links to take to get from {f,x,z} to {f,x,z}. Returns [{link, forward}] (may be empty).
export function planRoute(links, from, to, canUse) {
  if (from.f === to.f) return [];
  const usable = links.filter(canUse);
  const nodes = []; // endpoint nodes
  usable.forEach((l, i) => { nodes.push({ ...l.a, li: i, end: 'a' }); nodes.push({ ...l.b, li: i, end: 'b' }); });
  const N = nodes.length;
  const dist = new Float64Array(N).fill(Infinity), prev = new Int32Array(N).fill(-1), via = new Int8Array(N), done = new Uint8Array(N);
  const d2 = (p, q) => Math.hypot(p.x - q.x, p.z - q.z);
  for (let i = 0; i < N; i++) if (nodes[i].f === from.f) dist[i] = d2(from, nodes[i]);
  let best = Infinity, bestNode = -1;
  for (let iter = 0; iter < N; iter++) {
    let u = -1, du = Infinity;
    for (let i = 0; i < N; i++) if (!done[i] && dist[i] < du) { du = dist[i]; u = i; }
    if (u < 0) break;
    done[u] = 1;
    const nu = nodes[u];
    // traverse the link from this endpoint to its other endpoint
    const other = nu.end === 'a' ? u + 1 : u - 1;
    const lc = usable[nu.li].cost;
    if (!done[other] && du + lc < dist[other]) { dist[other] = du + lc; prev[other] = u; via[other] = 1; }
    // walking on the same floor
    for (let i = 0; i < N; i++) {
      if (done[i] || nodes[i].f !== nu.f || i === other) continue;
      const nd = du + d2(nu, nodes[i]);
      if (nd < dist[i]) { dist[i] = nd; prev[i] = u; via[i] = 0; }
    }
    if (nu.f === to.f && via[u] === 1) {
      const total = du + d2(nu, to);
      if (total < best) { best = total; bestNode = u; }
    }
  }
  if (bestNode < 0) return null;
  const route = [];
  for (let n = bestNode; n >= 0 && prev[n] >= 0; n = prev[n]) {
    if (via[n] === 1) {
      const l = usable[nodes[n].li];
      route.push({ link: l, forward: nodes[n].end === 'b' });
    }
  }
  return route.reverse();
}

export { inRect };
