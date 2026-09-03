// Firebase Cloud Messaging service worker.
//
// This is what delivers a push when the site is closed or in a background tab.
// It runs outside the Flutter app entirely, so it cannot see firebase_options
// .dart and needs its own copy of the config below — keep the two in step.
//
// Must stay at the web/ root: a service worker can only control pages at or
// below its own path, and Firebase registers this one at /firebase-messaging-sw.js.

importScripts(
  'https://www.gstatic.com/firebasejs/11.0.2/firebase-app-compat.js',
);
importScripts(
  'https://www.gstatic.com/firebasejs/11.0.2/firebase-messaging-compat.js',
);

firebase.initializeApp({
  apiKey: 'YOUR_FIREBASE_API_KEY',
  appId: '1:893709584025:web:021f54bcbf95852377da08',
  messagingSenderId: '893709584025',
  projectId: 'osuluxe-com',
  authDomain: 'osuluxe-com.firebaseapp.com',
  storageBucket: 'osuluxe-com.firebasestorage.app',
  measurementId: 'G-W3HYXZ7TS9',
});

const messaging = firebase.messaging();

// The Cloud Function sends data-only messages on purpose. A payload with a
// `notification` block is displayed by the browser automatically *and* wakes
// this handler, which shows the same alert twice. Data-only leaves display
// entirely to the code below.
messaging.onBackgroundMessage((payload) => {
  const data = payload.data || {};

  self.registration.showNotification(data.title || 'Time Sheet Manager', {
    body: data.message || '',
    icon: '/icons/Icon-192.png',
    badge: '/icons/Icon-192.png',
    // Collapses repeats of the same event into one entry rather than stacking
    // a tray full of near-identical alerts.
    tag: data.notificationId || 'timesheet-notification',
    renotify: true,
    data: { url: data.url || '/' },
  });
});

// Focus an already-open tab instead of piling up new ones.
self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const target = (event.notification.data && event.notification.data.url) || '/';

  event.waitUntil(
    clients
      .matchAll({ type: 'window', includeUncontrolled: true })
      .then((windowClients) => {
        for (const client of windowClients) {
          if ('focus' in client) return client.focus();
        }
        if (clients.openWindow) return clients.openWindow(target);
      }),
  );
});
