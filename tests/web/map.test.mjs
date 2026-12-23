// The river maps: names never pile up, nothing is unreachable, and regulation areas are drawn exactly where the feed says.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { buildScene, fit, stretch, layout, hit, toScreen, areasAt, nearestAccess, wrap, isMouth, FONTS, MILE } from '../../docs/app/js/rivermap.js';

const RIVERS = ['greers_ferry', 'bull_shoals', 'norfork', 'beaver', 'ouachita', 'spring_river'];
const json = (p) => JSON.parse(readFileSync(new URL(`../../${p}`, import.meta.url)));
const scenes = Object.fromEntries(RIVERS.map((r) => [r, buildScene(json(`data/rivermaps/${r}.json`), json(`docs/app/rivers/${r}.json`))]));
const measure = (t, f) => t.length * FONTS[f].size * 0.56;
const SCREENS = [[361, 580], [780, 560], [1068, 612], [1900, 1000]];
const cross = (a, b) => a[0] < b[2] - 0.5 && a[2] > b[0] + 0.5 && a[1] < b[3] - 0.5 && a[3] > b[1] + 0.5;
const length = (pts, S) => pts.map(S).reduce((d, p, i, q) => d + (i ? Math.hypot(p[0] - q[i - 1][0], p[1] - q[i - 1][1]) : 0), 0);
const views = (s, W, H) => [fit(s.river, W, H), ...s.sections.map((x) => fit(stretch(s, x.from, x.to), W, H))];

test('Names never overlap each other or a symbol, on any river, stretch or screen', () => {
  for (const r of RIVERS) for (const [W, H] of SCREENS) for (const v of views(scenes[r], W, H)) {
    const l = layout(scenes[r], v, W, H, measure), boxes = l.labels.filter((x) => x.box);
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
  assert.ok(layout(s, v, W, H, measure).labels.some((l) => l.area && l.lines.includes('(Feb 1-Oct 31)')));
});

test('A place near the end of a regulation area is called near it, never plainly inside or outside', () => {
  const m = scenes.bull_shoals.m, at = (mile) => areasAt(m, mile).map(({ a, edge }) => `${edge ? 'edge' : 'in'} ${a.name}`);
  assert.deepEqual(at(22), ['in Rim Shoals catch-and-release']);
  assert.deepEqual(at(22.4), ['edge Rim Shoals catch-and-release']);
  assert.deepEqual(at(22.6), ['edge Rim Shoals catch-and-release']);
  assert.deepEqual(at(30), []); assert.deepEqual(at(null), []);
});

test('Nearest access looks both ways and skips the place itself', () => {
  const { up, down } = nearestAccess(scenes.bull_shoals.m, 31, 'Buffalo City Access');
  assert.equal(up.name, 'Ranchette Access'); assert.equal(down.name, 'Cartney Walk-in Access');
});

test('Without the setting file the map still draws the river, places and areas', () => {
  for (const r of RIVERS) {
    const s = buildScene(json(`data/rivermaps/${r}.json`)), v = fit(s.river, 361, 580), l = layout(s, v, 361, 580, measure);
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
  for (const [W, H] of SCREENS) for (const r of RIVERS) for (const v of views(scenes[r], W, H)) {
    const keepClear = [[W - 58, 0, W, 290], [W - 290, H - 32, W, H]];
    const l = layout(scenes[r], v, W, H, measure, { keepClear }), S = toScreen(v, W, H);
    if (l.ppm < 30) continue;
    for (const { a, pts } of scenes[r].areas) if (length(pts, S) >= 30 && pts.every((p) => { const [x, y] = S(p); return x > 40 && x < W - 100 && y > 40 && y < H - 60; }))
      assert.ok(l.labels.some((x) => x.area === a.name), `${r} ${W}: ${a.name} has no name`);
    for (const k of l.markers) if (k.kind === 'youth' && k.x > 60 && k.x < W - 100 && k.y > 60 && k.y < H - 60)
      assert.ok(l.labels.some((x) => x.i === k.i), `${r} ${W}: ${k.p.name} has no name`);
  }
});

test("An area's name is never led across another area's band", () => {
  for (const [W, H] of [...SCREENS, [393, 300]]) for (const r of RIVERS) for (const v of views(scenes[r], W, H)) {
    const l = layout(scenes[r], v, W, H, measure), S = toScreen(v, W, H);
    for (const n of l.labels) if (n.area && n.leader) for (const { a, pts } of scenes[r].areas) if (a.name !== n.area)
      for (let t = 0; t <= 1; t += 0.05) for (const p of pts) {
        const [x0, y0, x1, y1] = n.leader, [x, y] = S(p);
        assert.ok(Math.hypot(x0 + (x1 - x0) * t - x, y0 + (y1 - y0) * t - y) > l.half + 3, `${r} ${W}: ${n.area} is led across ${a.name}`);
      }
  }
});
