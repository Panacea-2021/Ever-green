import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart' as backend;
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/tasks/data/task_provider.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:evergreen/features/tasks/presentation/screens/task_details_screen.dart';
import 'package:evergreen/features/users/data/user_provider.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:evergreen/web/screens/web_task_board_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

TaskItem _ratedTask({
  int id = 303,
  dynamic rating = 4,
  dynamic feedback = 'Prompt and thorough repair',
  bool nestOnOuterRow = false,
  Map<String, dynamic>? clientSignature,
}) {
  final serviceTask = backend.ServiceTask.fromJson({
    'id': id * 10,
    'status': 'closed',
    if (nestOnOuterRow) 'rating': rating,
    if (nestOnOuterRow) 'feedback': feedback,
    if (clientSignature != null) 'client_signature': clientSignature,
    'client': {'id': 11, 'name': 'Client POC', 'phone': '9000000011'},
    'technician': {'id': 7, 'name': 'Tech Engineer', 'phone': '8000000007'},
    'updated_at': '2026-10-03T12:00:00Z',
    'task': {
      'id': id,
      'ticket_no': 'TKT-$id',
      'name': 'Cooling tower check',
      'description': 'Vibration inspection',
      'call_type': 'pm',
      'priority': 'medium',
      'approval': 'confirmed',
      'created_at': '2026-10-01T10:00:00Z',
      if (!nestOnOuterRow && clientSignature == null) 'rating': rating,
      if (!nestOnOuterRow && clientSignature == null) 'feedback': feedback,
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

void main() {
  test('ServiceTask extracts client rating and feedback from nested or outer payloads', () {
    final outer = _ratedTask(
      rating: '5.0',
      feedback: 'Excellent work',
      nestOnOuterRow: true,
    );
    expect(outer.rating, 5);
    expect(outer.feedback, 'Excellent work');

    final signature = _ratedTask(
      clientSignature: const {'rating': 4, 'comment': 'Fixed quickly'},
    );
    expect(signature.rating, 4);
    expect(signature.feedback, 'Fixed quickly');

    final unratedZero = _ratedTask(rating: 0, feedback: null);
    expect(unratedZero.rating, isNull);
  });

  for (final role in const [
    UserRole.client,
    UserRole.clientAdmin,
    UserRole.technician,
    UserRole.superAdmin,
  ]) {
    testWidgets(
      'TaskDetailsScreen prominently shows client rating and feedback for $role',
      (tester) async {
        final task = _ratedTask(rating: 4, feedback: 'Clean service');
        final user = User(
          id: role.isTechnicianLevel ? '7' : '11',
          email: 'user@example.com',
          name: 'Test User',
          role: role,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserRoleProvider.overrideWithValue(role),
              currentUserProvider.overrideWithValue(user),
              taskItemsProvider.overrideWithValue(AsyncData([task])),
              usersListProvider.overrideWith((ref) async => const []),
              taskTimelineProvider(task.taskId)
                  .overrideWith((ref) async => const []),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: TaskDetailsScreen(taskId: task.id),
            ),
          ),
        );
        await tester.pump();

        expect(find.byKey(const ValueKey('task-details-header-rating')), findsOneWidget);
        expect(find.byKey(const ValueKey('task-details-rating-card')), findsOneWidget);
        expect(find.text('Client Rating'), findsOneWidget);
        expect(find.text('Client Feedback'), findsOneWidget);
        expect(find.text('Clean service'), findsWidgets);
        expect(find.text('4 / 5'), findsWidgets);
      },
    );
  }

  testWidgets('WebTaskBoardScreen shows rating pill on rated task row', (tester) async {
    final task = _ratedTask(rating: 5, feedback: 'All good');
    const client = User(
      id: '11',
      email: 'client@example.com',
      name: 'Client POC',
      role: UserRole.client,
    );

    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.client),
          currentUserProvider.overrideWithValue(client),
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

    expect(find.byKey(ValueKey('task-rating-pill-${task.id}')), findsOneWidget);
    expect(find.text('5 / 5'), findsOneWidget);
  });
}
