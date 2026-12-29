// Magamel : ouverture immédiate et hors ligne. L'appli s'ouvre depuis la copie du téléphone,
// et une nouvelle version déposée sur GitHub est récupérée en arrière-plan pour l'ouverture suivante.
const C = 'magamel-1', F = ['./', 'manifest.webmanifest', 'icone-192.png'];
self.addEventListener('install', e => e.waitUntil(caches.open(C).then(c => c.addAll(F)).then(() => self.skipWaiting())));
self.addEventListener('activate', e => e.waitUntil(caches.keys().then(k => Promise.all(k.filter(x => x.startsWith('magamel-') && x !== C).map(x => caches.delete(x)))).then(() => self.clients.claim())));
self.addEventListener('fetch', e => {
  const r = e.request, u = new URL(r.url); if (r.method !== 'GET' || u.origin !== location.origin || r.headers.has('range')) return;
  const cle = r.mode === 'navigate' ? './' : r;
  e.respondWith(caches.open(C).then(async c => {
    const garde = await c.match(cle), neuf = fetch(r.mode === 'navigate' ? './' : r, { cache: 'no-cache' }).then(x => { if (x.ok) c.put(cle, x.clone()); return x; });
    if (garde) { e.waitUntil(neuf.catch(() => {})); return garde; } return neuf;
  }));
});
