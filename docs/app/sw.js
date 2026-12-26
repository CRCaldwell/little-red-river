// Offline support: the app shell is cached on install; feed files are network-first with the last good copy
// kept for when there is no signal on the river.
importScripts('js/check.js'); // feedCheck.whole
const VERSION = 'at-web-34';
const SHELL = ['./', 'index.html', 'app.css', 'manifest.webmanifest', 'js/main.js', 'js/util.js', 'js/gen.js', 'js/check.js', 'js/map.js', 'js/rivermap.js', 'js/mapdraw.js', 'js/maptab.js', 'js/river.js', 'js/fishing.js', 'js/icons.js', 'js/schedule.js', 'js/radar.js', 'basemap.json', ...['greers_ferry', 'bull_shoals', 'norfork', 'beaver', 'ouachita', 'spring_river'].map((r) => `rivers/${r}.json`), 'icons/icon-192.png'];

self.addEventListener('install', (e) => {
  e.waitUntil(caches.open(VERSION).then((c) => c.addAll(SHELL.map((u) => new Request(u, { cache: 'reload' })))).then(() => self.skipWaiting()));
});
self.addEventListener('activate', (e) => {
  e.waitUntil(caches.keys().then((keys) => Promise.all(keys.filter((k) => k !== VERSION && k !== 'at-feed').map((k) => caches.delete(k)))).then(() => self.clients.claim()));
});
self.addEventListener('fetch', (e) => {
  const url = new URL(e.request.url);
  if (e.request.method !== 'GET' || url.origin !== location.origin) return;
  if (url.pathname.startsWith('/data/')) {
    e.respondWith(feedFile(e, url.pathname));
    return;
  }
  if (url.pathname.startsWith('/app/')) {
    // App shell: network first (bypassing the browser's HTTP cache) so a new version shows on the next open;
    // the cached copy is used when there is no signal, and when the server answers with an error instead of the file.
    const answer = arrived(fetch(e.request, { cache: 'no-cache' }));
    const kept = Promise.all([caches.open(VERSION), answer]).then(([c, r]) => (r.ok ? c.put(e.request, r.clone()) : null)).catch(() => {});
    e.waitUntil?.(kept);
    e.respondWith(caches.open(VERSION).then((c) => inTime(answer).then((r) => (r.ok ? r : Promise.reject(r)))
      .catch(() => c.match(e.request, { ignoreSearch: true }).then((hit) => hit || answer)).catch(() => Response.error())));
  }
});

const WAIT = 8e3; // ms. On a weak signal a request can hang for minutes; after this the saved copy is shown.
/** The answer once all of it is here: on a weak signal the first bytes can arrive and the rest hang. */
const arrived = (request) => request.then(async (r) => { await r.clone().arrayBuffer(); return r; });
/** Gives up waiting after WAIT. The request itself goes on: a slow one still ends up in the saved copy, and is all there is when nothing was saved. */
const inTime = (answer) => new Promise((ok, no) => { const t = setTimeout(() => no(new Error('no answer in time')), WAIT); answer.then(ok, no).finally(() => clearTimeout(t)); });

/** Network first. Only a whole answer that is not older than the saved copy is saved; a failed, damaged or older one gives the saved copy (cache-busting query strings are
 *  ignored). With nothing saved, a damaged answer goes to the page as it is, and the page's own checks decide what to show. */
async function feedFile(e, path) {
  const answer = arrived(fetch(e.request)), kept = answer.catch(() => null).then((r) => keepNewest(r, path));
  e.waitUntil?.(kept);
  try { await inTime(answer); } catch {
    const old = await (await caches.open('at-feed')).match(path);
    if (old) return old;
  }
  return kept;
}
/** What to show for this answer (null = none came), after saving it if it is the best copy so far. */
async function keepNewest(r, path) {
  let f = null;
  try { if (r?.ok) f = await r.clone().json(); } catch { /* not JSON */ }
  // Requests for one file can overlap. They are compared and saved one at a time, each with the copy that is saved by then.
  return oneAtATime(path, async () => {
    const saved = await caches.open('at-feed'), check = self.feedCheck, old = await saved.match(path);
    if (f && check.whole(path.slice('/data/'.length), f) && (!old || check.replaces(f, await old.clone().json().catch(() => null), Date.now()))) {
      await saved.put(path, r.clone()).catch(() => {});
      return r;
    }
    return old || r || Response.error();
  });
}
const queue = new Map();
function oneAtATime(path, job) {
  // The browser's own lock also covers the moment when an old and a new version of this script run side by side.
  if (self.navigator?.locks) return navigator.locks.request('feed:' + path, job);
  const run = (queue.get(path) ?? Promise.resolve()).then(job, job);
  queue.set(path, run);
  return run;
}
