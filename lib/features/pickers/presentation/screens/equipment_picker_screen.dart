import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/data/evergreen_repository.dart';
import '../../../../core/models/backend_models.dart';
import '../../../../core/utils/fuzzy_search.dart';
import '../../../../features/tasks/data/task_provider.dart';
import '../../../../features/tasks/domain/models/task_item.dart';
import '../widgets/picker_scaffold.dart';

/// Whether [e] matches [query] (typo-tolerant) by the fields users type most:
/// name, make, model, serials, floor, location, type.
bool equipmentMatches(Equipment e, String query) => fuzzyMatches(query, [
      e.name,
      e.make,
      e.model,
      e.serialNumber,
      e.egSerialNumber,
      e.type,
      e.location,
      e.floor,
    ]);

/// Full-page searchable list of one company's equipment. Inactive equipment
/// is hidden unless it is the current [selectedId]. Pops with the selected
/// [Equipment]:
///
/// ```dart
/// final equipment = await EquipmentPickerScreen.open(context, companyId: 9);
/// ```
class EquipmentPickerScreen extends ConsumerWidget {
  const EquipmentPickerScreen({
    super.key,
    required this.companyId,
    this.selectedId,
  });

  final int companyId;
  final int? selectedId;

  static Future<Equipment?> open(
    BuildContext context, {
    required int companyId,
    int? selectedId,
  }) {
    return Navigator.of(context).push<Equipment>(
      MaterialPageRoute(
        builder: (_) =>
            EquipmentPickerScreen(companyId: companyId, selectedId: selectedId),
      ),
    );
  }

  /// Only open / hold / in-progress tickets block a new raise.
  /// Completed (awaiting confirm) and closed/confirmed do not.
  static TaskItem? _activeFor(Map<int, TaskItem> byEquipment, int equipmentId) =>
      byEquipment[equipmentId];

  static Map<int, TaskItem> _activeByEquipment(List<TaskItem> tasks) {
    final map = <int, TaskItem>{};
    for (final t in tasks) {
      final id = t.equipmentId;
      if (id == null || map.containsKey(id) || t.isDeleted) continue;
      final s = t.serviceStatus;
      if (s == ServiceStatus.open ||
          s == ServiceStatus.hold ||
          s == ServiceStatus.inProgress) {
        map[id] = t;
      }
    }
    return map;
  }

  Future<void> _onSelect(
    BuildContext context,
    Equipment e,
    TaskItem? active,
  ) async {
    if (active != null) {
      final ticket = active.displayTicketNo.isEmpty
          ? '#${active.id}'
          : active.displayTicketNo;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text(
            'Task already present',
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontWeight: FontWeight.w700,
              fontSize: 18,
            ),
          ),
          content: Text(
            'A task is already present on this equipment '
            '(Ticket $ticket — ${active.status.label}). '
            'Finish or close it before raising another.',
            style: const TextStyle(fontFamily: 'Montserrat', fontSize: 14),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }
    Navigator.of(context).pop(e);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final equipments = ref.watch(equipmentsProvider(companyId)).whenData(
          (list) =>
              list.where((e) => e.isActive || e.id == selectedId).toList(),
        );
    // Use already-cached tasks only — do not watch/trigger a full getAllTasks
    // just to render picker badges. Create Task still verifies via
    // activeTaskForEquipmentProvider after selection.
    final activeByEquipment = _activeByEquipment(
      ref.read(taskItemsProvider).valueOrNull ?? const <TaskItem>[],
    );

    return PickerScaffold<Equipment>(
      title: 'Select Equipment',
      searchHint: 'Search name, make, model, serial, floor',
      items: equipments,
      matches: equipmentMatches,
      onRetry: () {
        ref.invalidate(equipmentsProvider);
        ref.invalidate(tasksProvider);
      },
      emptyText: 'No equipment for this company',
      itemBuilder: (context, e) {
        final makeModel = [e.make ?? '', e.model ?? '']
            .where((s) => s.isNotEmpty)
            .join(' · ');
        final serials = [
          if (e.egSerialNumber.isNotEmpty) 'EG ${e.egSerialNumber}',
          if ((e.serialNumber ?? '').isNotEmpty) 'S.No ${e.serialNumber}',
        ].join('  •  ');
        final active = _activeFor(activeByEquipment, e.id);
        final tag = !e.isActive
            ? 'Inactive'
            : active != null
                ? 'Active ticket'
                : e.serviceType?.name;
        return PickerCard(
          icon: Icons.handyman_outlined,
          imageUrl: mediaUrl(e.imageUrl),
          title: e.name.isEmpty ? 'Equipment #${e.id}' : e.name,
          tag: tag,
          selected: e.id == selectedId,
          lines: [
            makeModel,
            serials,
            if ((e.floor ?? '').isNotEmpty) 'Floor ${e.floor}',
            if (active != null)
              'Ticket ${active.displayTicketNo.isEmpty ? active.id : active.displayTicketNo}'
                  ' · ${active.status.label}',
          ],
          onTap: () => _onSelect(context, e, active),
        );
      },
    );
  }
}
