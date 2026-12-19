// SYNX — obsługa powiadomień push w przeglądarce (także iPhone z ekranu początkowego).
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => event.waitUntil(self.clients.claim()));

self.addEventListener('push', (event) => {
  let data = {};
  try {
    data = event.data ? event.data.json() : {};
  } catch (_) {
    data = { title: 'SYNX', body: event.data ? event.data.text() : '' };
  }
  event.waitUntil(
    self.registration.showNotification(data.title || 'SYNX', {
      body: data.body || '',
      tag: data.tag || undefined,
      icon: 'icons/Icon-192.png',
      badge: 'icons/Icon-192.png',
      data: { url: '../' },
    }),
  );
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const url = new URL(event.notification.data?.url || '../', self.registration.scope).href;
  event.waitUntil(
    self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then((list) => {
      for (const client of list) {
        if (client.url.startsWith(new URL('../', self.registration.scope).href) && 'focus' in client) return client.focus();
      }
      return self.clients.openWindow(url);
    }),
  );
});
