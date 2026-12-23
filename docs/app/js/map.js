// Names, colours and symbols shared by the river map, its key and its lists, and the small outline on the home cards.

export const POINT_LABEL = { ramp: 'Boat ramp', walkin: 'Walk-in access', shoal: 'Shoal', youth: 'Youth fishing area', dock: 'Trout dock', lodge: 'Lodging', landmark: 'Landmark', dam: 'Dam' };
export const POINT_COLOR = { ramp: '#24506b', walkin: '#a4372a', shoal: '#2f8f86', youth: '#b67a00', dock: '#7a5a2b', lodge: '#7a5a2b', landmark: '#6b6455', creek: '#4f93a8', dam: '#3a352c' };
export const AREA_COLOR = { closed: '#7c1622', cr: '#d63f4c', seasonal: '#e8862a', special: '#8a55c8' };
export const AREA_NIGHT = { closed: '#ff5563', cr: '#ff6f79', seasonal: '#ff9f45', special: '#bb93f2' };
export const AREA_LABEL = { closed: 'Closed to fishing and wading', cr: 'Catch-and-release', seasonal: 'Seasonal catch-and-release', special: 'Special regulations' };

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

/** The dot in front of a place in lists and cards: the same badge the map uses. */
export function badge(type, size = 22) {
  return `<svg class="badge" width="${size}" height="${size}" viewBox="-12 -12 24 24" aria-hidden="true">${symbol(type)}</svg>`;
}
/** One map symbol around 0,0, about 22 across. Access is a filled badge, water features are plain shapes. */
export function symbol(type) {
  const c = POINT_COLOR[type] || POINT_COLOR.landmark, g = GLYPH[type];
  if (type === 'dam') return `<rect x="-10" y="-6" width="20" height="12" rx="2" fill="#3a352c" stroke="#fffaf0" stroke-width="1.5"/><path d="M-6-6v12M-2-6v12M2-6v12M6-6v12" stroke="#fffaf0" stroke-width="1"/>`;
  if (type === 'shoal') return `<path d="M0-7L7 0L0 7L-7 0Z" fill="${c}" stroke="#fffaf0" stroke-width="1.6"/>`;
  if (type === 'landmark') return `<circle r="4" fill="#fffaf0" stroke="${c}" stroke-width="2"/>`;
  if (type === 'creek') return `<path d="M-10 6C-6-2-3 7 1-1S7-5 10-8" fill="none" stroke="${c}" stroke-width="3" stroke-linecap="round"/>`;
  const shape = type === 'walkin' ? '<path d="M0-11.5L11.5 9.5H-11.5Z" stroke-linejoin="round"' : type === 'dock' || type === 'lodge' ? '<rect x="-10" y="-10" width="20" height="20" rx="4"' : '<circle r="10.5"';
  return `${shape} fill="${c}" stroke="#fffaf0" stroke-width="1.6"/>${g || ''}`;
}
const w = 'fill="none" stroke="#fffaf0" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"';
const GLYPH = {
  ramp: `<path d="M-6 2.2H6L4 5.6H-4ZM-.6 0V-6L4 0Z" fill="#fffaf0"/>`,
  walkin: `<circle cy="-3.2" r="1.7" fill="#fffaf0"/><path d="M0-1V3L-2.4 7M0 3L2.4 7M-2.8 1.6L0-.4L2.8 1.6" ${w}/>`,
  dock: `<path d="M-6-2.5H6M-4-2.5V5M0-2.5V5M4-2.5V5" ${w}/>`,
  lodge: `<path d="M-6 5V-4M-6 2H6V5M6 2V0Q6-1.5 4-1.5H-2V2" ${w}/>`,
  youth: `<path d="M0-6.6L1.9-2.3L6.5-1.9L3 1.1L4.1 5.7L0 3.2L-4.1 5.7L-3 1.1L-6.5-1.9L-1.9-2.3Z" fill="#fffaf0"/>`,
};
