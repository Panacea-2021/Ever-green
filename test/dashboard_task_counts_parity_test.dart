import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart' as backend;
import 'package:evergreen/features/amcs/data/amc_provider.dart';
import 'package:evergreen/features/amcs/domain/models/amc_contract.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/dashboard/data/analytics_history_provider.dart';
import 'package:evergreen/features/dashboard/data/analytics_provider.dart';
import 'package:evergreen/features/dashboard/data/dashboard_repository.dart';
import 'package:evergreen/features/dashboard/presentation/screens/home_screen.dart';
import 'package:evergreen/features/notifications/data/notifications_provider.dart';
import 'package:evergreen/features/tasks/data/task_provider.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:evergreen/web/screens/web_dashboard_screen.dart';
import 'package:evergreen/web/screens/web_task_board_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

backend.ServiceTask _serviceTask({
  required int id,
  required String status,
  int? technicianId,
  int? acceptedById,
  int clientId = 100,
  String? deletedAt,
}) {
  return backend.ServiceTask.fromJson({
    'id': id * 10,
    'status': status,
    'client': {'id': clientId, 'name': 'Client $clientId', 'phone': '900'},
    if (technicianId != null)
      'technician': {
        'id': technicianId,
        'name': 'Tech $technicianId',
        'phone': '800',
      },
    if (acceptedById != null)
      'accepted_by': {
        'id': acceptedById,
        'name': 'Tech $acceptedById',
        'phone': '800',
      },
    'updated_at': '2026-10-02T10:00:00Z',
    'task': {
      'id': id,
      'ticket_no': 'TKT-$id',
      'name': 'Task $id',
      'description': 'Desc $id',
      'call_type': 'breakdown',
      'priority': 'high',
      'approval': status == 'completed'
          ? 'completed'
          : status == 'closed'
              ? 'confirmed'
              : 'approved',
      'created_at': '2026-10-01T10:00:00Z',
      if (deletedAt != null) 'deleted_at': deletedAt,
    },
  });
}

List<backend.ServiceTask> _sampleTasks() => [
      // Unassigned open (visible to all technicians)
      _serviceTask(id: 1, status: 'open', clientId: 10),
      // Assigned to user 7 (Jr. Service Engineer / tech 7) across every status
      _serviceTask(id: 2, status: 'open', technicianId: 7, clientId: 10),
      _serviceTask(id: 3, status: 'hold', technicianId: 7, clientId: 11),
      _serviceTask(id: 4, status: 'in_progress', technicianId: 7, clientId: 10),
      _serviceTask(id: 5, status: 'in_progress', acceptedById: 7, clientId: 12),
      _serviceTask(id: 6, status: 'completed', technicianId: 7, clientId: 10),
      _serviceTask(id: 7, status: 'closed', technicianId: 7, clientId: 11),
      // Duplicate row for task 2 (mobile seniorTechnician deduplicates)
      _serviceTask(id: 2, status: 'open', technicianId: 7, clientId: 10),
      // Assigned to another technician (user 8) - hidden from tech 7
      _serviceTask(id: 8, status: 'open', technicianId: 8, clientId: 10),
      _serviceTask(id: 9, status: 'in_progress', technicianId: 8, clientId: 12),
      _serviceTask(id: 10, status: 'completed', technicianId: 8, clientId: 10),
      // Unassigned non-open - hidden from technicians
      _serviceTask(id: 11, status: 'hold', clientId: 10),
      // Soft-deleted task raised by client 10 and assigned to tech 7
      _serviceTask(
        id: 12,
        status: 'open',
        technicianId: 7,
        clientId: 10,
        deletedAt: '2026-10-03T10:00:00Z',
      ),
    ];

void main() {
  group('Dashboard vs My Tasks count parity across all roles', () {
    test('taskCountsProvider matches scoped board counts for every role',
        () async {
      final tasks = _sampleTasks();
      final taskItems = tasks.map(TaskItem.fromService).toList();

      for (final role in UserRole.values) {
        final userId = role == UserRole.client ? 10 : 7;
        final container = ProviderContainer(
          overrides: [
            currentUserRoleProvider.overrideWithValue(role),
            currentUserProvider.overrideWithValue(
              User(
                id: '$userId',
                email: 'u$userId@example.com',
                name: 'User $userId',
                role: role,
              ),
            ),
            tasksProvider.overrideWith((ref) async => tasks),
          ],
        );
        addTearDown(container.dispose);

        final counts = await container.read(taskCountsProvider.future);
        final expectedScoped = scopeTasksForRoleBoard(
          taskItems,
          role: role,
          userId: userId,
        );
        final expectedMap = countByServiceStatus(expectedScoped);

        expect(
          counts.of(backend.TaskStatus.open),
          expectedMap[ServiceStatus.open],
          reason: '${role.name} open',
        );
        expect(
          counts.of(backend.TaskStatus.hold),
          expectedMap[ServiceStatus.hold],
          reason: '${role.name} hold',
        );
        expect(
          counts.of(backend.TaskStatus.inProgress),
          expectedMap[ServiceStatus.inProgress],
          reason: '${role.name} inProgress',
        );
        expect(
          counts.of(backend.TaskStatus.completed),
          expectedMap[ServiceStatus.completed],
          reason: '${role.name} completed',
        );
        expect(
          counts.of(backend.TaskStatus.closed),
          expectedMap[ServiceStatus.closed],
          reason: '${role.name} closed',
        );
        expect(counts.total, expectedScoped.length, reason: '${role.name} total');
      }
    });

    test('scopeTasksForRoleBoard web scoping filters technicians and POC', () {
      final items = _sampleTasks().map(TaskItem.fromService).toList();

      // Jr. Service Engineer (seniorTechnician, id=7) on web sees:
      // id=1 (unassigned open), id=2 (x2 in raw list), id=3, id=4, id=5, id=6, id=7, id=12
      // Does NOT see id=8, 9, 10 (tech 8) or id=11 (unassigned hold).
      final jrScoped = scopeTasksForRoleBoard(
        items,
        role: UserRole.seniorTechnician,
        userId: 7,
        isWeb: true,
      );
      expect(jrScoped.map((t) => t.taskId), isNot(contains(8)));
      expect(jrScoped.map((t) => t.taskId), isNot(contains(9)));
      expect(jrScoped.map((t) => t.taskId), isNot(contains(10)));
      expect(jrScoped.map((t) => t.taskId), isNot(contains(11)));
      expect(jrScoped.map((t) => t.taskId), containsAll([1, 2, 3, 4, 5, 6, 7]));

      // POC (client, id=10) sees only tasks with clientId == 10.
      final pocScoped = scopeTasksForRoleBoard(
        items,
        role: UserRole.client,
        userId: 10,
        isWeb: true,
      );
      expect(pocScoped.every((t) => t.clientId == 10), isTrue);
      expect(pocScoped, isNotEmpty);

      // Super Admin / Manager / Company Manager see full server list.
      for (final role in [
        UserRole.superAdmin,
        UserRole.manager,
        UserRole.clientAdmin,
      ]) {
        expect(
          scopeTasksForRoleBoard(
            items,
            role: role,
            userId: 1,
            isWeb: true,
          ).length,
          items.length,
        );
      }
    });

    testWidgets(
      'WebDashboardScreen and WebTaskBoardScreen show identical status counts for Jr. Service Engineer',
      (tester) async {
        final tasks = _sampleTasks();
        final user = const User(
          id: '7',
          email: 'jr@example.com',
          name: 'Jr Engineer',
          role: UserRole.seniorTechnician,
        );

        List<Override> baseOverrides() => [
              currentUserRoleProvider.overrideWithValue(UserRole.seniorTechnician),
              currentUserProvider.overrideWithValue(user),
              tasksProvider.overrideWith((ref) async => tasks),
              deletedTasksProvider
                  .overrideWith((ref) async => const <backend.ServiceTask>[]),
              companiesProvider.overrideWith((ref) async => const []),
              amcRenewalsProvider.overrideWithValue(const <AmcContract>[]),
              dashboardUsersProvider.overrideWith((ref) async => const []),
            ];

        tester.view.physicalSize = const Size(1440, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        // 1. Render WebDashboardScreen using real taskCountsProvider (no override)
        await tester.pumpWidget(
          ProviderScope(
            overrides: baseOverrides(),
            child: const MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: WebDashboardScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 2. Capture every status count displayed on the Dashboard
        String dashboardStatusCount(String label) {
          final item = find.byKey(ValueKey('web-dashboard-status-$label'));
          final texts = tester.widgetList<Text>(
            find.descendant(of: item, matching: find.byType(Text)),
          );
          // Legend texts are [label, '$value', '($percentage%)'].
          return texts.elementAt(1).data!;
        }

        final dashOpen = dashboardStatusCount('Open');
        final dashInProgress = dashboardStatusCount('In Progress');
        final dashHold = dashboardStatusCount('Hold');
        final dashCompleted = dashboardStatusCount('Completed');
        final dashConfirmed = dashboardStatusCount('Confirmed');

        // 3. Render WebTaskBoardScreen ("My Tasks") with the exact same tasks
        await tester.pumpWidget(
          ProviderScope(
            overrides: baseOverrides(),
            child: const MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: WebTaskBoardScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        String myTasksTileCount(String label) {
          final tile = find.byKey(ValueKey('web-filter-$label'));
          final texts = tester
              .widgetList<Text>(
                find.descendant(of: tile, matching: find.byType(Text)),
              )
              .map((t) => t.data!)
              .toList();
          return texts.firstWhere((s) => int.tryParse(s) != null);
        }

        expect(dashOpen, myTasksTileCount('Open'));
        expect(dashInProgress, myTasksTileCount('In Progress'));
        expect(dashHold, myTasksTileCount('Hold'));
        expect(dashCompleted, myTasksTileCount('Completed'));
        expect(dashConfirmed, myTasksTileCount('Confirmed'));

        // Exact expected counts for Jr. Service Engineer (tech 7) on sample tasks:
        // Open: id=1 (unassigned) + id=2 (deduplicated) + id=12 (not deleted-filtered in seniorTechnician mobile mode) -> 3
        // In Progress: id=4 + id=5 -> 2
        // Hold: id=3 -> 1
        // Completed: id=6 -> 1
        // Confirmed: id=7 -> 1
        expect(dashOpen, '3');
        expect(dashInProgress, '2');
        expect(dashHold, '1');
        expect(dashCompleted, '1');
        expect(dashConfirmed, '1');
      },
    );

    testWidgets(
      'HomeScreen shows exact same status counts as scoped tasks for Jr. Service Engineer',
      (tester) async {
        final tasks = _sampleTasks();
        final user = const User(
          id: '7',
          email: 'jr@example.com',
          name: 'Jr Engineer',
          role: UserRole.seniorTechnician,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserRoleProvider.overrideWithValue(UserRole.seniorTechnician),
              currentUserProvider.overrideWithValue(user),
              tasksProvider.overrideWith((ref) async => tasks),
              companiesProvider.overrideWith((ref) async => const []),
              amcRenewalsProvider.overrideWithValue(const <AmcContract>[]),
              dashboardUsersProvider.overrideWith((ref) async => const []),
              monthlyStatsProvider.overrideWith((ref) async => null),
              analyticsHistoryProvider.overrideWith((ref) async => const []),
              unassignedTasksProvider.overrideWithValue(const []),
              unreadNotificationsCountProvider.overrideWith((ref) async => 0),
            ],
            child: const MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: HomeScreen(),
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));

        // Role CTA says "3 open tasks" (matches Open = 3, NOT active = 6)
        expect(find.text('3 open tasks'), findsOneWidget);
      },
    );
  });
}
