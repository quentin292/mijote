// Permet d'ouvrir Clairemomix sans connexion (au magasin, par exemple).
// Réseau d'abord, pour recevoir les nouvelles versions ; copie gardée sinon.
// Seuls les fichiers de la page sont concernés, jamais Google Drive.
const CACHE = 'clairemomix';

self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (e) => e.waitUntil(self.clients.claim()));

const ours = (url) => url.startsWith(self.registration.scope);

async function keep(request, response) {
  if (response.ok) await (await caches.open(CACHE)).put(request, response.clone());
  return response;
}

self.addEventListener('message', (e) => {
  e.waitUntil(Promise.all(e.data.filter(ours).map(async (url) => {
    if (!(await caches.match(url))) await fetch(url).then((r) => keep(url, r)).catch(() => {});
  })));
});

self.addEventListener('fetch', (e) => {
  if (e.request.method !== 'GET' || !ours(e.request.url)) return;
  e.respondWith((async () => {
    const saved = await caches.match(e.request);
    const fresh = fetch(e.request).then((r) => keep(e.request, r));
    if (!saved) return fresh;
    // Réseau très lent : la copie gardée prend le relais.
    const slow = new Promise((done) => setTimeout(() => done(saved), 4000));
    return Promise.race([fresh.catch(() => saved), slow]);
  })());
});
