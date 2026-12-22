// Tunsi Project service worker.
//
// WHAT IT DOES: keeps the application SHELL (HTML, CSS, JS, icons) available
// offline so the app opens without a connection.
//
// WHAT IT DELIBERATELY DOES NOT DO: it never caches or answers requests to the
// database/auth API (a different origin, so it is not even intercepted). That
// means offline use can never show stale or private data as if it were current,
// and can never queue or replay writes. Nothing changed offline is saved, so an
// offline edit can never overwrite newer cloud data.
//
// Bump VERSION whenever shell files change so old caches are removed.
const VERSION = 'tunsi-shell-v7';

const SHELL = [
  './', 'index.html', 'manifest.webmanifest',
  'css/styles.css',
  'js/theme-init.js', 'js/app.js', 'js/config.js', 'js/util.js', 'js/orthography.js', 'js/nav.js',
  'fonts/inter-regular.woff', 'fonts/inter-italic.woff', 'fonts/inter-semibold.woff', 'fonts/inter-bold.woff', 'js/api.js', 'js/auth.js', 'js/router.js', 'js/ui.js',
  'js/views/home.js', 'js/views/dictionary.js', 'js/views/sections.js',
  'js/admin/index.js', 'js/admin/forms.js', 'js/admin/wordbuilder.js', 'js/admin/lists.js', 'js/admin/worddoc.js', 'js/admin/entries.js', 'js/admin/sources.js', 'js/admin/orthography.js',
  'js/admin/research.js', 'js/admin/history.js', 'js/admin/backup.js', 'js/admin/account.js',
  'assets/favicon.svg', 'assets/brand-mark.svg', 'assets/olive-divider.svg', 'assets/icons/icon-192.png', 'assets/icons/icon-512.png',
  'assets/icons/icon-maskable-512.png', 'assets/icons/apple-touch-icon.png',
];

self.addEventListener('install', (event) => {
  event.waitUntil(caches.open(VERSION).then((c) => c.addAll(SHELL)).then(() => self.skipWaiting()));
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys().then((keys) => Promise.all(keys.filter((k) => k !== VERSION).map((k) => caches.delete(k))))
      .then(() => self.clients.claim()));
});

// Network-first for our own files: online users always get the latest deploy,
// offline users fall back to the cached shell.
self.addEventListener('fetch', (event) => {
  const req = event.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.origin !== self.location.origin) return;   // API calls are never intercepted

  event.respondWith((async () => {
    try {
      const fresh = await fetch(req);
      if (fresh.ok && fresh.type === 'basic') {
        const copy = fresh.clone();
        caches.open(VERSION).then((c) => c.put(req, copy)).catch(() => {});
      }
      return fresh;
    } catch (err) {
      const cached = await caches.match(req, { ignoreSearch: true });
      if (cached) return cached;
      if (req.mode === 'navigate') {
        const shell = await caches.match('index.html');
        if (shell) return shell;
      }
      return new Response('Offline and not cached.', { status: 503, headers: { 'Content-Type': 'text/plain' } });
    }
  })());
});
