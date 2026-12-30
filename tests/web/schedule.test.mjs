// R1 directive S-07 (unverified schedule), S-08 (forecast uncertainty) and S-09 (weather alert failures).
// Every feed and warning here is simulated. The clock is fixed at Dec 22, 2026, 5:00 PM Central.
import test from 'node:test';
import assert from 'node:assert/strict';
import { gen, river, schedule, makeFeed, tv, landing, day, flat, NOW } from './helpers.mjs';

const at = (a, h, v) => a.map((x, i) => (i === h ? v : x));
const OLD = '2026-12-21T17:00:00-06:00'; // yesterday, 5 PM
const next = (f) => gen.windowSummary(gen.nextGeneration(f));
const QUIET = /nothing planned|none planned|safe window|likely calm|likely no generation|calm window|likely off/i;
const NOTE = 'Previously published schedule — verification unavailable';

/** Opens the Schedule tab on today and returns its text. */
function scheduleText(f, id = 'greers_ferry') {
  const root = { innerHTML: '', querySelector: () => ({}), querySelectorAll: () => [], addEventListener() {} };
  schedule.wireSchedule({ querySelector: () => root }, f, id);
  return root.innerHTML;
}
const allPages = async (f) => ({
  now: river.nowTab(f, 'greers_ferry'), schedule: scheduleText(f), generation: schedule.forecastTab(f),
  tv: (await tv('?dam=greers_ferry', { greers_ferry: f })).all(), home: (await landing({ greers_ferry: f })).text(),
});

const sixPm = (checked) => makeFeed({ schedule: [0, 1].map((n) => ({ date: day(n), scheduled_mw: n ? flat(0) : at(flat(0), 18, 48), ...checked })) });

test('S-07: a schedule last verified yesterday at 5 PM says so on every page, with the 6 PM run still shown', async () => {
  const f = sixPm({ fetched_at: OLD, checked_at: OLD });
  const p = await allPages(f);
  for (const k of ['now', 'schedule', 'tv', 'home']) {
    assert.ok(p[k].includes(NOTE), k);
    assert.match(p[k], /Last verified: Dec 21, 5:00 PM/, k);
  }
  assert.equal(next(f), 'Today 6pm–7pm · 1 unit · schedule not verified');
  assert.match(p.now, /Scheduled 1 unit, 6pm–7pm \(not verified\)/);
  assert.match(p.now, /The schedule has not been verified/);
  for (const [k, text] of Object.entries(p)) assert.doesNotMatch(text, /Checked with SWPA|No generation scheduled/, k); // tomorrow's zeros are not verified either
});
test('S-07: an unverified day of zeros is not "no generation scheduled"', async () => {
  const f = makeFeed({ schedule: [0, 1].map((n) => ({ date: day(n), scheduled_mw: flat(0), checked_at: OLD })) });
  assert.equal(next(f), 'Today: schedule not verified; highest hourly forecast probability 5%. Highest day: 20% Fri, Dec 25');
  for (const [k, text] of Object.entries(await allPages(f))) assert.doesNotMatch(text, /No generation scheduled/, k);
  assert.match((await tv('?dam=greers_ferry', { greers_ferry: f })).text('tomorrow'), /Schedule not verified; forecast generation probability 10%/);
});
test('S-07: a successful recheck of the same schedule moves the time forward and clears the warning', async () => {
  const f = sixPm({ fetched_at: OLD, checked_at: '2026-12-22T16:50:00-06:00' });
  const p = await allPages(f);
  assert.match(p.schedule, /Checked with SWPA: 4:50 PM/);
  for (const [k, text] of Object.entries(p)) assert.ok(!text.includes(NOTE), k);
  assert.equal(next(f), 'Today 6pm–7pm · 1 unit');
});
test('S-07: a feed from before this change is only trusted as far as it can prove', () => {
  assert.equal(gen.scheduleCheck(sixPm({ checked_at: undefined, fetched_at: '2026-12-22T15:00:00-06:00' }), day(0)).old, false);
  assert.match(gen.scheduleCheck(sixPm({ checked_at: undefined, fetched_at: OLD }), day(0)).text, /Last verified: Dec 21, 5:00 PM/);
  assert.match(gen.scheduleCheck(sixPm({ checked_at: undefined }), day(0)).text, /Last verified: unknown/);
  assert.equal(gen.scheduleCheck(sixPm({ checked_at: '2027-01-01T00:00:00Z' }), day(0)).old, true); // a time in the future proves nothing
});
test('B3-WEB-01: a check later than the feed itself, or in the future, never confirms a schedule', async () => {
  const f = sixPm({ fetched_at: OLD, checked_at: '2026-12-22T17:30:00-06:00' }); // the review's case: feed 4:50 PM, now 5 PM, "checked" 5:30 PM
  const p = await allPages(f);
  for (const [k, text] of Object.entries(p)) { assert.ok(k === 'generation' || text.includes(NOTE), k); assert.doesNotMatch(text, /Checked with SWPA|5:30/, k); }
  assert.match(p.schedule, /Last verified: Dec 21, 5:00 PM/); // the last real check is kept
  assert.match(next(f), /schedule not verified/);
  // One minute after the feed is already too late, even though that time has passed.
  assert.equal(gen.scheduleCheck(sixPm({ fetched_at: OLD, checked_at: '2026-12-22T16:51:00-06:00' }), day(0)).old, true);
  // A feed that doesn't say when it was made can't vouch for a future check either.
  assert.equal(gen.scheduleCheck({ ...sixPm({ fetched_at: OLD, checked_at: '2026-12-22T17:30:00-06:00' }), generated_at: null }, day(0)).old, true);
  // Feed and check both ahead of this device's clock.
  assert.equal(gen.scheduleCheck({ ...sixPm({ fetched_at: OLD, checked_at: '2026-12-22T17:30:00-06:00' }), generated_at: '2026-12-22T17:30:00-06:00' }, day(0)).old, true);
});
test('S-07: shared text about an unverified schedule says so first', () => {
  const shared = (f) => {
    const button = {}, root = { innerHTML: '', querySelector: (q) => (q === '#share' ? button : {}), querySelectorAll: () => [], addEventListener() {} };
    let text;
    Object.defineProperty(globalThis, 'navigator', { value: { share: async (x) => { text = x.text; } }, configurable: true });
    schedule.wireSchedule({ querySelector: () => root }, f, 'greers_ferry');
    button.onclick();
    return text;
  };
  const zeros = (checked_at) => makeFeed({ schedule: [{ date: day(0), scheduled_mw: flat(0), fetched_at: OLD, checked_at }] });
  assert.match(shared(zeros(OLD)), /December 22: Previously published schedule — verification unavailable\. Last verified: Dec 21, 5:00 PM\. It showed no generation scheduled\. SWPA/);
  assert.match(shared(zeros('2026-12-22T16:50:00-06:00')), /December 22: no generation scheduled\. Checked with SWPA: 4:50 PM\. SWPA/);
});
test('S-07: the limit is 3 hours', () => {
  const ago = (min) => new Date(NOW - min * 60e3).toISOString();
  assert.equal(gen.scheduleCheck(sixPm({ checked_at: ago(180) }), day(0)).old, false);
  assert.equal(gen.scheduleCheck(sixPm({ checked_at: ago(181) }), day(0)).old, true);
});

const noTomorrow = (fc = {}) => makeFeed({
  schedule: [{ date: day(0), scheduled_mw: flat(0) }],
  forecast: [0, 1, 2, 3, 4, 5, 6].map((n) => ({ date: day(n), p_generate: 0.204, hourly_p: flat(0.03), likely_units: flat(0), ...fc })),
});
for (const [name, fc] of Object.entries({ 'hourly units all zero': {}, 'hourly odds only': { likely_units: undefined }, 'daily figure only': { likely_units: undefined, hourly_p: undefined } })) {
  test(`S-08: tomorrow has no schedule and a 20.4% chance (${name})`, async () => {
    const f = noTomorrow(fc), p = await allPages(f);
    assert.equal(next(f), 'No generation scheduled today. Tomorrow: schedule unavailable; forecast generation probability 20%');
    assert.match(p.home, /Tomorrow: schedule unavailable; forecast generation probability 20%/);
    assert.match(p.now, /Tomorrow: schedule unavailable; forecast generation probability 20%/);
    assert.match(p.generation, /Tomorrow: schedule unavailable; forecast generation probability 20%/);
    assert.match(p.now, /Tomorrow<\/b>.{0,80}<span>Possible generation · no confirmed schedule/);
    assert.equal((await tv('?dam=greers_ferry', { greers_ferry: f })).text('tomorrow'), 'Schedule unavailable; forecast generation probability 20%');
    for (const [k, text] of Object.entries(p)) assert.doesNotMatch(text, QUIET, k);
  });
}
test('B3-WEB-02: the day is 20.4% and its hours 40%: every page says 20%, and names the 40% as an hour', async () => {
  const f = noTomorrow({ hourly_p: flat(0.4) }), p = await allPages(f), day20 = /[Ss]chedule unavailable; forecast generation probability 20% \(highest hour 40%\)/;
  for (const [k, text] of Object.entries(p)) { if (k !== 'schedule') assert.match(text, day20, k); assert.doesNotMatch(text, /generation probability 40%/, k); assert.doesNotMatch(text, QUIET, k); }
  assert.match(p.now, /Tomorrow<\/b>.{0,80}<span>Possible generation · no confirmed schedule · highest hour 40%/);
  // No daily figure at all: the hourly one is used, and still named as hourly, on every page.
  const h = await allPages(noTomorrow({ p_generate: null, hourly_p: flat(0.4) }));
  for (const [k, text] of Object.entries(h)) { if (k !== 'schedule') assert.match(text, /[Ss]chedule unavailable; highest hourly forecast probability 40%/, k); assert.doesNotMatch(text, /generation probability/, k); }
});
test('S-08: low odds are never green, and never read as a quiet day', async () => {
  const f = noTomorrow({ p_generate: 0.02 }), p = await allPages(f);
  assert.match(p.now, /<span>No confirmed schedule/);
  for (const [, r, g, b] of (p.now + p.generation).matchAll(/rgb\((\d+),(\d+),(\d+)\)/g)) assert.ok(+g <= Math.max(+r, +b), `${r},${g},${b}`);
});
test('S-08: "later today" from the forecast alone is not presented as a schedule', async () => {
  const f = makeFeed({ schedule: [], forecast: [{ date: day(0), p_generate: 0.8, hourly_p: flat(0.6), likely_units: at(flat(0), 19, 1) }] });
  assert.match(gen.caution(f), /our forecast, not a confirmed schedule/);
  assert.match((await tv('?dam=greers_ferry', { greers_ferry: f })).text('note'), /our forecast, not a confirmed schedule/);
  assert.match(next(f), /^Today 7pm–8pm · likely 1 unit · no confirmed schedule/);
});
test('S-08 control: a complete, verified schedule of zeros does say "No generation scheduled"', async () => {
  const p = await allPages(makeFeed());
  assert.match(p.now, /Tomorrow<\/b>.{0,80}<span>No generation scheduled/);
  assert.match(p.home, /No generation scheduled through tomorrow/);
  assert.match(p.tv, /No generation scheduled/);
});

// ---------- S-09 ----------
const saved = new Map();
globalThis.localStorage = { getItem: (k) => saved.get(k) ?? null, setItem: (k, v) => saved.set(k, v) };
const WARN = { properties: { event: 'Flood Warning', headline: 'TEST flood warning', description: 'Simulated', ends: '2026-12-23T12:00:00-06:00' } };
const alerts = async (answer, lat = 35.5) => {
  const real = globalThis.fetch;
  globalThis.fetch = async () => { if (answer instanceof Error) throw answer; return answer; };
  try { return (await river.alertsBanner(lat, -92)).replace(/<[^>]*>/g, ' ').replace(/\s+/g, ' ').trim(); } finally { globalThis.fetch = real; }
};
const ok = (body) => ({ ok: true, status: 200, json: async () => body });
const FAILURES = {
  'HTTP 503': { ok: false, status: 503, json: async () => ({ features: [] }) }, 'HTTP 404': { ok: false, status: 404, json: async () => ({}) },
  timeout: new DOMException('timed out', 'TimeoutError'), offline: new TypeError('Failed to fetch'),
  'malformed JSON': { ok: true, json: async () => JSON.parse('<html>') }, 'no list of alerts': ok({}), 'null answer': ok(null), 'alert without a name': ok({ features: [{ properties: {} }] }),
};
test('S-09 A: a good answer with no alerts', async () => {
  saved.clear();
  assert.match(await alerts(ok({ features: [] })), /^No active warnings reported\. National Weather Service, 5:00 PM$/);
});
for (const [name, bad] of Object.entries(FAILURES)) {
  test(`S-09 B and C: ${name}`, async () => {
    saved.clear();
    const b = await alerts(bad);
    assert.match(b, /^Weather alerts unavailable\./); assert.doesNotMatch(b, /No active/);
    assert.match(await alerts(ok({ features: [WARN] })), /^Flood Warning TEST flood warning/);
    const c = await alerts(bad);
    assert.match(c, /^Weather alerts unavailable\.[\s\S]*Flood Warning Saved 5:00 PM · not currently verified TEST flood warning/);
    assert.doesNotMatch(await alerts(bad, 36.1), /Flood Warning/); // another river never shows it
    await alerts(ok({ features: [] })); // the warning is lifted
    assert.doesNotMatch(await alerts(bad), /Flood Warning/);
  });
}
test('S-09: a saved warning is dropped after its own end time; damaged storage is ignored', async () => {
  saved.clear();
  await alerts(ok({ features: [{ properties: { ...WARN.properties, ends: '2026-12-22T16:00:00-06:00' } }] }));
  assert.doesNotMatch(await alerts(FAILURES.offline), /Flood Warning/);
  for (const v of ['{', 'null', '{"at":"x","al":3}', '{"at":1,"al":[null]}']) { for (const k of saved.keys()) saved.set(k, v); assert.match(await alerts(FAILURES.offline), /^Weather alerts unavailable/); }
  assert.match(await alerts(ok({ features: [] }), null), /^Weather alerts unavailable/); // no location to ask about
});

test('a scheduled run that goes on past midnight says when it really ends', () => {
  const mw = (on) => flat(0).map((_, h) => (on(h) ? 41 : 0)), plan = (...days) => next(makeFeed({ dam: 'norfork', forecast: [], schedule: days.map((d, n) => ({ date: day(n), scheduled_mw: d })) }));
  const evening = mw((h) => h >= 17), morning = mw((h) => h < 3);
  assert.match(plan(evening, morning), /^Scheduled until tomorrow 3am · 1 unit$/);
  assert.match(plan(evening, flat(0)), /^Scheduled until 12am · 1 unit$/); // the next day is posted, and off
  assert.match(plan(evening), /^Scheduled until at least 12am · 1 unit$/); // nobody has posted the next day
  assert.match(plan(evening, flat(41)), /^Scheduled until at least Thu, Dec 24 12am · 1 unit$/);
  assert.match(plan(evening, flat(41), morning), /^Scheduled until Thu, Dec 24 3am · 1 unit$/);
  assert.match(plan(evening, morning.map((v) => v * 2)), /^Scheduled until tomorrow 3am · up to 2 units$/);
  assert.match(plan(mw((h) => h >= 20), morning), /^Today 8pm–tomorrow 3am · 1 unit$/);
  assert.match(plan(mw((h) => h >= 20)), /^Today 8pm–12am or later · 1 unit$/);
});

test('a scheduled run too small to show as a unit is still pointed to', async () => {
  const today = (units) => makeFeed({ schedule: [{ date: day(0), scheduled_mw: flat(5) }], forecast: [{ date: day(0), p_generate: 0.97, hourly_p: flat(0.9), likely_units: flat(units), expected_mwh: 120, basis: 'schedule' }] });
  assert.match((await allPages(today(0))).generation, /SWPA has generation scheduled this day/);
  assert.doesNotMatch((await allPages(today(1))).generation, /SWPA has generation scheduled this day/);
});

test('the outlook never says "No hours predicted" beside a real chance, and names a schedule it started from', async () => {
  const f = noTomorrow({ p_generate: 0.49 });
  f.forecast[1] = { ...f.forecast[1], basis: 'schedule' };
  f.forecast_meta = { backtest: { units: {}, calibration: [] }, record: { since: '2026-12-01', calls: 100, right: 91, yesterday_right: 80 } };
  const p = await allPages(f);
  assert.match(p.generation, /No particular hours predicted\. Chance of generation: 49%/);
  assert.doesNotMatch(p.generation, /No hours of generation predicted/);
  assert.match(p.generation, /From SWPA's posted schedule, which can change without notice/);
  assert.match(p.generation, /right on 91% of 100 calls.*would have been right on 80%/);
  f.forecast_meta.record.calls = 60; // too few to mean anything
  assert.doesNotMatch((await allPages(f)).generation, /Same as yesterday/);
  assert.match((await allPages(noTomorrow({ p_generate: 0.05 }))).generation, /No particular hours predicted\. Chance of generation: 5%/);
});
