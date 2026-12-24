import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/auth/permissions.dart';
import '../../../core/data/evergreen_repository.dart';
import '../../../core/errors/failures.dart';
import '../../../core/models/backend_models.dart' hide TaskStatus;
import '../../../core/utils/create_confirmation_poll.dart';
import '../../../shared/providers/auth_state_provider.dart';
import '../../auth/domain/models/user_model.dart';
import '../../branches/data/branch_provider.dart';
import '../domain/models/task_event.dart';
import '../domain/models/task_item.dart';
import 'task_board_snapshot.dart';

/// Tickets from `user/getAllTasks` (already scoped per role by the backend)
/// as [TaskItem]s, with loading / error state. Screens that need a spinner or
/// retry watch this; refresh with `ref.invalidate(tasksProvider)`.
final taskItemsProvider =
    Provider.autoDispose<AsyncValue<List<TaskItem>>>((ref) {
  return ref
      .watch(tasksProvider)
      .whenData((tasks) => tasks.map(TaskItem.fromService).toList());
});

/// Match a ticket by backend `tasks.id` (route `/task-details/:taskId`).
TaskItem? findTaskItemById(Iterable<TaskItem> tasks, String taskId) {
  final id = taskId.trim();
  if (id.isEmpty) return null;
  for (final t in tasks) {
    if (t.id == id || '${t.taskId}' == id) return t;
  }
  return null;
}

/// Whether [t] may be opened by [role] (and [user] for company scoping).
///
/// Active tickets are unaffected (always true here). Soft-deleted tickets are
/// restricted to Super Admin, EG Manager and Company Manager; a Company
/// Manager may only open deleted tickets belonging to their own companies.
bool canOpenTaskAsRole(TaskItem t, UserRole role, User? user) {
  if (!t.isDeleted) return true;
  if (!Permissions.canViewDeletedTaskDetails(role)) return false;
  if (role != UserRole.clientAdmin) return true;
  final companies = user?.companies ?? const <UserCompany>[];
  if (companies.isEmpty) return false;
  final ids = <int>{
    for (final c in companies)
      if (c.id > 0) c.id,
  };
  final names = <String>{
    for (final c in companies)
      if (c.name.trim().isNotEmpty) c.name.trim().toLowerCase(),
  };
  final cid = t.companyId;
  if (cid != null && cid > 0) return ids.contains(cid);
  final rawName = t.companyName.trim().toLowerCase();
  if (rawName.isEmpty) return false;
  if (names.contains(rawName)) return true;
  final baseName = rawName.split(' - ').first.trim();
  return baseName.isNotEmpty && names.contains(baseName);
}

/// Resolves one ticket for Task Details / notification deep-links.
///
/// Prefers a fresh [tasksProvider] result so edits are never hidden by a stale
/// [taskItemsProvider] cache, then falls back to [taskItemsProvider] (including
/// test overrides). On a miss (common right after a push creates or updates a
/// ticket while the 5-minute list cache is stale) fetches a fresh `getAllTasks`
/// so the page is not left empty. Soft-deleted tickets are resolved only for
/// authorised roles (Super Admin, EG Manager, Company Manager in scope), from
/// the deleted list so the details survive a browser refresh.
final taskByIdProvider =
    FutureProvider.autoDispose.family<TaskItem?, String>((ref, taskId) async {
  final id = taskId.trim();
  if (id.isEmpty) return null;
  final role = ref.watch(currentUserRoleProvider);
  final user = ref.watch(currentUserProvider);

  TaskItem? allowed(TaskItem? t) =>
      t != null && canOpenTaskAsRole(t, role, user) ? t : null;

  final fromItems = allowed(findTaskItemById(
    ref.watch(taskItemsProvider).valueOrNull ?? const [],
    id,
  ));

  TaskItem? lookup(List<ServiceTask> rows) =>
      allowed(findTaskItemById(rows.map(TaskItem.fromService), id));

  // Prefer an already-loaded fresh list. Do not block on `tasksProvider.future`
  // when a task is available (notably a directly overridden `taskItemsProvider`
  // in tests); that turns a resolved page into an endless load.
  final tasksAsync = ref.watch(tasksProvider);
  final fresh = tasksAsync.valueOrNull;
  if (fresh != null) {
    final hit = lookup(fresh);
    if (hit != null) return hit;
  }
  if (fromItems != null) return fromItems;

  // Technicians and POC users must never resolve a deleted ticket, even via
  // a direct URL or if a stale active list still contains it.
  final canSeeDeleted = Permissions.canViewDeletedTaskDetails(role);

  TaskItem? deletedLookup(List<ServiceTask> rows) {
    final hit = findTaskItemById(rows.map(TaskItem.fromService), id);
    if (hit == null || !hit.isDeleted) return null;
    return canOpenTaskAsRole(hit, role, user) ? hit : null;
  }

  // A ticket opened from the Deleted tab is already in the loaded deleted
  // list; don't download the active list (twice) before looking there.
  if (canSeeDeleted && ref.exists(deletedTasksProvider)) {
    final cached = ref.read(deletedTasksProvider).valueOrNull;
    final hit = cached == null ? null : deletedLookup(cached);
    if (hit != null) return hit;
  }

  // Before the live list arrives (e.g. a page reload), show the ticket from
  // the saved task board copy. This provider re-runs once [tasksProvider]
  // resolves, so the live row replaces it.
  if (fresh == null) {
    final saved = ref.watch(taskBoardSnapshotProvider).valueOrNull;
    final hit = saved == null ? null : lookup(saved);
    if (hit != null) return hit;
    if (canSeeDeleted) {
      final savedDeleted =
          ref.watch(deletedTaskBoardSnapshotProvider).valueOrNull;
      final deletedHit =
          savedDeleted == null ? null : deletedLookup(savedDeleted);
      if (deletedHit != null) return deletedHit;
    }
  }

  var listIsFresh = false;
  try {
    final fetched = await ref.watch(tasksProvider.future);
    // A list that was missing or still loading was just downloaded.
    listIsFresh = fresh == null || tasksAsync.isLoading;
    final hit = lookup(fetched);
    if (hit != null) return hit;
  } catch (_) {
    // Fall through to cached items / a direct fetch when the list failed.
  }

  if (!listIsFresh) {
    try {
      // Miss against the keep-alive cache (new ticket from a push, etc.).
      final hit =
          lookup(await ref.read(evergreenRepositoryProvider).getTasks());
      if (hit != null) return hit;
    } catch (_) {
      // Ignore and try the deleted list below when allowed.
    }
  }

  if (!canSeeDeleted) return null;

  try {
    final hit = deletedLookup(
      await ref.read(deletedTasksProvider.future),
    );
    if (hit != null) return hit;
  } catch (_) {
    // Fall through to a direct fetch if the shared deleted list failed.
  }

  try {
    return deletedLookup(
      await ref.read(evergreenRepositoryProvider).getTasks(deleted: true),
    );
  } catch (_) {
    return null;
  }
});

bool taskMatchesClientScope(
  TaskItem t, {
  required int userId,
  Set<int> companyIds = const {},
  Set<String> companyNames = const {},
}) {
  if (t.clientId != null && t.clientId == userId) return true;
  if (companyIds.isEmpty && companyNames.isEmpty) return false;
  final cid = t.companyId;
  if (cid != null && cid > 0) return companyIds.contains(cid);
  final rawName = t.companyName.trim().toLowerCase();
  if (rawName.isEmpty) return false;
  if (companyNames.contains(rawName)) return true;
  final baseName = rawName.split(' - ').first.trim();
  return baseName.isNotEmpty && companyNames.contains(baseName);
}

/// Scopes [all] tasks to match the exact task list shown on the signed-in
/// role's primary Tasks / My Tasks / My Service Tasks board.
List<TaskItem> scopeTasksForRoleBoard(
  Iterable<TaskItem> all, {
  required UserRole role,
  required int userId,
  bool isWeb = kIsWeb,
  bool includeDeleted = false,
  String? technicianBranch,
  String? technicianLocation,
  Iterable<String> technicianCompanyBranches = const [],
  Iterable<String> knownBranches = const [],
  Iterable<int> clientCompanyIds = const [],
  Iterable<String> clientCompanyNames = const [],
}) {
  final companyIdSet = <int>{
    for (final id in clientCompanyIds)
      if (id > 0) id,
  };
  final companyNameSet = <String>{
    for (final name in clientCompanyNames)
      if (name.trim().isNotEmpty) name.trim().toLowerCase(),
  };

  if (isWeb) {
    if (role.isTechnicianLevel) {
      return all
          .where(
            (t) => t.visibleToTechnician(
              userId,
              technicianBranch: technicianBranch,
              technicianLocation: technicianLocation,
              technicianCompanyBranches: technicianCompanyBranches,
              knownBranches: knownBranches,
            ),
          )
          .toList();
    }
    if (role == UserRole.client) {
      return all
          .where(
            (t) => taskMatchesClientScope(
              t,
              userId: userId,
              companyIds: companyIdSet,
              companyNames: companyNameSet,
            ),
          )
          .toList();
    }
    if (role == UserRole.clientAdmin) {
      // Deleted list entries for a Company Manager are scoped to their own
      // companies (existing data visibility permissions).
      return all
          .where(
            (t) =>
                !includeDeleted ||
                taskMatchesClientScope(
                  t,
                  userId: userId,
                  companyIds: companyIdSet,
                  companyNames: companyNameSet,
                ),
          )
          .toList();
    }
    return all.toList();
  }

  Iterable<TaskItem> scoped = all;
  if (role == UserRole.seniorTechnician) {
    final seen = <String>{};
    scoped = all.where((t) {
      if (!t.visibleToTechnician(
        userId,
        technicianBranch: technicianBranch,
        technicianLocation: technicianLocation,
        technicianCompanyBranches: technicianCompanyBranches,
        knownBranches: knownBranches,
      )) {
        return false;
      }
      final key = t.id.isNotEmpty ? t.id : '${t.taskId}';
      return seen.add(key);
    });
  } else if (role == UserRole.client) {
    scoped = all.where(
      (t) =>
          (includeDeleted || !t.isDeleted) &&
          taskMatchesClientScope(
            t,
            userId: userId,
            companyIds: companyIdSet,
            companyNames: companyNameSet,
          ),
    );
  } else if (role == UserRole.coldRoomTechnician ||
      role == UserRole.technician) {
    // Same rule as the API / web board: own tickets + open unassigned pool
    // in this technician's branch.
    scoped = all.where(
      (t) =>
          (includeDeleted || !t.isDeleted) &&
          t.visibleToTechnician(
            userId,
            technicianBranch: technicianBranch,
            technicianLocation: technicianLocation,
            technicianCompanyBranches: technicianCompanyBranches,
            knownBranches: knownBranches,
          ),
    );
  } else if (role == UserRole.clientAdmin) {
    scoped = all.where((t) =>
        (includeDeleted || !t.isDeleted) &&
        (includeDeleted
            ? taskMatchesClientScope(
                t,
                userId: userId,
                companyIds: companyIdSet,
                companyNames: companyNameSet,
              )
            : true));
  }
  return scoped.toList();
}

/// Convenience wrapper for [scopeTasksForRoleBoard] that forwards the signed-in
/// technician's branch/location and POC company metadata when available.
List<TaskItem> scopeTasksForUserBoard(
  Iterable<TaskItem> all, {
  required User? user,
  required UserRole role,
  bool isWeb = kIsWeb,
  bool includeDeleted = false,
  Iterable<String> knownBranches = const [],
  Iterable<Company> clientCompanies = const [],
}) =>
    scopeTasksForRoleBoard(
      all,
      role: role,
      userId: user?.backendId ?? 0,
      isWeb: isWeb,
      includeDeleted: includeDeleted,
      technicianBranch: user?.branchName,
      technicianLocation: user?.location,
      technicianCompanyBranches:
          user?.companies.map((c) => c.branchName) ?? const [],
      knownBranches: knownBranches,
      clientCompanyIds: [
        for (final c in user?.companies ?? const <UserCompany>[])
          if (c.id > 0) c.id,
        for (final c in clientCompanies)
          if (c.id > 0) c.id,
      ],
      clientCompanyNames: [
        for (final c in user?.companies ?? const <UserCompany>[])
          if (c.name.trim().isNotEmpty) c.name.trim(),
        for (final c in clientCompanies)
          if (c.name.trim().isNotEmpty) c.name.trim(),
      ],
    );

/// Counts [tasks] across every backend [ServiceStatus] bucket so Dashboard and
/// My Tasks status cards stay identical.
Map<ServiceStatus, int> countByServiceStatus(Iterable<TaskItem> tasks) {
  final counts = <ServiceStatus, int>{
    ServiceStatus.open: 0,
    ServiceStatus.hold: 0,
    ServiceStatus.inProgress: 0,
    ServiceStatus.completed: 0,
    ServiceStatus.closed: 0,
  };
  for (final task in tasks) {
    counts[task.serviceStatus] = (counts[task.serviceStatus] ?? 0) + 1;
  }
  return counts;
}

/// Single source of truth for tasks across the app's feature set (SLA,
/// escalation, approvals, ratings, performance, search): the current ticket
/// list, empty while loading or on error.
final taskProvider = Provider.autoDispose<List<TaskItem>>((ref) {
  return ref.watch(taskItemsProvider).valueOrNull ?? const [];
});

/// Tasks that are overdue (past SLA, not closed).
final overdueTasksProvider = Provider.autoDispose<List<TaskItem>>((ref) {
  final tasks = ref.watch(taskProvider);
  return tasks.where((t) => t.isOverdue()).toList()
    ..sort((a, b) => a.slaDeadline.compareTo(b.slaDeadline));
});

/// Tasks flagged as escalated to a Manager.
final escalatedTasksProvider = Provider.autoDispose<List<TaskItem>>((ref) {
  return ref.watch(taskProvider).where((t) => t.escalated).toList();
});

int _byOverdueThenPriorityThenAge(TaskItem a, TaskItem b, DateTime? now) {
  final ao = a.isOverdue(now) ? 1 : 0;
  final bo = b.isOverdue(now) ? 1 : 0;
  if (ao != bo) return bo - ao;
  if (a.priority.rank != b.priority.rank) {
    return b.priority.rank - a.priority.rank;
  }
  return a.createdAt.compareTo(b.createdAt);
}

/// The Ticket Queue tabs (see [TaskItem.inQueueTab]); a ticket can be in
/// several. Unassigned / Assigned: overdue, then highest priority, then
/// oldest first. Awaiting: longest without an engineer first. Escalation:
/// longest without a status change first.
Map<QueueTab, List<TaskItem>> queueTabs(
  Iterable<TaskItem> tasks, [
  DateTime? now,
]) {
  final tabs = {
    for (final tab in QueueTab.values)
      tab: tasks.where((t) => t.inQueueTab(tab, now)).toList(),
  };
  // Newest created ticket first in every tab, by the backend creation time.
  for (final tab in QueueTab.values) {
    tabs[tab]!.sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }
  return tabs;
}

final queueTabsProvider =
    Provider.autoDispose<Map<QueueTab, List<TaskItem>>>((ref) {
  return queueTabs(ref.watch(taskProvider));
});

/// Tickets with no Service Engineer yet (not completed / closed), overdue
/// and highest priority first.
final unassignedTasksProvider = Provider.autoDispose<List<TaskItem>>((ref) {
  return ref.watch(taskProvider).where((t) => t.isUnassigned).toList()
    ..sort((a, b) => _byOverdueThenPriorityThenAge(a, b, null));
});

/// Count of unassigned tickets, for badges on the home/queue entry points.
final unassignedCountProvider = Provider.autoDispose<int>((ref) {
  return ref.watch(unassignedTasksProvider).length;
});

/// Tickets assigned but NOT accepted within the acceptance window — the
/// "mostly we will reassign" bucket.
final acceptanceOverdueProvider = Provider.autoDispose<List<TaskItem>>((ref) {
  return ref.watch(taskProvider).where((t) => t.isAcceptanceOverdue()).toList();
});

/// Per-technician performance stats derived from the task list.
class TechnicianStats {
  final String name;
  final int? technicianId;
  final int active; // open/hold/in-progress assigned
  final int completed;
  final double avgResolutionHours;
  final double avgRating;

  const TechnicianStats({
    required this.name,
    this.technicianId,
    required this.active,
    required this.completed,
    required this.avgResolutionHours,
    required this.avgRating,
  });

  /// Simple over-load heuristic used by the assignment guard.
  bool get isOverloaded => active >= 3;
}

final technicianStatsProvider =
    Provider.autoDispose<List<TechnicianStats>>((ref) {
  final tasks = ref.watch(taskProvider);
  final byTech = <int, List<TaskItem>>{};
  for (final t in tasks) {
    final id = t.technicianId;
    if (id == null || !t.hasAssignee) continue;
    byTech.putIfAbsent(id, () => []).add(t);
  }
  final stats = <TechnicianStats>[];
  byTech.forEach((id, list) {
    final completed = list.where((t) => t.isClosed).toList();
    final active = list.where((t) => !t.isClosed).length;
    final resolutions =
        completed.map((t) => t.resolutionHours).whereType<int>().toList();
    final ratings = completed.map((t) => t.rating).whereType<int>().toList();
    stats.add(
      TechnicianStats(
        name: list.first.assignee,
        technicianId: id,
        active: active,
        completed: completed.length,
        avgResolutionHours: resolutions.isEmpty
            ? 0
            : resolutions.reduce((a, b) => a + b) / resolutions.length,
        avgRating: ratings.isEmpty
            ? 0
            : ratings.reduce((a, b) => a + b) / ratings.length,
      ),
    );
  });
  stats.sort((a, b) => b.active.compareTo(a.active));
  return stats;
});

/// Screenshots a technician has picked for a ticket (local files, keyed
/// by task id). They are uploaded with the work report on "Complete Work".
final pendingScreenshotsProvider =
    StateProvider<Map<String, List<XFile>>>((ref) => const {});

/// A ticket's timeline (`user/getTaskTimeline`), oldest step first.
/// Kept uncached across page exits so reopening or refreshing Task Details
/// always fetches the latest timeline events from the backend.
final taskTimelineProvider = FutureProvider.autoDispose
    .family<List<TaskEvent>, int>((ref, taskId) async {
  final repo = ref.watch(evergreenRepositoryProvider);
  final body = unwrap(
    await repo.api.post<dynamic>(
      'user/getTaskTimeline',
      data: {'task_link': taskId},
    ),
  );
  return dataList(body).map(TaskEvent.fromJson).toList();
});

final taskActionsProvider = Provider<TaskActions>((ref) => TaskActions(ref));

/// Ticket mutations against the EverGreen backend. Every call throws a
/// [FailureException] on failure and refreshes [tasksProvider] on success.
class TaskActions {
  TaskActions(this._ref);

  final Ref _ref;

  EvergreenRepository get _repo => _ref.read(evergreenRepositoryProvider);

  Future<dynamic> _post(String path, Map<String, dynamic> body) async {
    final result = unwrap(await _repo.api.post<dynamic>(path, data: body));
    _ref.invalidate(tasksProvider);
    _ref.invalidate(taskTimelineProvider);
    return result;
  }

  int _taskUserLink(TaskItem t) {
    final id = t.taskUserId;
    if (id == null) {
      throw const RepositoryException('This ticket has no assignment record');
    }
    return id;
  }

  Future<List<String>> _upload(List<XFile> files, String folder) async {
    if (files.isEmpty) return const [];
    for (final file in files) {
      await validateUploadImageSize(file);
    }
    return Future.wait([
      for (final file in files) _repo.uploadFile(file, folderName: folder),
    ]);
  }

  /// The create call answers in well under a second; an early full task-list
  /// poll would only compete with it for the connection.
  @visibleForTesting
  static Duration createPollInitialDelay = const Duration(seconds: 6);
  @visibleForTesting
  static Duration createPollInterval = const Duration(seconds: 2);

  /// Creates a task via `user/createTask` while concurrently polling
  /// [tasksProvider] so slow notification/email delivery on the backend does
  /// not hold up the UI once the ticket row exists.
  Future<void> _createTaskWithPoll({
    required Map<String, dynamic> body,
    required bool alreadyExisted,
    required bool Function(ServiceTask task) matchesCreated,
    int? equipmentId,
  }) async {
    final startedAt = DateTime.now().toUtc();
    final existing = _ref.read(tasksProvider).valueOrNull;
    final baselineIds = existing?.map((t) => t.id).toSet();

    await runWithCreateConfirmationPoll<bool>(
      alreadyExisted: alreadyExisted,
      initialDelay: createPollInitialDelay,
      interval: createPollInterval,
      submit: () async {
        await _post('user/createTask', body);
        return true;
      },
      checkCreated: () async {
        _ref.invalidate(tasksProvider);
        final tasks = await _ref.read(tasksProvider.future);
        final found = tasks.any((t) {
          if (baselineIds != null) {
            if (baselineIds.contains(t.id)) return false;
          } else if (t.createdAt != null &&
              t.createdAt!.toUtc().isBefore(
                    startedAt.subtract(const Duration(seconds: 30)),
                  )) {
            return false;
          }
          return matchesCreated(t);
        });
        return found ? true : null;
      },
    );
    _ref.invalidate(tasksProvider);
    if (equipmentId != null) {
      _ref.invalidate(activeTaskForEquipmentProvider(equipmentId));
    }
  }

  /// A due date is due by the end of that local day.
  static String _date(DateTime d) =>
      DateTime(d.year, d.month, d.day, 23, 59, 59).toUtc().toIso8601String();

  /// Body keys for [issueType]: the managed type, plus the legacy
  /// `call_type` key for built-in types.
  static Map<String, dynamic> issueTypeBody(IssueType issueType) => {
        'issue_type_link': issueType.id,
        if (issueType.callType != null) 'call_type': issueType.callType!.key,
      };

  static IssueType? _matchIssueType(
    List<IssueType> issueTypes,
    String typedIssue,
  ) {
    final normalized = typedIssue.trim().toLowerCase();
    if (normalized.isEmpty) return null;
    for (final it in issueTypes) {
      if (it.name.trim().toLowerCase() == normalized ||
          (it.callType != null &&
              (it.callType!.label.toLowerCase() == normalized ||
                  it.callType!.key == normalized))) {
        return it;
      }
    }
    return null;
  }

  Map<String, dynamic> _issueTypePayload({
    IssueType? issueType,
    String? issueTypeName,
  }) {
    final typedIssue = issueTypeName?.trim() ?? '';
    final resolved = issueType ??
        (typedIssue.isNotEmpty
            ? _matchIssueType(
                _ref.read(issueTypesProvider).valueOrNull ??
                    const <IssueType>[],
                typedIssue,
              )
            : null);
    final callType = resolved?.callType ?? CallType.fromKey(typedIssue);
    final issueName =
        typedIssue.isNotEmpty ? typedIssue : (resolved?.name.trim() ?? '');
    return {
      if (resolved != null) 'issue_type_link': resolved.id,
      if (resolved != null) 'issue_type_id': resolved.id,
      if (callType != null) 'call_type': callType.key,
      if (issueName.isNotEmpty) 'issue_type_name': issueName,
    };
  }

  /// Creates a ticket; the backend generates the ticket number and refuses
  /// equipment that already has an active ticket.
  ///
  /// Prefer [issueTypeName] for free-text issue types (client admin / POC can
  /// type any value). The backend find-or-creates the `issue_type` row — no
  /// admin `createIssueType` call is needed.
  Future<void> create({
    required int equipmentId,
    required String name,
    required String description,
    IssueType? issueType,
    String? issueTypeName,
    required int clientId,
    String? location,
    String? branchName,
    TaskPriority? priority,
    DateTime? dueDate,
    List<XFile> imageFiles = const [],
  }) async {
    if (imageFiles.length > maxTaskImages) {
      throw const RepositoryException(maxTaskImagesMessage);
    }
    final images = await _upload(imageFiles, 'tasks');
    final normalizedName = name.trim().toLowerCase();
    final typedIssue = issueTypeName?.trim() ?? '';
    final existing = _ref.read(tasksProvider).valueOrNull;
    final alreadyExisted = existing != null &&
        existing.any(
          (t) =>
              t.equipment?.id == equipmentId &&
              !TaskItem.fromService(t).isClosed,
        );
    final trimmedBranch = branchName?.trim() ?? '';
    await _createTaskWithPoll(
      equipmentId: equipmentId,
      alreadyExisted: alreadyExisted,
      body: {
        'equipment_link': equipmentId,
        'name': name,
        'description': description,
        ..._issueTypePayload(issueType: issueType, issueTypeName: typedIssue),
        'client_link': clientId,
        if (location != null && location.trim().isNotEmpty)
          'location': location.trim(),
        if (trimmedBranch.isNotEmpty) 'branch_name': trimmedBranch,
        if (trimmedBranch.isNotEmpty) 'branchName': trimmedBranch,
        if (trimmedBranch.isNotEmpty) 'branch': trimmedBranch,
        'images': images,
        if (priority != null) 'priority': priority.key,
        if (dueDate != null) 'due_date': _date(dueDate),
      },
      matchesCreated: (t) =>
          t.equipment?.id == equipmentId &&
          t.name.trim().toLowerCase() == normalizedName,
    );
    if (typedIssue.isNotEmpty) {
      _ref.invalidate(issueTypesProvider);
      _ref.invalidate(allIssueTypesProvider);
    }
  }

  /// Body of an individual ticket: no equipment link, just the person,
  /// optional company name, optional branch name, and address the work is for.
  static Map<String, dynamic> individualTaskBody({
    required String name,
    required String description,
    IssueType? issueType,
    String? issueTypeName,
    TaskPriority? priority,
    String? companyName,
    String? branchName,
    required String contactName,
    required String contactPhone,
    required String address,
    List<String> images = const [],
  }) {
    final trimmedCompany = companyName?.trim() ?? '';
    final trimmedBranch = branchName?.trim() ?? '';
    final typedIssue = issueTypeName?.trim() ?? '';
    return {
      'name': name,
      'description': description,
      if (issueType != null) ...issueTypeBody(issueType),
      if (typedIssue.isNotEmpty)
        'issue_type_name': typedIssue
      else if (issueType != null && issueType.name.trim().isNotEmpty)
        'issue_type_name': issueType.name.trim(),
      if (issueType == null && CallType.fromKey(typedIssue) != null)
        'call_type': CallType.fromKey(typedIssue)!.key,
      if (priority != null) 'priority': priority.key,
      if (trimmedCompany.isNotEmpty) 'company_name': trimmedCompany,
      if (trimmedBranch.isNotEmpty) 'branch_name': trimmedBranch,
      if (trimmedBranch.isNotEmpty) 'branchName': trimmedBranch,
      if (trimmedBranch.isNotEmpty) 'branch': trimmedBranch,
      'contact_name': contactName,
      'contact_phone': contactPhone,
      'address': address,
      'images': images,
    };
  }

  /// Creates an individual ticket (no `equipment_link`).
  Future<void> createIndividual({
    required String name,
    required String description,
    IssueType? issueType,
    String? issueTypeName,
    TaskPriority? priority,
    String? companyName,
    String? branchName,
    required String contactName,
    required String contactPhone,
    required String address,
    List<XFile> imageFiles = const [],
  }) async {
    if (imageFiles.length > maxTaskImages) {
      throw const RepositoryException(maxTaskImagesMessage);
    }
    final images = await _upload(imageFiles, 'tasks');
    final normalizedName = name.trim().toLowerCase();
    final normalizedContactName = contactName.trim().toLowerCase();
    final normalizedPhone = contactPhone.trim();
    // Always enable confirmation poll. baselineIds (or the startedAt window when
    // the task list is cold) keep older same-contact tickets from matching.
    await _createTaskWithPoll(
      alreadyExisted: false,
      body: individualTaskBody(
        name: name,
        description: description,
        issueType: issueType,
        issueTypeName: issueTypeName,
        priority: priority,
        companyName: companyName,
        branchName: branchName,
        contactName: contactName,
        contactPhone: contactPhone,
        address: address,
        images: images,
      ),
      matchesCreated: (t) =>
          t.isIndividual &&
          t.name.trim().toLowerCase() == normalizedName &&
          ((t.contactPhone ?? '').trim() == normalizedPhone ||
              (t.contactName ?? '').trim().toLowerCase() ==
                  normalizedContactName),
    );
    if ((issueTypeName ?? '').trim().isNotEmpty) {
      _ref.invalidate(issueTypesProvider);
      _ref.invalidate(allIssueTypesProvider);
    }
  }

  Future<void> update(
    TaskItem t, {
    String? name,
    String? description,
    IssueType? issueType,
    String? issueTypeName,
    int? equipmentId,
    String? location,
    String? branchName,
    TaskPriority? priority,
    DateTime? dueDate,
    String? companyName,
    String? contactName,
    String? contactPhone,
    String? address,
    List<XFile> imageFiles = const [],
    List<String>? retainedImages,
  }) async {
    final originalImages = t.editableImageValues;
    final keptImages = <String>{
      for (final url in (retainedImages ?? originalImages))
        if (url.trim().isNotEmpty) url.trim(),
    }.toList();
    if (keptImages.length + imageFiles.length > maxTaskImages) {
      throw const RepositoryException(maxTaskImagesMessage);
    }
    final uploaded = await _upload(imageFiles, 'tasks');
    final mergedImages = <String>{
      ...keptImages,
      ...uploaded,
    }.toList();
    if (mergedImages.length > maxTaskImages) {
      throw const RepositoryException(maxTaskImagesMessage);
    }
    final existingChanged =
        retainedImages != null && keptImages.length != originalImages.length;
    final trimmedBranch = branchName?.trim() ?? '';
    final typedIssue = issueTypeName?.trim() ?? '';
    await _post('user/updateTask', {
      'task_link': t.taskId,
      if (name != null) 'name': name,
      if (description != null) 'description': description,
      ..._issueTypePayload(issueType: issueType, issueTypeName: typedIssue),
      if (location != null) 'location': location.trim(),
      if (trimmedBranch.isNotEmpty) 'branch_name': trimmedBranch,
      if (trimmedBranch.isNotEmpty) 'branchName': trimmedBranch,
      if (trimmedBranch.isNotEmpty) 'branch': trimmedBranch,
      if (equipmentId != null) 'equipment_link': equipmentId,
      if (priority != null) 'priority': priority.key,
      if (dueDate != null) 'due_date': _date(dueDate),
      if (companyName != null) 'company_name': companyName.trim(),
      if (contactName != null) 'contact_name': contactName,
      if (contactPhone != null) 'contact_phone': contactPhone,
      if (address != null) 'address': address,
      if (uploaded.isNotEmpty || existingChanged) 'images': mergedImages,
    });
    if (typedIssue.isNotEmpty) {
      _ref.invalidate(issueTypesProvider);
      _ref.invalidate(allIssueTypesProvider);
    }
  }

  /// Soft-deletes an open ticket; [reason] is required by the backend.
  Future<void> delete(TaskItem t, String reason) async {
    if (_ref.read(currentUserRoleProvider) != UserRole.superAdmin) {
      throw const RepositoryException('Only Super Admin can delete tasks');
    }
    await _post('user/deleteTask', {'task_link': t.taskId, 'reason': reason});
    _ref.invalidate(deletedTasksProvider);
  }

  /// Assigns (or reassigns) the ticket to a technician.
  Future<void> assign(TaskItem t, int technicianId) async {
    final technicians = _ref.read(techniciansProvider).valueOrNull;
    if (technicians != null) {
      final target =
          technicians.where((u) => u.backendId == technicianId).firstOrNull;
      if (target != null && !target.isActive) {
        throw const RepositoryException(
          'Inactive users cannot be assigned to tasks.',
        );
      }
      if (target != null) {
        final knownBranches = _ref.exists(branchesProvider)
            ? [
                for (final b in _ref.read(branchesProvider).valueOrNull ??
                    const <Never>[])
                  b.name,
              ]
            : const <String>[];
        final matches = t.matchesTechnicianBranch(
          technicianBranch: target.branchName,
          technicianLocation: target.location,
          technicianCompanyBranches: target.companies.map((c) => c.branchName),
          knownBranches: knownBranches,
        );
        if (!matches) {
          final taskPlace = t.branchName.isNotEmpty
              ? t.branchName
              : (t.source?.location ??
                  t.resolveBranchKey(knownBranches: knownBranches));
          final techPlace = target.branchName.isNotEmpty
              ? target.branchName
              : target.location;
          throw RepositoryException(
            'Tasks in $taskPlace can only be assigned to $taskPlace technicians'
            '${techPlace.isNotEmpty ? ' ($techPlace selected)' : ''}.',
          );
        }
      }
    }
    await _post('user/assignTechnician', {
      'task_link': t.taskId,
      'technician_link': technicianId,
    });
  }

  /// Returns the ticket to the unassigned queue.
  Future<void> unassign(TaskItem t) async {
    await _post('user/unassignTask', {'task_link': t.taskId});
  }

  /// The assigned technician acknowledges the ticket.
  Future<void> accept(TaskItem t) async {
    await _post('user/acceptTask', {'task_link': t.taskId});
  }

  /// Approves a client-raised request (requested -> approved).
  Future<void> approveRequest(TaskItem t, {String? note}) async {
    await _post('user/approveTask', {
      'task_link': t.taskId,
      if (note != null && note.isNotEmpty) 'note': note,
    });
  }

  /// Rejects a client-raised request; the backend closes the ticket.
  Future<void> rejectRequest(TaskItem t, {required String reason}) async {
    await _post('user/rejectTask', {'task_link': t.taskId, 'reason': reason});
  }

  Future<void> escalate(TaskItem t, {required String reason}) async {
    await _post('user/escalateTask', {'task_link': t.taskId, 'reason': reason});
    _ref.invalidate(taskTimelineProvider(t.taskId));
  }

  Future<void> deescalate(TaskItem t) async {
    await _post('user/deescalateTask', {'task_link': t.taskId});
    _ref.invalidate(taskTimelineProvider(t.taskId));
  }

  /// Moves the ticket to [status] (`updateTaskStatus`). Use [startWork] and
  /// [hold] for the transitions that carry hold-reason data.
  /// [note] is shown on the ticket's timeline (e.g. why it was closed).
  Future<void> setStatus(
    TaskItem t,
    ServiceStatus status, {
    String? note,
  }) async {
    await _post('user/updateTaskStatus', {
      'task_user_link': _taskUserLink(t),
      'status': status.key,
      if (note != null && note.trim().isNotEmpty) 'reason': note.trim(),
    });
  }

  /// Moves an open ticket to In Progress, or resumes one that is on hold
  /// (releasing the active hold reason).
  Future<void> startWork(TaskItem t) async {
    final hold = t.activeHold;
    await _post('user/updateTaskStatus', {
      'task_user_link': _taskUserLink(t),
      'status': ServiceStatus.inProgress.key,
      if (t.serviceStatus == ServiceStatus.hold && hold != null)
        'hold': {'release_from_hold': true, 'hold_reason_link': hold.id},
    });
  }

  bool _isHoldTypeRejected(Object error) {
    if (error is! FailureException) return false;
    final failure = error.failure;
    if (failure is ValidationFailure) return true;
    if (failure is ServerFailure) {
      return failure.statusCode == 400 ||
          failure.statusCode == 422 ||
          failure.statusCode == 500;
    }
    return false;
  }

  /// Puts the ticket on hold with a reason. The backend keys hold reasons by
  /// (type, spare part number, task), so the part number is sent as '' when
  /// not applicable.
  Future<void> hold(
    TaskItem t, {
    required HoldType type,
    String sparePartNumber = '',
    String reason = '',
    String? imagePath,
  }) async {
    final image = imagePath == null
        ? null
        : (await _upload([XFile(imagePath)], 'out_images')).first;
    final trimmed = reason.trim();
    final effectiveReason = trimmed.isEmpty ? type.label : trimmed;
    Map<String, dynamic> buildPayload(HoldType holdType, String text) => {
          'task_user_link': _taskUserLink(t),
          'status': ServiceStatus.hold.key,
          'reason': text,
          'hold': {
            'hold_reason': holdType.key,
            'spare_part_number': sparePartNumber,
            'reason': text,
            if (image != null) 'image': image,
          },
        };
    try {
      await _post('user/updateTaskStatus', buildPayload(type, effectiveReason));
    } catch (e) {
      final isExtendedHold =
          type == HoldType.gatePass || type == HoldType.clientHold;
      if (!isExtendedHold || !_isHoldTypeRejected(e)) rethrow;
      final fallbackReason =
          trimmed.isEmpty ? type.label : '${type.label}: $trimmed';
      await _post(
        'user/updateTaskStatus',
        buildPayload(HoldType.others, fallbackReason),
      );
    }
  }

  /// Edits the active hold reason of a ticket that is already on hold.
  Future<void> updateHold(
    HoldReason current, {
    required HoldType type,
    String sparePartNumber = '',
    String reason = '',
    String? imagePath,
  }) async {
    final image = imagePath == null
        ? current.image
        : (await _upload([XFile(imagePath)], 'out_images')).first;
    await _post('user/updateHoldReasons', {
      'hold_reason_link': current.id,
      'hold_reason': type.key,
      'spare_part_number': sparePartNumber,
      'reason': reason.isEmpty ? type.label : reason,
      if (image != null) 'image': image,
    });
  }

  /// Submits the technician's work report. For the assigned technician the
  /// backend moves the ticket to Completed; admins completing on their behalf
  /// also need an explicit status change.
  Future<void> complete(
    TaskItem t, {
    required String actionTaken,
    String requirementDetails = '',
    bool followUp = false,
    List<XFile> imageFiles = const [],
    required bool asTechnician,
  }) async {
    final images = await _upload(imageFiles, 'out_images');
    // Preserve any existing out_images already saved on the task alongside newly
    // uploaded technician screenshots.
    final mergedOutImages = <String>{
      ...?t.source?.outImages.where((u) => u.trim().isNotEmpty),
      ...images,
    }.toList();
    await _post('user/updateTaskFeedback', {
      'task_link': t.taskId,
      'action_taken': actionTaken,
      'req_details': requirementDetails,
      'follow_up': followUp,
      'out_images': mergedOutImages,
    });
    if (!asTechnician) {
      await _post('user/updateTaskStatus', {
        'task_user_link': _taskUserLink(t),
        'status': ServiceStatus.completed.key,
      });
    }
  }

  /// Confirms completed work with a rating and closes the ticket
  /// (`clientSignatureForReport`).
  Future<void> confirm(
    TaskItem t, {
    required int rating,
    String? feedback,
    bool? serviceSatisfactory,
    bool? isRunningSmoothly,
  }) async {
    await _post('user/clientSignatureForReport', {
      'task_link': t.taskId,
      'rating': rating,
      if (feedback != null && feedback.isNotEmpty) 'feedback': feedback,
      if (serviceSatisfactory != null)
        'service_satisfactory': serviceSatisfactory,
      if (isRunningSmoothly != null) 'is_running_smoothly': isRunningSmoothly,
    });
  }

  /// Confirms completed work (without rating) and closes the ticket.
  /// Used by Super Admin, Manager, or Client Admin to confirm that work
  /// has been completed satisfactorily. This moves the task from
  /// "completed" status to "closed" status with "confirmed" approval stage.
  Future<void> confirmWork(TaskItem t, {String? note}) async {
    await _post('user/updateTaskStatus', {
      'task_user_link': _taskUserLink(t),
      'status': ServiceStatus.closed.key,
      if (note != null && note.trim().isNotEmpty) 'reason': note.trim(),
    });
  }

  /// The backend-generated service report PDF (admin only).
  Future<Uint8List> serviceReportPdf(TaskItem t) async {
    final body = unwrap(
      await _repo.api.post<dynamic>(
        'user/getServiceReport',
        data: {'task_link': t.taskId},
      ),
    );
    final encoded = body is Map ? body['pdf_base64']?.toString() : null;
    if (encoded == null || encoded.isEmpty) {
      throw const RepositoryException(
        'The service report could not be generated',
      );
    }
    return base64Decode(encoded);
  }
}
