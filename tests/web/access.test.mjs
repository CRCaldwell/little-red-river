// W-03, W-04 and R-05: charts in words, page links that are links, and an app that opens although the server is failing.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import { gen, schedule, river, makeFeed, flat, day, tv } from './helpers.mjs';

const docs = new URL('../../docs/', import.meta.url), read = (f) => readFileSync(new URL(f, docs), 'utf8');
const labels = (html) => [...html.matchAll(/role="img" aria-label="([^"]*)"/g)].map((m) => m[1]);
const run = (a, b, mw = 96) => flat(0).map((v, h) => (h >= a && h < b ? mw : v));

test('the two-day strip says in words what its bars show', () => {
  const plan = (mw, tomorrow) => labels(river.twoDayStrip(makeFeed({ schedule: [{ date: day(0), scheduled_mw: mw }, ...(tomorrow ? [{ date: day(1), scheduled_mw: tomorrow }] : [])] })))[0];
  assert.equal(plan(run(6, 9), flat(96)), 'Today: generation scheduled 6am–9am. Tomorrow: generation scheduled all day.');
  assert.equal(plan(flat(0), run(3, 5, 7)), 'Today: no generation scheduled. Tomorrow: low output scheduled 3am–5am.');
  assert.match(plan(flat(0)), /Tomorrow: no schedule, only a chance of generation all day\.$/);
  assert.match(plan(run(6, 9).map((v, h) => (h === 20 ? null : v)), flat(0)), /^Today: generation scheduled 6am–9am; no schedule.* 8pm–9pm\./);
});

test('every chart on the Now and Schedule tabs has a text of its own, and gaps are never called zero', () => {
  const f = makeFeed({ gens: [48, null, 0, 24] });
  const now = labels(river.nowTab(f, 'greers_ferry'));
  assert.equal(now.length, 2);
  assert.match(now[1], /last 48 hours: generation in 2 of the 47 hours with a reading, highest 48 MWh .*; 1 without a reading/);
  assert.match(labels(river.barChart(Array.from({ length: 5 }, (_, i) => ({ t: i * 36e5, gen: i === 2 ? null : i * 10 })), true))[0], /80 MWh in all, in 3 of the 4 hours with a reading, at most 40 MWh in one hour/);
});

test('the legend explains bars that only show a chance', () => {
  assert.match(river.twoDayStrip(makeFeed({ schedule: [] }), { big: true }), /No schedule: height = chance of generation/);
  assert.doesNotMatch(river.twoDayStrip(makeFeed(), { big: true }), /height = chance/);
});

test('the forecast has every hour as a number too', () => {
  const html = schedule.forecastTab(makeFeed());
  assert.equal(html.match(/Every hour in numbers/g).length, 7);
  assert.equal(html.match(/<th scope="row">/g).length, 7 * 24);
});

test('a full day is "all day", not "12am–12am"', () => {
  assert.equal(gen.stretches([...Array(24).keys()]), 'all day');
  assert.equal(gen.stretches([22, 23]), '10pm–12am');
});

test('hatch months in words, also over New Year', async () => {
  const { monthWords } = await import(new URL('app/js/fishing.js', docs));
  assert.equal(monthWords([3, 4, 5, 9]), 'March to May, September');
  assert.equal(monthWords([1, 2, 11, 12]), 'November to February');
  assert.equal(monthWords([...Array(12).keys()].map((m) => m + 1)), 'all year');
});

test('the lake and tailwater levels say when they were measured', () => {
  const html = river.nowTab(makeFeed(), 'greers_ferry');
  assert.match(html, /vs\. full pool · Measured 3:00 PM/);
  assert.match(html, /Stage below the dam · Measured 3:00 PM/);
});

test('the pages of a river are links, with the open one marked', () => {
  const main = read('app/js/main.js');
  assert.doesNotMatch(main, /role="tab/);
  assert.match(main, /aria-current="page"/);
});

test('service worker: an error from the server gives the saved app, not the error page', async () => {
  const on = {}, saved = { ok: true, body: 'app', clone() { return this; } }, put = [];
  let answer;
  const cache = { match: async (r) => (r.url.endsWith('main.js') ? saved : undefined), put: async (r, x) => { put.push(x); } };
  const ctx = { self: { addEventListener: (n, f) => { on[n] = f; } }, importScripts() {}, URL, Promise, setTimeout, clearTimeout, location: { origin: 'https://example.test' },
    caches: { open: async () => cache }, Response: { error: () => ({ ok: false, body: 'none' }) }, fetch: async () => { if (answer instanceof Error) throw answer; return answer; } };
  vm.runInContext(read('app/sw.js'), vm.createContext(ctx));
  const ask = async (file) => { let r; on.fetch({ request: { method: 'GET', url: `https://example.test/app/js/${file}` }, respondWith: (x) => { r = x; }, waitUntil() {} }); return (await r).body; };
  const reply = (status, body) => ({ ok: status < 400, status, body, clone() { return this; }, arrayBuffer: async () => {} });
  for (const a of [reply(503, 'error page'), reply(404, 'not found'), new Error('offline')]) { answer = a; assert.equal(await ask('main.js'), 'app'); }
  assert.equal(put.length, 0, 'an error is never saved');
  answer = reply(404, 'not found'); assert.equal(await ask('new.js'), 'not found', 'nothing saved: the page gets the answer as it is');
  answer = reply(200, 'newer'); assert.equal(await ask('main.js'), 'newer'); assert.equal(put.length, 1);
});

test('the TV page says its charts in words, and never the last river\'s', async () => {
  const f = makeFeed({ schedule: [{ date: day(0), scheduled_mw: run(6, 9), actual_mwh: flat(0).map((v, h) => (h < 7 ? (h === 6 ? 40 : 0) : null)) }] });
  const t = await tv('?dam=greers_ferry,bull_shoals', { greers_ferry: f, bull_shoals: undefined });
  assert.match(t.label('bars'), /^Today by the hour: nothing scheduled midnight to 6 AM; 96 MW scheduled 6 AM to 9 AM; nothing scheduled 9 AM to midnight\. Metered: 0 MWh midnight to 6 AM; 40 MWh 6 AM to 7 AM; no reading 7 AM to /);
  assert.match(t.label('strip'), /^Tomorrow by the hour, forecast chance of generation: .*%/);
  t.rotate();
  assert.equal(t.label('bars'), 'Today by the hour: no data');
  assert.equal(t.label('strip'), 'Tomorrow by the hour: no forecast');
});
