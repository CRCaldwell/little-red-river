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
 *  `noData` = days ahead nobody has told us about; `partial` = days with some hours missing. */
export function nextGeneration(raw, threshold = 0.5) {
  const f = checkFeed(raw);
  const now = central();
  const noData = [], partial = [];
  let odds = null; // likeliest day we only have odds for, with no hour likely enough to name
  let low = false;
  for (let off = 0; off < 7; off++) {
    const date = addDays(now.date, off);
    const first = off === 0 ? now.hour : 0;
    const cells = dayHours(f, date, threshold);
    const ahead = cells.slice(first);
    if (ahead.every((c) => c.na)) { noData.push(date); continue; }
    if (ahead.some((c) => c.na)) partial.push(date);
    if (ahead.some((c) => c.low)) low = true;
    const w = firstRun(cells, first);
    if (!w) {
      if (ahead.some((c) => c.chance)) {
        // Today's daily chance includes hours already gone, so today only the hours left count.
        const day = off ? f.forecast.find((d) => d.date === date)?.p_generate ?? 0 : 0;
        const p = Math.max(day, ...ahead.map((c) => (c.chance ? c.p : 0)));
        if (p >= 0.2 && !(odds?.p >= p)) odds = { date, p }; // 20% = "Possible generation" in the outlook
      }
      continue;
    }
    const run = cells.slice(w[0], w[1] + 1);
    const ps = run.map((c) => c.p).filter(num);
    return { date, start: w[0], end: w[1], scheduled: run[0].sched, units: Math.max(...run.map((c) => c.units ?? 0)) || null,
             p: !run[0].sched && ps.length ? Math.max(...ps) : null, noData, partial };
  }
  return { none: true, low, odds, noData, partial };
}

/** Clock hours as separate stretches: [6,7,16,17] is "6am–8am, 4pm–6pm". The gaps are never swallowed. */
export function stretches(hrs) {
  const runs = [];
  for (const h of hrs) { const last = runs[runs.length - 1]; if (last && last[1] === h) last[1] = h + 1; else runs.push([h, h + 1]); }
  return runs.map(([a, b]) => `${hourLabel(a)}–${hourLabel(b)}`).join(', ');
}

/** Text for nextGeneration(). "None planned" is only said when every hour of the 7 days has a schedule or a forecast. */
export function windowSummary(w) {
  const days = (a) => a.map((d) => dayLabel(d)).join(', ');
  if (w.none) {
    if (w.odds) return `Hours not known · ${Math.round(w.odds.p * 100)}% chance of generation ${dayLabel(w.odds.date)}`;
    if (w.noData.length === 7) return 'Schedule unavailable · forecast unavailable';
    const gaps = [w.noData.length && `no schedule or forecast for ${days(w.noData)}`, w.partial.length && `incomplete schedule or forecast for ${days(w.partial)}`].filter(Boolean);
    if (gaps.length) return `Unknown · ${gaps.join(' · ')}`;
    return w.low ? 'Only low output (under half a unit) scheduled in the next 7 days' : 'None planned or likely in the next 7 days';
  }
  const now = central();
  const running = w.scheduled && w.date === now.date && w.start <= now.hour;
  const base = running ? `Scheduled until ${hourLabel(w.end + 1)}` : `${dayLabel(w.date)} ${hourLabel(w.start)}–${hourLabel(w.end + 1)}`;
  const u = w.units ? `${w.units} unit${w.units === 1 ? '' : 's'}` : '';
  const gap = (w.noData.length ? ` · no data for ${days(w.noData)}` : '') + (w.partial.length ? ` · some hours missing for ${days(w.partial)}` : '');
  if (w.scheduled) return `${base}${u ? ' · ' + u : ''}${gap}`;
  if (w.units) return `${base} · likely ${u}${gap}`;
  return `${base}${w.p != null ? ` (${Math.round(w.p * 100)}%)` : ''}${gap}`;
}

/** The shared status (see check.js). A feed that failed its checks is unknown. */
export function genStatus(raw) {
  const f = checkFeed(raw), now = central();
  return f ? globalThis.feedCheck.status(f, Date.now(), now.date, now.hour) : 'unknown';
}
export const { statusText } = globalThis.feedCheck;
export const UNKNOWN_NOTE = 'Current water conditions cannot be verified.';
export const statusShort = { off: 'None observed', low: 'Low output', soon: 'Later today', on: 'Generating', unknown: 'Unknown or delayed' };
export const statusIcon = { off: 'gauge', low: 'bolt', release: 'waves', due: 'clockFill', soon: 'clockFill', on: 'bolt', delayed: 'alert', unknown: 'alert' };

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

/** What a reader must know beside the status, or ''. */
export function caution(raw) {
  const f = checkFeed(raw), st = genStatus(f);
  if (st === 'unknown') return UNKNOWN_NOTE;
  if (st === 'delayed') return `These are the last readings received. ${UNKNOWN_NOTE}`;
  if (st === 'release') return 'Water is being released without generation.';
  if (st === 'due' || st === 'soon') return 'No generation in the last hour observed.';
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
