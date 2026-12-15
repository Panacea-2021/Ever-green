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

/// Shows a browser popup while the site is open. A notification with the same
/// [tag] replaces the previous one, so the same message never appears twice.
void showBrowserNotificationPopup({
  required String title,
  required String body,
  String? tag,
  void Function()? onClick,
}) {
  try {
    if (html.Notification.permission != 'granted') return;
    final popup = html.Notification(
      title,
      body: body,
      icon: '/icons/icon-192.png',
      tag: tag,
    );
    popup.onClick.listen((_) {
      try {
        (html.window as dynamic).focus();
      } catch (_) {}
      popup.close();
      onClick?.call();
    });
  } catch (_) {
    // Popups are best-effort; the notification is already in the list.
  }
}
