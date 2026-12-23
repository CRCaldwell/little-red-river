// The river maps: names never pile up, nothing is unreachable, and regulation areas are drawn exactly where the feed says.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { buildScene, fit, stretch, layout, hit, toScreen, areasAt, areasOn, ready, closedNow, nextTo, untilMidnight, estimated, gps, inSeason, otherSeasons, riverDay, nearestAccess, wrap, isMouth, BUTTONS, FONTS, MILE } from '../../docs/app/js/rivermap.js';

const RIVERS = ['greers_ferry', 'bull_shoals', 'norfork', 'beaver', 'ouachita', 'spring_river'];
const json = (p) => JSON.parse(readFileSync(new URL(`../../${p}`, import.meta.url)));
const scenes = Object.fromEntries(RIVERS.map((r) => [r, buildScene(ready(json(`data/rivermaps/${r}.json`)), json(`docs/app/rivers/${r}.json`))]));
const measure = (t, f) => t.length * FONTS[f].size * 0.56;
const WINTER = '12-23', SUMMER = '07-04', DAYS = [WINTER, SUMMER];
const SCREENS = [[361, 580], [780, 560], [1068, 612], [1900, 1000]];
const cross = (a, b) => a[0] < b[2] - 0.5 && a[2] > b[0] + 0.5 && a[1] < b[3] - 0.5 && a[3] > b[1] + 0.5;
const length = (pts, S) => pts.map(S).reduce((d, p, i, q) => d + (i ? Math.hypot(p[0] - q[i - 1][0], p[1] - q[i - 1][1]) : 0), 0);
const views = (s, W, H) => [fit(s.river, W, H), ...s.sections.map((x) => fit(stretch(s, x.from, x.to), W, H))];

test('Names never overlap each other or a symbol, on any river, stretch or screen', () => {
  for (const day of DAYS) for (const r of RIVERS) for (const [W, H] of SCREENS) for (const v of views(scenes[r], W, H)) {
    const l = layout(scenes[r], v, W, H, measure, { day }), boxes = l.labels.filter((x) => x.box);
    boxes.forEach((a, i) => {
      if (a.font === 'dam') return;   // the dam's name always shows
      for (const b of boxes.slice(i + 1)) assert.ok(!cross(a.box, b.box), `${r} ${W}: ${a.lines} / ${b.lines}`);
      if (a.leader) for (const b of boxes) if (b !== a && b.font !== 'dam') for (let t = 0; t <= 1; t += 0.1) {
        const [x0, y0, x1, y1] = a.leader, x = x0 + (x1 - x0) * t, y = y0 + (y1 - y0) * t;
        assert.ok(!cross([x, y, x, y], b.box), `${r} ${W}: the leader of ${a.lines} runs through ${b.lines}`);
      }
      for (const k of l.markers) assert.ok(!cross(a.box, [k.x - k.r, k.y - k.r, k.x + k.r, k.y + k.r]), `${r} ${W}: ${a.lines} covers ${k.p?.name}`);
      assert.ok(a.box[0] >= 0 && a.box[2] <= W && a.box[1] >= 0 && a.box[3] <= H, `${r}: ${a.lines} runs off the map`);
    });
  }
});

test('The long White River is calm at first and fills in as you zoom', () => {
  const s = scenes.bull_shoals, [W, H] = [361, 580], v = fit(s.river, W, H);
  const far = layout(s, v, W, H, measure), near = layout(s, fit(stretch(s, 0, 9), W, H), W, H, measure);
  assert.ok(far.labels.length <= 30, `${far.labels.length} names at the start`);
  assert.ok(far.hidden > 20);
  assert.ok(near.markers.some((k) => k.kind === 'dock') && !far.markers.some((k) => k.kind === 'dock'));
  assert.ok(!far.markers.concat(near.markers).some((k) => k.p && isMouth(k.p)), 'creek mouths are written along the creek, not dotted');
});

test('Zoomed all the way in, every place shows and a tap on it opens it', () => {
  const [W, H] = [361, 580];
  for (const r of RIVERS) for (const q of scenes[r].points) {
    if (isMouth(q.p) && !scenes[r].orphanMouths.has(q.i)) continue;
    const v = { x: q.at[0], y: q.at[1], s: 700 / MILE }, l = layout(scenes[r], v, W, H, measure);
    const k = l.markers.find((x) => x.p === q.p);
    assert.ok(k, `${r}: ${q.p.name} can never be seen`);
    assert.ok(Math.hypot(k.x - W / 2, k.y - H / 2) < 32, `${r}: ${q.p.name} is drawn away from its spot`);
    assert.equal(hit(scenes[r], v, W, H, l, k.x, k.y)?.point?.name, q.p.name, r);
  }
});

test('Every creek mouth in the feed has a creek to tap, and the tap finds it', () => {
  for (const r of RIVERS) {
    const s = scenes[r];
    for (const p of s.m.points.filter(isMouth)) assert.ok(s.creeks.some((c) => c.point === p), `${r}: ${p.name}`);
    for (const c of s.creeks) {
      const found = [0.2, 0.4, 0.6, 0.8].some((f) => {
        const at = c.pts[Math.floor(c.pts.length * f)], v = { x: at[0], y: at[1], s: 500 / MILE };
        return hit(s, v, 361, 580, layout(s, v, 361, 580, measure), 180.5, 290)?.creek === c.name;
      });
      assert.ok(found, `${r}: ${c.name}`);
    }
  }
});

test('Regulation areas start and end where the feed says, and keep their dates on the map', () => {
  for (const r of RIVERS) for (const { a, pts } of scenes[r].areas) {
    const w = scenes[r].w, off = (p, c) => Math.hypot(p[0] - w(c)[0], p[1] - w(c)[1]);
    assert.ok(off(pts[0], a.line[0]) < 60 && off(pts.at(-1), a.line.at(-1)) < 60, `${r}: ${a.name}`);
    const len = pts.slice(1).reduce((t, p, i) => t + Math.hypot(p[0] - pts[i][0], p[1] - pts[i][1]), 0) / MILE;
    assert.ok(Math.abs(len - (a.toMile - a.fromMile)) < 0.12, `${r}: ${a.name} is ${len} miles`);
  }
  assert.deepEqual(wrap('Bull Shoals Dam catch-and-release (Feb 1-Oct 31)').at(-1), '(Feb 1-Oct 31)');
  assert.deepEqual(wrap('Seasonal brown trout catch-and-release (Nov 1-Jan 31)').at(-1), '(Nov 1-Jan 31)');
  const s = scenes.bull_shoals, [W, H] = [1068, 612], v = fit(stretch(s, 0, 4), W, H);
  const dates = (day) => layout(s, v, W, H, measure, { day }).labels.filter((l) => l.area).map((l) => l.lines.at(-1)).filter((t) => /^\(/.test(t)).sort();
  assert.deepEqual(dates(SUMMER), ['(Feb 1-Oct 31)', '(Nov 1-Jan 31)']);   // seasonal area below the dock, dashed
  assert.deepEqual(dates(WINTER), ['(Nov 1-Jan 31)', '(Nov 1-Jan 31)']);
});

test('A place near the end of a regulation area is called near it, never plainly inside or outside', () => {
  const m = scenes.bull_shoals.m, at = (mile) => areasAt(m, mile).map(({ a, edge }) => `${edge ? 'edge' : 'in'} ${a.name}`);
  assert.deepEqual(at(22), ['in Rim Shoals catch-and-release']);
  assert.deepEqual(at(22.75), ['edge Rim Shoals catch-and-release']);
  assert.deepEqual(at(23), ['edge Rim Shoals catch-and-release']);
  assert.deepEqual(at(30), []); assert.deepEqual(at(null), []);
});

test('Nearest access looks both ways and skips the place itself', () => {
  const { up, down } = nearestAccess(scenes.bull_shoals.m, 31, 'Buffalo City Access');
  assert.equal(up.name, 'Ranchette Access'); assert.equal(down.name, 'Cartney Walk-in Access');
});

test('Without the setting file the map still draws the river, places and areas', () => {
  for (const r of RIVERS) {
    const s = buildScene(ready(json(`data/rivermaps/${r}.json`))), v = fit(s.river, 361, 580), l = layout(s, v, 361, 580, measure);
    assert.ok(l.markers.length >= 3 && s.areas.length === (s.m.areas || []).length, r);
  }
});

test('Places sit on the drawn river, not beside it', () => {
  for (const r of RIVERS) {
    const s = scenes[r], v = fit(s.river, 1000, 600), S = toScreen(v, 1000, 600);
    for (const q of s.points.filter((x) => ['ramp', 'shoal', 'dock', 'lodge'].includes(x.p.type))) {
      const [x, y] = S(q.at), d = Math.min(...s.river.map((p) => { const t = S(p); return Math.hypot(t[0] - x, t[1] - y); }));
      assert.ok(d < 22, `${r}: ${q.p.name} ${d}`);
    }
  }
});

// A band shorter than 30 pixels (JFK, with the whole Little Red on screen) may go unnamed: its stretch button names it.
test('Regulation areas and youth water keep their names on a phone and a computer', () => {
  for (const day of DAYS) for (const [W, H] of SCREENS) for (const r of RIVERS) for (const v of views(scenes[r], W, H)) {
    const keepClear = [[W - 58, 0, W, 290], [W - 290, H - 32, W, H]];
    const l = layout(scenes[r], v, W, H, measure, { keepClear, day }), S = toScreen(v, W, H);
    if (l.ppm < 30) continue;
    for (const { a, pts } of areasOn(scenes[r], day)) if (length(pts, S) >= 30 && pts.every((p) => { const [x, y] = S(p); return x > 40 && x < W - 100 && y > 40 && y < H - 60; }))
      assert.ok(l.labels.some((x) => x.area === a.name), `${r} ${W}: ${a.name} has no name`);
    for (const k of l.markers) if (k.kind === 'youth' && k.x > 60 && k.x < W - 100 && k.y > 60 && k.y < H - 60)
      assert.ok(l.labels.some((x) => x.i === k.i), `${r} ${W}: ${k.p.name} has no name`);
  }
});

test("An area's name is never led across another area's band", () => {
  for (const day of DAYS) for (const [W, H] of [...SCREENS, [393, 300]]) for (const r of RIVERS) for (const v of views(scenes[r], W, H)) {
    const l = layout(scenes[r], v, W, H, measure, { day }), S = toScreen(v, W, H);
    for (const n of l.labels) if (n.area && n.leader) for (const { a, pts } of areasOn(scenes[r], day)) if (a.name !== n.area)
      for (let t = 0; t <= 1; t += 0.05) for (const p of pts) {
        const [x0, y0, x1, y1] = n.leader, [x, y] = S(p);
        assert.ok(Math.hypot(x0 + (x1 - x0) * t - x, y0 + (y1 - y0) * t - y) > l.half + 3, `${r} ${W}: ${n.area} is led across ${a.name}`);
      }
  }
});

// AGFC Code N1.03, B.2.f-h: closed Nov 1-Jan 31 from 100 yards below the dam to the wing dike at the state park trout dock,
// the brown trout area from that dike to the end of the park, and catch-and-release below the dam Feb 1-Oct 31.
test('Below Bull Shoals Dam the winter closure ends at the trout dock, where the brown trout area begins', () => {
  const { m } = scenes.bull_shoals, of = (kind) => m.areas.find((a) => a.kind === kind), closed = of('closed'), brown = of('seasonal');
  const dock = m.points.find((p) => p.name === 'State Park Trout Dock');
  assert.equal(closed.toMile, dock.mile); assert.equal(brown.fromMile, dock.mile);
  assert.ok(closed.fromMile <= 0.06 && Math.abs(dock.mile - 1.4) < 0.1);
  assert.ok(json('data/regulations/bull_shoals.json').sections.some((x) => x.name === closed.reg_section));
  assert.deepEqual(otherSeasons(m, closed).map((a) => a.name), ['Bull Shoals Dam catch-and-release (Feb 1-Oct 31)']);
});

test('The closure is drawn from November 1 through January 31, to the day, and never left out', () => {
  const s = scenes.bull_shoals, kinds = (day) => areasOn(s, day).filter(({ a }) => a.toMile < 3 && a.toMile > 0.1).map(({ a }) => a.kind).sort();
  for (const day of ['11-01', '12-31', '01-01', '01-31']) assert.deepEqual(kinds(day), ['closed', 'seasonal'], day);
  for (const day of ['02-01', '02-29', '07-04', '10-31']) assert.deepEqual(kinds(day), ['cr', 'seasonal'], day);
  assert.ok(inSeason(s.m.areas.find((a) => a.kind === 'seasonal'), '01-31') && !inSeason(s.m.areas.find((a) => a.kind === 'seasonal'), '02-01'));
  // The river's own date counts, not the reader's: 11 pm on October 31 in Arkansas is already November 1 in London.
  assert.equal(riverDay(new Date('2026-11-01T04:00:00Z')), '10-31'); assert.equal(riverDay(new Date('2026-11-01T05:00:00Z')), '11-01');
  assert.equal(riverDay(new Date('2027-02-01T05:59:00Z')), '01-31'); assert.equal(riverDay(new Date('2027-02-01T06:00:00Z')), '02-01');
});

test('A tap on the water below the dam opens the rule in force that day', () => {
  const s = scenes.bull_shoals, c = s.areas.find((x) => x.a.kind === 'closed').pts, p = c[Math.floor(c.length / 2)], v = { x: p[0], y: p[1], s: 0.02 };
  const tap = (day) => { const l = layout(s, v, 361, 580, measure, { day }); return hit(s, v, 361, 580, { ...l, markers: [], labels: [] }, 180.5, 290)?.area; };
  assert.match(tap('12-23'), /^Closed to fishing and wading/); assert.match(tap('07-04'), /catch-and-release \(Feb 1/);
  assert.ok(areasAt(s.m, 0.6, '12-23')[0].a.kind === 'closed' && areasAt(s.m, 0.6, '07-04')[0].a.kind === 'cr');
});

test('Every dam river shows the water closed all year below its dam, with its rule', () => {
  for (const r of ['greers_ferry', 'norfork', 'bull_shoals', 'beaver']) {
    const a = scenes[r].m.areas.find((x) => x.kind === 'closed' && !x.season);
    assert.ok(a && a.fromMile === 0 && Math.abs(a.toMile - 0.057) < 0.01, r);   // 100 yards
    const sec = json(`data/regulations/${r}.json`).sections.find((x) => x.name === a.reg_section);
    assert.ok(sec?.rules.some((x) => /100 yards/.test(x)), `${r}: ${a.reg_section}`);
  }
  for (const r of RIVERS) for (const a of scenes[r].m.areas) assert.ok(json(`data/regulations/${r}.json`).sections.some((x) => x.name === a.reg_section), `${r}: ${a.reg_section}`);
});

test('App versions that do not know closed water never receive it as an ordinary area', () => {
  for (const r of RIVERS) assert.ok((json(`data/rivermaps/${r}.json`).areas || []).every((a) => a.kind !== 'closed'), r);
});

test('A season that cannot be read shows its rule all year', () => {
  const line = [[0, 0], [1, 1]], area = (season) => ({ name: 'x', kind: 'closed', fromMile: 0, toMile: 1, line, season });
  for (const bad of [null, '11-01', [], ['11-01'], ['11-01', '13-01'], ['11-01', '02-30'], ['11-01', '02-31'], ['04-31', '01-31'], ['11-00', '01-31'], ['Nov 1', 'Jan 31'], [1101, 131], {}]) {
    const m = ready({ closures: [area(bad)], areas: [] });
    assert.ok(!('season' in m.areas[0]) && inSeason(m.areas[0], '07-04'), JSON.stringify(bad));
  }
  assert.deepEqual(ready({ closures: [area(['11-01', '01-31'])] }).areas[0].season, ['11-01', '01-31']);
});

test('The winter closure is announced from November 1 through January 31, on Bull Shoals only', () => {
  for (const r of RIVERS) for (const [day, n] of [['10-31', 0], ['11-01', 1], ['01-31', 1], ['02-01', 0]])
    assert.equal(closedNow(scenes[r].m, day).length, r === 'bull_shoals' ? n : 0, `${r} ${day}`);
});

test('Every place has a mile and a coordinate, and says whether the coordinate is ours or published', () => {
  for (const r of RIVERS) for (const p of scenes[r].m.points) {
    assert.ok(p.mile >= 0 && p.coord?.length === 2 && p.source, `${r}: ${p.name}`);
    if (!estimated(p)) assert.match(p.source, /AGFC boating access|GNIS|Hydrography|Overture|OpenStreetMap|USGS|Dams|USACE/, `${r}: ${p.name} claims a published position`);
  }
  assert.equal(gps([-91.9959, 35.5111]), '35.51110, -91.99590');
});

test('The 100-yard closures are measured from the dam and powerhouse themselves, on the feed line and on the drawn river', () => {
  const outlines = json('tests/web/dam-outlines.json');
  for (const r of ['greers_ferry', 'norfork', 'bull_shoals', 'beaver']) {
    const s = scenes[r], a = s.areas.find((x) => x.a.kind === 'closed' && !x.a.season), rings = outlines[r].map((o) => o.map(s.w));
    const off = ([x, y]) => Math.min(...rings.map((o) => { let best = Infinity, inside = false;
      for (let i = 0; i < o.length - 1; i++) { const [ax, ay] = o[i], [bx, by] = o[i + 1], dx = bx - ax, dy = by - ay, t = Math.max(0, Math.min(1, ((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)));
        best = Math.min(best, Math.hypot(ax + t * dx - x, ay + t * dy - y)); if ((ay > y) !== (by > y) && x < ((bx - ax) * (y - ay)) / (by - ay) + ax) inside = !inside; }
      return inside ? 0 : best; }));
    for (const [how, pts] of [['feed', a.a.line.map(s.w)], ['drawn', a.pts]]) {
      assert.ok(off(pts[0]) < 12, `${r} ${how}: starts ${off(pts[0]).toFixed()} m from the dam`);
      assert.ok(Math.abs(off(pts.at(-1)) - 91.4) < 6, `${r} ${how}: ends ${off(pts.at(-1)).toFixed()} m from the dam`);
    }
    assert.ok(off(s.dam) < 12, `${r}: the dam symbol is ${off(s.dam).toFixed()} m from the dam`);
    const next = s.areas.filter((x) => x.a.fromMile === a.a.toMile);
    for (const n of next) assert.deepEqual(n.a.line[0], a.a.line.at(-1), `${r}: a gap before ${n.a.name}`);
  }
});

test('A tap on the year-round closure opens it at any zoom, and each closure leads to the one beside it', () => {
  const YEAR = 'No fishing within 100 yards of the dam';
  for (const r of ['greers_ferry', 'norfork', 'bull_shoals', 'beaver']) for (const day of ['12-23', '07-04']) for (const scale of [0.002, 0.02, 0.1, 0.4]) {
    const s = scenes[r], { pts } = s.areas.find((x) => x.a.name === YEAR);
    for (const p of [pts[0], pts.at(-1), [(pts[0][0] + pts[1][0]) / 2, (pts[0][1] + pts[1][1]) / 2]]) {
      const v = { x: p[0], y: p[1], s: scale }, l = layout(s, v, 361, 580, measure, { day });
      assert.equal(hit(s, v, 361, 580, { ...l, markers: [], labels: [] }, 180.5, 290)?.area, YEAR, `${r} ${day} ${scale}`);
    }
  }
  const { m } = scenes.bull_shoals, year = m.areas.find((a) => a.name === YEAR), winter = m.areas.find((a) => a.kind === 'closed' && a.season);
  assert.deepEqual(nextTo(m, year, '12-23').map((a) => a.name), [winter.name]);
  assert.deepEqual(nextTo(m, year, '07-04').map((a) => a.name), ['Bull Shoals Dam catch-and-release (Feb 1-Oct 31)']);
  assert.ok(nextTo(m, winter, '12-23').includes(year));
});

test('A closure whose dates cannot be read stays on the map, on top and announced, beside the other season', () => {
  const src = json('data/rivermaps/bull_shoals.json'); src.closures.find((a) => a.season).season = ['11-01', '02-31'];
  const m = ready(src), s = buildScene(m, null), shut = m.areas.find((a) => a.undated);
  for (const day of ['12-23', '02-15', '07-04']) {
    assert.ok(areasOn(s, day).some((q) => q.a === shut), day); assert.ok(closedNow(m, day).includes(shut), day);
    const p = s.areas.find((q) => q.a === shut).pts[2], v = { x: p[0], y: p[1], s: 0.05 }, l = layout(s, v, 361, 580, measure, { day });
    assert.equal(hit(s, v, 361, 580, { ...l, markers: [], labels: [] }, 180.5, 290)?.area, shut.name, day);
  }
});

test('The wait for the next day ends at midnight Central, also when the clocks change', () => {
  const at = (t) => untilMidnight(new Date(t));
  assert.equal(at('2027-02-01T05:59:30Z'), 30_000); assert.equal(at('2027-02-01T05:59:59.250Z'), 750); assert.equal(at('2026-11-01T04:59:59Z'), 1000);
  assert.equal(at('2026-12-23T18:00:00Z'), 3_600_000);
  // Clocks change on November 1, 2026 and March 14, 2027. Waiting step by step lands on midnight exactly.
  for (const [from, mid] of [['2026-11-01T05:30:00Z', '2026-11-02T06:00:00Z'], ['2027-03-14T06:30:00Z', '2027-03-15T05:00:00Z'], ['2027-01-31T06:00:00Z', '2027-02-01T06:00:00Z']]) {
    let t = +new Date(from); const day = riverDay(new Date(t)); let n = 0;
    while (riverDay(new Date(t)) === day && n++ < 30) t += at(t);
    assert.equal(new Date(t).toISOString(), new Date(mid).toISOString());
  }
});

test('One damaged closure neither breaks the map nor loses its closed status', () => {
  const m = json('data/rivermaps/norfork.json'), g = json('docs/app/rivers/norfork.json'), real = m.closures[0];
  for (const closures of [[null, real], 'x', { 0: real }, [{ ...real, name: null }], [{ ...real, kind: undefined }], [{ ...real, line: [null, ...real.line, ['a', 1]] }], [{ ...real, line: 5 }]]) {
    const r = ready({ ...m, closures }), s = buildScene(r, g), v = fit(s.river, 393, 520);
    assert.doesNotThrow(() => layout(s, v, 393, 520, measure, { day: WINTER }), JSON.stringify(closures));
    if (Array.isArray(closures)) assert.ok(r.areas.some((a) => a.kind === 'closed' && a.name), JSON.stringify(closures));
  }
});

test("The map's buttons never cover the dam or the river when a river or stretch is first shown", () => {
  for (const r of RIVERS) for (const [W, H] of SCREENS) {
    const s = scenes[r];
    for (const line of [s.river, ...s.sections.map((x) => stretch(s, x.from, x.to))]) {
      const S = toScreen(fit(line, W, H), W, H);
      for (const [x, y] of line.map(S)) assert.ok(x < W - BUTTONS[0] || y > BUTTONS[1], `${r} at ${W}: ${x.toFixed()},${y.toFixed()}`);
    }
  }
});

test("The creek below Norfork Dam carries the name AGFC's rules use, and leads to its rule", () => {
  const s = scenes.norfork, c = s.creeks.find((x) => x.name === 'Dry Run Creek');
  assert.ok(c && !s.creeks.some((x) => x.name === 'Dry Creek'));
  assert.equal(c.point.type, 'youth'); assert.equal(c.point.reg_section, 'Dry Run Creek (youth stream)');
  assert.ok(json('data/regulations/norfork.json').sections.some((x) => x.name === c.point.reg_section && x.youth));
  assert.ok(Math.hypot(...['0', '1'].map((k) => c.pts[0][k] - s.w(c.point.coord)[k])) < 100);
});

test('A shoal beside the access named after it is not written twice until close in', () => {
  const s = scenes.bull_shoals, x = s.sections[0], names = (v) => layout(s, v, 412, 620, measure).labels.map((l) => l.lines.join(' '));
  const v = fit(stretch(s, x.from, x.to), 412, 620);
  assert.ok(names(v).includes('Wildcat Shoals Access') && !names(v).includes('Wildcat Shoals'));
  const at = s.w(s.m.points.find((p) => p.name === 'Wildcat Shoals').coord);
  assert.ok(names({ x: at[0], y: at[1], s: 700 / MILE }).includes('Wildcat Shoals'));
});
