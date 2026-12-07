import 'package:flutter_test/flutter_test.dart';
import 'package:evergreen/core/config/environment_config.dart';

void main() {
  group('EnvironmentConfig backend URL', () {
    test('keeps the production URL available before initialization', () {
      expect(
        EnvironmentConfig.backendUrl,
        'https://evergreen-backend-lgmy.onrender.com/',
      );
    });

    test('uses the staging backend for the staging environment', () {
      EnvironmentConfig.initialize(Environment.staging);

      expect(
        EnvironmentConfig.instance.apiBaseUrl,
        'https://staging-2i9i.onrender.com/',
      );
    });

    test('keeps the production backend as the production default', () {
      EnvironmentConfig.initialize(Environment.prod);

      expect(
        EnvironmentConfig.instance.apiBaseUrl,
        'https://evergreen-backend-lgmy.onrender.com/',
      );
    });
  });
}
