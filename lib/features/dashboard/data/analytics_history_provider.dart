import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/evergreen_repository.dart';
import '../../../core/models/backend_models.dart';
import '../../amcs/domain/models/amc_contract.dart';
import '../../auth/domain/models/user_model.dart';
import 'dashboard_repository.dart';

/// A single month of the key counts, used to compute real trends ("vs last
/// month"), sparklines and the Reports chart.
///
/// User, AMC and equipment figures are totals at the end of the month (from
/// each row's `created_at`). Task figures are that month's flow: tickets
/// opened and tickets closed (`getMonthlyStats` for admins and senior
/// technicians, otherwise derived from the caller's scoped task list).
class AnalyticsSnapshot {
  final DateTime date;
  final int poc;
  final int companyManagers;
  final int managers;
  final int technicians;
  final int openTasks;
  final int closedTasks;
  final int amcs;
  final int equipment;

  const AnalyticsSnapshot({
    required this.date,
    required this.poc,
    required this.companyManagers,
    required this.managers,
    required this.technicians,
    required this.openTasks,
    required this.closedTasks,
    required this.amcs,
    required this.equipment,
  });

  int metric(TrendMetric m) {
    switch (m) {
      case TrendMetric.poc:
        return poc;
      case TrendMetric.companyManagers:
        return companyManagers;
      case TrendMetric.managers:
        return managers;
      case TrendMetric.technicians:
        return technicians;
      case TrendMetric.openTasks:
        return openTasks;
      case TrendMetric.closedTasks:
        return closedTasks;
      case TrendMetric.amcs:
        return amcs;
      case TrendMetric.equipment:
        return equipment;
    }
  }
}

enum TrendMetric {
  poc,
  companyManagers,
  managers,
  technicians,
  openTasks,
  closedTasks,
  amcs,
  equipment,
}

/// A computed trend: current value, previous-period value, and % change.
class Trend {
  final int current;
  final int previous;
  const Trend(this.current, this.previous);

  bool get isPositive => current >= previous;

  /// Percent change vs the previous period (0 when previous is 0).
  int get percent {
    if (previous == 0) return current == 0 ? 0 : 100;
    return (((current - previous) / previous) * 100).round().abs();
  }

  String get label => '$percent% vs Last Month';
}

/// How many years of history the Reports year dropdown offers.
const int analyticsYearsBack = 2;

DateTime? _createdAt(Map<String, dynamic> raw) =>
    DateTime.tryParse('${raw['created_at'] ?? raw['createdAt'] ?? ''}')
        ?.toLocal();

bool _sameMonth(DateTime? d, DateTime month) {
  final local = d?.toLocal();
  return local != null && local.year == month.year && local.month == month.month;
}

/// Builds monthly snapshots from January [analyticsYearsBack] years ago up to
/// the current month. Every source is optional: one that the role can't read
/// (or that fails) contributes zeros instead of breaking the dashboard.
List<AnalyticsSnapshot> buildAnalyticsHistory({
  required DateTime now,
  List<User>? users,
  MonthlyStats? monthlyStats,
  List<ServiceTask>? tasks,
  List<Company>? companies,
  List<Equipment>? equipment,
}) {
  final out = <AnalyticsSnapshot>[];
  final activeAmcs = activeAmcCompanies(companies ?? const <Company>[]);
  final seenTaskIds = <int>{};
  final distinctTasks = tasks == null
      ? null
      : <ServiceTask>[
          for (final t in tasks)
            if (t.deletedAt == null && (t.id <= 0 || seenTaskIds.add(t.id))) t,
        ];

  for (var m = DateTime(now.year - analyticsYearsBack);
      !m.isAfter(DateTime(now.year, now.month));
      m = DateTime(m.year, m.month + 1)) {
    final end = DateTime(m.year, m.month + 1);
    final isCurrent = m.year == now.year && m.month == now.month;
    bool existed(DateTime? created) =>
        created == null || created.toLocal().isBefore(end);
    // The current month is the live user list, same numbers as the access-level
    // cards. Earlier months count who already existed by that month.
    bool countedThen(User user) {
      if (isCurrent) return true;
      final created = user.createdAt;
      return created == null || created.toLocal().isBefore(end);
    }

    final alive = (users ?? const <User>[]).where(countedThen);
    int roles(bool Function(UserRole) test) =>
        alive.where((u) => test(u.role)).length;

    var opened = 0;
    var closed = 0;
    final stats = monthlyStats?.of(m);
    if (stats != null) {
      // Database monthly stats are the chart source. Open and Closed are running
      // totals, and the current month matches the Open and Confirmed cards.
      opened = stats.tasksCreated;
      closed = stats.tasksClosed;
    } else if (distinctTasks != null) {
      // Fallback when the stats API is unavailable: Open = tasks created in
      // this month that are currently Open; Closed = tasks currently Closed
      // whose closing timestamp falls in this month.
      for (final t in distinctTasks) {
        if (t.status == TaskStatus.open && _sameMonth(t.createdAt, m)) {
          opened++;
        }
        if (t.status == TaskStatus.closed) {
          final closedAt =
              t.closedAt ?? t.resolvedAt ?? t.updatedAt ?? t.createdAt;
          if (_sameMonth(closedAt, m)) closed++;
        }
      }
    }

    final clientEquipment = (equipment ?? const <Equipment>[])
        .where((e) => existed(_createdAt(e.raw)))
        .length;
    // Same companies as the AMCs card. The current month is that live total.
    final amcCount = companies == null
        ? stats?.amcTotal ?? 0
        : activeAmcs.where((c) {
            if (isCurrent) return true;
            return existed(_createdAt(c.raw) ?? c.startDate);
          }).length;

    out.add(
      AnalyticsSnapshot(
        date: m,
        poc: roles((r) => r == UserRole.client),
        companyManagers:
            stats?.companyManagers ?? roles((r) => r == UserRole.clientAdmin),
        managers: roles((r) => r == UserRole.manager),
        technicians:
            stats?.serviceEngineers ?? roles((r) => r.isTechnicianLevel),
        openTasks: opened,
        closedTasks: closed,
        amcs: amcCount,
        equipment: stats?.equipmentTotal ?? clientEquipment,
      ),
    );
  }
  return out;
}

Future<T?> _orNull<T>(Future<T> future) async {
  try {
    return await future;
  } catch (_) {
    return null;
  }
}

final analyticsHistoryProvider =
    FutureProvider.autoDispose<List<AnalyticsSnapshot>>((ref) async {
  cacheFor(ref, listCacheDuration);
  final fast = await Future.wait<dynamic>([
    ref.watch(monthlyStatsProvider.future),
    _orNull(ref.watch(dashboardUsersProvider.future)),
    _orNull(ref.watch(companiesProvider.future)),
  ]);
  final monthly = fast[0] as MonthlyStats?;
  final users = fast[1] as List<User>?;
  final companies = fast[2] as List<Company>?;
  // Monthly stats already include tasks and equipment totals; only fall back
  // to the full lists when monthly stats are unavailable or incomplete.
  final tasks = monthly == null
      ? await _orNull(ref.watch(tasksProvider.future))
      : (ref.exists(tasksProvider) ? ref.read(tasksProvider).valueOrNull : null);
  final hasMonthlyEquipment = monthly != null &&
      (monthly.current?.equipmentTotal != null ||
          monthly.months.any((m) => m.equipmentTotal != null));
  final equipment = hasMonthlyEquipment
      ? (ref.exists(equipmentsProvider(null))
          ? ref.read(equipmentsProvider(null)).valueOrNull
          : null)
      : await _orNull(ref.watch(equipmentsProvider(null).future));
  return buildAnalyticsHistory(
    now: DateTime.now(),
    users: users,
    monthlyStats: monthly,
    tasks: tasks,
    companies: companies,
    equipment: equipment,
  )..sort((a, b) => a.date.compareTo(b.date));
});

final _sortedAnalyticsHistoryProvider =
    Provider.autoDispose<List<AnalyticsSnapshot>>((ref) {
  final history = ref.watch(analyticsHistoryProvider).valueOrNull ?? const [];
  if (history.length <= 1) return history;
  return [...history]..sort((a, b) => a.date.compareTo(b.date));
});

List<AnalyticsSnapshot> _sorted(Ref ref) =>
    ref.watch(_sortedAnalyticsHistoryProvider);

/// Trend for a metric: this month's snapshot vs the previous month's.
final trendProvider =
    Provider.autoDispose.family<Trend, TrendMetric>((ref, metric) {
  final sorted = _sorted(ref);
  if (sorted.isEmpty) return const Trend(0, 0);
  final current = sorted.last.metric(metric);
  final previous =
      sorted.length >= 2 ? sorted[sorted.length - 2].metric(metric) : current;
  return Trend(current, previous);
});

/// The monthly values of a metric, oldest-first — drives sparklines and the
/// Reports chart's bars.
final metricSeriesProvider =
    Provider.autoDispose.family<List<int>, TrendMetric>((ref, metric) {
  return _sorted(ref).map((s) => s.metric(metric)).toList();
});

const _monthAbbr = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Month labels aligned with [metricSeriesProvider], oldest-first.
final metricMonthsProvider = Provider.autoDispose<List<String>>((ref) {
  return _sorted(ref).map((s) => _monthAbbr[s.date.month - 1]).toList();
});

/// Years offered by the Reports year dropdown, oldest-first.
final analyticsYearsProvider = Provider.autoDispose<List<int>>((ref) {
  final year = DateTime.now().year;
  // Include one future year so empty/future years can be viewed as zero charts.
  return [for (var y = year - analyticsYearsBack; y <= year + 1; y++) y];
});

/// Snapshots of one calendar year (up to the current month), oldest-first.
final yearSnapshotsProvider =
    Provider.autoDispose.family<List<AnalyticsSnapshot>, int>((ref, year) {
  return _sorted(ref).where((s) => s.date.year == year).toList();
});

/// Month label for a snapshot.
String snapshotMonthLabel(AnalyticsSnapshot s) => _monthAbbr[s.date.month - 1];
