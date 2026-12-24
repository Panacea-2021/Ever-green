import 'dart:async';
import 'dart:convert';

import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/core/storage/key_value_store.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/pm/data/pm_due_snapshot.dart';
import 'package:evergreen/features/pm/data/pm_provider.dart';
import 'package:evergreen/features/pm/domain/models/pm_schedule.dart';
import 'package:evergreen/features/pm/domain/pm_occurrences.dart';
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

void main() {
  final sources = PmDueSources(
    equipments: [
      Equipment.fromJson({
        'id': 7,
        'name': '2 DOOR CHILLER',
        'eg_serial_number': 'EG-7',
        'location': 'OMEGA A BLOCK',
        'tm_frequency': 'weekly',
        'created_at': '2026-12-03T00:00:00.000Z',
        'is_active': true,
        'company_link': 3,
        'company': {'id': 3, 'name': 'OMEGA A BLOCK', 'branch_name': 'Hyderabad'},
      }),
    ],
    schedules: [
      PmSchedule(
        id: '1',
        equipmentName: 'WAE MACHINE',
        companyName: 'SAR 1',
        frequency: PmFrequency.quarterly,
        nextDue: DateTime(2027, 1, 28),
        active: false,
        equipmentId: 9,
      ),
    ],
    lastVisits: {7: PmVisit(DateTime(2026, 12, 17))},
  );

  test('saved PM data keeps what the PM page shows', () {
    final copy = sourcesFromJson(
      jsonDecode(jsonEncode(sourcesToJson(sources))) as Map<String, dynamic>,
    );
    final e = copy.equipments.single;
    expect(e.name, '2 DOOR CHILLER');
    expect(e.tmFrequency, TmFrequency.weekly);
    expect(e.company?.displayName, 'OMEGA A BLOCK - Hyderabad');
    expect(equipmentPmBaseDate(e), isNotNull);
    expect(copy.schedules.single.active, isFalse);
    expect(copy.schedules.single.nextDue, DateTime(2027, 1, 28));
    expect(copy.lastVisits[7]?.date, DateTime(2026, 12, 17));
  });

  test('PM page shows the saved data until the live data arrives', () async {
    final store = _InMemoryKeyValueStore()
      ..data['pm_due_snapshot_v1_12'] = jsonEncode(sourcesToJson(sources));
    final live = Completer<PmDueSources>();
    final container = ProviderContainer(
      overrides: [
        keyValueStoreProvider.overrideWithValue(store),
        currentUserProvider.overrideWithValue(const User(
          id: '12',
          email: 'mgr@evergreen.com',
          name: 'EG Manager',
          role: UserRole.manager,
        )),
        pmDueSourcesProvider.overrideWith((ref) => live.future),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(pmDueBoardProvider, (_, __) {});

    await container.read(pmDueSnapshotProvider.future);
    expect(sub.read().value?.equipments.single.name, '2 DOOR CHILLER');

    live.complete(const PmDueSources());
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(sub.read().value?.equipments, isEmpty);
  });
}
