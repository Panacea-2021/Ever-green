import 'package:flutter_web_plugins/url_strategy.dart';

/// Uses path URLs on web (`/login` instead of `/#/login`).
///
/// On Android and other non-web platforms this call is a no-op, so mobile
/// navigation is unchanged. Must run before [runApp].
void configureUrlStrategy() {
  usePathUrlStrategy();
}
