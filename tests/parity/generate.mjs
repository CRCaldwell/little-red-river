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
    const st = gen.genStatus(f), c = f.current, lv = gen.levels(f), rel = gen.releaseInfo(f);
    const cells = (d) => gen.dayHours(f, d).map((x) => [x.on, x.low, x.units, x.sched, x.na, x.chance]);
    const outlook = [...river.nowTab(f, f.dam.id).matchAll(/<i class="dot"[^>]*><\/i><span>([^<]*)<\/span>/g)].map((m) => m[1].replaceAll('&amp;', '&'));
    expect = {
      status: st, text: gen.statusText[st], observed: gen.observedText(f), caution: gen.caution(f),
      release: rel.cfs, releaseSub: rel.sub, releaseParts: rel.parts, gen: c.gen_mwh, units: c.units_equiv, lake: lv.lake, vsFull: lv.vs, lakeNote: lv.lakeNote, tailwater: lv.tailwater,
      next: gen.windowSummary(gen.nextGeneration(f)), lowWater: river.lowWater(f, st), today: cells(day(0)), tomorrow: cells(day(1)),
      calm: [0, 1].map((n) => feedCheck.calmHours(f, day(n))), outlook, gaps: [0, 1].map((n) => gen.dayGap(f, day(n))), oldSchedule: gen.oldScheduleNote(f), check: [0, 1].map((n) => gen.scheduleCheck(f, day(n))?.text ?? null),
      strip: [...river.twoDayStrip(f).matchAll(/<p class="unk">([^<]*)<\/p>/g)].map((m) => m[1]),
      missing: missing(f), historyHours: f.hourly.rows.length, historyKnown: f.hourly.rows.filter((r) => r[1] !== null).length,
    };
  }
  cases.push({ name, now: iso(now), id: want.id, damName: want.name, feed: raw, expect });
}
function missing(f) {
  const g = river.genGaps(f.hourly.rows.map((r) => ({ t: Date.parse(r[0]), gen: r[1] })), true);
  return g.length ? river.gapText(g, true) : '';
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
// A run that was scheduled after the newest reading and is already over: nothing has been observed for it yet.
at({ name: 'idle at 4 PM, scheduled 4 to 5 PM, now 5 PM', dam: 'norfork', feed: { schedule: [{ date: day(0), scheduled_mw: flat(0).map((v, h) => (h === 16 ? 41 : 0)) }] } });
at({ name: 'idle at 4 PM, scheduled 3 to 4 PM, now 5 PM', dam: 'norfork', feed: { schedule: [{ date: day(0), scheduled_mw: flat(0).map((v, h) => (h === 15 ? 41 : 0)) }] } });
at({ name: 'scheduled since the reading and again tonight', dam: 'norfork', feed: { schedule: [{ date: day(0), scheduled_mw: flat(0).map((v, h) => (h === 16 || h === 20 ? 41 : 0)) }] } });
{ const f = makeFeed({ dam: 'norfork', hourStart: '2026-12-22T22:00:00-06:00', schedule: [0, 1].map((n) => ({ date: day(n), scheduled_mw: flat(0).map((v, h) => (n === 0 && h === 23 ? 41 : 0)), checked_at: '2026-12-23T05:50:00Z' })) });
  f.generated_at = '2026-12-23T05:50:00Z'; add('scheduled in the last hour before midnight, now 12:20 AM', f, { now: Date.parse('2026-12-23T00:20:00-06:00'), want: river_.norfork }); }
at({ name: 'scheduled since the reading, schedule last checked at 11 AM', dam: 'norfork', feed: { schedule: [{ date: day(0), scheduled_mw: flat(0).map((v, h) => (h === 16 ? 41 : 0)), checked_at: '2026-12-22T11:00:00-06:00' }] } });
// The same on the two nights when the clock skips or repeats an hour.
for (const [name, date, hourStart, run, now] of [
  ['1 to 2 AM run on the night the clock skips an hour, now 3:20 AM', '2027-03-14', '2027-03-14T00:00:00-06:00', 1, '2027-03-14T03:20:00-05:00'],
  ['midnight run already read on the night the clock repeats an hour, now 1:20 AM again', '2027-11-07', '2027-11-07T00:00:00-05:00', 0, '2027-11-07T01:20:00-06:00'],
]) {
  const made = iso(Date.parse(now) - 600e3), f = makeFeed({ dam: 'norfork', hourStart, schedule: [{ date, scheduled_mw: flat(0).map((v, h) => (h === run ? 41 : 0)), checked_at: made }], forecast: [] });
  f.generated_at = made; add(name, f, { now: Date.parse(now), want: river_.norfork });
}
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
// Bars from an old forecast beside a "Next" line that comes from the schedule.
for (const h of [0, 4, 26]) add(`scheduled today, only a forecast for tomorrow, ${h} hours old`, makeFeed({ schedule: [{ date: day(0), scheduled_mw: flat(48), checked_at: iso(NOW + h * HOUR - 600e3) }], forecast: [{ date: day(1), p_generate: 0.9, hourly_p: flat(0.9), likely_units: flat(1) }] }), { now: NOW + h * HOUR });
for (const h of [0, 4]) add(`odds only for a later day, ${h} hours old`, makeFeed({ schedule: [], forecast: [{ date: day(2), p_generate: 0.4, hourly_p: flat(0.3), likely_units: flat(0) }] }), { now: NOW + h * HOUR });
// A run that is still on at midnight: where it ends, and whether anyone has said so.
{ const mw = (on, v = 41) => flat(0).map((_, h) => (on(h) ? v : 0)), evening = mw((h) => h >= 17), late = mw((h) => h >= 20), morning = mw((h) => h < 3);
  const plan = (name, days, forecast = []) => at({ name: `past midnight: ${name}`, dam: 'norfork', feed: { forecast, schedule: days.map((d, n) => ({ date: day(n), scheduled_mw: d })) } });
  plan('until 3 AM', [evening, morning]);
  plan('stops at midnight', [evening, flat(0)]);
  plan('next day not posted', [evening]);
  plan('all of the next day', [evening, flat(41)]);
  plan('into the day after', [evening, flat(41), morning]);
  plan('more units after midnight', [evening, mw((h) => h < 3, 82)]);
  plan('starts tonight', [late, morning]);
  plan('starts tonight, next day not posted', [late]);
  plan('forecast only', [], [0, 1].map((n) => ({ date: day(n), p_generate: 0.8, hourly_p: flat(0.1), likely_units: (n ? morning : late).map((v) => (v ? 1 : 0)) }))); }
add('a missing hour in the schedule', makeFeed({ schedule: [{ date: day(0), scheduled_mw: flat(0).map((v, h) => (h === 19 ? null : v)) }, { date: day(1), scheduled_mw: flat(0).map((v, h) => (h === 12 ? 48 : h === 3 ? null : v)) }] }));
add('a schedule of 23 hours', makeFeed({ schedule: [{ date: day(0), scheduled_mw: Array(23).fill(0) }], forecast: [] }));
add('scheduled under half a unit', makeFeed({ schedule: [0, 1, 2, 3, 4, 5, 6].map((n) => ({ date: day(n), scheduled_mw: flat(n === 2 ? 10 : 0) })) }));
add('odds only', { ...makeFeed({ schedule: [] }), forecast: [0, 1, 2].map((n) => ({ date: day(n), p_generate: 0.9, expected_mwh: 120, hourly_p: flat(0.4) })) });
add('likely units, two stretches', makeFeed({ schedule: [], forecast: [0, 1, 2, 3, 4, 5, 6].map((n) => ({ date: day(n), p_generate: 0.7, hourly_p: flat(0.05), likely_units: flat(0).map((v, h) => (n === 1 && [6, 7, 16, 17, 18].includes(h) ? (h > 15 ? 2 : 1) : 0)) })) }));
add('odds outside 0 to 1, bad date', makeFeed({ schedule: [{ date: 'soon', scheduled_mw: flat(0) }], forecast: [{ date: day(0), p_generate: 7, hourly_p: flat(-1), likely_units: flat(null) }] }));
{ const f = makeFeed({ gens: [0, 0, 0, 0, 0, 0] }); f.hourly.rows.splice(20, 3); f.hourly.rows.push('junk', null, ['not a time', 1]); add('missing and broken history rows', f); }
{ const f = makeFeed(); f.flies = 'none'; f.fly_report = [1]; f.forecast[0].gen_window = 'late'; add('damaged optional parts keep the readings', f); }
// S-07 and B3-WEB-01: when SWPA's schedule was last checked
const YESTERDAY = '2026-12-21T17:00:00-06:00';
const sixPm = (times) => makeFeed({ schedule: [0, 1].map((n) => ({ date: day(n), scheduled_mw: flat(0).map((v, h) => (n === 0 && h === 18 ? 48 : 0)), ...times })) });
add('schedule last checked yesterday', sixPm({ fetched_at: YESTERDAY, checked_at: YESTERDAY }));
add('old schedule, rechecked now', sixPm({ fetched_at: YESTERDAY, checked_at: '2026-12-22T16:50:00-06:00' }));
add('older feed, schedule first seen two hours ago', sixPm({ checked_at: undefined, fetched_at: '2026-12-22T15:00:00-06:00' }));
add('older feed, schedule first seen yesterday', sixPm({ checked_at: undefined, fetched_at: YESTERDAY }));
add('schedule never checked', sixPm({ checked_at: undefined }));
add('schedule check later than the feed', sixPm({ fetched_at: YESTERDAY, checked_at: '2026-12-22T17:30:00-06:00' }));
{ const f = sixPm({ checked_at: '2026-12-22T17:30:00-06:00' }); f.generated_at = '2026-12-22T17:30:00-06:00'; add('schedule check in the future of this device', f); }
{ const f = sixPm({ checked_at: '2026-12-22T17:30:00-06:00', fetched_at: YESTERDAY }); delete f.generated_at; add('schedule check in the future, feed has no time', f); }
add('unverified day of zeros', makeFeed({ schedule: [0, 1].map((n) => ({ date: day(n), scheduled_mw: flat(0), checked_at: YESTERDAY })) }));
add('only tomorrow unverified', makeFeed({ schedule: [{ date: day(0), scheduled_mw: flat(0) }, { date: day(1), scheduled_mw: flat(0).map((v, h) => (h === 6 ? 96 : 0)), checked_at: YESTERDAY }] }));
add('schedule verified at noon, page open', sixPm({ checked_at: '2026-12-22T14:00:00-06:00' }), { now: NOW + 60e3 });
// S-08 and B3-WEB-02: the forecast is never "off", and the daily and hourly odds are never mixed
const ahead = (o) => [0, 1, 2, 3, 4, 5, 6].map((n) => ({ date: day(n), p_generate: 0.2, hourly_p: flat(0.1), ...o }));
const todayOnly = [{ date: day(0), scheduled_mw: flat(0) }];
add('20% for the day, 40% in one hour', makeFeed({ schedule: todayOnly, forecast: ahead({ hourly_p: flat(0.1).map((v, h) => (h === 9 ? 0.4 : v)) }) }));
add('20% for the day, no hour likelier', makeFeed({ schedule: todayOnly, forecast: ahead({}) }));
add('hourly odds only', makeFeed({ schedule: [], forecast: ahead({ p_generate: null, hourly_p: flat(0.4) }) }));
add('odds under one percent', makeFeed({ schedule: todayOnly, forecast: ahead({ p_generate: 0.003, hourly_p: flat(0.001) }) }));
add('some hourly odds missing', makeFeed({ schedule: todayOnly, forecast: ahead({ hourly_p: flat(0.1).map((v, h) => (h === 9 ? null : v)) }) }));
add('no hour predicted, day likely', makeFeed({ schedule: todayOnly, forecast: ahead({ p_generate: 0.83, hourly_p: flat(0.45), likely_units: flat(0) }) }));
add('schedule for today, no forecast', makeFeed({ schedule: todayOnly, forecast: [] }));
add('whole week scheduled at zero', makeFeed({ schedule: [0, 1, 2, 3, 4, 5, 6].map((n) => ({ date: day(n), scheduled_mw: flat(0) })) }));
add('our forecast names a run later today', makeFeed({ schedule: [], forecast: ahead({ p_generate: 0.8, likely_units: flat(0).map((v, h) => (h === 19 ? 1 : 0)) }) }));
// S-05: a total in the history that only repeats the turbine flow
const last = (...rows) => { const f = makeFeed({ dam: 'norfork', gens: [36, 36, 36], turbine: 2900, spill: null, release: null }), t = f.hourly.rows.at(-2)[0]; f.hourly.rows.splice(-2, 1, ...rows.map((r) => [t, ...r])); return f; };
add('history total that is only the turbines', last([36, 2903, null, 2903, 552, 370]), { want: river_.norfork });
add('the same total split over two rows of one hour', last([36, 2903, null, null, 552, 370], [36, null, null, 2903, 552, 370]), { want: river_.norfork });
// S-04: lake and tailwater levels that are too old, and a time without a time zone
const blank = (col, n) => { const f = makeFeed(); f.hourly.rows.slice(-n).forEach((r) => { r[col] = null; }); return f; };
add('tailwater last known 3 hours before the reading', blank(6, 3));
add('tailwater last known 4 hours before the reading', blank(6, 4));
add('lake last known 24 hours before the reading', blank(5, 24));
add('lake last known 25 hours before the reading', blank(5, 25));
add('levels last known two hours apart', (() => { const f = blank(6, 1); f.hourly.rows.slice(-2).forEach((r) => { r[5] = null; }); return f; })());
// Each level against the clock, on its own: the reading is from 3 PM (the hour ending 4 PM) and the clock says 5 PM.
{ const f = blank(6, 3); f.hourly.rows.slice(-24).forEach((r) => { r[5] = null; }); add('5 PM: reading from 3 PM, tailwater from noon, lake from yesterday 3 PM', f); }
add('tailwater measured at 2 PM', blank(6, 1));
add('tailwater measured at 1 PM', blank(6, 2));
add('lake measured at 1 PM', blank(5, 2));
add('lake measured yesterday at 5 PM', blank(5, 22));
add('lake measured yesterday at 4 PM', blank(5, 23));
add('levels at 6 PM, three hours old', makeFeed(), { now: NOW + 60 * 60e3 });
add('levels at 6:01 PM', makeFeed(), { now: NOW + 61 * 60e3 });
add('generation reading a day old, levels current', (() => { const f = makeFeed({ hourStart: '2026-12-22T15:00:00-06:00' }); f.current.hour_start = '2026-12-21T15:00:00-06:00'; return f; })());
add('the feed dates its own levels', cur({ lake_at: '2026-12-21T18:00:00-06:00', tailwater_at: '2026-12-22T12:00:00-06:00' }));
add('levels from this device\'s future', makeFeed(), { now: NOW - 130 * 60e3 });
add('levels that nothing dates', { ...makeFeed(), hourly: undefined });
add('generation time unknown, levels known', cur({ hour_start: null }));
add('reading time without a time zone', cur({ hour_start: '2026-12-22T15:00:00' }));
// The forecast's own age: by when the feed was made, whatever the readings say.
const madeAt = (t, o) => { const f = makeFeed(o); if (t) f.generated_at = t; else delete f.generated_at; return f; };
const noSchedule = { schedule: [], forecast: ahead({ p_generate: 0.8, likely_units: flat(0).map((v, h) => (h === 19 ? 1 : 0)) }) };
add('forecast made 4 hours ago', madeAt('2026-12-22T19:00:00Z', noSchedule));
add('forecast made 24 hours ago', madeAt('2026-12-21T23:00:00Z', noSchedule));
add('forecast made 25 hours ago', madeAt('2026-12-21T22:00:00Z', noSchedule));
add('forecast that nothing dates', madeAt(null, noSchedule));
// S-02: another river's file
add('wrong river', makeFeed({ dam: 'bull_shoals' }));
{ const f = makeFeed(); f.dam.name = 'Bull Shoals'; add('right id, wrong name', f); }
{ const f = makeFeed(); f.dam.river = 'White River'; add('right id and name, wrong river', f); }
{ const f = makeFeed(); delete f.dam.river; add('no river name', f); }
add('no dam block', {});
add('empty JSON', 'null');

const header = 'Simulated TEST data, never published. Written by tests/parity/generate.mjs from the web app\'s own rules; do not edit by hand.';
process.stdout.write(`{"about":${JSON.stringify(header)},"cases":[\n${cases.map((c) => JSON.stringify(c)).join(',\n')}\n]}\n`);
