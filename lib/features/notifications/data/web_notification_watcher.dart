import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/data/evergreen_repository.dart' show tasksProvider;
import '../../../core/push/notification_permission.dart';
import '../../../core/push/push_service.dart';
import '../../../shared/providers/auth_state_provider.dart';
import '../../../shared/widgets/notification_popup_host.dart';
import '../../auth/domain/models/user_model.dart';
import '../../branches/data/branch_provider.dart';
import '../../tasks/data/task_provider.dart';
import '../../tasks/domain/models/task_item.dart';
import 'notifications_provider.dart';

/// Keeps the website's notification list live while the site is open.
///
/// A new notification always refreshes the list and unread badge. The browser
/// / in-app popup is shown only when Push Notifications is switched on in
/// Settings (and the browser still allows it). Turning push off silences
/// popups; turning it back on delivers every unread alert that arrived while
/// muted.
class WebNotificationWatcher {
  /// [popupEnabled] and [showPopup] default to the real browser behaviour and
  /// are only replaced in tests.
  WebNotificationWatcher(
    this._ref, {
    Future<bool> Function()? popupEnabled,
    void Function(String title, String body, String tag, int? taskId)?
        showPopup,
  })  : _popupEnabledOverride = popupEnabled,
        _showPopupOverride = showPopup;

  final WidgetRef _ref;
  final Future<bool> Function()? _popupEnabledOverride;
  final void Function(String title, String body, String tag, int? taskId)?
      _showPopupOverride;

  static const _pollInterval = Duration(seconds: 20);
  static const _maxPopupsPerCheck = 3;
  static const _maxCatchupPopups = 8;

  Timer? _timer;
  StreamSubscription<void>? _pushSub;
  bool _checking = false;
  bool _primed = false;
  int _lastUnread = 0;
  int _handledCatchupEpoch = 0;
  final Set<int> _seen = {};

  bool get isRunning => _timer != null;

  bool get _isInactiveUser {
    final user = _ref.read(currentUserProvider);
    return user != null && !user.isActive;
  }

  void start() {
    if (isRunning || _isInactiveUser) return;
    _timer = Timer.periodic(_pollInterval, (_) => checkNow());
    // A push that arrives while the site is open is picked up straight away.
    _pushSub = PushService.webForegroundMessages
        .listen((_) => checkNow(force: true));
    unawaited(checkNow(force: true));
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _pushSub?.cancel();
    _pushSub = null;
    _primed = false;
    _lastUnread = 0;
    _handledCatchupEpoch = 0;
    _seen.clear();
  }

  Future<void> checkNow({bool force = false}) async {
    if (_checking) return;
    if (_isInactiveUser) {
      stop();
      return;
    }
    _checking = true;
    try {
      final catchupEpoch = _ref.read(pushCatchupEpochProvider);
      final catchUpMuted = catchupEpoch != _handledCatchupEpoch;
      if (catchUpMuted) {
        _handledCatchupEpoch = catchupEpoch;
        // Re-enable must not treat muted-window rows as an inert baseline.
        force = true;
      }

      final repo = _ref.read(notificationsRepositoryProvider);
      final unread = await repo.getUnreadCount();
      final changed = unread > _lastUnread;
      _lastUnread = unread;
      if (_primed && !changed && !force && !catchUpMuted) return;

      final (items, _, _) = await repo.getPage(1);
      final currentUser = _ref.read(currentUserProvider);
      final role = _ref.read(currentUserRoleProvider);
      final hasUnseenUnreadTaskNotification = _primed &&
          role.isTechnicianLevel &&
          items.any(
            (e) =>
                !e.notification.isRead &&
                !_seen.contains(e.notification.id) &&
                e.notification.taskId != null,
          );
      List<TaskItem>? refreshedTasks;
      if (hasUnseenUnreadTaskNotification) {
        try {
          _ref.invalidate(tasksProvider);
          final raw = await _ref.read(tasksProvider.future);
          refreshedTasks = raw.map(TaskItem.fromService).toList();
        } catch (_) {}
      }
      final tasksById = role.isTechnicianLevel
          ? indexTasksById(
              refreshedTasks ?? _ref.read(taskItemsProvider).valueOrNull,
            )
          : const <int, TaskItem>{};
      final knownBranches = _ref.exists(branchesProvider)
          ? [
              for (final b in _ref.read(branchesProvider).valueOrNull ??
                  const <Never>[])
                b.name,
            ]
          : const <String>[];
      final fresh = items
          .where(
            (e) =>
                !e.notification.isRead &&
                !_seen.contains(e.notification.id) &&
                isNotificationVisibleToUser(
                  e,
                  user: currentUser,
                  role: role,
                  tasksById: tasksById,
                  knownBranches: knownBranches,
                ),
          )
          .toList();

      if (!_primed) {
        // First look: everything already there is old news, not a popup —
        // unless we just turned push back on (catch-up).
        _seen.addAll(items.map((e) => e.notification.id));
        _primed = true;
        if (catchUpMuted) {
          await _deliverMutedCatchup(items);
        } else if (await _popupAllowed()) {
          // Keep muted_at while push is off so re-enable can replay the window.
          await clearPushMutedAt(_ref.read(currentUserProvider));
        }
        return;
      }

      _seen.addAll(items.map((e) => e.notification.id));

      if (catchUpMuted) {
        await _deliverMutedCatchup(items);
        return;
      }

      if (fresh.isEmpty) return;

      _ref.invalidate(unreadNotificationsCountProvider);
      _ref.invalidate(notificationsControllerProvider);

      if (!await _popupAllowed()) return;
      // Oldest first, and never a wall of popups after a long gap.
      final toShow = fresh.reversed.toList();
      for (final entry in toShow.take(_maxPopupsPerCheck)) {
        await _present(entry);
      }
    } catch (_) {
      // Polling is best-effort; the next tick tries again.
    } finally {
      _checking = false;
    }
  }

  Future<void> _deliverMutedCatchup(List<NotificationEntry> items) async {
    // Do not clear muted_at until popups are allowed — otherwise a refresh
    // while push is still off (or permission pending) would wipe catch-up.
    if (!await _popupAllowed()) return;
    final user = _ref.read(currentUserProvider);
    final mutedAtMs = await readPushMutedAtMs(user);

    // No mute window recorded → nothing to catch up (e.g. first-time enable).
    if (mutedAtMs == null) return;
    await clearPushMutedAt(user);
    final catchup = items.where((e) {
      final n = e.notification;
      if (n.isRead) return false;
      final created = n.createdAt?.millisecondsSinceEpoch;
      if (created == null) return true;
      return created >= mutedAtMs;
    }).toList();
    if (catchup.isEmpty) return;

    _ref.invalidate(unreadNotificationsCountProvider);
    _ref.invalidate(notificationsControllerProvider);

    final toShow = catchup.reversed.take(_maxCatchupPopups).toList();
    for (final entry in toShow) {
      await _present(entry);
      await Future<void>.delayed(const Duration(milliseconds: 700));
    }
  }

  Future<void> _present(NotificationEntry entry) async {
    final n = entry.notification;
    final title = n.title.isEmpty ? 'EverGreen' : n.title;
    final tag = popupTag(n.title, n.description);
    final override = _showPopupOverride;
    if (override != null) {
      override(title, n.description, tag, n.taskId);
      return;
    }
    // In-app popup plays the chime; browser notification covers OS tray.
    showNotificationPopup(
      title: title,
      body: n.description,
      onTap: () => PushService.openTask(n.taskId),
    );
    showBrowserNotification(
      title,
      body: n.description,
      onClick: () => PushService.openTask(n.taskId),
    );
  }

  /// Same tag the service worker uses, so a popup is never shown twice.
  static String popupTag(String title, String description) =>
      'eg:$title|$description';

  Future<bool> _popupAllowed() async {
    if (_isInactiveUser) return false;
    final override = _popupEnabledOverride;
    if (override != null) return override();
    if (!browserNotificationsSupported ||
        browserNotificationPermission() != 'granted') {
      return false;
    }
    final user = _ref.read(currentUserProvider);
    final userId = user?.id.trim();
    if (user == null || !user.isActive || userId == null || userId.isEmpty) {
      return false;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool('push_notifications_enabled_web_$userId') != false;
    } catch (_) {
      return true;
    }
  }
}
