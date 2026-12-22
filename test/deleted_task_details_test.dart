import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart' as backend;
import 'package:evergreen/core/network/api_client.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/tasks/data/task_provider.dart';
import 'package:evergreen/features/tasks/presentation/screens/task_details_screen.dart';
import 'package:evergreen/features/tasks/presentation/screens/task_board_screen.dart';
import 'package:evergreen/features/users/data/user_provider.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:evergreen/web/screens/web_task_board_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _DummyApiClient implements ApiClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTaskRepo extends EvergreenRepository {
  _FakeTaskRepo({
    this.active = const <backend.ServiceTask>[],
    this.deleted = const <backend.ServiceTask>[],
  }) : super(_DummyApiClient());

  final List<backend.ServiceTask> active;
  final List<backend.ServiceTask> deleted;
  int activeCalls = 0;
  int deletedCalls = 0;

  @override
  Future<List<backend.ServiceTask>> getTasks({
    backend.TaskStatus? status,
    bool deleted = false,
  }) async {
    if (deleted) {
      deletedCalls++;
      return this.deleted;
    }
    activeCalls++;
    return this.active;
  }
}

backend.ServiceTask _deletedServiceTask({
  required int taskId,
  required int companyId,
  required String companyName,
  required String companyBranch,
  String? deleterName,
  String title = 'Chiller Leak',
  int technicianId = 22,
}) {
  return backend.ServiceTask.fromJson({
    'id': taskId + 500,
    'status': 'open',
    'technician': {'id': technicianId, 'name': 'Engineer One', 'phone': '9998887777'},
    'task': {
      'id': taskId,
      'ticket_no': 'EG-77',
      'name': title,
      'description': 'Water pooling under the chiller',
      'priority': 'high',
      'status': 'open',
      'location': 'Block A',
      'address': '12 Main Road',
      'contact_name': 'Site Contact',
      'contact_phone': '9998887777',
      'created_at': '2026-10-01T10:00:00Z',
      'deleted_at': '2026-10-05T14:45:00Z',
      'delete_reason': 'Duplicate ticket',
      if (deleterName != null) 'deleter': {'id': 99, 'name': deleterName},
      'issue_type': {'id': 4, 'name': 'Leakage'},
      'equipment': {
        'id': taskId + 1,
        'name': 'Air Cooled Chiller',
        'eg_serial_number': 'EG-EC-$taskId',
        'location': 'Block A',
        'floor': '3rd Floor',
        'company_link': companyId,
        'company': {
          'id': companyId,
          'name': companyName,
          'branch_name': companyBranch,
          'location': 'Block A',
        },
      },
    },
  });
}

const _superAdminUser = User(
  id: '1',
  email: 'sa@x.com',
  name: 'Current Super Admin',
  role: UserRole.superAdmin,
);

const _managerUser = User(
  id: '2',
  email: 'm@x.com',
  name: 'Current EG Manager',
  role: UserRole.manager,
);

const _clientManagerOwn = User(
  id: '9',
  email: 'cm@x.com',
  name: 'Current Company Manager',
  role: UserRole.clientAdmin,
  companies: [
    UserCompany(id: 3, name: 'Acme Corp', branchName: 'North Branch'),
  ],
);

const _technicianUser = User(
  id: '22',
  email: 't@x.com',
  name: 'Current Technician',
  role: UserRole.technician,
);

const _pocUser = User(
  id: '25',
  email: 'poc@x.com',
  name: 'Current POC',
  role: UserRole.client,
  companies: [
    UserCompany(id: 3, name: 'Acme Corp', branchName: 'North Branch'),
  ],
);

backend.ServiceTask _ownCompanyTask({String? deleterName, String title = 'Chiller Leak'}) =>
    _deletedServiceTask(
      taskId: 77,
      companyId: 3,
      companyName: 'Acme Corp',
      companyBranch: 'North Branch',
      deleterName: deleterName ?? 'Actual Deleter',
      title: title,
    );

backend.ServiceTask _otherCompanyTask() => _deletedServiceTask(
      taskId: 78,
      companyId: 88,
      companyName: 'Other Co',
      companyBranch: 'South Branch',
      deleterName: 'Actual Deleter',
      title: 'Other Deleted Task',
      technicianId: 33,
    );

backend.ServiceTask _missingDeleterTask() =>
    _deletedServiceTask(
      taskId: 79,
      companyId: 3,
      companyName: 'Acme Corp',
      companyBranch: 'North Branch',
      deleterName: null,
      title: 'Old Deleted Task',
    );

Future<void> _pumpTaskDetailsWithRepo(
  WidgetTester tester, {
  required User user,
  required _FakeTaskRepo repo,
  String taskId = '77',
}) async {
  tester.view.physicalSize = const Size(1200, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        evergreenRepositoryProvider.overrideWithValue(repo),
        currentUserRoleProvider.overrideWithValue(user.role),
        currentUserProvider.overrideWithValue(user),
        usersListProvider.overrideWith((ref) async => const <User>[]),
        taskTimelineProvider(77).overrideWith((ref) async => const []),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: TaskDetailsScreen(taskId: taskId),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<_FakeTaskRepo> _pumpTaskDetails(
  WidgetTester tester, {
  required User user,
  required List<backend.ServiceTask> active,
  required List<backend.ServiceTask> deleted,
  String taskId = '77',
}) async {
  final repo = _FakeTaskRepo(active: active, deleted: deleted);
  await _pumpTaskDetailsWithRepo(
    tester,
    user: user,
    repo: repo,
    taskId: taskId,
  );
  return repo;
}

Future<_FakeTaskRepo> _pumpBoard(
  WidgetTester tester, {
  required User user,
  required List<backend.ServiceTask> active,
  required List<backend.ServiceTask> deleted,
  bool web = false,
}) async {
  final repo = _FakeTaskRepo(active: active, deleted: deleted);
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        evergreenRepositoryProvider.overrideWithValue(repo),
        currentUserRoleProvider.overrideWithValue(user.role),
        currentUserProvider.overrideWithValue(user),
        usersListProvider.overrideWith((ref) async => const <User>[]),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: web ? const WebTaskBoardScreen() : TaskBoardScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  testWidgets('Super Admin sees deleted task details with original info and deletion info',
      (tester) async {
    final repo = await _pumpTaskDetails(
      tester,
      user: _superAdminUser,
      active: const <backend.ServiceTask>[],
      deleted: [_ownCompanyTask()],
    );

    expect(find.text('Deleted Task Information'), findsOneWidget);
    expect(find.text('Ticket ID'), findsOneWidget);
    expect(find.text('EG-00077'), findsOneWidget);
    expect(find.text('Company Name'), findsOneWidget);
    expect(find.text('Acme Corp'), findsOneWidget);
    expect(find.text('Branch'), findsOneWidget);
    expect(find.text('North Branch'), findsOneWidget);
    expect(find.text('Address / Location'), findsOneWidget);
    expect(find.text('12 Main Road, Block A'), findsOneWidget);
    expect(find.text('Equipment'), findsOneWidget);
    expect(find.text('Air Cooled Chiller'), findsOneWidget);
    expect(find.text('Issue Type'), findsOneWidget);
    expect(find.text('Leakage'), findsOneWidget);
    expect(find.text('Subject'), findsOneWidget);
    expect(find.text('Chiller Leak'), findsWidgets);
    expect(find.text('Description'), findsOneWidget);
    expect(find.text('Water pooling under the chiller'), findsOneWidget);
    expect(find.text('Priority'), findsOneWidget);
    expect(find.text('High'), findsOneWidget);
    expect(find.text('Service Engineer'), findsOneWidget);
    expect(find.text('Engineer One'), findsOneWidget);
    expect(find.text('Contact Details'), findsOneWidget);
    expect(find.textContaining('Site Contact'), findsOneWidget);
    expect(find.text('Floor Details'), findsOneWidget);
    expect(find.text('3rd Floor'), findsOneWidget);
    expect(find.text('Created Date'), findsOneWidget);
    expect(find.text('Deletion Information'), findsOneWidget);
    expect(find.text('Deleted By'), findsOneWidget);
    expect(find.text('Actual Deleter'), findsOneWidget);
    expect(find.text('Deleted On'), findsOneWidget);
    final deletedAt = DateTime.parse('2026-10-05T14:45:00Z').toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    final expectedDeletedOn =
        '${two(deletedAt.day)}-${two(deletedAt.month)}-${deletedAt.year} '
        '${two(deletedAt.hour)}:${two(deletedAt.minute)}:${two(deletedAt.second)}';
    expect(find.text(expectedDeletedOn), findsOneWidget);
    expect(find.text('Current Super Admin'), findsNothing);
    expect(repo.deletedCalls, greaterThanOrEqualTo(1));
  });

  testWidgets('EG Manager also sees deleted task details', (tester) async {
    final repo = await _pumpTaskDetails(
      tester,
      user: _managerUser,
      active: const <backend.ServiceTask>[],
      deleted: [_ownCompanyTask()],
    );
    expect(find.text('Deleted Task Information'), findsOneWidget);
    expect(find.text('Chiller Leak'), findsWidgets);
    expect(find.text('Actual Deleter'), findsOneWidget);
    expect(repo.deletedCalls, greaterThanOrEqualTo(1));
  });

  testWidgets('Company Manager sees own company deleted task; other company denied',
      (tester) async {
    final repo = await _pumpTaskDetails(
      tester,
      user: _clientManagerOwn,
      active: const <backend.ServiceTask>[],
      deleted: [_ownCompanyTask(), _otherCompanyTask()],
    );
    expect(find.text('Chiller Leak'), findsWidgets);
    expect(find.text('Other Deleted Task'), findsNothing);

    // Direct URL for the other company task must be denied.
    await _pumpTaskDetails(
      tester,
      user: _clientManagerOwn,
      active: const <backend.ServiceTask>[],
      deleted: [_ownCompanyTask(), _otherCompanyTask()],
      taskId: '78',
    );
    expect(
      find.text('Task #78 was not found or you do not have access.'),
      findsOneWidget,
    );
  });

  testWidgets('Technician and POC are denied deleted task details',
      (tester) async {
    final repo = await _pumpTaskDetails(
      tester,
      user: _technicianUser,
      active: const <backend.ServiceTask>[],
      deleted: [_ownCompanyTask()],
    );
    expect(
      find.text('Task #77 was not found or you do not have access.'),
      findsOneWidget,
    );
    expect(repo.deletedCalls, 0);

    final repo2 = await _pumpTaskDetails(
      tester,
      user: _pocUser,
      active: const <backend.ServiceTask>[],
      deleted: [_ownCompanyTask()],
    );
    expect(
      find.text('Task #77 was not found or you do not have access.'),
      findsOneWidget,
    );
    expect(repo2.deletedCalls, 0);
  });

  testWidgets('Missing deleter shows Not Available without current user fallback',
      (tester) async {
    await _pumpTaskDetails(
      tester,
      user: _superAdminUser,
      active: const <backend.ServiceTask>[],
      deleted: [_missingDeleterTask()],
      taskId: '79',
    );
    expect(find.text('Deleted By'), findsOneWidget);
    expect(find.text('Not Available'), findsOneWidget);
    expect(find.text('Current Super Admin'), findsNothing);
  });

  testWidgets('Deleted task is read-only: no Edit or Delete', (tester) async {
    await _pumpTaskDetails(
      tester,
      user: _superAdminUser,
      active: const <backend.ServiceTask>[],
      deleted: [_ownCompanyTask()],
    );
    expect(find.byKey(const ValueKey('task-action-delete')), findsNothing);
    expect(find.byKey(const Key('task-details-edit-button')), findsNothing);
    expect(find.text('Delete Task'), findsNothing);
    expect(find.byKey(const ValueKey('task-action-serviceReport')), findsOneWidget);
  });

  testWidgets('Deleted task details survive a remount (refresh)', (tester) async {
    await _pumpTaskDetails(
      tester,
      user: _superAdminUser,
      active: const <backend.ServiceTask>[],
      deleted: [_ownCompanyTask()],
    );
    expect(find.text('Deleted Task Information'), findsOneWidget);

    final repo = _FakeTaskRepo(deleted: [_ownCompanyTask()]);
    await _pumpTaskDetailsWithRepo(
      tester,
      user: _superAdminUser,
      repo: repo,
    );
    expect(find.text('Deleted Task Information'), findsOneWidget);
    expect(find.text('Chiller Leak'), findsWidgets);
  });

  testWidgets('TaskBoard shows the Deleted chip for Technician and lists their own deleted task',
      (tester) async {
    final repo = await _pumpBoard(
      tester,
      user: _technicianUser,
      active: const <backend.ServiceTask>[],
      deleted: [_ownCompanyTask(), _otherCompanyTask()],
    );
    expect(find.text('Deleted'), findsOneWidget);
    expect(repo.deletedCalls, greaterThanOrEqualTo(1));
    await tester.tap(find.text('Deleted'));
    await tester.pumpAndSettle();
    expect(find.text('Chiller Leak'), findsOneWidget);
    expect(find.text('Other Deleted Task'), findsNothing);
  });

  testWidgets('TaskBoard for POC shows only own company deleted task',
      (tester) async {
    final repo = await _pumpBoard(
      tester,
      user: _pocUser,
      active: const <backend.ServiceTask>[],
      deleted: [_ownCompanyTask(), _otherCompanyTask()],
    );
    expect(find.text('Deleted'), findsOneWidget);
    expect(repo.deletedCalls, greaterThanOrEqualTo(1));
    await tester.tap(find.text('Deleted'));
    await tester.pumpAndSettle();
    expect(find.text('Chiller Leak'), findsOneWidget);
    expect(find.text('Other Deleted Task'), findsNothing);
  });

  testWidgets('TaskBoard for Company Manager shows only own company deleted task',
      (tester) async {
    final repo = await _pumpBoard(
      tester,
      user: _clientManagerOwn,
      active: const <backend.ServiceTask>[],
      deleted: [_ownCompanyTask(), _otherCompanyTask()],
    );
    expect(find.text('Deleted'), findsOneWidget);
    expect(repo.deletedCalls, greaterThanOrEqualTo(1));
    await tester.tap(find.text('Deleted'));
    await tester.pumpAndSettle();
    expect(find.text('Chiller Leak'), findsOneWidget);
    expect(find.text('Other Deleted Task'), findsNothing);
  });

  testWidgets('WebTaskBoard shows the Deleted filter and lists the technician\'s own deleted task',
      (tester) async {
    final repo = await _pumpBoard(
      tester,
      user: _technicianUser,
      active: const <backend.ServiceTask>[],
      deleted: [_ownCompanyTask(), _otherCompanyTask()],
      web: true,
    );
    expect(find.byKey(const ValueKey('web-filter-Deleted')), findsOneWidget);
    expect(repo.deletedCalls, greaterThanOrEqualTo(1));
    await tester.tap(find.byKey(const ValueKey('web-filter-Deleted')));
    await tester.pumpAndSettle();
    expect(find.text('Chiller Leak'), findsOneWidget);
    expect(find.text('Other Deleted Task'), findsNothing);
  });

  testWidgets('WebTaskBoard for Company Manager shows only own company deleted task',
      (tester) async {
    final repo = await _pumpBoard(
      tester,
      user: _clientManagerOwn,
      active: const <backend.ServiceTask>[],
      deleted: [_ownCompanyTask(), _otherCompanyTask()],
      web: true,
    );
    expect(find.byKey(const ValueKey('web-filter-Deleted')), findsOneWidget);
    expect(repo.deletedCalls, greaterThanOrEqualTo(1));
    await tester.tap(find.byKey(const ValueKey('web-filter-Deleted')));
    await tester.pumpAndSettle();
    expect(find.text('Chiller Leak'), findsOneWidget);
    expect(find.text('Other Deleted Task'), findsNothing);
  });
}
