// Writes rivermap.json: what the web app's map rules decide, for RiverChartTest to compare with.
// Run from the repo root on a checkout that has docs/app/js/rivermap.js:
//   node android-native/app/src/test/resources/parity/rivermap.mjs [path to that checkout]
import { readFileSync, writeFileSync, readdirSync } from 'node:fs';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
const web = resolve(process.argv[2] || '.');
const R = await import(pathToFileURL(`${web}/docs/app/js/rivermap.js`));
const here = new URL('.', import.meta.url);
const json = (u) => JSON.parse(readFileSync(u));
const measure = (t, f) => t.length * R.FONTS[f].size * 0.52;
const r1 = (n) => Math.round(n * 10) / 10;
const out = [];
for (const file of readdirSync(new URL('../feed/maps/', here)).sort()) {
  const m = R.ready(json(new URL(`../feed/maps/${file}`, here))), g = json(`${web}/docs/app/rivers/${file}`), id = file.replace('.json', '');
  const seasonal = (m.areas || []).some((a) => a.season);
  for (const setting of [true, false]) {
    const scene = R.buildScene(m, setting ? g : null);
    const views = [['whole', scene.river, 1], ...(setting ? scene.sections.map((s) => [s.name, R.stretch(scene, s.from, s.to), 1]) : []), ['close', scene.river.slice(0, Math.ceil(scene.river.length / 12)), 1.5]];
    for (const [name, pts, zoom] of views) for (const [W, H] of [[393, 520], [1024, 640]]) for (const day of seasonal ? ['12-25', '06-15'] : ['06-15']) {
      const v = R.fit(pts, W, H); v.s *= zoom;
      const selected = name === 'close' ? { point: scene.points[0]?.p.name } : {};
      const l = R.layout(scene, v, W, H, measure, { day, selected, keepClear: [[W - 54, H - 150, W, H]] });
      const taps = [];
      for (let x = 15; x < W; x += 61) for (let y = 15; y < H; y += 53) { const t = R.hit(scene, v, W, H, l, x, y); taps.push(t ? (t.point ? `p:${t.point.name}` : t.area ? `a:${t.area}` : `c:${t.creek}`) : '-'); }
      out.push({ id, setting, name, W, H, day, selected: selected.point || null, view: [v.x, v.y, v.s], hidden: l.hidden,
        markers: l.markers.map((k) => `${k.kind}|${k.p?.name || ''}|${r1(k.x)}|${r1(k.y)}|${r1(k.r)}`),
        labels: l.labels.map((k) => `${k.font}|${k.lines.join('/')}|${k.anchor || 'middle'}|${r1(k.x)}|${r1(k.y)}|${k.leader ? 1 : 0}`),
        shields: l.shields.map((k) => `${k.no}|${r1(k.x)}|${r1(k.y)}`), towns: l.towns.map((k) => k.name), areas: l.areas.map((q) => q.a.name), taps });
    }
  }
}
writeFileSync(new URL('rivermap.json', here), JSON.stringify(out).replace(/},{/g, '},\n{') + '\n');
console.log(out.length, 'views');
