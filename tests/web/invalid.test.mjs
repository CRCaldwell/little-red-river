// Independent review of R1 Batch 1, findings B1-01 to B1-09: malformed, impossible, partial or contradictory feed
// data must never read as zero, "off", "none planned" or "calm". Every feed here is simulated.
import test from 'node:test';
import assert from 'node:assert/strict';
import { gen, river, schedule, makeFeed, tv, day, flat } from './helpers.mjs';

const CALM = /no generation|none planned|likely calm|\b0(\.0)? ?(cfs|of 2|MWh)/i;
const week = (fn) => [0, 1, 2, 3, 4, 5, 6].map((n) => ({ date: day(n), ...fn(n) }));
const off = () => ({ p_generate: 0.05, hourly_p: flat(0.05), likely_units: flat(0), unit_hours: 0, gen_window: null });
const at = (list, h, v) => list.map((x, i) => (i === h ? v : x));
const next = (f) => gen.windowSummary(gen.nextGeneration(f));
const show = (f) => tv(`?dam=${f.dam.id}`, { [f.dam.id]: f });

for (const bad of ['', false, true, '0', [], {}, -1]) {
  test(`B1-01: ${JSON.stringify(bad)} in every reading shows as unavailable, never 0`, async () => {
    const f = makeFeed();
    for (const k of ['gen_mwh', 'units_equiv', 'turbine_cfs', 'spill_cfs', 'release_cfs', 'lake_ft', 'tailwater_ft']) f.current[k] = bad;
    f.current.lake_vs_top_conservation_ft = '';
    const now = river.nowTab(f, 'greers_ferry').split('Today and tomorrow')[0];
    assert.match(now, /Total release unavailable\. Turbine unknown · spillway unknown/);
    assert.doesNotMatch(now.replace(/<[^>]*>/g, ' '), CALM);
    const t = await show(f);
    for (const id of ['gen', 'units', 'rel', 'lake', 'pool', 'tw']) assert.match(t.text(id), /^–/, id);
    assert.equal(t.text('status'), 'Generation status unknown');
  });
}

test('B1-02: impossible scheduled MW is not "none planned"', async () => {
  const f = makeFeed({ schedule: week(() => ({ scheduled_mw: flat(-1), scheduled_mwh: -24 })), forecast: [] });
  assert.equal(next(f), 'Schedule unavailable · forecast unavailable');
  const t = await show(f);
  assert.equal(t.text('tomorrow'), 'Schedule and forecast unavailable');
  assert.match(t.text('todayLabel'), /unavailable/);
});
test('B1-02: scheduled generation still counts when the size of a unit is missing or invalid', async () => {
  for (const mw of [undefined, null, 0, -48, '48']) {
    const f = makeFeed({ schedule: week(() => ({ scheduled_mw: flat(48) })) });
    f.dam.unit_mw = mw;
    assert.equal(next(f), 'Scheduled until at least Tue, Dec 29 12am', String(mw)); // on in every posted hour of the week
    assert.equal(gen.genStatus(f), 'due');
    assert.doesNotMatch(river.nowTab(f, 'greers_ferry'), /NaN|Infinity|undefined|: off"/);
    assert.match((await show(f)).text('tomorrow'), /^Scheduled: 12a/);
  }
});
test('a week with only low output scheduled is not "none planned" (Bull Shoals had such days on Dec 20 and 21, 2026)', () => {
  const f = makeFeed({ dam: 'bull_shoals', schedule: week(() => ({ scheduled_mw: flat(7) })) });
  assert.equal(next(f), 'Only low output (under half a unit) scheduled in the next 7 days');
});

for (const p of [-1, 1.5, 'x']) {
  test(`B1-03: hourly forecast chances of ${p} are not "likely calm"`, async () => {
    const f = makeFeed({ schedule: [], forecast: week(() => ({ p_generate: p, hourly_p: flat(p) })) });
    assert.equal(next(f), 'Schedule unavailable · forecast unavailable');
    assert.doesNotMatch(schedule.forecastTab(f), CALM);
    assert.doesNotMatch(river.nowTab(f, 'greers_ferry').split('Next few days')[1], CALM);
    const t = await show(f);
    assert.equal(t.text('tomorrow'), 'Schedule and forecast unavailable');
    assert.doesNotMatch(t.all(), /likely calm/i);
  });
}

test('B1-04 A: null hourly units and no chance: "Forecast unavailable"', () => {
  const f = makeFeed({ schedule: [], forecast: week(() => ({ p_generate: null, likely_units: flat(null) })) });
  const text = river.nowTab(f, 'greers_ferry') + schedule.forecastTab(f);
  assert.match(text, /Forecast unavailable/);
  assert.doesNotMatch(text, /Likely no generation|Likely calm/);
});
test('B1-04 B: two units forecast without the summary fields still reads as two units', () => {
  const f = makeFeed({ schedule: [], forecast: week(() => ({ p_generate: 0.9, likely_units: flat(2), hourly_p: flat(0.9) })) });
  for (const text of [river.nowTab(f, 'greers_ferry'), schedule.forecastTab(f)]) {
    assert.match(text, /Likely (up to )?2 units, 12am–12am/);
    assert.doesNotMatch(text, /Likely no generation|Likely calm/);
  }
});
test('B1-04: some forecast hours missing is said, not called "no generation"', () => {
  const f = makeFeed({ schedule: [], forecast: week(() => ({ ...off(), likely_units: at(flat(0), 9, null), hourly_p: at(flat(0.05), 9, null) })) });
  assert.match(next(f), /^Today: schedule unavailable; highest hourly forecast probability 5%/);
  assert.doesNotMatch(river.nowTab(f, 'greers_ferry').split('Next few days')[1] + schedule.forecastTab(f), /Likely no generation|Likely calm/);
});

test('B1-05: one missing hour does not hide the generation that is scheduled', async () => {
  const mw = at(at(flat(0), 12, 48), 3, null);
  const f = makeFeed({ schedule: [{ date: day(0), scheduled_mw: flat(0) }, { date: day(1), scheduled_mw: mw }], forecast: week(off) });
  assert.equal(next(f), 'Tomorrow noon–1pm · 1 unit · some hours missing for Tomorrow');
  assert.match(river.nowTab(f, 'greers_ferry'), /Tomorrow noon: 1 unit scheduled/);
  assert.match(river.nowTab(f, 'greers_ferry'), /Some hours of the schedule or forecast are missing for tomorrow/);
  assert.equal((await show(f)).text('tomorrow'), 'Scheduled: 12p (some hours missing)');
});
test('B1-05: a schedule with a hole and zeros elsewhere is incomplete, not "none planned"', async () => {
  const f = makeFeed({ schedule: [{ date: day(0), scheduled_mw: flat(0) }, { date: day(1), scheduled_mw: at(flat(0), 3, null) }], forecast: week(off) });
  assert.equal(next(f), 'No generation scheduled today. Tomorrow: schedule incomplete; forecast generation probability 5%');
  assert.match((await show(f)).text('tomorrow'), /^Schedule incomplete/);
});
test('the forecast does not call hours calm, or a day quiet, when SWPA has generation scheduled then', async () => {
  const f = makeFeed({ schedule: [{ date: day(1), scheduled_mw: at(flat(0), 12, 48) }], forecast: week(off) });
  const t = await show(f);
  assert.match(t.text('calm'), /No generation scheduled 1p–9p/);
  assert.match(river.nowTab(f, 'greers_ferry'), /Scheduled 1 unit, noon–1pm/);
  assert.match(schedule.forecastTab(f), /SWPA has generation scheduled this day/);
});

for (const [name, current] of Object.entries({
  'units 0, MWh missing': { gen_mwh: null, units_equiv: 0 }, 'units 0.01, MWh missing': { gen_mwh: null, units_equiv: 0.01 },
  'MWh 0 but 1.5 units': { gen_mwh: 0, units_equiv: 1.5 },
})) {
  test(`B1-06: ${name} is not an observed zero`, async () => {
    const f = makeFeed({ current });
    assert.equal(gen.genStatus(f), 'unknown');
    const t = await show(f);
    assert.equal(t.text('status'), 'Generation status unknown');
    assert.match(t.text('units'), /^–/);
  });
}
test('B1-06 control: a measured 0 MWh is an observed zero even without the units figure', () => {
  assert.equal(gen.genStatus(makeFeed({ current: { units_equiv: null } })), 'off');
});

test('B1-07: 40 readings are 40 readings and 8 gaps, not "the last 48 hours"', () => {
  const short = makeFeed(); short.hourly.rows = short.hourly.rows.slice(-40);
  const hole = makeFeed(); hole.hourly.rows.splice(10, 8);
  for (const f of [short, hole]) {
    const now = river.nowTab(f, 'greers_ferry');
    assert.doesNotMatch(now, /No generation in the last/);
    assert.equal((now.match(/: no reading</g) || []).length, 8);
    assert.match(now, /8 hours have no reading/);
  }
  assert.match(river.nowTab(makeFeed(), 'greers_ferry'), /No generation in the last 48 hours/); // control: all 48 measured
});
test('B1-07: invalid history values and times are gaps', () => {
  const f = makeFeed(); f.hourly.rows = [...f.hourly.rows.slice(-2).map((r, i) => (i ? r : [r[0], 'n/a'])), ['bad', 0], null, ['2099-01-01T00:00:00Z', 0]];
  const now = river.nowTab(f, 'greers_ferry');
  assert.doesNotMatch(now, /No generation in the last/);
  assert.match(now, /47 hours have no reading/);
});

for (const bad of ['bad', '', 5, {}, '2099-01-01T00:00:00Z']) {
  test(`B1-08: reading time ${JSON.stringify(bad)} gives the unknown message, not a crash`, async () => {
    const f = makeFeed({ current: { hour_start: bad } });
    const now = river.nowTab(f, 'greers_ferry');
    assert.match(now, /Generation status unknown/);
    assert.match(now, /No reading available/);
    assert.match(now, /455\.24/); // the lake level is still valid
    assert.equal((await show(f)).text('status'), 'Generation status unknown');
  });
}

test('B1-09: a file whose name or river contradicts the selected river is refused', async () => {
  for (const wrong of [{ name: 'Greers Ferry', river: 'Little Red River' }, { name: 'Greers Ferry' }, { river: 'Little Red River' }]) {
    const f = makeFeed({ dam: 'bull_shoals', gens: [7.5], turbine: 670 });
    Object.assign(f.dam, wrong);
    const t = await tv('?dam=bull_shoals', { bull_shoals: f });
    assert.equal(t.text('title'), 'Bull Shoals Dam');
    assert.equal(t.text('river'), 'White River');
    assert.doesNotMatch(t.all(), /670/);
    assert.equal(gen.checkFeed(f, { id: 'bull_shoals', name: 'Bull Shoals', river: 'White River' }), null);
  }
});
test('B1-09: old bars, strip and flies are removed as graphics too, not only as text', async () => {
  const t = await tv('?dam=greers_ferry,bull_shoals', { greers_ferry: makeFeed() });
  assert.match(t.html('bars'), /class="bar/);
  t.rotate();
  for (const id of ['bars', 'strip', 'hrs', 'hrs2', 'calm', 'flies', 'updated']) assert.equal(t.html(id), '', id);
});

// ---------- Re-review findings B1-R01 to B1-R03 ----------
test('B1-R01: two scheduled periods stay two periods (Norfork\'s real SWPA schedule for Dec 22, 2026)', () => {
  const mw = [0, 0, 0, 0, 0, 0, 40, 40, 0, 0, 0, 0, 0, 0, 0, 0, 40, 40, 40, 40, 0, 0, 0, 0];
  const now = river.nowTab(makeFeed({ dam: 'norfork', schedule: [{ date: day(0), scheduled_mw: mw }] }), 'norfork');
  assert.match(now, /Scheduled 1 unit, 6am–8am, 4pm–8pm</);
  assert.doesNotMatch(now, /6am–8pm/);
});
test('B1-R01: forecast periods are kept apart too, on the Now and Generation tabs', () => {
  const lu = flat(0).map((v, h) => (h === 6 || h === 7 ? 2 : h === 16 || h === 23 ? 1 : 0));
  const f = makeFeed({ schedule: [], forecast: [{ date: day(1), p_generate: 0.9, hourly_p: flat(0.5), likely_units: lu }] });
  assert.match(river.nowTab(f, 'greers_ferry'), /Likely up to 2 units, 6am–8am, 4pm–5pm, 11pm–12am</);
  assert.match(schedule.forecastTab(f), /Likely up to 2 units, 6am–8am, 4pm–5pm, 11pm–12am \(4 h\)/);
});

test('B1-R02: hours with only a chance are never "off", and the chance is shown', () => {
  const f = makeFeed({ schedule: [], forecast: week(() => ({ p_generate: 0.9, hourly_p: flat(0.4) })) });
  const now = river.nowTab(f, 'greers_ferry');
  assert.equal((now.match(/(Today|Tomorrow) [^":]*: no schedule, 40% chance of generation"/g) || []).length, 48);
  assert.doesNotMatch(now, /(Today|Tomorrow) [^":]*: off"/);
  assert.match(now, /Tomorrow: schedule unavailable; forecast generation probability 90%/);
  assert.match(now, /Generation likely/);
  assert.equal(next(f), 'Today: schedule unavailable; highest hourly forecast probability 40%. Highest day: 90% tomorrow');
});
test('B1-R02 controls: a scheduled zero still says so, and a likely hour is still "likely"', () => {
  assert.match(river.nowTab(makeFeed(), 'greers_ferry'), /Tomorrow noon: none scheduled"/);
  const f = makeFeed({ schedule: [], forecast: week(() => ({ p_generate: 0.9, hourly_p: at(flat(0.1), 12, 0.8) })) });
  assert.match(river.nowTab(f, 'greers_ferry'), /Tomorrow noon: generation likely"/);
  assert.equal(next(f), 'Tomorrow noon–1pm (80%) · no confirmed schedule');
  assert.match(river.nowTab(f, 'greers_ferry'), /Tomorrow: schedule unavailable; forecast generation probability 90%/); // B1-R04
});
test('B1-R04: an hour likelier than its day is always shown, named as an hour; today only the hours left count', () => {
  const mixed = (h, p) => makeFeed({ schedule: [], forecast: week(() => ({ p_generate: 0.9, hourly_p: at(flat(0.1), h, p) })) });
  const now = (f) => river.nowTab(f, 'greers_ferry');
  assert.match(now(mixed(20, 0.5)), /Today: schedule unavailable; highest hourly forecast probability 50%[\s\S]*Tomorrow: schedule unavailable; forecast generation probability 90%/);
  assert.match(now(mixed(9, 0.83)), /Today: schedule unavailable; highest hourly forecast probability 10%[\s\S]*Tomorrow: schedule unavailable; forecast generation probability 90%/); // 9 AM has passed today
  // Units known for one hour only: that hour's chance still counts.
  const part = makeFeed({ schedule: [], forecast: [{ date: day(1), p_generate: 0.3, hourly_p: at(flat(0.1), 12, 0.7), likely_units: at(flat(null), 12, 1) }] });
  assert.match(now(part), /Some hours of the schedule or forecast are missing for tomorrow|Tomorrow: schedule unavailable; forecast generation probability 30% \(highest hour 70%\)/);
});

test('B1-R03: the estimate is added to the "SWPA has generation scheduled" warning, not put in its place', () => {
  const fc = [{ date: day(1), p_generate: 0.6, expected_mwh: 120, hourly_p: flat(0.05) }];
  const both = schedule.forecastTab(makeFeed({ schedule: [{ date: day(1), scheduled_mw: flat(48) }], forecast: fc }));
  assert.match(both, /SWPA has generation scheduled this day[\s\S]*about 120 MWh expected/);
  const alone = schedule.forecastTab(makeFeed({ schedule: [], forecast: fc }));
  assert.match(alone, /about 120 MWh expected/);
  assert.doesNotMatch(alone, /SWPA has generation scheduled/);
});

test('B2-AND-01: right ID and dam name but another river: refused, also by a page that only knows the ID', async () => {
  const f = makeFeed(); f.dam.river = 'White River';
  for (const want of [{ id: 'greers_ferry' }, { id: 'greers_ferry', name: 'Greers Ferry' }, { id: 'greers_ferry', name: 'Greers Ferry', river: 'Little Red River' }]) assert.equal(gen.checkFeed(f, want), null);
  assert.equal((await show(f)).text('status'), 'Generation status unknown');
  assert.ok(gen.checkFeed(makeFeed(), { id: 'greers_ferry' }));
});
test('the names the pages check are the ones the feed is made with', async () => {
  const { dams } = JSON.parse((await import('node:fs')).readFileSync(new URL('../../backend/dams.json', import.meta.url)));
  assert.deepEqual({ ...globalThis.feedCheck.RIVERS }, Object.fromEntries(dams.filter((d) => d.enabled).map((d) => [d.id, { name: d.name, river: d.river }])));
});
