import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/data/evergreen_repository.dart';
import '../../../../core/models/backend_models.dart';
import '../../../../core/router/routes.dart';
import '../../../../shared/providers/auth_state_provider.dart';
import '../../../amcs/domain/models/amc_contract.dart' show displayDate;
import '../../../auth/domain/models/user_model.dart';
import '../../../tasks/domain/models/task_item.dart' show TaskItem;
import '../../../tasks/presentation/widgets/task_action_handler.dart';
import '../../domain/global_search.dart';

const _green = Color(0xFF106220);

/// Number of items to render per chunk for progressive loading.
const _chunkSize = 20;

/// One search box over companies, equipment, tasks and service engineers.
/// Each tab lists the items matching the query (all items when it is blank)
/// and its label carries the match count. Every list is already scoped to the
/// signed-in user by the backend; tabs are limited by [searchTabsFor], and
/// technician roles get a Tasks-only module on web.
class GlobalSearchScreen extends ConsumerStatefulWidget {
  const GlobalSearchScreen({super.key});

  @override
  ConsumerState<GlobalSearchScreen> createState() => _GlobalSearchScreenState();
}

class _Hit {
  final String title;
  final String subtitle;
  final IconData icon;
  final String? badge;
  final Color badgeColor;
  final VoidCallback onTap;

  const _Hit({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
    this.badge,
    this.badgeColor = _green,
  });
}

/// One tab's data source and its filtered hits.
class _TabResult {
  final AsyncValue<Object?> source;
  final List<_Hit> hits;
  final VoidCallback retry;
  final Future<void> Function() refresh;

  const _TabResult(this.source, this.hits, this.retry, this.refresh);

  bool get loading => source.isLoading && !source.hasValue;
  bool get failed => source.hasError && !source.hasValue;
}

class _GlobalSearchScreenState extends ConsumerState<GlobalSearchScreen> {
  static const _debounce = Duration(milliseconds: 300);

  final _controller = TextEditingController();
  Timer? _timer;
  String _query = '';
  SearchTab? _selected;

  // Track the number of items to display for progressive rendering.
  final Map<SearchTab, int> _displayCount = {};

  // Memoized filtered hits per tab. Recompute only when the query or the
  // underlying source data changes; this avoids re-filtering large datasets on
  // every rebuild (keystrokes, tab switches, parent rebuilds).
  final Map<SearchTab, (String query, Object? srcKey, List<_Hit> hits)>
      _searchCache = {};

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    // Do not rebuild the whole tree on every keystroke (that re-filters every
    // tab immediately). The clear button visibility is handled by a
    // ValueListenableBuilder; the debounced query update drives filtering.
    _timer?.cancel();
    _timer = Timer(_debounce, () {
      if (mounted) setState(() => _query = value.trim());
    });
  }

  void _submit(String value) {
    _timer?.cancel();
    setState(() => _query = value.trim());
    FocusScope.of(context).unfocus();
  }

  void _clear() {
    _timer?.cancel();
    _controller.clear();
    setState(() => _query = '');
  }

  String _join(Iterable<String?> parts) =>
      parts.where((p) => p != null && p.trim().isNotEmpty).join(' • ');

  // ---------------------------------------------------------------------------
  // Hits
  // ---------------------------------------------------------------------------

  _Hit _companyHit(Company c) => _Hit(
        title: c.name,
        subtitle: _join([c.branchName, c.location, c.serviceLabel]),
        icon: Icons.business_outlined,
        badge: c.isAmcExpired ? 'Expired' : null,
        badgeColor: const Color(0xFFC62828),
        onTap: () => context.push(
          '${Routes.companyDetails}/${c.id}',
          extra: {
            'companyName': c.name,
            'location':
                c.branchName.isNotEmpty ? c.branchName : (c.location ?? ''),
          },
        ),
      );

  _Hit _equipmentHit(Equipment e, String? companyName) => _Hit(
        title: e.name,
        subtitle: _join([
          e.egSerialNumber,
          e.serialNumber,
          _join([e.make, e.model]),
          e.floor,
          e.location,
          companyName,
        ]),
        icon: Icons.precision_manufacturing_outlined,
        onTap: () => context.push(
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
        ),
      );

  _Hit _taskHit(ServiceTask t) {
    final contact = taskContact(t);
    final created = t.createdAt;
    final who = t.company?.displayName ?? contact.name;
    final ticketLabel =
        t.displayTicketNo.isNotEmpty ? '#${t.displayTicketNo}' : '#${t.id}';
    return _Hit(
      title: t.name.isNotEmpty ? t.name : 'Ticket $ticketLabel',
      subtitle: _join([
        ticketLabel,
        t.equipment?.name,
        who,
      ]),
      icon: Icons.task_alt,
      badge: t.status.label,
      badgeColor: _statusColor(t.status),
      onTap: () => context.push(
        '${Routes.taskDetails}/${t.id}',
        extra: {
          'taskTitle': t.name,
          'location': t.equipment?.location ?? contact.address,
          'status': t.status.label,
          'imageUrl': mediaUrl(t.equipment?.imageUrl),
          'companyName': who,
          'clientName': t.client?.name ?? contact.name,
          'mobile': t.client?.phone ?? contact.phone,
          'technician': t.technician?.name,
          'technicianMobile': t.technician?.phone,
          'serialNumber': t.equipment?.egSerialNumber,
          'description': t.description,
          if (created != null) 'createdOn': displayDate(created),
        },
      ),
    );
  }

  _Hit _reportHit(ServiceTask t) {
    final contact = taskContact(t);
    final who = t.company?.displayName ?? contact.name;
    final ticketLabel =
        t.displayTicketNo.isNotEmpty ? '#${t.displayTicketNo}' : '#${t.id}';
    return _Hit(
      title: t.name.isNotEmpty
          ? '${t.name} · Report'
          : 'Service Report $ticketLabel',
      subtitle: _join([
        'Ticket $ticketLabel',
        t.equipment?.name,
        who,
      ]),
      icon: Icons.description_outlined,
      badge: t.status.label,
      badgeColor: _statusColor(t.status),
      onTap: () => TaskActionHandler(context, ref).serviceReport(
        TaskItem.fromService(t),
      ),
    );
  }

  _Hit _engineerHit(User u) => _Hit(
        title: u.name,
        subtitle: _join([engineerDesignation(u), u.phone]),
        icon: Icons.engineering_outlined,
        badge: u.isActive ? null : 'Inactive',
        badgeColor: const Color(0xFF8A8A8A),
        onTap: () => context.push(
          Routes.technicianTasks,
          extra: {'technicianId': u.id, 'technicianName': u.name},
        ),
      );

  Color _statusColor(TaskStatus s) => switch (s) {
        TaskStatus.open => const Color(0xFF1565C0),
        TaskStatus.hold => const Color(0xFFE65100),
        TaskStatus.inProgress => const Color(0xFF6A1B9A),
        TaskStatus.completed => _green,
        TaskStatus.closed => const Color(0xFF616161),
      };

  // ---------------------------------------------------------------------------
  // Data
  // ---------------------------------------------------------------------------

  /// Returns results for a tab. Always watches the provider so tab counts are
  /// available as soon as Search opens (not only after the tab is selected).
  _TabResult _results(SearchTab tab, List<SearchTab> tabs) {
    switch (tab) {
      case SearchTab.companies:
        final src = ref.watch(companiesProvider);
        final srcKey = src;
        final cached = _searchCache[tab];
        List<_Hit> hits;
        if (cached != null &&
            cached.$1 == _query &&
            identical(cached.$2, srcKey)) {
          hits = cached.$3;
        } else {
          final items = filterByQuery(
            src.valueOrNull ?? const <Company>[],
            _query,
            companySearchFields,
          );
          hits = items.map(_companyHit).toList();
          _searchCache[tab] = (_query, srcKey, hits);
        }
        return _TabResult(
          src,
          hits,
          () => ref.invalidate(companiesProvider),
          () => ref.refresh(companiesProvider.future),
        );
      case SearchTab.equipments:
        final src = ref.watch(equipmentsProvider(null));
        final companies = tabs.contains(SearchTab.companies)
            ? ref.watch(companiesProvider).valueOrNull ?? const <Company>[]
            : const <Company>[];
        final srcKey = (src, companies);
        final cached = _searchCache[tab];
        List<_Hit> hits;
        if (cached != null &&
            cached.$1 == _query &&
            identical(cached.$2, srcKey)) {
          hits = cached.$3;
        } else {
          final names = {for (final c in companies) c.id: c.displayName};
          String? nameOf(Equipment e) =>
              e.company?.displayName ?? names[e.companyId];
          final items = filterByQuery(
            src.valueOrNull ?? const <Equipment>[],
            _query,
            (Equipment e) => equipmentSearchFields(e, companyName: nameOf(e)),
          );
          hits = [for (final e in items) _equipmentHit(e, nameOf(e))];
          _searchCache[tab] = (_query, srcKey, hits);
        }
        return _TabResult(
          src,
          hits,
          () => ref.invalidate(equipmentsProvider(null)),
          () => ref.refresh(equipmentsProvider(null).future),
        );
      case SearchTab.tasks:
      case SearchTab.reports:
        final src = ref.watch(tasksProvider);
        final user = ref.read(currentUserProvider);
        final role = user?.role ?? UserRole.client;
        final srcKey = src;
        final cached = _searchCache[tab];
        List<_Hit> hits;
        if (cached != null &&
            cached.$1 == _query &&
            identical(cached.$2, srcKey)) {
          hits = cached.$3;
        } else {
          var taskList = src.valueOrNull ?? const <ServiceTask>[];
          if (role.isTechnicianLevel) {
            // `tasksProvider` already calls the token-scoped
            // `user/getAllTasks` endpoint; keep the same owner rule as
            // My Tasks so another technician's tickets can never appear.
            final uid = user?.backendId ?? 0;
            taskList = taskList
                .where((s) => taskVisibleToTechnician(s, uid))
                .toList();
          }
          final items = filterByQuery(
            taskList,
            _query,
            tab == SearchTab.reports ? reportSearchFields : taskSearchFields,
          );
          hits = items
              .map(tab == SearchTab.reports ? _reportHit : _taskHit)
              .toList();
          _searchCache[tab] = (_query, srcKey, hits);
        }
        return _TabResult(
          src,
          hits,
          () => ref.invalidate(tasksProvider),
          () => ref.refresh(tasksProvider.future),
        );
      case SearchTab.serviceEngineers:
        final src = ref.watch(techniciansProvider);
        final srcKey = src;
        final cached = _searchCache[tab];
        List<_Hit> hits;
        if (cached != null &&
            cached.$1 == _query &&
            identical(cached.$2, srcKey)) {
          hits = cached.$3;
        } else {
          final items = filterByQuery(
            src.valueOrNull ?? const <User>[],
            _query,
            engineerSearchFields,
          );
          hits = items.map(_engineerHit).toList();
          _searchCache[tab] = (_query, srcKey, hits);
        }
        return _TabResult(
          src,
          hits,
          () => ref.invalidate(techniciansProvider),
          () => ref.refresh(techniciansProvider.future),
        );
    }
  }

  /// Loads more items for progressive rendering.
  void _loadMore(SearchTab tab, int totalHits) {
    final current = _displayCount[tab] ?? _chunkSize;
    if (current < totalHits) {
      setState(() {
        _displayCount[tab] = math.min(current + _chunkSize, totalHits);
      });
    }
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(currentUserRoleProvider);
    // Web technician roles get a Tasks-only Search module. On mobile, Technician
    // and Jr. Service Engineer are Tasks-only; every other role keeps its tabs.
    final tabs = kIsWeb ? webSearchTabsFor(role) : mobileSearchTabsFor(role);
    final selected = tabs.contains(_selected) ? _selected! : tabs.first;

    // Initialize display count for progressive rendering
    _displayCount.putIfAbsent(selected, () => _chunkSize);

    // Fetch every tab up front so Equipments / Tasks / … counts show on open.
    final results = <SearchTab, _TabResult>{};
    for (final t in tabs) {
      results[t] = _results(t, tabs);
    }

    if (kIsWeb) return _webLayout(tabs, selected, results);

    return Scaffold(
      backgroundColor: const Color(0xFFF7F9F7),
      body: Stack(
        children: [
          // Same patterned background treatment as the Home screen.
          Positioned.fill(
            child: Opacity(
              opacity: 0.25,
              child: Image.asset(
                'assets/images/home_bg.png',
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                if (!kIsWeb) _header(context),
                if (!kIsWeb) _searchField(),
                _tabBar(tabs, selected, results),
                const SizedBox(height: 8),
                Expanded(child: _tabBody(selected, results[selected]!)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _searchField() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
        elevation: 1,
        shadowColor: Colors.black.withValues(alpha: 0.08),
        child: TextField(
          controller: _controller,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onChanged: _onChanged,
          onSubmitted: _submit,
          style: const TextStyle(fontFamily: 'Montserrat', fontSize: 14),
          decoration: InputDecoration(
            hintText:
                'Search ${kIsWeb ? 'AMCs' : 'companies'}, equipment, tasks, floor, reports, ticket ID…',
            hintStyle: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 14,
              color: Color(0xFF9B9B9B),
            ),
            prefixIcon: const Icon(Icons.search, color: Color(0xFF9B9B9B)),
            suffixIcon: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _controller,
              builder: (context, value, _) => value.text.isEmpty
                  ? const SizedBox.shrink()
                  : IconButton(
                      tooltip: 'Clear',
                      icon: const Icon(Icons.close, color: Color(0xFF9B9B9B)),
                      onPressed: _clear,
                    ),
            ),
            border: InputBorder.none,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
          ),
        ),
      ),
    );
  }

  /// Underline-style tabs (active: green label with a green underline as wide
  /// as the label), each with its match count.
  Widget _tabBar(
    List<SearchTab> tabs,
    SearchTab selected,
    Map<SearchTab, _TabResult> results,
  ) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          for (final tab in tabs)
            Padding(
              padding: const EdgeInsets.only(right: 22),
              child: _tabItem(tab, tab == selected, results[tab]!),
            ),
        ],
      ),
    );
  }

  Widget _tabItem(SearchTab tab, bool active, _TabResult result) {
    final color = active ? _green : const Color(0xFF8A8A8A);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _selected = tab),
      child: IntrinsicWidth(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 6),
            Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  tab.label,
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 15,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    color: color,
                  ),
                ),
                if (!result.loading && !result.failed) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${result.hits.length}',
                      style: TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 6),
            AnimatedOpacity(
              duration: const Duration(milliseconds: 200),
              opacity: active ? 1 : 0,
              child: Container(
                height: 2,
                decoration: BoxDecoration(
                  color: _green,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tabBody(SearchTab tab, _TabResult r) {
    if (r.loading) {
      // Show skeleton loading instead of spinner
      return _buildSkeletonList();
    }
    if (r.failed) {
      return _centerMsg(
        Icons.cloud_off_outlined,
        "Couldn't load ${tab.label.toLowerCase()}",
        'Check your connection and try again.',
        onRetry: r.retry,
      );
    }
    final noun = tab.label.toLowerCase();
    final totalHits = r.hits.length;
    final displayLimit = _displayCount[tab] ?? _chunkSize;
    final displayHits = r.hits.take(displayLimit).toList();
    final hasMore = displayLimit < totalHits;
    
    return RefreshIndicator(
      color: _green,
      onRefresh: r.refresh,
      child: r.hits.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                SizedBox(
                  height: 280,
                  child: _query.isEmpty
                      ? _centerMsg(
                          Icons.inbox_outlined,
                          'No $noun yet',
                          'Nothing to show here.',
                        )
                      : _centerMsg(
                          Icons.search_off,
                          'No matching $noun',
                          'Try a different term.',
                        ),
                ),
              ],
            )
          : NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                // Load more when near the bottom
                if (notification is ScrollUpdateNotification &&
                    hasMore &&
                    notification.metrics.pixels >
                        notification.metrics.maxScrollExtent - 200) {
                  _loadMore(tab, totalHits);
                }
                return false;
              },
              child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                itemCount: displayHits.length + (hasMore ? 1 : 0),
                itemBuilder: (_, i) {
                  if (i >= displayHits.length) {
                    // Loading indicator at the bottom
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Center(
                        child: SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: _green,
                          ),
                        ),
                      ),
                    );
                  }
                  return RepaintBoundary(
                    child: _hitTile(displayHits[i]),
                  );
                },
              ),
            ),
    );
  }

  /// Builds a skeleton loading list for better perceived performance.
  Widget _buildSkeletonList() {
    return ListView.builder(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: 6,
      itemBuilder: (_, i) => _SkeletonCard(index: i),
    );
  }

  Widget _hitTile(_Hit h) {
    return _PressableScale(
      onTap: h.onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: _green.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(h.icon, color: _green, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    h.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF1F1F1F),
                    ),
                  ),
                  if (h.subtitle.isNotEmpty)
                    Text(
                      h.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 12,
                        color: Color(0xFF6B6B6B),
                      ),
                    ),
                ],
              ),
            ),
            if (h.badge != null) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: h.badgeColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  h.badge!,
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: h.badgeColor,
                  ),
                ),
              ),
            ],
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right, size: 18, color: Color(0xFFB0B0B0)),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Web layout: summary tiles acting as tabs, and a card grid of results.
  // ---------------------------------------------------------------------------

  static IconData _webTabIcon(SearchTab tab) => switch (tab) {
        SearchTab.companies => Icons.business_outlined,
        SearchTab.equipments => Icons.precision_manufacturing_outlined,
        SearchTab.tasks => Icons.task_alt,
        SearchTab.reports => Icons.description_outlined,
        SearchTab.serviceEngineers => Icons.engineering_outlined,
      };

  static Color _webTabAccent(SearchTab tab) => switch (tab) {
        SearchTab.companies => const Color(0xFF106220),
        SearchTab.equipments => const Color(0xFF0F766E),
        SearchTab.tasks => const Color(0xFFB7791F),
        SearchTab.reports => const Color(0xFF6A1B9A),
        SearchTab.serviceEngineers => const Color(0xFF2E5AAC),
      };

  Widget _webLayout(
    List<SearchTab> tabs,
    SearchTab selected,
    Map<SearchTab, _TabResult> results,
  ) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7F9F6),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Search field for web
            _webSearchField(),
            const SizedBox(height: 18),
            LayoutBuilder(
              builder: (context, c) {
                const gap = 14.0;
                final perRow = c.maxWidth >= 960
                    ? tabs.length
                    : c.maxWidth >= 760
                        ? math.min(tabs.length, 3)
                        : 2;
                final w = ((c.maxWidth - gap * (perRow - 1)) / perRow)
                    .clamp(0.0, 230.0);
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final tab in tabs)
                      SizedBox(
                        width: w,
                        child: _WebTabTile(
                          label: tab == SearchTab.companies ? 'AMCs' : tab.label,
                          icon: _webTabIcon(tab),
                          accent: _webTabAccent(tab),
                          active: tab == selected,
                          count: results[tab]!.loading || results[tab]!.failed
                              ? null
                              : results[tab]!.hits.length,
                          onTap: () => setState(() => _selected = tab),
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 22),
            Expanded(child: _webTabBody(selected, results[selected]!)),
          ],
        ),
      ),
    );
  }

  Widget _webSearchField() {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      elevation: 0,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFE2E8E3)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: TextField(
          controller: _controller,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onChanged: _onChanged,
          onSubmitted: _submit,
          style: const TextStyle(fontFamily: 'Montserrat', fontSize: 15),
          decoration: InputDecoration(
            hintText:
                'Search by ticket ID, name, location, serial, floor...',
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
            suffixIcon: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _controller,
              builder: (context, value, _) => value.text.isEmpty
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close, color: Color(0xFF9B9B9B), size: 20),
                        onPressed: _clear,
                      ),
                    ),
            ),
            border: InputBorder.none,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          ),
        ),
      ),
    );
  }

  Widget _webTabBody(SearchTab tab, _TabResult r) {
    if (r.loading) {
      // Show skeleton loading grid instead of spinner
      return _buildWebSkeletonGrid();
    }
    final noun = tab == SearchTab.companies ? 'AMCs' : tab.label.toLowerCase();
    if (r.failed) {
      return _centerMsg(
        Icons.cloud_off_outlined,
        "Couldn't load $noun",
        'Check your connection and try again.',
        onRetry: r.retry,
      );
    }
    if (r.hits.isEmpty) {
      return _query.isEmpty
          ? _centerMsg(Icons.inbox_outlined, 'No $noun yet', 'Nothing to show here.')
          : _centerMsg(
              Icons.search_off,
              'No matching $noun',
              'Try a different term.',
            );
    }
    
    final totalHits = r.hits.length;
    final displayLimit = _displayCount[tab] ?? _chunkSize;
    final displayHits = r.hits.take(displayLimit).toList();
    final hasMore = displayLimit < totalHits;
    
    return RefreshIndicator(
      color: _green,
      onRefresh: r.refresh,
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          // Load more when near the bottom
          if (notification is ScrollUpdateNotification &&
              hasMore &&
              notification.metrics.pixels >
                  notification.metrics.maxScrollExtent - 300) {
            _loadMore(tab, totalHits);
          }
          return false;
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            LayoutBuilder(
              builder: (context, c) {
                const gap = 16.0;
                final cols = c.maxWidth >= 960
                    ? 3
                    : c.maxWidth >= 620
                        ? 2
                        : 1;
                return Column(
                  children: [
                    for (var i = 0; i < displayHits.length; i += cols)
                      Padding(
                        padding: const EdgeInsets.only(bottom: gap),
                        child: IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var j = i; j < i + cols; j++) ...[
                                if (j > i) const SizedBox(width: gap),
                                Expanded(
                                  child: j < displayHits.length
                                      ? RepaintBoundary(
                                          child: _WebHitCard(
                                            hit: displayHits[j],
                                            accent: _webTabAccent(tab),
                                          ),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    if (hasMore)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: Center(
                          child: SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: _green,
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Builds a skeleton loading grid for web layout.
  Widget _buildWebSkeletonGrid() {
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        LayoutBuilder(
          builder: (context, c) {
            const gap = 16.0;
            final cols = c.maxWidth >= 960
                ? 3
                : c.maxWidth >= 620
                    ? 2
                    : 1;
            return Column(
              children: [
                for (var i = 0; i < 6; i += cols)
                  Padding(
                    padding: const EdgeInsets.only(bottom: gap),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var j = i; j < i + cols; j++) ...[
                            if (j > i) const SizedBox(width: gap),
                            Expanded(
                              child: j < 6
                                  ? _WebSkeletonCard(index: j)
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _centerMsg(
    IconData icon,
    String title,
    String sub, {
    VoidCallback? onRetry,
  }) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 56, color: Colors.grey.shade400),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: Color(0xFF6B6B6B),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            sub,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 13,
              color: Color(0xFF9B9B9B),
            ),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: onRetry,
              style: OutlinedButton.styleFrom(
                foregroundColor: _green,
                side: const BorderSide(color: _green),
              ),
              child: const Text('Retry'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => context.pop(),
            child: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),
                    blurRadius: 32,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: const Icon(
                Icons.arrow_back,
                size: 20,
                color: Color(0xFF1F1F1F),
              ),
            ),
          ),
          const SizedBox(width: 14),
          const Text(
            'Search',
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1F1F1F),
            ),
          ),
        ],
      ),
    );
  }
}

/// Summary tile used as a tab on web: icon, label and match count. The
/// selected tile is filled with its accent gradient.
class _WebTabTile extends StatefulWidget {
  const _WebTabTile({
    required this.label,
    required this.icon,
    required this.accent,
    required this.active,
    required this.count,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color accent;
  final bool active;

  /// Null while the group is loading or failed.
  final int? count;
  final VoidCallback onTap;

  @override
  State<_WebTabTile> createState() => _WebTabTileState();
}

class _WebTabTileState extends State<_WebTabTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final a = widget.accent;
    final on = widget.active;
    final fg = on ? Colors.white : const Color(0xFF14201A);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 74,
          clipBehavior: Clip.antiAlias,
          transform: Matrix4.translationValues(0, _hover && !on ? -2 : 0, 0),
          decoration: BoxDecoration(
            color: on ? null : Colors.white,
            gradient: on
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [a, Color.lerp(a, Colors.black, 0.25)!],
                  )
                : null,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(
              color: on
                  ? Colors.transparent
                  : _hover
                      ? a.withValues(alpha: 0.45)
                      : const Color(0xFFE2E8E3),
            ),
            boxShadow: [
              BoxShadow(
                color: on
                    ? a.withValues(alpha: 0.30)
                    : Colors.black.withValues(alpha: 0.04),
                blurRadius: on ? 14 : 8,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Stack(
            children: [
              Positioned(
                right: -20,
                top: -20,
                child: Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: on
                        ? Colors.white.withValues(alpha: 0.10)
                        : a.withValues(alpha: 0.06),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: on
                            ? Colors.white.withValues(alpha: 0.18)
                            : a.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Icon(
                        widget.icon,
                        color: on ? Colors.white : a,
                        size: 19,
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          widget.count == null
                              ? SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: on ? Colors.white : a,
                                  ),
                                )
                              : Text(
                                  '${widget.count}',
                                  style: TextStyle(
                                    fontFamily: 'Montserrat',
                                    fontSize: 19,
                                    fontWeight: FontWeight.w800,
                                    height: 1.1,
                                    color: fg,
                                  ),
                                ),
                          const SizedBox(height: 2),
                          Text(
                            widget.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: on
                                  ? Colors.white.withValues(alpha: 0.88)
                                  : const Color(0xFF4B5A50),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One result as a grid card (web): an accent-tinted header with the icon
/// overlapping its edge, then the title and each subtitle part as a tag.
class _WebHitCard extends StatefulWidget {
  const _WebHitCard({required this.hit, required this.accent});
  final _Hit hit;
  final Color accent;

  @override
  State<_WebHitCard> createState() => _WebHitCardState();
}

class _WebHitCardState extends State<_WebHitCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final h = widget.hit;
    final a = widget.accent;
    final parts =
        h.subtitle.split(' • ').where((p) => p.trim().isNotEmpty).toList();
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: h.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          clipBehavior: Clip.antiAlias,
          transform: Matrix4.translationValues(0, _hover ? -3 : 0, 0),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: _hover ? a.withValues(alpha: 0.5) : const Color(0xFFE2E8E3),
            ),
            boxShadow: [
              BoxShadow(
                color: _hover
                    ? a.withValues(alpha: 0.16)
                    : Colors.black.withValues(alpha: 0.04),
                blurRadius: _hover ? 24 : 10,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    height: 64,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          a.withValues(alpha: _hover ? 0.22 : 0.14),
                          a.withValues(alpha: 0.03),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    right: -18,
                    top: -30,
                    child: Container(
                      width: 90,
                      height: 90,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: a.withValues(alpha: 0.08),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 12,
                    right: 14,
                    child: h.badge != null
                        ? Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: h.badgeColor.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Text(
                              h.badge!,
                              style: TextStyle(
                                fontFamily: 'Montserrat',
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: h.badgeColor,
                              ),
                            ),
                          )
                        : AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _hover ? a : Colors.white,
                            ),
                            child: Icon(
                              Icons.arrow_outward_rounded,
                              size: 16,
                              color: _hover ? Colors.white : a,
                            ),
                          ),
                  ),
                  Positioned(
                    left: 18,
                    bottom: -24,
                    child: Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(15),
                        boxShadow: [
                          BoxShadow(
                            color: a.withValues(alpha: 0.18),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Icon(h.icon, color: a, size: 25),
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 34, 18, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      h.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                        color: Color(0xFF14201A),
                      ),
                    ),
                    if (parts.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final p in parts)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: a.withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(7),
                                border: Border.all(
                                  color: a.withValues(alpha: 0.12),
                                ),
                              ),
                              child: Text(
                                p,
                                style: const TextStyle(
                                  fontFamily: 'Montserrat',
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                  color: Color(0xFF3F4D44),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small press-scale wrapper for the result cards.
class _PressableScale extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;

  const _PressableScale({required this.child, required this.onTap});

  @override
  State<_PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<_PressableScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.98 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Skeleton loading card for mobile list view.
class _SkeletonCard extends StatefulWidget {
  final int index;
  const _SkeletonCard({required this.index});

  @override
  State<_SkeletonCard> createState() => _SkeletonCardState();
}

class _SkeletonCardState extends State<_SkeletonCard>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 1200),
      vsync: this,
    )..repeat(reverse: true);
    _animation = Tween<double>(begin: 0.3, end: 0.7).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _animation,
      builder: (context, child) {
        final opacity = _animation.value;
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Color.lerp(
                    const Color(0xFFE8EBE8),
                    const Color(0xFFD0D5D0),
                    opacity,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 14,
                      width: 120 + (widget.index % 3) * 30.0,
                      decoration: BoxDecoration(
                        color: Color.lerp(
                          const Color(0xFFE8EBE8),
                          const Color(0xFFD0D5D0),
                          opacity,
                        ),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      height: 12,
                      width: 180 + (widget.index % 2) * 40.0,
                      decoration: BoxDecoration(
                        color: Color.lerp(
                          const Color(0xFFF0F2F0),
                          const Color(0xFFE0E3E0),
                          opacity,
                        ),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 60,
                height: 22,
                decoration: BoxDecoration(
                  color: Color.lerp(
                    const Color(0xFFF0F2F0),
                    const Color(0xFFE0E3E0),
                    opacity,
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Skeleton loading card for web grid view.
class _WebSkeletonCard extends StatefulWidget {
  final int index;
  const _WebSkeletonCard({required this.index});

  @override
  State<_WebSkeletonCard> createState() => _WebSkeletonCardState();
}

class _WebSkeletonCardState extends State<_WebSkeletonCard>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 1200),
      vsync: this,
    )..repeat(reverse: true);
    _animation = Tween<double>(begin: 0.3, end: 0.7).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _animation,
      builder: (context, child) {
        final opacity = _animation.value;
        return Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFE2E8E3)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 10,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    height: 64,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color.lerp(
                            const Color(0xFFE8EBE8),
                            const Color(0xFFD8DBD8),
                            opacity,
                          )!,
                          const Color(0xFFF5F7F5),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 18,
                    bottom: -24,
                    child: Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: Color.lerp(
                          const Color(0xFFE8EBE8),
                          const Color(0xFFD0D5D0),
                          opacity,
                        ),
                        borderRadius: BorderRadius.circular(15),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 34, 18, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 16,
                      width: 140 + (widget.index % 3) * 20.0,
                      decoration: BoxDecoration(
                        color: Color.lerp(
                          const Color(0xFFE8EBE8),
                          const Color(0xFFD0D5D0),
                          opacity,
                        ),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (var i = 0; i < 2 + (widget.index % 2); i++)
                          Container(
                            height: 24,
                            width: 60 + (i * 20).toDouble(),
                            decoration: BoxDecoration(
                              color: Color.lerp(
                                const Color(0xFFF0F2F0),
                                const Color(0xFFE0E3E0),
                                opacity,
                              ),
                              borderRadius: BorderRadius.circular(7),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
