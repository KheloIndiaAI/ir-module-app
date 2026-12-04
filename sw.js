// Offline support for the static copy. Network first, so the newest version always shows when online; the cached
// copy is used only without a connection. Everything cached is public or encrypted, so signing out need not clear it.
// scripts/build-static.mjs fills in the cache name and the file list.
const CACHE = 'ir-static-6c5e45fd46bf';
const SHELL = ["./","index.html","js/gate.js","css/login.css","css/styles.css","manifest.webmanifest","icon-192.png","icon-512.png","apple-touch-icon.png","flags/ae.svg","flags/af.svg","flags/ar.svg","flags/at.svg","flags/au.svg","flags/aw.svg","flags/be.svg","flags/bi.svg","flags/br.svg","flags/bt.svg","flags/ca.svg","flags/ch.svg","flags/ci.svg","flags/cl.svg","flags/cm.svg","flags/cn.svg","flags/co.svg","flags/cr.svg","flags/cu.svg","flags/cv.svg","flags/cz.svg","flags/de.svg","flags/dj.svg","flags/do.svg","flags/dz.svg","flags/ee.svg","flags/eg.svg","flags/es.svg","flags/et.svg","flags/fi.svg","flags/fj.svg","flags/fr.svg","flags/gb.svg","flags/gr.svg","flags/hr.svg","flags/hu.svg","flags/id.svg","flags/il.svg","flags/in.svg","flags/ir.svg","flags/it.svg","flags/jo.svg","flags/jp.svg","flags/ke.svg","flags/kr.svg","flags/kw.svg","flags/li.svg","flags/ls.svg","flags/lt.svg","flags/lu.svg","flags/ma.svg","flags/mc.svg","flags/mn.svg","flags/mx.svg","flags/my.svg","flags/ng.svg","flags/no.svg","flags/nz.svg","flags/pa.svg","flags/pe.svg","flags/pg.svg","flags/ph.svg","flags/pk.svg","flags/pl.svg","flags/pr.svg","flags/pw.svg","flags/py.svg","flags/qa.svg","flags/ro.svg","flags/rs.svg","flags/ru.svg","flags/rw.svg","flags/sa.svg","flags/se.svg","flags/sg.svg","flags/sk.svg","flags/th.svg","flags/tn.svg","flags/tr.svg","flags/ua.svg","flags/ug.svg","flags/us.svg","flags/za.svg","flags/zw.svg","photos/andrew-parsons.jpg","photos/anita-l-defrantz.jpg","photos/city-ahmedabad.jpg","photos/city-budapest.jpg","photos/city-doha.jpg","photos/city-durban.jpg","photos/city-istanbul.jpg","photos/city-jeonju.jpg","photos/city-munich.jpg","photos/david-lappartient.jpg","photos/kolinda-grabar-kitarovic.jpg","photos/paul-k-tergat.jpg","photos/sarah-walker.jpg","photos/yuki-ota.jpg","app-4a0d54033ad3ab38.bin","vault.json"];

self.addEventListener('install', (e) => {
  e.waitUntil(caches.open(CACHE).then((c) => c.addAll(SHELL.map((f) => new Request(f, { cache: 'reload' })))).then(() => self.skipWaiting()));
});

self.addEventListener('activate', (e) => {
  e.waitUntil(caches.keys()
    .then((keys) => Promise.all(keys.filter((k) => k !== CACHE).map((k) => caches.delete(k))))
    .then(() => self.clients.claim()));
});

self.addEventListener('fetch', (e) => {
  const req = e.request;
  if (req.method !== 'GET' || new URL(req.url).origin !== self.location.origin) return;
  e.respondWith(
    fetch(req)
      .then((res) => {
        if (res.ok && !res.redirected) { const copy = res.clone(); caches.open(CACHE).then((c) => c.put(req, copy)); }
        return res;
      })
      .catch(() => caches.match(req, { ignoreSearch: true }).then((hit) => hit || (req.mode === 'navigate' ? caches.match('index.html') : Response.error())))
  );
});
