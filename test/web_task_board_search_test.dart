import 'package:evergreen/core/data/evergreen_repository.dart'
    show techniciansProvider;
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/tasks/data/task_provider.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:evergreen/web/screens/web_task_board_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingTaskActions extends TaskActions {
  _RecordingTaskActions(super._ref, this.onAssigned);

  final ValueChanged<int> onAssigned;

  @override
  Future<void> assign(TaskItem task, int technicianId) async {
    onAssigned(technicianId);
  }
}

TaskItem _task({
  required String title,
  required String companyName,
  TaskStatus status = TaskStatus.open,
  String assignee = '-',
}) =>
    TaskItem(
      id: '1',
      title: title,
      equipment: 'Pump',
      companyName: companyName,
      ticketNo: 'T-1',
      status: status,
      createdAt: DateTime(2026, 11, 13),
      assignee: assignee,
    );

const _viewer = User(
  id: '7',
  email: 'manager@example.com',
  name: 'Manager',
  role: UserRole.manager,
);

Widget _board({required List<TaskItem> tasks}) {
  return ProviderScope(
    overrides: [
      currentUserRoleProvider.overrideWithValue(UserRole.manager),
      currentUserProvider.overrideWithValue(_viewer),
      taskItemsProvider.overrideWithValue(AsyncData(tasks)),
      techniciansProvider.overrideWith((ref) async => const []),
      technicianStatsProvider.overrideWithValue(const <TechnicianStats>[]),
      taskActionsProvider.overrideWith(
        (ref) => _RecordingTaskActions(ref, (int id) {}),
      ),
    ],
    child: const MaterialApp(home: WebTaskBoardScreen()),
  );
}

Future<void> _enterSearch(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pump();
}

void main() {
  testWidgets('search by partial task name (case-insensitive)',
      (tester) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _board(
        tasks: [
          _task(title: 'Pump repair', companyName: 'Evergreen'),
          _task(title: 'Motor replacement', companyName: 'ACME'),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pump repair'), findsOneWidget);
    expect(find.text('Motor replacement'), findsOneWidget);

    await _enterSearch(tester, 'pum');
    await tester.pumpAndSettle();

    expect(find.text('Pump repair'), findsOneWidget);
    expect(find.text('Motor replacement'), findsNothing);
  });

  testWidgets('search by partial company name', (tester) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _board(
        tasks: [
          _task(title: 'Pump repair', companyName: 'Evergreen'),
          _task(title: 'Motor replacement', companyName: 'ACME'),
        ],
      ),
    );
    await tester.pumpAndSettle();

    await _enterSearch(tester, 'acme');
    await tester.pumpAndSettle();

    expect(find.text('Motor replacement'), findsOneWidget);
    expect(find.text('Pump repair'), findsNothing);
  });

  testWidgets('search with no match shows No matching tasks found',
      (tester) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _board(
        tasks: [
          _task(title: 'Pump repair', companyName: 'Evergreen'),
        ],
      ),
    );
    await tester.pumpAndSettle();

    await _enterSearch(tester, 'nonexistent');
    await tester.pumpAndSettle();

    expect(find.text('No matching tasks found'), findsOneWidget);
    expect(find.text('Pump repair'), findsNothing);
  });

  testWidgets('clearing the search restores the original list',
      (tester) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _board(
        tasks: [
          _task(title: 'Pump repair', companyName: 'Evergreen'),
          _task(title: 'Motor replacement', companyName: 'ACME'),
        ],
      ),
    );
    await tester.pumpAndSettle();

    await _enterSearch(tester, 'pum');
    await tester.pumpAndSettle();
    expect(find.text('Pump repair'), findsOneWidget);
    expect(find.text('Motor replacement'), findsNothing);

    await _enterSearch(tester, '');
    await tester.pumpAndSettle();
    expect(find.text('Pump repair'), findsOneWidget);
    expect(find.text('Motor replacement'), findsOneWidget);
  });

  testWidgets('search works together with the status filter', (tester) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _board(
        tasks: [
          _task(title: 'Alpha task', companyName: 'Evergreen'),
          _task(
            title: 'Beta task',
            companyName: 'Evergreen',
            status: TaskStatus.hold,
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    // Select the Open filter: Beta (Hold) is excluded.
    await tester.tap(find.text('Open').first);
    await tester.pumpAndSettle();
    expect(find.text('Alpha task'), findsOneWidget);
    expect(find.text('Beta task'), findsNothing);

    // Search for the Beta task: no result under the Open filter.
    await _enterSearch(tester, 'beta');
    await tester.pumpAndSettle();
    expect(find.text('No matching tasks found'), findsOneWidget);
    expect(find.text('Alpha task'), findsNothing);

    // Searching for the Alpha task under Open still shows it.
    await _enterSearch(tester, 'alpha');
    await tester.pumpAndSettle();
    expect(find.text('Alpha task'), findsOneWidget);
    expect(find.text('Beta task'), findsNothing);
  });

  testWidgets('search results are not hidden by pagination', (tester) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // Twelve tasks with the default page size of 10: only the first 10
    // would be visible without a search.
    final tasks = [
      for (var i = 0; i < 12; i++)
        _task(
          title: i == 10 ? 'Target task' : 'Task $i',
          companyName: 'Evergreen',
        ),
    ];
    await tester.pumpWidget(_board(tasks: tasks));
    await tester.pumpAndSettle();

    expect(find.text('Target task'), findsNothing);

    await _enterSearch(tester, 'target');
    await tester.pumpAndSettle();

    expect(find.text('Target task'), findsOneWidget);
    expect(find.text('Task 0'), findsNothing);
  });
}
