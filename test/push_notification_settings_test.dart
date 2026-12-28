import 'package:evergreen/core/auth/permissions.dart';
import 'package:evergreen/core/config/environment_config.dart';
import 'package:evergreen/core/network/api_client.dart';
import 'package:evergreen/core/push/push_service.dart';
import 'package:evergreen/core/router/routes.dart';
import 'package:evergreen/core/storage/token_storage.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/settings/presentation/screens/settings_screen.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:evergreen/shared/widgets/notification_popup_host.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePushService extends PushService {
  _FakePushService(super.apiClient, super.tokenStorage);

  bool registerResult = true;
  int registerCalls = 0;
  int unregisterCalls = 0;

  @override
  Future<bool> registerForUser() async {
    registerCalls++;
    return registerResult;
  }

  @override
  Future<void> unregisterForUser() async {
    unregisterCalls++;
  }
}

void main() {
  setUpAll(() => EnvironmentConfig.initialize(Environment.dev));
  tearDown(dismissNotificationPopup);

  testWidgets('NotificationPopupHost displays, handles tap, and dismisses',
      (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      const MaterialApp(
        home: NotificationPopupHost(
          child: Scaffold(body: SizedBox.expand()),
        ),
      ),
    );

    showNotificationPopup(
      title: 'Ticket Assigned',
      body: 'Compressor issue was assigned to you',
      onTap: () => tapped = true,
      duration: const Duration(seconds: 30),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('notification-popup-card')), findsOneWidget);
    expect(find.text('Ticket Assigned'), findsOneWidget);
    expect(find.text('Compressor issue was assigned to you'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('notification-popup-card')));
    await tester.pump();
    expect(tapped, isTrue);
    expect(find.byKey(const ValueKey('notification-popup-card')), findsNothing);

    showNotificationPopup(
      title: 'Second Alert',
      body: 'Tap close',
      duration: const Duration(seconds: 30),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('notification-popup-close')));
    await tester.pump();
    expect(find.byKey(const ValueKey('notification-popup-card')), findsNothing);

    // Duplicate notifications are suppressed, and only one notification card
    // appears at a time at the top of the screen.
    showNotificationPopup(
      title: 'Task Assigned',
      body: 'First alert',
      duration: const Duration(seconds: 30),
    );
    showNotificationPopup(
      title: 'Task Assigned',
      body: 'First alert',
      duration: const Duration(seconds: 30),
    );
    await tester.pump();
    expect(find.text('Task Assigned'), findsOneWidget);

    showNotificationPopup(
      title: 'New Announcement',
      body: 'Second alert',
      duration: const Duration(seconds: 30),
    );
    await tester.pump();
    expect(find.text('Task Assigned'), findsNothing);
    expect(find.text('New Announcement'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('notification-popup-card'))).dy,
      lessThan(120),
    );

    dismissNotificationPopup();
    await tester.pump();
  });

  testWidgets(
    'Every role can access Settings/Notifications, sees push ON by default, and can disable/enable cleanly',
    (tester) async {
      for (final role in UserRole.values) {
        expect(Permissions.canAccessRoute(role, Routes.settings), isTrue);
        expect(Permissions.canAccessRoute(role, Routes.notifications), isTrue);

        SharedPreferences.setMockInitialValues({});
        late _FakePushService fakePush;
        final user = User(
          id: 'u-${role.name}',
          email: '${role.name}@example.com',
          name: 'User ${role.label}',
          role: role,
        );

        final container = ProviderContainer(
          overrides: [
            currentUserRoleProvider.overrideWithValue(role),
            currentUserProvider.overrideWithValue(user),
            pushServiceProvider.overrideWith((ref) {
              fakePush = _FakePushService(
                ref.watch(apiClientProvider),
                ref.watch(tokenStorageProvider),
              );
              return fakePush;
            }),
          ],
        );
        addTearDown(container.dispose);

        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, __) =>
                  const NotificationPopupHost(child: SettingsScreen()),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final toggle = find.byKey(const ValueKey('push-notifications-switch'));
        expect(toggle, findsOneWidget, reason: role.name);
        expect(tester.widget<Switch>(toggle).value, isTrue, reason: role.name);
        expect(
          container.read(pushNotificationsEnabledProvider),
          isTrue,
          reason: role.name,
        );

        // Disable push notifications
        await tester.ensureVisible(toggle);
        await tester.tap(toggle);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(fakePush.unregisterCalls, 1, reason: role.name);
        expect(tester.widget<Switch>(toggle).value, isFalse, reason: role.name);
        expect(
          container.read(pushNotificationsEnabledProvider),
          isFalse,
          reason: role.name,
        );
        expect(
          find.byKey(const ValueKey('notification-popup-card')),
          findsNothing,
          reason: role.name,
        );

        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getBool('push_notifications_enabled'),
          isFalse,
          reason: role.name,
        );

        // Enable push notifications again
        await tester.tap(toggle);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(fakePush.registerCalls, 1, reason: role.name);
        expect(tester.widget<Switch>(toggle).value, isTrue, reason: role.name);
        expect(
          container.read(pushNotificationsEnabledProvider),
          isTrue,
          reason: role.name,
        );
        expect(
          find.byKey(const ValueKey('notification-popup-card')),
          findsOneWidget,
          reason: role.name,
        );
        expect(
          find.text('Push Notifications Enabled'),
          findsOneWidget,
          reason: role.name,
        );
        expect(
          prefs.getBool('push_notifications_enabled'),
          isTrue,
          reason: role.name,
        );
        dismissNotificationPopup();
        await tester.pump();
      }
    },
  );
}
