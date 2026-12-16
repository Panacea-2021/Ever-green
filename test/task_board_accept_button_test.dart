import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart' hide TaskStatus;
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/tasks/data/task_provider.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:evergreen/features/tasks/presentation/screens/task_board_screen.dart'
    show TaskBoardScope;
import 'package:evergreen/features/tasks/presentation/widgets/task_board_card.dart';
import 'package:evergreen/features/tasks/presentation/widgets/task_workflow.dart';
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
    test('returns true for technicians on created unassigned or assigned unaccepted open tasks', () {
      final unassigned = makeTask(id: 1, title: 'New Open Task');
      final assignedMine = makeTask(
        id: 2,
        title: 'Assigned Task',
        technician: const TaskPerson(id: 7, name: 'Tech 7'),
      );
      final accepted = makeTask(
        id: 3,
        title: 'Already Accepted',
        technician: const TaskPerson(id: 7, name: 'Tech 7'),
        acceptedAt: DateTime(2026, 12, 16, 10, 5),
      );
      final otherTech = makeTask(
        id: 4,
        title: 'Other Tech Task',
        technician: const TaskPerson(id: 99, name: 'Other'),
      );

      for (final role in [
        UserRole.technician,
        UserRole.seniorTechnician,
        UserRole.coldRoomTechnician,
      ]) {
        final actor = user(role, 7);
        expect(canAcceptFromCard(unassigned, actor), isTrue, reason: '$role');
        expect(canAcceptFromCard(assignedMine, actor), isTrue, reason: '$role');
        expect(canAcceptFromCard(accepted, actor), isFalse, reason: '$role');
        expect(canAcceptFromCard(otherTech, actor), isFalse, reason: '$role');
      }

      for (final role in [
        UserRole.superAdmin,
        UserRole.manager,
        UserRole.clientAdmin,
        UserRole.client,
      ]) {
        final actor = user(role, 7);
        expect(canAcceptFromCard(unassigned, actor), isFalse, reason: '$role');
        expect(canAcceptFromCard(assignedMine, actor), isFalse, reason: '$role');
      }
    });
  });

  group('Technician Accept button on Task Board & Card', () {
    testWidgets(
      'WebTaskBoardScreen table shows Accept button for created open tasks and triggers accept',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        late _FakeTaskActions fakeActions;
        final createdTask = makeTask(id: 101, title: 'Cooling Issue').source!;
        final acceptedTask = makeTask(
          id: 102,
          title: 'Accepted Task',
          technician: const TaskPerson(id: 7, name: 'Tech 7'),
          acceptedAt: DateTime(2026, 12, 16, 10, 5),
        ).source!;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserProvider.overrideWithValue(user(UserRole.technician, 7)),
              currentUserRoleProvider.overrideWithValue(UserRole.technician),
              tasksProvider.overrideWith((ref) async => [createdTask, acceptedTask]),
              deletedTasksProvider.overrideWith((ref) async => const []),
              taskActionsProvider.overrideWith((ref) {
                fakeActions = _FakeTaskActions(ref);
                return fakeActions;
              }),
            ],
            child: const MaterialApp(
              home: WebTaskBoardScreen(scope: TaskBoardScope.assignedToMe),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Cooling Issue'), findsOneWidget);
        expect(find.text('Accepted Task'), findsOneWidget);
        // Exactly one Accept button (only on the newly created open task).
        expect(find.text('Accept'), findsOneWidget);

        await tester.tap(find.text('Accept'));
        await tester.pumpAndSettle();

        expect(fakeActions.acceptedTaskIds, [101]);
      },
    );

    testWidgets(
      'WebTaskBoardScreen narrow card view shows Accept button for technician',
      (tester) async {
        tester.view.physicalSize = const Size(700, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        late _FakeTaskActions fakeActions;
        final createdTask = makeTask(id: 201, title: 'Door Seal Broken').source!;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserProvider.overrideWithValue(user(UserRole.technician, 7)),
              currentUserRoleProvider.overrideWithValue(UserRole.technician),
              tasksProvider.overrideWith((ref) async => [createdTask]),
              deletedTasksProvider.overrideWith((ref) async => const []),
              taskActionsProvider.overrideWith((ref) {
                fakeActions = _FakeTaskActions(ref);
                return fakeActions;
              }),
            ],
            child: const MaterialApp(
              home: WebTaskBoardScreen(scope: TaskBoardScope.assignedToMe),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Door Seal Broken'), findsOneWidget);
        expect(find.text('Accept'), findsOneWidget);
        expect(find.text('Report'), findsOneWidget);

        await tester.tap(find.text('Accept'));
        await tester.pumpAndSettle();

        expect(fakeActions.acceptedTaskIds, [201]);
      },
    );

    testWidgets('TaskBoardCard renders Accept button when onAccept is passed',
        (tester) async {
      var accepted = false;
      final task = makeTask(id: 301, title: 'Mobile Card Task');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: TaskBoardCard(
                task: task,
                onTap: () {},
                onReport: () {},
                onAccept: () => accepted = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Accept'), findsOneWidget);
      expect(find.text('Report'), findsOneWidget);

      await tester.tap(find.text('Accept'));
      await tester.pump();
      expect(accepted, isTrue);
    });
  });
}
