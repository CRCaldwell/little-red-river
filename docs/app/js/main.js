// Arkansas Tailwaters web app (Android via Google Play, Windows, any browser). Reads the same feed as the Apple apps.
import { esc, feed, tryFeed, clearFeedMemo, fmt, ago, panel, note, link } from './util.js';
import { genStatus, nextGeneration, windowSummary } from './gen.js';
import { outline } from './map.js';
import { statusPill, nowTab, scheduleTab, forecastTab, lakeTab, weatherTab, gaugesPanel, waterTempPanel } from './river.js';
import { fishingTab, regulationsTab, guidesTab, safetyTab, researchTab } from './fishing.js';
import { mapTab, stopLocation } from './maptab.js';

const app = document.getElementById('app');
const DAM_TABS = [['now', 'Now'], ['weather', 'Weather'], ['schedule', 'Schedule'], ['generation', 'Generation'], ['lake', 'Lake'], ['map', 'Map'], ['fishing', 'Fishing'], ['regulations', 'Regulations'], ['safety', 'Know before you go'], ['guides', 'Guides'], ['research', 'Research']];
const WATER_TABS = [['now', 'Now'], ['weather', 'Weather'], ['map', 'Map'], ['fishing', 'Hatches'], ['regulations', 'Regulations'], ['safety', 'Know before you go']];
const TITLE = { greers_ferry: 'Little Red River', bull_shoals: 'White River', norfork: 'North Fork River', beaver: 'White River (Beaver)' };
const SUB = { greers_ferry: 'Greers Ferry Dam', bull_shoals: 'Bull Shoals Dam', norfork: 'Norfork Dam', beaver: 'Beaver Dam' };

let index = null;
let renderSeq = 0;

async function loadIndex() {
  index = await feed('index.json', 120);
  return index;
}

function header(title, back = false, sub = '') {
  return `<header class="top">${back ? '<a href="#/" class="back" aria-label="All rivers">‹</a>' : ''}<div><h1>${esc(title)}</h1>${sub ? `<p class="sub">${esc(sub)}</p>` : ''}</div>
    <button class="icon" id="refresh" aria-label="Refresh">↻</button>${back ? '' : '<a class="icon" href="#/about" aria-label="About">i</a>'}</header>`;
}

// ---------- Home ----------
async function home(seq) {
  app.innerHTML = header('Arkansas Tailwaters', false, 'Generation, flows & trout fishing') + '<div class="loading">Loading…</div>';
  let idx;
  try { idx = await loadIndex(); } catch (e) { return failed(e); }
  const [feeds, maps] = await Promise.all([
    Promise.all(idx.dams.map((d) => tryFeed(`${d.id}.json`))),
    Promise.all([...idx.dams, ...(idx.trout_waters || [])].map((d) => tryFeed(`maps/${d.id}.json`, 3600))),
  ]);
  if (seq !== renderSeq) return;
  const cards = idx.dams.map((d, i) => {
    const f = feeds[i];
    if (!f) return `<a class="card" href="#/r/${esc(d.id)}/now"><div class="card-txt"><h2>${esc(TITLE[d.id] || d.river)}</h2><p class="sub">${esc(d.name)} Dam</p><p class="muted">Data unavailable</p></div>${outline(maps[i])}</a>`;
    const st = genStatus(f);
    return `<a class="card st-${st}" href="#/r/${esc(d.id)}/now"><div class="card-txt"><h2>${esc(TITLE[d.id] || d.river)}</h2><p class="sub">${esc(SUB[d.id] || d.name + ' Dam')}</p>
      ${statusPill(st, st === 'on' ? `${fmt(f.current.units_equiv, 1)} units` : '')}
      <div class="mini"><span><small>Release</small><b>${fmt(f.current.release_cfs)} cfs</b></span><span><small>Lake</small><b>${fmt(f.current.lake_ft, 1)} ft</b></span></div>
      <p class="next">Next: ${esc(windowSummary(nextGeneration(f)))}</p></div>${outline(maps[i])}</a>`;
  }).join('');
  const waters = (idx.trout_waters || []).map((w, i) => `<a class="card small" href="#/w/${esc(w.id)}/now"><div class="card-txt"><h2>${esc(w.name)}</h2><p class="sub">${esc(w.subtitle)}</p><p class="muted">${esc(w.season)}${w.kind === 'spring_fed' ? ' · no generation (spring-fed)' : ''}</p></div>${outline(maps[idx.dams.length + i])}</a>`).join('');
  app.innerHTML = header('Arkansas Tailwaters', false, 'Generation, flows & trout fishing')
    + `<div class="cards">${cards}</div><h2 class="section">More trout water</h2><div class="cards">${waters}</div>`
    + `<p class="foot">Updated ${esc(ago(idx.generated_at))} · <a href="#/about">About, privacy &amp; sources</a></p>`;
  wireRefresh();
}

// ---------- River (dam) ----------
async function river(seq, id, tab) {
  stopLocation();
  const title = TITLE[id] || id;
  app.innerHTML = header(title, true, SUB[id]) + tabBar(DAM_TABS, `#/r/${id}`, tab) + '<main id="tab" class="tab"><div class="loading">Loading…</div></main>';
  wireRefresh(); centerTab();
  const el = app.querySelector('#tab');
  let f;
  try { f = await feed(`${id}.json`); } catch (e) { return failed(e, el); }
  if (seq !== renderSeq) return;
  switch (tab) {
    case 'now': el.innerHTML = nowTab(f, id); waterTempPanel(id).then((h) => { if (seq === renderSeq) { const w = el.querySelector('#watertemp'); if (w) w.innerHTML = h; } }); break;
    case 'schedule': el.innerHTML = scheduleTab(f); break;
    case 'generation': el.innerHTML = forecastTab(f); break;
    case 'lake': el.innerHTML = lakeTab(f); break;
    case 'weather': el.innerHTML = await weatherTab(id, f.dam.lat, f.dam.lon); break;
    case 'fishing': el.innerHTML = await fishingTab(f, id); break;
    case 'regulations': el.innerHTML = regulationsTab(f.regulations); break;
    case 'guides': el.innerHTML = await guidesTab(id); break;
    case 'safety': el.innerHTML = await safetyTab(id); break;
    case 'research': el.innerHTML = researchTab(f.research); break;
    case 'map': { const m = await feed(`maps/${id}.json`, 3600); if (seq === renderSeq) mapTab(el, m, id); break; }
    default: location.hash = `#/r/${id}/now`;
  }
}

// ---------- Ouachita / Spring River (no generation schedule) ----------
async function water(seq, id, tab) {
  stopLocation();
  app.innerHTML = header('…', true) + tabBar(WATER_TABS, `#/w/${id}`, tab) + '<main id="tab" class="tab"><div class="loading">Loading…</div></main>';
  wireRefresh(); centerTab();
  const el = app.querySelector('#tab');
  let fi;
  try { fi = await feed(`fishing/${id}.json`, 3600); } catch (e) { return failed(e, el); }
  if (seq !== renderSeq) return;
  const w = fi.water || {};
  app.querySelector('header.top div').innerHTML = `<h1>${esc(w.name)}</h1><p class="sub">${esc(w.subtitle || '')}</p>`;
  switch (tab) {
    case 'now': {
      const reaches = (fi.map?.reaches || []).map((r) => `<div class="report"><b>${esc(r.name)}</b>${r.dam ? `<p class="muted">${esc(r.dam)}</p>` : ''}${r.generation_phone ? `<p>Generation info: <a href="tel:${esc(r.generation_phone.replace(/[^0-9]/g, ''))}">${esc(r.generation_phone)}</a></p>` : ''}${r.note ? note(r.note) : ''}</div>`).join('');
      el.innerHTML = `<p class="banner info">${esc(w.kind === 'spring_fed' ? 'Spring-fed river: flows are steady and there is no generation schedule.' : 'No public generation schedule here. Call the generation line before you wade, and watch the water.')}</p>
        <p><b>Season:</b> ${esc(w.season || '')}</p>${await gaugesPanel(fi.map?.gauges)}${reaches ? panel('Reaches', reaches) : ''}<div id="watertemp"></div>
        ${(fi.map?.links || []).map((l) => `<p>${link(l.url, l.title + ' ›')}</p>`).join('')}`;
      waterTempPanel(id).then((h) => { if (seq === renderSeq) { const x = el.querySelector('#watertemp'); if (x) x.innerHTML = h; } });
      break;
    }
    case 'weather': el.innerHTML = await weatherTab(id, w.lat, w.lon); break;
    case 'fishing': el.innerHTML = await fishingTab(null, id); break;
    case 'regulations': el.innerHTML = regulationsTab(fi.regulations); break;
    case 'safety': el.innerHTML = await safetyTab(id); break;
    case 'map': { const m = await feed(`maps/${id}.json`, 3600); if (seq === renderSeq) mapTab(el, m, id); break; }
    default: location.hash = `#/w/${id}/now`;
  }
}

function about() {
  app.innerHTML = header('About', true) + `<main class="tab">
    ${panel('Arkansas Tailwaters', `<p>Dam generation schedules and forecasts, lake levels, water temperature, weather, maps, regulations and hatch calendars for Arkansas trout water. Built by an angler on the Little Red. No ads, no accounts, no tracking.</p>`)}
    ${panel('Where the data comes from', `<ul><li>Generation schedules: Southwestern Power Administration</li><li>Releases, lake levels: U.S. Army Corps of Engineers</li><li>River gauges and water temperature: U.S. Geological Survey</li><li>Weather: National Weather Service</li><li>Regulations: Arkansas Game and Fish Commission, quoted word for word</li><li>Maps: our own, drawn from USGS hydrography; positions approximate</li></ul>`)}
    ${panel('Important', '<p>Generation can start without notice. Rising water is dangerous. Regulations shown here are a convenience: the official AGFC guidebook and posted signs govern.</p>')}
    ${panel('Privacy', '<p>Your location is used only on this device to show you on the map. Saved spots stay on this device. <a href="/privacy/">Privacy policy</a></p>')}
    <p><a href="/support/">Support</a> · <a href="/">arkansastailwaters.com</a></p></main>`;
  wireRefresh();
}

// ---------- shared ----------
function tabBar(tabs, base, cur) {
  return `<nav class="tabs" role="tablist">${tabs.map(([k, l]) => `<a role="tab" href="${base}/${k}" class="${k === cur ? 'on' : ''}" aria-selected="${k === cur}">${esc(l)}</a>`).join('')}</nav>`;
}
function centerTab() { app.querySelector('.tabs a.on')?.scrollIntoView({ inline: 'center', block: 'nearest' }); }
function wireRefresh() {
  const b = document.getElementById('refresh');
  if (b) b.onclick = () => { clearFeedMemo(); route(true); };
}
function failed(e, el = app) {
  el.innerHTML += `<div class="banner">Couldn't reach the data feed${navigator.onLine ? '' : ' (you appear to be offline)'}. ${esc(e.message || '')}</div>`;
}

function route(keepScroll = false) {
  const seq = ++renderSeq;
  const parts = location.hash.replace(/^#\/?/, '').split('/');
  if (!keepScroll) window.scrollTo(0, 0);
  if (parts[0] === 'r' && parts[1]) return river(seq, parts[1], parts[2] || 'now');
  if (parts[0] === 'w' && parts[1]) return water(seq, parts[1], parts[2] || 'now');
  if (parts[0] === 'about') return about();
  stopLocation();
  return home(seq);
}

window.addEventListener('hashchange', () => route());
// Refresh when the app comes back to the screen after 10 minutes, like the Apple apps.
let hiddenAt = 0;
document.addEventListener('visibilitychange', () => {
  if (document.hidden) hiddenAt = Date.now();
  else if (hiddenAt && Date.now() - hiddenAt > 10 * 60e3) autoRefresh();
});
// The map keeps its zoom and your location; everything else reloads in place.
function autoRefresh() { if (/\/map$/.test(location.hash)) return; clearFeedMemo(); route(true); }
setInterval(() => { if (!document.hidden) autoRefresh(); }, 10 * 60e3);
if ('serviceWorker' in navigator) navigator.serviceWorker.register('./sw.js').catch(() => {});
route();
