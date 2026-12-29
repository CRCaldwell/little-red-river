// Runs the published web app modules and the TV page's own script in Node, with a fixed clock and a tiny fake page.
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import { mock } from 'node:test';

const root = new URL('../../docs/', import.meta.url);
globalThis.document = { baseURI: 'https://example.test/app/' };
globalThis.localStorage = { getItem: () => null, setItem: () => {} };

await import(new URL('app/js/check.js', root));
export const gen = await import(new URL('app/js/gen.js', root));
export const schedule = await import(new URL('app/js/schedule.js', root));
export const river = await import(new URL('app/js/river.js', root));

/** Counts the parts of a file and writes the number into it, as backend/seal.py does before publishing. The number can be given: a file that lost something. */
export function seal(f, parts) {
  const size = (v) => (v && typeof v === 'object' ? Object.entries(v).reduce((n, [k, x]) => (k === 'parts' ? n : n + 1 + size(x)), 0) : 0);
  if (!f || typeof f !== 'object' || Array.isArray(f)) return f;
  f = JSON.parse(JSON.stringify(f));
  for (const o of [f.regulations, f]) if (o && typeof o === 'object' && !('parts' in o)) o.parts = o === f ? parts ?? size(o) : size(o);
  return f;
}

export const NOW = Date.parse('2026-12-22T17:00:00-06:00'); // the R1 directive's fixed clock; the fresh reading is the hour ending 4 PM
mock.timers.enable({ apis: ['Date'], now: NOW });

const DAMS = {
  greers_ferry: { id: 'greers_ferry', name: 'Greers Ferry', river: 'Little Red River', units: 2, unit_mw: 48, unit_cfs: 3400 },
  bull_shoals: { id: 'bull_shoals', name: 'Bull Shoals', river: 'White River', units: 8, unit_mw: 43, unit_cfs: 2650 },
  norfork: { id: 'norfork', name: 'Norfork', river: 'North Fork River', units: 2, unit_mw: 41, unit_cfs: 3100 },
  beaver: { id: 'beaver', name: 'Beaver', river: 'White River (Beaver tailwater)', units: 2, unit_mw: 56, unit_cfs: 3800 },
};
export const day = (n) => new Date(Date.parse('2026-12-22T12:00:00Z') + n * 864e5).toISOString().slice(0, 10);
export const flat = (v) => Array(24).fill(v);

/** A healthy TEST feed (simulated numbers; never published). `gens` = MWh for the last hours, newest last (earlier hours of the 48 are zero); everything else can be overridden. */
export function makeFeed({ dam = 'greers_ferry', gens = [0, 0, 0, 0], release, spill = 0, turbine, hourStart = '2026-12-22T15:00:00-06:00', schedule, forecast, current = {} } = {}) {
  const d = DAMS[dam];
  const t0 = Date.parse(hourStart);
  const g = gens[gens.length - 1];
  const tq = turbine ?? Math.round((g / d.unit_mw) * d.unit_cfs) + 20;
  return {
    schema: 1, generated_at: '2026-12-22T22:50:00+00:00', dam: { ...d },
    current: { hour_start: hourStart, gen_mwh: g, units_equiv: +(g / d.unit_mw).toFixed(2), turbine_cfs: tq, spill_cfs: spill, release_cfs: release === undefined ? tq + (spill ?? 0) : release, lake_ft: 455.24, tailwater_ft: 266.34, lake_at: null, lake_vs_top_conservation_ft: -6.8, ...current },
    schedule: (schedule ?? [{ date: day(0), scheduled_mw: flat(0), actual_mwh: flat(null) }, { date: day(1), scheduled_mw: flat(0), actual_mwh: flat(null) }])
      .map((s) => ({ checked_at: '2026-12-22T22:50:00+00:00', ...s })), // checked with SWPA when the feed was made
    forecast: forecast ?? [0, 1, 2, 3, 4, 5, 6].map((n) => ({ date: day(n), p_generate: n === 3 ? 0.204 : 0.1, hourly_p: flat(0.05), likely_units: flat(0) })),
    rain_forecast: [], flies: [{ name: `${d.name} fly` }],
    regulations: null, research: null, fly_report: null, river_report: null,
    hourly: { columns: ['hour_start', 'gen_mwh', 'turbine_cfs', 'spill_cfs', 'release_cfs', 'lake_ft', 'tailwater_ft'], rows: [...Array(Math.max(0, 48 - gens.length)).fill(gens.some((v) => v != null) ? 0 : null), ...gens].map((v, i, a) => [new Date(t0 - (a.length - 1 - i) * 3600e3).toISOString(), v, null, null, null, 455, 266]) },
  };
}

/** Loads docs/display/index.html's script. `feeds[id]` is the JSON served, or undefined for a 404, or 'hang'; `feeds.index` is the list of rivers. */
export async function tv(query, feeds) {
  const html = readFileSync(new URL('display/index.html', root), 'utf8');
  const script = html.match(/<script>([\s\S]*)<\/script>/)[1];
  const els = {};
  const el = (id) => (els[id] ??= {
    id, className: '', _h: '', dataset: {}, classList: { add() {}, remove() {}, contains: () => false }, addEventListener() {}, querySelectorAll: () => [], focus() {}, attrs: {}, setAttribute(k, v) { this.attrs[k] = String(v); },
    set innerHTML(v) { this._h = String(v); }, get innerHTML() { return this._h; },
    set textContent(v) { this._h = String(v); }, get textContent() { return this._h.replace(/<[^>]*>/g, ' ').replace(/\s+/g, ' ').trim(); },
  });
  for (const [, id] of html.matchAll(/id="([\w]+)"/g)) el(id);
  const intervals = [], timeouts = [];
  const ctx = vm.createContext({
    console, Intl, Date, URL, URLSearchParams, setTimeout: (f, ms) => timeouts.push({ f, ms }), clearTimeout() {}, clearInterval() {},
    setInterval: (f, ms) => { intervals.push({ f, ms }); return intervals.length; }, addEventListener() {}, localStorage: globalThis.localStorage,
    history: { replaceState() {} }, getComputedStyle: () => ({ gridTemplateColumns: '' }),
    location: { search: query, href: 'https://example.test/display/' + query, origin: 'https://example.test', pathname: '/display/', reload() {} },
    document: { getElementById: (id) => els[id] ?? null, body: el('body') },
    fetch: async (u) => {
      const id = u.match(/data\/(\w+)\.json/)[1];
      const f = await feeds[id];
      if (f === 'hang') return new Promise(() => {});
      return { ok: f !== undefined, status: f === undefined ? 404 : 200, json: async () => { if (typeof f === 'string') return JSON.parse(f); return seal(f); } };
    },
  });
  ctx.window = ctx;
  vm.runInContext(readFileSync(new URL('app/js/check.js', root), 'utf8'), ctx);
  vm.runInContext(script, ctx);
  const settle = async () => { for (let i = 0; i < 20; i++) await new Promise((r) => setImmediate(r)); };
  await settle();
  const every = (ms) => intervals.filter((i) => i.ms === ms).forEach((i) => i.f());
  return { text: (id) => els[id].textContent, cls: (id) => els[id].className, html: (id) => els[id].innerHTML, label: (id) => els[id].attrs['aria-label'], all: () => Object.values(els).map((e) => e.textContent).join(' | '), rotate: () => every(30000), reload: async () => { every(300000); await settle(); }, minute: () => every(60000), timeouts, settle };
}

/** Runs the home page's own script. `minute()` and `refresh()` fire its one-minute and ten-minute timers. Change `feeds` in between; undefined = a failed request, a string = the raw answer, `index: null` = the river list fails. */
export async function landing(feeds) {
  const script = readFileSync(new URL('index.html', root), 'utf8').match(/<script type="module">([\s\S]*)<\/script>/)[1].replaceAll("import('/app/js/", "load('/app/js/");
  const els = {}, timers = [];
  const doc = { hidden: false, addEventListener: (_, f) => { doc.shown = f; }, getElementById: (id) => (els[id] ??= { innerHTML: '', textContent: '', hidden: true }) };
  const get = async (u) => {
    const id = u.match(/data\/(\w+)\.json/)?.[1];
    const f = id === 'index' ? feeds.index === null ? undefined : { generated_at: feeds.indexAt ?? '2026-12-22T22:50:00+00:00', dams: Object.keys(feeds).filter((k) => DAMS[k]).map((k) => DAMS[k]) } : await feeds[id];
    return { ok: !id || f !== undefined, json: async () => (typeof f === 'string' ? JSON.parse(f) : seal(f)) };
  };
  const AsyncFunction = (async () => {}).constructor;
  await new AsyncFunction('load', 'document', 'fetch', 'matchMedia', 'setInterval', script)(
    (p) => import(new URL(p.slice(1), root)), doc, get, () => ({ matches: false }), (f, ms) => timers.push({ f, ms }));
  const settle = async () => { for (let i = 0; i < 20; i++) await new Promise((r) => setImmediate(r)); };
  await settle();
  const every = (ms) => timers.filter((t) => t.ms === ms).forEach((t) => t.f());
  const text = () => (els.rivers?.innerHTML ?? '').replace(/<[^>]*>/g, ' ').replace(/\s+/g, ' ').trim();
  return { text, settle, head: () => els.liveAge?.textContent, visible: () => els.live?.hidden === false, minute: () => every(60e3), refresh: async () => { every(600e3); await settle(); }, comeBack: async () => { doc.shown?.(); await settle(); } };
}
