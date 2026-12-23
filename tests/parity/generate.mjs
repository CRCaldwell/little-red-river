// Writes the shared test cases (M-01): one simulated feed after another, with what the web app concludes from it.
// The Android and Apple tests must reach exactly the same conclusions. Run it whenever the web's rules change:
//   node tests/parity/generate.mjs [folder of a checkout that has docs/app and tests/web] > cases.json
import { pathToFileURL } from 'node:url';
import path from 'node:path';
import { mock } from 'node:test';

const root = pathToFileURL(path.resolve(process.argv[2] ?? '.') + '/');
const { gen, river, makeFeed, day, flat, NOW } = await import(new URL('tests/web/helpers.mjs', root));
const { feedCheck } = globalThis;
const HOUR = 3600e3, iso = (t) => new Date(t).toISOString().replace('.000Z', 'Z');
const cases = [];

function add(name, feed, { now = NOW, want = { id: 'greers_ferry', name: 'Greers Ferry', river: 'Little Red River' } } = {}) {
  mock.timers.setTime(now);
  const raw = typeof feed === 'string' ? feed : JSON.stringify(feed);
  const f = gen.checkFeed(JSON.parse(raw), want);
  let expect = null; // null = the file must be refused
  if (f) {
    const st = gen.genStatus(f), c = f.current, rel = gen.releaseInfo(f);
    const cells = (d) => gen.dayHours(f, d).map((x) => [x.on, x.low, x.units, x.sched, x.na, x.chance]);
    const outlook = [...river.nowTab(f, f.dam.id).matchAll(/<i class="dot"[^>]*><\/i><span>([^<]*)<\/span>/g)].map((m) => m[1].replaceAll('&amp;', '&'));
    expect = {
      status: st, text: gen.statusText[st], observed: gen.observedText(f), caution: gen.caution(f),
      release: rel.cfs, releaseSub: rel.sub, releaseParts: rel.parts, gen: c.gen_mwh, units: c.units_equiv, lake: c.lake_ft, tailwater: c.tailwater_ft,
      next: gen.windowSummary(gen.nextGeneration(f)), lowWater: river.lowWater(f, st), today: cells(day(0)), tomorrow: cells(day(1)),
      calm: [0, 1].map((n) => feedCheck.calmHours(f, day(n))), outlook, historyHours: f.hourly.rows.length, historyKnown: f.hourly.rows.filter((r) => r[1] !== null).length,
    };
  }
  cases.push({ name, now: iso(now), id: want.id, damName: want.name, feed: raw, expect });
}
const river_ = { norfork: { id: 'norfork', name: 'Norfork', river: 'North Fork River' }, beaver: { id: 'beaver', name: 'Beaver', river: 'White River (Beaver tailwater)' }, bull_shoals: { id: 'bull_shoals', name: 'Bull Shoals', river: 'White River' } };
const at = (o, extra) => add(o.name, makeFeed({ dam: o.dam, ...o.feed }), { want: river_[o.dam], ...extra });
const cur = (c, o = {}) => { const f = makeFeed(o); f.current = { ...f.current, ...c }; return f; };
const NOON = '2026-12-22T11:00:00-06:00';

// S-03: age
add('fresh zero', makeFeed());
add('fresh, generating', makeFeed({ gens: [0, 48, 96] }));
for (const min of [120, 121, 300, 20 * 60, 72 * 60]) add(`zero reading, page open ${min} min`, makeFeed(), { now: NOW + min * 60e3 });
add('one second past three hours', makeFeed(), { now: NOW + 120 * 60e3 + 1000 });
add('stale zero', makeFeed({ hourStart: NOON }));
add('stale, was generating', makeFeed({ hourStart: NOON, gens: [96, 96, 96] }));
add('reading from the future', makeFeed({ hourStart: '2026-12-22T17:00:00-06:00' }));
add('phone clock ten minutes slow', makeFeed(), { now: NOW - 70 * 60e3 });
{ const f = makeFeed({ hourStart: '2026-11-01T01:00:00-06:00' }); f.generated_at = '2026-11-01T09:00:00Z'; add('repeated hour in the fall clock change', f, { now: Date.parse('2026-11-01T09:00:00Z') }); }
{ const f = makeFeed({ hourStart: '2027-03-14T01:00:00-06:00' }); f.generated_at = '2027-03-14T09:00:00Z'; add('skipped hour in the spring clock change', f, { now: Date.parse('2027-03-14T09:00:00Z') }); }
// S-05: release
for (const spill of [null, 0, 2000]) add(`turbine 20, spillway ${spill}, no total`, makeFeed({ spill, release: null }));
add('old feed: turbine flow passed off as the total', makeFeed({ spill: null, release: 20 }));
add('reported total without spillway', cur({ release_cfs: 205, release_source: 'reported' }, { spill: null }));
{ const f = makeFeed({ dam: 'norfork', gens: [0, 5, 39], turbine: 726, spill: null, release: null }); f.hourly.rows.at(-2)[4] = 479; add('newest total missing, last total known', f, { want: river_.norfork }); }
{ const f = makeFeed({ dam: 'norfork', gens: [36, 36, 36], turbine: 2900, spill: null, release: null }); f.hourly.rows.at(-2).splice(2, 3, 2903, 0, 823); add('last total contradicted by its parts, both known', f, { want: river_.norfork }); }
{ const f = makeFeed({ dam: 'norfork', gens: [36, 36, 36], turbine: 2900, spill: null, release: null }); f.hourly.rows.at(-2).splice(2, 3, 2903, null, 823); add('last total contradicted by its turbines', f, { want: river_.norfork }); }
at({ name: 'real Norfork reading, 12/18 6 AM', dam: 'norfork', feed: { gens: [0, 36.6], turbine: 2903, spill: 0, release: 823 } });
// S-06: generation is not the same as water
for (const [turbine, spill, release] of [[0, 10000, 10000], [null, 10000, null], [20, 10000, 20], [null, 10000, 20], [20, null, null]])
  add(`no generation: turbine ${turbine}, spillway ${spill}, total ${release}`, makeFeed({ dam: 'beaver', spill, release, current: { turbine_cfs: turbine, release_source: release === null ? null : 'reported' } }), { want: river_.beaver });
at({ name: 'low output, steady', dam: 'norfork', feed: { gens: [8, 8, 8, 8] } });
at({ name: 'low output, start of a scheduled run', dam: 'norfork', feed: { gens: [0, 5], turbine: 299, schedule: [{ date: day(0), scheduled_mw: flat(0).map((v, h) => (h > 15 && h < 20 ? 41 : 0)) }] } });
at({ name: 'idle, scheduled to be running now', dam: 'norfork', feed: { schedule: [{ date: day(0), scheduled_mw: flat(0).map((v, h) => (h === 17 ? 41 : 0)) }] } });
at({ name: 'idle, scheduled later today', dam: 'bull_shoals', feed: { schedule: [{ date: day(0), scheduled_mw: flat(0).map((v, h) => (h > 18 && h < 22 ? 129 : 0)) }] } });
// S-01: missing, malformed and impossible values
const NULLS = { hour_start: null, gen_mwh: null, units_equiv: null, turbine_cfs: null, spill_cfs: null, release_cfs: null, lake_ft: null, tailwater_ft: null };
add('every reading null', { ...cur(NULLS), schedule: null, forecast: null });
add('sections missing', { generated_at: '2026-12-22T22:50:00Z', dam: makeFeed().dam });
add('no schedule or forecast', { ...makeFeed(), schedule: [], forecast: [] });
add('generation null, units zero', cur({ gen_mwh: null, units_equiv: 0 }));
add('zero MWh against 1.5 units', cur({ gen_mwh: 0, units_equiv: 1.5 }));
add('bad types', cur({ hour_start: 'bad', gen_mwh: '0', units_equiv: false, release_cfs: '', lake_ft: 'low' }));
add('negative numbers', cur({ gen_mwh: -4, units_equiv: -1, release_cfs: -20, lake_ft: -1 }));
add('no unit size', { ...makeFeed({ gens: [0, 20], schedule: [{ date: day(0), scheduled_mw: flat(12) }] }), dam: { ...makeFeed().dam, unit_mw: null, units: null } });
add('a missing hour in the schedule', makeFeed({ schedule: [{ date: day(0), scheduled_mw: flat(0).map((v, h) => (h === 19 ? null : v)) }, { date: day(1), scheduled_mw: flat(0).map((v, h) => (h === 12 ? 48 : h === 3 ? null : v)) }] }));
add('a schedule of 23 hours', makeFeed({ schedule: [{ date: day(0), scheduled_mw: Array(23).fill(0) }], forecast: [] }));
add('scheduled under half a unit', makeFeed({ schedule: [0, 1, 2, 3, 4, 5, 6].map((n) => ({ date: day(n), scheduled_mw: flat(n === 2 ? 10 : 0) })) }));
add('odds only', { ...makeFeed({ schedule: [] }), forecast: [0, 1, 2].map((n) => ({ date: day(n), p_generate: 0.9, expected_mwh: 120, hourly_p: flat(0.4) })) });
add('likely units, two stretches', makeFeed({ schedule: [], forecast: [0, 1, 2, 3, 4, 5, 6].map((n) => ({ date: day(n), p_generate: 0.7, hourly_p: flat(0.05), likely_units: flat(0).map((v, h) => (n === 1 && [6, 7, 16, 17, 18].includes(h) ? (h > 15 ? 2 : 1) : 0)) })) }));
add('odds outside 0 to 1, bad date', makeFeed({ schedule: [{ date: 'soon', scheduled_mw: flat(0) }], forecast: [{ date: day(0), p_generate: 7, hourly_p: flat(-1), likely_units: flat(null) }] }));
{ const f = makeFeed({ gens: [0, 0, 0, 0, 0, 0] }); f.hourly.rows.splice(20, 3); f.hourly.rows.push('junk', null, ['not a time', 1]); add('missing and broken history rows', f); }
{ const f = makeFeed(); f.flies = 'none'; f.fly_report = [1]; f.forecast[0].gen_window = 'late'; add('damaged optional parts keep the readings', f); }
// S-02: another river's file
add('wrong river', makeFeed({ dam: 'bull_shoals' }));
{ const f = makeFeed(); f.dam.name = 'Bull Shoals'; add('right id, wrong name', f); }
{ const f = makeFeed(); f.dam.river = 'White River'; add('right id and name, wrong river', f); }
{ const f = makeFeed(); delete f.dam.river; add('no river name', f); }
add('no dam block', {});
add('empty JSON', 'null');

const header = 'Simulated TEST data, never published. Written by tests/parity/generate.mjs from the web app\'s own rules; do not edit by hand.';
process.stdout.write(`{"about":${JSON.stringify(header)},"cases":[\n${cases.map((c) => JSON.stringify(c)).join(',\n')}\n]}\n`);
