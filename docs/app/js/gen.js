// Generation logic, ported from the Apple apps (NextGeneration.swift, RiverMap.swift genStatus).
import { central, addDays, dayLabel, hourLabel } from './util.js';

export const isGenerating = (f) => (f.current?.gen_mwh ?? 0) > 0 || (f.current?.units_equiv ?? 0) > 0.05;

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
  for (let off = 0; off < 7; off++) {
    const date = addDays(now.date, off);
    const first = off === 0 ? now.hour : 0;
    const sched = (f.schedule || []).find((d) => d.date === date)?.scheduled_mw;
    if (sched?.length === 24) {
      const half = f.dam.unit_mw / 2;
      const w = firstRun(sched.map((mw) => mw >= half), first);
      if (w) {
        const peak = Math.max(...sched.slice(w[0], w[1] + 1));
        return { date, start: w[0], end: w[1], scheduled: true, units: Math.max(1, Math.round(peak / f.dam.unit_mw)) };
      }
      continue;
    }
    const fc = (f.forecast || []).find((d) => d.date === date);
    if (fc?.likely_units?.length === 24) {
      const w = firstRun(fc.likely_units.map((u) => u > 0), first);
      if (w) {
        return { date, start: w[0], end: w[1], scheduled: false, units: Math.max(...fc.likely_units.slice(w[0], w[1] + 1)),
                 p: fc.hourly_p?.length === 24 ? Math.max(...fc.hourly_p.slice(w[0], w[1] + 1)) : null };
      }
      continue;
    }
    if (fc?.hourly_p?.length === 24) {
      const w = firstRun(fc.hourly_p.map((p) => p >= threshold), first);
      if (w) return { date, start: w[0], end: w[1], scheduled: false, p: Math.max(...fc.hourly_p.slice(w[0], w[1] + 1)) };
    }
  }
  return null;
}

export function windowSummary(w) {
  if (!w) return 'None planned or likely in the next 7 days';
  const now = central();
  const running = w.scheduled && w.date === now.date && w.start <= now.hour;
  const base = running ? `Scheduled until ${hourLabel(w.end + 1)}` : `${dayLabel(w.date)} ${hourLabel(w.start)}–${hourLabel(w.end + 1)}`;
  const u = w.units ? `${w.units} unit${w.units === 1 ? '' : 's'}` : '';
  if (w.scheduled) return `${base}${u ? ' · ' + u : ''}`;
  if (w.units) return `${base} · likely ${u}`;
  return `${base}${w.p != null ? ` (${Math.round(w.p * 100)}%)` : ''}`;
}

/** on | minimum | soon | off, as on the Apple home screen. */
export function genStatus(f) {
  if (isGenerating(f)) return (f.current?.units_equiv ?? 1) < 0.5 ? 'minimum' : 'on';
  const w = nextGeneration(f);
  if (w && w.date === central().date) return 'soon';
  return 'off';
}
export const statusText = { on: 'Generating', minimum: 'Minimum flow only', soon: 'Generation later today', off: 'Not generating' };
export const statusShort = { off: 'Off', minimum: 'Min flow', soon: 'Later today', on: 'Generating' };
export const statusIcon = { off: 'check', minimum: 'drop', soon: 'clockFill', on: 'bolt' };

/** Feed rows -> objects. */
export function hours(f) {
  return (f.hourly?.rows || []).map((r) => ({ start: r[0], gen: r[1], turbine: r[2], spill: r[3], release: r[4], lake: r[5], tail: r[6] }));
}
