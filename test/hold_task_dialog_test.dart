import 'package:dio/dio.dart';
import 'package:evergreen/core/config/environment_config.dart';
import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/errors/failures.dart';
import 'package:evergreen/core/models/backend_models.dart' hide TaskStatus;
import 'package:evergreen/core/network/api_client.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/tasks/data/task_provider.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:evergreen/features/tasks/presentation/widgets/task_action_handler.dart';
import 'package:evergreen/features/tasks/presentation/widgets/task_workflow.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';

class _CapturingTaskActions extends Fake implements TaskActions {
  final List<({TaskItem task, HoldType type, String reason})> holds = [];

  @override
  Future<void> hold(
    TaskItem t, {
    required HoldType type,
    String sparePartNumber = '',
    String reason = '',
    String? imagePath,
  }) async {
    holds.add((task: t, type: type, reason: reason));
  }
}

class _FakeApiClient extends Fake implements ApiClient {
  _FakeApiClient(this.onPost);

  final Either<Failure, dynamic> Function(String path, Map<String, dynamic> data)
      onPost;

  @override
  Future<Either<Failure, T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    T Function(dynamic data)? parser,
  }) async {
    final result = onPost(path, Map<String, dynamic>.from(data as Map));
    return result.map((v) => v as T);
  }
}

void main() {
  setUpAll(() => EnvironmentConfig.initialize(Environment.dev));

  test('HoldType parses gate_pass and client_hold aliases', () {
    expect(HoldType.fromKey('gate_pass'), HoldType.gatePass);
    expect(HoldType.fromKey('Gate pass'), HoldType.gatePass);
    expect(HoldType.fromKey('client_hold'), HoldType.clientHold);
    expect(HoldType.fromKey('Client hold'), HoldType.clientHold);
  });

  testWidgets(
      'Hold Task dialog hides written reason for Gate pass/Client hold and requires it only for Others',
      (tester) async {
    tester.view.physicalSize = const Size(400, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final actions = _CapturingTaskActions();
    final task = TaskItem(
      id: '9',
      title: 'Chiller Check',
      equipment: 'Chiller',
      companyName: 'Evergreen',
      ticketNo: 'EG-9',
      status: TaskStatus.inProgress,
      createdAt: DateTime(2026, 12, 17),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.technician),
          taskActionsProvider.overrideWithValue(actions),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => Center(
                child: ElevatedButton(
                  onPressed: () =>
                      TaskActionHandler(context, ref).run(task, TaskAction.hold),
                  child: const Text('Open Hold'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Hold'));
    await tester.pumpAndSettle();

    expect(find.text('Spare required'), findsOneWidget);
    expect(find.text('Expert service required'), findsOneWidget);
    expect(find.text('Gate pass'), findsOneWidget);
    expect(find.text('Client hold'), findsOneWidget);
    expect(find.text('Others'), findsOneWidget);
    expect(find.text('Reason *'), findsNothing);
    expect(find.byType(TextField), findsNothing);

    // Selecting Gate pass keeps reason input hidden and submits directly.
    await tester.tap(find.text('Gate pass'));
    await tester.pump();
    expect(find.byType(TextField), findsNothing);

    // Switching to Others reveals the mandatory Reason * input.
    await tester.tap(find.text('Others'));
    await tester.pumpAndSettle();
    expect(find.text('Reason *'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);

    // Submitting Others without writing a reason should stay open with error.
    await tester.tap(find.text('Hold Task').last);
    await tester.pump();
    expect(find.text('Please enter a reason for hold'), findsOneWidget);
    expect(actions.holds, isEmpty);

    // Writing a reason for Others allows submission.
    await tester.enterText(
      find.byType(TextField),
      'Waiting at security desk',
    );
    await tester.pump();
    await tester.tap(find.text('Hold Task').last);
    await tester.pumpAndSettle();

    expect(actions.holds.length, 1);
    expect(actions.holds.first.type, HoldType.others);
    expect(actions.holds.first.reason, 'Waiting at security desk');
  });

  testWidgets('Hold Task dialog submits Client hold without written reason field',
      (tester) async {
    final actions = _CapturingTaskActions();
    final task = TaskItem(
      id: '10',
      title: 'AHU Service',
      equipment: 'AHU',
      companyName: 'Evergreen',
      ticketNo: 'EG-10',
      status: TaskStatus.inProgress,
      createdAt: DateTime(2026, 12, 17),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.manager),
          taskActionsProvider.overrideWithValue(actions),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => Center(
                child: ElevatedButton(
                  onPressed: () =>
                      TaskActionHandler(context, ref).run(task, TaskAction.hold),
                  child: const Text('Open Hold'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Hold'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Client hold'));
    await tester.pump();
    expect(find.byType(TextField), findsNothing);

    await tester.tap(find.text('Hold Task').last);
    await tester.pumpAndSettle();

    expect(actions.holds.length, 1);
    expect(actions.holds.first.type, HoldType.clientHold);
    expect(actions.holds.first.reason, 'Client hold');
  });

  test('TaskActions.hold falls back to others if backend rejects new enum key',
      () async {
    final recordedPayloads = <Map<String, dynamic>>[];
    final api = _FakeApiClient((path, body) {
      if (path != 'user/updateTaskStatus') {
        return const Right({'data': <dynamic>[]});
      }
      recordedPayloads.add(body);
      final hold = Map<String, dynamic>.from(body['hold'] as Map);
      if (hold['hold_reason'] == 'gate_pass') {
        return Left(
          ServerFailure(message: 'invalid hold_reason', statusCode: 400),
        );
      }
      return const Right({'success': true});
    });

    final container = ProviderContainer(
      overrides: [
        evergreenRepositoryProvider.overrideWithValue(EvergreenRepository(api)),
      ],
    );
    addTearDown(container.dispose);

    final task = TaskItem.fromService(
      ServiceTask.fromJson({
        'id': 55,
        'task': {'id': 77, 'name': 'Pump Check'},
      }),
    );

    await container.read(taskActionsProvider).hold(
          task,
          type: HoldType.gatePass,
          reason: 'Gate pass awaited',
        );

    expect(recordedPayloads.length, 2);
    expect((recordedPayloads[0]['hold'] as Map)['hold_reason'], 'gate_pass');
    expect((recordedPayloads[1]['hold'] as Map)['hold_reason'], 'others');
    expect(recordedPayloads[1]['reason'], 'Gate pass: Gate pass awaited');
  });
}
