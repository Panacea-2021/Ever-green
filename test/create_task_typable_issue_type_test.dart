import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart' as backend;
import 'package:evergreen/core/utils/task_meta.dart';
import 'package:evergreen/features/amcs/data/equipment_provider.dart';
import 'package:evergreen/features/amcs/presentation/screens/add_task_screen.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/branches/data/branch_provider.dart';
import 'package:evergreen/features/tasks/data/task_provider.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:evergreen/features/tasks/presentation/screens/task_details_screen.dart';
import 'package:evergreen/features/users/data/user_provider.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _RecordingRepo implements EvergreenRepository {
  final List<String> createdIssueTypes = [];
  List<backend.IssueType> issueTypesToReturn;

  _RecordingRepo(this.issueTypesToReturn);

  @override
  Future<backend.IssueType?> createIssueType(String name) async {
    createdIssueTypes.add(name);
    final created = backend.IssueType(id: 99, name: name);
    issueTypesToReturn = [...issueTypesToReturn, created];
    return created;
  }

  @override
  Future<List<backend.IssueType>> getIssueTypes({
    bool includeInactive = false,
  }) async =>
      issueTypesToReturn;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingTaskActions extends TaskActions {
  _RecordingTaskActions(super.ref, this.onCreate);

  final Future<void> Function({
    backend.IssueType? issueType,
    String? issueTypeName,
    required String name,
    String? location,
  }) onCreate;

  @override
  Future<void> create({
    required int equipmentId,
    required String name,
    required String description,
    backend.IssueType? issueType,
    String? issueTypeName,
    required int clientId,
    String? location,
    String? branchName,
    TaskPriority? priority,
    DateTime? dueDate,
    List imageFiles = const [],
  }) =>
      onCreate(
        issueType: issueType,
        issueTypeName: issueTypeName,
        name: name,
        location: location,
      );
}

void main() {
  const company = backend.Company(
    id: 10,
    name: 'Acme Cold Storage',
    branchName: 'Hyderabad',
    serviceType: backend.CompanyServiceType.amc,
  );
  const equipment = backend.Equipment(
    id: 42,
    name: 'Walk-in Freezer',
    egSerialNumber: 'EG-42',
    companyId: 10,
  );
  const existingIssueTypes = [
    backend.IssueType(id: 7, name: 'Wire Fail'),
  ];

  Future<({String? issueTypeName, String? name, String? location}) Function()>
      pumpCreateTask(
    WidgetTester tester, {
    required bool isWeb,
    required _RecordingRepo repo,
    bool stayAfterCreate = false,
  }) async {
    tester.view.physicalSize = const Size(1280, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    String? lastIssueTypeName;
    String? lastName;
    String? lastLocation;
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, __) => AddTaskScreen(
            companyId: '10',
            companyName: 'Acme Cold Storage',
            preselectEquipmentId: 42,
            isWebOverride: isWeb,
          ),
        ),
      ],
      errorBuilder: (_, __) => const Scaffold(body: Text('Done')),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          evergreenRepositoryProvider.overrideWithValue(repo),
          currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
          currentUserProvider.overrideWithValue(
            const User(
              id: '1',
              name: 'Super Admin',
              email: 'admin@evergreen.com',
              role: UserRole.superAdmin,
            ),
          ),
          companiesProvider.overrideWith((ref) async => const [company]),
          equipmentsProvider(10).overrideWith((ref) async => const [equipment]),
          issueTypesProvider.overrideWith((ref) async => existingIssueTypes),
          tasksProvider
              .overrideWith((ref) async => const <backend.ServiceTask>[]),
          activeTaskForEquipmentProvider(42).overrideWith((ref) async => null),
          taskActionsProvider.overrideWith((ref) {
            return _RecordingTaskActions(
              ref,
              ({issueType, issueTypeName, required name, location}) async {
                lastIssueTypeName = issueTypeName;
                lastName = name;
                lastLocation = location;
                if (stayAfterCreate) {
                  throw const RepositoryException('Recorded in test');
                }
              },
            );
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
    return () => (
          issueTypeName: lastIssueTypeName,
          name: lastName,
          location: lastLocation,
        );
  }

  testWidgets(
      'mobile Create Task sends free-text issue_type_name without createIssueType',
      (tester) async {
    final repo = _RecordingRepo(existingIssueTypes);
    final result = await pumpCreateTask(tester, isWeb: false, repo: repo);

    expect(
      find.byKey(const ValueKey('create-task-issue-type-field')),
      findsOneWidget,
    );
    expect(find.text('Wire Fail'), findsNothing);

    final issueField =
        find.byKey(const ValueKey('create-task-issue-type-field'));
    await tester.ensureVisible(issueField);
    await tester.enterText(issueField, 'Compressor Fan Noise');

    final subjectField = find.widgetWithText(TextField, 'Enter subject');
    await tester.ensureVisible(subjectField);
    await tester.enterText(subjectField, 'Fan vibrating');
    await tester.pump();

    final createBtn = find.text('Create');
    await tester.ensureVisible(createBtn);
    await tester.tap(createBtn);
    await tester.pumpAndSettle();

    // Client/admin roles must not hit the admin-only createIssueType API.
    expect(repo.createdIssueTypes, isEmpty);
    expect(result().issueTypeName, 'Compressor Fan Noise');
    expect(result().name, 'Fan vibrating');
    expect(
      taskIssueTypeFromLocation(result().location),
      'Compressor Fan Noise',
    );
  });

  testWidgets('web Create Task sends typed issue type as issue_type_name',
      (tester) async {
    final repo = _RecordingRepo(existingIssueTypes);
    final result = await pumpCreateTask(
      tester,
      isWeb: true,
      repo: repo,
      stayAfterCreate: true,
    );

    final issueField =
        find.byKey(const ValueKey('create-task-issue-type-field'));
    expect(issueField, findsOneWidget);
    expect(find.text('Wire Fail'), findsNothing);

    await tester.ensureVisible(issueField);
    await tester.enterText(issueField, 'wire fail');

    final subjectField = find.widgetWithText(TextField, 'Enter subject');
    await tester.ensureVisible(subjectField);
    await tester.enterText(subjectField, 'Loose cable');
    await tester.pump();

    final createBtn = find.text('Create');
    await tester.ensureVisible(createBtn);
    await tester.tap(createBtn);
    await tester.pumpAndSettle();

    expect(repo.createdIssueTypes, isEmpty);
    expect(result().issueTypeName, 'wire fail');
    expect(result().name, 'Loose cable');
  });

  testWidgets('Create Task requires non-empty typed Issue Type',
      (tester) async {
    final repo = _RecordingRepo(existingIssueTypes);
    final result = await pumpCreateTask(tester, isWeb: true, repo: repo);

    final subjectField = find.widgetWithText(TextField, 'Enter subject');
    await tester.ensureVisible(subjectField);
    await tester.enterText(subjectField, 'No issue entered');
    await tester.pump();

    final createBtn = find.text('Create');
    await tester.ensureVisible(createBtn);
    await tester.tap(createBtn);
    await tester.pumpAndSettle();

    expect(result().issueTypeName, isNull);
    expect(find.text('Please enter issue type'), findsOneWidget);
  });

  testWidgets('Edit Task requires non-empty typed Issue Type', (tester) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final repo = _RecordingRepo(existingIssueTypes);
    final existingTask = TaskItem.fromService(
      backend.ServiceTask.fromJson({
        'id': 501,
        'status': 'open',
        'task': {
          'id': 71,
          'ticket_no': 'EG-71',
          'name': 'Walk-in Freezer noise',
          'description': 'Fan vibrating',
          'company_link': 10,
          'equipment_link': 42,
          'equipment': {
            'id': 42,
            'name': 'Walk-in Freezer',
            'eg_serial_number': 'EG-42',
            'company_link': 10,
          },
          'issue_type': {'id': 7, 'name': 'Wire Fail'},
        },
      }),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          evergreenRepositoryProvider.overrideWithValue(repo),
          currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
          currentUserProvider.overrideWithValue(
            const User(
              id: '1',
              name: 'Super Admin',
              email: 'admin@evergreen.com',
              role: UserRole.superAdmin,
            ),
          ),
          companiesProvider.overrideWith((ref) async => const [company]),
          equipmentsProvider(10).overrideWith((ref) async => const [equipment]),
          issueTypesProvider.overrideWith((ref) async => existingIssueTypes),
          taskItemsProvider.overrideWithValue(AsyncData([existingTask])),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AddTaskScreen(
            companyId: '10',
            companyName: 'Acme Cold Storage',
            isEdit: true,
            editTask: {'taskId': existingTask.id},
            isWebOverride: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final issueField =
        find.byKey(const ValueKey('create-task-issue-type-field'));
    await tester.ensureVisible(issueField);
    await tester.enterText(issueField, '');
    await tester.pump();

    final saveBtn = find.text('Save');
    await tester.ensureVisible(saveBtn);
    await tester.tap(saveBtn);
    await tester.pumpAndSettle();

    expect(find.text('Please enter issue type'), findsOneWidget);
  });

  test('ServiceTask.fromJson parses flat issue_type_name and string issue_type',
      () {
    final flat = backend.ServiceTask.fromJson({
      'id': 801,
      'ticket_no': 'EG-801',
      'name': 'Cooler down',
      'description': 'High temp',
      'issue_type_name': 'Refrigerant Leak',
      'status': 'open',
    });
    expect(flat.issueTypeLabel, 'Refrigerant Leak');

    final strIssue = backend.ServiceTask.fromJson({
      'id': 802,
      'ticket_no': 'EG-802',
      'name': 'Fan noise',
      'description': 'Loud fan',
      'issue_type': 'Compressor Issue',
      'status': 'open',
    });
    expect(strIssue.issueTypeLabel, 'Compressor Issue');
  });

  testWidgets(
      'TaskDetailsScreen resolves Issue Type from issue_type_link via issueTypesProvider and flat issue_type_name',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final byLinkOnly = backend.ServiceTask.fromJson({
      'id': 601,
      'status': 'open',
      'task': {
        'id': 91,
        'ticket_no': 'EG-91',
        'name': 'Freezer leak',
        'description': 'Water near door',
        'issue_type_link': 7,
        'equipment': {
          'id': 42,
          'name': 'Walk-in Freezer',
          'eg_serial_number': 'EG-42',
          'company_link': 10,
        },
      },
    });
    expect(byLinkOnly.issueTypeLabel, isEmpty);
    expect(byLinkOnly.issueTypeId, 7);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
          currentUserProvider.overrideWithValue(
            const User(
              id: '1',
              name: 'Super Admin',
              email: 'admin@evergreen.com',
              role: UserRole.superAdmin,
            ),
          ),
          tasksProvider.overrideWith((ref) async => [byLinkOnly]),
          issueTypesProvider.overrideWith((ref) async => existingIssueTypes),
          usersListProvider.overrideWith((ref) async => const []),
          taskTimelineProvider(91).overrideWith((ref) async => const []),
        ],
        child: const MaterialApp(
          home: TaskDetailsScreen(taskId: '91'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Issue Type'), findsOneWidget);
    expect(find.text('Wire Fail'), findsOneWidget);
  });

  testWidgets(
      'TaskDetailsScreen shows flat issue_type_name returned on newly created task',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final flatTask = backend.ServiceTask.fromJson({
      'id': 602,
      'status': 'open',
      'task': {
        'id': 92,
        'ticket_no': 'EG-92',
        'name': 'Voltage spike',
        'description': 'Relay tripping',
        'issue_type_name': 'Electrical Fault',
        'equipment': {
          'id': 42,
          'name': 'Walk-in Freezer',
          'eg_serial_number': 'EG-42',
          'company_link': 10,
        },
      },
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.clientAdmin),
          currentUserProvider.overrideWithValue(
            const User(
              id: '12',
              name: 'CM',
              email: 'cm@acme.com',
              role: UserRole.clientAdmin,
            ),
          ),
          tasksProvider.overrideWith((ref) async => [flatTask]),
          usersListProvider.overrideWith((ref) async => const []),
          taskTimelineProvider(92).overrideWith((ref) async => const []),
        ],
        child: const MaterialApp(
          home: TaskDetailsScreen(taskId: '92'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Issue Type'), findsOneWidget);
    expect(find.text('Electrical Fault'), findsOneWidget);
  });

  testWidgets(
      'TaskDetailsScreen resolves Floor via equipmentsProvider when equipmentInfoProvider fails or lacks floor, and refreshes missing issueTypeId',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    var issueFetchCalls = 0;
    final taskWithoutFloor = backend.ServiceTask.fromJson({
      'id': 603,
      'status': 'open',
      'task': {
        'id': 93,
        'ticket_no': 'EG-93',
        'name': 'Chiller noise',
        'description': 'Vibration',
        'issue_type_link': 88,
        'equipment': {
          'id': 42,
          'name': 'Walk-in Freezer',
          'eg_serial_number': 'EG-42',
          'company_link': 10,
        },
      },
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.clientAdmin),
          currentUserProvider.overrideWithValue(
            const User(
              id: '12',
              name: 'CM',
              email: 'cm@acme.com',
              role: UserRole.clientAdmin,
            ),
          ),
          tasksProvider.overrideWith((ref) async => [taskWithoutFloor]),
          issueTypesProvider.overrideWith((ref) async {
            issueFetchCalls++;
            if (issueFetchCalls == 1) return existingIssueTypes;
            return [
              ...existingIssueTypes,
              const backend.IssueType(id: 88, name: 'Compressor Vibration'),
            ];
          }),
          allIssueTypesProvider.overrideWith((ref) async => const []),
          equipmentInfoProvider('42').overrideWith(
            (ref) async => throw const ForeignEquipmentException(),
          ),
          equipmentsProvider(10).overrideWith(
            (ref) async => const [
              backend.Equipment(
                id: 42,
                name: 'Walk-in Freezer',
                egSerialNumber: 'EG-42',
                companyId: 10,
                floor: '3rd Floor',
              ),
            ],
          ),
          usersListProvider.overrideWith((ref) async => const []),
          taskTimelineProvider(93).overrideWith((ref) async => const []),
        ],
        child: const MaterialApp(
          home: TaskDetailsScreen(taskId: '93'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Compressor Vibration'), findsOneWidget);
    expect(find.text('3rd Floor'), findsWidgets);
  });

  testWidgets(
      'Edit Task pre-fills Issue Type and loads Floor into Equipment Specifications even when task equipment lacks floor',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final editingTask = backend.ServiceTask.fromJson({
      'id': 604,
      'status': 'open',
      'task': {
        'id': 94,
        'ticket_no': 'EG-94',
        'name': 'Door seal broken',
        'description': 'Cold air leak',
        'call_type': 'breakdown',
        'equipment': {
          'id': 42,
          'name': 'Walk-in Freezer',
          'eg_serial_number': 'EG-42',
          'company_link': 10,
        },
      },
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
          currentUserProvider.overrideWithValue(
            const User(
              id: '1',
              name: 'Super Admin',
              email: 'admin@evergreen.com',
              role: UserRole.superAdmin,
            ),
          ),
          tasksProvider.overrideWith((ref) async => [editingTask]),
          companiesProvider.overrideWith((ref) async => [company]),
          issueTypesProvider.overrideWith((ref) async => const []),
          allIssueTypesProvider.overrideWith((ref) async => const []),
          equipmentsProvider(10).overrideWith(
            (ref) async => const [
              backend.Equipment(
                id: 42,
                name: 'Walk-in Freezer',
                egSerialNumber: 'EG-42',
                companyId: 10,
                floor: 'Basement 2',
              ),
            ],
          ),
          equipmentInfoProvider('42').overrideWith(
            (ref) async => const EquipmentInfo(
              equipment: backend.Equipment(
                id: 42,
                name: 'Walk-in Freezer',
                egSerialNumber: 'EG-42',
                companyId: 10,
                floor: 'Basement 2',
              ),
            ),
          ),
          branchesProvider.overrideWith((ref) async => const []),
        ],
        child: const MaterialApp(
          home: AddTaskScreen(
            companyId: '10',
            editTask: {'taskId': '94'},
            isEdit: true,
            isWebOverride: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final issueField = tester.widget<TextField>(
      find.byKey(const ValueKey('create-task-issue-type-field')),
    );
    expect(issueField.controller?.text, 'Breakdown');
    expect(find.text('Basement 2'), findsOneWidget);
  });
}
