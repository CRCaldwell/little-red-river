// R1 directive W-01 (the marketing page keeps its readings current and honest) and W-02 (the safety warning), in simulated states.
import test, { mock } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { gen, landing, makeFeed, NOW } from './helpers.mjs';

const page = (p) => readFileSync(new URL('../../docs/' + p, import.meta.url), 'utf8');
const at = (min) => mock.timers.setTime(NOW + min * 60e3);
const four = () => makeFeed({ gens: [0, 0, 0, 0] }); // hour ending 4 PM
const newer = (o = {}) => ({ ...makeFeed({ gens: [0, 0, 0, 48], hourStart: '2026-12-22T16:00:00-06:00', ...o }), generated_at: '2026-12-22T23:08:00+00:00' }); // hour ending 5 PM
const scene = (name, f) => test(name, async () => { at(0); try { await f(); } finally { at(0); } });

scene('directive W-01: the open page takes the 5:10 PM reading, survives a failed refresh and then says delayed', async () => {
  const feeds = { greers_ferry: four(), ...Object.fromEntries(['bull_shoals', 'norfork', 'beaver'].map((dam) => [dam, makeFeed({ dam })])) }, p = await landing(feeds);
  assert.match(p.text(), /No generation observed Observed: 4:00 PM · 60 min ago/);
  at(10); feeds.greers_ferry = newer(); await p.refresh();
  assert.match(p.text(), /Generating · 1\.0 units Observed: 5:00 PM · 10 min ago/);
  assert.doesNotMatch(p.head(), /failed/);
  at(20); feeds.greers_ferry = undefined; await p.refresh();
  assert.match(p.text(), /Generating · 1\.0 units Observed: 5:00 PM · 20 min ago/);
  assert.match(p.head(), /Latest update failed/);
  at(181); p.minute();
  assert.match(p.text(), /Data delayed · observed at 5:00 PM \(3 hours ago\)/);
  assert.match(p.text(), /Current water conditions cannot be verified/);
  assert.doesNotMatch(p.text(), /Generating/);
  feeds.greers_ferry = { ...newer({ hourStart: '2026-12-22T19:00:00-06:00' }), generated_at: '2026-12-23T01:55:00+00:00' }; await p.refresh();
  assert.doesNotMatch(p.head(), /failed/);
});

for (const [name, bad] of Object.entries({
  'cut off': '{"dam":{"id":"greers_ferry"', 'empty': {}, 'for another river': makeFeed({ dam: 'norfork', gens: [41] }),
  'older than the one shown': { ...makeFeed({ gens: [0], hourStart: '2026-12-22T14:00:00-06:00' }), generated_at: '2026-12-22T21:50:00+00:00' },
})) scene(`W-01: an update that is ${name} doesn't replace the last good reading`, async () => {
  const feeds = { greers_ferry: four() }, p = await landing(feeds), before = p.text();
  feeds.greers_ferry = bad; await p.refresh();
  assert.equal(p.text(), before);
  assert.match(p.head(), /Latest update failed/);
});

scene('W-01: one failing river does not hold back the other', async () => {
  const feeds = { greers_ferry: four(), norfork: makeFeed({ dam: 'norfork', gens: [0] }) }, p = await landing(feeds);
  at(10); feeds.greers_ferry = undefined; feeds.norfork = { ...makeFeed({ dam: 'norfork', gens: [41], hourStart: '2026-12-22T16:00:00-06:00' }), generated_at: '2026-12-22T23:08:00+00:00' }; await p.refresh();
  assert.match(p.text(), /Little Red River Greers Ferry Dam No generation observed Observed: 4:00 PM · 70 min ago/);
  assert.match(p.text(), /North Fork River Norfork Dam Generating · 1\.0 units Observed: 5:00 PM · 10 min ago/);
});

scene('W-01: opened while the feed is down, all four rivers say unknown, then fill in without a reload', async () => {
  const feeds = { index: null }, p = await landing(feeds);
  assert.ok(p.visible());
  assert.equal(p.text().match(/Generation status unknown/g).length, 4);
  assert.doesNotMatch(p.text(), /\d ?cfs|No generation/);
  delete feeds.index; feeds.greers_ferry = four(); await p.refresh();
  assert.match(p.text(), /No generation observed/);
});

scene('W-01: coming back to a page hidden for ten minutes asks for new readings at once', async () => {
  const feeds = { greers_ferry: four() }, p = await landing(feeds);
  feeds.greers_ferry = newer();
  at(9); await p.comeBack(); assert.match(p.text(), /Observed: 4:00 PM · 69 min ago/);
  at(10); await p.comeBack(); assert.match(p.text(), /Observed: 5:00 PM · 10 min ago/);
});

test('W-01: no unconditional promise of fresh data', () => {
  assert.doesNotMatch(page('index.html'), /around the clock|right now<|every 30 minutes|real.time|class="dot"/i);
});

test('W-02: the same warning stands on the website, the web app and the TV page, outside anything a script fills in', () => {
  const text = 'Generation and river levels can change without notice. This app does not establish that it is safe to enter the river.';
  assert.equal(gen.SAFETY, text);
  for (const p of ['index.html', 'display/index.html']) assert.ok(page(p).includes(`<p class="safety">${text}</p>`), p);
  const web = page('index.html'); assert.match(web.slice(web.indexOf('class="safety"'), web.indexOf('id="rivers"')), /^[^]{0,200}$/); // right above the cards
  assert.equal(page('app/js/main.js').match(/safetyLine/g).length, 5); // home (loading and loaded), river, other trout waters
});
