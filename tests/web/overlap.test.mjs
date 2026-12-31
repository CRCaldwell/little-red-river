// Requests for one file can overlap and finish in any order. Whatever finishes last, the newest good file stays: each one is
// compared with the copy that is there at that moment, not with the one from before it asked.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import { landing, makeFeed, seal, tv } from './helpers.mjs';

const docs = new URL('../../docs/', import.meta.url);
/** The file published at `minute` past 4 PM, with a release that tells it apart. */
const file = (minute, o = {}) => ({ ...makeFeed({ release: 1000 + minute }), generated_at: `2026-12-22T22:${minute}:00+00:00`, ...o });
const answer = (body) => ({ ok: true, body, json: async () => JSON.parse(body), arrayBuffer: async () => 0, clone: () => answer(body) });
/** A network that answers only when told to: `net.send(n, file)` answers request number n; an Error makes it fail. */
function slow() {
  const asked = [];
  return { ask: () => new Promise((ok, no) => asked.push({ ok, no })), asked,
    async send(n, f) { if (f instanceof Error) asked[n].no(f); else asked[n].ok(answer(JSON.stringify(seal(f)))); for (let i = 0; i < 20; i++) await new Promise((r) => setImmediate(r)); } };
}
const ORDERS = [['the newer answer first', [50, 40], 1050], ['the older answer first', [40, 50], 1050], ['newer, then damaged', [50, file(55, { hourly: null })], 1050], ['newer, then no time', [50, file(55, { generated_at: undefined })], 1050], ['newer, then no signal', [50, new Error('offline')], 1050]];

for (const [name, sent, want] of ORDERS) {
  const files = sent.map((x) => (typeof x === 'number' ? file(x) : x));
  test(`web app, open page: ${name}`, async () => {
    const util = await import(new URL('app/js/util.js', docs)), real = globalThis.fetch, net = slow();
    globalThis.fetch = net.ask;
    try {
      const path = 'greers_ferry.json';
      util.clearFeedMemo();
      const both = [util.feed(path, 0), util.feed(path, 0)];
      await net.send(0, files[0]); await net.send(1, files[1]);
      assert.equal((await both[1]).current.release_cfs, want, 'what the page that asked last gets');
      assert.equal((await util.feed(path, 3600)).current.release_cfs, want, 'what stays in memory');
    } finally { globalThis.fetch = real; const u = await import(new URL('app/js/util.js', docs)); u.clearFeedMemo(); }
  });
  test(`web app, offline copy: ${name}`, async () => {
    for (const locks of [false, true]) {
      const net = slow(), store = new Map(), on = {}, tick = () => new Promise((r) => setImmediate(r));
      let held = Promise.resolve();
      const ctx = vm.createContext({ URL, Date, setTimeout, clearTimeout, Response: { error: () => ({ body: null }) }, fetch: net.ask, addEventListener: (k, f) => { on[k] = f; }, location: { origin: 'https://example.test' },
        // Reading and writing the saved copy takes a moment, so two answers could slip past each other there as well.
        caches: { open: async () => ({ put: async (k, r) => { await tick(); await tick(); store.set(k, r); }, match: async (k) => { const r = store.get(k)?.clone(); await tick(); return r; } }) }, importScripts: (p) => vm.runInContext(readFileSync(new URL('app/' + p, docs), 'utf8'), ctx),
        navigator: locks ? { locks: { request: (_, job) => (held = held.then(job, job)) } } : {} });
      ctx.self = ctx;
      vm.runInContext(readFileSync(new URL('app/sw.js', docs), 'utf8'), ctx);
      const ask = () => { let r; on.fetch({ request: { method: 'GET', url: 'https://example.test/data/greers_ferry.json?t=1' }, respondWith: (x) => { r = x; } }); return r; };
      const both = [ask(), ask()];
      await tick();
      const first = net.send(0, files[0]); if (files[1] instanceof Error) await first; await net.send(1, files[1]); await both[0];
      assert.equal(JSON.parse((await both[1]).body).current.release_cfs, want, 'what the page gets');
      assert.equal(JSON.parse(store.get('/data/greers_ferry.json').body).current.release_cfs, want, 'what stays saved');
    }
  });
  test(`website and TV page: ${name}`, async () => {
    const reply = (n) => { const f = files[n]; return f instanceof Error ? undefined : f; }, wait = [];
    const later = (n) => new Promise((ok) => { wait[n] = () => ok(reply(n)); });
    for (const page of ['home', 'tv']) {
      const feeds = { greers_ferry: file(30) }, p = page === 'tv' ? await tv('?dam=greers_ferry', feeds) : await landing(feeds);
      const again = () => (page === 'tv' ? p.reload() : p.refresh()), text = () => (page === 'tv' ? p.text('rel') : p.text());
      assert.match(text(), /1,030/);
      feeds.greers_ferry = later(0); await again(); feeds.greers_ferry = later(1); await again();
      wait[0](); await p.settle(); wait[1](); await p.settle();
      assert.match(text(), /1,050/, page);
    }
  });
}

test('website: an older list of rivers does not replace a newer one', async () => {
  const feeds = { ...Object.fromEntries(Object.keys(globalThis.feedCheck.RIVERS).map((dam) => [dam, makeFeed({ dam })])), indexAt: '2026-12-22T22:50:00+00:00' }, p = await landing(feeds);
  assert.match(p.head(), /Feed updated 10 min ago/);
  feeds.indexAt = '2026-12-22T21:50:00+00:00'; await p.refresh();
  assert.match(p.head(), /Latest update failed · Feed updated 10 min ago/);
});

test('two damaged files: the newest one is shown, whatever the order, and one without a time replaces nothing', async () => {
  const bad = (minute) => file(minute, { hourly: null }), util = await import(new URL('app/js/util.js', docs)), real = globalThis.fetch;
  try {
    for (const [a, b, want] of [[bad(50), bad(40), 1050], [bad(40), bad(50), 1050], [bad(50), file(55, { hourly: null, generated_at: undefined }), 1050], [bad(40), file(50), 1050],
      [file(50, { hourly: null, generated_at: undefined }), file(55, { hourly: null, generated_at: undefined }), 1050], [file(50, { hourly: null, generated_at: undefined }), bad(40), 1040]]) {
      const path = `greers_ferry.json?${a.generated_at}${b.generated_at}${b.current.release_cfs}${!b.hourly}`; // a river file of its own for each case
      for (const f of [a, b]) { globalThis.fetch = async () => answer(JSON.stringify(seal(f))); await util.feed(path, 0); }
      assert.equal((await util.feed(path, 3600)).current.release_cfs, want);
      const feeds = { greers_ferry: a }, p = await tv('?dam=greers_ferry', feeds);
      feeds.greers_ferry = b; await p.reload();
      assert.match(p.text('rel'), new RegExp(`1,0${want - 1000}`), 'TV page');
    }
  } finally { globalThis.fetch = real; }
});
