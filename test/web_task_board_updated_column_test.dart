import 'package:evergreen/core/data/evergreen_repository.dart'
    show techniciansProvider;
import 'package:evergreen/core/models/backend_models.dart' as backend;
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/tasks/data/task_provider.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:evergreen/web/screens/web_task_board_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _viewer = User(
  id: '7',
  email: 'manager@example.com',
  name: 'Manager',
  role: UserRole.manager,
);

Widget _board(List<TaskItem> tasks) {
  return ProviderScope(
    overrides: [
      currentUserRoleProvider.overrideWithValue(UserRole.manager),
      currentUserProvider.overrideWithValue(_viewer),
      taskItemsProvider.overrideWithValue(AsyncData(tasks)),
      techniciansProvider.overrideWith((ref) async => const []),
      technicianStatsProvider.overrideWithValue(const <TechnicianStats>[]),
    ],
    child: const MaterialApp(home: WebTaskBoardScreen()),
  );
}

String _expectedTime(DateTime dt) {
  final l = dt.toLocal();
  final h = l.hour % 12 == 0 ? 12 : l.hour % 12;
  final ampm = l.hour < 12 ? 'AM' : 'PM';
  return '${h.toString().padLeft(2, '0')}:'
      '${l.minute.toString().padLeft(2, '0')} $ampm';
}

void main() {
  test('TaskItem.lastUpdated picks latest timestamp across task edits, assignment, and creation',
      () {
    final createdOnly = TaskItem.fromService(
      backend.ServiceTask.fromJson({
        'id': 1,
        'status': 'open',
        'task': {
          'id': 1,
          'ticket_no': 'EG-1',
          'name': 'New task',
          'created_at': '2026-12-18T03:45:00Z',
        },
      }),
    );
    expect(createdOnly.lastUpdated, DateTime.utc(2026, 12, 18, 3, 45).toLocal());

    final taskEditNewerThanAssignment = TaskItem.fromService(
      backend.ServiceTask.fromJson({
        'id': 2,
        'status': 'in_progress',
        'updated_at': '2026-12-18T04:00:00Z',
        'task': {
          'id': 2,
          'ticket_no': 'EG-2',
          'name': 'Edited task',
          'created_at': '2026-12-18T03:00:00Z',
          'updated_at': '2026-12-18T05:15:00Z',
        },
      }),
    );
    expect(
      taskEditNewerThanAssignment.lastUpdated,
      DateTime.utc(2026, 12, 18, 5, 15).toLocal(),
    );
  });

  testWidgets(
      'WebTaskBoardScreen shows Updated latest time between Created and Actions without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(960, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final updatedAt = DateTime.utc(2026, 12, 18, 6, 30);
    final updatedTask = TaskItem.fromService(
      backend.ServiceTask.fromJson({
        'id': 1,
        'status': 'in_progress',
        'updated_at': updatedAt.toIso8601String(),
        'task': {
          'id': 1,
          'ticket_no': 'EG-12',
          'name': 'Cooling check',
          'created_at': '2026-12-10T06:30:00Z',
        },
      }),
    );

    final createdAtOnly = DateTime(2026, 12, 11, 9, 15);
    final newlyCreated = TaskItem(
      id: '2',
      title: 'Valve replacement',
      equipment: 'Valve',
      companyName: 'Acme Foods',
      ticketNo: 'EG-13',
      status: TaskStatus.open,
      createdAt: createdAtOnly,
    );

    await tester.pumpWidget(_board([updatedTask, newlyCreated]));
    await tester.pumpAndSettle();

    final createdHeader = find.text('CREATED');
    final updatedHeader = find.text('UPDATED');
    final actionsHeader = find.text('ACTIONS');

    expect(createdHeader, findsOneWidget);
    expect(updatedHeader, findsOneWidget);
    expect(actionsHeader, findsOneWidget);

    final createdDx = tester.getTopLeft(createdHeader).dx;
    final updatedDx = tester.getTopLeft(updatedHeader).dx;
    final actionsDx = tester.getTopLeft(actionsHeader).dx;
    expect(updatedDx, greaterThan(createdDx));
    expect(actionsDx, greaterThan(updatedDx));

    // Updated column shows the latest updated time (or creation time when newly created).
    expect(find.text(_expectedTime(updatedAt)), findsOneWidget);
    expect(find.text('09:15 AM'), findsOneWidget);
    expect(find.text('10-12-2026'), findsOneWidget);
    expect(find.text('11-12-2026'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
