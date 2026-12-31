// R1 directive W-01: a file with a missing or broken part never takes the place of the last good one, on the website, in the web
// app, on the TV page or in the web app's offline copy. The same rules as Android (B4-AND-01 and B4-AND-02).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import vm from 'node:vm';
import { gen, landing, makeFeed, seal, tv } from './helpers.mjs';
const fishing = await import('../../docs/app/js/fishing.js');

const whole = (path, f) => globalThis.feedCheck.whole(path, seal(f)); // what is left is counted again, so each part's own rule is what refuses it
const good = () => makeFeed({ turbine: 20, spill: 2000, release: 2020 }); // water released without generation
const lost = (keys, f = good()) => { for (const k of keys) delete f.current[k]; return f; };
const FLOWS = ['turbine_cfs', 'spill_cfs', 'release_cfs'];
const edit = (o) => ({ ...good(), ...o });
const day = good().schedule[0], hourly = good().hourly;
const DAMAGED = {
  'no flow figures': lost(FLOWS), 'current {}': edit({ current: {} }), 'current null': edit({ current: null }), 'negative generation': edit({ current: { ...good().current, gen_mwh: -4 } }), 'text for a reading': edit({ current: { ...good().current, release_cfs: '2020' } }),
  'schedule [text]': edit({ schedule: ['broken'] }), 'schedule null': edit({ schedule: null }), 'schedule of 23 hours': edit({ schedule: [{ ...day, scheduled_mw: day.scheduled_mw.slice(1) }] }),
  'forecast [text]': edit({ forecast: ['broken'] }), 'forecast null': edit({ forecast: null }), 'history rows text': edit({ hourly: { ...hourly, rows: 'broken' } }), 'history row cut short': edit({ hourly: { ...hourly, rows: [hourly.rows[0].slice(0, 3)] } }),
  'no history': edit({ hourly: undefined }), 'no publication time': edit({ generated_at: undefined }),
};

test('whole: every damaged file is refused, a reading that is explicitly null is not', () => {
  assert.ok(whole('greers_ferry.json', good()));
  for (const [name, f] of Object.entries(DAMAGED)) assert.ok(!whole('greers_ferry.json', JSON.parse(JSON.stringify(f))), name);
  for (const k of Object.keys(good().current)) assert.ok(!whole('greers_ferry.json', lost([k])), k);
  assert.ok(whole('greers_ferry.json', makeFeed({ current: Object.fromEntries(Object.keys(good().current).map((k) => [k, null])), schedule: [], forecast: [] })));
  assert.ok(!whole('norfork.json', good()));
  const dams = Object.entries(globalThis.feedCheck.RIVERS).map(([id, d]) => ({ id, name: d.name, river: d.river })), index = { generated_at: '2026-12-22T22:50:00+00:00', dams };
  assert.ok(whole('index.json', index));
  for (const bad of [{ ...index, dams: [{ id: 'greers_ferry' }] }, { ...index, dams: dams.slice(1) }, { dams }, {}, null]) assert.ok(!whole('index.json', bad));
  const gauge = { site: '07359002', generated_at: '2026-12-22T22:50:00+00:00', series: { '00060': [[1766440800, 310]] } };
  assert.ok(whole('gauges/07359002.json', gauge));
  for (const bad of [{ ...gauge, site: '07076000' }, { ...gauge, series: undefined }, { ...gauge, series: {} }, { ...gauge, series: { '00060': [] } }, { ...gauge, series: { '00060': [[1766440800, null]] } }, {}, [], null]) assert.ok(!whole('gauges/07359002.json', bad));
  const lake = { dam: 'norfork', generated_at: '2026-12-22T06:00:00+00:00', rows: [['2026-12-21', 552.1, null]] };
  assert.ok(whole('norfork_history.json', lake));
  for (const bad of [{ ...lake, dam: 'beaver' }, { ...lake, rows: undefined }, { ...lake, generated_at: undefined }, { ...lake, generated_at: 'yesterday' }, { ...lake, generated_at: '2026-12-22T06:00:00' }, { ...lake, rows: [] }, { ...lake, rows: [['2026-12-21', 'x', null]] }]) assert.ok(!whole('norfork_history.json', bad));
});

test('whole: the maps, rules, safety pages, hatches and guides kept in this repository all pass, so a refused one is noticed here', () => {
  const dir = new URL('../../data/', import.meta.url), read = (p) => JSON.parse(readFileSync(new URL(p, dir), 'utf8')), generated_at = '2026-12-22T22:50:00+00:00';
  for (const [kind, from] of [['maps', 'rivermaps'], ['local', 'local'], ['hatches', 'hatches'], ['guides', 'guides'], ['water_temp', 'water_temp'], ['fishing', 'regulations']])
    for (const name of readdirSync(new URL(from, dir)).filter((n) => n !== 'directory.json')) {
      const f = read(`${from}/${name}`), id = name.replace('.json', '');
      assert.ok(whole(`${kind}/${name}`, kind === 'maps' ? { areas: [], closures: [], ...f, generated_at } : kind === 'fishing' ? { dam: { id }, regulations: f, generated_at } : { ...f, generated_at }), `${kind}/${name}`);
    }
  const { closures, areas, ...lost } = { ...read('rivermaps/bull_shoals.json'), generated_at };
  assert.ok(closures.length && areas.length); assert.ok(!whole('maps/bull_shoals.json', lost)); assert.ok(!whole('maps/bull_shoals.json', { ...lost, areas })); assert.ok(!whole('maps/bull_shoals.json', { ...lost, closures }));
});

// The collector writes how many parts a file has. Whatever gets lost after that, and whether or not the number is lost with it, shows.
test('whole: a file of any kind that lost one entry or its count is refused', () => {
  const { whole, rules } = globalThis.feedCheck, dir = new URL('../../data/', import.meta.url), read = (p) => JSON.parse(readFileSync(new URL(p, dir), 'utf8')), generated_at = '2026-12-22T22:50:00+00:00';
  assert.equal(seal({ a: [1, [2, null]], b: { c: {} } }).parts, 7); // the same example as in backend/tests/test_seal.py
  const river = { ...good(), regulations: read('regulations/bull_shoals.json'), dam: { ...good().dam } };
  const files = { 'greers_ferry.json': river, 'maps/bull_shoals.json': { ...read('rivermaps/bull_shoals.json'), generated_at }, 'fishing/bull_shoals.json': { dam: { id: 'bull_shoals' }, regulations: read('regulations/bull_shoals.json'), generated_at },
    'local/norfork.json': { ...read('local/norfork.json'), generated_at }, 'hatches/norfork.json': { ...read('hatches/norfork.json'), generated_at }, 'guides/norfork.json': { ...read('guides/norfork.json'), generated_at }, 'water_temp/norfork.json': { ...read('water_temp/norfork.json'), generated_at },
    'gauges/07359002.json': { site: '07359002', generated_at, series: { '00060': [[1, 2], [3, 4]], '00010': [[1, 2]] } }, 'norfork_history.json': { dam: 'norfork', generated_at, rows: [['2026-12-20', 1, 2], ['2026-12-21', 1, 2]] } };
  let tried = 0;
  for (const [path, f] of Object.entries(files)) {
    const sound = seal(f);
    assert.ok(whole(path, sound), path);
    const { parts, ...uncounted } = sound;
    assert.ok(!whole(path, uncounted), `${path} without its count`);
    // Every list in the file, however deep, loses its last entry.
    const walk = (v) => { if (!v || typeof v !== 'object') return; if (Array.isArray(v) && v.length) { const last = v.pop(); tried++; assert.ok(!whole(path, sound), path); v.push(last); if (v.length > 40) return; } Object.values(v).forEach(walk); };
    walk(sound);
    assert.ok(whole(path, sound));
  }
  assert.ok(tried > 60, `${tried} lists`);
  // Fishing rules carry their own count, so what a damaged file still shows never leaves out the closure.
  const { regulations } = seal(files['fishing/bull_shoals.json']), closure = regulations.sections.findIndex((s) => /clos/i.test(JSON.stringify(s)));
  assert.ok(closure >= 0 && rules(regulations));
  const without = { ...regulations, sections: regulations.sections.filter((_, i) => i !== closure) }, { parts, ...uncounted } = without;
  for (const bad of [without, uncounted]) { assert.ok(!rules(bad)); assert.match(fishing.regulationsTab(bad), /could not be read completely/); }
});

for (const [name, bad] of Object.entries(DAMAGED)) test(`website and TV page: ${name} doesn't replace the last good reading`, async () => {
  const feeds = { greers_ferry: good() }, p = await landing(feeds), t = await tv('?dam=greers_ferry', feeds);
  const before = p.text(), tvBefore = t.text('note');
  assert.match(before, /Water is being released without generation/);
  assert.match(tvBefore, /Water is being released without generation/);
  feeds.greers_ferry = bad;
  await p.refresh(); await t.reload();
  assert.equal(p.text(), before);
  assert.match(p.head(), /Latest update failed/);
  assert.equal(t.text('note'), tvBefore);
  assert.match(t.text('rel'), /2,020/);
});

test('with no good file yet, a damaged one is still shown as far as it goes, and a good one replaces it', async () => {
  const feeds = { greers_ferry: lost(FLOWS) }, p = await landing(feeds);
  assert.match(p.text(), /Total release unavailable/);
  assert.match(p.head(), /Latest update failed/);
  feeds.greers_ferry = good(); await p.refresh();
  assert.match(p.text(), /Water is being released without generation/);
});

/** Runs a script of the web app with a fake network. `net.body` is what the server answers; null = no signal. */
const answer = (body) => ({ ok: true, body, json: async () => JSON.parse(body), arrayBuffer: async () => 0, clone: () => answer(body) });
test('web app: the open page and the offline copy both keep the good file', async () => {
  const net = { body: JSON.stringify(seal(good())) }, store = new Map(), on = {};
  const ask = async () => { if (net.body === null) throw new Error('offline'); return answer(net.body); };
  const docs = new URL('../../docs/', import.meta.url), ctx = vm.createContext({ URL, Date, setTimeout, clearTimeout, Response: { error: () => 'error' }, fetch: ask, addEventListener: (k, f) => { on[k] = f; }, location: { origin: 'https://example.test' },
    caches: { open: async () => ({ put: async (k, r) => store.set(k, r), match: async (k) => store.get(k)?.clone() }) }, importScripts: (p) => vm.runInContext(readFileSync(new URL('app/' + p, docs), 'utf8'), ctx) });
  ctx.self = ctx;
  vm.runInContext(readFileSync(new URL('app/sw.js', docs), 'utf8'), ctx);
  const sw = async () => { let r; on.fetch({ request: { method: 'GET', url: 'https://example.test/data/greers_ferry.json?t=1' }, respondWith: (x) => { r = x; } }); return r; };
  assert.equal(await sw().then((r) => r.body), net.body);
  const saved = net.body;
  for (const [name, bad] of [...Object.entries(DAMAGED).map(([n, f]) => [n, JSON.stringify(seal(f))]), ['not JSON', '<html>'], ['no signal', null]]) {
    net.body = bad;
    assert.equal((await sw()).body, saved, name);
    assert.equal(store.get('/data/greers_ferry.json').body, saved, name);
  }
  store.clear(); net.body = JSON.stringify(DAMAGED['no flow figures']);
  assert.equal((await sw()).body, net.body, 'nothing saved: the page gets it and shows the rest as unknown');
  assert.equal(store.size, 0);

  const util = await import(new URL('app/js/util.js', docs)), real = globalThis.fetch;
  try {
    globalThis.fetch = ask;
    net.body = saved; assert.equal(gen.genStatus(await util.feed('greers_ferry.json', 0)), 'release');
    net.body = JSON.stringify(DAMAGED['no flow figures']); assert.equal(gen.genStatus(await util.feed('greers_ferry.json', 0)), 'release');
  } finally { globalThis.fetch = real; util.clearFeedMemo(); }
});

test('the TV page keeps every river when the list of rivers arrives damaged', async () => {
  const feeds = Object.fromEntries(['greers_ferry', 'bull_shoals', 'norfork', 'beaver'].map((id) => [id, makeFeed({ dam: id })]));
  const dams = Object.values(feeds).map((f) => ({ id: f.dam.id, name: f.dam.name, river: f.dam.river }));
  const list = { generated_at: feeds.norfork.generated_at, dams };
  for (const index of [list, { ...seal(list), dams: dams.slice(1) }, { ...list, dams: dams.slice(1) }, { dams: [{}] }, {}]) {
    const t = await tv('?dam=all', { ...feeds, index }), seen = new Set();
    for (let i = 0; i < 4; i++) { seen.add(t.text('title') + t.text('river')); t.rotate(); await t.settle(); }
    assert.equal(seen.size, 4, JSON.stringify(index).slice(0, 60));
    assert.match((await tv('?dam=greers_ferry', { ...feeds, index })).all(), /Little Red River/);
  }
});

test('rules that did not come with their file are said to be missing, with a link to AGFC', () => {
  for (const reg of [undefined, null, {}]) assert.match(fishing.regulationsTab(reg), /could not be read completely.*agfc\.com\/regulations/);
});
