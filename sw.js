const CACHE_NAME = "parag-pump-v1";
const ASSETS = ["./", "./index.html", "./manifest.json", "./core/calc.js", "./services/config.js", "./services/auth.js", "./services/dataApi.js"];

self.addEventListener("install", (e) => {
  e.waitUntil(caches.open(CACHE_NAME).then((c) => c.addAll(ASSETS)));
});

self.addEventListener("fetch", (e) => {
  e.respondWith(fetch(e.request).catch(() => caches.match(e.request)));
});