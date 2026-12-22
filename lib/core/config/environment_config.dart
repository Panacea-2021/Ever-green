/// Environment types supported by the application.
enum Environment { dev, staging, prod }

/// Centralized environment configuration for the Evergreen application.
/// 
/// All configuration values are read from compile-time environment variables
/// via `--dart-define` or `--dart-define-from-file=.env`.
/// 
/// Usage:
/// ```bash
/// # Using individual defines
/// flutter run --dart-define=API_BASE_URL=http://localhost:3000/
/// 
/// # Using .env file (recommended)
/// flutter run --dart-define-from-file=.env
/// ```
class EnvironmentConfig {
  static Environment _environment = Environment.dev;
  static late EnvironmentConfig _instance;

  // ============================================
  // API Configuration
  // ============================================

  /// General backend URL override for environments without a staging override.
  static const String _apiBaseUrl = String.fromEnvironment('API_BASE_URL');

  /// Staging backend URL override.
  static const String _stagingApiBaseUrl =
      String.fromEnvironment('STAGING_API_BASE_URL');

  /// Backend API base URL for the active environment.
  static String get backendUrl {
    // Explicit override always wins.
    if (_apiBaseUrl.isNotEmpty) return _apiBaseUrl;

    if (_environment == Environment.staging) {
      if (_stagingApiBaseUrl.isNotEmpty) return _stagingApiBaseUrl;
      return 'https://staging-2i9i.onrender.com/';
    }

    // Default to the working staging backend. Production backend is currently
    // broken for sign-in (missing user.address_line migration), which causes
    // "internet connection" / sign-in failures in local runs without
    // --dart-define-from-file=.env.
    if (_stagingApiBaseUrl.isNotEmpty) return _stagingApiBaseUrl;
    return 'https://staging-2i9i.onrender.com/';
  }

  /// API key for pre-authentication endpoints (signIn, forgetPassword).
  /// Must match NODE_API_KEY in backend .env.
  static const String apiKey = String.fromEnvironment(
    'API_KEY',
    defaultValue: 'evergreen_api_key',
  );

  // ============================================
  // Network Timeouts
  // ============================================

  /// Connection timeout in milliseconds.
  static const int _connectionTimeoutMs = int.fromEnvironment(
    'CONNECTION_TIMEOUT',
    defaultValue: 60000,
  );

  /// Receive timeout in milliseconds.
  static const int _receiveTimeoutMs = int.fromEnvironment(
    'RECEIVE_TIMEOUT',
    defaultValue: 60000,
  );

  // ============================================
  // Environment Mode
  // ============================================

  /// Environment string from .env file (dev, staging, prod).
  static const String _envString = String.fromEnvironment(
    'ENVIRONMENT',
    defaultValue: 'dev',
  );

  /// Whether debug logging is enabled.
  static const bool _enableLoggingEnv = bool.fromEnvironment(
    'ENABLE_LOGGING',
    defaultValue: true,
  );

  // ============================================
  // Feature Flags
  // ============================================

  /// Show debug information in UI.
  static const bool _featureShowDebugInfo = bool.fromEnvironment(
    'FEATURE_SHOW_DEBUG_INFO',
    defaultValue: true,
  );

  /// Enable analytics tracking.
  static const bool _featureEnableAnalytics = bool.fromEnvironment(
    'FEATURE_ENABLE_ANALYTICS',
    defaultValue: false,
  );

  /// Enable crash reporting.
  static const bool _featureEnableCrashReporting = bool.fromEnvironment(
    'FEATURE_ENABLE_CRASH_REPORTING',
    defaultValue: false,
  );

  // ============================================
  // App Information
  // ============================================

  /// App name displayed in the application.
  static const String appName = String.fromEnvironment(
    'APP_NAME',
    defaultValue: 'Evergreen',
  );

  /// App version override (optional).
  static const String appVersion = String.fromEnvironment(
    'APP_VERSION',
    defaultValue: '',
  );

  // ============================================
  // Deep Linking / URL Scheme
  // ============================================

  /// Custom URL scheme for deep linking.
  static const String urlScheme = String.fromEnvironment(
    'URL_SCHEME',
    defaultValue: 'evergreen',
  );

  /// Web app base URL for sharing links.
  static const String webAppUrl = String.fromEnvironment(
    'WEB_APP_URL',
    defaultValue: 'http://localhost:8080',
  );

  // ============================================
  // Development Settings
  // ============================================

  /// Use mock API responses for testing.
  static const bool useMockApi = bool.fromEnvironment(
    'USE_MOCK_API',
    defaultValue: false,
  );

  /// Preserve state on hot reload.
  static const bool preserveStateOnHotReload = bool.fromEnvironment(
    'PRESERVE_STATE_ON_HOT_RELOAD',
    defaultValue: true,
  );

  // ============================================
  // Instance Properties
  // ============================================

  final String apiBaseUrl;
  final int connectionTimeout;
  final int receiveTimeout;
  final bool enableLogging;
  final Map<String, bool> featureFlags;

  EnvironmentConfig._({
    required this.apiBaseUrl,
    required this.connectionTimeout,
    required this.receiveTimeout,
    required this.enableLogging,
    required this.featureFlags,
  });

  /// Initialize the environment configuration.
  /// 
  /// Call this in main() before runApp().
  /// The [environment] parameter sets the runtime mode, but most values
  /// come from compile-time --dart-define variables.
  static void initialize(Environment environment) {
    _environment = environment;
    _instance = _createConfig(environment);
  }

  /// Get the current configuration instance.
  static EnvironmentConfig get instance => _instance;

  /// Get the current environment.
  static Environment get environment => _environment;

  /// Check if running in development mode.
  static bool get isDev => _environment == Environment.dev;

  /// Check if running in staging mode.
  static bool get isStaging => _environment == Environment.staging;

  /// Check if running in production mode.
  static bool get isProd => _environment == Environment.prod;

  /// Parse environment from string (from .env ENVIRONMENT variable).
  static Environment _parseEnvironment(String envStr) {
    switch (envStr.toLowerCase()) {
      case 'prod':
      case 'production':
        return Environment.prod;
      case 'staging':
        return Environment.staging;
      case 'dev':
      case 'development':
      default:
        return Environment.dev;
    }
  }

  /// Get the environment that should be used based on .env file.
  /// Useful when you want to auto-detect environment from .env.
  static Environment get environmentFromEnv => _parseEnvironment(_envString);

  static EnvironmentConfig _createConfig(Environment environment) {
    final isProdMode = environment == Environment.prod;
    
    return EnvironmentConfig._(
      apiBaseUrl: backendUrl,
      connectionTimeout: _connectionTimeoutMs,
      receiveTimeout: _receiveTimeoutMs,
      // In production, disable logging unless explicitly enabled
      enableLogging: isProdMode ? false : _enableLoggingEnv,
      featureFlags: {
        'showDebugInfo': isProdMode ? false : _featureShowDebugInfo,
        'enableAnalytics': _featureEnableAnalytics,
        'enableCrashReporting': _featureEnableCrashReporting,
      },
    );
  }

  /// Check if a feature flag is enabled.
  bool isFeatureEnabled(String feature) {
    return featureFlags[feature] ?? false;
  }

  /// Get a debug summary of the current configuration.
  /// Only use in development for debugging purposes.
  @override
  String toString() {
    return '''
EnvironmentConfig:
  environment: $_environment
  apiBaseUrl: $apiBaseUrl
  connectionTimeout: ${connectionTimeout}ms
  receiveTimeout: ${receiveTimeout}ms
  enableLogging: $enableLogging
  featureFlags: $featureFlags
  appName: $appName
  urlScheme: $urlScheme
  webAppUrl: $webAppUrl
  useMockApi: $useMockApi
''';
  }
}
