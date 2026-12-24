import 'package:dio/dio.dart';
import 'package:evergreen/core/auth/permissions.dart';
import 'package:evergreen/core/config/environment_config.dart';
import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/errors/error_handler.dart';
import 'package:evergreen/core/errors/failures.dart';
import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/core/network/api_client.dart';
import 'package:evergreen/core/network/api_exception.dart';
import 'package:evergreen/core/router/routes.dart';
import 'package:evergreen/core/storage/key_value_store.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/messaging/data/messaging_repository.dart';
import 'package:evergreen/features/messaging/domain/messaging_models.dart';
import 'package:evergreen/features/messaging/presentation/screens/messages_screen.dart';
import 'package:evergreen/features/tasks/domain/models/task_event.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:evergreen/shared/widgets/app_drawer.dart';
import 'package:evergreen/web/widgets/web_module_frame.dart';
import 'package:evergreen/web/widgets/web_side_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';

class _InMemoryKeyValueStore implements KeyValueStore {
  final Map<String, String> _data = {};

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async => _data[key] = value;

  @override
  Future<void> remove(String key) async => _data.remove(key);
}

class _FakeApiClient implements ApiClient {
  _FakeApiClient({this.usersPayload = const []});

  final List<Map<String, dynamic>> usersPayload;
  final List<(String method, String path, dynamic data)> calls = [];

  @override
  Future<Either<Failure, T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
    T Function(dynamic data)? parser,
  }) async {
    calls.add(('GET', path, queryParameters));
    // Simulate backend without messages/* endpoints so fallback activates.
    if (path.startsWith('messages/')) {
      return Left(
        ErrorHandler.handleException(const ApiException(404, 'Not found')),
      );
    }
    return right({'success': 200, 'data': []} as T);
  }

  @override
  Future<Either<Failure, T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    T Function(dynamic data)? parser,
  }) async {
    calls.add(('POST', path, data));
    if (path.startsWith('messages/')) {
      return Left(
        ErrorHandler.handleException(const ApiException(404, 'Not found')),
      );
    }
    if (path == 'user/getAllUser') {
      return right({'success': 200, 'data': usersPayload} as T);
    }
    return right({'success': 200, 'data': []} as T);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _superAdmin = User(
  id: '1',
  email: 'sa@evergreen.com',
  name: 'Anita SuperAdmin',
  role: UserRole.superAdmin,
);

const _egManager = User(
  id: '2',
  email: 'mgr@evergreen.com',
  name: 'Rohan EG Manager',
  role: UserRole.manager,
);

const _acmeManager = User(
  id: '3',
  email: 'cm@acme.com',
  name: 'Priya Company Manager',
  role: UserRole.clientAdmin,
  companies: [UserCompany(id: 10, name: 'Acme Cold', branchName: 'Hyderabad')],
);

const _acmeClient = User(
  id: '4',
  email: 'poc@acme.com',
  name: 'Kiran Client',
  role: UserRole.client,
  companies: [UserCompany(id: 10, name: 'Acme Cold', branchName: 'Hyderabad')],
);

const _betaClient = User(
  id: '5',
  email: 'poc@beta.com',
  name: 'Meera Beta Client',
  role: UserRole.client,
  companies: [UserCompany(id: 20, name: 'Beta Corp', branchName: 'Bangalore')],
);

const _tech = User(
  id: '6',
  email: 'tech@evergreen.com',
  name: 'Suresh Tech',
  role: UserRole.technician,
);

const _inactiveAdmin = User(
  id: '7',
  email: 'old@evergreen.com',
  name: 'Inactive Manager',
  role: UserRole.manager,
  isActive: false,
);

void main() {
  setUpAll(() => EnvironmentConfig.initialize(Environment.dev));

  group('Messaging RBAC & role navigation', () {
    test('allows only Super Admin, EG Manager, Company Manager, and Client', () {
      for (final allowed in [
        UserRole.superAdmin,
        UserRole.manager,
        UserRole.clientAdmin,
        UserRole.client,
      ]) {
        expect(Permissions.canUseMessaging(allowed), isTrue, reason: '$allowed');
        expect(
          Permissions.canAccessRoute(allowed, Routes.messages),
          isTrue,
          reason: '$allowed',
        );
        expect(
          WebSideNav.entriesFor(allowed).any((e) => e.route == Routes.messages),
          isTrue,
          reason: 'Web nav missing Messages for $allowed',
        );
      }

      for (final blocked in [
        UserRole.seniorTechnician,
        UserRole.technician,
        UserRole.coldRoomTechnician,
      ]) {
        expect(Permissions.canUseMessaging(blocked), isFalse, reason: '$blocked');
        expect(
          Permissions.canAccessRoute(blocked, Routes.messages),
          isFalse,
          reason: '$blocked',
        );
        expect(
          WebSideNav.entriesFor(blocked).any((e) => e.route == Routes.messages),
          isFalse,
          reason: 'Web nav leaked Messages for $blocked',
        );
      }
      expect(WebModuleFrame.shouldShowBackButton(Routes.messages), isFalse);
    });

    testWidgets('AppDrawer shows Messages for clientAdmin and hides for technician',
        (tester) async {
      final router = GoRouter(
        initialLocation: Routes.home,
        routes: [
          GoRoute(
            path: Routes.home,
            builder: (_, __) => const Scaffold(body: AppDrawer()),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(_acmeManager),
            currentUserRoleProvider.overrideWithValue(UserRole.clientAdmin),
            drawerCompaniesCountProvider.overrideWithValue(1),
            drawerUsersCountProvider.overrideWith((ref) async => 2),
          ],
          child: MaterialApp.router(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Messages'), findsOneWidget);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(_tech),
            currentUserRoleProvider.overrideWithValue(UserRole.technician),
            drawerCompaniesCountProvider.overrideWithValue(0),
            drawerUsersCountProvider.overrideWith((ref) async => 0),
          ],
          child: MaterialApp.router(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Messages'), findsNothing);
      expect(WebModuleFrame.shouldShowBackButton(Routes.messages), isFalse);
    });
  });

  group('Text-only & peer eligibility rules', () {
    test('validateTextOnlyMessage accepts plain text and rejects blank / over-limit',
        () {
      expect(validateTextOnlyMessage('   \n\t ').error, 'Please enter a message');
      expect(
        validateTextOnlyMessage('Hello\x00 World\r\nNext line').text,
        'Hello World\nNext line',
      );
      expect(
        validateTextOnlyMessage('a' * (maxTextMessageLength + 1)).error,
        contains('$maxTextMessageLength'),
      );
      expect(WebModuleFrame.shouldShowBackButton(Routes.messages), isFalse);
    });

    test('isMessagingPeerEligible enforces 4-role isolation and company boundaries',
        () {
      // Super Admin / EG Manager see all 4 roles, never technicians/inactive.
      expect(isMessagingPeerEligible(_superAdmin, _egManager), isTrue);
      expect(isMessagingPeerEligible(_superAdmin, _acmeManager), isTrue);
      expect(isMessagingPeerEligible(_superAdmin, _acmeClient), isTrue);
      expect(isMessagingPeerEligible(_superAdmin, _tech), isFalse);
      expect(isMessagingPeerEligible(_superAdmin, _inactiveAdmin), isFalse);

      // Company Manager & Client see Super Admin, EG Manager, and own company only.
      expect(isMessagingPeerEligible(_acmeManager, _superAdmin), isTrue);
      expect(isMessagingPeerEligible(_acmeManager, _egManager), isTrue);
      expect(isMessagingPeerEligible(_acmeManager, _acmeClient), isTrue);
      expect(isMessagingPeerEligible(_acmeManager, _betaClient), isFalse);
      expect(isMessagingPeerEligible(_acmeManager, _tech), isFalse);

      expect(isMessagingPeerEligible(_acmeClient, _superAdmin), isTrue);
      expect(isMessagingPeerEligible(_acmeClient, _egManager), isTrue);
      expect(isMessagingPeerEligible(_acmeClient, _acmeManager), isTrue);
      expect(isMessagingPeerEligible(_acmeClient, _betaClient), isFalse);
      expect(isMessagingPeerEligible(_acmeClient, _tech), isFalse);
      expect(WebModuleFrame.shouldShowBackButton(Routes.messages), isFalse);
    });
  });

  group('MessagingRepository text-only conversation persistence', () {
    test('supports full two-way chat across the 4 roles and tracks unread',
        () async {
      final store = _InMemoryKeyValueStore();
      final api = _FakeApiClient(
        usersPayload: [
          {
            'id': 1,
            'name': 'Anita SuperAdmin',
            'email': 'sa@evergreen.com',
            'access_level': 'eg_super_admin',
            'is_active': true,
          },
          {
            'id': 2,
            'name': 'Rohan EG Manager',
            'email': 'mgr@evergreen.com',
            'access_level': 'eg_admin',
            'is_active': true,
          },
          {
            'id': 3,
            'name': 'Priya Company Manager',
            'email': 'cm@acme.com',
            'access_level': 'client_admin',
            'is_active': true,
            'companies': [
              {'id': 10, 'name': 'Acme Cold', 'branch_name': 'Hyderabad'},
            ],
          },
          {
            'id': 4,
            'name': 'Kiran Client',
            'email': 'poc@acme.com',
            'access_level': 'client',
            'is_active': true,
            'companies': [
              {'id': 10, 'name': 'Acme Cold', 'branch_name': 'Hyderabad'},
            ],
          },
          {
            'id': 6,
            'name': 'Suresh Tech',
            'email': 'tech@evergreen.com',
            'access_level': 'technician',
            'is_active': true,
          },
        ],
      );
      final repo = MessagingRepository(
        api: api,
        evergreenRepo: EvergreenRepository(api),
        store: store,
      );

      final cmContacts = await repo.fetchEligibleContacts(_acmeManager);
      expect(cmContacts.map((c) => c.id), containsAll(['1', '2', '4']));
      expect(cmContacts.map((c) => c.id), isNot(contains('6')));

      // Company Manager sends a text message to EG Manager.
      await repo.sendTextMessage(
        currentUser: _acmeManager,
        recipient: MessagingParticipant.fromUser(_egManager),
        rawText: 'Need urgent chiller inspection',
      );

      // Client (POC) sends a message to Super Admin.
      await repo.sendTextMessage(
        currentUser: _acmeClient,
        recipient: MessagingParticipant.fromUser(_superAdmin),
        rawText: 'Please confirm AMC renewal status',
      );

      // EG Manager checks conversations and sees unread message from Company Manager.
      final mgrContacts = await repo.fetchEligibleContacts(_egManager);
      final mgrConvs = await repo.fetchConversations(
        _egManager,
        contacts: mgrContacts,
      );
      expect(mgrConvs.length, 1);
      expect(mgrConvs.first.participant.id, '3');
      expect(mgrConvs.first.unreadCount, 1);
      expect(
        mgrConvs.first.lastMessage?.text,
        'Need urgent chiller inspection',
      );

      // Mark read resets unread to 0, then reply.
      await repo.markConversationRead(
        _egManager,
        MessagingParticipant.fromUser(_acmeManager),
      );
      final updatedConvs = await repo.fetchConversations(
        _egManager,
        contacts: mgrContacts,
      );
      expect(updatedConvs.first.unreadCount, 0);

      await repo.sendTextMessage(
        currentUser: _egManager,
        recipient: MessagingParticipant.fromUser(_acmeManager),
        rawText: 'Assigned a Hyderabad engineer for tomorrow 10 AM.',
      );
      final thread = await repo.fetchThread(
        _acmeManager,
        MessagingParticipant.fromUser(_egManager),
      );
      expect(thread.map((m) => m.text).toList(), [
        'Need urgent chiller inspection',
        'Assigned a Hyderabad engineer for tomorrow 10 AM.',
      ]);

      // Refuses sending to a technician or blank text.
      await expectLater(
        () => repo.sendTextMessage(
          currentUser: _acmeManager,
          recipient: MessagingParticipant.fromUser(_tech),
          rawText: 'Hi',
        ),
        throwsA(isA<RepositoryException>()),
      );
      await expectLater(
        () => repo.sendTextMessage(
          currentUser: _acmeManager,
          recipient: MessagingParticipant.fromUser(_egManager),
          rawText: '   ',
        ),
        throwsA(isA<RepositoryException>()),
      );
      expect(WebModuleFrame.shouldShowBackButton(Routes.messages), isFalse);
    });
  });

  group('MessagesScreen UI (Web & Mobile)', () {
    Widget wrapScreen({
      required User user,
      required MessagingRepository repo,
      required bool isWeb,
    }) {
      return ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(user),
          currentUserRoleProvider.overrideWithValue(user.role),
          messagingRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          home: Scaffold(body: MessagesScreen(isWebOverride: isWeb)),
        ),
      );
    }

    MessagingRepository makeRepo(_InMemoryKeyValueStore store) {
      final api = _FakeApiClient(
        usersPayload: [
          {
            'id': 1,
            'name': 'Anita SuperAdmin',
            'email': 'sa@evergreen.com',
            'access_level': 'eg_super_admin',
            'is_active': true,
          },
          {
            'id': 2,
            'name': 'Rohan EG Manager',
            'email': 'mgr@evergreen.com',
            'access_level': 'eg_admin',
            'is_active': true,
          },
          {
            'id': 3,
            'name': 'Priya Company Manager',
            'email': 'cm@acme.com',
            'access_level': 'client_admin',
            'is_active': true,
            'companies': [
              {'id': 10, 'name': 'Acme Cold', 'branch_name': 'Hyderabad'},
            ],
          },
          {
            'id': 4,
            'name': 'Kiran Client',
            'email': 'poc@acme.com',
            'access_level': 'client',
            'is_active': true,
            'companies': [
              {'id': 10, 'name': 'Acme Cold', 'branch_name': 'Hyderabad'},
            ],
          },
          {
            'id': 6,
            'name': 'Suresh Tech',
            'email': 'tech@evergreen.com',
            'access_level': 'technician',
            'is_active': true,
          },
        ],
      );
      return MessagingRepository(
        api: api,
        evergreenRepo: EvergreenRepository(api),
        store: store,
      );
    }

    testWidgets('web desktop split view sends text-only message without media controls',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final store = _InMemoryKeyValueStore();
      await tester.pumpWidget(
        wrapScreen(user: _acmeManager, repo: makeRepo(store), isWeb: true),
      );
      await tester.pumpAndSettle();

      // Eligible peers shown, technician excluded.
      expect(find.text('Anita SuperAdmin'), findsOneWidget);
      expect(find.text('Rohan EG Manager'), findsOneWidget);
      expect(find.text('Kiran Client'), findsOneWidget);
      expect(find.text('Suresh Tech'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('messages-contact-2')));
      await tester.pumpAndSettle();

      expect(find.text('Text Only'), findsWidgets);
      expect(find.byIcon(Icons.attach_file), findsNothing);
      expect(find.byIcon(Icons.camera_alt_outlined), findsNothing);
      expect(find.byIcon(Icons.image_outlined), findsNothing);

      // Empty send shows validation.
      await tester.tap(find.byKey(const ValueKey('messages-send-button')));
      await tester.pump();
      expect(find.text('Please enter a message'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('messages-text-input')),
        'Unit 2 compressor check needed',
      );
      await tester.tap(find.byKey(const ValueKey('messages-send-button')));
      await tester.pumpAndSettle();

      expect(find.text('Unit 2 compressor check needed'), findsWidgets);
      expect(WebModuleFrame.shouldShowBackButton(Routes.messages), isFalse);
    });

    testWidgets('mobile master-detail opens thread and returns to conversation list',
        (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final store = _InMemoryKeyValueStore();
      final repo = makeRepo(store);
      await repo.fetchEligibleContacts(_superAdmin);

      await tester.pumpWidget(
        wrapScreen(user: _acmeClient, repo: repo, isWeb: false),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('messages-contact-1')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('messages-text-input')),
        'Hello Super Admin from Client',
      );
      await tester.tap(find.byKey(const ValueKey('messages-send-button')));
      await tester.pumpAndSettle();

      expect(find.text('Hello Super Admin from Client'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('messages-mobile-back-button')));
      await tester.pumpAndSettle();
      expect(find.text('RECENT CHATS'), findsOneWidget);
      expect(WebModuleFrame.shouldShowBackButton(Routes.messages), isFalse);
    });

    testWidgets(
        'Ajay with eg_super_admin shows as Super Admin (not EG Manager) across all logins',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final store = _InMemoryKeyValueStore();
      // Simulate stale directory cache + stale message role from an earlier run.
      await store.write(
        'evergreen_messaging_directory_v1',
        '[{"id":"99","name":"Ajay","role":"manager","email":"","phone":"","branchName":"","companies":[],"isActive":true}]',
      );
      await store.write(
        'evergreen_text_messages_v1',
        '[{"id":"m1","conversationId":"direct:4:99","senderId":"99","senderName":"Ajay","senderRole":"manager","recipientId":"4","text":"Hello from Ajay","createdAt":"2026-12-19T08:00:00Z","isRead":false}]',
      );

      final ajayTask = ServiceTask.fromJson({
        'id': 501,
        'status': 'open',
        'manager': {
          'id': 99,
          'name': 'Ajay',
          'phone': '9876543210',
          'access_level': 'eg_super_admin',
        },
        'task': {
          'id': 501,
          'ticket_no': 'TKT-501',
          'name': 'Inspection',
          'status': 'open',
        },
      });

      final repoForClient = MessagingRepository(
        api: _FakeApiClient(),
        evergreenRepo: EvergreenRepository(_FakeApiClient()),
        store: store,
        readCachedTasks: () => [ajayTask],
      );

      final clientContacts = await repoForClient.fetchEligibleContacts(_acmeClient);
      final ajayContact = clientContacts.firstWhere((c) => c.id == '99');
      expect(ajayContact.role, UserRole.superAdmin);
      expect(messagingRoleLabel(ajayContact.role), 'Super Admin');

      await tester.pumpWidget(
        wrapScreen(user: _acmeClient, repo: repoForClient, isWeb: true),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ajay'), findsOneWidget);
      expect(find.text('Super Admin'), findsWidgets);
      expect(find.text('Ajay • EG Manager'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('messages-contact-99')));
      await tester.pumpAndSettle();

      expect(find.text('Ajay • Super Admin'), findsOneWidget);
      expect(find.text('Ajay • EG Manager'), findsNothing);
    });
  });

  group('Super Admin backend alias normalization', () {
    test('normalizes eg_super_admin / super_admin across models', () {
      expect(
        User.fromBackend({
          'id': 99,
          'name': 'Ajay',
          'role': 'super_admin',
        }).role,
        UserRole.superAdmin,
      );
      expect(
        TaskPerson.fromJson({
          'id': 99,
          'name': 'Ajay',
          'access_level': 'eg_super_admin',
        })?.accessLevel,
        'eg_super_admin',
      );
      expect(
        MessagingParticipant.fromJson({
          'id': 99,
          'name': 'Ajay',
          'role': 'eg_super_admin',
        }).role,
        UserRole.superAdmin,
      );
      expect(
        ChatMessage.fromJson({
          'id': '1',
          'sender_id': '99',
          'recipient_id': '4',
          'sender_name': 'Ajay',
          'sender_access_level': 'super_admin',
          'text': 'Hi',
        }).senderRole,
        UserRole.superAdmin,
      );
    });

    test('resolves Ajay to Super Admin via timeline when task.manager omits access_level',
        () async {
      final store = _InMemoryKeyValueStore();
      await store.write(
        'evergreen_messaging_directory_v1',
        '[{"id":"99","name":"Ajay","role":"manager","email":"","phone":"","branchName":"","companies":[],"isActive":true}]',
      );
      final bareManagerTask = ServiceTask.fromJson({
        'id': 701,
        'status': 'open',
        'manager': {'id': 99, 'name': 'Ajay', 'phone': '9876543210'},
        'task': {'id': 701, 'ticket_no': 'TKT-701', 'name': 'Check'},
      });

      final repo = MessagingRepository(
        api: _FakeApiClient(),
        evergreenRepo: EvergreenRepository(_FakeApiClient()),
        store: store,
        fetchTasksFallback: () async => [bareManagerTask],
        fetchTaskTimeline: (taskId) async => [
          TaskEvent(
            id: 1,
            type: TaskEventType.assigned,
            actorId: 99,
            actorName: 'Ajay',
            actorRole: 'eg_super_admin',
            at: DateTime(2026, 12, 19, 10),
          ),
        ],
      );

      for (final actor in [_acmeClient, _acmeManager, _egManager]) {
        final contacts = await repo.fetchEligibleContacts(actor);
        final ajay = contacts.firstWhere((c) => c.id == '99');
        expect(
          ajay.role,
          UserRole.superAdmin,
          reason: '${actor.role} must see Ajay as Super Admin',
        );
      }
    });
  });
}
