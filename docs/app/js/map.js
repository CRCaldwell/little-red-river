// River maps drawn from the feed's maps/<id>.json (USGS NHD geometry + sourced points), as SVG.
import { esc } from './util.js';

export const POINT_LABEL = { ramp: 'Boat ramp', walkin: 'Walk-in access', shoal: 'Shoal', youth: 'Youth fishing area', dock: 'Trout dock', lodge: 'Lodging', landmark: 'Landmark' };
export const POINT_COLOR = { ramp: '#f2f2f2', walkin: '#bfe6ff', shoal: '#8cd9cc', youth: '#ffd64d', dock: '#e0c28a', lodge: '#e0c28a', landmark: '#9fb1b8' };
export const AREA_COLOR = { cr: '#f25c66', seasonal: '#fa9e4d', special: '#ba85f2' };
export const AREA_LABEL = { cr: 'Catch-and-release', seasonal: 'Seasonal catch-and-release', special: 'Special regulations' };

export function projection(bbox, w, h, pad = 0) {
  const [x0, y0, x1, y1] = bbox;
  const k = Math.cos(((y0 + y1) / 2) * Math.PI / 180);
  const bw = (x1 - x0) * k, bh = y1 - y0;
  const s = Math.min((w - 2 * pad) / bw, (h - 2 * pad) / bh);
  const ox = w / 2 - (bw * s) / 2, oy = h / 2 - (bh * s) / 2;
  const pt = (c) => [ox + (c[0] - x0) * k * s, oy + (y1 - c[1]) * s];
  const line = (l, closed = false) => l.length ? 'M' + l.map((c) => pt(c).map((v) => v.toFixed(1)).join(',')).join('L') + (closed ? 'Z' : '') : '';
  return { pt, line, scale: s, k, bbox, ox, oy };
}

/** Small picture of lake + tailwater for the home cards. */
export function outline(m, w = 220, h = 120) {
  if (!m) return '';
  const p = projection(m.bbox, w, h, 6);
  const lake = (m.lakeOutline || []).map((poly) => `<path d="${p.line(poly, true)}" class="o-lake"/>`).join('');
  const dam = m.dam ? p.pt(m.dam) : null;
  return `<svg viewBox="0 0 ${w} ${h}" class="outline" aria-hidden="true">${lake}<path d="${p.line(m.riverLine || [])}" class="o-river"/>${dam ? `<circle cx="${dam[0].toFixed(1)}" cy="${dam[1].toFixed(1)}" r="4" class="o-dam"/>` : ''}</svg>`;
}

/** Full map. Returns SVG markup; points carry data-i for the tap handler. Extra layers: you (lon,lat) and pins. */
export function riverMap(m, { you = null, pins = [], w = 1000, h = 700 } = {}) {
  const p = projection(m.mapBbox || m.bbox, w, h, 24);
  const parts = [];
  for (const poly of m.lake || []) parts.push(`<path d="${p.line(poly, true)}" class="m-lake"/>`);
  for (const [, line] of Object.entries(m.creeks || {})) parts.push(`<path d="${p.line(line)}" class="m-creek"/>`);
  parts.push(`<path d="${p.line(m.riverLine || [])}" class="m-river-edge"/><path d="${p.line(m.riverLine || [])}" class="m-river"/>`);
  for (const a of m.areas || []) if (a.line?.length) parts.push(`<path d="${p.line(a.line)}" class="m-area" stroke="${AREA_COLOR[a.kind] || '#f25c66'}"/>`);
  if (m.dam) { const [x, y] = p.pt(m.dam); parts.push(`<rect x="${(x - 9).toFixed(1)}" y="${(y - 9).toFixed(1)}" width="18" height="18" rx="4" class="m-dam"/>`); }
  (m.points || []).forEach((pt, i) => {
    if (!pt.coord) return;
    const [x, y] = p.pt(pt.coord);
    parts.push(`<g class="m-pt" data-i="${i}" tabindex="0" role="button" aria-label="${esc(pt.name)}"><circle cx="${x.toFixed(1)}" cy="${y.toFixed(1)}" r="16" class="hit"/><circle cx="${x.toFixed(1)}" cy="${y.toFixed(1)}" r="${pt.type === 'landmark' ? 4.5 : 7}" fill="${POINT_COLOR[pt.type] || '#fff'}" class="dot"/></g>`);
  });
  // Labels: greedy placement, right of the dot then left; skipped where they would overlap (like the Apple apps).
  const boxes = [];
  const fs = 22;
  const tryPlace = (x, y, text, cls) => {
    const tw = text.length * fs * 0.52, th = fs * 1.1;
    for (const [lx, anchor] of [[x + 12, 'start'], [x - 12, 'end']]) {
      const bx = anchor === 'start' ? lx : lx - tw, b = [bx, y - th / 2, bx + tw, y + th / 2];
      if (b[0] < 0 || b[2] > w || boxes.some((o) => b[0] < o[2] && b[2] > o[0] && b[1] < o[3] && b[3] > o[1])) continue;
      boxes.push(b);
      parts.push(`<text x="${lx.toFixed(1)}" y="${(y + fs * 0.35).toFixed(1)}" text-anchor="${anchor}" class="m-label ${cls}">${esc(text)}</text>`);
      return;
    }
  };
  if (m.dam) { const [x, y] = p.pt(m.dam); tryPlace(x, y, m.damLabel || `${m.name} Dam`, 'dam'); }
  (m.points || []).filter((pt) => pt.coord).sort((a, b) => (a.type === 'landmark') - (b.type === 'landmark')).forEach((pt) => { const [x, y] = p.pt(pt.coord); tryPlace(x, y, pt.name, pt.type === 'landmark' ? 'lm' : ''); });
  pins.forEach((pin, i) => {
    const [x, y] = p.pt([pin.lon, pin.lat]);
    parts.push(`<g class="m-pin" data-pin="${i}" tabindex="0" role="button" aria-label="${esc(pin.name)}"><circle cx="${x.toFixed(1)}" cy="${y.toFixed(1)}" r="16" class="hit"/><path d="M${x.toFixed(1)},${y.toFixed(1)} l-7,-14 a8,8 0 1,1 14,0 z" class="pin"/></g>`);
  });
  if (you) {
    const [x, y] = p.pt([you.lon, you.lat]);
    parts.push(`<circle cx="${x.toFixed(1)}" cy="${y.toFixed(1)}" r="16" class="m-you-halo"/><circle cx="${x.toFixed(1)}" cy="${y.toFixed(1)}" r="7" class="m-you"/>`);
  }
  return { svg: `<svg viewBox="0 0 ${w} ${h}" class="rivermap" role="img" aria-label="${esc(m.river)} map">${parts.join('')}</svg>`, proj: p, w, h };
}

/** Inverse projection for long-press "save a spot here". */
export function unproject(p, x, y) {
  const [x0, , , y1] = p.bbox;
  return { lon: x0 + (x - p.ox) / (p.k * p.scale), lat: y1 - (y - p.oy) / p.scale };
}
