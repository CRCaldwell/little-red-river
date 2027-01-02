// Writes one public page per river (docs/<slug>/index.html) and docs/sitemap.xml, so that a search for a dam's
// generation schedule can find this site. Everything on a page that is a fact about the river comes from data/ and
// backend/dams.json, the same files the apps use. Run it after changing those files:
//   node tools/build_river_pages.mjs
// tests/web/river-pages.test.mjs fails when the saved pages no longer match the data.
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const ROOT = new URL('../', import.meta.url);
const SITE = 'https://arkansastailwaters.com/';
const json = (p) => JSON.parse(readFileSync(new URL(p, ROOT)));
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const n = (v, d = 0) => v.toLocaleString('en-US', { maximumFractionDigits: d });
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

// Only the words that are not in the data files. Keep the title under about 60 characters: Google cuts longer ones.
export const PAGES = [
  { id: 'greers_ferry', slug: 'little-red-river', river: 'Little Red River', dam: 'Greers Ferry Dam', near: 'Heber Springs, Arkansas',
    title: 'Greers Ferry Dam Generation Schedule Today | Little Red River',
    desc: 'Today’s Greers Ferry Dam generation schedule and forecast, with Little Red River release, lake level, rising-water times, wading notes, hatches and access.' },
  { id: 'bull_shoals', slug: 'white-river', river: 'White River', dam: 'Bull Shoals Dam', near: 'Flippin, Cotter and Mountain Home, Arkansas',
    title: 'Bull Shoals Dam Generation Schedule Today | White River',
    desc: 'Today’s Bull Shoals Dam generation schedule and forecast, with White River release, lake level, rising-water times to Cotter and Norfork, hatches and access.' },
  { id: 'norfork', slug: 'north-fork-river', river: 'North Fork River', dam: 'Norfork Dam', near: 'Norfork, Arkansas',
    title: 'Norfork Dam Generation Schedule Today | North Fork River',
    desc: 'Today’s Norfork Dam generation schedule and forecast, with North Fork River (Norfork tailwater) release, lake level, wading notes, hatches and access.' },
  { id: 'beaver', slug: 'beaver-tailwater', river: 'Upper White River', dam: 'Beaver Dam', near: 'Eureka Springs, Arkansas',
    title: 'Beaver Dam Generation Schedule Today | Arkansas Tailwater',
    desc: 'Today’s Beaver Dam, Arkansas generation schedule and forecast, with Upper White River release, lake level, wading notes, hatches and access near Eureka Springs.' },
  { id: 'ouachita', slug: 'ouachita-river', river: 'Ouachita River', near: 'Hot Springs and Malvern, Arkansas',
    title: 'Ouachita River Trout Fishing: Flow, Access and Dam Phones',
    desc: 'Ouachita River trout water below Blakely, Carpenter and Remmel dams: river gauges, generation phone numbers, access points, hatches and Arkansas trout rules.' },
  { id: 'spring_river', slug: 'spring-river', river: 'Spring River', near: 'Mammoth Spring to Hardy, Arkansas',
    title: 'Spring River, Arkansas: Flow Today and Trout Fishing',
    desc: 'Spring River trout fishing from Mammoth Spring to Myatt Creek: river gauges and flow today, access points, hatches and Arkansas trout rules. No dam schedule to check.' },
];

const hoursText = (r) => r.hours_text ? r.hours_text.replace(/ h$/, ' hours') : r.hours < 1 ? `${Math.round(r.hours * 60)} minutes` : `${r.hours} hours`;
const table = (head, rows) => `<div class="scroll"><table><thead><tr>${head.map((h) => `<th scope="col">${esc(h)}</th>`).join('')}</tr></thead><tbody>${rows.map((r) => `<tr>${r.map((c, i) => (i ? `<td>${esc(c)}</td>` : `<th scope="row">${esc(c)}</th>`)).join('')}</tr>`).join('')}</tbody></table></div>`;
const section = (title, body) => (body ? `<section><h2>${esc(title)}</h2>\n${body}</section>\n` : '');
const p = (t) => (t ? `<p>${esc(t)}</p>\n` : '');
const phone = (t) => `<a href="tel:${esc(t.replace(/\D/g, ''))}">${esc(t)}</a>`;

/** [3,4,8,9,10] is "Mar–Apr, Aug–Oct"; a stretch over New Year stays in one piece ("Nov–Apr"). */
export function months(list) {
  if (list.length === 12) return 'All year';
  const on = new Set(list), starts = [...on].filter((m) => !on.has(m === 1 ? 12 : m - 1)).sort((a, b) => a - b);
  return starts.map((a) => { let b = a; while (on.has((b % 12) + 1)) b = (b % 12) + 1; return a === b ? MONTHS[a - 1] : `${MONTHS[a - 1]}–${MONTHS[b - 1]}`; }).join(', ');
}

function damFacts(d, pg) {
  const s = d.seasonal_conservation_ft;
  return p(`${pg.dam} has ${d.units} generating units. One unit at full load sends about ${n(d.unit_cfs)} cubic feet per second (cfs) down the ${pg.river}; ${d.units === 2 ? "both" : `all ${d.units}`} send about ${n(Math.round((d.units * d.unit_cfs) / 100) * 100)} cfs. Full pool for the lake is ${n(d.top_conservation_ft, 2)} feet${s ? ` (the Corps of Engineers aims for ${n(s.ft, 2)} feet from May 1 to June 15)` : ''}.`);
}

export function page(pg) {
  const local = json(`data/local/${pg.id}.json`), regs = json(`data/regulations/${pg.id}.json`), map = json(`data/maps/${pg.id}.json`);
  const hatches = json(`data/hatches/${pg.id}.json`).hatches, rmap = json(`data/rivermaps/${pg.id}.json`);
  const d = json('backend/dams.json').dams.find((x) => x.id === pg.id);
  const s = local.safety, tab = (t) => `/app/#/${d ? 'r' : 'w'}/${pg.id}/${t}`;
  const access = rmap.points.filter((x) => x.type === 'ramp' || x.type === 'walkin').sort((a, b) => (a.mile ?? 1e3) - (b.mile ?? 1e3));
  const miles = access.every((x) => x.mile != null);
  const inApp = (t) => String(t ?? '').replace(/ ?[^.]*\bon the \w+ tab\./g, ''); // a pointer to one of the app's tabs means nothing here
  const line = local.generation_line;
  const head = pg.dam ? `${pg.dam} generation schedule` : `${pg.river} trout fishing`;
  const live = pg.dam
    ? `<div id="live" data-river="${pg.id}" data-nosnippet><p class="mut">Loading the latest reading and schedule…</p></div>`
    : `<div id="live" data-water="${pg.id}" data-gauges="${esc(JSON.stringify((map.gauges || []).map(({ usgs, name, note }) => ({ usgs, name, note }))))}" data-nosnippet><p class="mut">Loading the river gauges…</p></div>`;
  const others = PAGES.filter((x) => x !== pg).map((x) => `<li><a href="/${x.slug}/">${esc(x.river)}</a> <span class="mut">${esc(x.dam ?? x.near)}</span></li>`).join('');
  return `<!doctype html>
<!-- Made by tools/build_river_pages.mjs from data/. Change those, not this file. -->
<html lang="en">
<head>
<meta charset="utf-8">
<title>${esc(pg.title)}</title>
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="description" content="${esc(pg.desc)}">
<meta name="theme-color" content="#0d161b">
<link rel="icon" href="/favicon.png" type="image/png">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
<link rel="canonical" href="${SITE}${pg.slug}/">
<meta property="og:type" content="website">
<meta property="og:site_name" content="Arkansas Tailwaters">
<meta property="og:title" content="${esc(pg.title)}">
<meta property="og:description" content="${esc(pg.desc)}">
<meta property="og:url" content="${SITE}${pg.slug}/">
<meta property="og:image" content="${SITE}img/share.jpg">
<meta name="twitter:card" content="summary_large_image">
<link rel="stylesheet" href="/river.css">
<script type="module" src="/river.js"></script>
</head>
<body>
<header class="top"><div class="wrap"><a class="brand" href="/"><img src="/img/icon-256.png" width="32" height="32" alt="">Arkansas Tailwaters</a><a class="btn" href="${tab('now')}">Open the web app</a></div></header>
<main class="wrap">
<p class="eyebrow">${esc(pg.dam ? `${pg.river} · ${pg.near}` : pg.near)}</p>
<h1>${esc(head)}</h1>
<p class="safety">Generation and river levels can change without notice. This app does not establish that it is safe to enter the river.</p>
${live}
<noscript><p>The live reading needs JavaScript.${line ? ` You can also call ${phone(line.phone)} for current generation.` : ''}</p></noscript>
${section(pg.dam ? `How ${pg.dam} changes the river` : 'What sets the flow', (d ? damFacts(d, pg) : '') + (s.flow_note ? `<div data-nosnippet>${p(s.flow_note)}</div>\n` : '') + (d ? p('The Southwestern Power Administration (SWPA) usually posts each day’s schedule the day before, and posts the weekend and Monday on Friday. Schedules change. For days SWPA has not posted, this page shows our own forecast and says so.') : '')
    + (map.reaches || []).filter((r) => r.generation_phone).map((r) => `<p>${esc(r.name)}: generation information at ${phone(r.generation_phone)}.</p>\n`).join('')
    + (line ? `<p>By phone: ${phone(line.phone)} for current generation from the Corps of Engineers, ${phone(line.alt_phone)} for SWPA’s projected generation.</p>\n` : ''))
}${section(s.rise_times.length ? `When rising water reaches you below ${pg.dam}` : 'When the water rises', (s.rise_times.length ? table(['Place', 'After generation starts'], s.rise_times.map((r) => [r.place, `about ${hoursText(r)}`])) : '') + p(inApp(s.rise_note)) + `<ul>${s.tips.map((t) => `<li>${esc(t)}</li>`).join('')}</ul>\n`)
}${section(`${pg.river} access points and boat ramps`, table(miles ? ['Access', 'Type', 'River mile'] : ['Access', 'Type'], access.map((x) => [x.name, x.type === 'ramp' ? 'Boat ramp' : 'Walk-in', ...(miles ? [(Math.round(x.mile * 10 + 1e-6) / 10).toFixed(1)] : [])])) + `<p>${miles ? 'Miles are approximate, measured along the river on our map. ' : ''}See them on the <a href="${tab('map')}">river map</a>.</p>\n`)
}${section(`${pg.river} hatch chart`, table(['Hatch or food', 'Months', 'Best', 'Hook size'], hatches.map((h) => [h.name, months(h.months), h.peak.length ? months(h.peak) : '', h.size])) + `<p>A planning guide from published hatch charts and shop reports, not a forecast. Flies and sources are in the <a href="${tab('report')}">river report</a>.</p>\n`)
}<section data-nosnippet><h2>${esc(pg.river)} trout regulations</h2>
<p>${esc(regs.summary.replace(/ ?Full AGFC wording below\./, ''))}</p>
<p>This is our summary, last checked ${esc(new Date(regs.updated + 'T12:00:00Z').toLocaleDateString('en-US', { timeZone: 'UTC', month: 'long', day: 'numeric', year: 'numeric' }))}. Read <a href="${tab('regulations')}">every rule in AGFC’s own words</a> or the <a href="${esc(regs.source_url)}">official AGFC guidebook</a> before you fish. If anything here differs, follow AGFC.</p></section>
<section><h2>More Arkansas trout water</h2><ul class="links">${others}</ul></section>
</main>
<footer><div class="wrap"><nav><a href="/">Home</a><a href="/privacy/">Privacy</a><a href="/support/">Support</a></nav>
<p>Not an official product of the U.S. Army Corps of Engineers, Southwestern Power Administration or Arkansas Game and Fish Commission. When you hear a siren or see the water rising, get out of the river.</p></div></footer>
</body>
</html>
`;
}

export const sitemap = () => `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
${['', ...PAGES.map((x) => `${x.slug}/`), 'support/', 'privacy/'].map((u) => `<url><loc>${SITE}${u}</loc></url>`).join('\n')}
</urlset>
`;

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  for (const pg of PAGES) { const dir = new URL(`docs/${pg.slug}/`, ROOT); mkdirSync(dir, { recursive: true }); writeFileSync(new URL('index.html', dir), page(pg)); }
  writeFileSync(new URL('docs/sitemap.xml', ROOT), sitemap());
}
