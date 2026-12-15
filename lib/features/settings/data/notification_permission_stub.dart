Future<String> requestBrowserNotificationPermission() async => 'unsupported';

String browserNotificationPermission() => 'unsupported';

bool get browserNotificationsSupported => false;

void showBrowserNotificationPopup({
  required String title,
  required String body,
  String? tag,
  void Function()? onClick,
}) {}
