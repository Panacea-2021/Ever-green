import 'dart:async';
import 'dart:convert';

import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/core/storage/key_value_store.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/tasks/data/task_board_snapshot.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _InMemoryKeyValueStore implements KeyValueStore {
  final Map<String, String> data = {};

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async => data[key] = value;

  @override
  Future<void> remove(String key) async => data.remove(key);
}

const _manager = User(
  id: '12',
  email: 'mgr@evergreen.com',
  name: 'EG Manager',
  role: UserRole.manager,
);

Map<String, dynamic> _row(int id, String name) => {
      'id': id + 1000,
      'status': 'open',
      'task': {
        'id': id,
        'ticket_no': 'TK-$id',
        'name': name,
        'created_at': DateTime.utc(2026, 12, id).toIso8601String(),
      },
    };

void main() {
  test('task board shows the saved list until the live one arrives', () async {
    final store = _InMemoryKeyValueStore()
      ..data['task_board_snapshot_v1_12'] =
          jsonEncode([_row(1, 'Old chiller check')]);
    final live = Completer<List<ServiceTask>>();
    final container = ProviderContainer(
      overrides: [
        keyValueStoreProvider.overrideWithValue(store),
        currentUserProvider.overrideWithValue(_manager),
        tasksProvider.overrideWith((ref) => live.future),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(taskBoardItemsProvider, (_, __) {});

    await container.read(taskBoardSnapshotProvider.future);
    expect(sub.read().value?.map((t) => t.title), ['Old chiller check']);

    live.complete([
      ServiceTask.fromJson(_row(2, 'New compressor fault')),
      ServiceTask.fromJson(_row(1, 'Old chiller check')),
    ]);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    expect(sub.read().value?.length, 2);
    final saved = jsonDecode(store.data['task_board_snapshot_v1_12']!) as List;
    expect(saved.length, 2);
    expect((saved.first as Map)['task']['name'], 'New compressor fault');
  });

  test('without a saved list the board stays in its loading state', () async {
    final container = ProviderContainer(
      overrides: [
        keyValueStoreProvider.overrideWithValue(_InMemoryKeyValueStore()),
        currentUserProvider.overrideWithValue(_manager),
        tasksProvider.overrideWith((ref) => Completer<List<ServiceTask>>().future),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(taskBoardItemsProvider, (_, __) {});
    await container.read(taskBoardSnapshotProvider.future);
    expect(sub.read().isLoading, isTrue);
    expect(sub.read().hasValue, isFalse);
  });

  test('deleted view shows the saved list until the live one arrives',
      () async {
    final store = _InMemoryKeyValueStore()
      ..data['task_board_deleted_snapshot_v1_12'] =
          jsonEncode([_row(3, 'Removed duplicate')]);
    final live = Completer<List<ServiceTask>>();
    final container = ProviderContainer(
      overrides: [
        keyValueStoreProvider.overrideWithValue(store),
        currentUserProvider.overrideWithValue(_manager),
        deletedTasksProvider.overrideWith((ref) => live.future),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(deletedTaskBoardProvider, (_, __) {});

    await container.read(deletedTaskBoardSnapshotProvider.future);
    expect(sub.read().value?.map((t) => t.name), ['Removed duplicate']);

    live.complete([
      ServiceTask.fromJson(_row(3, 'Removed duplicate')),
      ServiceTask.fromJson(_row(4, 'Wrong equipment')),
    ]);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    expect(sub.read().value?.length, 2);
    final saved =
        jsonDecode(store.data['task_board_deleted_snapshot_v1_12']!) as List;
    expect(saved.length, 2);
    expect(store.data.containsKey('task_board_snapshot_v1_12'), isFalse);
  });
}
