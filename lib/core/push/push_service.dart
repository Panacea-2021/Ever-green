import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/auth/domain/models/user_model.dart';
import '../config/firebase_config.dart';
import '../network/api_client.dart';
import '../storage/token_storage.dart';
import 'notification_permission.dart';

/// Shared preference key for whether push notifications are enabled.
/// On web, scoped per signed-in user so different accounts on one browser keep
/// their own opt-in choice.
String? pushPrefKeyForUser(User? user) {
  if (!kIsWeb) return 'push_notifications_enabled';
  final id = user?.id.trim();
  if (id != null && id.isNotEmpty) {
    return 'push_notifications_enabled_web_$id';
  }
  final email = user?.email.trim().toLowerCase();
  if (email != null && email.isNotEmpty) {
    return 'push_notifications_enabled_web_$email';
  }
  return null;
}

/// When push is turned off we store "muted since" so turning it back on can
/// surface every notification that arrived during the mute window.
String? pushMutedAtKeyForUser(User? user) {
  final base = pushPrefKeyForUser(user);
  return base == null ? null : '${base}_muted_at_ms';
}

Future<void> markPushMutedNow(User? user) async {
  final key = pushMutedAtKeyForUser(user);
  if (key == null) return;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(key, DateTime.now().millisecondsSinceEpoch);
  } catch (_) {}
}

Future<int?> readPushMutedAtMs(User? user) async {
  final key = pushMutedAtKeyForUser(user);
  if (key == null) return null;
  try {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(key);
  } catch (_) {
    return null;
  }
}

Future<void> clearPushMutedAt(User? user) async {
  final key = pushMutedAtKeyForUser(user);
  if (key == null) return;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(key);
  } catch (_) {}
}

/// Reactive state mirroring whether push notifications are currently enabled
/// for the signed-in user.
final pushNotificationsEnabledProvider = StateProvider<bool>((ref) => false);

/// Bumped when the user turns push back on so the live watchers flush every
/// notification that arrived while muted (instead of treating them as baseline).
final pushCatchupEpochProvider = StateProvider<int>((ref) => 0);

class ForegroundPushPayload {
  final String title;
  final String body;
  final int? taskId;
  final String? branchName;
  final String? location;

  const ForegroundPushPayload({
    required this.title,
    required this.body,
    this.taskId,
    this.branchName,
    this.location,
  });
}

final pushServiceProvider = Provider<PushService>((ref) {
  return PushService(
      ref.watch(apiClientProvider), ref.watch(tokenStorageProvider));
});

/// Firebase Cloud Messaging for the backend's task notifications. The backend
/// sends to every token registered for the user (`tokens` table), so the
/// device token is sent on sign-in and again whenever FCM rotates it.
class PushService {
  final ApiClient _apiClient;
  final TokenStorage _tokenStorage;

  PushService(this._apiClient, this._tokenStorage);

  static bool _ready = false;
  static StreamSubscription<String>? _refreshSub;
  static final _local = FlutterLocalNotificationsPlugin();
  static final _taskTaps = StreamController<int>.broadcast();
  static final _foregroundMessages =
      StreamController<ForegroundPushPayload>.broadcast();
  static bool Function(ForegroundPushPayload payload)? foregroundFilter;
  static int? _pendingTaskId;

  /// Task ids from notifications the user tapped while the app was running.
  static Stream<int> get taskTaps => _taskTaps.stream;

  /// Foreground push payloads received while the app is open.
  static Stream<ForegroundPushPayload> get foregroundMessages =>
      _foregroundMessages.stream;

  /// Task id from the notification that launched the app, consumed once.
  static int? takePendingTaskId() {
    final id = _pendingTaskId;
    _pendingTaskId = null;
    return id;
  }

  /// The backend puts the ticket id in `data.task_link`.
  static int? _taskIdOf(Map<String, dynamic> data) {
    final raw = data['task_link'] ?? data['task_id'] ?? data['taskId'];
    final id = raw is num ? raw.toInt() : int.tryParse('${raw ?? ''}');
    return id != null && id > 0 ? id : null;
  }

  /// Fires on the web when a push arrives while the site is open, so the list
  /// and badge can refresh right away instead of waiting for the next poll.
  static final _webForegroundMessages = StreamController<void>.broadcast();
  static Stream<void> get webForegroundMessages =>
      _webForegroundMessages.stream;

  /// Opens a task from a tapped browser popup.
  static void openTask(int? id) => _openTask(id);

  static void _openTask(int? id) {
    if (id == null) return;
    if (_taskTaps.hasListener) {
      _taskTaps.add(id);
    } else {
      _pendingTaskId = id;
    }
  }

  static const _channel = AndroidNotificationChannel(
    'evergreen_default',
    'EverGreen updates',
    description: 'Ticket and service updates',
    importance: Importance.high,
    playSound: true,
    enableVibration: true,
  );

  /// Never throws: the app must still start if Firebase is unavailable.
  static Future<void> initialize() async {
    try {
      if (kIsWeb) {
        final firebaseOptions = FirebaseConfig.currentPlatform;
        if (firebaseOptions == null) {
          debugPrint('PushService: Web Firebase configuration is missing.');
          return;
        }
        final supported = await FirebaseMessaging.instance
            .isSupported()
            .timeout(const Duration(seconds: 2), onTimeout: () => false);
        if (!supported) {
          debugPrint('PushService: Web messaging is not supported in this browser.');
          return;
        }
        if (Firebase.apps.isEmpty) {
          await Firebase.initializeApp(options: firebaseOptions)
              .timeout(const Duration(seconds: 3));
        }
        FirebaseMessaging.onMessage.listen((message) {
          final payload = _extractForegroundPayload(message);
          if (payload != null) {
            _foregroundMessages.add(payload);
          }
          // The popup itself comes from the notification watcher, which also
          // honours the Push Notifications setting.
          _webForegroundMessages.add(null);
        });
        FirebaseMessaging.onMessageOpenedApp.listen(
          (message) => _openTask(_taskIdOf(message.data)),
        );
        _ready = true;
        return;
      }

      // Use FirebaseConfig for platform-specific options if configured
      final firebaseOptions = FirebaseConfig.currentPlatform;
      if (firebaseOptions != null) {
        await Firebase.initializeApp(options: firebaseOptions);
      } else {
        // Fall back to google-services.json / GoogleService-Info.plist
        await Firebase.initializeApp();
      }
      FirebaseMessaging.onBackgroundMessage(_onBackgroundMessage);

      await _local.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
        onDidReceiveNotificationResponse: (response) =>
            _openTask(int.tryParse(response.payload ?? '')),
      );
      await _local
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(_channel);

      FirebaseMessaging.onMessage.listen(_showForeground);
      FirebaseMessaging.onMessageOpenedApp
          .listen((message) => _openTask(_taskIdOf(message.data)));
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) _pendingTaskId = _taskIdOf(initial.data);
      final launch = await _local.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) {
        _pendingTaskId ??=
            int.tryParse(launch!.notificationResponse?.payload ?? '');
      }
      _ready = true;
    } catch (e) {
      debugPrint('PushService: Firebase unavailable ($e)');
    }
  }

  static Future<String?> currentToken() async {
    if (!_ready) return null;
    if (kIsWeb &&
        (!browserNotificationsSupported ||
            browserNotificationPermission() != 'granted')) {
      return null;
    }
    try {
      return kIsWeb
          ? await FirebaseMessaging.instance
              .getToken(
                vapidKey: FirebaseConfig.webVapidKey.isEmpty
                    ? null
                    : FirebaseConfig.webVapidKey,
                serviceWorkerScriptPath: 'firebase-messaging-sw.js',
              )
              .timeout(const Duration(seconds: 4))
          : await FirebaseMessaging.instance
              .getToken()
              .timeout(const Duration(seconds: 10));
    } catch (_) {
      return null;
    }
  }

  /// Asks for notification permission and registers this device's token.
  /// Returns false when permission was denied or this platform has no Firebase setup.
  Future<bool> registerForUser() async {
    if (kIsWeb) {
      if (!_ready) return false;
      if (!FirebaseConfig.hasWebVapidKey) return false;
      try {
        final permission = await requestNotificationPermission();
        if (permission != 'granted') return false;
        final token = await currentToken();
        if (token == null) return false;
        await _upsert(token);
        await _refreshSub?.cancel();
        _refreshSub = FirebaseMessaging.instance.onTokenRefresh.listen(_upsert);
        return true;
      } catch (e) {
        debugPrint('PushService: web token registration failed ($e)');
        return false;
      }
    }
    if (!_ready) return false;
    try {
      final settings = await FirebaseMessaging.instance.requestPermission();
      final allowed =
          settings.authorizationStatus == AuthorizationStatus.authorized ||
              settings.authorizationStatus == AuthorizationStatus.provisional;
      if (!allowed) return false;
      final token = await currentToken();
      if (token == null) return false;
      await _upsert(token);
      await _refreshSub?.cancel();
      _refreshSub = FirebaseMessaging.instance.onTokenRefresh.listen(_upsert);
      return true;
    } catch (e) {
      debugPrint('PushService: token registration failed ($e)');
      return false;
    }
  }

  /// Drops this device's token so the server stops sending it pushes.
  Future<void> unregisterForUser() async {
    await _refreshSub?.cancel();
    _refreshSub = null;
    String? token;
    if (_ready) {
      try {
        token = await currentToken();
      } catch (_) {}
    }
    try {
      if (await _tokenStorage.hasValidTokens()) {
        final deviceId = await _tokenStorage.getDeviceId();
        await _apiClient.post<dynamic>(
          'user/removeToken',
          data: {
            'device_id': deviceId,
            if (token != null) 'fcm_id': token,
          },
        );
      }
    } catch (e) {
      debugPrint('PushService: token removal failed ($e)');
    }
    if (_ready) {
      try {
        await FirebaseMessaging.instance.deleteToken();
      } catch (_) {}
    }
  }

  Future<void> _upsert(String token) async {
    if (!await _tokenStorage.hasValidTokens()) return;
    final deviceId = await _tokenStorage.getDeviceId();
    await _apiClient.post<dynamic>(
      'user/upsertToken',
      data: {'fcm_id': token, 'device_id': deviceId},
    );
  }

  static ForegroundPushPayload? _extractForegroundPayload(
    RemoteMessage message,
  ) {
    final notification = message.notification;
    final data = message.data;
    final rawTitle = notification?.title ??
        data['title'] ??
        data['subject'] ??
        data['name'];
    final rawBody = notification?.body ??
        data['body'] ??
        data['description'] ??
        data['message'] ??
        data['content'] ??
        data['text'];
    final title = rawTitle?.toString().trim() ?? '';
    final body = rawBody?.toString().trim() ?? '';
    if (title.isEmpty && body.isEmpty && data.isEmpty) return null;
    return ForegroundPushPayload(
      title: title.isEmpty ? 'EverGreen Notification' : title,
      body: body,
      taskId: _taskIdOf(data),
      branchName: (data['branch_name'] ?? data['branchName'])?.toString().trim(),
      location:
          (data['location'] ?? data['city'] ?? data['branch_location'])
              ?.toString()
              .trim(),
    );
  }

  static Future<void> _showForeground(RemoteMessage message) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('push_notifications_enabled') == false) return;
    } catch (_) {}
    final payload = _extractForegroundPayload(message);
    if (payload == null) return;
    final filter = foregroundFilter;
    if (filter != null && !filter(payload)) return;
    _foregroundMessages.add(payload);
    await _local.show(
      id: message.hashCode,
      title: payload.title,
      body: payload.body,
      payload: payload.taskId?.toString(),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _channel.id,
          _channel.name,
          channelDescription: _channel.description,
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
    );
  }
}

@pragma('vm:entry-point')
Future<void> _onBackgroundMessage(RemoteMessage message) async {
  // Use FirebaseConfig for platform-specific options if configured
  final firebaseOptions = FirebaseConfig.currentPlatform;
  if (firebaseOptions != null) {
    await Firebase.initializeApp(options: firebaseOptions);
  } else {
    await Firebase.initializeApp();
  }
}
