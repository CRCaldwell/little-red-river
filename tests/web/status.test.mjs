// R1 directive S-01: missing data is "unknown", never zero, "off" or "nothing planned".
// Status scenarios run through the web app AND the TV page. Run: node --test "tests/web/*.test.mjs"
import test from 'node:test';
import assert from 'node:assert/strict';
import { gen, river, schedule, makeFeed, tv, day, flat } from './helpers.mjs';

const nulls = { hour_start: null, gen_mwh: null, units_equiv: null, turbine_cfs: null, spill_cfs: null, release_cfs: null };
const REASSURING = /no generation observed|not generating|likely calm|none planned|none scheduled|no generation scheduled|no generation in the|\b0 ?cfs|\b0 ?MWh/i;

const UNKNOWN = {
  'directive S-01: everything null': { current: nulls, schedule: null, forecast: null },
  'everything absent': { current: 'absent', schedule: 'absent', forecast: 'absent' },
  'everything empty or invalid': { current: { ...nulls, gen_mwh: 'n/a', units_equiv: 'n/a' }, schedule: [{ date: day(0), scheduled_mw: flat(null) }], forecast: [{ date: day(0), hourly_p: [] }] },
};
for (const [name, o] of Object.entries(UNKNOWN)) {
  test(`${name}: web app, TV and chart all say unknown`, async () => {
    const f = makeFeed({ gens: [null, null, null] });
    for (const [k, v] of Object.entries(o)) if (v === 'absent') delete f[k]; else f[k] = v;
    assert.equal(gen.genStatus(f), 'unknown');
    assert.equal(gen.statusText.unknown, 'Generation status unknown');
    assert.equal(gen.windowSummary(gen.nextGeneration(f)), 'Schedule unavailable · forecast unavailable');
    const now = river.nowTab(f, 'greers_ferry');
    assert.match(now, /Generation status unknown/);
    assert.match(now, /Total release unavailable/);
    assert.match(now, /No generation readings available/);
    assert.equal((now.match(/no schedule or forecast"/g) || []).length, 48);
    assert.doesNotMatch(now, REASSURING);

    const t = await tv('?dam=greers_ferry', { greers_ferry: f });
    assert.equal(t.text('status'), 'Generation status unknown');
    assert.equal(t.cls('status'), 'status unknown');
    assert.match(t.text('rel'), /unavailable/);
    assert.match(t.text('todayLabel'), /schedule and forecast unavailable/);
    assert.match(t.text('tomorrow'), /unavailable/);
    assert.doesNotMatch(t.all(), REASSURING);
  });
}

for (const [name, current] of Object.entries({
  'generation null, release and lake present': { gen_mwh: null, units_equiv: null },
  'generation absent': { gen_mwh: undefined, units_equiv: undefined },
  'generation sent as text': { gen_mwh: '0', units_equiv: '0' },
  'negative generation': { gen_mwh: -5, units_equiv: -0.1 },
  'no measurement time': { hour_start: null },
})) {
  test(`${name}: unknown even though the schedule says off`, async () => {
    const f = makeFeed({ current });
    assert.equal(gen.genStatus(f), 'unknown');
    assert.equal((await tv('?dam=greers_ferry', { greers_ferry: f })).text('status'), 'Generation status unknown');
  });
}

test('control: a real observed zero says "No generation observed"', async () => {
  const f = makeFeed();
  assert.equal(gen.statusText[gen.genStatus(f)], 'No generation observed');
  const t = await tv('?dam=greers_ferry', { greers_ferry: f });
  assert.equal(t.text('status'), 'No generation observed');
  assert.match(t.text('rel'), /^20 cfs/);
  assert.equal(gen.windowSummary(gen.nextGeneration(f)), 'No generation scheduled through tomorrow. Thu, Dec 24: schedule unavailable; forecast generation probability 10%. Highest day: 20% Fri, Dec 25');
});

test('any positive generation is never "No generation observed" (TV used to ignore anything under 10 MWh)', async () => {
  const f = makeFeed({ dam: 'bull_shoals', gens: [7.5, 7.5, 7.5] });
  assert.notEqual(gen.genStatus(f), 'off');
  assert.equal((await tv('?dam=bull_shoals', { bull_shoals: f })).text('status'), 'Generating at low output');
});
test('control: generating', async () => {
  const f = makeFeed({ gens: [0, 90] });
  assert.equal(gen.genStatus(f), 'on');
  assert.equal((await tv('?dam=greers_ferry', { greers_ferry: f })).text('status'), 'Generating');
});

test('partial coverage never claims nothing is planned', () => {
  const only = makeFeed({ forecast: [] }); // schedule covers today and tomorrow only
  assert.match(gen.windowSummary(gen.nextGeneration(only)), /^No generation scheduled through tomorrow\. Thu, Dec 24: schedule unavailable; forecast unavailable$/);
  const later = makeFeed({ schedule: [], forecast: [{ date: day(2), p_generate: 0.9, hourly_p: flat(0.9), likely_units: flat(1) }] });
  assert.match(gen.windowSummary(gen.nextGeneration(later)), /likely 1 unit · no confirmed schedule · no data for Today, Tomorrow$/);
});

test('48-hour chart tells missing hours from zero hours', () => {
  const h = river.nowTab(makeFeed({ gens: [0, null, 90, 0] }), 'greers_ferry');
  assert.equal((h.match(/class="na"><title>[^<]*no reading/g) || []).length, 1);
  assert.equal((h.match(/class="off"><title>[^<]*: 0 MWh/g) || []).length, 46);
  assert.match(h, /1 hour has no reading/);
  assert.doesNotMatch(river.nowTab(makeFeed({ gens: [0, null, 0, 0] }), 'greers_ferry'), /No generation in the last/);
});

test('Generation tab: a forecast day with no hourly values is unavailable, not "likely calm" or "likely no generation"', () => {
  const bad = makeFeed({ forecast: [{ date: day(0), p_generate: null, hourly_p: flat(null), likely_units: flat(null) }, { date: day(1), p_generate: null }] });
  assert.doesNotMatch(schedule.forecastTab(bad), /Likely calm|Likely no generation|likely off/);
  assert.equal((schedule.forecastTab(bad).match(/Hourly forecast unavailable/g) || []).length, 2);
  assert.match(schedule.forecastTab({ ...bad, forecast: null }), /Forecast unavailable/);
});
