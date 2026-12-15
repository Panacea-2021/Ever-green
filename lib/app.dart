import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/push/push_service.dart';
import 'core/router/app_router.dart';
import 'core/router/routes.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/root_tab_back_handling.dart';
import 'shared/providers/auth_state_provider.dart';
import 'shared/widgets/global_scroll_to_top.dart';
import 'features/settings/data/settings_preferences.dart';
import 'features/notifications/data/notifications_provider.dart';
import 'features/notifications/data/web_notification_watcher.dart';
import 'features/dashboard/data/analytics_provider.dart';
import 'features/dashboard/data/analytics_history_provider.dart';
import 'l10n/app_localizations.dart';
import 'web/widgets/web_module_frame.dart';
import 'web/widgets/web_success_toast.dart';

class EverGreenApp extends ConsumerStatefulWidget {
  const EverGreenApp({super.key});

  // Transparent system bars with dark icons so they blend into the app's
  // light backgrounds everywhere (edge-to-edge).
  static const SystemUiOverlayStyle _overlayStyle = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.dark,
    systemNavigationBarContrastEnforced: false,
  );

  @override
  ConsumerState<EverGreenApp> createState() => _EverGreenAppState();
}

class _EverGreenAppState extends ConsumerState<EverGreenApp> {
  /// Paths shown before the user reaches the app; a tapped notification waits
  /// until navigation has moved past them.
  static const _entryPaths = {
    Routes.splash,
    Routes.getStarted,
    Routes.login,
    Routes.register,
    Routes.forgotPassword,
  };

  StreamSubscription<int>? _tapSub;
  GoRouter? _router;
  int? _pendingTaskId;
  bool _notificationsWarmed = false;
  WebNotificationWatcher? _notificationWatcher;

  @override
  void initState() {
    super.initState();
    _pendingTaskId = PushService.takePendingTaskId();
    _tapSub = PushService.taskTaps.listen((id) {
      _pendingTaskId = id;
      _openPendingTask();
    });
  }

  void _attach(GoRouter router) {
    if (identical(_router, router)) return;
    _router?.routerDelegate.removeListener(_openPendingTask);
    _router = router;
    router.routerDelegate.addListener(_openPendingTask);
    WidgetsBinding.instance.addPostFrameCallback((_) => _openPendingTask());
  }

  void _openPendingTask() {
    final id = _pendingTaskId;
    final router = _router;
    if (id == null || router == null || !mounted) return;
    if (!ref.read(authStateProvider).isAuthenticated) return;
    final path = router.routerDelegate.currentConfiguration.uri.path;
    if (_entryPaths.contains(path)) return;
    _pendingTaskId = null;
    router.push('${Routes.taskDetails}/$id');
  }

  @override
  void dispose() {
    _tapSub?.cancel();
    _notificationWatcher?.stop();
    _router?.routerDelegate.removeListener(_openPendingTask);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(appRouterProvider);
    _attach(router);
    final prefs = ref.watch(settingsPreferencesProvider);

    // Warm up the backend + critical caches as early as possible after login
    // so the first Dashboard/Notifications open is fast instead of waiting for
    // a cold Render instance. Runs once per auth session.
    final isAuth = ref.watch(authStateProvider).isAuthenticated;
    if (isAuth && !_notificationsWarmed) {
      _notificationsWarmed = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        // Fire-and-forget: primes the backend and caches the first page.
        ref.read(notificationsControllerProvider.future).ignore();
        ref.read(unreadNotificationsCountProvider.future).ignore();
        // Prime dashboard data for all roles.
        ref.read(dashboardAnalyticsProvider.future).ignore();
        ref.read(analyticsHistoryProvider.future).ignore();
      });
    }
    if (!isAuth) {
      _notificationsWarmed = false;
    }

    // Website only: keep the notification list live while the site is open.
    if (kIsWeb) {
      if (isAuth) {
        _notificationWatcher ??= WebNotificationWatcher(ref);
        if (!_notificationWatcher!.isRunning) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _notificationWatcher?.start();
          });
        }
      } else {
        _notificationWatcher?.stop();
      }
    }

    final lang = prefs.language;
    final locale = switch (lang) {
      'Hindi' => const Locale('hi'),
      'Telugu' => const Locale('te'),
      'Tamil' => const Locale('ta'),
      _ => const Locale('en'),
    };

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: EverGreenApp._overlayStyle,
      child: MaterialApp.router(
        title: 'EverGreen',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: prefs.themeMode,
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
        builder: (context, child) => WebSuccessToastHost(
          child: kIsWeb
              ? GlobalScrollToTop(
                  child: WebModuleFrame(
                    router: router,
                    child: child ?? const SizedBox.shrink(),
                  ),
                )
              // Android back on AMCs/Tasks/Profile returns to Home instead of
              // letting the OS close the app.
              : RootTabBackHandling(
                  router: router,
                  child: child ?? const SizedBox.shrink(),
                ),
        ),
      ),
    );
  }
}
