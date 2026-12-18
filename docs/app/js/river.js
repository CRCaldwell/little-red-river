// Dam tabs: Now, Schedule, Generation (forecast), Lake, Weather; plus gauges for the no-schedule trout waters.
import { esc, fmt, pct, risk, dayLabel, hourLabel, timeLabel, central, todayStr, panel, note, link, tryFeed, ago } from './util.js';
import { nextGeneration, windowSummary, genStatus, statusText, statusIcon, hours } from './gen.js';
import { icon } from './icons.js';

export const statusPill = (s, extra = '') => `<span class="pill s-${s}">${icon(statusIcon[s])}${esc(statusText[s])}${extra ? ' · ' + esc(extra) : ''}</span>`;

/** Today and tomorrow, hour by hour (the Apple apps' TwoDayStrip): SWPA's schedule where posted (solid),
 *  otherwise our likely units (faded). Bar height = units; past hours dimmed; white line = now. */
export function twoDayStrip(f, { big = false } = {}) {
  const t = todayStr();
  const d = central();
  const tm = new Date(Date.UTC(+t.slice(0, 4), +t.slice(5, 7) - 1, +t.slice(8, 10) + 1)).toISOString().slice(0, 10);
  const day = (date) => {
    const s = (f.schedule || []).find((x) => x.date === date)?.scheduled_mw;
    if (s?.length === 24) return s.map((mw) => ({ u: mw >= f.dam.unit_mw / 2 ? Math.max(1, Math.round(mw / f.dam.unit_mw)) : 0, sched: true }));
    const lu = (f.forecast || []).find((x) => x.date === date)?.likely_units;
    if (lu?.length === 24) return lu.map((u) => ({ u, sched: false }));
    return Array.from({ length: 24 }, () => ({ u: 0, sched: false }));
  };
  const cells = [...day(t), ...day(tm)];
  const top = Math.max(1, f.dam.units);
  const bh = big ? 54 : 22;
  const bars = cells.map((c, i) => {
    const h = c.u > 0 ? 6 + bh * Math.min(1, c.u / top) : 3;
    const tip = `${i < 24 ? 'Today' : 'Tomorrow'} ${hourLabel(i % 24)}: ${c.u ? `${c.u} unit${c.u === 1 ? '' : 's'}${c.sched ? ' scheduled' : ' likely'}` : 'off'}`;
    return `<i class="${c.u ? (c.sched ? 'on' : 'lk') : ''}${i < d.hour ? ' past' : ''}${i === d.hour ? ' now' : ''}" style="height:${h}px" title="${esc(tip)}">${big && c.u ? `<span>${c.u}</span>` : ''}</i>${i === 23 ? '<s></s>' : ''}`;
  }).join('');
  const strip = `<div class="tds${big ? ' big' : ''}" style="height:${bh + 8}px">${bars}</div>`;
  if (!big) return `${strip}<div class="tds-l"><span>Today</span><span>Tomorrow <em><b>solid = SWPA schedule · </b>faded = likely</em></span></div>`;
  const labels = [0, 6, 12, 18, 24, 30, 36, 42].map((i) => `<span style="left:${(i / 48) * 100}%" class="${i % 24 ? (i % 12 ? 'minor' : '') : 'day'}">${i % 24 ? hourLabel(i % 24) : i ? 'Tomorrow' : 'Today'}</span>`).join('');
  return `${strip}<div class="tds-h">${labels}</div>
    <div class="legend tds-key"><span><i class="sq"></i>SWPA schedule</span><span><i class="sq lk"></i>Likely (our forecast)</span><span><i class="bar now"></i>Now</span><span class="muted">Bar height = units running</span></div>`;
}

const stat = (label, value, unit, sub = '', ic = '') => `<div class="stat"><div class="l">${ic ? icon(ic) : ''}${esc(label)}</div><div class="v">${value}<small>${esc(unit)}</small></div>${sub ? `<div class="n">${esc(sub)}</div>` : ''}</div>`;

/** 24 cells for one day: scheduled MW per hour (solid) with actual MWh (outline) when known. */
function dayStrip(f, day, { labels = true, nowHour = null } = {}) {
  const sched = day?.scheduled_mw || [];
  const act = day?.actual_mwh || [];
  const cap = f.dam.units * f.dam.unit_mw;
  const cells = Array.from({ length: 24 }, (_, h) => {
    const mw = sched[h], a = act[h];
    const units = mw != null ? mw / f.dam.unit_mw : null;
    const cls = mw == null ? 'na' : mw >= f.dam.unit_mw / 2 ? 'on' : mw > 0 ? 'min' : 'off';
    const hgt = mw == null ? 0 : Math.max(mw > 0 ? 12 : 0, Math.min(100, (mw / cap) * 100));
    const ah = a == null ? null : Math.min(100, (a / cap) * 100);
    const tip = `${hourLabel(h)}: ${mw == null ? 'no schedule' : `${mw} MW scheduled${units >= 0.5 ? ` (~${Math.round(units)} unit${Math.round(units) === 1 ? '' : 's'})` : ''}`}${a != null ? `, ${fmt(a)} MWh actual` : ''}`;
    return `<div class="cell ${cls}${nowHour === h ? ' now' : ''}" title="${esc(tip)}"><b style="height:${hgt}%"></b>${ah != null ? `<u style="bottom:${ah}%"></u>` : ''}</div>`;
  }).join('');
  const lab = labels ? `<div class="strip-labels">${[0, 6, 12, 18].map((h) => `<span style="left:${(h / 24) * 100}%">${hourLabel(h)}</span>`).join('')}</div>` : '';
  return `<div class="strip">${cells}</div>${lab}`;
}

function genChart(rows, f) {
  const max = Math.max(f.dam.units * f.dam.unit_mw, ...rows.map((r) => r.gen || 0));
  const n = rows.length;
  const bars = rows.map((r, i) => {
    const v = r.gen || 0;
    const hgt = (v / max) * 100;
    return `<rect x="${(i / n) * 100}%" y="${100 - hgt}%" width="${(100 / n) * 0.85}%" height="${hgt}%" class="${v > 0 ? 'on' : 'off'}"><title>${esc(timeLabel(r.start))}: ${fmt(v)} MWh</title></rect>`;
  }).join('');
  const days = rows.map((r, i) => (central(new Date(r.start)).hour === 0 ? `<span style="left:${(i / n) * 100}%">${esc(dayLabel(central(new Date(r.start)).date))}</span>` : '')).join('');
  if (!rows.some((r) => (r.gen || 0) > 0)) return `<p class="muted">No generation in the last ${Math.round(n / 24) * 24 || n} hours.</p>`;
  return `<svg class="bars" preserveAspectRatio="none" viewBox="0 0 100 100" width="100%" height="140">${bars}</svg><div class="strip-labels">${days}</div><p class="note">Scale: ${f.dam.units} units = ${f.dam.units * f.dam.unit_mw} MWh per hour.</p>`;
}

export function nowTab(f, id) {
  const c = f.current || {};
  const today = (f.schedule || []).find((d) => d.date === todayStr());
  const tomorrow = (f.schedule || []).find((d) => d.date > todayStr());
  const w = nextGeneration(f);
  const st = genStatus(f);
  const last48 = hours(f).slice(-48);
  const outlook = (f.forecast || []).slice(0, 4).map((d) => `<div class="row"><b>${esc(dayLabel(d.date))}</b><i class="dot" style="background:${risk(d.p_generate)}"></i><span>${esc(outlookLine(d))}</span><em>${pct(d.p_generate)}</em></div>`).join('');
  const end = c.hour_start ? new Date(new Date(c.hour_start).getTime() + 3600e3).toISOString() : null;
  const fr = f.fly_report;
  const fl = (st === 'on' ? fr?.generation : fr?.low_water) || [];
  return `
  <div id="alerts"></div>
  <div class="stats">
    ${stat('Release', fmt(c.release_cfs), 'cfs', `Turbine ${fmt(c.turbine_cfs)} · spill ${fmt(c.spill_cfs)}`, 'waves')}
    ${stat('Units', fmt(c.units_equiv, 1), `of ${f.dam.units}`, c.gen_mwh != null ? `${fmt(c.gen_mwh)} MWh this hour` : '', 'bolt')}
    ${stat('Lake', fmt(c.lake_ft, 2), 'ft', c.lake_vs_top_conservation_ft != null ? `${c.lake_vs_top_conservation_ft >= 0 ? '+' : ''}${fmt(c.lake_vs_top_conservation_ft, 1)} ft vs. full pool` : '', 'ruler')}
    ${stat('Tailwater', fmt(c.tailwater_ft, 2), 'ft', 'Stage below the dam', 'gauge')}
  </div>
  ${panel('Today and tomorrow', `<p class="nextline">${icon('clock')}Next: ${esc(windowSummary(w))}</p>${twoDayStrip(f, { big: true })}`, `Readings for the hour ending ${timeLabel(end)}`, 'calendar')}
  <div class="cols">
    ${panel('Last 48 hours', genChart(last48, f), 'Generation, MWh per hour', 'timeline')}
    <div>
      ${outlook ? panel('Next few days', outlook + note('Chance of generation, from our generation outlook.'), '', 'sun') : ''}
      ${fr ? panel('On the water', `${fr.hot_fly ? `<p><span class="tag hot">${icon('star')} ${esc((fr.hot_fly.label || 'Hot fly').toUpperCase())}</span> <b>${esc(fr.hot_fly.name || fr.hot_fly.title || '')}</b> ${esc(fr.hot_fly.size ? '#' + fr.hot_fly.size : '')}</p>` : ''}
        ${fl.length ? `<p class="kicker">${st === 'on' ? 'Flies to try · generation' : 'Flies to try · low water'}</p><p>${esc(fl.slice(0, 3).map((x) => `${x.name}${x.size ? ' #' + x.size : ''}`).join(' · '))}</p>` : ''}
        <p><a href="#/r/${esc(id)}/report">Flies, hatches and reports ›</a></p>`, '', 'fish') : ''}
    </div>
  </div>
  <div id="watertemp"></div>`;
}

function outlookLine(d) {
  const w = d.gen_window;
  if (w && (d.unit_hours ?? 0) > 0) return `Likely ${w.max_units} unit${w.max_units === 1 ? '' : 's'}, ${hourLabel(w.start_hour)}–${hourLabel(w.end_hour % 24)}`;
  if (d.likely_units) return 'Likely no generation';
  return d.p_generate >= 0.5 ? 'Generation likely' : d.p_generate >= 0.2 ? 'Possible generation' : 'Likely calm';
}

export function scheduleTab(f) {
  const days = [...(f.schedule || [])].sort((a, b) => b.date.localeCompare(a.date));
  const t = todayStr();
  const rows = days.map((d) => {
    const sched = d.scheduled_mwh ?? (d.scheduled_mw || []).reduce((a, b) => a + b, 0);
    const actual = (d.actual_mwh || []).filter((v) => v != null);
    const actSum = actual.reduce((a, b) => a + b, 0);
    return `<div class="sched-day${d.date === t ? ' today' : ''}">
      <div class="sched-head"><b>${esc(dayLabel(d.date, true))}</b><span class="muted">${fmt(sched)} MWh planned${actual.length ? ` · ${fmt(actSum)} MWh actual${d.date === t ? ' so far' : ''}` : ''}${d.versions > 1 ? ` · revised ${d.versions - 1}×` : ''}</span></div>
      ${dayStrip(f, d, { nowHour: d.date === t ? central().hour : null, labels: d.date === t })}
    </div>`;
  }).join('');
  return panel('SWPA generation schedule', rows || '<p class="muted">No schedules yet.</p>' + '',
    'Southwestern Power Administration posts the next day\'s schedule each afternoon (weekend and Monday on Friday).')
    + note('Solid bars: scheduled MW. Lines: metered MWh. Revisions are archived hourly by our server.');
}

export function forecastTab(f) {
  const meta = f.forecast_meta || {};
  const bt = meta.backtest || {};
  const days = (f.forecast || []).map((d) => {
    const cells = (d.hourly_p || []).map((p, h) => {
      const u = d.likely_units?.[h] ?? 0;
      return `<div class="cell fc" title="${esc(`${hourLabel(h)}: ${pct(p)} chance${u ? `, likely ${u} unit${u === 1 ? '' : 's'}` : ''}`)}"><b style="height:${Math.max(4, p * 100)}%;background:${risk(p)}"></b>${u ? `<span>${u}</span>` : ''}</div>`;
    }).join('');
    return `<div class="sched-day"><div class="sched-head"><b>${esc(dayLabel(d.date, true))}</b><span class="muted">${pct(d.p_generate)} chance · ${esc(outlookLine(d))}</span></div><div class="strip">${cells}</div></div>`;
  }).join('');
  const usace = (f.usace_release_forecast || []).map((r) => `<div class="row"><b>${esc(dayLabel(r.date))}</b><span>${fmt(r.release_cfs)} cfs average release</span><em>≈ ${fmt(r.approx_unit_hours, 1)} unit-hours</em></div>`).join('');
  const rain = (f.rain_forecast || []).map((r) => `<div class="row"><b>${esc(dayLabel(r.date))}</b><span>${fmt(r.rain_in, 2)} in</span><em>${r.pop ?? '–'}%</em></div>`).join('');
  return panel('Generation outlook, next 7 days', days + `<div class="strip-labels">${[0, 6, 12, 18].map((h) => `<span style="left:${(h / 24) * 100}%">${hourLabel(h)}</span>`).join('')}</div>`
      + note('Bar height and colour: chance of generation each hour. Numbers: the most likely unit count. Once SWPA posts a schedule, trust the Schedule tab over this.'))
    + `<div class="cols">${usace ? panel('Corps release forecast', usace, 'Daily average release published by the Corps') : ''}${rain ? panel('Rain forecast', rain, 'National Weather Service, at the lake') : ''}</div>`
    + (bt.day_accuracy ? panel('How good is the outlook?', `<p>Tested on ${fmt(bt.days_scored)} past days (${esc(bt.test_period || '')}): it called generate / no-generate correctly <b>${pct(bt.day_accuracy)}</b> of the time, versus ${pct(bt.day_accuracy_always_yes)} for always guessing "yes".</p>`, `Model trained through ${meta.trained_through || '–'}`) : '');
}

export function lakeTab(f) {
  const rows = hours(f).filter((r) => r.lake != null);
  if (!rows.length) return '<p class="muted">No lake readings.</p>';
  const vals = rows.map((r) => r.lake);
  const top = f.dam.top_conservation_ft;
  const lo = Math.min(...vals, top) - 0.5, hi = Math.max(...vals, top) + 0.5;
  const n = rows.length;
  const pts = rows.map((r, i) => `${((i / (n - 1)) * 100).toFixed(2)},${(100 - ((r.lake - lo) / (hi - lo)) * 100).toFixed(2)}`).join(' ');
  const ty = 100 - ((top - lo) / (hi - lo)) * 100;
  const first = vals[0], last = vals[vals.length - 1];
  return `<div class="stats">${stat('Lake level', fmt(last, 2), 'ft', timeLabel(rows[rows.length - 1].start))}${stat('Full pool', fmt(top, 2), 'ft', 'Top of conservation pool')}${stat('vs. full pool', `${last - top >= 0 ? '+' : ''}${fmt(last - top, 2)}`, 'ft')}${stat('30-day change', `${last - first >= 0 ? '+' : ''}${fmt(last - first, 2)}`, 'ft')}</div>`
    + panel('Last 30 days', `<svg class="line" viewBox="0 0 100 100" preserveAspectRatio="none" width="100%" height="180"><line x1="0" x2="100" y1="${ty}" y2="${ty}" class="ref"/><polyline points="${pts}"/></svg>
      <div class="axis"><span>${fmt(hi, 1)} ft</span><span>${fmt(lo, 1)} ft</span></div>`, 'Dashed line: top of the conservation (full) pool. Flood pool tops out at ' + fmt(f.dam.top_flood_ft, 1) + ' ft.');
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

/** Live NWS alerts for a point (the Apple apps' AlertsBanner). */
export async function alertsBanner(lat, lon) {
  if (lat == null) return '';
  try {
    const r = await fetch(`https://api.weather.gov/alerts/active?point=${lat.toFixed(4)},${lon.toFixed(4)}`, { headers: { Accept: 'application/geo+json' } });
    if (!r.ok) return '';
    const al = (await r.json()).features || [];
    return al.map((a) => `<details class="alertban">${icon('alert')}<summary><b>${esc(a.properties.event)}</b><span>${esc(a.properties.headline || '')}</span></summary><p>${esc(a.properties.description || '')}</p>${a.properties.instruction ? `<p>${esc(a.properties.instruction)}</p>` : ''}</details>`).join('');
  } catch { return ''; }
}

// ---------- Weather (server copy of NWS; alerts read live) ----------
const C2F = (c) => c == null ? null : c * 9 / 5 + 32;
export async function weatherTab(id, lat, lon) {
  const w = await tryFeed(`weather/${id}.json`, 600);
  let alerts = [];
  if (lat != null) {
    try {
      const r = await fetch(`https://api.weather.gov/alerts/active?point=${lat.toFixed(4)},${lon.toFixed(4)}`, { headers: { Accept: 'application/geo+json' } });
      if (r.ok) alerts = (await r.json()).features || [];
    } catch { /* offline: show the rest */ }
  }
  if (!w) return '<p class="muted">Weather is unavailable right now.</p>';
  const o = w.observation || {};
  const t = C2F(o.temperature?.value), wind = o.windSpeed?.value != null ? o.windSpeed.value / 1.609 : null;
  const al = alerts.map((a) => `<div class="alert"><b>${esc(a.properties.event)}</b><p>${esc(a.properties.headline || '')}</p><details><summary>Details</summary><p>${esc(a.properties.description || '')}</p>${a.properties.instruction ? `<p>${esc(a.properties.instruction)}</p>` : ''}</details></div>`).join('');
  const hourly = (w.hourly || []).slice(0, 24).map((h) => `<div class="hr"><span>${esc(hourLabel(central(new Date(h.startTime)).hour))}</span><b>${h.temperature}°</b><small>${h.probabilityOfPrecipitation?.value ? h.probabilityOfPrecipitation.value + '%' : ''}</small><em>${esc(h.shortForecast)}</em></div>`).join('');
  const daily = (w.daily || []).map((d) => `<div class="row wx"><b>${esc(d.name)}</b><span>${esc(d.shortForecast)}</span><em>${d.isDaytime ? 'High' : 'Low'} ${d.temperature}°${d.probabilityOfPrecipitation?.value ? ` · ${d.probabilityOfPrecipitation.value}%` : ''}</em></div>`).join('');
  return (al ? panel('Weather alerts', al) : '')
    + `<div class="stats">${stat('Now', t != null ? fmt(t) : '–', '°F', o.textDescription || '')}${stat('Wind', wind != null ? fmt(wind) : '–', 'mph', o.windGust?.value ? `gusts ${fmt(o.windGust.value / 1.609)}` : '')}${stat('Humidity', fmt(o.relativeHumidity?.value), '%')}${stat('Pressure', o.barometricPressure?.value ? fmt(o.barometricPressure.value / 3386.39, 2) : '–', 'inHg')}</div>`
    + note(`Observed at ${w.station?.name || ''} (${fmt(w.station?.miles, 0)} mi away), ${timeLabel(o.timestamp)}.`)
    + panel('Next 24 hours', `<div class="hours">${hourly}</div>`)
    + panel('7-day forecast', daily)
    + (w.radar_station ? `<p>${link(`https://radar.weather.gov/station/${w.radar_station}/standard`, `Open NWS radar (${w.radar_station}) ›`)}</p>` : '')
    + note(`${w.source || 'National Weather Service'} · updated ${ago(w.generated_at)}`);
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
    const last = Object.values(s).flat().reduce((m, p) => Math.max(m, p[0]), 0);
    return `<div class="gauge"><b>${esc(g.name)}</b>${g.note ? `<p class="note">${esc(g.note)}</p>` : ''}<div>${vals || '<span class="muted">No recent readings</span>'}</div>${last ? `<p class="note">${esc(timeLabel(new Date(last * 1000).toISOString()))} · ${link(`https://waterdata.usgs.gov/monitoring-location/USGS-${g.usgs}/`, `USGS ${g.usgs}`)}</p>` : ''}</div>`;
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
    const cur = pts.length ? C2F(pts[pts.length - 1][1]) : null;
    const n = s.normal_by_doy?.[doy];
    return `<div class="gauge"><b>${esc(s.name)}</b><div><span class="gv"><small>Now</small><b>${cur != null ? fmt(cur, 1) + '<small> °F</small>' : '–'}</b></span>${n ? `<span class="gv"><small>Normal today</small><b>${fmt(n[0], 0)}–${fmt(n[2], 0)}<small> °F</small></b></span>` : ''}</div></div>`;
  }).join('');
  return panel('Water temperature', rows + note(wt.note || `Normal range = 10th to 90th percentile for this date${wt.sites[0].years ? ', ' + wt.sites[0].years : ''}. ${wt.source || ''}`));
}
