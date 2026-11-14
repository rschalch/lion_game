// Circle-vs-AABB collision in the XZ plane. Colliders: {minX,maxX,minZ,maxZ,top,opaque,off?}
// minY: colliders whose top is at or below it are stood on / stepped over, not pushed against
// (barriers such as void edges and parapets always block).
// Colliders with a `bot` (mezzanine decks, their railings and what stands on them) only exist
// from bot up to top: anything whose feet are well below bot walks underneath.
export function resolveCircle(p, r, colliders, minY = -1, feetY = Infinity) {
  for (let iter = 0; iter < 3; iter++) {
    let hit = false;
    for (const c of colliders) {
      if (c.off || (c.top <= minY && !c.barrier) || (c.bot !== undefined && feetY < c.bot - 0.5)) continue;
      if (p.x < c.minX - r || p.x > c.maxX + r || p.z < c.minZ - r || p.z > c.maxZ + r) continue;
      const cx = Math.max(c.minX, Math.min(p.x, c.maxX));
      const cz = Math.max(c.minZ, Math.min(p.z, c.maxZ));
      const dx = p.x - cx, dz = p.z - cz, d2 = dx * dx + dz * dz;
      if (d2 >= r * r) continue;
      hit = true;
      if (d2 > 1e-9) {
        const d = Math.sqrt(d2), push = (r - d) / d;
        p.x += dx * push; p.z += dz * push;
      } else {
        const l = p.x - c.minX, rr = c.maxX - p.x, t = p.z - c.minZ, b = c.maxZ - p.z;
        const m = Math.min(l, rr, t, b);
        if (m === l) p.x = c.minX - r; else if (m === rr) p.x = c.maxX + r;
        else if (m === t) p.z = c.minZ - r; else p.z = c.maxZ + r;
      }
    }
    if (!hit) break;
  }
}

export function pointBlocked(x, z, y, colliders, pad = 0) {
  for (const c of colliders) {
    if (c.off || y > c.top || (c.bot !== undefined && y < c.bot)) continue;
    if (x > c.minX - pad && x < c.maxX + pad && z > c.minZ - pad && z < c.maxZ + pad) return true;
  }
  return false;
}

// The highest walkable top under (x, z) that is no higher than maxY (0 = the floor itself).
// walkOnly: only walkable surfaces (stairs, tiers, raised floors, decks).
export function supportAt(x, z, maxY, colliders, pad = 0.12, walkOnly = false) {
  let best = 0;
  for (const c of colliders) {
    if (c.off || c.barrier || c.door || c.top > maxY || c.top <= best || (walkOnly && !c.walk)) continue;
    if (x > c.minX - pad && x < c.maxX + pad && z > c.minZ - pad && z < c.maxZ + pad) best = c.top;
  }
  return best;
}
// What's directly in front at (x, z): the tallest collider there, and whether any of it is a barrier.
export function obstacleAt(x, z, colliders, lift = 0) {
  let top = 0, barrier = false;
  for (const c of colliders) {
    if (c.off || (c.bot !== undefined && lift < c.bot - 0.5)) continue;
    if (x > c.minX && x < c.maxX && z > c.minZ && z < c.maxZ) { top = Math.max(top, c.top); if (c.barrier || c.door) barrier = true; }
  }
  return { top, barrier };
}
