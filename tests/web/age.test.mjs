// Found by a separate review of R1: values that could pass for the present without showing how old they are, and older or
// stripped files that could take a good one's place.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import { gen, landing, makeFeed, NOW, river, tv } from './helpers.mjs';

const { whole, replaces, checkFeed } = globalThis.feedCheck;
/** The newest `n` hours of history have no lake (5) or tailwater (6) level. */
const without = (col, n, o) => { const f = makeFeed(o); f.hourly.rows.slice(-n).forEach((r) => { r[col] = null; }); return f; };

test('a tailwater level more than 3 hours older than the reading beside it is unknown', async () => {
  assert.equal(checkFeed(makeFeed()).current.tailwater_ft, 266.34);
  assert.equal(checkFeed(without(6, 3)).current.tailwater_ft, 266.34);
  assert.equal(checkFeed(without(6, 4)).current.tailwater_ft, null);
  assert.equal(checkFeed({ ...makeFeed(), hourly: undefined }).current.tailwater_ft, null, 'nothing says when it was measured');
  assert.equal(checkFeed(makeFeed({ current: { hour_start: null } })).current.tailwater_ft, null);
  assert.match(river.nowTab(without(6, 4), 'greers_ferry'), /No recent reading/);
  const t = await tv('?dam=greers_ferry', { greers_ferry: without(6, 4) });
  assert.match(t.text('tw'), /^–/);
});

test('a lake level more than a day older than the reading is unknown', () => {
  assert.equal(checkFeed(without(5, 24)).current.lake_ft, 455.24);
  const c = checkFeed(without(5, 25)).current;
  assert.deepEqual([c.lake_ft, c.lake_vs_top_conservation_ft], [null, null]);
});

test('a time without a time zone is no time', () => {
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
    assert.match(await river.gaugesPanel([{ usgs: '1', name: 'Gauge' }]), /Data delayed · measured Dec 21, 11:00 AM/, 'the oldest value shown');
    const panel = await river.waterTempPanel('x');
    assert.match(panel, /Last reading/); assert.match(panel, /Data delayed · measured Dec 21/); assert.doesNotMatch(panel, />Now</);
    files['gauges/1.json'].series['00010'] = [[sec(1), 10]]; util.clearFeedMemo();
    assert.match(await river.waterTempPanel('x'), />Now<[\s\S]*Measured 4:00 PM/);
  } finally { globalThis.fetch = real; }
});

const older = () => ({ ...makeFeed({ gens: [0, 96] }), generated_at: '2026-12-22T21:50:00+00:00' });
test('an older file does not replace a newer one, unless the newer one has an impossible time', async () => {
  assert.ok(replaces(makeFeed(), older(), NOW)); assert.ok(!replaces(older(), makeFeed(), NOW));
  assert.ok(replaces(makeFeed(), { ...makeFeed(), generated_at: '2027-01-22T22:50:00+00:00' }, NOW));
  const feeds = { greers_ferry: makeFeed() }, p = await landing(feeds), t = await tv('?dam=greers_ferry', feeds), before = [p.text(), t.text('gen')];
  feeds.greers_ferry = older(); await p.refresh(); await t.reload();
  assert.deepEqual([p.text(), t.text('gen')], before);
});

test('web app: the page and the offline copy keep the newer file, and a refresh that fails keeps the last reading', async () => {
  const docs = new URL('../../docs/', import.meta.url), util = await import(new URL('app/js/util.js', docs)), real = globalThis.fetch;
  const net = { file: makeFeed() }, on = {}, store = new Map();
  const answer = (body) => ({ ok: true, body, json: async () => JSON.parse(body), clone: () => answer(body) });
  const ask = async () => { if (!net.file) throw new Error('offline'); return answer(JSON.stringify(net.file)); };
  const ctx = vm.createContext({ URL, Date, Response: { error: () => 'error' }, fetch: ask, addEventListener: (k, f) => { on[k] = f; }, location: { origin: 'https://example.test' },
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

test('whole: a supporting file that lost a part its screen needs is refused', () => {
  const line = Array.from({ length: 12 }, (_, i) => [-92 + i / 100, 35.5]);
  const good = {
    'local/norfork.json': { river: 'norfork', emergency: { call_first: '911' }, safety: {} },
    'fishing/ouachita.json': { water: { id: 'ouachita' }, regulations: { summary: 'Rules', sections: [{ title: 'Trout' }] } },
    'hatches/norfork.json': { river: 'norfork', hatches: [{ name: 'Sulphur', months: [5, 6] }] },
    'guides/norfork.json': { dam_id: 'norfork', entries: [{ name: 'A guide' }] },
    'water_temp/norfork.json': { river: 'norfork', sites: [{ usgs: '1', name: 'Dam', normal_by_doy: null }] },
    'weather/norfork.json': { generated_at: '2026-12-22T22:50:00Z', station: null, observation: null, hourly: [{ startTime: '2026-12-22T17:00:00-06:00', temperature: 40, shortForecast: 'Clear' }], daily: [{ startTime: '2026-12-22T17:00:00-06:00', temperature: 40, shortForecast: 'Clear' }] },
    'maps/norfork.json': { id: 'norfork', river: 'North Fork River', dam: [-92, 35.5], bbox: [0, 0, 1, 1], mapBbox: [0, 0, 1, 1], riverLine: line, lake: [], lakeOutline: [], points: [{ name: 'Ramp', coord: [-92, 35.5] }] },
  };
  for (const [path, f] of Object.entries(good)) {
    assert.ok(whole(path, f), path);
    for (const k of Object.keys(f)) { const { [k]: gone, ...rest } = f; assert.ok(!whole(path, rest), `${path} without ${k}`); }
    assert.ok(!whole(path.replace(/\/.*/, '/beaver.json'), f) || path.startsWith('weather/'), `${path} for another river`);
  }
  assert.ok(!whole('unknown/norfork.json', { id: 'norfork' }));
});
