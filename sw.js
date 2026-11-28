/* Service worker: maakt de app offline bruikbaar.
   - Eigen bestanden: eerst netwerk (altijd de nieuwste versie), anders uit de cache.
   - Supabase-bibliotheek (CDN): uit de cache, op de achtergrond bijwerken.
   - Database-verkeer (supabase.co) gaat er nooit doorheen. */
const CACHE = 'fc-v1';
const SHELL = ['./', 'index.html', 'config.js', 'fc-core.js', 'loader.js', 'shim.js',
               'app/app.template.html', 'manifest.webmanifest', 'icons/icon-192.png', 'icons/icon-180.png'];
const CDN = 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/dist/umd/supabase.js';

self.addEventListener('install', e => {
  e.waitUntil(caches.open(CACHE).then(c => c.addAll([...SHELL, CDN])).then(() => self.skipWaiting()));
});
self.addEventListener('activate', e => {
  e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE).map(k => caches.delete(k))))
    .then(() => self.clients.claim()));
});
self.addEventListener('fetch', e => {
  const req = e.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.hostname.endsWith('supabase.co')) return;
  if (req.url.startsWith('https://cdn.jsdelivr.net/')) {
    e.respondWith(caches.open(CACHE).then(async c => {
      const hit = await c.match(req);
      const net = fetch(req).then(r => { if (r.ok) c.put(req, r.clone()); return r; }).catch(() => hit);
      return hit || net;
    }));
    return;
  }
  if (url.origin !== self.location.origin) return;
  e.respondWith(fetch(req).then(r => {
    if (r.ok) { const copy = r.clone(); caches.open(CACHE).then(c => c.put(req, copy)); }
    return r;
  }).catch(() => caches.match(req, { ignoreSearch: true }).then(r => r || caches.match('index.html'))));
});
