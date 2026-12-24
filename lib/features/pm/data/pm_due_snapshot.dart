import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/backend_models.dart';
import '../../../core/storage/key_value_store.dart';
import '../../../shared/providers/auth_state_provider.dart';
import '../domain/models/pm_schedule.dart';
import '../domain/pm_occurrences.dart';
import 'pm_provider.dart';

String _keyFor(String userId) => 'pm_due_snapshot_v1_$userId';

String? _iso(DateTime? d) => d?.toIso8601String();

/// Only the equipment fields the PM page reads.
Map<String, dynamic> _equipmentJson(Equipment e) {
  final company = e.company;
  return {
    'id': e.id,
    'name': e.name,
    'eg_serial_number': e.egSerialNumber,
    'location': e.location,
    'floor': e.floor,
    'tm_frequency': e.tmFrequency?.key,
    'installed_at': _iso(e.installedAt),
    'manufacturer_date': _iso(e.manufacturerDate),
    'created_at': e.raw['created_at'] ?? _iso(e.createdAt),
    'company_link': e.companyId,
    'is_active': e.isActive,
    'status': e.status.key,
    if (company != null)
      'company': {
        'id': company.id,
        'name': company.name,
        'branch_name': company.branchName,
      },
  };
}

Map<String, dynamic> _scheduleJson(PmSchedule s) => {
      'id': s.id,
      'equipmentName': s.equipmentName,
      'companyName': s.companyName,
      'frequency': s.frequency.key,
      'nextDue': s.nextDue.toIso8601String(),
      'active': s.active,
      'equipmentId': s.equipmentId,
    };

PmSchedule _scheduleFrom(Map<String, dynamic> json) => PmSchedule(
      id: '${json['id']}',
      equipmentName: json['equipmentName'] as String? ?? '',
      companyName: json['companyName'] as String? ?? '',
      frequency: PmFrequencyX.fromKey(json['frequency'] as String?),
      nextDue: DateTime.parse(json['nextDue'] as String),
      active: json['active'] as bool? ?? true,
      equipmentId: json['equipmentId'] as int?,
    );

Map<String, dynamic> sourcesToJson(PmDueSources s) => {
      'equipments': [for (final e in s.equipments) _equipmentJson(e)],
      'schedules': [for (final p in s.schedules) _scheduleJson(p)],
      'lastVisits': {
        for (final v in s.lastVisits.entries)
          '${v.key}': {'date': v.value.date.toIso8601String(), 'done': v.value.done},
      },
    };

PmDueSources sourcesFromJson(Map<String, dynamic> json) {
  final visits = json['lastVisits'];
  return PmDueSources(
    equipments: [
      for (final e in (json['equipments'] as List? ?? const []))
        if (e is Map<String, dynamic>) Equipment.fromJson(e),
    ],
    schedules: [
      for (final s in (json['schedules'] as List? ?? const []))
        if (s is Map<String, dynamic>) _scheduleFrom(s),
    ],
    lastVisits: {
      if (visits is Map)
        for (final v in visits.entries)
          if (int.tryParse('${v.key}') != null && v.value is Map)
            int.parse('${v.key}'): PmVisit(
              DateTime.parse('${(v.value as Map)['date']}'),
              done: (v.value as Map)['done'] != false,
            ),
    },
  );
}

/// The PM page's data from the signed-in user's last successful load.
final pmDueSnapshotProvider = FutureProvider<PmDueSources?>((ref) async {
  final userId = ref.watch(currentUserProvider.select((u) => u?.id));
  if (userId == null || userId.isEmpty) return null;
  try {
    final raw = await ref.read(keyValueStoreProvider).read(_keyFor(userId));
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return null;
    final sources = sourcesFromJson(decoded);
    return sources.equipments.isEmpty ? null : sources;
  } catch (_) {
    return null;
  }
});

Future<void> _save(Ref ref, PmDueSources sources) async {
  try {
    final userId = ref.read(currentUserProvider)?.id;
    if (userId == null || userId.isEmpty) return;
    await ref
        .read(keyValueStoreProvider)
        .write(_keyFor(userId), jsonEncode(sourcesToJson(sources)));
  } catch (_) {}
}

/// [pmDueSourcesProvider] for the PM page: while the live data loads, the
/// saved copy from the last visit is shown instead of a spinner.
final pmDueBoardProvider = Provider.autoDispose<AsyncValue<PmDueSources>>((ref) {
  final live = ref.watch(pmDueSourcesProvider);
  if (live.hasValue) {
    if (!live.isLoading) unawaited(_save(ref, live.requireValue));
    return live;
  }
  final saved = ref.watch(pmDueSnapshotProvider);
  final snapshot = saved.valueOrNull;
  if (snapshot != null) return AsyncData(snapshot);
  // Keep the spinner up until the saved copy has been checked.
  if (live.hasError && saved.hasValue) return live;
  if (live.hasError && saved.hasError) return live;
  return const AsyncLoading();
});
