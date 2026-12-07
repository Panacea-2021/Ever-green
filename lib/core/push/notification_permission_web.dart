import 'dart:js_interop';

import 'package:web/web.dart' as web;

Future<String> getNotificationPermission() async {
  try {
    return web.Notification.permission;
  } catch (_) {
    return 'denied';
  }
}

Future<String> requestNotificationPermission() async {
  try {
    final promise = web.Notification.requestPermission();
    final result = await promise.toDart;
    return (result as Object?)?.toString() ?? 'default';
  } catch (_) {
    return 'denied';
  }
}
