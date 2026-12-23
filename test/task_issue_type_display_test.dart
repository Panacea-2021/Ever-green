import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart' as backend;
import 'package:evergreen/core/utils/task_meta.dart';
import 'package:evergreen/features/tasks/data/task_provider.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

backend.ServiceTask _task({
  required int id,
  required String issueType,
}) {
  return backend.ServiceTask.fromJson({
    'id': id,
    'ticket_no': 'EG-$id',
    'name': 'Chiller inspection',
    'status': 'open',
    'issue_type_name': issueType,
  });
}

void main() {
  test('ServiceTask.fromJson accepts a numeric issue_type as an issue type id',
      () {
    final task = backend.ServiceTask.fromJson({
      'id': 701,
      'ticket_no': 'EG-701',
      'name': 'Numeric issue type',
      'status': 'open',
      'issue_type': 17,
    });

    expect(task.issueTypeId, 17);
    expect(task.issueTypeLabel, isEmpty);
  });

  test(
      'taskByIdProvider prefers fresh tasksProvider data over stale taskItemsProvider data',
      () async {
    final staleService = _task(id: 702, issueType: 'wire failure');
    final freshService = _task(id: 702, issueType: 'issue typ');
    final stale = TaskItem.fromService(staleService);

    final container = ProviderContainer(
      overrides: [
        taskItemsProvider.overrideWithValue(AsyncData([stale])),
        tasksProvider.overrideWith((ref) async => [freshService]),
      ],
    );
    addTearDown(container.dispose);
    // Model an already-refreshed list: taskByIdProvider uses the loaded value
    // without waiting on a network future when a task is already available.
    await container.read(tasksProvider.future);

    final resolved = await container.read(taskByIdProvider('702').future);

    expect(resolved, isNotNull);
    expect(resolved!.source?.issueTypeLabel, 'issue typ');
  });

  test('ticket metadata markers are appended once and stripped for forms', () {
    final first = withTaskMeta(
      'Hitech City',
      issueType: 'Electrical Fault',
      floor: '2nd Floor',
    );
    expect(
      first,
      'Hitech City · Issue Type: Electrical Fault · Floor: 2nd Floor',
    );
    expect(
      withTaskMeta(
        first,
        issueType: 'Electrical Fault',
        floor: '2nd Floor',
      ),
      first,
    );
    expect(stripTaskMetaFromLocation(first), 'Hitech City');
    expect(taskIssueTypeFromLocation(first), 'Electrical Fault');
    expect(taskFloorFromLocation(first), '2nd Floor');
  });

  test(
      'ServiceTask recovers Issue Type and Floor from persisted location markers',
      () {
    final task = backend.ServiceTask.fromJson({
      'task': {
        'id': 35,
        'ticket_no': 'EG-00009',
        'name': 'water leakage',
        'status': 'open',
        'location': 'Hyderabad · Issue Type: Plumbing · Floor: 3rd Floor',
        'equipment': {
          'id': 131,
          'name': 'Chiller',
          'eg_serial_number': 'EG-00131',
        },
      },
    });

    expect(task.issueTypeLabel, 'Plumbing');
    expect(task.equipment?.floor, '3rd Floor');
  });
}
