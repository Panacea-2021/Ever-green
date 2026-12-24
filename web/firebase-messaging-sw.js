importScripts(
  'https://www.gstatic.com/firebasejs/10.12.5/firebase-app-compat.js'
);
importScripts(
  'https://www.gstatic.com/firebasejs/10.12.5/firebase-messaging-compat.js'
);

firebase.initializeApp({
  apiKey: 'AIzaSyDpIr7dTcp0wkrQXQ0-9p1gw48gquX-bqg',
  authDomain: 'evergreen-5f5f6.firebaseapp.com',
  projectId: 'evergreen-5f5f6',
  storageBucket: 'evergreen-5f5f6.firebasestorage.app',
  messagingSenderId: '263887414399',
});

const messaging = firebase.messaging();

messaging.onBackgroundMessage((payload) => {
  const title =
    payload.notification?.title ||
    payload.data?.title ||
    'EverGreen notification';
  const body =
    payload.notification?.body ||
    payload.data?.description ||
    payload.data?.body ||
    '';
  const options = {
    body,
    // Same tag the page uses for its popups, so one message shows only once.
    tag: `eg:${payload.data?.title || title}|${payload.data?.description || body}`,
    icon: '/icons/icon-192.png',
    badge: '/icons/icon-192.png',
    data: payload.data || {},
  };

  return self.registration.showNotification(title, options);
});
