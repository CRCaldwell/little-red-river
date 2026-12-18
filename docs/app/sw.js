// Offline support: the app shell is cached on install; feed files are network-first with the last good copy
// kept for when there is no signal on the river.
const VERSION = 'at-web-5';
const SHELL = ['./', 'index.html', 'app.css', 'manifest.webmanifest', 'js/main.js', 'js/util.js', 'js/gen.js', 'js/map.js', 'js/maptab.js', 'js/river.js', 'js/fishing.js', 'js/icons.js', 'js/schedule.js', 'js/radar.js', 'icons/icon-192.png'];

self.addEventListener('install', (e) => {
  e.waitUntil(caches.open(VERSION).then((c) => c.addAll(SHELL)).then(() => self.skipWaiting()));
});
self.addEventListener('activate', (e) => {
  e.waitUntil(caches.keys().then((keys) => Promise.all(keys.filter((k) => k !== VERSION && k !== 'at-feed').map((k) => caches.delete(k)))).then(() => self.clients.claim()));
});
self.addEventListener('fetch', (e) => {
  const url = new URL(e.request.url);
  if (e.request.method !== 'GET' || url.origin !== location.origin) return;
  if (url.pathname.startsWith('/data/')) {
    // Network first; on failure serve the saved copy (ignoring cache-busting query strings).
    e.respondWith(fetch(e.request).then((r) => {
      if (r.ok) { const copy = r.clone(); caches.open('at-feed').then((c) => c.put(url.pathname, copy)); }
      return r;
    }).catch(() => caches.open('at-feed').then((c) => c.match(url.pathname)).then((r) => r || Response.error())));
    return;
  }
  if (url.pathname.startsWith('/app/')) {
    // App shell: stale-while-revalidate, so updates arrive on the next launch.
    e.respondWith(caches.open(VERSION).then((c) => c.match(e.request, { ignoreSearch: true }).then((hit) => {
      const net = fetch(e.request).then((r) => { if (r.ok) c.put(e.request, r.clone()); return r; }).catch(() => hit);
      return hit || net;
    })));
  }
});
