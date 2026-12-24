// R1 Batch 2: how old a reading is (S-03), what the total release really is (S-05), and turbines versus water (S-06).
// Simulated TEST data on the directive's clock (5:00 PM Central). Every case runs through the web app and the TV page.
import test from 'node:test';
import assert from 'node:assert/strict';
import { mock } from 'node:test';
import { readFileSync } from 'node:fs';
import { gen, river, makeFeed, tv, landing, day, flat, NOW } from './helpers.mjs';

const TV = async (f) => tv(`?dam=${f.dam.id}`, { [f.dam.id]: f });
/** The web app and the TV must reach the same conclusion. */
async function both(f, status) {
  const t = await TV(f);
  assert.equal(gen.genStatus(f), status);
  assert.equal(t.cls('status'), 'status ' + status);
  assert.equal(t.text('status'), gen.statusText[status]);
  assert.equal(t.text('seen'), gen.observedText(f));
  return { t, now: river.nowTab(f, f.dam.id) };
}
const at = (hourStart, o = {}) => makeFeed({ hourStart, ...o });
const NOON = '2026-12-22T11:00:00-06:00';

test('S-03: a 4 PM reading in a 4:50 PM feed is 60 minutes old, not 10', async () => {
  const { t } = await both(makeFeed(), 'off');
  assert.equal(t.text('seen'), 'Observed: 4:00 PM · 60 min ago');
  assert.equal(t.text('updated'), 'Feed updated 4:50 PM');
});

test('S-03: a noon reading in a fresh feed is delayed and is not the current status', async () => {
  for (const gens of [[0, 0, 0], [96, 96, 96]]) {
    const { t, now } = await both(at(NOON, { gens }), 'delayed');
    assert.equal(t.text('seen'), 'Data delayed · observed at noon (5 hours ago)');
    assert.equal(t.text('updated'), 'Feed updated 4:50 PM');
    assert.match(t.text('note'), /last readings received\. Current water conditions cannot be verified/);
    assert.doesNotMatch(t.all(), /No generation observed|Generating/);
    assert.match(now, /class="banner">Data delayed\./);
    assert.doesNotMatch(now, /No generation observed|Generating\b|low water/i);
  }
});

test('S-03: the limit is 3 hours, a reading ages while the page stays open, and yesterday is named', async () => {
  const f = makeFeed();
  try {
    mock.timers.setTime(NOW + 120 * 60e3); assert.equal(gen.genStatus(f), 'off');       // 180 min
    mock.timers.setTime(NOW + 121 * 60e3); assert.equal(gen.genStatus(f), 'delayed');   // 181 min
    mock.timers.setTime(NOW + 20 * 3600e3); assert.equal(gen.observedText(f), 'Data delayed · observed at Dec 22, 4:00 PM (21 hours ago)');
    mock.timers.setTime(NOW + 72 * 3600e3); assert.equal(gen.observedText(f), 'Data delayed · observed at Dec 22, 4:00 PM (3 days ago)');
  } finally { mock.timers.setTime(NOW); }
});

test('S-03: on the TV a failed refresh keeps the reading but lets it become delayed', async () => {
  const feeds = { greers_ferry: makeFeed() }, t = await tv('?dam=greers_ferry', feeds);
  assert.equal(t.text('status'), 'No generation observed');
  delete feeds.greers_ferry;
  try { mock.timers.setTime(NOW + 3 * 3600e3); await t.reload(); assert.equal(t.text('status'), 'Data delayed'); assert.equal(t.text('seen'), 'Data delayed · observed at 4:00 PM (4 hours ago)'); }
  finally { mock.timers.setTime(NOW); }
});

test('S-03: a reading from the future has no age we can trust', () => both(makeFeed({ hourStart: '2026-12-22T17:00:00-06:00' }), 'unknown'));

test('M-04: ages are right across both clock changes', () => {
  const run = (now, hourStart) => { mock.timers.setTime(Date.parse(now)); const f = makeFeed({ hourStart }); f.generated_at = now; return gen.observedText(f); };
  try {
    assert.equal(run('2026-11-01T02:30:00-06:00', '2026-11-01T01:00:00-05:00'), 'Observed: 1:00 AM · 90 min ago'); // first 1 AM hour, before clocks go back
    assert.equal(run('2026-11-01T02:30:00-06:00', '2026-11-01T01:00:00-06:00'), 'Observed: 2:00 AM · 30 min ago'); // second 1 AM hour
    assert.equal(run('2027-03-14T03:30:00-05:00', '2027-03-14T01:00:00-06:00'), 'Observed: 3:00 AM · 30 min ago'); // 2 AM is skipped
  } finally { mock.timers.setTime(NOW); }
});

test('S-05: turbine 20, spillway unknown, no total: the total is unavailable and the parts are shown', async () => {
  const { t, now } = await both(makeFeed({ turbine: 20, spill: null, release: null }), 'off');
  assert.match(now, /Total release unavailable\. Turbine 20 cfs · spillway unknown/);
  assert.equal(t.text('rel'), '– unavailable');
  assert.equal(t.text('parts'), 'Total release unavailable. Turbine 20 cfs · spillway unknown');
});

test('S-05: a feed from before this change that passed off the turbines as the total is caught', async () => {
  const { t } = await both(makeFeed({ turbine: 20, spill: null, release: 20 }), 'off'); // no release_source in the feed
  assert.equal(t.text('rel'), '– unavailable');
});

for (const [spill, total] of [[0, 20], [2000, 2020]]) {
  test(`S-05: spillway ${spill} gives a calculated total of ${total}`, async () => {
    const { t, now } = await both(makeFeed({ turbine: 20, spill, release: null }), spill ? 'release' : 'off');
    assert.equal(t.text('rel'), `${total.toLocaleString('en-US')} cfs, calculated`);
    assert.match(now, /Calculated: turbine \+ spillway\./);
  });
}

test('S-05: a total reported by the Corps is labelled as reported, even without a spillway figure', async () => {
  const f = makeFeed({ turbine: 20, spill: null, release: 205, current: { release_source: 'reported' } });
  const { t, now } = await both(f, 'off');
  assert.equal(t.text('rel'), '205 cfs');
  assert.match(now, /Reported by the Corps\./);
});

test('S-05: while the newest hour waits for its total, the last total is shown with its own time', async () => {
  const f = makeFeed({ dam: 'norfork', gens: [0, 5, 39], turbine: 726, spill: null, release: null });
  f.hourly.rows[f.hourly.rows.length - 2][4] = 479;
  const { t } = await both(f, 'on');
  assert.match(t.text('parts'), /Last total: 479 cfs at 3:00 PM$/);
});

test('S-06: no generation with 10,000 cfs coming out: both facts, nothing reassuring', async () => {
  const f = makeFeed({ dam: 'beaver', gens: [0, 0, 0], turbine: 0, spill: 10000, release: 10000 });
  f.fly_report = { low_water: [{ name: 'Low fly' }], generation: [{ name: 'High fly' }] };
  const { t, now } = await both(f, 'release');
  assert.equal(t.text('status'), 'No generation observed');
  assert.equal(t.text('rel'), '10,000 cfs');
  assert.match(t.text('note'), /being released without generation/);
  assert.match(now, /being released without generation/);
  assert.doesNotMatch(now, /Low fly/);
});

test('S-06: 0.2 units is low output, never "minimum flow"', async () => {
  for (const gens of [[8, 8, 8, 8], [0, 0, 0, 8]]) { // steady, and the first hour of a start-up
    const { t, now } = await both(makeFeed({ dam: 'norfork', gens }), 'low');
    assert.equal(t.text('status'), 'Generating at low output');
    assert.doesNotMatch(now + t.all(), /minimum|min flow/i);
  }
});

test('Norfork, 12/22 at 6:18 PM: idle at the last reading but scheduled now', async () => {
  const mw = flat(0); mw[17] = 41;
  const { t } = await both(makeFeed({ dam: 'norfork', schedule: [{ date: day(0), scheduled_mw: mw }] }), 'due');
  assert.equal(t.text('status'), 'Scheduled to be running now');
  assert.equal(t.text('note'), 'No generation in the last hour observed.');
});

test('a scheduled run that ended after the last reading is not "none observed"', async () => {
  const mw = flat(0); mw[16] = 41; // 4 to 5 PM. The newest reading ends at 4 PM and it is 5 PM now.
  const f = makeFeed({ dam: 'norfork', schedule: [{ date: day(0), scheduled_mw: mw }] });
  f.fly_report = { low_water: [{ name: 'Low fly' }], generation: [{ name: 'High fly' }] };
  const { t, now } = await both(f, 'ran');
  assert.equal(t.text('status'), 'Scheduled since the last reading');
  assert.match(t.text('note'), /the water may be up/);
  assert.match(now, /the water may be up/);
  assert.doesNotMatch(now, /Low fly/);
  const old = await both(makeFeed({ dam: 'norfork', schedule: [{ date: day(0), scheduled_mw: mw, checked_at: '2026-12-22T11:00:00-06:00' }] }), 'ran');
  assert.match(old.t.text('note') + old.now, /may be up\. The schedule has not been verified[^]*may be up\. The schedule has not been verified/);
  const early = flat(0); early[15] = 41; // the reading itself covers this hour, and it was a measured zero
  await both(makeFeed({ dam: 'norfork', schedule: [{ date: day(0), scheduled_mw: early }] }), 'off');
});

test('a scheduled run just before midnight still counts after midnight', () => {
  const mw = flat(0); mw[23] = 41;
  const made = '2026-12-23T05:50:00+00:00', at = Date.parse('2026-12-23T00:20:00-06:00');
  const f = globalThis.feedCheck.checkFeed({ ...makeFeed({ dam: 'norfork', hourStart: '2026-12-22T22:00:00-06:00' }), generated_at: made,
    schedule: [{ date: day(0), scheduled_mw: mw, actual_mwh: flat(null), checked_at: made }, { date: day(1), scheduled_mw: flat(0), actual_mwh: flat(null), checked_at: made }] });
  assert.equal(globalThis.feedCheck.status(f, at, day(1), 0), 'ran');
});

test('a scheduled run since the last reading, on the nights the clock changes', () => {
  const status = (date, hourStart, run, now, hour) => {
    const made = new Date(Date.parse(now) - 600e3).toISOString(), mw = flat(0); mw[run] = 41;
    const f = globalThis.feedCheck.checkFeed({ ...makeFeed({ dam: 'norfork', hourStart, forecast: [] }), generated_at: made, schedule: [{ date, scheduled_mw: mw, actual_mwh: flat(null), checked_at: made }] });
    return globalThis.feedCheck.status(f, Date.parse(now), date, hour);
  };
  assert.equal(status('2027-03-14', '2027-03-14T00:00:00-06:00', 1, '2027-03-14T03:20:00-05:00', 3), 'ran'); // 2 AM never happens
  assert.equal(status('2027-11-07', '2027-11-07T00:00:00-05:00', 0, '2027-11-07T01:20:00-06:00', 1), 'off'); // 1 AM happens twice; the midnight run was read as zero
});

test('S-05: a posted total below the turbine flow is not believed (real Norfork reading, 12/18 6 AM)', async () => {
  const { t } = await both(makeFeed({ dam: 'norfork', gens: [0, 36.6], turbine: 2903, spill: 0, release: 823 }), 'on');
  assert.equal(t.text('rel'), '2,903 cfs, calculated');
});

test('S-06: the start of a scheduled run does not get low-water flies; steady low output does', () => {
  const mw = flat(0); mw[16] = mw[17] = 41;
  const f = (sched) => makeFeed({ dam: 'norfork', gens: [0, 5], turbine: 299, schedule: [{ date: day(0), scheduled_mw: sched }] });
  assert.equal(river.lowWater(f(mw), 'low'), false);
  assert.equal(river.lowWater(f(flat(0)), 'low'), true);
});

// ---- Review round 2 (B2-R01 to B2-R04)

test('B2-R01: the home page and the TV turn an old reading into "Data delayed" with no new data', async () => {
  const p = await landing({ greers_ferry: makeFeed() }), t = await tv('?dam=greers_ferry', { greers_ferry: makeFeed() });
  assert.match(p.text(), /No generation observed Observed: 4:00 PM · 60 min ago/);
  try {
    mock.timers.setTime(NOW + 121 * 60e3); p.minute(); t.minute(); // 7:01 PM: 3 hours 1 minute after the reading
    assert.match(p.text(), /Data delayed Data delayed · observed at 4:00 PM \(3 hours ago\)/);
    assert.equal(t.text('status'), 'Data delayed');
    mock.timers.setTime(NOW + 4 * 3600e3); p.minute(); t.minute(); // the reviewer's 9 PM
    assert.match(p.text(), /observed at 4:00 PM \(5 hours ago\)/); assert.doesNotMatch(p.text(), /No generation observed/);
    assert.equal(t.text('seen'), 'Data delayed · observed at 4:00 PM (5 hours ago)');
  } finally { mock.timers.setTime(NOW); }
});

test('B2-R02: the home page shows the known flows and the last total when the newest total is missing', async () => {
  const f = makeFeed({ dam: 'norfork', gens: [0, 5, 39], turbine: 726, spill: null, release: null });
  f.hourly.rows[f.hourly.rows.length - 2][4] = 479;
  const p = await landing({ norfork: f });
  assert.match(p.text(), /Total release unavailable\. Turbine 726 cfs · spillway unknown\. Last total: 479 cfs at 3:00 PM/);
});

// [what is posted: turbine, spillway, total] -> [total shown, status]
for (const [name, turbine, spill, release, shown, status] of [
  ['turbine unknown, spillway 10,000, no total', null, 10000, null, null, 'release'],
  ['turbine 20, spillway 10,000, total 20', 20, 10000, 20, 10020, 'release'],
  ['turbine unknown, spillway 10,000, total 20', null, 10000, 20, null, 'release'],
  ['turbine 20, spillway 0, no total', 20, 0, null, 20, 'off'],
  ['turbine 20, spillway unknown, no total', 20, null, null, null, 'off'],
]) {
  test(`B2-R03: no generation, ${name}`, async () => {
    const f = makeFeed({ dam: 'beaver', spill, release, current: { turbine_cfs: turbine, release_source: release === null ? null : 'reported' } });
    const { t, now } = await both(f, status);
    assert.equal(gen.releaseInfo(f).cfs, shown);
    assert.equal(/released without generation/.test(now) && /released without generation/.test(t.text('note')), status === 'release');
    if (spill) assert.match(t.text('parts') + now, /spillway 10,000 cfs/);
  });
}

test('B2-R04: a total that its own flows contradict is not shown as the last total either', async () => {
  const f = makeFeed({ dam: 'norfork', gens: [36, 36, 36], turbine: 2900, spill: null, release: null });
  const last = (...row) => { f.hourly.rows[f.hourly.rows.length - 2].splice(2, 3, ...row); return gen.releaseInfo(f).parts; };
  assert.doesNotMatch(last(2903, null, 823), /Last total/);
  assert.match(last(2903, 0, 823), /Last total: 2,903 cfs \(calculated\) at 3:00 PM$/);
  assert.match(last(2903, 0, 2950), /Last total: 2,950 cfs at 3:00 PM$/);
  last(2903, 0, 823);
  assert.match((await TV(f)).text('parts'), /Last total: 2,903 cfs \(calculated\) at 3:00 PM$/);
});

test('B2 follow-up: a reading is delayed one second past three hours, as in the operator check', () => {
  const f = makeFeed();
  try {
    mock.timers.setTime(NOW + 120 * 60e3); assert.equal(gen.genStatus(f), 'off');
    mock.timers.setTime(NOW + 120 * 60e3 + 1000); assert.equal(gen.genStatus(f), 'delayed');
  } finally { mock.timers.setTime(NOW); }
});

test('B2-R06: a spot saved on an open map records the refreshed reading, or none once it is delayed', async () => {
  const saved = {}, els = {}, real = { storage: globalThis.localStorage, nav: Object.getOwnPropertyDescriptor(globalThis, 'navigator') };
  const el = () => ({ innerHTML: '', classList: { add() {}, remove() {}, toggle() {} }, addEventListener() {}, setAttribute() {}, scrollIntoView() {}, querySelectorAll: () => [], querySelector: (s) => (els[s] ??= el()) });
  globalThis.localStorage = { getItem: (k) => saved[k] ?? null, setItem: (k, v) => { saved[k] = v; } };
  Object.defineProperty(globalThis, 'navigator', { configurable: true, value: { geolocation: { watchPosition: (ok) => { ok({ coords: { latitude: 35.51, longitude: -91.99 } }); return 1; }, clearWatch() {} } } });
  try {
    const { mapTab } = await import(new URL('../../docs/app/js/maptab.js', import.meta.url));
    const m = JSON.parse(readFileSync(new URL('../../data/rivermaps/greers_ferry.json', import.meta.url)));
    let f = gen.checkFeed(makeFeed());
    mapTab(el(), m, 'greers_ferry', { getFeed: () => f });
    els['#loc'].onclick();
    const save = () => { els['#pinhere'].onclick(); const p = Object.values(saved).map((v) => JSON.parse(v)).find(Array.isArray).at(-1); return [p.release, p.units]; };
    assert.deepEqual(save(), [20, 0]);
    f = gen.checkFeed(makeFeed({ gens: [0, 0, 48], turbine: 3400 })); // the map's own refresh, without redrawing it
    assert.deepEqual(save(), [3400, 1]);
    assert.match(els['#detail'].innerHTML, /When saved: .*3,400 cfs · 1\.0 units/);
    mock.timers.setTime(NOW + 4 * 3600e3);
    assert.deepEqual(save(), [null, null]);
  } finally {
    mock.timers.setTime(NOW); globalThis.localStorage = real.storage;
    if (real.nav) Object.defineProperty(globalThis, 'navigator', real.nav); else delete globalThis.navigator;
  }
});

test('one missed GPS fix does not turn the location off; a refusal does', async () => {
  const els = {}, real = Object.getOwnPropertyDescriptor(globalThis, 'navigator');
  const el = () => { const on = new Set(); return { innerHTML: '', on, classList: { add: (c) => on.add(c), remove: (c) => on.delete(c), toggle() {} }, addEventListener() {}, setAttribute() {}, scrollIntoView() {}, querySelectorAll: () => [], querySelector: (s) => (els[s] ??= el()) }; };
  let fix, fail, cleared = 0;
  Object.defineProperty(globalThis, 'navigator', { configurable: true, value: { geolocation: { watchPosition: (a, b) => { fix = a; fail = b; return 1; }, clearWatch() { cleared++; } } } });
  try {
    const { mapTab, stopLocation } = await import(new URL('../../docs/app/js/maptab.js', import.meta.url));
    stopLocation(); cleared = 0;
    mapTab(el(), JSON.parse(readFileSync(new URL('../../data/rivermaps/greers_ferry.json', import.meta.url))), 'greers_ferry', { getFeed: () => null });
    const line = () => els['#locline'].innerHTML, here = { coords: { latitude: 35.51, longitude: -91.99 } };
    els['#loc'].onclick(); fail({ code: 3 });
    assert.match(line(), /No GPS signal yet/);
    fix(here); assert.match(line(), /Stays on this device/);
    fail({ code: 2 });
    assert.match(line(), /GPS signal lost\. This is where you were at 5:00 PM/);
    assert.ok(els['#loc'].on.has('on') && cleared === 0);
    fix(here); assert.match(line(), /Stays on this device/);
    fail({ code: 1 });
    assert.match(line(), /Location is off/); assert.ok(!els['#loc'].on.has('on') && cleared === 1);
  } finally { if (real) Object.defineProperty(globalThis, 'navigator', real); else delete globalThis.navigator; }
});
