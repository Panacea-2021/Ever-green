import 'package:evergreen/core/config/environment_config.dart';
import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart' hide TaskStatus;
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/tasks/data/task_provider.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:evergreen/features/tasks/presentation/screens/task_board_screen.dart';
import 'package:evergreen/features/tasks/presentation/screens/task_details_screen.dart';
import 'package:evergreen/features/tasks/presentation/widgets/task_workflow.dart';
import 'package:evergreen/features/users/data/user_provider.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:evergreen/web/screens/web_task_board_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeTaskActions extends TaskActions {
  _FakeTaskActions(super.ref);

  final List<int> acceptedTaskIds = [];

  @override
  Future<void> accept(TaskItem t) async {
    acceptedTaskIds.add(t.taskId);
  }
}

void main() {
  setUpAll(() => EnvironmentConfig.initialize(Environment.dev));

  User user(UserRole role, int id) => User(
        id: '$id',
        name: 'Tech $id',
        email: 'tech$id@test.com',
        phone: '900000000$id',
        role: role,
      );

  TaskItem makeTask({
    required int id,
    required String title,
    ServiceStatus status = ServiceStatus.open,
    TaskPerson? technician,
    TaskPerson? acceptedBy,
    DateTime? acceptedAt,
    DateTime? deletedAt,
  }) {
    return TaskItem.fromService(
      ServiceTask(
        id: id,
        taskUserId: id * 10,
        ticketNo: 'TKT-$id',
        name: title,
        status: status,
        technician: technician,
        acceptedBy: acceptedBy,
        acceptedAt: acceptedAt,
        deletedAt: deletedAt,
        priority: TaskPriorityLevel.high,
        approval: ApprovalStage.approved,
        createdAt: DateTime(2026, 12, 16, 10, 0),
        equipment: const Equipment(
          id: 1,
          name: 'Chiller',
          egSerialNumber: 'EG-101',
          company: Company(id: 1, name: 'Acme'),
        ),
      ),
    );
  }

  group('canAcceptFromCard', () {
    test('always returns false so technicians accept only inside Task Details', () {
      final unassigned = makeTask(id: 1, title: 'New Open Task');
      final assignedMine = makeTask(
        id: 2,
        title: 'Assigned Task',
        technician: const TaskPerson(id: 7, name: 'Tech 7'),
      );

      for (final role in UserRole.values) {
        final actor = user(role, 7);
        expect(canAcceptFromCard(unassigned, actor), isFalse, reason: '$role');
        expect(canAcceptFromCard(assignedMine, actor), isFalse, reason: '$role');
      }
    });
  });

  group('Technician Accept flow: hidden on Task Board, shown in Task Details', () {
    testWidgets(
      'WebTaskBoardScreen table and overflow menu hide Accept for technicians',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final createdTask = makeTask(id: 101, title: 'Cooling Issue').source!;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserProvider.overrideWithValue(user(UserRole.technician, 7)),
              currentUserRoleProvider.overrideWithValue(UserRole.technician),
              tasksProvider.overrideWith((ref) async => [createdTask]),
              deletedTasksProvider.overrideWith((ref) async => const []),
            ],
            child: const MaterialApp(
              home: WebTaskBoardScreen(scope: TaskBoardScope.assignedToMe),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Cooling Issue'), findsOneWidget);
        expect(find.text('Accept'), findsNothing);

        await tester.tap(find.byTooltip('More actions'));
        await tester.pumpAndSettle();
        expect(find.text('Accept'), findsNothing);
      },
    );

    testWidgets(
      'WebTaskBoardScreen narrow card view hides Accept for technicians',
      (tester) async {
        tester.view.physicalSize = const Size(700, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final createdTask = makeTask(id: 201, title: 'Door Seal Broken').source!;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserProvider.overrideWithValue(user(UserRole.technician, 7)),
              currentUserRoleProvider.overrideWithValue(UserRole.technician),
              tasksProvider.overrideWith((ref) async => [createdTask]),
              deletedTasksProvider.overrideWith((ref) async => const []),
            ],
            child: const MaterialApp(
              home: WebTaskBoardScreen(scope: TaskBoardScope.assignedToMe),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Door Seal Broken'), findsOneWidget);
        expect(find.text('Accept'), findsNothing);
        expect(find.text('Report'), findsOneWidget);
      },
    );

    testWidgets(
      'Mobile TaskBoardScreen hides Accept for technicians',
      (tester) async {
        tester.view.physicalSize = const Size(420, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final assignedTask = makeTask(
          id: 301,
          title: 'Mobile Board Task',
          technician: const TaskPerson(id: 7, name: 'Tech 7'),
        ).source!;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserProvider.overrideWithValue(user(UserRole.technician, 7)),
              currentUserRoleProvider.overrideWithValue(UserRole.technician),
              tasksProvider.overrideWith((ref) async => [assignedTask]),
              deletedTasksProvider.overrideWith((ref) async => const []),
            ],
            child: const MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: TaskBoardScreen(scope: TaskBoardScope.assignedToMe),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Mobile Board Task'), findsOneWidget);
        expect(find.text('Accept'), findsNothing);
        expect(find.text('Report'), findsOneWidget);
      },
    );

    testWidgets(
      'TaskDetailsScreen shows Accept button for technician and accepts task',
      (tester) async {
        tester.view.physicalSize = const Size(500, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        late _FakeTaskActions fakeActions;
        final assignedTask = makeTask(
          id: 401,
          title: 'Detail Accept Task',
          technician: const TaskPerson(id: 7, name: 'Tech 7'),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserProvider.overrideWithValue(user(UserRole.technician, 7)),
              currentUserRoleProvider.overrideWithValue(UserRole.technician),
              taskItemsProvider.overrideWithValue(AsyncData([assignedTask])),
              usersListProvider.overrideWith((ref) async => const []),
              taskTimelineProvider(401).overrideWith((ref) async => const []),
              taskActionsProvider.overrideWith((ref) {
                fakeActions = _FakeTaskActions(ref);
                return fakeActions;
              }),
            ],
            child: const MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: TaskDetailsScreen(taskId: '401'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final acceptBtn = find.text('Accept');
        expect(acceptBtn, findsOneWidget);
        await tester.ensureVisible(acceptBtn);
        await tester.tap(acceptBtn);
        await tester.pumpAndSettle();

        expect(fakeActions.acceptedTaskIds, [401]);
      },
    );

    testWidgets(
      'TaskDetailsScreen Actions card omits Add Image button while keeping Complete Work and Hold',
      (tester) async {
        tester.view.physicalSize = const Size(500, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final inProgressTask = makeTask(
          id: 402,
          title: 'In Progress Cooling Task',
          status: ServiceStatus.inProgress,
          technician: const TaskPerson(id: 7, name: 'Tech 7'),
          acceptedAt: DateTime(2026, 12, 18),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserProvider.overrideWithValue(user(UserRole.technician, 7)),
              currentUserRoleProvider.overrideWithValue(UserRole.technician),
              taskItemsProvider.overrideWithValue(AsyncData([inProgressTask])),
              usersListProvider.overrideWith((ref) async => const []),
              taskTimelineProvider(402).overrideWith((ref) async => const []),
            ],
            child: const MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: TaskDetailsScreen(taskId: '402'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Actions'), findsOneWidget);
        expect(find.byKey(const ValueKey('task-action-complete')), findsOneWidget);
        expect(find.byKey(const ValueKey('task-action-hold')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('task-action-addScreenshot')),
          findsNothing,
        );
        expect(find.text('Add Image'), findsNothing);
      },
    );
  });
}
