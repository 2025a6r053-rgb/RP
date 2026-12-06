// RoomiePay PWA Service Worker for Offline Caching & Home Screen Installation
const CACHE_NAME = 'roomiepay-pwa-v1';
const STATIC_ASSETS = [
  './',
  './index.html',
  './manifest.json',
  './favicon.png',
  './icons/Icon-192.png',
  './icons/Icon-512.png',
  './icons/Icon-maskable-192.png',
  './icons/Icon-maskable-512.png'
];

// Install: Cache essential app shell
self.addEventListener('install', (event) => {
  self.skipWaiting();
  event.waitUntil(
    caches.open(CACHE_NAME).then((cache) => {
      console.log('[RoomiePay SW] Pre-caching offline app shell');
      return cache.addAll(STATIC_ASSETS);
    })
  );
});

// Activate: Clean up old cache versions
self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys().then((cacheNames) => {
      return Promise.all(
        cacheNames.map((cache) => {
          if (cache !== CACHE_NAME) {
            console.log('[RoomiePay SW] Deleting obsolete cache:', cache);
            return caches.delete(cache);
          }
        })
      );
    }).then(() => self.clients.claim())
  );
});

// Fetch: Network-first with cache fallback for smooth offline usage
self.addEventListener('fetch', (event) => {
  const request = event.request;

  // Don't intercept non-GET or cross-origin AI multipart uploads
  if (request.method !== 'GET' || request.url.includes('/api/ai/parse-receipt')) {
    return;
  }

  // Static assets (icons, fonts, images): Cache-first
  if (
    request.url.includes('/icons/') ||
    request.url.includes('/assets/') ||
    request.url.endsWith('.png') ||
    request.url.endsWith('.jpg') ||
    request.url.endsWith('.woff2')
  ) {
    event.respondWith(
      caches.match(request).then((cached) => {
        return (
          cached ||
          fetch(request).then((networkResponse) => {
            if (networkResponse && networkResponse.status === 200) {
              const clone = networkResponse.clone();
              caches.open(CACHE_NAME).then((cache) => cache.put(request, clone));
            }
            return networkResponse;
          }).catch(() => cached)
        );
      })
    );
    return;
  }

  // App shell & navigation: Network-first, fallback to cache
  event.respondWith(
    fetch(request)
      .then((networkResponse) => {
        if (networkResponse && networkResponse.status === 200) {
          const clone = networkResponse.clone();
          caches.open(CACHE_NAME).then((cache) => cache.put(request, clone));
        }
        return networkResponse;
      })
      .catch(async () => {
        const cached = await caches.match(request);
        if (cached) return cached;
        // Fallback to cached index.html for SPA routes
        if (request.mode === 'navigate') {
          return caches.match('./index.html');
        }
      })
  );
});

