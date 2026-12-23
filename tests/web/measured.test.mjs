// R1 Batch 2: how old a reading is (S-03), what the total release really is (S-05), and turbines versus water (S-06).
// Simulated TEST data on the directive's clock (5:00 PM Central). Every case runs through the web app and the TV page.
import test from 'node:test';
import assert from 'node:assert/strict';
import { mock } from 'node:test';
import { gen, river, makeFeed, tv, day, flat, NOW } from './helpers.mjs';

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
