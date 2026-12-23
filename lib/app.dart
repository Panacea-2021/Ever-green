import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/auth/permissions.dart';
import 'core/data/evergreen_repository.dart';
import 'core/models/backend_models.dart' show AppNotification;
import 'core/push/notification_permission.dart';
import 'core/push/push_service.dart';
import 'core/router/app_router.dart';
import 'core/router/routes.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/root_tab_back_handling.dart';
import 'shared/providers/auth_state_provider.dart';
import 'shared/widgets/global_scroll_to_top.dart';
import 'shared/widgets/notification_popup_host.dart';
import 'features/auth/domain/models/user_model.dart';
import 'features/branches/data/branch_provider.dart';
import 'features/settings/data/settings_preferences.dart';
import 'features/announcements/data/announcement_provider.dart';
import 'features/notifications/data/notifications_provider.dart';
import 'features/tasks/data/task_provider.dart';
import 'features/tasks/domain/models/task_item.dart';
import 'features/notifications/data/web_notification_watcher.dart';
import 'features/dashboard/data/analytics_provider.dart';
import 'features/dashboard/data/analytics_history_provider.dart';
import 'features/dashboard/data/dashboard_repository.dart';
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
  StreamSubscription<ForegroundPushPayload>? _foregroundSub;
  Timer? _pollTimer;
  GoRouter? _router;
  int? _pendingTaskId;
  bool _notificationsWarmed = false;
  WebNotificationWatcher? _notificationWatcher;
  bool _baselineLoaded = false;
  bool _announcementsBaselineLoaded = false;
  bool _checkingNotifications = false;
  bool _pendingCatchupMuted = false;
  String? _watchedUserId;
  String? _deactivatedPushUserId;
  final Set<String> _seenNotificationKeys = <String>{};
  final Set<String> _seenAnnouncementIds = <String>{};
  final Map<String, DateTime> _recentForegroundFingerprints =
      <String, DateTime>{};
  int _handledCatchupEpoch = 0;
  static const _maxCatchupPopups = 8;

  @override
  void initState() {
    super.initState();
    _pendingTaskId = PushService.takePendingTaskId();
    _tapSub = PushService.taskTaps.listen((id) {
      _pendingTaskId = id;
      _openPendingTask();
    });
    _foregroundSub = PushService.foregroundMessages.listen(_onForegroundPush);
    PushService.foregroundFilter = _isForegroundPushAllowed;
  }

  bool _isForegroundPushAllowed(ForegroundPushPayload payload) {
    if (!mounted) return false;
    final currentUser = ref.read(currentUserProvider);
    if (currentUser == null || !currentUser.isActive) return false;
    final role = ref.read(currentUserRoleProvider);
    if (!role.isTechnicianLevel) return true;
    final tasksById = indexTasksById(ref.read(taskItemsProvider).valueOrNull);
    final knownBranches = ref.exists(branchesProvider)
        ? [
            for (final b
                in ref.read(branchesProvider).valueOrNull ?? const <Never>[])
              b.name,
          ]
        : const <String>[];
    return isNotificationVisibleToUser(
      NotificationEntry(
        AppNotification(
          id: 0,
          title: payload.title,
          description: payload.body,
          taskId: payload.taskId,
          branchName: payload.branchName,
          location: payload.location,
        ),
      ),
      user: currentUser,
      role: role,
      tasksById: tasksById,
      knownBranches: knownBranches,
    );
  }

  static String _fingerprint(String title, String body) =>
      '${title.trim().toLowerCase()}|${body.trim().toLowerCase()}';

  bool _wasRecentlyShown(String title, String body) {
    final now = DateTime.now();
    _recentForegroundFingerprints.removeWhere(
      (_, at) => now.difference(at) > const Duration(seconds: 45),
    );
    return _recentForegroundFingerprints
        .containsKey(_fingerprint(title, body));
  }

  void _recordShown(String title, String body) {
    _recentForegroundFingerprints[_fingerprint(title, body)] = DateTime.now();
  }

  void _onForegroundPush(ForegroundPushPayload payload) {
    if (!mounted) return;
    if (!ref.read(authStateProvider).isAuthenticated) return;
    final currentUser = ref.read(currentUserProvider);
    if (currentUser == null || !currentUser.isActive) return;
    if (!ref.read(pushNotificationsEnabledProvider)) return;
    if (!_isForegroundPushAllowed(payload)) return;
    void openTarget() {
      if (payload.taskId != null) {
        // Drop the stale tasks cache so Task Details can load a just-updated ticket.
        ref.invalidate(tasksProvider);
        _router?.push('${Routes.taskDetails}/${payload.taskId}');
      } else {
        _router?.push(Routes.notifications);
      }
    }

    if (_wasRecentlyShown(payload.title, payload.body)) return;
    _recordShown(payload.title, payload.body);

    showNotificationPopup(
      title: payload.title,
      body: payload.body,
      onTap: openTarget,
    );
    if (kIsWeb) {
      showBrowserNotification(
        payload.title,
        body: payload.body,
        onClick: openTarget,
      );
    }
    ref.invalidate(unreadNotificationsCountProvider);
    ref.invalidate(notificationsControllerProvider);
  }

  void _syncNotificationWatcher({
    required bool isAuth,
    required bool pushEnabled,
    required String? userId,
  }) {
    if (!isAuth || !pushEnabled) {
      _pollTimer?.cancel();
      _pollTimer = null;
      _baselineLoaded = false;
      _announcementsBaselineLoaded = false;
      _watchedUserId = null;
      _seenNotificationKeys.clear();
      _seenAnnouncementIds.clear();
      return;
    }
    if (_watchedUserId != userId) {
      _watchedUserId = userId;
      _baselineLoaded = false;
      _announcementsBaselineLoaded = false;
      _seenNotificationKeys.clear();
      _seenAnnouncementIds.clear();
    }
    final catchupEpoch = ref.read(pushCatchupEpochProvider);
    if (catchupEpoch != _handledCatchupEpoch) {
      // Push was just re-enabled: re-prime and deliver muted-window alerts.
      _handledCatchupEpoch = catchupEpoch;
      _baselineLoaded = false;
      _announcementsBaselineLoaded = false;
      _seenNotificationKeys.clear();
      _seenAnnouncementIds.clear();
      unawaited(_checkForNewNotifications(catchUpMuted: true));
      if (kIsWeb) {
        unawaited(_notificationWatcher?.checkNow(force: true) ?? Future.value());
      }
    }
    if (_pollTimer != null) return;
    // Capture the baseline right away and poll periodically for all new
    // notifications and announcements while the user is opted in.
    unawaited(_checkForNewNotifications());
    _pollTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => unawaited(_checkForNewNotifications()),
    );
  }

  static String _notificationKey(NotificationEntry e) {
    final n = e.notification;
    if (n.id > 0) return 'id:${n.id}';
    return 'raw:${n.title}|${n.description}|${n.createdAt?.millisecondsSinceEpoch ?? 0}';
  }

  void _presentNotificationEntry(NotificationEntry entry) {
    final n = entry.notification;
    final title =
        n.title.trim().isEmpty ? 'New Notification' : n.title.trim();
    final body = n.description.trim();
    void openTarget() {
      if (n.taskId != null) {
        ref.invalidate(tasksProvider);
        _router?.push('${Routes.taskDetails}/${n.taskId}');
      } else {
        _router?.push(Routes.notifications);
      }
    }

    if (_wasRecentlyShown(title, body)) return;
    _recordShown(title, body);
    showNotificationPopup(title: title, body: body, onTap: openTarget);
    if (kIsWeb) {
      showBrowserNotification(title, body: body, onClick: openTarget);
    }
  }

  /// After push is turned back on, popup + chime for unread alerts created
  /// while notifications were muted.
  Future<void> _deliverMutedCatchup(List<NotificationEntry> items) async {
    final user = ref.read(currentUserProvider);
    final mutedAtMs = await readPushMutedAtMs(user);
    // Keep muted_at if push is still off / we unmounted — catch-up must survive.
    if (!mounted || !ref.read(pushNotificationsEnabledProvider)) return;

    // No mute window recorded → nothing to catch up (e.g. first-time enable).
    if (mutedAtMs == null) return;
    await clearPushMutedAt(user);
    final catchup = items.where((e) {
      final n = e.notification;
      if (n.isRead) return false;
      final created = n.createdAt?.millisecondsSinceEpoch;
      // Missing timestamps still count — better to surface than drop.
      if (created == null) return true;
      return created >= mutedAtMs;
    }).toList();
    if (catchup.isEmpty) return;

    ref.invalidate(unreadNotificationsCountProvider);
    ref.invalidate(notificationsControllerProvider);

    // Oldest first so the newest ends on top of the popup stack / sound.
    final toShow = catchup.reversed.take(_maxCatchupPopups).toList();
    for (final entry in toShow) {
      _presentNotificationEntry(entry);
      // Brief stagger so each catch-up alert gets its own chime/card.
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (!mounted || !ref.read(pushNotificationsEnabledProvider)) return;
    }
  }

  Future<void> _checkForNewNotifications({bool catchUpMuted = false}) async {
    if (!mounted) return;
    if (_checkingNotifications) {
      if (catchUpMuted) {
        _pendingCatchupMuted = true;
      }
      return;
    }
    if (!ref.read(authStateProvider).isAuthenticated) return;
    final currentUser = ref.read(currentUserProvider);
    if (currentUser == null || !currentUser.isActive) return;
    if (!ref.read(pushNotificationsEnabledProvider)) return;
    _checkingNotifications = true;
    try {
      final (items, _, _) =
          await ref.read(notificationsRepositoryProvider).getPage(1);
      if (!mounted || !ref.read(pushNotificationsEnabledProvider)) return;
      if (!_baselineLoaded || catchUpMuted) {
        _seenNotificationKeys.addAll(items.map(_notificationKey));
        _baselineLoaded = true;
        if (catchUpMuted) {
          await _deliverMutedCatchup(items);
        } else if (!_pendingCatchupMuted) {
          // Cold start with push already on: existing rows are history, not popups.
          await clearPushMutedAt(ref.read(currentUserProvider));
        }
      } else {
        final role = ref.read(currentUserRoleProvider);
        final unseen = items
            .where((e) => !_seenNotificationKeys.contains(_notificationKey(e)))
            .toList();
        if (unseen.isNotEmpty) {
          for (final e in unseen) {
            _seenNotificationKeys.add(_notificationKey(e));
          }
          if (role.isTechnicianLevel &&
              unseen.any((e) => e.notification.taskId != null)) {
            try {
              ref.invalidate(tasksProvider);
              await ref.read(tasksProvider.future);
            } catch (_) {}
          }
          final tasksById = role.isTechnicianLevel
              ? indexTasksById(ref.read(taskItemsProvider).valueOrNull)
              : const <int, TaskItem>{};
          final knownBranches = ref.exists(branchesProvider)
              ? [
                  for (final b in ref.read(branchesProvider).valueOrNull ??
                      const <Never>[])
                    b.name,
                ]
              : const <String>[];
          ref.invalidate(unreadNotificationsCountProvider);
          ref.invalidate(notificationsControllerProvider);
          final visibleUnseen = [
            for (final entry in unseen)
              if (isNotificationVisibleToUser(
                entry,
                user: currentUser,
                role: role,
                tasksById: tasksById,
                knownBranches: knownBranches,
              ))
                entry,
          ];
          // Show every new notification (oldest-to-newest so newest is on top).
          for (final entry in visibleUnseen.reversed) {
            _presentNotificationEntry(entry);
          }
        }
      }
    } catch (_) {
      // Transient polling errors are ignored silently.
    }

    // Also watch incoming announcements so every notification type pops up.
    try {
      final inbox = await ref
          .read(evergreenRepositoryProvider)
          .api
          .get<dynamic>('announcements/inbox');
      if (!mounted || !ref.read(pushNotificationsEnabledProvider)) return;
      final body = inbox.fold((_) => null, (d) => d);
      final list = body is Map && body['announcements'] is List
          ? (body['announcements'] as List)
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList()
          : const <Map<String, dynamic>>[];
      String annKey(Map<String, dynamic> m) =>
          '${m['id'] ?? m['announcement_id'] ?? '${m['title']}|${m['created_at']}'}';

      if (!_announcementsBaselineLoaded) {
        _seenAnnouncementIds.addAll(list.map(annKey));
        _announcementsBaselineLoaded = true;
      } else {
        final fresh = list
            .where((m) => !_seenAnnouncementIds.contains(annKey(m)))
            .toList();
        for (final m in fresh.reversed) {
          _seenAnnouncementIds.add(annKey(m));
          final title = '${m['title'] ?? 'New Announcement'}'.trim();
          final msg = '${m['message'] ?? m['body'] ?? ''}'.trim();
          void openAnnouncements() => _router?.push(Routes.announcements);
          final resolvedTitle = title.isEmpty ? 'New Announcement' : title;
          if (_wasRecentlyShown(resolvedTitle, msg)) continue;
          _recordShown(resolvedTitle, msg);
          showNotificationPopup(
            title: resolvedTitle,
            body: msg,
            onTap: openAnnouncements,
          );
          if (kIsWeb) {
            showBrowserNotification(
              resolvedTitle,
              body: msg,
              onClick: openAnnouncements,
            );
          }
        }
        if (fresh.isNotEmpty) {
          ref.invalidate(announcementControllerProvider);
          ref.invalidate(announcementUnreadCountProvider);
        }
      }
    } catch (_) {
      // Transient polling errors are ignored silently.
    } finally {
      _checkingNotifications = false;
      if (_pendingCatchupMuted &&
          mounted &&
          ref.read(pushNotificationsEnabledProvider)) {
        _pendingCatchupMuted = false;
        unawaited(_checkForNewNotifications(catchUpMuted: true));
      }
    }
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
    ref.invalidate(tasksProvider);
    router.push('${Routes.taskDetails}/$id');
  }

  @override
  void dispose() {
    if (identical(PushService.foregroundFilter, _isForegroundPushAllowed)) {
      PushService.foregroundFilter = null;
    }
    _tapSub?.cancel();
    _notificationWatcher?.stop();
    _foregroundSub?.cancel();
    _pollTimer?.cancel();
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
    final currentUser = ref.watch(currentUserProvider);
    final currentUserId = currentUser?.id;
    final isActiveUser = currentUser?.isActive ?? true;
    final activeNotificationAuth = isAuth && isActiveUser;
    final pushEnabled = ref.watch(pushNotificationsEnabledProvider);
    // Rebuild when catch-up is requested after push is re-enabled.
    ref.watch(pushCatchupEpochProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (isAuth && currentUser != null && !currentUser.isActive) {
        dismissNotificationPopup();
        if (ref.read(pushNotificationsEnabledProvider)) {
          ref.read(pushNotificationsEnabledProvider.notifier).state = false;
        }
        if (_deactivatedPushUserId != currentUser.id) {
          _deactivatedPushUserId = currentUser.id;
          unawaited(ref.read(pushServiceProvider).unregisterForUser());
        }
      } else {
        _deactivatedPushUserId = null;
      }
      _syncNotificationWatcher(
        isAuth: activeNotificationAuth,
        pushEnabled: pushEnabled,
        userId: currentUserId,
      );
    });
    if (isAuth && !_notificationsWarmed) {
      _notificationsWarmed = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (isActiveUser) {
          // Fire-and-forget: primes the backend and caches the first page.
          ref.read(notificationsControllerProvider.future).ignore();
          ref.read(unreadNotificationsCountProvider.future).ignore();
        }
        // Prime only the dashboard data needed by the signed-in role.
        final role = currentUser?.role ?? UserRole.client;
        ref.read(taskCountsProvider.future).ignore();
        if (Permissions.canViewOrgOverview(role)) {
          ref.read(dashboardAnalyticsProvider.future).ignore();
          ref.read(companiesProvider.future).ignore();
          ref.read(analyticsHistoryProvider.future).ignore();
        } else if (role == UserRole.seniorTechnician) {
          ref.read(analyticsHistoryProvider.future).ignore();
        }
      });
    }
    if (!isAuth) {
      _notificationsWarmed = false;
      _deactivatedPushUserId = null;
    }

    // Website only: keep the notification list live while the site is open.
    if (kIsWeb) {
      if (activeNotificationAuth) {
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
        builder: (context, child) => NotificationPopupHost(
          child: WebSuccessToastHost(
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
      ),
    );
  }
}
