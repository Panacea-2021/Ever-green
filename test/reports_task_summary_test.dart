import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/features/reports/data/report_exporter.dart';
import 'package:evergreen/features/reports/data/reports_provider.dart';
import 'package:evergreen/features/reports/domain/models/report_models.dart';
import 'package:evergreen/features/reports/presentation/screens/reports_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const sampleReport = TaskSummaryReport(
    totalTasks: 42,
    openTasks: 10,
    inProgressTasks: 8,
    completedTasks: 12,
    closedTasks: 7,
    holdTasks: 3,
    deletedTasks: 2,
    overdueCount: 4,
    escalatedCount: 1,
    avgResolutionHours: 14,
    tasksByStatus: [
      ChartData(label: 'open', value: 10),
      ChartData(label: 'hold', value: 3),
      ChartData(label: 'in_progress', value: 8),
      ChartData(label: 'completed', value: 12),
      ChartData(label: 'confirmed', value: 7),
    ],
    tasksByPriority: [
      ChartData(label: 'high', value: 15),
      ChartData(label: 'medium', value: 20),
      ChartData(label: 'low', value: 7),
    ],
    tasksByCallType: [
      ChartData(label: 'pm', value: 18),
      ChartData(label: 'breakdown', value: 24),
    ],
    dailyTrend: [
      TrendData(date: '2026-12-10', created: 4, completed: 3),
      TrendData(date: '2026-12-11', created: 6, completed: 5),
      TrendData(date: '2026-12-12', created: 2, completed: 4),
    ],
  );

  const emptyDashboard = ReportsDashboard(
    tasksSummary: TasksSummary(total: 0, open: 0, completed: 0),
    techniciansSummary:
        TechniciansSummary(total: 0, active: 0, avgPerformance: 0),
    amcsSummary: AmcsSummary(total: 0, active: 0, expiringSoon: 0),
    equipmentSummary: EquipmentSummary(total: 0),
    slaCompliance: 0,
    recentActivity: [],
  );

  test('taskSummarySheets omits Tasks by call type sheet', () {
    final sheetNames =
        taskSummarySheets(sampleReport).map((s) => s.title).toList();
    expect(sheetNames, contains('Task summary'));
    expect(sheetNames, contains('Tasks by priority'));
    expect(sheetNames, contains('Tasks by status'));
    expect(sheetNames, contains('Daily trend'));
    expect(sheetNames, isNot(contains('Tasks by call type')));
  });

  Future<void> pumpTaskSummary(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          reportsDashboardProvider.overrideWith((ref) async => emptyDashboard),
          taskSummaryReportProvider.overrideWith((ref) async => sampleReport),
          equipmentsProvider(null).overrideWith((ref) async => const []),
          companiesProvider.overrideWith((ref) async => const []),
          reportYearsProvider.overrideWith((ref) async => [2026]),
        ],
        child: const MaterialApp(
          home: ReportsScreen(isWebOverride: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Task Summary').first);
    await tester.pumpAndSettle();
  }

  testWidgets(
      'Task Summary hides Tasks by Type and aligns cards cleanly on wide screens',
      (tester) async {
    await pumpTaskSummary(tester, const Size(1440, 1200));

    expect(find.text('Task Summary Report'), findsOneWidget);
    expect(find.text('Tasks by Type'), findsNothing);
    expect(find.text('Tasks by Status'), findsOneWidget);
    expect(find.text('Tasks by Priority'), findsOneWidget);
    expect(find.text('Daily Trend (Last 14 Days)'), findsOneWidget);

    // All 7 KPI cards sit in one aligned horizontal row with equal heights.
    final kpiRow = find.ancestor(
      of: find.text('Total'),
      matching: find.byType(Row),
    ).first;
    final kpiLabels = [
      'Total',
      'Open',
      'Hold',
      'In Progress',
      'Completed',
      'Confirmed',
      'Deleted',
    ];
    final firstY = tester.getTopLeft(find.text('Total')).dy;
    final firstCard = tester.getRect(
      find.ancestor(of: find.text('Total'), matching: find.byType(AnimatedContainer)).first,
    );
    for (final label in kpiLabels) {
      final labelFinder = find.descendant(of: kpiRow, matching: find.text(label));
      expect(labelFinder, findsOneWidget);
      expect(
        (tester.getTopLeft(labelFinder).dy - firstY).abs(),
        lessThan(2.0),
      );
      final cardRect = tester.getRect(
        find.ancestor(of: labelFinder, matching: find.byType(AnimatedContainer)).first,
      );
      expect(cardRect.height, firstCard.height);
    }

    // Status and Priority report cards have matching height.
    final statusCard = find
        .ancestor(
          of: find.text('Tasks by Status'),
          matching: find.byType(Container),
        )
        .first;
    final priorityCard = find
        .ancestor(
          of: find.text('Tasks by Priority'),
          matching: find.byType(Container),
        )
        .first;
    final statusRect = tester.getRect(statusCard);
    final priorityRect = tester.getRect(priorityCard);
    expect(statusRect.top, priorityRect.top);
    expect(statusRect.height, priorityRect.height);
  });

  testWidgets(
      'Task Summary lays out cards without overflow on narrower viewports',
      (tester) async {
    await pumpTaskSummary(tester, const Size(920, 1000));

    expect(find.text('Tasks by Type'), findsNothing);
    expect(find.text('Tasks by Status'), findsOneWidget);
    expect(find.text('Tasks by Priority'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
