const CACHE_NAME = 'duel-ranking-v8';

const urlsToCache = [
  './',
  './index.html',
  './manifest.json',
  './icon.png',
  './icon-192.png',
  './icon-512.webp'
];

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE_NAME).then((cache) => {
      return cache.addAll(urlsToCache);
    })
  );

  // Ativa imediatamente: a nova versão assume o controle sem esperar
  // as abas antigas fecharem (o index.html mostra o aviso de atualização).
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys().then((cacheNames) => {
      return Promise.all(
        cacheNames.map((cacheName) => {
          if (cacheName !== CACHE_NAME) {
            return caches.delete(cacheName);
          }
          return Promise.resolve();
        })
      );
    })
  );

  self.clients.claim();
});

// Permite que a página peça a ativação imediata de um worker esperando.
self.addEventListener('message', (event) => {
  if (event.data && event.data.type === 'SKIP_WAITING') {
    self.skipWaiting();
  }
});

self.addEventListener('fetch', (event) => {
  if (event.request.method !== 'GET') return;

  const url = new URL(event.request.url);

  // Só gerencia o cache dos arquivos do próprio site. Chamadas ao Supabase,
  // ao YGOPRODeck e a fontes externas passam direto (sem cache), para nunca
  // servir dado de API desatualizado.
  if (url.origin !== self.location.origin) return;

  // Navegações (index.html): network-first — busca a versão nova sempre que
  // houver internet e só usa o cache quando estiver offline. É isso que faz
  // o app atualizar sem precisar fechar e abrir.
  if (event.request.mode === 'navigate') {
    event.respondWith(
      fetch(event.request)
        .then((response) => {
          const copy = response.clone();
          caches.open(CACHE_NAME).then((cache) => {
            cache.put(event.request, copy);
          });
          return response;
        })
        .catch(async () => {
          const cached = await caches.match(event.request);
          if (cached) return cached;
          return caches.match('./index.html');
        })
    );
    return;
  }

  // Demais arquivos do site (CSS/JS embutido, ícones, manifest):
  // stale-while-revalidate — responde do cache na hora e atualiza em
  // segundo plano, para a próxima abertura já estar com a versão nova.
  event.respondWith(
    caches.match(event.request).then((cached) => {
      const network = fetch(event.request)
        .then((response) => {
          if (response && response.ok) {
            const copy = response.clone();
            caches.open(CACHE_NAME).then((cache) => {
              cache.put(event.request, copy);
            });
          }
          return response;
        })
        .catch(() => null);
      return cached || network;
    })
  );
});

// Recebe notificações mesmo com o site fechado.
self.addEventListener('push', (event) => {
  let data = {};

  try {
    data = event.data ? event.data.json() : {};
  } catch (_) {
    data = {
      body: event.data ? event.data.text() : ''
    };
  }

  const title = data.title || 'Duel Ranking';

  const options = {
    body: data.body || 'Você tem uma nova atualização no Duel Ranking.',
    icon: './icon.png',
    badge: './icon.png',
    tag: data.tag || 'duel-ranking-update',
    renotify: true,
    data: {
      url: data.url || './index.html',
      notificationId: data.notificationId || null
    }
  };

  event.waitUntil(
    self.registration.showNotification(title, options)
  );
});

// Abre o Duel Ranking ao tocar na notificação.
self.addEventListener('notificationclick', (event) => {
  event.notification.close();

  const targetUrl = new URL(
    event.notification.data?.url || './index.html',
    self.location.origin
  ).href;

  event.waitUntil((async () => {
    const windows = await self.clients.matchAll({
      type: 'window',
      includeUncontrolled: true
    });

    for (const client of windows) {
      if ('focus' in client) {
        if ('navigate' in client) {
          await client.navigate(targetUrl);
        }

        return client.focus();
      }
    }

    if (self.clients.openWindow) {
      return self.clients.openWindow(targetUrl);
    }
  })());
});
