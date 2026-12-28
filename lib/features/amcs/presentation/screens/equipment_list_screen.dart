import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../l10n/app_localizations.dart';

import '../../../../core/data/evergreen_repository.dart';
import '../../../../core/models/backend_models.dart';
import '../../../../core/router/routes.dart';
import '../../../../shared/providers/auth_state_provider.dart';
import '../../../auth/domain/models/user_model.dart';
import '../../../branches/data/branch_provider.dart';
import '../../../branches/domain/branch.dart';
import '../../../branches/presentation/widgets/branch_picker.dart';

/// Standalone Equipment List for Company Manager: aggregates equipment across
/// all companies assigned to the logged-in user. Backend scopes the result.
class EquipmentListScreen extends ConsumerStatefulWidget {
  const EquipmentListScreen({super.key});

  @override
  ConsumerState<EquipmentListScreen> createState() =>
      _EquipmentListScreenState();
}

class _EquipmentListScreenState extends ConsumerState<EquipmentListScreen> {
  static const _green = Color(0xFF106220);
  static const _webLine = Color(0xFFE2E8E3);

  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  String? _branchFilter;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<Equipment> _filtered(List<Equipment> items) {
    final q = _query.trim().toLowerCase();
    final bf = _branchFilter?.trim().toLowerCase();
    return items.where((e) {
      final company = e.company?.name ?? '';
      final branch = e.company?.branchName ?? '';
      if (bf != null && bf.isNotEmpty && branch.trim().toLowerCase() != bf) {
        return false;
      }
      if (q.isEmpty) return true;
      return e.name.toLowerCase().contains(q) ||
          (e.serialNumber ?? '').toLowerCase().contains(q) ||
          e.egSerialNumber.toLowerCase().contains(q) ||
          (e.location ?? '').toLowerCase().contains(q) ||
          company.toLowerCase().contains(q) ||
          branch.toLowerCase().contains(q) ||
          (e.make ?? '').toLowerCase().contains(q) ||
          (e.model ?? '').toLowerCase().contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(equipmentsProvider(null));
    final managedBranches =
        ref.watch(branchesProvider).valueOrNull ?? const <Branch>[];
    final branchOptions = collectBranchFilterOptions(
      managedBranches: managedBranches,
      itemBranches: (async.valueOrNull ?? const <Equipment>[])
          .map((e) => e.company?.branchName ?? ''),
    );
    // On web the module frame already shows "Equipment List" in the top bar,
    // so skip the in-page green AppBar + outer card wrapper.
    return Scaffold(
      backgroundColor: kIsWeb ? const Color(0xFFF7F9F6) : Colors.white,
      appBar: kIsWeb
          ? null
          : AppBar(
              title: Text(
                AppLocalizations.of(context)?.equipmentListTitle ??
                    'Equipment List',
              ),
              backgroundColor: _green,
              foregroundColor: Colors.white,
              elevation: 0,
            ),
      body: Column(
        children: [
          if (kIsWeb) ...[
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                children: [
                  Expanded(child: _webSearchField()),
                  if (branchOptions.isNotEmpty) ...[
                    const SizedBox(width: 12),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 220),
                      child: WebBranchFilterDropdown(
                        branches: branchOptions,
                        selectedBranch: _branchFilter,
                        onChanged: (v) => setState(() => _branchFilter = v),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
          ] else ...[
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                controller: _searchController,
                decoration: const InputDecoration(
                  hintText: 'Search equipment',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            if (branchOptions.isNotEmpty) ...[
              BranchFilterStrip(
                branches: branchOptions,
                selectedBranch: _branchFilter,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                onSelected: (v) => setState(() => _branchFilter = v),
              ),
              const SizedBox(height: 8),
            ],
          ],
          Expanded(
            child: async.when(
              loading: () => const Center(
                child: CircularProgressIndicator(color: _green),
              ),
              error: (e, _) => Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Could not load equipment: $e'),
                    ElevatedButton(
                      onPressed: () =>
                          ref.invalidate(equipmentsProvider(null)),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
              data: (items) {
                final visible = _filtered(items);
                if (visible.isEmpty) {
                  return Center(
                    child: Text(
                      AppLocalizations.of(context)?.noEquipmentFound ??
                          'No equipment found.',
                    ),
                  );
                }
                if (kIsWeb) {
                  return RefreshIndicator(
                    onRefresh: () =>
                        ref.refresh(equipmentsProvider(null).future),
                    child: GridView.builder(
                      padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        crossAxisSpacing: 14,
                        mainAxisSpacing: 14,
                        mainAxisExtent: 210,
                      ),
                      itemCount: visible.length,
                      itemBuilder: (context, index) =>
                          _webCard(visible[index]),
                    ),
                  );
                }
                return RefreshIndicator(
                  color: _green,
                  onRefresh: () =>
                      ref.refresh(equipmentsProvider(null).future),
                  child: ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
                    itemCount: visible.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) =>
                        _mobileCard(visible[index]),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _mobileCard(Equipment e) {
    final company = (e.company?.name ?? '').trim();
    final serial = (e.serialNumber ?? '').trim().isNotEmpty
        ? e.serialNumber!.trim()
        : e.egSerialNumber.trim();
    final displayName = e.name.trim().isNotEmpty
        ? e.name.trim()
        : (serial.isNotEmpty ? serial : 'Equipment #${e.id}');
    final location = (e.location ?? '').trim();
    final makeModel = [
      if ((e.make ?? '').trim().isNotEmpty) e.make!.trim(),
      if ((e.model ?? '').trim().isNotEmpty) e.model!.trim(),
    ].join(' • ');
    final imageUrl = (e.imageUrl ?? '').trim();

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _openEquipmentDetails(e),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8E3)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  width: 48,
                  height: 48,
                  color: const Color(0xFFE8F5E9),
                  child: imageUrl.isNotEmpty
                      ? Image.network(
                          imageUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const Icon(
                            Icons.precision_manufacturing,
                            color: _green,
                          ),
                        )
                      : const Icon(
                          Icons.precision_manufacturing,
                          color: _green,
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                        color: Color(0xFF1A1A1A),
                      ),
                    ),
                    if (company.isNotEmpty || serial.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        [
                          if (company.isNotEmpty) company,
                          if (serial.isNotEmpty) serial,
                        ].join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xFF555555),
                        ),
                      ),
                    ],
                    if (makeModel.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        makeModel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF6B6B6B),
                        ),
                      ),
                    ],
                    if (location.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Icon(
                            Icons.location_on_outlined,
                            size: 14,
                            color: Color(0xFF6B6B6B),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              location,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF6B6B6B),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 4),
              const Icon(
                Icons.chevron_right,
                color: Color(0xFF8A8A8A),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _webSearchField() {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _webLine),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: TextField(
          controller: _searchController,
          onChanged: (v) => setState(() => _query = v),
          style: const TextStyle(fontFamily: 'Montserrat', fontSize: 15),
          decoration: InputDecoration(
            hintText: AppLocalizations.of(context)?.searchEquipment ??
                'Search by name, serial number, location...',
            hintStyle: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 15,
              color: Color(0xFF9B9B9B),
            ),
            prefixIcon: const Padding(
              padding: EdgeInsets.only(left: 16, right: 12),
              child: Icon(Icons.search, color: Color(0xFF6B6B6B), size: 22),
            ),
            prefixIconConstraints: const BoxConstraints(minWidth: 50),
            border: InputBorder.none,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          ),
        ),
      ),
    );
  }

  void _openEquipmentDetails(Equipment e) {
    final companyName = e.company?.displayName ?? e.company?.name;
    context.push(
      '${Routes.equipmentDetails}/${e.id}',
      extra: {
        'equipmentName': e.name,
        'location': e.location,
        'imageUrl': e.imageUrl,
        'make': e.make,
        'model': e.model,
        'serialNumber': e.serialNumber,
        'companyId': (e.companyId ?? e.company?.id)?.toString(),
        'companyName': companyName,
      },
    );
  }

  Widget _webCard(Equipment e) {
    final isCompanyManager =
        ref.watch(currentUserRoleProvider) == UserRole.clientAdmin;
    final company = e.company?.name ?? '';
    final branch = e.company?.branchName ?? '';
    final serial = (e.serialNumber ?? '').isNotEmpty
        ? e.serialNumber!
        : e.egSerialNumber;
    final displayName = e.name.trim().isNotEmpty
        ? e.name
        : (serial.isNotEmpty ? serial : 'Equipment #${e.id}');
    final card = Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _webLine),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: _green.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.precision_manufacturing,
              color: _green,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  displayName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF14201A),
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE8F5E9),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'ID: ${e.id}',
                        style: const TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF106220),
                        ),
                      ),
                    ),
                    if (e.status != EquipmentCondition.operational)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFDECEA),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          e.status.label,
                          style: const TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFD32F2F),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                if ((e.make ?? '').isNotEmpty || (e.model ?? '').isNotEmpty)
                  _detailLine(
                    'Model / Mfr',
                    [
                      if ((e.make ?? '').isNotEmpty) e.make!,
                      if ((e.model ?? '').isNotEmpty) e.model!,
                    ].join(' - '),
                  ),
                _detailLine(
                  'Serial No.',
                  serial.isEmpty ? '—' : serial,
                ),
                if (company.isNotEmpty) _detailLine('Company', company),
                if (branch.isNotEmpty) _detailLine('Branch', branch),
                if ((e.type ?? '').isNotEmpty) _detailLine('Type', e.type!),
              ],
            ),
          ),
        ],
      ),
    );
    if (isCompanyManager) {
      return MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onDoubleTap: () => _openEquipmentDetails(e),
          child: SelectionArea(child: card),
        ),
      );
    }
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _openEquipmentDetails(e),
        borderRadius: BorderRadius.circular(16),
        child: card,
      ),
    );
  }

  Widget _detailLine(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 88,
            child: Text(
              label,
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF6B6B6B),
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              softWrap: true,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: Color(0xFF14201A),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
