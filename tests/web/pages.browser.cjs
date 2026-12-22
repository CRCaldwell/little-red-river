// Browser check of the published pages with simulated failures. Needs Playwright, so it is run by hand, not in CI:
//   node tests/web/pages.browser.cjs <folder with a saved copy of the live feed> <screenshot folder>
const { chromium } = require('playwright');
const fs = require('fs');
const http = require('http');
const path = require('path');
const assert = require('assert');
const [FEED, OUT] = process.argv.slice(2);
const DOCS = path.join(__dirname, '../../docs');
const TYPE = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.json': 'application/json', '.svg': 'image/svg+xml' };

const srv = http.createServer((q, r) => {
  let p = decodeURIComponent(new URL(q.url, 'http://x').pathname);
  if (p.endsWith('/')) p += 'index.html';
  const f = p.startsWith('/data/') ? path.join(FEED, p.slice(6)) : path.join(DOCS, p);
  if (!fs.existsSync(f)) { r.writeHead(404); return r.end(); }
  r.writeHead(200, { 'content-type': TYPE[path.extname(f)] || 'application/octet-stream' }); r.end(fs.readFileSync(f));
});
const NULLS = { hour_start: null, gen_mwh: null, units_equiv: null, turbine_cfs: null, spill_cfs: null, release_cfs: null, lake_ft: null, tailwater_ft: null, lake_vs_top_conservation_ft: null };
// Little Red: loads, but every reading, schedule and forecast is null. White: HTTP 503. The other two are normal.
const failures = { greers_ferry: (d) => ({ ...d, current: NULLS, schedule: null, forecast: null }), bull_shoals: () => null };

srv.listen(0, async () => {
  const base = `http://127.0.0.1:${srv.address().port}`;
  const now = new Date(Date.parse(JSON.parse(fs.readFileSync(path.join(FEED, 'index.json'))).generated_at) + 7 * 60e3);
  const b = await chromium.launch();
  async function open(name, url, width, height, mut, act) {
    const c = await b.newContext({ viewport: { width, height }, serviceWorkers: 'block' });
    const p = await c.newPage();
    const errs = [];
    p.on('pageerror', (e) => errs.push(e.message));
    await p.clock.install({ time: now });
    await p.route((u) => u.origin !== base, (r) => r.abort());
    if (mut) await p.route(/\/data\/(greers_ferry|bull_shoals)\.json/, (r) => {
      const id = r.request().url().match(/data\/(\w+)\.json/)[1];
      const d = mut[id](JSON.parse(fs.readFileSync(path.join(FEED, id + '.json'))));
      return d ? r.fulfill({ json: d }) : r.fulfill({ status: 503 });
    });
    await p.goto(base + url);
    await p.waitForTimeout(900);
    if (act) await act(p);
    await p.screenshot({ path: path.join(OUT, name + '.png') });
    assert.deepEqual(errs, [], name);
    assert.ok(await p.evaluate(() => document.documentElement.scrollWidth <= innerWidth), name + ' overflows');
    const text = await p.evaluate(() => document.body.innerText);
    await c.close();
    return text;
  }
  // Switching rivers in the web app: a slow Little Red answer must never land on the White River's screen.
  const greers = JSON.parse(fs.readFileSync(path.join(FEED, 'greers_ferry.json')));
  const switchRiver = async (whiteFails) => {
    const c = await b.newContext({ serviceWorkers: 'block' });
    const p = await c.newPage();
    await p.clock.install({ time: now });
    await p.route((u) => u.origin !== base, (r) => r.abort());
    greers.current.release_cfs = 4321; // simulated marker value
    await p.route(/\/data\/greers_ferry\.json/, async (r) => { await new Promise((k) => setTimeout(k, 600)); await r.fulfill({ json: greers }).catch(() => {}); });
    if (whiteFails) await p.route(/\/data\/bull_shoals\.json/, (r) => r.fulfill({ status: 503 }));
    await p.goto(base + '/app/#/r/greers_ferry/now');
    await p.evaluate(() => { location.hash = '#/r/bull_shoals/now'; });
    await p.waitForTimeout(1200);
    const text = await p.evaluate(() => document.body.innerText);
    assert.match(text, /White River/); assert.doesNotMatch(text, /4,321|Greers Ferry Dam/);
    assert.match(text, whiteFails ? /cannot be verified/ : /9,709/);
    await c.close();
  };
  await Promise.all([switchRiver(true), switchRiver(false)]);
  // Every other tab of a river whose sections are all null still opens and says nothing reassuring.
  await Promise.all(['schedule', 'generation', 'data', 'lake'].map(async (t) => {
    const text = await open('tab-' + t, `/app/#/r/greers_ferry/${t}`, 375, 900, failures);
    assert.match(text, /Generation status unknown/, t);
    if (t === 'schedule') assert.match(text, /Schedule unavailable/);
    assert.doesNotMatch(text, /likely calm|no generation|not generating|likely off/i, t);
  }));
  const out = await Promise.all([
    open('web-normal', '/app/', 1200, 1000),
    open('web-failures', '/app/', 1200, 1000, failures),
    open('phone-failures', '/app/', 375, 900, failures),
    open('phone-now-unknown', '/app/#/r/greers_ferry/now', 375, 900, failures),
    open('tv-normal', '/display/?dam=greers_ferry', 1280, 720),
    open('tv-unknown', '/display/?dam=greers_ferry', 1280, 720, failures),
    open('tv-rotated-to-failed-river', '/display/?dam=norfork,bull_shoals', 1280, 720, failures, async (p) => { await p.clock.runFor(30500); }),
    open('home-page-failures', '/', 1200, 1500, failures),
  ]);
  for (const i of [1, 2, 3, 5, 6, 7]) assert.match(out[i], /Generation status unknown/, 'page ' + i);
  assert.match(out[6], /Bull Shoals Dam/); assert.doesNotMatch(out[6], /Norfork|\d cfs/);
  console.log('all', out.length, 'pages, 4 tabs and 2 river switches passed');
  await b.close(); srv.close();
});
