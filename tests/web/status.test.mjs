// Failure scenarios for generation status. Every one runs through the web app AND the TV page, which must agree.
// Run: node --test "tests/web/*.test.mjs"
import test from 'node:test';
import assert from 'node:assert/strict';
import { gen, river, makeFeed, tv, NOW, setNow, day, flat } from './helpers.mjs';

const HR = 3600e3;
const nulls = { hour_start: null, gen_mwh: null, units_equiv: null, turbine_cfs: null, spill_cfs: null, release_cfs: null };
const at = (h) => flat(0).map((_, i) => (i === h ? 48 : 0));

const SCENARIOS = [
  ['turbines off, total release confirmed low', {}, 'off'],
  ['audit S-01: every reading, schedule and forecast missing', { current: nulls, schedule: [], forecast: [] }, 'unknown'],
  ['readings missing but schedule says off', { current: nulls }, 'unknown'],
  ['generation missing, lake and release present', { current: { gen_mwh: null, units_equiv: null } }, 'unknown'],
  ['reading has no time', { current: { hour_start: null } }, 'unknown'],
  ['reading has an unreadable time', { current: { hour_start: 'soon' } }, 'unknown'],
  ['reading stamped in the future', { hourStart: '2026-12-22T19:00:00-06:00' }, 'unknown'],
  ['negative generation', { current: { gen_mwh: -5, units_equiv: -0.1 } }, 'unknown'],
  ['generation sent as text', { current: { gen_mwh: '0', units_equiv: '0' } }, 'unknown'],
  ['old generation reading in a freshly built feed', { hourStart: '2026-12-22T10:00:00-06:00' }, 'delayed'],
  ['old reading that was generating', { gens: [90], hourStart: '2026-12-22T10:00:00-06:00' }, 'delayed'],
  ['turbines off, release missing', { release: null }, 'unknown'],
  ['turbines off, spillway missing, "total" is only turbine flow', { spill: null }, 'unknown'],
  ['audit S-06: turbines off, 10,000 cfs released', { release: 10000, spill: 9980 }, 'release'],
  ['Beaver gates open with no generation (9,706 cfs, as recorded)', { dam: 'beaver', release: 9706, spill: 9686 }, 'release'],
  ['Norfork normal off flow of 205 cfs is not a release alarm', { dam: 'norfork', turbine: 20, release: 205 }, 'off'],
  ['full generation', { gens: [0, 90, 90, 90] }, 'on'],
  ['first partial hour of a start-up is not minimum flow', { gens: [0, 0, 0, 12] }, 'on'],
  ['steady Bull Shoals minimum flow', { dam: 'bull_shoals', gens: [7.5, 7.5, 7.5, 7.5] }, 'minimum'],
  ['steady low generation with the gates open', { dam: 'bull_shoals', gens: [7.5, 7.5, 7.5, 7.5], spill: 8000 }, 'release'],
  ['low generation with no history to compare', { gens: [12] }, 'on'],
  ['scheduled to be running this hour', { schedule: [{ date: day(0), scheduled_mw: at(16) }] }, 'due'],
  ['scheduled later today', { schedule: [{ date: day(0), scheduled_mw: at(19) }] }, 'soon'],
  ['a schedule with holes is not used', { schedule: [{ date: day(0), scheduled_mw: flat(null) }], forecast: [{ date: day(0), p_generate: 0.9, hourly_p: flat(0.9) }] }, 'soon'],
];

for (const [name, opts, want] of SCENARIOS) {
  test(`${name} -> ${want}`, async () => {
    const f = makeFeed(opts);
    assert.equal(gen.genStatus(f), want, 'web app');
    const t = await tv(`?dam=${f.dam.id}`, { [f.dam.id]: f });
    assert.equal(t.cls('status'), 'status ' + want, 'TV page');
    assert.equal(t.text('status'), gen.statusText[want], 'TV wording matches the web app');
    if (want !== 'off') {
      const page = [gen.statusText[want], gen.readingLine(f), t.all()].join(' ');
      assert.doesNotMatch(page, /not generating|likely calm/i);
    }
    if (want === 'unknown' || want === 'delayed') assert.match(gen.readingLine(f), /can't be verified|not reported/);
  });
}

test('a good reading expires on its own as the clock runs, with no new data', async () => {
  const f = makeFeed();
  const t = await tv('?dam=greers_ferry', { greers_ferry: f });
  assert.equal(t.text('status'), 'Not generating');
  try {
    setNow(NOW + 90 * 60e3); // 141 min after the hour ended: normal worst case
    t.minute(); assert.equal(t.text('status'), 'Not generating'); assert.equal(gen.genStatus(f), 'off');
    setNow(NOW + 2 * HR);
    t.minute(); assert.equal(t.text('status'), 'Readings delayed'); assert.equal(gen.genStatus(f), 'delayed');
  } finally { setNow(NOW); }
});

test('the measurement time is shown, not the feed time (audit S-03)', async () => {
  const f = makeFeed();
  assert.equal(gen.readingLine(f), 'Measured 3pm–4pm · ended 51 min ago');
  assert.match((await tv('?dam=greers_ferry', { greers_ferry: f })).text('measured'), /4:00 PM · 51 min ago/);
});

test('next line: nothing known is never "none planned"', () => {
  assert.equal(gen.nextLine(makeFeed({ schedule: [], forecast: [] })), 'Next: No SWPA schedule available · forecast unavailable');
});
test('next line keeps the remaining odds visible (audit S-08)', () => {
  assert.equal(gen.nextLine(makeFeed()), 'Next: None scheduled through tomorrow · forecast chance up to 20% (Fri, Dec 25)');
});
test('next line flags an earlier day with no data', () => {
  const f = makeFeed({ schedule: [], forecast: [{ date: day(2), p_generate: 0.9, hourly_p: flat(0.9), likely_units: at(14).map((v) => (v ? 1 : 0)) }] });
  assert.match(gen.nextLine(f), /2pm–3pm · likely 1 unit · no data for today$/);
});
test('next line does not call scheduled minimum flow "none"', () => {
  assert.match(gen.nextLine(makeFeed({ dam: 'bull_shoals', schedule: [{ date: day(0), scheduled_mw: flat(7) }] })), /Less than half a unit scheduled through today/);
});

test('two-day strip marks unknown hours instead of drawing 48 "off" bars', () => {
  const s = river.twoDayStrip(makeFeed({ schedule: [], forecast: [] }));
  assert.equal((s.match(/no schedule or forecast"/g) || []).length, 48);
  assert.match(s, /No schedule or forecast for today or tomorrow/);
  assert.doesNotMatch(s, /: (off|none)/);
});

test('Now tab with nothing but nulls gives no reassurance', () => {
  const f = makeFeed({ gens: [null, null, null], current: nulls, schedule: [], forecast: [{ date: day(0) }] });
  const h = river.nowTab(f, 'greers_ferry');
  assert.match(h, /No generation readings for the last 48 hours/);
  assert.match(h, /No forecast/);
  assert.doesNotMatch(h, /not generating|likely calm|none planned|No generation in the/i);
});
