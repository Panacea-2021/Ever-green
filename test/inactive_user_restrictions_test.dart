import 'package:dio/dio.dart';
import 'package:evergreen/core/config/environment_config.dart';
import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/errors/failures.dart';
import 'package:evergreen/core/models/backend_models.dart' hide TaskStatus;
import 'package:evergreen/core/network/api_client.dart';
import 'package:evergreen/core/push/push_service.dart';
import 'package:evergreen/core/storage/token_storage.dart';
import 'package:evergreen/features/announcements/data/announcement_provider.dart';
import 'package:evergreen/features/announcements/domain/announcement.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/enquiries/data/enquiries_repository.dart';
import 'package:evergreen/features/notifications/data/notifications_provider.dart';
import 'package:evergreen/features/notifications/data/web_notification_watcher.dart';
import 'package:evergreen/features/settings/presentation/screens/settings_screen.dart';
import 'package:evergreen/features/tasks/data/task_provider.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:evergreen/features/tasks/presentation/widgets/task_workflow.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:evergreen/shared/widgets/notification_popup_host.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeApi implements ApiClient {
  final Map<String, dynamic> getResponses;
  final Map<String, dynamic> postResponses;
  final List<String> calls = [];

  _FakeApi({
    this.getResponses = const {},
    this.postResponses = const {},
  });

  @override
  Future<Either<Failure, T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
    T Function(dynamic data)? parser,
  }) async {
    calls.add('GET $path');
    final body = getResponses[path] ?? {'success': 200, 'data': []};
    return right(body as T);
  }

  @override
  Future<Either<Failure, T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    T Function(dynamic data)? parser,
  }) async {
    calls.add('POST $path');
    final body = postResponses[path] ?? {'success': 200, 'data': []};
    return right(body as T);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeNotificationsRepository implements NotificationsRepository {
  List<NotificationEntry> items = [
    NotificationEntry(
      AppNotification(
        id: 1,
        title: 'Task Assigned',
        description: 'Check compressor',
        taskId: 42,
        isRead: false,
      ),
    ),
  ];

  int unreadCalls = 0;
  int pageCalls = 0;

  @override
  Future<int> getUnreadCount() async {
    unreadCalls++;
    return items.where((e) => !e.notification.isRead).length;
  }

  @override
  Future<(List<NotificationEntry>, bool, int?)> getPage(int page) async {
    pageCalls++;
    return (List.of(items), false, items.length);
  }

  @override
  Future<void> markRead({List<int>? ids}) async {}
}

class _FakePushService extends PushService {
  _FakePushService(super.apiClient, super.tokenStorage);

  int registerCalls = 0;
  int unregisterCalls = 0;

  @override
  Future<bool> registerForUser() async {
    registerCalls++;
    return true;
  }

  @override
  Future<void> unregisterForUser() async {
    unregisterCalls++;
  }
}

void main() {
  setUpAll(() => EnvironmentConfig.initialize(Environment.dev));
  tearDown(dismissNotificationPopup);

  const activeAdmin = User(
    id: '1',
    email: 'admin@example.com',
    name: 'Active Admin',
    role: UserRole.superAdmin,
    isActive: true,
  );

  const inactiveTech = User(
    id: '20',
    email: 'inactive.tech@example.com',
    name: 'Inactive Tech',
    role: UserRole.technician,
    isActive: false,
  );

  const activeTech = User(
    id: '21',
    email: 'active.tech@example.com',
    name: 'Active Tech',
    role: UserRole.technician,
    isActive: true,
  );

  final sampleTask = TaskItem(
    id: '42',
    title: 'Compressor check',
    equipment: 'Cold room',
    companyName: 'Evergreen',
    ticketNo: 'EG-42',
    status: TaskStatus.open,
    createdAt: DateTime(2026, 12, 1),
  );

  group('User active status parsing', () {
    test('parseUserIsActive handles booleans, numbers, strings, and status', () {
      expect(parseUserIsActive({'is_active': false}), isFalse);
      expect(parseUserIsActive({'is_active': 0}), isFalse);
      expect(parseUserIsActive({'is_active': '0'}), isFalse);
      expect(parseUserIsActive({'is_active': 'false'}), isFalse);
      expect(parseUserIsActive({'status': 'inactive'}), isFalse);
      expect(parseUserIsActive({'isActive': false}), isFalse);

      expect(parseUserIsActive({'is_active': true}), isTrue);
      expect(parseUserIsActive({'is_active': 1}), isTrue);
      expect(parseUserIsActive({'is_active': '1'}), isTrue);
      expect(parseUserIsActive({'is_active': 'true'}), isTrue);

      final parsed = User.fromBackend({
        'id': 9,
        'name': 'Dormant User',
        'email': 'dormant@example.com',
        'access_level': 'technician',
        'is_active': 0,
      });
      expect(parsed.isActive, isFalse);
    });
  });

  group('Task assignment excludes inactive users', () {
    testWidgets('TechnicianChoices omits inactive technicians', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
            techniciansProvider.overrideWith(
              (ref) async => const [activeTech, inactiveTech],
            ),
            technicianStatsProvider.overrideWithValue(const []),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: TechnicianChoices(
                builder: (techs, _) => Column(
                  children: [for (final t in techs) Text(t.name)],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Active Tech'), findsOneWidget);
      expect(find.text('Inactive Tech'), findsNothing);
    });

    test('TaskActions.assign throws and skips backend for inactive technician',
        () async {
      final api = _FakeApi();
      final container = ProviderContainer(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          techniciansProvider.overrideWith(
            (ref) async => const [activeTech, inactiveTech],
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(techniciansProvider.future);
      await expectLater(
        () => container.read(taskActionsProvider).assign(sampleTask, 20),
        throwsA(isA<RepositoryException>()),
      );
      expect(api.calls, isNot(contains('POST user/assignTechnician')));
    });

    test('EnquiriesRepository.fetchTechnicians excludes inactive users',
        () async {
      final api = _FakeApi(
        postResponses: {
          'user/getAllUser': {
            'success': 200,
            'data': [
              {
                'id': 20,
                'name': 'Inactive Tech',
                'access_level': 'technician',
                'is_active': false,
              },
              {
                'id': 22,
                'name': 'Zero Active Tech',
                'access_level': 'technician',
                'is_active': 0,
              },
              {
                'id': 21,
                'name': 'Active Tech',
                'access_level': 'technician',
                'is_active': true,
              },
            ],
          },
        },
      );
      final repo = EnquiriesRepository(api);
      final techs = await repo.fetchTechnicians();

      expect(techs.map((t) => t['id']), [21]);
    });
  });

  group('Notifications & announcements blocked for inactive users', () {
    test('inactive signed-in user gets 0 unread notifications and empty feed',
        () async {
      final repo = _FakeNotificationsRepository();
      final container = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWithValue(inactiveTech),
          notificationsRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      final unread = await container.read(unreadNotificationsCountProvider.future);
      final feed = await container.read(notificationsControllerProvider.future);

      expect(unread, 0);
      expect(feed.items, isEmpty);
      expect(repo.unreadCalls, 0);
      expect(repo.pageCalls, 0);
    });

    testWidgets(
        'WebNotificationWatcher does not poll or show popups for inactive user',
        (tester) async {
      final repo = _FakeNotificationsRepository();
      final popups = <String>[];
      late WidgetRef ref;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(inactiveTech),
            notificationsRepositoryProvider.overrideWithValue(repo),
          ],
          child: Consumer(
            builder: (context, r, _) {
              ref = r;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      final watcher = WebNotificationWatcher(
        ref,
        popupEnabled: () async => true,
        showPopup: (title, body, tag, taskId) => popups.add(title),
      );

      watcher.start();
      expect(watcher.isRunning, isFalse);

      await watcher.checkNow(force: true);
      expect(repo.unreadCalls, 0);
      expect(repo.pageCalls, 0);
      expect(popups, isEmpty);
    });

    test(
        'Announcements exclude inactive recipients, block sending to inactive, and stay empty for inactive user',
        () async {
      final api = _FakeApi(
        getResponses: {
          'announcements/inbox': {'success': 200, 'data': []},
          'announcements/history': {'success': 200, 'data': []},
          'announcements/recipients': {
            'success': 200,
            'data': [
              {
                'id': 20,
                'name': 'Inactive Tech',
                'role': 'technician',
                'is_active': false,
              },
              {
                'id': 21,
                'name': 'Active Tech',
                'role': 'technician',
                'is_active': true,
              },
            ],
          },
        },
      );

      final adminContainer = ProviderContainer(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          currentUserProvider.overrideWithValue(activeAdmin),
        ],
      );
      addTearDown(adminContainer.dispose);

      final adminState =
          await adminContainer.read(announcementControllerProvider.future);
      expect(adminState.recipientDirectory.map((r) => r.id), ['21']);

      await expectLater(
        () => adminContainer.read(announcementControllerProvider.notifier).send(
          title: 'Notice',
          message: 'Please check',
          recipients: const [
            AnnouncementRecipient(
              id: '20',
              name: 'Inactive Tech',
              role: UserRole.technician,
              isActive: false,
            ),
          ],
        ),
        throwsA(isA<StateError>()),
      );
      expect(api.calls, isNot(contains('POST announcements')));

      final inactiveContainer = ProviderContainer(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          currentUserProvider.overrideWithValue(inactiveTech),
        ],
      );
      addTearDown(inactiveContainer.dispose);

      api.calls.clear();
      final inactiveUnread =
          await inactiveContainer.read(announcementUnreadCountProvider.future);
      final inactiveState =
          await inactiveContainer.read(announcementControllerProvider.future);
      expect(inactiveUnread, 0);
      expect(inactiveState.announcements, isEmpty);
      expect(inactiveState.notifications, isEmpty);
      expect(api.calls, isEmpty);
    });

    testWidgets(
        'Settings keeps push notifications disabled and blocks enabling for inactive user',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        'push_notifications_enabled': true,
      });
      final fakePush = _FakePushService(
        _FakeApi(),
        TokenStorage(),
      );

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
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(inactiveTech),
            currentUserRoleProvider.overrideWithValue(inactiveTech.role),
            pushServiceProvider.overrideWithValue(fakePush),
          ],
          child: MaterialApp.router(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final switchFinder =
          find.byKey(const ValueKey('push-notifications-switch'));
      expect(switchFinder, findsOneWidget);
      expect(tester.widget<Switch>(switchFinder).value, isFalse);
      expect(fakePush.unregisterCalls, greaterThanOrEqualTo(1));

      await tester.ensureVisible(switchFinder);
      await tester.tap(switchFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(tester.widget<Switch>(switchFinder).value, isFalse);
      expect(fakePush.registerCalls, 0);
      expect(
        find.text('Notifications are disabled for inactive accounts.'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 4));
    });
  });
}
