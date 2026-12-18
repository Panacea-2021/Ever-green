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

void main() {
  testWidgets(
      'WebTaskBoardScreen shows Updated column between Created and Actions without overflow at narrow table width',
      (tester) async {
    tester.view.physicalSize = const Size(960, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final withSourceUpdate = TaskItem.fromService(
      backend.ServiceTask.fromJson({
        'id': 1,
        'status': 'in_progress',
        'updated_at': '2026-12-18T06:30:00Z',
        'task': {
          'id': 1,
          'ticket_no': 'EG-12',
          'name': 'Cooling check',
          'created_at': '2026-12-10T06:30:00Z',
        },
      }),
    );

    final withoutUpdate = TaskItem(
      id: '2',
      title: 'Valve replacement',
      equipment: 'Valve',
      companyName: 'Acme Foods',
      ticketNo: 'EG-13',
      status: TaskStatus.open,
      createdAt: DateTime(2026, 12, 11),
    );

    await tester.pumpWidget(_board([withSourceUpdate, withoutUpdate]));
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

    expect(find.text('10-12-2026'), findsOneWidget);
    expect(find.text('18-12-2026'), findsOneWidget);
    expect(find.text('-'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
