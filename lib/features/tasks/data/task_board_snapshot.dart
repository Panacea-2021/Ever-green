import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/backend_models.dart' hide TaskStatus;
import '../../../core/storage/key_value_store.dart';
import '../../../shared/providers/auth_state_provider.dart';
import '../domain/models/task_item.dart';
import 'task_provider.dart';

/// Newest rows kept on the device; browser storage is only a few MB.
const taskBoardSnapshotLimit = 300;

String _keyFor(String userId) => 'task_board_snapshot_v1_$userId';

/// The task list from the signed-in user's last successful load, so the task
/// board can show cards immediately while `getAllTasks` refreshes.
final taskBoardSnapshotProvider =
    FutureProvider<List<ServiceTask>?>((ref) async {
  final userId = ref.watch(currentUserProvider.select((u) => u?.id));
  if (userId == null || userId.isEmpty) return null;
  try {
    final raw = await ref.read(keyValueStoreProvider).read(_keyFor(userId));
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! List) return null;
    return decoded
        .whereType<Map<String, dynamic>>()
        .map(ServiceTask.fromJson)
        .toList();
  } catch (_) {
    return null;
  }
});

/// Saves [tasks] for the next visit. Failures are ignored: the snapshot only
/// speeds up the first paint.
Future<void> saveTaskBoardSnapshot(Ref ref, List<TaskItem> tasks) async {
  try {
    // Read through [ref] before the first await: the calling provider may be
    // disposed by the time the write finishes.
    final userId = ref.read(currentUserProvider)?.id;
    if (userId == null || userId.isEmpty) return;
    final store = ref.read(keyValueStoreProvider);
    final newest = [...tasks]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final rows = [
      for (final t in newest.take(taskBoardSnapshotLimit))
        if (t.source?.raw.isNotEmpty ?? false) t.source!.raw,
    ];
    await store.write(_keyFor(userId), jsonEncode(rows));
  } catch (_) {}
}

/// [taskItemsProvider] for the task boards. Until the live list arrives, the
/// saved snapshot is shown instead of a spinner. Screens that act on a
/// ticket keep reading live data.
final taskBoardItemsProvider =
    Provider.autoDispose<AsyncValue<List<TaskItem>>>((ref) {
  final live = ref.watch(taskItemsProvider);
  if (live.hasValue) {
    if (!live.isLoading) {
      unawaited(saveTaskBoardSnapshot(ref, live.requireValue));
    }
    return live;
  }
  if (live.hasError) return live;
  final snapshot = ref.watch(taskBoardSnapshotProvider).valueOrNull;
  if (snapshot == null || snapshot.isEmpty) {
    return const AsyncLoading();
  }
  return AsyncData(snapshot.map(TaskItem.fromService).toList());
});
