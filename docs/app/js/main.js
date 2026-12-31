// Arkansas Tailwaters web app (Android via Google Play, Windows, any browser). Reads the same feed as the Apple apps.
import { esc, feed, tryFeed, clearFeedMemo, fmt, ago, panel, note, link } from './util.js';
import { genStatus, nextGeneration, windowSummary, statusShort, checkFeed, UNKNOWN_NOTE, observedText, gaugesSeen, caution, releaseInfo, oldScheduleNote, levels, SAFETY, forecastAge } from './gen.js';
import { icon } from './icons.js';
import { outline } from './map.js';
import { statusPill, lowWater, twoDayStrip, nowTab, lakeTab, wireLake, dataTab, wireCsv, alertsBanner, weatherTab, gaugesPanel, waterTempPanel } from './river.js';
import { scheduleTab, wireSchedule, forecastTab } from './schedule.js';
import { fishingTab, regulationsTab, guidesTab, knowBeforeYouGo, researchTab } from './fishing.js';
import { mapTab, loadGround, stopLocation } from './maptab.js';
import { startRadar, stopRadar } from './radar.js';

const app = document.getElementById('app');
// Same tabs, names and order as the Apple apps.
const DAM_TABS = [['now', 'Now'], ['weather', 'Weather'], ['schedule', 'Schedule'], ['generation', 'Generation'], ['lake', 'Lake'], ['data', 'Data'], ['report', 'River Report'], ['regulations', 'Regulations'], ['map', 'Maps'], ['research', 'Research']];
const WATER_TABS = [['now', 'Now'], ['weather', 'Weather'], ['report', 'Hatches'], ['map', 'Maps'], ['regulations', 'Regulations']];
// Old web links (before the tabs matched the Apple apps) still land somewhere sensible.
const OLD_TAB = { fishing: 'report', guides: 'report', safety: 'map' };
const TITLE = { greers_ferry: 'Little Red River', bull_shoals: 'White River', norfork: 'North Fork River', beaver: 'Upper White River' };
const SUB = { greers_ferry: 'Greers Ferry Dam', bull_shoals: 'Bull Shoals Dam', norfork: 'Norfork Dam', beaver: 'Beaver Dam' };

let index = null;
let renderSeq = 0;
let keepCurrent = {}; // {age(), reload()} for the screen on show: readings keep ageing between loads

async function loadIndex() {
  const i = await feed('index.json', 120), check = globalThis.feedCheck;
  // A damaged list could leave a river out without a word: the four with a feed are always there.
  index = check.whole('index.json', i) ? i : { ...i, dams: Object.entries(check.RIVERS).map(([id, r]) => ({ id, ...r })), trout_waters: Array.isArray(i?.trout_waters) ? i.trout_waters.filter((w) => w?.id && w.name) : [] };
  return index;
}

function header(title, back = false, sub = '') {
  return `<header class="top">${back ? `<a href="#/" class="back" aria-label="All rivers">${icon('back')}</a>` : ''}<div><h1>${esc(title)}</h1>${sub ? `<p class="sub">${esc(sub)}</p>` : ''}</div>
    <button class="icon" id="refresh" aria-label="Refresh">${icon('refresh')}</button></header>`;
}

/** Home title band, as on the Apple apps: serif name over a faint contour texture. */
function homeHeader(updated = '') {
  return `<header class="band"><svg class="contours" viewBox="0 0 600 160" preserveAspectRatio="none" aria-hidden="true">${contours()}</svg>
    <div class="band-txt"><h1>Arkansas Tailwaters</h1><p class="sub">Generation, flows &amp; trout fishing · Little Red · White · Norfork · Beaver</p></div>
    <div class="band-ctl"><div class="btns"><button class="icon plain" id="refresh" aria-label="Refresh">${icon('refresh')}</button><a class="icon plain" href="#/about" aria-label="About Arkansas Tailwaters">${icon('info')}</a></div><span class="fresh">${esc(updated)}</span></div></header>`;
}
let contourCache = '';
function contours() {
  if (contourCache) return contourCache;
  for (let i = 0; i < 14; i++) {
    const y0 = i * 16 - 32;
    let d = `M0 ${y0}`;
    for (let x = 0; x <= 600; x += 8) d += ` L${x} ${(y0 + 10 * Math.sin(x / 90 + i * 0.7) + 6 * Math.sin(x / 37 + i)).toFixed(1)}`;
    contourCache += `<path d="${d}"/>`;
  }
  return contourCache;
}

const unsure = (f) => ['unknown', 'delayed'].includes(genStatus(f));
const cautionLine = (f) => { const t = caution(f); return t ? `<p class="unk${unsure(f) ? ' big' : ''}">${esc(t)}</p>` : ''; };
/** Stands beside flow and generation in every state, also while loading and when nothing could be loaded (W-02). */
const safetyLine = `<p class="safety">${SAFETY}</p>`;
/** Old or missing readings get a second warning. The Now tab has its own. */
const unsureLine = (f, tab) => (tab !== 'now' && unsure(f) ? `<p class="banner">${esc(caution(f))}</p>` : '');
const observedLine = (f) => { const t = observedText(f); return t ? `<p class="seen">${esc(t)}</p>` : ''; };

/** Up to three fly names suited to the current water (same order of preference as the Apple apps). */
function flyPicks(f, st) {
  const fr = f.fly_report || {};
  const hot = fr.hot_fly;
  if (hot) {
    const d = hot.date ? ' · ' + new Date(hot.date + 'T12:00:00').toLocaleDateString('en-US', { month: 'short', day: 'numeric' }) : '';
    return [(hot.label || 'Hot fly').toUpperCase() + d, [hot.size ? `${hot.name} #${hot.size}` : hot.name, ...(hot.also || []).slice(0, 2)].filter(Boolean).join(' · ')];
  }
  const low = lowWater(f, st);
  const names = (low === null ? [] : (low ? fr.low_water : fr.generation) || []) // no water-level fly picks when the level is unknown
    .slice(0, 3).map((x) => x.name);
  if (names.length) return [low ? 'FLIES TO TRY · LOW WATER' : 'FLIES TO TRY · GENERATION', names.join(' · ')];
  const items = f.river_report?.items || [];
  const picked = [];
  for (const i of items) for (const x of i.flies || []) picked.push(x.name);
  for (const i of items) for (const e of i.entries || []) picked.push(...(e.flies_and_lures || []));
  const seen = new Set();
  const top = picked.filter((n) => n && !seen.has(n.toLowerCase()) && seen.add(n.toLowerCase())).slice(0, 3).map((n) => (n === n.toLowerCase() ? n[0].toUpperCase() + n.slice(1) : n));
  if (top.length) return ['WORKING IN RECENT REPORTS', top.join(' · ')];
  const fl = (f.flies || []).slice(0, 3).map((x) => x.name);
  return fl.length ? ['FLIES TO TRY', fl.join(' · ')] : null;
}

const bigStat = (label, value, unit, sub = '') => `<div class="bs"><small>${esc(label.toUpperCase())}</small><b>${value}<em>${esc(unit)}</em></b>${sub ? `<span>${esc(sub)}</span>` : ''}</div>`;

function riverCard(d, f, m) {
  const title = TITLE[d.id] || d.river;
  const art = outline(m);
  f = checkFeed(f, d); // null when it is missing or for another river
  if (!f) return `<a class="card st-unknown" href="#/r/${esc(d.id)}/now"><div class="ch"><div><h2>${esc(title)}</h2><p class="sub">${esc(d.name)} Dam</p></div>${art}</div>${statusPill('unknown')}<p class="unk big">${UNKNOWN_NOTE} Release and schedule unavailable.</p></a>`;
  const st = genStatus(f);
  const c = f.current, rel = releaseInfo(f);
  const fp = flyPicks(f, st);
  const lv = levels(f);
  return `<a class="card st-${st}" href="#/r/${esc(d.id)}/now"><div class="ch"><div><h2>${esc(title)}</h2><p class="sub">${esc(SUB[d.id] || d.name + ' Dam')}</p></div>${art}</div>
    ${statusPill(st)}
    ${observedLine(f)}${cautionLine(f)}
    ${fp ? `<div class="picks"><small>${esc(fp[0])}</small><p>${esc(fp[1])}</p></div>` : ''}
    <div class="grow"></div>
    <div class="bstats">${bigStat('Release', fmt(rel.cfs), 'cfs', rel.sub)}${bigStat('Units', fmt(c.units_equiv, 1), `of ${fmt(f.dam.units)}`)}${bigStat('Lake', fmt(lv.lake, 1), 'ft', lv.lakeNote || (lv.vs != null ? `${lv.vs >= 0 ? '+' : ''}${fmt(lv.vs, 1)} vs full` : ''))}</div>
    ${rel.cfs == null && (c.turbine_cfs != null || c.spill_cfs != null || rel.last) ? `<p class="seen parts">${esc(rel.parts)}</p>` : ''}
    <p class="nextline">${icon('clock')}Next: ${esc(windowSummary(nextGeneration(f)))}</p>
    ${twoDayStrip(f)}</a>`;
}

const gaugeFiles = (m) => Promise.all((m?.gauges || []).map((g) => tryFeed(`gauges/${g.usgs}.json`, 600)));
function troutCard(w, m, files) {
  const latest = (p) => { for (const g of files) { const v = g?.series?.[p]; if (v?.length) return v[v.length - 1]; } return null; };
  const flow = latest('00060'), temp = latest('00010');
  const seen = gaugesSeen([['Flow', flow], ['Water', temp]].filter((x) => x[1]).map(([name, v]) => [name, v[0]]));
  return `<a class="card small" href="#/w/${esc(w.id)}/now"><div class="ch"><div><h2>${esc(w.name)}</h2><p class="sub">${esc(w.subtitle || '')}</p></div></div>${outline(m)}
    ${w.season ? `<span class="pill s-season">${icon('calendar')}${esc(w.season)}</span>` : ''}<div class="grow"></div>
    <div class="bstats">${flow ? bigStat('Flow', fmt(flow[1]), 'cfs') : ''}${temp ? bigStat('Water', fmt(temp[1] * 9 / 5 + 32), '°F') : ''}${!seen.length ? '<span class="muted">Live USGS gauge</span>' : ''}</div>${seen.map((x) => `<p class="${x.late ? 'unk' : 'seen'}">${esc(x.text)}</p>`).join('')}</a>`;
}

const homeFooter = () => `<footer class="homefoot"><div class="legend">${['off', 'low', 'soon', 'on', 'unknown'].map((k) => `<span class="s-${k}x"><i></i>${statusShort[k]}</span>`).join('')}</div>
  <p class="muted">Schedules: SWPA · Flows &amp; lakes: U.S. Army Corps of Engineers, USGS · Weather: NWS · <a href="#/about">About, privacy &amp; sources</a></p></footer>`;

// ---------- Home ----------
async function home(seq) {
  app.innerHTML = homeHeader() + safetyLine + '<div class="loading">Loading…</div>';
  wireRefresh();
  let idx;
  try { idx = await loadIndex(); } catch (e) { return seq === renderSeq && failed(e); }
  const tw = idx.trout_waters || [];
  const [feeds, maps] = await Promise.all([
    Promise.all(idx.dams.map((d) => tryFeed(`${d.id}.json`))),
    Promise.all([...idx.dams, ...tw].map((d) => tryMap(d.id))),
  ]);
  const gauges = await Promise.all(tw.map((w, i) => gaugeFiles(maps[idx.dams.length + i])));
  if (seq !== renderSeq) return;
  const draw = () => {
    const at = document.activeElement?.closest?.('#app a')?.getAttribute('href'); // redrawing keeps the keyboard's place
    app.innerHTML = homeHeader(`Feed updated ${ago(idx.generated_at)}`)
    + safetyLine + `<div class="cards">${idx.dams.map((d, i) => riverCard(d, feeds[i], maps[i])).join('')}</div>`
    + `<div class="more"><h2>More trout water</h2><p class="muted">No generation schedule · live gauges, weather, maps and regulations</p></div><div class="cards">${tw.map((w, i) => troutCard(w, maps[idx.dams.length + i], gauges[i])).join('')}</div>`
    + homeFooter();
    wireRefresh();
    if (at) app.querySelector(`a[href="${CSS.escape(at)}"]`)?.focus({ preventScroll: true });
  };
  draw();
  keepCurrent = { age: draw };
}

/** A river's map, or none: a map for another river, or one that lost its closed and special-regulation areas, would show wrong rules. */
const tryMap = async (id) => { const m = await tryFeed(`maps/${id}.json`, 3600); return globalThis.feedCheck.whole(`maps/${id}.json`, m) ? m : null; };

/** River screen title band: serif name, dam, live status and the river's outline (tap for Maps). */
function hero(title, sub, pill, m, mapHref) {
  return `<header class="top hero"><a href="#/" class="back" aria-label="All rivers">${icon('back')}</a>
    <div><h1>${esc(title)}</h1><p class="sub">${esc(sub || '')}</p>${pill || ''}</div>
    ${m ? `<a class="hero-art" href="${mapHref}" aria-label="Open the map">${outline(m)}</a>` : ''}
    <button class="icon plain" id="refresh" aria-label="Refresh">${icon('refresh')}</button></header>`;
}

// ---------- River (dam) ----------
async function river(seq, id, tab) {
  if (OLD_TAB[tab]) { location.replace(`#/r/${id}/${OLD_TAB[tab]}`); return; }
  stopLocation();
  const title = TITLE[id] || id;
  app.innerHTML = hero(title, SUB[id], '', null, '') + tabBar(DAM_TABS, `#/r/${id}`, tab) + safetyLine + '<div id="unsure"></div><main id="tab" class="tab"><div class="loading">Loading…</div></main>';
  wireRefresh(); centerTab();
  const el = app.querySelector('#tab');
  let f, m;
  try { [f, m] = await Promise.all([feed(`${id}.json`), tryMap(id)]); } catch (e) { return failed(e, el); }
  if (seq !== renderSeq) return;
  const want = { id }; // its names are checked too, see check.js
  f = checkFeed(f, want);
  if (!f) return failed(new Error('The feed returned the wrong river.'), el);
  app.querySelector('header.hero').outerHTML = hero(title, SUB[id], `<div id="status">${statusPill(genStatus(f))}${observedLine(f)}</div>`, m, `#/r/${id}/map`);
  wireRefresh();
  const state = () => { const l = levels(f), fc = forecastAge(f.generated_at); return [genStatus(f), oldScheduleNote(f), l.lake, l.lakeNote, l.tailwater, fc.text, fc.gone, releaseInfo(f).parts].join('|'); };
  const warn = () => { app.querySelector('#unsure').innerHTML = unsureLine(f, tab); };
  warn();
  let shown = state();
  keepCurrent = {
    age() {
      const st = genStatus(f), box = app.querySelector('#status');
      if (box) { box.innerHTML = statusPill(st) + observedLine(f); warn(); }
      if (state() !== shown) { shown = state(); if (['now', 'schedule', 'generation'].includes(tab)) route(true); } // their warnings, flies, levels and forecasts change with it
      renew();
    },
    // The Maps tab is never redrawn, so it keeps its zoom; only the status above it is brought up to date.
    async reload() { const n = checkFeed(await tryFeed(`${id}.json`), want); if (n && seq === renderSeq) { f = n; keepCurrent.age(); } },
  };
  const place = [f.dam.lat, f.dam.lon], rivers = async () => (index || await loadIndex()).dams.map((d) => d.id);
  const renew = renewer(el, seq, { now: [['#watertemp'], async () => `<div id="watertemp">${await waterTempPanel(id)}</div>`], weather: [WX, () => weatherTab(id, ...place)],
    report: [['.hwater'], async () => fishingTab(f, id, await rivers(), TITLE)] }[tab]);
  const later = (sel, p) => p.then((h) => { if (seq === renderSeq) { const x = el.querySelector(sel); if (x) x.innerHTML = h; } });
  switch (tab) {
    case 'now': el.innerHTML = nowTab(f, id); later('#watertemp', waterTempPanel(id)); later('#alerts', alertsBanner(f.dam.lat, f.dam.lon)); break;
    case 'schedule': el.innerHTML = scheduleTab(f); wireSchedule(el, f, id); break;
    case 'generation': el.innerHTML = forecastTab(f); break;
    case 'lake': el.innerHTML = lakeTab(); wireLake(el, f, id); break;
    case 'data': el.innerHTML = dataTab(f); wireCsv(el, f, id); break;
    case 'weather': el.innerHTML = await weatherTab(id, f.dam.lat, f.dam.lon); later('#alerts', alertsBanner(f.dam.lat, f.dam.lon)); startRadar(el.querySelector('#radar'), m); break;
    case 'report': { const ids = (index || await loadIndex()).dams.map((d) => d.id); const [a, b] = await Promise.all([fishingTab(f, id, ids, TITLE), guidesTab(id, TITLE[id])]); if (seq === renderSeq) el.innerHTML = a + b; break; }
    case 'regulations': el.innerHTML = regulationsTab(f.regulations, id, (index || await loadIndex()).dams.map((d) => d.id), TITLE); break;
    case 'research': el.innerHTML = researchTab(f.research, id, (index || await loadIndex()).dams.map((d) => d.id), TITLE); break;
    case 'map': if (m) await mapWithSafety(el, m, id, seq, () => f); else el.innerHTML = '<p class="muted">Map unavailable right now.</p>'; break;
    default: location.replace(`#/r/${id}/now`);
  }
}

/** Weather, gauge values and water temperatures go on ageing while a page is open. Only the parts whose words changed are put in
 *  again, so the radar, open rows and the scroll position stay. */
const WX = ['.wa', '.wd2', '.wh'];
const renewer = (el, seq, [parts, html] = [[], null]) => async () => {
  if (!html || el.querySelector('.loading')) return;
  const box = document.createElement('div');
  box.innerHTML = await html();
  if (seq !== renderSeq) return;
  for (const sel of parts) { const a = el.querySelector(sel), b = box.querySelector(sel); if (a && b && a.innerHTML !== b.innerHTML) a.innerHTML = b.innerHTML; }
};

/** Maps tab, in the Apple apps' order: map, your location, Know before you go, then the rest. */
async function mapWithSafety(el, m, id, seq, getFeed, regs) {
  const [kbyg, ground] = await Promise.all([knowBeforeYouGo(id), loadGround(id)]);
  if (seq !== renderSeq) return;
  mapTab(el, m, id, { getFeed, regs, ground, kbyg });
}

// ---------- Ouachita / Spring River (no generation schedule) ----------
async function water(seq, id, tab) {
  if (OLD_TAB[tab] || tab === 'fishing') { location.replace(`#/w/${id}/${tab === 'safety' ? 'map' : 'report'}`); return; }
  stopLocation();
  app.innerHTML = hero('…', '', '', null, '') + tabBar(WATER_TABS, `#/w/${id}`, tab) + safetyLine + '<main id="tab" class="tab"><div class="loading">Loading…</div></main>';
  wireRefresh(); centerTab();
  const el = app.querySelector('#tab');
  let fi;
  let wm;
  try { [fi, wm] = await Promise.all([feed(`fishing/${id}.json`, 3600), tryMap(id)]); } catch (e) { return failed(e, el); }
  if (seq !== renderSeq) return;
  const w = fi.water || {};
  app.querySelector('header.hero').outerHTML = hero(w.name, w.subtitle, w.season ? `<span class="pill s-season">${icon('calendar')}${esc(w.season)}</span>` : '', wm, `#/w/${id}/map`);
  wireRefresh();
  const wx = () => weatherTab(id, w.lat, w.lon, id === 'spring_river' ? 'at Mammoth Spring' : 'on the river');
  keepCurrent = { age: renewer(el, seq, { now: [['#gauges', '#watertemp'], async () => `<div id="gauges">${await gaugesPanel(fi.map?.gauges)}</div><div id="watertemp">${await waterTempPanel(id)}</div>`],
    weather: [WX, wx], report: [['.hwater'], () => fishingTab(null, id)] }[tab]) };
  switch (tab) {
    case 'now': {
      const reaches = (fi.map?.reaches || []).map((r) => `<div class="report"><b>${esc(r.name)}</b>${r.dam ? `<p class="muted">${esc(r.dam)}</p>` : ''}${r.generation_phone ? `<p>Generation info: <a href="tel:${esc(r.generation_phone.replace(/[^0-9]/g, ''))}">${esc(r.generation_phone)}</a></p>` : ''}${r.note ? note(r.note) : ''}</div>`).join('');
      const regSum = globalThis.feedCheck.rules(fi.regulations) ? fi.regulations.summary : null; // rules with a part missing aren't shown
      el.innerHTML = `<div id="alerts"><p class="wxok">Checking for weather alerts…</p></div><p class="banner info">${esc(w.kind === 'spring_fed' ? 'Spring-fed river with no generation schedule. Heavy rain can still raise the river fast: watch the water, not just your phone.' : 'No public generation schedule here. Call the generation line before you wade, and watch the water.')}</p>
        ${regSum ? panel('On the water', `<p>${esc(regSum)}</p><p><a href="#/w/${esc(id)}/regulations">Full regulations ›</a></p>`, '', 'fish') : ''}
        <div id="gauges">${await gaugesPanel(fi.map?.gauges)}</div><div id="watertemp"></div>${reaches ? panel('Dams and generation', reaches, '', 'phone') : ''}
        ${fi.map?.links?.length ? panel('Links', fi.map.links.map((l) => `<p>${link(l.url, l.title + ' ›')}</p>`).join(''), '', 'link') : ''}`;
      alertsBanner(w.lat, w.lon).then((h) => { if (seq === renderSeq) { const x = el.querySelector('#alerts'); if (x) x.innerHTML = h; } });
      waterTempPanel(id).then((h) => { if (seq === renderSeq) { const x = el.querySelector('#watertemp'); if (x) x.innerHTML = h; } });
      break;
    }
    case 'weather': el.innerHTML = await wx(); alertsBanner(w.lat, w.lon).then((h) => { if (seq === renderSeq) { const x = el.querySelector('#alerts'); if (x) x.innerHTML = h; } }); startRadar(el.querySelector('#radar'), wm); break;
    case 'report': el.innerHTML = await fishingTab(null, id); break;
    case 'regulations': el.innerHTML = regulationsTab(fi.regulations); break;
    case 'map': if (wm) await mapWithSafety(el, wm, id, seq, null, fi.regulations); else el.innerHTML = '<p class="muted">Map unavailable right now.</p>'; break;
    default: location.replace(`#/w/${id}/now`);
  }
}

function about() {
  app.innerHTML = header('About', true) + `<main class="tab">
    ${panel('Arkansas Tailwaters', `<p>Dam generation schedules and forecasts, lake levels, water temperature, weather, maps, regulations and hatch calendars for Arkansas trout water. Built by an angler on the Little Red. No ads, no accounts, no tracking.</p>`)}
    ${panel('Where the data comes from', `<ul><li>Generation schedules: Southwestern Power Administration</li><li>Releases, lake levels: U.S. Army Corps of Engineers</li><li>River gauges and water temperature: U.S. Geological Survey</li><li>Weather: National Weather Service</li><li>Regulations: Arkansas Game and Fish Commission, quoted word for word</li><li>Maps: our own, drawn from USGS hydrography; positions approximate</li></ul>`)}
    ${panel('Important', '<p>Generation can start without notice. Rising water is dangerous. Regulations shown here are a convenience: the official AGFC guidebook and posted signs govern.</p>')}
    ${panel('Privacy', '<p>Your location is used only on this device to show you on the map. Saved spots are kept in this browser and never sent to us. We count visits to the web app, not who made them. "Directions" opens Google Maps with that place, also for a spot you saved. <a href="/privacy/">Privacy policy</a></p>')}
    <p><a href="/support/">Support</a> · <a href="/">arkansastailwaters.com</a></p></main>`;
  wireRefresh();
}

// ---------- shared ----------
function tabBar(tabs, base, cur) {
  return `<nav class="tabs" aria-label="Pages for this river">${tabs.map(([k, l]) => `<a href="${base}/${k}" class="${k === cur ? 'on' : ''}"${k === cur ? ' aria-current="page"' : ''}>${esc(l)}</a>`).join('')}</nav>`;
}
function centerTab() { app.querySelector('.tabs a.on')?.scrollIntoView({ inline: 'center', block: 'nearest' }); }
function wireRefresh() {
  const b = document.getElementById('refresh');
  if (b) b.onclick = () => { clearFeedMemo(); route(true); };
}
function failed(e, el = app) {
  el.querySelector('.loading')?.remove();
  el.innerHTML += `<div class="banner">Couldn't reach the data feed${navigator.onLine ? '' : ' (you appear to be offline)'}. ${UNKNOWN_NOTE} ${esc(e.message || '')}</div>`;
}

function route(keepScroll = false) {
  document.body.classList.remove('mapfull');   // leaving a full-screen map gives the page its scrolling back
  const seq = ++renderSeq;
  keepCurrent = {};
  stopRadar();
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
  if (document.hidden) { hiddenAt = Date.now(); return; }
  keepCurrent.age?.();
  if (hiddenAt && Date.now() - hiddenAt > 10 * 60e3) autoRefresh();
});
// The map keeps its zoom and your location; everything else reloads in place.
function autoRefresh() { clearFeedMemo(); if (/\/map$/.test(location.hash)) keepCurrent.reload?.(); else route(true); }
setInterval(() => { if (!document.hidden) autoRefresh(); }, 10 * 60e3);
setInterval(() => { if (!document.hidden) keepCurrent.age?.(); }, 60e3);
if ('serviceWorker' in navigator) navigator.serviceWorker.register('./sw.js', { updateViaCache: 'none' }).then((r) => r.update()).catch(() => {});
route();
