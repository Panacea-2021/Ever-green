import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

bool get browserNotificationsSupported {
  try {
    return web.window.has('Notification');
  } catch (_) {
    return false;
  }
}

String browserNotificationPermission() {
  if (!browserNotificationsSupported) return 'unsupported';
  try {
    return web.Notification.permission;
  } catch (_) {
    return 'unsupported';
  }
}

Future<String> getNotificationPermission() async {
  return browserNotificationPermission();
}

Future<String> requestNotificationPermission() async {
  if (!browserNotificationsSupported) return 'unsupported';
  try {
    final promise = web.Notification.requestPermission();
    final result = await promise.toDart;
    return result.toDart;
  } catch (_) {
    return 'denied';
  }
}

Future<String> requestBrowserNotificationPermission() =>
    requestNotificationPermission();

bool showBrowserNotification(
  String title, {
  String? body,
  String? icon,
  void Function()? onClick,
}) {
  if (!browserNotificationsSupported) return false;
  if (browserNotificationPermission() != 'granted') return false;
  try {
    final notification = web.Notification(
      title,
      web.NotificationOptions(
        body: body ?? '',
        icon: icon ?? '/icons/icon-192.png',
      ),
    );
    if (onClick != null) {
      notification.onclick = ((web.Event _) {
        try {
          web.window.focus();
        } catch (_) {}
        onClick();
        notification.close();
      }).toJS;
    }
    return true;
  } catch (_) {
    return false;
  }
}
