import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../tasks/data/task_provider.dart';
import '../../tasks/domain/models/task_item.dart';

/// Preset windows for the performance report plus a custom range.
enum RangePreset { today, week, month, custom }

extension RangePresetX on RangePreset {
  String get label {
    switch (this) {
      case RangePreset.today:
        return 'Today';
      case RangePreset.week:
        return 'This Week';
      case RangePreset.month:
        return 'This Month';
      case RangePreset.custom:
        return 'Custom';
    }
  }
}

/// An inclusive date window [start, end] (whole days).
@immutable
class DateRange {
  final DateTime start;
  final DateTime end;
  final RangePreset preset;

  const DateRange(this.start, this.end, this.preset);

  factory DateRange.fromPreset(RangePreset preset, [DateTime? now]) {
    final today = now ?? DateTime.now();
    final startOfDay = DateTime(today.year, today.month, today.day);
    final endOfDay = startOfDay
        .add(const Duration(days: 1))
        .subtract(const Duration(milliseconds: 1));
    switch (preset) {
      case RangePreset.today:
        return DateRange(startOfDay, endOfDay, preset);
      case RangePreset.week:
        // Monday as start of week.
        final monday = startOfDay.subtract(Duration(days: today.weekday - 1));
        return DateRange(monday, endOfDay, preset);
      case RangePreset.month:
        final first = DateTime(today.year, today.month, 1);
        return DateRange(first, endOfDay, preset);
      case RangePreset.custom:
        return DateRange(startOfDay, endOfDay, preset);
    }
  }

  factory DateRange.custom(DateTime start, DateTime end) {
    final s = DateTime(start.year, start.month, start.day);
    final e = DateTime(end.year, end.month, end.day)
        .add(const Duration(days: 1))
        .subtract(const Duration(milliseconds: 1));
    return DateRange(s, e, RangePreset.custom);
  }

  bool contains(DateTime? d) {
    if (d == null) return false;
    return !d.isBefore(start) && !d.isAfter(end);
  }

  String get summary {
    // User-friendly format: "25 Nov 2026 - 30 Nov 2026" or "25 Nov - 30 Nov 2026" if same year
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    String fmt(DateTime d, {bool includeYear = true}) {
      final day = d.day.toString();
      final month = months[d.month - 1];
      return includeYear ? '$day $month ${d.year}' : '$day $month';
    }
    if (preset != RangePreset.custom) return preset.label;
    // If same year, only show year once at the end
    if (start.year == end.year) {
      return '${fmt(start, includeYear: false)} - ${fmt(end)}';
    }
    return '${fmt(start)} - ${fmt(end)}';
  }

  @override
  bool operator ==(Object other) =>
      other is DateRange &&
      other.start == start &&
      other.end == end &&
      other.preset == preset;

  @override
  int get hashCode => Object.hash(start, end, preset);
}

/// Currently selected performance window (defaults to This Month).
final performanceRangeProvider =
    StateProvider<DateRange>((ref) => DateRange.fromPreset(RangePreset.month));

/// Performance metrics for a person within a date range.
class PerformanceStats {
  final String name;
  final int? personId; // technician / manager backend id
  final int created; // tasks created in range
  final int completed; // tasks closed in range
  final int active; // currently open tasks (not range-bound)
  final int overdue; // currently overdue
  final double avgResolutionHours; // over completed-in-range
  final double avgRating; // over completed-in-range
  final double slaCompliance; // % of completed-in-range closed within SLA
  final int slaMetCount;
  final double totalResolutionHours;
  final int resolutionCount;
  final int totalRating;
  final int ratingCount;

  const PerformanceStats({
    required this.name,
    this.personId,
    required this.created,
    required this.completed,
    required this.active,
    required this.overdue,
    required this.avgResolutionHours,
    required this.avgRating,
    required this.slaCompliance,
    this.slaMetCount = 0,
    this.totalResolutionHours = 0,
    this.resolutionCount = 0,
    this.totalRating = 0,
    this.ratingCount = 0,
  });

  /// Total distinct workload for the selected window (completed in range plus
  /// currently active jobs; these two sets are mutually exclusive).
  int get totalJobs => completed + active;

  double get completionRate =>
      totalJobs > 0 ? (completed / totalJobs) * 100 : 0.0;

  bool get isOverloaded => active >= 3;
}

/// Weighted team-level aggregates across [PerformanceStats] entries.
class PerformanceSummary {
  final int totalJobs;
  final int completed;
  final int activeJobs;
  final int overdueJobs;
  final int slaMetCount;
  final double avgResolutionHours;
  final bool hasResolution;
  final double avgRating;
  final int ratingCount;
  final double completionRate;
  final double slaCompliance;
  final int totalPeople;
  final int onDuty;

  const PerformanceSummary({
    required this.totalJobs,
    required this.completed,
    required this.activeJobs,
    required this.overdueJobs,
    required this.slaMetCount,
    required this.avgResolutionHours,
    required this.hasResolution,
    required this.avgRating,
    required this.ratingCount,
    required this.completionRate,
    required this.slaCompliance,
    required this.totalPeople,
    required this.onDuty,
  });

  factory PerformanceSummary.fromStats(List<PerformanceStats> stats) {
    var completed = 0;
    var activeJobs = 0;
    var overdueJobs = 0;
    var slaMet = 0;
    var totalResolution = 0.0;
    var resolutionCount = 0;
    var totalRating = 0;
    var ratingCount = 0;
    var onDuty = 0;

    for (final s in stats) {
      completed += s.completed;
      activeJobs += s.active;
      overdueJobs += s.overdue;
      slaMet += s.slaMetCount;
      totalResolution += s.totalResolutionHours;
      resolutionCount += s.resolutionCount;
      totalRating += s.totalRating;
      ratingCount += s.ratingCount;
      if (s.active > 0) onDuty++;
    }

    final totalJobs = completed + activeJobs;
    return PerformanceSummary(
      totalJobs: totalJobs,
      completed: completed,
      activeJobs: activeJobs,
      overdueJobs: overdueJobs,
      slaMetCount: slaMet,
      avgResolutionHours:
          resolutionCount > 0 ? totalResolution / resolutionCount : 0.0,
      hasResolution: resolutionCount > 0,
      avgRating: ratingCount > 0 ? totalRating / ratingCount : 0.0,
      ratingCount: ratingCount,
      completionRate: totalJobs > 0 ? (completed / totalJobs) * 100 : 0.0,
      slaCompliance: completed > 0 ? (slaMet / completed) * 100 : 0.0,
      totalPeople: stats.length,
      onDuty: onDuty,
    );
  }
}

DateTime? _effectiveClosedAt(TaskItem t) {
  if (!t.isClosed) return null;
  return t.closedAt ?? t.resolvedAt ?? t.source?.updatedAt;
}

bool _closedWithinSla(TaskItem t) {
  final closed = _effectiveClosedAt(t);
  if (closed == null) return false;
  return !closed.isAfter(t.slaDeadline);
}

double? _resolutionHoursExact(TaskItem t) {
  final closed = _effectiveClosedAt(t);
  if (closed == null) return null;
  final mins = closed.difference(t.createdAt).inMinutes;
  return mins <= 0 ? 0.0 : mins / 60.0;
}

List<TaskItem> _distinctActiveTasks(List<TaskItem> tasks) {
  final seen = <int>{};
  return [
    for (final t in tasks)
      if (!t.isDeleted && (t.taskId <= 0 || seen.add(t.taskId))) t,
  ];
}

PerformanceStats _computeFor(
  String name,
  int? personId,
  List<TaskItem> all,
  DateRange range,
) {
  // Completed in range (by effective closedAt), created in range (by createdAt).
  final completedInRange = all
      .where((t) => t.isClosed && range.contains(_effectiveClosedAt(t)))
      .toList();
  final createdInRange = all.where((t) => range.contains(t.createdAt)).toList();
  final active = all.where((t) => !t.isClosed).length;
  final overdue = all.where((t) => t.isOverdue()).length;

  final resolutions = completedInRange
      .map(_resolutionHoursExact)
      .whereType<double>()
      .toList();
  final totalResolution = resolutions.fold<double>(0.0, (a, b) => a + b);
  final ratings = completedInRange
      .map((t) => t.rating)
      .whereType<int>()
      .where((r) => r > 0)
      .toList();
  final totalRating = ratings.fold<int>(0, (a, b) => a + b);
  final withinSla = completedInRange.where(_closedWithinSla).length;

  return PerformanceStats(
    name: name,
    personId: personId,
    created: createdInRange.length,
    completed: completedInRange.length,
    active: active,
    overdue: overdue,
    avgResolutionHours:
        resolutions.isEmpty ? 0.0 : totalResolution / resolutions.length,
    avgRating: ratings.isEmpty ? 0.0 : totalRating / ratings.length,
    slaCompliance: completedInRange.isEmpty
        ? 0.0
        : (withinSla / completedInRange.length) * 100,
    slaMetCount: withinSla,
    totalResolutionHours: totalResolution,
    resolutionCount: resolutions.length,
    totalRating: totalRating,
    ratingCount: ratings.length,
  );
}

/// Technician performance for the selected range, grouped by owning/assigned
/// technician id.
final technicianPerformanceProvider =
    Provider.autoDispose<List<PerformanceStats>>((ref) {
  final tasks = _distinctActiveTasks(ref.watch(taskProvider));
  final range = ref.watch(performanceRangeProvider);
  final byTech = <int, List<TaskItem>>{};
  for (final t in tasks) {
    final id = t.ownerId ?? t.technicianId;
    final hasName = t.hasAssignee || (t.acceptedByName?.trim().isNotEmpty ?? false);
    if (id == null || !hasName) continue;
    byTech.putIfAbsent(id, () => []).add(t);
  }
  final stats = byTech.entries.map((e) {
    final first = e.value.first;
    final acceptedName = first.acceptedByName?.trim() ?? '';
    final label = (first.acceptedById == e.key && acceptedName.isNotEmpty)
        ? acceptedName
        : first.hasAssignee
            ? first.assignee
            : (acceptedName.isNotEmpty
                ? acceptedName
                : 'Service Engineer #${e.key}');
    return _computeFor(label, e.key, e.value, range);
  }).toList()
    ..sort((a, b) {
      final byCompleted = b.completed.compareTo(a.completed);
      if (byCompleted != 0) return byCompleted;
      final byActive = b.active.compareTo(a.active);
      if (byActive != 0) return byActive;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  return stats;
});

/// Manager performance for the selected range (tasks they oversee), grouped
/// by the ticket's manager.
final managerPerformanceProvider =
    Provider.autoDispose<List<PerformanceStats>>((ref) {
  final tasks = _distinctActiveTasks(ref.watch(taskProvider));
  final range = ref.watch(performanceRangeProvider);
  final byMgr = <String, List<TaskItem>>{};
  for (final t in tasks) {
    if (t.managerName.trim().isEmpty) continue;
    final key = t.managerId?.toString() ?? t.managerName.trim().toLowerCase();
    byMgr.putIfAbsent(key, () => []).add(t);
  }
  final stats = byMgr.values
      .map(
        (list) => _computeFor(
          list.first.managerName,
          list.first.managerId,
          list,
          range,
        ),
      )
      .toList()
    ..sort((a, b) {
      final byCompleted = b.completed.compareTo(a.completed);
      if (byCompleted != 0) return byCompleted;
      final byActive = b.active.compareTo(a.active);
      if (byActive != 0) return byActive;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  return stats;
});
