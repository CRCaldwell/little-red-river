// Radar panel: NOAA's MRMS base reflectivity mosaic (the National Weather Service's own radar composite, about
// 1 km detail, a new frame every ~2 minutes) over our own basemap (basemap.json: state lines, highways and towns
// from Natural Earth and Census data, drawn here, so no map service or API key can break it), with our own lake
// and river on top. Same source and frame steps as the iPhone and Android apps.
// Latest frame by default; Play steps through the last two hours.
import { esc } from './util.js';

const WMS = 'https://opengeo.ncep.noaa.gov/geoserver/conus/conus_bref_qcd/ows';
const LAYER = 'conus_bref_qcd';
const STEP_MIN = 10;              // minutes between frames when playing
const FRAMES = 13;                // two hours of frames
const Z = 7;                      // reference Web Mercator zoom for our own pixel maths
const R = 20037508.342789244;     // half the Web Mercator world, metres
const merc = (lon, lat) => {
  const n = 256 * 2 ** Z;
  const s = Math.sin((lat * Math.PI) / 180);
  return [((lon + 180) / 360) * n, (0.5 - Math.log((1 + s) / (1 - s)) / (4 * Math.PI)) * n];
};
const toMetres = (px, py) => { const n = 256 * 2 ** Z; return [(px / n) * 2 * R - R, R - (py / n) * 2 * R]; };

let timer = null;
let basemap = null;
const loadBasemap = () => basemap || (basemap = fetch(new URL('../basemap.json', import.meta.url)).then((r) => r.json()).catch(() => null));
export function stopRadar() { if (timer) clearInterval(timer); timer = null; }

/** Frame times published by the WMS (ISO strings), newest last. */
async function frameTimes() {
  const r = await fetch(`${WMS}?service=WMS&version=1.1.1&request=GetCapabilities`, { cache: 'no-store' });
  const xml = await r.text();
  const dim = xml.match(/<(?:Dimension|Extent)\b[^>]*name="time"[^>]*>\s*(\d[^<]+)</);   // 1.1.1 lists times in <Extent>
  const all = (dim ? dim[1] : '').split(',').map((t) => t.trim()).filter(Boolean).sort();
  if (!all.length) return [];
  // One frame every STEP_MIN minutes, counting back from the newest.
  const ms = all.map((t) => Date.parse(t));
  const out = [];
  for (let k = FRAMES - 1; k >= 0; k--) {
    const want = ms[ms.length - 1] - k * STEP_MIN * 60000;
    let best = 0;
    for (let i = 1; i < ms.length; i++) if (Math.abs(ms[i] - want) < Math.abs(ms[best] - want)) best = i;
    if (!out.includes(all[best])) out.push(all[best]);
  }
  return out;
}

/** Fill `box` with the radar view centred on the river. `m` is the river's maps/<id>.json. */
export async function startRadar(box, m) {
  stopRadar();
  if (!box || !m) return;
  let frames;
  let bm;
  try { [frames, bm] = await Promise.all([frameTimes(), loadBasemap()]); } catch { frames = []; }
  if (!frames.length) { box.innerHTML = '<p class="muted">Radar is unavailable right now. Use the NWS radar link below.</p>'; return; }

  const [x0, y0, x1, y1] = m.bbox;
  let span = 3.2;                          // degrees of longitude shown; +/- change it
  const centre = m.dam || [(x0 + x1) / 2, (y0 + y1) / 2];
  let idx = frames.length - 1;

  const W = 600, H = 420;
  let view;
  function layout() {
    const [cx, cy] = merc(centre[0], centre[1]);
    const pxPerDeg = (256 * 2 ** Z) / 360;
    const scale = W / (span * pxPerDeg);   // CSS px per reference pixel
    const left = cx - W / scale / 2, top = cy - H / scale / 2;
    const fit = (box.clientWidth || W) / W;
    // The radar is one WMS image for the whole view, drawn at the screen's real pixel density.
    const [mx0, my1] = toMetres(left, top), [mx1, my0] = toMetres(left + W / scale, top + H / scale);
    const dpr = Math.min(2, window.devicePixelRatio || 1);
    const pw = Math.round(Math.min(1600, W * fit * dpr)), ph = Math.round(pw * H / W);
    view = { left, top, scale, fit, bbox: [mx0, my0, mx1, my1].map((v) => v.toFixed(0)).join(','), pw, ph };
  }
  const radarUrl = (t) => `${WMS}?service=WMS&version=1.1.1&request=GetMap&layers=${LAYER}&styles=&srs=EPSG:3857`
    + `&bbox=${view.bbox}&width=${view.pw}&height=${view.ph}&format=image/png&transparent=true&time=${encodeURIComponent(t)}`;
  const timeLabel = () => {
    const t = new Date(frames[idx]).toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit', timeZone: 'America/Chicago' });
    return idx === frames.length - 1 ? `Latest · ${t}` : t;
  };
  /** Says when the picture for this time is missing. Without it the map looks like clear sky. */
  const said = () => {
    const el = box.querySelector('.rv-none'), im = cache.get(idx);
    if (el) { el.hidden = !!im?.naturalWidth; el.textContent = im?.failed ? 'This radar picture did not load. That does not mean no rain.' : 'Loading radar…'; }
  };
  // Frames load once per view and are kept, so playback swaps finished images and the map never flickers.
  let cache = new Map();
  const frameImg = (i) => {
    let im = cache.get(i);
    if (im?.failed && Date.now() - im.asked > 15e3) im = null; // ask again
    if (!im) { im = new Image(); im.asked = Date.now(); im.alt = ''; im.className = 'rv-rain'; im.decoding = 'async'; im.onload = said; im.onerror = () => { im.failed = true; said(); }; im.src = radarUrl(frames[i]); cache.set(i, im); }
    return im;
  };
  function showFrame() {
    const slot = box.querySelector('.rv-slot');
    if (slot) { const im = frameImg(idx); if (slot.firstChild !== im) slot.replaceChildren(im); }
    const r = box.querySelector('input[type=range]'); if (r) r.value = idx;
    const l = box.querySelector('.rv-time'); if (l) l.textContent = timeLabel();
    said();
  }

  function draw() {
    layout();
    cache = new Map();
    const { left, top, scale } = view;
    const P = (c) => { const [x, y] = merc(c[0], c[1]); return [((x - left) * scale).toFixed(1), ((y - top) * scale).toFixed(1)]; };
    const line = (l, z = '') => (l?.length ? 'M' + l.map((c) => P(c).join(',')).join('L') + z : '');
    const lake = (m.lakeOutline || []).map((poly) => `<path d="${line(poly, 'Z')}" class="r-lake"/>`).join('');
    const dam = m.dam ? P(m.dam) : null;
    // Basemap layers: lines under the radar, town names above it so rain never hides them.
    const inView = (c) => { const [x, y] = P(c).map(Number); return x > -40 && x < W + 40 && y > -40 && y < H + 40; };
    const paths = (ls, cls) => (ls || []).filter((l) => l.some(inView)).map((l) => `<path d="${line(l)}" class="${cls}"/>`).join('');
    const under = bm ? `${(bm.lakes || []).filter((l) => l.some(inView)).map((l) => `<path d="${line(l, 'Z')}" class="b-lake"/>`).join('')}
      ${paths(bm.roads?.minor, 'b-road')}${paths(bm.roads?.major, 'b-hwy')}${paths(bm.states, 'b-state')}` : '';
    const placed = [];
    const fs = 11 / view.fit;                 // label size in drawing units, so text is ~11 px on screen
    const labels = bm ? bm.towns.slice().sort((a, b) => a.rank - b.rank || Math.hypot(a.lon - centre[0], a.lat - centre[1]) - Math.hypot(b.lon - centre[0], b.lat - centre[1])).map((t) => {
      const [x, y] = P([t.lon, t.lat]).map(Number);
      const size = t.rank === 1 ? fs * 1.12 : fs, w = t.name.length * size * 0.56 + size, h = size * 1.2;
      const r = [x - 3, y - h / 2, x + w, y + h / 2];
      if (r[0] < 2 || r[2] > W - 2 || r[1] < 2 || r[3] > H - 2) return '';
      const ctl = [W - 62 / view.fit, 0, W, 100 / view.fit], att = [W - 236 / view.fit, H - 15 / view.fit, W, H];   // zoom buttons, credit line
      if ([ctl, att].some((q) => r[0] < q[2] && r[2] > q[0] && r[1] < q[3] && r[3] > q[1])) return '';
      if (placed.some((q) => r[0] < q[2] && r[2] > q[0] && r[1] < q[3] && r[3] > q[1])) return '';
      placed.push(r);
      return `<circle cx="${x}" cy="${y}" r="${(size * 0.22).toFixed(1)}" class="b-dot"/><text x="${(x + size * 0.45).toFixed(1)}" y="${(y + size * 0.36).toFixed(1)}" font-size="${size.toFixed(1)}" class="b-town${t.rank === 1 ? ' big' : ''}">${esc(t.name)}</text>`;
    }).join('') : '';
    box.innerHTML = `<div class="rv" style="aspect-ratio:${W}/${H}"><div class="rv-in" style="width:${W}px;height:${H}px"><svg class="rv-under" viewBox="0 0 ${W} ${H}" width="${W}" height="${H}">${under}</svg><div class="rv-slot"></div>
      <svg viewBox="0 0 ${W} ${H}" width="${W}" height="${H}">${lake}<path d="${line(m.riverLine)}" class="r-river"/>${dam ? `<circle cx="${dam[0]}" cy="${dam[1]}" r="4" class="r-dam"/>` : ''}${labels}</svg></div><p class="rv-none" hidden></p>
      <div class="map-ctl"><button data-z="in" aria-label="Zoom in">+</button><button data-z="out" aria-label="Zoom out">−</button></div>
      <div class="rv-attr">Radar: <a href="https://www.nssl.noaa.gov/projects/mrms/" target="_blank" rel="noopener">NOAA MRMS</a> · Map: Natural Earth, U.S. Census</div></div>
      <div class="rv-ctl"><button id="rplay" aria-label="${timer ? 'Pause' : 'Play the last 2 hours'}">${timer ? 'Pause' : 'Play'}</button>
      <input type="range" min="0" max="${frames.length - 1}" value="${idx}" aria-label="Radar time"><span class="rv-time">${timeLabel()}</span></div>`;
    // Scale the fixed-size drawing to the panel width.
    const inner = box.querySelector('.rv-in');
    inner.style.transform = `scale(${box.clientWidth / W})`;
    showFrame();
    const play = box.querySelector('#rplay');
    const setPlay = () => { play.textContent = timer ? 'Pause' : 'Play'; play.setAttribute('aria-label', timer ? 'Pause' : 'Play the last 2 hours'); };
    play.onclick = () => {
      if (timer) { stopRadar(); setPlay(); return; }
      frames.forEach((_, i) => frameImg(i));            // start loading every frame
      timer = setInterval(() => {
        if (!box.isConnected) return stopRadar();
        const next = (idx + 1) % frames.length;
        if (!frameImg(next).complete && !frameImg(next).failed) return; // wait for a slow frame instead of showing a gap
        idx = next; showFrame();
      }, 700);
      setPlay();
    };
    box.querySelector('input').oninput = (e) => { stopRadar(); setPlay(); idx = +e.target.value; showFrame(); };
    box.querySelectorAll('[data-z]').forEach((b) => { b.onclick = () => { span = Math.min(8, Math.max(0.8, span * (b.dataset.z === 'in' ? 0.7 : 1.4))); draw(); }; });
  }
  draw();
  window.addEventListener('resize', () => box.isConnected && draw(), { once: true });
}
