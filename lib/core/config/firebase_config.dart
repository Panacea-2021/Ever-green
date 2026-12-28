import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Firebase configuration for all platforms (Android, iOS, Web).
///
/// All values are read from compile-time environment variables via
/// `--dart-define` or `--dart-define-from-file=.env`.
///
/// Usage:
/// ```dart
/// await Firebase.initializeApp(
///   options: FirebaseConfig.currentPlatform,
/// );
/// ```
class FirebaseConfig {
  FirebaseConfig._();

  // ============================================
  // Android Configuration
  // ============================================

  static const String _androidApiKey = String.fromEnvironment(
    'FIREBASE_ANDROID_API_KEY',
    defaultValue: '',
  );

  static const String _androidAppId = String.fromEnvironment(
    'FIREBASE_ANDROID_APP_ID',
    defaultValue: '',
  );

  static const String _androidMessagingSenderId = String.fromEnvironment(
    'FIREBASE_ANDROID_MESSAGING_SENDER_ID',
    defaultValue: '',
  );

  static const String _androidProjectId = String.fromEnvironment(
    'FIREBASE_ANDROID_PROJECT_ID',
    defaultValue: '',
  );

  static const String _androidStorageBucket = String.fromEnvironment(
    'FIREBASE_ANDROID_STORAGE_BUCKET',
    defaultValue: '',
  );

  // ============================================
  // iOS Configuration
  // ============================================

  static const String _iosApiKey = String.fromEnvironment(
    'FIREBASE_IOS_API_KEY',
    defaultValue: '',
  );

  static const String _iosAppId = String.fromEnvironment(
    'FIREBASE_IOS_APP_ID',
    defaultValue: '',
  );

  static const String _iosMessagingSenderId = String.fromEnvironment(
    'FIREBASE_IOS_MESSAGING_SENDER_ID',
    defaultValue: '',
  );

  static const String _iosProjectId = String.fromEnvironment(
    'FIREBASE_IOS_PROJECT_ID',
    defaultValue: '',
  );

  static const String _iosStorageBucket = String.fromEnvironment(
    'FIREBASE_IOS_STORAGE_BUCKET',
    defaultValue: '',
  );

  static const String _iosBundleId = String.fromEnvironment(
    'FIREBASE_IOS_BUNDLE_ID',
    defaultValue: 'com.example.evergreen',
  );

  // ============================================
  // Web Configuration
  // ============================================

  static const String _webApiKey = String.fromEnvironment(
    'FIREBASE_WEB_API_KEY',
    defaultValue: '',
  );

  static const String _webAppId = String.fromEnvironment(
    'FIREBASE_WEB_APP_ID',
    defaultValue: '',
  );

  static const String _webMessagingSenderId = String.fromEnvironment(
    'FIREBASE_WEB_MESSAGING_SENDER_ID',
    defaultValue: '',
  );

  static const String _webProjectId = String.fromEnvironment(
    'FIREBASE_WEB_PROJECT_ID',
    defaultValue: '',
  );

  static const String _webAuthDomain = String.fromEnvironment(
    'FIREBASE_WEB_AUTH_DOMAIN',
    defaultValue: '',
  );

  static const String _webStorageBucket = String.fromEnvironment(
    'FIREBASE_WEB_STORAGE_BUCKET',
    defaultValue: '',
  );

  static const String _webVapidKey = String.fromEnvironment(
    'FIREBASE_WEB_VAPID_KEY',
    defaultValue: '',
  );

  // ============================================
  // Platform-specific Options
  // ============================================

  /// Firebase options for Android platform.
  static FirebaseOptions get android => FirebaseOptions(
        apiKey: _androidApiKey,
        appId: _androidAppId,
        messagingSenderId: _androidMessagingSenderId,
        projectId: _androidProjectId,
        storageBucket:
            _androidStorageBucket.isNotEmpty ? _androidStorageBucket : null,
      );

  /// Firebase options for iOS platform.
  static FirebaseOptions get ios => FirebaseOptions(
        apiKey: _iosApiKey,
        appId: _iosAppId,
        messagingSenderId: _iosMessagingSenderId,
        projectId: _iosProjectId,
        storageBucket: _iosStorageBucket.isNotEmpty ? _iosStorageBucket : null,
        iosBundleId: _iosBundleId,
      );

  /// Firebase options for Web platform.
  static FirebaseOptions get web => FirebaseOptions(
        apiKey: _webApiKey,
        appId: _webAppId,
        messagingSenderId: _webMessagingSenderId,
        projectId: _webProjectId,
        authDomain: _webAuthDomain.isNotEmpty ? _webAuthDomain : null,
        storageBucket: _webStorageBucket.isNotEmpty ? _webStorageBucket : null,
      );

  /// Returns the appropriate Firebase options for the current platform.
  ///
  /// Returns `null` if the configuration for the current platform is not set
  /// (i.e., required fields are empty).
  static FirebaseOptions? get currentPlatform {
    if (kIsWeb) {
      return _isWebConfigured ? web : null;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return _isAndroidConfigured ? android : null;
      case TargetPlatform.iOS:
        return _isIosConfigured ? ios : null;
      case TargetPlatform.macOS:
        // macOS can use iOS config if available
        return _isIosConfigured ? ios : null;
      default:
        return null;
    }
  }

  /// Check if Android Firebase is properly configured.
  static bool get _isAndroidConfigured =>
      _androidApiKey.isNotEmpty &&
      _androidAppId.isNotEmpty &&
      _androidProjectId.isNotEmpty;

  /// Check if iOS Firebase is properly configured.
  static bool get _isIosConfigured =>
      _iosApiKey.isNotEmpty && _iosAppId.isNotEmpty && _iosProjectId.isNotEmpty;

  /// Check if Web Firebase is properly configured.
  static bool get _isWebConfigured =>
      _webApiKey.isNotEmpty && _webAppId.isNotEmpty && _webProjectId.isNotEmpty;

  /// Check if Firebase is configured for the current platform.
  static bool get isConfigured => currentPlatform != null;

  /// Public VAPID key used to register Web Push/FCM tokens.
  static bool get hasWebVapidKey => kIsWeb && _webVapidKey.isNotEmpty;

  static String get webVapidKey => _webVapidKey;

  /// Debug summary of Firebase configuration status.
  static String get configurationStatus {
    return '''
Firebase Configuration Status:
  Android: ${_isAndroidConfigured ? '✓ Configured' : '✗ Not configured'}
  iOS: ${_isIosConfigured ? '✓ Configured' : '✗ Not configured'}
  Web: ${_isWebConfigured ? '✓ Configured' : '✗ Not configured'}
  Current Platform: ${isConfigured ? '✓ Ready' : '✗ Not configured'}
''';
  }
}
