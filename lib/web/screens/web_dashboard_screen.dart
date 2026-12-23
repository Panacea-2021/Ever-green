import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth/permissions.dart';
import '../../core/data/evergreen_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../core/router/routes.dart';
import '../../features/amcs/data/amc_provider.dart';
import '../../features/tasks/domain/models/task_item.dart';
import '../../features/amcs/domain/models/amc_contract.dart';
import '../../features/auth/domain/models/user_model.dart';
import '../../features/dashboard/data/analytics_history_provider.dart';
import '../../features/reports/data/reports_provider.dart';
import '../../features/dashboard/data/analytics_provider.dart';
import '../../features/dashboard/data/dashboard_repository.dart';
import '../../features/dashboard/data/dashboard_snapshot.dart';
import '../../features/users/data/user_provider.dart' show usersListProvider;
import '../../shared/providers/auth_state_provider.dart';
import '../theme/web_tokens.dart';

void _retryDashboardData(WidgetRef ref) {
  ref
    ..invalidate(tasksProvider)
    ..invalidate(taskCountsProvider)
    ..invalidate(usersListProvider)
    ..invalidate(dashboardUsersProvider)
    ..invalidate(userStatsProvider)
    ..invalidate(companiesProvider)
    ..invalidate(monthlyStatsProvider)
    ..invalidate(dashboardAnalyticsProvider)
    ..invalidate(analyticsHistoryProvider);
}

/// Authenticated web dashboard with charts and visualizations
class WebDashboardScreen extends ConsumerWidget {
  const WebDashboardScreen({super.key});

  static const _green = Color(0xFF106220);
  static const _red = Color(0xFFD32F2F);
  static const _orange = Color(0xFFE08600);
  static const _blue = Color(0xFF1565C0);
  static const _purple = Color(0xFF6A1B9A);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final role = ref.watch(currentUserRoleProvider);
    // Only load renewals data for roles that can view them (EG Super Admin, Manager)
    final renewals = Permissions.canViewRenewals(role)
        ? ref.watch(amcRenewalsProvider)
        : const <AmcContract>[];
    final user = ref.watch(currentUserProvider);
    // Last session's totals stand in until the live data arrives.
    final snapshot = ref.watch(dashboardSnapshotProvider).valueOrNull;
    final taskCountsAsync = ref.watch(taskCountsProvider);
    final taskCounts = taskCountsAsync.valueOrNull ?? snapshot?.tasks;
    final statusCounts = tasksByStatusOf(taskCounts ?? const TaskCounts({}));

    bool pending(AsyncValue<Object?> v) => !v.hasValue && !v.hasError;
    final taskCountsLoading = pending(taskCountsAsync) && taskCounts == null;
    final needsCompanies = Permissions.canViewRenewals(role) ||
        Permissions.canViewOrgOverview(role);
    final companiesAsync = needsCompanies ? ref.watch(companiesProvider) : null;
    final companiesLoading = companiesAsync != null && pending(companiesAsync);
    final companies = companiesAsync?.valueOrNull;
    final companyCount = companies?.length ?? snapshot?.companyCount;

    final openStatusCount = statusCounts['Open'] ?? 0;
    // Same stages as the Task Board: "Completed" = work done, awaiting
    // confirmation; "Confirmed" = fully closed.
    final completedCount = statusCounts['Completed'] ?? 0;
    final confirmedCount = statusCounts['Closed'] ?? 0;
    final inProgressCount = statusCounts['In Progress'] ?? 0;
    final holdCount = statusCounts['Hold'] ?? 0;

    VoidCallback? open(String route, {Object? extra}) =>
        Permissions.canAccessRoute(role, route)
            ? () => context.go(route, extra: extra)
            : null;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAF9),
      body: Stack(
        children: [
          // Background decoration
          Positioned.fill(
            child: CustomPaint(
              painter: _BackgroundPainter(),
            ),
          ),
          // Content
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(28, 26, 28, 36),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1440),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Welcome Header
                    _WelcomeHeader(userName: user?.name ?? 'User'),
                    const SizedBox(height: 20),

                    if (taskCountsAsync.hasError) ...[
                      _DashboardDataError(
                        message: l10n?.taskTotalsCouldNotBeLoaded ??
                            'Task totals could not be loaded.',
                        onRetry: () => _retryDashboardData(ref),
                      ),
                      const SizedBox(height: 20),
                    ],

                    if (Permissions.canViewOrgOverview(role)) ...[
                      _WebOrganizationSections(
                        companyCount: companyCount,
                        taskCount: taskCounts?.total,
                        onOpenUsers: open(Routes.usersList),
                        onOpenPocs: open(Routes.usersList, extra: {'tab': 4}),
                        onOpenCompanyManagers:
                            open(Routes.usersList, extra: {'tab': 3}),
                        onOpenManagers:
                            open(Routes.usersList, extra: {'tab': 2}),
                        onOpenServiceEngineers:
                            open(Routes.usersList, extra: {'tab': 5}),
                        onOpenAmcs: open(Routes.amcs),
                        onOpenTasks: open(Routes.tasks),
                      ),
                      const SizedBox(height: 20),
                    ],

                    _TaskStatusChart(
                      open: openStatusCount,
                      inProgress: inProgressCount,
                      hold: holdCount,
                      completed: completedCount,
                      confirmed: confirmedCount,
                      loading: taskCountsLoading,
                    ),
                    const SizedBox(height: 20),

                    // AMC Renewals section - only visible to EG Super Admin and Manager
                    if (Permissions.canViewRenewals(role))
                      _RenewalsPanel(
                        renewals: renewals,
                        loading: companiesLoading,
                        onViewAll: open(Routes.amcRenewals),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WebOrganizationSections extends ConsumerWidget {
  const _WebOrganizationSections({
    required this.companyCount,
    this.taskCount,
    required this.onOpenUsers,
    required this.onOpenPocs,
    required this.onOpenCompanyManagers,
    required this.onOpenManagers,
    required this.onOpenServiceEngineers,
    required this.onOpenAmcs,
    required this.onOpenTasks,
  });

  final int? companyCount;
  final int? taskCount;
  final VoidCallback? onOpenUsers;
  final VoidCallback? onOpenPocs;
  final VoidCallback? onOpenCompanyManagers;
  final VoidCallback? onOpenManagers;
  final VoidCallback? onOpenServiceEngineers;
  final VoidCallback? onOpenAmcs;
  final VoidCallback? onOpenTasks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final analytics = ref.watch(dashboardAnalyticsProvider);
    final history = ref.watch(analyticsHistoryProvider);
    final snapshot = ref.watch(dashboardSnapshotProvider).valueOrNull;

    final data = analytics.valueOrNull;
    final users = data?.usersByRole ??
        (snapshot != null && snapshot.usersByRole.isNotEmpty
            ? snapshot.usersByRole
            : const <UserRole, int>{});

    // Business Summary is rendered immediately (with available/placeholder
    // values) so it is the first visible dashboard content; only the
    // Overview/Reports sections wait for analytics to finish loading.
    final businessSummary = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _WebDashboardSectionHeading(
          title: l10n?.businessSummary ?? 'Business Summary',
        ),
        const SizedBox(height: 12),
        _WebDashboardMetricGrid(
          desktopColumns: 3,
          children: [
            _WebDashboardMetricCard(
              title: l10n?.totalUsers ?? 'Users',
              value: data?.totalUsers ?? snapshot?.totalUsers ?? 0,
              subtitle: l10n?.acrossAccessLevels ?? 'Across access levels',
              icon: Icons.groups_outlined,
              color: WebDashboardScreen._blue,
              highlight: true,
              onTap: onOpenUsers,
            ),
            _WebDashboardMetricCard(
              title: 'AMCs',
              value: companyCount ?? 0,
              subtitle: 'All AMCs',
              icon: Icons.apartment_outlined,
              color: WebDashboardScreen._green,
              highlight: true,
              onTap: onOpenAmcs,
            ),
            _WebDashboardMetricCard(
              title: l10n?.totalTasks ?? 'Tasks',
              value: taskCount ?? data?.totalTasks ?? 0,
              subtitle: l10n?.allStatuses ?? 'All statuses',
              icon: Icons.checklist_rtl_outlined,
              color: WebDashboardScreen._purple,
              highlight: true,
              onTap: onOpenTasks,
            ),
          ],
        ),
      ],
    );

    final serviceEngineers = (users[UserRole.seniorTechnician] ?? 0) +
        (users[UserRole.technician] ?? 0) +
        (users[UserRole.coldRoomTechnician] ?? 0);

    final overview = <Widget>[
      _WebDashboardSectionHeading(
        title: l10n?.overview ?? 'Overview',
      ),
      const SizedBox(height: 12),
      _WebDashboardMetricGrid(
        desktopColumns: 4,
        children: [
          _OverviewMetricCard(
            title: l10n?.egManagers ?? 'EG Managers',
            value: users[UserRole.manager] ?? 0,
            metric: TrendMetric.managers,
            icon: Icons.admin_panel_settings_outlined,
            color: const Color(0xFF9E663B),
            onTap: onOpenManagers,
          ),
          _OverviewMetricCard(
            title: l10n?.companyManagers ?? 'Company Managers',
            value: users[UserRole.clientAdmin] ?? 0,
            metric: TrendMetric.companyManagers,
            icon: Icons.groups_outlined,
            color: const Color(0xFF775DAC),
            onTap: onOpenCompanyManagers,
          ),
          _OverviewMetricCard(
            title: l10n?.pocLabel ?? 'POC',
            value: users[UserRole.client] ?? 0,
            metric: TrendMetric.poc,
            icon: Icons.person_outline,
            color: const Color(0xFF2E8B45),
            onTap: onOpenPocs,
          ),
          _OverviewMetricCard(
            title: l10n?.serviceEngineers ?? 'Service Engineers',
            value: serviceEngineers,
            metric: TrendMetric.technicians,
            icon: Icons.build_outlined,
            color: const Color(0xFF5B899E),
            onTap: onOpenServiceEngineers,
          ),
        ],
      ),
    ];

    if (data == null) {
      if (analytics.hasError || history.hasError) {
        return _DashboardDataError(
          message: l10n?.orgAnalyticsCouldNotBeLoaded ??
              'Organization analytics could not be loaded.',
          error: analytics.error ?? history.error,
          onRetry: () => _retryDashboardData(ref),
        );
      }
      // Render Business Summary immediately with available company/task
      // counts (and Overview from the saved snapshot); Reports wait on the
      // live analytics.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          businessSummary,
          if (users.isNotEmpty) ...[
            const SizedBox(height: 24),
            ...overview,
          ],
          const SizedBox(height: 20),
          const _DashboardAnalyticsLoading(),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        businessSummary,
        const SizedBox(height: 24),
        ...overview,
        const SizedBox(height: 24),
        _WebDashboardReports(
          analytics: data,
          onOpenTasks: onOpenTasks,
        ),
      ],
    );
  }
}

class _WebDashboardSectionHeading extends StatelessWidget {
  const _WebDashboardSectionHeading({
    required this.title,
  }) : subtitle = null;

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 4,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
        if (subtitle != null && subtitle!.trim().isNotEmpty)
          Text(
            subtitle!,
            style: TextStyle(
              fontSize: 13,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}

class _WebDashboardMetricGrid extends StatelessWidget {
  const _WebDashboardMetricGrid({
    required this.children,
    required this.desktopColumns,
  });

  final List<Widget> children;
  final int desktopColumns;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = (constraints.maxWidth >= 900
                ? desktopColumns
                : constraints.maxWidth >= 620
                    ? 2
                    : 1)
            .clamp(1, children.length)
            .toInt();
        const gap = 14.0;
        final cardWidth =
            (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final child in children)
              SizedBox(width: cardWidth, child: child),
          ],
        );
      },
    );
  }
}

class _WebDashboardMetricCard extends StatefulWidget {
  const _WebDashboardMetricCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    this.subtitle,
    this.trend,
    this.onTap,
    this.valueKey,
    this.compact = false,
    this.highlight = false,
    this.coloredBorder = true,
  }) : invertTrend = false;

  final String title;
  final int value;
  final IconData icon;
  final Color color;
  final String? subtitle;
  final Trend? trend;
  final bool invertTrend;
  final VoidCallback? onTap;
  final Key? valueKey;
  final bool compact;
  final bool highlight;
  final bool coloredBorder;

  @override
  State<_WebDashboardMetricCard> createState() =>
      _WebDashboardMetricCardState();
}

class _WebDashboardMetricCardState extends State<_WebDashboardMetricCard> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final positive = widget.trend == null
        ? null
        : (widget.invertTrend
            ? !widget.trend!.isPositive
            : widget.trend!.isPositive);
    final trendColor = positive == null
        ? null
        : positive
            ? WebDashboardScreen._green
            : WebDashboardScreen._red;
    final radius = BorderRadius.circular(12);

    final surface = widget.highlight
        ? AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            constraints: BoxConstraints(
              minHeight: widget.compact ? 100 : 136,
            ),
            padding: EdgeInsets.all(widget.compact ? 10 : 16),
            transform: Matrix4.translationValues(0, _hovered ? -2 : 0, 0),
            transformAlignment: Alignment.center,
            decoration: BoxDecoration(
              color: widget.color.withValues(
                alpha: _hovered ? 0.095 : 0.055,
              ),
              borderRadius: radius,
              border: Border.all(
                color: widget.coloredBorder
                    ? widget.color.withValues(
                        alpha: _hovered ? 0.48 : 0.24,
                      )
                    : const Color(0xFFE8E8E8),
              ),
              boxShadow: [
                BoxShadow(
                  color: widget.color.withValues(
                    alpha: _hovered ? 0.12 : 0.045,
                  ),
                  blurRadius: _hovered ? 14 : 8,
                  offset: Offset(0, _hovered ? 6 : 3),
                ),
              ],
            ),
            child: _buildContent(positive, trendColor),
          )
        : Container(
            constraints: BoxConstraints(
              minHeight: widget.compact ? 100 : 136,
            ),
            padding: EdgeInsets.all(widget.compact ? 10 : 16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: radius,
              border: Border.all(
                color: const Color(0xFFE8E8E8),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.035),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: _buildContent(positive, trendColor),
          );
    final interactiveSurface = widget.highlight
        ? AnimatedScale(
            scale: _pressed ? 0.99 : 1,
            duration: const Duration(milliseconds: 100),
            curve: Curves.easeOut,
            child: surface,
          )
        : surface;

    final mouseRegion = MouseRegion(
      cursor: widget.onTap == null
          ? SystemMouseCursors.basic
          : SystemMouseCursors.click,
      onEnter: widget.highlight ? (_) => setState(() => _hovered = true) : null,
      onExit: widget.highlight ? (_) => setState(() => _hovered = false) : null,
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: radius,
        hoverColor: Colors.transparent,
        highlightColor: Colors.transparent,
        splashColor: widget.highlight
            ? widget.color.withValues(alpha: 0.12)
            : Colors.transparent,
        splashFactory:
            widget.highlight ? InkRipple.splashFactory : NoSplash.splashFactory,
        onHighlightChanged: widget.highlight
            ? (pressed) => setState(() => _pressed = pressed)
            : null,
        child: interactiveSurface,
      ),
    );

    return mouseRegion;
  }

  Widget _buildContent(bool? positive, Color? trendColor) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: widget.compact ? 34 : 38,
              height: widget.compact ? 34 : 38,
              decoration: BoxDecoration(
                color: const Color(0xFFF5F5F5),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                widget.icon,
                color: widget.color,
                size: widget.compact ? 18 : 20,
              ),
            ),
            SizedBox(width: widget.compact ? 8 : 10),
            Expanded(
              child: Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF555555),
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: widget.compact ? 6 : 14),
        Text(
          '${widget.value}',
          key: widget.valueKey,
          style: widget.compact
              ? const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1A1A1A),
                  letterSpacing: -0.5,
                )
              : const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1A1A1A),
                  letterSpacing: -0.5,
                ),
        ),
        SizedBox(height: widget.compact ? 1 : 4),
        if (widget.trend != null)
          Row(
            children: [
              Icon(
                positive! ? Icons.arrow_upward : Icons.arrow_downward,
                color: trendColor,
                size: 13,
              ),
              const SizedBox(width: 3),
              Text(
                '${widget.trend!.percent}% vs last month',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: trendColor,
                ),
              ),
            ],
          )
        else if (widget.subtitle != null)
          Text(
            widget.subtitle!,
            style: const TextStyle(
              fontSize: 12,
              color: Color(0xFF777777),
            ),
          ),
      ],
    );
  }
}

class _OverviewMetricCard extends ConsumerWidget {
  const _OverviewMetricCard({
    required this.title,
    required this.value,
    required this.metric,
    required this.icon,
    required this.color,
    this.onTap,
  });

  final String title;
  final int value;
  final TrendMetric metric;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _WebDashboardMetricCard(
      title: title,
      value: value,
      icon: icon,
      color: color,
      trend: ref.watch(trendProvider(metric)),
      highlight: true,
      onTap: onTap,
    );
  }
}

enum _DashboardReportMetric {
  users('Users'),
  tasks('Tasks'),
  equipment('Equipment');

  const _DashboardReportMetric(this.label);
  final String label;
}

class _WebDashboardReports extends ConsumerStatefulWidget {
  const _WebDashboardReports({
    required this.analytics,
    required this.onOpenTasks,
  });

  final DashboardAnalytics analytics;
  final VoidCallback? onOpenTasks;

  @override
  ConsumerState<_WebDashboardReports> createState() =>
      _WebDashboardReportsState();
}

class _WebDashboardReportsState extends ConsumerState<_WebDashboardReports> {
  _DashboardReportMetric _metric = _DashboardReportMetric.users;

  TrendMetric get _barMetric => switch (_metric) {
        _DashboardReportMetric.users => TrendMetric.technicians,
        _DashboardReportMetric.tasks => TrendMetric.openTasks,
        _DashboardReportMetric.equipment => TrendMetric.equipment,
      };

  TrendMetric get _lineMetric => switch (_metric) {
        _DashboardReportMetric.users => TrendMetric.companyManagers,
        _DashboardReportMetric.tasks => TrendMetric.closedTasks,
        _DashboardReportMetric.equipment => TrendMetric.amcs,
      };

  String get _chartTitle {
    final l10n = AppLocalizations.of(context);
    return switch (_metric) {
      _DashboardReportMetric.users =>
        l10n?.usersByAccessLevel ?? 'Users by Access Level',
      _DashboardReportMetric.tasks => l10n?.taskThroughput ?? 'Task Throughput',
      _DashboardReportMetric.equipment =>
        l10n?.equipmentAndContracts ?? 'Equipment & Contracts',
    };
  }

  (String, String) get _legendLabels {
    final l10n = AppLocalizations.of(context);
    return switch (_metric) {
      _DashboardReportMetric.users => (
          l10n?.serviceEngineers ?? 'Service Engineers',
          l10n?.companyManagers ?? 'Company Managers'
        ),
      _DashboardReportMetric.tasks => (
          l10n?.openLabel ?? 'Open',
          l10n?.closedLabel ?? 'Confirmed'
        ),
      _DashboardReportMetric.equipment => (
          l10n?.equipmentLabel ?? 'Equipment',
          l10n?.amcsLabel ?? 'AMCs'
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final selectedYear = DateTime.now().year;
    final snapshots = ref.watch(yearSnapshotsProvider(selectedYear));
    final reportSnapshots = snapshots.length <= 7
        ? snapshots
        : snapshots.sublist(snapshots.length - 7);
    // When a year has no monthly data, still render all 12 months at zero
    // instead of a blank chart.
    final bars = reportSnapshots.isEmpty
        ? List<double>.filled(12, 0.0)
        : [
            for (final snapshot in reportSnapshots)
              snapshot.metric(_barMetric).toDouble(),
          ];
    final line = reportSnapshots.isEmpty
        ? List<double>.filled(12, 0.0)
        : [
            for (final snapshot in reportSnapshots)
              snapshot.metric(_lineMetric).toDouble(),
          ];
    final labels = reportSnapshots.isEmpty
        ? const [
            'Jan',
            'Feb',
            'Mar',
            'Apr',
            'May',
            'Jun',
            'Jul',
            'Aug',
            'Sep',
            'Oct',
            'Nov',
            'Dec'
          ]
        : reportSnapshots.map(snapshotMonthLabel).toList();
    final labelsForLegend = _legendLabels;
    final taskCounts = ref.watch(taskCountsProvider).valueOrNull;
    final openCount = taskCounts?.of(ServiceStatus.open) ?? 0;
    final closedCount = taskCounts?.of(ServiceStatus.closed) ?? 0;
    return _DashboardPanelCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _WebDashboardSectionHeading(
            title: 'Reports',
          ),
          const SizedBox(height: 14),
          _WebDashboardMetricGrid(
            desktopColumns: 2,
            children: [
              _WebDashboardMetricCard(
                title: l10n?.openTasks ?? 'Open Tasks',
                value: openCount,
                icon: Icons.assignment_outlined,
                color: WebDashboardScreen._green,
                onTap: () => context.go(Routes.tasks, extra: TaskStatus.open),
                valueKey: const ValueKey('web-report-open-tasks-count'),
                compact: true,
                highlight: true,
                coloredBorder: false,
              ),
              _WebDashboardMetricCard(
                title: l10n?.closedTasks ?? 'Confirmed Tasks',
                value: closedCount,
                icon: Icons.task_alt,
                color: const Color(0xFF5B899E),
                onTap: () => context.go(Routes.tasks, extra: TaskStatus.closed),
                valueKey: const ValueKey('web-report-closed-tasks-count'),
                compact: true,
                highlight: true,
                coloredBorder: false,
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: Text(
                  _chartTitle,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1A1A1A),
                  ),
                ),
              ),
              Text(
                '$selectedYear',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF1A1A1A),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 18,
            runSpacing: 8,
            children: [
              _ReportLegend(
                color: WebDashboardScreen._green,
                label: labelsForLegend.$1,
              ),
              _ReportLegend(
                color: WebDashboardScreen._blue,
                label: labelsForLegend.$2,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final metric in _DashboardReportMetric.values) ...[
                  _ReportTab(
                    key: ValueKey('report-tab-${metric.label}'),
                    label: (metric == _DashboardReportMetric.users
                        ? (l10n?.users ?? 'Users')
                        : metric == _DashboardReportMetric.tasks
                            ? (l10n?.tasks ?? 'Tasks')
                            : (l10n?.equipmentLabel ?? 'Equipment')),
                    selected: _metric == metric,
                    onTap: () => setState(() => _metric = metric),
                  ),
                  if (metric != _DashboardReportMetric.values.last)
                    const SizedBox(width: 4),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 300,
            child: _buildCombinedChart(
              bars,
              line,
              labels,
              labelsForLegend,
              independentScales: _metric == _DashboardReportMetric.equipment,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCombinedChart(
    List<double> bars,
    List<double> line,
    List<String> labels,
    (String, String) legend, {
    bool independentScales = false,
  }) {
    final n = labels.length;
    if (n == 0) {
      return const Center(
        child: Text(
          'No data yet',
          style: TextStyle(color: Color(0xFF888888), fontSize: 13),
        ),
      );
    }
    final barMax = [...bars, 1.0].reduce((a, b) => a > b ? a : b);
    final lineMax = [...line, 1.0].reduce((a, b) => a > b ? a : b);
    final maxY = ((independentScales
                ? barMax
                : [barMax, lineMax].reduce((a, b) => a > b ? a : b)) *
            1.25)
        .ceilToDouble();
    final interval =
        (maxY / 4).ceilToDouble().clamp(1.0, double.infinity).toDouble();
    final lineMaxY = independentScales ? (lineMax * 1.25).ceilToDouble() : maxY;
    final lineInterval =
        (lineMaxY / 4).ceilToDouble().clamp(1.0, double.infinity);
    double lineHeight(int index) {
      final value = index < line.length ? line[index] : 0;
      if (!independentScales || lineMaxY == 0) return value.toDouble();
      return value / lineMaxY * maxY;
    }

    return BarChart(
      BarChartData(
        alignment: BarChartAlignment.spaceAround,
        groupsSpace: 16,
        minY: 0,
        maxY: maxY,
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) => const Color(0xFF1A1A1A),
            tooltipBorderRadius: BorderRadius.circular(8),
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            getTooltipItem: (group, _, rod, rodIndex) {
              final index = group.x;
              if (index < 0 || index >= n) return null;
              final isGreen = rodIndex == 0;
              final label = isGreen ? legend.$1 : legend.$2;
              final value = isGreen
                  ? (index < bars.length ? bars[index].round() : 0)
                  : (index < line.length ? line[index].round() : 0);
              return BarTooltipItem(
                '${labels[index]}\n$label: $value',
                const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              );
            },
          ),
        ),
        titlesData: FlTitlesData(
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 36,
              interval: interval,
              getTitlesWidget: (value, _) => Text(
                value.toInt().toString(),
                style: const TextStyle(
                  fontSize: 10,
                  color: Color(0xFF888888),
                ),
              ),
            ),
          ),
          rightTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: independentScales,
              reservedSize: independentScales ? 32 : 0,
              interval: interval,
              getTitlesWidget: (value, _) {
                if (!independentScales || maxY == 0) {
                  return const SizedBox.shrink();
                }
                final amc = value / maxY * lineMaxY;
                final nearest = (amc / lineInterval).round() * lineInterval;
                if ((amc - nearest).abs() > lineInterval * 0.15) {
                  return const SizedBox.shrink();
                }
                return Text(
                  nearest.toInt().toString(),
                  style: const TextStyle(
                    fontSize: 10,
                    color: WebDashboardScreen._blue,
                  ),
                );
              },
            ),
          ),
          topTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 24,
              getTitlesWidget: (value, _) {
                final index = value.toInt();
                if (index < 0 || index >= n || (value - index).abs() > 0.01) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    labels[index],
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight:
                          index >= n - 2 ? FontWeight.w700 : FontWeight.w400,
                      color: index >= n - 2
                          ? WebDashboardScreen._green
                          : const Color(0xFF777777),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: interval,
          getDrawingHorizontalLine: (_) => const FlLine(
            color: Color(0xFFEEEEEE),
            strokeWidth: 1,
          ),
        ),
        borderData: FlBorderData(show: false),
        barGroups: [
          for (var index = 0; index < n; index++)
            BarChartGroupData(
              x: index,
              barsSpace: 4,
              barRods: [
                BarChartRodData(
                  toY: index < bars.length ? bars[index] : 0,
                  width: 14,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(4),
                  ),
                  gradient: const LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [Color(0xFF3AA05A), WebTokens.green],
                  ),
                ),
                BarChartRodData(
                  toY: lineHeight(index),
                  width: 14,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(4),
                  ),
                  color: WebDashboardScreen._blue,
                ),
              ],
            ),
        ],
      ),
      duration: Duration.zero,
    );
  }
}

class _ReportTab extends StatelessWidget {
  const _ReportTab({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(9),
        gradient: selected
            ? const LinearGradient(
                colors: [Color(0xFF106220), Color(0xFF1A801A)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              )
            : null,
        color: selected ? null : Colors.transparent,
        boxShadow: selected
            ? [
                BoxShadow(
                  color: const Color(0xFF106220).withValues(alpha: 0.25),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              label,
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white : const Color(0xFF1F1F1F),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ReportLegend extends StatelessWidget {
  const _ReportLegend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: Color(0xFF666666)),
        ),
      ],
    );
  }
}

class _DashboardPanelCard extends StatelessWidget {
  const _DashboardPanelCard({
    required this.padding,
    required this.child,
  });

  final EdgeInsetsGeometry padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE8E8E8)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _DashboardAnalyticsLoading extends StatefulWidget {
  const _DashboardAnalyticsLoading();

  @override
  State<_DashboardAnalyticsLoading> createState() =>
      _DashboardAnalyticsLoadingState();
}

class _DashboardAnalyticsLoadingState extends State<_DashboardAnalyticsLoading>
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
        return LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 900
                ? 3
                : constraints.maxWidth >= 620
                    ? 2
                    : 1;
            const gap = 14.0;
            final cardWidth =
                (constraints.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (var i = 0; i < 3; i++)
                  SizedBox(
                    width: cardWidth,
                    child: _buildSkeletonCard(opacity, i),
                  ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildSkeletonCard(double opacity, int index) {
    return Container(
      constraints: const BoxConstraints(minHeight: 136),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Color.lerp(
          const Color(0xFFF8F9FA),
          const Color(0xFFEEF0F2),
          opacity,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE8E8E8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: Color.lerp(
                    const Color(0xFFE8EBE8),
                    const Color(0xFFD0D5D0),
                    opacity,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(width: 10),
              Container(
                height: 14,
                width: 60 + (index * 15.0),
                decoration: BoxDecoration(
                  color: Color.lerp(
                    const Color(0xFFE8EBE8),
                    const Color(0xFFD8DBD8),
                    opacity,
                  ),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            height: 28,
            width: 50,
            decoration: BoxDecoration(
              color: Color.lerp(
                const Color(0xFFE0E3E0),
                const Color(0xFFD0D3D0),
                opacity,
              ),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(height: 4),
          Container(
            height: 12,
            width: 100,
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
    );
  }
}

class _DashboardDataError extends StatelessWidget {
  const _DashboardDataError({
    required this.message,
    required this.onRetry,
    this.error,
  });

  final String message;
  final Object? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF5F5F5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE8E8E8)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: WebDashboardScreen._red),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF7B241C),
                  ),
                ),
                if (error != null)
                  Text(
                    '$error',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF7B241C),
                    ),
                  ),
              ],
            ),
          ),
          TextButton(onPressed: onRetry, child: Text(l10n?.retry ?? 'Retry')),
        ],
      ),
    );
  }
}

class _WelcomeHeader extends StatelessWidget {
  const _WelcomeHeader({required this.userName});
  final String userName;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final l10n = AppLocalizations.of(context);
    final greeting = now.hour < 12
        ? (l10n?.goodMorning ?? 'Good morning')
        : now.hour < 17
            ? (l10n?.goodAfternoon ?? 'Good afternoon')
            : (l10n?.goodEvening ?? 'Good evening');

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$greeting, $userName 👋',
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1A1A1A),
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                l10n?.dashboardSubtitle ??
                    'Here\'s what\'s happening with your tasks today.',
                style: TextStyle(
                  fontSize: 15,
                  color: Colors.grey.shade600,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE5E5E5)),
          ),
          child: Row(
            children: [
              Text(
                _formatDate(now),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF333333),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _formatDate(DateTime d) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return '${days[d.weekday - 1]}, ${months[d.month - 1]} ${d.day}, ${d.year}';
  }
}

class _TaskStatusChart extends StatelessWidget {
  const _TaskStatusChart({
    required this.open,
    required this.inProgress,
    required this.hold,
    required this.completed,
    required this.confirmed,
    required this.loading,
  });

  final int open;
  final int inProgress;
  final int hold;
  final int completed;
  final int confirmed;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final total = open + inProgress + hold + completed + confirmed;
    final data = [
      _ChartData('Open', open, WebDashboardScreen._orange),
      _ChartData('In Progress', inProgress, WebDashboardScreen._blue),
      _ChartData('Hold', hold, const Color(0xFF9E9E9E)),
      _ChartData('Completed', completed, const Color(0xFF00897B)),
      _ChartData('Confirmed', confirmed, WebDashboardScreen._green),
    ];

    final rawMax = data.isEmpty
        ? 0.0
        : data.map((e) => e.value.toDouble()).reduce((a, b) => a > b ? a : b);
    // Nice tick interval so labels are evenly spaced and never overlap.
    const targetTicks = 5.0;
    final roughInterval = rawMax <= 0 ? 1.0 : rawMax / targetTicks;
    final magnitude = math
        .pow(10.0, (math.log(roughInterval) / math.ln10).floor())
        .toDouble();
    final residual = roughInterval / magnitude;
    final niceInterval = (residual <= 1.5
            ? 1.0
            : residual <= 3.0
                ? 2.0
                : residual <= 7.0
                    ? 5.0
                    : 10.0) *
        magnitude;
    final interval = niceInterval < 1.0 ? 1.0 : niceInterval;
    final maxY = ((rawMax / interval).ceil() * interval)
        .clamp(interval, double.infinity);

    return _DashboardPanelCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n?.taskStatusOverview ?? 'Task Status Overview',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF1A1A1A),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    l10n?.taskStatusDistribution ??
                        'Distribution of tasks by status',
                    style: const TextStyle(
                        fontSize: 13, color: const Color(0xFF666666)),
                  ),
                ],
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFF5F5F5),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '$total ${l10n?.totalLabel ?? 'total'}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF333333),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          if (loading)
            const SizedBox.shrink()
          else if (total == 0)
            SizedBox(
              height: 220,
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.inbox_outlined,
                      size: 48,
                      color: Colors.grey.shade400,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      l10n?.noTasksYet ?? 'No tasks yet',
                      style: TextStyle(
                        fontSize: 16,
                        color: Colors.grey.shade500,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            SizedBox(
              height: 270,
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: BarChart(
                      BarChartData(
                        alignment: BarChartAlignment.spaceEvenly,
                        maxY: maxY,
                        barTouchData: BarTouchData(
                          touchTooltipData: BarTouchTooltipData(
                            getTooltipColor: (_) => const Color(0xFF333333),
                            getTooltipItem: (group, groupIndex, rod, rodIndex) {
                              return BarTooltipItem(
                                '${data[group.x.toInt()].label}\n${data[group.x.toInt()].value}',
                                const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12,
                                ),
                              );
                            },
                          ),
                        ),
                        titlesData: FlTitlesData(
                          show: true,
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              getTitlesWidget: (value, meta) {
                                final labels = [
                                  l10n?.openLabel ?? 'Open',
                                  l10n?.taskStatusInProgress ?? 'In Progress',
                                  l10n?.taskStatusHold ?? 'Hold',
                                  'Completed',
                                  'Confirmed',
                                ];
                                return Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Text(
                                    labels[value.toInt()],
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF1A1A1A),
                                    ),
                                  ),
                                );
                              },
                              reservedSize: 30,
                            ),
                          ),
                          leftTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 32,
                              interval: interval,
                              getTitlesWidget: (value, meta) {
                                if (value < 0 || value > maxY) {
                                  return const SizedBox.shrink();
                                }
                                // Only render whole-number ticks.
                                if (value != value.toInt().toDouble()) {
                                  return const SizedBox.shrink();
                                }
                                return Text(
                                  '${value.toInt()}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFF999999),
                                  ),
                                );
                              },
                            ),
                          ),
                          rightTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                          topTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                        ),
                        gridData: FlGridData(
                          show: true,
                          drawVerticalLine: false,
                          horizontalInterval: interval,
                          getDrawingHorizontalLine: (value) => const FlLine(
                            color: Color(0xFFEEEEEE),
                            strokeWidth: 1,
                          ),
                        ),
                        borderData: FlBorderData(show: false),
                        barGroups: [
                          for (var i = 0; i < data.length; i++)
                            BarChartGroupData(
                              x: i,
                              barRods: [
                                BarChartRodData(
                                  toY: data[i].value.toDouble(),
                                  color: data[i].color,
                                  width: 32,
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(6),
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                      duration: Duration.zero,
                    ),
                  ),
                  const SizedBox(width: 48),
                  Expanded(
                    flex: 2,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (final d in data) ...[
                          _LegendItem(
                            key: ValueKey('web-dashboard-status-${d.label}'),
                            color: d.color,
                            label: d.label,
                            value: d.value,
                            percentage: total > 0 ? (d.value / total * 100) : 0,
                          ),
                          const SizedBox(height: 12),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ChartData {
  final String label;
  final int value;
  final Color color;
  const _ChartData(this.label, this.value, this.color);
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    super.key,
    required this.color,
    required this.label,
    required this.value,
    required this.percentage,
  });

  final Color color;
  final String label;
  final int value;
  final double percentage;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 96,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: Color(0xFF333333),
            ),
          ),
        ),
        SizedBox(
          width: 36,
          child: Text(
            '$value',
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: Color(0xFF333333),
            ),
          ),
        ),
        const SizedBox(width: 6),
        SizedBox(
          width: 52,
          child: Text(
            '(${percentage.toStringAsFixed(0)}%)',
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontSize: 12,
              color: Color(0xFF999999),
            ),
          ),
        ),
      ],
    );
  }
}

class _RenewalsPanel extends StatelessWidget {
  const _RenewalsPanel({
    required this.renewals,
    required this.loading,
    this.onViewAll,
  });

  final List<AmcContract> renewals;
  final bool loading;
  final VoidCallback? onViewAll;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final top = renewals.take(5).toList();

    return _DashboardPanelCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Text(
                    l10n?.amcRenewalsDue ?? 'AMC Renewals Due',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF1A1A1A),
                    ),
                  ),
                  if (renewals.isNotEmpty) ...[
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF5F5F5),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${renewals.length}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: WebDashboardScreen._red,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (onViewAll != null && renewals.isNotEmpty)
                TextButton(
                  onPressed: onViewAll,
                  child: Text(
                    l10n?.viewAll ?? 'View all',
                    style: const TextStyle(color: WebDashboardScreen._green),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (loading)
            _buildSkeleton()
          else if (top.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
              decoration: BoxDecoration(
                color: const Color(0xFFF5F5F5),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.verified_outlined,
                      color: WebDashboardScreen._green,
                      size: 28,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'All contracts active!',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF1A1A1A),
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'No renewals due at this time.',
                    style: TextStyle(
                      fontSize: 13,
                      color: Color(0xFF666666),
                    ),
                  ),
                ],
              ),
            )
          else
            Column(
              children: [
                for (var i = 0; i < top.length; i++)
                  _RenewalRow(contract: top[i], last: i == top.length - 1),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildSkeleton() {
    return Column(
      children: [
        for (var i = 0; i < 3; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade200,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: double.infinity,
                        height: 14,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade200,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        width: 100,
                        height: 12,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade200,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _RenewalRow extends StatelessWidget {
  const _RenewalRow({required this.contract, required this.last});

  final AmcContract contract;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final expired = contract.status() == AmcStatus.expired;
    final accent =
        expired ? WebDashboardScreen._red : WebDashboardScreen._orange;
    final days = contract.daysUntilExpiry();
    final sub = expired
        ? (l10n?.expiredDaysAgo(-days) ?? 'Expired ${-days} day(s) ago')
        : (days == 1
            ? (l10n?.expiresInDay ?? 'Expires in 1 day')
            : (l10n?.expiresInDays(days) ?? 'Expires in $days days'));

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        border: last
            ? null
            : const Border(
                bottom: BorderSide(color: Color(0xFFEEEEEE)),
              ),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFFF5F5F5),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.autorenew, size: 20, color: accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  contract.companyName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1A1A1A),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  sub,
                  style: TextStyle(
                    fontSize: 12,
                    color: accent,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          Icon(
            expired ? Icons.error_outline : Icons.schedule,
            size: 18,
            color: accent,
          ),
        ],
      ),
    );
  }
}

/// Custom painter for dashboard background with subtle gradient and pattern
class _BackgroundPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    // Main gradient background
    final rect = Rect.fromLTWH(0, 0, size.width, size.height);
    const gradient = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Color(0xFFF0F7F4), // Light mint
        Color(0xFFF8FAF9), // Off-white
        Color(0xFFFAFBFC), // Very light
        Color(0xFFF5F9F7), // Light green tint
      ],
      stops: [0.0, 0.3, 0.7, 1.0],
    );

    final paint = Paint()..shader = gradient.createShader(rect);
    canvas.drawRect(rect, paint);

    // Decorative circles in top-right corner
    final circlePaint = Paint()
      ..color = const Color(0xFF106220).withValues(alpha: 0.03)
      ..style = PaintingStyle.fill;

    canvas.drawCircle(
      Offset(size.width - 100, -50),
      200,
      circlePaint,
    );

    canvas.drawCircle(
      Offset(size.width + 50, 150),
      180,
      circlePaint..color = const Color(0xFF106220).withValues(alpha: 0.02),
    );

    // Decorative circle in bottom-left
    canvas.drawCircle(
      Offset(-80, size.height - 100),
      220,
      circlePaint..color = const Color(0xFF106220).withValues(alpha: 0.025),
    );

    // Subtle grid pattern
    final gridPaint = Paint()
      ..color = const Color(0xFF106220).withValues(alpha: 0.015)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;

    const gridSize = 60.0;
    for (double x = 0; x < size.width; x += gridSize) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        gridPaint,
      );
    }
    for (double y = 0; y < size.height; y += gridSize) {
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        gridPaint,
      );
    }

    // Top gradient overlay for depth
    final topGradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        const Color(0xFFE8F5E9).withValues(alpha: 0.3),
        Colors.transparent,
      ],
      stops: const [0.0, 0.3],
    );

    final topOverlayPaint = Paint()
      ..shader = topGradient
          .createShader(Rect.fromLTWH(0, 0, size.width, size.height * 0.4));
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height * 0.4),
      topOverlayPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
