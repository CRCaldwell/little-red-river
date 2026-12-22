// Generation logic, ported from the Apple apps (NextGeneration.swift, RiverMap.swift genStatus).
import { central, addDays, dayLabel, hourLabel } from './util.js';

export const num = (v) => typeof v === 'number' && Number.isFinite(v);
/** Only a complete day of real numbers counts as a schedule or forecast; a hole in it is not "off". */
export const day24 = (a) => (Array.isArray(a) && a.length === 24 && a.every(num) ? a : null);

/** Is there a usable generation reading? Missing, null or invalid is "we don't know", never zero. */
export function hasReading(f) {
  const c = f?.current || {};
  const vals = [c.gen_mwh, c.units_equiv].filter((v) => v != null);
  return vals.length > 0 && vals.every((v) => num(v) && v >= 0) && !Number.isNaN(Date.parse(c.hour_start ?? ''));
}
export const isGenerating = (f) => hasReading(f) && ((f.current.gen_mwh ?? 0) > 0 || (f.current.units_equiv ?? 0) > 0.05);

function firstRun(on, start) {
  const s = on.findIndex((v, i) => i >= start && v);
  if (s < 0) return null;
  let e = s;
  while (e + 1 < on.length && on[e + 1]) e++;
  return [s, e];
}

/** Next stretch of generation: SWPA's schedule when posted, otherwise our forecast. */
export function nextGeneration(f, threshold = 0.5) {
  const now = central();
  const noData = []; // days ahead we know nothing about
  for (let off = 0; off < 7; off++) {
    const date = addDays(now.date, off);
    const first = off === 0 ? now.hour : 0;
    const sched = day24((f.schedule || []).find((d) => d.date === date)?.scheduled_mw);
    if (sched) {
      const half = f.dam.unit_mw / 2;
      const w = firstRun(sched.map((mw) => mw >= half), first);
      if (w) {
        const peak = Math.max(...sched.slice(w[0], w[1] + 1));
        return { date, start: w[0], end: w[1], scheduled: true, units: Math.max(1, Math.round(peak / f.dam.unit_mw)), noData };
      }
      continue;
    }
    const fc = (f.forecast || []).find((d) => d.date === date);
    const lu = day24(fc?.likely_units), hp = day24(fc?.hourly_p);
    if (lu) {
      const w = firstRun(lu.map((u) => u > 0), first);
      if (w) {
        return { date, start: w[0], end: w[1], scheduled: false, units: Math.max(...lu.slice(w[0], w[1] + 1)),
                 p: hp ? Math.max(...hp.slice(w[0], w[1] + 1)) : null, noData };
      }
      continue;
    }
    if (hp) {
      const w = firstRun(hp.map((p) => p >= threshold), first);
      if (w) return { date, start: w[0], end: w[1], scheduled: false, p: Math.max(...hp.slice(w[0], w[1] + 1)), noData };
    } else noData.push(date);
  }
  return { none: true, noData };
}

/** Text for nextGeneration(). "None planned" is only said when every one of the 7 days has a schedule or a forecast. */
export function windowSummary(w) {
  if (w.none) {
    if (!w.noData.length) return 'None planned or likely in the next 7 days';
    if (w.noData.length === 7) return 'Schedule unavailable · forecast unavailable';
    return `Unknown · no schedule or forecast for ${w.noData.map((d) => dayLabel(d)).join(', ')}`;
  }
  const now = central();
  const running = w.scheduled && w.date === now.date && w.start <= now.hour;
  const base = running ? `Scheduled until ${hourLabel(w.end + 1)}` : `${dayLabel(w.date)} ${hourLabel(w.start)}–${hourLabel(w.end + 1)}`;
  const u = w.units ? `${w.units} unit${w.units === 1 ? '' : 's'}` : '';
  const gap = w.noData.length ? ` · no data for ${w.noData.map((d) => dayLabel(d)).join(', ')}` : '';
  if (w.scheduled) return `${base}${u ? ' · ' + u : ''}${gap}`;
  if (w.units) return `${base} · likely ${u}${gap}`;
  return `${base}${w.p != null ? ` (${Math.round(w.p * 100)}%)` : ''}${gap}`;
}

/** unknown | on | minimum | soon | off. The TV page (docs/display) applies the same missing-data rule; tests/web checks both. */
export function genStatus(f) {
  if (!hasReading(f)) return 'unknown';
  if (isGenerating(f)) return (f.current?.units_equiv ?? 1) < 0.5 ? 'minimum' : 'on';
  const w = nextGeneration(f);
  if (w.date === central().date) return 'soon';
  return 'off';
}
export const statusText = { on: 'Generating', minimum: 'Minimum flow only', soon: 'Generation later today', off: 'No generation observed', unknown: 'Generation status unknown' };
export const UNKNOWN_NOTE = 'Current water conditions cannot be verified.';
export const statusShort = { off: 'Off', minimum: 'Min flow', soon: 'Later today', on: 'Generating', unknown: 'Unknown' };
export const statusIcon = { off: 'check', minimum: 'drop', soon: 'clockFill', on: 'bolt', unknown: 'alert' };

/** Feed rows -> objects. */
export function hours(f) {
  return (f.hourly?.rows || []).map((r) => ({ start: r[0], gen: r[1], turbine: r[2], spill: r[3], release: r[4], lake: r[5], tail: r[6] }));
}
