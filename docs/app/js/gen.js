// Generation logic, ported from the Apple apps (NextGeneration.swift, RiverMap.swift genStatus).
import './check.js';
import { central, addDays, dayLabel, hourLabel } from './util.js';

export const { num, checkFeed, dayHours, calmHours, known, sum } = globalThis.feedCheck;

export const isGenerating = (f) => globalThis.feedCheck.reading(checkFeed(f)) === 'running';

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

/** unknown | on | minimum | soon | off. "off" needs a measured zero. The TV display uses the same check.js reading. */
export function genStatus(raw) {
  const f = checkFeed(raw);
  const r = f ? globalThis.feedCheck.reading(f) : 'unknown';
  if (r === 'unknown') return 'unknown';
  if (r === 'running') return (f.current.units_equiv ?? 1) < 0.5 ? 'minimum' : 'on';
  return nextGeneration(f).date === central().date ? 'soon' : 'off';
}
export const statusText = { on: 'Generating', minimum: 'Minimum flow only', soon: 'Generation later today', off: 'No generation observed', unknown: 'Generation status unknown' };
export const UNKNOWN_NOTE = 'Current water conditions cannot be verified.';
export const statusShort = { off: 'Off', minimum: 'Min flow', soon: 'Later today', on: 'Generating', unknown: 'Unknown' };
export const statusIcon = { off: 'check', minimum: 'drop', soon: 'clockFill', on: 'bolt', unknown: 'alert' };

/** Feed rows -> objects, one per hour with no hours skipped (a missing hour is a row of nulls). */
export function hours(raw) {
  return checkFeed(raw).hourly.rows.map((r) => ({ start: r[0], gen: r[1], turbine: r[2], spill: r[3], release: r[4], lake: r[5], tail: r[6] }));
}
