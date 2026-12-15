import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart' as backend;
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/tasks/data/task_provider.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:evergreen/features/tasks/presentation/screens/task_details_screen.dart';
import 'package:evergreen/features/tasks/presentation/widgets/task_workflow.dart';
import 'package:evergreen/features/users/data/user_provider.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:evergreen/web/screens/web_task_board_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

TaskItem _openTask({int id = 404}) {
  final serviceTask = backend.ServiceTask.fromJson({
    'id': id * 10,
    'status': 'open',
    'client': {'id': 11, 'name': 'Client POC', 'phone': '9000000011'},
    'technician': {'id': 7, 'name': 'Tech Engineer', 'phone': '8000000007'},
    'updated_at': '2026-10-03T12:00:00Z',
    'task': {
      'id': id,
      'ticket_no': 'TKT-$id',
      'name': 'Compressor inspection',
      'description': 'Routine check',
      'call_type': 'pm',
      'priority': 'high',
      'approval': 'approved',
      'created_at': '2026-10-01T10:00:00Z',
      'equipment': {
        'id': 3,
        'name': 'Chiller',
        'eg_serial_number': 'EG-3',
        'company_link': 9,
        'company': {'id': 9, 'name': 'Acme Foods', 'branch_name': 'Main'},
      },
    },
  });
  return TaskItem.fromService(serviceTask);
}

const _egManager = User(
  id: '2',
  email: 'manager@example.com',
  name: 'EG Manager',
  role: UserRole.manager,
);

const _superAdmin = User(
  id: '1',
  email: 'admin@example.com',
  name: 'Super Admin',
  role: UserRole.superAdmin,
);

void main() {
  test('EG Manager has zero delete capabilities while Super Admin retains them', () {
    final open = _openTask();

    expect(taskMenuFor(UserRole.manager), isNot(contains(TaskMenuItem.delete)));
    expect(taskMenuFor(UserRole.superAdmin), contains(TaskMenuItem.delete));

    expect(
      taskDetailActionsFor(open, _egManager),
      isNot(contains(TaskAction.delete)),
    );
    expect(
      taskDetailActionsFor(open, _superAdmin),
      contains(TaskAction.delete),
    );

    expect(canRoleDeleteTask(open, UserRole.manager), isFalse);
    expect(canRoleDeleteTask(open, UserRole.superAdmin), isTrue);

    expect(canDeleteUsers(UserRole.manager), isFalse);
    expect(canDeleteUsers(UserRole.superAdmin), isTrue);
  });

  test('TaskActions.delete rejects EG Manager', () async {
    final container = ProviderContainer(
      overrides: [
        currentUserRoleProvider.overrideWithValue(UserRole.manager),
      ],
    );
    addTearDown(container.dispose);

    await expectLater(
      () => container.read(taskActionsProvider).delete(_openTask(), 'test'),
      throwsA(isA<RepositoryException>()),
    );
  });

  testWidgets('WebTaskBoardScreen 3-dots menu hides Delete Task for EG Manager and shows it for Super Admin',
      (tester) async {
    final open = _openTask();
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // EG Manager sees overflow actions without Delete Task.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.manager),
          currentUserProvider.overrideWithValue(_egManager),
          taskItemsProvider.overrideWithValue(AsyncData([open])),
          deletedTasksProvider
              .overrideWith((ref) async => const <backend.ServiceTask>[]),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: WebTaskBoardScreen(),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byTooltip('More actions').first);
    await tester.pumpAndSettle();
    expect(find.text('Delete Task'), findsNothing);

    // Dismiss popup menu.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // Super Admin still sees Delete Task.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
          currentUserProvider.overrideWithValue(_superAdmin),
          taskItemsProvider.overrideWithValue(AsyncData([open])),
          deletedTasksProvider
              .overrideWith((ref) async => const <backend.ServiceTask>[]),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: WebTaskBoardScreen(),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byTooltip('More actions').first);
    await tester.pumpAndSettle();
    expect(find.text('Delete Task'), findsOneWidget);
  });

  testWidgets('TaskDetailsScreen does not show Delete Task action for EG Manager',
      (tester) async {
    final open = _openTask();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.manager),
          currentUserProvider.overrideWithValue(_egManager),
          taskItemsProvider.overrideWithValue(AsyncData([open])),
          usersListProvider.overrideWith((ref) async => const []),
          taskTimelineProvider(open.taskId)
              .overrideWith((ref) async => const []),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TaskDetailsScreen(taskId: open.id),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('task-action-delete')), findsNothing);
    expect(find.text('Delete Task'), findsNothing);
  });
}
