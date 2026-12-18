import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart' as backend;
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/tasks/data/task_provider.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:evergreen/features/tasks/presentation/screens/task_details_screen.dart';
import 'package:evergreen/features/tasks/presentation/widgets/task_board_card.dart';
import 'package:evergreen/features/tasks/presentation/widgets/task_list_card.dart';
import 'package:evergreen/features/users/data/user_provider.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:evergreen/web/screens/web_task_board_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

TaskItem _completedTask({
  int id = 202,
  List<String> images = const [],
  dynamic outImages = const [
    'https://example.com/uploads/out_images/after1.png',
    'uploads/out_images/after2.png',
  ],
  List<Map<String, dynamic>> holdReasons = const [],
  String? actionTaken = 'Replaced faulty sensor and tested cooling',
}) {
  final serviceTask = backend.ServiceTask.fromJson({
    'id': id * 10,
    'status': 'completed',
    'client': {'id': 11, 'name': 'Company Manager', 'phone': '9000000011'},
    'technician': {'id': 7, 'name': 'Tech Engineer', 'phone': '8000000007'},
    'updated_at': '2026-10-03T12:00:00Z',
    'task': {
      'id': id,
      'ticket_no': 'TKT-$id',
      'name': 'Compressor overheat',
      'description': 'High temperature alarm',
      'call_type': 'breakdown',
      'priority': 'high',
      'approval': 'completed',
      'created_at': '2026-10-01T10:00:00Z',
      if (actionTaken != null) 'action_taken': actionTaken,
      'images': images,
      'out_images': outImages,
      'hold_reason': holdReasons,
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

const _clientAdmin = User(
  id: '11',
  email: 'clientadmin@example.com',
  name: 'Company Manager',
  role: UserRole.clientAdmin,
);

const _clientPoc = User(
  id: '11',
  email: 'client@example.com',
  name: 'Client POC',
  role: UserRole.client,
);

void main() {
  test('ServiceTask and TaskItem normalize and preserve technician out_images', () {
    final task = _completedTask(
      outImages: '["uploads/out_images/shot1.png", "https://example.com/shot2.png"]',
      holdReasons: const [
        {
          'id': 1,
          'hold_reason': 'spare_parts',
          'image': 'uploads/out_images/hold.png',
          'is_active': false,
        },
      ],
    );

    expect(task.screenshotUrls.length, 2);
    expect(task.screenshotUrls.first, startsWith('http'));
    expect(task.technicianScreenshots.length, 3);
    expect(
      task.technicianScreenshots.any((u) => u.endsWith('uploads/out_images/hold.png')),
      isTrue,
    );

    final copied = task.copyWith(title: 'Updated');
    expect(copied.screenshotUrls, task.screenshotUrls);

    final roundTrip = TaskItem.fromJson(task.toJson());
    expect(roundTrip.screenshotUrls, task.screenshotUrls);
  });

  testWidgets(
    'client_admin sees technician Screenshots pill and opens viewer on Web My Service Tasks',
    (tester) async {
      final task = _completedTask();
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.clientAdmin),
            currentUserProvider.overrideWithValue(_clientAdmin),
            taskItemsProvider.overrideWithValue(AsyncData([task])),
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

      // Switch to Completed tab where completed tasks awaiting confirmation appear.
      await tester.tap(find.text('Completed'));
      await tester.pump();

      final pill = find.byKey(ValueKey('task-screenshot-pill-${task.id}'));
      expect(pill, findsOneWidget);
      expect(find.text('Completed Images (2)'), findsOneWidget);

      await tester.tap(pill);
      await tester.pump();
      expect(find.text('1 of 2'), findsOneWidget);

      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      expect(find.text('1 of 2'), findsNothing);
    },
  );

  testWidgets(
    'TaskBoardCard allows client_admin to open technician screenshots',
    (tester) async {
      final task = _completedTask();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TaskBoardCard(
              task: task,
              onTap: () {},
              onReport: () {},
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byIcon(Icons.photo_library_outlined), findsOneWidget);
      await tester.tap(find.byIcon(Icons.photo_library_outlined));
      await tester.pump();
      expect(find.text('1 of 2'), findsOneWidget);
    },
  );

  testWidgets(
    'client_admin sees technician Screenshots, Work Done, and preview inside Confirm Work dialog on TaskDetailsScreen',
    (tester) async {
      final task = _completedTask();
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.clientAdmin),
            currentUserProvider.overrideWithValue(_clientAdmin),
            taskItemsProvider.overrideWithValue(AsyncData([task])),
            usersListProvider.overrideWith((ref) async => const []),
            taskTimelineProvider(task.taskId).overrideWith((ref) async => const []),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: TaskDetailsScreen(taskId: task.id),
          ),
        ),
      );
      await tester.pump();

      // Task details renders Completed Images section side-by-side and Work Done summary.
      expect(find.text('Completed Images'), findsOneWidget);
      expect(find.text('Screenshots'), findsNothing);
      expect(find.textContaining('Replaced faulty sensor'), findsOneWidget);
      expect(find.text('View 2 Images'), findsOneWidget);

      // Opening Confirm & Rate sheet shows completed images inline and lets user zoom.
      final rateBtn = find.byKey(const ValueKey('task-action-rate'));
      await tester.ensureVisible(rateBtn);
      await tester.tap(rateBtn);
      await tester.pumpAndSettle();

      expect(find.text('Completed Images (2)'), findsOneWidget);
      final previewThumb = find.byKey(ValueKey('confirm-screenshot-${task.id}-0'));
      await tester.ensureVisible(previewThumb);
      expect(previewThumb, findsOneWidget);
      await tester.tap(previewThumb);
      await tester.pump();

      expect(find.text('1 of 2'), findsOneWidget);
    },
  );

  test('ServiceTask parses screenshots nested under feedbacks and task_user', () {
    final serviceTask = backend.ServiceTask.fromJson({
      'id': 501,
      'status': 'completed',
      'client': {'id': 11, 'name': 'Client POC', 'phone': '9000000011'},
      'technician': {'id': 7, 'name': 'Tech Engineer', 'phone': '8000000007'},
      'task_user': {
        'out_images': ['uploads/out_images/tu1.png'],
      },
      'task': {
        'id': 50,
        'ticket_no': 'TKT-50',
        'name': 'Freezer defrost',
        'description': 'Ice buildup',
        'call_type': 'breakdown',
        'priority': 'medium',
        'approval': 'completed',
        'feedbacks': [
          {
            'out_images': ['https://example.com/uploads/out_images/fb1.png'],
          },
        ],
      },
    });
    final task = TaskItem.fromService(serviceTask);
    expect(task.technicianScreenshots.length, 2);
    expect(
      task.technicianScreenshots.any((u) => u.endsWith('uploads/out_images/tu1.png')),
      isTrue,
    );
    expect(
      task.technicianScreenshots.contains('https://example.com/uploads/out_images/fb1.png'),
      isTrue,
    );
  });

  testWidgets(
    'client (POC) sees technician Screenshots pill on Web My Service Tasks and opens viewer',
    (tester) async {
      final task = _completedTask();
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.client),
            currentUserProvider.overrideWithValue(_clientPoc),
            taskItemsProvider.overrideWithValue(AsyncData([task])),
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

      await tester.tap(find.text('Completed'));
      await tester.pump();

      final pill = find.byKey(ValueKey('task-screenshot-pill-${task.id}'));
      expect(pill, findsOneWidget);
      await tester.tap(pill);
      await tester.pump();
      expect(find.text('1 of 2'), findsOneWidget);
    },
  );

  testWidgets(
    'client (POC) sees screenshot pill on TaskBoardCard and TaskListCard and opens viewer',
    (tester) async {
      final task = _completedTask();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  TaskBoardCard(
                    task: task,
                    onTap: () {},
                    onReport: () {},
                  ),
                  TaskListCard(task: task),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final boardPill =
          find.byKey(ValueKey('board-card-screenshot-pill-${task.id}'));
      final listPill =
          find.byKey(ValueKey('list-card-screenshot-pill-${task.id}'));
      expect(boardPill, findsOneWidget);
      expect(listPill, findsOneWidget);

      await tester.tap(boardPill);
      await tester.pump();
      expect(find.text('1 of 2'), findsOneWidget);

      await tester.tap(find.byTooltip('Close'));
      await tester.pump();

      await tester.tap(listPill);
      await tester.pump();
      expect(find.text('1 of 2'), findsOneWidget);
    },
  );

  testWidgets(
    'client (POC) sees technician Screenshots, Work Done, and Confirm & Rate preview on TaskDetailsScreen',
    (tester) async {
      final task = _completedTask();
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.client),
            currentUserProvider.overrideWithValue(_clientPoc),
            taskItemsProvider.overrideWithValue(AsyncData([task])),
            usersListProvider.overrideWith((ref) async => const []),
            taskTimelineProvider(task.taskId).overrideWith((ref) async => const []),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: TaskDetailsScreen(taskId: task.id),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Completed Images'), findsOneWidget);
      expect(find.text('Screenshots'), findsNothing);
      expect(find.textContaining('Replaced faulty sensor'), findsOneWidget);
      expect(find.text('View 2 Images'), findsOneWidget);

      final rateBtn = find.byKey(const ValueKey('task-action-rate'));
      await tester.ensureVisible(rateBtn);
      await tester.tap(rateBtn);
      await tester.pumpAndSettle();

      expect(find.text('Completed Images (2)'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('confirm-screenshot-${task.id}-0')));
      await tester.pump();
      expect(find.text('1 of 2'), findsOneWidget);
    },
  );
}
