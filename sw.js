/* ============================================================
   J.A.R.V.I.S. HoloDesk — Service Worker (PWA)
   - 앱 셸(HTML·매니페스트·아이콘)은 캐시해서 오프라인에서도 기본 화면이 열림
   - CDN 등 외부 요청은 네트워크 우선으로 그대로 통과(실패 시 캐시가 있으면 사용)
   ============================================================ */
const CACHE_NAME = 'jarvis-holodesk-shell-v1';
const APP_SHELL = [
  './',
  './index.html',
  './manifest.webmanifest',
  './icon-192.png',
  './icon-512.png'
];

self.addEventListener('install', function (event) {
  event.waitUntil(
    caches.open(CACHE_NAME).then(function (cache) {
      return cache.addAll(APP_SHELL);
    }).then(function () {
      return self.skipWaiting();
    })
  );
});

self.addEventListener('activate', function (event) {
  event.waitUntil(
    caches.keys().then(function (keys) {
      return Promise.all(keys.filter(function (k) { return k !== CACHE_NAME; }).map(function (k) {
        return caches.delete(k);
      }));
    }).then(function () {
      return self.clients.claim();
    })
  );
});

self.addEventListener('fetch', function (event) {
  const req = event.request;
  if (req.method !== 'GET') return;
  let url;
  try { url = new URL(req.url); } catch (e) { return; }

  // 외부(CDN·MediaPipe 모델 등) 요청: 네트워크 우선으로 통과, 오프라인이면 캐시가 있을 때만 반환
  if (url.origin !== self.location.origin) {
    event.respondWith(
      fetch(req).catch(function () {
        return caches.match(req).then(function (hit) { return hit || Response.error(); });
      })
    );
    return;
  }

  // 페이지 이동(navigation): 네트워크 우선(온라인이면 항상 최신 index.html), 오프라인이면 캐시된 앱 셸
  if (req.mode === 'navigate') {
    event.respondWith(
      fetch(req).then(function (res) {
        if (res && res.ok) {
          const copy = res.clone();
          caches.open(CACHE_NAME).then(function (cache) { cache.put('./index.html', copy); });
        }
        return res;
      }).catch(function () {
        return caches.match('./index.html').then(function (hit) {
          return hit || caches.match('./');
        });
      })
    );
    return;
  }

  // 같은 출처의 앱 셸·정적 파일: 캐시 우선, 없으면 네트워크에서 받아 캐시에 저장
  event.respondWith(
    caches.match(req, { ignoreSearch: true }).then(function (cached) {
      if (cached) return cached;
      return fetch(req).then(function (res) {
        if (res && res.ok && res.type === 'basic') {
          const copy = res.clone();
          caches.open(CACHE_NAME).then(function (cache) { cache.put(req, copy); });
        }
        return res;
      }).catch(function () { return Response.error(); });
    })
  );
});
