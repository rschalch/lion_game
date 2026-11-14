import { FLOOR_NAME, FLOOR_SHORT, XMIN, XMAX, ZMIN, FLOORS, ROOF, TOP, FOOTPRINT, GROUND, CITY_EXT } from './config.js';
// Floor plans are pre-rendered at MAP_K px per metre. The minimap shows ~170 m around you;
// M cycles minimap -> whole floor -> off.
const MAP_K = 2, SPAN = XMAX - XMIN + 4, MINI = 240, MINI_SPAN = 170;

const $ = (id) => document.getElementById(id);

export class Hud {
  constructor() {
    this.el = {
      hud: $('hud'), objective: $('objective'), prompt: $('prompt'), stamina: $('stamina'), battery: $('battery'),
      inventory: $('inventory'), floor: $('floor'), mode: $('mode'), debug: $('debug'), danger: $('danger'),
      flash: $('flash'), subs: $('subs'), map: $('map'), timer: $('timer'), consoleEl: $('console'), toast: $('toast'),
    };
    this.grain = $('grain'); this.gctx = this.grain.getContext('2d');
    this.gimg = this.gctx.createImageData(this.grain.width, this.grain.height);
    this.subQueue = []; this.subT = 0; this.mapCtx = this.el.map.getContext('2d');
    this.floorMaps = []; this.showMap = true; this.mapMode = 'mini'; this.gf = 0;
  }
  show(id, on) { $(id).classList.toggle('hidden', !on); }
  objective(text) {
    if (this._obj === text) return;
    this._obj = text;
    this.el.objective.innerHTML = `<span>OBJECTIVE</span>${text}`;
    this.el.objective.classList.remove('pulse'); void this.el.objective.offsetWidth; this.el.objective.classList.add('pulse');
  }
  prompt(text) {
    if (this._prompt === text) return;
    this._prompt = text;
    this.el.prompt.innerHTML = text || '';
    this.el.prompt.style.opacity = text ? 1 : 0;
  }
  bars(stamina, battery) {
    this.el.stamina.style.width = `${stamina * 100}%`;
    this.el.battery.style.width = `${battery * 100}%`;
    this.el.battery.parentElement.classList.toggle('low', battery < 0.2);
  }
  inventory(p, inserted) {
    const html = `<b>Fuses</b> ${p.fuses}${inserted ? ` <small>(${inserted}/3 installed)</small>` : ''} &nbsp; <b>Cans</b> ${p.cans}${p.meat ? ` &nbsp; <b>Meat</b> ${p.meat}` : ''}`;
    if (html !== this._inv) { this._inv = html; this.el.inventory.innerHTML = html; }
  }
  floor(f) {
    const t = FLOOR_NAME[f];
    if (this._floor !== t) { this._floor = t; this.el.floor.textContent = t; }
  }
  mode(m) { this.el.mode.textContent = { first: 'FIRST PERSON', third: 'THIRD PERSON', top: 'TOP-DOWN' }[m] + ' · V'; }
  danger(v) { this.el.danger.style.opacity = v; }
  flash(color = 'rgba(160,0,0,0.85)') {
    this.el.flash.style.transition = 'none'; this.el.flash.style.background = color; this.el.flash.style.opacity = 1;
    requestAnimationFrame(() => { this.el.flash.style.transition = 'opacity 1.4s'; this.el.flash.style.opacity = 0; });
  }
  timer(text) { this.el.timer.textContent = text || ''; this.el.timer.style.opacity = text ? 1 : 0; }
  toast(text) {
    this.el.toast.textContent = text; this.el.toast.classList.remove('show'); void this.el.toast.offsetWidth; this.el.toast.classList.add('show');
  }
  debug(text) { this.el.debug.textContent = text || ''; }
  // Subtitles: [speaker, line, seconds]
  say(lines) {
    for (const l of lines) this.subQueue.push(l);
  }
  clearSubs() { this.subQueue = []; this.subT = 0; this.el.subs.innerHTML = ''; }
  tick(dt) {
    // film grain
    if ((this.gf++ & 1) === 0) {
      const d = this.gimg.data;
      for (let i = 0; i < d.length; i += 4) { const v = Math.random() * 255; d[i] = d[i + 1] = d[i + 2] = v; d[i + 3] = 255; }
      this.gctx.putImageData(this.gimg, 0, 0);
    }
    this.subT -= dt;
    if (this.subT <= 0) {
      const next = this.subQueue.shift();
      if (next) {
        const [who, text, secs = Math.max(2.5, text.length * 0.06)] = next;
        const cls = who === 'you' ? 'you' : who === 'radio' ? 'radio' : 'sys';
        const label = who === 'you' ? '' : who === 'radio' ? '<i>RADIO</i>' : '';
        this.el.subs.innerHTML = `<div class="${cls}">${label}${text}</div>`;
        this.subT = secs;
      } else if (this.el.subs.innerHTML) { this.el.subs.innerHTML = ''; }
    }
  }

  // ---------- minimap
  buildMaps(world) {
    for (let f = 0; f <= ROOF; f++) {
      this._f = f;
      const N = Math.ceil(this._span(f) * MAP_K);
      const c = document.createElement('canvas'); c.width = N; c.height = N;
      const g = c.getContext('2d');
      g.fillStyle = 'rgb(8,11,18)'; g.fillRect(0, 0, N, N);
      const rect = (r) => { const [x, y] = this._pre(r.minX, r.minZ), [x2, y2] = this._pre(r.maxX, r.maxZ); g.fillRect(x, y, x2 - x, y2 - y); };
      if (f === GROUND && world.city) { // streets: roads dark, sidewalks and car parks lighter, blocks solid
        g.fillStyle = 'rgb(20,22,26)'; world.city.mapRoads.forEach(rect);
        g.fillStyle = 'rgb(20,34,22)'; world.city.mapPark.forEach(rect);
        g.fillStyle = 'rgb(38,40,44)'; world.city.mapWalks.forEach(rect);
        g.fillStyle = 'rgb(70,66,60)'; world.city.mapBlocks.forEach(rect);
      }
      g.fillStyle = 'rgb(26,34,50)';
      FOOTPRINT.forEach(rect);
      for (const col of world.floors[f].colliders) {
        if (f === GROUND && (col.top > 100 || col.tree)) continue;
        if (col.door || col.bot !== undefined) continue;
        g.fillStyle = col.top > 2.5 && !col.walk ? 'rgba(170,185,210,0.75)' : 'rgba(120,135,160,0.45)';
        const [x, y] = this._pre(col.minX, col.minZ), [x2, y2] = this._pre(col.maxX, col.maxZ);
        g.fillRect(x, y, Math.max(1, x2 - x), Math.max(1, y2 - y));
      }
      this.floorMaps.push(c);
    }
  }
  _min(f) { return f === GROUND ? -CITY_EXT : XMIN; }
  _span(f) { return f === GROUND ? CITY_EXT * 2 + 4 : SPAN; }
  _pre(x, z, f = this._f) { const m = this._min(f); return [(x - m + 2) * MAP_K, (z - m + 2) * MAP_K]; }
  _mp(x, z) { const v = this._view; return [(x - v.cx) * v.k + v.size / 2, (z - v.cz) * v.k + v.size / 2]; }
  cycleMap() {
    if (!this.showMap) { this.showMap = true; this.mapMode = 'mini'; }
    else if (this.mapMode === 'mini') this.mapMode = 'full';
    else this.showMap = false;
  }
  drawMap(player, markers, lionMark) {
    if (!this.showMap) { this.el.map.style.display = 'none'; return; }
    this.el.map.style.display = 'block';
    const full = this.mapMode === 'full';
    const size = full ? Math.floor(Math.min(innerWidth, innerHeight) * 0.86) : MINI;
    const c = this.el.map;
    if (c.width !== size) { c.width = c.height = size; }
    c.classList.toggle('full', full);
    this._f = player.floor;
    const span = full ? this._span(player.floor) : MINI_SPAN, cx = full ? 0 : player.pos.x, cz = full ? 0 : player.pos.z;
    const MS = size;
    this._view = { cx, cz, k: size / span, size };
    const g = this.mapCtx, f = player.floor;
    g.fillStyle = 'rgb(8,11,18)'; g.fillRect(0, 0, MS, MS);
    const [sx, sy] = this._pre(cx - span / 2, cz - span / 2);
    g.drawImage(this.floorMaps[f], sx, sy, span * MAP_K, span * MAP_K, 0, 0, size, size);
    const t = performance.now() / 1000;
    for (const m of markers) {
      if (m.f !== f) continue;
      let [x, y] = this._mp(m.x, m.z);
      if (!full && (x < 6 || y < 6 || x > MS - 6 || y > MS - 6)) { // off the minimap: a dot on its edge
        if (!m.primary) continue;
        x = Math.max(5, Math.min(MS - 5, x)); y = Math.max(5, Math.min(MS - 5, y));
        g.fillStyle = m.color || '#ffcc55'; g.beginPath(); g.arc(x, y, 2.5, 0, Math.PI * 2); g.fill();
        continue;
      }
      g.strokeStyle = m.color || '#ffcc55'; g.lineWidth = 1.5;
      g.beginPath(); g.arc(x, y, 4 + Math.sin(t * 4) * 1.5, 0, Math.PI * 2); g.stroke();
      if (m.label) {
        g.fillStyle = m.color || '#ffcc55'; g.font = '9px sans-serif';
        const w = g.measureText(m.label).width;
        g.fillText(m.label, x + 6 + w > MS - 4 ? x - 6 - w : x + 6, y + 3);
      }
    }
    if (lionMark && lionMark.f === f) {
      const [x, y] = this._mp(lionMark.x, lionMark.z);
      g.fillStyle = `rgba(255,60,40,${0.6 + 0.4 * Math.sin(t * 8)})`;
      g.beginPath(); g.arc(x, y, 4, 0, Math.PI * 2); g.fill();
    }
    const [px, py] = this._mp(player.pos.x, player.pos.z);
    g.save(); g.translate(px, py); g.rotate(-player.yaw + Math.PI);
    g.fillStyle = '#e8f0ff'; g.beginPath(); g.moveTo(0, 5); g.lineTo(-3.5, -4); g.lineTo(3.5, -4); g.closePath(); g.fill();
    g.restore();
    g.fillStyle = '#cfd8ea'; g.font = '600 10px sans-serif';
    g.fillText(FLOOR_NAME[f].toUpperCase(), 6, 12);
    if (lionMark && lionMark.f !== f) { g.fillStyle = '#ff6a50'; g.fillText(`LION: ${FLOOR_NAME[lionMark.f]}`, MS - 100, 12); }
    const other = markers.filter((m) => m.f !== f && m.primary);
    if (other.length) { g.fillStyle = '#ffcc55'; g.fillText(`${other[0].f > f ? '▲' : '▼'} ${other[0].label || 'Objective'}: ${FLOOR_SHORT[other[0].f]}`, 6, MS - 6); }
  }

  // ---------- operations console (mouse UI)
  openConsole(state, actions) {
    this.consoleActions = actions;
    this.renderConsole(state);
    this.el.consoleEl.classList.remove('hidden');
  }
  closeConsole() { this.el.consoleEl.classList.add('hidden'); }
  get consoleOpen() { return !this.el.consoleEl.classList.contains('hidden'); }
  renderConsole(s) {
    const pw = s.power;
    const btn = (id, label, enabled, on = false) =>
      `<button data-act="${id}" class="${on ? 'on' : ''}" ${enabled ? '' : 'disabled'}>${label}</button>`;
    const floors = [...Array(FLOORS).keys()];
    this.el.consoleEl.innerHTML = `
      <div class="c-head"><b>HALVORSEN GALLERIA</b> — OPERATIONS CONSOLE <span class="${pw ? 'ok' : 'bad'}">${pw ? 'MAIN POWER ONLINE' : 'MAIN POWER OFFLINE · EMERGENCY BATTERY'}</span></div>
      <div class="c-grid">
        <section><h4>Security cameras</h4>
          <p>${s.camCooldown > 0 ? `Recharging… ${Math.ceil(s.camCooldown)}s` : 'Scan all floors for movement.'}</p>
          ${btn('cams', 'Scan cameras', s.camCooldown <= 0)}
          <p class="dim">${s.camInfo || ''}</p></section>
        <section><h4>Public address</h4>
          <p>${s.paCooldown > 0 ? `Amplifier cooling… ${Math.ceil(s.paCooldown)}s` : 'Play the chime + announcement on one floor. Loud.'}</p>
          <div class="row">${floors.map((f) => btn('pa' + f, FLOOR_SHORT[f], s.paCooldown <= 0)).join('')}</div></section>
        <section><h4>Floor lights</h4>
          <p>${pw ? 'Lit floors: you see more — and are seen more.' : 'Requires main power.'}</p>
          <div class="row">${floors.map((f) => btn('light' + f, FLOOR_SHORT[f], pw, s.lit[f])).join('')}</div></section>
        <section><h4>Elevator</h4>
          <p>${pw ? (s.elevator ? 'Running. Cars ding on arrival.' : 'Offline.') : 'Requires main power.'}</p>
          ${btn('elev', s.elevator ? 'Shut down' : 'Power up', pw, s.elevator)}</section>
        <section><h4>Roof hatch</h4>
          <p>${pw ? (s.hatch ? `Unlocked. Service ladder, ${FLOOR_NAME[TOP]}, east wing.` : 'Electronic lock engaged.') : 'Requires main power.'}</p>
          ${btn('hatch', s.hatch ? 'Unlocked' : 'Release lock', pw && !s.hatch, s.hatch)}</section>
        <section><h4>Emergency radio</h4>
          <p>${pw ? (s.radioDone ? 'Rescue en route. Signal from the roof.' : 'Channel 16 — emergency services.') : 'Requires main power.'}</p>
          ${btn('radio', 'Call for help', pw && !s.radioDone)}</section>
      </div>
      <div class="c-foot">Press <kbd>E</kbd> or <kbd>Esc</kbd> to step away. The lion doesn't wait while you read.</div>`;
    this.el.consoleEl.querySelectorAll('button[data-act]').forEach((b) => {
      b.onclick = () => this.consoleActions?.(b.dataset.act);
    });
  }
}
