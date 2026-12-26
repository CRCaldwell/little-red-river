// Dam tabs: Now, Schedule, Generation (forecast), Lake, Weather; plus gauges for the no-schedule trout waters.
import { esc, fmt, pct, risk, dayLabel, hourLabel, timeLabel, central, todayStr, panel, note, link, tryFeed, ago, store } from './util.js';
import { nextGeneration, windowSummary, stretches, genStatus, statusText, statusIcon, hours, num, checkFeed, dayHours, known, caution, releaseInfo, dayGap, topHour, oldScheduleNote, levels, clock, gaugeSeen, forecastAge, forecastNote, daysAhead } from './gen.js';
import { icon } from './icons.js';

export const statusPill = (s, extra = '') => `<span class="pill s-${s}">${icon(statusIcon[s])}${esc(statusText[s])}${extra ? ' · ' + esc(extra) : ''}</span>`;

/** Which flies suit the water: true = low water, false = generation, null = we can't tell. Needs a known total release. */
export function lowWater(f, st) {
  if (st === 'on' || st === 'release') return false;
  if (st !== 'off' && st !== 'soon' && st !== 'low') return null;
  const now = central(), cell = dayHours(checkFeed(f), now.date)[now.hour];
  if (st === 'low' && cell.on && cell.sched) return false; // a scheduled run is starting up: the water is about to rise
  const q = checkFeed(f).current.release_cfs;
  return q === null ? null : q < (f.dam.unit_cfs || 3000) / 2;
}

/** One day of a two-day strip in words, for people who can't see the bars. */
function dayWords(cells) {
  const at = (want) => stretches(cells.map((c, h) => (want(c) ? h : -1)).filter((h) => h >= 0));
  const parts = [[at((c) => c.on && c.sched), 'generation scheduled'], [at((c) => c.low && c.sched), 'low output scheduled'], [at((c) => c.on && !c.sched), 'generation likely by our forecast, no schedule'],
    [at((c) => c.chance), 'no schedule, only a chance of generation'], [at((c) => c.na), 'no schedule or forecast']].filter(([t]) => t).map(([t, what]) => `${what} ${t}`);
  return (parts.join('; ') || 'no generation scheduled') + (cells.some((c) => c.old) ? ' (schedule not verified)' : '');
}

/** Today and tomorrow, hour by hour (the Apple apps' TwoDayStrip): SWPA's schedule where posted (solid),
 *  otherwise our likely units (faded). Bar height = units; past hours dimmed; white line = now. */
export function twoDayStrip(raw, { big = false } = {}) {
  const f = checkFeed(raw);
  const t = todayStr();
  const d = central();
  const tm = new Date(Date.UTC(+t.slice(0, 4), +t.slice(5, 7) - 1, +t.slice(8, 10) + 1)).toISOString().slice(0, 10);
  const cells = [...dayHours(f, t), ...dayHours(f, tm)];
  const odds = [t, tm].map((x) => { const g = dayGap(f, x); return /probability/.test(g) ? g : ''; });
  const gap = (from) => { const n = cells.slice(from, from + 24).filter((c) => c.na).length; return n === 24 ? (odds[from / 24] ? '' : 'all') : n ? 'some' : ''; };
  const say = (kind, text) => { const d2 = [gap(0) === kind && 'today', gap(24) === kind && 'tomorrow'].filter(Boolean).join(' or '); return d2 ? `<p class="unk">${text} for ${d2}.</p>` : ''; };
  const w = nextGeneration(f), said = w.none ? w.open[0]?.date : null; // the "Next" line beside this chart already says it
  const gaps = odds.filter((g, i) => g && [t, tm][i] !== said && cells.slice(i ? 24 : d.hour, i ? 48 : 24).some((c) => c.chance || c.na)).map((g) => `<p class="unk">${esc(g)}.</p>`).join('');
  const old = oldScheduleNote(f);
  // Bars that come from an old forecast say so, unless the "Next" line or a note above already does.
  const told = (windowSummary(w) + gaps).includes('delayed forecast'), late = !told && cells.some((c, i) => i >= d.hour && !c.sched && !c.na) ? forecastNote(f.generated_at) : '';
  const top = Math.max(1, f.dam.units || 0, ...cells.map((c) => c.units || 0));
  const bh = big ? 54 : 22;
  const tall = (c) => (c.na ? bh : c.chance ? 3 + (bh - 3) * (c.p ?? 0) : c.on ? 6 + bh * Math.min(1, (c.units ?? 1) / top) : 3);
  // The number of units stands once over each run of hours that have the same, so it can be large enough to read.
  const same = (a, b) => b?.on && b.units === a.units;
  const units = !big ? '' : cells.map((c, i) => {
    if (!c.on || !c.units || (i % 24 && same(c, cells[i - 1]))) return '';
    let n = 1;
    while ((i + n) % 24 && same(c, cells[i + n])) n++;
    return `<span style="left:${(i / 48) * 100}%;width:${(n / 48) * 100}%;bottom:${Math.round(tall(c)) + 1}px">${c.units}</span>`;
  }).join('');
  const bars = cells.map((c, i) => {
    const h = tall(c);
    const tip = `${i < 24 ? 'Today' : 'Tomorrow'} ${hourLabel(i % 24)}: ${c.on ? `${c.units ? `${c.units} unit${c.units === 1 ? '' : 's'}` : 'generation'}${c.sched ? ' scheduled' : ' likely'}` : c.na ? 'no schedule or forecast' : c.chance ? `no schedule, ${c.p === null ? 'forecast probability unavailable' : `${pct(c.p)} chance of generation`}` : c.low ? `${c.mw} MW scheduled (under half a unit)` : 'none scheduled'}${c.old ? ' (not verified)' : ''}`;
    return `<i class="${c.na || c.chance ? 'na' : c.on ? (c.sched ? 'on' : 'lk') : ''}${i < d.hour ? ' past' : ''}${i === d.hour ? ' now' : ''}" style="height:${h}px" title="${esc(tip)}"></i>${i === 23 ? '<s></s>' : ''}`;
  }).join('');
  const strip = `<div class="tds${big ? ' big' : ''}" role="img" aria-label="${esc(`Today: ${dayWords(cells.slice(0, 24))}. Tomorrow: ${dayWords(cells.slice(24))}.`)}" style="height:${bh + (big ? 22 : 8)}px">${bars}${units}</div>${say('all', 'Schedule and forecast unavailable')}${say('some', 'Some hours of the schedule or forecast are missing')}${gaps}${late}${old ? `<p class="unk">${esc(old)}</p>` : ''}`;
  if (!big) return `${strip}<div class="tds-l"><span>Today</span><span class="tds-tm"><span>Tomorrow</span><em><b class="k-full">solid = SWPA schedule · faded = likely</b><b class="k-short">faded = likely</b></em></span></div>`;
  const labels = [0, 6, 12, 18, 24, 30, 36, 42].map((i) => `<span style="left:${(i / 48) * 100}%" class="${i % 24 ? (i % 12 ? 'minor' : '') : 'day'}">${i % 24 ? hourLabel(i % 24) : i ? 'Tomorrow' : 'Today'}</span>`).join('');
  return `${strip}<div class="tds-h">${labels}</div>
    <div class="legend tds-key"><span><i class="sq"></i>SWPA schedule</span><span><i class="sq lk"></i>Likely (our forecast)</span>${cells.some((c) => c.chance) ? '<span><i class="sq odds"></i>No schedule: height = chance of generation</span>' : ''}<span><i class="bar now"></i>Now</span><span class="muted">Orange bars: height = units running</span></div>`;
}

const stat = (label, value, unit, sub = '', ic = '') => `<div class="stat"><div class="l">${ic ? icon(ic) : ''}${esc(label)}</div><div class="v">${value}<small>${esc(unit)}</small></div>${sub ? `<div class="n">${esc(sub)}</div>` : ''}</div>`;

/** The last n clock hours. Hours the feed doesn't have are kept as gaps, so 40 readings are never "the last 48 hours". The Corps posts
 *  an hour or two late, so they end at the newest reading, until that is late itself: then they end at the last full hour, and the hours
 *  since that reading are gaps too. Same rule as `last48` in the Apple and Android apps. */
function lastHours(f, n) {
  const HOUR = 3600e3, got = hours(f).slice(-n);
  if (!got.length) return [];
  let end = Date.parse(got[got.length - 1].start);
  if (globalThis.feedCheck.gaugeLate(end + HOUR, Date.now())) end = Math.max(end, (Math.floor(Date.now() / HOUR) - 1) * HOUR);
  const byHour = new Map(got.map((r) => [Date.parse(r.start), r]));
  return Array.from({ length: n }, (_, i) => { const t = end - (n - 1 - i) * HOUR; return byHour.get(t) || { start: new Date(t).toISOString(), gen: null }; });
}

function genChart(rows, f) {
  const cap = f.dam.units && f.dam.unit_mw ? f.dam.units * f.dam.unit_mw : null;
  const max = Math.max(1, cap || 0, ...rows.map((r) => r.gen || 0));
  const n = rows.length;
  const bars = rows.map((r, i) => {
    if (r.gen == null) return `<rect x="${(i / n) * 100}%" y="0" width="${(100 / n) * 0.85}%" height="100%" class="na"><title>${esc(timeLabel(r.start))}: no reading</title></rect>`;
    const v = r.gen;
    const hgt = (v / max) * 100;
    return `<rect x="${(i / n) * 100}%" y="${100 - hgt}%" width="${(100 / n) * 0.85}%" height="${hgt}%" class="${v > 0 ? 'on' : 'off'}"><title>${esc(timeLabel(r.start))}: ${fmt(v)} MWh</title></rect>`;
  }).join('');
  const days = rows.map((r, i) => (central(new Date(r.start)).hour === 0 ? `<span style="left:${(i / n) * 100}%">${esc(dayLabel(central(new Date(r.start)).date))}</span>` : '')).join('');
  const got = rows.filter((r) => r.gen != null).length;
  const gaps = got < n ? ` ${n - got} hour${n - got === 1 ? ' has' : 's have'} no reading (shown hatched).` : '';
  if (!got) return '<p class="muted">No generation readings available. This does not mean the dam was off.</p>';
  if (got === n && !rows.some((r) => r.gen > 0)) return `<p class="muted">No generation in the last ${n} hours.</p>`;
  const ran = rows.filter((r) => r.gen > 0), most = ran.reduce((a, b) => (b.gen > (a?.gen ?? 0) ? b : a), null);
  const says = `Bar chart, last ${n} hours: generation in ${ran.length} of the ${got} hours with a reading${most ? `, highest ${fmt(most.gen)} MWh in the hour from ${timeLabel(most.start)}` : ''}${got < n ? `; ${n - got} without a reading` : ''}. The Data tab lists every hour.`;
  return `<svg role="img" aria-label="${esc(says)}" class="bars" preserveAspectRatio="none" viewBox="0 0 100 100" width="100%" height="140">${bars}</svg><div class="strip-labels">${days}</div><p class="note">${cap ? `Scale: ${f.dam.units} units = ${cap} MWh per hour.` : ''}${gaps}</p>`;
}

export function nowTab(raw, id) {
  const f = checkFeed(raw);
  const c = f.current;
  const w = nextGeneration(f);
  const st = genStatus(f);
  const last48 = lastHours(f, 48);
  const outlook = daysAhead(f, f.forecast).slice(0, 4).map((d) => `<div class="row"><b>${esc(dayLabel(d.date))}</b><i class="dot" style="background:${risk(d.p_generate)}"></i><span>${esc(outlookLine(d, f))}</span><em>${pct(d.p_generate)}</em></div>`).join('');
  const end = c.hour_start ? new Date(new Date(c.hour_start).getTime() + 3600e3).toISOString() : null;
  const fr = f.fly_report;
  const low = lowWater(f, st), rel = releaseInfo(f), warn = caution(f), lv = levels(f);
  const fl = (low === null ? [] : low ? fr?.low_water : fr?.generation) || [];
  return `
  <div id="alerts"><p class="wxok">Checking for weather alerts…</p></div>
  ${warn ? `<p class="banner">${esc(statusText[st])}. ${esc(warn)}</p>` : ''}
  <div class="stats">
    ${stat('Release', fmt(rel.cfs), 'cfs', rel.parts, 'waves')}
    ${stat('Units', fmt(c.units_equiv, 1), `of ${fmt(f.dam.units)}`, c.gen_mwh != null ? `${fmt(c.gen_mwh)} MWh in the hour observed` : '', 'bolt')}
    ${stat('Lake', fmt(lv.lake, 2), 'ft', lv.lake == null ? 'No recent reading' : [lv.vs != null ? `${lv.vs >= 0 ? '+' : ''}${fmt(lv.vs, 1)} ft vs. full pool` : '', lv.lakeNote || `Measured ${clock(lv.lakeAt)}`].filter(Boolean).join(' · '), 'ruler')}
    ${stat('Tailwater', fmt(lv.tailwater, 2), 'ft', lv.tailwater != null ? `Stage below the dam · Measured ${clock(lv.tailwaterAt)}` : 'No recent reading', 'gauge')}
  </div>
  ${panel('Today and tomorrow', `<p class="nextline">${icon('clock')}Next: ${esc(windowSummary(w))}</p>${twoDayStrip(f, { big: true })}`, end ? `Readings for the hour ending ${timeLabel(end)}` : 'No reading available', 'calendar')}
  <div class="cols">
    ${panel('Last 48 hours', genChart(last48, f), 'Generation, MWh per hour', 'timeline')}
    <div>
      ${outlook ? panel('Next few days', forecastNote(f.generated_at) + outlook + note('Chance of generation, from our generation outlook.'), '', 'sun') : ''}
      ${fr ? panel('On the water', `${fr.hot_fly ? `<p><span class="tag hot">${icon('star')} ${esc((fr.hot_fly.label || 'Hot fly').toUpperCase())}</span> <b>${esc(fr.hot_fly.name || fr.hot_fly.title || '')}</b> ${esc(fr.hot_fly.size ? '#' + fr.hot_fly.size : '')}</p>` : ''}
        ${fl.length ? `<p class="kicker">${low ? 'Flies to try · low water' : 'Flies to try · generation'}</p><p>${esc(fl.slice(0, 3).map((x) => `${x.name}${x.size ? ' #' + x.size : ''}`).join(' · '))}</p>` : ''}
        <p><a href="#/r/${esc(id)}/report">Flies, hatches and reports ›</a></p>`, '', 'fish') : ''}
    </div>
  </div>
  <div id="watertemp"></div>`;
}

/** One line for a forecast day. The hourly units come first; a missing summary field never turns them into "no generation". */
function outlookLine(d, f) {
  const cells = dayHours(f, d.date), run = cells.map((c, h) => (c.sched && c.on ? h : -1)).filter((h) => h >= 0);
  // The posted schedule outranks our forecast.
  const units = (list) => { const n = Math.max(...list), vary = list.some((u) => u !== n); return n ? ` ${vary ? 'up to ' : ''}${n} unit${n === 1 ? '' : 's'}` : ''; };
  const unsure = cells.some((c) => c.old) ? ' (not verified)' : '';
  if (run.length) return `Scheduled${units(run.map((h) => cells[h].units || 0))}, ${stretches(run)}${unsure}`;
  if (cells.some((c) => c.low)) return `Low output scheduled${unsure}`;
  if (!unsure && cells.every((c) => c.sched)) return 'No generation scheduled';
  const on = d.likely_units.map((u, h) => (u > 0 ? h : -1)).filter((h) => h >= 0);
  if (on.length) return `Likely${units(on.map((h) => d.likely_units[h]))}, ${stretches(on)}`;
  if (d.p_generate == null) return 'Forecast unavailable';
  const p = d.p_generate, hourly = d.hourly_p.filter(num), high = topHour(p, hourly.length ? Math.max(...hourly) : null);
  // Low odds, or no hour picked out by the forecast, never read as a quiet day.
  return `${p >= 0.5 ? 'Generation likely · no' : p >= 0.2 ? 'Possible generation · no' : 'No'} confirmed schedule${high && ` · ${high}`}${known(d.hourly_p) < 24 ? ' · hourly forecast incomplete' : ''}`;
}

// ---------- Lake: 30 days / 1 year / 5 years / All, as on the Apple apps ----------
const RANGES = [['month', '30 days', 30], ['year', '1 year', 365], ['five', '5 years', 1826], ['all', 'All', null]];
export function lakeTab() { return '<div id="lake" class="tab"></div>'; }
export function wireLake(el, f, id) {
  const root = el.querySelector('#lake');
  let range = 'month';
  async function draw() {
    let pts;
    if (range === 'month') pts = hours(f).map((r) => ({ t: Date.parse(r.start), lake: r.lake, gen: r.gen }));
    else {
      root.querySelector('.charts')?.insertAdjacentHTML('afterbegin', '<p class="loading">Loading history…</p>');
      const h = await tryFeed(`${id}_history.json`, 21600);
      const days = RANGES.find((r) => r[0] === range)[2];
      const cut = days ? Date.now() - days * 864e5 : -Infinity;
      pts = (h?.rows || []).map((r) => ({ t: Date.parse(r[0] + 'T12:00:00Z'), lake: num(r[1]) ? r[1] : null, gen: num(r[2]) ? r[2] : null })).filter((p) => p.t >= cut);
    }
    const top = f.dam.top_conservation_ft;
    root.innerHTML = `<div class="seg" role="group" aria-label="Time shown">${RANGES.map(([k, l]) => `<button data-k="${k}" class="${k === range ? 'on' : ''}" aria-pressed="${k === range}">${l}</button>`).join('')}</div>
      <div class="charts">${panel(`${f.dam.name} Lake level`, lineChart(pts.filter((p) => p.lake != null), top), '', 'ruler')}
      ${panel(`Generation (${range === 'month' ? 'hourly' : 'daily'} MWh)`, barChart(pts, range === 'month'), '', 'bolt')}
      ${note('Full pool is the top of the conservation pool. Above it, the Corps is storing flood water and generation tends to run long. Well below it, generation is mostly short peaking runs.')}</div>`;
    root.querySelectorAll('.seg button').forEach((b) => { b.onclick = () => { if (b.dataset.k !== range) { range = b.dataset.k; draw(); } }; });
  }
  draw();
}
const W = 360;
function xTicks(t0, t1, L, cw, H) {
  const span = t1 - t0;
  const out = [];
  for (let i = 0; i <= 4; i++) {
    const t = t0 + (span * i) / 4;
    const d = new Date(t);
    const lab = span > 400 * 864e5 ? String(d.getUTCFullYear()) : span > 40 * 864e5 ? d.toLocaleDateString('en-US', { month: 'short', year: '2-digit' }) : d.toLocaleDateString('en-US', { month: 'short', day: 'numeric' });
    out.push(`<text x="${L + (cw * i) / 4}" y="${H - 3}" text-anchor="${i === 0 ? 'start' : i === 4 ? 'end' : 'middle'}">${lab}</text>`);
  }
  return out.join('');
}
function lineChart(pts, top) {
  if (pts.length < 2) return '<p class="muted">No lake readings.</p>';
  const H = 220, L = 40, B = 18, cw = W - L;
  let lo = Math.min(...pts.map((p) => p.lake)), hi = Math.max(...pts.map((p) => p.lake));
  if (top != null) { lo = Math.min(lo, top); hi = Math.max(hi, top); }
  const pad = Math.max(0.5, (hi - lo) * 0.08); lo -= pad; hi += pad;
  const t0 = pts[0].t, t1 = pts[pts.length - 1].t;
  const x = (t) => L + ((t - t0) / (t1 - t0 || 1)) * cw, y = (v) => 6 + (1 - (v - lo) / (hi - lo)) * (H - B - 6);
  const step = Math.max(1, Math.floor(pts.length / 900));
  const line = pts.filter((_, i) => i % step === 0 || i === pts.length - 1).map((p) => `${x(p.t).toFixed(1)},${y(p.lake).toFixed(1)}`).join(' ');
  let g = '';
  for (let i = 0; i <= 4; i++) { const v = lo + ((hi - lo) * i) / 4; g += `<line class="grid" x1="${L}" x2="${W}" y1="${y(v)}" y2="${y(v)}"/><text x="${L - 4}" y="${y(v) + 4}" text-anchor="end">${fmt(v, hi - lo < 6 ? 1 : 0)}</text>`; }
  const fp = top != null ? `<line class="full" x1="${L}" x2="${W}" y1="${y(top)}" y2="${y(top)}"/><text x="${L + 4}" y="${y(top) - 4}">Full pool ${fmt(top, 2)} ft</text>` : '';
  const day = (t) => new Date(t).toLocaleDateString('en-US', { month: 'long', day: 'numeric', year: 'numeric' }), feet = (p) => `${fmt(p.lake, 2)} ft on ${day(p.t)}`;
  const says = `Line chart of the lake level from ${day(t0)} to ${day(t1)}. Latest ${feet(pts[pts.length - 1])}. Lowest ${feet(pts.reduce((a, p) => (p.lake < a.lake ? p : a)))}, highest ${feet(pts.reduce((a, p) => (p.lake > a.lake ? p : a)))}.${top != null ? ` Full pool is ${fmt(top, 2)} ft.` : ''}`;
  return `<svg role="img" aria-label="${esc(says)}" class="schart" viewBox="0 0 ${W} ${H}">${g}${fp}<polyline class="lk" points="${line}"/>${xTicks(t0, t1, L, cw, H)}</svg>`;
}
/** Stretches of hours or days in a row without a generation reading, whether the reading is blank or the hour is absent. */
export function genGaps(pts, hourly) {
  const step = hourly ? 36e5 : 864e5, out = [];
  const add = (t) => { const l = out[out.length - 1]; if (l && l.end === t) { l.end += step; l.count++; } else out.push({ start: t, end: t + step, count: 1 }); };
  let due = pts[0]?.t;
  for (const p of pts) {
    for (; due < p.t; due += step) add(due);
    if (p.gen == null) add(p.t);
    due = p.t + step;
  }
  return out;
}
/** Says which hours or days are missing: the newest three stretches by name, the rest by number. */
export function gapText(gaps, hourly) {
  const date = (t) => new Date(t).toLocaleDateString('en-US', { timeZone: hourly ? 'America/Chicago' : 'UTC', month: 'short', day: 'numeric' });
  const hour = (t) => hourLabel(central(new Date(t)).hour);
  const name = (g) => !hourly ? (g.count === 1 ? date(g.start) : `${date(g.start)} to ${date(g.end - 864e5)}`)
    : date(g.start) === date(g.end) ? `${date(g.start)} ${hour(g.start)}–${hour(g.end)}` : `${date(g.start)} ${hour(g.start)} to ${date(g.end)} ${hour(g.end)}`;
  const n = gaps.reduce((a, g) => a + g.count, 0), more = gaps.length - 3;
  return `${n} ${hourly ? 'hour' : 'day'}${n === 1 ? ' is' : 's are'} missing a generation reading (shown grey): ${gaps.slice(-3).reverse().map(name).join(', ')}${more > 0 ? ` and ${more} earlier gap${more === 1 ? '' : 's'}` : ''}. That does not mean zero.`;
}
/** Generation over time. Hours or days without a reading are full-height grey blocks, so a gap never looks like zero. */
export function barChart(pts, hourly) {
  if (!pts.length) return '';
  const H = 160, L = 40, B = 18, cw = W - L;
  const max = Math.max(1, ...pts.map((p) => p.gen || 0));
  const t0 = pts[0].t, t1 = pts[pts.length - 1].t;
  const step = hourly ? 36e5 : 864e5, bw = Math.max(0.6, cw / ((t1 - t0) / step + 1));
  const y = (v) => 6 + (1 - v / max) * (H - B - 6);
  const x = (t) => L + ((t - t0) / (t1 - t0 || 1)) * (cw - bw), gaps = genGaps(pts, hourly);
  const missing = gaps.map((s) => `<rect class="na" x="${x(s.start).toFixed(1)}" width="${(x(s.end - step) - x(s.start) + bw).toFixed(2)}" y="${y(max)}" height="${y(0) - y(max)}"/>`).join('');
  const bars = missing + pts.filter((p) => p.gen > 0).map((p) => `<rect class="sw" x="${x(p.t).toFixed(1)}" width="${bw.toFixed(2)}" y="${y(p.gen).toFixed(1)}" height="${(y(0) - y(p.gen)).toFixed(1)}"/>`).join('');
  let g = '';
  for (let i = 0; i <= 2; i++) { const v = (max * i) / 2; g += `<line class="grid" x1="${L}" x2="${W}" y1="${y(v)}" y2="${y(v)}"/><text x="${L - 4}" y="${y(v) + 4}" text-anchor="end">${fmt(v)}</text>`; }
  const read = pts.filter((p) => p.gen != null), ran = read.filter((p) => p.gen > 0), unit = hourly ? 'hours' : 'days';
  const says = `Bar chart of generation: ${fmt(ran.reduce((a, p) => a + p.gen, 0))} MWh in all, in ${fmt(ran.length)} of the ${fmt(read.length)} ${unit} with a reading${ran.length ? `, at most ${fmt(max)} MWh in one ${hourly ? 'hour' : 'day'}` : ''}.${hourly ? ' The Data tab lists every hour.' : ''}`;
  return `<svg role="img" aria-label="${esc(says)}" class="schart" viewBox="0 0 ${W} ${H}">${g}${bars}${xTicks(t0, t1, L, cw, H)}</svg>${gaps.length ? `<p class="unk">${esc(gapText(gaps, hourly))}</p>` : ''}`;
}

// ---------- Data: the raw hourly table, with CSV export ----------
export function dataTab(f) {
  const rows = hours(f).slice().reverse();
  const cell = (v, d = 0) => `<td>${fmt(v, d)}</td>`;
  const body = rows.map((r) => `<tr><th>${esc(timeLabel(r.start))}</th>${cell(r.gen)}${cell(r.turbine)}${cell(r.spill)}${cell(r.lake, 2)}${cell(r.tail, 2)}</tr>`).join('');
  return panel('Hourly data', `<p><button id="csv">${icon('out')} Export CSV</button></p>
    <div class="tablewrap"><table class="data"><thead><tr><th>Hour</th><th>MWh</th><th>Turb cfs</th><th>Spill</th><th>Lake ft</th><th>TW ft</th></tr></thead><tbody>${body}</tbody></table></div>`,
    `Last ${rows.length} hours · newest first`, 'table')
    + panel('Data sources', `<ul><li>Generation, releases, lake and tailwater: U.S. Army Corps of Engineers (CWMS), hour ending, Central time</li><li>Schedules: Southwestern Power Administration</li></ul>${note(`Feed updated ${ago(f.generated_at)}`)}`, '', 'doc');
}
export function wireCsv(el, f, id) {
  const b = el.querySelector('#csv');
  if (!b) return;
  b.onclick = () => {
    const lines = ['hour_start,gen_mwh,turbine_cfs,spill_cfs,release_cfs,lake_ft,tailwater_ft', ...hours(f).map((r) => [r.start, r.gen, r.turbine, r.spill, r.release, r.lake, r.tail].map((v) => v ?? '').join(','))];
    const a = document.createElement('a');
    a.href = URL.createObjectURL(new Blob([lines.join('\n')], { type: 'text/csv' }));
    a.download = `${id}-hourly.csv`;
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 5000);
  };
}

/** Live NWS alerts for a point. "No active warnings reported" needs a good answer from the National Weather Service;
 *  without one the page says so, and shows the last warnings it saw marked as not verified. */
export async function alertsBanner(lat, lon) {
  const at = num(lat) && num(lon) ? `${lat.toFixed(4)},${lon.toFixed(4)}` : null, key = `alerts.${at}`, now = Date.now();
  const card = (a, old = '') => `<details class="alertban${old ? ' old' : ''}">${icon('alert')}<summary><b>${esc(a.event)}</b>${old ? `<em>${esc(old)}</em>` : ''}<span>${esc(a.headline || '')}</span></summary><p>${esc(a.description || '')}</p>${a.instruction ? `<p>${esc(a.instruction)}</p>` : ''}</details>`;
  try {
    if (!at) throw new Error('no location');
    const r = await fetch(`https://api.weather.gov/alerts/active?point=${at}`, { headers: { Accept: 'application/geo+json' }, cache: 'no-store', signal: AbortSignal.timeout(20000) });
    if (!r.ok) throw new Error(`HTTP ${r.status}`);
    const list = (await r.json())?.features;
    if (!Array.isArray(list) || !list.every((a) => typeof a?.properties?.event === 'string' && a.properties.event)) throw new Error('unreadable answer');
    const al = list.map(({ properties: p }) => ({ event: p.event, headline: p.headline, description: p.description, instruction: p.instruction, ends: p.ends }));
    const before = store.get(key, null); // an answer to an earlier question can arrive last, and must not replace a newer one
    if (!(before?.at > now && before.at <= Date.now() + 5 * 60e3)) store.set(key, { at: now, al });
    return al.length ? al.map((a) => card(a)).join('') : `<p class="wxok">No active warnings reported. <span>National Weather Service, ${esc(clock(now))}</span></p>`;
  } catch {
    const s = at ? store.get(key, null) : null, seen = num(s?.at) && s.at <= now + 5 * 60e3 && Array.isArray(s.al) ? s : null;
    // A saved warning is kept until its own end time; one without an end time, for a day.
    const kept = (seen?.al ?? []).filter((a) => a && typeof a.event === 'string' && (Date.parse(a.ends) || seen.at + 864e5) > now);
    return `<p class="banner">Weather alerts unavailable. ${kept.length ? 'The saved warnings below may be out of date.' : 'There may be warnings this page can\'t show.'} Check <a href="https://www.weather.gov/lzk/" target="_blank" rel="noopener">weather.gov</a>.</p>`
      + kept.map((a) => card(a, `Saved ${clock(seen.at)} · not currently verified`)).join('');
  }
}

// ---------- Weather, laid out like the Apple apps' WeatherView ----------
const C2F = (c) => c == null ? null : c * 9 / 5 + 32;
const COMPASS = ['N', 'NNE', 'NE', 'ENE', 'E', 'ESE', 'SE', 'SSE', 'S', 'SSW', 'SW', 'WSW', 'W', 'WNW', 'NW', 'NNW'];
const rainP = (p) => { const v = p.probabilityOfPrecipitation?.value; return v != null && v >= 10 ? `${Math.round(v)}%` : null; };
/** A weather glyph for an NWS short forecast (stand-ins for the SF Symbols the Apple apps use). */
function wxIcon(t, day) {
  t = (t || '').toLowerCase();
  const k = t.includes('thunder') ? '⛈' : t.includes('snow') || t.includes('flurr') ? '🌨' : t.includes('sleet') || t.includes('freezing') ? '🌨'
    : t.includes('rain') || t.includes('shower') || t.includes('drizzle') ? '🌧' : t.includes('fog') || t.includes('haze') || t.includes('mist') ? '🌫'
    : t.includes('partly') || t.includes('mostly sunny') || t.includes('mostly clear') ? (day ? '⛅' : '☁') : t.includes('cloud') || t.includes('overcast') ? '☁'
    : t.includes('wind') ? '💨' : day ? '☀' : '🌙';
  return `<span class="wxi">${k}</span>`;
}
export async function weatherTab(id, lat, lon, place = 'at the dam') {
  const w = await tryFeed(`weather/${id}.json`, 600);
  if (!w) return `<div id="alerts"><p class="wxok">Checking for weather alerts…</p></div>${panel('Weather', '<p class="muted">Couldn\'t reach the National Weather Service. Check your connection.</p>', '', 'cloud')}`;
  // A saved forecast can be hours or days old, so everything here is judged by the clock: an observation more than 3 hours old says
  // so, one from yesterday isn't shown, and hours and days that are over are left out. The forecast says how old it is in the same way.
  const now = Date.now(), seenAt = Date.parse(w.observation?.timestamp), o = now - seenAt < 864e5 ? w.observation : {}, seen = o.timestamp ? gaugeSeen(seenAt / 1000) : null;
  const fc = forecastAge(w.generated_at), old = forecastNote(w.generated_at);
  const ahead = (l, length) => (l || []).filter((p, i) => !fc.gone && (Date.parse(l[i + 1]?.startTime) || Date.parse(p.startTime) + length) > now), hourList = ahead(w.hourly, 36e5);
  const t = C2F(o.temperature?.value);
  const ws = o.windSpeed?.value != null ? o.windSpeed.value / 1.609 : null;
  const gust = o.windGust?.value != null ? `, gusts ${Math.round(o.windGust.value / 1.609)}` : '';
  const dir = o.windDirection?.value != null ? COMPASS[Math.round(o.windDirection.value / 22.5) % 16] + ' ' : '';
  const wind = ws == null ? 'Wind –' : ws < 1 ? 'Calm' : `${dir}${Math.round(ws)} mph${gust}`;
  const st = w.station || {};
  const next = hourList[0];
  const current = panel(seen && !seen.late ? 'Right now' : 'Last observation', `<div class="wxnow"><div><b class="bigt">${t != null ? Math.round(t) + '°' : '–'}</b><p>${esc(o.textDescription || '')}</p></div>
    <div class="wxst"><p>${icon('waves')}${esc(wind)}</p><p>${icon('drop')}${o.relativeHumidity?.value != null ? Math.round(o.relativeHumidity.value) + '% humidity' : '–'}</p><p>${icon('gauge')}${o.barometricPressure?.value ? (o.barometricPressure.value / 3386.39).toFixed(2) + ' inHg' : '–'}</p></div></div>
    <p class="${seen && !seen.late ? 'seen' : 'unk'}">${esc(seen ? seen.text : 'No recent observation')}</p>
    ${next ? `<p class="nextline">${icon('clock')}Next hours: ${esc(next.shortForecast)}${rainP(next) ? `, ${rainP(next)} chance of rain` : ''}</p>${old}` : ''}`,
    st.id ? `${st.name} (${st.id}), ${Math.round(st.miles)} mi away` : st.name || '', 'thermo');
  const pairs = [];
  const d = ahead(w.daily, 12 * 36e5);
  for (let i = 0; i < d.length && pairs.length < 7;) {
    if (d[i].isDaytime) { pairs.push([d[i], d[i + 1] && !d[i + 1].isDaytime ? d[i + 1] : null]); i += 2; } else { pairs.push([d[i], null]); i += 1; }
  }
  const daily = panel('Next 7 days', `${old}<div class="wxdays">${pairs.map(([a, n]) => `<div class="wxday">${wxIcon(a.shortForecast, a.isDaytime)}<div><p class="dh"><b>${esc(a.name)}</b><span>${a.temperature}°${n ? ` / ${n.temperature}°` : ''}</span></p>
    <p>${esc(a.shortForecast)}</p><small>Wind ${esc(a.windDirection)} ${esc(a.windSpeed)}${rainP(a) ? ` · rain ${rainP(a)}` : ''}</small></div></div>`).join('') || '<p class="muted">Forecast unavailable</p>'}</div>`, '', 'calendar');
  const hourly = panel('Next 24 hours', `${old}<div class="hours">${hourList.slice(0, 24).map((h) => `<div class="hr"><span>${esc(hourLabel(central(new Date(h.startTime)).hour))}</span>${wxIcon(h.shortForecast, h.isDaytime)}<b>${h.temperature}°</b><small>${rainP(h) ? '☂︎ ' + rainP(h) : '&nbsp;'}</small><em>${esc(`${h.windDirection} ${String(h.windSpeed).replace(' mph', '')}`)}</em></div>`).join('') || '<p class="muted">Forecast unavailable</p>'}</div>
    ${note('☂︎ chance of rain · wind direction and mph')}`, `NWS hourly forecast ${place}`, 'clock');
  const radar = panel('Radar', `<div id="radar" class="radar"><p class="muted">Loading radar…</p></div>
    <div class="row"><b>${w.radar_station ? link(`https://radar.weather.gov/station/${w.radar_station.toLowerCase()}/standard`, `NWS radar (${w.radar_station})`) : ''}</b><span></span><em>Orange line: ${id === 'spring_river' || id === 'ouachita' ? 'the river' : 'the tailwater'}</em></div>
    <p class="note">Radar: <a href="https://www.nssl.noaa.gov/projects/mrms/" target="_blank" rel="noopener">NOAA MRMS</a> (National Weather Service radar mosaic)</p>`, 'Latest, or play the last 2 hours', 'cloud');
  return `<div id="alerts"><p class="wxok">Checking for weather alerts…</p></div><div class="wxgrid"><div class="wa">${current}</div><div class="wr">${radar}</div><div class="wd2">${daily}</div></div><div class="wh">${hourly}</div>
    <p class="note"><a href="https://www.weather.gov" target="_blank" rel="noopener">Forecasts, observations and alerts: National Weather Service (weather.gov)</a><br>Conditions are from the nearest reporting station, which may be some miles from the river. Mountains and valleys can differ.</p>`;
}

// ---------- USGS gauges (server copy) ----------
const PARAM = { '00060': ['Flow', 'cfs', 0], '00065': ['Stage', 'ft', 2], '00010': ['Water temp', '°F', 1], '62614': ['Lake level', 'ft', 2], '62615': ['Lake level', 'ft', 2] };
export async function gaugesPanel(gauges) {
  if (!gauges?.length) return '';
  const files = await Promise.all(gauges.map((g) => tryFeed(`gauges/${g.usgs}.json`, 600)));
  const rows = gauges.map((g, i) => {
    const s = files[i]?.series || {};
    const vals = Object.entries(s).filter(([k, v]) => PARAM[k] && v.length).map(([k, v]) => {
      const [t, raw] = v[v.length - 1];
      const val = k === '00010' ? C2F(raw) : raw;
      return `<span class="gv"><small>${PARAM[k][0]}</small><b>${fmt(val, PARAM[k][2])}<small> ${PARAM[k][1]}</small></b></span>`;
    }).join('');
    const last = Math.min(...Object.entries(s).filter(([k, v]) => PARAM[k] && v.length).map(([, v]) => v[v.length - 1][0])); // the oldest of the values shown
    return `<div class="gauge"><b>${esc(g.name)}</b>${g.note ? `<p class="note">${esc(g.note)}</p>` : ''}<div>${vals || '<span class="muted">No recent readings</span>'}</div>${vals ? `<p class="note"><span class="${gaugeSeen(last).late ? 'unk' : ''}">${esc(gaugeSeen(last).text)}</span> · ${link(`https://waterdata.usgs.gov/monitoring-location/USGS-${g.usgs}/`, `USGS ${g.usgs}`)}</p>` : ''}</div>`;
  }).join('');
  return panel('River gauges', rows, 'U.S. Geological Survey');
}

/** Water temperature now vs. normal for this date. */
export async function waterTempPanel(id) {
  const wt = await tryFeed(`water_temp/${id}.json`, 3600);
  if (!wt?.sites?.length) return '';
  const files = await Promise.all(wt.sites.map((s) => tryFeed(`gauges/${s.usgs}.json`, 600)));
  const now = new Date();
  const doy = Math.min(364, Math.floor((now - new Date(now.getFullYear(), 0, 0)) / 864e5) - 1);
  const rows = wt.sites.map((s, i) => {
    const pts = files[i]?.series?.['00010'] || [];
    const cur = pts.length ? C2F(pts[pts.length - 1][1]) : null, seen = pts.length ? gaugeSeen(pts[pts.length - 1][0]) : null;
    const n = s.normal_by_doy?.[doy];
    return `<div class="gauge"><b>${esc(s.name)}</b><div><span class="gv"><small>${seen?.late ? 'Last reading' : 'Now'}</small><b>${cur != null ? fmt(cur, 1) + '<small> °F</small>' : '–'}</b></span>${n ? `<span class="gv"><small>Normal today</small><b>${fmt(n[0], 0)}–${fmt(n[2], 0)}<small> °F</small></b></span>` : ''}</div>${seen ? `<p class="note"><span class="${seen.late ? 'unk' : ''}">${esc(seen.text)}</span></p>` : ''}</div>`;
  }).join('');
  return panel('Water temperature', rows + note(wt.note || `Normal range = 10th to 90th percentile for this date${wt.sites[0].years ? ', ' + wt.sites[0].years : ''}. ${wt.source || ''}`));
}
