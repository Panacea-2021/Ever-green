// Conditional export: web implementation uses the browser Notification API;
// other platforms fall back to a no-op stub.
export 'notification_permission_stub.dart'
    if (dart.library.js_interop) 'notification_permission_web.dart';
