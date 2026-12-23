// Paints the ground under the river map: land, lakes, creeks, the river at its true width, regulation bands and roads.
// Paths are kept in metres and drawn through one transform, so moving and zooming only redraws, never recomputes.
export const INK = { land: '#ebe3d3', water: '#5d9fb3', shore: '#3f7f94', creek: '#6aa5b6', us: '#4a4437', ar: '#7b7363', lane: '#c0b49b', halo: '#f6f0e3' };
export const fontCss = (f) => `${f.italic ? 'italic ' : ''}${f.weight} ${f.size}px ${f.serif ? 'Georgia, "Iowan Old Style", "Noto Serif", serif' : 'system-ui, -apple-system, "Segoe UI", Roboto, sans-serif'}`;

const cache = new WeakMap();
function paths(scene) {
  let p = cache.get(scene);
  if (p) return p;
  const add = (path, pts, close) => { pts.forEach((c, i) => (i ? path.lineTo(c[0], c[1]) : path.moveTo(c[0], c[1]))); if (close) path.closePath(); return path; };
  const all = (list, close) => list.reduce((path, l) => add(path, l, close), new Path2D());
  p = {
    lakes: all(scene.lakes.flatMap((l) => l.rings), true), wide: all(scene.wide, true), banks: all(scene.banks.flat(), true),
    river: all([scene.river]), creeks: scene.creeks.map((c) => ({ c, path: all([c.pts]) })), lanes: all(scene.lanes),
    us: all(scene.roads.filter((r) => r.kind === 'us').flatMap((r) => r.pts)), ar: all(scene.roads.filter((r) => r.kind !== 'us').flatMap((r) => r.pts)),
    areas: scene.areas.map(({ a, pts }) => ({ a, path: all([pts]) })),
  };
  cache.set(scene, p);
  return p;
}

export function drawGround(canvas, scene, view, W, H, { selected = {}, areaColor }) {
  const ctx = canvas.getContext?.('2d');
  if (!ctx) return;
  const dpr = Math.min(3, globalThis.devicePixelRatio || 1);
  if (canvas.width !== Math.round(W * dpr) || canvas.height !== Math.round(H * dpr)) { canvas.width = Math.round(W * dpr); canvas.height = Math.round(H * dpr); }
  ctx.setTransform(1, 0, 0, 1, 0, 0);
  ctx.fillStyle = INK.land; ctx.fillRect(0, 0, canvas.width, canvas.height);
  const k = view.s * dpr, px = 1 / view.s, ppm = view.s * 1609.344, p = paths(scene);
  ctx.setTransform(k, 0, 0, k, canvas.width / 2 - view.x * k, canvas.height / 2 - view.y * k);
  ctx.lineJoin = ctx.lineCap = 'round';
  const stroke = (path, color, w) => { ctx.strokeStyle = color; ctx.lineWidth = w * px; ctx.stroke(path); };
  const fill = (path, color) => { ctx.fillStyle = color; ctx.fill(path, 'evenodd'); };
  if (ppm >= 45) stroke(p.lanes, INK.lane, ppm > 150 ? 2.4 : 1.4);
  const wide = scene.width * view.s, line = Math.max(4, Math.min(wide * 0.5, 14));
  stroke(p.river, INK.shore, line + 1.6);   // under the lakes, so no bank line runs through them
  fill(p.lakes, INK.water); stroke(p.lakes, INK.shore, 0.8);
  for (const { c, path } of p.creeks) {
    const sel = c.name === selected.creek, big = (c.miles ?? 99) >= 25;
    if (sel) stroke(path, '#fffaf0', 7);
    stroke(path, sel ? INK.shore : INK.creek, sel ? 3.5 : big ? 2.4 : (c.miles ?? 9) >= 8 ? 1.7 : 1.2);
  }
  fill(p.wide, INK.water);
  // Regulation areas: a colored band along both banks, with the river drawn over it.
  for (const { a, path } of p.areas) {
    if (a.name === selected.area) stroke(path, '#fffaf0', Math.max(line, wide) + 18);
    stroke(path, areaColor[a.kind] || areaColor.cr, Math.max(line, wide) + 9);
  }
  if (scene.banks.length) { stroke(p.banks, INK.shore, 1.4); fill(p.banks, INK.water); }
  if (wide < 9 || !scene.banks.length) stroke(p.river, INK.water, line);
  for (const [path, color, w] of [[p.ar, INK.ar, 1.8], [p.us, INK.us, 2.8]]) { stroke(path, INK.halo, w + 2); stroke(path, color, w); }
}
