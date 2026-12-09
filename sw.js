// Mode hors ligne : l'application se charge sans connexion.
// v6.3.2 : démarrage instantané — l'app s'ouvre depuis le cache et se met à jour en arrière-plan
// (avant : réseau d'abord, donc attente d'une requête de 1,7 Mo à chaque lancement).
const CACHE = "mg-ehs-v103";
const OCR = "mg-ocr-v1"; // moteur de lecture optique (gros fichiers) : conservé entre les versions
const FILES = ["./","index.html","manifest.webmanifest","icon-192.png","icon-512.png","apple-touch-icon.png","favicon.png","img/tyk_wh.webp","img/ism_pd.webp","img/chsd.webp","img/chs.webp","img/ism_pl.webp","img/hero_l.webp","img/hero_d.webp","img/top_l.webp","img/top_d.webp","img/g1.webp","img/g2.webp","img/g3.webp","img/g4.webp","img/g5.webp","img/g6.webp","img/g7.webp","img/g8.webp","img/g9.webp","img/g10.webp"];
self.addEventListener("install", e => { e.waitUntil(caches.open(CACHE).then(c => c.addAll(FILES)).then(() => self.skipWaiting())); });
self.addEventListener("activate", e => { e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE && k !== OCR).map(k => caches.delete(k)))).then(() => self.clients.claim())); });
self.addEventListener("fetch", e => {
  const u = new URL(e.request.url);
  if (e.request.method !== "GET" || u.origin !== location.origin) return;
  // vérification de version de l'app (index.html?_=…) : toujours le réseau, jamais le cache
  if (u.search.indexOf("_=") !== -1) return;
  // moteur OCR local : cache d'abord (téléchargé une seule fois)
  if (u.pathname.includes("/vendor/tesseract/")) {
    e.respondWith(caches.open(OCR).then(c => c.match(e.request).then(r => r || fetch(e.request).then(resp => { if (resp.ok) c.put(e.request, resp.clone()); return resp; }))));
    return;
  }
  // reste : cache d'abord (lancement immédiat), puis actualisation en arrière-plan pour le prochain lancement
  e.respondWith(caches.open(CACHE).then(c => c.match(e.request, { ignoreSearch: true }).then(hit => {
    const net = fetch(e.request, { cache: "no-cache" }).then(r => { if (r && r.ok) c.put(e.request, r.clone()); return r; }).catch(() => null);
    if (hit) { e.waitUntil(net); return hit; }
    return net.then(r => r || caches.match("index.html"));
  })));
});
