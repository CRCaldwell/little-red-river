// Fishing, Regulations, Guides, Know before you go, Research. All text comes from the curated, sourced feed files.
import { esc, panel, note, link, tel, dayLabel, fmt, tryFeed } from './util.js';

import { icon } from './icons.js';

const MONTHS = ['J', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D'];
const DRAFT = 'Seasonal list reviewed by hand; flies marked "In reports" were named by a guide or shop in the last 30 days';
const shortDate = (iso) => (/^\d{4}-\d{2}-\d{2}$/.test(iso || '') ? new Date(iso + 'T12:00:00').toLocaleDateString('en-US', { month: 'short', day: 'numeric' }) : iso || '');
const flyLabel = (x) => (!x.size ? x.name : String(x.size).endsWith('oz') ? `${x.name} ${x.size}` : `${x.name} #${x.size}`);
const chip = (url, label, ic) => (url ? `<a class="chip" href="${esc(url)}" target="_blank" rel="noopener">${icon(ic)}${esc(label)}</a>` : '');
const seeIt = (links = []) => (links.length === 1 ? chip(links[0].url, 'See it', 'out')
  : links.length > 1 ? `<details class="seeit"><summary class="chip">${icon('out')}See it</summary>${links.map((l) => `<a href="${esc(l.url)}" target="_blank" rel="noopener">See it at ${esc(l.shop)}</a>`).join('')}</details>` : '');

function flyCard(title, color, items) {
  if (!items?.length) return '';
  return `<section class="panel flycard"><h3 class="plain" style="color:${color}">${esc(title)}</h3>${items.map((f) => `<div class="fly"><div><b>${esc(flyLabel(f))}</b>
    ${f.note ? `<small>${esc(f.note)}</small>` : ''}${f.in_reports ? `<small class="inrep">${esc('In reports' + ([f.in_reports.source, shortDate(f.in_reports.date)].filter(Boolean).length ? ': ' + [f.in_reports.source, shortDate(f.in_reports.date)].filter(Boolean).join(', ') : ''))}</small>` : ''}</div>${seeIt(f.see_it)}</div>`).join('')}</section>`;
}

function hotFlyCard(h) {
  return `<section class="panel hotfly"><div class="hf-top">${icon(h.label === 'Top pick' ? 'star' : 'bolt')}<b>${esc((h.label || 'Hot fly').toUpperCase())}</b><span class="grow"></span>${seeIt(h.see_it)}</div>
    <h3>${esc(h.name || h.title)}</h3>${h.color && h.color !== 'variety' ? `<p>${esc(h.color[0].toUpperCase() + h.color.slice(1))}</p>` : ''}${h.why ? `<p>${esc(h.why)}</p>` : ''}
    ${h.also?.length ? `<p class="note">Also: ${esc(h.also.join(', '))}</p>` : ''}
    <div class="hf-foot"><small>${esc([h.source, shortDate(h.date)].filter(Boolean).join(' · '))}</small>${h.url ? link(h.url, 'Read the report') : ''}</div></section>`;
}

function reportSection(items) {
  return `<div><h3 class="plain">River report</h3><p class="note" style="margin:0 0 8px">Summaries link to the original reports</p>${items.map((r) => `<section class="panel rcard">
    <b class="src">${esc(r.source || 'Report')}</b>${r.reporter ? `<small>${esc(r.reporter + (r.date ? ' · ' + r.date : ''))}</small>` : ''}
    ${r.flies?.length ? `<p>${esc(r.flies.map(flyLabel).join(', '))}</p>` : ''}
    ${(r.entries || []).map((e) => `<div class="entry"><small>${esc([e.reporter, e.date].filter(Boolean).join(' · '))}</small>${e.flies_and_lures?.length ? `<p>${esc(e.flies_and_lures.join(', '))}</p>` : ''}${e.generation_mentioned ? '<small class="gen">Mentions generation</small>' : ''}</div>`).join('')}
    ${(r.posts || []).map((p) => `<p>${p.url ? link(p.url, p.title) : esc(p.title)}</p>`).join('')}
    ${r.regulation_note ? `<small class="gen">${esc(r.regulation_note)}</small>` : ''}${r.url ? `<p><b>${link(r.url, 'Read full report')}</b></p>` : ''}</section>`).join('')}</div>`;
}

async function hatchCalendar(id) {
  const file = await tryFeed(`hatches/${id}.json`, 3600);
  if (!file?.hatches?.length) return '';
  const month = new Date().getMonth() + 1;
  const now = file.hatches.filter((h) => h.months.includes(month));
  let water = null;
  const wt = await tryFeed(`water_temp/${id}.json`, 3600);
  if (wt?.sites?.[0]) { const g = await tryFeed(`gauges/${wt.sites[0].usgs}.json`, 600); const v = g?.series?.['00010']; if (v?.length) water = v[v.length - 1][1] * 9 / 5 + 32; }
  const tagOf = (c) => (['single report', 'single source', 'general'].includes(c) ? c : '');
  const rows = file.hatches.map((h) => `<details class="hrow"><summary><span class="hn">${icon('back')}${esc(h.name)}${tagOf(h.confidence) ? `<em>${esc(tagOf(h.confidence))}</em>` : ''}</span>${MONTHS.map((_, i) => `<i class="${h.peak?.includes(i + 1) ? 'pk' : h.months.includes(i + 1) ? 'on' : ''}${i + 1 === month ? ' cur' : ''}"></i>`).join('')}</summary>
    <div class="hdet"><p>${h.size ? `${icon('ruler')} Size ${esc(h.size)}` : ''}${h.time_of_day ? ` &nbsp; ${icon('clock')} ${esc(h.time_of_day)}` : ''}</p>
    ${h.flies?.subsurface ? `<p><b>Nymph / subsurface:</b> ${esc(h.flies.subsurface)}</p>` : ''}${h.flies?.emerger ? `<p><b>Emerger:</b> ${esc(h.flies.emerger)}</p>` : ''}${h.flies?.surface ? `<p><b>Dry / surface:</b> ${esc(h.flies.surface)}</p>` : ''}
    ${h.note ? note(h.note) : ''}<p class="note">${(h.sources || []).map((k) => file.sources?.[k]).filter(Boolean).map((s) => (s.url ? link(s.url, s.title) : esc(s.title))).join(' &nbsp; ')}</p></div></details>`).join('');
  return panel('Hatch calendar', `<div class="hnow"><div><small>HATCHING NOW</small><p>${esc(now.length ? now.map((h) => h.name).join(' · ') : 'Nothing listed for this month')}</p></div>
    ${water != null ? `<div class="r"><small>WATER NOW</small><p><b>${Math.round(water)}°F water</b></p></div>` : file.water_temp_note ? `<p class="note r">${esc(file.water_temp_note)}</p>` : ''}</div>
    <div class="hrow head"><span class="hn"></span>${MONTHS.map((l, i) => `<i class="${i + 1 === month ? 'cur' : ''}">${l}</i>`).join('')}</div>${rows}
    ${note('Shaded: active · darker: peak · outlined: this month. Tap an insect for sizes and flies.')}`,
    file.status?.startsWith('DRAFT') ? 'Draft · planning guide, not a forecast' : '', 'hatch');
}

/** River Report tab, in the Apple apps' order. `damIds` feeds the river picker. */
export async function fishingTab(f, id, damIds = null, names = {}) {
  const hc = await hatchCalendar(id);
  if (!f) return hc || '<p class="muted">No hatch calendar yet for this river.</p>';
  const fr = f.fly_report;
  const picker = damIds ? `<select class="picker" onchange="location.hash='#/r/'+this.value+'/report'">${damIds.map((d) => `<option value="${d}" ${d === id ? 'selected' : ''}>${esc(names[d] || d)}</option>`).join('')}</select>` : '';
  let out = `<div class="tabhead"><h2 class="tabtitle">River Report</h2>${picker}</div>`;
  if (f.river_report?.items?.length) out += reportSection(f.river_report.items);
  if (fr?.hot_fly) out += hotFlyCard(fr.hot_fly);
  out += `<p class="note">${esc(DRAFT)}</p>`;
  if (fr) {
    if (fr.season) out += `<section class="panel"><h3 class="plain">${esc(fr.season)}</h3>${fr.summary ? `<p>${esc(fr.summary)}</p>` : ''}</section>`;
    out += flyCard('Low water (no generation)', 'var(--calm)', fr.low_water) + flyCard('During generation', 'var(--gen)', fr.generation) + flyCard('Spin / lures', 'var(--water)', fr.spin);
    if (fr.also_reported?.length) out += flyCard('Also in recent reports', 'var(--water)', fr.also_reported.map((r) => ({ name: r.name, size: r.size, note: [r.source, r.date && shortDate(r.date)].filter(Boolean).join(' · '), see_it: r.see_it })));
    if (fr.regulations_note) out += note(fr.regulations_note);
    if (fr.sources?.length) out += `<div><h3 class="plain">Sources</h3>${fr.sources.map((s) => `<p class="src-l">${s.url ? link(s.url, s.name + (s.date ? ` (${s.date})` : '')) : esc(s.name)}</p>`).join('')}${fr.updated ? note(`List updated ${fr.updated}`) : ''}</div>`;
  } else out += '<p class="muted">No fly list in the feed yet.</p>';
  return out + hc;
}

export function regulationsTab(reg) {
  if (!reg) return '<p class="muted">Regulations are unavailable right now. Check agfc.com before you fish.</p>';
  const secs = (reg.sections || []).map((s) => `<section class="panel reg"><h3>${esc(s.name)}${s.youth ? ' <span class="tag">youth</span>' : ''}</h3>${s.area ? `<p class="muted">${esc(s.area)}</p>` : ''}
    <ul>${(s.rules || []).map((r) => `<li>${esc(r)}</li>`).join('')}</ul>${s.notes ? note(s.notes) : ''}</section>`).join('');
  return `<div class="banner">${esc(reg.disclaimer || 'Always check current AGFC regulations.')}</div>
    ${reg.summary ? `<p>${esc(reg.summary)}</p>` : ''}${secs}
    <p class="note">Verified against: ${esc(reg.verified_against || '')} · updated ${esc(reg.updated || '')}</p>
    <p>${link(reg.source_url, 'Official AGFC Fishing Guidebook ›')}</p>${(reg.other_sources || []).map((s) => `<p>${link(s.url, s.title + ' ›')}</p>`).join('')}`;
}

const KIND_LABEL = { guide: 'Guide service', shop: 'Fly shop', lodge: 'Lodge' };
const KIND_ICON = { shop: 'doc', lodge: 'pin', guide: 'fish' };
export async function guidesTab(id, riverName = 'this river') {
  const g = await tryFeed(`guides/${id}.json`, 3600);
  const list = g?.entries || [];
  return `<div><h3 class="plain">Guides &amp; lodges</h3>${list.length ? list.map((e) => {
    const digits = (e.phone || '').replace(/\D/g, '');
    return `<section class="panel guide"><div class="gtop">${icon(KIND_ICON[e.kind] || 'fish')}<div><b>${esc(e.name)}</b><small>${esc([KIND_LABEL[e.kind] || e.kind, e.town].filter(Boolean).join(' · '))}</small>${e.note ? `<small>${esc(e.note)}</small>` : ''}</div>${e.verified !== true ? '<span class="unv">Unverified</span>' : ''}</div>
      <div class="chips">${chip(e.booking, 'Book', 'calendar')}${digits.length >= 10 ? chip('tel:' + digits, 'Call', 'phone') : ''}${chip(e.website, 'Website', 'link')}${chip(e.facebook, 'Facebook', 'person')}${chip(e.instagram, 'Instagram', 'person')}</div></section>`;
  }).join('') + note(g.disclaimer) : `<p class="note">No listings for ${esc(riverName)} yet.</p>`}</div>`;
}

export async function safetyTab(id) {
  const l = await tryFeed(`local/${id}.json`, 3600);
  if (!l) return '<p class="muted">Unavailable right now. In an emergency call 911.</p>';
  const e = l.emergency || {}, s = l.safety || {}, g = l.generation_line;
  let out = `<section class="panel emergency"><h3>Emergency</h3><p class="big">Call ${tel(e.call_first || '911')}</p>${e.tip ? `<p>${esc(e.tip)}</p>` : ''}
    ${e.counties?.length ? `<p class="muted">${esc(e.counties.join(' · '))}</p>` : ''}
    ${e.agfc ? `<p><b>${esc(e.agfc.name)}</b><br>${tel(e.agfc.phone)}${e.agfc.alt_phone ? ' · ' + tel(e.agfc.alt_phone) : ''}${e.agfc.text ? `<br><small>${esc(e.agfc.text)}</small>` : ''}</p>` : ''}
    ${(e.hospitals || []).map((h) => `<p><b>${esc(h.name)}</b><br><small>${esc([h.address, h.town].filter(Boolean).join(', '))}</small></p>`).join('')}</section>`;
  if (g) out += panel(g.name, `<p class="big">${tel(g.phone)}${g.alt_phone ? ' · ' + tel(g.alt_phone) : ''}</p>${note(g.note)}`);
  if (s.rise_times?.length) out += panel('When rising water arrives', s.rise_times.map((r) => `<div class="row"><b>${esc(r.place)}</b><span>${r.miles != null ? `mile ${fmt(r.miles, 1)}` : ''}</span><em>${esc(r.hours_text || fmt(r.hours, 1) + ' h')}</em></div>`).join('') + note(s.rise_note) + note(s.rise_source));
  if (s.flow_note) out += panel('Wading and flows', `<p>${esc(s.flow_note)}</p>${note(s.flow_source)}`);
  if (s.tips?.length) out += panel('Before you wade', `<ul>${s.tips.map((t) => `<li>${esc(t)}</li>`).join('')}</ul>`);
  if (l.cell_coverage) out += panel('Cell coverage', `<p>${esc(l.cell_coverage)}</p>`);
  const camp = l.services?.camping || [];
  if (camp.length) out += panel('Camping', camp.map((c) => `<div class="biz"><b>${esc(c.name)}</b><p>${esc(c.where || '')}</p>${c.note ? `<p class="muted">${esc(c.note)}</p>` : ''}<p class="links">${[c.url && link(c.url, 'Details'), c.phone && tel(c.phone)].filter(Boolean).join(' · ')}</p></div>`).join(''));
  const st = l.stocking;
  if (st?.rows?.length) out += panel(`Trout stocked in ${st.year}`, st.rows.map((r) => `<div class="row"><b>${esc(r.what)}</b><em>${fmt(r.count)}</em></div>`).join('') + `<div class="row"><b>Total</b><em>${fmt(st.total)}</em></div>` + note(st.note) + `<p class="note">${link(st.source?.url, st.source?.name || 'Source')}</p>`);
  return out + note(l.disclaimer);
}

export function researchTab(r) {
  if (!r) return '<p class="muted">No research summaries for this river.</p>';
  const surveys = (r.surveys || []).map((s) => `<div class="report"><b>${link(s.url, s.title)}</b> <span class="muted">${esc(s.org)} · ${esc(s.date)}</span>
    ${s.location ? `<p class="muted">${esc(s.location)}${s.method ? ' · ' + esc(s.method) : ''}</p>` : ''}<p>${esc(s.summary || '')}</p>
    ${s.counts?.length ? `<div class="chips">${s.counts.map((c) => `<span>${esc(c.species)}: <b>${fmt(c.value)}</b> ${esc(c.unit || '')}</span>`).join('')}</div>` : ''}</div>`).join('');
  const studies = (r.studies || []).map((s) => `<div class="report"><b>${link(s.url, s.title)}</b> <span class="muted">${esc(s.org)} · ${esc(s.date)}</span><p>${esc(s.summary || '')}</p>
    ${s.findings?.length ? `<ul>${s.findings.map((x) => `<li>${esc(x)}</li>`).join('')}</ul>` : ''}</div>`).join('');
  return (surveys ? panel('Surveys', surveys) : '') + (studies ? panel('Studies', studies) : '') + note(r.disclaimer);
}
