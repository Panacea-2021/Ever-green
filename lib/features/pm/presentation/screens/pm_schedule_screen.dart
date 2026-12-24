import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/data/evergreen_repository.dart';
import '../../../../core/models/backend_models.dart';
import '../../../../core/router/routes.dart';
import '../../data/pm_due_snapshot.dart';
import '../../data/pm_provider.dart';
import '../../domain/models/pm_schedule.dart';
import '../../domain/pm_occurrences.dart';

/// Upcoming preventive maintenance for all equipment (from each equipment's
/// PM frequency and the PM schedules), plus schedule management: recurring
/// schedules, generating due visits, and reviewing generated visits.
class PmScheduleScreen extends ConsumerStatefulWidget {
  const PmScheduleScreen({super.key});

  @override
  ConsumerState<PmScheduleScreen> createState() => _PmScheduleScreenState();
}

class _PmScheduleScreenState extends ConsumerState<PmScheduleScreen> {
  static const Color _green = Color(0xFF106220);
  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  /// Index into dashboard cards:
  /// [Tomorrow, This Week, This Month, ...frequency cards..., Schedules]
  int _view = kIsWeb ? PmWindow.tomorrow.index : PmWindow.week.index;
  DateTimeRange? _range;
  int _tab = 0; // Schedules view: 0 = Schedules, 1 = Generated visits
  bool _generating = false;
  final Set<String> _busy = {};
  List<int?>? _cachedTileCounts;
  PmDueSources? _cachedTileSources;
  List<PmSchedule>? _cachedTileSchedules;
  List<PmDue>? _cachedUpcomingItems;
  Object? _cachedUpcomingKey;
  Map<PmFrequencyCard, List<PmDue>>? _cachedByCard;
  Object? _cachedByCardKey;

  int get _schedulesIndex => PmWindow.values.length + _frequencyCards.length;
  bool get _schedulesView => _view == _schedulesIndex;
  bool get _isFrequencyView =>
      _view >= PmWindow.values.length && _view < _schedulesIndex;
  PmFrequencyCard? get _selectedFrequency {
    if (!_isFrequencyView) return null;
    final i = _view - PmWindow.values.length;
    if (i < 0 || i >= _frequencyCards.length) return null;
    return _frequencyCards[i];
  }

  @override
  void initState() {
    super.initState();
    // Start loading any data that is not cached yet; cached data shows at once.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(pmDueSourcesProvider);
    });
  }

  /// [pmNextDueByCard] for [sources], memoized per sources and day.
  Map<PmFrequencyCard, List<PmDue>> _nextDueByCard(
    PmDueSources sources,
    DateTime now,
  ) {
    final key = Object.hash(identityHashCode(sources), now.day);
    if (_cachedByCardKey != key || _cachedByCard == null) {
      _cachedByCardKey = key;
      _cachedByCard = pmNextDueByCard(
        equipments: sources.equipments,
        lastVisits: sources.lastVisits,
        today: now,
      );
    }
    return _cachedByCard!;
  }

  static List<PmSchedule> _schedulesFor(
    PmFrequencyCard card,
    List<PmSchedule> schedules,
  ) =>
      schedules
          .where((s) => PmFrequencyCard.forPm(s.frequency) == card)
          .toList()
        ..sort((a, b) => a.nextDue.compareTo(b.nextDue));

  @override
  Widget build(BuildContext context) {
    // Use dedicated web layout
    if (kIsWeb) {
      return _webBuild();
    }

    return Scaffold(
      backgroundColor: Colors.white,
      floatingActionButton: _schedulesView && _tab == 0
          ? FloatingActionButton.extended(
              backgroundColor: _green,
              onPressed: _openAddSheet,
              icon: const Icon(Icons.add, color: Colors.white),
              label: const Text(
                'New Schedule',
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            )
          : null,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _header(),
            _viewTabs(),
            const SizedBox(height: 8),
            Expanded(
              child: _schedulesView
                  ? _schedulesSection()
                  : _isFrequencyView
                      ? _frequencySection()
                      : _upcomingSection(),
            ),
          ],
        ),
      ),
    );
  }

  /// Dedicated web layout for proper rendering.
  Widget _webBuild() {
    const cream = Color(0xFFFBFCFA);
    return Scaffold(
      backgroundColor: cream,
      body: RefreshIndicator(
        color: _green,
        onRefresh: () async {
          if (_schedulesView) {
            await ref.refresh(pmProvider.future);
          } else {
            await _refreshUpcoming();
          }
        },
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(28, 20, 28, 20),
              sliver: SliverToBoxAdapter(child: _webViewTabs()),
            ),
            if (_schedulesView)
              SliverToBoxAdapter(child: _webSchedulesSection())
            else if (_isFrequencyView)
              ..._webFrequencySlivers()
            else
              ..._webUpcomingSlivers(),
            const SliverToBoxAdapter(child: SizedBox(height: 28)),
          ],
        ),
      ),
    );
  }

  /// Web-specific schedules section with proper layout.
  Widget _webSchedulesSection() {
    final async = ref.watch(pmProvider);
    final pm = async.valueOrNull ?? const PmState();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _webGenerateBar(pm.schedules),
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 0, 28, 12),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final tabs = _webScheduleTabs(
                pm.schedules.length,
                pm.generated.length,
                maxWidth: constraints.maxWidth,
              );
              final addButton = _webNewScheduleButton();
              if (constraints.maxWidth < 620) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(alignment: Alignment.centerLeft, child: tabs),
                    const SizedBox(height: 12),
                    Align(alignment: Alignment.centerRight, child: addButton),
                  ],
                );
              }
              return Row(
                children: [
                  tabs,
                  const Spacer(),
                  addButton,
                ],
              );
            },
          ),
        ),
        if (async.hasError)
          _empty(
            'Could not load schedules',
            '${async.error}',
            onRetry: () => ref.invalidate(pmProvider),
          )
        else if (!async.hasValue)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: CircularProgressIndicator(color: _green)),
          )
        else if (_tab == 0 && pm.schedules.isEmpty)
          _webEmptySchedules()
        else if (_tab == 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 6, 28, 24),
            child: LayoutBuilder(
              builder: (context, c) => _webGrid(
                c.maxWidth,
                [
                  for (final s in ([
                    ...pm.schedules
                  ]..sort((a, b) => a.nextDue.compareTo(b.nextDue))))
                    _scheduleCard(s)
                ],
              ),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 6, 28, 24),
            child: LayoutBuilder(
              builder: (context, c) => _webGrid(
                c.maxWidth,
                [for (final g in pm.generated) _generatedCard(g)],
              ),
            ),
          ),
      ],
    );
  }

  Widget _webScheduleTabs(
    int schedules,
    int generated, {
    required double maxWidth,
  }) {
    Widget tab(String label, int index) {
      final selected = _tab == index;
      return Expanded(
        child: Material(
          color: selected ? _green : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            onTap: () => setState(() => _tab = index),
            borderRadius: BorderRadius.circular(10),
            hoverColor: Colors.transparent,
            highlightColor: Colors.transparent,
            splashFactory: NoSplash.splashFactory,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              child: Center(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: selected ? Colors.white : const Color(0xFF545454),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      width: maxWidth < 420 ? maxWidth : 420,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F4F1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _webLine),
      ),
      child: Row(
        children: [
          tab('Schedules ($schedules)', 0),
          const SizedBox(width: 4),
          tab('Visits ($generated)', 1),
        ],
      ),
    );
  }

  Widget _webNewScheduleButton() {
    return SizedBox(
      height: 44,
      child: FilledButton.icon(
        onPressed: _openAddSheet,
        icon: const Icon(Icons.add_rounded, size: 19),
        label: const Text('New Schedule'),
        style: FilledButton.styleFrom(
          backgroundColor: _green,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontFamily: 'Montserrat',
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _webEmptySchedules() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final contentHeight = (constraints.maxHeight - 24)
            .clamp(180.0, double.infinity)
            .toDouble();
        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(28, 0, 28, 24),
          children: [
            SizedBox(
              height: contentHeight,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 22,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: _webLine),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.035),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            color: _green.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: const Icon(
                            Icons.build_circle_outlined,
                            size: 30,
                            color: _green,
                          ),
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'No schedules yet',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1F1F1F),
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Add one with the button below.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 13,
                            color: Color(0xFF6B6B6B),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// Underline tabs (same style as the task board status tabs).
  Widget _viewTabs() {
    final labels = [
      for (final w in PmWindow.values) w.label,
      for (final f in _frequencyCards) f.label,
      'Schedules',
    ];
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: kIsWeb ? 28 : 16),
        itemCount: labels.length,
        separatorBuilder: (_, __) => const SizedBox(width: 22),
        itemBuilder: (_, i) {
          final sel = _view == i && (_range == null || i == _schedulesIndex);
          return GestureDetector(
            onTap: () => setState(() {
              _view = i;
              if (i < PmWindow.values.length || _isFrequencyView) _range = null;
            }),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  labels[i],
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 14,
                    fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                    color: sel ? _green : const Color(0xFF8A8A8A),
                  ),
                ),
                const SizedBox(height: 6),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  height: 3,
                  width: sel ? 24 : 0,
                  decoration: BoxDecoration(
                    color: _green,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  static const _webTileMeta = [
    (Icons.event_outlined, Color(0xFF106220)),
    (Icons.date_range_outlined, Color(0xFF1565C0)),
    (Icons.calendar_month_outlined, Color(0xFF6A4BC4)),
    (Icons.today_outlined, Color(0xFF2E7D32)),
    (Icons.view_week_outlined, Color(0xFF00838F)),
    (Icons.repeat_outlined, Color(0xFF0F766E)),
    (Icons.calendar_view_month_outlined, Color(0xFF5E35B1)),
    (Icons.event_note_outlined, Color(0xFF7C3AED)),
    (Icons.timelapse_outlined, Color(0xFF0284C7)),
    (Icons.date_range_rounded, Color(0xFFB45309)),
    (Icons.calendar_today_outlined, Color(0xFFBE185D)),
    (Icons.event_repeat_outlined, Color(0xFFE08600)),
  ];

  static const List<PmFrequencyCard> _frequencyCards = PmFrequencyCard.values;

  /// View selector as filter tiles with the number due in each (web).
  Widget _webViewTabs() {
    final labels = [
      for (final w in PmWindow.values) w.label,
      for (final f in _frequencyCards) f.label,
      'Schedules',
    ];
    final sources = ref.watch(pmDueBoardProvider).valueOrNull;
    final schedules = ref.watch(pmProvider).valueOrNull?.schedules;
    final now = DateTime.now();
    // Memoized so tab switches and hovers don't re-run computePmDue.
    if (_cachedTileSources != sources ||
        _cachedTileSchedules != schedules ||
        _cachedTileCounts?.length != labels.length) {
      _cachedTileSources = sources;
      _cachedTileSchedules = schedules;
      final scheduleList = schedules ?? sources?.schedules;
      final byCard = sources == null ? null : _nextDueByCard(sources, now);
      _cachedTileCounts = [
        for (final w in PmWindow.values)
          if (sources == null)
            null
          else
            computePmDue(
              equipments: sources.equipments,
              schedules: sources.schedules,
              lastVisits: sources.lastVisits,
              from: w.range(now).$1,
              to: w.range(now).$2,
              today: now,
              includeOverdue: w.includesOverdue,
            ).length,
        for (final f in _frequencyCards)
          byCard == null
              ? null
              : byCard[f]!.length +
                  _schedulesFor(f, scheduleList ?? const []).length,
        scheduleList?.length,
      ];
    }
    final counts = _cachedTileCounts!;

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 700
            ? 5
            : constraints.maxWidth >= 480
                ? 3
                : constraints.maxWidth >= 340
                    ? 2
                    : 1;
        const gap = 10.0;
        const tileHeight = 60.0;
        final tileWidth =
            (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Column(
          children: [
            for (var i = 0; i < labels.length; i += columns)
              Padding(
                padding: EdgeInsets.only(
                  bottom: i + columns < labels.length ? gap : 0,
                ),
                child: Row(
                  children: [
                    for (var j = i; j < i + columns; j++) ...[
                      if (j > i) const SizedBox(width: gap),
                      SizedBox(
                        width: tileWidth,
                        height: tileHeight,
                        child: j < labels.length
                            ? _buildWebTile(j, labels, counts, tileWidth)
                            : null,
                      ),
                    ],
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildWebTile(
    int index,
    List<String> labels,
    List<int?> counts,
    double tileWidth,
  ) {
    return SizedBox(
      width: tileWidth,
      child: _webViewTile(
        label: labels[index],
        count: counts[index],
        icon: _webTileMeta[index].$1,
        color: _webTileMeta[index].$2,
        selected:
            _view == index && (_range == null || index == _schedulesIndex),
        onTap: () => setState(() {
          _view = index;
          if (index < PmWindow.values.length ||
              index == _schedulesIndex ||
              (index >= PmWindow.values.length && index < _schedulesIndex)) {
            _range = null;
          }
        }),
      ),
    );
  }

  Widget _webViewTile({
    required String label,
    required int? count,
    required IconData icon,
    required Color color,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final bg = selected ? color.withValues(alpha: 0.08) : Colors.white;
    final border =
        selected ? color.withValues(alpha: 0.45) : const Color(0xFFE5EBE6);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        hoverColor: color.withValues(alpha: 0.04),
        splashColor: color.withValues(alpha: 0.08),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: border, width: selected ? 1.4 : 1),
            boxShadow: [
              BoxShadow(
                color: selected
                    ? color.withValues(alpha: 0.14)
                    : Colors.black.withValues(alpha: 0.04),
                blurRadius: selected ? 12 : 6,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      color.withValues(alpha: 0.18),
                      color.withValues(alpha: 0.08),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: color.withValues(alpha: 0.12)),
                ),
                child: Icon(icon, size: 16, color: color),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      count == null ? '--' : '$count',
                      style: TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 17,
                        height: 1.0,
                        fontWeight: FontWeight.w800,
                        color: selected ? color : const Color(0xFF16261D),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: selected
                            ? color.withValues(alpha: 0.9)
                            : const Color(0xFF66756D),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  color: selected ? color : Colors.transparent,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? color : const Color(0xFFD7E2DA),
                  ),
                ),
                child: Icon(
                  Icons.check,
                  size: 10,
                  color: selected ? Colors.white : Colors.transparent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static const _webLine = Color(0xFFE2E8E3);

  /// Day heading above a group of due cards (web).
  Widget _webSectionHeader(String text) {
    final color = text == 'Overdue'
        ? const Color(0xFFD32F2F)
        : text == 'Today'
            ? const Color(0xFFE08600)
            : _green;
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 14),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(10, 6, 14, 6),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: color.withValues(alpha: 0.25)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  text == 'Overdue'
                      ? Icons.error_outline
                      : Icons.event_note_outlined,
                  size: 15,
                  color: color,
                ),
                const SizedBox(width: 7),
                Text(
                  text,
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          const Expanded(child: Divider(color: _webLine, height: 1)),
        ],
      ),
    );
  }

  /// Lays [cards] out in rows of equal-height columns (web).
  Widget _webGrid(double width, List<Widget> cards) {
    final cols = _webColumns(width);
    return Column(
      children: [
        for (var i = 0; i < cards.length; i += cols)
          _webGridRow(
            cards.sublist(i, i + cols > cards.length ? cards.length : i + cols),
            cols,
          ),
      ],
    );
  }

  static int _webColumns(double width) => width >= 1050
      ? 3
      : width >= 680
          ? 2
          : 1;

  /// One row of up to [cols] equal-height cards (web).
  Widget _webGridRow(List<Widget> cards, int cols) {
    const gap = 16.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: gap),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var j = 0; j < cols; j++) ...[
              if (j > 0) const SizedBox(width: gap),
              Expanded(
                child: j < cards.length
                    ? _WebLift(child: cards[j])
                    : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// A scrollable grid of [cards] filling the available width (web).
  Widget _webGridList(List<Widget> cards, {double bottom = 24}) {
    return LayoutBuilder(
      builder: (context, c) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(28, 6, 28, bottom),
        children: [_webGrid(c.maxWidth - 56, cards)],
      ),
    );
  }

  /// Equipment (by the frequency chosen on Add Equipment) and PM schedules
  /// for the selected frequency card, from the backend data.
  ({
    PmFrequencyCard card,
    List<PmSchedule> schedules,
    List<PmDue> machines,
    AsyncValue<PmDueSources> sourcesAsync,
  })? _frequencyData() {
    final card = _selectedFrequency;
    if (card == null) return null;
    final sourcesAsync = ref.watch(pmDueBoardProvider);
    final sources = sourcesAsync.valueOrNull;
    final allSchedules = ref.watch(pmProvider).valueOrNull?.schedules ??
        sources?.schedules ??
        const <PmSchedule>[];
    return (
      card: card,
      schedules: _schedulesFor(card, allSchedules),
      machines: sources == null
          ? const <PmDue>[]
          : _nextDueByCard(sources, DateTime.now())[card]!,
      sourcesAsync: sourcesAsync,
    );
  }

  List<Widget> _webFrequencySlivers() {
    final data = _frequencyData();
    if (data == null) return const [];
    final now = DateTime.now();
    final title = data.card.label;
    final loaded = data.sourcesAsync.hasValue;
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 0, 28, 10),
          child: Text(
            loaded
                ? '$title maintenance (${data.machines.length + data.schedules.length})'
                : '$title maintenance',
            style: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1A1A1A),
            ),
          ),
        ),
      ),
      if (data.schedules.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 0, 28, 8),
            child: LayoutBuilder(
              builder: (context, c) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _webSectionHeader('PM schedules (${data.schedules.length})'),
                  _webGrid(c.maxWidth, [
                    for (final s in data.schedules) _scheduleCard(s),
                  ]),
                ],
              ),
            ),
          ),
        ),
      if (!loaded && data.sourcesAsync.hasError)
        SliverToBoxAdapter(
          child: _empty(
            'Could not load equipment',
            '${data.sourcesAsync.error}',
            onRetry: () => ref.invalidate(equipmentsProvider(null)),
          ),
        )
      else if (!loaded)
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: CircularProgressIndicator(color: _green)),
          ),
        )
      else if (data.machines.isEmpty && data.schedules.isEmpty)
        SliverToBoxAdapter(
          child: _empty(
            '$title maintenance',
            'No equipment or PM schedules use $title.',
          ),
        )
      else if (data.machines.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: _webSectionHeader('Equipment (${data.machines.length})'),
          ),
        ),
        _webDueSliver(data.machines, now),
      ],
    ];
  }

  Widget _frequencySection() {
    final data = _frequencyData();
    if (data == null) return const SizedBox.shrink();
    final now = DateTime.now();
    final title = data.card.label;
    final loaded = data.sourcesAsync.hasValue;
    final count = data.machines.length + data.schedules.length;
    final rows = <Object>[
      if (data.schedules.isNotEmpty) 'PM schedules (${data.schedules.length})',
      ...data.schedules,
      if (data.machines.isNotEmpty) 'Equipment (${data.machines.length})',
      ...data.machines,
    ];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '$title maintenance',
                  style: const TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1A1A1A),
                  ),
                ),
              ),
              if (loaded)
                Text(
                  '$count',
                  style: const TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _green,
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            color: _green,
            onRefresh: _refreshUpcoming,
            child: !loaded && data.sourcesAsync.hasError
                ? _empty(
                    'Could not load equipment',
                    '${data.sourcesAsync.error}',
                    onRetry: () => ref.invalidate(equipmentsProvider(null)),
                  )
                : !loaded
                    ? const Center(
                        child: CircularProgressIndicator(color: _green),
                      )
                    : rows.isEmpty
                        ? _empty(
                            '$title maintenance',
                            'No equipment or PM schedules use $title.',
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 80),
                            itemCount: rows.length,
                            itemBuilder: (_, i) {
                              final row = rows[i];
                              if (row is String) {
                                return Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(2, 8, 0, 8),
                                  child: Text(
                                    row,
                                    style: const TextStyle(
                                      fontFamily: 'Montserrat',
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF545454),
                                    ),
                                  ),
                                );
                              }
                              if (row is PmSchedule) return _scheduleCard(row);
                              return _dueCard(row as PmDue, now);
                            },
                          ),
          ),
        ),
      ],
    );
  }

  Widget _schedulesSection() {
    final async = ref.watch(pmProvider);
    final pm = async.valueOrNull ?? const PmState();
    return Column(
      children: [
        _generateBar(pm.schedules),
        _tabs(pm.schedules.length, pm.generated.length),
        const SizedBox(height: 4),
        Expanded(
          child: async.hasValue
              ? RefreshIndicator(
                  color: _green,
                  onRefresh: () => ref.refresh(pmProvider.future),
                  child: _tab == 0
                      ? _schedulesList(pm.schedules)
                      : _generatedList(pm.generated),
                )
              : async.hasError
                  ? _empty(
                      'Could not load schedules',
                      '${async.error}',
                      onRetry: () => ref.invalidate(pmProvider),
                    )
                  : const Center(
                      child: CircularProgressIndicator(color: _green),
                    ),
        ),
      ],
    );
  }

  /// The due list for the selected window or date range, memoized so
  /// rebuilds (hover, scroll) don't re-run [computePmDue].
  List<PmDue> _upcomingItems(PmDueSources sources, DateTime now) {
    final window = PmWindow.values[_view];
    final range = _range;
    final key = Object.hash(
      identityHashCode(sources),
      _view,
      range?.start,
      range?.end,
      now.day,
    );
    if (_cachedUpcomingKey != key || _cachedUpcomingItems == null) {
      final (from, to) =
          range == null ? window.range(now) : (range.start, range.end);
      _cachedUpcomingKey = key;
      _cachedUpcomingItems = computePmDue(
        equipments: sources.equipments,
        schedules: sources.schedules,
        lastVisits: sources.lastVisits,
        from: from,
        to: to,
        today: now,
        includeOverdue: range == null && window.includesOverdue,
      );
    }
    return _cachedUpcomingItems!;
  }

  /// The web due list as slivers, so only the cards on screen are built:
  /// a month can hold thousands of visits.
  List<Widget> _webUpcomingSlivers() {
    final sources = ref.watch(pmDueBoardProvider).valueOrNull;
    final now = DateTime.now();
    final items = sources == null ? null : _upcomingItems(sources, now);
    if (items == null || items.isEmpty) {
      return [SliverToBoxAdapter(child: _upcomingSection())];
    }
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _rangeRow(items.length, true),
        ),
      ),
      _webDueSliver(items, now),
    ];
  }

  /// [items] as day-grouped card rows, built only as they scroll into view.
  Widget _webDueSliver(List<PmDue> items, DateTime now) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(28, 4, 28, 24),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          final cols = _webColumns(constraints.crossAxisExtent);
          final rows = <Object>[];
          String? lastHeader;
          var row = <PmDue>[];
          void flush() {
            if (row.isNotEmpty) rows.add(row);
            row = <PmDue>[];
          }

          for (final item in items) {
            final header =
                item.overdue ? 'Overdue' : _dayHeader(item.dueDate, now);
            if (header != lastHeader) {
              flush();
              rows.add(header);
              lastHeader = header;
            }
            row.add(item);
            if (row.length == cols) flush();
          }
          flush();
          return SliverList.builder(
            itemCount: rows.length,
            itemBuilder: (_, i) {
              final r = rows[i];
              if (r is String) return _webSectionHeader(r);
              return _webGridRow(
                [for (final d in r as List<PmDue>) _webDueCard(d, now)],
                cols,
              );
            },
          );
        },
      ),
    );
  }

  Widget _upcomingSection() {
    final async = ref.watch(pmDueBoardProvider);
    final now = DateTime.now();
    final sources = async.valueOrNull;
    // While sources are loading, show a spinner.
    if (sources == null) {
      _cachedUpcomingItems = null;
      _cachedUpcomingKey = null;
      if (kIsWeb) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _rangeRow(0, false),
            const SizedBox(height: 20),
            if (async.hasError)
              _empty('Could not load equipment', '${async.error}',
                  onRetry: () => ref.invalidate(equipmentsProvider(null)))
            else
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(child: CircularProgressIndicator(color: _green)),
              ),
          ],
        );
      }
      return Column(
        children: [
          _rangeRow(0, false),
          const SizedBox(height: 8),
          Expanded(
            child: async.hasError
                ? _empty(
                    'Could not load equipment',
                    '${async.error}',
                    onRetry: () => ref.invalidate(equipmentsProvider(null)),
                  )
                : const Center(child: CircularProgressIndicator(color: _green)),
          ),
        ],
      );
    }

    final items = _upcomingItems(sources, now);
    if (kIsWeb) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _rangeRow(items.length, sources != null),
          const SizedBox(height: 8),
          _upcomingList(items, now),
        ],
      );
    }
    return Column(
      children: [
        _rangeRow(items.length, sources != null),
        const SizedBox(height: 8),
        Expanded(
          child: RefreshIndicator(
            color: _green,
            onRefresh: _refreshUpcoming,
            child: _upcomingList(items, now),
          ),
        ),
      ],
    );
  }

  Future<void> _refreshUpcoming() {
    ref.invalidate(equipmentsProvider(null));
    ref.invalidate(tasksProvider);
    ref.invalidate(pmProvider);
    return ref.read(pmDueSourcesProvider.future);
  }

  /// Date-range chip (same outlined chip style as the audit log filters).
  Widget _rangeRow(int count, bool loaded) {
    if (kIsWeb) return _webRangeRow(count, loaded);
    final range = _range;
    final selected = range != null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kIsWeb ? 28 : 16),
      child: Row(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _pickRange,
            child: Container(
              height: 34,
              padding: EdgeInsets.only(left: 14, right: selected ? 6 : 14),
              decoration: BoxDecoration(
                color: selected ? _green.withValues(alpha: 0.12) : Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: selected ? _green : _green.withValues(alpha: 0.2),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.calendar_today,
                    size: 12,
                    color: selected ? _green : Colors.black45,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    selected
                        ? '${_short(range.start)} – ${_short(range.end)}'
                        : 'Pick dates',
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: selected ? _green : Colors.black54,
                    ),
                  ),
                  if (selected)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _range = null),
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(Icons.close, size: 14, color: _green),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const Spacer(),
          if (loaded)
            Text(
              '$count due',
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF6B6B6B),
              ),
            ),
        ],
      ),
    );
  }

  Widget _webRangeRow(int count, bool loaded) {
    final range = _range;
    final selected = range != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 2, 28, 6),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 480;
          final dateLabel = Text(
            selected
                ? '${_short(range.start)} – ${_short(range.end)}'
                : 'Pick dates',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : const Color(0xFF14201A),
            ),
          );
          final datePicker = MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _pickRange,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                height: 40,
                padding: EdgeInsets.only(left: 14, right: selected ? 8 : 16),
                decoration: BoxDecoration(
                  color: selected ? _green : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: selected ? _green : _webLine),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.calendar_month_outlined,
                      size: 17,
                      color: selected ? Colors.white : _green,
                    ),
                    const SizedBox(width: 8),
                    if (compact) Flexible(child: dateLabel) else dateLabel,
                    if (selected) ...[
                      const SizedBox(width: 6),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => _range = null),
                        child: Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.2),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.close,
                            size: 13,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
          final countBadge = Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: _green.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: _green.withValues(alpha: 0.2)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.build_outlined, size: 14, color: _green),
                const SizedBox(width: 6),
                Text(
                  '$count due',
                  style: const TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: _green,
                  ),
                ),
              ],
            ),
          );

          if (compact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: constraints.maxWidth),
                    child: datePicker,
                  ),
                ),
                if (loaded)
                  Align(
                    alignment: Alignment.centerRight,
                    child: countBadge,
                  ),
              ],
            );
          }

          return Row(
            children: [
              datePicker,
              const Spacer(),
              if (loaded) countBadge,
            ],
          );
        },
      ),
    );
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(today.year - 1, today.month, today.day),
      lastDate: DateTime(today.year + 3, today.month, today.day),
      initialDateRange: _range ??
          DateTimeRange(
            start: today,
            end: DateTime(today.year, today.month, today.day + 30),
          ),
      helpText: 'Maintenance due between',
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: const ColorScheme.light(
            primary: _green,
            onPrimary: Colors.white,
            onSurface: Color(0xFF1C2B20),
          ),
        ),
        child: child!,
      ),
    );
    if (picked != null && mounted) setState(() => _range = picked);
  }

  Widget _upcomingList(List<PmDue> items, DateTime now) {
    if (items.isEmpty) {
      return _scrollable(
        _empty(
          'No maintenance due',
          _range == null
              ? 'Nothing is scheduled in this period.'
              : 'Nothing is scheduled between these dates.',
        ),
      );
    }
    if (kIsWeb) {
      final groups = <String, List<PmDue>>{};
      for (final item in items) {
        final header = item.overdue ? 'Overdue' : _dayHeader(item.dueDate, now);
        groups.putIfAbsent(header, () => []).add(item);
      }
      return Padding(
        padding: const EdgeInsets.fromLTRB(28, 4, 28, 24),
        child: LayoutBuilder(
          builder: (context, c) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final g in groups.entries) ...[
                _webSectionHeader(g.key),
                _webGrid(
                  c.maxWidth,
                  [for (final d in g.value) _webDueCard(d, now)],
                ),
              ],
            ],
          ),
        ),
      );
    }
    final rows = <Object>[];
    String? lastHeader;
    for (final item in items) {
      final header = item.overdue ? 'Overdue' : _dayHeader(item.dueDate, now);
      if (header != lastHeader) {
        rows.add(header);
        lastHeader = header;
      }
      rows.add(item);
    }
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      itemCount: rows.length,
      itemBuilder: (_, i) {
        final row = rows[i];
        if (row is String) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(2, 8, 0, 8),
            child: Text(
              row,
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: row == 'Overdue'
                    ? const Color(0xFFD32F2F)
                    : const Color(0xFF545454),
              ),
            ),
          );
        }
        return _dueCard(row as PmDue, now);
      },
    );
  }

  Widget _dueCard(PmDue d, DateTime now) {
    final today = d.isToday(now);
    final (String dueText, Color dueBg, Color dueFg) = d.overdue
        ? (
            'Overdue · ${_fmt(d.dueDate)}',
            const Color(0xFFFDE8E8),
            const Color(0xFFD32F2F)
          )
        : today
            ? ('Due today', const Color(0xFFFFF3E0), const Color(0xFFE08600))
            : ('Due ${_fmt(d.dueDate)}', const Color(0xFFEBF0EA), _green);
    final subtitle = [d.companyName, d.location]
        .where((v) => v.trim().isNotEmpty)
        .join(' · ');
    return GestureDetector(
      onTap: d.equipmentId == null ? null : () => _openEquipment(d),
      child: Container(
        margin: kIsWeb ? EdgeInsets.zero : const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(kIsWeb ? 18 : 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: d.overdue || today
              ? Border.all(color: dueFg.withValues(alpha: 0.35))
              : kIsWeb
                  ? Border.all(color: _webLine)
                  : null,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: d.overdue || today ? dueBg : const Color(0xFFEBF0EA),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.build_outlined,
                color: d.overdue || today ? dueFg : _green,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    d.equipmentName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1F1F1F),
                    ),
                  ),
                  if (subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 12,
                        color: Color(0xFF6B6B6B),
                      ),
                    ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      _pill(
                        d.frequencyLabel,
                        const Color(0xFFEAF2FF),
                        const Color(0xFF1565C0),
                      ),
                      _pill(dueText, dueBg, dueFg),
                    ],
                  ),
                ],
              ),
            ),
            if (d.equipmentId != null)
              const Icon(Icons.chevron_right, color: Color(0xFFB0B0B0)),
          ],
        ),
      ),
    );
  }

  Widget _webDueCard(PmDue d, DateTime now) {
    final today = d.isToday(now);
    final (String dueText, Color dueBg, Color dueFg) = d.overdue
        ? (
            'Overdue · ${_fmt(d.dueDate)}',
            const Color(0xFFFDE8E8),
            const Color(0xFFD32F2F)
          )
        : today
            ? ('Due today', const Color(0xFFFFF3E0), const Color(0xFFE08600))
            : ('Due ${_fmt(d.dueDate)}', const Color(0xFFEBF0EA), _green);
    final subtitle = [d.companyName, d.location]
        .where((v) => v.trim().isNotEmpty)
        .join(' · ');
    final canOpen = d.equipmentId != null;
    return MouseRegion(
      cursor: canOpen ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: canOpen ? () => _openEquipment(d) : null,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _webLine),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 14,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 4, color: dueFg),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                  child: Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: dueBg,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child:
                            Icon(Icons.build_outlined, color: dueFg, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              d.equipmentName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'Montserrat',
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF14201A),
                              ),
                            ),
                            if (subtitle.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Row(
                                children: [
                                  Icon(
                                    Icons.location_on_outlined,
                                    size: 13,
                                    color: Colors.black.withValues(alpha: 0.4),
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      subtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: 'Montserrat',
                                        fontSize: 12,
                                        color: Color(0xFF6B6B6B),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            const SizedBox(height: 7),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                _pill(
                                  d.frequencyLabel,
                                  const Color(0xFFEAF2FF),
                                  const Color(0xFF1565C0),
                                ),
                                _pill(dueText, dueBg, dueFg),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (canOpen) ...[
                        const SizedBox(width: 10),
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: dueFg.withValues(alpha: 0.08),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: dueFg,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openEquipment(PmDue d) {
    final e = d.equipment;
    context.push(
      '${Routes.equipmentDetails}/${d.equipmentId}',
      extra: {
        'equipmentName': d.equipmentName,
        'location': e?.location,
        'imageUrl': e?.imageUrl,
        'make': e?.make,
        'model': e?.model,
        'serialNumber': e?.serialNumber,
        'companyId': (e?.companyId ?? e?.company?.id)?.toString(),
        'companyName': d.companyName.isEmpty ? null : d.companyName,
      },
    );
  }

  String _dayHeader(DateTime d, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    if (d == today) return 'Today';
    if (d == DateTime(today.year, today.month, today.day + 1)) {
      return 'Tomorrow';
    }
    return '${_weekdays[d.weekday - 1]}, ${_short(d)}';
  }

  String _short(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')} ${_months[d.month - 1]}'
      '${d.year == DateTime.now().year ? '' : ' ${d.year}'}';

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => context.pop(),
            child: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: Colors.grey.shade100,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.arrow_back,
                size: 20,
                color: Color(0xFF1F1F1F),
              ),
            ),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Text(
              'PM Schedule',
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: Color(0xFF1F1F1F),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _generateBar(List<PmSchedule> schedules) {
    final dueCount = schedules.where((s) => s.isDue()).length;
    return Padding(
      padding: kIsWeb
          ? const EdgeInsets.fromLTRB(28, 0, 28, 14)
          : const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Container(
        padding: kIsWeb
            ? const EdgeInsets.symmetric(horizontal: 18, vertical: 14)
            : const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: kIsWeb ? Colors.white : const Color(0xFFEBF0EA),
          borderRadius: BorderRadius.circular(kIsWeb ? 16 : 14),
          border: kIsWeb ? Border.all(color: _webLine) : null,
          boxShadow: kIsWeb
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.03),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: Row(
          children: [
            const Icon(Icons.autorenew, color: _green),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                dueCount == 0
                    ? 'No visits due right now'
                    : '$dueCount schedule${dueCount == 1 ? '' : 's'} due for a visit',
                style: const TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF125420),
                ),
              ),
            ),
            ElevatedButton(
              onPressed: dueCount == 0 || _generating ? null : _generateNow,
              style: ElevatedButton.styleFrom(
                backgroundColor: _green,
                disabledBackgroundColor: Colors.grey.shade300,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              ),
              child: const Text(
                'Generate',
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _webGenerateBar(List<PmSchedule> schedules) {
    final dueCount = schedules.where((s) => s.isDue()).length;
    final compact = MediaQuery.sizeOf(context).width < 480;
    final status = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: _green.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(Icons.autorenew, color: _green, size: 18),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            dueCount == 0
                ? 'No visits due right now'
                : '$dueCount schedule${dueCount == 1 ? '' : 's'} due for a visit',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Color(0xFF125420),
            ),
          ),
        ),
      ],
    );
    final generateButton = ElevatedButton(
      onPressed: dueCount == 0 || _generating ? null : _generateNow,
      style: ElevatedButton.styleFrom(
        backgroundColor: _green,
        disabledBackgroundColor: Colors.grey.shade300,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        minimumSize: const Size(0, 40),
      ),
      child: const Text(
        'Generate',
        style: TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 0, 28, 12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _webLine),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.025),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: compact
            ? Column(
                children: [
                  Center(child: status),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: generateButton,
                  ),
                ],
              )
            : Row(
                children: [
                  Expanded(child: Center(child: status)),
                  const SizedBox(width: 12),
                  generateButton,
                ],
              ),
      ),
    );
  }

  Widget _tabs(int schedules, int generated) {
    Widget tab(String label, int index) {
      final selected = _tab == index;
      return Expanded(
        child: GestureDetector(
          onTap: () => setState(() => _tab = index),
          child: Container(
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: selected ? _green : Colors.grey.shade100,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white : const Color(0xFF545454),
              ),
            ),
          ),
        ),
      );
    }

    final row = Row(
      children: [
        tab('Schedules ($schedules)', 0),
        const SizedBox(width: 10),
        tab('Visits ($generated)', 1),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kIsWeb ? 28 : 16),
      child: kIsWeb
          ? Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(width: 380, child: row),
            )
          : row,
    );
  }

  Widget _schedulesList(List<PmSchedule> schedules) {
    if (schedules.isEmpty) {
      return _scrollable(
        _empty('No schedules yet', 'Add one with the button below.'),
      );
    }
    final sorted = [...schedules]
      ..sort((a, b) => a.nextDue.compareTo(b.nextDue));
    if (kIsWeb) {
      return _webGridList(
        [for (final s in sorted) _scheduleCard(s)],
        bottom: 90,
      );
    }
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
      itemCount: sorted.length,
      itemBuilder: (_, i) => _scheduleCard(sorted[i]),
    );
  }

  Widget _scheduleCard(PmSchedule s) {
    final due = s.isDue();
    return GestureDetector(
      onLongPress: _busy.contains(s.id) ? null : () => _confirmDelete(s),
      child: Container(
        margin: kIsWeb ? EdgeInsets.zero : const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(kIsWeb ? 18 : 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: kIsWeb ? Border.all(color: _webLine) : null,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: const Color(0xFFEBF0EA),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.build_outlined, color: _green),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.equipmentName,
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1F1F1F),
                    ),
                  ),
                  Text(
                    s.companyName,
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 12,
                      color: Color(0xFF6B6B6B),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      _pill(
                        s.frequency.label,
                        const Color(0xFFEAF2FF),
                        const Color(0xFF1565C0),
                      ),
                      const SizedBox(width: 6),
                      _pill(
                        due ? 'Due now' : 'Next ${_fmt(s.nextDue)}',
                        due ? const Color(0xFFFDE8E8) : const Color(0xFFEBF0EA),
                        due ? const Color(0xFFD32F2F) : _green,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Switch(
              value: s.active,
              activeThumbColor: _green,
              onChanged: _busy.contains(s.id) ? null : (_) => _toggleActive(s),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleActive(PmSchedule s) async {
    final id = int.tryParse(s.id);
    if (id == null) return;
    setState(() => _busy.add(s.id));
    try {
      await ref.read(pmApiProvider).update(id, isActive: !s.active);
      ref.invalidate(pmProvider);
    } catch (e) {
      _snack('$e', error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(s.id));
    }
  }

  Future<void> _confirmDelete(PmSchedule s) async {
    final id = int.tryParse(s.id);
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          'Delete schedule?',
          style:
              TextStyle(fontFamily: 'Montserrat', fontWeight: FontWeight.w600),
        ),
        content: Text(
          '${s.equipmentName} — ${s.companyName}',
          style: const TextStyle(fontFamily: 'Montserrat'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Delete',
              style: TextStyle(color: Color(0xFFD32F2F)),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy.add(s.id));
    try {
      await ref.read(pmApiProvider).delete(id);
      ref.invalidate(pmProvider);
    } catch (e) {
      _snack('$e', error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(s.id));
    }
  }

  void _snack(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? Colors.red.shade400 : _green,
      ),
    );
  }

  Widget _scrollable(Widget child) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: SizedBox(
          width: constraints.maxWidth,
          height: constraints.maxHeight,
          child: child,
        ),
      ),
    );
  }

  Widget _generatedList(List<PmGeneratedTask> tasks) {
    if (tasks.isEmpty) {
      return _scrollable(
        _empty(
          'No visits generated yet',
          'Tap Generate when schedules are due.',
        ),
      );
    }
    if (kIsWeb) {
      return _webGridList([for (final t in tasks) _generatedCard(t)]);
    }
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: tasks.length,
      itemBuilder: (_, i) => _generatedCard(tasks[i]),
    );
  }

  Widget _generatedCard(PmGeneratedTask t) {
    return Container(
      margin: kIsWeb ? EdgeInsets.zero : const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(kIsWeb ? 18 : 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(kIsWeb ? 16 : 14),
        border: Border.all(color: kIsWeb ? _webLine : Colors.grey.shade200),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: const BoxDecoration(
              color: Color(0xFFEBF0EA),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.event_available, color: _green, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${t.equipmentName} — ${t.companyName}',
                  style: const TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1F1F1F),
                  ),
                ),
                Text(
                  'Due ${_fmt(t.dueDate)}',
                  style: const TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 12,
                    color: Color(0xFF6B6B6B),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _pill(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }

  Widget _empty(String title, String subtitle, {VoidCallback? onRetry}) {
    return Center(
      child: ConstrainedBox(
        constraints:
            const BoxConstraints(maxWidth: kIsWeb ? 520 : double.infinity),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.build_circle_outlined,
              size: 56,
              color: Colors.grey.shade400,
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: kIsWeb ? TextAlign.center : null,
              maxLines: kIsWeb ? 2 : null,
              overflow: kIsWeb ? TextOverflow.ellipsis : null,
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Color(0xFF6B6B6B),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 13,
                color: Color(0xFF9B9B9B),
              ),
            ),
            if (onRetry != null)
              TextButton(
                onPressed: onRetry,
                child: const Text(
                  'Retry',
                  style: TextStyle(fontFamily: 'Montserrat', color: _green),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _generateNow() async {
    setState(() => _generating = true);
    try {
      final count = (await ref.read(pmApiProvider).generate()).length;
      ref.invalidate(pmProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            count == 0
                ? 'Nothing due to generate'
                : 'Generated $count maintenance visit${count == 1 ? '' : 's'}',
          ),
          backgroundColor: _green,
        ),
      );
      if (count > 0) setState(() => _tab = 1);
    } catch (e) {
      _snack('$e', error: true);
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  void _openAddSheet() {
    if (kIsWeb) {
      _openWebAddDialog();
      return;
    }
    final equipController = TextEditingController();
    final companyController = TextEditingController();
    Equipment? equipment;
    Company? company;
    var saving = false;
    PmFrequency frequency = PmFrequency.quarterly;
    DateTime nextDue = DateTime.now().add(const Duration(days: 30));

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheet) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                20,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'New PM Schedule',
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _sheetField(
                    'Equipment name',
                    equipController,
                    onTap: () async {
                      final picked = await _pickEquipment(ctx, company);
                      if (picked == null) return;
                      setSheet(() {
                        equipment = picked;
                        equipController.text = picked.name;
                        final c = picked.company;
                        if (c != null) {
                          company = c;
                          companyController.text = c.displayName;
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  _sheetField(
                    'Company name',
                    companyController,
                    onTap: () async {
                      final picked = await _pickCompany(ctx);
                      if (picked == null) return;
                      setSheet(() {
                        if (company?.id != picked.id) {
                          equipment = null;
                          equipController.clear();
                        }
                        company = picked;
                        companyController.text = picked.displayName;
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Frequency',
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final f in PmFrequency.values)
                        ChoiceChip(
                          label: Text(f.label),
                          selected: frequency == f,
                          selectedColor: _green,
                          labelStyle: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 12,
                            color: frequency == f
                                ? Colors.white
                                : const Color(0xFF545454),
                          ),
                          onSelected: (_) => setSheet(() => frequency = f),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Text(
                        'First visit: ',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        _fmt(nextDue),
                        style: const TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 13,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: nextDue,
                            firstDate: DateTime(2020),
                            lastDate: DateTime(2035),
                          );
                          if (picked != null) {
                            setSheet(() => nextDue = picked);
                          }
                        },
                        child: const Text(
                          'Change',
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            color: _green,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      onPressed: saving
                          ? null
                          : () async {
                              final selected = equipment;
                              if (selected == null || company == null) {
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Equipment and company are required',
                                    ),
                                  ),
                                );
                                return;
                              }
                              setSheet(() => saving = true);
                              try {
                                await ref.read(pmApiProvider).create(
                                      equipmentId: selected.id,
                                      frequency: frequency,
                                      nextDue: nextDue,
                                    );
                                ref.invalidate(pmProvider);
                                if (ctx.mounted) Navigator.pop(ctx);
                              } catch (e) {
                                if (ctx.mounted) {
                                  setSheet(() => saving = false);
                                  ScaffoldMessenger.of(ctx).showSnackBar(
                                    SnackBar(
                                      content: Text('$e'),
                                      backgroundColor: Colors.red.shade400,
                                    ),
                                  );
                                }
                              }
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _green,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text(
                        'Add Schedule',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  /// Centered "New PM Schedule" dialog (web).
  void _openWebAddDialog() {
    final equipController = TextEditingController();
    final companyController = TextEditingController();
    Equipment? equipment;
    Company? company;
    var saving = false;
    String? error;
    PmFrequency frequency = PmFrequency.quarterly;
    DateTime nextDue = DateTime.now().add(const Duration(days: 30));

    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialog) {
            Future<void> submit() async {
              final selected = equipment;
              if (selected == null || company == null) {
                setDialog(() => error = 'Equipment and company are required');
                return;
              }
              setDialog(() {
                saving = true;
                error = null;
              });
              try {
                await ref.read(pmApiProvider).create(
                      equipmentId: selected.id,
                      frequency: frequency,
                      nextDue: nextDue,
                    );
                ref.invalidate(pmProvider);
                if (ctx.mounted) Navigator.pop(ctx);
              } catch (e) {
                if (ctx.mounted) {
                  setDialog(() {
                    saving = false;
                    error = '$e';
                  });
                }
              }
            }

            return Dialog(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
              insetPadding:
                  const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 540),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 22, 16, 18),
                        child: Row(
                          children: [
                            Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: _green.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(
                                Icons.event_repeat_outlined,
                                color: _green,
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 14),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'New PM Schedule',
                                    style: TextStyle(
                                      fontFamily: 'Montserrat',
                                      fontSize: 18,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF16261D),
                                    ),
                                  ),
                                  SizedBox(height: 3),
                                  Text(
                                    'Set up recurring preventive maintenance',
                                    style: TextStyle(
                                      fontFamily: 'Montserrat',
                                      fontSize: 12.5,
                                      color: Color(0xFF66756D),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Close',
                              onPressed:
                                  saving ? null : () => Navigator.pop(ctx),
                              icon: const Icon(
                                Icons.close,
                                color: Color(0xFF66756D),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Divider(height: 1, color: _webLine),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _webDialogLabel('Equipment'),
                            _webPickerField(
                              hint: 'Select equipment',
                              controller: equipController,
                              icon: Icons.build_outlined,
                              onTap: () async {
                                final picked =
                                    await _pickEquipment(ctx, company);
                                if (picked == null) return;
                                setDialog(() {
                                  error = null;
                                  equipment = picked;
                                  equipController.text = picked.name;
                                  final c = picked.company;
                                  if (c != null) {
                                    company = c;
                                    companyController.text = c.displayName;
                                  }
                                });
                              },
                            ),
                            const SizedBox(height: 16),
                            _webDialogLabel('Company'),
                            _webPickerField(
                              hint: 'Select company',
                              controller: companyController,
                              icon: Icons.business_outlined,
                              onTap: () async {
                                final picked = await _pickCompany(ctx);
                                if (picked == null) return;
                                setDialog(() {
                                  error = null;
                                  if (company?.id != picked.id) {
                                    equipment = null;
                                    equipController.clear();
                                  }
                                  company = picked;
                                  companyController.text = picked.displayName;
                                });
                              },
                            ),
                            const SizedBox(height: 18),
                            _webDialogLabel('Frequency'),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final f in PmFrequency.values)
                                  _webFrequencyChip(
                                    f.label,
                                    selected: frequency == f,
                                    onTap: () =>
                                        setDialog(() => frequency = f),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 18),
                            _webDialogLabel('First visit'),
                            Material(
                              color: const Color(0xFFF7F9F7),
                              borderRadius: BorderRadius.circular(12),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () async {
                                  final picked = await showDatePicker(
                                    context: ctx,
                                    initialDate: nextDue,
                                    firstDate: DateTime(2020),
                                    lastDate: DateTime(2035),
                                  );
                                  if (picked != null) {
                                    setDialog(() => nextDue = picked);
                                  }
                                },
                                child: Container(
                                  height: 48,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: const Color(0xFFE2E8E3),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.calendar_today_outlined,
                                        size: 18,
                                        color: _green,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          _fmt(nextDue),
                                          style: const TextStyle(
                                            fontFamily: 'Montserrat',
                                            fontSize: 14,
                                            fontWeight: FontWeight.w500,
                                            color: Color(0xFF16261D),
                                          ),
                                        ),
                                      ),
                                      const Text(
                                        'Change',
                                        style: TextStyle(
                                          fontFamily: 'Montserrat',
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: _green,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            if (error != null) ...[
                              const SizedBox(height: 14),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFDECEC),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.error_outline,
                                      size: 18,
                                      color: Color(0xFFD32F2F),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        error!,
                                        style: const TextStyle(
                                          fontFamily: 'Montserrat',
                                          fontSize: 12.5,
                                          color: Color(0xFFB71C1C),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Divider(height: 1, color: _webLine),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            SizedBox(
                              height: 44,
                              child: OutlinedButton(
                                onPressed:
                                    saving ? null : () => Navigator.pop(ctx),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 44),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 22,
                                  ),
                                  side: const BorderSide(
                                    color: Color(0xFFD7E2DA),
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                child: const Text(
                                  'Cancel',
                                  style: TextStyle(
                                    fontFamily: 'Montserrat',
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF3F4D45),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            SizedBox(
                              height: 44,
                              child: ElevatedButton(
                                onPressed: saving ? null : submit,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _green,
                                  disabledBackgroundColor:
                                      _green.withValues(alpha: 0.6),
                                  elevation: 0,
                                  minimumSize: const Size(0, 44),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 24,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                child: saving
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Text(
                                        'Add Schedule',
                                        style: TextStyle(
                                          fontFamily: 'Montserrat',
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white,
                                        ),
                                      ),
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
          },
        );
      },
    );
  }

  Widget _webDialogLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: Color(0xFF3F4D45),
        ),
      ),
    );
  }

  Widget _webPickerField({
    required String hint,
    required TextEditingController controller,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFFE2E8E3)),
    );
    return TextField(
      controller: controller,
      readOnly: true,
      onTap: onTap,
      style: const TextStyle(
        fontFamily: 'Montserrat',
        fontSize: 14,
        color: Color(0xFF16261D),
      ),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 14,
          color: Color(0xFF9AA59F),
        ),
        prefixIcon: Icon(icon, size: 18, color: const Color(0xFF66756D)),
        suffixIcon: const Icon(
          Icons.keyboard_arrow_down_rounded,
          color: Color(0xFF66756D),
        ),
        filled: true,
        fillColor: const Color(0xFFF7F9F7),
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: const BorderSide(color: _green, width: 1.4),
        ),
      ),
    );
  }

  Widget _webFrequencyChip(
    String label, {
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: selected ? _green : Colors.white,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? _green : const Color(0xFFD7E2DA),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                const Icon(Icons.check, size: 14, color: Colors.white),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: selected ? Colors.white : const Color(0xFF3F4D45),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<Equipment?> _pickEquipment(BuildContext ctx, Company? company) async {
    final List<Equipment> all;
    try {
      all = await ref.read(pmEquipmentOptionsProvider.future);
    } catch (e) {
      _snack('$e', error: true);
      return null;
    }
    final items = company == null
        ? all
        : all
            .where((e) => (e.companyId ?? e.company?.id) == company.id)
            .toList();
    if (!ctx.mounted) return null;
    return _pickFrom<Equipment>(
      ctx,
      'Equipment name',
      items,
      (e) => e.name,
      (e) => [
        e.egSerialNumber,
        if (company == null) e.company?.displayName ?? '',
      ].where((v) => v.isNotEmpty).join(' · '),
    );
  }

  Future<Company?> _pickCompany(BuildContext ctx) async {
    final List<Company> companies;
    try {
      companies = await ref.read(companiesProvider.future);
    } catch (e) {
      _snack('$e', error: true);
      return null;
    }
    if (!ctx.mounted) return null;
    return _pickFrom<Company>(
      ctx,
      'Company name',
      companies,
      (c) => c.displayName,
      (c) => c.location ?? '',
    );
  }

  Future<T?> _pickFrom<T>(
    BuildContext ctx,
    String title,
    List<T> items,
    String Function(T) label,
    String Function(T) subtitle,
  ) {
    return showModalBottomSheet<T>(
      context: ctx,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheet) {
        var query = '';
        return StatefulBuilder(
          builder: (sheet, setList) {
            final q = query.toLowerCase();
            final filtered = q.isEmpty
                ? items
                : items
                    .where(
                      (i) =>
                          label(i).toLowerCase().contains(q) ||
                          subtitle(i).toLowerCase().contains(q),
                    )
                    .toList();
            return SizedBox(
              height: MediaQuery.of(sheet).size.height * 0.7,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  20,
                  20,
                  MediaQuery.of(sheet).viewInsets.bottom + 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      onChanged: (v) => setList(() => query = v.trim()),
                      style: const TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 14,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Search',
                        prefixIcon: const Icon(Icons.search),
                        filled: true,
                        fillColor: Colors.grey.shade50,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: Colors.grey.shade200),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: Colors.grey.shade200),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: _green),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: filtered.isEmpty
                          ? _empty('Nothing found', 'Try a different search.')
                          : ListView.builder(
                              itemCount: filtered.length,
                              itemBuilder: (_, i) {
                                final item = filtered[i];
                                final sub = subtitle(item);
                                return ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    label(item),
                                    style: const TextStyle(
                                      fontFamily: 'Montserrat',
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: sub.isEmpty
                                      ? null
                                      : Text(
                                          sub,
                                          style: const TextStyle(
                                            fontFamily: 'Montserrat',
                                            fontSize: 12,
                                            color: Color(0xFF6B6B6B),
                                          ),
                                        ),
                                  onTap: () => Navigator.pop(sheet, item),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _sheetField(
    String hint,
    TextEditingController controller, {
    VoidCallback? onTap,
  }) {
    return TextField(
      controller: controller,
      readOnly: onTap != null,
      onTap: onTap,
      style: const TextStyle(fontFamily: 'Montserrat', fontSize: 14),
      decoration: InputDecoration(
        hintText: hint,
        filled: true,
        fillColor: Colors.grey.shade50,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.grey.shade200),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.grey.shade200),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: _green),
        ),
      ),
    );
  }

  String _fmt(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';
}

/// Lifts its child slightly while hovered (web cards).
class _WebLift extends StatefulWidget {
  const _WebLift({required this.child});
  final Widget child;

  @override
  State<_WebLift> createState() => _WebLiftState();
}

class _WebLiftState extends State<_WebLift> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        transform: Matrix4.translationValues(0, _hover ? -3 : 0, 0),
        child: widget.child,
      ),
    );
  }
}
