import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth/permissions.dart';
import '../../core/data/evergreen_repository.dart';
import '../../core/models/backend_models.dart' show Company, ServiceTask;
import '../../core/router/routes.dart';
import '../../features/auth/domain/models/user_model.dart';
import '../../features/branches/data/branch_provider.dart';
import '../../features/profile/data/my_companies_provider.dart';
import '../../features/tasks/data/task_board_snapshot.dart';
import '../../features/tasks/data/task_provider.dart';
import '../../features/tasks/domain/models/task_item.dart';
import '../../features/tasks/presentation/screens/task_board_screen.dart'
    show TaskBoardScope;
import '../../features/tasks/presentation/widgets/task_action_handler.dart';
import '../../features/tasks/presentation/widgets/task_workflow.dart';
import '../../shared/providers/auth_state_provider.dart';
import '../theme/web_tokens.dart';
import '../widgets/web_filter_tiles.dart';
import '../widgets/web_header_actions.dart';
import '../widgets/web_search_bar.dart';
import '../widgets/web_table.dart';

/// Web layout of the Task Board: same scoping, filters, sorting, texts and
/// actions as the mobile board, laid out as a desktop toolbar + card grid.
class WebTaskBoardScreen extends ConsumerStatefulWidget {
  const WebTaskBoardScreen({
    super.key,
    this.initialStatus,
    this.scope,
    this.titleOverride,
  });

  final TaskStatus? initialStatus;
  final String? titleOverride;

  /// Optional personal scope (Super Admin "My Tasks" / "My Service Tasks"
  /// modules). Null keeps the default role-based board.
  final TaskBoardScope? scope;

  @override
  ConsumerState<WebTaskBoardScreen> createState() => _WebTaskBoardScreenState();
}

/// Extended filter options for the Task Board that split "Closed" into
/// "Completed" (work done, awaiting confirmation) and "Confirmed" (fully closed).
enum _BoardFilter {
  all,
  open,
  hold,
  inProgress,
  completed, // Work done, awaiting confirmation (serviceStatus = completed)
  confirmed, // Fully closed and confirmed (serviceStatus = closed, approval = confirmed)
  deleted,
}

class _WebTaskBoardScreenState extends ConsumerState<WebTaskBoardScreen>
    with WebHeaderActionsMixin {
  static const Color _green = Color(0xFF106220);
  static const Color _red = Color(0xFFD32F2F);
  static const Color _orange = Color(0xFFE08600);
  static const Color _blue = Color(0xFF1565C0);

  late _BoardFilter _filter = _initialFilter();
  final ScrollController _filterScrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  /// Inclusive created-at filter (day / month / year via calendar).
  DateTimeRange? _dateRange;

  /// My Tasks pagination. Defaults to 10 tasks per page.
  static const List<int> _pageSizeOptions = [10, 20, 50];
  int _pageSize = 10;
  int _page = 1;

  _BoardFilter _initialFilter() {
    if (widget.initialStatus == null) return _BoardFilter.all;
    switch (widget.initialStatus!) {
      case TaskStatus.open:
        return _BoardFilter.open;
      case TaskStatus.hold:
        return _BoardFilter.hold;
      case TaskStatus.inProgress:
        return _BoardFilter.inProgress;
      case TaskStatus.closed:
        return _BoardFilter.confirmed;
    }
  }

  @override
  void dispose() {
    _filterScrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  TaskActionHandler get _handler => TaskActionHandler(context, ref);

  /// Count tasks matching a filter.
  int _countFor(_BoardFilter filter, List<TaskItem> scoped) {
    switch (filter) {
      case _BoardFilter.all:
        return scoped.length;
      case _BoardFilter.open:
        return scoped.where((t) => t.status == TaskStatus.open).length;
      case _BoardFilter.hold:
        return scoped.where((t) => t.status == TaskStatus.hold).length;
      case _BoardFilter.inProgress:
        return scoped.where((t) => t.status == TaskStatus.inProgress).length;
      case _BoardFilter.completed:
        // Work completed but awaiting confirmation (serviceStatus = completed)
        return scoped.where((t) => t.isCompleted).length;
      case _BoardFilter.confirmed:
        // Fully closed and confirmed (serviceStatus = closed)
        return scoped
            .where(
              (t) => t.serviceStatus == ServiceStatus.closed,
            )
            .length;
      case _BoardFilter.deleted:
        return 0; // Deleted count is passed separately
    }
  }

  /// Case-insensitive partial match on task name or company name.
  bool _taskMatchesSearch(TaskItem t, String query) {
    final q = query.toLowerCase();
    return t.title.toLowerCase().contains(q) ||
        t.companyName.toLowerCase().contains(q);
  }

  /// Filter tasks based on selected filter.
  List<TaskItem> _filterTasks(List<TaskItem> scoped) {
    switch (_filter) {
      case _BoardFilter.all:
        return scoped;
      case _BoardFilter.open:
        return scoped.where((t) => t.status == TaskStatus.open).toList();
      case _BoardFilter.hold:
        return scoped.where((t) => t.status == TaskStatus.hold).toList();
      case _BoardFilter.inProgress:
        return scoped.where((t) => t.status == TaskStatus.inProgress).toList();
      case _BoardFilter.completed:
        // Work completed but awaiting confirmation
        return scoped.where((t) => t.isCompleted).toList();
      case _BoardFilter.confirmed:
        // Fully closed and confirmed
        return scoped
            .where(
              (t) => t.serviceStatus == ServiceStatus.closed,
            )
            .toList();
      case _BoardFilter.deleted:
        return []; // Handled separately
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(currentUserRoleProvider);
    final user = ref.watch(currentUserProvider);
    final async = ref.watch(taskBoardItemsProvider);
    final all = async.value ?? const <TaskItem>[];
    final liveTasksLoaded =
        ref.watch(taskItemsProvider.select((v) => v.hasValue));
    final knownBranches = ref.exists(branchesProvider)
        ? [
            for (final b
                in ref.watch(branchesProvider).valueOrNull ?? const <Never>[])
              b.name,
          ]
        : const <String>[];
    final techCompanyBranches = [
      for (final c in user?.companies ?? const <UserCompany>[]) c.branchName,
    ];
    // The Deleted list is visible to every role; each role only sees the
    // deleted tasks its own data visibility allows. It is a second full
    // getAllTasks call, so it waits for the main list unless it is on screen.
    final deletedAsync = liveTasksLoaded || _filter == _BoardFilter.deleted
        ? ref.watch(deletedTasksProvider)
        : const AsyncLoading<List<ServiceTask>>();
    final deletedItems = (deletedAsync.valueOrNull ?? const <ServiceTask>[])
        .where((s) => s.deletedAt != null)
        .map(TaskItem.fromService)
        .toList();
    final clientCompanies = role == UserRole.client &&
            (user?.companies.isEmpty ?? true) &&
            ref.exists(myCompaniesProvider)
        ? (ref.watch(myCompaniesProvider).valueOrNull ?? const <Company>[])
        : const <Company>[];
    final scopedDeleted = scopeTasksForUserBoard(
      deletedItems,
      user: user,
      role: role,
      includeDeleted: true,
      knownBranches: knownBranches,
      clientCompanies: clientCompanies,
    );
    final deletedItemsScoped = scopedDeleted;

    // Set header action for Add button (appears in top bar next to title)
    if (Permissions.canRaiseTasks(role)) {
      setHeaderActions([
        WebHeaderAction(
          label: 'Add',
          icon: Icons.add,
          isPrimary: true,
          onPressed: () => context.push('${Routes.addTask}/new'),
        ),
      ]);
    } else {
      setHeaderActions([]);
    }

    final List<TaskItem> scopedList;
    if (widget.scope == TaskBoardScope.assignedToMe) {
      if (role.isTechnicianLevel) {
        scopedList = all
            .where(
              (t) => t.visibleToTechnician(
                user?.backendId ?? 0,
                technicianBranch: user?.branchName,
                technicianLocation: user?.location,
                technicianCompanyBranches: techCompanyBranches,
                knownBranches: knownBranches,
              ),
            )
            .toList();
      } else if (role == UserRole.manager) {
        scopedList = all
            .where((t) => t.clientId != null && t.clientId == user?.backendId)
            .toList();
      } else {
        scopedList = all
            .where((t) => t.ownerId != null && t.ownerId == user?.backendId)
            .toList();
      }
    } else if (widget.scope == TaskBoardScope.raisedByMe) {
      scopedList = all
          .where((t) => t.clientId != null && t.clientId == user?.backendId)
          .toList();
    } else {
      final clientCompanies = role == UserRole.client &&
              (user?.companies.isEmpty ?? true) &&
              ref.exists(myCompaniesProvider)
          ? (ref.watch(myCompaniesProvider).valueOrNull ?? const <Company>[])
          : const <Company>[];
      scopedList = scopeTasksForUserBoard(
        all,
        user: user,
        role: role,
        knownBranches: knownBranches,
        clientCompanies: clientCompanies,
      );
    }
    final showDeleted = _filter == _BoardFilter.deleted;
    List<TaskItem> visible = showDeleted
        ? deletedItemsScoped
        : _filterTasks(scopedList);
    final searchQuery = _searchQuery.trim().toLowerCase();
    if (searchQuery.isNotEmpty) {
      visible = visible.where((t) => _taskMatchesSearch(t, searchQuery)).toList();
    }
    if (_dateRange != null) {
      visible = visible.where(_taskMatchesDateRange).toList();
    }
    visible.sort((a, b) {
      // Newest first by actual creation timestamp.
      final cmp = b.createdAt.compareTo(a.createdAt);
      if (cmp != 0) return cmp;
      if (a.priority.rank != b.priority.rank) {
        return b.priority.rank - a.priority.rank;
      }
      return 0;
    });

    // Pagination applies to the list after scoping, filtering and sorting,
    // search and status filtering, so every view (including Deleted) gets
    // the same page controls.
    final totalItems = visible.length;
    final totalPages =
        totalItems == 0 ? 1 : (totalItems + _pageSize - 1) ~/ _pageSize;
    final currentPage = _page.clamp(1, totalPages).toInt();
    if (currentPage != _page) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _page = currentPage);
      });
    }
    final pageStart = (currentPage - 1) * _pageSize;
    final pageEnd =
        pageStart + _pageSize < totalItems ? pageStart + _pageSize : totalItems;
    final paged = visible.sublist(pageStart, pageEnd);

    Widget body;
    final hasActiveListFilter =
        _searchQuery.trim().isNotEmpty || _dateRange != null;
    if (showDeleted) {
      if (visible.isEmpty) {
        body = hasActiveListFilter ? _searchEmpty() : _empty();
      } else {
        body = _pagedBody(
          _cardGrid(paged, role),
          totalItems,
          currentPage,
          totalPages,
        );
      }
    } else if (all.isEmpty && async.isLoading) {
      body = const Padding(
        padding: EdgeInsets.only(top: 100),
        child: Center(child: CircularProgressIndicator(color: _green)),
      );
    } else if (all.isEmpty && async.hasError) {
      body = _error(async.error);
    } else if (visible.isEmpty) {
      body = hasActiveListFilter ? _searchEmpty() : _empty();
    } else {
      body = _pagedBody(
        _grid(paged, role),
        totalItems,
        currentPage,
        totalPages,
      );
    }

    return Scaffold(
      backgroundColor: WebTokens.cream,
      body: RefreshIndicator(
        color: _green,
        onRefresh: () async {
          ref.invalidate(tasksProvider);
          ref.invalidate(taskTimelineProvider);
          ref.invalidate(deletedTasksProvider);
          await Future.wait<void>([
            ref.read(tasksProvider.future),
            ref.read(deletedTasksProvider.future),
          ]);
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(28, 26, 28, 36),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Half-width search + date range, then status filter tiles.
                  _searchAndDateRow(),
                  const SizedBox(height: 22),
                  _filters(scopedList, deletedItemsScoped.length, true),
                  const SizedBox(height: 22),
                  body,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _pagedBody(
    Widget content,
    int totalItems,
    int currentPage,
    int totalPages,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        content,
        const SizedBox(height: 14),
        _TasksPagination(
          totalItems: totalItems,
          pageSize: _pageSize,
          currentPage: currentPage,
          totalPages: totalPages,
          pageSizeOptions: _pageSizeOptions,
          onPageChanged: (page) => setState(() => _page = page),
          onPageSizeChanged: (size) => setState(() {
            _pageSize = size;
            _page = 1;
          }),
        ),
      ],
    );
  }

  Widget _searchAndDateRow() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked = constraints.maxWidth < 780;
        final search = _searchField();
        final dates = _dateRangeField();
        if (stacked) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              search,
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: dates,
                ),
              ),
            ],
          );
        }
        // Search fills the row; date stays a compact control (not half-width).
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: search),
            const SizedBox(width: 12),
            SizedBox(width: 300, child: dates),
          ],
        );
      },
    );
  }

  Widget _searchField() {
    return WebSearchBar(
      controller: _searchController,
      query: _searchQuery,
      hintText: 'Search by task name or company name...',
      onChanged: (value) => setState(() {
        _searchQuery = value;
        // The result set changes with the query, so start at the top.
        _page = 1;
      }),
      onClear: () {
        _searchController.clear();
        setState(() {
          _searchQuery = '';
          _page = 1;
        });
      },
    );
  }

  Widget _dateRangeField() {
    final range = _dateRange;
    final active = range != null;
    final label = active
        ? '${_formatBoardDate(range.start)} – ${_formatBoardDate(range.end)}'
        : 'Custom date range';
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _pickDateRange,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 48,
          decoration: BoxDecoration(
            color: active ? const Color(0xFFF3F8F4) : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: active ? _green.withValues(alpha: 0.45) : WebTokens.line,
              width: active ? 1.4 : 1,
            ),
            boxShadow: WebTokens.softShadow,
          ),
          padding: const EdgeInsets.fromLTRB(12, 0, 8, 0),
          child: Row(
            children: [
              Icon(
                Icons.calendar_month_rounded,
                color: active ? _green : WebTokens.faint,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 13.5,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    color: active ? WebTokens.ink : WebTokens.faint,
                  ),
                ),
              ),
              if (active)
                Tooltip(
                  message: 'Clear dates',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => setState(() {
                      _dateRange = null;
                      _page = 1;
                    }),
                    child: const Padding(
                      padding: EdgeInsets.all(6),
                      child: Icon(
                        Icons.close_rounded,
                        color: WebTokens.faint,
                        size: 18,
                      ),
                    ),
                  ),
                )
              else
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: WebTokens.faint,
                  size: 20,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickDateRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      initialDateRange: _dateRange,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 2, 12, 31),
      helpText: 'Select start and end date',
      saveText: 'Apply',
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: _green,
              onPrimary: Colors.white,
              surface: Colors.white,
              onSurface: WebTokens.ink,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked == null || !mounted) return;
    setState(() {
      _dateRange = DateTimeRange(
        start: DateTime(picked.start.year, picked.start.month, picked.start.day),
        end: DateTime(picked.end.year, picked.end.month, picked.end.day),
      );
      _page = 1;
    });
  }

  bool _taskMatchesDateRange(TaskItem t) {
    final range = _dateRange;
    if (range == null) return true;
    final created = DateTime(
      t.createdAt.year,
      t.createdAt.month,
      t.createdAt.day,
    );
    return !created.isBefore(range.start) && !created.isAfter(range.end);
  }

  static String _formatBoardDate(DateTime d) {
    final dd = d.day.toString().padLeft(2, '0');
    final mm = d.month.toString().padLeft(2, '0');
    return '$dd-$mm-${d.year}';
  }

  Widget _searchEmpty() {
    return _StateBox(
      icon: Icons.search_off_rounded,
      child: Text(
        _dateRange != null && _searchQuery.trim().isEmpty
            ? 'No tasks in this date range'
            : 'No matching tasks found',
        style: WebTokens.bodyText(
          16,
          color: const Color(0xFF6B6B6B),
          weight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _filters(
    List<TaskItem> scoped,
    int deletedCount,
    bool canSeeDeleted,
  ) {
    // Filter chips with icons and colors
    final chips = <(_BoardFilter, String, IconData, Color)>[
      (_BoardFilter.all, 'All', Icons.dashboard_outlined, Color(0xFF106220)),
      (
        _BoardFilter.open,
        'Open',
        Icons.radio_button_unchecked,
        Color(0xFF106220)
      ),
      (
        _BoardFilter.hold,
        'Hold',
        Icons.pause_circle_outline,
        Color(0xFF106220)
      ),
      (
        _BoardFilter.inProgress,
        'In Progress',
        Icons.timelapse,
        Color(0xFF106220)
      ),
      (
        _BoardFilter.completed,
        'Completed',
        Icons.done_rounded,
        Color(0xFF106220)
      ),
      (
        _BoardFilter.confirmed,
        'Confirmed',
        Icons.check_circle_outline,
        Color(0xFF106220)
      ),
      if (canSeeDeleted)
        (
          _BoardFilter.deleted,
          'Deleted',
          Icons.delete_outline,
          Color(0xFF106220)
        ),
    ];
    return WebFilterTiles(
      unselectedColor: const Color(0xFFE8F5E9),
      compact: true,
      minTileWidth: 120,
      scrollController: _filterScrollController,
      options: [
        for (final chip in chips)
          WebFilterOption(
            label: chip.$2,
            icon: chip.$3,
            color: chip.$4,
            count: chip.$1 == _BoardFilter.deleted
                ? deletedCount
                : _countFor(chip.$1, scoped),
            selected: _filter == chip.$1,
            onTap: () => setState(() {
              _filter = chip.$1;
              _page = 1;
            }),
          ),
      ],
    );
  }

  Widget _grid(List<TaskItem> visible, UserRole role) {
    if (_filter != _BoardFilter.open) {
      return _cardGrid(visible, role);
    }
    final notAssigned = visible.where((t) => !t.hasAssignee).toList();
    final assigned = visible.where((t) => t.hasAssignee).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (notAssigned.isNotEmpty) ...[
          _sectionHeader('Not Assigned', notAssigned.length, _red),
          _cardGrid(notAssigned, role),
          const SizedBox(height: 26),
        ],
        if (assigned.isNotEmpty) ...[
          _sectionHeader('Assigned', assigned.length, _orange),
          _cardGrid(assigned, role),
        ],
      ],
    );
  }

  Color _statusColor(TaskItem t) {
    // Show different colors for completed vs confirmed
    if (t.isCompleted) return _blue; // Work completed, awaiting confirmation
    if (t.isClosed) return _green; // Fully confirmed
    switch (t.status) {
      case TaskStatus.hold:
        return _orange;
      case TaskStatus.inProgress:
        return const Color(0xFF1565C0);
      case TaskStatus.open:
        return t.hasAssignee ? _orange : _red;
      case TaskStatus.closed:
        return _green;
    }
  }

  /// Technicians keep Report on completed/confirmed rows, but the ⋮ overflow
  /// menu is hidden for those terminal statuses.
  /// POC and Company Manager hide the ⋮ overflow menu on the Confirmed tab,
  /// and Super Admin hides it on the Task Board Confirmed tab.
  bool _showOverflowActions(TaskItem t, UserRole role) {
    if (widget.scope == TaskBoardScope.raisedByMe &&
        _filter == _BoardFilter.confirmed) {
      return false;
    }
    if ((role == UserRole.superAdmin || role == UserRole.manager) &&
        widget.scope == null &&
        _filter == _BoardFilter.confirmed) {
      return false;
    }
    if (role.isClientSide && _filter == _BoardFilter.confirmed) {
      return false;
    }
    if (!role.isTechnicianLevel) return true;
    if (t.isCompleted) return false;
    if (t.serviceStatus == ServiceStatus.closed) return false;
    return true;
  }

  Widget _taskTable(List<TaskItem> tasks, UserRole role) {
    final user = ref.watch(currentUserProvider);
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
          WebColumn('Task', flex: 6),
          WebColumn('Company / Contact', flex: 4),
          WebColumn('Status', flex: 4),
          WebColumn('Created', width: 108),
          WebColumn('Updated', width: 102),
          WebColumn('Actions', width: 212),
        ],
        onRowTap: (i) => context.push('${Routes.taskDetails}/${tasks[i].id}'),
        rows: [
          for (final t in tasks)
            [
              _TaskCell(task: t),
              _PartyCell(task: t),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      if (t.isIndividual)
                        const WebCellPill('Individual', Color(0xFF6B6B6B)),
                      WebCellPill(t.lifecycleLabel, _statusColor(t)),
                      _TablePriorityPill(priority: t.priority),
                    ],
                  ),
                  if (t.acceptedByName != null &&
                      t.acceptedByName!.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Accepted By: ${t.acceptedByName}',
                        style: const TextStyle(
                          fontFamily: WebTokens.fontFamily,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF106220),
                        ),
                      ),
                    )
                  else if (t.assignedToDisplayName != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Assigned To: ${t.assignedToDisplayName}',
                        style: const TextStyle(
                          fontFamily: WebTokens.fontFamily,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF5B899E),
                        ),
                      ),
                    ),
                ],
              ),
              _CreatedCell(task: t),
              _UpdatedCell(task: t),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 70,
                    child: _SmallButton(
                      label: 'Report',
                      filled: !canAcceptFromCard(t, user),
                      onTap: () => _handler.serviceReport(t),
                    ),
                  ),
                  if (canAcceptFromCard(t, user))
                    SizedBox(
                      width: 76,
                      child: _SmallButton(
                        label: 'Accept',
                        filled: true,
                        onTap: () => _handler.run(t, TaskAction.accept),
                      ),
                    ),
                  if (canAssignFromCard(t, role))
                    SizedBox(
                      width: 80,
                      child: _SmallButton(
                        label: t.hasAssignee ? 'Reassign' : 'Assign',
                        filled: false,
                        onTap: () => _assign(t, reassign: t.hasAssignee),
                      ),
                    ),
                  if (!t.isDeleted && _showOverflowActions(t, role))
                    _TaskActionsMenu(
                      task: t,
                      user: user,
                      handler: _handler,
                      isCompletedTab: _filter == _BoardFilter.completed,
                      onAssign: () => _assign(t, reassign: t.hasAssignee),
                      onDeleted: () {
                        ref.invalidate(tasksProvider);
                        ref.invalidate(deletedTasksProvider);
                      },
                    ),
                ],
              ),
            ],
        ],
      ),
    );
  }

  Widget _cardGrid(List<TaskItem> tasks, UserRole role) {
    final user = ref.watch(currentUserProvider);
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth >= 900) return _taskTable(tasks, role);
        const gap = 18.0;
        final cols = c.maxWidth >= 1150
            ? 3
            : c.maxWidth >= 720
                ? 2
                : 1;
        final w = (c.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final t in tasks)
              SizedBox(
                width: w,
                child: _WebTaskCard(
                  task: t,
                  onTap: () => context.push('${Routes.taskDetails}/${t.id}'),
                  onReport: () => _handler.serviceReport(t),
                  onAccept: canAcceptFromCard(t, user)
                      ? () => _handler.run(t, TaskAction.accept)
                      : null,
                  onAssign: canAssignFromCard(t, role)
                      ? () => _assign(t, reassign: t.hasAssignee)
                      : null,
                  onToggleStar: canToggleTaskPriority(t, role)
                      ? () => _handler.showPriorityPicker(context, t)
                      : null,
                ),
              ),
          ],
        );
      },
    );
  }

  Future<void> _assign(TaskItem task, {required bool reassign}) async {
    final picked = await showDialog<(User, TechnicianStats)>(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.4),
      builder: (_) => _WebAssignmentDialog(
        task: task,
        reassign: reassign,
      ),
    );
    if (picked == null || !mounted) return;

    final (tech, stats) = picked;
    if (stats.isOverloaded) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text(
            'Service Engineer is busy',
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontWeight: FontWeight.w600,
            ),
          ),
          content: Text(
            '${tech.name} already has ${stats.active} active tasks. Assign anyway?',
            style: const TextStyle(fontFamily: 'Montserrat'),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          actions: [
            TaskDialogButtons([
              TaskDialogButton.cancel(
                onPressed: () => Navigator.pop(dialogContext, false),
              ),
              TaskDialogButton(
                label: 'Assign anyway',
                onPressed: () => Navigator.pop(dialogContext, true),
              ),
            ]),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    await runTaskAction(
      context,
      () => ref.read(taskActionsProvider).assign(task, tech.backendId),
      success: reassign && task.hasAssignee
          ? 'Reassigned to ${tech.name}'
          : 'Assigned to ${tech.name}',
    );
  }

  Widget _sectionHeader(String label, int count, Color color) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Text(label, style: WebTokens.heading(16)),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '$count',
              style: TextStyle(
                fontFamily: WebTokens.fontFamily,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _error(Object? error) {
    return _StateBox(
      icon: Icons.cloud_off_outlined,
      child: Column(
        children: [
          Text(
            '$error',
            textAlign: TextAlign.center,
            style: WebTokens.bodyText(14),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () {
              ref.invalidate(tasksProvider);
              ref.invalidate(taskTimelineProvider);
            },
            child: const Text('Retry', style: TextStyle(color: _green)),
          ),
        ],
      ),
    );
  }

  Widget _empty() {
    return _StateBox(
      icon: Icons.inbox_outlined,
      child: Text(
        'No tasks found',
        style: WebTokens.bodyText(
          16,
          color: const Color(0xFF6B6B6B),
          weight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _TaskCell extends StatelessWidget {
  const _TaskCell({required this.task});
  final TaskItem task;

  static const String _fallbackImage = 'assets/images/task_img_1.webp';

  @override
  Widget build(BuildContext context) {
    final fallback = Image.asset(
      _fallbackImage,
      width: 40,
      height: 40,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => Container(
        color: Colors.grey.shade200,
        child: Icon(Icons.build, size: 18, color: Colors.grey.shade400),
      ),
    );
    final attached = task.attachedImages;
    final screenshots = task.technicianScreenshots;
    final allMedia = task.allMediaImages;
    final url = task.imageUrl;
    final isPhoto = url.startsWith('http://') || url.startsWith('https://');
    final displayUrl = isPhoto
        ? url
        : (allMedia.isNotEmpty ? allMedia.first : url);
    final showPhoto =
        displayUrl.startsWith('http://') || displayUrl.startsWith('https://');
    Widget thumb = ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: 40,
        height: 40,
        child: showPhoto ? taskImage(displayUrl, fallback: fallback) : fallback,
      ),
    );
    if (allMedia.isNotEmpty) {
      thumb = Tooltip(
        message: allMedia.length == 1
            ? 'View task image'
            : 'View ${allMedia.length} task images',
        child: InkWell(
          key: ValueKey('task-image-thumb-${task.id}'),
          borderRadius: BorderRadius.circular(10),
          onTap: () => showTaskImageViewer(context, allMedia),
          child: thumb,
        ),
      );
    }
    return Row(
      children: [
        thumb,
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              WebCellText(
                task.title,
                bold: true,
                subtitle: task.displayTicketNo.isEmpty
                    ? null
                    : 'S.No ${task.displayTicketNo}',
              ),
              if (attached.isNotEmpty ||
                  screenshots.isNotEmpty ||
                  (task.rating != null && task.rating! > 0)) ...[
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (attached.isNotEmpty)
                      _mediaPill(
                        context,
                        pillKey: ValueKey('task-image-pill-${task.id}'),
                        icon: Icons.photo_library_outlined,
                        label: attached.length == 1
                            ? 'View Image'
                            : 'View Images (${attached.length})',
                        images: attached,
                      ),
                    if (screenshots.isNotEmpty)
                      _mediaPill(
                        context,
                        pillKey: ValueKey('task-screenshot-pill-${task.id}'),
                        icon: Icons.image_outlined,
                        label: screenshots.length == 1
                            ? 'Completed Image'
                            : 'Completed Images (${screenshots.length})',
                        images: screenshots,
                        background: const Color(0xFFEAF3FB),
                        foreground: const Color(0xFF1565C0),
                      ),
                    if (task.rating != null && task.rating! > 0)
                      Container(
                        key: ValueKey('task-rating-pill-${task.id}'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF8E1),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.star_rounded,
                              size: 13,
                              color: Color(0xFFF9A825),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${task.rating} / 5',
                              style: const TextStyle(
                                fontFamily: 'Montserrat',
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFB26A00),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _mediaPill(
    BuildContext context, {
    required Key pillKey,
    required IconData icon,
    required String label,
    required List<String> images,
    Color background = const Color(0xFFE8F5E9),
    Color foreground = const Color(0xFF106220),
  }) {
    return InkWell(
      key: pillKey,
      borderRadius: BorderRadius.circular(20),
      onTap: () => showTaskImageViewer(context, images),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: foreground),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: WebTokens.fontFamily,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: foreground,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Company (or contact for Individual tasks) with the equipment (or address)
/// beneath, each with an icon and up to two lines so names are not cut off.
class _PartyCell extends StatelessWidget {
  const _PartyCell({required this.task});
  final TaskItem task;

  static const Color _darkGreen = Color(0xFF125420);

  @override
  Widget build(BuildContext context) {
    final t = task;
    final name = t.isIndividual ? t.contactName : t.companyName;
    final detail = t.isIndividual ? t.address : t.equipment;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _line(
          t.isIndividual ? Icons.person_outline : Icons.business_outlined,
          name.isEmpty ? '-' : name,
          WebTokens.bodyText(
            13.5,
            color: _darkGreen,
            weight: FontWeight.w700,
            h: 1.3,
          ),
          _darkGreen,
        ),
        if (t.isIndividual && t.companyName.isNotEmpty) ...[
          const SizedBox(height: 4),
          _line(
            Icons.business_outlined,
            t.companyName,
            WebTokens.bodyText(
              12,
              color: WebTokens.body,
              weight: FontWeight.w600,
              h: 1.3,
            ),
            WebTokens.faint,
          ),
        ],
        if (detail.isNotEmpty) ...[
          const SizedBox(height: 4),
          _line(
            t.isIndividual ? Icons.location_on_outlined : Icons.build_outlined,
            detail,
            WebTokens.bodyText(12, color: WebTokens.body, h: 1.35),
            WebTokens.faint,
          ),
        ],
      ],
    );
  }

  Widget _line(IconData icon, String text, TextStyle style, Color iconColor) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 15, color: iconColor),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Tooltip(
            message: text,
            waitDuration: const Duration(milliseconds: 400),
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
        ),
      ],
    );
  }
}

String _formatBoardDate(DateTime d) {
  final l = d.toLocal();
  return '${l.day.toString().padLeft(2, '0')}-'
      '${l.month.toString().padLeft(2, '0')}-${l.year}';
}

class _CreatedCell extends StatelessWidget {
  const _CreatedCell({required this.task});
  final TaskItem task;

  @override
  Widget build(BuildContext context) {
    final date = _formatBoardDate(task.createdAt);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        WebCellText(date),
        if (task.isOverdue()) ...[
          const SizedBox(height: 2),
          Row(
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                size: 13,
                color: Color(0xFFD32F2F),
              ),
              const SizedBox(width: 3),
              Flexible(
                child: Text(
                  'Overdue by ${-task.hoursToSla()}h',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WebTokens.bodyText(
                    11.5,
                    color: const Color(0xFFD32F2F),
                    weight: FontWeight.w600,
                    h: 1.3,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

String _formatBoardTime(DateTime d) {
  final l = d.toLocal();
  final h = l.hour % 12 == 0 ? 12 : l.hour % 12;
  final ampm = l.hour < 12 ? 'AM' : 'PM';
  return '${h.toString().padLeft(2, '0')}:'
      '${l.minute.toString().padLeft(2, '0')} $ampm';
}

class _UpdatedCell extends StatelessWidget {
  const _UpdatedCell({required this.task});
  final TaskItem task;

  @override
  Widget build(BuildContext context) {
    final updated = task.lastUpdated;
    return WebCellText(
      _formatBoardTime(updated),
      subtitle: _formatBoardDate(updated),
    );
  }
}

/// Small flag + label showing a task's priority in the table view.
class _TablePriorityPill extends StatelessWidget {
  const _TablePriorityPill({required this.priority});
  final TaskPriority priority;

  @override
  Widget build(BuildContext context) {
    final color = switch (priority) {
      TaskPriority.critical => const Color(0xFFD32F2F),
      TaskPriority.high => const Color(0xFFE08600),
      TaskPriority.medium => const Color(0xFF1565C0),
      TaskPriority.low => const Color(0xFF6B6B6B),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.flag_rounded, size: 12, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              priority.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: WebTokens.fontFamily,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Priority button showing colored flag icon for all 4 priority levels.
/// Clicking opens a popup menu to select priority.
class _PriorityButton extends StatelessWidget {
  const _PriorityButton({required this.priority, this.onTap});
  final TaskPriority priority;
  final VoidCallback? onTap;

  Color _priorityColor(TaskPriority p) {
    switch (p) {
      case TaskPriority.low:
        return const Color(0xFF9E9E9E); // Grey
      case TaskPriority.medium:
        return const Color(0xFFFFB300); // Amber/Yellow
      case TaskPriority.high:
        return const Color(0xFFFF9800); // Orange
      case TaskPriority.critical:
        return const Color(0xFFD32F2F); // Red
    }
  }

  IconData _priorityIcon(TaskPriority p) {
    switch (p) {
      case TaskPriority.low:
        return Icons.flag_outlined;
      case TaskPriority.medium:
        return Icons.flag;
      case TaskPriority.high:
        return Icons.flag;
      case TaskPriority.critical:
        return Icons.priority_high;
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = _priorityColor(priority);
    final icon = priority == TaskPriority.critical
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.flag, color: color, size: 18),
              Icon(Icons.priority_high, color: color, size: 14),
            ],
          )
        : Icon(_priorityIcon(priority), color: color, size: 21);

    final widget = Tooltip(
      message: '${priority.label} Priority',
      child: icon,
    );

    if (onTap == null)
      return Align(alignment: Alignment.centerLeft, child: widget);
    return Align(
      alignment: Alignment.centerLeft,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: widget,
        ),
      ),
    );
  }
}

class _SmallButton extends StatelessWidget {
  const _SmallButton({
    required this.label,
    required this.filled,
    required this.onTap,
  });

  final String label;
  final bool filled;
  final VoidCallback onTap;

  static const Color _green = Color(0xFF106220);

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: filled ? _green : Colors.white,
            borderRadius: BorderRadius.circular(9),
            border: filled ? null : Border.all(color: _green, width: 1.3),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: WebTokens.fontFamily,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: filled ? Colors.white : _green,
            ),
          ),
        ),
      ),
    );
  }
}

class _StateBox extends StatelessWidget {
  const _StateBox({required this.icon, required this.child});
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 60, horizontal: 32),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: WebTokens.line),
      ),
      child: Column(
        children: [
          Icon(icon, size: 56, color: Colors.grey.shade400),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// Desktop task card: same fields, labels, colours and actions as the mobile
/// Task Board card, arranged for a grid.
class _WebTaskCard extends StatefulWidget {
  const _WebTaskCard({
    required this.task,
    required this.onTap,
    required this.onReport,
    this.onAccept,
    this.onAssign,
    this.onToggleStar,
  });

  final TaskItem task;
  final VoidCallback onTap;
  final VoidCallback onReport;
  final VoidCallback? onAccept;
  final VoidCallback? onAssign;
  final VoidCallback? onToggleStar;

  @override
  State<_WebTaskCard> createState() => _WebTaskCardState();
}

class _WebTaskCardState extends State<_WebTaskCard> {
  static const Color _green = Color(0xFF106220);
  static const Color _darkGreen = Color(0xFF125420);
  static const Color _red = Color(0xFFD32F2F);
  static const String _fallbackImage = 'assets/images/task_img_1.webp';

  bool _hover = false;

  static String _formatDate(DateTime date) {
    final d = date.toLocal();
    final dd = d.day.toString().padLeft(2, '0');
    final mm = d.month.toString().padLeft(2, '0');
    return '$dd-$mm-${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.task;
    final party = t.isIndividual ? t.contactName : t.companyName;
    // Hide priority for completed/closed tasks
    final showPriority = !t.isCompleted && !t.isClosed;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          transform: Matrix4.translationValues(0, _hover ? -3 : 0, 0),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: _hover ? _green.withValues(alpha: 0.35) : WebTokens.line,
            ),
            boxShadow: _hover ? WebTokens.cardShadow : WebTokens.softShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _image(t),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                t.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: WebTokens.fontFamily,
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.black,
                                  height: 1.3,
                                ),
                              ),
                            ),
                            if (showPriority) _priorityIcon(t.priority),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            const Icon(
                              Icons.location_on,
                              color: _darkGreen,
                              size: 15,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                party.isEmpty ? '-' : party,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: WebTokens.fontFamily,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: _darkGreen,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            if (t.isIndividual) _pill('Individual', dot: false),
                            _pill(t.lifecycleLabel),
                            if (t.hasTechnicianScreenshots)
                              InkWell(
                                key: ValueKey(
                                  'task-card-screenshot-pill-${t.id}',
                                ),
                                borderRadius: BorderRadius.circular(48),
                                onTap: () => showTaskImageViewer(
                                  context,
                                  t.technicianScreenshots,
                                ),
                                child: Container(
                                  height: 24,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEAF3FB),
                                    borderRadius: BorderRadius.circular(48),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.image_outlined,
                                        size: 12,
                                        color: Color(0xFF1565C0),
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        t.technicianScreenshots.length == 1
                                            ? 'Completed Image'
                                            : 'Completed Images (${t.technicianScreenshots.length})',
                                        style: const TextStyle(
                                          fontFamily: WebTokens.fontFamily,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF1565C0),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF7F9F6),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    if (t.isIndividual) ...[
                      _infoRow('Address', t.address),
                      const SizedBox(height: 6),
                      _infoRow('Contact', t.contactName),
                      if (t.companyName.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        _infoRow('Company', t.companyName),
                      ],
                    ] else ...[
                      _infoRow('Equipment', t.equipment),
                      const SizedBox(height: 6),
                      _infoRow('Company', t.companyName),
                    ],
                    const SizedBox(height: 6),
                    _infoRow('S.No', t.displayTicketNo),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: RichText(
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      text: TextSpan(
                        style: const TextStyle(
                          fontFamily: WebTokens.fontFamily,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                        children: [
                          TextSpan(
                            text: 'Created At : ',
                            style: TextStyle(
                              color: Colors.black.withValues(alpha: 0.4),
                            ),
                          ),
                          TextSpan(
                            text: _formatDate(t.createdAt),
                            style: const TextStyle(color: Colors.black),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (t.isOverdue()) ...[
                    const Icon(
                      Icons.warning_amber_rounded,
                      size: 15,
                      color: _red,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Overdue by ${-t.hoursToSla()}h',
                      style: const TextStyle(
                        fontFamily: WebTokens.fontFamily,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _red,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              RichText(
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                text: TextSpan(
                  style: const TextStyle(
                    fontFamily: WebTokens.fontFamily,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                  children: [
                    TextSpan(
                      text: 'Updated At : ',
                      style: TextStyle(
                        color: Colors.black.withValues(alpha: 0.4),
                      ),
                    ),
                    TextSpan(
                      text: _formatDate(t.updatedAt),
                      style: const TextStyle(color: Colors.black),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _button(
                      'Report',
                      filled: widget.onAccept == null,
                      onTap: widget.onReport,
                    ),
                  ),
                  if (widget.onAccept != null) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: _button(
                        'Accept',
                        filled: true,
                        onTap: widget.onAccept!,
                      ),
                    ),
                  ],
                  if (widget.onAssign != null) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: _button(
                        t.hasAssignee ? 'Reassign' : 'Assign',
                        filled: false,
                        onTap: widget.onAssign!,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _image(TaskItem t) {
    final fallback = Image.asset(
      _fallbackImage,
      width: 92,
      height: 92,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => Container(
        color: Colors.grey.shade200,
        child: Icon(Icons.build, size: 34, color: Colors.grey.shade400),
      ),
    );
    final allMedia = t.allMediaImages;
    final url = t.imageUrl;
    final isPhoto = url.startsWith('http://') || url.startsWith('https://');
    final displayUrl =
        isPhoto ? url : (allMedia.isNotEmpty ? allMedia.first : url);
    final showPhoto =
        displayUrl.startsWith('http://') || displayUrl.startsWith('https://');
    final thumb = ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        width: 92,
        height: 92,
        child: Stack(
          fit: StackFit.expand,
          children: [
            showPhoto ? taskImage(displayUrl, fallback: fallback) : fallback,
            if (allMedia.isNotEmpty)
              Positioned(
                right: 6,
                bottom: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.photo_library_outlined,
                        size: 11,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        '${allMedia.length}',
                        style: const TextStyle(
                          fontFamily: WebTokens.fontFamily,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    if (allMedia.isEmpty) return thumb;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => showTaskImageViewer(context, allMedia),
      child: Tooltip(
        message: allMedia.length == 1
            ? 'View task image'
            : 'View ${allMedia.length} task images',
        child: thumb,
      ),
    );
  }

  Widget _priorityIcon(TaskPriority priority) {
    Color priorityColor(TaskPriority p) {
      switch (p) {
        case TaskPriority.low:
          return const Color(0xFF9E9E9E); // Grey
        case TaskPriority.medium:
          return const Color(0xFFFFB300); // Amber/Yellow
        case TaskPriority.high:
          return const Color(0xFFFF9800); // Orange
        case TaskPriority.critical:
          return const Color(0xFFD32F2F); // Red
      }
    }

    final color = priorityColor(priority);
    final icon = priority == TaskPriority.critical
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.flag, color: color, size: 18),
              Icon(Icons.priority_high, color: color, size: 14),
            ],
          )
        : Icon(
            priority == TaskPriority.low ? Icons.flag_outlined : Icons.flag,
            color: color,
            size: 22,
          );

    final widget = Tooltip(
      message: '${priority.label} Priority',
      child: icon,
    );

    if (this.widget.onToggleStar == null) {
      return Padding(padding: const EdgeInsets.only(left: 6), child: widget);
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: this.widget.onToggleStar,
      child: Padding(padding: const EdgeInsets.only(left: 6), child: widget),
    );
  }

  Widget _pill(String label, {bool dot = true}) {
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFEBF0EA),
        borderRadius: BorderRadius.circular(48),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot) ...[
            Container(
              width: 6,
              height: 6,
              decoration: const BoxDecoration(
                color: _darkGreen,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: const TextStyle(
              fontFamily: WebTokens.fontFamily,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: _darkGreen,
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Row(
      children: [
        Icon(
          Icons.description_outlined,
          color: Colors.black.withValues(alpha: 0.4),
          size: 14,
        ),
        const SizedBox(width: 7),
        Expanded(
          child: RichText(
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            text: TextSpan(
              style: const TextStyle(
                fontFamily: WebTokens.fontFamily,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
              children: [
                TextSpan(
                  text: '$label : ',
                  style: TextStyle(color: Colors.black.withValues(alpha: 0.4)),
                ),
                TextSpan(
                  text: value.isEmpty ? '-' : value,
                  style: const TextStyle(color: Colors.black),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _button(
    String label, {
    required bool filled,
    required VoidCallback onTap,
  }) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: filled ? _green : Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: filled ? null : Border.all(color: _green, width: 1.5),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: WebTokens.fontFamily,
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: filled ? Colors.white : _green,
            ),
          ),
        ),
      ),
    );
  }
}

/// 3-dots action menu for task rows in the table view.
/// Shows all available actions based on user role and task state.
class _TaskActionsMenu extends StatelessWidget {
  const _TaskActionsMenu({
    required this.task,
    required this.user,
    required this.handler,
    this.isCompletedTab = false,
    required this.onAssign,
    required this.onDeleted,
  });

  final TaskItem task;
  final User? user;
  final TaskActionHandler handler;
  final bool isCompletedTab;
  final VoidCallback onAssign;
  final VoidCallback onDeleted;

  static const Color _green = Color(0xFF106220);
  static const Color _danger = Color(0xFFD32F2F);

  @override
  Widget build(BuildContext context) {
    final actions = taskButtonsFor(task, user);
    final role = user?.role ?? UserRole.client;
    // Filter out serviceReport (shown as button), unassign, and accept
    // (technicians accept after reviewing Task Details).
    final menuActions = actions
        .where(
          (b) =>
              b.action != TaskAction.serviceReport &&
              b.action != TaskAction.unassign &&
              b.action != TaskAction.accept,
        )
        .toList();

    // Delete is only allowed for Super Admin AND only for Open tasks
    // Tasks in Hold, In Progress, Completed, or Closed cannot be deleted
    final canDelete = canRoleDeleteTask(task, role);

    return PopupMenuButton<TaskAction>(
      icon: const Icon(
        Icons.more_vert,
        color: Color(0xFF5A6B5E),
        size: 22,
      ),
      tooltip: 'More actions',
      offset: const Offset(0, 40),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      color: Colors.white,
      elevation: 8,
      shadowColor: Colors.black.withValues(alpha: 0.15),
      constraints: const BoxConstraints(minWidth: 200, maxWidth: 260),
      itemBuilder: (context) => [
        // Header
        PopupMenuItem<TaskAction>(
          enabled: false,
          height: 42,
          child: Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: _green.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Icon(Icons.settings, color: _green, size: 16),
              ),
              const SizedBox(width: 10),
              const Text(
                'Actions',
                style: TextStyle(
                  fontFamily: WebTokens.fontFamily,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF14201A),
                ),
              ),
            ],
          ),
        ),
        const PopupMenuDivider(height: 1),
        // Action items
        for (final button in menuActions)
          PopupMenuItem<TaskAction>(
            value: button.action,
            height: 44,
            child: _ActionMenuItem(
              icon: button.action.icon,
              label: button.action.label,
              color: button.kind == TaskButtonKind.danger ? _danger : null,
            ),
          ),
        // Add delete if allowed and not already in the list
        if (canDelete &&
            !menuActions.any((b) => b.action == TaskAction.delete)) ...[
          const PopupMenuDivider(height: 1),
          const PopupMenuItem<TaskAction>(
            value: TaskAction.delete,
            height: 44,
            child: _ActionMenuItem(
              icon: Icons.delete_outline,
              label: 'Delete Task',
              color: _danger,
            ),
          ),
        ],
      ],
      onSelected: (action) {
        if (action == TaskAction.assign || action == TaskAction.reassign) {
          onAssign();
        } else {
          handler.run(task, action, onDeleted: onDeleted);
        }
      },
    );
  }
}

/// Single menu item row with icon and label.
class _ActionMenuItem extends StatelessWidget {
  const _ActionMenuItem({
    required this.icon,
    required this.label,
    this.color,
  });

  final IconData icon;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? const Color(0xFF3A4A3E);
    return Row(
      children: [
        Icon(icon, size: 18, color: c),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontFamily: WebTokens.fontFamily,
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: c,
            ),
          ),
        ),
      ],
    );
  }
}

class _WebAssignmentDialog extends ConsumerWidget {
  const _WebAssignmentDialog({
    required this.task,
    required this.reassign,
  });

  final TaskItem task;
  final bool reassign;

  static const Color _green = Color(0xFF106220);
  static const Color _ink = Color(0xFF14201A);
  static const Color _muted = Color(0xFF6B6B6B);
  static const Color _danger = Color(0xFFD32F2F);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        key: const ValueKey('web-task-assignment-dialog-card'),
        constraints: const BoxConstraints(maxWidth: 500, maxHeight: 640),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 16, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          reassign
                              ? 'Reassign Service Engineer'
                              : 'Assign Service Engineer',
                          style: const TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: _ink,
                          ),
                        ),
                        if (reassign && task.hasAssignee) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Currently: ${task.assignee}',
                            style: const TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: 13,
                              color: _muted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, color: _muted),
                  ),
                ],
              ),
            ),
            const Divider(height: 20),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                child: TechnicianChoices(
                  task: task,
                  builder: (techs, stats) => Column(
                    children: [
                      for (final tech in techs)
                        _technicianTile(
                          context,
                          tech,
                          statsFor(tech, stats),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
              child: Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _muted,
                    side: const BorderSide(color: Color(0xFFD8D8D8)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                  ),
                  child: const Text('Cancel'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _technicianTile(
    BuildContext context,
    User tech,
    TechnicianStats stats,
  ) {
    final isCurrent = tech.backendId == task.technicianId;
    final isBusy = stats.isOverloaded;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      enabled: !isCurrent,
      leading: CircleAvatar(
        backgroundColor: const Color(0xFFEBF0EA),
        child: Text(
          tech.name.isNotEmpty ? tech.name[0] : '?',
          style: const TextStyle(color: _green, fontWeight: FontWeight.w600),
        ),
      ),
      title: Text(
        tech.name,
        style: const TextStyle(
          fontFamily: 'Montserrat',
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(
        isCurrent ? 'Current assignee' : '${stats.active} active task(s)',
        style: TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 12,
          color: isBusy ? _danger : _muted,
        ),
      ),
      trailing: isCurrent
          ? const Icon(Icons.check, color: _green)
          : isBusy
              ? const Text(
                  'Busy',
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    color: _danger,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                )
              : const Icon(Icons.chevron_right, color: Color(0xFFB0B0B0)),
      onTap: isCurrent ? null : () => Navigator.pop(context, (tech, stats)),
    );
  }
}

/// Compact pagination footer shown below the My Tasks list.
class _TasksPagination extends StatelessWidget {
  const _TasksPagination({
    required this.totalItems,
    required this.pageSize,
    required this.currentPage,
    required this.totalPages,
    required this.pageSizeOptions,
    required this.onPageChanged,
    required this.onPageSizeChanged,
  });

  final int totalItems;
  final int pageSize;
  final int currentPage;
  final int totalPages;
  final List<int> pageSizeOptions;
  final ValueChanged<int> onPageChanged;
  final ValueChanged<int> onPageSizeChanged;

  static const Color _green = Color(0xFF106220);

  /// Up to five numbered buttons around the current page.
  List<int> get _pageWindow {
    const maxButtons = 5;
    if (totalPages <= maxButtons) {
      return [for (var page = 1; page <= totalPages; page++) page];
    }
    var start = currentPage - 2;
    if (start < 1) start = 1;
    final maxStart = totalPages - maxButtons + 1;
    if (start > maxStart) start = maxStart;
    return [for (var page = start; page < start + maxButtons; page++) page];
  }

  @override
  Widget build(BuildContext context) {
    final first = totalItems == 0 ? 0 : (currentPage - 1) * pageSize + 1;
    final last = totalItems == 0
        ? 0
        : (first + pageSize - 1 > totalItems
            ? totalItems
            : first + pageSize - 1);
    final info = Text(
      totalItems == 0
          ? 'Showing 0 of 0 tasks'
          : 'Showing $first–$last of $totalItems tasks',
      style: WebTokens.bodyText(
        13,
        color: WebTokens.body,
        weight: FontWeight.w600,
      ),
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: WebTokens.line),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        runSpacing: 10,
        children: [
          info,
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _sizeSelector(),
              _arrowButton(
                icon: Icons.first_page_rounded,
                tooltip: 'First page',
                enabled: currentPage > 1,
                onTap: () => onPageChanged(1),
              ),
              _arrowButton(
                icon: Icons.chevron_left_rounded,
                tooltip: 'Previous page',
                enabled: currentPage > 1,
                onTap: () => onPageChanged(currentPage - 1),
              ),
              for (final page in _pageWindow) _pageButton(page),
              _arrowButton(
                icon: Icons.chevron_right_rounded,
                tooltip: 'Next page',
                enabled: currentPage < totalPages,
                onTap: () => onPageChanged(currentPage + 1),
              ),
              _arrowButton(
                icon: Icons.last_page_rounded,
                tooltip: 'Last page',
                enabled: currentPage < totalPages,
                onTap: () => onPageChanged(totalPages),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _sizeSelector() {
    return PopupMenuButton<int>(
      initialValue: pageSize,
      tooltip: 'Tasks per page',
      onSelected: onPageSizeChanged,
      position: PopupMenuPosition.under,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      itemBuilder: (context) => [
        for (final size in pageSizeOptions)
          PopupMenuItem<int>(
            value: size,
            child: Text(
              '$size per page',
              style: WebTokens.bodyText(
                13,
                color: WebTokens.ink,
                weight: FontWeight.w600,
              ),
            ),
          ),
      ],
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: WebTokens.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$pageSize per page',
              style: WebTokens.bodyText(
                12.5,
                color: WebTokens.ink,
                weight: FontWeight.w600,
                h: 1.1,
              ),
            ),
            const SizedBox(width: 8),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 18,
              color: WebTokens.body,
            ),
          ],
        ),
      ),
    );
  }

  Widget _arrowButton({
    required IconData icon,
    required String tooltip,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    // Stronger surfaces for the page navigation arrows so they read clearly
    // against the white footer, while disabled arrows stay legible.
    final background = enabled ? WebTokens.mintSoft : const Color(0xFFF4F6F4);
    final borderColor = enabled
        ? WebTokens.green.withValues(alpha: 0.38)
        : const Color(0xFFC4CFC6);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(9),
          hoverColor: WebTokens.green.withValues(alpha: 0.10),
          splashColor: WebTokens.green.withValues(alpha: 0.12),
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: borderColor),
            ),
            child: Icon(
              icon,
              size: 18,
              color: enabled ? WebTokens.greenDark : const Color(0xFF6F7E74),
            ),
          ),
        ),
      ),
    );
  }

  Widget _pageButton(int page) {
    final selected = page == currentPage;
    return Material(
      color: selected ? _green : Colors.white,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        onTap: selected ? null : () => onPageChanged(page),
        borderRadius: BorderRadius.circular(9),
        child: Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: selected ? _green : WebTokens.line),
          ),
          child: Text(
            '$page',
            style: TextStyle(
              fontFamily: WebTokens.fontFamily,
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              color: selected ? Colors.white : WebTokens.ink,
            ),
          ),
        ),
      ),
    );
  }
}
