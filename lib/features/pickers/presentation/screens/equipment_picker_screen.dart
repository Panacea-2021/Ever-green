import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/data/evergreen_repository.dart';
import '../../../../core/models/backend_models.dart';
import '../../../../features/tasks/data/task_provider.dart';
import '../../../../features/tasks/domain/models/task_item.dart';
import '../widgets/picker_scaffold.dart';
import '../../../../core/utils/fuzzy_search.dart';

/// Whether [e] matches [query] (typo-tolerant, see [fuzzyMatches]) by
/// name, make, model, serial number, EG serial number, type or location.
bool equipmentMatches(Equipment e, String query) => fuzzyMatches(query, [
      e.name,
      e.make,
      e.model,
      e.serialNumber,
      e.egSerialNumber,
      e.type,
      e.location,
      e.serviceType?.name,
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

  /// Open / hold / in-progress / completed tickets block a new raise.
  static TaskItem? _activeFor(List<TaskItem> tasks, int equipmentId) {
    for (final t in tasks) {
      if (t.equipmentId != equipmentId) continue;
      if (t.isDeleted || t.isClosed) continue;
      return t;
    }
    return null;
  }

  Future<void> _onSelect(
    BuildContext context,
    Equipment e,
    TaskItem? active,
  ) async {
    if (active != null) {
      final ticket = active.ticketNo.isEmpty ? '#${active.id}' : active.ticketNo;
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text(
            'Active task on this equipment',
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontWeight: FontWeight.w700,
              fontSize: 18,
            ),
          ),
          content: Text(
            'Ticket $ticket (${active.status.label}) is still open on '
            '"${e.name.isEmpty ? 'Equipment #${e.id}' : e.name}". '
            'A new task can be raised only after it is closed.',
            style: const TextStyle(fontFamily: 'Montserrat', fontSize: 14),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Choose another'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Select anyway'),
            ),
          ],
        ),
      );
      if (proceed != true || !context.mounted) return;
    }
    Navigator.of(context).pop(e);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final equipments = ref.watch(equipmentsProvider(companyId)).whenData(
          (list) =>
              list.where((e) => e.isActive || e.id == selectedId).toList(),
        );
    final tasks = ref.watch(taskItemsProvider).valueOrNull ?? const <TaskItem>[];

    return PickerScaffold<Equipment>(
      title: 'Select Equipment',
      searchHint: 'Search name, make, model, serial',
      items: equipments,
      matches: equipmentMatches,
      onRetry: () {
        ref.invalidate(equipmentsProvider(companyId));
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
        final active = _activeFor(tasks, e.id);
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
            if (active != null)
              'Ticket ${active.ticketNo.isEmpty ? active.id : active.ticketNo}'
                  ' · ${active.status.label}',
          ],
          onTap: () => _onSelect(context, e, active),
        );
      },
    );
  }
}
