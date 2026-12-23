import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart' as backend;
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/technicians/data/performance_provider.dart';
import 'package:evergreen/features/technicians/presentation/screens/technician_performance_screen.dart';
import 'package:evergreen/features/technicians/presentation/screens/technician_tasks_screen.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

backend.ServiceTask _task({
  required int id,
  required backend.TaskStatus status,
  required DateTime createdAt,
  DateTime? closedAt,
  DateTime? updatedAt,
  int? techId,
  String? techName,
  int? acceptedById,
  String? acceptedByName,
  int? managerId,
  String? managerName,
  int? rating,
  DateTime? deletedAt,
  backend.TaskPriorityLevel priority = backend.TaskPriorityLevel.high,
}) {
  return backend.ServiceTask(
    id: id,
    ticketNo: 'TK-$id',
    name: 'Job $id',
    status: status,
    priority: priority,
    createdAt: createdAt,
    closedAt: closedAt,
    updatedAt: updatedAt,
    deletedAt: deletedAt,
    rating: rating,
    technician: techId == null
        ? null
        : backend.TaskPerson(id: techId, name: techName ?? 'Tech $techId'),
    acceptedBy: acceptedById == null
        ? null
        : backend.TaskPerson(
            id: acceptedById,
            name: acceptedByName ?? 'Tech $acceptedById',
          ),
    manager: managerId == null
        ? null
        : backend.TaskPerson(id: managerId, name: managerName ?? ''),
  );
}

void main() {
  final now = DateTime.now();
  final rangeStart = DateTime(now.year, now.month, 1);
  final inRange = rangeStart.add(const Duration(hours: 2));
  final lastMonth = DateTime(now.year, now.month - 1, 10);

  test(
      'technicianPerformanceProvider deduplicates, excludes deleted, uses ownerId, and computes weighted metrics',
      () {
    final tasks = <backend.ServiceTask>[
      // Tech 1 (Arjun): 1 completed in 30 mins (0.5h), within SLA, rated 5
      _task(
        id: 1,
        status: backend.TaskStatus.closed,
        createdAt: inRange,
        closedAt: inRange.add(const Duration(minutes: 30)),
        techId: 1,
        techName: 'Arjun',
        rating: 5,
      ),
      // Duplicate row for TK-1 -> must not double count
      _task(
        id: 1,
        status: backend.TaskStatus.closed,
        createdAt: inRange,
        closedAt: inRange.add(const Duration(minutes: 30)),
        techId: 1,
        techName: 'Arjun',
        rating: 5,
      ),
      // Tech 1 (Arjun): 1 created last month, closed this month (4h, within 24h SLA, rated 3)
      _task(
        id: 2,
        status: backend.TaskStatus.closed,
        createdAt: lastMonth,
        closedAt: inRange.add(const Duration(hours: 4)),
        techId: 1,
        techName: 'Arjun',
        rating: 3,
      ),
      // Soft-deleted task for Tech 1 -> excluded
      _task(
        id: 3,
        status: backend.TaskStatus.open,
        createdAt: inRange,
        deletedAt: inRange,
        techId: 1,
        techName: 'Arjun',
      ),
      // Tech 2 (Ravi): 1 active overdue job (acceptedBy without technician)
      _task(
        id: 4,
        status: backend.TaskStatus.inProgress,
        createdAt: lastMonth,
        acceptedById: 2,
        acceptedByName: 'Ravi',
      ),
    ];

    final container = ProviderContainer(
      overrides: [
        tasksProvider.overrideWith((ref) async => tasks),
        performanceRangeProvider.overrideWith(
          (ref) => DateRange.fromPreset(RangePreset.month, now),
        ),
      ],
    );
    addTearDown(container.dispose);

    // Trigger tasksProvider load cleanly.
    container.read(tasksProvider);
    return container.read(tasksProvider.future).then((_) {
      final stats = container.read(technicianPerformanceProvider);
      expect(stats.length, 2);

      final arjun = stats.firstWhere((s) => s.name == 'Arjun');
      // 2 closed this month (TK-1 in 0.5h, TK-2 wait: created lastMonth so
      // resolutionHours for TK-2 is closedAt - lastMonth; both count in completed).
      expect(arjun.completed, 2);
      expect(arjun.active, 0);
      expect(arjun.totalJobs, 2);
      expect(arjun.completionRate, 100.0);
      expect(arjun.avgRating, 4.0); // (5 + 3) / 2
      expect(arjun.slaMetCount, 1); // TK-1 met 24h SLA; TK-2 exceeded 24h SLA
      expect(arjun.slaCompliance, 50.0);

      final ravi = stats.firstWhere((s) => s.name == 'Ravi');
      expect(ravi.completed, 0);
      expect(ravi.active, 1);
      expect(ravi.overdue, 1);
      expect(ravi.totalJobs, 1);

      // Summary SLA must be 1 / 2 = 50% (not diluted by Ravi's 0%!).
      final summary = PerformanceSummary.fromStats(stats);
      expect(summary.totalJobs, 3);
      expect(summary.completed, 2);
      expect(summary.activeJobs, 1);
      expect(summary.overdueJobs, 1);
      expect(summary.completionRate, closeTo(66.66, 0.1));
      expect(summary.slaCompliance, 50.0);
      expect(summary.avgRating, 4.0);
    });
  });

  for (final role in const [UserRole.superAdmin, UserRole.manager]) {
    testWidgets(
        '$role Web TechnicianPerformanceScreen displays real metrics without hardcoded placeholders',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final tasks = <backend.ServiceTask>[
        _task(
          id: 10,
          status: backend.TaskStatus.closed,
          createdAt: inRange,
          closedAt: inRange.add(const Duration(minutes: 30)),
          techId: 11,
          techName: 'Arjun',
          managerId: 21,
          managerName: 'Meena Manager',
          rating: 5,
        ),
        _task(
          id: 11,
          status: backend.TaskStatus.open,
          createdAt: inRange,
          techId: 12,
          techName: 'Kiran',
          managerId: 21,
          managerName: 'Meena Manager',
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(role),
            tasksProvider.overrideWith((ref) async => tasks),
            performanceRangeProvider.overrideWith(
              (ref) => DateRange.fromPreset(RangePreset.month, now),
            ),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: TechnicianPerformanceScreen(isWebOverride: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // No fabricated static deltas or "On Break" label anywhere.
      expect(find.textContaining('+12%'), findsNothing);
      expect(find.textContaining('+2.6%'), findsNothing);
      expect(find.textContaining('+3.2%'), findsNothing);
      expect(find.text('On Break'), findsNothing);

      // Real numbers: 2 Total Jobs (1 completed + 1 active -> 50.0% completion, 100.0% SLA, 0.5h avg resolution).
      expect(find.text('1 done'), findsOneWidget);
      expect(find.text('1 of 2 jobs'), findsOneWidget);
      expect(find.text('1 of 1 within SLA'), findsOneWidget);
      expect(find.text('0.5h'), findsOneWidget);
      expect(find.text('5.0'), findsWidgets);
      expect(find.text('Engineer Performance'), findsOneWidget);
      expect(find.text('Total Engineers'), findsOneWidget);

      // Top Performers includes Arjun (1 completed), excludes Kiran (0 completed).
      expect(find.text('100.0% SLA'), findsWidgets);

      // Switch to EG Manager tab -> updates labels accurately.
      await tester.tap(find.text('EG Manager'));
      await tester.pumpAndSettle();
      expect(find.text('Manager Performance'), findsOneWidget);
      expect(find.text('Total Managers'), findsOneWidget);
      expect(find.text('Meena Manager'), findsWidgets);
    });
  }

  test(
      'technicianPerformanceProvider counts completed tasks via updatedAt and labels by acceptedByName',
      () async {
    final container = ProviderContainer(
      overrides: [
        tasksProvider.overrideWith(
          (ref) async => [
            _task(
              id: 201,
              status: backend.TaskStatus.completed,
              createdAt: inRange,
              updatedAt: inRange.add(const Duration(minutes: 45)),
              techId: 30,
              techName: 'Original Assignee',
              acceptedById: 31,
              acceptedByName: 'Suresh',
              rating: 4,
            ),
          ],
        ),
        performanceRangeProvider.overrideWith(
          (ref) => DateRange.fromPreset(RangePreset.month, now),
        ),
      ],
    );
    addTearDown(container.dispose);

    await container.read(tasksProvider.future);
    final stats = container.read(technicianPerformanceProvider);
    expect(stats, hasLength(1));
    final suresh = stats.first;
    expect(suresh.personId, 31);
    expect(suresh.name, 'Suresh');
    expect(suresh.completed, 1);
    expect(suresh.active, 0);
    expect(suresh.slaCompliance, 100.0);
    expect(suresh.avgRating, 4.0);
    final summary = PerformanceSummary.fromStats(stats);
    expect(summary.completed, 1);
    expect(summary.activeJobs, 0);
  });

  testWidgets(
      'mobile performance screen matches website UI sections without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final tasks = <backend.ServiceTask>[
      _task(
        id: 301,
        status: backend.TaskStatus.completed,
        createdAt: inRange,
        updatedAt: inRange.add(const Duration(minutes: 30)),
        techId: 11,
        techName: 'Arjun',
        managerId: 21,
        managerName: 'Meena Manager',
        rating: 5,
      ),
      _task(
        id: 302,
        status: backend.TaskStatus.open,
        createdAt: inRange,
        techId: 12,
        techName: 'Kiran',
        managerId: 21,
        managerName: 'Meena Manager',
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
          tasksProvider.overrideWith((ref) async => tasks),
          performanceRangeProvider.overrideWith(
            (ref) => DateRange.fromPreset(RangePreset.month, now),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TechnicianPerformanceScreen(isWebOverride: false),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Old mobile-only UI is gone.
    expect(find.byKey(const ValueKey('mobile-performance-summary')), findsNothing);
    expect(find.text('Team Overview'), findsNothing);
    expect(find.text('Created'), findsNothing);
    expect(find.text('SLA Met'), findsNothing);

    // Website sections & cards render cleanly on mobile.
    expect(find.text('Performance'), findsOneWidget);
    expect(find.text('Active Jobs'), findsOneWidget);
    expect(find.text('Overdue SLA'), findsOneWidget);
    expect(find.text('Avg. Resolution'), findsOneWidget);
    expect(find.text('Avg. Rating'), findsOneWidget);
    expect(find.text('Performance Overview'), findsOneWidget);
    expect(find.text('Completion Rate'), findsOneWidget);
    expect(find.text('SLA Compliance'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Engineer Performance'),
      250,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(find.text('Job Status Distribution'), findsOneWidget);
    expect(find.text('Top Performers'), findsOneWidget);
    expect(find.text('Engineer Performance'), findsOneWidget);
    expect(find.text('Arjun'), findsWidgets);
    expect(find.text('Kiran'), findsWidgets);

    await tester.tap(find.text('EG Manager'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Manager Performance'),
      250,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(find.text('Manager Performance'), findsOneWidget);
    expect(find.text('Meena Manager'), findsWidgets);
  });

  testWidgets(
      'TechnicianTasksScreen deduplicates, excludes deleted, and matches ownerId',
      (tester) async {
    tester.view.physicalSize = const Size(480, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final tasks = <backend.ServiceTask>[
      _task(
        id: 401,
        status: backend.TaskStatus.open,
        createdAt: inRange,
        techId: 50,
        techName: 'Other Tech',
        acceptedById: 42,
        acceptedByName: 'Ravi',
      ),
      _task(
        id: 401,
        status: backend.TaskStatus.open,
        createdAt: inRange,
        techId: 50,
        techName: 'Other Tech',
        acceptedById: 42,
        acceptedByName: 'Ravi',
      ),
      _task(
        id: 402,
        status: backend.TaskStatus.open,
        createdAt: inRange,
        deletedAt: inRange,
        techId: 42,
        techName: 'Ravi',
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tasksProvider.overrideWith((ref) async => tasks),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TechnicianTasksScreen(
            technicianId: '42',
            technicianName: 'Ravi',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ravi'), findsOneWidget);
    expect(find.text('1 task'), findsOneWidget);
    expect(find.text('Open (1)'), findsOneWidget);
    expect(find.text('Job 401'), findsOneWidget);
  });
}
