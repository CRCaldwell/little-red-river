// The public river pages (docs/little-red-river/ and the others): they match the data, and their live part never calls an unknown river quiet.
import test, { mock } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, existsSync } from 'node:fs';
import { makeFeed, seal, NOW } from './helpers.mjs';
import { PAGES, page, sitemap, months } from '../../tools/build_river_pages.mjs';

const docs = (p) => new URL('../../docs/' + p, import.meta.url), read = (p) => readFileSync(docs(p), 'utf8');
const settle = async () => { for (let i = 0; i < 30; i++) await new Promise((r) => setImmediate(r)); };

test('The saved pages match the data (run: node tools/build_river_pages.mjs)', () => {
  for (const pg of PAGES) assert.ok(read(`${pg.slug}/index.html`) === page(pg), `${pg.slug} is out of date`);
  assert.equal(read('sitemap.xml'), sitemap());
});

test('Every page is linked from the home page, has its own title and carries the safety line and the whole rule summary', () => {
  const home = read('index.html');
  assert.equal(new Set(PAGES.map((x) => x.title)).size, PAGES.length);
  for (const pg of PAGES) {
    const html = read(`${pg.slug}/index.html`), regs = JSON.parse(readFileSync(new URL(`../../data/regulations/${pg.id}.json`, import.meta.url)));
    assert.ok(home.includes(`href="/${pg.slug}/"`), pg.slug);
    assert.ok(html.includes(`<p class="safety">${globalThis.feedCheck.SAFETY}</p>`), pg.slug);
    assert.ok(html.replaceAll('&#39;', "'").includes(regs.summary.replace(' Full AGFC wording below.', '')), pg.slug);
    assert.doesNotMatch(html, /undefined|NaN|\bnull\b|on the Maps tab/, pg.slug);
    assert.match(html, /id="live"[^>]* data-nosnippet/); // a search result must never show an old status as the water now
    for (const [, src] of html.matchAll(/(?:src|href)="\/((?:img|river|favicon)[^"]*)"/g)) assert.ok(existsSync(docs(src)), src);
  }
});

test('Months read as stretches, also over New Year', () => {
  assert.equal(months([3, 4, 8, 9, 10]), 'Mar–Apr, Aug–Oct');
  assert.equal(months([12, 1, 2]), 'Dec–Feb');
  assert.equal(months([4]), 'Apr');
});

/** Runs docs/river.js for the Little Red. `feeds.now` is the file served; undefined = a failed request. */
async function open(feeds) {
  const box = { dataset: { river: 'greers_ferry' }, innerHTML: '' }, timers = [];
  const script = read('river.js').replace('import(`/app/js/', 'load_(`/app/js/');
  await new (async () => {}).constructor('load_', 'document', 'fetch', 'setInterval', script)((p) => import(docs(p.slice(1))),
    { hidden: false, getElementById: () => box, addEventListener() {} }, async () => ({ ok: feeds.now !== undefined, status: 503, json: async () => seal(feeds.now) }), (f, ms) => timers.push({ f, ms }));
  await settle();
  const fire = async (ms) => { timers.filter((t) => t.ms === ms).forEach((t) => t.f()); await settle(); };
  return { text: () => box.innerHTML.replace(/<[^>]*>/g, ' ').replace(/\s+/g, ' '), minute: () => fire(60e3), refresh: () => fire(600e3) };
}

test('Live part: a fresh reading, then a failed update, then a delayed reading', async () => {
  const feeds = { now: makeFeed({ gens: [0, 0, 0, 0] }) }, p = await open(feeds);
  assert.match(p.text(), /No generation observed Observed: 4:00 PM · 60 min ago/);
  assert.match(p.text(), /Today No more generation scheduled|Today No generation scheduled/);
  assert.match(p.text(), /Schedule unavailable; forecast generation probability/);
  feeds.now = undefined; await p.refresh();
  assert.match(p.text(), /No generation observed.*Latest update failed/);
  mock.timers.setTime(NOW + 181 * 60e3); await p.minute();
  assert.match(p.text(), /Data delayed.*Current water conditions cannot be verified/);
  assert.doesNotMatch(p.text(), /No generation observed/);
  mock.timers.setTime(NOW);
});

test('Live part: with no feed at all the river is unknown and no day reads as quiet', async () => {
  const p = await open({});
  assert.match(p.text(), /Generation status unknown/);
  assert.doesNotMatch(p.text(), /No (more )?generation (scheduled|observed)|\d ?cfs/);
});

test('Live part: scheduled hours show with their units, and a schedule that was not rechecked says so', async () => {
  const mw = Array(24).fill(0); mw[18] = mw[19] = 48; mw[20] = 96;
  const f = makeFeed({ schedule: [{ date: '2026-12-22', scheduled_mw: mw, actual_mwh: Array(24).fill(null) }] });
  assert.match((await open({ now: f })).text(), /Today Scheduled 6pm–9pm, up to 2 units/);
  f.schedule[0].checked_at = '2026-12-22T12:00:00+00:00';
  assert.match((await open({ now: f })).text(), /Today Scheduled 6pm–9pm, up to 2 units\. Schedule not verified/);
});
