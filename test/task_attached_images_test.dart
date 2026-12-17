import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart' as backend;
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/tasks/data/task_provider.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:evergreen/features/tasks/presentation/screens/task_details_screen.dart';
import 'package:evergreen/features/tasks/presentation/widgets/task_board_card.dart';
import 'package:evergreen/features/users/data/user_provider.dart';
import 'package:evergreen/features/tasks/presentation/widgets/task_workflow.dart'
    show showTaskImageViewer;
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:evergreen/web/screens/web_task_board_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

TaskItem _taskWithImages({
  int id = 101,
  List<String> images = const ['https://example.com/uploads/tasks/one.png'],
  List<String> outImages = const [],
  String? equipmentImage,
}) {
  final serviceTask = backend.ServiceTask.fromJson({
    'id': id * 10,
    'status': 'open',
    'client': {'id': 5, 'name': 'Client User', 'phone': '900'},
    'technician': {'id': 7, 'name': 'Tech User', 'phone': '800'},
    'updated_at': '2026-10-02T10:00:00Z',
    'task': {
      'id': id,
      'ticket_no': 'TKT-$id',
      'name': 'Chiller leak',
      'description': 'Water dripping from unit',
      'call_type': 'breakdown',
      'priority': 'high',
      'approval': 'approved',
      'created_at': '2026-10-01T10:00:00Z',
      'images': images,
      if (outImages.isNotEmpty) 'out_images': outImages,
      'equipment': {
        'id': 3,
        'name': 'Chiller',
        'eg_serial_number': 'EG-3',
        if (equipmentImage != null) 'image_url': equipmentImage,
        'company_link': 9,
        'company': {'id': 9, 'name': 'Acme Foods', 'branch_name': 'Main'},
      },
    },
  });
  return TaskItem.fromService(serviceTask);
}

void main() {
  testWidgets(
    'Web My Tasks shows View Image pill and opens viewer for technician',
    (tester) async {
      final task = _taskWithImages(
        images: const [
          'https://example.com/uploads/tasks/a.png',
          'https://example.com/uploads/tasks/b.png',
        ],
      );
      final tech = const User(
        id: '7',
        email: 'tech@example.com',
        name: 'Tech User',
        role: UserRole.technician,
      );

      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.technician),
            currentUserProvider.overrideWithValue(tech),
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

      final pill = find.byKey(ValueKey('task-image-pill-${task.id}'));
      expect(pill, findsOneWidget);
      expect(find.text('View Images (2)'), findsOneWidget);

      await tester.tap(pill);
      await tester.pump();
      expect(find.text('1 of 2'), findsOneWidget);

      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      expect(find.text('1 of 2'), findsNothing);
    },
  );

  testWidgets(
    'TaskBoardCard shows image count badge and opens viewer on tap',
    (tester) async {
      final task = _taskWithImages(
        images: const ['https://example.com/uploads/tasks/single.png'],
      );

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

      expect(find.text('1 of 1'), findsOneWidget);
    },
  );

  testWidgets(
    'TaskDetailsScreen displays all creation images under Images and hero opens viewer',
    (tester) async {
      final task = _taskWithImages(
        images: const [
          'https://example.com/uploads/tasks/one.png',
          'https://example.com/uploads/tasks/two.png',
        ],
      );
      final tech = const User(
        id: '7',
        email: 'tech@example.com',
        name: 'Tech User',
        role: UserRole.technician,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.technician),
            currentUserProvider.overrideWithValue(tech),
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

      // Both creation images belong under Images (not mislabeled as Completed Image / Screenshot).
      expect(find.text('Images'), findsOneWidget);
      expect(find.text('Completed Image'), findsNothing);
      expect(find.text('Completed Images'), findsNothing);
      expect(find.text('Screenshot'), findsNothing);
      expect(find.text('View 2 Images'), findsOneWidget);

      await tester.tap(find.text('View 2 Images'));
      await tester.pump();
      expect(find.text('1 of 2'), findsOneWidget);
    },
  );

  testWidgets(
    'TaskDetailsScreen does not label equipment fallback image as task Image when no task images uploaded',
    (tester) async {
      final task = _taskWithImages(
        images: const [],
        equipmentImage: 'https://example.com/uploads/equip/eq.png',
      );
      final tech = const User(
        id: '7',
        email: 'tech@example.com',
        name: 'Tech User',
        role: UserRole.technician,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.technician),
            currentUserProvider.overrideWithValue(tech),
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

      expect(find.text('Image'), findsNothing);
      expect(find.text('Images'), findsNothing);
      expect(find.text('Completed Image'), findsNothing);
      expect(find.text('Completed Images'), findsNothing);
      expect(find.text('Screenshot'), findsNothing);
    },
  );

  testWidgets(
    'TaskDetailsScreen shows task Images on the left and Completed Images on the right',
    (tester) async {
      final task = _taskWithImages(
        images: const ['https://example.com/uploads/tasks/orig.png'],
        outImages: const ['https://example.com/uploads/out_images/done.png'],
      );
      final tech = const User(
        id: '7',
        email: 'tech@example.com',
        name: 'Tech User',
        role: UserRole.technician,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.technician),
            currentUserProvider.overrideWithValue(tech),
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

      final leftTitle = find.text('Image');
      final rightTitle = find.text('Completed Image');
      expect(leftTitle, findsOneWidget);
      expect(rightTitle, findsOneWidget);
      expect(
        tester.getTopLeft(rightTitle).dx,
        greaterThan(tester.getTopLeft(leftTitle).dx),
      );
      expect(
        tester.getTopLeft(rightTitle).dy,
        equals(tester.getTopLeft(leftTitle).dy),
      );
      // Completed Image has comfortable breathing room to the right of Image,
      // while remaining grouped on the left half instead of pushed to 50%.
      final gap = tester.getTopLeft(rightTitle).dx - tester.getTopLeft(leftTitle).dx;
      expect(gap, greaterThanOrEqualTo(180));
      expect(tester.getTopLeft(rightTitle).dx, lessThan(350));
    },
  );

  testWidgets(
    'showTaskImageViewer allows switching between multiple images via arrows and thumbnails',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showTaskImageViewer(
                    context,
                    const [
                      'https://example.com/uploads/tasks/one.png',
                      'https://example.com/uploads/tasks/two.png',
                      'https://example.com/uploads/tasks/three.png',
                    ],
                  ),
                  child: const Text('Open Viewer'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Viewer'));
      await tester.pumpAndSettle();

      expect(find.text('1 of 3'), findsOneWidget);
      expect(find.byKey(const ValueKey('image-viewer-prev')), findsNothing);
      expect(find.byKey(const ValueKey('image-viewer-next')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('image-viewer-next')));
      await tester.pumpAndSettle();
      expect(find.text('2 of 3'), findsOneWidget);
      expect(find.byKey(const ValueKey('image-viewer-prev')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('image-viewer-thumb-2')));
      await tester.pumpAndSettle();
      expect(find.text('3 of 3'), findsOneWidget);
      expect(find.byKey(const ValueKey('image-viewer-next')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('image-viewer-prev')));
      await tester.pumpAndSettle();
      expect(find.text('2 of 3'), findsOneWidget);
    },
  );
}
