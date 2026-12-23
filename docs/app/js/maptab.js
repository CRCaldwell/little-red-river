// Map tab: the river map with pan/zoom, tappable points, your location and private saved spots (this device only).
import { genStatus } from './gen.js';
import { esc, panel, note, link, store, fmt } from './util.js';
import { icon } from './icons.js';
import { riverMap, unproject, POINT_LABEL, POINT_COLOR, AREA_COLOR, AREA_LABEL } from './map.js';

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

/** `getFeed` returns the newest feed: the map stays up while the reading behind it is refreshed, so never keep a copy. */
export function mapTab(root, m, id, { getFeed = () => null, kbyg = '' } = {}) {
  const pinsKey = `pins.${id}`;
  const damTitle = m.damLabel || `${m.name} Dam`;
  let you = null, placing = false, selected = null;
  const state = { vb: null };
  const legendTypes = [...new Set((m.points || []).map((p) => p.type))];
  const legendAreas = [...new Set((m.areas || []).map((a) => a.kind))];
  root.innerHTML = `
    <h2 class="tabtitle">Map</h2>
    <div class="map-wrap"><div id="mapbox"></div>
      <div class="map-ctl"><button id="zin" aria-label="Zoom in">+</button><button id="zout" aria-label="Zoom out">−</button><button id="zfit" aria-label="Reset zoom">↺</button>
      <button id="loc" aria-label="Show my location">${icon('pin')}</button><button id="pinmode" aria-label="Save a spot: tap the map">${icon('pin')}<b>+</b></button><button id="pinhere" aria-label="Save a spot where I am" hidden>⊕</button></div>
      <p class="map-hint" id="hint">Pinch to zoom · tap a dot for details</p></div>
    <div id="locline"></div>
    ${kbyg}
    <div id="detail"></div>
    <div class="legend">${legendTypes.map((t) => `<span><i style="background:${POINT_COLOR[t]}"></i>${esc(POINT_LABEL[t] || t)}</span>`).join('')}${legendAreas.map((k) => `<span><i class="bar" style="background:${AREA_COLOR[k]}"></i>${esc(AREA_LABEL[k] || k)}</span>`).join('')}<span><i class="sq"></i>Dam</span></div>
    <div id="pins"></div>
    ${(m.officialMap || []).length ? `<section class="panel">${(m.officialMap || []).map((o) => `<p><a href="${esc(o.url)}" target="_blank" rel="noopener">${icon('doc')} ${esc(o.title)}</a></p>`).join('')}${note("Official maps open AGFC's own PDF.")}</section>` : ''}
    ${(m.areas || []).length ? `<div><h3 class="plain">Regulation areas</h3>${m.areas.map((a) => `<section class="panel area"><i class="bar" style="background:${AREA_COLOR[a.kind] || '#f25c66'}"></i><div><b>${esc(a.name)}</b><small>About mile ${mi(a.fromMile)}–${mi(a.toMile)} below ${esc(damTitle)}${a.note ? '. ' + esc(a.note) : ''}</small></div></section>`).join('')}</div>` : ''}
    <section class="panel"><h3 class="plain">Access and landmarks</h3>${(m.points || []).map((p, i) => `<div class="row ptrow" data-i="${i}"><i class="dot" style="background:${POINT_COLOR[p.type] || '#fff'}"></i><span><b class="pn">${esc(p.name)}</b><small>${esc(POINT_LABEL[p.type] || p.type)}</small></span><em>${p.mile != null ? 'mi ' + mi(p.mile) : ''}</em></div>`).join('')}</section>
    ${note(m.note)}<p class="note tiny">River and lake outlines: ${esc(m.geometrySource || 'USGS National Hydrography Dataset')}.</p>`;
  const box = root.querySelector('#mapbox');
  root.querySelectorAll('.ptrow').forEach((r) => r.addEventListener('click', () => showPoint(m.points[+r.dataset.i])));

  function draw() {
    const pins = store.get(pinsKey, []);
    const r = riverMap(m, { you, pins });
    box.innerHTML = r.svg;
    const svg = box.querySelector('svg');
    state.full ||= [0, 0, r.w, r.h];
    state.vb ||= [...state.full];
    state.proj = r.proj;
    svg.setAttribute('viewBox', state.vb.join(' '));
    svg.querySelectorAll('.m-pt').forEach((g) => g.addEventListener('click', () => showPoint(m.points[+g.dataset.i])));
    svg.querySelectorAll('.m-pin').forEach((g) => g.addEventListener('click', () => showPin(+g.dataset.pin)));
    panZoom(svg);
    renderPins();
  }
  function setVB(vb) { state.vb = vb; box.querySelector('svg')?.setAttribute('viewBox', vb.join(' ')); }
  function zoom(f, cx, cy) {
    const [x, y, w, h] = state.vb;
    cx ??= x + w / 2; cy ??= y + h / 2;
    const nw = Math.min(state.full[2], Math.max(state.full[2] / 24, w / f)), nh = nw * (h / w);
    setVB([cx - (cx - x) * (nw / w), cy - (cy - y) * (nh / h), nw, nh]);
  }
  function panZoom(svg) {
    const pts = new Map();
    let last = null, moved = false, pressT = null;
    const toSvg = (e) => { const r = svg.getBoundingClientRect(); const [x, y, w, h] = state.vb; return [x + ((e.clientX - r.left) / r.width) * w, y + ((e.clientY - r.top) / r.height) * h]; };
    svg.addEventListener('wheel', (e) => { e.preventDefault(); const [cx, cy] = toSvg(e); zoom(e.deltaY < 0 ? 1.25 : 0.8, cx, cy); }, { passive: false });
    svg.addEventListener('pointerdown', (e) => {
      pts.set(e.pointerId, e); moved = false; last = null;
      if (pts.size === 1) { clearTimeout(pressT); pressT = setTimeout(() => { if (!moved) savePinAt(toSvg(e)); }, 650); }
    });
    svg.addEventListener('pointermove', (e) => {
      if (!pts.has(e.pointerId)) return;
      const prev = pts.get(e.pointerId); pts.set(e.pointerId, e);
      if (Math.hypot(e.clientX - prev.clientX, e.clientY - prev.clientY) > 2) moved = true;
      const r = svg.getBoundingClientRect(); const [x, y, w, h] = state.vb;
      if (pts.size === 1 && moved) { clearTimeout(pressT); if (!svg.hasPointerCapture(e.pointerId)) svg.setPointerCapture(e.pointerId); setVB([x - ((e.clientX - prev.clientX) / r.width) * w, y - ((e.clientY - prev.clientY) / r.height) * h, w, h]); }
      if (pts.size === 2) {
        clearTimeout(pressT);
        const [a, b] = [...pts.values()]; const d = Math.hypot(a.clientX - b.clientX, a.clientY - b.clientY);
        const mid = toSvg({ clientX: (a.clientX + b.clientX) / 2, clientY: (a.clientY + b.clientY) / 2 });
        if (last) zoom(d / last, mid[0], mid[1]);
        last = d;
      }
    });
    const up = (e) => { pts.delete(e.pointerId); clearTimeout(pressT); if (pts.size < 2) last = null; };
    svg.addEventListener('pointerup', up); svg.addEventListener('pointercancel', up);
    svg.addEventListener('click', (e) => {
      if (moved) { e.stopPropagation(); e.preventDefault(); return; }
      if (placing) { e.stopPropagation(); e.preventDefault(); savePinAt(toSvg(e)); }
    }, true);
  }
  function showPoint(p) {
    selected = p;
    const sec = p.reg_section || p.regSection;
    const rs = sec && getFeed()?.regulations?.sections?.find((x) => x.name === sec);
    const c = p.coord;
    const d = root.querySelector('#detail');
    d.innerHTML = `<section class="panel ptdetail" style="border-color:${POINT_COLOR[p.type] || '#fff'}80"><div class="gtop"><i class="dot big" style="background:${POINT_COLOR[p.type] || '#fff'}"></i><div><b>${esc(p.name)}</b><small>${esc(POINT_LABEL[p.type] || p.type)}${p.mile != null ? ` · about mile ${mi(p.mile)} below ${esc(damTitle)}` : ''}</small></div></div>
      ${p.note ? `<p>${esc(p.note)}</p>` : ''}
      ${rs ? `<div class="ptreg"><b>${icon('shield')} ${esc(rs.name)}</b>${rs.age ? `<p class="age">${icon('person')}${esc(rs.age)}</p>` : ''}${(rs.rules || []).map((r) => `<small>• ${esc(r)}</small>`).join('')}</div>` : ''}
      ${c ? `<div class="row"><b>${link(`https://www.google.com/maps/search/?api=1&query=${c[1]},${c[0]}`, 'Open in Maps')}</b><span></span><em>${link(`https://www.google.com/maps/dir/?api=1&destination=${c[1]},${c[0]}`, 'Directions')}</em></div>` : ''}
      <p class="note tiny">Position ${p.approx ? 'estimated' : `from ${esc(p.source || 'public data')}`}. Check posted signs and the official AGFC map.</p>
      <p><a href="${CORRECT(p.name)}" class="small">${icon('doc')} Suggest a correction</a></p></section>`;
    d.scrollIntoView({ behavior: 'smooth', block: 'nearest' });
  }
  function savePinAt([x, y]) {
    const { lon, lat } = unproject(state.proj, x, y);
    addPin(lat, lon);
  }
  function addPin(lat, lon) {
    const loc = locate(m, lon, lat);
    // A spot remembers the water at that moment, so only a reading that is still current is saved with it.
    const feed = getFeed();
    const c = feed && !['unknown', 'delayed'].includes(genStatus(feed)) ? feed.current : {};
    const pins = store.get(pinsKey, []);
    pins.push({ name: 'My spot', note: '', lat: +lat.toFixed(5), lon: +lon.toFixed(5), at: new Date().toISOString(),
      mile: loc && loc.meters < 1609 ? +loc.mile.toFixed(2) : null, release: c.release_cfs ?? null, units: c.units_equiv ?? null, lake: c.lake_ft ?? null });
    store.set(pinsKey, pins); placing = false; setPlacing(); draw(); showPin(pins.length - 1, true);
  }
  const condLine = (p) => [new Date(p.at).toLocaleString('en-US', { month: 'short', day: 'numeric', year: 'numeric', hour: 'numeric', minute: '2-digit' }), p.release != null && `${fmt(p.release)} cfs`, p.units != null && `${fmt(p.units, 1)} units`, p.lake != null && `lake ${fmt(p.lake, 1)} ft`].filter(Boolean).join(' · ');
  function showPin(i, isNew = false) {
    const pin = store.get(pinsKey, [])[i];
    if (!pin) return;
    const d = root.querySelector('#detail');
    d.innerHTML = `<section class="panel pinedit"><h3 class="plain">${isNew ? 'New spot' : 'My spot'}</h3><input id="pinname" value="${esc(pin.name)}" maxlength="60" aria-label="Name">
      <p class="note">${icon('pin')} ${pin.mile != null ? `About mile ${fmt(pin.mile, 1)} below ${esc(damTitle)}` : 'Off the mapped river'}<br>${icon('waves')} When saved: ${esc(condLine(pin))}</p>
      <textarea id="pinnote" rows="3" placeholder="Notes (flies, flows, what worked)">${esc(pin.note || '')}</textarea>
      <p class="links"><button id="pinsave">Save</button> <button id="pindel" class="danger">Delete spot</button> ${link(`https://www.google.com/maps/dir/?api=1&destination=${pin.lat},${pin.lon}`, 'Directions')}</p></section>`;
    d.querySelector('#pinsave').onclick = () => { const pins = store.get(pinsKey, []); pins[i].note = d.querySelector('#pinnote').value.slice(0, 2000); pins[i].name = d.querySelector('#pinname').value.trim().slice(0, 60) || 'My spot'; store.set(pinsKey, pins); d.innerHTML = ''; draw(); };
    d.querySelector('#pindel').onclick = () => { const pins = store.get(pinsKey, []); pins.splice(i, 1); store.set(pinsKey, pins); d.innerHTML = ''; draw(); };
  }
  function renderPins() {
    const pins = store.get(pinsKey, []).map((p, i) => ({ ...p, i })).sort((a, b) => (a.mile ?? 0) - (b.mile ?? 0));
    root.querySelector('#pins').innerHTML = `<section class="panel"><div class="ph"><h3>${icon('pin')}My spots</h3><p class="sub">🔒 Private to this device</p></div>
      ${pins.length ? pins.map((p) => `<div class="row pinrow" data-i="${p.i}"><span><b class="pn">${esc(p.name)}</b>${p.note ? `<small>${esc(p.note.slice(0, 120))}</small>` : ''}<small>${esc(condLine(p))}</small></span><em>${p.mile != null ? 'mi ' + fmt(p.mile, 1) : ''}</em></div>`).join('')
        : '<p class="note">Tap the pin button on the map, then tap a spot to save it with your notes. When you\'re on the river with location on, the + button saves where you\'re standing.</p>'}</section>`;
    root.querySelectorAll('.pinrow').forEach((r) => r.addEventListener('click', () => showPin(+r.dataset.i)));
  }
  function setPlacing() {
    root.querySelector('#pinmode').classList.toggle('on', placing);
    root.querySelector('#hint').textContent = placing ? 'Tap the map where you want to save a spot' : 'Pinch to zoom · tap a dot for details';
  }
  function locLine() {
    const el = root.querySelector('#locline');
    if (!you) { el.innerHTML = watchId != null ? '<p class="locl">Finding your location…</p>' : ''; return; }
    const l = locate(m, you.lon, you.lat);
    const near = l && nearestPlace(m, l.mile);
    el.innerHTML = `<p class="locl">${icon('pin')}${l && l.meters < 1609 ? `You're at about mile ${fmt(l.mile, 1)} below ${esc(damTitle)}${near ? ` · near ${esc(near.name)}` : ''}` : `You're ${fmt((l?.meters || 0) / 1609.34)} mi from the mapped ${esc(m.river)}, so you're off this map.`}<small>Stays on this device</small></p>`;
  }
  const alertNoLoc = () => { root.querySelector('#locline').innerHTML = '<p class="locl">Location is off for Arkansas Tailwaters. Turn it on in your phone\'s settings for this app.</p>'; };
  root.querySelector('#zin').onclick = () => zoom(1.5);
  root.querySelector('#zout').onclick = () => zoom(1 / 1.5);
  root.querySelector('#zfit').onclick = () => setVB([...state.full]);
  root.querySelector('#loc').onclick = () => {
    if (!navigator.geolocation) return alertNoLoc();
    if (watchId != null) { stopLocation(); you = null; root.querySelector('#loc').classList.remove('on'); root.querySelector('#pinhere').hidden = true; locLine(); draw(); return; }
    root.querySelector('#loc').classList.add('on');
    watchId = navigator.geolocation.watchPosition((p) => { you = { lat: p.coords.latitude, lon: p.coords.longitude }; root.querySelector('#pinhere').hidden = false; locLine(); draw(); }, () => { stopLocation(); root.querySelector('#loc').classList.remove('on'); alertNoLoc(); }, { enableHighAccuracy: true, maximumAge: 15000 });
    locLine();
  };
  root.querySelector('#pinmode').onclick = () => { placing = !placing; setPlacing(); };
  root.querySelector('#pinhere').onclick = () => { if (you) addPin(you.lat, you.lon); };
  draw();
}
