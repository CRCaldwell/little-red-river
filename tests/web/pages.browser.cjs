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
  // B2-AND-01: right ID and dam name, but the file names another river. No page may show its readings.
  const misnamed = { greers_ferry: (d) => ({ ...d, dam: { ...d.dam, river: 'White River' }, current: { ...d.current, release_cfs: 4321 } }), bull_shoals: (d) => d };
  for (const [i, u] of ['/app/', '/app/#/r/greers_ferry/now', '/', '/display/?dam=greers_ferry'].entries())
    { const t = await open('misnamed-' + i, u, i > 1 ? 1200 : 375, 900, misnamed); assert.doesNotMatch(t, /4,321/, u); assert.match(t, /cannot be verified|wrong river/, u); }
  // Every other tab of a river whose sections are all null still opens and says nothing reassuring.
  await Promise.all(['schedule', 'generation', 'data', 'lake'].map(async (t) => {
    const text = await open('tab-' + t, `/app/#/r/greers_ferry/${t}`, 375, 900, failures);
    assert.match(text, /Generation status unknown/, t);
    if (t === 'schedule') assert.match(text, /Schedule unavailable/);
    assert.doesNotMatch(text, /likely calm|no generation|not generating|likely off/i, t);
  }));
  // Malformed, partial and contradictory data (independent review B1-01 to B1-09) on the real pages.
  const day = (n) => new Date(now.getTime() + (n - 0.5) * 864e5).toISOString().slice(0, 10);
  const holes = Array(24).fill(0).map((v, h) => (h === 12 ? 48 : h === 3 ? null : v));
  const damaged = {
    greers_ferry: (d) => ({ ...d, current: { ...NULLS, hour_start: 'bad', release_cfs: '', units_equiv: false }, schedule: [{ date: day(1), scheduled_mw: holes, actual_mwh: [] }], forecast: [{ date: day(1), p_generate: null, likely_units: Array(24).fill(null), hourly_p: Array(24).fill(-1) }] }),
    bull_shoals: (d) => ({ ...d, dam: { ...d.dam, name: 'Greers Ferry', river: 'Little Red River' } }),
  };
  const bad = await Promise.all([
    open('damaged-home', '/app/', 375, 900, damaged),
    open('damaged-now', '/app/#/r/greers_ferry/now', 375, 900, damaged),
    open('damaged-schedule', '/app/#/r/greers_ferry/schedule', 375, 900, damaged, async (p) => { const b2 = p.locator(`[data-d="${day(1)}"]`); if (await b2.count()) await b2.click(); }),
    open('damaged-generation', '/app/#/r/greers_ferry/generation', 375, 900, damaged),
    open('damaged-white-river', '/app/#/r/bull_shoals/now', 375, 900, damaged),
    open('damaged-landing', '/', 1200, 1500, damaged),
    open('damaged-tv', '/display/?dam=greers_ferry', 1280, 720, damaged),
    open('damaged-tv-name', '/display/?dam=bull_shoals', 1280, 720, damaged),
  ]);
  for (const [i, t] of bad.entries()) { assert.doesNotMatch(t, /likely calm|none planned|\b0(\.0)? ?cfs|NaN|undefined|Invalid/i, 'damaged ' + i); assert.match(t, /unknown|cannot be verified/i, 'damaged ' + i); }
  assert.match(bad[2], /at least 48 MWh/); assert.match(bad[2], /1 hour is missing/);
  assert.match(bad[6], /Scheduled: 12p \(some hours missing\)/); assert.match(bad[7], /Bull Shoals Dam/); assert.doesNotMatch(bad[7], /Greers Ferry|\d cfs/);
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
  // Re-review B1-R01 to B1-R03: odds-only forecast for Greers Ferry; two scheduled periods plus an odds-only estimate for Bull Shoals.
  const oddsDay = (n, p) => ({ date: day(n), p_generate: 0.9, expected_mwh: 120, hourly_p: Array(24).fill(p) });
  const rereview = {
    greers_ferry: (d) => ({ ...d, schedule: [], forecast: [0, 1, 2].map((n) => oddsDay(n, 0.4)) }),
    bull_shoals: (d) => ({ ...d, schedule: [{ date: day(1), scheduled_mw: Array(24).fill(0).map((v, h) => ([6, 7, 16, 17, 18, 19].includes(h) ? 43 : 0)) }], forecast: [oddsDay(1, 0.05)] }),
  };
  const rr = await Promise.all([
    open('rereview-odds-now', '/app/#/r/greers_ferry/now', 375, 1100, rereview),
    open('rereview-home', '/app/', 375, 1100, rereview),
    open('rereview-two-periods', '/app/#/r/bull_shoals/now', 375, 1700, rereview),
    open('rereview-warning', '/app/#/r/bull_shoals/generation', 375, 900, rereview),
  ]);
  assert.match(rr[0], /Tomorrow: schedule unavailable; forecast generation probability 90%/);
  assert.match(rr[2], /Scheduled 1 unit, 6am–8am, 4pm–8pm/);
  assert.match(rr[3], /SWPA has generation scheduled this day[\s\S]*about 120 MWh expected/);
  // R1 Batch 2: a delayed river, water without generation, a missing total and low output, on every page.
  const iso = (h) => new Date(Math.floor(now.getTime() / 3600e3 - h) * 3600e3).toISOString();
  const cur = (d, c) => ({ ...d, current: { ...d.current, ...c } });
  const measured = {
    greers_ferry: (d) => cur(d, { hour_start: iso(6), gen_mwh: 0, units_equiv: 0 }),
    bull_shoals: (d) => cur(d, { hour_start: iso(2), gen_mwh: 0, units_equiv: 0, turbine_cfs: 0, spill_cfs: 10000, release_cfs: 10000, release_source: 'reported' }),
  };
  const partial = {
    greers_ferry: (d) => cur(d, { hour_start: iso(2), gen_mwh: 0, units_equiv: 0, turbine_cfs: 20, spill_cfs: null, release_cfs: null }),
    bull_shoals: (d) => cur(d, { hour_start: iso(2), gen_mwh: 8.6, units_equiv: 0.2, turbine_cfs: 654, spill_cfs: 0, release_cfs: 654, release_source: 'reported' }),
  };
  const m = await Promise.all([
    open('b2-home', '/app/', 375, 1100, measured), open('b2-landing', '/', 1200, 1500, measured),
    open('b2-now-delayed', '/app/#/r/greers_ferry/now', 375, 900, measured), open('b2-tv-delayed', '/display/?dam=greers_ferry', 1280, 720, measured),
    open('b2-now-release', '/app/#/r/bull_shoals/now', 375, 900, measured), open('b2-tv-release', '/display/?dam=bull_shoals', 1280, 720, measured),
    open('b2-now-partial', '/app/#/r/greers_ferry/now', 375, 900, partial), open('b2-tv-partial', '/display/?dam=greers_ferry', 1280, 720, partial),
    open('b2-home-wide', '/app/', 1200, 1000, partial), open('b2-landing-partial', '/', 1200, 1500, partial), open('b2-tv-low', '/display/?dam=bull_shoals', 1280, 720, partial),
  ]);
  for (const i of [0, 1, 2, 3]) assert.match(m[i], /Data delayed · observed at .*5 hours ago/, 'b2 ' + i);
  for (const i of [0, 1, 4, 5]) { assert.match(m[i], /No generation observed/, 'b2 ' + i); assert.match(m[i], /10,000/, 'b2 ' + i); assert.match(m[i], /released without generation/, 'b2 ' + i); }
  for (const i of [6, 7]) assert.match(m[i], /Total release unavailable\. Turbine 20 cfs · spillway unknown/, 'b2 ' + i);
  for (const i of [8, 9, 10]) { assert.match(m[i], /Generating at low output/, 'b2 ' + i); assert.doesNotMatch(m[i], /Minimum flow only/, 'b2 ' + i); }
  for (const i of [1, 2, 3, 5, 6, 7]) assert.match(out[i], /Generation status unknown/, 'page ' + i);
  assert.match(out[6], /Bull Shoals Dam/); assert.doesNotMatch(out[6], /Norfork|\d cfs/);
  // B2-R01: pages left open for four hours. The network is down, then (on Maps) back with a new reading.
  const fresh = { greers_ferry: (d) => cur(d, { hour_start: iso(2), gen_mwh: 0, units_equiv: 0, turbine_cfs: 20, spill_cfs: 0, release_cfs: 20 }), bull_shoals: (d) => d };
  const leftOpen = (name, url, w, h, act) => open(name, url, w, h, fresh, async (p) => {
    assert.match(await p.evaluate(() => document.body.innerText), /No generation observed/, name);
    await p.route(/\/data\//, (r) => r.abort());
    await act(p);
  });
  const age = (p) => p.evaluate(() => document.querySelector('#status, .card, .river').innerText);
  const aged = await Promise.all([
    leftOpen('open-landing', '/', 1200, 1500, async (p) => { await p.clock.fastForward('04:00:00'); await p.waitForTimeout(300); }),
    leftOpen('open-tv', '/display/?dam=greers_ferry', 1280, 720, async (p) => { await p.clock.fastForward('04:00:00'); await p.waitForTimeout(300); }),
    // Under the web app's 10-minute reload, so only the minute timer can have changed these.
    ...['/app/', '/app/#/r/greers_ferry/now', '/app/#/r/greers_ferry/lake'].map((u, i) => leftOpen('open-web-' + i, u, 375, 900, async (p) => {
      const before = await age(p);
      await p.clock.fastForward('02:00');
      assert.notEqual(await age(p), before, u);
    })),
    leftOpen('open-map', '/app/#/r/greers_ferry/map', 375, 900, async (p) => {
      await p.waitForSelector('#mapbox svg');
      await p.click('#zin'); await p.click('#zin'); await p.clock.runFor(1000); // the map draws in the next frame, and this clock stands still
      const view = () => p.evaluate(() => { const s = document.querySelector('#mapbox svg'); s.dataset.same ??= Math.random(); return s.dataset.same + s.outerHTML.length + s.getAttribute('viewBox'); });
      const before = await view();
      await p.clock.fastForward('04:00:00'); await p.waitForTimeout(300);
      assert.match(await age(p), /Data delayed/);
      await p.unroute(/\/data\//);
      await p.route(/\/data\/greers_ferry\.json/, (r) => r.fulfill({ json: cur({ ...greers, generated_at: new Date(now.getTime() + 4 * 3600e3).toISOString() }, { hour_start: new Date(Math.floor(now / 3600e3 + 2) * 3600e3).toISOString(), gen_mwh: 48, units_equiv: 1, turbine_cfs: 3400, spill_cfs: 0, release_cfs: 3400 }) }));
      await p.clock.fastForward('10:01'); await p.waitForTimeout(300);
      assert.match(await age(p), /Generating/);
      assert.equal(await view(), before, 'the map was redrawn');
      // B2-R06: a spot saved now remembers the refreshed reading, the one in the header.
      await p.click('#pinmode');
      const box = await p.locator('#mapbox').boundingBox();
      await p.mouse.click(box.x + box.width / 3, box.y + box.height * 0.6);
      const [spot] = await p.evaluate(() => JSON.parse(localStorage.getItem('at.pins.greers_ferry')));
      assert.deepEqual([spot.release, spot.units], [3400, 1]);
      assert.match(await p.locator('#detail').innerText(), /When saved: .*3,400 cfs · 1\.0 units/);
    }),
  ]);
  for (const i of [0, 1]) assert.match(aged[i], /Data delayed · observed at/, 'left open ' + i);
  for (const i of [8, 9]) assert.match(m[i], /Total release unavailable\. Turbine 20 cfs · spillway unknown/, 'b2 ' + i); // B2-R02
  // Saving a spot with a real finger: one that slips or drifts a little, after a lift the page never heard of, and with a card open.
  const finger = async (name, act, saved) => {
    const c = await b.newContext({ viewport: { width: 393, height: 760 }, hasTouch: true, isMobile: true, serviceWorkers: 'block' });
    const p = await c.newPage(), errs = [];
    p.on('pageerror', (e) => errs.push(e.message));
    await p.route((u) => u.origin !== base, (r) => r.abort());
    await p.goto(base + '/app/#/r/norfork/map'); await p.waitForSelector('#mapbox svg g', { state: 'attached' });
    const cdp = await c.newCDPSession(p), wait = (ms) => new Promise((r) => setTimeout(r, ms));
    const touch = async (x, y, { slip = 0, hold = 40 } = {}) => {
      await p.locator('#mapbox').evaluate((e) => e.scrollIntoView({ block: 'center' }));
      const o = await p.locator('#mapbox').boundingBox(), send = (type, dx) => cdp.send('Input.dispatchTouchEvent', { type, touchPoints: dx == null ? [] : [{ x: o.x + x + dx, y: o.y + y }] });
      await send('touchStart', 0); if (slip) { await send('touchMove', slip / 2); await send('touchMove', slip); } await wait(hold); await send('touchEnd'); await wait(200);
    };
    const pins = () => p.evaluate(() => JSON.parse(localStorage.getItem('at.pins.norfork') || '[]'));
    await act(p, touch, pins);
    assert.equal((await pins()).length, saved, name);
    assert.deepEqual(errs, [], name);
    if (saved) {
      const inside = await p.evaluate(() => { const s = document.querySelector('#pinsave').getBoundingClientRect(), w = document.querySelector('#mapwrap').getBoundingClientRect(); return s.top >= w.top && s.bottom <= w.bottom; });
      assert.ok(inside, name + ': Done is cut off');
      await p.fill('#pinnote', 'Sowbugs'); await p.tap('.mapcard .x');   // closing keeps the note
      await p.reload(); await p.waitForSelector('.pinrow');
      assert.match(await p.innerText('.pinrow'), /Sowbugs/, name + ' after a reload');
      assert.equal(await p.locator('.m-pin').count(), 1, name);
    }
    await c.close();
  };
  await Promise.all([
    finger('button, then a tap that slips', async (p, touch) => { await p.tap('#pinmode'); await touch(150, 200, { slip: 8 }); }, 1),
    finger('a hold that drifts', (p, touch) => touch(150, 200, { slip: 8, hold: 800 }), 1),
    finger('a tap on open map only offers', async (p, touch, pins) => { await touch(60, 330); assert.equal((await pins()).length, 0); assert.match(await p.innerText('#detail'), /Save this spot\?/); await p.tap('#pinyes'); }, 1),
    finger('a slide saves nothing', (p, touch) => touch(150, 200, { slip: 60, hold: 800 }), 0),
    finger('with a card open', async (p, touch) => { await p.evaluate(() => document.querySelector('.ptrow').click()); await p.waitForTimeout(700); await p.tap('#pinmode'); await touch(150, 200); }, 1),
    finger('after a finger-up that never came', async (p, touch) => {
      await p.evaluate(() => { try { document.querySelector('#mapbox svg').dispatchEvent(new PointerEvent('pointerdown', { pointerId: 99, pointerType: 'touch', isPrimary: false, clientX: 100, clientY: 300 })); } catch { /* no such finger */ } });
      await p.tap('#pinmode'); await touch(150, 200);
    }, 1),
  ]);
  // R1 Batch 3. S-07: SWPA last answered yesterday, with a run later today. S-08: tomorrow has no schedule, a 20.4% chance and no hours.
  const today = now.toLocaleDateString('en-CA', { timeZone: 'America/Chicago' }), plus = (n) => new Date(Date.parse(today + 'T12:00:00Z') + n * 864e5).toISOString().slice(0, 10);
  const hourNow = +now.toLocaleString('en-US', { timeZone: 'America/Chicago', hour: 'numeric', hourCycle: 'h23' });
  const later = Array(24).fill(0).map((v, h) => (h === Math.min(23, hourNow + 1) ? 48 : 0)), zeros = Array(24).fill(0), stamp = new Date(now.getTime() - 24 * 3600e3).toISOString();
  const quiet = [0, 1, 2, 3, 4, 5, 6].map((n) => ({ date: plus(n), p_generate: 0.204, hourly_p: Array(24).fill(0.03), likely_units: zeros }));
  const good = (mw, checked_at) => (d) => cur({ ...d, forecast: quiet, schedule: [{ date: today, scheduled_mw: mw, actual_mwh: [], fetched_at: stamp, checked_at }] }, { hour_start: iso(2), gen_mwh: 0, units_equiv: 0, turbine_cfs: 20, spill_cfs: 0, release_cfs: 20 });
  const made = greers.generated_at; // a check can't be later than the feed that reports it
  const b3 = { greers_ferry: good(later, stamp), bull_shoals: good(zeros, made) };
  const warning = { features: [{ properties: { event: 'Flood Warning', headline: 'TEST: simulated flood warning', description: 'Simulated.', ends: new Date(now.getTime() + 864e5).toISOString() } }] };
  const nws = (f) => (p) => p.route('https://api.weather.gov/**', f).then(() => p.click('#refresh')).then(() => p.waitForTimeout(500));
  const s3 = await Promise.all([
    open('b3-home', '/app/', 375, 1100, b3), open('b3-landing', '/', 1200, 1500, b3),
    open('b3-old-now', '/app/#/r/greers_ferry/now', 375, 1100, b3), open('b3-old-schedule', '/app/#/r/greers_ferry/schedule', 375, 900, b3), open('b3-old-tv', '/display/?dam=greers_ferry', 1280, 720, b3),
    open('b3-odds-now', '/app/#/r/bull_shoals/now', 375, 1700, b3, nws((r) => r.fulfill({ json: { features: [] } }))), open('b3-odds-generation', '/app/#/r/bull_shoals/generation', 375, 900, b3), open('b3-odds-tv', '/display/?dam=bull_shoals', 1280, 720, b3),
    open('b3-checked-schedule', '/app/#/r/bull_shoals/schedule', 375, 900, b3),
    open('b3-alert', '/app/#/r/bull_shoals/now', 375, 900, b3, nws((r) => r.fulfill({ json: warning }))),
    open('b3-alert-saved', '/app/#/r/bull_shoals/now', 375, 900, b3, async (p) => { await nws((r) => r.fulfill({ json: warning }))(p); await nws((r) => r.fulfill({ status: 503 }))(p); }),
  ]);
  for (const i of [0, 1, 2, 3, 4]) { assert.match(s3[i], /Previously published schedule — verification unavailable/, 'b3 ' + i); assert.match(s3[i], /Last verified: /, 'b3 ' + i); }
  for (const i of [0, 1, 5, 6]) assert.match(s3[i], /Tomorrow: schedule unavailable; forecast generation probability 20%/, 'b3 ' + i);
  assert.match(s3[7], /Schedule unavailable; forecast generation probability 20%/); assert.match(s3[8], /Checked with SWPA: /);
  for (const [i, t] of s3.entries()) assert.doesNotMatch(t, /none planned|nothing planned|likely calm|likely no generation|safe window/i, 'b3 ' + i);
  assert.match(s3[2], /Weather alerts unavailable\./); assert.doesNotMatch(s3[2], /No active warnings/);
  assert.match(s3[5], /No active warnings reported\./); assert.match(s3[9], /Flood Warning/); assert.doesNotMatch(s3[9], /unavailable\. There|not currently verified/);
  assert.match(s3[10], /Weather alerts unavailable\.[\s\S]*Flood Warning[\s\S]*not currently verified/);
  // An open page whose schedule passes 3 hours since its last check says so within a minute, without a reload.
  const ageing = { bull_shoals: (d) => d, greers_ferry: good(zeros, new Date(now.getTime() - 179.5 * 60e3).toISOString()) };
  for (const t of ['now', 'schedule']) await open('b3-ageing-' + t, '/app/#/r/greers_ferry/' + t, 375, 900, ageing, async (p) => {
    const text = () => p.evaluate(() => document.body.innerText);
    assert.doesNotMatch(await text(), /verification unavailable/, t);
    await p.clock.fastForward('02:00'); await p.waitForTimeout(400);
    assert.match(await text(), /Previously published schedule — verification unavailable/, t);
  });
  // S-01 in the charts: today's 4 AM to 6 AM, and six hours of yesterday, have no reading; the hours around them are zeros and a run.
  const spotty = { bull_shoals: (d) => d, greers_ferry: (d) => {
    const f = good(later, made)(d), t0 = Math.floor(now / 3600e3) * 3600e3;
    const run = (h) => (h === 7 ? 96 : 0);
    f.schedule[0].scheduled_mw = Array(24).fill(0).map((v, h) => (h === 7 || h === 6 ? 96 : h === 20 ? null : 0));
    f.schedule[0].actual_mwh = Array(24).fill(0).map((v, h) => (h >= hourNow || [4, 5, 6].includes(h) ? null : run(h)));
    f.hourly = { rows: Array.from({ length: 96 }, (_, i) => [new Date(t0 - (97 - i) * 3600e3).toISOString(), i >= 50 && i < 56 ? null : i % 24 === 9 ? 96 : 0, null, null, null, 455, 266]) };
    return f;
  } };
  const gaps = await Promise.all([
    open('gaps-schedule', '/app/#/r/greers_ferry/schedule', 375, 1100, spotty), open('gaps-lake', '/app/#/r/greers_ferry/lake', 375, 1100, spotty),
    open('gaps-schedule-wide', '/app/#/r/greers_ferry/schedule', 1200, 1100, spotty), open('gaps-tv', '/display/?dam=greers_ferry', 1280, 720, spotty),
  ]);
  for (const i of [0, 2]) { assert.match(gaps[i], /3 hours have no metered reading \(narrow grey bars\)\. That does not mean zero\./); assert.match(gaps[i], /1 hour is missing from this schedule/); }
  assert.match(gaps[1], /6 hours are missing a generation reading \(shown grey\): .*That does not mean zero\./);
  // R1 Batch 5. W-02: the safety warning is on screen, not only in the page, for a valid zero, a stale and a missing reading.
  const SAFETY = 'Generation and river levels can change without notice. This app does not establish that it is safe to enter the river.';
  const states = { zero: fresh, stale: { ...fresh, greers_ferry: (d) => cur(d, { hour_start: iso(6), gen_mwh: 0, units_equiv: 0, turbine_cfs: 20, spill_cfs: 0, release_cfs: 20 }) }, missing: { ...fresh, greers_ferry: () => null } };
  const says = { zero: /No generation observed/, stale: /Data delayed/, missing: /unknown|cannot be verified/ };
  const views = [['landing', '/', 1200, 1000], ['landing-phone', '/', 375, 800], ['home', '/app/', 375, 900], ['home-wide', '/app/', 1200, 900], ['now', '/app/#/r/greers_ferry/now', 375, 900], ['schedule', '/app/#/r/greers_ferry/schedule', 375, 900], ['schedule-wide', '/app/#/r/greers_ferry/schedule', 1200, 900],
    ['generation', '/app/#/r/greers_ferry/generation', 375, 900], ['lake', '/app/#/r/greers_ferry/lake', 375, 900], ['tv', '/display/?dam=greers_ferry', 1280, 720], ['tv-tall', '/display/?dam=greers_ferry', 720, 1280]];
  let b5 = 0;
  for (const [state, feeds] of Object.entries(states)) for (const [name, url, w, h] of views) {
    const t = await open(`b5-${state}-${name}`, url, w, h, feeds, async (p) => {
      const line = p.locator('.safety');
      assert.equal(await line.innerText(), SAFETY, name);
      if (name.startsWith('landing')) await p.locator('#live').scrollIntoViewIfNeeded();
      if (name.startsWith('landing')) await p.evaluate(() => scrollTo(0, document.querySelector('#live').offsetTop));
      const box = await line.boundingBox();
      assert.ok(box.y >= 0 && box.y + box.height <= h, `${state} ${name}: the warning is off screen`);
      if (name === 'tv') assert.ok(await p.evaluate(() => [...document.querySelectorAll('.card,footer')].every((c) => c.scrollHeight <= c.clientHeight + 1 && c.getBoundingClientRect().bottom <= innerHeight)), state + ' TV: something is cut off');
    });
    assert.match(t, says[state], `${state} ${name}`); b5++;
  }
  // W-01: the website left open takes a new reading at the ten-minute mark, keeps it when the next update fails, and later calls it delayed.
  await open('b5-w01', '/', 1200, 1000, fresh, async (p) => {
    const card = () => p.evaluate(() => document.querySelector('.river').innerText), head = () => p.evaluate(() => document.querySelector('#liveAge').textContent);
    assert.match(await card(), /No generation observed/);
    const next = cur({ ...greers, generated_at: new Date(now.getTime() + 8 * 60e3).toISOString() }, { hour_start: iso(1), gen_mwh: 48, units_equiv: 1, turbine_cfs: 3400, spill_cfs: 0, release_cfs: 3400 });
    await p.route(/\/data\/greers_ferry\.json/, (r) => r.fulfill({ json: next }));
    await p.clock.fastForward('10:01'); await p.waitForTimeout(400);
    assert.match(await card(), /Generating · 1\.0 units/); assert.doesNotMatch(await head(), /failed/);
    await p.route(/\/data\//, (r) => r.abort());
    await p.clock.fastForward('10:01'); await p.waitForTimeout(400);
    assert.match(await card(), /Generating · 1\.0 units/); assert.match(await head(), /Latest update failed/);
    await p.clock.fastForward('04:00:00'); await p.waitForTimeout(400);
    assert.match(await card(), /Data delayed · observed at/); assert.doesNotMatch(await card(), /Generating/);
    await p.evaluate(() => scrollTo(0, document.querySelector('#live').offsetTop));
  });
  // Levels are judged by the clock, each on its own: a current generation reading beside a lake level from 8 hours ago and a tailwater
  // level from 6 hours ago (Little Red), and beside levels from two days ago (White River).
  const lost = (d, col, h) => { d.hourly.rows.filter((r) => now - Date.parse(r[0]) < h * 3600e3).forEach((r) => { r[col] = null; }); d.current.lake_at = null; delete d.current.tailwater_at; return cur(d, { hour_start: iso(2) }); };
  const levels = { greers_ferry: (d) => lost(lost(d, 5, 8), 6, 6), bull_shoals: (d) => lost(lost(d, 5, 48), 6, 48) };
  const lv = await Promise.all([
    open('levels-home', '/app/', 375, 1100, levels),
    open('levels-now', '/app/#/r/greers_ferry/now', 375, 900, levels),
    open('levels-landing', '/', 375, 1100, levels, (p) => p.evaluate(() => scrollTo(0, document.querySelector('#live').offsetTop))),
    open('levels-tv', '/display/?dam=greers_ferry', 1280, 720, levels, async (p) => assert.ok(await p.evaluate(() => [...document.querySelectorAll('.card,footer')].every((c) => c.scrollHeight <= c.clientHeight + 1 && c.getBoundingClientRect().bottom <= innerHeight)), 'levels TV: something is cut off')),
    open('levels-gone-now', '/app/#/r/bull_shoals/now', 375, 900, levels),
    open('levels-weather', '/app/#/r/greers_ferry/weather', 375, 900),
  ]);
  // A page left open: 4 hours later the forecasts, the weather and the water temperatures say how old they are, without any tap.
  const leaveOpen = (h) => async (p) => {
    await p.route(/\/data\//, (r) => r.abort());
    await p.evaluate(() => scrollTo(0, 300));
    await p.clock.setSystemTime(new Date(+now + h * 3600e3)); // only the clock; the next minute's check does the rest
    await p.clock.runFor(61e3); await p.waitForTimeout(500);
    if (/weather/.test(p.url())) assert.ok(await p.evaluate(() => scrollY) > 200, 'only the old parts are put in again, so the page does not go back to its top');
  };
  const open4 = await Promise.all([['now', /\(delayed forecast from[\s\S]*Data delayed · forecast from/], ['generation', /Data delayed · forecast from/], ['weather', /Last observation[\s\S]*Data delayed · forecast from/]].map(async ([t, want]) => {
    const x = await open('open-4h-' + t, `/app/#/r/greers_ferry/${t}`, 375, 900, null, leaveOpen(4)); assert.match(x, want, t); return x; }));
  assert.equal(open4.length, 3);
  for (const t of lv.slice(0, 4)) assert.match(t, /data delayed · measured/i);
  assert.match(lv[1], /Tailwater[\s\S]{0,20}No recent reading/i); assert.equal(lv[4].match(/No recent reading/g).length, 2);
  console.log('all', lv.length + open4.length + b5 + 1 + gaps.length + 2 + s3.length + out.length + bad.length + 4 + rr.length + m.length + aged.length, 'pages, 4 tabs and 2 river switches passed');
  await b.close(); srv.close();
});
