// Map tab: the river map with pan/zoom, tappable points, your location and private saved spots (this device only).
import { esc, panel, note, link, store, fmt } from './util.js';
import { riverMap, unproject, POINT_LABEL, POINT_COLOR, AREA_COLOR, AREA_LABEL } from './map.js';

let watchId = null;
export function stopLocation() { if (watchId != null) navigator.geolocation?.clearWatch(watchId); watchId = null; }

export function mapTab(root, m, id) {
  const pinsKey = `pins.${id}`;
  let you = null;
  const state = { vb: null };
  const legendTypes = [...new Set((m.points || []).map((p) => p.type))];
  const legendAreas = [...new Set((m.areas || []).map((a) => a.kind))];
  root.innerHTML = `
    <div class="map-wrap"><div id="mapbox"></div>
      <div class="map-ctl"><button id="zin" aria-label="Zoom in">+</button><button id="zout" aria-label="Zoom out">−</button><button id="zfit" aria-label="Show whole river">⤢</button><button id="loc" aria-label="Show my location">◎</button></div></div>
    <div class="legend">${legendTypes.map((t) => `<span><i style="background:${POINT_COLOR[t]}"></i>${esc(POINT_LABEL[t] || t)}</span>`).join('')}${legendAreas.map((k) => `<span><i class="bar" style="background:${AREA_COLOR[k]}"></i>${esc(AREA_LABEL[k] || k)}</span>`).join('')}<span><i class="sq"></i>Dam</span></div>
    <div id="detail"></div>
    <div id="pins"></div>
    ${note(m.note)}${note(m.geometrySource ? 'Geometry: ' + m.geometrySource : '')}
    ${(m.officialMap || []).map((o) => `<p>${link(o.url, o.title + ' ›')}</p>`).join('')}`;
  const box = root.querySelector('#mapbox');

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
    svg.addEventListener('click', (e) => { if (moved) { e.stopPropagation(); e.preventDefault(); } }, true);
  }
  function showPoint(p) {
    root.querySelector('#detail').innerHTML = `<section class="panel"><h3>${esc(p.name)}</h3><p class="muted">${esc(POINT_LABEL[p.type] || p.type)}${p.mile != null ? ` · river mile ${fmt(p.mile, 1)}` : ''}${p.approx ? ' · position approximate' : ''}</p>
      ${p.note ? `<p>${esc(p.note)}</p>` : ''}${p.coord ? `<p>${link(`https://www.google.com/maps/dir/?api=1&destination=${p.coord[1]},${p.coord[0]}`, 'Directions ›')}</p>` : ''}${note([p.source, p.access_source].filter(Boolean).join(' · '))}</section>`;
    root.querySelector('#detail').scrollIntoView({ behavior: 'smooth', block: 'nearest' });
  }
  function savePinAt([x, y]) {
    const { lon, lat } = unproject(state.proj, x, y);
    addPin(lat, lon);
  }
  function addPin(lat, lon) {
    const name = prompt('Name this spot (saved only on this device):', 'My spot');
    if (!name) return;
    const pins = store.get(pinsKey, []);
    pins.push({ name: name.slice(0, 60), note: '', lat: +lat.toFixed(5), lon: +lon.toFixed(5), at: new Date().toISOString() });
    store.set(pinsKey, pins); draw();
  }
  function showPin(i) {
    const pin = store.get(pinsKey, [])[i];
    if (!pin) return;
    const d = root.querySelector('#detail');
    d.innerHTML = `<section class="panel"><h3>${esc(pin.name)}</h3><p class="muted">Your saved spot · ${fmt(pin.lat, 5)}, ${fmt(pin.lon, 5)}</p>
      <textarea id="pinnote" rows="3" placeholder="Notes (flies, flows, what worked)">${esc(pin.note || '')}</textarea>
      <p class="links"><button id="pinsave">Save note</button> <button id="pindel" class="danger">Delete spot</button> ${link(`https://www.google.com/maps/dir/?api=1&destination=${pin.lat},${pin.lon}`, 'Directions')}</p></section>`;
    d.querySelector('#pinsave').onclick = () => { const pins = store.get(pinsKey, []); pins[i].note = d.querySelector('#pinnote').value.slice(0, 2000); store.set(pinsKey, pins); renderPins(); };
    d.querySelector('#pindel').onclick = () => { const pins = store.get(pinsKey, []); pins.splice(i, 1); store.set(pinsKey, pins); d.innerHTML = ''; draw(); };
  }
  function renderPins() {
    const pins = store.get(pinsKey, []);
    root.querySelector('#pins').innerHTML = panel('My spots', (pins.length ? pins.map((p, i) => `<div class="row pinrow" data-i="${i}"><b>${esc(p.name)}</b><span class="muted">${esc((p.note || '').slice(0, 60))}</span></div>`).join('') : '<p class="muted">Long-press the map to save a spot, or save where you are standing.</p>')
      + `<p><button id="pinhere">Save where I am</button></p>`, 'Private: kept only on this device.');
    root.querySelectorAll('.pinrow').forEach((r) => r.addEventListener('click', () => showPin(+r.dataset.i)));
    root.querySelector('#pinhere').onclick = () => navigator.geolocation?.getCurrentPosition((p) => addPin(p.coords.latitude, p.coords.longitude), () => alertNoLoc(), { enableHighAccuracy: true, timeout: 15000 });
  }
  const alertNoLoc = () => { root.querySelector('#detail').innerHTML = '<p class="banner">Location is off or unavailable. Allow location for this app to see where you are on the river.</p>'; };
  root.querySelector('#zin').onclick = () => zoom(1.5);
  root.querySelector('#zout').onclick = () => zoom(1 / 1.5);
  root.querySelector('#zfit').onclick = () => setVB([...state.full]);
  root.querySelector('#loc').onclick = () => {
    if (!navigator.geolocation) return alertNoLoc();
    stopLocation();
    watchId = navigator.geolocation.watchPosition((p) => { you = { lat: p.coords.latitude, lon: p.coords.longitude }; draw(); }, () => alertNoLoc(), { enableHighAccuracy: true, maximumAge: 15000 });
  };
  draw();
}
