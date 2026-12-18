import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/evergreen_repository.dart';
import '../../../core/models/backend_models.dart';
import '../../amcs/domain/models/amc_contract.dart';
import '../../auth/domain/models/user_model.dart';
import 'dashboard_repository.dart';

/// Company status on Analytics. The company list is what the rest of the app
/// calls AMCs, and each row's status is Active or Inactive.
enum AmcHealth {
  active('Active'),
  inactive('Inactive');

  const AmcHealth(this.label);
  final String label;

  static AmcHealth of(Company c) =>
      c.hasActiveStatus ? AmcHealth.active : AmcHealth.inactive;
}

/// Task status buckets shown on the dashboard and analytics screen.
/// Shows all 5 statuses: Open, Hold, In Progress, Completed, and Closed.
Map<String, int> tasksByStatusOf(TaskCounts c) => {
      'Open': c.of(TaskStatus.open),
      'Hold': c.of(TaskStatus.hold),
      'In Progress': c.of(TaskStatus.inProgress),
      'Completed': c.of(TaskStatus.completed),
      'Closed': c.of(TaskStatus.closed),
    };

/// User counts per role. A full user list gives the exact split (senior vs
/// junior technicians); otherwise the `getUserStats` access levels are used.
Map<UserRole, int> usersByRoleOf({List<User>? users, UserStats? stats}) {
  final counts = {for (final r in UserRole.values) r: 0};
  if (users != null) {
    for (final u in users) {
      counts[u.role] = counts[u.role]! + 1;
    }
  } else if (stats != null) {
    counts[UserRole.superAdmin] = stats.superAdmins;
    counts[UserRole.manager] = stats.managers;
    counts[UserRole.technician] = stats.technicians;
    counts[UserRole.clientAdmin] = stats.clientAdmins;
    counts[UserRole.client] = stats.clients;
  }
  return counts;
}

/// Aggregated analytics computed from the backend: users (`getAllUser` /
/// `getUserStats`), tasks (`getAllTasksCount`), AMCs (`getAllCompanies`) and
/// equipment (`getAllEquipments`).
class DashboardAnalytics {
  final Map<UserRole, int> usersByRole;
  final Map<String, int> tasksByStatus;
  final Map<AmcHealth, int> amcsByStatus;
  final Map<EquipmentCondition, int> equipmentByStatus;

  const DashboardAnalytics({
    required this.usersByRole,
    required this.tasksByStatus,
    required this.amcsByStatus,
    required this.equipmentByStatus,
  });

  int get totalUsers => usersByRole.values.fold(0, (a, b) => a + b);
  int get totalTasks => tasksByStatus.values.fold(0, (a, b) => a + b);
  int get totalAmcs => amcsByStatus.values.fold(0, (a, b) => a + b);
  int get totalEquipment => equipmentByStatus.values.fold(0, (a, b) => a + b);

  /// Render the full analytics snapshot as CSV text for export.
  String toCsv() {
    final b = StringBuffer();
    b.writeln('Category,Segment,Count');
    usersByRole.forEach((role, count) {
      b.writeln('Users,${role.label},$count');
    });
    tasksByStatus.forEach((status, count) {
      b.writeln('Tasks,$status,$count');
    });
    amcsByStatus.forEach((status, count) {
      b.writeln('AMCs,${status.label},$count');
    });
    equipmentByStatus.forEach((status, count) {
      b.writeln('Equipment,${status.label},$count');
    });
    b.writeln('Totals,Users,$totalUsers');
    b.writeln('Totals,Tasks,$totalTasks');
    b.writeln('Totals,AMCs,$totalAmcs');
    b.writeln('Totals,Equipment,$totalEquipment');
    return b.toString();
  }
}

/// Admin-only (uses global stats endpoints).
/// Reads only the providers rendered by Dashboard / Analytics cards (`users`,
/// `taskCounts`, `companies`) so the heavy global equipment list never blocks
/// initial dashboard rendering.
final dashboardAnalyticsProvider =
    FutureProvider.autoDispose<DashboardAnalytics>((ref) async {
  cacheFor(ref, listCacheDuration);
  final results = await Future.wait([
    ref.watch(dashboardUsersProvider.future),
    ref.watch(taskCountsProvider.future),
    ref.watch(companiesProvider.future),
  ]);
  final users = results[0] as List<User>?;
  final companies = results[2] as List<Company>;
  final equipment = ref.exists(equipmentsProvider(null))
      ? (ref.read(equipmentsProvider(null)).valueOrNull ?? const <Equipment>[])
      : const <Equipment>[];

  final amcs = {for (final h in AmcHealth.values) h: 0};
  final seenCompanyIds = <int>{};
  for (final c in companies) {
    if ((c.id > 0 && !seenCompanyIds.add(c.id)) || !c.isAmc) continue;
    final h = AmcHealth.of(c);
    amcs[h] = amcs[h]! + 1;
  }
  final byCondition = {for (final c in EquipmentCondition.values) c: 0};
  for (final e in equipment) {
    byCondition[e.status] = byCondition[e.status]! + 1;
  }

  return DashboardAnalytics(
    usersByRole: usersByRoleOf(
      users: users,
      stats: users == null ? await ref.watch(userStatsProvider.future) : null,
    ),
    tasksByStatus: tasksByStatusOf(results[1] as TaskCounts),
    amcsByStatus: amcs,
    equipmentByStatus: byCondition,
  );
});
