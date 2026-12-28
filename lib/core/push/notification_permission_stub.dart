// Non-web platforms do not use the browser Notification API; the mobile path
// keeps using FirebaseMessaging. These stubs keep the web helper importable
// everywhere.

Future<String> getNotificationPermission() async => 'default';

Future<String> requestNotificationPermission() async => 'default';

Future<String> requestBrowserNotificationPermission() async => 'unsupported';

String browserNotificationPermission() => 'unsupported';

bool get browserNotificationsSupported => false;

bool showBrowserNotification(
  String title, {
  String? body,
  String? icon,
  void Function()? onClick,
}) =>
    false;
