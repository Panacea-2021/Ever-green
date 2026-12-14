import 'dart:html' as html;

Future<String> requestBrowserNotificationPermission() async {
  try {
    final permission = await html.Notification.requestPermission();
    return permission; // 'granted', 'denied', 'default'
  } catch (_) {
    return 'unsupported';
  }
}

String browserNotificationPermission() {
  try {
    return html.Notification.permission ?? 'default';
  } catch (_) {
    return 'unsupported';
  }
}

bool get browserNotificationsSupported {
  try {
    return html.Notification.supported;
  } catch (_) {
    return false;
  }
}
