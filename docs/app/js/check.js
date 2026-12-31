// One data check for every web page: the web app and home page import it (through gen.js), the TV display loads it
// with a <script> tag, so it stays a plain script that older TV browsers can run.
// Rule: a value that is missing, malformed or impossible becomes null ("unknown"). It never becomes zero, "off" or "calm".
(function (root) {
  'use strict';
  var HOUR = 3600e3;
  var LATE_MIN = 180; // a reading more than 3 hours old is "delayed" (owner's decision, 12/22/2026)
  var CENTRAL = new Intl.DateTimeFormat('en-US', { timeZone: 'America/Chicago', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', hourCycle: 'h23' });
  var HALF_UNIT = 0.5; // a "unit running" starts at half a unit, as in the Apple apps

  // As in backend/dams.json (a test keeps the two the same).
  var RIVERS = {
    greers_ferry: { name: 'Greers Ferry', river: 'Little Red River' }, bull_shoals: { name: 'Bull Shoals', river: 'White River' },
    norfork: { name: 'Norfork', river: 'North Fork River' }, beaver: { name: 'Beaver', river: 'White River (Beaver tailwater)' }
  };
  var done = new WeakSet(); // feeds that already went through checkFeed()

  function num(v) { return typeof v === 'number' && isFinite(v); }
  function atLeast0(v) { return num(v) && v >= 0 ? v : null; }
  function above0(v) { return num(v) && v > 0 ? v : null; }
  function chance(v) { return num(v) && v >= 0 && v <= 1 ? v : null; }
  function anyNum(v) { return num(v) ? v : null; }
  function list(v) { return Array.isArray(v) ? v : []; }
  // A time without a zone means something else on every device, so it is no time at all.
  function time(v) { return typeof v === 'string' && /^\d{4}-\d\d-\d\dT.*(Z|[+-]\d\d:?\d\d)$/.test(v) && !isNaN(Date.parse(v)) ? Date.parse(v) : null; }
  function dateOk(v) { return typeof v === 'string' && /^\d{4}-\d\d-\d\d$/.test(v) && !isNaN(Date.parse(v)); }
  /** Always 24 entries, one per clock hour. A list of any other length can't be matched to hours, so all are unknown. */
  function hours24(a, ok) {
    var good = Array.isArray(a) && a.length === 24, out = [];
    for (var h = 0; h < 24; h++) out.push(good ? ok(a[h]) : null);
    return out;
  }
  function known(a) { return a.filter(function (v) { return v !== null; }).length; }
  function sum(a) { return a.reduce(function (x, v) { return x + (v || 0); }, 0); }

  /** Total release for one hour: {cfs, source}. Same rule as backend/release.py: turbine + spillway when no total is
   *  posted (both must be known), and a posted total more than 10% (at least 50 cfs) below its known parts is not used. */
  function totalRelease(total, turbine, spill) {
    var parts = (turbine || 0) + (spill || 0);
    if (total !== null && total >= parts - Math.max(50, parts * 0.1)) return { cfs: total, source: 'reported' };
    if (turbine !== null && spill !== null) return { cfs: Math.round(turbine + spill), source: 'calculated' };
    return { cfs: null, source: null };
  }

  function cleanCurrent(cur, unitMw, latest) {
    var c = Object.assign({}, cur && typeof cur === 'object' ? cur : {});
    ['gen_mwh', 'units_equiv', 'turbine_cfs', 'spill_cfs', 'release_cfs'].forEach(function (k) { c[k] = atLeast0(c[k]); });
    ['lake_ft', 'tailwater_ft'].forEach(function (k) { c[k] = above0(c[k]); });
    c.lake_vs_top_conservation_ft = anyNum(c.lake_vs_top_conservation_ft);
    // Total release. The Corps posts turbine flow before spillway flow, so a total without a spillway figure is only
    // the turbine part. A feed without `release_source` (before R1 Batch 2) counted a missing spillway as zero.
    if (c.release_source !== 'reported' && c.release_source !== 'calculated') c.release_source = null;
    if (c.release_cfs !== null && c.spill_cfs === null && (c.release_source === 'calculated' ||
        (!c.release_source && c.turbine_cfs !== null && Math.abs(c.release_cfs - c.turbine_cfs) <= 1))) c.release_cfs = null;
    var total = totalRelease(c.release_cfs, c.turbine_cfs, c.spill_cfs);
    if (total.source !== 'reported') c.release_source = total.source; // a feed that doesn't say where its total came from stays unlabelled
    c.release_cfs = total.cfs;
    var t = time(c.hour_start);
    if (t === null || t > latest) c.hour_start = null;
    // units_equiv is only MWh divided by one unit's size and rounded, so near zero it proves nothing without the MWh.
    var idle = c.units_equiv !== null && c.units_equiv < 0.05;
    if (c.gen_mwh === null && idle) c.units_equiv = null;
    if (c.gen_mwh === 0 && c.units_equiv !== null && !idle) c.gen_mwh = c.units_equiv = null; // the two disagree
    if (c.gen_mwh !== null && c.units_equiv === null && unitMw) c.units_equiv = Math.round((c.gen_mwh / unitMw) * 100) / 100;
    return c;
  }

  /** The lake and tailwater level, taken out of `current` so that no page can show one without asking levels() how old it is.
   *  The history says when each was last measured, and a time in the feed itself counts too: the older of the two is believed. */
  function takeLevels(c, rows, latest) {
    var seen = [null, null];
    rows.forEach(function (r) { for (var i = 0; i < 2; i++) if (r[5 + i] !== null) seen[i] = Date.parse(r[0]); });
    function at(row, own) {
      var t = [row, time(own)].filter(function (x) { return x !== null && x <= latest; });
      return t.length ? Math.min.apply(null, t) : null;
    }
    var out = { lake: c.lake_ft, vs: c.lake_vs_top_conservation_ft, lakeAt: at(seen[0], c.lake_at), tailwater: c.tailwater_ft, tailwaterAt: at(seen[1], c.tailwater_at) };
    ['lake_ft', 'lake_vs_top_conservation_ft', 'tailwater_ft'].forEach(function (k) { delete c[k]; });
    return out;
  }

  /** The levels that may be shown at this moment. Each one's age is measured against the clock, on its own, whatever the age of
   *  the generation reading beside it. A tailwater level more than 3 hours old, or one that nothing dates, is unknown. The lake
   *  moves slowly: after 3 hours it is `lakeLate` and only shown with its time, and after a day it is unknown too. */
  function levels(f, now) {
    var l = f.levels;
    function fresh(t, max) { return t !== null && now - t <= max && now - t >= -5 * 60e3; }
    var lake = l.lake !== null && fresh(l.lakeAt, 24 * HOUR), tail = l.tailwater !== null && fresh(l.tailwaterAt, LATE_MIN * 60e3);
    return { lake: lake ? l.lake : null, vs: lake ? l.vs : null, lakeAt: lake ? l.lakeAt : null, lakeLate: lake && gaugeLate(l.lakeAt, now), tailwater: tail ? l.tailwater : null, tailwaterAt: tail ? l.tailwaterAt : null };
  }

  /** Hour-by-hour history with every missing hour put back as a row of nulls. */
  function cleanRows(rows, latest) {
    var at = {}, newest = null, oldest = null;
    list(rows).forEach(function (r) {
      var t = Array.isArray(r) ? time(r[0]) : null;
      if (t === null || t > latest) return;
      t = Math.floor(t / HOUR) * HOUR;
      var v = [atLeast0(r[1]), atLeast0(r[2]), atLeast0(r[3]), atLeast0(r[4]), above0(r[5]), above0(r[6])], old = at[t];
      at[t] = old ? v.map(function (x, i) { return x === null ? old[i] : x; }) : v;
      newest = newest === null ? t : Math.max(newest, t);
      oldest = oldest === null ? t : Math.min(oldest, t);
    });
    var out = [];
    if (newest === null) return out;
    // An hour never says where its total came from. One that only repeats the turbine flow, with no spillway figure, is
    // no proof of the total. Two rows for the same hour can each hold half of it, so this looks at the finished hour.
    Object.keys(at).forEach(function (t) {
      var v = at[t]; // [generation, turbine, spillway, total, lake, tailwater]
      if (v[3] !== null && v[1] !== null && v[2] === null && Math.abs(v[3] - v[1]) <= 1) v[3] = null;
    });
    for (var t = Math.max(oldest, newest - 45 * 24 * HOUR); t <= newest; t += HOUR) out.push([new Date(t).toISOString()].concat(at[t] || [null, null, null, null, null, null]));
    return out;
  }

  /**
   * A checked copy of one river's feed file, or null when the file isn't for the river that was asked for.
   * `want` = {id, name, river} of the selected river; names that contradict it reject the file. A page that only knows
   * the ID still has the names checked, from RIVERS.
   */
  function checkFeed(f, want) {
    if (!f || typeof f !== 'object' || !f.dam || typeof f.dam !== 'object') return null;
    if (want) want = Object.assign({}, RIVERS[want.id], want);
    if (want) for (var k of ['id', 'name', 'river']) if (want[k] && (k === 'id' || f.dam[k] != null) && f.dam[k] !== want[k]) return null;
    if (done.has(f)) return f;
    var made = time(f.generated_at), latest = made === null ? Infinity : made + HOUR; // nothing can be measured after the feed was made
    var out = Object.assign({}, f);
    out.dam = Object.assign({}, f.dam, { units: above0(f.dam.units), unit_mw: above0(f.dam.unit_mw), unit_cfs: above0(f.dam.unit_cfs), top_conservation_ft: above0(f.dam.top_conservation_ft) });
    out.current = cleanCurrent(f.current, out.dam.unit_mw, latest);
    out.schedule = list(f.schedule).filter(function (d) { return d && dateOk(d.date); }).map(function (d) {
      var mw = hours24(d.scheduled_mw, atLeast0);
      // When SWPA's page was last read successfully. A feed from before R1 Batch 3 only says when this version was first seen.
      // A check that is later than the feed itself never happened, so an earlier one counts instead.
      var seen = [time(d.checked_at), time(d.fetched_at)].filter(function (t) { return t !== null && t <= (made === null ? Date.now() : made); });
      return Object.assign({}, d, { checked: seen.length ? Math.max.apply(null, seen) : null, scheduled_mw: mw, scheduled_mwh: known(mw) === 24 ? sum(mw) : null, actual_mwh: hours24(d.actual_mwh, atLeast0) });
    });
    out.forecast = list(f.forecast).filter(function (d) { return d && dateOk(d.date); }).map(function (d) {
      return Object.assign({}, d, { p_generate: chance(d.p_generate), hourly_p: hours24(d.hourly_p, chance), likely_units: hours24(d.likely_units, atLeast0), expected_mwh: atLeast0(d.expected_mwh) });
    });
    out.rain_forecast = list(f.rain_forecast).filter(function (r) { return r && num(r.rain_in) && num(r.pop); });
    out.hourly = Object.assign({}, f.hourly, { rows: cleanRows(f.hourly && f.hourly.rows, latest) });
    out.levels = takeLevels(out.current, out.hourly.rows, latest);
    done.add(out);
    return out;
  }

  /**
   * Whether a downloaded file may replace the last good copy. `f` is the file as it arrived, before checkFeed, and `path` its
   * name in the feed ("norfork.json"). A damaged file can often still be shown, but it never takes a good one's place: every
   * part that backend/collect.py always writes must be there and sound. A reading may be null, because that is how the
   * collector says "unknown"; one that is missing, negative or not a number is damage. Every kind of file must say when it was
   * published, or nothing could tell an old copy from a new one, and hold as many parts as were written. Same rules as FeedWhole.kt (Android) and FeedWhole.swift (Apple).
   */
  function whole(path, f) {
    if (!sealed(f) || !isTime(f.generated_at)) return false;
    var id = path.replace(/\.json$/, '').split('/').pop();
    if (path === 'index.json') return every(f.dams, function (d) { return text(d.id) && text(d.name) && text(d.river); }) && Object.keys(RIVERS).every(function (k) { return f.dams.some(function (d) { return d.id === k; }); });
    if (RIVERS[id] && path === id + '.json') return wholeRiver(f, id);
    // USGS readings: every list is [[time, value]], and a list that the gauge has nothing for is left out.
    if (path.indexOf('gauges/') === 0) return f.site === id && obj(f.series) && Object.keys(f.series).length > 0 && Object.keys(f.series).every(function (k) { return rowsOk(f.series[k], function (r) { return r.length >= 2 && r.every(num); }); });
    // Daily lake level and generation, [[date, lake, MWh]].
    if (path === id + '.json' && /_history$/.test(id)) return f.dam === id.replace(/_history$/, '') && rowsOk(f.rows, function (r) { return r.length === 3 && dateOk(r[0]) && r.slice(1).every(function (v) { return v === null || num(v); }); });
    var kind = OTHER[path.split('/')[0]];
    return !!kind && path.split('/').length === 2 && kind(f, id); // a kind of file this doesn't know is never saved unchecked
  }

  /** How many named values and list entries `v` holds at every depth. backend/seal.py writes this number as `parts`. */
  function size(v) {
    if (!v || typeof v !== 'object') return 0;
    return Object.keys(v).reduce(function (n, k) { return k === 'parts' ? n : n + 1 + size(v[k]); }, 0);
  }
  /** Whether nothing was lost: a file, or its fishing rules, holds exactly as many parts as it says. */
  function sealed(o) { return obj(o) && o.parts === size(o); }

  /** Whether a file is for the river or gauge in its name. One that isn't, or that isn't an object, is no answer at all. */
  function ours(path, f) {
    if (!obj(f)) return false;
    var p = path.replace(/\.json$/, '').split('/'), id = p.pop(), of = obj(f.dam) ? f.dam : obj(f.water) ? f.water : {};
    if (!p.length) return RIVERS[id] ? of.id === id : /_history$/.test(id) ? f.dam === id.replace(/_history$/, '') : true;
    var named = { maps: f.id, gauges: f.site, fishing: of.id, guides: f.dam_id, local: f.river, hatches: f.river, water_temp: f.river, weather: f.river === undefined ? id : f.river }; // (older weather files don't name it)
    return !(p[0] in named) || named[p[0]] === id;
  }

  /** The files without river readings: for the river in their name, and with the parts their screen needs. */
  var OTHER = {
    maps: function (f, id) {
      // The closed water and special-regulation areas are part of a whole map: a map that lost them would show closed water as open.
      // Every dam has both (the 100 yards below it are always closed); a river without any says so with an empty list.
      function areas(k) { var l = f[k]; return every(l, area) && (l.length > 0 || !RIVERS[id]); }
      return f.id === id && areas('areas') && areas('closures') && text(f.river) && pair(f.dam) && ['bbox', 'mapBbox'].every(function (k) { return Array.isArray(f[k]) && f[k].length === 4 && f[k].every(num); }) &&
        Array.isArray(f.riverLine) && f.riverLine.length > 10 && f.riverLine.every(pair) && ['lake', 'lakeOutline'].every(function (k) { return Array.isArray(f[k]) && f[k].every(function (l) { return Array.isArray(l) && l.every(pair); }); }) &&
        some(f.points, function (p) { return text(p.name) && pair(p.coord); }) && (f.gauges == null || every(f.gauges, function (g) { return text(g.usgs); }));
    },
    weather: function (f, id) {
      function period(p) { return isTime(p.startTime) && written(p, ['temperature'], num) && typeof p.shortForecast === 'string'; }
      return f.river === id && written(f, ['station'], obj) && some(f.hourly, period) && some(f.daily, period) &&
        written(f, ['observation'], function (o) { return obj(o) && (o.temperature == null || (obj(o.temperature) && written(o.temperature, ['value'], num))); });
    },
    // Normal water temperature: one entry for each day of the year, or null for a gauge without enough years.
    water_temp: function (f, id) { return f.river === id && some(f.sites, function (s) { return text(s.usgs) && text(s.name) && written(s, ['normal_by_doy'], function (l) { return Array.isArray(l) && l.length >= 365 && l.every(function (d) { return d === null || (Array.isArray(d) && d.length >= 3 && d.every(num)); }); }); }); },
    fishing: function (f, id) { var d = f.dam || f.water; return obj(d) && d.id === id && rules(f.regulations); },
    local: function (f, id) { return f.river === id && obj(f.emergency) && text(f.emergency.call_first) && obj(f.safety) && Array.isArray(f.safety.tips) && f.safety.tips.length > 0 && f.safety.tips.every(text); },
    hatches: function (f, id) { return f.river === id && some(f.hatches, function (h) { return text(h.name) && Array.isArray(h.months) && h.months.every(num); }); },
    guides: function (f, id) { return f.dam_id === id && some(f.entries, function (e) { return text(e.name); }); }
  };
  /** A stretch of river with its own rule: what it is, where it runs, its line on the map, and its dates if it has any. */
  function area(a) {
    return text(a.name) && text(a.kind) && num(a.fromMile) && num(a.toMile) && Array.isArray(a.line) && a.line.length > 1 && a.line.every(pair) &&
      (a.season == null || (Array.isArray(a.season) && a.season.length === 2 && a.season.every(function (d) { return /^\d\d-\d\d$/.test(d); })));
  }
  /** A river's fishing rules: all that was written, with a summary, and sections that each have a name and at least one rule. */
  function rules(r) { return sealed(r) && text(r.summary) && some(r.sections, function (s) { return text(s.name) && Array.isArray(s.rules) && s.rules.length > 0 && s.rules.every(text); }); }
  function pair(v) { return Array.isArray(v) && v.length >= 2 && v.every(num); }
  function some(l, ok) { return every(l, ok) && l.length > 0; }

  /** Whether a whole file should take the place of the good copy `saved`: not when it was made earlier, as when a server in
   *  between hands out an old copy, and not when it doesn't say when it was made. A saved copy without a time comes from an
   *  earlier version of the app; a saved time in the future comes from a wrong clock. Neither holds anything back. */
  function replaces(f, saved, now) {
    return notOlder(f, saved, now);
  }

  /** The same for a screen that has nothing whole to show: a damaged file may still take the place of a damaged one that is
   *  `shown`, but never of one that was made later, and never without saying when it was made. */
  function notOlder(f, shown, now) {
    var a = obj(f) ? time(f.generated_at) : null, b = obj(shown) ? time(shown.generated_at) : null;
    return a !== null && (b === null || a >= b || b > now + 5 * 60e3);
  }

  /** How old a forecast is, by when its file was made. After 3 hours it is `late` and says so; after a day, or when nothing says
   *  how old it is, it is `gone`: not shown any more. */
  function forecastAge(made, now) { var t = time(made); return { made: t, late: gaugeLate(t, now), gone: t === null || now - t > 24 * HOUR }; }
  /** Our generation forecast, as long as it may still be used. */
  function outlook(f, now) { return forecastAge(f.generated_at, now).gone ? [] : f.forecast; }

  /** Whether a gauge reading (ms) is too old, or too far ahead, to stand for the water now. */
  function gaugeLate(t, now) { return !num(t) || now - t > LATE_MIN * 60e3 || now - t < -5 * 60e3; }
  function obj(v) { return !!v && typeof v === 'object' && !Array.isArray(v); }
  function rowsOk(l, ok) { return Array.isArray(l) && l.length > 0 && l.every(function (r) { return Array.isArray(r) && ok(r); }); }
  function text(v) { return typeof v === 'string' && v.trim() !== ''; }
  function every(l, ok) { return Array.isArray(l) && l.every(function (x) { return obj(x) && ok(x); }); }
  function written(o, keys, ok) { return keys.every(function (k) { return o[k] === null || (o[k] !== undefined && ok(o[k])); }); }
  function hours(l, ok) { return Array.isArray(l) && l.length === 24 && l.every(function (v) { return v === null || ok(v); }); }
  function min0(v) { return num(v) && v >= 0; }
  function isTime(v) { return time(v) !== null; }
  function wholeRiver(f, id) {
    var c = f.current, h = f.hourly;
    return !!checkFeed(f, { id: id }) && ['name', 'river'].every(function (k) { return text(f.dam[k]); }) && ['units', 'unit_mw', 'unit_cfs'].every(function (k) { return above0(f.dam[k]) !== null; }) &&
      obj(c) && written(c, ['hour_start', 'lake_at'], isTime) && written(c, ['lake_vs_top_conservation_ft'], num) &&
      written(c, ['gen_mwh', 'units_equiv', 'turbine_cfs', 'spill_cfs', 'release_cfs', 'lake_ft', 'tailwater_ft'], min0) && [undefined, null, 'reported', 'calculated'].indexOf(c.release_source) >= 0 &&
      every(f.schedule, function (d) { return dateOk(d.date) && hours(d.scheduled_mw, min0) && hours(d.actual_mwh, num) && ['fetched_at', 'checked_at'].every(function (k) { return d[k] == null || isTime(d[k]); }); }) &&
      every(f.forecast, function (d) { return dateOk(d.date) && written(d, ['p_generate'], function (v) { return chance(v) !== null; }) && hours(d.hourly_p, function (v) { return chance(v) !== null; }) && (d.likely_units == null || hours(d.likely_units, min0)); }) &&
      // One odd value from the Corps would stay in the history for 30 days, so a negative one here is shown as unknown and
      // does not stop every update until it is gone.
      obj(h) && String(h.columns) === 'hour_start,gen_mwh,turbine_cfs,spill_cfs,release_cfs,lake_ft,tailwater_ft' && Array.isArray(h.rows) &&
      h.rows.every(function (r) { return Array.isArray(r) && r.length === 7 && isTime(r[0]) && r.slice(1).every(function (v) { return v === null || num(v); }); }) &&
      written(f, ['research', 'fly_report', 'river_report'], obj) && written(f, ['regulations'], rules) && Array.isArray(f.flies) && written(f, ['rain_forecast'], Array.isArray);
  }

  /** What the newest reading proves: 'running', 'zero' (a measured zero) or 'unknown'. Takes a checked feed. */
  function reading(f) {
    var c = f.current;
    if (c.hour_start === null) return 'unknown';
    if (c.gen_mwh > 0 || c.units_equiv > 0) return 'running';
    return c.gen_mwh === 0 ? 'zero' : 'unknown';
  }

  /** When the newest generation reading was measured: {end: ms, min: minutes since, late}. Null if there is none, or
   *  if it lies in this device's future (then the clock or the stamp is wrong and no age can be trusted). */
  function observed(f, now) {
    var c = f.current;
    if (c.hour_start === null || reading(f) === 'unknown') return null;
    var end = Date.parse(c.hour_start) + HOUR, age = now - end;
    return age < -5 * 60e3 ? null : { end: end, min: Math.max(0, Math.floor(age / 60e3)), late: age > LATE_MIN * 60e3 };
  }

  /** The newest hour with a believable total, for when the current hour has none yet: {end: ms, cfs, source}, or null. */
  function lastRelease(f, now) {
    var rows = f.hourly.rows;
    for (var i = rows.length - 1; i >= 0; i--) {
      var end = Date.parse(rows[i][0]) + HOUR;
      if (now - end > LATE_MIN * 60e3) return null;
      var total = totalRelease(rows[i][4], rows[i][2], rows[i][3]); // [start, gen, turbine, spillway, release, …]
      if (total.cfs !== null && end <= now) return { end: end, cfs: total.cfs, source: total.source };
    }
    return null;
  }

  /** The hours between the newest reading and this one that SWPA scheduled a run for. Nothing has been observed for them yet,
   *  so a zero from before them says nothing about the water now. Each is looked up by its own Central time, because the
   *  clock skips or repeats an hour twice a year. */
  function ranSince(f, now) {
    var o = observed(f, now), out = [];
    for (var t = o ? o.end : now; t < Math.floor(now / HOUR) * HOUR; t += HOUR) {
      var p = {};
      CENTRAL.formatToParts(new Date(t)).forEach(function (x) { p[x.type] = x.value; });
      var c = dayHours(f, p.year + '-' + p.month + '-' + p.day)[Number(p.hour)];
      if (c.on && c.sched) out.push(c);
    }
    return out;
  }
  function ranNote(f, now) {
    return 'Generation was scheduled after the last reading, so the water may be up.' + (ranSince(f, now).some(function (c) { return c.old; }) ? ' The schedule has not been verified.' : '');
  }

  /**
   * One status for every page. `today` and `hour` are Central time.
   * unknown | delayed | on | low (under half a unit) | release (no generation, but water is being let out)
   * | due (none observed yet, scheduled now) | ran (none observed, but a scheduled run has passed since) | soon (none observed, expected later today) | off (a measured zero)
   * None of them means the river is safe. "low" is not called minimum flow: most such hours at Greers Ferry and
   * Beaver are the first hour of a start-up.
   */
  function status(f, now, today, hour) {
    var o = observed(f, now), c = f.current;
    if (!o) return 'unknown';
    if (o.late) return 'delayed';
    if (reading(f) === 'running') return c.units_equiv !== null && c.units_equiv < HALF_UNIT ? 'low' : 'on';
    // A tenth of one unit: in the year to Dec 2026 the routine release with no generation never passed 207 cfs (Norfork).
    // It marks out a substantial release; staying under it does not make the river safe. Without a total, the known parts count.
    var known = c.release_cfs !== null ? c.release_cfs : (c.turbine_cfs || 0) + (c.spill_cfs || 0);
    if (known > (f.dam.unit_cfs || 3000) * 0.1) return 'release';
    var cells = dayHours(f, today);
    if (cells[hour].on && cells[hour].sched) return 'due';
    if (ranSince(f, now).length) return 'ran';
    return cells.slice(hour).some(function (x) { return x.on; }) ? 'soon' : 'off';
  }
  var statusText = { on: 'Generating', low: 'Generating at low output', release: 'No generation observed', due: 'Scheduled to be running now', ran: 'Scheduled since the last reading', soon: 'Generation later today', off: 'No generation observed', delayed: 'Data delayed', unknown: 'Generation status unknown' };

  /** Was this day's schedule read from SWPA in the last 3 hours? An older copy may have been changed since. A check that
   *  lies in this device's future proves nothing (5 minutes are allowed for a slow clock, as for readings). */
  function verified(d, now) { return d.checked !== null && now - d.checked >= -5 * 60e3 && now - d.checked <= LATE_MIN * 60e3; }

  /**
   * One day as 24 hours, from a checked feed. Each hour: `on` (at least half a unit), `units` (null if unknown),
   * `mw` and `sched` (true = SWPA's schedule), `old` (true = that schedule was not rechecked in the last 3 hours),
   * `na` (true = nobody has told us), `chance` (true = only our forecast covers this hour, and it doesn't expect a run:
   * a forecast is never "off").
   * SWPA's hours always win. An hour missing from a posted schedule can still be "likely on" from our forecast,
   * but a forecast of "off" does not fill the hole: that hour stays unknown.
   */
  function dayHours(f, date, threshold) {
    var s = f.schedule.filter(function (d) { return d.date === date; })[0], fc = outlook(f, Date.now()).filter(function (d) { return d.date === date; })[0];
    var posted = !!s && known(s.scheduled_mw) > 0, unit = f.dam.unit_mw, out = [], old = posted && !verified(s, Date.now());
    for (var h = 0; h < 24; h++) {
      var mw = s ? s.scheduled_mw[h] : null, lu = fc ? fc.likely_units[h] : null, p = fc ? fc.hourly_p[h] : null;
      if (mw !== null) {
        // Without the size of one unit we can't tell a small run from a large one, so any output counts.
        var on = unit ? mw >= unit * HALF_UNIT : mw > 0;
        out.push({ on: on, low: mw > 0 && !on, units: on ? (unit ? Math.max(1, Math.round(mw / unit)) : null) : 0, mw: mw, p: p, sched: true, old: old, na: false, chance: false });
      } else {
        var likely = lu !== null ? lu > 0 : p !== null && p >= (threshold || 0.5);
        out.push({ on: likely, low: false, units: likely ? lu : 0, mw: null, p: p, sched: false, old: false, na: !likely && (posted || (lu === null && p === null)), chance: !likely && !posted && (lu !== null || p !== null) });
      }
    }
    return out;
  }

  /** Longest daylight run (5am to 8pm) with nothing on a verified SWPA schedule, where our forecast agrees:
   *  [first hour, last hour], or null. A forecast alone never makes such a run. */
  function calmHours(f, date) {
    var fc = outlook(f, Date.now()).filter(function (d) { return d.date === date; })[0];
    if (!fc || known(fc.hourly_p) < 24) return null; // a missing hour is not a calm hour
    var best = null, start = null;
    dayHours(f, date).forEach(function (c, h) {
      if (h < 5 || h > 20) return;
      if (c.sched && !c.old && c.mw === 0 && c.p < 0.15 && !(fc.likely_units[h] > 0)) {
        if (start === null) start = h;
        if (!best || h - start > best[1] - best[0]) best = [start, h];
      } else start = null;
    });
    return best && best[1] - best[0] >= 2 ? best : null;
  }

  root.feedCheck = { RIVERS: RIVERS, num: num, checkFeed: checkFeed, whole: whole, ours: ours, forecastAge: forecastAge, outlook: outlook, replaces: replaces, notOlder: notOlder, rules: rules, levels: levels, gaugeLate: gaugeLate, reading: reading, observed: observed, lastRelease: lastRelease, status: status, statusText: statusText, ranNote: ranNote, dayHours: dayHours, verified: verified, SAFETY: 'Generation and river levels can change without notice. This app does not establish that it is safe to enter the river.', OLD_SCHEDULE: 'Previously published schedule — verification unavailable', calmHours: calmHours, known: known, sum: sum };
})(typeof window !== 'undefined' ? window : globalThis);
