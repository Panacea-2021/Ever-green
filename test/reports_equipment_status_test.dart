import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/features/reports/data/report_exporter.dart';
import 'package:evergreen/features/reports/data/reports_provider.dart';
import 'package:evergreen/features/reports/domain/models/report_models.dart';
import 'package:evergreen/features/reports/presentation/screens/reports_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
      'EquipmentSummary and dashboardSheets expose active and deactive counts',
      () {
    final parsed = EquipmentSummary.fromJson(const {
      'total': 12,
      'operational': 8,
      'active': 10,
      'needsAttention': 2,
    });
    expect(parsed.total, 12);
    expect(parsed.active, 10);
    expect(parsed.deactive, 2);

    final fallback = EquipmentSummary.fromJson(const {
      'total': 5,
      'operational': 4,
    });
    expect(fallback.active, 4);
    expect(fallback.deactive, 1);

    final dash = ReportsDashboard(
      tasksSummary: const TasksSummary(total: 4, open: 2, completed: 2),
      techniciansSummary: const TechniciansSummary(
        total: 3,
        active: 2,
        avgPerformance: 90,
      ),
      amcsSummary: const AmcsSummary(total: 5, active: 4, expiringSoon: 1),
      equipmentSummary: parsed,
      slaCompliance: 95,
      recentActivity: const [],
    );

    final summaryRows = dashboardSheets(dash).first.rows;
    final labels = summaryRows.map((r) => r.first).toList();
    expect(labels, contains('Active equipment'));
    expect(labels, contains('Deactive equipment'));
    expect(labels, isNot(contains('Operational equipment')));
    expect(labels, isNot(contains('Equipment needing attention')));
    expect(
      summaryRows.firstWhere((r) => r.first == 'Active equipment')[1],
      '10',
    );
    expect(
      summaryRows.firstWhere((r) => r.first == 'Deactive equipment')[1],
      '2',
    );
  });

  testWidgets(
      'Reports Dashboard Equipment Status shows live Active and Deactive counts',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const dashboard = ReportsDashboard(
      tasksSummary: TasksSummary(total: 10, open: 3, completed: 7),
      techniciansSummary: TechniciansSummary(
        total: 4,
        active: 3,
        avgPerformance: 85,
      ),
      amcsSummary: AmcsSummary(total: 2, active: 2, expiringSoon: 0),
      // Stale backend counts intentionally differ to verify live equipmentsProvider wins.
      equipmentSummary: EquipmentSummary(
        total: 99,
        operational: 99,
        active: 99,
        deactive: 44,
      ),
      slaCompliance: 92,
      recentActivity: [],
    );

    final liveEquipment = [
      const Equipment(
        id: 1,
        name: 'Chiller 1',
        egSerialNumber: 'EG-1',
        isActive: true,
        status: EquipmentCondition.operational,
      ),
      const Equipment(
        id: 2,
        name: 'Freezer 2',
        egSerialNumber: 'EG-2',
        isActive: true,
        status: EquipmentCondition.underMaintenance,
      ),
      const Equipment(
        id: 3,
        name: 'Oven 3',
        egSerialNumber: 'EG-3',
        isActive: true,
        status: EquipmentCondition.operational,
      ),
      // Duplicate row for id 3 -> deduplicated.
      const Equipment(
        id: 3,
        name: 'Oven 3',
        egSerialNumber: 'EG-3',
        isActive: true,
        status: EquipmentCondition.operational,
      ),
      const Equipment(
        id: 4,
        name: 'Retired 4',
        egSerialNumber: 'EG-4',
        isActive: false,
        status: EquipmentCondition.retired,
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          reportsDashboardProvider.overrideWith((ref) async => dashboard),
          equipmentsProvider(null).overrideWith((ref) async => liveEquipment),
          companiesProvider.overrideWith((ref) async => const []),
          reportYearsProvider.overrideWith((ref) async => [DateTime.now().year]),
        ],
        child: const MaterialApp(
          home: ReportsScreen(isWebOverride: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Equipment Status'), findsOneWidget);
    expect(find.text('Needs Attention'), findsNothing);

    final statusCard = find.ancestor(
      of: find.text('Equipment Status'),
      matching: find.byType(Container),
    ).first;

    // 3 active (Chiller 1, Freezer 2, Oven 3), 1 deactive (Retired 4), 4 total.
    expect(find.descendant(of: statusCard, matching: find.text('Operational')), findsNothing);
    expect(find.descendant(of: statusCard, matching: find.text('Active')), findsOneWidget);
    expect(find.descendant(of: statusCard, matching: find.text('3')), findsOneWidget);
    expect(find.descendant(of: statusCard, matching: find.text('Deactive')), findsOneWidget);
    expect(find.descendant(of: statusCard, matching: find.text('1')), findsOneWidget);
    expect(find.descendant(of: statusCard, matching: find.text('4')), findsOneWidget);
  });
}
