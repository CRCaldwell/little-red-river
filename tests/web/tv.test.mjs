// The rotating TV page must never show one river's data under another river's name (audit S-02).
import test from 'node:test';
import assert from 'node:assert/strict';
import { makeFeed, tv, day, flat } from './helpers.mjs';

const GF = () => { const f = makeFeed(); f.current.lake_ft = 455.24; f.schedule[1].scheduled_mw = flat(48); return f; };
const noCarry = (t) => {
  assert.equal(t.text('title'), 'Bull Shoals Dam');
  assert.equal(t.text('status'), 'Status unknown');
  assert.match(t.text('measured'), /Data unavailable/);
  for (const id of ['gen', 'units', 'rel', 'lake', 'pool', 'tw', 'tomorrow']) assert.equal(t.text(id), '–', id);
  for (const id of ['bars', 'strip', 'calm', 'flies', 'updated', 'todayLabel']) assert.equal(t.text(id), '', id);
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
  assert.equal(t.text('status'), 'Status unknown');
  assert.equal(t.text('tomorrow'), 'No schedule or forecast available');
  assert.match(t.text('todayLabel'), /no schedule or forecast/);
  assert.doesNotMatch(t.all(), /455\.24|Greers Ferry fly/);
});

test('feeds that never answer: the river is named with no readings, and the request is given up', async () => {
  const t = await tv('?dam=greers_ferry,bull_shoals', { greers_ferry: 'hang', bull_shoals: 'hang' });
  assert.equal(t.text('status'), 'Status unknown');
  assert.equal(t.text('measured'), 'Loading…');
  t.timeouts.filter((x) => x.ms === 20000).forEach((x) => x.f());
  await t.settle();
  assert.match(t.text('measured'), /Data unavailable/);
});

test('a later failed refresh keeps that river\'s own last reading', async () => {
  const feeds = { greers_ferry: GF() };
  const t = await tv('?dam=greers_ferry', feeds);
  delete feeds.greers_ferry;
  await t.reload();
  assert.equal(t.text('title'), 'Greers Ferry Dam');
  assert.match(t.text('lake'), /455\.24/);
});
