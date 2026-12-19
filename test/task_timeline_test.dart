import 'package:dio/dio.dart';
import 'package:evergreen/core/config/environment_config.dart';
import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/errors/failures.dart';
import 'package:evergreen/core/models/backend_models.dart' as backend;
import 'package:evergreen/core/network/api_client.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/tasks/data/task_provider.dart';
import 'package:evergreen/features/tasks/domain/models/task_event.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:evergreen/features/tasks/presentation/screens/task_details_screen.dart';
import 'package:evergreen/features/tasks/presentation/widgets/task_timeline.dart';
import 'package:evergreen/features/tasks/presentation/widgets/task_workflow.dart';
import 'package:evergreen/features/users/data/user_provider.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';

class _TimelineStubApiClient implements ApiClient {
  _TimelineStubApiClient(this.handler);

  final Future<Either<Failure, Response<dynamic>>> Function(String path, dynamic data)
      handler;

  @override
  Future<Either<Failure, T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    T Function(dynamic data)? parser,
  }) async {
    final res = await handler(path, data);
    return res.map((r) => (parser != null ? parser(r.data) : r.data) as T);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _t0 = DateTime(2026, 10, 1, 9);

TaskEvent _event(
  int id,
  TaskEventType type,
  int minutes, {
  String actor = 'Ajay',
  String role = 'eg_super_admin',
  String? target,
  String? note,
}) =>
    TaskEvent(
      id: id,
      type: type,
      actorName: actor,
      actorRole: role,
      targetName: target,
      note: note,
      at: _t0.add(Duration(minutes: minutes)),
    );

final _events = [
  _event(
    1,
    TaskEventType.raised,
    0,
    actor: 'Priya',
    role: 'client',
    note: 'AC not cooling',
  ),
  _event(2, TaskEventType.assigned, 10, target: 'Ravi'),
  _event(3, TaskEventType.accepted, 20, actor: 'Ravi', role: 'technician'),
  _event(4, TaskEventType.started, 30, actor: 'Ravi', role: 'technician'),
  _event(
    5,
    TaskEventType.hold,
    90,
    actor: 'Ravi',
    role: 'technician',
    note: 'Spare Required',
  ),
  _event(6, TaskEventType.resumed, 150, actor: 'Ravi', role: 'technician'),
  _event(7, TaskEventType.completed, 210, actor: 'Ravi', role: 'technician'),
  _event(8, TaskEventType.closed, 240, actor: 'Priya', role: 'client'),
];

TaskItem _task({
  String assignee = 'Ravi',
  TaskStatus status = TaskStatus.inProgress,
  ApprovalState approval = ApprovalState.inService,
  int? clientId,
}) =>
    TaskItem(
      id: '5',
      title: 'T',
      equipment: 'E',
      companyName: 'C',
      ticketNo: '5',
      status: status,
      priority: TaskPriority.medium,
      createdAt: _t0,
      assignee: assignee,
      source: clientId == null
          ? null
          : backend.ServiceTask.fromJson({
              'id': 5,
              'client': {'id': clientId, 'name': 'U'},
            }),
      approval: approval,
    );

User _user(UserRole role) =>
    User(id: '9', email: 'u@x.com', name: 'U', role: role);

void main() {
  group('TaskEvent', () {
    test('fromJson reads the backend row', () {
      final e = TaskEvent.fromJson({
        'id': 3,
        'event': 'reassigned',
        'actor_link': 1,
        'actor_name': 'Ajay',
        'actor_role': 'eg_admin',
        'target_link': 7,
        'target_name': 'Ravi',
        'note': '  ',
        'created_at': '2026-10-01T09:00:00.000Z',
      });
      expect(e.type, TaskEventType.reassigned);
      expect(e.title, 'Reassigned to Ravi');
      expect(e.actorLabel, 'Ajay (Manager)');
      expect(e.note, isNull);
      expect(e.at, DateTime.utc(2026, 10, 1, 9).toLocal());
    });

    test('unknown events and system actors', () {
      final e = TaskEvent.fromJson({
        'id': 1,
        'event': 'something_new',
        'actor_name': 'Automatic assignment',
        'actor_role': 'system',
        'created_at': '2026-10-01T09:00:00Z',
      });
      expect(e.type, TaskEventType.unknown);
      expect(e.title, 'Updated');
      expect(e.actorLabel, 'Automatic assignment');
    });

    test(
        'parses UTC-naive SQL/ISO timestamps, alternate keys, and epoch values into local time',
        () {
      final expected = DateTime.utc(2026, 10, 1, 9, 15).toLocal();
      expect(
        TaskEvent.fromJson({
          'id': 1,
          'event': 'raised',
          'actor_name': 'A',
          'created_at': '2026-10-01T09:15:00',
        }).at,
        expected,
      );
      expect(
        TaskEvent.fromJson({
          'id': 2,
          'event': 'started',
          'actor_name': 'A',
          'created_at': '2026-10-01 09:15:00',
        }).at,
        expected,
      );
      expect(
        TaskEvent.fromJson({
          'id': 3,
          'event': 'completed',
          'actor_name': 'A',
          'createdAt': '2026-10-01 09:15:00 UTC',
        }).at,
        expected,
      );
      expect(
        TaskEvent.fromJson({
          'id': 4,
          'event': 'closed',
          'actor_name': 'A',
          'timestamp': expected.toUtc().millisecondsSinceEpoch,
        }).at,
        expected,
      );
    });
  });

  group('durations', () {
    test('summary splits working and hold time and stops at closing', () {
      final s = TaskTimelineSummary.from(
        _events,
        now: _t0.add(const Duration(days: 3)),
      );
      expect(s.finished, isTrue);
      expect(s.total, const Duration(minutes: 240));
      expect(s.working, const Duration(minutes: 120));
      expect(s.onHold, const Duration(minutes: 60));
    });

    test('an open hold runs to now', () {
      final s = TaskTimelineSummary.from(
        _events.take(5).toList(),
        now: _t0.add(const Duration(minutes: 120)),
      );
      expect(s.finished, isFalse);
      expect(s.onHold, const Duration(minutes: 30));
      expect(s.total, const Duration(minutes: 120));
    });

    test('per-step durations skip a final last step', () {
      final d = taskEventDurations(_events);
      expect(d[5], const Duration(minutes: 60));
      expect(d.containsKey(8), isFalse);
      final open = taskEventDurations(
        _events.take(2).toList(),
        now: _t0.add(const Duration(minutes: 25)),
      );
      expect(open[2], const Duration(minutes: 15));
    });

    test('formatTaskDuration', () {
      expect(formatTaskDuration(const Duration(seconds: 30)), '<1m');
      expect(formatTaskDuration(const Duration(minutes: 12)), '12m');
      expect(formatTaskDuration(const Duration(minutes: 185)), '3h 05m');
      expect(formatTaskDuration(const Duration(hours: 51)), '2d 3h');
    });
  });

  test('reportSteps keeps only the minimal steps', () {
    final steps = reportSteps([
      ..._events,
      _event(9, TaskEventType.reassigned, 15, actor: 'Ajay', target: 'Kiran'),
    ]);
    expect(steps.map((s) => s.$2), [
      'Raised',
      'Assigned',
      'Accepted',
      'Work started',
      'Completed',
      'Closed',
    ]);
    expect(steps[0].$3, 'By Priya');
    expect(steps[1].$3, 'To Kiran by Ajay');
    expect(steps.last.$3, 'By Priya');
  });

  group('complete / close permissions', () {
    test('super admin, manager, POC (own task) and client admin once assigned', () {
      for (final role in [
        UserRole.superAdmin,
        UserRole.manager,
        UserRole.client,
        UserRole.clientAdmin,
      ]) {
        final task = _task(clientId: role == UserRole.client ? 9 : 20);
        final u = _user(role);
        expect(
          canFinishTask(task, role, userId: u.backendId),
          isTrue,
          reason: '$role',
        );
        final actions = taskButtonsFor(task, u).map((b) => b.action);
        expect(actions, contains(TaskAction.markCompleted), reason: '$role');
        // Mobile: Mark Completed covers closing, so Close Task is not offered.
        expect(actions, isNot(contains(TaskAction.closeTask)), reason: '$role');
      }
      // POC cannot finish/confirm a task raised by someone else
      expect(
        canFinishTask(_task(clientId: 20), UserRole.client, userId: 9),
        isFalse,
      );
      expect(canFinishTask(_task(), UserRole.technician), isFalse);
    });

    test('not before assignment or once closed', () {
      expect(canFinishTask(_task(assignee: ''), UserRole.manager), isFalse);
      expect(
        canFinishTask(
          _task(status: TaskStatus.closed, approval: ApprovalState.confirmed),
          UserRole.manager,
        ),
        isFalse,
      );
    });

    test('completed tasks offer confirmation instead of closing', () {
      final done = _task(
        status: TaskStatus.closed,
        approval: ApprovalState.completed,
      );
      final actions =
          taskButtonsFor(done, _user(UserRole.manager)).map((b) => b.action);
      expect(actions, isNot(contains(TaskAction.markCompleted)));
      expect(actions, contains(TaskAction.confirmWork));
      expect(actions, isNot(contains(TaskAction.closeTask)));
    });
  });

  testWidgets('finish dialog returns the note', (tester) async {
    String? result = 'unset';
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result =
                await askTaskFinishNote(context, _task(), closing: true),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('finishNoteField')),
      '  Fixed  ',
    );
    await tester.tap(find.widgetWithText(ElevatedButton, 'Close'));
    await tester.pumpAndSettle();
    expect(result, 'Fixed');
  });

  testWidgets('timeline view shows steps, actors and durations',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TaskTimelineView(
              events: _events,
              now: _t0.add(const Duration(days: 1)),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Assigned to Ravi'), findsOneWidget);
    expect(find.text('Put on hold'), findsOneWidget);
    expect(find.textContaining('Priya (POC)'), findsWidgets);
    expect(find.text('1h 00m'), findsWidgets);
    expect(find.textContaining('On hold for'), findsNothing);
    expect(find.textContaining('Next step after'), findsNothing);
    expect(find.byKey(const Key('timelineSummary-Working')), findsOneWidget);
  });

  test(
      'taskTimelineProvider disposes cache on close so re-opening fetches latest timeline without actions',
      () async {
    EnvironmentConfig.initialize(Environment.dev);
    var calls = 0;
    final api = _TimelineStubApiClient((path, _) async {
      calls++;
      return Right(
        Response(
          requestOptions: RequestOptions(path: path),
          statusCode: 200,
          data: {
            'data': [
              {
                'id': 1,
                'event': 'raised',
                'actor_name': 'Ajay',
                'created_at': '2026-10-01T09:00:00Z',
              },
              if (calls >= 2)
                {
                  'id': 2,
                  'event': 'started',
                  'actor_name': 'Ravi',
                  'created_at': '2026-10-01T09:30:00Z',
                },
            ],
          },
        ),
      );
    });
    final repo = EvergreenRepository(api);

    final c1 = ProviderContainer(
      overrides: [evergreenRepositoryProvider.overrideWithValue(repo)],
    );
    final first = await c1.read(taskTimelineProvider(77).future);
    expect(first.length, 1);
    c1.dispose();

    // New mount/visit fetches updated timeline from API without requiring an action.
    final c2 = ProviderContainer(
      overrides: [evergreenRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(c2.dispose);
    final second = await c2.read(taskTimelineProvider(77).future);
    expect(second.length, 2);
    expect(second.last.type, TaskEventType.started);
  });

  testWidgets(
      'TaskDetailsScreen and TaskTimelineCard refresh button load newly updated timeline events without performing an action',
      (tester) async {
    EnvironmentConfig.initialize(Environment.dev);
    tester.view.physicalSize = const Size(520, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    var fetchCount = 0;
    final api = _TimelineStubApiClient((path, _) async {
      if (path == 'user/getTaskTimeline') {
        fetchCount++;
        return Right(
          Response(
            requestOptions: RequestOptions(path: path),
            statusCode: 200,
            data: {
              'data': [
                {
                  'id': 1,
                  'event': 'raised',
                  'actor_name': 'Priya',
                  'created_at': '2026-10-01T09:00:00Z',
                },
                if (fetchCount >= 2)
                  {
                    'id': 2,
                    'event': 'accepted',
                    'actor_name': 'Ravi Tech',
                    'created_at': '2026-10-01T09:15:00Z',
                  },
              ],
            },
          ),
        );
      }
      return Right(
        Response(
          requestOptions: RequestOptions(path: path),
          statusCode: 200,
          data: {'data': const []},
        ),
      );
    });

    final task = backend.ServiceTask(
      id: 707,
      ticketNo: 'EG-707',
      name: 'Walk-in Chiller',
      status: backend.TaskStatus.open,
      priority: backend.TaskPriorityLevel.medium,
      createdAt: _t0,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          evergreenRepositoryProvider.overrideWithValue(EvergreenRepository(api)),
          currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
          currentUserProvider.overrideWithValue(
            const User(
              id: '1',
              name: 'Admin',
              email: 'admin@test.com',
              role: UserRole.superAdmin,
            ),
          ),
          tasksProvider.overrideWith((ref) async => [task]),
          usersListProvider.overrideWith((ref) async => const []),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TaskDetailsScreen(taskId: '707'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tapping Refresh inside TaskTimelineCard or mobile hero header loads the
    // new timeline event without performing any task action.
    fetchCount = 1; // Ensure next refresh hits updated payload if initial mount already fetched >=2
    await tester.ensureVisible(find.byKey(const Key('timelineRefreshButton')));
    await tester.tap(find.byKey(const Key('timelineRefreshButton')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Ravi Tech'), findsWidgets);
  });

  test('hides Assigned when technician accepted directly (no manual/auto assign)',
      () {
    final selfClaim = [
      _event(
        1,
        TaskEventType.raised,
        0,
        actor: 'Priya',
        role: 'client',
      ),
      TaskEvent(
        id: 2,
        type: TaskEventType.assigned,
        actorId: 9,
        actorName: 'R Priyansh',
        actorRole: 'technician',
        targetId: 9,
        targetName: 'R Priyansh',
        at: _t0.add(const Duration(minutes: 10)),
      ),
      TaskEvent(
        id: 3,
        type: TaskEventType.accepted,
        actorId: 9,
        actorName: 'R Priyansh',
        actorRole: 'technician',
        at: _t0.add(const Duration(minutes: 10)),
      ),
    ];
    final visible = visibleTimelineEvents(selfClaim);
    expect(visible.map((e) => e.type), [
      TaskEventType.raised,
      TaskEventType.accepted,
    ]);
    expect(
      visible.any((e) => e.type == TaskEventType.assigned),
      isFalse,
    );
  });

  test('keeps Assigned for manual and auto assignment', () {
    final manual = visibleTimelineEvents(_events);
    expect(manual.any((e) => e.type == TaskEventType.assigned), isTrue);

    final auto = visibleTimelineEvents([
      _event(1, TaskEventType.raised, 0, actor: 'Priya', role: 'client'),
      TaskEvent(
        id: 2,
        type: TaskEventType.assigned,
        actorName: 'Automatic assignment',
        actorRole: 'system',
        targetId: 9,
        targetName: 'Ravi',
        at: _t0.add(const Duration(minutes: 15)),
      ),
    ]);
    expect(auto.any((e) => e.type == TaskEventType.assigned), isTrue);
  });
}
