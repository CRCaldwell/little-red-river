// Radar panel: RainViewer radar tiles over a CARTO/OpenStreetMap basemap (state lines, roads, towns), with our
// own lake and river on top, like the Apple apps' radar over Apple Maps. Latest frame by default; Play steps through the last two hours.
import { esc } from './util.js';
import { icon } from './icons.js';

const API = 'https://api.rainviewer.com/public/weather-maps.json';
const Z = 7;                      // RainViewer's free tiles stop at zoom 7
const merc = (lon, lat) => {
  const n = 256 * 2 ** Z;
  const s = Math.sin((lat * Math.PI) / 180);
  return [((lon + 180) / 360) * n, (0.5 - Math.log((1 + s) / (1 - s)) / (4 * Math.PI)) * n];
};

let timer = null;
export function stopRadar() { if (timer) clearInterval(timer); timer = null; }

/** Fill `box` with the radar view centred on the river. `m` is the river's maps/<id>.json. */
export async function startRadar(box, m) {
  stopRadar();
  if (!box || !m) return;
  let frames;
  try {
    const r = await fetch(API, { cache: 'no-store' });
    const j = await r.json();
    frames = (j.radar?.past || []).map((f) => ({ url: `${j.host}${f.path}`, time: f.time }));
  } catch { frames = []; }
  if (!frames.length) { box.innerHTML = '<p class="muted">Radar is unavailable right now. Use the NWS radar link below.</p>'; return; }

  const [x0, y0, x1, y1] = m.bbox;
  let span = 3.2;                          // degrees of longitude shown; +/- change it
  const centre = m.dam || [(x0 + x1) / 2, (y0 + y1) / 2];
  let idx = frames.length - 1;

  // Basemap: CARTO dark tiles from OpenStreetMap data (free, no key), drawn sharper than the radar.
  // Roads, water and state lines go under the radar; town names go on top so rain never hides them.
  const CARTO = (style, z, x, y) => `https://${'abcd'[(x + y) % 4]}.basemaps.cartocdn.com/${style}/${z}/${x}/${y}@2x.png`;
  const W = 600, H = 420;
  let view;
  function layout() {
    const [cx, cy] = merc(centre[0], centre[1]);
    const pxPerDeg = (256 * 2 ** Z) / 360;
    const scale = W / (span * pxPerDeg);   // CSS px per z7 tile px
    const left = cx - W / scale / 2, top = cy - H / scale / 2;
    const grid = (z) => {                   // tiles at zoom z covering the view, with CSS placement
      const k = 2 ** (z - Z), sz = 256 / k * scale, out = [];
      for (let tx = Math.floor(left * k / 256); tx <= Math.floor((left + W / scale) * k / 256); tx++) {
        for (let ty = Math.floor(top * k / 256); ty <= Math.floor((top + H / scale) * k / 256); ty++) {
          out.push({ x: tx, y: ty, css: `left:${((tx * 256 / k - left) * scale).toFixed(1)}px;top:${((ty * 256 / k - top) * scale).toFixed(1)}px;width:${(sz + 0.5).toFixed(1)}px;height:${(sz + 0.5).toFixed(1)}px` });
        }
      }
      return out;
    };
    const fit = (box.clientWidth || W) / W;  // on-screen size, so town labels show near their normal size
    const bz = Math.min(11, Math.max(Z, Z + Math.round(Math.log2(scale * fit))));
    view = { left, top, scale, radar: grid(Z), base: grid(bz), bz };
  }
  const radarImgs = () => view.radar.map((t) => `<img alt="" class="rv-rain" data-x="${t.x}" data-y="${t.y}" src="${esc(`${frames[idx].url}/512/${Z}/${t.x}/${t.y}/2/1_1.png`)}" style="${t.css}">`).join('');
  const baseImgs = (style, cls) => view.base.map((t) => `<img alt="" class="${cls}" src="${CARTO(style, view.bz, t.x, t.y)}" style="${t.css}" onerror="this.remove()">`).join('');
  const timeLabel = () => {
    const t = new Date(frames[idx].time * 1000).toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit', timeZone: 'America/Chicago' });
    return idx === frames.length - 1 ? `Latest · ${t}` : t;
  };
  // Changing frames swaps only the radar tiles, so the map underneath never flickers.
  function showFrame() {
    box.querySelectorAll('.rv-rain').forEach((im) => { im.src = `${frames[idx].url}/512/${Z}/${im.dataset.x}/${im.dataset.y}/2/1_1.png`; });
    const r = box.querySelector('input[type=range]'); if (r) r.value = idx;
    const l = box.querySelector('.rv-time'); if (l) l.textContent = timeLabel();
  }

  function draw() {
    layout();
    const { left, top, scale } = view;
    const P = (c) => { const [x, y] = merc(c[0], c[1]); return [((x - left) * scale).toFixed(1), ((y - top) * scale).toFixed(1)]; };
    const line = (l, z = '') => (l?.length ? 'M' + l.map((c) => P(c).join(',')).join('L') + z : '');
    const lake = (m.lakeOutline || []).map((poly) => `<path d="${line(poly, 'Z')}" class="r-lake"/>`).join('');
    const dam = m.dam ? P(m.dam) : null;
    box.innerHTML = `<div class="rv" style="aspect-ratio:${W}/${H}"><div class="rv-in" style="width:${W}px;height:${H}px">${baseImgs('dark_nolabels', 'rv-base')}${radarImgs()}
      <svg viewBox="0 0 ${W} ${H}" width="${W}" height="${H}">${lake}<path d="${line(m.riverLine)}" class="r-river"/>${dam ? `<circle cx="${dam[0]}" cy="${dam[1]}" r="4" class="r-dam"/>` : ''}</svg>${baseImgs('dark_only_labels', 'rv-lbl')}</div>
      <div class="map-ctl"><button data-z="in" aria-label="Zoom in">+</button><button data-z="out" aria-label="Zoom out">−</button></div>
      <div class="rv-attr">© <a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noopener">OpenStreetMap</a> © <a href="https://carto.com/attributions" target="_blank" rel="noopener">CARTO</a> · <a href="https://www.rainviewer.com/" target="_blank" rel="noopener">RainViewer</a></div></div>
      <div class="rv-ctl"><button id="rplay" aria-label="${timer ? 'Pause' : 'Play the last 2 hours'}">${timer ? 'Pause' : 'Play'}</button>
      <input type="range" min="0" max="${frames.length - 1}" value="${idx}" aria-label="Radar time"><span class="rv-time">${timeLabel()}</span></div>`;
    // Scale the fixed-size drawing to the panel width.
    const inner = box.querySelector('.rv-in');
    inner.style.transform = `scale(${box.clientWidth / W})`;
    const play = box.querySelector('#rplay');
    const setPlay = () => { play.textContent = timer ? 'Pause' : 'Play'; play.setAttribute('aria-label', timer ? 'Pause' : 'Play the last 2 hours'); };
    play.onclick = () => {
      if (timer) { stopRadar(); setPlay(); return; }
      timer = setInterval(() => { if (!box.isConnected) return stopRadar(); idx = (idx + 1) % frames.length; showFrame(); }, 700);
      setPlay();
    };
    box.querySelector('input').oninput = (e) => { stopRadar(); setPlay(); idx = +e.target.value; showFrame(); };
    box.querySelectorAll('[data-z]').forEach((b) => { b.onclick = () => { span = Math.min(8, Math.max(1.2, span * (b.dataset.z === 'in' ? 0.7 : 1.4))); draw(); }; });
  }
  draw();
  window.addEventListener('resize', () => box.isConnected && draw(), { once: true });
}
