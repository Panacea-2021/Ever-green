import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/errors/failures.dart';
import 'package:evergreen/core/models/backend_models.dart' as backend;
import 'package:evergreen/core/router/routes.dart';
import 'package:evergreen/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/auth/domain/repositories/auth_repository.dart';
import 'package:evergreen/features/notifications/data/notifications_provider.dart';
import 'package:evergreen/features/tasks/data/task_provider.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:evergreen/features/tasks/presentation/screens/create_individual_task_screen.dart';
import 'package:evergreen/features/tasks/presentation/screens/task_details_screen.dart';
import 'package:evergreen/features/users/data/user_provider.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:evergreen/web/widgets/web_module_frame.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';

class _FakeAuthRepository implements AuthRepository {
  _FakeAuthRepository([this._user]);

  final User? _user;

  @override
  Future<bool> isAuthenticated() async => _user != null;

  @override
  Future<Either<Failure, User>> getCurrentUser() async {
    final user = _user;
    if (user != null) return Right(user);
    return const Left(AuthenticationFailure(message: 'Unauthenticated'));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _AuthNotifier extends AuthStateNotifier {
  _AuthNotifier(super.ref, User user) {
    state = AuthState(status: AuthStatus.authenticated, user: user);
  }
}

class _FakeRepo implements EvergreenRepository {
  final List<String> createdIssueTypes = [];

  @override
  Future<backend.IssueType?> createIssueType(String name) async {
    createdIssueTypes.add(name);
    return backend.IssueType(id: 99, name: name);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingTaskActions extends TaskActions {
  _RecordingTaskActions(super.ref);

  TaskItem? updatedTask;
  String? updatedName;
  String? updatedCompanyName;
  String? updatedContactName;
  String? updatedContactPhone;
  String? updatedAddress;
  String? updatedDescription;
  backend.IssueType? updatedIssueType;
  int createIndividualCalls = 0;
  String? createdCompanyName;
  String? createdContactPhone;
  backend.IssueType? createdIssueType;

  @override
  Future<void> update(
    TaskItem t, {
    String? name,
    String? description,
    backend.IssueType? issueType,
    String? issueTypeName,
    int? equipmentId,
    String? location,
    String? branchName,
    TaskPriority? priority,
    DateTime? dueDate,
    String? companyName,
    String? contactName,
    String? contactPhone,
    String? address,
    List imageFiles = const [],
    List<String>? retainedImages,
  }) async {
    updatedTask = t;
    updatedName = name;
    updatedDescription = description;
    updatedIssueType = issueType;
    updatedCompanyName = companyName;
    updatedContactName = contactName;
    updatedContactPhone = contactPhone;
    updatedAddress = address;
  }

  @override
  Future<void> createIndividual({
    required String name,
    required String description,
    backend.IssueType? issueType,
    String? issueTypeName,
    TaskPriority? priority,
    String? companyName,
    String? branchName,
    required String contactName,
    required String contactPhone,
    required String address,
    List imageFiles = const [],
  }) async {
    createIndividualCalls++;
    createdCompanyName = companyName;
    createdContactPhone = contactPhone;
    createdIssueType = issueType;
  }
}

TaskItem _individualTask({int id = 505}) {
  final serviceTask = backend.ServiceTask.fromJson({
    'id': id * 10,
    'status': 'open',
    'updated_at': '2026-10-03T12:00:00Z',
    'task': {
      'id': id,
      'ticket_no': 'IND-$id',
      'name': 'Walk-in freezer cooling',
      'description': 'Thermostat erratic',
      'call_type': 'breakdown',
      'priority': 'high',
      'approval': 'approved',
      'company_name': 'Polar Foods Pvt Ltd',
      'contact_name': 'Ramesh Kumar',
      'contact_phone': '9876543210',
      'address': '12 MG Road, Hyderabad',
      'issue_type': {'id': 2, 'name': 'Cooling'},
      'created_at': '2026-10-01T10:00:00Z',
    },
  });
  return TaskItem.fromService(serviceTask);
}

void main() {
  testWidgets(
      'CreateIndividualTaskScreen edit mode shows Update Individual Task, bottom Save, prefills fields, and calls update',
      (tester) async {
    final task = _individualTask();
    late _RecordingTaskActions recorder;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.manager),
          evergreenRepositoryProvider.overrideWithValue(_FakeRepo()),
          issueTypesProvider.overrideWith(
            (ref) async => const [backend.IssueType(id: 2, name: 'Cooling')],
          ),
          taskActionsProvider.overrideWith((ref) {
            recorder = _RecordingTaskActions(ref);
            return recorder;
          }),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CreateIndividualTaskScreen(
            isEdit: true,
            editTask: task,
            editTaskId: task.id,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Update Individual Task'), findsOneWidget);
    expect(find.text('Create Individual Task'), findsNothing);
    expect(find.text('Person Name *'), findsOneWidget);
    expect(find.text('Company Name'), findsOneWidget);
    expect(find.text('Mobile Number *'), findsOneWidget);
    expect(find.text('Address *'), findsOneWidget);
    expect(find.text('Issue Type *'), findsOneWidget);
    expect(find.text('Cooling'), findsOneWidget);
    expect(find.text('Priority'), findsOneWidget);
    expect(find.text('Task Title *'), findsOneWidget);
    expect(find.text('Description'), findsOneWidget);
    expect(find.text('Attach Images'), findsOneWidget);
    expect(find.text('Polar Foods Pvt Ltd'), findsOneWidget);
    expect(find.text('Ramesh Kumar'), findsOneWidget);
    expect(find.text('9876543210'), findsOneWidget);
    expect(find.text('12 MG Road, Hyderabad'), findsOneWidget);
    expect(find.text('Walk-in freezer cooling'), findsOneWidget);

    final saveBtn = find.byKey(const ValueKey('individual-task-save-button'));
    expect(saveBtn, findsOneWidget);
    expect(find.descendant(of: saveBtn, matching: find.text('Save')), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Walk-in freezer cooling'),
      'Walk-in freezer Fan',
    );
    await tester.pump();
    await tester.tap(saveBtn);
    await tester.pumpAndSettle();

    expect(recorder.createIndividualCalls, 0);
    expect(recorder.updatedTask?.id, task.id);
    expect(recorder.updatedName, 'Walk-in freezer Fan');
    expect(recorder.updatedCompanyName, 'Polar Foods Pvt Ltd');
    expect(recorder.updatedContactName, 'Ramesh Kumar');
    expect(recorder.updatedContactPhone, '9876543210');
    expect(recorder.updatedAddress, '12 MG Road, Hyderabad');
  });

  testWidgets(
      'CreateIndividualTaskScreen create mode sends Company Name and redirects to Task Board even without pop history',
      (tester) async {
    late _RecordingTaskActions recorder;
    final router = GoRouter(
      initialLocation: Routes.createIndividualTask,
      routes: [
        GoRoute(
          path: Routes.createIndividualTask,
          builder: (_, __) => const CreateIndividualTaskScreen(),
        ),
        GoRoute(
          path: Routes.tasks,
          builder: (_, __) => const Scaffold(body: Text('Task Board Landing')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.manager),
          evergreenRepositoryProvider.overrideWithValue(_FakeRepo()),
          issueTypesProvider.overrideWith(
            (ref) async => const [backend.IssueType(id: 2, name: 'Cooling')],
          ),
          taskActionsProvider.overrideWith((ref) {
            recorder = _RecordingTaskActions(ref);
            return recorder;
          }),
        ],
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Enter person name'),
      'Suresh Nair',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Enter company name'),
      'Fresh Freeze Logistics',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Enter mobile number'),
      '9876543210',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Enter address'),
      '45 Industrial Estate',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Enter task title'),
      'Chiller compressor issue',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Enter issue type'),
      'Compressor fault',
    );
    await tester.pump();

    final saveBtn = find.byKey(const ValueKey('individual-task-save-button'));
    await tester.ensureVisible(saveBtn);
    await tester.tap(saveBtn);
    await tester.pumpAndSettle();

    expect(recorder.createIndividualCalls, 1);
    expect(recorder.createdCompanyName, 'Fresh Freeze Logistics');
    expect(find.text('Task Board Landing'), findsOneWidget);
  });

  for (final role in const [UserRole.superAdmin, UserRole.manager]) {
    testWidgets(
        '$role Edit button on individual TaskDetailsScreen opens Update Individual Task page with Save button',
        (tester) async {
      final task = _individualTask();
      final user = User(
        id: '1',
        email: '${role.name}@example.com',
        name: 'Actor',
        role: role,
      );

      final router = GoRouter(
        initialLocation: '${Routes.taskDetails}/${task.id}',
        routes: [
          GoRoute(
            path: '${Routes.taskDetails}/:taskId',
            builder: (context, state) => TaskDetailsScreen(
              taskId: state.pathParameters['taskId']!,
            ),
          ),
          GoRoute(
            path: Routes.createIndividualTask,
            builder: (context, state) {
              final e = state.extra;
              final map = e is Map ? Map<String, dynamic>.from(e) : null;
              final qId = state.uri.queryParameters['taskId'];
              return CreateIndividualTaskScreen(
                isEdit: (map?['isEdit'] == true) || (qId?.isNotEmpty ?? false),
                editTask: map?['task'] as TaskItem?,
                editTaskId: qId,
                initialData: map,
              );
            },
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(role),
            currentUserProvider.overrideWithValue(user),
            taskItemsProvider.overrideWithValue(AsyncData([task])),
            usersListProvider.overrideWith((ref) async => const []),
            issueTypesProvider.overrideWith(
              (ref) async => const [backend.IssueType(id: 2, name: 'Cooling')],
            ),
            taskTimelineProvider(task.taskId)
                .overrideWith((ref) async => const []),
          ],
          child: MaterialApp.router(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('task-details-edit-button')));
      await tester.pumpAndSettle();

      expect(find.text('Update Individual Task'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('individual-task-save-button')),
          matching: find.text('Save'),
        ),
        findsOneWidget,
      );
    });
  }

  testWidgets(
      'WebModuleFrame shows Update Individual Task title in navigation bar for edit query route',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final task = _individualTask();
    const user = User(
      id: '2',
      email: 'manager@example.com',
      name: 'EG Manager',
      role: UserRole.manager,
    );

    final router = GoRouter(
      initialLocation: '${Routes.createIndividualTask}?taskId=${task.id}',
      routes: [
        GoRoute(
          path: Routes.createIndividualTask,
          builder: (context, state) => const SizedBox.shrink(),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepository(user)),
          authStateProvider.overrideWith((ref) => _AuthNotifier(ref, user)),
          isAuthenticatedProvider.overrideWithValue(true),
          currentUserProvider.overrideWithValue(user),
          currentUserRoleProvider.overrideWithValue(user.role),
          tasksProvider.overrideWith((ref) async => const []),
          unreadNotificationsCountProvider.overrideWith((ref) async => 0),
          taskItemsProvider.overrideWithValue(AsyncData([task])),
        ],
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
          builder: (_, child) => WebModuleFrame(router: router, child: child!),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Update Individual Task'), findsOneWidget);
  });

  for (final isWeb in const [false, true]) {
    final platform = isWeb ? 'web' : 'mobile';
    testWidgets(
        'CreateIndividualTaskScreen ($platform) validates 10-digit Indian mobile and supports typable Issue Type',
        (tester) async {
      if (isWeb) {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
      }
      _RecordingTaskActions? recorder;
      final fakeRepo = _FakeRepo();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.manager),
            evergreenRepositoryProvider.overrideWithValue(fakeRepo),
            issueTypesProvider.overrideWith(
              (ref) async => const [backend.IssueType(id: 2, name: 'Cooling')],
            ),
            taskActionsProvider.overrideWith((ref) {
              recorder = _RecordingTaskActions(ref);
              return recorder!;
            }),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CreateIndividualTaskScreen(isWebOverride: isWeb),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Enter person name'),
        'Kiran Kumar',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Enter address'),
        '98 Jubilee Hills',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Enter task title'),
        'Deep freezer leak',
      );

      final phoneFinder = find.byKey(
        const ValueKey('create-individual-task-phone-field'),
      );
      final saveBtn = find.byKey(
        const ValueKey('individual-task-save-button'),
      );

      // Invalid dummy number starting with 1 (also truncates 11 digits to 10).
      await tester.enterText(phoneFinder, '10000000001');
      await tester.pump();
      expect(
        (tester.widget<TextField>(phoneFinder)).controller?.text,
        '1000000000',
      );
      expect(find.text('Please enter a valid Mobile Number'), findsOneWidget);

      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();
      expect(recorder?.createIndividualCalls ?? 0, 0);

      ScaffoldMessenger.of(tester.element(phoneFinder)).clearSnackBars();
      await tester.pumpAndSettle();

      // Invalid repeated trailing digits (9000000000).
      await tester.enterText(phoneFinder, '9000000000');
      await tester.pump();
      expect(find.text('Please enter a valid Mobile Number'), findsOneWidget);
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();
      expect(recorder?.createIndividualCalls ?? 0, 0);

      ScaffoldMessenger.of(tester.element(phoneFinder)).clearSnackBars();
      await tester.pumpAndSettle();

      // Short (< 10 digit) mobile number fails on submit.
      await tester.enterText(phoneFinder, '98765');
      await tester.pump();
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();
      expect(find.text('Mobile number must be 10 digits'), findsAtLeast(1));
      expect(recorder?.createIndividualCalls ?? 0, 0);

      ScaffoldMessenger.of(tester.element(phoneFinder)).clearSnackBars();
      await tester.pumpAndSettle();

      // Valid 10-digit mobile clears inline error.
      await tester.enterText(phoneFinder, '9876543210');
      await tester.pump();
      expect(find.text('Please enter a valid Mobile Number'), findsNothing);
      expect(find.text('Mobile number must be 10 digits'), findsNothing);

      // Type a custom Issue Type directly into the typable field.
      final issueTypeFinder = find.byKey(
        const ValueKey('create-individual-task-issue-type-field'),
      );
      await tester.ensureVisible(issueTypeFinder);
      await tester.enterText(issueTypeFinder, 'Gas Leak');
      await tester.pump();

      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(fakeRepo.createdIssueTypes, ['Gas Leak']);
      expect(recorder?.createIndividualCalls, 1);
      expect(recorder?.createdContactPhone, '9876543210');
      expect(recorder?.createdIssueType?.name, 'Gas Leak');
    });
  }
}
