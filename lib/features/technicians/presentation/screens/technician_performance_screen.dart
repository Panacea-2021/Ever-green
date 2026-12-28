import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/data/evergreen_repository.dart';
import '../../../../core/router/routes.dart';
import '../../../../web/widgets/web_header_actions.dart';
import '../../../tasks/data/task_provider.dart';
import '../../data/csv_exporter.dart';
import '../../data/performance_provider.dart';

/// Super Admin / Manager performance report for both technicians and
/// managers, filterable by Today / This Week / This Month / Custom range.
class TechnicianPerformanceScreen extends ConsumerStatefulWidget {
  const TechnicianPerformanceScreen({
    super.key,
    @visibleForTesting this.isWebOverride,
  });

  final bool? isWebOverride;

  @override
  ConsumerState<TechnicianPerformanceScreen> createState() =>
      _TechnicianPerformanceScreenState();
}

class _TechnicianPerformanceScreenState
    extends ConsumerState<TechnicianPerformanceScreen>
    with WebHeaderActionsMixin {
  static const Color _green = Color(0xFF106220);
  int _tab = 0; // 0 = Technicians, 1 = Managers

  bool get _isWeb => widget.isWebOverride ?? kIsWeb;

  @override
  Widget build(BuildContext context) {
    // Set header action for Export Report on web
    if (_isWeb) {
      setHeaderActions([
        WebHeaderAction(
          label: 'Export Report',
          icon: Icons.download_outlined,
          onPressed: _onExportReport,
          isPrimary: true,
        ),
      ]);
    }

    final range = ref.watch(performanceRangeProvider);
    final async = ref.watch(taskItemsProvider);
    final stats = _tab == 0
        ? ref.watch(technicianPerformanceProvider)
        : ref.watch(managerPerformanceProvider);

    if (_isWeb) return _webBuild(range, async, stats);
    return _webBuild(range, async, stats, showMobileHeader: true);
  }

  static const Color _webLine = Color(0xFFE2E8E3);
  static const Color _webInk = Color(0xFF14201A);

  Widget _webBuild(
    DateRange range,
    AsyncValue<Object?> async,
    List<PerformanceStats> stats, {
    bool showMobileHeader = false,
  }) {
    final summary = PerformanceSummary.fromStats(stats);

    Widget body;
    if (!async.hasValue && async.isLoading) {
      body = const Center(child: CircularProgressIndicator(color: _green));
    } else if (!async.hasValue && async.hasError) {
      body = _error(async.error);
    } else if (stats.isEmpty) {
      body = RefreshIndicator(
        color: _green,
        onRefresh: () async {
          ref.invalidate(tasksProvider);
          await ref.read(tasksProvider.future);
        },
        child: LayoutBuilder(
          builder: (_, c) => SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: SizedBox(
              height: c.maxHeight,
              child: _empty(range),
            ),
          ),
        ),
      );
    } else {
      body = _webDashboard(
        stats: stats,
        summary: summary,
        range: range,
      );
    }

    final content = Column(
      children: [
        if (showMobileHeader) _header(context),
        _webToolbar(range, stats.length),
        Expanded(child: body),
      ],
    );

    return Scaffold(
      backgroundColor: const Color(0xFFF5F8F4),
      body: showMobileHeader ? SafeArea(bottom: false, child: content) : content,
    );
  }

  Widget _webDashboard({
    required List<PerformanceStats> stats,
    required PerformanceSummary summary,
    required DateRange range,
  }) {
    return RefreshIndicator(
      color: _green,
      onRefresh: () async {
        ref.invalidate(tasksProvider);
        await ref.read(tasksProvider.future);
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 1100;
          final isCompact = constraints.maxWidth < 680;
          final hPad = isCompact ? 16.0 : 24.0;
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 28),
            children: [
              // Summary stat cards
              _webSummaryCards(
                summary: summary,
                isWide: isWide,
                isCompact: isCompact,
              ),
              const SizedBox(height: 16),
              // Main content: left panel + right sidebar on wide, stacked otherwise
              if (isWide)
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 7,
                        child: Column(
                          children: [
                            _webPerformanceOverview(summary, isCompact: false),
                            const SizedBox(height: 20),
                            _webEngineerTable(stats, isCompact: false),
                          ],
                        ),
                      ),
                      const SizedBox(width: 20),
                      Expanded(
                        flex: 3,
                        child: Column(
                          children: [
                            _webJobDistribution(
                              completed: summary.completed,
                              active: summary.activeJobs,
                              overdue: summary.overdueJobs,
                              total: summary.totalJobs,
                              isCompact: false,
                            ),
                            const SizedBox(height: 20),
                            _webTopPerformers(stats),
                          ],
                        ),
                      ),
                    ],
                  ),
                )
              else ...[
                _webPerformanceOverview(summary, isCompact: isCompact),
                const SizedBox(height: 16),
                _webJobDistribution(
                  completed: summary.completed,
                  active: summary.activeJobs,
                  overdue: summary.overdueJobs,
                  total: summary.totalJobs,
                  isCompact: isCompact,
                ),
                const SizedBox(height: 16),
                _webTopPerformers(stats),
                const SizedBox(height: 16),
                _webEngineerTable(stats, isCompact: isCompact),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _webSummaryCards({
    required PerformanceSummary summary,
    required bool isWide,
    required bool isCompact,
  }) {
    final cards = [
      _webStatCard(
        icon: Icons.work_outline,
        iconBg: const Color(0xFFE8F5E9),
        iconColor: _green,
        title: 'Total Jobs',
        value: '${summary.totalJobs}',
        subtitle: '${summary.completed} done',
        subtitleColor: _green,
        subtitleSuffix: '· ${summary.activeJobs} active',
        borderColor: const Color(0xFF1565C0),
      ),
      _webStatCard(
        icon: Icons.check_circle_outline,
        iconBg: const Color(0xFFE8F5E9),
        iconColor: _green,
        title: 'Completed',
        value: '${summary.completed}',
        subtitle: '${summary.completionRate.toStringAsFixed(1)}%',
        subtitleColor: const Color(0xFF6B6B6B),
        subtitleSuffix: 'completion rate',
        borderColor: _green,
      ),
      _webStatCard(
        icon: Icons.pending_actions_outlined,
        iconBg: const Color(0xFFE3F2FD),
        iconColor: const Color(0xFF1565C0),
        title: 'Active Jobs',
        value: '${summary.activeJobs}',
        subtitle: summary.activeJobs > 0 ? '● Ongoing' : 'All clear',
        subtitleColor: summary.activeJobs > 0 ? _green : const Color(0xFF6B6B6B),
        borderColor: const Color(0xFF1565C0),
      ),
      _webStatCard(
        icon: Icons.warning_amber_outlined,
        iconBg: const Color(0xFFFFEBEE),
        iconColor: const Color(0xFFD32F2F),
        title: 'Overdue SLA',
        value: '${summary.overdueJobs}',
        subtitle: summary.overdueJobs > 0 ? 'Action Req' : 'On track',
        subtitleColor: summary.overdueJobs > 0 ? const Color(0xFFD32F2F) : _green,
        subtitleSuffix:
            summary.overdueJobs > 0 ? 'Requires supervisor' : 'Within SLA',
        isAlert: summary.overdueJobs > 0,
        borderColor: const Color(0xFFD32F2F),
      ),
      _webStatCard(
        icon: Icons.timer_outlined,
        iconBg: const Color(0xFFE0F2F1),
        iconColor: const Color(0xFF00897B),
        title: 'Avg. Resolution',
        value: summary.hasResolution
            ? '${summary.avgResolutionHours.toStringAsFixed(1)}h'
            : '-',
        subtitle: 'Target < 5 hrs',
        subtitleColor: const Color(0xFF6B6B6B),
        borderColor: const Color(0xFF00897B),
      ),
      _webStatCard(
        icon: Icons.star_outline_rounded,
        iconBg: const Color(0xFFFFF8E1),
        iconColor: const Color(0xFFFFB300),
        title: 'Avg. Rating',
        value: summary.ratingCount > 0
            ? summary.avgRating.toStringAsFixed(1)
            : '-',
        subtitle: '/ 5.0',
        subtitleColor: const Color(0xFF6B6B6B),
        subtitleSuffix: summary.ratingCount > 0
            ? '(${summary.ratingCount} review${summary.ratingCount == 1 ? '' : 's'})'
            : 'No ratings yet',
        borderColor: const Color(0xFFFFB300),
      ),
    ];

    if (isWide) {
      return Row(
        children: [
          for (var i = 0; i < cards.length; i++) ...[
            if (i > 0) const SizedBox(width: 12),
            Expanded(child: cards[i]),
          ],
        ],
      );
    }

    if (isCompact) {
      return Column(
        children: [
          Row(
            children: [
              Expanded(child: cards[0]),
              const SizedBox(width: 10),
              Expanded(child: cards[1]),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: cards[2]),
              const SizedBox(width: 10),
              Expanded(child: cards[3]),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: cards[4]),
              const SizedBox(width: 10),
              Expanded(child: cards[5]),
            ],
          ),
        ],
      );
    }

    return Column(
      children: [
        Row(
          children: [
            Expanded(child: cards[0]),
            const SizedBox(width: 12),
            Expanded(child: cards[1]),
            const SizedBox(width: 12),
            Expanded(child: cards[2]),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: cards[3]),
            const SizedBox(width: 12),
            Expanded(child: cards[4]),
            const SizedBox(width: 12),
            Expanded(child: cards[5]),
          ],
        ),
      ],
    );
  }

  Widget _webStatCard({
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String title,
    required String value,
    required String subtitle,
    required Color subtitleColor,
    String? subtitleSuffix,
    bool isAlert = false,
    Color borderColor = const Color(0xFFE2E8E3),
  }) {
    return _WebHoverLift(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor, width: 1.4),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 16, color: iconColor),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFF6B6B6B),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: _webInk,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Flexible(
                child: Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: subtitleColor,
                  ),
                ),
              ),
              if (subtitleSuffix != null) ...[
                const SizedBox(width: 3),
                Flexible(
                  child: Text(
                    subtitleSuffix,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 9,
                      color: Color(0xFF9B9B9B),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
      ),
    );
  }

  Widget _webPerformanceOverview(
    PerformanceSummary summary, {
    required bool isCompact,
  }) {
    final totalLabel = _tab == 0 ? 'Total Engineers' : 'Total Managers';
    final completionGauge = _webCircularProgress(
      label: 'Completion Rate',
      value: summary.completionRate,
      color: _green,
      subtitle: '${summary.completed} of ${summary.totalJobs} jobs',
      compact: isCompact,
    );
    final slaGauge = _webCircularProgress(
      label: 'SLA Compliance',
      value: summary.slaCompliance,
      color: _green,
      subtitle: summary.completed > 0
          ? '${summary.slaMetCount} of ${summary.completed} within SLA'
          : 'No completed jobs',
      compact: isCompact,
    );
    final totalBox = _webStatBox(
      icon: Icons.groups_outlined,
      value: '${summary.totalPeople}',
      label: totalLabel,
      compact: isCompact,
    );
    final onDutyBox = _webStatBox(
      icon: Icons.person_outline,
      value: '${summary.onDuty}',
      label: 'On Duty',
      compact: isCompact,
    );

    return Container(
      padding: EdgeInsets.all(isCompact ? 16 : 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _webLine),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.insert_chart_outlined, size: 20, color: _green),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Performance Overview',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: _webInk,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: isCompact ? 16 : 20),
          if (isCompact) ...[
            completionGauge,
            const SizedBox(height: 14),
            slaGauge,
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: totalBox),
                const SizedBox(width: 12),
                Expanded(child: onDutyBox),
              ],
            ),
          ] else
            Row(
              children: [
                Expanded(child: completionGauge),
                const SizedBox(width: 24),
                Expanded(child: slaGauge),
                const SizedBox(width: 24),
                Expanded(child: totalBox),
                const SizedBox(width: 24),
                Expanded(child: onDutyBox),
              ],
            ),
        ],
      ),
    );
  }

  Widget _webCircularProgress({
    required String label,
    required double value,
    required Color color,
    String? subtitle,
    bool compact = false,
  }) {
    final size = compact ? 58.0 : 70.0;
    return Row(
      children: [
        SizedBox(
          width: size,
          height: size,
          child: Stack(
            fit: StackFit.expand,
            children: [
              CircularProgressIndicator(
                value: value / 100,
                strokeWidth: compact ? 7 : 8,
                backgroundColor: color.withValues(alpha: 0.15),
                valueColor: AlwaysStoppedAnimation(color),
              ),
              Center(
                child: Text(
                  '${value.toStringAsFixed(1)}%',
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: compact ? 11 : 13,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: _webInk,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: _green,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _webStatBox({
    required IconData icon,
    required String value,
    required String label,
    bool compact = false,
  }) {
    final boxSize = compact ? 42.0 : 48.0;
    return Row(
      children: [
        Container(
          width: boxSize,
          height: boxSize,
          decoration: BoxDecoration(
            color: const Color(0xFFF3F8F4),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, size: compact ? 20 : 24, color: _green),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: compact ? 20 : 22,
                  fontWeight: FontWeight.w800,
                  color: _webInk,
                ),
              ),
              Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 11,
                  color: Color(0xFF6B6B6B),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _webJobDistribution({
    required int completed,
    required int active,
    required int overdue,
    required int total,
    bool isCompact = false,
  }) {
    final completedPct = total > 0 ? (completed / total * 100) : 0.0;
    final activePct = total > 0 ? (active / total * 100) : 0.0;
    final overduePct = total > 0 ? (overdue / total * 100) : 0.0;
    final donutSize = isCompact ? 84.0 : 100.0;

    return Container(
      padding: EdgeInsets.all(isCompact ? 16 : 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _webLine),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.pie_chart_outline, size: 20, color: _green),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Job Status Distribution',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: _webInk,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              SizedBox(
                width: donutSize,
                height: donutSize,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CircularProgressIndicator(
                      value: 1,
                      strokeWidth: isCompact ? 11 : 14,
                      backgroundColor: Colors.transparent,
                      valueColor: AlwaysStoppedAnimation(_green.withValues(alpha: 0.2)),
                    ),
                    CircularProgressIndicator(
                      value: completedPct / 100,
                      strokeWidth: isCompact ? 11 : 14,
                      backgroundColor: Colors.transparent,
                      valueColor: const AlwaysStoppedAnimation(_green),
                    ),
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '$total',
                            style: TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: isCompact ? 18 : 20,
                              fontWeight: FontWeight.w800,
                              color: _webInk,
                            ),
                          ),
                          const Text(
                            'Total Jobs',
                            style: TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: 9,
                              color: Color(0xFF6B6B6B),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: isCompact ? 14 : 20),
              Expanded(
                child: Column(
                  children: [
                    _webDistributionRow('Completed', completed, completedPct, _green),
                    const SizedBox(height: 8),
                    _webDistributionRow('Active', active, activePct, const Color(0xFF1565C0)),
                    const SizedBox(height: 8),
                    _webDistributionRow('Overdue', overdue, overduePct, const Color(0xFFD32F2F)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _webDistributionRow(String label, int count, double pct, Color color) {
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 12,
              color: Color(0xFF6B6B6B),
            ),
          ),
        ),
        Text(
          '$count (${pct.toStringAsFixed(1)}%)',
          style: const TextStyle(
            fontFamily: 'Montserrat',
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: _webInk,
          ),
        ),
      ],
    );
  }

  Widget _webTopPerformers(List<PerformanceStats> stats) {
    final top = stats.where((s) => s.completed > 0).toList()
      ..sort((a, b) {
        final bySla = b.slaCompliance.compareTo(a.slaCompliance);
        if (bySla != 0) return bySla;
        final byDone = b.completed.compareTo(a.completed);
        if (byDone != 0) return byDone;
        return b.avgRating.compareTo(a.avgRating);
      });
    final leaders = top.take(3).toList();
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _webLine),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.emoji_events_outlined, size: 20, color: Color(0xFFFFB300)),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Top Performers',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: _webInk,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (leaders.isEmpty)
            const Text(
              'No completed jobs in this range',
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 12,
                color: Color(0xFF6B6B6B),
              ),
            )
          else
            for (var i = 0; i < leaders.length; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              _webTopPerformerRow(i + 1, leaders[i]),
            ],
        ],
      ),
    );
  }

  Widget _webTopPerformerRow(int rank, PerformanceStats s) {
    final colors = [const Color(0xFFFFD700), const Color(0xFFC0C0C0), const Color(0xFFCD7F32)];
    final color = rank <= 3 ? colors[rank - 1] : const Color(0xFF6B6B6B);
    return Row(
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.2),
            shape: BoxShape.circle,
          ),
          child: Center(
            child: Text(
              '$rank',
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            s.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: _webInk,
            ),
          ),
        ),
        Text(
          '${s.slaCompliance.toStringAsFixed(1)}% SLA',
          style: const TextStyle(
            fontFamily: 'Montserrat',
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: _green,
          ),
        ),
      ],
    );
  }

  Widget _webEngineerTable(
    List<PerformanceStats> stats, {
    required bool isCompact,
  }) {
    final isManagerTab = _tab == 1;
    final tableTitle = isManagerTab ? 'Manager Performance' : 'Engineer Performance';
    final nameHeader = isManagerTab ? 'Manager' : 'Engineer';
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _webLine),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.all(isCompact ? 16 : 20),
            child: Row(
              children: [
                Icon(
                  isManagerTab
                      ? Icons.manage_accounts_outlined
                      : Icons.engineering_outlined,
                  size: 20,
                  color: _green,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tableTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: _webInk,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: _webLine),
          if (isCompact)
            for (var i = 0; i < stats.length; i++)
              _mobileTableRow(i + 1, stats[i])
          else ...[
            // Table header
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              color: const Color(0xFFF8FAF8),
              child: Row(
                children: [
                  const SizedBox(
                    width: 30,
                    child: Text('#', style: _tableHeaderStyle),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(nameHeader, style: _tableHeaderStyle),
                  ),
                  const Expanded(
                    flex: 2,
                    child: Text('Completed', style: _tableHeaderStyle),
                  ),
                  const Expanded(
                    flex: 1,
                    child: Text('Active', style: _tableHeaderStyle),
                  ),
                  const Expanded(
                    flex: 1,
                    child: Text('Overdue', style: _tableHeaderStyle),
                  ),
                  const Expanded(
                    flex: 2,
                    child: Text('Completion', style: _tableHeaderStyle),
                  ),
                  const Expanded(
                    flex: 1,
                    child: Text('SLA', style: _tableHeaderStyle),
                  ),
                  const Expanded(
                    flex: 1,
                    child: Text('Rating', style: _tableHeaderStyle),
                  ),
                  const Expanded(
                    flex: 1,
                    child: Text('Status', style: _tableHeaderStyle),
                  ),
                ],
              ),
            ),
            // Table rows
            for (var i = 0; i < stats.length; i++)
              _webTableRow(i + 1, stats[i]),
          ],
        ],
      ),
    );
  }

  Widget _mobileTableRow(int index, PerformanceStats s) {
    final completionPct = s.completionRate;
    final isOnDuty = s.active > 0;
    final statusLabel = s.isOverloaded
        ? 'Overloaded'
        : isOnDuty
            ? 'On Duty'
            : 'Available';
    final canOpenTasks = _tab == 0 && s.personId != null;

    Widget statCell(String label, Widget value) {
      return Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 10.5,
                fontWeight: FontWeight.w500,
                color: Color(0xFF6B6B6B),
              ),
            ),
            const SizedBox(height: 3),
            value,
          ],
        ),
      );
    }

    return InkWell(
      onTap: canOpenTasks
          ? () => context.push(
                Routes.technicianTasks,
                extra: {
                  'technicianId': '${s.personId}',
                  'technicianName': s.name,
                },
              )
          : null,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          border:
              Border(bottom: BorderSide(color: _webLine.withValues(alpha: 0.6))),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  '#$index',
                  style: const TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF6B6B6B),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF1E8A3A), _green],
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Center(
                    child: Text(
                      s.name.trim().isNotEmpty
                          ? s.name.trim()[0].toUpperCase()
                          : '?',
                      style: const TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    s.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: _webInk,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: s.isOverloaded
                        ? const Color(0xFFFFF8E1)
                        : isOnDuty
                            ? const Color(0xFFE8F5E9)
                            : const Color(0xFFF5F5F5),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    statusLabel,
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: s.isOverloaded
                          ? const Color(0xFFE08600)
                          : isOnDuty
                              ? _green
                              : const Color(0xFF6B6B6B),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                statCell(
                  'Completed',
                  Text(
                    '${s.completed}',
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: _webInk,
                    ),
                  ),
                ),
                statCell(
                  'Active',
                  Text(
                    '${s.active}',
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: _webInk,
                    ),
                  ),
                ),
                statCell(
                  'Overdue',
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: s.overdue > 0
                          ? const Color(0xFFFFEBEE)
                          : const Color(0xFFE8F5E9),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${s.overdue}',
                      style: TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color:
                            s.overdue > 0 ? const Color(0xFFD32F2F) : _green,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                statCell(
                  'Completion',
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${completionPct.toStringAsFixed(1)}%',
                        style: const TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: _webInk,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Padding(
                        padding: const EdgeInsets.only(right: 14),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: completionPct / 100,
                            backgroundColor: _webLine,
                            valueColor: const AlwaysStoppedAnimation(_green),
                            minHeight: 4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                statCell(
                  'SLA',
                  Text(
                    s.completed == 0
                        ? '-'
                        : '${s.slaCompliance.toStringAsFixed(1)}%',
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: s.completed == 0
                          ? const Color(0xFF6B6B6B)
                          : s.slaCompliance >= 80
                              ? _green
                              : s.slaCompliance >= 50
                                  ? const Color(0xFFE08600)
                                  : const Color(0xFFD32F2F),
                    ),
                  ),
                ),
                statCell(
                  'Rating',
                  Row(
                    children: [
                      const Icon(Icons.star, size: 14, color: Color(0xFFFFB300)),
                      const SizedBox(width: 4),
                      Text(
                        s.ratingCount == 0
                            ? '-'
                            : s.avgRating.toStringAsFixed(1),
                        style: const TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: _webInk,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static const _tableHeaderStyle = TextStyle(
    fontFamily: 'Montserrat',
    fontSize: 12,
    fontWeight: FontWeight.w600,
    color: Color(0xFF6B6B6B),
  );

  Widget _webTableRow(int index, PerformanceStats s) {
    final completionPct = s.completionRate;
    final isOnDuty = s.active > 0;
    final statusLabel = s.isOverloaded
        ? 'Overloaded'
        : isOnDuty
            ? 'On Duty'
            : 'Available';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: _webLine.withValues(alpha: 0.5))),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 30,
            child: Text(
              '$index',
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: Color(0xFF6B6B6B),
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF1E8A3A), _green],
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Center(
                    child: Text(
                      s.name.isNotEmpty ? s.name[0].toUpperCase() : '?',
                      style: const TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    s.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: _webInk,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              '${s.completed}',
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: _webInk,
              ),
            ),
          ),
          Expanded(
            flex: 1,
            child: Text(
              '${s.active}',
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: _webInk,
              ),
            ),
          ),
          Expanded(
            flex: 1,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              decoration: BoxDecoration(
                color: s.overdue > 0 ? const Color(0xFFFFEBEE) : const Color(0xFFE8F5E9),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '${s.overdue}',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: s.overdue > 0 ? const Color(0xFFD32F2F) : _green,
                ),
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${completionPct.toStringAsFixed(1)}%',
                  style: const TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _webInk,
                  ),
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: completionPct / 100,
                    backgroundColor: _webLine,
                    valueColor: const AlwaysStoppedAnimation(_green),
                    minHeight: 4,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 1,
            child: Text(
              s.completed == 0 ? '-' : '${s.slaCompliance.toStringAsFixed(1)}%',
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: s.completed == 0
                    ? const Color(0xFF6B6B6B)
                    : s.slaCompliance >= 80
                        ? _green
                        : s.slaCompliance >= 50
                            ? const Color(0xFFE08600)
                            : const Color(0xFFD32F2F),
              ),
            ),
          ),
          Expanded(
            flex: 1,
            child: Row(
              children: [
                const Icon(Icons.star, size: 14, color: Color(0xFFFFB300)),
                const SizedBox(width: 4),
                Text(
                  s.ratingCount == 0 ? '-' : s.avgRating.toStringAsFixed(1),
                  style: const TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _webInk,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 1,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: s.isOverloaded
                    ? const Color(0xFFFFF8E1)
                    : isOnDuty
                        ? const Color(0xFFE8F5E9)
                        : const Color(0xFFF5F5F5),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                statusLabel,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: s.isOverloaded
                      ? const Color(0xFFE08600)
                      : isOnDuty
                          ? _green
                          : const Color(0xFF6B6B6B),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _webToolbar(DateRange range, int count) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 760;
        if (isCompact) {
          return _compactToolbarBody(range, count);
        }
        return Align(
          alignment: Alignment.centerLeft,
          child: _webToolbarBody(range, count),
        );
      },
    );
  }

  Widget _compactToolbarBody(DateRange range, int count) {
    Widget roleTab(String label, IconData icon, int index, int? badgeCount) {
      final sel = _tab == index;
      return Expanded(
        child: GestureDetector(
          onTap: () => setState(() => _tab = index),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            height: 40,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: sel ? _green : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: sel ? Colors.white : const Color(0xFF4B5A50),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: sel ? Colors.white : const Color(0xFF4B5A50),
                    ),
                  ),
                ),
                if (badgeCount != null) ...[
                  const SizedBox(width: 5),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: sel
                          ? Colors.white.withValues(alpha: 0.2)
                          : const Color(0xFFE8F5E9),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$badgeCount',
                      style: TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: sel ? Colors.white : _green,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _webLine),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 12,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: const Color(0xFFF2F6F3),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  roleTab(
                    'Service Engineers',
                    Icons.engineering_outlined,
                    0,
                    _tab == 0 ? count : null,
                  ),
                  const SizedBox(width: 4),
                  roleTab(
                    'EG Manager',
                    Icons.manage_accounts_outlined,
                    1,
                    _tab == 1 ? count : null,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final p in RangePreset.values) ...[
                    if (p != RangePreset.values.first) const SizedBox(width: 6),
                    _webRangeChip(p, range),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _webToolbarBody(DateRange range, int count) {
    Widget roleTab(String label, IconData icon, int index, int? badgeCount) {
      final sel = _tab == index;
      return MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => setState(() => _tab = index),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            height: 44,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: sel ? _green : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              boxShadow: sel
                  ? [
                      BoxShadow(
                        color: _green.withValues(alpha: 0.25),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: sel ? Colors.white : const Color(0xFF4B5A50),
                ),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: sel ? Colors.white : const Color(0xFF4B5A50),
                  ),
                ),
                if (badgeCount != null) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: sel ? Colors.white.withValues(alpha: 0.2) : const Color(0xFFE8F5E9),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$badgeCount',
                      style: TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: sel ? Colors.white : _green,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 14),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _webLine),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Role tabs
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: const Color(0xFFF2F6F3),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  roleTab('Service Engineers', Icons.engineering_outlined, 0, _tab == 0 ? count : null),
                  const SizedBox(width: 4),
                  roleTab('EG Manager', Icons.manage_accounts_outlined, 1, _tab == 1 ? count : null),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Container(width: 1, height: 36, color: _webLine),
            const SizedBox(width: 12),
            // Date filters - compact, aligned beside the role tabs
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final p in RangePreset.values) ...[
                  if (p != RangePreset.values.first) const SizedBox(width: 6),
                  _webRangeChip(p, range),
                ],
              ],
            ),
          ],
        ),
      ),
    ),
  );
  }

  Widget _webRangeChip(RangePreset p, DateRange range) {
    final selected = range.preset == p;
    final label = p == RangePreset.custom && selected ? range.summary : p.label;
    final fg = selected ? _green : const Color(0xFF4B5A50);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => _selectRange(p, range),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 36,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: selected ? _green.withValues(alpha: 0.1) : Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? _green : _webLine,
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                p == RangePreset.custom
                    ? Icons.calendar_month_outlined
                    : Icons.schedule_outlined,
                size: 14,
                color: fg,
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _onExportReport() async {
    final stats = _tab == 0
        ? ref.read(technicianPerformanceProvider)
        : ref.read(managerPerformanceProvider);
    if (stats.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No data to export'),
          backgroundColor: _green,
        ),
      );
      return;
    }

    final summary = PerformanceSummary.fromStats(stats);

    String csv(String value) {
      if (value.contains(',') ||
          value.contains('"') ||
          value.contains('\n') ||
          value.contains('\r')) {
        return '"${value.replaceAll('"', '""')}"';
      }
      return value;
    }

    final buffer = StringBuffer()
      ..writeln('Metric,Value')
      ..writeln('Total Jobs,${summary.totalJobs}')
      ..writeln('Completed,${summary.completed}')
      ..writeln('Active Jobs,${summary.activeJobs}')
      ..writeln('Overdue SLA,${summary.overdueJobs}')
      ..writeln(
        'Average Resolution (hrs),${summary.hasResolution ? summary.avgResolutionHours.toStringAsFixed(1) : '-'}',
      )
      ..writeln(
        'Average Rating,${summary.ratingCount > 0 ? summary.avgRating.toStringAsFixed(1) : '-'}',
      )
      ..writeln('Completion Rate (%),${summary.completionRate.toStringAsFixed(1)}')
      ..writeln('SLA Compliance (%),${summary.slaCompliance.toStringAsFixed(1)}')
      ..writeln()
      ..writeln(
        'Name,Created,Completed,Active,Overdue,Completion %,Avg Resolution (hrs),Avg Rating,SLA %',
      );
    for (final stat in stats) {
      buffer.writeln(
        '${csv(stat.name)},${stat.created},${stat.completed},${stat.active},'
        '${stat.overdue},${stat.completionRate.toStringAsFixed(1)},'
        '${stat.resolutionCount > 0 ? stat.avgResolutionHours.toStringAsFixed(1) : '-'},'
        '${stat.ratingCount > 0 ? stat.avgRating.toStringAsFixed(1) : '-'},'
        '${stat.completed > 0 ? stat.slaCompliance.toStringAsFixed(1) : '-'}',
      );
    }

    try {
      await exportCsv(
        buffer.toString(),
        'Service_Engineer_Performance_Report.csv',
      );
    } on PlatformException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content:
              Text('Could not export report: ${error.message ?? error.code}'),
          backgroundColor: _green,
        ),
      );
    } on MissingPluginException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('CSV export is not available on this device'),
          backgroundColor: _green,
        ),
      );
    }
  }

  Future<void> _selectRange(RangePreset p, DateRange range) async {
    if (p == RangePreset.custom) {
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2020),
        lastDate: DateTime(2035),
        initialDateRange: DateTimeRange(start: range.start, end: range.end),
        builder: (context, child) => Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: _green,
              onPrimary: Colors.white,
              onSurface: Color(0xFF1F1F1F),
            ),
          ),
          child: child!,
        ),
      );
      if (picked != null) {
        ref.read(performanceRangeProvider.notifier).state =
            DateRange.custom(picked.start, picked.end);
      }
    } else {
      ref.read(performanceRangeProvider.notifier).state =
          DateRange.fromPreset(p);
    }
  }

  Widget _header(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Row(
        children: [
          GestureDetector(
            onTap: () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go(Routes.home);
              }
            },
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: _webLine),
              ),
              child: const Icon(
                Icons.arrow_back,
                size: 20,
                color: Color(0xFF1F1F1F),
              ),
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              'Performance',
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 19,
                fontWeight: FontWeight.w700,
                color: Color(0xFF1F1F1F),
              ),
            ),
          ),
          IconButton(
            onPressed: _onExportReport,
            tooltip: 'Export Report',
            icon: const Icon(Icons.download_outlined, color: _green),
          ),
        ],
      ),
    );
  }

  Widget _error(Object? error) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$error',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Montserrat',
                color: Color(0xFF6B6B6B),
              ),
            ),
            TextButton(
              onPressed: () => ref.invalidate(tasksProvider),
              child: const Text('Retry', style: TextStyle(color: _green)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _empty(DateRange range) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.insights_outlined, size: 56, color: Colors.grey.shade400),
          const SizedBox(height: 12),
          Text(
            'No activity for ${range.summary.toLowerCase()}',
            style: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Color(0xFF6B6B6B),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Try a wider date range.',
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 13,
              color: Color(0xFF9B9B9B),
            ),
          ),
        ],
      ),
    );
  }
}

/// Lifts its child slightly while hovered (web cards).
class _WebHoverLift extends StatefulWidget {
  const _WebHoverLift({required this.child});
  final Widget child;

  @override
  State<_WebHoverLift> createState() => _WebHoverLiftState();
}

class _WebHoverLiftState extends State<_WebHoverLift> {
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
