// S-01: every generation chart tells an hour nobody reported from a measured zero (B2-APL-04, and B2-APL-01 for history
// totals, found in the Apple review and fixed on the website too). Every feed here is simulated.
import test from 'node:test';
import assert from 'node:assert/strict';
import { river, schedule, makeFeed, tv, day, flat } from './helpers.mjs';
const { radarLabel } = await import(new URL('../../docs/app/js/radar.js', import.meta.url));

// Today at 5 PM: hour 5 a measured zero, hour 6 without a reading, hour 7 a run.
const mixed = flat(0).map((v, h) => (h === 6 ? null : h === 7 ? 96 : h < 17 ? 0 : null));
const count = (s, re) => (s.match(re) || []).length;

function scheduleHtml(f) {
  const root = { innerHTML: '', querySelector: () => ({}), querySelectorAll: () => [], addEventListener() {} };
  schedule.wireSchedule({ querySelector: () => root }, f, 'greers_ferry');
  return root.innerHTML;
}

test('Schedule chart: a missing metered hour is grey, a measured zero and an hour still ahead are not', () => {
  const h = scheduleHtml(makeFeed({ schedule: [{ date: day(0), scheduled_mw: flat(0), actual_mwh: mixed }] }));
  assert.deepEqual(h.match(/class="na"[^>]*><title>[^<]*/g).map((s) => s.split('>').pop()), ['6am: no metered reading']);
  assert.match(h, /1 hour has no metered reading \(narrow grey bars\)\. That does not mean zero\./);
  assert.match(h, /96 actual \(1 h missing\)/);
  assert.equal(count(h, /<title>7am: 96 MWh metered/g), 1);
});

test('Schedule chart: the missing mark is drawn over a full-height scheduled run', () => {
  const h = scheduleHtml(makeFeed({ schedule: [{ date: day(0), scheduled_mw: mixed.map((v, i) => (i === 6 ? 100 : 0)), actual_mwh: mixed }] }));
  assert.ok(h.indexOf('6am: 100 MW scheduled') > 0 && h.indexOf('6am: no metered reading') > h.indexOf('6am: 100 MW scheduled'));
});

test('Schedule chart: a missing schedule hour is grey, a scheduled zero is not', () => {
  const mw = flat(0).map((v, h) => (h === 18 ? null : h === 19 ? 48 : 0));
  const h = scheduleHtml(makeFeed({ schedule: [{ date: day(0), scheduled_mw: mw, actual_mwh: flat(0) }] }));
  assert.deepEqual(h.match(/class="na"[^>]*><title>[^<]*/g).map((s) => s.split('>').pop()), ['6pm: schedule missing']);
});

test('Lake chart: missing hours are grey and named, whether blank or absent; zero hours are not', () => {
  const t0 = Date.parse('2026-12-20T00:00:00-06:00');
  const pts = Array.from({ length: 48 }, (_, i) => ({ t: t0 + i * 36e5, gen: i === 24 ? 96 : 0 }));
  assert.equal(count(river.barChart(pts, true), /class="na"/g), 0);
  for (const some of [pts.map((p, i) => (i >= 12 && i < 24 ? { ...p, gen: null } : p)), pts.filter((p, i) => i < 12 || i >= 24)]) {
    const h = river.barChart(some, true), [, x, w] = h.match(/class="na" x="([\d.]+)" width="([\d.]+)"/);
    assert.equal(count(h, /class="na"/g), 1);
    assert.ok(Math.abs(x - (40 + 320 / 4)) < 1 && Math.abs(w - 320 / 4) < 1, `${x} ${w}`);
    assert.match(h, /12 hours are missing a generation reading \(shown grey\): Dec 20 noon to Dec 21 12am\. That does not mean zero\./);
  }
  const days = [['2026-12-18', 0], ['2026-12-19', null], ['2026-12-22', 0]].map(([d, gen]) => ({ t: Date.parse(d + 'T12:00:00Z'), gen }));
  assert.match(river.barChart(days, false), /3 days are missing a generation reading \(shown grey\): Dec 19 to Dec 21\./);
});

test('browser TV: missing is grey, a measured zero has a tick, and an hour still ahead has neither', async () => {
  const t = await tv('?dam=greers_ferry', { greers_ferry: makeFeed({ schedule: [{ date: day(0), scheduled_mw: flat(0), actual_mwh: mixed }] }) });
  const hours = t.html('bars').split('<div class="hour">').slice(1);
  assert.equal(hours.length, 24);
  assert.deepEqual(hours.map((h) => (/"a na"/.test(h) ? 'missing' : /"a" style="height:0%/.test(h) ? 'zero' : /"a" style="height:100%/.test(h) ? 'run' : '')),
    mixed.map((v, h) => (h >= 17 ? '' : v === null ? 'missing' : v ? 'run' : 'zero')));
});

test('history: a total that only repeats the turbines is not a total, also when two rows share the hour', () => {
  const T = '2026-12-22T14:00:00-06:00';
  const last = (...rows) => {
    const f = makeFeed({ gens: [0], spill: null, release: null });
    f.hourly.rows = [...rows, ['2026-12-22T15:00:00-06:00', 0, 20, null, null, 455, 270]];
    return globalThis.feedCheck.lastRelease(globalThis.feedCheck.checkFeed(f), Date.now())?.cfs ?? null;
  };
  assert.equal(last([T, 10, 752, null, 752, 455, 270]), null);
  assert.equal(last([T, 10, 752, null, 900, 455, 270]), 900);
  assert.equal(last([T, 10, 752, 0, 752, 455, 270]), 752);
  const a = [T, 10, 752, null, null, 455, 270], b = [T, null, null, null, 752, 455, 270], c = [T, null, null, 0, 752, 455, 270];
  assert.equal(last(a, b), null); assert.equal(last(b, a), null);
  assert.equal(last(a, c), 752); assert.equal(last(c, a), 752);
});

test('Last 48 hours: ends at the newest reading, but at the last full hour once that reading is late', () => {
  const at = (hourStart) => river.nowTab({ ...makeFeed({ hourStart }), generated_at: '2026-12-22T22:50:00+00:00' }, 'greers_ferry');
  for (const start of ['15', '13']) { // the hours ending 4 PM and 2 PM: at 5 PM neither is over 3 hours old
    assert.match(at(`2026-12-22T${start}:00:00-06:00`), /No generation in the last 48 hours/);
  }
  const late = at('2026-12-22T12:00:00-06:00'); // the hour ending 1 PM: the four hours since then are missing, not zero
  assert.doesNotMatch(late, /No generation in the last/);
  assert.equal(count(late, /: no reading</g), 4);
  assert.match(late, /4 hours have no reading/);
  assert.match(at('2026-12-18T12:00:00-06:00'), /No generation readings available/);
});

test('Radar: "Latest" only while the newest picture shows the present', () => {
  const now = Date.parse('2026-12-22T23:00:00Z'), ago = (min, newest = true) => radarLabel(new Date(now - min * 60e3).toISOString(), newest, now);
  assert.equal(ago(4), 'Latest · 4:56 PM');
  assert.equal(ago(30), 'Latest · 4:30 PM');
  assert.equal(ago(31), '4:29 PM · 31 min old');
  assert.equal(ago(119), '3:01 PM · 119 min old');
  assert.equal(ago(185), '1:55 PM · 3 h old');
  assert.equal(ago(20, false), '4:40 PM');
});

test("browser TV, tomorrow: Bull Shoals' minimum flow is not a run, a real run beside it is", async () => {
  const text = async (scheduled_mw) => (await tv('?dam=bull_shoals', { bull_shoals: makeFeed({ dam: 'bull_shoals', schedule: [{ date: day(1), scheduled_mw }] }) })).text('tomorrow');
  assert.equal(await text(flat(7)), 'Low output scheduled');
  assert.equal(await text(flat(0)), 'No generation scheduled');
  assert.equal(await text(flat(7).map((v, h) => (h === 6 || h === 7 ? 86 : v))), 'Scheduled: 6a, 7a');
  assert.match(await text(flat(7).map((v, h) => (h === 3 ? null : v))), /^Schedule incomplete; /);
});
