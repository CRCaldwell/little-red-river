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
    <b class="src">${esc(r.source || 'Report')}</b>${r.reporter ? `<small>${esc(r.reporter + (r.author ? ` (${r.author})` : '') + (r.date ? ' · ' + r.date : ''))}</small>` : ''}
    ${r.title ? `<p><b>${esc(r.title)}</b></p>` : ''}
    ${r.conditions?.length ? `<p>${r.conditions.map((c) => `<small>${esc(c.label)}:</small> ${esc(c.value)}`).join('<br>')}</p>` : ''}
    ${r.flies?.length ? `<p>${esc(r.flies.map(flyLabel).join(', '))}</p>` : ''}
    ${(r.entries || []).map((e) => `<div class="entry">${e.reporter !== r.reporter ? `<small>${esc([e.reporter, e.date].filter(Boolean).join(' · '))}</small>` : ''}${e.flies_and_lures?.length ? `<p>${esc(e.flies_and_lures.join(', '))}</p>` : ''}${e.generation_mentioned ? '<small class="gen">Mentions generation</small>' : ''}</div>`).join('')}
    ${(r.posts || []).map((p) => { const t = p.title + (p.date ? ` · ${p.date}` : ''); return `<p>${p.url ? link(p.url, t) : esc(t)}</p>`; }).join('')}
    ${r.regulation_note ? `<small class="gen">${esc(r.regulation_note)}</small>` : ''}${r.url ? `<p><b>${link(r.url, 'Read full report')}</b></p>` : ''}</section>`).join('')}</div>`;
}

/** [3, 4, 5, 9] is "March to May, September"; a run over New Year stays one run. */
export function monthWords(months) {
  const has = new Set(months), name = (m) => new Date(Date.UTC(2026, m - 1, 15)).toLocaleDateString('en-US', { month: 'long', timeZone: 'UTC' });
  if (has.size === 12) return 'all year';
  const out = [];
  for (let m = 1; m <= 12; m++) {
    if (!has.has(m) || has.has((m + 10) % 12 + 1)) continue; // only where a run begins
    let e = m;
    while (has.has(e % 12 + 1)) e = e % 12 + 1;
    out.push(e === m ? name(m) : `${name(m)} to ${name(e)}`);
  }
  return out.join(', ');
}

async function hatchCalendar(id) {
  const file = await tryFeed(`hatches/${id}.json`, 3600);
  if (!file?.hatches?.length) return '';
  const month = new Date().getMonth() + 1;
  const now = file.hatches.filter((h) => h.months.includes(month));
  let water = null;
  const wt = await tryFeed(`water_temp/${id}.json`, 3600);
  if (wt?.sites?.[0]) { const g = await tryFeed(`gauges/${wt.sites[0].usgs}.json`, 600); const v = g?.series?.['00010']; if (v?.length && !globalThis.feedCheck.gaugeLate(v[v.length - 1][0] * 1000, Date.now())) water = v[v.length - 1][1] * 9 / 5 + 32; }
  const tagOf = (c) => (['single report', 'single source', 'general'].includes(c) ? c : '');
  const rows = file.hatches.map((h) => `<details class="hrow"><summary aria-label="${esc(`${h.name}: active ${monthWords(h.months)}${h.peak?.length ? `, peak ${monthWords(h.peak)}` : ''}`)}"><span class="hn">${icon('back')}${esc(h.name)}${tagOf(h.confidence) ? `<em>${esc(tagOf(h.confidence))}</em>` : ''}</span>${MONTHS.map((_, i) => `<i class="${h.peak?.includes(i + 1) ? 'pk' : h.months.includes(i + 1) ? 'on' : ''}${i + 1 === month ? ' cur' : ''}"></i>`).join('')}</summary>
    <div class="hdet"><p>${h.size ? `${icon('ruler')} Size ${esc(h.size)}` : ''}${h.time_of_day ? ` &nbsp; ${icon('clock')} ${esc(h.time_of_day)}` : ''}</p>
    ${h.flies?.subsurface ? `<p><b>Nymph / subsurface:</b> ${esc(h.flies.subsurface)}</p>` : ''}${h.flies?.emerger ? `<p><b>Emerger:</b> ${esc(h.flies.emerger)}</p>` : ''}${h.flies?.surface ? `<p><b>Dry / surface:</b> ${esc(h.flies.surface)}</p>` : ''}
    ${h.note ? note(h.note) : ''}<p class="note">${(h.sources || []).map((k) => file.sources?.[k]).filter(Boolean).map((s) => (s.url ? link(s.url, s.title) : esc(s.title))).join(' &nbsp; ')}</p></div></details>`).join('');
  return panel('Hatch calendar', `<div class="hnow"><div><small>HATCHING NOW</small><p>${esc(now.length ? now.map((h) => h.name).join(' · ') : 'Nothing listed for this month')}</p></div>
    <div class="hwater r">${water != null ? `<small>WATER NOW</small><p><b>${Math.round(water)}°F water</b></p>` : file.water_temp_note ? `<p class="note">${esc(file.water_temp_note)}</p>` : ''}</div></div>
    <div class="hrow head"><span class="hn"></span>${MONTHS.map((l, i) => `<i class="${i + 1 === month ? 'cur' : ''}">${l}</i>`).join('')}</div>${rows}
    ${note('Shaded: active · darker: peak · outlined: this month. Tap an insect for sizes and flies.')}`,
    file.status?.startsWith('DRAFT') ? 'Draft · planning guide, not a forecast' : '', 'hatch');
}

/** River Report tab, in the Apple apps' order. `damIds` feeds the river picker. */
export async function fishingTab(f, id, damIds = null, names = {}) {
  const hc = await hatchCalendar(id);
  if (!f) return hc || '<p class="muted">No hatch calendar yet for this river.</p>';
  const fr = f.fly_report;
  const picker = damIds ? `<select class="picker" aria-label="River" onchange="location.hash='#/r/'+this.value+'/report'">${damIds.map((d) => `<option value="${d}" ${d === id ? 'selected' : ''}>${esc(names[d] || d)}</option>`).join('')}</select>` : '';
  let out = `<div class="tabhead"><h2 class="tabtitle">River Report</h2>${picker}</div>`;
  if (f.river_report?.items?.length) out += reportSection(f.river_report.items);
  else if (f.river_report) out += `<section class="panel"><h3 class="plain">River report</h3><p class="note">No recent reports. None of our sources has posted about this river in the last ${f.river_report.max_age_days || 60} days.</p></section>`;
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

function picker(damIds, id, names, tab) {
  return damIds ? `<select class="picker" aria-label="River" onchange="location.hash='#/r/'+this.value+'/${tab}'">${damIds.map((d) => `<option value="${d}" ${d === id ? 'selected' : ''}>${esc(names[d] || d)}</option>`).join('')}</select>` : '';
}

/** Regulations, as on the Apple apps: verified banner, summary, one card per section with youth ages. */
export function regulationsTab(reg, id = '', damIds = null, names = {}) {
  let out = `<div class="tabhead"><h2 class="tabtitle">Regulations</h2>${picker(damIds, id, names, 'regulations')}</div>`;
  // Rules with a part missing are not shown at all: what is left could read as all there is. This is only drawn once the file has arrived.
  if (!globalThis.feedCheck.rules(reg)) return out + `<p class="banner">These regulations could not be read completely, so they are not shown. Use ${link('https://www.agfc.com/regulations/', 'AGFC\'s official regulations')}.</p>`;
  const day = reg.updated ? new Date(reg.updated + 'T12:00:00').toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' }) : '';
  const vt = day && reg.verified_against ? `Verified ${day} against the ${reg.verified_against}` : day ? `Last verified ${day}` : reg.verified_against ? `Verified against the ${reg.verified_against}` : '';
  if (vt) out += `<div class="verified"><p class="vt">${icon('check')}${esc(vt)}</p><p>${reg.quoted ? 'Rules are quoted word for word from AGFC. A card named “Our advice” is ours, not a rule. AGFC\'s official regulations take precedence over this app.' : 'AGFC\'s official regulations take precedence over this app.'}</p>${reg.source_url ? `<p>${link(reg.source_url, 'Read the official AGFC regulations')}</p>` : ''}</div>`;
  if (reg.summary) out += `<p>${esc(reg.summary)}</p>`;
  out += (reg.sections || []).map((sec) => `<section class="panel regcard"><div class="rh"><b>${esc(sec.name || 'Section')}</b>${sec.youth ? '<span class="youth">YOUTH</span>' : ''}</div>
    ${sec.age ? `<p class="age">${icon('person')}${esc(sec.age)}</p>` : ''}${sec.area ? `<small>${esc(sec.area)}</small>` : ''}
    <ul>${(sec.rules || []).map((r) => `<li>${esc(r)}</li>`).join('')}</ul>${sec.notes ? `<small>${esc(sec.notes)}</small>` : ''}</section>`).join('');
  if (reg.disclaimer) out += `<p class="note" style="color:var(--gen)">${esc(reg.disclaimer)}</p>`;
  out += (reg.other_sources || []).filter((x) => x.url).map((x) => `<p class="src-l">${link(x.url, x.title)}</p>`).join('');
  out += `<div class="row"><b>${reg.source_url ? link(reg.source_url, 'AGFC regulations') : ''}</b><span></span><em>${reg.next_review ? `Next review ${esc(reg.next_review)}` : ''}</em></div>${note('Always confirm current rules with AGFC before fishing.')}`;
  return out;
}

const KIND_LABEL = { guide: 'Guide service', shop: 'Fly shop', lodge: 'Lodge' };
const KIND_ICON = { shop: 'doc', lodge: 'pin', guide: 'fish' };
export async function guidesTab(id, riverName = 'this river') {
  const g = await tryFeed(`guides/${id}.json`, 3600);
  const list = g?.entries || [];
  return `<div><h3 class="plain">Guides &amp; lodges</h3>${list.length ? list.map((e) => {
    const digits = (e.phone || '').replace(/\D/g, '');
    return `<section class="panel guide"><div class="gtop">${icon(KIND_ICON[e.kind] || 'fish')}<div><b>${esc(e.name)}</b><small>${esc([KIND_LABEL[e.kind] || e.kind, e.town].filter(Boolean).join(' · '))}</small>${e.note ? `<small>${esc(e.note)}</small>` : ''}</div>${e.verified === true ? '<span class="unv yes">Verified</span>' : '<span class="unv">Unverified</span>'}</div>
      <div class="chips">${chip(e.booking, 'Book', 'calendar')}${digits.length >= 10 ? chip('tel:' + digits, 'Call', 'phone') : ''}${chip(e.website, 'Website', 'link')}${chip(e.facebook, 'Facebook', 'person')}${chip(e.instagram, 'Instagram', 'person')}</div></section>`;
  }).join('') + note(g.disclaimer) : `<p class="note">No listings for ${esc(riverName)} yet.</p>`}</div>`;
}

/** Know before you go (Maps tab), collapsed by default like the Apple apps. Returns '' when there is no info. */
export async function knowBeforeYouGo(id) {
  const l = await tryFeed(`local/${id}.json`, 3600);
  if (!l) return '';
  const e = l.emergency || {}, s = l.safety || {}, g = l.generation_line;
  const callRow = (name, detail, phone, ic) => { const d = String(phone || '').replace(/\D/g, ''); return `<a class="callrow" href="tel:${d}">${icon(ic)}<span><b>${esc(name)}</b>${detail ? `<small>${esc(detail)}</small>` : ''}</span><em>${esc(phone)}</em></a>`; };
  const block = (t, body) => `<div class="kb"><h4>${esc(t)}</h4>${body}</div>`;
  let out = '';
  out += block('Emergency', callRow(`Call ${e.call_first || '911'}`, e.tip, e.call_first || '911', 'phone')
    + (e.agfc ? callRow(e.agfc.name, e.agfc.text, e.agfc.phone, 'shield') : '') + (g ? callRow(g.name, g.note, g.phone, 'bolt') : '')
    + (e.hospitals?.length ? `<p class="kbsub">Nearest emergency rooms</p>${e.hospitals.map((h) => `<p class="kbp"><span>${esc(h.name)}</span><small>${esc([h.address, h.town, h.note].filter(Boolean).join(', '))}</small></p>`).join('')}` : '')
    + (e.counties?.length ? `<small class="m">Counties: ${esc(e.counties.join('; '))}</small>` : ''));
  const rt = s.rise_times || [];
  if (rt.length || s.rise_note || s.flow_note) out += block('When the water rises', (rt.length ? `<small class="m">About how long after the dam starts generating the rise reaches:</small>${rt.map((r) => `<div class="row"><b class="pn">${esc(r.place)}</b><span class="muted">${r.miles != null ? `mile ${Math.trunc(r.miles)}` : ''}</span><em class="strong">${esc(r.hours_text || (r.hours != null ? `${r.hours} h` : ''))}</em></div>`).join('')}` : '')
    + (s.rise_note ? `<p>${esc(s.rise_note)}</p>` : '') + (s.flow_note ? `<p>${esc(s.flow_note)}</p>` : '')
    + ([s.rise_source, s.flow_source].filter(Boolean).length ? `<small class="m">Sources: ${esc([s.rise_source, s.flow_source].filter(Boolean).join(' '))}</small>` : ''));
  if (s.tips?.length) out += block('Staying safe', s.tips.map((t) => `<p class="tip">${icon('check')}${esc(t)}</p>`).join(''));
  const camp = l.services?.camping || [];
  if (camp.length) out += block('Camping', camp.map((c) => `<div class="kbp"><b>${esc(c.name)}</b>${c.where || c.location ? `<small>${esc(c.where || c.location)}</small>` : ''}${c.note ? `<small>${esc(c.note)}</small>` : ''}<div class="chips">${c.url ? `<a class="chip" href="${esc(c.url)}" target="_blank" rel="noopener">${icon('link')}Details</a>` : ''}${c.phone ? `<a class="chip" href="tel:${esc(c.phone.replace(/\D/g, ''))}">${icon('phone')}Call</a>` : ''}</div></div>`).join(''));
  const st = l.stocking;
  if (st?.rows?.length) out += block(st.year ? `Trout stocked in ${st.year}` : 'Trout stocked', st.rows.map((r) => `<div class="row"><span>${esc(r.what)}</span><em>${fmt(r.count)}</em></div>`).join('')
    + (st.total != null ? `<div class="row"><b>Total</b><span></span><em class="strong">${fmt(st.total)}</em></div>` : '') + (st.note ? `<small class="m">${esc(st.note)}</small>` : '')
    + (st.source ? `<p class="kbp">${st.source.url ? link(st.source.url, st.source.name) : esc(st.source.name)}</p>` : ''));
  if (l.cell_coverage) out += block('Cell coverage', `<p>${esc(l.cell_coverage)}</p>`);
  if (l.disclaimer) out += note(l.disclaimer);
  const mail = `mailto:CRCaldwell@CRCaldwell.net?subject=${encodeURIComponent(`Arkansas Tailwaters correction: know before you go, ${l.river || id}`)}&body=${encodeURIComponent("What's wrong or missing (parking, ramp, wading levels, cell service, a closed business):\n\n")}`;
  out += `<p><a href="${mail}" class="small">${icon('doc')} Know something we don't? Suggest a correction</a></p>`;
  return `<details class="panel kbyg"><summary><h3 class="plain">${icon('shield')}Know before you go</h3><span class="kbs">Emergency, rising water, stocking</span></summary><div class="kbbody">${out}</div></details>`;
}

export function researchTab(r, id = '', damIds = null, names = {}) {
  let out = `<div class="tabhead"><h2 class="tabtitle">Research</h2>${picker(damIds, id, names, 'research')}</div>
    <p class="note">Fish surveys and studies on ${esc(names[id] || 'this river')}, summarized with links to the originals.</p>`;
  if (!r) return out + '<p class="muted">Research summaries for this river are coming soon.</p>';
  const val = (c) => (c.value == null ? '' : `${Number.isInteger(c.value) ? fmt(c.value) : fmt(c.value, 1)}${c.unit ? ' ' + c.unit : ''}`);
  if (r.disclaimer) out += `<p class="note" style="color:var(--gen)">${esc(r.disclaimer)}</p>`;
  if (r.surveys?.length) out += `<h3 class="plain">Fish counts and surveys</h3>` + r.surveys.map((s) => `<section class="panel rcard"><b class="src">${esc(s.title || 'Survey')}</b>
    <small>${esc([s.org, s.date, s.location].filter(Boolean).join(' · '))}</small>${s.method ? `<small>${esc(s.method)}</small>` : ''}${s.summary ? `<p>${esc(s.summary)}</p>` : ''}
    ${s.counts?.length ? `<table class="counts">${s.counts.map((c) => `<tr><td>${esc(c.species)}</td><th>${esc(val(c))}</th><td class="m">${esc(c.note || '')}</td></tr>`).join('')}</table>` : ''}
    ${s.url ? `<p><b>${link(s.url, 'Read the survey')}</b></p>` : ''}</section>`).join('');
  if (r.studies?.length) out += `<h3 class="plain">Studies</h3>` + r.studies.map((s) => `<section class="panel rcard"><b class="src">${esc(s.title || 'Study')}</b>
    <small>${esc([s.org, s.date].filter(Boolean).join(' · '))}</small>${s.summary ? `<p>${esc(s.summary)}</p>` : ''}
    ${s.findings?.length ? `<ul>${s.findings.map((x) => `<li>${esc(x)}</li>`).join('')}</ul>` : ''}${s.url ? `<p><b>${link(s.url, 'Read the study')}</b></p>` : ''}</section>`).join('');
  if (r.updated) out += note(`Updated ${r.updated}${r.next_review ? ` · next check ${r.next_review}` : ''}`);
  return out;
}
