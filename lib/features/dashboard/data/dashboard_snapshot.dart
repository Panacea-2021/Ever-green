import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/backend_models.dart';
import '../../../core/storage/key_value_store.dart';
import '../../../shared/providers/auth_state_provider.dart';
import '../../auth/domain/models/user_model.dart';
import 'dashboard_repository.dart';

/// Dashboard totals from the last successful load, kept on the device per
/// user so the next sign-in can show numbers immediately while the live data
/// (several seconds against the remote API) refreshes in the background.
class DashboardSnapshot {
  final Map<TaskStatus, int> taskCounts;
  final Map<UserRole, int> usersByRole;
  final int? companyCount;

  const DashboardSnapshot({
    this.taskCounts = const {},
    this.usersByRole = const {},
    this.companyCount,
  });

  TaskCounts? get tasks => taskCounts.isEmpty ? null : TaskCounts(taskCounts);

  int? get totalUsers => usersByRole.isEmpty
      ? null
      : usersByRole.values.fold<int>(0, (a, b) => a + b);

  DashboardSnapshot copyWith({
    Map<TaskStatus, int>? taskCounts,
    Map<UserRole, int>? usersByRole,
    int? companyCount,
  }) =>
      DashboardSnapshot(
        taskCounts: taskCounts ?? this.taskCounts,
        usersByRole: usersByRole ?? this.usersByRole,
        companyCount: companyCount ?? this.companyCount,
      );

  Map<String, dynamic> toJson() => {
        'tasks': {for (final e in taskCounts.entries) e.key.name: e.value},
        'users': {for (final e in usersByRole.entries) e.key.name: e.value},
        if (companyCount != null) 'companies': companyCount,
      };

  static DashboardSnapshot fromJson(Map<String, dynamic> json) {
    Map<T, int> read<T extends Enum>(Object? raw, List<T> values) {
      if (raw is! Map) return const {};
      return {
        for (final v in values)
          if (raw[v.name] is num) v: (raw[v.name] as num).toInt(),
      };
    }

    final companies = json['companies'];
    return DashboardSnapshot(
      taskCounts: read(json['tasks'], TaskStatus.values),
      usersByRole: read(json['users'], UserRole.values),
      companyCount: companies is num ? companies.toInt() : null,
    );
  }
}

String _keyFor(String userId) => 'dashboard_snapshot_v1_$userId';

/// The saved snapshot for the signed-in user, or null when there is none.
final dashboardSnapshotProvider =
    FutureProvider<DashboardSnapshot?>((ref) async {
  final userId = ref.watch(currentUserProvider.select((u) => u?.id));
  if (userId == null || userId.isEmpty) return null;
  try {
    final raw = await ref.read(keyValueStoreProvider).read(_keyFor(userId));
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    return decoded is Map<String, dynamic>
        ? DashboardSnapshot.fromJson(decoded)
        : null;
  } catch (_) {
    return null;
  }
});

/// Merges freshly loaded totals into the saved snapshot. Failures are ignored:
/// the snapshot only speeds up the next sign-in.
Future<void> saveDashboardSnapshot(
  Ref ref, {
  Map<TaskStatus, int>? taskCounts,
  Map<UserRole, int>? usersByRole,
  int? companyCount,
}) async {
  try {
    // Read through [ref] before the first await: the calling provider may be
    // disposed by the time the write finishes.
    final userId = ref.read(currentUserProvider)?.id;
    if (userId == null || userId.isEmpty) return;
    final store = ref.read(keyValueStoreProvider);
    final key = _keyFor(userId);
    final raw = await store.read(key);
    final decoded = raw == null || raw.isEmpty ? null : jsonDecode(raw);
    final current = decoded is Map<String, dynamic>
        ? DashboardSnapshot.fromJson(decoded)
        : const DashboardSnapshot();
    final next = current.copyWith(
      taskCounts: taskCounts,
      usersByRole: usersByRole,
      companyCount: companyCount,
    );
    await store.write(key, jsonEncode(next.toJson()));
  } catch (_) {}
}
