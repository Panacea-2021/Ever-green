// Non-web platforms do not use the browser Notification API; the mobile path
// keeps using FirebaseMessaging. These stubs keep the web helper importable
// everywhere.

Future<String> getNotificationPermission() async => 'default';

Future<String> requestNotificationPermission() async => 'default';
