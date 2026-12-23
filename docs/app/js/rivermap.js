// The river map: what to draw, and where each name fits. No page elements here, so the same rules can be tested in
// Node and are repeated line for line in the Apple and Android apps (RiverChart.swift, RiverChart.kt).
//
// Two things keep a long river readable:
//   1. Symbols and names keep their size while you zoom; only the ground under them grows. Zooming in makes room.
//   2. Everything is placed in order of importance. Whatever would touch something already placed waits until you zoom in.

export const MILE = 1609.344;
/** Smallest map scale (screen points per mile) at which each kind of place appears, and its order of importance. */
export const KINDS = {
  ramp: { from: 0, rank: 1, r: 11 }, youth: { from: 0, rank: 2, r: 11 }, walkin: { from: 11, rank: 3, r: 11 },
  dock: { from: 22, rank: 4, r: 10 }, lodge: { from: 22, rank: 5, r: 10 }, shoal: { from: 22, rank: 6, r: 6 }, landmark: { from: 45, rank: 7, r: 4 }, dam: { from: 0, rank: 0, r: 10 },
};
const kind = (t) => KINDS[t] || KINDS.landmark;
export const isMouth = (p) => p.type === 'landmark' && / mouth$/.test(p.name);
const CLOSE = 350;
/** The other dams along a river (Carpenter, Remmel) are landmarks in the feed; the map gives them the dam symbol. */
export const typeOf = (p) => (p.type === 'landmark' && / Dam$/.test(p.name) ? 'dam' : p.type);

// ---------- the scene: everything in metres around the middle of the map ----------
export function unpack(a) {
  const out = []; let x = 0, y = 0;
  for (let i = 0; i < a.length; i += 2) { x += a[i]; y += a[i + 1]; out.push([x / 1e5, y / 1e5]); }
  return out;
}

/** `m` = feed map (places, regulation areas), `g` = docs/app/rivers/<id>.json (setting). Works without `g`, only plainer. */
export function buildScene(m, g = null) {
  const b = m.mapBbox || m.bbox, lon0 = (b[0] + b[2]) / 2, lat0 = (b[1] + b[3]) / 2;
  const kx = 111320 * Math.cos((lat0 * Math.PI) / 180), ky = 110540;
  const w = (c) => [(c[0] - lon0) * kx, (lat0 - c[1]) * ky];
  const line = (a) => unpack(a).map(w);
  const river = g ? line(g.river) : (m.riverLine || []).map(w);
  const creeks = g ? g.creeks.map((c) => ({ ...c, pts: line(c.line) }))
    : Object.entries(m.creeks || {}).map(([name, l]) => ({ name, mile: null, miles: null, side: null, pts: l.map(w) }));
  const main = m.damLabel || `${m.name} Dam`;   // already drawn as the dam itself
  const points = (m.points || []).map((p, i) => ({ p, i, at: p.coord ? w(p.coord) : null })).filter((q) => q.at && !(typeOf(q.p) === 'dam' && q.p.name === main));
  // A creek whose mouth is in the feed's list carries that entry's note.
  // A creek with rules of its own (Dry Run Creek) is listed as the place to fish, and a tap on its line opens that entry.
  for (const c of creeks) c.point = (m.points || []).find((p) => p.name === `${c.name} mouth`) || (m.points || []).find((p) => p.type === 'youth' && typeof p.name === 'string' && p.name.startsWith(c.name)) || null;
  return {
    m, g, w, inv: (x, y) => ({ lon: lon0 + x / kx, lat: lat0 - y / ky }),
    river, banks: g ? g.banks.map((r) => r.map(line)) : [], wide: g ? g.wide.map(line) : [], width: g?.width || 60,
    lakes: g ? g.lakes.map((l) => ({ name: l.name, km2: l.km2, rings: l.rings.map(line), label: l.label.map((s) => [...w(s), s[2]]) }))
      : (m.lake || []).map((r) => ({ name: '', km2: 0, rings: [r.map(w)], label: [] })),
    creeks, roads: g ? g.roads.map((r) => ({ ...r, pts: r.lines.map(line) })) : [], lanes: g ? g.lanes.map(line) : [],
    towns: g ? g.towns.map((t) => ({ ...t, at: w(t.at) })) : [],
    areas: (m.areas || []).filter((a) => a.line?.length).map((a) => ({ a, pts: along(river, a.line.map(w)) })),
    dam: m.dam ? w(m.dam) : null, points, sections: g?.sections || [],
    // Mouths with no creek line to tap still get a dot.
    orphanMouths: new Set(points.filter((q) => isMouth(q.p) && !creeks.some((c) => c.point === q.p)).map((q) => q.i)),
  };
}

function nearestOn(line, p) {
  let best = { d: Infinity, i: 0, t: 0 };
  for (let i = 0; i < line.length - 1; i++) {
    const [ax, ay] = line[i], dx = line[i + 1][0] - ax, dy = line[i + 1][1] - ay, l2 = dx * dx + dy * dy;
    const t = l2 ? Math.max(0, Math.min(1, ((p[0] - ax) * dx + (p[1] - ay) * dy) / l2)) : 0;
    const d = Math.hypot(ax + t * dx - p[0], ay + t * dy - p[1]);
    if (d < best.d) best = { d, i, t };
  }
  return best;
}
const pointOn = (line, { i, t }) => [line[i][0] + (line[i + 1][0] - line[i][0]) * t, line[i][1] + (line[i + 1][1] - line[i][1]) * t];

/** The stretch of the detailed river between the two ends the feed gives for a regulation area. */
function along(river, part) {
  if (river.length < 2 || part.length < 2) return part;
  let a = nearestOn(river, part[0]), b = nearestOn(river, part[part.length - 1]);
  if (a.d > 400 || b.d > 400) return part;   // not on this river: draw exactly what the feed says
  if (a.i > b.i || (a.i === b.i && a.t > b.t)) [a, b] = [b, a];
  return [pointOn(river, a), ...river.slice(a.i + 1, b.i + 1), pointOn(river, b)];
}

/** River line between two river miles (for the "Dam to Cotter" buttons), measured the way the feed counts miles. */
export function stretch(scene, from, to) {
  const L = scene.river, cum = [0];
  for (let i = 1; i < L.length; i++) cum.push(cum[i - 1] + Math.hypot(L[i][0] - L[i - 1][0], L[i][1] - L[i - 1][1]));
  const k = (scene.m.riverMiles || cum[cum.length - 1] / MILE) / cum[cum.length - 1];
  return L.filter((_, i) => cum[i] * k >= from - 0.05 && cum[i] * k <= to + 0.05);
}

// ---------- seasons ----------
const DAYS = [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
const isDay = (d) => typeof d === 'string' && /^\d\d-\d\d$/.test(d) && +d.slice(3) >= 1 && +d.slice(3) <= (DAYS[+d.slice(0, 2) - 1] || 0);
/** The feed's map, ready to draw. Closed water comes under its own key, because app versions that don't know it would
 *  paint it as catch-and-release. Dates that can't be read are dropped (`undated`), so the rule shows all year instead of vanishing. */
export function ready(m) {
  // One damaged entry must not take the whole map down, and anything listed as closed counts as closed.
  const list = (v) => (Array.isArray(v) ? v : []).filter((a) => a && typeof a === 'object');
  const spot = (c) => Array.isArray(c) && Number.isFinite(c[0]) && Number.isFinite(c[1]);
  const sound = (a, name, kind) => ({ ...a, name: typeof a.name === 'string' && a.name ? a.name : name, kind: typeof a.kind === 'string' ? a.kind : kind, line: (Array.isArray(a.line) ? a.line : []).filter(spot) });
  const areas = [...list(m.closures).map((a) => ({ ...sound(a, 'Closed water', 'closed'), kind: 'closed' })), ...list(m.areas).map((a) => sound(a, 'Special rules', 'cr'))].map((a) => {
    if (a.season === undefined || (Array.isArray(a.season) && a.season.length === 2 && a.season.every(isDay))) return a;
    const { season, ...rest } = a; return { ...rest, undated: true };
  });
  return { ...m, areas, closures: undefined };
}
/** Water closed for a season, today: it is announced above the map, since from far out its band is only a speck. */
export const closedNow = (m, day = riverDay()) => (m.areas || []).filter((a) => a.kind === 'closed' && (a.undated || (a.season && inSeason(a, day))));
/** Is this place's coordinate our own reading off the river line, rather than a published one? */
export const estimated = (p) => !!(p.approx || p.fromMile);
/** "35.51110, -91.99590", the way phones, GPS units and map searches take it. */
export const gps = (c) => `${c[1].toFixed(5)}, ${c[0].toFixed(5)}`;
/** Today as "MM-DD" on the river, in Central time, wherever the reader is. */
export const riverDay = (now = new Date()) => {
  const p = Object.fromEntries(new Intl.DateTimeFormat('en-US', { timeZone: 'America/Chicago', month: '2-digit', day: '2-digit' }).formatToParts(now).map((x) => [x.type, x.value]));
  return `${p.month}-${p.day}`;
};
/** Milliseconds until the date changes on the river. Never more than an hour, so a clock change in between can't make it late. */
export function untilMidnight(now = new Date()) {
  const p = Object.fromEntries(new Intl.DateTimeFormat('en-US', { timeZone: 'America/Chicago', hourCycle: 'h23', hour: '2-digit', minute: '2-digit', second: '2-digit' }).formatToParts(now).map((x) => [x.type, +x.value]));
  return Math.min(3_600_000, 86_400_000 - (p.hour * 3600 + p.minute * 60 + p.second) * 1000 - (now.getTime() % 1000));
}
/** Is this area's rule in force on that day? Both dates count, and a season may run past New Year. No season = all year. */
export function inSeason(a, day) {
  if (!a.season || !day) return true;
  const [from, to] = a.season;
  return from <= to ? day >= from && day <= to : day >= from || day <= to;
}
/** Areas that share water with this one in another season. */
export const otherSeasons = (m, a) => (m.areas || []).filter((o) => o !== a && o.season && a.season && o.fromMile < a.toMile - 0.05 && o.toMile > a.fromMile + 0.05);
/** Areas in force that day that begin where this one ends, or overlap it: a tap near the line between them must lead to both. */
export const nextTo = (m, a, day = riverDay()) => (m.areas || []).filter((o) => o !== a && o.toMile != null && a.toMile != null && inSeason(o, day) && !otherSeasons(m, a).includes(o)
  && o.fromMile <= a.toMile + 0.05 && o.toMile >= a.fromMile - 0.05);
/** The bands to draw that day: where two seasons share the water, only the one in force. */
export const areasOn = (scene, day) => scene.areas.filter(({ a }) => inSeason(a, day) || !otherSeasons(scene.m, a).some((o) => inSeason(o, day)));

// ---------- the view: middle of the screen in metres, and screen points per metre ----------
export function fit(pts, W, H, pad = 46) {
  const xs = pts.map((p) => p[0]), ys = pts.map((p) => p[1]);
  const x0 = Math.min(...xs), x1 = Math.max(...xs), y0 = Math.min(...ys), y1 = Math.max(...ys);
  const px = Math.min(pad, W * .14), py = Math.min(pad, H * .14);
  const view = (r) => { const s = Math.min((W - r - 2 * px) / Math.max(x1 - x0, 400), (H - 2 * py) / Math.max(y1 - y0, 400)); return { x: (x0 + x1) / 2 + r / 2 / s, y: (y0 + y1) / 2, s }; };
  // The map's buttons stand down the right side. When they would cover part of it (Norfork Dam), it is drawn beside them instead.
  const v = view(0), S = toScreen(v, W, H);
  return pts.some((p) => { const [x, y] = S(p); return x > W - BUTTONS[0] - 12 && y < BUTTONS[1]; }) ? view(BUTTONS[0] - px / 2) : v;
}
/** The room the map's buttons take in its upper right corner. */
export const BUTTONS = [58, 292];
export const toScreen = (v, W, H) => (p) => [(p[0] - v.x) * v.s + W / 2, (p[1] - v.y) * v.s + H / 2];

// ---------- placing symbols and names ----------
const hits = (a, b) => a[0] < b[2] && a[2] > b[0] && a[1] < b[3] && a[3] > b[1];
const around = (x, y, r) => [x - r, y - r, x + r, y + r];

/** Two balanced lines for a long name, as on a printed map. */
export function wrap(name, max = 17) {
  // Dates in a regulation area's name always show, on their own line: the same water can be open, catch-and-release or closed.
  const dates = name.match(/^(.*\S)\s*(\((?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) .*\))$/);
  if (dates) return [...wrap(dates[1], max), dates[2]];
  if (name.length <= max) return [name];
  let best = null;
  for (let i = name.indexOf(' '); i > 0; i = name.indexOf(' ', i + 1)) {
    const worst = Math.max(i, name.length - i - 1);
    if (!best || worst < best[0]) best = [worst, i];
  }
  return best ? [name.slice(0, best[1]), name.slice(best[1] + 1)] : [name];
}

/** Evenly spaced screen points along a line, only where it is on (or just off) the screen. */
function sample(pts, S, W, H, step, out = []) {
  let prev = null, carry = 0;
  for (const p of pts) {
    const q = S(p);
    if (prev) {
      const len = Math.hypot(q[0] - prev[0], q[1] - prev[1]);
      const off = Math.max(prev[0], q[0]) < -20 || Math.min(prev[0], q[0]) > W + 20 || Math.max(prev[1], q[1]) < -20 || Math.min(prev[1], q[1]) > H + 20;
      if (off) carry = 0;
      else { let d = step - carry; for (; d <= len; d += step) out.push([prev[0] + ((q[0] - prev[0]) * d) / len, prev[1] + ((q[1] - prev[1]) * d) / len]); carry = len - (d - step); }
    }
    prev = q;
  }
  return out;
}

export const FONTS = {
  place: { size: 13, weight: 600 }, minor: { size: 12, weight: 500 }, dam: { size: 14, weight: 700 }, town: { size: 14, weight: 700, serif: true },
  creek: { size: 12.5, weight: 500, serif: true, italic: true }, river: { size: 15, weight: 600, serif: true, italic: true },
  lake: { size: 15, weight: 600, serif: true, italic: true }, area: { size: 12, weight: 700 }, shield: { size: 10.5, weight: 700 },
};

/**
 * Decide what shows at this view.
 * measure(text, fontName) -> width in screen points. keepClear: boxes used by buttons. selected: {point}|{creek}|{area} names.
 * day: "MM-DD", for areas whose rule changes with the season.
 * Returns { markers, labels, shields, towns, hidden }, everything in screen points, most important first.
 */
export function layout(scene, view, W, H, measure, { selected = {}, keepClear = [], day = riverDay() } = {}) {
  const areas = areasOn(scene, day);
  const S = toScreen(view, W, H), ppm = view.s * MILE;
  const taken = [...keepClear], markers = [], labels = [], shields = [], towns = [];
  const on = (x, y, m = 0) => x > -m && x < W + m && y > -m && y < H + m;
  const small = ppm < 11 ? 0.65 : ppm < 20 ? 0.8 : 1, far = ppm >= 11;   // on a phone showing 90 miles, only the names that sit right beside their symbol
  const half = Math.max(2.5, (scene.width * view.s) / 2);

  // 1. Symbols. The dam first, then by kind; one that would sit on a more important one waits for a closer look.
  if (scene.dam) { const [x, y] = S(scene.dam); if (on(x, y, 10)) { markers.push({ kind: 'dam', x, y, r: 10 }); taken.push(around(x, y, 10)); } }
  let hidden = 0;
  const inOrder = scene.points.filter((q) => !isMouth(q.p) || scene.orphanMouths.has(q.i)).map((q) => ({ ...q, t: typeOf(q.p), k: kind(typeOf(q.p)), sel: q.p.name === selected.point }))
    .sort((a, b) => b.sel - a.sel || a.k.rank - b.k.rank || a.p.mile - b.p.mile);
  for (const q of inOrder) {
    let [x, y] = S(q.at);
    if (!on(x, y, 4)) continue;
    const r = q.sel ? 20 : q.k.r * small;
    const clash = (px, py) => markers.some((o) => Math.hypot(o.x - px, o.y - py) < (o.r + r) * 0.8);
    if (!q.sel && ppm < q.k.from) { hidden++; continue; }
    if (!q.sel && clash(x, y)) {
      // Two places at one spot (Wallace Bluff and Parker Bend Access): close in, the second steps aside.
      const step = ppm < CLOSE ? null : [[1, 0], [-1, 0], [0, 1], [0, -1], [1, 1], [-1, -1]].map(([dx, dy]) => [x + dx * (r + 12), y + dy * (r + 12)]).find(([px, py]) => !clash(px, py));
      if (!step) { hidden++; continue; }
      [x, y] = step;
    }
    markers.push({ kind: q.t, x, y, r, i: q.i, p: q.p, sel: q.sel }); taken.push(around(x, y, r));
  }
  for (const t of scene.towns) {
    const [x, y] = S(t.at);
    if (!on(x, y) || (ppm < 20 && t.off > 8) || markers.some((o) => Math.hypot(o.x - x, o.y - y) < o.r + 4)) continue;
    towns.push({ x, y, name: t.name }); taken.push(around(x, y, 4));
  }

  // 2. The river itself: names stay off it, unless it is so wide on screen that they can sit in it.
  const line = half > 14 ? [] : sample(scene.river, S, W, H, 7).map(([x, y]) => around(x, y, half + 1));
  for (const { pts } of areas) sample(pts, S, W, H, 7).forEach(([x, y]) => line.push(around(x, y, half + 5)));
  const free = (b) => b[0] >= 4 && b[1] >= 4 && b[2] <= W - 4 && b[3] <= H - 4
    && !taken.some((o) => hits(b, o)) && !line.some((o) => hits([b[0] + 1, b[1] + 2, b[2] - 1, b[3] - 2], o))
    && (far || !labels.some((l) => l.box && hits([b[0] - 5, b[1] - 6, b[2] + 5, b[3] + 6], l.box)));   // from far out, names also keep a little air between them

  const clear = (boxes) => !boxes.some((b) => taken.some((o) => hits(b, o)));
  /** A name beside its symbol: right, left, corners, above, below; then further out with a thin leader. */
  function name(text, x, y, r, font, extra = {}, { force = false, leaders = far, avoid = [], search = 0 } = {}) {
    const lines = wrap(text), f = FONTS[font], lh = f.size * 1.12;
    const w = Math.max(...lines.map((l) => measure(l, font))) + 2, h = lh * lines.length;
    const spots = (g) => { const c = g * 0.72; return [
      [x + g, y - h / 2, 'start'], [x - g - w, y - h / 2, 'end'], [x + c, y - c - h, 'start'], [x + c, y + c, 'start'],
      [x - c - w, y - c - h, 'end'], [x - c - w, y + c, 'end'], [x - w / 2, y - g - h, 'middle'], [x - w / 2, y + g, 'middle']]; };
    const tries = [[r + 4, 0], ...(leaders || force ? [[r + 18, 1], [r + 32, 1], [r + 50, 1]] : [])];
    let worst = null;
    for (const [g, lead] of tries) for (const [bx, by, anchor] of spots(g)) {
      const b = [bx, by, bx + w, by + h];
      if (free(b) && (!lead || clear(string(b))) && !string(b).some((o) => avoid.some((v) => hits(o, v)))) return put(b, anchor, lead);
      if (force && !worst && b[0] >= 2 && b[1] >= 2 && b[2] <= W - 2 && b[3] <= H - 2) worst = [b, anchor, lead];
    }
    // Too tight beside it: the nearest open ground within `search`, still tied to it by its leader.
    const open = [];
    for (let dx = -search - w; dx <= search; dx += 9) for (let dy = -search - h; dy <= search; dy += 9) {
      const b = [x + dx, y + dy, x + dx + w, y + dy + h], d = Math.hypot(Math.max(b[0] - x, 0, x - b[2]), Math.max(b[1] - y, 0, y - b[3]));
      if (d > r && d <= search && free(b)) open.push([d, b]);
    }
    for (const [, b] of open.sort((p, q) => p[0] - q[0])) if (clear(string(b)) && !string(b).some((o) => avoid.some((v) => hits(o, v)))) return put(b, b[2] < x ? 'end' : b[0] > x ? 'start' : 'middle', 1);
    return worst ? put(...worst) : false;
    // The thin leader from symbol to name, as small boxes: it may cross the river, never another name or symbol.
    function string(b) {
      const ex = Math.max(b[0], Math.min(x, b[2])), ey = Math.max(b[1], Math.min(y, b[3])), d = Math.hypot(ex - x, ey - y), out = [];
      for (let t = r * 1.42 + 2; t < d - 1; t += 4) out.push(around(x + ((ex - x) * t) / d, y + ((ey - y) * t) / d, 1));
      return out;
    }
    function put(b, anchor, lead) {
      if (lead) taken.push(...string(b));
      taken.push([b[0] - 3, b[1] - 1, b[2] + 3, b[3] + 1]);
      const ex = Math.max(b[0], Math.min(x, b[2])), ey = Math.max(b[1], Math.min(y, b[3])), d = Math.hypot(ex - x, ey - y) || 1;
      labels.push({ lines, font, anchor, x: anchor === 'start' ? b[0] : anchor === 'end' ? b[2] : (b[0] + b[2]) / 2, y: b[1], lh,
        leader: lead ? [x + ((ex - x) * r) / d, y + ((ey - y) * r) / d, ex, ey] : null, box: b, ...extra });
      return true;
    }
  }

  /** A name written along a creek or the river, on the straightest stretch that has room. */
  function follow(text, pts, font, gap, extra, starts) {
    const f = FONTS[font], w = measure(text, font) + 4;
    const q = sample(pts, S, W, H, 6);
    for (const d of starts) {
      const i = Math.round(d / 6), j = i + Math.round(w / 6);
      if (j >= q.length) break;
      const a = q[i], b = q[j], len = Math.hypot(b[0] - a[0], b[1] - a[1]);
      if (len < w * 0.9) continue;                        // the line doubles back here, or left the screen
      const nx = -(b[1] - a[1]) / len, ny = (b[0] - a[0]) / len;
      let lo = 0, hi = 0;
      for (let k = i; k <= j; k++) { const e = (q[k][0] - a[0]) * nx + (q[k][1] - a[1]) * ny; lo = Math.min(lo, e); hi = Math.max(hi, e); }
      if (hi - lo > 13) continue;
      for (const side of [-1, 1]) {
        const o = side < 0 ? lo - gap - f.size / 2 : hi + gap + f.size / 2;
        const cx = (a[0] + b[0]) / 2 + nx * o, cy = (a[1] + b[1]) / 2 + ny * o, ux = (b[0] - a[0]) / len, uy = (b[1] - a[1]) / len;
        const boxes = [];
        for (let k = -w / 2; k <= w / 2 + 1; k += w / Math.ceil(w / f.size)) boxes.push(around(cx + ux * k, cy + uy * k, f.size * 0.52));
        if (!boxes.every((bx) => free(bx))) continue;
        taken.push(...boxes);
        let angle = Math.atan2(uy, ux); if (angle > Math.PI / 2) angle -= Math.PI; if (angle < -Math.PI / 2) angle += Math.PI;
        labels.push({ lines: [text], font, x: cx, y: cy, angle, ...extra });
        return true;
      }
    }
    return false;
  }

  // 3. Names, most important first.
  const label = (mk, o) => name(mk.p.name, mk.x, mk.y, mk.r, ['landmark', 'shoal', 'dock', 'lodge'].includes(mk.kind) ? 'minor' : 'place', { i: mk.i, sel: mk.sel, of: mk.kind }, o);
  const dam = markers.find((k) => k.kind === 'dam' && !k.p);
  const sel = markers.find((k) => k.sel);
  if (sel) label(sel, { force: true });
  if (dam) name(scene.m.damLabel || `${scene.m.name} Dam`, dam.x, dam.y, dam.r, 'dam', {}, { force: !sel });   // a chosen place beside it takes the room
  // Regulation areas are named before any access point, so a colored band is not left unexplained.
  const nameArea = ({ a, pts }, search) => {
    if (ppm < 30 || !pts.length || (a.toMile - a.fromMile) * ppm < 12) return true;   // the 100 yards below a dam are named close in; until then a tap names them
    // Its leader never crosses another area's band: red "catch-and-release" must not seem to name the orange water.
    const others = areas.filter((o) => o.a !== a).flatMap((o) => sample(o.pts, S, W, H, 7).map(([x, y]) => around(x, y, half + 5)));
    // The middle of the band first, then other spots along it, until the name fits.
    for (const f of [0.5, 0.35, 0.65, 0.2, 0.8, 0.1, 0.9]) {
      const [x, y] = S(pts[Math.floor((pts.length - 1) * f)]);
      if (on(x, y) && name(a.name, x, y, half + 5, 'area', { area: a.name, of: a.kind }, { avoid: others, search })) return true;
    }
    return false;
  };
  // Closed water first: of all the names here it is the one that must not be missing.
  const shut = areas.filter((q) => q.a.kind === 'closed'), rest = areas.filter((q) => q.a.kind !== 'closed');
  shut.forEach((q) => nameArea(q, 150));
  rest.filter((q) => !nameArea(q, 0)).forEach((q) => nameArea(q, 150));
  // "Wildcat Shoals" right beside "Wildcat Shoals Access" says the same thing twice: the shoal keeps its symbol, and its name waits until closer in.
  const twice = (k) => ppm < CLOSE && ['shoal', 'landmark'].includes(k.kind) && markers.some((o) => o !== k && o.p && o.p.name.startsWith(k.p.name.replace(/s$/, '')) && Math.hypot(o.x - k.x, o.y - k.y) < 60);
  const picked = markers.filter((k) => k.p && !k.sel && !twice(k));
  // Youth water before ramps: its name is a rule, not only a place.
  picked.filter((k) => k.kind === 'youth').forEach((k) => label(k));
  picked.filter((k) => k.kind === 'dam' || k.kind === 'ramp').forEach((k) => label(k));
  const every = (n, first = 20) => Array.from({ length: n }, (_, k) => first + k * 30);
  /** On a line too crooked to write along, the name goes level beside it. */
  const beside = (text, pts, font, extra, from = 5) => { const q = sample(pts, S, W, H, 16); for (let i = from; i < q.length && i < from + 40; i += 3) if (name(text, q[i][0], q[i][1], 1, font, extra, { leaders: false })) return true; return false; };
  let written = 0;
  for (const at of [60, 1000, 2000]) if (follow(scene.m.river, scene.river, 'river', half + 3, {}, every(26, at))) written++;
  if (!written) beside(scene.m.river, scene.river, 'river', {}, 8);
  for (const t of towns) name(t.name, t.x, t.y, 3, 'town', { town: true }, { leaders: false });
  for (const l of scene.lakes) {
    if (!l.name) continue;
    const text = l.name, w = measure(text, 'lake');
    for (const [lx, ly, room] of l.label) {
      const [x, y] = S([lx, ly]), b = [x - w / 2, y - 9, x + w / 2, y + 9];
      if (room * view.s < 2.5 || !free(b)) continue;
      taken.push(b); labels.push({ lines: [text], font: 'lake', x, y, angle: 0 }); break;
    }
  }
  const creeks = [...scene.creeks].sort((a, b) => (b.name === selected.creek) - (a.name === selected.creek) || (b.miles ?? 99) - (a.miles ?? 99));
  const creekNames = (list) => list.forEach((c) => {
    const extra = { creek: c.name, sel: c.name === selected.creek };
    if (!follow(c.name, c.pts, 'creek', 2, extra, every(14, 12)) && (extra.sel || (c.miles ?? 99) >= 10)) beside(c.name, c.pts, 'creek', extra, 3);
  });
  creekNames(creeks.filter((c) => c.name === selected.creek || (c.miles ?? 99) >= 10));
  picked.filter((k) => k.kind === 'walkin').forEach((k) => label(k));
  const most = Math.max(4, Math.round((W * H) / 45000));
  for (const r of scene.roads) {
    if (shields.length >= most) break;
    const spots = r.pts.flatMap((l) => sample(l, S, W, H, 24)), done = [];
    for (const [x, y] of spots) {
      const wd = Math.max(20, measure(r.no, 'shield') + 11), b = [x - wd / 2 - 3, y - 11, x + wd / 2 + 3, y + 11];
      if (done.some((o) => Math.hypot(o[0] - x, o[1] - y) < 260) || !free(b)) continue;
      done.push([x, y]); taken.push(b); shields.push({ x, y, w: wd, no: r.no, us: r.kind === 'us' });
    }
  }
  picked.filter((k) => ['dock', 'lodge', 'shoal'].includes(k.kind)).forEach((k) => label(k));
  if (ppm >= 11) creekNames(creeks.filter((c) => c.name !== selected.creek && (c.miles ?? 99) < 10));
  picked.filter((k) => k.kind === 'landmark').forEach((k) => label(k));
  return { markers, labels, shields, towns, hidden, ppm, half, areas };
}

// ---------- what a tap means ----------
/** The place, creek or regulation area under a tap: symbols first, then written names, then the lines themselves. */
export function hit(scene, view, W, H, lay, x, y) {
  let best = null;
  for (const k of lay.markers) { const d = Math.hypot(k.x - x, k.y - y); if (k.p && d < 24 && (!best || d < best.d)) best = { d, point: k.p }; }
  if (best && best.d < 14) return { point: best.point };
  for (const l of lay.labels) {
    if (l.box) { if (x > l.box[0] - 3 && x < l.box[2] + 3 && y > l.box[1] - 4 && y < l.box[3] + 4) { if (l.i != null) return { point: scene.m.points[l.i] }; if (l.area) return { area: l.area }; if (l.creek) return { creek: l.creek }; } }
    else if (l.creek && Math.hypot(l.x - x, l.y - y) < 40) {
      const dx = x - l.x, dy = y - l.y, across = Math.abs(-Math.sin(l.angle) * dx + Math.cos(l.angle) * dy);
      if (across < 12) return { creek: l.creek };
    }
  }
  if (best) return { point: best.point };
  const p = [(x - W / 2) / view.s + view.x, (y - H / 2) / view.s + view.y];
  // The nearest band; where two are about as near, the stricter one: closed all year, closed for a season, then the rest.
  const strict = (a) => (a.kind === 'closed' ? (a.season ? 1 : 0) : 2);
  const bands = lay.areas.filter((q) => q.pts.length > 1).map(({ a, pts }) => ({ a, d: nearestOn(pts, p).d * view.s })).filter((q) => q.d < Math.max(13, lay.half + 5));
  if (bands.length) {
    const closest = Math.min(...bands.map((q) => q.d));
    return { area: bands.filter((q) => q.d <= closest + 6).sort((x, y) => strict(x.a) - strict(y.a) || x.d - y.d)[0].a.name };
  }
  let near = null;
  for (const c of scene.creeks) { const d = nearestOn(c.pts, p).d * view.s; if (d < 13 && (!near || d < near.d)) near = { d, creek: c.name }; }
  return near ? { creek: near.creek } : null;
}

// ---------- what the card says ----------
const ACCESS = new Set(['ramp', 'walkin']);
/** Public access just above and below a river mile, for a place, a creek mouth or a regulation area. */
export function nearestAccess(m, mile, not = null) {
  if (mile == null) return {};
  const list = (m.points || []).filter((p) => ACCESS.has(p.type) && p.mile != null && p.name !== not).sort((a, b) => a.mile - b.mile);
  return { up: list.filter((p) => p.mile <= mile).pop() || null, down: list.find((p) => p.mile > mile) || null };
}
/** Regulation areas at a river mile, those in force that day first. Miles are approximate, so a place close to either end is `edge`, never plainly in or out. */
export const areasAt = (m, mile, day = riverDay()) => (mile == null ? [] : (m.areas || []).filter((a) => mile >= a.fromMile - 0.25 && mile <= a.toMile + 0.25)
  .map((a) => ({ a, edge: mile < a.fromMile + 0.1 || mile > a.toMile - 0.1, now: inSeason(a, day) })).sort((x, y) => y.now - x.now));
