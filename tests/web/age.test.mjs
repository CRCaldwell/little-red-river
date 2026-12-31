// Found by a separate review of R1: values that could pass for the present without showing how old they are, and older or
// stripped files that could take a good one's place.
import test, { mock } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import { day, flat, gen, landing, makeFeed, NOW, river, seal, tv } from './helpers.mjs';

const { replaces, checkFeed } = globalThis.feedCheck, whole = (path, f) => globalThis.feedCheck.whole(path, seal(f));
/** The newest `n` hours of history have no lake (5) or tailwater (6) level. */
const without = (col, n, o) => { const f = makeFeed(o); f.hourly.rows.slice(-n).forEach((r) => { r[col] = null; }); return f; };

/** Runs `f` with the clock at `t` ("17:00" today, or a full time). */
const atTime = async (t, f) => { mock.timers.setTime(Date.parse(t.length > 5 ? t : `2026-12-22T${t}:00-06:00`)); try { return await f(); } finally { mock.timers.setTime(NOW); } };
const newest = (f) => { const l = gen.levels(f); return [l.lake, l.vs, l.lakeNote, l.tailwater]; };

test('each level is judged by the clock, on its own, not by the generation reading beside it', async () => {
  // The reading is the hour ending 4 PM in every case, and the clock says 5 PM. ChatGPT's case: tailwater from noon, lake from yesterday 3 PM.
  const f = without(6, 3);
  f.hourly.rows.slice(-24).forEach((r) => { r[5] = null; });
  assert.equal(gen.genStatus(f), 'off', 'the generation reading itself is current');
  assert.deepEqual(newest(f), [null, null, '', null]);
  const now = river.nowTab(f, 'greers_ferry'), home = (await landing({ greers_ferry: f })).text(), t = await tv('?dam=greers_ferry', { greers_ferry: f });
  assert.doesNotMatch(now + home + t.all(), /455\.2|266\.3|-6\.8/);
  assert.equal(now.match(/No recent reading/g).length, 2);
  assert.match(home, /Lake unavailable/);
  assert.deepEqual([t.text('lake'), t.text('pool'), t.text('tw')], ['– unavailable', '–', '– unavailable']);
});

test('tailwater: three hours by the clock, then unknown', async () => {
  assert.deepEqual(newest(without(6, 1)), [455.24, -6.8, '', 266.34], 'measured at 2 PM');
  assert.equal(newest(without(6, 2))[3], null, 'measured at 1 PM');
  await atTime('18:00', () => assert.equal(newest(makeFeed())[3], 266.34));
  await atTime('18:01', () => { assert.equal(newest(makeFeed())[3], null); assert.equal(gen.genStatus(makeFeed()), 'off', 'one goes without the other'); });
});

test('lake: after three hours it shows when it was measured, after a day it is unknown', async () => {
  assert.deepEqual(newest(without(5, 2)).slice(0, 3), [455.24, -6.8, 'Data delayed · measured 1:00 PM']);
  assert.deepEqual(newest(without(5, 22)).slice(0, 3), [455.24, -6.8, 'Data delayed · measured Dec 21, 5:00 PM']);
  assert.deepEqual(newest(without(5, 23)).slice(0, 3), [null, null, '']);
  const f = without(5, 2), t = await tv('?dam=greers_ferry', { greers_ferry: f });
  assert.match(river.nowTab(f, 'greers_ferry'), /455\.24[\s\S]*-6\.8 ft vs\. full pool · Data delayed · measured 1:00 PM/);
  assert.match((await landing({ greers_ferry: f })).text(), /Lake 455\.2 ft .*Lake level: Data delayed · measured 1:00 PM/);
  assert.match(t.text('parts'), /Lake level: data delayed · measured 1:00 PM/);
});

test('a page left open takes down a level when its time is up', async () => {
  const p = await landing({ greers_ferry: makeFeed() }), t = await tv('?dam=greers_ferry', { greers_ferry: makeFeed() });
  assert.match(t.text('tw'), /266\.34/); assert.match(p.text(), /Lake 455\.2 ft/);
  await atTime('18:01', () => { t.minute(); p.minute(); assert.match(t.text('tw'), /unavailable/); assert.match(p.text(), /Lake level: Data delayed · measured 3:00 PM/); });
  await atTime('2026-12-23T15:01:00-06:00', () => { p.minute(); assert.match(p.text(), /Lake unavailable/); });
});

test('a level that nothing dates, or that comes from the future, is unknown; the older of two times counts', () => {
  assert.deepEqual(newest({ ...makeFeed(), hourly: undefined }), [null, null, '', null]);
  assert.equal(newest(makeFeed({ current: { hour_start: null } }))[3], 266.34, 'its age has nothing to do with the generation reading');
  assert.equal(newest(makeFeed({ current: { tailwater_at: '2026-12-22T12:00:00-06:00' } }))[3], null);
  assert.equal(newest(makeFeed({ current: { lake_at: '2026-12-21T15:00:00-06:00' } }))[0], null);
  return atTime('14:50', () => assert.deepEqual(newest(makeFeed()), [null, null, '', null]));
});

test('a saved weather report never passes for the present', async () => {
  const real = globalThis.fetch, util = await import(new URL('../../docs/app/js/util.js', import.meta.url)), iso = (h) => new Date(NOW + h * 36e5).toISOString();
  const w = (seen, made) => ({ generated_at: made === undefined ? iso(0) : made === null ? undefined : iso(-made), station: { id: 'KHBZ', name: 'Heber Springs', miles: 3 }, observation: { timestamp: iso(-seen), temperature: { value: 10 }, textDescription: 'Fair' },
    hourly: [-3, -2, -1, 0].map((h) => ({ startTime: iso(h), temperature: 40 + h, shortForecast: h < 0 ? 'Past hour' : 'Coming hour', windDirection: 'N', windSpeed: '5 mph' })),
    daily: [-20, -8, 4].map((h) => ({ startTime: iso(h), name: h < -12 ? 'Yesterday' : h < 0 ? 'Today' : 'Tonight', isDaytime: false, temperature: 30, shortForecast: 'Clear', windDirection: 'N', windSpeed: '5 mph' })) });
  const show = async (seen, made) => { util.clearFeedMemo(); globalThis.fetch = async () => ({ ok: true, json: async () => w(seen, made) }); return (await river.weatherTab(`w${seen}${made}`, 35, -92)).replace(/<[^>]*>/g, ' '); };
  try {
    assert.match(await show(1), /Right now[\s\S]*50°[\s\S]*Measured 4:00 PM/);
    const late = await show(5), old = await show(30);
    assert.match(late, /Last observation[\s\S]*50°[\s\S]*Data delayed · measured noon/); assert.doesNotMatch(late, /Right now|Past hour|Yesterday/); assert.match(late, /Next hours: Coming hour/);
    assert.match(old, /No recent observation/); assert.doesNotMatch(old, /50°/);
    // The forecast has an age of its own: when the report was made.
    assert.doesNotMatch(await show(1, 3), /Data delayed/);
    const aged = await show(1, 5), gone = [await show(1, 25), await show(1, null)];
    assert.equal(aged.match(/Data delayed · forecast from noon/g).length, 3, 'next hours, 7 days and 24 hours'); assert.match(aged, /Next hours: Coming hour/);
    for (const g of gone) { assert.match(g, /Right now[\s\S]*50°/); assert.match(g, /Next 7 days\s+Forecast unavailable/); assert.doesNotMatch(g, /Coming hour|Tonight/); }
  } finally { globalThis.fetch = real; }
});

test('our generation and rain forecast has an age of its own: when the feed was made', async () => {
  const day = { p_generate: 0.8, likely_units: Array(24).fill(0).map((_, h) => (h === 19 ? 1 : 0)), p_on: Array(24).fill(0.1) };
  const dates = ['2026-12-21', '2026-12-22', '2026-12-23', '2026-12-24', '2026-12-25', '2026-12-26'];
  const feed = (hours) => { const f = makeFeed({ schedule: [], forecast: dates.map((date) => ({ ...makeFeed().forecast[0], ...day, date })) }); f.rain_forecast = dates.map((date) => ({ date, pop: 70, rain_in: 0.5 }));
    f.usace_release_forecast = dates.map((date) => ({ date, release_cfs: 4321, approx_unit_hours: 5 })); if (hours === null) delete f.generated_at; else f.generated_at = new Date(NOW - hours * 36e5).toISOString(); return f; };
  const { forecastTab } = await import(new URL('../../docs/app/js/schedule.js', import.meta.url)), text = (h) => h.replace(/<[^>]*>/g, ' ');
  for (const tab of [(f) => river.nowTab(f, 'greers_ferry'), forecastTab]) {
    const fresh = text(tab(feed(1))), late = text(tab(feed(5))), gone = [25, null].map((h) => text(tab(feed(h))));
    assert.match(fresh, /Likely 1 unit/); assert.doesNotMatch(fresh, /Data delayed · forecast|Dec 21/, 'a day that is over is gone');
    assert.match(late, /Data delayed · forecast from noon/); assert.match(late, /Likely 1 unit/);
    for (const g of gone) assert.doesNotMatch(g, /Likely 1 unit|70%|4,321|forecast from/);
  }
  assert.match(text(forecastTab(feed(5))), /70%[\s\S]*4,321/);
  const tvAt = async (h) => { const f = feed(h); return tv('?dam=greers_ferry', { greers_ferry: f }); };
  // The home card, "Today and tomorrow" and the TV page take figures and times from it too.
  for (const [h, want] of [[1, ''], [5, 'noon']]) {
    const next = gen.windowSummary(gen.nextGeneration(feed(h))), gap = gen.dayGap(feed(h), '2026-12-23'), t = await tvAt(h);
    assert.equal(next, `Today 7pm–8pm · likely 1 unit · no confirmed schedule${want && ' · delayed forecast from noon'}`);
    for (const x of [gap, t.text('todayLabel'), t.text('tomorrow')]) assert.equal(/\(delayed forecast from noon\)$/.test(x), !!want, x);
  }
  assert.match((await tvAt(1)).text('updated'), /Feed updated 4:00 PM/);
  assert.match((await tvAt(25)).text('updated'), /Feed updated Dec 21, 4:00 PM.*feed is late/);
  assert.match((await tvAt(null)).text('updated'), /Feed time unknown/);
});

test('the forecast bars on every page say when they are from an old forecast, also beside a schedule', async () => {
  const one = (o = {}) => { const f = makeFeed({ schedule: [0, 1].map((n) => ({ date: day(n), scheduled_mw: flat(48) })), forecast: [0, 1].map((n) => ({ date: day(n), p_generate: 0.9, hourly_p: flat(0.9), likely_units: flat(1) })), ...o }); f.schedule.forEach((s) => { s.checked_at = '2026-12-22T22:50:00Z'; }); f.generated_at = '2026-12-22T19:00:00Z'; return f; };
  const schedules = { both: one().schedule, 'today only': one().schedule.slice(0, 1), 'tomorrow only': one().schedule.slice(1), none: [], 'tomorrow in part': [one().schedule[0], { date: day(1), scheduled_mw: flat(48).map((v, h) => (h > 11 ? null : v)) }] };
  for (const [name, schedule] of Object.entries(schedules)) {
    const f = one({ schedule }), t = await tv('?dam=greers_ferry', { greers_ferry: f });
    assert.match(t.html('strip'), /background/);
    assert.match(`${t.text('tomorrow')} ${t.text('calm')}`, /forecast from 1:00 PM/, `TV page, tomorrow: ${name}`);
    if (!schedule[0] || schedule[0].date !== day(0)) assert.match(t.text('todayLabel'), /forecast from 1:00 PM/, `TV page, today: ${name}`);
    const app = river.nowTab(f, 'greers_ferry').match(/Today and tomorrow[\s\S]*?<\/section>/)[0].replace(/<[^>]*>/g, ' ');
    assert.equal(/forecast from 1:00 PM/.test(app), name !== 'both', `web app: ${name}`);
  }
  const fresh = one(); fresh.generated_at = '2026-12-22T22:50:00Z';
  assert.doesNotMatch((await tv('?dam=greers_ferry', { greers_ferry: fresh })).all(), /forecast from/);
});

test("another river's file is no answer, whatever kind it is", () => {
  const { ours } = globalThis.feedCheck, good = { 'greers_ferry.json': { dam: { id: 'greers_ferry' } }, 'greers_ferry_history.json': { dam: 'greers_ferry' }, 'maps/ouachita.json': { id: 'ouachita' }, 'gauges/07076000.json': { site: '07076000' },
    'fishing/greers_ferry.json': { dam: { id: 'greers_ferry' } }, 'fishing/ouachita.json': { water: { id: 'ouachita' } }, 'guides/norfork.json': { dam_id: 'norfork' }, 'local/norfork.json': { river: 'norfork' }, 'hatches/norfork.json': { river: 'norfork' }, 'water_temp/norfork.json': { river: 'norfork' }, 'weather/norfork.json': { river: 'norfork' } };
  const other = JSON.stringify(good).replace(/:"(greers_ferry|ouachita|norfork|07076000)"/g, ':"beaver"');
  for (const [path, f] of Object.entries(good)) { assert.ok(ours(path, f), path); for (const bad of [JSON.parse(other)[path], ...(path.startsWith('weather/') ? [] : [{}]), null, []]) assert.ok(!ours(path, bad), `${path} ${JSON.stringify(bad)}`); }
  assert.ok(ours('index.json', { dams: [] })); assert.ok(!ours('index.json', null));
});

test('a time without a time zone is no time', () => {
  assert.ok(gen.forecastAge('2026-12-22T22:50:00').gone);
  const f = makeFeed({ hourStart: '2026-12-22T15:00:00-06:00' });
  f.current.hour_start = '2026-12-22T15:00:00';
  assert.equal(gen.genStatus(f), 'unknown');
  assert.ok(!whole('greers_ferry.json', f));
  assert.ok(!whole('greers_ferry.json', { ...makeFeed(), generated_at: '2026-12-22T22:50:00' }));
});

test('gauge readings carry their time, and "Data delayed" after 3 hours', () => {
  const at = (min) => gen.gaugeSeen((NOW - min * 60e3) / 1000);
  assert.deepEqual(at(15), { late: false, text: 'Measured 4:45 PM' });
  assert.equal(at(180).late, false);
  assert.deepEqual(at(181), { late: true, text: 'Data delayed · measured 1:59 PM' });
  assert.deepEqual(at(26 * 60), { late: true, text: 'Data delayed · measured Dec 21, 3:00 PM' });
  assert.equal(at(-30).late, true);
});

test('gauge panels show when each value was measured', async () => {
  const real = globalThis.fetch, util = await import(new URL('../../docs/app/js/util.js', import.meta.url)), sec = (h) => NOW / 1000 - h * 3600;
  const files = { 'gauges/1.json': { site: '1', generated_at: '2026-12-22T22:50:00Z', series: { '00060': [[sec(1), 310]], '00010': [[sec(30), 10]] } },
    'water_temp/x.json': { river: 'x', sites: [{ usgs: '1', name: 'Below the dam', normal_by_doy: null }] } };
  globalThis.fetch = async (u) => { const k = Object.keys(files).find((f) => u.endsWith(f)); return { ok: !!k, json: async () => structuredClone(files[k]) }; };
  try {
    const both = await river.gaugesPanel([{ usgs: '1', name: 'Gauge' }]);
    assert.match(both, /class="">Flow: measured 4:00 PM</, 'each value has its own time');
    assert.match(both, /class="unk">Water temp: data delayed · measured Dec 21, 11:00 AM</);
    const panel = await river.waterTempPanel('x');
    assert.match(panel, /Last reading/); assert.match(panel, /Data delayed · measured Dec 21/); assert.doesNotMatch(panel, />Now</);
    files['gauges/1.json'].series['00010'] = [[sec(1), 10]]; util.clearFeedMemo();
    assert.match(await river.waterTempPanel('x'), />Now<[\s\S]*Measured 4:00 PM/);
    const same = await river.gaugesPanel([{ usgs: '1', name: 'Gauge' }]);
    assert.equal(same.match(/easured 4:00 PM/g).length, 1, 'one line when they were measured together');
  } finally { globalThis.fetch = real; }
});

const older = () => ({ ...makeFeed({ gens: [0, 96] }), generated_at: '2026-12-22T21:50:00+00:00' });
test('an older file does not replace a newer one, unless the newer one has an impossible time', async () => {
  assert.ok(replaces(makeFeed(), older(), NOW)); assert.ok(!replaces(older(), makeFeed(), NOW));
  assert.ok(replaces(makeFeed(), { ...makeFeed(), generated_at: '2027-01-22T22:50:00+00:00' }, NOW));
  assert.ok(!replaces({ ...makeFeed(), generated_at: undefined }, makeFeed(), NOW), 'a file that doesn\'t say when it was made');
  assert.ok(!replaces({ ...makeFeed(), generated_at: 'today' }, makeFeed(), NOW));
  assert.ok(replaces(makeFeed(), { ...makeFeed(), generated_at: undefined }, NOW), 'a copy saved by an earlier version of the app');
  const feeds = { greers_ferry: makeFeed() }, p = await landing(feeds), t = await tv('?dam=greers_ferry', feeds), before = [p.text(), t.text('gen')];
  feeds.greers_ferry = older(); await p.refresh(); await t.reload();
  assert.deepEqual([p.text(), t.text('gen')], before);
});

test('web app: the page and the offline copy keep the newer file, and a refresh that fails keeps the last reading', async () => {
  const docs = new URL('../../docs/', import.meta.url), util = await import(new URL('app/js/util.js', docs)), real = globalThis.fetch;
  const net = { file: makeFeed() }, on = {}, store = new Map();
  const answer = (body) => ({ ok: true, body, json: async () => JSON.parse(body), arrayBuffer: async () => 0, clone: () => answer(body) });
  const ask = async () => { if (!net.file) throw new Error('offline'); return answer(JSON.stringify(seal(net.file))); };
  const ctx = vm.createContext({ URL, Date, setTimeout, clearTimeout, Response: { error: () => 'error' }, fetch: ask, addEventListener: (k, f) => { on[k] = f; }, location: { origin: 'https://example.test' },
    caches: { open: async () => ({ put: async (k, r) => store.set(k, r), match: async (k) => store.get(k)?.clone() }) }, importScripts: (p) => vm.runInContext(readFileSync(new URL('app/' + p, docs), 'utf8'), ctx) });
  ctx.self = ctx;
  vm.runInContext(readFileSync(new URL('app/sw.js', docs), 'utf8'), ctx);
  const sw = async () => { let r; on.fetch({ request: { method: 'GET', url: 'https://example.test/data/greers_ferry.json' }, respondWith: (x) => { r = x; } }); return (await r).json(); };
  globalThis.fetch = ask;
  try {
    util.clearFeedMemo();
    for (const next of [makeFeed(), older(), null]) {
      net.file = next;
      assert.equal((await sw()).current.gen_mwh, 0);
      util.clearFeedMemo();
      assert.equal((await util.feed('greers_ferry.json')).current.gen_mwh, 0);
    }
    net.file = { ...makeFeed({ gens: [0, 48] }), generated_at: '2026-12-22T22:55:00+00:00' }; util.clearFeedMemo();
    assert.equal((await util.feed('greers_ferry.json')).current.gen_mwh, 48);
    assert.equal((await sw()).current.gen_mwh, 48);
  } finally { globalThis.fetch = real; }
});

test('web app: a request that never answers is given up, a slow one is waited for, and both leave the best copy saved', async () => {
  const docs = new URL('../../docs/', import.meta.url), util = await import(new URL('app/js/util.js', docs)), real = [globalThis.fetch, AbortSignal.timeout];
  const on = {}, older = seal(makeFeed()), newer = seal({ ...makeFeed(), generated_at: '2026-12-22T22:55:00+00:00' });
  let sent = older, wait = 0, limits = [];
  const response = (f) => { const r = { ok: true, json: async () => JSON.parse(JSON.stringify(f)), arrayBuffer: async () => 0, clone: () => r }; return r; };
  // `wait` in ms; Infinity = never. The body can hang too: the first bytes arrive, the rest don't.
  const ask = (_, { signal } = {}) => new Promise((ok, no) => { signal?.addEventListener('abort', () => no(signal.reason)); if (wait === 'body') ok({ ...response(sent), clone: () => ({ arrayBuffer: () => new Promise(() => {}) }) }); else if (wait < 1e4) setTimeout(() => ok(response(sent)), wait); });
  const stores = {}, kept = [];
  const open = async (n) => { const m = (stores[n] ??= new Map()), key = (k) => (typeof k === 'string' ? k : k.url); return { put: async (k, r) => { m.set(key(k), r); }, match: async (k) => m.get(key(k))?.clone() }; };
  const ctx = vm.createContext({ URL, Date, fetch: ask, clearTimeout, setTimeout: (f, ms) => { assert.equal(ms, 8000); return setTimeout(f, 20); }, // 20 ms instead of eight seconds
    Response: { error: () => 'error' }, addEventListener: (k, f) => { on[k] = f; }, location: { origin: 'https://example.test' }, caches: { open }, importScripts: (p) => vm.runInContext(readFileSync(new URL('app/' + p, docs), 'utf8'), ctx) });
  ctx.self = ctx;
  vm.runInContext(readFileSync(new URL('app/sw.js', docs), 'utf8'), ctx);
  const sw = (path) => { let r; on.fetch({ request: { method: 'GET', url: 'https://example.test' + path }, respondWith: (x) => { r = x; }, waitUntil: (p) => kept.push(p) }); return Promise.race([r, new Promise((_, no) => { setTimeout(() => no(new Error('still waiting')), 1500); })]); };
  const GF = '/data/greers_ferry.json', JS = '/app/js/gen.js', made = async (r) => (await r.json()).generated_at;
  globalThis.fetch = ask; AbortSignal.timeout = (ms) => { limits.push(ms); const c = new AbortController(); setTimeout(() => c.abort(), 1); return c.signal; };
  try {
    wait = 60; // slower than the limit with nothing saved: the answer is worth waiting for
    assert.equal(await made(await sw(GF)), older.generated_at);
    assert.equal(await made(await sw(JS)), older.generated_at);
    await Promise.all(kept);
    for (wait of [Infinity, 'body']) for (const path of [GF, JS]) assert.equal(await made(await sw(path)), older.generated_at, `${path} ${wait}`);
    kept.length = 0; sent = newer; wait = 60; // slow with a saved copy: that one is shown now, and the new one is there next time
    assert.equal(await made(await sw(GF)), older.generated_at);
    await Promise.all(kept); wait = Infinity;
    assert.equal(await made(await sw(GF)), newer.generated_at);
    // The page itself, for browsers without the offline copy.
    wait = 0; util.clearFeedMemo(); AbortSignal.timeout = (ms) => { limits.push(ms); return undefined; };
    await util.feed('greers_ferry.json');
    wait = Infinity; util.clearFeedMemo(); AbortSignal.timeout = (ms) => { limits.push(ms); const c = new AbortController(); setTimeout(() => c.abort(), 1); return c.signal; };
    assert.equal((await util.feed('greers_ferry.json')).dam.id, 'greers_ferry');
    assert.equal(limits.at(-1), 12e3);
    await assert.rejects(util.feed('beaver.json')); assert.equal(limits.at(-1), 30e3);
  } finally { [globalThis.fetch, AbortSignal.timeout] = real; }
});

test('whole: a supporting file that lost a part its screen needs is refused', () => {
  const line = Array.from({ length: 12 }, (_, i) => [-92 + i / 100, 35.5]);
  const stretch = { name: 'Quarry Park', kind: 'catch_release', fromMile: 0, toMile: 1, line: line.slice(0, 3) };
  const good = {
    'local/norfork.json': { river: 'norfork', emergency: { call_first: '911' }, safety: { tips: ['Watch the water'] } },
    'fishing/ouachita.json': { water: { id: 'ouachita' }, regulations: { summary: 'Rules', sections: [{ name: 'Trout', rules: ['Five a day'] }] } },
    'hatches/norfork.json': { river: 'norfork', hatches: [{ name: 'Sulphur', months: [5, 6] }] },
    'guides/norfork.json': { dam_id: 'norfork', entries: [{ name: 'A guide' }] },
    'water_temp/norfork.json': { river: 'norfork', sites: [{ usgs: '1', name: 'Dam', normal_by_doy: null }] },
    'weather/norfork.json': { river: 'norfork', station: null, observation: null, hourly: [{ startTime: '2026-12-22T17:00:00-06:00', temperature: 40, shortForecast: 'Clear' }], daily: [{ startTime: '2026-12-22T17:00:00-06:00', temperature: 40, shortForecast: 'Clear' }] },
    'maps/norfork.json': { id: 'norfork', river: 'North Fork River', dam: [-92, 35.5], bbox: [0, 0, 1, 1], mapBbox: [0, 0, 1, 1], riverLine: line, lake: [], lakeOutline: [], points: [{ name: 'Ramp', coord: [-92, 35.5] }], areas: [stretch], closures: [{ ...stretch, kind: 'closed' }] },
  };
  for (const [path, body] of Object.entries(good)) {
    const f = { generated_at: '2026-12-22T22:50:00Z', ...body };
    assert.ok(whole(path, f), path);
    for (const k of Object.keys(f)) { const { [k]: gone, ...rest } = f; assert.ok(!whole(path, rest), `${path} without ${k}`); }
    assert.ok(!whole(path.replace(/\/.*/, '/beaver.json'), f), `${path} for another river`);
  }
  const map = { generated_at: '2026-12-22T22:50:00Z', ...good['maps/norfork.json'] }, rules = (sections) => ({ generated_at: '2026-12-22T22:50:00Z', water: { id: 'ouachita' }, regulations: { summary: 'Rules', sections } });
  for (const k of ['areas', 'closures']) for (const bad of [[], null, {}, ['x'], [{}], [{ ...stretch, line: [] }], [{ ...stretch, fromMile: null }], [{ ...stretch, season: ['Nov 1'] }]])
    assert.ok(!whole('maps/norfork.json', { ...map, [k]: bad }), `${k}: ${JSON.stringify(bad)}`);
  assert.ok(whole('maps/ouachita.json', { ...map, id: 'ouachita', areas: [], closures: [] }), 'a river without any says so');
  assert.ok(!whole('maps/ouachita.json', { ...map, id: 'ouachita', areas: [], closures: undefined }));
  for (const bad of [[{}], [{ name: 'Trout' }], [{ name: 'Trout', rules: [] }], [{ rules: ['Five a day'] }], [{ name: 'Trout', rules: [null] }]]) assert.ok(!whole('fishing/ouachita.json', rules(bad)), JSON.stringify(bad));
  assert.ok(!whole('unknown/norfork.json', { generated_at: '2026-12-22T22:50:00Z', id: 'norfork' }));
});
