import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/auth/permissions.dart';
import '../../../../shared/providers/auth_state_provider.dart';
import '../../domain/branch.dart';
import '../screens/branches_screen.dart';

/// Opens a searchable modal branch picker dialog displaying [branches] and
/// optionally allowing [UserRole.superAdmin] to create a new branch inline via
/// `+ Add Branch`.
Future<String?> showSearchableBranchPicker(
  BuildContext context,
  WidgetRef ref, {
  required List<String> branches,
  String? selectedBranch,
}) {
  final role = ref.read(currentUserRoleProvider);
  final canAdd = Permissions.canManageBranches(role);

  return showDialog<String>(
    context: context,
    builder: (ctx) => _SearchableBranchPickerDialog(
      branches: branches,
      selectedBranch: selectedBranch,
      canAddBranch: canAdd,
      onAddBranch: canAdd
          ? () async {
              final created = await showAddBranchDialog(ctx, ref);
              return created?.name;
            }
          : null,
    ),
  );
}

class _SearchableBranchPickerDialog extends StatefulWidget {
  final List<String> branches;
  final String? selectedBranch;
  final bool canAddBranch;
  final Future<String?> Function()? onAddBranch;

  const _SearchableBranchPickerDialog({
    required this.branches,
    required this.selectedBranch,
    required this.canAddBranch,
    this.onAddBranch,
  });

  @override
  State<_SearchableBranchPickerDialog> createState() =>
      _SearchableBranchPickerDialogState();
}

class _SearchableBranchPickerDialogState
    extends State<_SearchableBranchPickerDialog> {
  static const Color _green = Color(0xFF106220);

  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? widget.branches
        : widget.branches.where((b) => b.toLowerCase().contains(q)).toList();

    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: const Text(
        'Select Branch',
        style: TextStyle(
          fontFamily: 'Montserrat',
          fontWeight: FontWeight.w700,
          color: Color(0xFF14201A),
        ),
      ),
      content: SizedBox(
        width: 380,
        height: 360,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('branchPickerSearchInput'),
              controller: _searchController,
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: 'Search branch...',
                prefixIcon: const Icon(Icons.search, color: _green),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _query = '');
                        },
                      ),
                isDense: true,
                filled: true,
                fillColor: const Color(0xFFF6F9F6),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFDDE6DF)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFDDE6DF)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: _green, width: 1.4),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Text(
                        widget.branches.isEmpty
                            ? 'No active branches available'
                            : 'No matching branches found',
                        style: const TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 13.5,
                          color: Color(0xFF5A655D),
                        ),
                      ),
                    )
                  : ListView.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const Divider(
                        height: 1,
                        color: Color(0xFFEDF2EE),
                      ),
                      itemBuilder: (_, i) {
                        final branch = filtered[i];
                        final isSelected = widget.selectedBranch
                                ?.trim()
                                .toLowerCase() ==
                            branch.toLowerCase();
                        return ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          leading: Icon(
                            Icons.account_tree_outlined,
                            size: 18,
                            color: isSelected
                                ? _green
                                : const Color(0xFF6B776E),
                          ),
                          title: Text(
                            branch,
                            style: TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: 14,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: isSelected
                                  ? _green
                                  : const Color(0xFF14201A),
                            ),
                          ),
                          trailing: isSelected
                              ? const Icon(
                                  Icons.check_circle,
                                  color: _green,
                                  size: 18,
                                )
                              : null,
                          onTap: () => Navigator.of(context).pop(branch),
                        );
                      },
                    ),
            ),
            if (widget.canAddBranch && widget.onAddBranch != null) ...[
              const Divider(height: 16, color: Color(0xFFE4ECE5)),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('inlineAddBranchButton'),
                  onPressed: () async {
                    final createdName = await widget.onAddBranch!.call();
                    if (createdName != null && context.mounted) {
                      Navigator.of(context).pop(createdName);
                    }
                  },
                  style: TextButton.styleFrom(foregroundColor: _green),
                  icon: const Icon(Icons.add_circle_outline, size: 18),
                  label: const Text(
                    '+ Add Branch',
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

/// Returns a sorted, deduplicated list of branch names merging [managedBranches]
/// and any [itemBranches] present on existing companies/equipment.
List<String> collectBranchFilterOptions({
  Iterable<Branch> managedBranches = const [],
  Iterable<String> itemBranches = const [],
}) {
  final byLower = <String, String>{};
  for (final b in managedBranches) {
    final clean = b.name.trim();
    if (clean.isEmpty) continue;
    byLower.putIfAbsent(clean.toLowerCase(), () => clean);
  }
  for (final raw in itemBranches) {
    final clean = raw.trim();
    if (clean.isEmpty) continue;
    byLower.putIfAbsent(clean.toLowerCase(), () => clean);
  }
  final result = byLower.values.toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return result;
}

/// Compact horizontal branch filter pill strip used on mobile lists.
class BranchFilterStrip extends StatelessWidget {
  final List<String> branches;
  final String? selectedBranch;
  final ValueChanged<String?> onSelected;
  final EdgeInsetsGeometry padding;

  const BranchFilterStrip({
    super.key,
    required this.branches,
    required this.selectedBranch,
    required this.onSelected,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
  });

  static const Color _green = Color(0xFF106220);

  @override
  Widget build(BuildContext context) {
    if (branches.isEmpty) return const SizedBox.shrink();
    final items = <String?>[null, ...branches];
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: padding,
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final branch = items[i];
          final isAll = branch == null;
          final isSelected = isAll
              ? selectedBranch == null
              : selectedBranch?.trim().toLowerCase() == branch.toLowerCase();
          return GestureDetector(
            key: Key('branchFilterChip-${branch ?? 'All'}'),
            onTap: () {
              if (isAll) {
                onSelected(null);
              } else {
                onSelected(isSelected ? null : branch);
              }
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: isSelected ? _green : const Color(0xFFF3F7F4),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: isSelected ? _green : const Color(0xFFDCE6DF),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.account_tree_outlined,
                    size: 14,
                    color: isSelected ? Colors.white : _green,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    isAll ? 'All Branches' : branch,
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: isSelected
                          ? Colors.white
                          : const Color(0xFF1F2A22),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Compact dropdown branch filter control used in web toolbars.
class WebBranchFilterDropdown extends StatelessWidget {
  final List<String> branches;
  final String? selectedBranch;
  final ValueChanged<String?> onChanged;

  const WebBranchFilterDropdown({
    super.key,
    required this.branches,
    required this.selectedBranch,
    required this.onChanged,
  });

  static const Color _green = Color(0xFF106220);

  @override
  Widget build(BuildContext context) {
    final normalizedSelected = selectedBranch == null
        ? null
        : branches.firstWhere(
            (b) => b.toLowerCase() == selectedBranch!.trim().toLowerCase(),
            orElse: () => selectedBranch!,
          );
    final options = <String>[
      ...branches,
      if (normalizedSelected != null &&
          !branches.any(
            (b) => b.toLowerCase() == normalizedSelected.toLowerCase(),
          ))
        normalizedSelected,
    ];

    return Container(
      height: 48,
      width: 210,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8E3)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String?>(
          key: const Key('branchFilterDropdown'),
          isExpanded: true,
          value: normalizedSelected,
          hint: const Row(
            children: [
              Icon(Icons.account_tree_outlined, size: 16, color: _green),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  'All Branches',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1F2A22),
                  ),
                ),
              ),
            ],
          ),
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            color: Color(0xFF4B5B50),
          ),
          dropdownColor: Colors.white,
          borderRadius: BorderRadius.circular(12),
          items: [
            const DropdownMenuItem<String?>(
              value: null,
              child: Text(
                'All Branches',
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            for (final b in options)
              DropdownMenuItem<String?>(
                value: b,
                child: Text(
                  b,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
          ],
          onChanged: onChanged,
        ),
      ),
    );
  }
}
