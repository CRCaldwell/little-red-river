// The rotating TV page must never show one river's data under another river's name (R1 directive S-02).
import test from 'node:test';
import assert from 'node:assert/strict';
import { makeFeed, tv, day, flat } from './helpers.mjs';

const GF = () => { const f = makeFeed(); f.current.lake_ft = 455.24; f.schedule[1].scheduled_mw = flat(48); return f; };
const noCarry = (t) => {
  assert.equal(t.text('title'), 'Bull Shoals Dam');
  assert.equal(t.text('status'), 'Generation status unknown');
  assert.match(t.text('note'), /Data unavailable/);
  for (const id of ['gen', 'units', 'rel', 'lake', 'pool', 'tw']) assert.equal(t.text(id), '–', id);
  for (const id of ['bars', 'strip', 'calm', 'flies', 'updated']) assert.equal(t.text(id), '', id);
  assert.match(t.text('todayLabel'), /schedule unavailable/);
  assert.match(t.text('tomorrow'), /unavailable/);
};

for (const [name, bad] of [['404', undefined], ['bad JSON', '{"dam":'], ['no dam block', {}], ['wrong river in the file', makeFeed()], ['empty JSON', 'null']]) {
  test(`rotation to a river whose feed failed (${name})`, async () => {
    const t = await tv('?dam=greers_ferry,bull_shoals', { greers_ferry: GF(), bull_shoals: bad });
    assert.equal(t.text('title'), 'Greers Ferry Dam');
    assert.match(t.text('lake'), /455\.24/);
    t.rotate(); noCarry(t);
    t.rotate(); assert.match(t.text('lake'), /455\.24/);
  });
}

test('a feed that loads but lacks sections shows blanks, not the last river\'s values', async () => {
  const bs = makeFeed({ dam: 'bull_shoals' });
  bs.current = {}; for (const k of ['schedule', 'forecast', 'rain_forecast', 'flies', 'hourly']) delete bs[k];
  const t = await tv('?dam=greers_ferry,bull_shoals', { greers_ferry: GF(), bull_shoals: bs });
  assert.match(t.text('tomorrow'), /Scheduled/);
  t.rotate();
  assert.equal(t.text('title'), 'Bull Shoals Dam');
  assert.equal(t.text('status'), 'Generation status unknown');
  assert.equal(t.text('tomorrow'), 'Schedule and forecast unavailable');
  assert.match(t.text('todayLabel'), /unavailable/);
  assert.doesNotMatch(t.all(), /455\.24|Greers Ferry fly/);
});

test('feeds that never answer: the river is named with no readings, and the request is given up', async () => {
  const t = await tv('?dam=greers_ferry,bull_shoals', { greers_ferry: 'hang', bull_shoals: 'hang' });
  assert.equal(t.text('status'), 'Generation status unknown');
  assert.equal(t.text('note'), 'Loading…');
  t.timeouts.filter((x) => x.ms === 20000).forEach((x) => x.f());
  await t.settle();
  assert.match(t.text('note'), /Data unavailable/);
});

test('a list of rivers that never arrives does not hold up the readings', async () => {
  const t = await tv('?dam=greers_ferry', { index: 'hang', greers_ferry: GF() });
  t.timeouts.filter((x) => x.ms === 20000).forEach((x) => x.f());
  await t.settle();
  assert.equal(t.text('status'), 'No generation observed');
});

test('a later failed refresh keeps that river\'s own last reading', async () => {
  const feeds = { greers_ferry: GF() };
  const t = await tv('?dam=greers_ferry', feeds);
  delete feeds.greers_ferry;
  await t.reload();
  assert.equal(t.text('title'), 'Greers Ferry Dam');
  assert.match(t.text('lake'), /455\.24/);
});

test('directive S-02 in full: 20 cfs, failed river, then 670 cfs arrives under its own name', async () => {
  const feeds = { greers_ferry: GF() };
  const t = await tv('?dam=greers_ferry,bull_shoals', feeds);
  assert.match(t.text('rel'), /^20 cfs/);
  t.rotate(); noCarry(t);
  feeds.bull_shoals = makeFeed({ dam: 'bull_shoals', gens: [7.5, 7.5, 7.5], turbine: 670 });
  await t.reload();
  assert.equal(t.text('title'), 'Bull Shoals Dam');
  assert.match(t.text('rel'), /^670 cfs/);
  t.rotate();
  assert.equal(t.text('title'), 'Greers Ferry Dam');
  assert.match(t.text('rel'), /^20 cfs/);
});

test('one river that hangs does not hold up the others', async () => {
  const t = await tv('?dam=greers_ferry,bull_shoals', { greers_ferry: GF(), bull_shoals: 'hang' });
  assert.match(t.text('lake'), /455\.24/);
});
