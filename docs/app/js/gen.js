// Generation logic, ported from the Apple apps (NextGeneration.swift, RiverMap.swift genStatus).
import './check.js';
import { central, addDays, dayLabel, hourLabel, TZ } from './util.js';

export const { num, checkFeed, dayHours, calmHours, known, sum } = globalThis.feedCheck;

function firstRun(cells, start) {
  const s = cells.findIndex((c, i) => i >= start && c.on);
  if (s < 0) return null;
  let e = s;
  while (e + 1 < cells.length && cells[e + 1].on && cells[e + 1].sched === cells[s].sched) e++;
  return [s, e];
}

/** Next stretch of generation: SWPA's schedule when posted, otherwise our forecast.
 *  `noData` = days ahead nobody has told us about; `partial` = days with some hours missing;
 *  `open` = days without a complete, verified schedule: {date, why, odds}. A forecast never closes such a day. */
export function nextGeneration(raw, threshold = 0.5) {
  const f = checkFeed(raw);
  const now = central();
  const noData = [], partial = [], open = [];
  let low = null; // first day with only low output scheduled
  let ran = false; // today's schedule had generation in the hours already gone, so nothing ahead means "no more"
  for (let off = 0; off < 7; off++) {
    const date = addDays(now.date, off);
    const first = off === 0 ? now.hour : 0;
    const cells = dayHours(f, date, threshold);
    const ahead = cells.slice(first);
    if (off === 0) ran = cells.slice(0, first).some((c) => c.on && c.sched);
    if (ahead.every((c) => c.na) && !dayOdds(f, date, first)) noData.push(date);
    else if (ahead.some((c) => c.na)) partial.push(date);
    if (!low && ahead.some((c) => c.low)) low = date;
    const w = firstRun(cells, first);
    if (w) {
      const run = cells.slice(w[0], w[1] + 1);
      const ps = run.map((c) => c.p).filter(num), later = pastMidnight(f, off, w[1], run[0], threshold);
      return { date, start: w[0], end: w[1], ...later, scheduled: run[0].sched, old: run[0].old || later.old, from: delayedFrom(f), units: Math.max(...run.map((c) => c.units ?? 0)) || null,
               p: !run[0].sched && ps.length ? Math.max(...ps) : null, noData, partial, open };
    }
    if (ahead.some((c) => !c.sched || c.old)) open.push({ date, why: scheduleGap(ahead), odds: dayOdds(f, date, first) });
  }
  return { none: true, ran, low, noData, partial, open };
}
/** Where a run that is still on at midnight ends. `last` = the day and the hour (1-24) it stops, or null when it stops the same day.
 *  `more` = the schedule itself stops there, so nobody has said whether the water does. `most` = the most units after midnight. */
function pastMidnight(f, off, end, first, threshold) {
  const out = { last: null, more: false, most: 0, old: false };
  if (end !== 23) return out;
  for (let n = off + 1; ; n++) {
    const date = addDays(central().date, n), cells = dayHours(f, date, threshold);
    let h = 0;
    while (h < 24 && cells[h].on && cells[h].sched === first.sched) { out.most = Math.max(out.most, cells[h].units ?? 0); out.old ||= cells[h].old; h++; }
    if (h) out.last = { date, hour: h };
    if (h < 24) { out.more = first.sched && !cells[h].sched; return out; }
  }
}
const scheduleGap = (cells) => (cells.every((c) => !c.sched) ? 'schedule unavailable' : cells.some((c) => c.old) ? 'schedule not verified' : 'schedule incomplete');

/** Our forecast's chance of generation for a day: `p` = its daily figure, `top` = the highest of its hourly figures. They
 *  come from separate models and are never mixed: the hourly one is always named as such. Today's daily figure includes
 *  hours already gone, so today only the hours left count. */
function dayOdds(f, date, first = 0) {
  const fc = globalThis.feedCheck.outlook(f, Date.now()).find((d) => d.date === date);
  const ps = (fc?.hourly_p ?? []).slice(first).filter(num);
  const day = date === central().date ? null : fc?.p_generate ?? null;
  if (day === null && !ps.length) return null;
  return { p: day, top: ps.length ? Math.max(...ps) : null, part: ps.length > 0 && ps.length < 24 - first, from: delayedFrom(f) };
}
/** When a forecast more than 3 hours old was made ("noon"), or ''. It stands beside every figure and time taken from that forecast. */
const delayedFrom = (f) => { const a = forecastAge(f.generated_at); return a.text ? clock(a.made) : ''; };
const odds100 = (p) => (p > 0 && p < 0.005 ? 'under 1%' : `${Math.round(p * 100)}%`);
/** " (highest hour 83%)" when one hour is likelier than the figure for the whole day, which would otherwise hide it. */
export const topHour = (p, top) => (top !== null && Math.round(top * 100) > Math.round(p * 100) ? `highest hour ${odds100(top)}` : '');
/** The headline of a forecast day on which no single hour is expected to run. It always keeps the chance: the units and the
 *  chance come from separate models, so "no hours" alone could deny a real one. */
export function noHours(d) {
  const ps = d.hourly_p.filter(num), top = ps.length ? Math.max(...ps) : null, p = d.p_generate, high = p == null ? '' : topHour(p, top);
  return 'No particular hours predicted' + (p != null ? `. Chance of generation: ${odds100(p)}${high && ` (${high})`}` : top !== null ? `. Highest hourly chance: ${odds100(top)}` : '');
}
function oddsText(o) {
  if (o === null) return 'forecast unavailable';
  const high = o.p === null ? '' : topHour(o.p, o.top);
  return (o.p === null ? `highest hourly forecast probability ${odds100(o.top)}` : `forecast generation probability ${odds100(o.p)}${high && ` (${high})`}`) + (o.part ? ' (hourly forecast incomplete)' : '') + (o.from ? ` (delayed forecast from ${o.from})` : '');
}

/** "Tomorrow: schedule unavailable; forecast generation probability 20%", or '' when that day has a complete, verified schedule. */
export function dayGap(raw, date) {
  const f = checkFeed(raw), now = central(), first = date === now.date ? now.hour : 0;
  const ahead = dayHours(f, date).slice(first);
  return ahead.some((c) => !c.sched || c.old) ? `${dayLabel(date)}: ${scheduleGap(ahead)}; ${oddsText(dayOdds(f, date, first))}` : '';
}

/** When SWPA's schedule for a day was last checked: {old, text}, or null when no schedule is posted for that day. */
export function scheduleCheck(raw, date) {
  const d = checkFeed(raw).schedule.find((x) => x.date === date);
  if (!d || !known(d.scheduled_mw)) return null;
  const { verified, OLD_SCHEDULE } = globalThis.feedCheck, at = d.checked === null ? 'unknown' : clock(d.checked);
  return verified(d, Date.now()) ? { old: false, text: `Checked with SWPA: ${at}` } : { old: true, text: `${OLD_SCHEDULE}. Last verified: ${at}.` };
}

/** The warning for today's and tomorrow's schedule when SWPA could not be rechecked, or ''. */
export function oldScheduleNote(raw) {
  const t = central().date, old = [t, addDays(t, 1)].map((d) => [d, scheduleCheck(raw, d)]).filter(([, c]) => c?.old);
  if (!old.length) return '';
  return old.length === 2 && old[0][1].text === old[1][1].text ? old[0][1].text : old.map(([d, c]) => `${dayLabel(d)}: ${c.text}`).join(' ');
}

/** Clock hours as separate stretches: [6,7,16,17] is "6am–8am, 4pm–6pm". The gaps are never swallowed. */
export function stretches(hrs) {
  const runs = [];
  if (hrs.length === 24) return 'all day'; // "12am–12am" reads like no time at all
  for (const h of hrs) { const last = runs[runs.length - 1]; if (last && last[1] === h) last[1] = h + 1; else runs.push([h, h + 1]); }
  return runs.map(([a, b]) => `${hourLabel(a)}–${hourLabel(b)}`).join(', ');
}

/** Text for nextGeneration(). "No generation scheduled" only covers days with a complete, verified SWPA schedule. */
export function windowSummary(w) {
  const days = (a) => a.map((d) => dayLabel(d)).join(', ');
  if (w.none) {
    if (w.noData.length === 7) return 'Schedule unavailable · forecast unavailable';
    const none = (d) => (w.low && w.low <= d ? `Only low output (under half a unit) ${w.ran ? 'still ' : ''}scheduled` : `No ${w.ran ? 'more ' : ''}generation scheduled`);
    const [gap] = w.open, today = central().date;
    if (!gap) return `${none(addDays(today, 6))} in the next 7 days`;
    const last = addDays(gap.date, -1), chance = (d) => d.odds?.p ?? 0, top = w.open.reduce((a, d) => (chance(d) > chance(a) ? d : a));
    const mid = (d) => dayLabel(d).replace(/^To/, 'to'); // "today", "tomorrow" inside a sentence
    return (gap.date === today ? '' : `${none(last)} ${last === today ? 'today' : `through ${mid(last)}`}. `)
      + `${dayLabel(gap.date)}: ${gap.why}; ${oddsText(gap.odds)}`
      + (top !== gap && chance(top) >= 0.2 ? `. Highest day: ${Math.round(chance(top) * 100)}% ${mid(top.date)}${top.odds.from && !gap.odds ? ` (delayed forecast from ${top.odds.from})` : ''}` : '')
      + (w.low && w.low >= gap.date ? `. Low output scheduled ${mid(w.low)}` : '');
  }
  const now = central();
  const running = w.scheduled && w.date === now.date && w.start <= now.hour;
  // "3am", "tomorrow 3am", "Sat, Dec 26 12am": a run can go on past midnight. A full day ends at 12am of the next one.
  const to = w.last && (w.last.hour === 24 ? { date: addDays(w.last.date, 1), hour: 0 } : w.last);
  const stop = to ? `${dayLabel(to.date).replace(/^To/, 'to')} ${hourLabel(to.hour)}` : hourLabel(w.end + 1);
  const base = running ? `Scheduled until ${w.more ? 'at least ' : ''}${stop}` : `${dayLabel(w.date)} ${hourLabel(w.start)}–${stop}${w.more ? ' or later' : ''}`;
  const units = Math.max(w.units ?? 0, w.most ?? 0), u = w.units ? `${units > w.units ? 'up to ' : ''}${units} unit${units === 1 ? '' : 's'}` : '';
  const gap = (w.noData.length ? ` · no data for ${days(w.noData)}` : '') + (w.partial.length ? ` · some hours missing for ${days(w.partial)}` : '');
  if (w.scheduled) {
    const unsure = w.open.map((d) => d.date).filter((d) => !w.noData.includes(d) && !w.partial.includes(d));
    return `${base}${u ? ' · ' + u : ''}${w.old ? ' · schedule not verified' : unsure.length ? ` · no confirmed schedule for ${days(unsure)}` : ''}${gap}`;
  }
  return `${base}${w.units ? ` · likely ${u}` : w.p != null ? ` (${Math.round(w.p * 100)}%)` : ''} · no confirmed schedule${w.from ? ` · delayed forecast from ${w.from}` : ''}${gap}`;
}

/** The shared status (see check.js). A feed that failed its checks is unknown. */
export function genStatus(raw) {
  const f = checkFeed(raw), now = central();
  return f ? globalThis.feedCheck.status(f, Date.now(), now.date, now.hour) : 'unknown';
}
export const { statusText, SAFETY } = globalThis.feedCheck;
export const UNKNOWN_NOTE = 'Current water conditions cannot be verified.';
export const statusShort = { off: 'None observed', low: 'Low output', soon: 'Later today', on: 'Generating', unknown: 'Unknown or delayed' };
export const statusIcon = { off: 'gauge', low: 'bolt', release: 'waves', due: 'clockFill', ran: 'clockFill', soon: 'clockFill', on: 'bolt', delayed: 'alert', unknown: 'alert' };

/** "4:00 PM", "noon", or "Dec 21, 4:00 PM" when it wasn't today. */
export function clock(ms) {
  const d = new Date(ms), at = d.toLocaleTimeString('en-US', { timeZone: TZ, hour: 'numeric', minute: '2-digit' });
  const t = at === '12:00 PM' ? 'noon' : at === '12:00 AM' ? 'midnight' : at;
  return central(d).date === central().date ? t : `${d.toLocaleDateString('en-US', { timeZone: TZ, month: 'short', day: 'numeric' })}, ${t}`;
}
const spell = (min) => { const h = Math.floor(min / 60); return h < 48 ? `${h} hours ago` : `${Math.floor(h / 24)} days ago`; };

/** When the readings were measured. This is never the time the feed was published. '' when there is no reading. */
export function observedText(raw) {
  const o = globalThis.feedCheck.observed(checkFeed(raw), Date.now());
  if (!o) return '';
  return o.late ? `Data delayed · observed at ${clock(o.end)} (${spell(o.min)})` : `Observed: ${clock(o.end)} · ${o.min} min ago`;
}

/** When a USGS gauge reading (seconds) was measured, and whether it is too old to stand for the water now. */
export function gaugeSeen(sec) {
  const late = globalThis.feedCheck.gaugeLate(sec * 1000, Date.now());
  return { late, text: `${late ? 'Data delayed · measured' : 'Measured'} ${clock(sec * 1000)}` };
}

/** For gauge values shown together, given as [name, seconds]: one line when all were measured at the same time, else one for each,
    so that a fresh value never hides that another is old, nor the other way round. */
export function gaugesSeen(values) {
  const all = values.map(([name, sec]) => ({ name, ...gaugeSeen(sec) }));
  if (new Set(all.map((x) => x.text)).size < 2) return all.slice(0, 1).map(({ late, text }) => ({ late, text }));
  return all.map(({ name, late, text }) => ({ late, text: `${name}: ${text[0].toLowerCase()}${text.slice(1)}` }));
}

/** How old a forecast is, in words: '' while it is fresh, and when it is `gone` and not shown any more (check.js `forecastAge`). */
export function forecastAge(made) {
  const a = globalThis.feedCheck.forecastAge(made, Date.now());
  return { gone: a.gone, late: a.late, made: a.made, text: a.late && !a.gone ? `Data delayed · forecast from ${clock(a.made)}` : '' };
}
export const forecastNote = (made) => { const t = forecastAge(made).text; return t ? `<p class="unk">${t}</p>` : ''; };
/** The days of our generation forecast, the Corps' or the rain forecast that are not over, as long as the file they came in may still be used. */
export const daysAhead = (f, list) => (forecastAge(f.generated_at).gone ? [] : (list || []).filter((d) => d.date >= central().date));

/** The lake and tailwater level as far as they may be shown now (check.js `levels`), with `lakeNote` = when a late lake level was measured. */
export function levels(raw) {
  const l = globalThis.feedCheck.levels(checkFeed(raw), Date.now());
  return { ...l, lakeNote: l.lakeLate ? gaugeSeen(l.lakeAt / 1000).text : '' };
}

/** What a reader must know beside the status, or ''. */
export function caution(raw) {
  const f = checkFeed(raw), st = genStatus(f);
  if (st === 'unknown') return UNKNOWN_NOTE;
  if (st === 'delayed') return `These are the last readings received. ${UNKNOWN_NOTE}`;
  if (st === 'release') return 'Water is being released without generation.';
  if (st === 'ran') return globalThis.feedCheck.ranNote(f, Date.now());
  if (st === 'due' || st === 'soon') {
    const now = central(), next = dayHours(f, now.date).slice(now.hour).find((c) => c.on);
    return `No generation in the last hour observed.${!next?.sched ? ' Later today is our forecast, not a confirmed schedule.' : next.old ? ' The schedule has not been verified.' : ''}`;
  }
  return '';
}

/** Total release in words: {value, sub, parts}. The total is never guessed from the turbines alone. */
export function releaseInfo(raw) {
  const f = checkFeed(raw), c = f.current, cfs = (v) => `${v.toLocaleString('en-US')} cfs`;
  const parts = `Turbine ${c.turbine_cfs === null ? 'unknown' : cfs(c.turbine_cfs)} · spillway ${c.spill_cfs === null ? 'unknown' : cfs(c.spill_cfs)}`;
  if (c.release_cfs !== null) return { cfs: c.release_cfs, sub: c.release_source === 'calculated' ? 'calculated' : '', parts: c.release_source === 'calculated' ? `Calculated: turbine + spillway. ${parts}` : c.release_source === 'reported' ? `Reported by the Corps. ${parts}` : parts };
  const last = globalThis.feedCheck.lastRelease(f, Date.now());
  return { cfs: null, last, sub: 'total unavailable', parts: `Total release unavailable. ${parts}${last ? `. Last total: ${cfs(last.cfs)}${last.source === 'calculated' ? ' (calculated)' : ''} at ${clock(last.end)}` : ''}` };
}

/** Feed rows -> objects, one per hour with no hours skipped (a missing hour is a row of nulls). */
export function hours(raw) {
  return checkFeed(raw).hourly.rows.map((r) => ({ start: r[0], gen: r[1], turbine: r[2], spill: r[3], release: r[4], lake: r[5], tail: r[6] }));
}
