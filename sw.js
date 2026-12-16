// Guarda la página en el teléfono para que abra aunque no haya señal.
const CACHE = "csnails-v12";
const CORE = ["/", "/index.html", "/manifest.webmanifest", "/lib/supabase.js", "/icon-192.png", "/icon-512.png", "/apple-touch-icon.png",
  "/cat/1.jpg", "/cat/2.jpg", "/cat/3.jpg", "/cat/4.jpg", "/cat/5.jpg", "/cat/6.jpg"];
self.addEventListener("install", e => { e.waitUntil(caches.open(CACHE).then(c => c.addAll(CORE)).then(() => self.skipWaiting())); });
self.addEventListener("activate", e => { e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim())); });
self.addEventListener("fetch", e => {
  const req = e.request; if (req.method !== "GET") return;
  const url = new URL(req.url);
  if (url.origin === location.origin) {                              // la página: primero internet, si no hay, la copia guardada
    e.respondWith(fetch(req).then(r => { const cp = r.clone(); caches.open(CACHE).then(c => c.put(req, cp)); return r; })
      .catch(() => caches.match(req).then(m => m || caches.match("/index.html"))));
  } else if (/fonts\.(googleapis|gstatic)\.com$/.test(url.hostname)) { // tipografías: la copia guardada primero
    e.respondWith(caches.match(req).then(m => m || fetch(req).then(r => { const cp = r.clone(); caches.open(CACHE).then(c => c.put(req, cp)); return r; })));
  }
});

// Avisos para Cristina: nueva cita, cancelación o lista de espera
self.addEventListener("push", e => {
  let d = {}; try { d = e.data ? e.data.json() : {}; } catch (x) { d = { body: e.data && e.data.text() }; }
  e.waitUntil(self.registration.showNotification(d.title || "CS Nails", {
    body: d.body || "", icon: "/icon-192.png", badge: "/badge-96.png", tag: d.tag || "csnails", renotify: true,
    data: { url: d.url || "/#citas" }, vibrate: [200, 100, 200]
  }));
});
self.addEventListener("notificationclick", e => {
  e.notification.close();
  const url = (e.notification.data && e.notification.data.url) || "/#citas";
  e.waitUntil(self.clients.matchAll({ type: "window", includeUncontrolled: true }).then(cs => {
    for (const c of cs) { if (c.url.startsWith(self.location.origin)) { c.focus(); return c.navigate(url).catch(() => {}); } }
    return self.clients.openWindow(url);
  }));
});
