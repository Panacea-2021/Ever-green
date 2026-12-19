import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/auth/permissions.dart';
import '../../../../core/router/routes.dart';
import '../../../../shared/providers/auth_state_provider.dart';
import '../../../../shared/widgets/app_drawer.dart';
import '../../../../web/theme/web_tokens.dart';
import '../../../../web/widgets/web_filter_tiles.dart';
import '../../../../web/widgets/web_header_actions.dart';
import '../../../../web/widgets/web_search_bar.dart';
import '../../../../web/widgets/web_table.dart';
import '../../data/branch_provider.dart';
import '../../domain/branch.dart';

enum _BranchStatusFilter {
  all('All'),
  active('Active'),
  inactive('Inactive');

  const _BranchStatusFilter(this.label);
  final String label;

  bool matches(Branch b) => switch (this) {
        _BranchStatusFilter.all => true,
        _BranchStatusFilter.active => b.isActive,
        _BranchStatusFilter.inactive => !b.isActive,
      };
}

/// Super Admin master Branches management screen (website & mobile).
///
/// Allows creating, renaming, searching, and activating/deactivating branches
/// used dynamically across Create/Edit Company and filter bars.
class BranchesScreen extends ConsumerStatefulWidget {
  final bool? isWebOverride;

  const BranchesScreen({super.key, this.isWebOverride});

  @override
  ConsumerState<BranchesScreen> createState() => _BranchesScreenState();
}

class _BranchesScreenState extends ConsumerState<BranchesScreen>
    with WebHeaderActionsMixin {
  static const Color _green = Color(0xFF106220);

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _filterScrollController = ScrollController();

  String _searchQuery = '';
  _BranchStatusFilter _filter = _BranchStatusFilter.all;
  int? _togglingBranchId;

  bool get _isWeb => widget.isWebOverride ?? kIsWeb;

  @override
  void dispose() {
    _searchController.dispose();
    _filterScrollController.dispose();
    super.dispose();
  }

  List<Branch> _searched(List<Branch> branches) {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return branches;
    return branches.where((b) => b.name.toLowerCase().contains(q)).toList();
  }

  List<Branch> _visible(List<Branch> branches) =>
      _searched(branches).where(_filter.matches).toList();

  void _invalidateBranches() {
    ref.invalidate(branchesProvider);
    ref.invalidate(activeBranchesProvider);
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? const Color(0xFFD32F2F) : _green,
        ),
      );
  }

  Future<void> _openBranchDialog({Branch? editing}) async {
    final existing = ref.read(branchesProvider).valueOrNull ?? const <Branch>[];
    final repo = ref.read(branchRepositoryProvider);

    final saved = await showDialog<Branch>(
      context: context,
      builder: (ctx) => _BranchFormDialog(
        editing: editing,
        existingBranches: existing,
        onSubmit: (name) {
          if (editing == null) {
            return repo.createBranch(name);
          }
          return repo.updateBranch(editing.id, name: name);
        },
      ),
    );

    if (saved == null || !mounted) return;
    _invalidateBranches();
    _showSnack(
      editing == null
          ? 'Branch "${saved.name}" created'
          : 'Branch updated to "${saved.name}"',
    );
  }

  Future<void> _toggleBranchActive(Branch branch) async {
    if (_togglingBranchId != null) return;
    final nextActive = !branch.isActive;
    setState(() => _togglingBranchId = branch.id);
    try {
      await ref
          .read(branchRepositoryProvider)
          .setBranchActive(branch.id, isActive: nextActive);
      _invalidateBranches();
      _showSnack(
        nextActive
            ? 'Branch "${branch.name}" marked Active'
            : 'Branch "${branch.name}" marked Inactive',
      );
    } catch (e) {
      _showSnack(e.toString(), isError: true);
    } finally {
      if (mounted) {
        setState(() => _togglingBranchId = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(currentUserRoleProvider);
    final canManage = Permissions.canManageBranches(role);

    if (_isWeb) {
      if (canManage) {
        setHeaderActions([
          WebHeaderAction(
            label: 'Add Branch',
            icon: Icons.add,
            isPrimary: true,
            onPressed: () => _openBranchDialog(),
          ),
        ]);
      } else {
        setHeaderActions(const []);
      }
    }

    if (!canManage) {
      return Scaffold(
        backgroundColor: _isWeb ? WebTokens.cream : Colors.white,
        appBar: _isWeb
            ? null
            : AppBar(
                title: const Text('Branches'),
                backgroundColor: _green,
                foregroundColor: Colors.white,
              ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline, size: 48, color: Color(0xFF8A8A8A)),
                SizedBox(height: 12),
                Text(
                  'Access Denied',
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1A1A1A),
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  'Only Super Admin can manage master branches.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 14,
                    color: Color(0xFF5A655D),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final branchesAsync = ref.watch(branchesProvider);
    return _isWeb
        ? _buildWeb(context, branchesAsync)
        : _buildMobile(context, branchesAsync);
  }

  Widget _buildWeb(
    BuildContext context,
    AsyncValue<List<Branch>> branchesAsync,
  ) {
    final all = branchesAsync.valueOrNull ?? const <Branch>[];
    final searched = _searched(all);
    final counts = {
      for (final f in _BranchStatusFilter.values)
        f: searched.where(f.matches).length,
    };

    return Scaffold(
      backgroundColor: WebTokens.cream,
      body: RefreshIndicator(
        color: _green,
        onRefresh: () => ref.refresh(branchesProvider.future),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(28, 26, 28, 36),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: WebSearchBar(
                          controller: _searchController,
                          query: _searchQuery,
                          hintText: 'Search branches...',
                          onChanged: (v) => setState(() => _searchQuery = v),
                          onClear: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      FilledButton.icon(
                        key: const Key('addBranchWebButton'),
                        onPressed: () => _openBranchDialog(),
                        style: FilledButton.styleFrom(
                          backgroundColor: _green,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 16,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text(
                          'Add Branch',
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  WebFilterTiles(
                    unselectedColor: const Color(0xFFE8F5E9),
                    selectedColor: _green,
                    compact: true,
                    minTileWidth: 140,
                    scrollController: _filterScrollController,
                    options: [
                      for (final f in _BranchStatusFilter.values)
                        WebFilterOption(
                          label: f.label,
                          icon: switch (f) {
                            _BranchStatusFilter.all =>
                              Icons.account_tree_outlined,
                            _BranchStatusFilter.active =>
                              Icons.check_circle_outline,
                            _BranchStatusFilter.inactive => Icons.block_outlined,
                          },
                          color: switch (f) {
                            _BranchStatusFilter.all => _green,
                            _BranchStatusFilter.active =>
                              const Color(0xFF1B7A2B),
                            _BranchStatusFilter.inactive =>
                              const Color(0xFF8A8A8A),
                          },
                          count: branchesAsync.hasValue ? counts[f] : null,
                          selected: _filter == f,
                          onTap: () => setState(() => _filter = f),
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  branchesAsync.when(
                    skipLoadingOnRefresh: true,
                    loading: () => const SizedBox(
                      height: 260,
                      child: Center(
                        child: CircularProgressIndicator(color: _green),
                      ),
                    ),
                    error: (e, _) => _errorState(e.toString()),
                    data: (branches) {
                      final visible = _visible(branches);
                      if (visible.isEmpty) {
                        return _emptyState(
                          branches.isEmpty
                              ? 'No branches yet. Add your first branch.'
                              : 'No matching branches found.',
                        );
                      }
                      return Container(
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: WebTokens.line),
                          boxShadow: WebTokens.softShadow,
                        ),
                        child: WebTable(
                          columns: const [
                            WebColumn('Branch Name', flex: 5),
                            WebColumn('Status', flex: 2),
                            WebColumn('Actions', flex: 3),
                          ],
                          rows: [
                            for (final b in visible)
                              [
                                Row(
                                  children: [
                                    Container(
                                      width: 34,
                                      height: 34,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFE8F5E9),
                                        borderRadius: BorderRadius.circular(9),
                                      ),
                                      child: const Icon(
                                        Icons.account_tree_outlined,
                                        color: _green,
                                        size: 18,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        b.name,
                                        style: const TextStyle(
                                          fontFamily: 'Montserrat',
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF14201A),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                WebCellPill(
                                  b.isActive ? 'Active' : 'Inactive',
                                  b.isActive
                                      ? const Color(0xFF125420)
                                      : const Color(0xFFC62828),
                                ),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    OutlinedButton.icon(
                                      key: Key('editBranch-${b.id}'),
                                      onPressed: () =>
                                          _openBranchDialog(editing: b),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: _green,
                                        side: const BorderSide(
                                          color: Color(0xFFBFD4C4),
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 6,
                                        ),
                                      ),
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        size: 16,
                                      ),
                                      label: const Text('Edit'),
                                    ),
                                    OutlinedButton.icon(
                                      key: Key('toggleBranch-${b.id}'),
                                      onPressed: _togglingBranchId == b.id
                                          ? null
                                          : () => _toggleBranchActive(b),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: b.isActive
                                            ? const Color(0xFFC62828)
                                            : _green,
                                        side: BorderSide(
                                          color: b.isActive
                                              ? const Color(0xFFF0C4C4)
                                              : const Color(0xFFBFD4C4),
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 6,
                                        ),
                                      ),
                                      icon: Icon(
                                        b.isActive
                                            ? Icons.block_outlined
                                            : Icons.check_circle_outline,
                                        size: 16,
                                      ),
                                      label: Text(
                                        b.isActive
                                            ? 'Mark Inactive'
                                            : 'Mark Active',
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMobile(
    BuildContext context,
    AsyncValue<List<Branch>> branchesAsync,
  ) {
    final all = branchesAsync.valueOrNull ?? const <Branch>[];
    final searched = _searched(all);
    final counts = {
      for (final f in _BranchStatusFilter.values)
        f: searched.where(f.matches).length,
    };

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
          _scaffoldKey.currentState?.closeDrawer();
          return;
        }
        if (context.canPop()) {
          context.pop();
        } else {
          context.go(Routes.home);
        }
      },
      child: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: Scaffold(
          key: _scaffoldKey,
          backgroundColor: Colors.white,
          drawer: const AppDrawer(),
          floatingActionButton: FloatingActionButton.extended(
            key: const Key('addBranchMobileButton'),
            onPressed: () => _openBranchDialog(),
            backgroundColor: _green,
            foregroundColor: Colors.white,
            icon: const Icon(Icons.add),
            label: const Text('Add Branch'),
          ),
          body: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 16, 4),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.menu, color: Colors.black87),
                        onPressed: () => _scaffoldKey.currentState?.openDrawer(),
                      ),
                      const Expanded(
                        child: Text(
                          'Branches',
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1A1A1A),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: TextField(
                    controller: _searchController,
                    onChanged: (v) => setState(() => _searchQuery = v),
                    decoration: InputDecoration(
                      hintText: 'Search branches...',
                      prefixIcon: const Icon(Icons.search, color: _green),
                      suffixIcon: _searchQuery.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                            ),
                      filled: true,
                      fillColor: const Color(0xFFF6F9F6),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: Color(0xFFE0EAE2)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: Color(0xFFE0EAE2)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: _green, width: 1.5),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  height: 38,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: _BranchStatusFilter.values.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, i) {
                      final f = _BranchStatusFilter.values[i];
                      final selected = _filter == f;
                      final count = counts[f] ?? 0;
                      return ChoiceChip(
                        label: Text(
                          branchesAsync.hasValue
                              ? '${f.label} ($count)'
                              : f.label,
                        ),
                        selected: selected,
                        selectedColor: _green,
                        backgroundColor: const Color(0xFFF3F7F4),
                        labelStyle: TextStyle(
                          fontFamily: 'Montserrat',
                          fontWeight: FontWeight.w600,
                          color: selected ? Colors.white : const Color(0xFF1A1A1A),
                        ),
                        onSelected: (_) => setState(() => _filter = f),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: branchesAsync.when(
                    skipLoadingOnRefresh: true,
                    loading: () => const Center(
                      child: CircularProgressIndicator(color: _green),
                    ),
                    error: (e, _) => _errorState(e.toString()),
                    data: (branches) {
                      final visible = _visible(branches);
                      if (visible.isEmpty) {
                        return _emptyState(
                          branches.isEmpty
                              ? 'No branches yet. Tap Add Branch to create one.'
                              : 'No matching branches found.',
                        );
                      }
                      return RefreshIndicator(
                        color: _green,
                        onRefresh: () => ref.refresh(branchesProvider.future),
                        child: ListView.separated(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 92),
                          itemCount: visible.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (_, i) => _mobileCard(visible[i]),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _mobileCard(Branch branch) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE0EAE2)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: const Color(0xFFE8F5E9),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.account_tree_outlined,
              color: _green,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  branch.name,
                  style: const TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF14201A),
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: branch.isActive
                        ? const Color(0xFFE8F5E9)
                        : const Color(0xFFFDECEC),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    branch.isActive ? 'Active' : 'Inactive',
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: branch.isActive
                          ? _green
                          : const Color(0xFFC62828),
                    ),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            key: Key('editBranch-${branch.id}'),
            tooltip: 'Edit ${branch.name}',
            onPressed: () => _openBranchDialog(editing: branch),
            icon: const Icon(Icons.edit_outlined, color: _green),
          ),
          Switch(
            key: Key('toggleBranch-${branch.id}'),
            value: branch.isActive,
            activeTrackColor: _green,
            onChanged: _togglingBranchId == branch.id
                ? null
                : (_) => _toggleBranchActive(branch),
          ),
        ],
      ),
    );
  }

  Widget _emptyState(String message) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.account_tree_outlined,
            size: 44,
            color: Color(0xFF9EB3A3),
          ),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: Color(0xFF5A655D),
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorState(String error) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Could not load branches: $error',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFFC62828)),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: _invalidateBranches,
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

class _BranchFormDialog extends StatefulWidget {
  final Branch? editing;
  final List<Branch> existingBranches;
  final Future<Branch> Function(String name) onSubmit;

  const _BranchFormDialog({
    required this.editing,
    required this.existingBranches,
    required this.onSubmit,
  });

  @override
  State<_BranchFormDialog> createState() => _BranchFormDialogState();
}

class _BranchFormDialogState extends State<_BranchFormDialog> {
  static const Color _green = Color(0xFF106220);

  late final TextEditingController _controller = TextEditingController(
    text: widget.editing?.name ?? '',
  );
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final raw = _controller.text;
    String clean;
    try {
      clean = BranchRepository.validateBranchName(raw);
    } catch (e) {
      setState(() => _error = e.toString());
      return;
    }

    final dup = widget.existingBranches.any(
      (b) =>
          b.id != widget.editing?.id &&
          b.name.toLowerCase() == clean.toLowerCase(),
    );
    if (dup) {
      setState(() => _error = 'Branch name already exists');
      return;
    }

    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      final result = await widget.onSubmit(clean);
      if (mounted) Navigator.of(context).pop(result);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.editing != null;
    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Text(
        isEdit ? 'Edit Branch' : 'Add Branch',
        style: const TextStyle(
          fontFamily: 'Montserrat',
          fontWeight: FontWeight.w700,
          color: Color(0xFF14201A),
        ),
      ),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('branchNameInput'),
              controller: _controller,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              onSubmitted: (_) => _saving ? null : _submit(),
              decoration: InputDecoration(
                labelText: 'Branch Name *',
                hintText: 'e.g. Hyderabad',
                errorText: _error,
                prefixIcon: const Icon(
                  Icons.account_tree_outlined,
                  color: _green,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: _green, width: 1.6),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('saveBranchDialogButton'),
          onPressed: _saving ? null : _submit,
          style: FilledButton.styleFrom(
            backgroundColor: _green,
            foregroundColor: Colors.white,
          ),
          child: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(isEdit ? 'Update' : 'Create'),
        ),
      ],
    );
  }
}

/// Reusable dialog to create a branch inline from pickers (Super Admin only).
Future<Branch?> showAddBranchDialog(BuildContext context, WidgetRef ref) async {
  final existing = ref.read(branchesProvider).valueOrNull ?? const <Branch>[];
  final repo = ref.read(branchRepositoryProvider);
  final created = await showDialog<Branch>(
    context: context,
    builder: (ctx) => _BranchFormDialog(
      editing: null,
      existingBranches: existing,
      onSubmit: repo.createBranch,
    ),
  );
  if (created != null) {
    ref.invalidate(branchesProvider);
    ref.invalidate(activeBranchesProvider);
  }
  return created;
}
