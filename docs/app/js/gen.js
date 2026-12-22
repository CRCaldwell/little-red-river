// Generation logic, ported from the Apple apps (NextGeneration.swift, RiverMap.swift genStatus).
import { central, addDays, dayLabel, hourLabel } from './util.js';

const num = (v) => typeof v === 'number' && Number.isFinite(v);
/** Only a complete day of real numbers counts as a schedule or forecast; a hole in it is not "off". */
const day24 = (a) => (Array.isArray(a) && a.length === 24 && a.every(num) ? a : null);
const HOUR = 3600e3;

/** The Corps posts each hour up to ~45 min after it ends and the feed is rebuilt every 30 min, so a healthy
 *  reading is up to about 2 h 15 min old. Past this it no longer describes the river now. */
export const READING_LATE_MIN = 150;

/** How far we can trust the newest generation reading. Missing is never treated as zero.
 *  state: current | delayed | unknown; start/end: the hour measured (ms); ageMin: minutes since that hour ended. */
export function reading(f, now = Date.now()) {
  const c = f?.current || {};
  const start = Date.parse(c.hour_start ?? '');
  const units = num(c.units_equiv) ? c.units_equiv : num(c.gen_mwh) && f?.dam?.unit_mw > 0 ? c.gen_mwh / f.dam.unit_mw : null;
  if (Number.isNaN(start) || units == null || units < 0) return { state: 'unknown', start: null, end: null, ageMin: null, units: null };
  const end = start + HOUR;
  const ageMin = Math.floor((now - end) / 60e3);
  if (ageMin < -5) return { state: 'unknown', start: null, end: null, ageMin: null, units: null }; // stamped in the future
  return { state: ageMin > READING_LATE_MIN ? 'delayed' : 'current', start, end, ageMin: Math.max(0, ageMin), units };
}

/** Total release, and whether it really is the total. When the Corps has not posted the total, the feed adds
 *  turbine + spillway; with the spillway figure missing that sum is only the turbine part. */
export function releaseInfo(f) {
  const c = f?.current || {};
  if (!num(c.release_cfs)) return { cfs: null, partial: false };
  return { cfs: c.release_cfs, partial: !num(c.spill_cfs) && c.release_cfs === c.turbine_cfs };
}

function firstRun(on, start) {
  const s = on.findIndex((v, i) => i >= start && v);
  if (s < 0) return null;
  let e = s;
  while (e + 1 < on.length && on[e + 1]) e++;
  return [s, e];
}

/** Next stretch of generation: SWPA's schedule when posted, otherwise our forecast. `noData` lists earlier days we know nothing about. */
export function nextGeneration(f, threshold = 0.5) {
  const now = central();
  const noData = [];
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
    const hp = day24(fc?.hourly_p), lu = day24(fc?.likely_units);
    if (lu) {
      const w = firstRun(lu.map((u) => u > 0), first);
      if (w) return { date, start: w[0], end: w[1], scheduled: false, units: Math.max(...lu.slice(w[0], w[1] + 1)), p: hp ? Math.max(...hp.slice(w[0], w[1] + 1)) : null, noData };
    } else if (hp) {
      const w = firstRun(hp.map((p) => p >= threshold), first);
      if (w) return { date, start: w[0], end: w[1], scheduled: false, p: Math.max(...hp.slice(w[0], w[1] + 1)), noData };
    } else noData.push(date);
  }
  return null;
}

function windowSummary(w) {
  const now = central();
  const running = w.scheduled && w.date === now.date && w.start <= now.hour;
  const base = running ? `Scheduled until ${hourLabel(w.end + 1)}` : `${dayLabel(w.date)} ${hourLabel(w.start)}–${hourLabel(w.end + 1)}`;
  const u = w.units ? `${w.units} unit${w.units === 1 ? '' : 's'}` : '';
  if (w.scheduled) return `${base}${u ? ' · ' + u : ''}`;
  if (w.units) return `${base} · likely ${u}`;
  return `${base}${w.p != null ? ` (${Math.round(w.p * 100)}%)` : ''}`;
}

/** The "Next: …" line. With no window ahead it says what we checked and the odds that remain, and never turns
 *  a missing schedule or forecast into "none planned". */
export function nextLine(f) {
  const day = (d) => { const l = dayLabel(d); return ['Today', 'Tomorrow'].includes(l) ? l.toLowerCase() : l; };
  const w = nextGeneration(f);
  if (w) return `Next: ${windowSummary(w)}${w.noData.length ? ` · no data for ${day(w.noData[0])}` : ''}`;
  const now = central();
  let schedThru = null, low = false, open = true, best = null, fcDays = 0, needFc = 0;
  for (let off = 0; off < 7; off++) {
    const date = addDays(now.date, off);
    const s = day24((f.schedule || []).find((d) => d.date === date)?.scheduled_mw);
    if (s) { if (open) { schedThru = date; low = low || s.slice(off ? 0 : now.hour).some((mw) => mw > 0); } continue; }
    open = false;
    needFc++;
    const fc = (f.forecast || []).find((d) => d.date === date);
    if (!num(fc?.p_generate)) continue;
    fcDays++;
    if (!best || fc.p_generate > best.p) best = { p: fc.p_generate, date };
  }
  const a = schedThru ? `${low ? 'Less than half a unit' : 'None'} scheduled through ${day(schedThru)}` : 'No SWPA schedule available';
  const b = !needFc ? '' : !best ? 'forecast unavailable' : `forecast chance up to ${Math.round(best.p * 100)}% (${day(best.date)})${fcDays < needFc ? ', some days missing' : ''}`;
  return `Next: ${a}${b ? ' · ' + b : ''}`;
}

/** Under half a unit is "minimum flow" only once it has held for three hours. The first hour of a start-up also
 *  averages under half a unit: in the year to Dec 2026 that was 83% of such hours at Greers Ferry and 80% at Beaver. */
function steadyLow(f, start) {
  const at = new Map(hours(f).map((r) => [Date.parse(r.start), r.gen]));
  return [1, 2].every((k) => { const g = at.get(start - k * HOUR); return num(g) && g > 0 && g < f.dam.unit_mw / 2; });
}

/** on | release | minimum | due | soon | off | delayed | unknown. The TV page (docs/display) mirrors this;
 *  tests/web/status.test.mjs holds both to the same scenarios. */
export function genStatus(f) {
  const r = reading(f);
  if (r.state !== 'current') return r.state;
  if (r.units >= 0.5) return 'on';
  const running = r.units > 0 || (num(f.current.gen_mwh) && f.current.gen_mwh > 0);
  const rel = releaseInfo(f);
  if (running) {
    if (!steadyLow(f, r.start)) return 'on';
    if (rel.cfs == null || rel.partial) return 'unknown';
    return rel.cfs >= f.dam.unit_cfs / 2 ? 'release' : 'minimum';
  }
  // Turbines off is not the same as water off: Beaver has passed over 9,000 cfs through its gates with no generation.
  if (rel.cfs != null && rel.cfs > f.dam.unit_cfs * 0.1) return 'release';
  if (rel.cfs == null || rel.partial) return 'unknown';
  const w = nextGeneration(f), now = central();
  if (w && w.date === now.date) return w.scheduled && w.start <= now.hour ? 'due' : 'soon';
  return 'off';
}
export const statusText = { on: 'Generating', release: 'Water being released', minimum: 'Minimum flow only', due: 'Scheduled to be running now', soon: 'Generation later today', off: 'Not generating', delayed: 'Readings delayed', unknown: 'Status unknown' };
export const statusShort = { off: 'Off', minimum: 'Min flow', soon: 'Later today', on: 'Generating', unknown: 'Unknown or delayed' };
export const statusIcon = { off: 'check', minimum: 'drop', soon: 'clockFill', due: 'clockFill', on: 'bolt', release: 'waves', delayed: 'alert', unknown: 'alert' };

/** When the reading behind the status was measured, and what is wrong with it if anything is. */
export function readingLine(f) {
  const r = reading(f);
  if (r.end == null) return 'No current generation reading. Water conditions can\'t be verified.';
  const h = central(new Date(r.start)).hour;
  const d = dayLabel(central(new Date(r.start)).date);
  const when = `${d === 'Today' ? '' : d + ' '}${hourLabel(h)}–${hourLabel(h + 1)}`;
  const age = r.ageMin < 60 ? `${r.ageMin} min` : r.ageMin < 2880 ? `${Math.floor(r.ageMin / 60)} h ${r.ageMin % 60} min` : `${Math.floor(r.ageMin / 1440)} days`;
  if (r.state === 'delayed') return `Last reading ${when}, ${age} ago. Current conditions can't be verified.`;
  const rel = releaseInfo(f);
  if (genStatus(f) === 'unknown') return `Measured ${when}, ${age} ago: turbines ${r.units > 0 ? 'low' : 'off'}, but total release was not reported.`;
  return `Measured ${when} · ended ${age} ago${rel.partial ? ' · spillway not reported' : ''}`;
}

/** Feed rows -> objects. */
export function hours(f) {
  return (f.hourly?.rows || []).map((r) => ({ start: r[0], gen: r[1], turbine: r[2], spill: r[3], release: r[4], lake: r[5], tail: r[6] }));
}
