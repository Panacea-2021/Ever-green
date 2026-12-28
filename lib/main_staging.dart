import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/config/environment_config.dart';
import 'core/push/push_service.dart';
import 'core/router/url_strategy.dart';
import 'app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  configureUrlStrategy();
  await PushService.initialize();

  EnvironmentConfig.initialize(Environment.staging);

  runApp(
    const ProviderScope(
      child: EverGreenApp(),
    ),
  );
}
