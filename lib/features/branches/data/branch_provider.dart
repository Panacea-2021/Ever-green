import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/evergreen_repository.dart';
import '../../../core/errors/failures.dart';
import '../../../core/models/backend_models.dart';
import '../../../core/network/api_client.dart';
import '../../../core/storage/key_value_store.dart';
import '../domain/branch.dart';

/// Default seed branches created on first run when the backend endpoint does
/// not exist yet or no company branches exist yet.
const List<String> defaultMasterBranches = [
  'Hyderabad',
  'Bangalore',
  'Chennai',
];

final branchRepositoryProvider = Provider<BranchRepository>((ref) {
  return BranchRepository(
    api: ref.watch(apiClientProvider),
    store: ref.watch(keyValueStoreProvider),
    seedBranchNames: () => [
      for (final c in ref.read(companiesProvider).valueOrNull ?? const <Company>[])
        if (c.branchName.trim().isNotEmpty) c.branchName.trim(),
    ],
  );
});

/// All managed branches (both active and inactive), sorted alphabetically.
final branchesProvider = FutureProvider.autoDispose<List<Branch>>((ref) {
  cacheFor(ref, listCacheDuration);
  return ref.watch(branchRepositoryProvider).getBranches(includeInactive: true);
});

/// Active managed branches only, sorted alphabetically.
final activeBranchesProvider = FutureProvider.autoDispose<List<Branch>>((ref) async {
  cacheFor(ref, listCacheDuration);
  final all = await ref.watch(branchesProvider.future);
  return all.where((b) => b.isActive).toList();
});

/// Repository for master Branches (`user/getBranches`, `user/createBranch`,
/// `user/updateBranch`, `user/setBranchActive`, `user/deleteBranch`).
///
/// Falls back transparently to persistent [KeyValueStore] storage seeded from
/// [defaultMasterBranches] + existing company branch names when the backend
/// routes return `404` / route-not-found, so the feature works end-to-end
/// against staging before backend deployment as well as with a live API.
class BranchRepository {
  static const String _storeKey = 'evergreen_master_branches_v1';

  final ApiClient api;
  final KeyValueStore store;
  final List<String> Function() seedBranchNames;

  /// Cached discovery of whether backend branch endpoints are missing (404),
  /// reset if a future call ever reaches a live endpoint or in fresh instances.
  bool _useLocalFallback = false;

  BranchRepository({
    required this.api,
    required this.store,
    required this.seedBranchNames,
  });

  static List<Branch> _sorted(Iterable<Branch> items) {
    final list = items.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  /// Normalizes and validates [rawName] before create/rename.
  static String validateBranchName(String rawName) {
    final trimmed = rawName.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (trimmed.isEmpty) {
      throw const RepositoryException('Please enter branch name');
    }
    if (trimmed.length < 2) {
      throw const RepositoryException('Branch name must be at least 2 characters');
    }
    if (trimmed.length > 80) {
      throw const RepositoryException('Branch name must be 80 characters or less');
    }
    return trimmed;
  }

  static bool _isMissingEndpointError(Object error) {
    if (error is FailureException) {
      final f = error.failure;
      if (f is ServerFailure && (f.statusCode == 404 || f.statusCode == 501)) {
        return true;
      }
      if (f is NetworkFailure && f.statusCode == 404) {
        return true;
      }
    }
    final msg = error.toString().toLowerCase();
    return msg.contains('404') ||
        msg.contains('cannot get') ||
        msg.contains('cannot post') ||
        msg.contains('route not found') ||
        msg.contains('not found');
  }

  Future<List<Branch>> _readOrSeedLocal() async {
    String? raw;
    try {
      raw = await store.read(_storeKey);
    } catch (_) {
      raw = null;
    }

    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final parsed = [
            for (final item in decoded)
              if (item is Map) Branch.fromJson(Map<String, dynamic>.from(item)),
          ];
          return _sorted(parsed);
        }
      } catch (_) {}
    }

    // Seed once with existing company branches + standard defaults, deduped
    // case-insensitively while preserving first-seen casing.
    final seen = <String>{};
    final seededNames = <String>[];
    for (final candidate in [...defaultMasterBranches, ...seedBranchNames()]) {
      final clean = candidate.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (clean.isEmpty) continue;
      if (seen.add(clean.toLowerCase())) {
        seededNames.add(clean);
      }
    }

    final now = DateTime.now().toUtc();
    final seeded = [
      for (var i = 0; i < seededNames.length; i++)
        Branch(
          id: i + 1,
          name: seededNames[i],
          isActive: true,
          createdAt: now,
          updatedAt: now,
        ),
    ];
    await _writeLocal(seeded);
    return _sorted(seeded);
  }

  Future<void> _writeLocal(List<Branch> branches) async {
    try {
      await store.write(
        _storeKey,
        jsonEncode([for (final b in branches) b.toJson()]),
      );
    } catch (_) {
      // Ignore storage write failure in environments without SharedPreferences
      // plugin bindings (e.g. unit/widget tests without mock initialization).
    }
  }

  Future<List<Branch>> getBranches({bool includeInactive = false}) async {
    if (!_useLocalFallback) {
      try {
        final body = unwrap(
          await api.post<dynamic>(
            'user/getBranches',
            data: {if (includeInactive) 'include_inactive': true},
          ),
        );
        final parsed = dataList(body)
            .map(Branch.fromJson)
            .where((b) => includeInactive || b.isActive)
            .toList();
        return _sorted(parsed);
      } catch (e) {
        if (!_isMissingEndpointError(e)) rethrow;
        // Try GET as some deployments expose GET user/getBranches.
        try {
          final body = unwrap(
            await api.get<dynamic>(
              'user/getBranches',
              queryParameters: {
                if (includeInactive) 'include_inactive': true,
              },
            ),
          );
          final parsed = dataList(body)
              .map(Branch.fromJson)
              .where((b) => includeInactive || b.isActive)
              .toList();
          return _sorted(parsed);
        } catch (getErr) {
          if (!_isMissingEndpointError(getErr)) rethrow;
          _useLocalFallback = true;
        }
      }
    }

    final local = await _readOrSeedLocal();
    return local.where((b) => includeInactive || b.isActive).toList();
  }

  Future<Branch> createBranch(String name) async {
    final clean = validateBranchName(name);

    // Client-side duplicate protection works both online and offline.
    final current = await getBranches(includeInactive: true);
    if (current.any((b) => b.name.toLowerCase() == clean.toLowerCase())) {
      throw const RepositoryException('Branch name already exists');
    }

    if (!_useLocalFallback) {
      try {
        final body = unwrap(
          await api.post<dynamic>('user/createBranch', data: {'name': clean}),
        );
        final data = body is Map ? body['data'] : null;
        if (data is Map) {
          return Branch.fromJson(Map<String, dynamic>.from(data));
        }
        return Branch(id: 0, name: clean, isActive: true);
      } catch (e) {
        if (!_isMissingEndpointError(e)) rethrow;
        _useLocalFallback = true;
      }
    }

    final existing = await _readOrSeedLocal();
    if (existing.any((b) => b.name.toLowerCase() == clean.toLowerCase())) {
      throw const RepositoryException('Branch name already exists');
    }
    final nextId = existing.isEmpty
        ? 1
        : existing.map((b) => b.id).reduce((a, b) => a > b ? a : b) + 1;
    final now = DateTime.now().toUtc();
    final created = Branch(
      id: nextId,
      name: clean,
      isActive: true,
      createdAt: now,
      updatedAt: now,
    );
    await _writeLocal([...existing, created]);
    return created;
  }

  Future<Branch> updateBranch(
    int id, {
    String? name,
    bool? isActive,
  }) async {
    final clean = name == null ? null : validateBranchName(name);

    final current = await getBranches(includeInactive: true);
    if (clean != null &&
        current.any(
          (b) => b.id != id && b.name.toLowerCase() == clean.toLowerCase(),
        )) {
      throw const RepositoryException('Branch name already exists');
    }

    if (!_useLocalFallback) {
      try {
        final body = unwrap(
          await api.post<dynamic>(
            'user/updateBranch',
            data: {
              'branch_link': id,
              'id': id,
              if (clean != null) 'name': clean,
              if (isActive != null) 'is_active': isActive,
            },
          ),
        );
        final data = body is Map ? body['data'] : null;
        if (data is Map) {
          return Branch.fromJson(Map<String, dynamic>.from(data));
        }
        final existing = current.where((b) => b.id == id).firstOrNull;
        return Branch(
          id: id,
          name: clean ?? existing?.name ?? '',
          isActive: isActive ?? existing?.isActive ?? true,
        );
      } catch (e) {
        if (!_isMissingEndpointError(e)) rethrow;
        _useLocalFallback = true;
      }
    }

    final existing = await _readOrSeedLocal();
    final idx = existing.indexWhere((b) => b.id == id);
    if (idx < 0) {
      throw const RepositoryException('Branch not found');
    }
    if (clean != null &&
        existing.any(
          (b) => b.id != id && b.name.toLowerCase() == clean.toLowerCase(),
        )) {
      throw const RepositoryException('Branch name already exists');
    }
    final updated = existing[idx].copyWith(
      name: clean ?? existing[idx].name,
      isActive: isActive ?? existing[idx].isActive,
      updatedAt: DateTime.now().toUtc(),
    );
    final next = [...existing]..[idx] = updated;
    await _writeLocal(next);
    return updated;
  }

  Future<Branch> setBranchActive(int id, {required bool isActive}) async {
    if (!_useLocalFallback) {
      try {
        final body = unwrap(
          await api.post<dynamic>(
            'user/setBranchActive',
            data: {'branch_link': id, 'id': id, 'is_active': isActive},
          ),
        );
        final data = body is Map ? body['data'] : null;
        if (data is Map) {
          return Branch.fromJson(Map<String, dynamic>.from(data));
        }
        final all = await getBranches(includeInactive: true);
        final match = all.where((b) => b.id == id).firstOrNull;
        return (match ?? Branch(id: id, name: '')).copyWith(isActive: isActive);
      } catch (e) {
        if (!_isMissingEndpointError(e)) rethrow;
        // Fallback to updateBranch if setBranchActive isn't separately routed.
        return updateBranch(id, isActive: isActive);
      }
    }
    return updateBranch(id, isActive: isActive);
  }

  Future<void> deleteBranch(int id) async {
    if (!_useLocalFallback) {
      try {
        unwrap(
          await api.post<dynamic>(
            'user/deleteBranch',
            data: {'branch_link': id, 'id': id},
          ),
        );
        return;
      } catch (e) {
        if (!_isMissingEndpointError(e)) rethrow;
        _useLocalFallback = true;
      }
    }
    final existing = await _readOrSeedLocal();
    await _writeLocal(existing.where((b) => b.id != id).toList());
  }
}

/// Case-insensitive lookup matching [value] against [branches], returning the
/// canonical branch name if matched or null otherwise.
String? matchManagedBranchName(String? value, Iterable<String> branches) {
  final trimmed = value?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  final lower = trimmed.toLowerCase();
  for (final b in branches) {
    if (b.trim().toLowerCase() == lower) return b.trim();
  }
  return null;
}

/// Builds the ordered list of selectable branch names from [activeBranches],
/// preserving a [legacyBranch] at the top if it is not yet in the active list
/// (so editing an existing company never loses its saved branch).
List<String> mergeSelectableBranches(
  Iterable<Branch> activeBranches, {
  String? legacyBranch,
}) {
  final seen = <String>{};
  final result = <String>[];

  final sorted = activeBranches.map((b) => b.name.trim()).where((n) => n.isNotEmpty).toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

  final matchedLegacy = matchManagedBranchName(legacyBranch, sorted);
  final trimmedLegacy = legacyBranch?.trim() ?? '';
  if (trimmedLegacy.isNotEmpty && matchedLegacy == null) {
    if (seen.add(trimmedLegacy.toLowerCase())) {
      result.add(trimmedLegacy);
    }
  }
  for (final name in sorted) {
    if (seen.add(name.toLowerCase())) {
      result.add(name);
    }
  }
  return result;
}

/// Builds dynamic dropdown branch options combining master branches from
/// [allBranches] and distinct branch names present on database [companies]
/// (excluding branches explicitly marked inactive in [allBranches]), while
/// preserving [selectedBranch] so the dropdown value always remains valid.
List<String> mergeDatabaseBranches({
  required Iterable<Branch> allBranches,
  bool branchesLoaded = true,
  Iterable<Company> companies = const [],
  String? selectedBranch,
}) {
  final inactiveLower = <String>{
    for (final b in allBranches)
      if (!b.isActive && b.name.trim().isNotEmpty) b.name.trim().toLowerCase(),
  };

  final byLower = <String, String>{};
  final seedSource = branchesLoaded
      ? [
          for (final b in allBranches)
            if (b.isActive && b.name.trim().isNotEmpty) b.name.trim(),
        ]
      : defaultMasterBranches;

  for (final name in seedSource) {
    byLower.putIfAbsent(name.toLowerCase(), () => name);
  }
  for (final c in companies) {
    final clean = c.branchName.trim();
    if (clean.isEmpty) continue;
    final lower = clean.toLowerCase();
    if (inactiveLower.contains(lower)) continue;
    byLower.putIfAbsent(lower, () => clean);
  }

  final sel = selectedBranch?.trim() ?? '';
  final list = byLower.values.toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  if (sel.isNotEmpty && !byLower.containsKey(sel.toLowerCase())) {
    return [sel, ...list];
  }
  return list;
}
