import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart';

import '../../../core/data/evergreen_repository.dart';
import '../../../core/errors/failures.dart';
import '../../../core/models/backend_models.dart';
import '../../../core/network/api_client.dart';
import '../../tasks/domain/models/task_item.dart';
import '../domain/models/report_models.dart';

// ============================================================================
// Helper to unwrap Either<Failure, T> — same pattern as EvergreenRepository
// ============================================================================

T _unwrap<T>(Either<Failure, T> result) {
  return result.fold(
    (failure) => throw failure,
    (value) => value,
  );
}

Map<String, dynamic> _dataMap(dynamic body) {
  if (body is Map<String, dynamic>) {
    final data = body['data'];
    if (data is Map<String, dynamic>) return data;
    return body;
  }
  return {};
}

/// Reports API service — follows same pattern as EvergreenRepository
class ReportsApi {
  final ApiClient _api;

  ReportsApi(this._api);

  Future<ReportsDashboard> getDashboard({
    DateTime? from,
    DateTime? to,
  }) async {
    final result = await _api.get<dynamic>(
      'reports/dashboard',
      queryParameters: {
        if (from != null) 'from': _fmt(from),
        if (to != null) 'to': _fmt(to),
      },
    );
    final body = _unwrap(result);
    final data = _dataMap(body);
    return ReportsDashboard.fromJson(data);
  }

  static String _fmt(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<TaskSummaryReport> getTaskSummary({
    DateTime? from,
    DateTime? to,
  }) async {
    final result = await _api.get<dynamic>(
      'reports/tasks',
      queryParameters: {
        if (from != null) 'from': _fmt(from),
        if (to != null) 'to': _fmt(to),
      },
    );
    final body = _unwrap(result);
    final data = _dataMap(body);
    return TaskSummaryReport.fromJson(data);
  }

  Future<TechnicianPerformanceReport> getTechnicianPerformance({
    DateTime? from,
    DateTime? to,
  }) async {
    final result = await _api.get<dynamic>(
      'reports/technicians',
      queryParameters: {
        if (from != null) 'from': _fmt(from),
        if (to != null) 'to': _fmt(to),
      },
    );
    final body = _unwrap(result);
    final data = _dataMap(body);
    return TechnicianPerformanceReport.fromJson(data);
  }

  Future<AmcStatusReport> getAmcStatus({
    DateTime? from,
    DateTime? to,
  }) async {
    final result = await _api.get<dynamic>(
      'reports/amcs',
      queryParameters: {
        if (from != null) 'from': _fmt(from),
        if (to != null) 'to': _fmt(to),
      },
    );
    final body = _unwrap(result);
    final data = _dataMap(body);
    return AmcStatusReport.fromJson(data);
  }

  Future<EquipmentHealthReport> getEquipmentHealth({
    DateTime? from,
    DateTime? to,
  }) async {
    final result = await _api.get<dynamic>(
      'reports/equipment',
      queryParameters: {
        if (from != null) 'from': _fmt(from),
        if (to != null) 'to': _fmt(to),
      },
    );
    final body = _unwrap(result);
    final data = _dataMap(body);
    return EquipmentHealthReport.fromJson(data);
  }

  Future<List<int>> getReportYears() async {
    final result = await _api.get<dynamic>('reports/years');
    final body = _unwrap(result);
    final years = <int>[];
    // Accept several possible response shapes.
    dynamic source = body;
    if (body is Map) {
      for (final key in const ['years', 'data', 'available_years', 'availableYears']) {
        if (body[key] is List) {
          source = body[key];
          break;
        }
      }
    }
    if (source is List) {
      for (final v in source) {
        if (v is num) {
          years.add(v.toInt());
        } else if (v is String) {
          final n = int.tryParse(v);
          if (n != null) years.add(n);
        } else if (v is Map) {
          for (final key in const ['year', 'value', 'y']) {
            final n = v[key];
            if (n is num) {
              years.add(n.toInt());
              break;
            } else if (n is String) {
              final parsed = int.tryParse(n);
              if (parsed != null) {
                years.add(parsed);
                break;
              }
            }
          }
        }
      }
    }
    years.sort();
    return years;
  }

  Future<SlaComplianceReport> getSlaCompliance({
    DateTime? from,
    DateTime? to,
  }) async {
    final result = await _api.get<dynamic>(
      'reports/sla',
      queryParameters: {
        if (from != null) 'from': _fmt(from),
        if (to != null) 'to': _fmt(to),
      },
    );
    final body = _unwrap(result);
    final data = _dataMap(body);
    return SlaComplianceReport.fromJson(data);
  }
}

/// Provider for reports API
final reportsApiProvider = Provider<ReportsApi>((ref) {
  return ReportsApi(ref.watch(apiClientProvider));
});

/// Report years shown on the dashboard: the current year only. The backend
/// also returns the next two years, which are filtered out here.
final reportYearsProvider = FutureProvider<List<int>>((ref) async {
  final now = DateTime.now().year;
  try {
    final years = await ref.watch(reportsApiProvider).getReportYears();
    final current = years.where((y) => y == now).toList();
    if (current.isNotEmpty) return current;
  } catch (_) {
    // Fall back to the current year if the endpoint is unavailable.
  }
  return [now];
});

/// Dashboard provider
final reportsDashboardProvider = FutureProvider<ReportsDashboard>((ref) async {
  final range = ref.watch(reportDateRangeProvider);
  return ref.watch(reportsApiProvider).getDashboard(
        from: range.from,
        to: range.to,
      );
});

/// Date range for reports
class ReportDateRange {
  final DateTime? from;
  final DateTime? to;

  const ReportDateRange({this.from, this.to});

  static const ReportDateRange all = ReportDateRange();

  bool get isAll => from == null || to == null;

  static ReportDateRange thisMonth() {
    final now = DateTime.now();
    return ReportDateRange(
      from: DateTime(now.year, now.month, 1),
      to: now,
    );
  }

  static ReportDateRange lastMonth() {
    final now = DateTime.now();
    final lastMonth = DateTime(now.year, now.month - 1, 1);
    return ReportDateRange(
      from: lastMonth,
      to: DateTime(now.year, now.month, 0),
    );
  }

  static ReportDateRange last30Days() {
    final now = DateTime.now();
    return ReportDateRange(
      from: DateTime(now.year, now.month, now.day).subtract(const Duration(days: 29)),
      to: now,
    );
  }

  static ReportDateRange last90Days() {
    final now = DateTime.now();
    return ReportDateRange(
      from: DateTime(now.year, now.month, now.day).subtract(const Duration(days: 89)),
      to: now,
    );
  }

  static ReportDateRange thisYear() {
    final now = DateTime.now();
    return ReportDateRange(
      from: DateTime(now.year, 1, 1),
      to: now,
    );
  }
}

/// Selected date range provider
final reportDateRangeProvider = StateProvider<ReportDateRange>((ref) {
  return ReportDateRange.all;
});

/// Task summary report provider
final taskSummaryReportProvider =
    FutureProvider<TaskSummaryReport>((ref) async {
  final range = ref.watch(reportDateRangeProvider);
  return ref.watch(reportsApiProvider).getTaskSummary(
        from: range.from,
        to: range.to,
      );
});

/// Technician performance report provider
final technicianPerformanceReportProvider =
    FutureProvider<TechnicianPerformanceReport>((ref) async {
  final range = ref.watch(reportDateRangeProvider);
  return ref.watch(reportsApiProvider).getTechnicianPerformance(
        from: range.from,
        to: range.to,
      );
});

/// AMC status report provider
final amcStatusReportProvider = FutureProvider<AmcStatusReport>((ref) async {
  final range = ref.watch(reportDateRangeProvider);
  return ref.watch(reportsApiProvider).getAmcStatus(
        from: range.from,
        to: range.to,
      );
});

/// Equipment health report provider
final equipmentHealthReportProvider =
    FutureProvider<EquipmentHealthReport>((ref) async {
  final range = ref.watch(reportDateRangeProvider);
  return ref.watch(reportsApiProvider).getEquipmentHealth(
        from: range.from,
        to: range.to,
      );
});

/// Enriches backend [SlaComplianceReport] with live task SLA measurements for
/// any priority row left unmeasured (`rate == null`) by the backend API
/// (e.g., `low` priority tasks using 72h SLA and `updatedAt` fallback when
/// `closedAt` / `resolvedAt` is absent).
SlaComplianceReport enrichSlaComplianceFromTasks(
  SlaComplianceReport report,
  List<ServiceTask> rawTasks,
  ReportDateRange range, {
  DateTime? now,
}) {
  final refNow = now ?? DateTime.now();
  final seenIds = <int>{};
  final filtered = <TaskItem>[];

  final DateTime? fromDay = range.isAll
      ? null
      : DateTime(range.from!.year, range.from!.month, range.from!.day);
  final DateTime? toDay = range.isAll
      ? null
      : DateTime(range.to!.year, range.to!.month, range.to!.day);

  for (final raw in rawTasks) {
    final item = TaskItem.fromService(raw);
    if (item.isDeleted) continue;
    if (item.taskId > 0 && !seenIds.add(item.taskId)) continue;
    if (fromDay != null && toDay != null) {
      final created = item.createdAt.toLocal();
      final day = DateTime(created.year, created.month, created.day);
      if (day.isBefore(fromDay) || day.isAfter(toDay)) continue;
    }
    filtered.add(item);
  }

  final buckets = <String, _PrioritySlaBucket>{};
  for (final t in filtered) {
    final key = t.priority.key.toLowerCase();
    final b = buckets.putIfAbsent(key, _PrioritySlaBucket.new);
    if (t.isClosed) {
      final doneAt = t.closedAt ?? t.resolvedAt ?? t.source?.updatedAt;
      if (doneAt != null) {
        b.measuredTotal++;
        if (!doneAt.isAfter(t.slaDeadline)) {
          b.measuredCompliant++;
        }
      }
    } else if (t.isOverdue(refNow)) {
      b.measuredTotal++;
    } else {
      b.onTrackActive++;
    }
  }

  var addedTotal = 0;
  var addedCompliant = 0;
  final seenPriorities = <String>{};
  final updatedRows = <PriorityCompliance>[];

  PriorityCompliance resolveRow(
    String priorityLabel,
    PriorityCompliance? existing,
  ) {
    final key = priorityLabel.trim().toLowerCase();
    final b = buckets[key];
    if (existing != null && existing.rate != null) return existing;
    if (existing != null && existing.total > 0) {
      return PriorityCompliance(
        priority: existing.priority,
        total: existing.total,
        compliant: existing.compliant,
        rate: ((existing.compliant / existing.total) * 100).round(),
      );
    }
    if (b != null && b.measuredTotal > 0) {
      addedTotal += b.measuredTotal;
      addedCompliant += b.measuredCompliant;
      return PriorityCompliance(
        priority: priorityLabel,
        total: b.measuredTotal,
        compliant: b.measuredCompliant,
        rate: ((b.measuredCompliant / b.measuredTotal) * 100).round(),
      );
    }
    if (b != null && b.onTrackActive > 0) {
      addedTotal += b.onTrackActive;
      addedCompliant += b.onTrackActive;
      return PriorityCompliance(
        priority: priorityLabel,
        total: b.onTrackActive,
        compliant: b.onTrackActive,
        rate: 100,
      );
    }
    return existing ??
        PriorityCompliance(priority: priorityLabel, total: 0, compliant: 0, rate: null);
  }

  for (final row in report.complianceByPriority) {
    final key = row.priority.trim().toLowerCase();
    if (!seenPriorities.add(key)) continue;
    updatedRows.add(resolveRow(row.priority, row));
  }
  for (final p in const ['critical', 'high', 'medium', 'low']) {
    if (seenPriorities.contains(p)) continue;
    final b = buckets[p];
    if (b != null && (b.measuredTotal > 0 || b.onTrackActive > 0)) {
      seenPriorities.add(p);
      updatedRows.add(resolveRow(p, null));
    }
  }

  final withinSla = report.withinSla + addedCompliant;
  final slaBreached = report.slaBreached + (addedTotal - addedCompliant);
  final overallMeasured = withinSla + slaBreached;
  final int? complianceRate;
  if (report.complianceRate != null && addedTotal == 0) {
    complianceRate = report.complianceRate;
  } else {
    complianceRate = overallMeasured > 0
        ? ((withinSla / overallMeasured) * 100).round()
        : null;
  }

  return SlaComplianceReport(
    totalTickets: math.max(report.totalTickets, overallMeasured),
    withinSla: withinSla,
    slaBreached: slaBreached,
    complianceRate: complianceRate,
    avgResponseTime: report.avgResponseTime,
    avgResolutionTime: report.avgResolutionTime,
    complianceByPriority: updatedRows,
    complianceByTechnician: report.complianceByTechnician,
    breachReasons: report.breachReasons,
    monthlyTrend: report.monthlyTrend,
  );
}

class _PrioritySlaBucket {
  int measuredTotal = 0;
  int measuredCompliant = 0;
  int onTrackActive = 0;
}

/// SLA compliance report provider
final slaComplianceReportProvider =
    FutureProvider<SlaComplianceReport>((ref) async {
  final range = ref.watch(reportDateRangeProvider);
  final tasksFuture = ref
      .watch(tasksProvider.future)
      .catchError((Object _) => const <ServiceTask>[]);
  final results = await Future.wait<dynamic>([
    ref.watch(reportsApiProvider).getSlaCompliance(
          from: range.from,
          to: range.to,
        ),
    tasksFuture,
  ]);
  final report = results[0] as SlaComplianceReport;
  final tasks = results[1] as List<ServiceTask>;
  return enrichSlaComplianceFromTasks(report, tasks, range);
});
