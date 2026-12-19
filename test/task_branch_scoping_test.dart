import 'package:dio/dio.dart';
import 'package:evergreen/core/config/environment_config.dart';
import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/errors/failures.dart';
import 'package:evergreen/core/models/backend_models.dart' hide TaskStatus;
import 'package:evergreen/core/network/api_client.dart';
import 'package:evergreen/features/amcs/data/amc_provider.dart';
import 'package:evergreen/features/amcs/presentation/screens/add_task_screen.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/branches/data/branch_provider.dart';
import 'package:evergreen/features/branches/domain/branch.dart';
import 'package:evergreen/features/notifications/data/notifications_provider.dart';
import 'package:evergreen/features/notifications/data/web_notification_watcher.dart';
import 'package:evergreen/features/tasks/data/task_provider.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:evergreen/features/tasks/presentation/screens/create_individual_task_screen.dart';
import 'package:evergreen/features/tasks/presentation/widgets/task_workflow.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingApi implements ApiClient {
  final List<(String path, Map<String, dynamic> data)> posts = [];
  List<Map<String, dynamic>> rawTasks = [];

  @override
  Future<Either<Failure, T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
    T Function(dynamic data)? parser,
  }) async {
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
    final map = data is Map<String, dynamic>
        ? Map<String, dynamic>.from(data)
        : <String, dynamic>{};
    posts.add((path, map));
    if (path == 'user/getAllTasks') {
      return right({'success': 200, 'data': rawTasks} as T);
    }
    return right({'success': 200, 'data': {'id': 901}} as T);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeNotificationsRepo implements NotificationsRepository {
  List<NotificationEntry> items = [];

  @override
  Future<int> getUnreadCount() async =>
      items.where((e) => !e.notification.isRead).length;

  @override
  Future<(List<NotificationEntry>, bool, int?)> getPage(int page) async =>
      (List.of(items), false, items.length);

  @override
  Future<void> markRead({List<int>? ids}) async {}
}

TaskItem _branchTask({
  required int id,
  required String name,
  String branchName = '',
  String? location,
  String? address,
  TaskPerson? technician,
}) {
  return TaskItem.fromService(
    ServiceTask.fromJson({
      'id': id * 10,
      'status': 'open',
      'technician': technician == null
          ? null
          : {'id': technician.id, 'name': technician.name, 'phone': ''},
      'task': {
        'id': id,
        'ticket_no': 'EG-$id',
        'name': name,
        'description': '$name desc',
        'priority': 'high',
        'approval': 'approved',
        'created_at': '2026-12-18T10:00:00Z',
        if (location != null) 'location': location,
        if (address != null) 'address': address,
        if (branchName.isNotEmpty) 'branch_name': branchName,
        'equipment': branchName.isEmpty
            ? null
            : {
                'id': 50 + id,
                'name': 'Chiller $id',
                'eg_serial_number': 'EG-EQ-$id',
                'company_link': 10 + id,
                'company': {
                  'id': 10 + id,
                  'name': 'Acme',
                  'branch_name': branchName,
                },
              },
      },
    }),
  );
}

const _hydTech = User(
  id: '11',
  email: 'hyd@example.com',
  name: 'Harish Hyd',
  role: UserRole.technician,
  branchName: 'Hyderabad',
);

const _hydLocationTech = User(
  id: '12',
  email: 'hyd2@example.com',
  name: 'Kiran HYD',
  role: UserRole.seniorTechnician,
  location: 'HYD',
);

const _blrTech = User(
  id: '21',
  email: 'blr@example.com',
  name: 'Bala Bengaluru',
  role: UserRole.technician,
  branchName: 'Bangalore',
);

const _blrSpellingTech = User(
  id: '22',
  email: 'blr2@example.com',
  name: 'Vikram Bengalore',
  role: UserRole.technician,
  location: 'Bengalore',
);

void main() {
  setUpAll(() {
    EnvironmentConfig.initialize(Environment.dev);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Branch & location normalization', () {
    test('normalizes Hyderabad and Bangalore variants identically', () {
      expect(normalizeBranchLocationKey('HYderabad'), 'hyderabad');
      expect(normalizeBranchLocationKey('HYD'), 'hyderabad');
      expect(normalizeBranchLocationKey('Bangalore'), 'bangalore');
      expect(normalizeBranchLocationKey('Bengaluru'), 'bangalore');
      expect(normalizeBranchLocationKey('Bengalore'), 'bangalore');
      expect(normalizeBranchLocationKey('BLR'), 'bangalore');
    });

    test('honors edited city location over locked company branch on edit task',
        () {
      final edited = _branchTask(
        id: 1,
        name: 'Chiller Repair',
        branchName: 'Hyderabad',
        location: 'Whitefield, Benglore',
      );
      // Even though company was Hyderabad, task.location edited to Benglore:
      final edited2 = _branchTask(
        id: 2,
        name: 'Chiller Repair 2',
        branchName: 'Hyderabad',
        location: 'Bengalore',
      );
      expect(edited.resolveBranchKey(), 'bangalore');
      expect(edited2.resolveBranchKey(), 'bangalore');
    });
  });

  group('Task board & dashboard branch visibility (web & mobile)', () {
    final hydOpen = _branchTask(
      id: 101,
      name: 'HYd Plant Issue',
      branchName: 'Hyderabad',
      location: 'Chiller Block A',
    );
    final blrOpen = _branchTask(
      id: 102,
      name: 'BLR Plant Issue',
      branchName: 'Bangalore',
      location: 'Basement 2',
    );
    final editedToBlr = _branchTask(
      id: 103,
      name: 'Moved To Bangalore',
      branchName: 'Hyderabad',
      location: 'Bengalore',
    );

    test('scopeTasksForUserBoard filters open tickets by branch on both web and mobile',
        () {
      final all = [hydOpen, blrOpen, editedToBlr];

      for (final isWeb in [true, false]) {
        final hydBoard = scopeTasksForUserBoard(
          all,
          user: _hydTech,
          role: _hydTech.role,
          isWeb: isWeb,
        );
        expect(hydBoard.map((t) => t.taskId), [101], reason: 'isWeb=$isWeb');

        final blrBoard = scopeTasksForUserBoard(
          all,
          user: _blrSpellingTech,
          role: _blrSpellingTech.role,
          isWeb: isWeb,
        );
        expect(
          blrBoard.map((t) => t.taskId),
          [102, 103],
          reason: 'isWeb=$isWeb',
        );
      }
    });
  });

  group('Notifications & WebNotificationWatcher branch scoping', () {
    test('isNotificationVisibleToUser scopes task create/edit triggers by branch',
        () {
      final hydTask = _branchTask(
        id: 301,
        name: 'Hyd Issue',
        branchName: 'Hyderabad',
      );
      final blrTask = _branchTask(
        id: 302,
        name: 'Blr Issue',
        branchName: 'Bangalore',
      );
      final tasksById = {301: hydTask, 302: blrTask};

      final hydNotif = NotificationEntry(
        const AppNotification(
          id: 1,
          title: 'New Task Created',
          description: 'Chiller fault raised',
          taskId: 301,
        ),
      );
      final blrNotif = NotificationEntry(
        const AppNotification(
          id: 2,
          title: 'Task Updated',
          description: 'Task #302 updated',
          taskId: 302,
        ),
      );
      final textOnlyHydNotif = NotificationEntry(
        AppNotification.fromJson({
          'id': 3,
          'title': 'New Task Created',
          'description': 'Chiller down in HYderabad branch',
          'task_link': 999,
        }),
      );

      expect(
        isNotificationVisibleToUser(
          hydNotif,
          user: _hydLocationTech,
          role: UserRole.technician,
          tasksById: tasksById,
        ),
        isTrue,
      );
      expect(
        isNotificationVisibleToUser(
          blrNotif,
          user: _hydLocationTech,
          role: UserRole.technician,
          tasksById: tasksById,
        ),
        isFalse,
      );
      expect(
        isNotificationVisibleToUser(
          blrNotif,
          user: _blrSpellingTech,
          role: UserRole.technician,
          tasksById: tasksById,
        ),
        isTrue,
      );
      expect(
        isNotificationVisibleToUser(
          textOnlyHydNotif,
          user: _blrTech,
          role: UserRole.technician,
        ),
        isFalse,
      );
    });

    testWidgets(
        'WebNotificationWatcher refreshes edited task and suppresses mismatched branch popups',
        (tester) async {
      final repo = _FakeNotificationsRepo();
      var serverTasks = [
        _branchTask(
          id: 401,
          name: 'Editable Task',
          branchName: 'Hyderabad',
        ).source!,
      ];
      final popups = <String>[];
      late WidgetRef ref;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(_hydTech),
            currentUserRoleProvider.overrideWithValue(UserRole.technician),
            notificationsRepositoryProvider.overrideWithValue(repo),
            tasksProvider.overrideWith((ref) async => serverTasks),
          ],
          child: Consumer(
            builder: (context, r, _) {
              ref = r;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      await ref.read(tasksProvider.future);

      final watcher = WebNotificationWatcher(
        ref,
        popupEnabled: () async => true,
        showPopup: (title, body, tag, taskId) => popups.add(title),
      );

      repo.items = [];
      await watcher.checkNow(force: true);
      expect(popups, isEmpty);

      // Admin edits task 401 from Hyderabad to Bangalore and adds notifications
      // for both task 401 (now Bangalore) and task 402 (Hyderabad).
      serverTasks = [
        _branchTask(
          id: 401,
          name: 'Editable Task',
          branchName: 'Hyderabad',
          location: 'Bangalore',
        ).source!,
        _branchTask(
          id: 402,
          name: 'Hyd Task',
          branchName: 'Hyderabad',
        ).source!,
      ];
      repo.items = [
        const NotificationEntry(
          AppNotification(
            id: 10,
            title: 'Bangalore Edited Task',
            description: 'Task #401 location updated',
            taskId: 401,
            isRead: false,
          ),
        ),
        const NotificationEntry(
          AppNotification(
            id: 11,
            title: 'Hyderabad New Task',
            description: 'Task #402 created',
            taskId: 402,
            isRead: false,
          ),
        ),
      ];

      await watcher.checkNow();
      expect(popups, ['Hyderabad New Task']);
      final unreadCount = await ref.read(unreadNotificationsCountProvider.future);
      expect(unreadCount, 1);
    });
  });

  group('TechnicianChoices & TaskActions.assign branch enforcement', () {
    final hydTask = _branchTask(
      id: 501,
      name: 'Hyd Chiller',
      branchName: 'Hyderabad',
    );
    final blrTask = _branchTask(
      id: 502,
      name: 'Blr Chiller',
      branchName: 'Bangalore',
    );

    testWidgets('TechnicianChoices shows only Hyderabad techs for Hyderabad task',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.manager),
            techniciansProvider.overrideWith(
              (ref) async => const [
                _hydTech,
                _hydLocationTech,
                _blrTech,
                _blrSpellingTech,
              ],
            ),
            technicianStatsProvider.overrideWithValue(const []),
            branchesProvider.overrideWith(
              (ref) async => const [
                Branch(id: 1, name: 'Hyderabad', isActive: true),
                Branch(id: 2, name: 'Bangalore', isActive: true),
              ],
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: TechnicianChoices(
                task: hydTask,
                builder: (techs, _) => Column(
                  children: [for (final t in techs) Text(t.name)],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Harish Hyd'), findsOneWidget);
      expect(find.text('Kiran HYD'), findsOneWidget);
      expect(find.text('Bala Bengaluru'), findsNothing);
      expect(find.text('Vikram Bengalore'), findsNothing);
    });

    test('TaskActions.assign rejects technician from another branch', () async {
      final api = _RecordingApi();
      final container = ProviderContainer(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          techniciansProvider.overrideWith(
            (ref) async => const [_hydTech, _blrTech],
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(techniciansProvider.future);

      await expectLater(
        () => container.read(taskActionsProvider).assign(blrTask, 11),
        throwsA(isA<RepositoryException>()),
      );
      expect(api.posts.where((p) => p.$1 == 'user/assignTechnician'), isEmpty);

      await container.read(taskActionsProvider).assign(blrTask, 21);
      expect(
        api.posts.where((p) => p.$1 == 'user/assignTechnician').length,
        1,
      );
    });
  });

  group('AddTaskScreen & CreateIndividualTaskScreen send branch_name', () {
    testWidgets('AddTaskScreen sends branch_name on create', (tester) async {
      tester.view.physicalSize = const Size(1280, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final api = _RecordingApi()
        ..rawTasks = [
          {
            'id': 77,
            'status': 'open',
            'task': {
              'id': 901,
              'ticket_no': 'EG-901',
              'name': 'Compressor noise',
              'equipment': {'id': 42, 'name': 'Walk-in Freezer'},
            },
          },
        ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiClientProvider.overrideWithValue(api),
            currentUserProvider.overrideWithValue(
              const User(
                id: '5',
                email: 'mgr@example.com',
                name: 'Manager',
                role: UserRole.manager,
              ),
            ),
            companiesProvider.overrideWith(
              (ref) async => const [
                Company(
                  id: 10,
                  name: 'Acme Cold Storage',
                  branchName: 'Hyderabad',
                  serviceType: CompanyServiceType.amc,
                ),
              ],
            ),
            equipmentsProvider(10).overrideWith(
              (ref) async => const [
                Equipment(
                  id: 42,
                  name: 'Walk-in Freezer',
                  egSerialNumber: 'EG-42',
                  companyId: 10,
                ),
              ],
            ),
            activeTaskForEquipmentProvider(42).overrideWith(
              (ref) async => null,
            ),
            issueTypesProvider.overrideWith(
              (ref) async => const [IssueType(id: 2, name: 'Cooling')],
            ),
            branchesProvider.overrideWith(
              (ref) async => const [
                Branch(id: 1, name: 'Hyderabad', isActive: true),
                Branch(id: 2, name: 'Bangalore', isActive: true),
              ],
            ),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: AddTaskScreen(
              companyId: '10',
              companyName: 'Acme Cold Storage',
              preselectEquipmentId: 42,
              isWebOverride: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('create-task-issue-type-field')),
        'Cooling',
      );
      await tester.enterText(
        find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              w.decoration?.hintText == 'Enter subject',
        ),
        'Compressor noise',
      );
      final submitBtn = find.text('Create').last;
      await tester.ensureVisible(submitBtn);
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      final createCall =
          api.posts.where((p) => p.$1 == 'user/createTask').first;
      expect(createCall.$2['branch_name'], 'Hyderabad');
    });

    testWidgets('CreateIndividualTaskScreen exposes Branch selector and sends branch_name',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final api = _RecordingApi()
        ..rawTasks = [
          {
            'id': 88,
            'status': 'open',
            'task': {
              'id': 902,
              'ticket_no': 'EG-902',
              'name': 'Chiller leak',
              'contact_name': 'Suresh',
              'contact_phone': '9876543210',
              'address': '12 Indiranagar',
              'branch_name': 'Bangalore',
            },
          },
        ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiClientProvider.overrideWithValue(api),
            currentUserProvider.overrideWithValue(
              const User(
                id: '1',
                email: 'admin@example.com',
                name: 'Super Admin',
                role: UserRole.superAdmin,
              ),
            ),
            issueTypesProvider.overrideWith(
              (ref) async => const [IssueType(id: 2, name: 'Leakage')],
            ),
            branchesProvider.overrideWith(
              (ref) async => const [
                Branch(id: 1, name: 'Hyderabad', isActive: true),
                Branch(id: 2, name: 'Bangalore', isActive: true),
              ],
            ),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CreateIndividualTaskScreen(isWebOverride: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Enter person name'),
        'Suresh',
      );
      await tester.enterText(
        find.byKey(const ValueKey('create-individual-task-phone-field')),
        '9876543210',
      );
      await tester.tap(
        find.byKey(const ValueKey('create-individual-task-branch-field')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bangalore').last);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Enter address'),
        '12 Indiranagar',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Enter task title'),
        'Chiller leak',
      );

      final createBtn =
          find.byKey(const ValueKey('individual-task-save-button'));
      await tester.ensureVisible(createBtn);
      await tester.tap(createBtn);
      await tester.pumpAndSettle();

      final createCall =
          api.posts.where((p) => p.$1 == 'user/createTask').first;
      expect(createCall.$2['branch_name'], 'Bangalore');
    });
  });
}
