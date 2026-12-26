// Map tab: the river map with pan/zoom, tappable points, your location and private saved spots (this device only).
import { genStatus, levels, clock as clockAt } from './gen.js';
import { esc, panel, note, link, store, fmt } from './util.js';
import { icon } from './icons.js';
import { badge, symbol, POINT_LABEL, POINT_COLOR, AREA_COLOR, AREA_NIGHT, AREA_LABEL } from './map.js';
import { buildScene, fit, stretch, layout, hit, toScreen, nearestAccess, areasAt, inSeason, otherSeasons, riverDay, isMouth, typeOf, ready, closedNow, nextTo, untilMidnight, estimated, gps, FONTS, MILE } from './rivermap.js';
import { drawGround, fontCss, INK, NIGHT } from './mapdraw.js';

let watchId = null;
export function stopLocation() { if (watchId != null) navigator.geolocation?.clearWatch(watchId); watchId = null; }

const CORRECT = (what) => `mailto:CRCaldwell@CRCaldwell.net?subject=${encodeURIComponent(`Arkansas Tailwaters correction: ${what}`)}&body=${encodeURIComponent("What's wrong or missing (parking, ramp, wading levels, cell service, a closed business):\n\n")}`;
const mi = (v) => (v == null ? '' : fmt(v, v % 1 ? 1 : 0));

/** Nearest spot on the river line: river mile below the dam and metres off the line (iOS RiverMap.locate). */
function locate(m, lon, lat) {
  const L = m.riverLine || [];
  if (L.length < 2) return null;
  const k = Math.cos((lat * Math.PI) / 180), M = 111320;
  const xy = (p) => [(p[0] - lon) * k * M, (p[1] - lat) * M];
  let best = { mile: 0, meters: Infinity }, along = 0;
  for (let i = 0; i < L.length - 1; i++) {
    const [ax, ay] = xy(L[i]), [bx, by] = xy(L[i + 1]);
    const dx = bx - ax, dy = by - ay, len2 = dx * dx + dy * dy;
    const t = len2 > 0 ? Math.max(0, Math.min(1, -(ax * dx + ay * dy) / len2)) : 0;
    const d = Math.hypot(ax + t * dx, ay + t * dy), seg = Math.sqrt(len2);
    if (d < best.meters) best = { mile: (along + t * seg) / 1609.34, meters: d };
    along += seg;
  }
  return best;
}
const nearestPlace = (m, mile) => { let b = null; for (const p of m.points || []) if (p.mile != null && (!b || Math.abs(p.mile - mile) < Math.abs(b.mile - mile))) b = p; return b && Math.abs(b.mile - mile) <= 0.5 ? b : null; };

/** The setting around a river (true river width, creeks, roads, towns). Ships with the app, so it works offline. */
export const loadGround = (id) => fetch(new URL(`../rivers/${id}.json`, import.meta.url)).then((r) => (r.ok ? r.json() : null)).then((g) => (g?.id === id && g.river?.length ? g : null)).catch(() => null);

const areaBar = (kind) => `<i class="bar${kind === 'closed' ? ' closed' : ''}" style="background-color:${AREA_COLOR[kind] || '#f25c66'}"></i>`;
const MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const longDay = (d) => `${MONTHS[+d.slice(0, 2) - 1]} ${+d.slice(3)}`;
const seasonLine = (a) => (a.undated ? 'We could not read the dates for this rule. Treat it as in force and check AGFC.' : inSeason(a, riverDay()) ? `In force today, through ${longDay(a.season[1])}.` : `Not in force today. Starts ${longDay(a.season[0])}.`);

/** `getFeed` returns the newest feed: the map stays up while the reading behind it is refreshed, so never keep a copy.
 *  `regs` are the regulations of a river without a generation feed. */
export function mapTab(root, m, id, { getFeed, regs = null, ground = null, kbyg = '' } = {}) {
  getFeed ||= () => null;
  m = ready(m);
  const scene = buildScene(m, ground);
  const pinsKey = `pins.${id}`;
  const damTitle = m.damLabel || `${m.name} Dam`;
  let you = null, lost = false, placing = false, offered = null, selected = {}, reopen = null, fitted = true, full = false, day = riverDay();
  let view = null, size = [0, 0], lay = null, section = 0, frame = 0;
  const places = (m.points || []).map((p, i) => ({ p, i }));
  const reach = (a) => (a.toMile == null ? `Below ${esc(damTitle)}` : a.toMile < 0.1 ? `The first 100 yards below ${esc(damTitle)}` : `About mile ${mi(a.fromMile)}–${mi(a.toMile)} below ${esc(damTitle)}`);
  const legendTypes = ['ramp', 'walkin', 'youth', 'dock', 'lodge', 'shoal', 'landmark'].filter((t) => places.some(({ p }) => p.type === t && !isMouth(p)));
  const legendAreas = [...new Set((m.areas || []).map((a) => a.kind))];
  const row = (kind, key, name, sub, mile, about = false) => `<div class="row ptrow" data-${kind}="${esc(key)}" tabindex="0" role="button">${badge(sub)}<span><b class="pn">${esc(name)}</b><small>${esc(sub === 'creek' ? 'Creek mouth' : POINT_LABEL[sub] || sub)}${about ? ' · approximate' : ''}</small></span><em>${mile != null ? 'mi ' + mi(mile) : ''}</em></div>`;
  const official = (m.officialMap || []).filter((o) => /^https:\/\//.test(o.url || ''));
  const group = (title, rows) => (rows.length ? `<section class="panel"><h3 class="plain">${title}</h3>${rows.join('')}</section>` : '');
  const listed = (types) => places.filter(({ p }) => types.includes(p.type) && !isMouth(p)).map(({ p, i }) => row('i', i, p.name, typeOf(p), p.mile, estimated(p)));
  const sections = scene.sections.length ? [{ name: 'Whole river' }, ...scene.sections] : [];
  root.innerHTML = `
    <h2 class="tabtitle">Map</h2>
    ${sections.length ? `<div class="stretches" role="group" aria-label="Part of the river">${sections.map((x, i) => `<button data-s="${i}" class="${i ? '' : 'on'}" aria-pressed="${!i}">${esc(x.name)}</button>`).join('')}</div>` : ''}
    <div id="shut"></div>
    <div class="map-wrap" id="mapwrap"><div id="mapbox"></div>
      <div class="map-ctl"><button id="zin" aria-label="Zoom in">+</button><button id="zout" aria-label="Zoom out">−</button><button id="zfit" aria-label="Show the whole river">↺</button>
      <button id="full" aria-label="Fill the screen">⤢</button>
      <button id="loc" aria-label="Show my location">${icon('pin')}</button><button id="pinhere" aria-label="Save a spot where I am" hidden>⊕</button></div>
      <button id="pinmode" class="pinpill">${icon('pin')}<span>Save a spot</span></button>
      <p class="map-hint" id="hint"></p>
      <div id="detail" class="mapcard" aria-live="polite"></div></div>
    <div id="locline"></div>
    <div class="legend mapkey">${legendTypes.map((t) => `<span>${badge(t, 18)}${esc(POINT_LABEL[t] || t)}</span>`).join('')}${scene.creeks.length ? `<span>${badge('creek', 18)}Creek</span>` : ''}${legendAreas.map((k) => `<span>${areaBar(k)}${esc(AREA_LABEL[k] || k)}</span>`).join('')}${m.dam ? `<span>${badge('dam', 18)}Dam</span>` : ''}</div>
    ${kbyg}
    <div id="pins"></div>
    ${official.length ? `<section class="panel">${official.map((o) => `<p><a href="${esc(o.url)}" target="_blank" rel="noopener">${icon('doc')} ${esc(o.title)}</a></p>`).join('')}${note("Official maps open AGFC's own PDF.")}</section>` : ''}
    ${(m.areas || []).length ? `<div><h3 class="plain">Regulation areas</h3>${m.areas.map((a, i) => `<section class="panel area" data-a="${i}" tabindex="0" role="button">${areaBar(a.kind)}<div><b>${esc(a.name)}</b>${a.season || a.undated ? '<small class="when"></small>' : ''}<small>${reach(a)}${a.note ? '. ' + esc(a.note) : ''}</small></div></section>`).join('')}</div>` : ''}
    ${group('Access', listed(['ramp', 'walkin', 'youth']))}${group('Docks and lodging', listed(['dock', 'lodge']))}${group('Shoals and landmarks', listed(['shoal', 'landmark']))}
    ${group('Creeks', [...scene.creeks.filter((c) => c.mile != null).map((c) => ({ c, mile: c.mile, about: !c.point || estimated(c.point) })), ...places.filter(({ i }) => scene.orphanMouths.has(i)).map(({ p, i }) => ({ p, i, mile: p.mile, about: estimated(p) }))].sort((x, y) => x.mile - y.mile).map((x) => (x.c ? row('c', x.c.name, x.c.name, 'creek', x.mile, x.about) : row('i', x.i, x.p.name.replace(/ mouth$/, ''), 'creek', x.mile, x.about))))}
    ${note(m.note)}<p class="note tiny">River, lakes, creeks, roads and towns: ${esc(ground?.source || m.geometrySource || 'USGS National Hydrography Dataset')}. Boat ramps: AGFC access list. Some places: © OpenStreetMap contributors (ODbL) and Overture Maps Foundation.</p>`;
  const box = root.querySelector('#mapbox'), wrap = root.querySelector('#mapwrap');
  root.querySelectorAll('.ptrow, .area').forEach((r) => {
    const go = () => { const d = r.dataset; d.a != null ? showArea(m.areas[+d.a].name, true) : d.c != null ? showCreek(d.c, true) : showPoint(m.points[+d.i], true); wrap.scrollIntoView({ behavior: 'smooth', block: 'center' }); };
    r.addEventListener('click', go); r.addEventListener('keydown', (e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); go(); } });
  });

  // ---------- the picture: a canvas for the ground, page elements on top for symbols and names ----------
  box.innerHTML = `<canvas></canvas><svg class="rivermap" role="group" aria-label="${esc(m.river)} map"></svg><div class="scale"><i></i><span></span></div><div class="north" aria-hidden="true">▲<b>N</b></div>`;
  const canvas = box.querySelector('canvas'), svg = box.querySelector('svg'), bar = box.querySelector('.scale');
  const pen = globalThis.document?.createElement?.('canvas')?.getContext?.('2d');
  const widths = new Map();
  const measure = (text, font) => {
    const k = font + text;
    if (!widths.has(k)) { if (pen) pen.font = fontCss(FONTS[font]); widths.set(k, pen ? pen.measureText(text).width : text.length * FONTS[font].size * 0.55); }
    return widths.get(k);
  };
  const home = () => fit(section ? stretch(scene, scene.sections[section - 1].from, scene.sections[section - 1].to) : scene.river, ...size);
  const maxScale = 700 / MILE;
  function clampView() {
    const whole = fit(scene.river, ...size);
    view.s = Math.min(maxScale, Math.max(whole.s * 0.8, view.s));
    const xs = scene.river.map((p) => p[0]), ys = scene.river.map((p) => p[1]);
    view.x = Math.max(Math.min(...xs) - 1500, Math.min(Math.max(...xs) + 1500, view.x));
    view.y = Math.max(Math.min(...ys) - 1500, Math.min(Math.max(...ys) + 1500, view.y));
  }
  // Paper by day; the same map on slate when the device is in dark mode.
  const dark = globalThis.matchMedia?.('(prefers-color-scheme: dark)') || {};
  const tone = () => (dark.matches ? { ink: NIGHT, areaColor: AREA_NIGHT } : { ink: INK, areaColor: AREA_COLOR });
  dark.onchange = () => { if (canvas.isConnected) draw(); };
  const n1 = (v) => v.toFixed(1);
  function words(l) {
    const f = FONTS[l.font], cls = `t-${l.font}${l.sel ? ' sel' : ''}${l.town ? ' town' : ''}`, col = l.area ? ` style="fill:${tone().areaColor[l.of]}"` : '';
    if (l.angle != null) return `<text class="${cls}" transform="translate(${n1(l.x)},${n1(l.y)}) rotate(${n1((l.angle * 180) / Math.PI)})" text-anchor="middle" dy=".33em">${esc(l.lines[0])}</text>`;
    const lead = l.leader ? `<path class="lead" d="M${l.leader.map(n1).join(' ')}"/>` : '';
    return `${lead}<text class="${cls}"${col} text-anchor="${l.anchor}">${l.lines.map((t, i) => `<tspan x="${n1(l.x)}" y="${n1(l.y + l.lh * i + f.size * 0.88)}">${esc(t)}</tspan>`).join('')}</text>`;
  }
  /** Draw now. `place: false` keeps the names where they are and slides them, while a finger is moving the map. */
  function draw() {
    slid = [0, 0];   // the names are about to be placed afresh, so nothing is left to slide
    size = [box.clientWidth || 360, box.clientHeight || 420];
    // Filling the screen, the closed-today banner lies on the map: the button and the card start below it, however tall it is.
    const banner = full ? root.querySelector('#shut').offsetHeight || 0 : 0;
    wrap.style?.setProperty?.('--shut', `${banner}px`);
    const [W, H] = size;
    if (!view || fitted) view = home();
    clampView();
    drawGround(canvas, scene, view, W, H, { selected, ...tone() });
    const card = root.querySelector('#detail');
    const covered = card.innerHTML && card.offsetHeight ? [[card.offsetLeft, card.offsetTop, card.offsetLeft + card.offsetWidth, card.offsetTop + card.offsetHeight]] : [];
    lay = layout(scene, view, W, H, measure, { selected, keepClear: [[34, banner, 190, banner + 50], [W - 58, 0, W, Math.min(H, (root.querySelector('.map-ctl').offsetHeight || 280) + 14)], [0, H - 34, W < 500 ? W : 150, H], [W - 290, H - 32, W, H], [0, 0, 34, 44], ...(banner ? [[0, 0, W - 58, banner + 4]] : []), ...covered] });
    const S = toScreen(view, W, H), pins = store.get(pinsKey, []);
    const out = lay.labels.filter((l) => l.leader).map((l) => `<path class="lead" d="M${n1(l.leader[0])} ${n1(l.leader[1])}L${n1(l.leader[2])} ${n1(l.leader[3])}"/>`);
    for (const t of lay.towns) out.push(`<circle class="towndot" cx="${n1(t.x)}" cy="${n1(t.y)}" r="4"/>`);
    for (const r of lay.shields) out.push(`<g class="shield${r.us ? ' us' : ''}" transform="translate(${n1(r.x)},${n1(r.y)})"><rect x="${n1(-r.w / 2)}" y="-8.5" width="${n1(r.w)}" height="17" rx="8.5"/><text text-anchor="middle" dy=".35em">${esc(r.no)}</text></g>`);
    for (const l of lay.labels) out.push(words({ ...l, leader: null }));
    for (const k of [...lay.markers].reverse()) {
      const big = k.sel ? 1.25 : k.r / (k.kind === 'shoal' ? 6 : k.kind === 'landmark' ? 4 : k.kind === 'dock' || k.kind === 'lodge' || k.kind === 'dam' ? 10 : 11);
      out.push(`<g class="m-pt" ${k.p ? `data-i="${k.i}" tabindex="0" role="button" aria-label="${esc(k.p.name)}"` : ''} transform="translate(${n1(k.x)},${n1(k.y)}) scale(${big.toFixed(2)})">${k.sel ? '<circle r="16" class="ring"/>' : ''}${symbol(k.kind)}</g>`);
    }
    pins.forEach((pin, i) => { const [x, y] = S(scene.w([pin.lon, pin.lat])); out.push(`<g class="m-pin" data-pin="${i}" tabindex="0" role="button" aria-label="${esc(pin.name)}" transform="translate(${n1(x)},${n1(y)})"><path d="M0 0l-8-15a9 9 0 1 1 16 0z" class="pin"/></g>`); });
    if (offered) { const [x, y] = S(scene.w([offered.lon, offered.lat])); out.push(`<g class="m-pin offer" transform="translate(${n1(x)},${n1(y)})"><path d="M0 0l-8-15a9 9 0 1 1 16 0z" class="pin"/></g>`); }
    if (you) { const [x, y] = S(scene.w([you.lon, you.lat])); out.push(`<circle cx="${n1(x)}" cy="${n1(y)}" r="18" class="m-you-halo"/><circle cx="${n1(x)}" cy="${n1(y)}" r="7.5" class="m-you"/>`); }
    svg.setAttribute('viewBox', `0 0 ${W} ${H}`); svg.innerHTML = `<g>${out.join('')}</g>`;
    // Scale bar: the longest round distance that fits in 90 points.
    const step = [0.1, 0.25, 0.5, 1, 2, 5, 10, 20].filter((d) => d * lay.ppm <= (W < 500 ? 60 : 90)).pop() || 0.1;
    if (bar) bar.innerHTML = `<i style="width:${n1(step * lay.ppm)}px"></i><span>${step} mi</span>`;
    setHint();
  }
  const redraw = () => { frame ||= requestAnimationFrame(() => { frame = 0; draw(); }); };
  function refresh() { draw(); renderPins(); }
  function zoom(f, cx = size[0] / 2, cy = size[1] / 2) {
    const px = (cx - size[0] / 2) / view.s + view.x, py = (cy - size[1] / 2) / view.s + view.y;
    fitted = false; view = { ...view, s: view.s * f }; clampView();
    view.x = px - (cx - size[0] / 2) / view.s; view.y = py - (cy - size[1] / 2) / view.s;
    redraw();
  }
  function setSection(i) {
    section = i; close(false); fitted = true;
    root.querySelectorAll('.stretches button').forEach((b, k) => { b.classList.toggle('on', k === i); b.setAttribute('aria-pressed', k === i); });
    draw();
  }
  /** Bring a place into the open part of the map, closer in when it is only a speck. `long`: metres of water to make visible. */
  function reveal(at, closer, long = 0) {
    const card = root.querySelector('#detail'), [W, H] = size;
    fitted = false;
    if (closer) view.s = Math.min(maxScale, Math.max(view.s, 110 / MILE, long ? 60 / long : 0));
    const side = card.offsetWidth && card.offsetWidth < W * 0.6;
    const room = side ? [card.offsetLeft + card.offsetWidth, 0, W - 58, H] : [0, 0, W - 58, H - (card.offsetHeight || 0)];
    const [x, y] = toScreen(view, W, H)(at);
    if (closer || x < room[0] + 30 || x > room[2] - 30 || y < room[1] + 30 || y > room[3] - 30) {
      view.x = at[0] - ((room[0] + room[2]) / 2 - W / 2) / view.s; view.y = at[1] - ((room[1] + room[3]) / 2 - H / 2) / view.s;
    }
    draw();
  }

  // ---------- fingers, mouse and keys ----------
  const pts = new Map();
  let last = null, moved = false, from = null, pressT = null, slid = [0, 0];
  const local = (e) => { const r = svg.getBoundingClientRect(); return [e.clientX - r.left, e.clientY - r.top]; };
  svg.addEventListener('wheel', (e) => { e.preventDefault(); zoom(Math.exp(-Math.max(-60, Math.min(60, e.deltaY)) * (e.ctrlKey ? 0.012 : 0.004)), ...local(e)); }, { passive: false });
  // A finger is never still: it may slip this far (in pixels) and still count as a tap or a hold.
  const slack = (e) => (e.pointerType === 'mouse' ? 6 : placing ? 16 : 11);
  svg.addEventListener('contextmenu', (e) => e.preventDefault());   // a held finger saves a spot, it doesn't open the browser's menu
  // A card can open right under the finger that asked for it: the late click of that same touch must not press its buttons.
  let fromMap = false, guardT = null;
  const cardEl = root.querySelector('#detail');
  cardEl.addEventListener?.('pointerdown', () => { fromMap = false; });
  cardEl.addEventListener?.('mousedown', (e) => { if (fromMap) e.preventDefault(); });   // nor open the keyboard
  cardEl.addEventListener?.('click', (e) => { if (fromMap && e.detail) { e.stopPropagation(); e.preventDefault(); } }, true);
  svg.addEventListener('pointerdown', (e) => {
    // The first finger down means no other finger is: forget any whose lifting was never reported, or every tap after it is lost.
    if (e.isPrimary) pts.clear();
    clearTimeout(guardT); fromMap = true; globalThis.document?.activeElement?.blur?.();
    pts.set(e.pointerId, local(e));
    try { svg.setPointerCapture?.(e.pointerId); } catch { /* the finger is already gone */ }
    clearTimeout(pressT);
    if (pts.size === 1) { from = local(e); moved = false; last = null; pressT = setTimeout(() => { if (!moved && pts.size === 1) { moved = true; savePinAt(from); } }, 650); } else moved = true;
  });
  svg.addEventListener('pointermove', (e) => {
    if (!pts.has(e.pointerId)) return;
    const prev = pts.get(e.pointerId), now = local(e);
    if (pts.size === 1) {
      if (!moved && Math.hypot(now[0] - from[0], now[1] - from[1]) < slack(e)) return;
      moved = true; clearTimeout(pressT); pts.set(e.pointerId, now);
      fitted = false; view.x -= (now[0] - prev[0]) / view.s; view.y -= (now[1] - prev[1]) / view.s;
      slid = [slid[0] + now[0] - prev[0], slid[1] + now[1] - prev[1]];
      // While the map slides, the names slide with it; they are placed again when it stops.
      drawGround(canvas, scene, view, ...size, { selected, ...tone() });
      svg.querySelector('g')?.setAttribute('transform', `translate(${n1(slid[0])},${n1(slid[1])})`);
      return;
    }
    pts.set(e.pointerId, now);
    const [a, b] = [...pts.values()], d = Math.hypot(a[0] - b[0], a[1] - b[1]);
    if (last) zoom(d / last, (a[0] + b[0]) / 2, (a[1] + b[1]) / 2);
    last = d;
  });
  const up = (e, tap) => {
    if (!pts.delete(e.pointerId)) return;
    clearTimeout(pressT); last = null;
    if (pts.size) return;
    guardT = setTimeout(() => { fromMap = false; }, 400);
    slid = [0, 0];
    if (moved) { redraw(); return; }
    if (tap) tapAt(...from);
  };
  svg.addEventListener('pointerup', (e) => up(e, true)); svg.addEventListener('pointercancel', (e) => up(e, false));
  svg.addEventListener('keydown', (e) => {
    const g = e.target.closest?.('.m-pt,.m-pin');
    if (!g || (e.key !== 'Enter' && e.key !== ' ')) return;
    e.preventDefault(); g.dataset.pin != null ? showPin(+g.dataset.pin) : showPoint(m.points[+g.dataset.i]);
  });
  function tapAt(x, y) {
    if (placing) return savePinAt([x, y]);
    const S = toScreen(view, ...size), pins = store.get(pinsKey, []);
    const pin = pins.findIndex((p) => { const q = S(scene.w([p.lon, p.lat])); return Math.hypot(q[0] - x, q[1] - 14 - y) < 18; });
    if (pin >= 0) { showPin(pin); return draw(); }
    const h = hit(scene, view, ...size, lay, x, y);
    if (h?.point) showPoint(h.point); else if (h?.creek) showCreek(h.creek); else if (h?.area) showArea(h.area); else if (root.querySelector('#detail').innerHTML) close(); else offerSpot([x, y]);
  }

  // ---------- the card ----------
  const ruleBox = (name) => {
    const reg = getFeed()?.regulations || regs;
    const rs = name && globalThis.feedCheck.rules(reg) && reg.sections.find((x) => x.name === name);
    return rs ? `<div class="ptreg"><b>${icon('shield')} ${esc(rs.name)}</b>${rs.age ? `<p class="age">${icon('person')}${esc(rs.age)}</p>` : ''}${(rs.rules || []).map((r) => `<small>• ${esc(r)}</small>`).join('')}</div>` : '';
  };
  const areaLine = (mile) => areasAt(m, mile).map(({ a, edge, now }) => `<button class="near" data-area="${esc(a.name)}">${areaBar(a.kind)}<span><small>${edge ? 'At or near the edge of' : 'Inside'}${a.season ? (now ? ', in force today' : ', not in force today') : ''}</small>${esc(a.name)}</span></button>`).join('');
  const accessLines = (mile, not) => {
    const { up: u, down: d } = nearestAccess(m, mile, not);
    const one = (p, way) => (p ? `<button class="near" data-i="${m.points.indexOf(p)}">${badge(p.type, 20)}<span><small>${esc(POINT_LABEL[p.type])} ${way}</small>${esc(p.name)}</span><em>${fmt(Math.abs(p.mile - mile), 1)} mi</em></button>` : '');
    return one(u, 'upstream') + one(d, 'downstream');
  };
  const onScreen = () => { if (!full) wrap.scrollIntoView?.({ behavior: 'smooth', block: 'nearest' }); };
  function open(sel, title, sub, type, body, color = POINT_COLOR[type], kind = null) {
    // The card sits along the bottom of the map, which may be below the screen's edge when the first tap lands.
    if (!Object.keys(selected).length) onScreen();
    selected = sel; offered = null;
    const d = root.querySelector('#detail');
    d.innerHTML = `<section class="panel ptdetail" tabindex="-1" aria-label="${esc(title)}" style="border-top-color:${color || '#fff'}"><div class="gtop">${type ? badge(type, 30) : areaBar(kind)}<div><b>${esc(title)}</b><small>${sub}</small></div><button class="x" aria-label="Close">×</button></div>${body}</section>`;
    d.scrollTop = 0;
    d.querySelector('.x').onclick = () => close();
    d.querySelectorAll('.near').forEach((b) => { b.onclick = () => (b.dataset.area ? showArea(b.dataset.area) : showPoint(m.points[+b.dataset.i], true)); });
    const copy = d.querySelector('.copygps');
    if (copy) copy.onclick = async () => { try { await navigator.clipboard.writeText(copy.dataset.gps); copy.textContent = 'Copied'; } catch { copy.textContent = 'Press and hold the numbers to copy'; } };
    d.querySelector('.ptdetail')?.focus?.({ preventScroll: true });
    setHint();
  }
  function close(paint = true) { selected = {}; reopen = null; offered = null; root.querySelector('#detail').innerHTML = ''; if (paint) draw(); }
  const milesBelow = (v, about) => (v != null ? ` · ${about ? 'about ' : ''}${fmt(v, 1)} river miles below ${esc(damTitle)}` : '');
  const gpsLine = (c, about) => (c ? `<p class="gps"><small>GPS${about ? ' (approximate)' : ''}</small> <span>${gps(c)}</span> <button class="copygps" data-gps="${gps(c)}">Copy</button></p>` : '');
  // Directions only to a place you can drive to, at a published position: a wrong or mid-river spot could send someone into the water.
  const DRIVE = new Set(['ramp', 'walkin', 'youth', 'dock', 'lodge']);
  const mapLinks = (c, about, type) => (c ? `<p class="links">${!about && DRIVE.has(type) ? `${link(`https://www.google.com/maps/dir/?api=1&destination=${c[1]},${c[0]}`, 'Directions')} ` : ''}${link(`https://www.google.com/maps/search/?api=1&query=${c[1]},${c[0]}`, 'Open in Maps')}</p>${about && DRIVE.has(type) ? '<p class="note tiny">No driving directions: this position is our estimate, not a published one.</p>' : ''}` : '');
  function showPoint(p, closer = false) {
    const c = p.coord, sec = p.reg_section || p.regSection, about = estimated(p);
    reopen = () => showPoint(p);
    open({ point: p.name }, p.name, `${esc(POINT_LABEL[typeOf(p)] || p.type)}${milesBelow(p.mile, about)}`, isMouth(p) ? 'creek' : typeOf(p), `
      ${p.note ? `<p>${esc(p.note)}</p>` : ''}
      ${ruleBox(sec)}
      ${gpsLine(c, about)}${mapLinks(c, about, p.type)}
      ${areaLine(p.mile)}${accessLines(p.mile, p.name)}
      <p class="note tiny">${p.approx ? 'Position estimated' : p.fromMile ? `Placed on the river by its mile, from ${esc(p.source || 'public data')}` : `Position from ${esc(p.source || 'public data')}`}. Check posted signs and the official AGFC map. <a href="${CORRECT(p.name)}">Suggest a correction</a></p>`);
    if (c) reveal(scene.w(c), closer);
  }
  function showCreek(name, closer = false) {
    const c = scene.creeks.find((x) => x.name === name);
    if (!c) return;
    if (c.point && !isMouth(c.point)) return showPoint(c.point, closer);   // its own rules come first
    const pt = c.point, mile = pt?.mile ?? c.mile;
    const mouth = pt?.coord || (mile != null ? (({ lon, lat }) => [lon, lat])(scene.inv(...c.pts[0])) : null), about = !pt || estimated(pt);
    reopen = () => showCreek(name);
    open({ creek: name }, name, `${/River$/.test(name) ? 'River' : 'Creek'}${mile != null ? ` · meets the ${esc(m.river)} ${about ? 'about ' : ''}${fmt(mile, 1)} river miles below ${esc(damTitle)}` : ''}`, 'creek', `
      ${pt?.note ? `<p>${esc(pt.note)}</p>` : ''}
      <p>${c.side ? `Comes in on the ${c.side} side as you face downstream.` : ''}${c.miles != null ? ` About ${c.miles < 10 ? fmt(c.miles, 1) : Math.round(c.miles)} miles long.` : ''}</p>
      ${gpsLine(mouth, about)}${mapLinks(mouth, about, 'creek')}
      ${areaLine(mile)}${accessLines(mile)}
      <p class="note tiny">Creek line from the USGS National Hydrography Dataset. Rules on the creek can differ from the river; check AGFC before you fish it. <a href="${CORRECT(name)}">Suggest a correction</a></p>`);
    reveal(c.pts[0], closer);
  }
  function showArea(name, closer = false) {
    const a = (m.areas || []).find((x) => x.name === name), q = scene.areas.find((x) => x.a === a);
    if (!a) return;
    reopen = () => showArea(name);
    open({ area: name }, a.name, `${a.kind === 'closed' ? (a.season ? 'Seasonal closure' : a.undated ? 'Closed' : 'Closed all year') : esc(AREA_LABEL[a.kind] || 'Regulation area')} · ${reach(a).replace(/^About/, 'about').replace(/^The/, 'the')}`, null, `
      ${a.season || a.undated ? `<p class="when"><b>${esc(seasonLine(a))}</b></p>` : ''}${a.note ? `<p>${esc(a.note)}</p>` : ''}${ruleBox(a.reg_section || a.regSection)}
      ${otherSeasons(m, a).map((o) => `<button class="near" data-area="${esc(o.name)}">${areaBar(o.kind)}<span><small>The same water at another time of year</small>${esc(o.name)}</span></button>`).join('')}
      ${nextTo(m, a).map((o) => `<button class="near" data-area="${esc(o.name)}">${areaBar(o.kind)}<span><small>Right next to it, in force today</small>${esc(o.name)}</span></button>`).join('')}
      ${accessLines((a.fromMile + a.toMile) / 2)}
      <p class="note tiny">Ends are approximate. The posted signs and AGFC's own map decide where the area starts and stops.</p>`, AREA_COLOR[a.kind], a.kind);
    if (q) reveal(q.pts[Math.floor(q.pts.length / 2)], closer, q.pts.reduce((t, p, i) => t + (i ? Math.hypot(p[0] - q.pts[i - 1][0], p[1] - q.pts[i - 1][1]) : 0), 0));
  }
  const landAt = ([x, y]) => scene.inv((x - size[0] / 2) / view.s + view.x, (y - size[1] / 2) / view.s + view.y);
  const whereLine = (mile) => `${icon('pin')} ${mile != null ? `About mile ${fmt(mile, 1)} below ${esc(damTitle)}` : 'Off the mapped river'}`;
  const mileAt = (lat, lon) => { const l = locate(m, lon, lat); return l && l.meters < 1609 ? +l.mile.toFixed(2) : null; };
  function savePinAt(at) { const { lon, lat } = landAt(at); addPin(lat, lon); }
  /** A tap where there is nothing to open: offer to keep the spot. Nothing is saved until the button is pressed. */
  function offerSpot(at) {
    const { lon, lat } = landAt(at), d = root.querySelector('#detail');
    selected = {}; reopen = null; offered = { lat, lon };
    d.innerHTML = `<section class="panel pinedit"><div class="pinhead"><h3 class="plain">Save this spot?</h3><button id="pinyes" class="go">Save</button><button class="x" aria-label="Close">×</button></div><p class="note">${whereLine(mileAt(lat, lon))}</p></section>`;
    d.querySelector('.x').onclick = () => close();
    d.querySelector('#pinyes').onclick = () => addPin(lat, lon);
    d.scrollTop = 0; reveal(scene.w([lon, lat])); onScreen();
  }
  function addPin(lat, lon) {
    // A spot remembers the water at that moment, so only a reading that is still current is saved with it.
    const feed = getFeed();
    const c = feed && !['unknown', 'delayed'].includes(genStatus(feed)) ? feed.current : {};
    const lv = feed ? levels(feed) : {};
    const pins = store.get(pinsKey, []);
    pins.push({ name: 'My spot', note: '', lat: +lat.toFixed(5), lon: +lon.toFixed(5), at: new Date().toISOString(),
      mile: mileAt(lat, lon), release: c.release_cfs ?? null, units: c.units_equiv ?? null, lake: lv.lakeLate ? null : lv.lake ?? null });
    store.set(pinsKey, pins); placing = false; offered = null; setPlacing();
    if (store.get(pinsKey, []).length !== pins.length) {   // the browser refused to keep it (private browsing, or full): never pretend
      const d = root.querySelector('#detail');
      d.innerHTML = `<section class="panel pinedit"><div class="pinhead"><h3 class="plain">Spot not saved</h3><button class="x" aria-label="Close">×</button></div><p class="note">This browser isn't letting the app keep anything on your device. Turn off private browsing and try again.</p></section>`;
      d.querySelector('.x').onclick = () => close();
      d.scrollTop = 0; return refresh();
    }
    refresh(); showPin(pins.length - 1, true); reveal(scene.w([lon, lat])); onScreen();
  }
  const condLine = (p) => [new Date(p.at).toLocaleString('en-US', { month: 'short', day: 'numeric', year: 'numeric', hour: 'numeric', minute: '2-digit' }), p.release != null && `${fmt(p.release)} cfs`, p.units != null && `${fmt(p.units, 1)} units`, p.lake != null && `lake ${fmt(p.lake, 1)} ft`].filter(Boolean).join(' · ');
  function showPin(i, isNew = false) {
    const pin = store.get(pinsKey, [])[i];
    if (!pin) return;
    const d = root.querySelector('#detail');
    selected = {}; reopen = null; offered = null;
    d.innerHTML = `<section class="panel pinedit"><div class="pinhead"><h3 class="plain">${isNew ? 'Spot saved' : 'My spot'}</h3><button id="pinsave" class="go">Done</button><button class="x" aria-label="Close">×</button></div><input id="pinname" value="${esc(pin.name)}" maxlength="60" aria-label="Name">
      <p class="note">${whereLine(pin.mile)}<br>${icon('waves')} When saved: ${esc(condLine(pin))}</p>
      <textarea id="pinnote" rows="2" placeholder="Notes (flies, flows, what worked)">${esc(pin.note || '')}</textarea>
      <p class="links"><button id="pindel" class="danger">Delete spot</button> ${link(`https://www.google.com/maps/dir/?api=1&destination=${pin.lat},${pin.lon}`, 'Directions')}</p></section>`;
    d.scrollTop = 0;
    // Kept as it is typed, so closing the card or touching the map never loses a note.
    const keep = () => { const pins = store.get(pinsKey, []); if (!pins[i]) return; pins[i].note = d.querySelector('#pinnote').value.slice(0, 2000); pins[i].name = d.querySelector('#pinname').value.trim().slice(0, 60) || 'My spot'; store.set(pinsKey, pins); renderPins(); };
    d.querySelector('#pinname').oninput = d.querySelector('#pinnote').oninput = keep;
    d.querySelector('.x').onclick = () => close();
    d.querySelector('#pinsave').onclick = () => { keep(); d.innerHTML = ''; refresh(); };
    d.querySelector('#pindel').onclick = () => { const pins = store.get(pinsKey, []); pins.splice(i, 1); store.set(pinsKey, pins); d.innerHTML = ''; refresh(); };
  }
  function renderPins() {
    const pins = store.get(pinsKey, []).map((p, i) => ({ ...p, i })).sort((a, b) => (a.mile ?? 0) - (b.mile ?? 0));
    root.querySelector('#pins').innerHTML = `<section class="panel"><div class="ph"><h3>${icon('pin')}My spots</h3><p class="sub">🔒 Private to this device</p></div>
      ${pins.length ? pins.map((p) => `<div class="row pinrow" data-i="${p.i}"><span><b class="pn">${esc(p.name)}</b>${p.note ? `<small>${esc(p.note.slice(0, 120))}</small>` : ''}<small>${esc(condLine(p))}</small></span><em>${p.mile != null ? 'mi ' + fmt(p.mile, 1) : ''}</em></div>`).join('')
        : '<p class="note">Tap an open part of the map, or hold your finger on any part of it, to save a spot with your notes. The "Save a spot" button on the map works too. When you\'re on the river with location on, the + button saves where you\'re standing.</p>'}</section>`;
    root.querySelectorAll('.pinrow').forEach((r) => r.addEventListener('click', () => { showPin(+r.dataset.i); wrap.scrollIntoView({ behavior: 'smooth', block: 'center' }); }));
  }
  function setPlacing() {
    const b = root.querySelector('#pinmode'), t = b.querySelector?.('span');
    b.classList.toggle('on', placing); if (t) t.textContent = placing ? 'Now tap the map' : 'Save a spot';
    setHint();
  }
  function setHint() {
    const el = root.querySelector('#hint');
    el.textContent = placing ? 'Tap the map where you want to save a spot' : lay?.hidden ? `${size[0] < 500 ? 'Z' : 'Tap a place or creek · z'}oom in for ${lay.hidden} more${size[0] < 500 ? (lay.hidden === 1 ? ' place' : ' places') : ''}` : 'Tap a place or creek for details';
    el.hidden = !!root.querySelector('#detail').innerHTML && !placing;
  }
  function locLine() {
    const el = root.querySelector('#locline');
    if (!you) { el.innerHTML = watchId != null ? `<p class="locl">${lost ? 'No GPS signal yet. Still looking…' : 'Finding your location…'}</p>` : ''; return; }
    const l = locate(m, you.lon, you.lat);
    const near = l && nearestPlace(m, l.mile);
    el.innerHTML = `<p class="locl">${icon('pin')}${l && l.meters < 1609 ? `You're at about mile ${fmt(l.mile, 1)} below ${esc(damTitle)}${near ? ` · near ${esc(near.name)}` : ''}` : `You're ${fmt((l?.meters || 0) / 1609.34)} mi from the mapped ${esc(m.river)}, so you're off this map.`}<small>${lost ? `GPS signal lost. This is where you were at ${clockAt(you.at)}. Still looking…` : 'Stays on this device'}</small></p>`;
  }
  const alertNoLoc = () => { root.querySelector('#locline').innerHTML = '<p class="locl">Location is off for Arkansas Tailwaters. Turn it on in your phone\'s settings for this app.</p>'; };
  root.querySelector('#zin').onclick = () => zoom(1.5);
  root.querySelector('#zout').onclick = () => zoom(1 / 1.5);
  root.querySelector('#zfit').onclick = () => setSection(0);
  root.querySelector('#full').onclick = () => { const on = full = wrap.classList.toggle('full'); root.querySelector('#full').classList.toggle('on', on); document.body.classList.toggle('mapfull', on); draw(); };
  root.querySelectorAll('.stretches button').forEach((b) => { b.onclick = () => setSection(+b.dataset.s); });
  root.querySelector('#loc').onclick = () => {
    if (!navigator.geolocation) return alertNoLoc();
    if (watchId != null) { stopLocation(); you = null; root.querySelector('#loc').classList.remove('on'); root.querySelector('#pinhere').hidden = true; locLine(); draw(); return; }
    root.querySelector('#loc').classList.add('on'); lost = false;
    watchId = navigator.geolocation.watchPosition((p) => { lost = false; you = { lat: p.coords.latitude, lon: p.coords.longitude, at: Date.now() }; root.querySelector('#pinhere').hidden = false; locLine(); draw(); }, (e) => {
      if (e?.code !== 1) { lost = true; locLine(); return; } // no fix this time: the phone keeps trying, so the button stays on
      stopLocation(); you = null; root.querySelector('#loc').classList.remove('on'); root.querySelector('#pinhere').hidden = true; alertNoLoc(); draw(); // the person turned location off
    }, { enableHighAccuracy: true, maximumAge: 15000 });
    locLine();
  };
  root.querySelector('#pinmode').onclick = () => { placing = !placing; if (placing) close(); setPlacing(); };
  root.querySelector('#pinhere').onclick = () => { if (you) addPin(you.lat, you.lon); };
  /** Everything on the page that depends on today's date. */
  function dated() {
    root.querySelectorAll('.area').forEach((el) => { const a = m.areas[+el.dataset.a], w = el.querySelector?.('.when'); if ((a?.season || a?.undated) && w) w.textContent = seasonLine(a); });
    const shut = root.querySelector('#shut');
    shut.innerHTML = closedNow(m).map((a) => `<button class="near shut" data-area="${esc(a.name)}">${areaBar(a.kind)}<span>Closed today: ${esc(reach(a).replace(/^About/, 'about'))}<small>${a.season ? `No fishing or wading through ${longDay(a.season[1])}.` : 'We could not read its dates, so treat it as closed.'} Tap to see the rule.</small></span></button>`).join('');
    shut.querySelectorAll('.near').forEach((b) => { b.onclick = () => showArea(b.dataset.area, true); });
  }
  // The river's rules change at midnight, and a map can stay open for days: look again at that moment and on waking.
  // Also every half minute, because a computer that slept through midnight wakes with its timers behind.
  let clock = null;
  const wakes = [[globalThis.document, 'visibilitychange'], [globalThis, 'focus'], [globalThis, 'pageshow']];
  const newDay = () => {
    clearTimeout(clock);
    if (!box.isConnected) { wakes.forEach(([on, e]) => on?.removeEventListener?.(e, newDay)); return; }
    if (riverDay() !== day) { day = riverDay(); dated(); reopen ? reopen() : draw(); }
    clock = setTimeout(newDay, Math.max(1, Math.min(30_000, untilMidnight()))); clock.unref?.();
  };
  clock = setTimeout(newDay, Math.min(30_000, untilMidnight())); clock.unref?.();
  wakes.forEach(([on, e]) => on?.addEventListener?.(e, newDay));
  dated(); refresh();
  if (globalThis.ResizeObserver) { const ro = new ResizeObserver(() => { if (!box.isConnected) return ro.disconnect(); if (box.clientWidth && (box.clientWidth !== size[0] || box.clientHeight !== size[1])) draw(); }); ro.observe(box); }
}
