import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart' as backend;
import 'package:evergreen/features/reports/data/report_exporter.dart';
import 'package:evergreen/features/reports/data/reports_provider.dart';
import 'package:evergreen/features/reports/domain/models/report_models.dart';
import 'package:evergreen/features/reports/presentation/screens/reports_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

backend.ServiceTask _lowTask({
  required int id,
  required backend.TaskStatus status,
  required DateTime createdAt,
  DateTime? closedAt,
  DateTime? updatedAt,
  DateTime? deletedAt,
}) {
  return backend.ServiceTask(
    id: id,
    ticketNo: 'TK-$id',
    name: 'Low Task $id',
    status: status,
    priority: backend.TaskPriorityLevel.low,
    createdAt: createdAt,
    closedAt: closedAt,
    updatedAt: updatedAt,
    deletedAt: deletedAt,
  );
}

void main() {
  test('PriorityCompliance & SlaComplianceReport derive rate from counts if null', () {
    final p = PriorityCompliance.fromJson({
      'priority': 'low',
      'total': 4,
      'compliant': 3,
      'rate': null,
    });
    expect(p.rate, 75);

    final r = SlaComplianceReport.fromJson({
      'totalTickets': 5,
      'withinSla': 4,
      'slaBreached': 1,
      'complianceRate': null,
    });
    expect(r.complianceRate, 80);
  });

  test('enrichSlaComplianceFromTasks measures unmeasured low tasks from live tasks', () {
    final now = DateTime(2026, 12, 16, 12, 0);
    const backendReport = SlaComplianceReport(
      totalTickets: 4,
      withinSla: 3,
      slaBreached: 1,
      complianceRate: 75,
      avgResponseTime: 2,
      avgResolutionTime: 18,
      complianceByPriority: [
        PriorityCompliance(priority: 'high', total: 4, compliant: 3, rate: 75),
        PriorityCompliance(priority: 'low', total: 0, compliant: 0, rate: null),
      ],
      complianceByTechnician: [],
      breachReasons: [],
      monthlyTrend: [],
    );

    final tasks = <backend.ServiceTask>[
      // Completed within 72h SLA (updatedAt fallback, no closedAt)
      _lowTask(
        id: 1,
        status: backend.TaskStatus.completed,
        createdAt: now.subtract(const Duration(hours: 20)),
        updatedAt: now.subtract(const Duration(hours: 10)),
      ),
      // Duplicate row -> must not double count
      _lowTask(
        id: 1,
        status: backend.TaskStatus.completed,
        createdAt: now.subtract(const Duration(hours: 20)),
        updatedAt: now.subtract(const Duration(hours: 10)),
      ),
      // Overdue open low task (> 72h) -> breached
      _lowTask(
        id: 2,
        status: backend.TaskStatus.open,
        createdAt: now.subtract(const Duration(hours: 90)),
      ),
      // Soft-deleted -> excluded
      _lowTask(
        id: 3,
        status: backend.TaskStatus.open,
        createdAt: now.subtract(const Duration(hours: 90)),
        deletedAt: now,
      ),
    ];

    final enriched = enrichSlaComplianceFromTasks(
      backendReport,
      tasks,
      ReportDateRange.all,
      now: now,
    );

    final low = enriched.complianceByPriority
        .firstWhere((e) => e.priority == 'low');
    expect(low.total, 2);
    expect(low.compliant, 1);
    expect(low.rate, 50);

    // Overall reflects added low tasks (3+1 = 4 within, 1+1 = 2 breached -> 67%)
    expect(enriched.withinSla, 4);
    expect(enriched.slaBreached, 2);
    expect(enriched.complianceRate, 67);
    expect(enriched.totalTickets, 6);
  });

  test('enrichSlaComplianceFromTasks treats active within-SLA low tasks as 100%', () {
    final now = DateTime(2026, 12, 16, 12, 0);
    const backendReport = SlaComplianceReport(
      totalTickets: 0,
      withinSla: 0,
      slaBreached: 0,
      complianceRate: null,
      avgResponseTime: 0,
      avgResolutionTime: 0,
      complianceByPriority: [
        PriorityCompliance(priority: 'low', total: 0, compliant: 0, rate: null),
      ],
      complianceByTechnician: [],
      breachReasons: [],
      monthlyTrend: [],
    );

    final enriched = enrichSlaComplianceFromTasks(
      backendReport,
      [
        _lowTask(
          id: 10,
          status: backend.TaskStatus.open,
          createdAt: now.subtract(const Duration(hours: 12)),
        ),
      ],
      ReportDateRange.all,
      now: now,
    );

    final low = enriched.complianceByPriority.first;
    expect(low.total, 1);
    expect(low.compliant, 1);
    expect(low.rate, 100);
    expect(enriched.complianceRate, 100);
  });

  test('slaSheets exports No tasks when a priority has zero tasks and null rate', () {
    const report = SlaComplianceReport(
      totalTickets: 2,
      withinSla: 2,
      slaBreached: 0,
      complianceRate: 100,
      avgResponseTime: 1,
      avgResolutionTime: 5,
      complianceByPriority: [
        PriorityCompliance(priority: 'low', total: 0, compliant: 0, rate: null),
      ],
      complianceByTechnician: [],
      breachReasons: [],
      monthlyTrend: [],
    );

    final sheet = slaSheets(report)
        .firstWhere((s) => s.title == 'Compliance by priority');
    expect(sheet.rows.single, ['low', '0', '0', 'No tasks']);
  });

  testWidgets('Web SLA Compliance renders measured low rate and No tasks fallback',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const emptyDashboard = ReportsDashboard(
      tasksSummary: TasksSummary(total: 0, open: 0, completed: 0),
      techniciansSummary:
          TechniciansSummary(total: 0, active: 0, avgPerformance: 0),
      amcsSummary: AmcsSummary(total: 0, active: 0, expiringSoon: 0),
      equipmentSummary: EquipmentSummary(total: 0),
      slaCompliance: 0,
      recentActivity: [],
    );
    const slaReport = SlaComplianceReport(
      totalTickets: 5,
      withinSla: 4,
      slaBreached: 1,
      complianceRate: 80,
      avgResponseTime: 2,
      avgResolutionTime: 16,
      complianceByPriority: [
        PriorityCompliance(priority: 'high', total: 3, compliant: 3, rate: 100),
        PriorityCompliance(priority: 'low', total: 2, compliant: 1, rate: 50),
        PriorityCompliance(priority: 'critical', total: 0, compliant: 0, rate: null),
      ],
      complianceByTechnician: [],
      breachReasons: [],
      monthlyTrend: [],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          reportsDashboardProvider.overrideWith((ref) async => emptyDashboard),
          slaComplianceReportProvider.overrideWith((ref) async => slaReport),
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

    await tester.tap(find.text('SLA Compliance').first);
    await tester.pumpAndSettle();

    expect(find.text('Low'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('No tasks'), findsOneWidget);
    expect(find.text('Not measured'), findsNothing);
  });
}
