// Radar panel: RainViewer radar tiles with our own lake and river drawn on top (the Apple apps put the same
// tiles over Apple Maps). Latest frame by default; Play steps through the last two hours.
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
  let span = 2.6;                          // degrees of longitude shown; +/- change it
  const centre = m.dam || [(x0 + x1) / 2, (y0 + y1) / 2];
  let idx = frames.length - 1;

  function draw() {
    const W = 600, H = 420;
    const [cx, cy] = merc(centre[0], centre[1]);
    const pxPerDeg = (256 * 2 ** Z) / 360;
    const scale = W / (span * pxPerDeg);   // CSS px per tile px
    const left = cx - W / scale / 2, top = cy - H / scale / 2;
    const tiles = [];
    for (let tx = Math.floor(left / 256); tx <= Math.floor((left + W / scale) / 256); tx++) {
      for (let ty = Math.floor(top / 256); ty <= Math.floor((top + H / scale) / 256); ty++) tiles.push([tx, ty]);
    }
    const P = (c) => { const [x, y] = merc(c[0], c[1]); return [((x - left) * scale).toFixed(1), ((y - top) * scale).toFixed(1)]; };
    const line = (l, z = '') => (l?.length ? 'M' + l.map((c) => P(c).join(',')).join('L') + z : '');
    const lake = (m.lakeOutline || []).map((poly) => `<path d="${line(poly, 'Z')}" class="r-lake"/>`).join('');
    const dam = m.dam ? P(m.dam) : null;
    const f = frames[idx];
    const imgs = tiles.map(([tx, ty]) => `<img alt="" src="${esc(`${f.url}/256/${Z}/${tx}/${ty}/2/1_1.png`)}" style="left:${((tx * 256 - left) * scale).toFixed(1)}px;top:${((ty * 256 - top) * scale).toFixed(1)}px;width:${(256 * scale).toFixed(1)}px;height:${(256 * scale).toFixed(1)}px">`).join('');
    const t = new Date(f.time * 1000).toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit', timeZone: 'America/Chicago' });
    box.innerHTML = `<div class="rv" style="aspect-ratio:${W}/${H}"><div class="rv-in" style="width:${W}px;height:${H}px">${imgs}
      <svg viewBox="0 0 ${W} ${H}" width="${W}" height="${H}">${lake}<path d="${line(m.riverLine)}" class="r-river"/>${dam ? `<circle cx="${dam[0]}" cy="${dam[1]}" r="4" class="r-dam"/>` : ''}</svg></div>
      <div class="map-ctl"><button data-z="in" aria-label="Zoom in">+</button><button data-z="out" aria-label="Zoom out">−</button></div></div>
      <div class="rv-ctl"><button id="rplay" aria-label="${timer ? 'Pause' : 'Play the last 2 hours'}">${timer ? 'Pause' : 'Play'}</button>
      <input type="range" min="0" max="${frames.length - 1}" value="${idx}" aria-label="Radar time"><span>${idx === frames.length - 1 ? `Latest · ${t}` : t}</span></div>`;
    // Scale the fixed-size drawing to the panel width.
    const inner = box.querySelector('.rv-in');
    const fit = () => { inner.style.transform = `scale(${box.clientWidth / W})`; };
    fit();
    box.querySelector('#rplay').onclick = () => {
      if (timer) { stopRadar(); draw(); return; }
      timer = setInterval(() => { if (!box.isConnected) return stopRadar(); idx = (idx + 1) % frames.length; draw(); }, 700);
      draw();
    };
    box.querySelector('input').oninput = (e) => { stopRadar(); idx = +e.target.value; draw(); };
    box.querySelectorAll('[data-z]').forEach((b) => { b.onclick = () => { span = Math.min(6, Math.max(1.2, span * (b.dataset.z === 'in' ? 0.7 : 1.4))); draw(); }; });
  }
  draw();
  window.addEventListener('resize', () => box.isConnected && draw(), { once: true });
}
