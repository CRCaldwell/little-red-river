// Fishing, Regulations, Guides, Know before you go, Research. All text comes from the curated, sourced feed files.
import { esc, panel, note, link, tel, dayLabel, fmt, tryFeed } from './util.js';

const fly = (x) => `<li><b>${esc(x.name)}</b>${x.size ? ` <span class="muted">#${esc(x.size)}</span>` : ''}${x.color ? ` <span class="muted">${esc(x.color)}</span>` : ''}${x.note ? `<br><small>${esc(x.note)}</small>` : ''}${x.in_reports ? `<br><small class="muted">In ${esc(x.in_reports.source)}'s report, ${esc(dayLabel(x.in_reports.date))}</small>` : ''}</li>`;
const MONTHS = ['J', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D'];

export async function fishingTab(f, id) {
  const fr = f?.fly_report;
  const hatches = await tryFeed(`hatches/${id}.json`, 3600);
  let out = '';
  if (fr) {
    const h = fr.hot_fly;
    if (h) out += `<section class="panel hotfly"><span class="tag hot">${esc(h.label || 'Hot fly')}</span><h3>${esc(h.name)} ${h.size ? `<span class="muted">#${esc(h.size)}</span>` : ''}</h3>
      ${h.color ? `<p>${esc(h.color)}</p>` : ''}<p>${esc(h.why || '')}</p>${h.also?.length ? `<p class="muted">Also: ${esc(h.also.join(', '))}</p>` : ''}
      <p class="note">${link(h.url, `${h.reporter || h.source}, ${dayLabel(h.date)}`)}${(h.see_it || []).map((s) => ' · ' + link(s.url, `See it at ${s.shop}`)).join('')}</p></section>`;
    out += panel(`${fr.season || ''} flies`.trim(), `${fr.summary ? `<p>${esc(fr.summary)}</p>` : ''}<div class="cols">
      ${fr.low_water?.length ? `<div><h4>Low water</h4><ul class="flies">${fr.low_water.map(fly).join('')}</ul></div>` : ''}
      ${fr.generation?.length ? `<div><h4>During generation</h4><ul class="flies">${fr.generation.map(fly).join('')}</ul></div>` : ''}
      ${fr.spin?.length ? `<div><h4>Spin</h4><ul class="flies">${fr.spin.map(fly).join('')}</ul></div>` : ''}</div>
      ${fr.also_reported?.length ? `<h4>Also reported</h4><ul class="flies">${fr.also_reported.map((x) => `<li><b>${esc(x.name)}</b> ${x.size ? `<span class="muted">#${esc(x.size)}</span>` : ''}<br><small>${link(x.url, `${x.source}, ${dayLabel(x.date)}`)}</small></li>`).join('')}</ul>` : ''}
      ${fr.regulations_note ? note(fr.regulations_note) : ''}`, fr.updated ? `Updated ${fr.updated}` : '');
  }
  const rr = f?.river_report?.items || [];
  if (rr.length) {
    out += panel('Latest river reports', rr.map((r) => {
      const entries = r.entries || [];
      const latest = [r.date, ...entries.map((e) => e.date)].filter(Boolean).sort().pop();
      return `<div class="report"><b>${link(r.url, r.reporter || r.source)}</b> <span class="muted">${r.reporter ? esc(r.source) + ' · ' : ''}${latest ? esc(dayLabel(latest)) : ''}</span>
      ${r.summary ? `<p>${esc(r.summary)}</p>` : ''}${r.flies?.length ? `<p class="muted">Flies: ${esc(r.flies.map((x) => x.name + (x.size ? ' #' + x.size : '')).join(', '))}</p>` : ''}
      ${entries.map((e) => `<p><small><b>${esc(e.reporter || '')}</b>${e.date ? `, ${esc(dayLabel(e.date))}` : ''}${(e.working || e.flies_and_lures || []).length ? `: ${esc((e.working || e.flies_and_lures).join(', '))}` : ''}</small></p>`).join('')}</div>`;
    }).join(''),
      'Summaries and links; read the full report on the source\'s site.');
  }
  if (hatches?.hatches?.length) {
    const m = new Date().getMonth() + 1;
    const rows = hatches.hatches.map((h) => `<div class="hatch"><div class="hatch-head"><b>${esc(h.name)}</b>${h.size ? ` <span class="muted">#${esc(h.size)}</span>` : ''}${h.months.includes(m) ? ' <span class="tag">now</span>' : ''}</div>
      <div class="months">${MONTHS.map((l, i) => `<span class="${h.peak?.includes(i + 1) ? 'peak' : h.months.includes(i + 1) ? 'on' : ''}${i + 1 === m ? ' cur' : ''}">${l}</span>`).join('')}</div>
      <p><small>${h.flies?.subsurface ? `Sub: ${esc(h.flies.subsurface)}. ` : ''}${h.flies?.surface ? `Dry: ${esc(h.flies.surface)}. ` : ''}${h.time_of_day ? esc(h.time_of_day) + '.' : ''}</small></p>${h.note ? note(h.note) : ''}</div>`).join('');
    const srcs = Object.values(hatches.sources || {}).map((s) => link(s.url, s.title)).join(' · ');
    out += panel('Hatch calendar', rows + note(hatches.water_temp_note) + `<p class="note">Sources: ${srcs}</p>`, 'Lighter = active, bright = peak. A planning guide, not a forecast.');
  }
  return out || '<p class="muted">No fishing information yet for this river.</p>';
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

const KIND = { shop: 'Fly shops', guide: 'Guides', lodge: 'Lodging', outfitter: 'Outfitters' };
export async function guidesTab(id) {
  const g = await tryFeed(`guides/${id}.json`, 3600);
  if (!g?.entries?.length) return '<p class="muted">No listings yet for this river.</p>';
  const groups = {};
  for (const e of g.entries) (groups[e.kind] ||= []).push(e);
  return Object.entries(groups).map(([k, list]) => panel(KIND[k] || k, list.map((e) => `<div class="biz"><b>${esc(e.name)}</b>${e.town ? ` <span class="muted">${esc(e.town)}</span>` : ''}
    ${e.note ? `<p>${esc(e.note)}</p>` : ''}<p class="links">${[e.website && link(e.website, 'Website'), e.booking && link(e.booking, 'Book'), e.facebook && link(e.facebook, 'Facebook'), e.instagram && link(e.instagram, 'Instagram'), e.phone && tel(e.phone)].filter(Boolean).join(' · ')}</p></div>`).join(''))).join('')
    + note(g.disclaimer) + note(`Listings checked ${g.updated || ''}. No paid placements.`);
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
