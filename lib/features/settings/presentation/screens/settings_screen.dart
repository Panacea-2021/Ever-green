import 'dart:async';
import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart' show Either;
import 'package:go_router/go_router.dart';
import 'package:printing/printing.dart';

import '../../../../core/auth/permissions.dart';
import '../../../../core/data/evergreen_repository.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/models/backend_models.dart';
import '../../../../core/push/push_service.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/scaffold_with_bottom_nav.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/providers/auth_state_provider.dart';
import '../../../../shared/widgets/notification_popup_host.dart';
import '../../data/notification_permission.dart';
import '../../../auth/domain/models/user_model.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../users/data/users_repository.dart';
import '../../data/settings_preferences.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen>
    with WidgetsBindingObserver {
  static const Color _green = Color(0xFF106220);
  static const Color _green2 = Color(0xFF0D5119);

  /// Mirrors the user's push setting (ON by default for active users).
  bool _pushNotifications = true;
  bool _pushBusy = false;
  String? _loadedWebPushKey;
  int _pushPrefEpoch = 0;

  String? _webPushPrefKey(User? user) => pushPrefKeyForUser(user);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadPushPreference();
  }

  void _syncPushProvider(bool enabled) {
    ref.read(pushNotificationsEnabledProvider.notifier).state = enabled;
  }

  Future<void> _loadPushPreference({User? userOverride}) async {
    final epoch = ++_pushPrefEpoch;
    final prefs = await SharedPreferences.getInstance();
    final user = userOverride ?? ref.read(currentUserProvider);
    if (user != null && !user.isActive) {
      await _savePushPref(prefs, false);
      _syncPushProvider(false);
      dismissNotificationPopup();
      if (mounted && epoch == _pushPrefEpoch) {
        setState(() => _pushNotifications = false);
      }
      unawaited(
        ref.read(pushServiceProvider).unregisterForUser().timeout(
              const Duration(seconds: 5),
              onTimeout: () {},
            ),
      );
      return;
    }
    if (kIsWeb) {
      final key = _webPushPrefKey(user);
      _loadedWebPushKey = key;
      // Default ON unless this specific user explicitly turned push off on web.
      final saved = key != null ? (prefs.getBool(key) ?? true) : false;
      if (!saved) {
        _syncPushProvider(false);
        if (mounted && epoch == _pushPrefEpoch) {
          setState(() => _pushNotifications = false);
        }
        return;
      }
      final permission = browserNotificationPermission();
      final explicitlyDenied =
          browserNotificationsSupported && permission == 'denied';
      final enabled = !explicitlyDenied;
      _syncPushProvider(enabled);
      if (mounted && epoch == _pushPrefEpoch) {
        setState(() => _pushNotifications = enabled);
      }
      if (explicitlyDenied) {
        await _savePushPref(prefs, false);
      } else if (browserNotificationsSupported && permission == 'granted') {
        unawaited(ref.read(pushServiceProvider).registerForUser());
      }
      return;
    }
    // Default ON unless the user explicitly turned push off in Settings.
    final saved = prefs.getBool('push_notifications_enabled') ?? true;
    if (!saved) {
      _syncPushProvider(false);
      if (mounted && epoch == _pushPrefEpoch) {
        setState(() => _pushNotifications = false);
      }
      return;
    }
    _syncPushProvider(true);
    if (mounted && epoch == _pushPrefEpoch) {
      setState(() => _pushNotifications = true);
    }
    if (prefs.containsKey('push_notifications_enabled')) {
      // Preference was explicitly saved on — mirror OS permission; if revoked,
      // turn preference off.
      await _refreshPushStatus(epoch: epoch);
      if (!mounted || epoch != _pushPrefEpoch) return;
      _syncPushProvider(_pushNotifications);
      if (!_pushNotifications) {
        await prefs.setBool('push_notifications_enabled', false);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// The permission can change in system settings while the app is paused.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || kIsWeb) return;
    // Only re-check OS permission when the user has already opted in.
    unawaited(_reloadIfOptedIn());
  }

  Future<void> _reloadIfOptedIn() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('push_notifications_enabled') != true) return;
    await _refreshPushStatus();
    if (mounted && !_pushNotifications) {
      await prefs.setBool('push_notifications_enabled', false);
    }
  }

  Future<void> _refreshPushStatus({int? epoch}) async {
    bool enabled;
    try {
      final settings =
          await FirebaseMessaging.instance.getNotificationSettings();
      enabled =
          settings.authorizationStatus == AuthorizationStatus.authorized ||
              settings.authorizationStatus == AuthorizationStatus.provisional;
    } catch (_) {
      return;
    }
    if (!mounted) return;
    if (epoch != null && epoch != _pushPrefEpoch) return;
    setState(() => _pushNotifications = enabled);
  }

  /// Turning on asks for the permission and registers this device's token
  /// with the backend; the OS only lets the user revoke it in system settings.
  Future<void> _savePushPref(SharedPreferences prefs, bool value) async {
    if (kIsWeb) {
      final key = _webPushPrefKey(ref.read(currentUserProvider));
      if (key != null) {
        await prefs.setBool(key, value);
        _loadedWebPushKey = key;
      }
      return;
    }
    await prefs.setBool('push_notifications_enabled', value);
  }

  /// Turning on asks for permission, shows a live notification popup, and
  /// registers this device's token when configured.
  /// Turning off persists disabled state immediately, dismisses popups, and
  /// unregisters the device token.
  Future<void> _setPushNotifications(bool value) async {
    // Prevent rapid taps from racing and leaving inconsistent state.
    if (_pushBusy) return;
    _pushBusy = true;
    final epoch = ++_pushPrefEpoch;
    try {
      final prefs = await SharedPreferences.getInstance();
      final push = ref.read(pushServiceProvider);
      if (!value) {
        await _savePushPref(prefs, false);
        // Remember when mute began so turning push back on can deliver every
        // notification that arrived while alerts were off.
        await markPushMutedNow(ref.read(currentUserProvider));
        _syncPushProvider(false);
        dismissNotificationPopup();
        if (!mounted || epoch != _pushPrefEpoch) return;
        setState(() => _pushNotifications = false);
        // Unregister in the background with a bounded timeout so disabling
        // never freezes the switch if FCM token deletion/network is slow.
        unawaited(
          push.unregisterForUser().timeout(
                const Duration(seconds: 5),
                onTimeout: () {},
              ),
        );
        _toast(
          kIsWeb
              ? 'Push notifications turned off for this browser'
              : 'Push notifications turned off for this phone',
        );
        return;
      }

      final currentUser = ref.read(currentUserProvider);
      if (currentUser != null && !currentUser.isActive) {
        await _savePushPref(prefs, false);
        _syncPushProvider(false);
        dismissNotificationPopup();
        if (!mounted || epoch != _pushPrefEpoch) return;
        setState(() => _pushNotifications = false);
        unawaited(
          push.unregisterForUser().timeout(
                const Duration(seconds: 5),
                onTimeout: () {},
              ),
        );
        _toast(
          'Notifications are disabled for inactive accounts.',
          error: true,
        );
        return;
      }

      // Web: only act on explicit user tap; never auto-request on load.
      // Request browser notification permission and persist only on success.
      if (kIsWeb) {
        if (!browserNotificationsSupported) {
          await _savePushPref(prefs, false);
          _syncPushProvider(false);
          if (!mounted || epoch != _pushPrefEpoch) return;
          setState(() => _pushNotifications = false);
          _toast(
            'Push notifications are not supported in this browser.',
            error: true,
          );
          return;
        }

        final permission = await requestBrowserNotificationPermission();
        if (!mounted || epoch != _pushPrefEpoch) return;
        if (permission == 'granted') {
          await _savePushPref(prefs, true);
          // Bump catch-up epoch BEFORE enabling the watcher provider so the
          // very first check runs in catch-up mode instead of clearing muted_at.
          _requestMutedCatchup();
          _syncPushProvider(true);
          if (!mounted || epoch != _pushPrefEpoch) return;
          setState(() => _pushNotifications = true);
          // Register web FCM token if Firebase Web + VAPID key are configured.
          unawaited(push.registerForUser());
          showBrowserNotification(
            'EverGreen Notifications Enabled',
            body: 'You will now receive live ticket and service alerts.',
            onClick: () {
              if (mounted) context.push(Routes.notifications);
            },
          );
          showNotificationPopup(
            title: 'Push Notifications Enabled',
            body: 'You will now receive live ticket and service alerts.',
            onTap: () {
              if (mounted) context.push(Routes.notifications);
            },
          );
          _toast('Push notifications turned on');
          return;
        }

        await _savePushPref(prefs, false);
        _syncPushProvider(false);
        setState(() => _pushNotifications = false);
        if (permission == 'denied') {
          _showPermissionBlockedDialog();
        } else {
          _toast(
            'Push notifications were not enabled.',
            error: true,
          );
        }
        return;
      }

      final registered = await push.registerForUser();
      if (!mounted || epoch != _pushPrefEpoch) return;
      if (!registered) {
        await _savePushPref(prefs, false);
        _syncPushProvider(false);
        setState(() => _pushNotifications = false);
        _toast(
          'Allow notifications for EverGreen in your phone\'s Settings',
          error: true,
        );
        return;
      }
      await _savePushPref(prefs, true);
      // Bump catch-up epoch BEFORE enabling the watcher provider so the
      // very first check runs in catch-up mode instead of clearing muted_at.
      _requestMutedCatchup();
      _syncPushProvider(true);
      setState(() => _pushNotifications = true);
      showNotificationPopup(
        title: 'Push Notifications Enabled',
        body: 'You will now receive live ticket and service alerts.',
        onTap: () {
          if (mounted) context.push(Routes.notifications);
        },
      );
      _toast('Push notifications turned on');
    } finally {
      _pushBusy = false;
    }
  }

  /// Ask the live notification watchers to surface every unread alert that
  /// arrived while push was off (web + mobile).
  void _requestMutedCatchup() {
    ref.read(pushCatchupEpochProvider.notifier).state++;
  }

  void _showPermissionBlockedDialog() {
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Notifications Blocked',
          style: TextStyle(
            fontFamily: 'Montserrat',
            fontWeight: FontWeight.w700,
          ),
        ),
        content: const Text(
          'Notification permission is currently blocked for this site in your browser.\n\n'
          'To see notification popups, click the site settings icon in your browser address bar, set Notifications to "Allow", and toggle Push Notifications on again.',
          style: TextStyle(fontFamily: 'Montserrat', fontSize: 13.5, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text(
              'OK',
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontWeight: FontWeight.w600,
                color: _green,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(currentUserRoleProvider);
    final currentUser = ref.watch(currentUserProvider);
    if (kIsWeb) {
      final expectedKey = _webPushPrefKey(currentUser);
      if (expectedKey != _loadedWebPushKey) {
        _loadedWebPushKey = expectedKey;
        unawaited(_loadPushPreference(userOverride: currentUser));
      }
    }
    final prefs = ref.watch(settingsPreferencesProvider);
    final l10n = AppLocalizations.of(context);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: Stack(
          children: [
            // Same decorative background as the Home page: faint patterned
            // image at 30% opacity over white.
            Positioned.fill(
              child: Opacity(
                opacity: 0.3,
                child: Image.asset(
                  'assets/images/home_bg.webp',
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(color: Colors.white),
                ),
              ),
            ),
            Column(
              children: [
                if (!kIsWeb) _header(),
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      16,
                      16,
                      ScaffoldWithBottomNav.bottomInset(context) + 28,
                    ),
                    child: _body(role, prefs),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Header
  // ---------------------------------------------------------------------------
  Widget _header() {
    final canPop = context.canPop();
    return Padding(
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 14,
        left: 8,
        right: 8,
        bottom: 12,
      ),
      child: Row(
        children: [
          if (canPop)
            IconButton(
              onPressed: () => context.pop(),
              icon: const Icon(Icons.arrow_back, color: Color(0xFF1C2B20)),
              tooltip: 'Back',
            )
          else
            const SizedBox(width: 48),
          Expanded(
            child: Text(
              AppLocalizations.of(context)?.settings ?? 'Settings',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF1C2B20),
              ),
            ),
          ),
          // Balance the back button so the title stays centered.
          const SizedBox(width: 48),
        ],
      ),
    );
  }

  Widget _body(UserRole role, SettingsPreferences prefs) {
    final canAnalytics = Permissions.canViewAnalytics(role);
    if (kIsWeb) return _webBody(role, prefs, canAnalytics);
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionLabel(l10n?.preferences ?? 'Preferences'),
        _preferencesCard(prefs),
        const SizedBox(height: 22),
        _sectionLabel(l10n?.account ?? 'Account'),
        _accountCard(role),
        if (canAnalytics) ...[
          const SizedBox(height: 22),
          _sectionLabel(l10n?.reports ?? 'Reports'),
          _reportsCard(),
        ],
        const SizedBox(height: 22),
        _sectionLabel(l10n?.support ?? 'Support'),
        _supportCard(),
        const SizedBox(height: 22),
        _logoutButton(),
        const SizedBox(height: 18),
        const Center(child: _VersionText()),
      ],
    );
  }

  Widget _webBody(UserRole role, SettingsPreferences prefs, bool canAnalytics) {
    final l10n = AppLocalizations.of(context);
    final preferences = _webSection(
      l10n?.preferences ?? 'Preferences',
      Icons.tune_rounded,
      const Color(0xFF106220),
      _preferencesCard(prefs),
    );
    final account = _webSection(
      l10n?.account ?? 'Account',
      Icons.manage_accounts_outlined,
      const Color(0xFF2563EB),
      _accountCard(role),
    );
    final reports = canAnalytics
        ? _webSection(
            l10n?.reports ?? 'Reports',
            Icons.insert_chart_outlined_rounded,
            const Color(0xFF7C3AED),
            _reportsCard(),
          )
        : null;
    final support = _webSection(
      l10n?.support ?? 'Support',
      Icons.support_agent_rounded,
      const Color(0xFFD97706),
      _supportCard(),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: LayoutBuilder(
        builder: (context, c) {
          final twoCol = c.maxWidth >= 720;
          final grid = twoCol
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        children: [
                          preferences,
                          if (reports != null) ...[
                            const SizedBox(height: 26),
                            reports,
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 26),
                    Expanded(
                      child: Column(
                        children: [
                          account,
                          const SizedBox(height: 26),
                          support,
                        ],
                      ),
                    ),
                  ],
                )
              : Column(
                  children: [
                    preferences,
                    const SizedBox(height: 22),
                    account,
                    if (reports != null) ...[
                      const SizedBox(height: 22),
                      reports,
                    ],
                    const SizedBox(height: 22),
                    support,
                  ],
                );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              grid,
              const SizedBox(height: 28),
              Container(
                padding: const EdgeInsets.fromLTRB(20, 14, 14, 14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F8F4),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFDCEBDF)),
                ),
                child: Row(
                  children: [
                    const Expanded(child: _VersionText()),
                    SizedBox(width: 240, child: _logoutButton()),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _webSection(String label, IconData icon, Color color, Widget body) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE3ECE5)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  color.withValues(alpha: 0.10),
                  color.withValues(alpha: 0.02),
                ],
              ),
              border: Border(
                bottom: BorderSide(color: color.withValues(alpha: 0.12)),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [color, Color.lerp(color, Colors.black, 0.25)!],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: color.withValues(alpha: 0.30),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Icon(icon, size: 20, color: Colors.white),
                ),
                const SizedBox(width: 14),
                Text(
                  label,
                  style: const TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1C2B20),
                  ),
                ),
              ],
            ),
          ),
          body,
        ],
      ),
    );
  }

  Widget _preferencesCard(SettingsPreferences prefs) {
    final l10n = AppLocalizations.of(context);
    return _card([
      _switchTile(
        Icons.notifications_outlined,
        l10n?.pushNotifications ?? 'Push Notifications',
        _pushNotifications,
        _setPushNotifications,
        switchKey: const ValueKey('push-notifications-switch'),
      ),
      _divider(),
      _navTile(
        Icons.language_outlined,
        l10n?.language ?? 'Language',
        trailing: prefs.language,
        onTap: _showLanguagePicker,
      ),
    ]);
  }

  Widget _accountCard(UserRole role) {
    final l10n = AppLocalizations.of(context);
    return _card([
      _navTile(
        Icons.lock_outline,
        l10n?.changePassword ?? 'Change Password',
        onTap: _showChangePassword,
      ),
      if (Permissions.canManageUsers(role)) ...[
        _divider(),
        _navTile(
          Icons.admin_panel_settings_outlined,
          l10n?.manageRoles ?? 'Manage Roles & Permissions',
          onTap: () => context.push(Routes.usersList),
        ),
      ],
    ]);
  }

  Widget _reportsCard() {
    final l10n = AppLocalizations.of(context);
    return _card([
      _navTile(
        Icons.summarize_outlined,
        l10n?.exportServiceReport ?? 'Export Service Report (CSV)',
        onTap: () => _exportServiceReport(context),
      ),
      _divider(),
      _navTile(
        Icons.cloud_done_outlined,
        l10n?.offlineData ?? 'Offline Data',
        trailing: l10n?.cached ?? 'Cached',
        onTap: _showOfflineInfo,
      ),
    ]);
  }

  Widget _supportCard() {
    final l10n = AppLocalizations.of(context);
    return _card([
      _navTile(
        Icons.help_outline,
        l10n?.helpCenter ?? 'Help Center',
        onTap: () => _showInfoDialog(
          l10n?.helpCenter ?? 'Help Center',
          Icons.help_outline,
          'Browse FAQs and how-to guides, or reach our support '
              'team at support@evergreen.com. Average response '
              'time is under 4 hours on business days.',
        ),
      ),
      _divider(),
      _navTile(
        Icons.feedback_outlined,
        ref.watch(currentUserRoleProvider) == UserRole.superAdmin
            ? 'View Feedback'
            : (l10n?.sendFeedback ?? 'Send Feedback'),
        onTap: ref.read(currentUserRoleProvider) == UserRole.superAdmin
            ? _showViewFeedbackSheet
            : _showFeedbackSheet,
      ),
      _divider(),
      _navTile(
        Icons.description_outlined,
        l10n?.termsOfService ?? 'Terms of Service',
        onTap: () => _showInfoDialog(
          l10n?.termsOfService ?? 'Terms of Service',
          Icons.description_outlined,
          'By using EverGreen you agree to use the platform for '
              'legitimate equipment and maintenance management. '
              'Full terms are available on our website.',
        ),
      ),
      _divider(),
      _navTile(
        Icons.privacy_tip_outlined,
        l10n?.privacyPolicy ?? 'Privacy Policy',
        onTap: () => _showInfoDialog(
          l10n?.privacyPolicy ?? 'Privacy Policy',
          Icons.privacy_tip_outlined,
          'Your data is stored securely and never sold. Service '
              'records are retained for the life of the AMC '
              'contract. See our website for the full policy.',
        ),
      ),
    ]);
  }

  Widget _sectionLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 10),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.5,
          color: Color(0xFF6B6B6B),
        ),
      ),
    );
  }

  Widget _card(List<Widget> children) {
    if (kIsWeb) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(children: children),
      );
    }
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: kIsWeb ? Border.all(color: Theme.of(context).dividerColor) : null,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: kIsWeb ? 12 : 8,
        vertical: kIsWeb ? 6 : 0,
      ),
      child: Column(children: children),
    );
  }

  Widget _divider() => Padding(
        padding: const EdgeInsets.only(left: 56),
        child: Divider(height: 1, color: Colors.grey.shade200),
      );

  Widget _iconChip(IconData icon) {
    if (kIsWeb) {
      return Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: const Color(0xFFF2F7F3),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE3ECE5)),
        ),
        child: Icon(icon, size: 20, color: _green),
      );
    }
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: _green.withValues(alpha: 0.1),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, size: 19, color: _green),
    );
  }

  Widget _navTile(
    IconData icon,
    String title, {
    String? trailing,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        child: Row(
          children: [
            _iconChip(icon),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF333333),
                ),
              ),
            ),
            if (trailing != null)
              Text(
                trailing,
                style: const TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: _green,
                ),
              ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right, color: Colors.grey.shade400, size: 22),
          ],
        ),
      ),
    );
  }

  Widget _switchTile(
    IconData icon,
    String title,
    bool value,
    ValueChanged<bool> onChanged, {
    Key? switchKey,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        children: [
          _iconChip(icon),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: Color(0xFF333333),
              ),
            ),
          ),
          Switch(
            key: switchKey,
            value: value,
            onChanged: onChanged,
            activeThumbColor: Colors.white,
            activeTrackColor: _green,
            inactiveThumbColor: kIsWeb ? Colors.white : null,
            inactiveTrackColor: kIsWeb ? const Color(0xFFD5DED7) : null,
            trackOutlineColor: kIsWeb
                ? const WidgetStatePropertyAll(Colors.transparent)
                : null,
          ),
        ],
      ),
    );
  }

  Widget _logoutButton() {
    return GestureDetector(
      onTap: _handleLogout,
      child: Container(
        width: double.infinity,
        height: 52,
        decoration: BoxDecoration(
          color: const Color(0xFFFDE8E8),
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.logout, color: Color(0xFFE52020), size: 20),
            SizedBox(width: 10),
            Text(
              'Logout',
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: Color(0xFFE52020),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Change Password — redesigned to match the app style
  // ---------------------------------------------------------------------------
  Future<void> _showChangePassword() async {
    if (kIsWeb) {
      final message = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => Dialog(
          backgroundColor: Colors.white,
          insetPadding: const EdgeInsets.all(24),
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(height: 4, color: _green),
                _ChangePasswordBody(
                  submit: (current, next) => ref
                      .read(usersRepositoryProvider)
                      .changePassword(
                        currentPassword: current,
                        newPassword: next,
                      ),
                ),
              ],
            ),
          ),
        ),
      );
      if (message != null && mounted) _toast(message);
      return;
    }
    final message = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        child: _ChangePasswordBody(
          submit: (current, next) => ref
              .read(usersRepositoryProvider)
              .changePassword(currentPassword: current, newPassword: next),
        ),
      ),
    );
    if (message != null && mounted) _toast(message);
  }

  void _showLanguagePicker() {
    const langs = <Map<String, String>>[
      {'code': 'English', 'label': 'English'},
      {'code': 'Hindi', 'label': 'हिन्दी (Hindi)'},
      {'code': 'Telugu', 'label': 'తెలుగు (Telugu)'},
      {'code': 'Tamil', 'label': 'தமிழ் (Tamil)'},
    ];
    if (kIsWeb) {
      showDialog(
        context: context,
        builder: (ctx) => _webDialog(
          ctx,
          title: 'Select Language',
          icon: Icons.language_outlined,
          children: [
            for (final l in langs)
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: Icon(
                  l['code'] == ref.read(settingsPreferencesProvider).language
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  color: _green,
                ),
                title: Text(
                  l['label']!,
                  // Do not force Montserrat: it has no Indic glyphs, which
                  // causes box-glyphs until a fallback font loads. Let Flutter
                  // pick a system font that supports the selected script.
                ),
                onTap: () {
                  ref.read(settingsPreferencesProvider.notifier)
                      .setLanguage(l['code']!);
                  Navigator.pop(ctx);
                  _toast('Language set to ${l['label']}');
                },
              ),
          ],
        ),
      );
      return;
    }
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _sheetHandle(),
            _sheetHeader(
              AppLocalizations.of(context)?.selectLanguage ?? 'Select Language',
              Icons.language_outlined,
            ),
          for (final l in langs)
            ListTile(
              leading: Icon(
                l['code'] == ref.read(settingsPreferencesProvider).language
                    ? Icons.radio_button_checked
                    : Icons.radio_button_off,
                color: _green,
              ),
              title: Text(l['label']!),
              onTap: () {
                ref.read(settingsPreferencesProvider.notifier)
                    .setLanguage(l['code']!);
                  Navigator.of(sheetContext).pop();
                  _toast(
                    AppLocalizations.of(context)?.languageSelected(l['label']!) ??
                        'Language set to ${l['label']}',
                  );
              },
            ),
          const SizedBox(height: 12),
        ],
        ),
      ),
    );
  }

  static const List<Color> _brandAccents = [
    Color(0xFF106220),
    Color(0xFF1565C0),
    Color(0xFF6A1B9A),
    Color(0xFFE08600),
    Color(0xFFD32F2F),
  ];

  /// The design's branding dialog; the chosen accent is kept on this device.
  void _showBranding() {
    if (kIsWeb) {
      showDialog(
        context: context,
        builder: (ctx) => Consumer(
          builder: (ctx, ref, _) {
            final selected =
                ref.watch(settingsPreferencesProvider).brandAccent ??
                    _green.toARGB32();
            return _webDialog(
              ctx,
              title: 'Company Branding',
              icon: Icons.palette_outlined,
              children: [
                const Text(
                  'Pick a brand accent color for this device. Logo upload '
                  'and app-wide theming arrive with the admin web console.',
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 14,
                    height: 1.6,
                    color: Color(0xFF555555),
                  ),
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 14,
                  runSpacing: 10,
                  children: [
                    for (final c in _brandAccents)
                      MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          onTap: () => ref
                              .read(settingsPreferencesProvider.notifier)
                              .setBrandAccent(c.toARGB32()),
                          child: Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: c,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: c.toARGB32() == selected
                                    ? const Color(0xFF1C2B20)
                                    : Colors.transparent,
                                width: 3,
                              ),
                            ),
                            child: c.toARGB32() == selected
                                ? const Icon(
                                    Icons.check,
                                    color: Colors.white,
                                    size: 20,
                                  )
                                : null,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 24),
                _webAction('Got it', () => Navigator.pop(ctx)),
              ],
            );
          },
        ),
      );
      return;
    }
    showDialog(
      context: context,
      builder: (ctx) => Consumer(
        builder: (ctx, ref, _) {
          final selected = ref.watch(settingsPreferencesProvider).brandAccent ??
              _green.toARGB32();
          return Dialog(
            backgroundColor: Colors.white,
            insetPadding: const EdgeInsets.symmetric(horizontal: 28),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _sheetHeader('Company Branding', Icons.palette_outlined),
                  const SizedBox(height: 8),
                  const Text(
                    'Pick a brand accent color for this device. Logo upload '
                    'and app-wide theming arrive with the admin web console.',
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 14,
                      height: 1.55,
                      color: Color(0xFF555555),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (final c in _brandAccents)
                        GestureDetector(
                          onTap: () => ref
                              .read(settingsPreferencesProvider.notifier)
                              .setBrandAccent(c.toARGB32()),
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: c,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: c.toARGB32() == selected
                                    ? const Color(0xFF1C2B20)
                                    : Colors.transparent,
                                width: 3,
                              ),
                            ),
                            child: c.toARGB32() == selected
                                ? const Icon(
                                    Icons.check,
                                    color: Colors.white,
                                    size: 20,
                                  )
                                : null,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  _gradientButton('Got it', () => Navigator.pop(ctx)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showOfflineInfo() {
    _showInfoDialog(
      'Offline Data',
      Icons.cloud_done_outlined,
      'Your sign-in session and app preferences are cached on this device. '
          'Tasks, AMCs, users and schedules are loaded live from the EverGreen '
          'server, so changes need a connection.',
    );
  }

  void _showFeedbackSheet() {
    final controller = TextEditingController();
    if (kIsWeb) {
      showDialog(
        context: context,
        builder: (ctx) => _webDialog(
          ctx,
          title: 'Send Feedback',
          icon: Icons.feedback_outlined,
          children: [
            TextField(
              controller: controller,
              maxLines: 5,
              style: const TextStyle(fontFamily: 'Montserrat', fontSize: 14),
              decoration: InputDecoration(
                hintText: 'Tell us what’s working or what could be better…',
                filled: true,
                fillColor: const Color(0xFFF7FAF8),
                contentPadding: const EdgeInsets.all(14),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFD9E2DB)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: _green, width: 1.4),
                ),
              ),
            ),
            const SizedBox(height: 20),
            _webAction('Submit Feedback', () async {
              final text = controller.text.trim();
              if (text.isEmpty) {
                _toast('Please write your feedback first', error: true);
                return;
              }
              Navigator.pop(ctx);
              await _submitFeedback(text);
            }),
          ],
        ),
      );
      return;
    }
    var submitting = false;
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          top: false,
          child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
              10,
          20,
          MediaQuery.of(ctx).viewInsets.bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sheetHandle(),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: _green.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.feedback_outlined,
                        color: _green,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Send Feedback',
                            style: TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF1C2B20),
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Help us improve your EverGreen experience',
                            style: TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: 12,
                              color: Color(0xFF5F6F63),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: submitting ? null : () => Navigator.pop(ctx),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Color(0xFF5F6F63),
                        size: 20,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text(
                  'Your Feedback',
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF2E3D32),
                  ),
                ),
                const SizedBox(height: 8),
            TextField(
              controller: controller,
                  maxLines: 5,
                  minLines: 4,
                  maxLength: 500,
                  textInputAction: TextInputAction.newline,
                  style: const TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 14,
                    height: 1.45,
                    color: Color(0xFF1C2B20),
                  ),
              decoration: InputDecoration(
                hintText: 'Tell us what’s working or what could be better…',
                    hintStyle: TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 13.5,
                      color: Colors.black.withValues(alpha: 0.4),
                    ),
                filled: true,
                    fillColor: const Color(0xFFF5F8F5),
                contentPadding: const EdgeInsets.all(14),
                    enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(
                        color: Color(0xFFD6E4D8),
                        width: 1,
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(
                        color: _green,
                        width: 1.5,
                      ),
                ),
              ),
            ),
            const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: submitting ? null : () => Navigator.pop(ctx),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _green,
                          side: const BorderSide(color: Color(0xFFBBD3C0)),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text(
                          'Cancel',
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: _gradientButton(
                        submitting ? 'Submitting…' : 'Submit Feedback',
                        () async {
                          if (submitting) return;
              final text = controller.text.trim();
              if (text.isEmpty) {
                            _toast(
                              'Please write your feedback first',
                              error: true,
                            );
                return;
              }
                          setSheetState(() => submitting = true);
              Navigator.pop(ctx);
                          await _submitFeedback(text);
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _submitFeedback(String text) async {
    try {
      final resp = await ref
          .read(evergreenRepositoryProvider)
          .api
          .post<dynamic>('user/submitAppFeedback', data: {'message': text});
      resp.fold((f) => throw Exception(f.message), (_) {});
      if (mounted) _toast('Feedback sent to Super Admin');
    } catch (e) {
      if (mounted) _toast('Failed to send feedback: $e', error: true);
    }
  }

  void _showViewFeedbackSheet() {
    Future<List<Map<String, dynamic>>> fetch() async {
      final resp = await ref
          .read(evergreenRepositoryProvider)
          .api
          .post<dynamic>('user/getAppFeedback');
      final body = resp.fold((f) => throw Exception(f.message), (v) => v);
      final list = body is Map ? body['data'] : body;
      if (list is List) {
        return list
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      return const [];
    }

    String fmtDate(dynamic raw) {
      final dt = DateTime.tryParse('${raw ?? ''}')?.toLocal();
      if (dt == null) return '';
      String two(int n) => n.toString().padLeft(2, '0');
      return '${two(dt.day)}-${two(dt.month)}-${dt.year} • ${two(dt.hour)}:${two(dt.minute)}';
    }

    String formatRole(String raw) {
      final cleaned = raw.trim().replaceAll('_', ' ');
      if (cleaned.isEmpty) return '';
      return cleaned
          .split(' ')
          .where((w) => w.isNotEmpty)
          .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
          .join(' ');
    }

    Widget buildContent(BuildContext ctx) {
      var future = fetch();
      var query = '';
      return StatefulBuilder(
        builder: (context, setModalState) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!kIsWeb) _sheetHandle(),
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE8F5E9),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.feedback_outlined,
                    color: Color(0xFF125420),
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'User Feedback',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF17201A),
                        ),
                      ),
                      Text(
                        'Feedback submitted across all logins',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 12,
                          color: Color(0xFF68716B),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh',
                  onPressed: () => setModalState(() => future = fetch()),
                  icon: const Icon(
                    Icons.refresh_rounded,
                    color: Color(0xFF125420),
                  ),
                ),
                if (kIsWeb)
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close, color: Color(0xFF68716B)),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              onChanged: (v) => setModalState(() => query = v.trim().toLowerCase()),
              style: const TextStyle(fontFamily: 'Montserrat', fontSize: 13),
              decoration: InputDecoration(
                hintText: 'Search by name, role, phone or message...',
                hintStyle: const TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 13,
                  color: Color(0xFF8C948E),
                ),
                prefixIcon: const Icon(
                  Icons.search,
                  size: 19,
                  color: Color(0xFF68716B),
                ),
                filled: true,
                fillColor: const Color(0xFFF6FAF6),
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFE0ECE1)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFE0ECE1)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide:
                      const BorderSide(color: Color(0xFF125420), width: 1.4),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Expanded(
              child: FutureBuilder<List<Map<String, dynamic>>>(
                future: future,
                builder: (_, snap) {
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const Center(
                      child: CircularProgressIndicator(
                        color: Color(0xFF125420),
                      ),
                    );
                  }
                  if (snap.hasError) {
                    return Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.cloud_off_outlined,
                              size: 40, color: Color(0xFF9EA9A0)),
                          const SizedBox(height: 10),
                          Text(
                            'Could not load feedback: ${snap.error}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: 13,
                              color: Colors.red,
                            ),
                          ),
                        ],
                      ),
                    );
                  }
                  final allItems = snap.data ?? const [];
                  final items = query.isEmpty
                      ? allItems
                      : allItems.where((item) {
                          final hay = [
                            '${item['user_name'] ?? ''}',
                            '${item['user_role'] ?? ''}',
                            '${item['user_phone'] ?? ''}',
                            '${item['message'] ?? ''}',
                          ].join(' ').toLowerCase();
                          return hay.contains(query);
                        }).toList();
                  if (items.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.inbox_outlined,
                              size: 44, color: Color(0xFF9EA9A0)),
                          const SizedBox(height: 10),
                          Text(
                            query.isEmpty
                                ? 'No feedback received yet.'
                                : 'No matching feedback found.',
                            style: const TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: Color(0xFF68716B),
                            ),
                          ),
                        ],
                      ),
                    );
                  }
                  return ListView.separated(
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (_, i) {
                      final item = items[i];
                      final name = '${item['user_name'] ?? 'User'}'.trim();
                      final initial =
                          name.isNotEmpty ? name[0].toUpperCase() : 'U';
                      final role = formatRole('${item['user_role'] ?? ''}');
                      final phone = '${item['user_phone'] ?? ''}'.trim();
                      final msg = '${item['message'] ?? ''}'.trim();
                      final date = fmtDate(item['created_at']);
                      return Container(
                        padding: const EdgeInsets.all(15),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0xFFE3ECE4)),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x0D0E3E1B),
                              blurRadius: 12,
                              offset: Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                CircleAvatar(
                                  radius: 19,
                                  backgroundColor: const Color(0xFFE8F5E9),
                                  child: Text(
                                    initial,
                                    style: const TextStyle(
                                      fontFamily: 'Montserrat',
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF125420),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 11),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 4,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            name.isEmpty ? 'User' : name,
                                            style: const TextStyle(
                                              fontFamily: 'Montserrat',
                                              fontSize: 14,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF17201A),
                                            ),
                                          ),
                                          if (role.isNotEmpty)
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 2,
                                              ),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFE8F5E9),
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                              ),
                                              child: Text(
                                                role,
                                                style: const TextStyle(
                                                  fontFamily: 'Montserrat',
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: Color(0xFF125420),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      Row(
                                        children: [
                                          if (phone.isNotEmpty) ...[
                                            const Icon(
                                              Icons.phone_outlined,
                                              size: 12,
                                              color: Color(0xFF68716B),
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              phone,
                                              style: const TextStyle(
                                                fontFamily: 'Montserrat',
                                                fontSize: 11.5,
                                                color: Color(0xFF68716B),
                                              ),
                                            ),
                                            if (date.isNotEmpty)
                                              const Text(
                                                '  •  ',
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  color: Color(0xFF9EA9A0),
                                                ),
                                              ),
                                          ],
                                          if (date.isNotEmpty)
                                            Flexible(
                                              child: Text(
                                                date,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontFamily: 'Montserrat',
                                                  fontSize: 11.5,
                                                  color: Color(0xFF68716B),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF7FAF7),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                msg,
                                style: const TextStyle(
                                  fontFamily: 'Montserrat',
                                  fontSize: 13.5,
                                  color: Color(0xFF1F1F1F),
                                  height: 1.45,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      );
    }

    if (kIsWeb) {
      showDialog(
        context: context,
        builder: (ctx) => Dialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680, maxHeight: 640),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: buildContent(ctx),
            ),
          ),
        ),
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        height: MediaQuery.of(ctx).size.height * 0.82,
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          20 + MediaQuery.of(ctx).padding.bottom,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: buildContent(ctx),
      ),
    );
  }

  /// Read-only info is shown in a lightweight dialog rather than a bottom
  /// sheet — a sheet is only warranted when there's real interaction.
  void _showInfoDialog(String title, IconData icon, String body) {
    if (kIsWeb) {
      showDialog(
        context: context,
        builder: (ctx) => _webDialog(
          ctx,
          title: title,
          icon: icon,
          children: [
            Text(
              body,
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 14,
                height: 1.65,
                color: Color(0xFF555555),
              ),
            ),
            const SizedBox(height: 24),
            _webAction('Got it', () => Navigator.pop(ctx)),
          ],
        ),
      );
      return;
    }
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 28),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sheetHeader(title, icon),
              const SizedBox(height: 8),
              Text(
                body,
                style: const TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 14,
                  height: 1.55,
                  color: Color(0xFF555555),
                ),
              ),
              const SizedBox(height: 20),
              _gradientButton('Got it', () => Navigator.pop(ctx)),
            ],
          ),
        ),
      ),
    );
  }

  /// Centred dialog for the web: tinted header with icon, title and close,
  /// then [children].
  Widget _webDialog(
    BuildContext ctx, {
    required String title,
    required IconData icon,
    required List<Widget> children,
  }) {
    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.all(24),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(22, 18, 12, 18),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFFEAF4EC), Colors.white],
                  ),
                  border: Border(
                    bottom: BorderSide(color: Color(0xFFE3ECE5)),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFCFE3D4)),
                      ),
                      child: Icon(icon, color: _green, size: 22),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF1C2B20),
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: Color(0xFF6B6B6B),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Compact right-aligned primary button for web dialogs.
  Widget _webAction(String label, VoidCallback onTap) {
    return Align(
      alignment: Alignment.centerRight,
      child: ElevatedButton(
        onPressed: onTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: _green,
          elevation: 0,
          minimumSize: const Size(140, 44),
          padding: const EdgeInsets.symmetric(horizontal: 24),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontFamily: 'Montserrat',
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
      ),
    );
  }

  Widget _sheetHandle() {
    return Center(
      child: Container(
        margin: const EdgeInsets.only(top: 10, bottom: 8),
        width: 40,
        height: 4,
        decoration: BoxDecoration(
          color: Colors.grey.shade300,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }

  Widget _sheetHeader(String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: _green.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: _green, size: 20),
          ),
          const SizedBox(width: 12),
          Text(
            title,
            style: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1C2B20),
            ),
          ),
        ],
      ),
    );
  }

  Widget _gradientButton(String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        height: 50,
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [_green, _green2]),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Center(
          child: Text(
            label,
            style: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }

  void _toast(String msg, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontFamily: 'Montserrat')),
        backgroundColor: error ? AppColors.error : _green,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Reports / logout
  // ---------------------------------------------------------------------------
  /// Builds the design's two-part CSV from live tickets and companies and
  /// hands it to the system share sheet (clipboard if sharing is unavailable).
  Future<void> _exportServiceReport(BuildContext context) async {
    _toast('Preparing service report…');
    final repo = ref.read(evergreenRepositoryProvider);
    final List<ServiceTask> tasks;
    final List<Company> companies;
    try {
      final results = await Future.wait([repo.getTasks(), repo.getCompanies()]);
      tasks = results[0] as List<ServiceTask>;
      companies = results[1] as List<Company>;
    } catch (e) {
      if (mounted) _toast('Could not load report data: $e', error: true);
      return;
    }

    final now = DateTime.now();
    String date(DateTime? d) => d == null
        ? ''
        : '${d.year}-${d.month.toString().padLeft(2, '0')}-'
            '${d.day.toString().padLeft(2, '0')}';
    bool done(ServiceTask t) =>
        t.status == TaskStatus.completed || t.status == TaskStatus.closed;

    final b = StringBuffer();
    b.writeln('EVERGREEN SERVICE REPORT');
    b.writeln('Generated,$now');
    b.writeln('');
    b.writeln(
      'Ticket,Title,Equipment,Company,Status,Priority,Assignee,Overdue,Rating',
    );
    for (final t in tasks) {
      final overdue = !done(t) && t.dueDate != null && t.dueDate!.isBefore(now);
      b.writeln(
        [
          t.displayTicketNo,
          t.name,
          t.equipment?.name ?? '',
          t.equipment?.company?.displayName ?? t.client?.name ?? '',
          t.status.label,
          t.priority.label,
          t.technician?.name ?? '',
          overdue ? 'YES' : 'no',
          t.rating?.toString() ?? '',
        ].map(_csv).join(','),
      );
    }
    b.writeln('');
    b.writeln('AMC Company,Branch,Status,End Date');
    for (final c in companies) {
      b.writeln(
        [
          c.name,
          c.branchName,
          _amcStatusLabel(c, now),
          date(c.endDate),
        ].map(_csv).join(','),
      );
    }

    final csv = b.toString();
    final filename = 'evergreen_service_report_${date(now)}.csv';
    var shared = false;
    try {
      shared = await Printing.sharePdf(
        bytes: utf8.encode(csv),
        filename: filename,
        subject: 'EverGreen service report',
      );
    } catch (_) {
      shared = false;
    }
    if (shared) return;
    await Clipboard.setData(ClipboardData(text: csv));
    if (!context.mounted) return;
    _toast('Service report (CSV) copied to clipboard');
  }

  /// Same buckets as the design's AMC status (30-day expiry window).
  String _amcStatusLabel(Company c, DateTime now) {
    if (!c.isActive) return 'Inactive';
    if (c.serviceType != CompanyServiceType.amc) return c.serviceLabel;
    final end = c.endDate;
    if (end == null) return 'Active';
    final days = end.difference(now).inDays;
    if (end.isBefore(now)) return 'Expired';
    if (days <= 30) return 'Expiring Soon';
    return 'Active';
  }

  String _csv(String v) {
    if (v.contains(',') || v.contains('"') || v.contains('\n')) {
      return '"${v.replaceAll('"', '""')}"';
    }
    return v;
  }

  /// No feedback endpoint exists, so feedback goes out through the share sheet
  /// (mail, chat, ...) as a text attachment with the message in the body.
  Future<void> _shareFeedback(String text) async {
    final user = ref.read(currentUserProvider);
    final body = StringBuffer(text);
    if (user != null) {
      body
        ..writeln()
        ..writeln()
        ..writeln('From: ${user.name} (${user.phone})');
    }
    var shared = false;
    try {
      shared = await Printing.sharePdf(
        bytes: utf8.encode(body.toString()),
        filename: 'evergreen_feedback.txt',
        subject: 'EverGreen app feedback',
        body: body.toString(),
      );
    } catch (_) {
      shared = false;
    }
    if (shared || !mounted) return;
    await Clipboard.setData(ClipboardData(text: body.toString()));
    if (mounted) _toast('Feedback copied to clipboard');
  }

  Future<void> _handleLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Logout',
          style:
              TextStyle(fontFamily: 'Montserrat', fontWeight: FontWeight.w600),
        ),
        content: const Text(
          'Are you sure you want to logout?',
          style: TextStyle(fontFamily: 'Montserrat'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dctx, false),
            child: const Text(
              'Cancel',
              style: TextStyle(fontFamily: 'Montserrat'),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            child: const Text(
              'Logout',
              style: TextStyle(fontFamily: 'Montserrat', color: Colors.white),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await ref.read(authControllerProvider).logout();
      if (mounted) {
        if (kIsWeb) {
          context.go(Routes.home);
        } else {
          context.go(Routes.login);
        }
      }
    }
  }
}

/// Owns the three password fields and the request; pops with the backend
/// success message.
class _ChangePasswordBody extends StatefulWidget {
  final Future<Either<Failure, String>> Function(String current, String next)
      submit;

  const _ChangePasswordBody({required this.submit});

  @override
  State<_ChangePasswordBody> createState() => _ChangePasswordBodyState();
}

class _ChangePasswordBodyState extends State<_ChangePasswordBody> {
  static const Color _green = Color(0xFF106220);
  static const Color _green2 = Color(0xFF0D5119);
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _hideCurrent = true;
  bool _hideNext = true;
  bool _hideConfirm = true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _onSubmit() async {
    String? err;
    if (_current.text.isEmpty) {
      err = 'Enter your current password';
    } else if (_next.text.length < 6) {
      err = 'New password must be at least 6 characters';
    } else if (_next.text.length > 20) {
      err = 'New password must be at most 20 characters';
    } else if (_next.text != _confirm.text) {
      err = 'Passwords do not match';
    }
    if (err != null) {
      setState(() => _error = err);
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    final result = await widget.submit(_current.text, _next.text);
    if (!mounted) return;
    result.fold(
      (failure) => setState(() {
        _saving = false;
        _error = failure.displayMessage;
      }),
      (message) => Navigator.pop(context, message),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: _green.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.lock_outline, color: _green),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Change Password',
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1C2B20),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          _field(
            _current,
            'Current password',
            _hideCurrent,
            () => setState(() => _hideCurrent = !_hideCurrent),
          ),
          const SizedBox(height: 12),
          _field(
            _next,
            'New password',
            _hideNext,
            () => setState(() => _hideNext = !_hideNext),
          ),
          const SizedBox(height: 12),
          _field(
            _confirm,
            'Confirm new password',
            _hideConfirm,
            () => setState(() => _hideConfirm = !_hideConfirm),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text(
              _error ?? 'Use 6 to 20 characters.',
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 11,
                color:
                    _error == null ? const Color(0xFF9B9B9B) : AppColors.error,
              ),
            ),
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: _saving ? null : () => Navigator.pop(context),
                  child: Container(
                    height: 48,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF2F7F3),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Center(
                      child: Text(
                        'Cancel',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF555555),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: GestureDetector(
                  onTap: _saving ? null : _onSubmit,
                  child: Container(
                    height: 48,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: [_green, _green2]),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Center(
                      child: _saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text(
                              'Update',
                              style: TextStyle(
                                fontFamily: 'Montserrat',
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _field(
    TextEditingController c,
    String hint,
    bool hide,
    VoidCallback toggle,
  ) {
    return TextField(
      controller: c,
      obscureText: hide,
      enabled: !_saving,
      style: const TextStyle(fontFamily: 'Montserrat', fontSize: 14),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 14,
          color: Color(0xFF9B9B9B),
        ),
        filled: true,
        fillColor: const Color(0xFFF2F7F3),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        suffixIcon: IconButton(
          icon: Icon(
            hide ? Icons.visibility_off_outlined : Icons.visibility_outlined,
            size: 20,
            color: const Color(0xFF808080),
          ),
          onPressed: toggle,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: _green, width: 1.4),
        ),
      ),
    );
  }
}

class _VersionText extends StatelessWidget {
  const _VersionText();

  @override
  Widget build(BuildContext context) {
    return const Text(
      'EverGreen v1.0.0',
      style: TextStyle(
        fontFamily: 'Montserrat',
        fontSize: 12,
        color: Color(0xFF9B9B9B),
      ),
    );
  }
}
