import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/data/evergreen_repository.dart';
import '../../core/push/notification_permission.dart';
import '../../core/push/push_service.dart';
import '../../core/storage/token_storage.dart';
import '../../features/admin/data/admin_provider.dart';
import '../../features/auth/domain/models/user_model.dart';
import '../../features/audit/data/audit_log_provider.dart';
import '../../features/branches/data/branch_provider.dart';
import '../../features/auth/data/repositories/auth_repository_impl.dart';
import '../../features/dashboard/data/dashboard_repository.dart';
import '../../features/enquiries/data/enquiries_repository.dart';
import '../../features/messaging/data/messaging_repository.dart';
import '../../features/notifications/data/notifications_provider.dart';
import '../../features/pm/data/pm_provider.dart';
import '../../features/profile/data/auth_profile_provider.dart';
import '../../features/profile/data/my_companies_provider.dart';
import '../../features/users/data/user_provider.dart' show usersListProvider;
import '../../shared/widgets/notification_popup_host.dart';

/// Tracks whether the app has finished checking persisted session on startup.
enum AuthStatus { unknown, authenticated, unauthenticated }

class AuthState {
  final AuthStatus status;
  final bool isLoading;
  final User? user;
  final String? errorMessage;

  const AuthState({
    this.status = AuthStatus.unknown,
    this.isLoading = false,
    this.user,
    this.errorMessage,
  });

  bool get isAuthenticated => status == AuthStatus.authenticated;

  AuthState copyWith({
    AuthStatus? status,
    bool? isLoading,
    User? user,
    String? errorMessage,
  }) {
    return AuthState(
      status: status ?? this.status,
      isLoading: isLoading ?? this.isLoading,
      user: user ?? this.user,
      errorMessage: errorMessage,
    );
  }
}

class AuthStateNotifier extends StateNotifier<AuthState> {
  final Ref _ref;
  StreamSubscription<void>? _expirySub;
  final Set<Timer> _pendingTimers = <Timer>{};
  bool _disposed = false;

  Future<T?> _readWithTimeout<T>(Future<T?> future) {
    final completer = Completer<T?>();
    late final Timer timer;
    timer = Timer(const Duration(milliseconds: 100), () {
      _pendingTimers.remove(timer);
      if (!completer.isCompleted) completer.complete(null);
    });
    _pendingTimers.add(timer);
    future.then((value) {
      timer.cancel();
      _pendingTimers.remove(timer);
      if (!completer.isCompleted) completer.complete(value);
    }, onError: (_) {
      timer.cancel();
      _pendingTimers.remove(timer);
      if (!completer.isCompleted) completer.complete(null);
    });
    return completer.future;
  }

  AuthStateNotifier(this._ref) : super(const AuthState()) {
    _expirySub = _ref.read(tokenStorageProvider).sessionExpired.listen((_) {
      if (state.isAuthenticated) {
        setUnauthenticated('Session expired. Please sign in again.');
      }
    });
    _restoreSession();
  }

  /// A stored token is only trusted once a user can be resolved for it
  /// (from `auth/me` or the cached session); otherwise the user signs in again.
  Future<void> _restoreSession() async {
    try {
      final repo = _ref.read(authRepositoryProvider);
      if (!await repo.isAuthenticated()) {
        state = const AuthState(status: AuthStatus.unauthenticated);
        return;
      }
      // Unblock the UI immediately from the cached session user (if any) so
      // the Dashboard can start rendering while `auth/me` refreshes in the
      // background. This avoids waiting on a slow/cold backend before any
      // screen can paint.
      final storage = _ref.read(tokenStorageProvider);
      final cachedJson = await _readWithTimeout(storage.getSessionUser());
      if (_disposed) return;
      User? cachedUser;
      if (cachedJson != null) {
        try {
          cachedUser = User.fromJson(cachedJson);
        } catch (_) {
          cachedUser = null;
        }
      }
      if (cachedUser != null) {
        state = AuthState(
          status: AuthStatus.authenticated,
          isLoading: false,
          user: cachedUser,
        );
        unawaited(_registerPushIfEnabled());
      }
      // Refresh the user from the backend (validates the token).
      final result = await repo.getCurrentUser();
      await result.fold(
        (_) async {
          if (cachedUser == null) {
            await repo.logout();
            state = const AuthState(status: AuthStatus.unauthenticated);
          }
          // Otherwise keep the cached session; a transient backend failure
          // must not log the user out.
        },
        (user) async => setAuthenticated(user),
      );
    } catch (_) {
      if (_disposed) return;
      final cached = await _readWithTimeout(
        _ref.read(tokenStorageProvider).getSessionUser(),
      );
      if (_disposed) return;
      if (cached != null) {
        try {
          state = AuthState(
            status: AuthStatus.authenticated,
            isLoading: false,
            user: User.fromJson(cached),
          );
          unawaited(_registerPushIfEnabled());
          return;
        } catch (_) {}
      }
      state = const AuthState(status: AuthStatus.unauthenticated);
    }
  }

  void setLoading(bool isLoading) {
    state = state.copyWith(isLoading: isLoading, errorMessage: null);
  }

  /// Drops cached reads that were scoped to the previous session. Those
  /// providers keep their value for a while after their last listener leaves;
  /// without this a technician signing in right after an admin would briefly
  /// see the admin's companies/AMC renewals.
  void _clearSessionScopedCaches() {
    final container = _ref.container;
    container.invalidate(companiesProvider);
    container.invalidate(tasksProvider);
    container.invalidate(deletedTasksProvider);
    container.invalidate(equipmentsProvider);
    container.invalidate(techniciansProvider);
    container.invalidate(usersListProvider);
    container.invalidate(dashboardUsersProvider);
    container.invalidate(taskCountsProvider);
    container.invalidate(pmProvider);
    container.invalidate(myCompaniesProvider);
    container.invalidate(authProfileProvider);
    container.invalidate(enquiriesListProvider);
    container.invalidate(notificationsControllerProvider);
    container.invalidate(unreadNotificationsCountProvider);
    container.invalidate(messagingControllerProvider);
    container.invalidate(auditLogProvider);
    container.invalidate(branchesProvider);
    container.invalidate(activeBranchesProvider);
    container.invalidate(myPermissionsProvider); // Clear permission cache
  }

  void setAuthenticated(User user) {
    // Only drop session-scoped caches when replacing an existing user session
    // (or when active status changes), avoiding cold-start invalidations.
    if (state.user != null &&
        (state.user?.id != user.id || state.user?.isActive != user.isActive)) {
      _clearSessionScopedCaches();
    }
    state = AuthState(
      status: AuthStatus.authenticated,
      isLoading: false,
      user: user,
    );
    // Push notifications default ON for active users unless turned off in Settings.
    unawaited(_registerPushIfEnabled());
  }

  Future<void> _registerPushIfEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final user = state.user;
      final key = pushPrefKeyForUser(user);
      if (user != null && !user.isActive) {
        if (key != null) await prefs.setBool(key, false);
        _ref.read(pushNotificationsEnabledProvider.notifier).state = false;
        dismissNotificationPopup();
        unawaited(_ref.read(pushServiceProvider).unregisterForUser());
        return;
      }
      final saved = key != null ? prefs.getBool(key) : null;
      var enabled = key != null && (saved ?? true);
      if (kIsWeb &&
          enabled &&
          browserNotificationsSupported &&
          browserNotificationPermission() == 'denied') {
        enabled = false;
        await prefs.setBool(key, false);
      }
      _ref.read(pushNotificationsEnabledProvider.notifier).state = enabled;
      if (!enabled) return;
      if (!kIsWeb || browserNotificationPermission() == 'granted') {
        await _ref.read(pushServiceProvider).registerForUser();
      }
    } catch (_) {
      // Non-critical; user can retry from Settings.
    }
  }

  void setUnauthenticated([String? errorMessage]) {
    final hadSession = state.isAuthenticated || state.user != null;
    state = AuthState(
      status: AuthStatus.unauthenticated,
      isLoading: false,
      errorMessage: errorMessage,
    );
    _ref.read(pushNotificationsEnabledProvider.notifier).state = false;
    dismissNotificationPopup();
    if (hadSession) {
      _clearSessionScopedCaches();
    }
  }

  void updateUser(User user) {
    final activeChanged = state.user?.isActive != user.isActive;
    state = state.copyWith(user: user);
    unawaited(_ref.read(tokenStorageProvider).saveSessionUser(user.toJson()));
    if (activeChanged) {
      _clearSessionScopedCaches();
    }
    if (!user.isActive) {
      unawaited(_registerPushIfEnabled());
    }
  }

  void logout() {
    state = const AuthState(status: AuthStatus.unauthenticated);
    _ref.read(pushNotificationsEnabledProvider.notifier).state = false;
    dismissNotificationPopup();
    _clearSessionScopedCaches();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final timer in _pendingTimers) {
      timer.cancel();
    }
    _pendingTimers.clear();
    _expirySub?.cancel();
    super.dispose();
  }
}

final authStateProvider =
    StateNotifierProvider<AuthStateNotifier, AuthState>((ref) {
  return AuthStateNotifier(ref);
});

// Convenient providers for accessing auth state
final isAuthenticatedProvider = Provider<bool>((ref) {
  return ref.watch(authStateProvider).isAuthenticated;
});

final currentUserProvider = Provider<User?>((ref) {
  return ref.watch(authStateProvider).user;
});

/// The role of the signed-in user. Falls back to the least-privileged role
/// while no user is loaded.
final currentUserRoleProvider = Provider<UserRole>((ref) {
  return ref.watch(authStateProvider).user?.role ?? UserRole.client;
});
