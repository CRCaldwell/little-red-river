// The live part of the river pages (docs/little-red-river/ and the others, made by tools/build_river_pages.mjs).
// Every status, warning and time comes from the web app's own modules, so these pages can't say something else than the app.
const MIN = 60e3, box = document.getElementById('live'), id = box.dataset.river || box.dataset.water;
const load = (name) => import(`/app/js/${name}.js`);

async function dam() {
  const [gen, river, { esc, ago, addDays, central, dayLabel, fmt }] = await Promise.all([load('gen'), load('river'), load('util')]);
  const check = globalThis.feedCheck, d = { id, ...check.RIVERS[id] };
  let feed = null, good = false, failed = false, loaded = 0;

  /** One line for a day: SWPA's posted hours, or what is missing and the forecast's chance. */
  const day = (f, date) => {
    const gap = gen.dayGap(f, date), name = dayLabel(date), now = central(), cells = gen.dayHours(f, date);
    const ahead = (want) => cells.map((c, h) => (want(c) && !(date === now.date && h < now.hour) ? h : -1)).filter((h) => h >= 0);
    const run = ahead((c) => c.on && c.sched), low = ahead((c) => c.low && c.sched), units = Math.max(0, ...run.map((h) => cells[h].units || 0));
    const more = date === now.date ? 'more ' : '';
    const said = [run.length && `Scheduled ${gen.stretches(run)}${units ? `, ${run.some((h) => cells[h].units !== units) ? 'up to ' : ''}${units} unit${units === 1 ? '' : 's'}` : ''}`, low.length && `Low output scheduled ${gen.stretches(low)}`].filter(Boolean).join('. ')
      || (gap ? '' : `No ${more}generation scheduled`);
    return `<tr><th scope="row">${esc(name)}</th><td>${esc([said, gap.replace(`${name}: `, '').replace(/^./, (x) => x.toUpperCase())].filter(Boolean).join('. '))}</td></tr>`;
  };

  const draw = () => {
    // A river that fails to load is shown as unknown, never as off.
    const f = gen.checkFeed(feed, d) || gen.checkFeed({ dam: d }), st = gen.genStatus(f), c = f.current;
    const rel = gen.releaseInfo(f), lv = gen.levels(f), seen = gen.observedText(f), warn = gen.caution(f), today = central().date;
    const stat = (label, value, sub) => `<div class="stat"><small>${esc(label)}</small><b>${esc(value)}</b>${sub ? `<span>${esc(sub)}</span>` : ''}</div>`;
    box.innerHTML = `<div class="now">${river.statusPill(st, st === 'on' && c.units_equiv != null ? `${fmt(c.units_equiv, 1)} units` : '')}${seen ? `<p class="seen">${esc(seen)}</p>` : ''}</div>
      ${warn ? `<p class="unk big">${esc(warn)}</p>` : ''}
      <div class="stats">${stat('Release', rel.cfs == null ? 'unavailable' : `${fmt(rel.cfs)} cfs`, rel.parts)}${stat('Lake', lv.lake == null ? 'unavailable' : `${fmt(lv.lake, 2)} ft`, [lv.vs != null ? `${lv.vs >= 0 ? '+' : ''}${fmt(lv.vs, 1)} ft vs. full pool` : '', lv.lakeNote].filter(Boolean).join(' · '))}</div>
      <p class="nextline">Next: ${esc(gen.windowSummary(gen.nextGeneration(f)))}</p>
      ${river.twoDayStrip(f, { big: true })}
      <h2>Schedule for the days ahead</h2>
      <div class="scroll"><table class="days"><tbody>${[0, 1, 2, 3, 4, 5, 6].map((i) => day(f, addDays(today, i))).join('')}</tbody></table></div>
      <p class="mut">${esc([failed ? 'Latest update failed' : '', feed ? `Feed updated ${ago(feed.generated_at)}` : ''].filter(Boolean).join(' · '))}${failed || feed ? '. ' : ''}Schedule: Southwestern Power Administration. Readings: U.S. Army Corps of Engineers. Times are Central.</p>`;
  };
  // Same rule as the home page: an update that fails, is damaged or is older never replaces the last good reading.
  const update = async () => {
    loaded = Date.now();
    try {
      const r = await fetch(`/data/${id}.json`, { cache: 'no-cache', signal: AbortSignal.timeout?.(20e3) });
      if (!r.ok) throw new Error(r.status);
      const raw = await r.json(), f = gen.checkFeed(raw, d), ok = check.whole(`${id}.json`, raw);
      if (!f || (good && !ok) || !check.replaces(f, feed, Date.now())) throw new Error('not usable');
      feed = f; good = ok; failed = !ok;
    } catch { failed = true; }
    draw();
  };
  return { update, draw, due: () => Date.now() - loaded >= 10 * MIN };
}

async function water() {
  const river = await load('river'), gauges = JSON.parse(box.dataset.gauges);
  let loaded = 0;
  const update = async () => { loaded = Date.now(); box.innerHTML = (await river.gaugesPanel(gauges)) + (await river.waterTempPanel(id)); };
  return { update, draw: update, due: () => Date.now() - loaded >= 10 * MIN };
}

try {
  const live = await (box.dataset.river ? dam() : water());
  await live.update();
  // A reading keeps ageing while the page stays open, and new ones arrive without a reload.
  setInterval(live.draw, MIN);
  setInterval(() => { if (!document.hidden) live.update(); }, 10 * MIN);
  document.addEventListener('visibilitychange', () => { if (document.hidden) return; if (live.due()) live.update(); else live.draw(); });
} catch {
  box.innerHTML = '<p class="unk big">The live reading could not be loaded. Current water conditions cannot be verified.</p>';
}
