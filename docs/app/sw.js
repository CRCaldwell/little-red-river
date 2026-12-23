// Offline support: the app shell is cached on install; feed files are network-first with the last good copy
// kept for when there is no signal on the river.
importScripts('js/check.js'); // feedCheck.whole
const VERSION = 'at-web-28';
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
    e.respondWith(feedFile(e.request, url.pathname));
    return;
  }
  if (url.pathname.startsWith('/app/')) {
    // App shell: network first (bypassing the browser's HTTP cache) so a new version shows on the next open;
    // the cached copy is used only when there is no signal.
    e.respondWith(caches.open(VERSION).then((c) => fetch(e.request, { cache: 'no-cache' })
      .then((r) => { if (r.ok) c.put(e.request, r.clone()); return r; })
      .catch(() => c.match(e.request, { ignoreSearch: true }).then((hit) => hit || Response.error()))));
  }
});

/** Network first. Only a whole answer that is not older than the saved copy is saved; a failed, damaged or older one gives the saved copy (cache-busting query strings are
 *  ignored). With nothing saved, a damaged answer goes to the page as it is, and the page's own checks decide what to show. */
async function feedFile(request, path) {
  const saved = await caches.open('at-feed'), check = self.feedCheck;
  const old = await saved.match(path);
  let r = null;
  try {
    r = await fetch(request);
    if (r.ok) {
      const f = await r.clone().json();
      if (check.whole(path.slice('/data/'.length), f) && (!old || check.replaces(f, await old.clone().json().catch(() => null), Date.now()))) { await saved.put(path, r.clone()).catch(() => {}); return r; }
    }
  } catch { /* no signal, or not JSON */ }
  return old || r || Response.error();
}
