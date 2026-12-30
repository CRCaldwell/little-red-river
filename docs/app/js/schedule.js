// Schedule and Generation tabs, laid out like the Apple apps (ScheduleView.swift, ForecastView.swift).
import { esc, fmt, pct, risk, hourLabel, central, todayStr, addDays, panel, note } from './util.js';
import { icon } from './icons.js';
import { checkFeed, stretches, dayHours, calmHours, known, sum, dayGap, scheduleCheck, forecastNote, daysAhead } from './gen.js';

const WEEK_RANGE = [-2, 1];
const dt = (d) => { const [y, m, n] = d.split('-').map(Number); return new Date(Date.UTC(y, m - 1, n, 12)); };
const fmtD = (d, o) => dt(d).toLocaleDateString('en-US', { timeZone: 'UTC', ...o });
const longDate = (d) => fmtD(d, { weekday: 'long', month: 'long', day: 'numeric' });

/** The seven dates (Sunday first) of the week `off` weeks from this one. */
function week(off) {
  const t = todayStr();
  const sunday = addDays(t, -dt(t).getUTCDay() + 7 * off);
  return Array.from({ length: 7 }, (_, i) => addDays(sunday, i));
}
const weekTitle = (o) => (o === 0 ? 'This week' : o === 1 ? 'Next week' : o === -1 ? 'Last week' : `${-o} weeks ago`);

export function scheduleTab(f) {
  return '<div id="sched" class="tab"></div>';
}

/** Interactive: week arrows, day buttons, swipe. State lives in the closure. */
export function wireSchedule(el, raw, id) {
  const f = checkFeed(raw);
  const root = el.querySelector('#sched');
  const days = Object.fromEntries(f.schedule.map((d) => [d.date, d]));
  const mwOf = (d) => (days[d] && known(days[d].scheduled_mw) ? days[d].scheduled_mw : null); // may hold nulls: hours SWPA's page didn't give us
  let off = 0;
  let sel = todayStr();

  const go = (o) => {
    if (o < WEEK_RANGE[0] || o > WEEK_RANGE[1] || o === off) return;
    off = o;
    const w = week(o);
    sel = w.includes(todayStr()) ? todayStr() : o > 0 ? w[0] : w[6];
    draw();
  };

  function draw() {
    const t = todayStr();
    const w = week(off);
    const nextPosted = week(off + 1).some((d) => d > t && mwOf(d));
    const btns = w.map((d) => {
      const m = mwOf(d);
      const tot = m ? sum(m) : null;
      const holes = m && known(m) < 24;
      return `<button class="wd${d === sel ? ' on' : ''}${tot == null && d > t && d !== sel ? ' dim' : ''}" data-d="${d}" aria-pressed="${d === sel}" aria-label="${esc(`${longDate(d)}, ${tot == null ? (d > t ? 'no schedule posted yet' : 'no schedule saved') : tot > 0 ? `${holes ? 'at least ' : ''}${fmt(tot)} MWh scheduled` : holes ? 'schedule incomplete' : d >= t && scheduleCheck(f, d)?.old ? 'schedule not verified' : 'no generation scheduled'}`)}">
        <small>${d === t ? 'TODAY' : fmtD(d, { weekday: 'short' }).toUpperCase()}</small><b>${dt(d).getUTCDate()}</b><em class="${tot > 0 ? 'g' : ''}">${tot == null ? '–' : tot > 0 ? `${holes ? '≥' : ''}${fmt(tot)}<span> MWh</span>` : holes || (d >= t && scheduleCheck(f, d)?.old) ? '?' : 'none'}</em></button>`;
    }).join('');
    const m = mwOf(sel);
    const day = days[sel];
    let body;
    if (m) {
      const chk = sel >= t ? scheduleCheck(f, sel) : null; // a day that is over can no longer change
      body = `${chk ? `<p class="${chk.old ? 'banner' : 'note'}">${esc(chk.text)}</p>` : ''}<div class="cols">${chartPanel(m, day)}${tablePanel(m, day, f.dam.unit_mw)}</div>${reliability(f)}
        <p><button id="share">${icon('out')} Share this day's schedule</button></p>`;
    } else {
      body = panel(longDate(sel), noSchedule(sel, f), '', 'calendar') + reliability(f);
    }
    root.innerHTML = `<div class="weekhead"><button class="arrow" id="wprev" aria-label="Previous week" ${off <= WEEK_RANGE[0] ? 'disabled' : ''}>${icon('back')}</button>
      <div><b>${weekTitle(off)}</b><small>${fmtD(w[0], { month: 'short', day: 'numeric' })} – ${fmtD(w[6], { month: 'short', day: 'numeric' })}</small></div>
      <button class="arrow next" id="wnext" aria-label="${nextPosted ? 'Next week, schedule posted' : 'Next week'}" ${off >= WEEK_RANGE[1] ? 'disabled' : ''}>${icon('back')}${nextPosted ? '<i></i>' : ''}</button></div>
      <div class="weekdays">${btns}</div>${body}`;
    root.querySelector('#wprev').onclick = () => go(off - 1);
    root.querySelector('#wnext').onclick = () => go(off + 1);
    root.querySelectorAll('.wd').forEach((b) => { b.onclick = () => { sel = b.dataset.d; draw(); }; });
    const sh = root.querySelector('#share');
    if (sh) sh.onclick = () => share(f, sel, m);
  }

  // Swipe the day strip left for next week, right for last week.
  let x0 = null, y0 = null;
  root.addEventListener('touchstart', (e) => { if (e.target.closest('.weekdays')) { x0 = e.touches[0].clientX; y0 = e.touches[0].clientY; } }, { passive: true });
  root.addEventListener('touchend', (e) => {
    if (x0 == null) return;
    const dx = e.changedTouches[0].clientX - x0, dy = e.changedTouches[0].clientY - y0;
    x0 = null;
    if (Math.abs(dx) > Math.max(40, Math.abs(dy))) go(off + (dx < 0 ? 1 : -1));
  });
  draw();
}

function noSchedule(sel, f) {
  const t = todayStr();
  const gap = sel >= t ? `<p class="unk">${esc(dayGap(f, sel))}.</p>` : '';
  if (!f.schedule.length && sel >= t) return `<p class="big">Schedule unavailable</p><p class="muted">This does not mean the dam will be off. The app checks again every time it refreshes.</p>${gap}`;
  if (sel > t) {
    return `<p class="big">No schedule posted yet</p><p class="muted">SWPA usually posts each day's schedule the day before, and posts the weekend and Monday on Friday. The app checks SWPA every time it refreshes.</p>
      ${gap}<p class="muted">See the Generation tab for the hour-by-hour odds.</p>`;
  }
  if (sel === t) return `<p class="big">SWPA hasn't posted today's schedule yet.</p><p class="muted">Check back later, or see the Generation tab for our forecast.</p>${gap}`;
  return `<p class="muted">No SWPA schedule saved for this day. SWPA overwrites each day's page a week later, and this app only has the days it saved.</p>`;
}

const flatHours = (n) => Array.from({ length: n }, (_, h) => h);

/** Scheduled MW (wide, orange) with the Corps' metered value (narrow, blue) over it. An hour nobody has reported is a
 *  full-height grey block, wide for the schedule and narrow for the meter, so it can't be read as zero. */
function chartPanel(m, day) {
  const act = day?.actual_mwh || [];
  const max = Math.max(1, ...m.filter((v) => v != null), ...act.filter((v) => v != null));
  const nice = Math.ceil(max / 20) * 20;
  const W = 360, H = 220, L = 30, B = 20, cw = (W - L) / 24;
  const y = (v) => (H - B) - (v / nice) * (H - B - 8);
  const isToday = (day?.date || '') === todayStr();
  let s = '';
  for (let g = 0; g <= 4; g++) { const v = (nice / 4) * g; s += `<line x1="${L}" x2="${W}" y1="${y(v)}" y2="${y(v)}" class="grid"/><text x="${L - 4}" y="${y(v) + 4}" text-anchor="end">${fmt(v)}</text>`; }
  for (let h = 0; h < 24; h += 3) s += `<text x="${L + cw * (h + 0.5)}" y="${H - 4}" text-anchor="middle">${hourLabel(h)}</text>`;
  // Only an hour that has ended can lack a metered reading.
  const over = isToday ? central().hour : day && day.date < todayStr() ? 24 : 0;
  const unread = flatHours(over).filter((h) => act[h] == null);
  const gap = (h, at, w, what) => `<rect class="na" x="${L + cw * (h + at)}" width="${cw * w}" y="${y(nice)}" height="${y(0) - y(nice)}"><title>${hourLabel(h)}: ${what}</title></rect>`;
  m.forEach((v, h) => { if (v == null) s += gap(h, 0.08, 0.84, 'schedule missing'); });
  m.forEach((v, h) => { if (v > 0) s += `<rect class="sw" x="${L + cw * (h + 0.08)}" width="${cw * 0.84}" y="${y(v)}" height="${y(0) - y(v)}"><title>${hourLabel(h)}: ${v} MW scheduled</title></rect>`; });
  act.forEach((v, h) => { if (v != null && v > 0) s += `<rect class="ac" x="${L + cw * (h + 0.34)}" width="${cw * 0.32}" y="${y(v)}" height="${y(0) - y(v)}"><title>${hourLabel(h)}: ${fmt(v)} MWh metered</title></rect>`; });
  // Over the scheduled bar, so a run on the schedule never hides that its reading is missing.
  unread.forEach((h) => { s += gap(h, 0.34, 0.32, 'no metered reading'); });
  if (isToday) { const h = central().hour; s += `<line class="nowl" x1="${L + cw * (h + 0.5)}" x2="${L + cw * (h + 0.5)}" y1="4" y2="${H - B}"/>`; }
  const metered = act.filter((v) => v != null);
  const missing = 24 - known(m);
  const sel = day?.date || todayStr();
  return panel(longDate(sel), `<svg role="img" aria-label="${esc(`Bar chart of scheduled and metered generation for each hour of ${longDate(sel)}. The table "Hour by hour" has the same numbers.`)}" class="schart" viewBox="0 0 ${W} ${H}">${s}</svg>
    <div class="legend"><span><i class="sq"></i>SWPA schedule</span><span><i class="sq ac"></i>Actual (Corps)</span><span><i class="sq na"></i>Missing</span></div>
    <div class="row"><b>Total</b><span></span><em>${missing ? 'at least ' : ''}${fmt(sum(m))} MWh scheduled${metered.length ? ` · ${fmt(sum(metered))} actual${unread.length ? ` (${unread.length} h missing)` : ''}` : ''}</em></div>
    ${missing ? `<p class="unk">${missing} hour${missing === 1 ? ' is' : 's are'} missing from this schedule. That does not mean the dam will be off.</p>` : ''}
    ${unread.length ? `<p class="unk">${unread.length} hour${unread.length === 1 ? ' has' : 's have'} no metered reading (narrow grey bars). That does not mean zero.</p>` : ''}
    ${day?.versions > 1 ? note(`SWPA revised this schedule ${day.versions - 1} time(s); showing the latest.`) : ''}`,
    sel > todayStr() ? 'SWPA schedule, MW per hour' : 'Scheduled vs. metered, MW per hour', 'calendar');
}

function tablePanel(m, day, unitMw) {
  const act = day?.actual_mwh || [];
  const isToday = (day?.date || '') === todayStr();
  const nowH = central().hour;
  const rows = m.map((v, h) => `<tr class="${isToday && h === nowH ? 'now' : ''}"><th scope="row">${hourLabel(h)}</th><td class="${v > 0 ? 'g' : ''}">${v ?? '–'}</td><td>${v == null || !unitMw ? '–' : (v / unitMw).toFixed(1)}</td><td class="${(act[h] ?? 0) >= 10 ? 'g' : 'm'}">${act[h] == null ? '·' : fmt(act[h])}</td></tr>`).join('');
  return panel('Hour by hour', `<table class="hbh"><thead><tr><th scope="col">Time</th><th scope="col">Sched MW</th><th scope="col">Units</th><th scope="col">Actual</th></tr></thead><tbody>${rows}</tbody></table>`, '', 'list');
}

function reliability(f) {
  const t = todayStr();
  const past = f.schedule.filter((d) => d.date < t && d.scheduled_mwh != null && known(d.actual_mwh) === 24); // only days with every hour, both ways
  const sched = past.reduce((a, d) => a + d.scheduled_mwh, 0);
  const act = past.reduce((a, d) => a + sum(d.actual_mwh), 0);
  const match = past.filter((d) => (d.scheduled_mwh > 0) === (sum(d.actual_mwh) >= 20)).length;
  return panel('Schedule vs. actual', past.length
    ? `<p>Scheduled ${fmt(sched)} MWh, actually generated ${fmt(act)} MWh. The schedule called generation correctly on ${match} of ${past.length} days.</p>${note('Generation often starts an hour or two later and runs lighter than SWPA\'s plan.')}`
    : '<p class="muted">Builds up as the app archives schedules.</p>', `last ${past.length} days`, 'check');
}

function share(f, sel, m) {
  const runs = [];
  let s = null;
  m.forEach((v, h) => {
    const on = f.dam.unit_mw ? v >= f.dam.unit_mw / 2 : v > 0;
    if (on && s == null) s = h;
    if ((!on || h === 23) && s != null) { const e = on ? 24 : h; runs.push(`${s === 0 && e === 24 ? 'all day' : `${hourLabel(s)}–${hourLabel(e % 24)}`}${f.dam.unit_mw ? ` (${Math.max(1, Math.round(Math.max(...m.slice(s, e)) / f.dam.unit_mw))} units)` : ''}`); s = null; }
  });
  const plan = `${runs.length ? 'generation ' + runs.join(', ') : known(m) < 24 ? 'schedule incomplete' : sum(m) > 0 ? 'low output only (under half a unit)' : 'no generation scheduled'}.${runs.length && known(m) < 24 ? ' Some hours are missing from this schedule.' : ''}`;
  const check = sel >= todayStr() ? scheduleCheck(f, sel) : null; // an unverified schedule says so before it says anything else
  const text = `${f.dam.name} Dam (${f.dam.river}), ${longDate(sel)}: ${check?.old ? `${check.text} It showed ${plan}` : `${plan}${check ? ` ${check.text}.` : ''}`} SWPA schedule, via Arkansas Tailwaters.`;
  if (navigator.share) navigator.share({ text }).catch(() => {});
  else navigator.clipboard?.writeText(text).then(() => alertCopied());
}
function alertCopied() { const b = document.getElementById('share'); if (b) b.textContent = 'Copied'; }

// ---------- Generation (forecast) ----------
export function forecastTab(raw) {
  const f = checkFeed(raw);
  const meta = f.forecast_meta || {};
  const bt = meta.backtest;
  const rain = Object.fromEntries(daysAhead(f, f.rain_forecast).map((r) => [r.date, r]));
  const cards = daysAhead(f, f.forecast).map((d) => dayCard(d, rain[d.date], f)).join('');
  const corps = daysAhead(f, f.usace_release_forecast);
  return `<div><h2 class="tabtitle">Generation outlook · next 7 days</h2>
    <p class="note">Days that SWPA has posted start from its schedule. Later days are odds from 20 years of Corps records: recent generation, lake level, rain, season, weekday, and how hot or cold it is forecast to be where the power is used.</p>${forecastNote(f.generated_at)}</div>
    ${cards ? `<div class="fgrid">${cards}</div>` : '<p class="muted">Forecast unavailable right now.</p>'}
    <div class="fgrid wide">${corps.length ? corpsCard(corps) : ''}${bt ? accuracyCard(bt, meta.trained_through || bt.trained_through || '', meta.record) : ''}</div>`;
}

function dayCard(d, rain, f) {
  const title = d.date === todayStr() ? 'Today' : fmtD(d.date, { weekday: 'long', month: 'short', day: 'numeric' });
  const lu = d.likely_units, maxUnits = Math.max(1, f.dam.units || 0, ...lu.map((u) => u || 0));
  const on = lu.map((u, h) => (u > 0 ? h : -1)).filter((h) => h >= 0);
  const full = known(lu) === 24;
  let bar;
  if (known(lu)) {
    bar = `<div class="ubar" aria-hidden="true">${lu.map((u, h) => { const fr = Math.min(1, (u || 0) / maxUnits); return `<i title="${esc(`${hourLabel(h)}: ${u ? `likely ${u} unit${u === 1 ? '' : 's'}` : u === 0 ? 'no run predicted' : 'no forecast'} · ${pct(d.hourly_p[h])}`)}">${u ? `<span>${u}</span>` : ''}<b class="${u ? 'u' : u === 0 ? '' : 'na'}" style="height:${u ? 8 + 22 * fr : u === 0 ? 4 : 30}px;${u ? `opacity:${0.45 + 0.55 * fr}` : ''}"></b></i>`; }).join('')}</div>`;
  } else if (known(d.hourly_p)) {
    bar = `<div class="pbar" aria-hidden="true">${d.hourly_p.map((p, h) => `<i style="background:${risk(p)}" title="${esc(`${hourLabel(h)}: ${p == null ? 'no forecast' : pct(p)}`)}"></i>`).join('')}</div>`;
  } else bar = '<p class="unk">Hourly forecast unavailable.</p>';
  const c = calmHours(f, d.date);
  const calm = c ? `No generation scheduled ${hourLabel(c[0])}–${hourLabel(c[1] + 1)}` : '';
  let units = '';
  if (on.length) {
    // Worked out from the hourly forecast itself, so a missing summary field can't turn it into "no generation".
    const top = Math.max(...lu);
    units = `<p class="uline">Likely ${top > 1 ? 'up to ' : ''}${top} unit${top === 1 ? '' : 's'}, ${stretches(on)} (${on.length} h)</p>`;
    const lv = [...new Set(on.map((h) => lu[h]))].sort((a, b) => b - a);
    if (lv.length > 1) units += note(lv.map((n) => `${n} unit${n === 1 ? '' : 's'}: ${on.filter((h) => lu[h] === n).length} h`).join(' · '));
  } else if (full) units = `<p class="uline">${d.p_generate >= 0.5 ? 'Likely to run, but which hours is not clear' : d.p_generate >= 0.2 ? `No one hour stands out, but there is a ${pct(d.p_generate)} chance it runs` : 'No hours of generation predicted'}</p>`;
  if (d.basis !== 'schedule' && dayHours(f, d.date).some((x) => x.mw > 0)) units = `<p class="unk">SWPA has generation scheduled this day. See the Schedule tab; it beats this forecast.</p>${on.length ? units : ''}`;
  const gap = dayGap(f, d.date);
  if (gap) units += `<p class="unk">${esc(gap)}.</p>`;
  if (known(lu) && !full) units += '<p class="unk">Some hours are missing from this forecast.</p>';
  if (known(lu)) units += `<p class="note tiny">${d.basis === 'schedule' ? "From SWPA's posted schedule, which can change without notice." : 'Based on the recent pattern. It is often off by a few unit-hours.'}</p>`;
  else if (d.p_generate >= 0.3 && d.expected_mwh != null) units += note(`If they run: about ${fmt(d.expected_mwh)} MWh expected`);
  return `<section class="panel fday"><div class="fhead"><b>${esc(title)}</b><span><strong style="color:${risk(d.p_generate)}">${pct(d.p_generate)}</strong> <small>chance</small></span></div>
    ${bar}<div class="hrs" aria-hidden="true"><span>12a</span><span>6a</span><span>12p</span><span>6p</span><span>12a</span></div>
    <div class="fmeta"><span>${calm ? `${icon('calendar')} ${calm}` : ''}</span><span>${rain ? `${icon('cloud')} ${rain.rain_in.toFixed(2)} in (${rain.pop}%)` : 'Rain forecast unavailable'}</span></div>${units}${hourTable(d)}</section>`;
}

/** The hourly bars as numbers: for screen readers, and on a phone, where the bars' own labels can't be opened. */
function hourTable(d) {
  if (!known(d.likely_units) && !known(d.hourly_p)) return '';
  const rows = flatHours(24).map((h) => `<tr><th scope="row">${hourLabel(h)}</th><td>${d.likely_units[h] ?? '–'}</td><td>${pct(d.hourly_p[h])}</td></tr>`).join('');
  return `<details class="hours24"><summary>Every hour in numbers</summary><table class="hbh"><thead><tr><th scope="col">Time</th><th scope="col">Likely units</th><th scope="col">Chance</th></tr></thead><tbody>${rows}</tbody></table></details>`;
}

function corpsCard(days) {
  const lab = (d) => (d === todayStr() ? 'Today' : fmtD(d, { weekday: 'short', month: 'short', day: 'numeric' }));
  return `<section class="panel"><h3 class="plain">Corps planned release</h3><p class="note">The U.S. Army Corps of Engineers' own daily release forecast, not ours.</p>
    ${days.map((d) => `<div class="row"><b>${esc(lab(d.date))}</b><span></span><em>${d.release_cfs != null ? `${fmt(d.release_cfs)} cfs` : '–'}${d.approx_unit_hours != null ? ` <span class="muted">≈ ${Math.round(d.approx_unit_hours)} unit-h</span>` : ''}</em></div>`).join('')}</section>`;
}

/** Forecasts as they were given, scored after the fact. Shown once there are enough days to mean something. */
function recordLine(r) {
  if (!r || !(r.calls >= 70) || r.right == null || r.yesterday_right == null) return '';
  return `<p><b>Since ${esc(fmtD(r.since, { month: 'short', day: 'numeric', year: 'numeric' }))}</b>, the forecasts shown here were right on ${pct(r.right / r.calls)} of ${fmt(r.calls)} calls, one to seven days ahead. "Same as yesterday" would have been right on ${pct(r.yesterday_right / r.calls)}.</p>`;
}

function accuracyCard(bt, trained, record) {
  const t = bt.units?.by_lead?.['1'];
  const fmae = t?.forecast?.unit_hours_mae;
  const base = t?.last7?.unit_hours_mae ?? t?.yesterday?.unit_hours_mae;
  return `<section class="panel acc"><h3 class="plain">How good is this?</h3>
    <p>Tested on ${fmt(bt.days_scored)} days the model never saw (${esc(bt.test_period || '')}):</p>
    <ul><li>Called "generation or not" right on ${pct(bt.day_accuracy)} of days, vs. ${pct(bt.day_accuracy_always_yes)} for always guessing yes.</li>
    <li>Ranks risky hours well (score ${(bt.hour_auc ?? 0).toFixed(2)} where 1.0 is perfect and 0.5 is a coin flip).</li>
    <li>Daily amount is rough: off by about ${fmt(bt.mwh_mae)} MWh on average.</li>
    ${fmae != null ? `<li>Units for tomorrow: off by about ${fmae.toFixed(1)} unit-hours a day${base != null ? ` (vs. ${base.toFixed(1)} for "same as recent days")` : ''}.</li>` : ''}
    ${t?.forecast?.hour_units_within1 != null ? `<li>Hour by hour, within one unit ${pct(t.forecast.hour_units_within1)} of the time.</li>` : ''}</ul>
    <p><b>When it said…</b></p>${(bt.calibration || []).map((c) => `<div class="row cal"><b>${esc(c.bin)}</b><span class="muted">it happened ${pct(c.observed)}</span><em>${fmt(c.n)} days</em></div>`).join('')}
    ${note(`Trained again every week, last through ${trained}. The test is of the model alone, without SWPA's schedule. Rain forecasts are shown but not used: they didn't make it better.`)}${recordLine(record)}</section>`;
}
