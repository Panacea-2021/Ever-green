import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/data/evergreen_repository.dart';
import '../../../../core/models/backend_models.dart';
import '../../../../core/router/routes.dart';
import '../../../amcs/domain/models/amc_contract.dart';
import '../../data/report_exporter.dart';
import '../../data/reports_provider.dart';
import '../../domain/models/report_models.dart';

/// Reports & Analytics center for Super Admin
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({
    super.key,
    @visibleForTesting this.isWebOverride,
  });

  final bool? isWebOverride;

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  static const Color _green = Color(0xFF106220);
  static const Color _cream = Color(0xFFFBFCFA);

  bool get _isWeb => widget.isWebOverride ?? kIsWeb;

  int _selectedReport = 0; // 0=Dashboard, 1=Tasks, 2=Technicians, 3=AMCs, 4=Equipment, 5=SLA
  String? _amcCard;
  String? _equipmentCard;

  static const _reportTypes = [
    ('Dashboard', Icons.dashboard_outlined),
    ('Task Summary', Icons.assignment_outlined),
    ('Technician Performance', Icons.engineering_outlined),
    ('AMC Status', Icons.handshake_outlined),
    ('Equipment Health', Icons.precision_manufacturing_outlined),
    ('SLA Compliance', Icons.verified_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    if (_isWeb) return _webBuild();
    return _mobileBuild();
  }

  Widget _webBuild() {
    return Scaffold(
      backgroundColor: _cream,
      body: Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Horizontal report navigation
            _webReportTabBar(),
            const SizedBox(height: 16),
            _webDateRangeHeader(),
            const SizedBox(height: 16),
            Expanded(child: _webContent()),
          ],
        ),
      ),
    );
  }

  Widget _webReportTabBar() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < _reportTypes.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            _webTabItem(
              label: _reportTypes[i].$1,
              icon: _reportTypes[i].$2,
              selected: _selectedReport == i,
              onTap: () => setState(() => _selectedReport = i),
            ),
          ],
        ],
      ),
    );
  }

  Widget _webTabItem({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: selected
            ? const LinearGradient(
                colors: [Color(0xFF106220), Color(0xFF1A801A)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              )
            : null,
        color: selected ? null : Colors.white,
        border: Border.all(
          color: selected ? Colors.transparent : const Color(0xFFE3ECE5),
        ),
        boxShadow: selected
            ? [
                BoxShadow(
                  color: _green.withValues(alpha: 0.25),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ]
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          hoverColor: _green.withValues(alpha: 0.06),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: selected ? Colors.white : _green,
                ),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: selected ? Colors.white : const Color(0xFF1F1F1F),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _selectedRangeLabel() {
    final range = ref.watch(reportDateRangeProvider);
    if (range.isAll) return 'All';
    final ranges = [
      ('This Month', ReportDateRange.thisMonth),
      ('Last Month', ReportDateRange.lastMonth),
      ('Last 30 Days', ReportDateRange.last30Days),
      ('Last 90 Days', ReportDateRange.last90Days),
      ('This Year', ReportDateRange.thisYear),
    ];
    for (final r in ranges) {
      if (_isSameRange(range, r.$2())) return r.$1;
    }
    return 'Custom';
  }

  Widget _webDateRangeHeader() {
    final label = _selectedRangeLabel();

    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFE3ECE5)),
          ),
          child: Text(
            label,
            style: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Color(0xFF106220),
            ),
          ),
        ),
        const SizedBox(width: 8),
        PopupMenuButton<String>(
          tooltip: 'Date range',
          icon: const Icon(Icons.calendar_today, color: Color(0xFF106220)),
          onSelected: (value) {
            switch (value) {
              case 'All':
                ref.read(reportDateRangeProvider.notifier).state =
                    ReportDateRange.all;
                break;
              case 'This Month':
                ref.read(reportDateRangeProvider.notifier).state =
                    ReportDateRange.thisMonth();
                break;
              case 'Last Month':
                ref.read(reportDateRangeProvider.notifier).state =
                    ReportDateRange.lastMonth();
                break;
              case 'Last 30 Days':
                ref.read(reportDateRangeProvider.notifier).state =
                    ReportDateRange.last30Days();
                break;
              case 'Last 90 Days':
                ref.read(reportDateRangeProvider.notifier).state =
                    ReportDateRange.last90Days();
                break;
              case 'This Year':
                ref.read(reportDateRangeProvider.notifier).state =
                    ReportDateRange.thisYear();
                break;
              case 'Custom Date Range':
                _pickCustomRange();
                break;
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'All', child: Text('All')),
            PopupMenuItem(value: 'This Month', child: Text('This Month')),
            PopupMenuItem(value: 'Last Month', child: Text('Last Month')),
            PopupMenuItem(value: 'Last 30 Days', child: Text('Last 30 Days')),
            PopupMenuItem(value: 'Last 90 Days', child: Text('Last 90 Days')),
            PopupMenuItem(value: 'This Year', child: Text('This Year')),
            PopupMenuItem(value: 'Custom Date Range', child: Text('Custom Date Range')),
          ],
        ),
      ],
    );
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 3, now.month, now.day),
      lastDate: DateTime(now.year + 1, now.month, now.day),
      initialDateRange: () {
        final r = ref.read(reportDateRangeProvider);
        return DateTimeRange(
          start: r.from ?? DateTime(now.year, now.month, 1),
          end: r.to ?? now,
        );
      }(),
    );
    if (picked != null) {
      ref.read(reportDateRangeProvider.notifier).state =
          ReportDateRange(from: picked.start, to: picked.end);
    }
  }

  bool _isSameRange(ReportDateRange a, ReportDateRange b) {
    if (a.isAll || b.isAll) return a.isAll && b.isAll;
    return a.from!.day == b.from!.day &&
        a.from!.month == b.from!.month &&
        a.from!.year == b.from!.year &&
        a.to!.day == b.to!.day &&
        a.to!.month == b.to!.month &&
        a.to!.year == b.to!.year;
  }

  Widget _webContent() {
    return switch (_selectedReport) {
      0 => _webDashboard(),
      1 => _webTaskSummary(),
      2 => _webTechnicianPerformance(),
      3 => _webAmcStatus(),
      4 => _webEquipmentHealth(),
      5 => _webSlaCompliance(),
      _ => _webDashboard(),
    };
  }

  Widget _webDashboard() {
    final async = ref.watch(reportsDashboardProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator(color: _green)),
      error: (e, _) => _errorState('$e'),
      data: (data) => _webDashboardContent(data),
    );
  }

  Widget _webDashboardContent(ReportsDashboard data) {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _webHeader('Reports Dashboard', 'Overview of key metrics'),
          const SizedBox(height: 24),
          // KPI Cards
          LayoutBuilder(
            builder: (context, constraints) {
              final isNarrow = constraints.maxWidth < 900;
              if (isNarrow) {
                return Wrap(
                  spacing: 16,
                  runSpacing: 16,
                  children: [
                    for (final card in [
                      _kpiCard('Total Tasks', '${data.tasksSummary.total}',
                          Icons.assignment_outlined, const Color(0xFF1565C0),
                          '${data.tasksSummary.open} open',),
                      _kpiCard('Technicians', '${data.techniciansSummary.total}',
                          Icons.engineering_outlined, const Color(0xFF6A4BC4),
                          '${data.techniciansSummary.active} active',),
                      _kpiCard('Active AMCs', '${_amcCounts(data).active}',
                          Icons.handshake_outlined, const Color(0xFFE08600),
                          '${_amcCounts(data).expiringSoon} expiring soon',),
                      _kpiCard('SLA Compliance', '${data.slaCompliance}%',
                          Icons.verified_outlined, _green, _selectedRangeLabel(),),
                    ])
                      SizedBox(width: (constraints.maxWidth - 16) / 2, child: card),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(
                    child: _kpiCard(
                      'Total Tasks',
                      '${data.tasksSummary.total}',
                      Icons.assignment_outlined,
                      const Color(0xFF1565C0),
                      '${data.tasksSummary.open} open',
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: _kpiCard(
                      'Technicians',
                      '${data.techniciansSummary.total}',
                      Icons.engineering_outlined,
                      const Color(0xFF6A4BC4),
                      '${data.techniciansSummary.active} active',
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: _kpiCard(
                      'Active AMCs',
                      '${_amcCounts(data).active}',
                      Icons.handshake_outlined,
                      const Color(0xFFE08600),
                      '${_amcCounts(data).expiringSoon} expiring soon',
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: _kpiCard(
                      'SLA Compliance',
                      '${data.slaCompliance}%',
                      Icons.verified_outlined,
                      _green,
                      _selectedRangeLabel(),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 24),
          // Second row
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 900) {
                return Column(
                  children: [
                    _dashboardCard(
                      'Tasks Overview',
                      Icons.pie_chart_outline,
                      child: _tasksPieChart(data.tasksSummary),
                    ),
                    const SizedBox(height: 16),
                    _dashboardCard(
                      'Recent Activity',
                      Icons.history,
                      child: _recentActivityList(data.recentActivity),
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: _dashboardCard(
                      'Tasks Overview',
                      Icons.pie_chart_outline,
                      child: _tasksPieChart(data.tasksSummary),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    flex: 3,
                    child: _dashboardCard(
                      'Recent Activity',
                      Icons.history,
                      child: _recentActivityList(data.recentActivity),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 24),
          // Equipment & AMC row
          Row(
            children: [
              Expanded(
                child: _dashboardCard(
                  'Equipment Status',
                  Icons.precision_manufacturing_outlined,
                  child: _equipmentStatus(_equipmentCounts(data)),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _dashboardCard(
                  'AMC Summary',
                  Icons.handshake_outlined,
                  child: _amcSummary(_amcCounts(data)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _webHeader(String title, String subtitle) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0A3F15), Color(0xFF1A801A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: _green.withValues(alpha: 0.25),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(Icons.analytics_outlined, size: 24, color: Colors.white),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: Colors.white.withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
          ),
          _exportButton(),
        ],
      ),
    );
  }

  Widget _exportButton() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _showExportDialog(),
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Icon(Icons.download_outlined, size: 18, color: _green),
                SizedBox(width: 8),
                Text(
                  'Export',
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
    );
  }

  void _showExportDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Export Report',
          style: TextStyle(fontFamily: 'Montserrat', fontWeight: FontWeight.w600),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _exportOption(Icons.table_chart, 'Export as CSV', () {
              Navigator.pop(ctx);
              _exportCurrent('csv');
            }),
            const SizedBox(height: 8),
            _exportOption(Icons.picture_as_pdf, 'Export as PDF', () {
              Navigator.pop(ctx);
              _exportCurrent('pdf');
            }),
            const SizedBox(height: 8),
            _exportOption(Icons.grid_on, 'Export as Excel', () {
              Navigator.pop(ctx);
              _exportCurrent('excel');
            }),
          ],
        ),
      ),
    );
  }

  Future<void> _exportCurrent(String kind) async {
    final range = ref.read(reportDateRangeProvider);
    final period = range.isAll
        ? 'All'
        : '${_ymd(range.from!)} to ${_ymd(range.to!)}';
    final stamp = range.isAll
        ? 'all'
        : '${_ymd(range.from!)}_${_ymd(range.to!)}';
    final names = [
      'reports_dashboard',
      'task_summary',
      'technician_performance',
      'amc_status',
      'equipment_health',
      'sla_compliance',
    ];
    final name = names[_selectedReport.clamp(0, names.length - 1)];
    try {
      final sheets = await _sheetsForSelection();
      await downloadReport(
        kind: kind,
        filenameBase: '${name}_$stamp',
        period: period,
        sheets: sheets,
      );
      if (mounted) _showSnack('Report downloaded');
    } catch (_) {
      if (mounted) _showSnack('Could not export this report');
    }
  }

  Future<List<ReportSheet>> _sheetsForSelection() async {
    switch (_selectedReport) {
      case 1:
        return taskSummarySheets(await _ready(taskSummaryReportProvider));
      case 2:
        return technicianSheets(
          await _ready(technicianPerformanceReportProvider),
        );
      case 3:
        return amcSheets(await _ready(amcStatusReportProvider));
      case 4:
        return equipmentSheets(await _ready(equipmentHealthReportProvider));
      case 5:
        return slaSheets(await _ready(slaComplianceReportProvider));
      default:
        final dash = await _ready(reportsDashboardProvider);
        return dashboardSheets(
          ReportsDashboard(
            tasksSummary: dash.tasksSummary,
            techniciansSummary: dash.techniciansSummary,
            amcsSummary: _amcCounts(dash),
            equipmentSummary: _equipmentCounts(dash),
            slaCompliance: dash.slaCompliance,
            recentActivity: dash.recentActivity,
          ),
        );
    }
  }

  Future<T> _ready<T>(FutureProvider<T> provider) {
    final current = ref.read(provider);
    if (current.hasValue) return Future.value(current.requireValue);
    return ref.read(provider.future);
  }

  String _ymd(DateTime value) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${value.year}-${two(value.month)}-${two(value.day)}';
  }

  Widget _exportOption(IconData icon, String label, VoidCallback onTap) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE3ECE5)),
        ),
        child: Row(
          children: [
            Icon(icon, color: _green, size: 22),
            const SizedBox(width: 12),
            Text(
              label,
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: _green,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Widget _kpiCard(String title, String value, IconData icon, Color color, String subtitle) {
    return _HoverKpiCard(title: title, value: value, icon: icon, color: color, subtitle: subtitle);
  }



  Widget _dashboardCard(String title, IconData icon, {required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE3ECE5)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: _green),
              const SizedBox(width: 10),
              Text(
                title,
                style: const TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF14201A),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }

  Widget _tasksPieChart(TasksSummary data) {
    final segments = [
      ('Open', data.open, const Color(0xFFE08600)),
      ('Hold', data.hold, const Color(0xFF6A4BC4)),
      ('In Progress', data.inProgress, const Color(0xFF1565C0)),
      ('Completed', data.completed, _green),
      ('Confirmed', data.confirmed, const Color(0xFF0F766E)),
      ('Deleted', data.deleted, const Color(0xFFD32F2F)),
    ];
    final ring = segments.where((s) => s.$1 != 'Deleted').toList();
    final total = data.total > 0 ? data.total : 1;

    return Column(
      children: [
        SizedBox(
          height: 120,
          child: Stack(
            alignment: Alignment.center,
            children: [
              SizedBox(
                width: 120,
                height: 120,
                child: CustomPaint(
                  painter: _PieChartPainter(
                    ring.map((s) => (s.$2 / total, s.$3)).toList(),
                  ),
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${data.total}',
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF14201A),
                    ),
                  ),
                  Text(
                    'Total',
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 11,
                      color: Colors.black.withValues(alpha: 0.5),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        for (final s in segments)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: s.$3,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  s.$1,
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 12,
                    color: Colors.black.withValues(alpha: 0.6),
                  ),
                ),
                const Spacer(),
                Text(
                  '${s.$2}',
                  style: const TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _recentActivityList(List<RecentActivity> activities) {
    if (activities.isEmpty) {
      return Center(
        child: Text(
          'No recent activity',
          style: TextStyle(
            fontFamily: 'Montserrat',
            fontSize: 13,
            color: Colors.black.withValues(alpha: 0.4),
          ),
        ),
      );
    }
    return Column(
      children: [
        for (final a in activities.take(6))
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: _green.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    _activityIcon(a.type),
                    size: 16,
                    color: _green,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        a.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        a.type,
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 11,
                          color: Colors.black.withValues(alpha: 0.5),
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  _relativeTime(a.timestamp),
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 11,
                    color: Colors.black.withValues(alpha: 0.4),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  IconData _activityIcon(String type) {
    if (type.contains('created')) return Icons.add_circle_outline;
    if (type.contains('updated')) return Icons.edit_outlined;
    if (type.contains('deleted')) return Icons.delete_outline;
    if (type.contains('assigned')) return Icons.assignment_ind_outlined;
    return Icons.history;
  }

  String _relativeTime(DateTime t) {
    final diff = DateTime.now().difference(t);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  EquipmentSummary _equipmentCounts(ReportsDashboard data) {
    final equipment = ref.watch(equipmentsProvider(null)).valueOrNull;
    if (equipment == null) return data.equipmentSummary;
    final range = ref.watch(reportDateRangeProvider);
    final seen = <int>{};
    final inRange = <Equipment>[];
    for (final item in equipment) {
      if (item.id > 0 && !seen.add(item.id)) continue;
      if (!range.isAll) {
        final created = item.createdAt?.toLocal();
        if (created == null) continue;
        final from =
            DateTime(range.from!.year, range.from!.month, range.from!.day);
        final to = DateTime(range.to!.year, range.to!.month, range.to!.day);
        final day = DateTime(created.year, created.month, created.day);
        if (day.isBefore(from) || day.isAfter(to)) continue;
      }
      inRange.add(item);
    }
    final activeCount = inRange.where((e) => e.isActive).length;
    final deactiveCount = inRange.length - activeCount;
    return EquipmentSummary(
      total: inRange.length,
      active: activeCount,
      deactive: deactiveCount,
    );
  }

  Widget _equipmentStatus(EquipmentSummary data) {
    return Column(
      children: [
        _statusRow('Active', data.active, _green),
        const SizedBox(height: 12),
        _statusRow('Deactive', data.deactive, const Color(0xFFD32F2F)),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFF6F9F6),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                'Total: ',
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 13,
                  color: Colors.black.withValues(alpha: 0.5),
                ),
              ),
              Text(
                '${data.total}',
                style: const TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF14201A),
                ),
              ),
              const Text(
                ' equipment',
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 13,
                  color: Color(0xFF6B6B6B),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _statusRow(String label, int value, Color color) {
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 10),
        Text(
          label,
          style: TextStyle(
            fontFamily: 'Montserrat',
            fontSize: 13,
            color: Colors.black.withValues(alpha: 0.6),
          ),
        ),
        const Spacer(),
        Text(
          '$value',
          style: TextStyle(
            fontFamily: 'Montserrat',
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    );
  }

  /// Company-list totals when the company list is loaded. The reports API
  /// used to count only C-AMC and NC-AMC rows.
  Iterable<Company> _companiesInRange(Iterable<Company> companies) {
    final range = ref.watch(reportDateRangeProvider);
    if (range.isAll) return companies;
    final from = DateTime(range.from!.year, range.from!.month, range.from!.day);
    final to = DateTime(range.to!.year, range.to!.month, range.to!.day);
    return companies.where((company) {
      final raw = company.raw['created_at'] ?? company.raw['createdAt'];
      final created = DateTime.tryParse('$raw')?.toLocal();
      if (created == null) return false;
      final day = DateTime(created.year, created.month, created.day);
      return !day.isBefore(from) && !day.isAfter(to);
    });
  }

  AmcsSummary _amcCounts(ReportsDashboard data) {
    final companies = ref.watch(companiesProvider).valueOrNull;
    if (companies == null) return data.amcsSummary;
    final counts = companyAmcCounts(_companiesInRange(companies));
    return AmcsSummary(
      total: counts.total,
      active: counts.active,
      inactive: counts.total - counts.active,
      expiringSoon: counts.expiringSoon,
    );
  }

  Widget _amcSummary(AmcsSummary data) {
    return Column(
      children: [
        _statusRow('Active', data.active, _green),
        const SizedBox(height: 12),
        _statusRow('Inactive', data.inactive, const Color(0xFFD32F2F)),
        const SizedBox(height: 12),
        _statusRow('Expiring Soon', data.expiringSoon, const Color(0xFFE08600)),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFF6F9F6),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                'Total: ',
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 13,
                  color: Colors.black.withValues(alpha: 0.5),
                ),
              ),
              Text(
                '${data.total}',
                style: const TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF14201A),
                ),
              ),
              const Text(
                ' AMCs',
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 13,
                  color: Color(0xFF6B6B6B),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // Task Summary Report
  Widget _webTaskSummary() {
    final async = ref.watch(taskSummaryReportProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator(color: _green)),
      error: (e, _) => _errorState('$e'),
      data: (data) => _webTaskSummaryContent(data),
    );
  }

  Widget _webTaskSummaryContent(TaskSummaryReport data) {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _webHeader('Task Summary Report', 'Detailed task analytics'),
          const SizedBox(height: 24),
          // Stats row
          LayoutBuilder(
            builder: (context, constraints) {
              final kpiCards = [
                _taskKpiCard('Total', data.totalTasks, Icons.assignment, const Color(0xFF1565C0)),
                _taskKpiCard('Open', data.openTasks, Icons.pending_actions, const Color(0xFFE08600)),
                _taskKpiCard('Hold', data.holdTasks, Icons.pause_circle_outline, const Color(0xFF6A4BC4)),
                _taskKpiCard('In Progress', data.inProgressTasks, Icons.autorenew, const Color(0xFF1565C0)),
                _taskKpiCard('Completed', data.completedTasks, Icons.check_circle_outline, _green),
                _taskKpiCard('Confirmed', data.closedTasks, Icons.verified_outlined, const Color(0xFF0F766E)),
                _taskKpiCard('Deleted', data.deletedTasks, Icons.delete_outline, const Color(0xFFD32F2F)),
              ];
              if (constraints.maxWidth >= 820) {
                return IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < kpiCards.length; i++) ...[
                        if (i > 0) const SizedBox(width: 12),
                        Expanded(child: kpiCards[i]),
                      ],
                    ],
                  ),
                );
              }
              final cols = constraints.maxWidth >= 540 ? 4 : 2;
              final cardWidth = (constraints.maxWidth - 12 * (cols - 1)) / cols;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final card in kpiCards)
                    SizedBox(width: cardWidth, child: card),
                ],
              );
            },
          ),
          const SizedBox(height: 24),
          LayoutBuilder(
            builder: (context, constraints) {
              final statusCard = _taskReportCard(
                'Tasks by Status',
                Icons.pie_chart,
                const Color(0xFF1565C0),
                child: _chartDataList(data.tasksByStatus),
              );
              final priorityCard = _taskReportCard(
                'Tasks by Priority',
                Icons.flag_outlined,
                const Color(0xFFE08600),
                child: _chartDataList(data.tasksByPriority),
              );
              if (constraints.maxWidth < 720) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    statusCard,
                    const SizedBox(height: 16),
                    priorityCard,
                  ],
                );
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: statusCard),
                    const SizedBox(width: 16),
                    Expanded(child: priorityCard),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 24),
          _dashboardCard(
            'Daily Trend (Last 14 Days)',
            Icons.trending_up,
            child: _trendChart(data.dailyTrend),
          ),
        ],
      ),
    );
  }

  Widget _statCard(String label, dynamic value, IconData icon, {Color color = _green}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE3ECE5)),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 24),
          const SizedBox(height: 8),
          Text(
            '$value',
            style: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 11,
              color: Colors.black.withValues(alpha: 0.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryCard(
    String label,
    dynamic value,
    IconData icon, {
    Color color = const Color(0xFF1565C0),
    double padding = 16,
    VoidCallback? onTap,
    bool selected = false,
  }) {
    var hovered = false;
    return StatefulBuilder(builder: (context, setState) {
      return MouseRegion(
        cursor: onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
        onEnter: (_) {
          if (!hovered) {
            hovered = true;
            setState(() {});
          }
        },
        onExit: (_) {
          if (hovered) {
            hovered = false;
            setState(() {});
          }
        },
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          transform: Matrix4.identity()
            ..scaleByDouble(hovered || selected ? 1.02 : 1.0, hovered || selected ? 1.02 : 1.0, 1.0, 1.0)
            ..translateByDouble(0, hovered || selected ? -4 : 0, 0, 1),
          transformAlignment: Alignment.center,
          padding: EdgeInsets.all(padding),
          decoration: BoxDecoration(
            color: (hovered || selected) ? color.withValues(alpha: 0.08) : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: (hovered || selected) ? color : color.withValues(alpha: 0.45),
              width: 1.4,
            ),
            boxShadow: (hovered || selected)
                ? [
                    BoxShadow(
                      color: color.withValues(alpha: 0.22),
                      blurRadius: 20,
                      offset: const Offset(0, 10),
                    ),
                  ]
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
          ),
          child: Column(
            children: [
              Icon(icon, color: color, size: 24),
              const SizedBox(height: 8),
              Text(
                '$value',
                style: const TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 11,
                  color: Colors.black.withValues(alpha: 0.5),
                ),
              ),
            ],
          ),
        ),
        ),
      );
    },);
  }

  Widget _techKpiCard(String label, dynamic value, IconData icon, Color color) {
    var hovered = false;
    return StatefulBuilder(builder: (context, setState) {
      return MouseRegion(
        onEnter: (_) {
          if (!hovered) {
            hovered = true;
            setState(() {});
          }
        },
        onExit: (_) {
          if (hovered) {
            hovered = false;
            setState(() {});
          }
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          transform: Matrix4.identity()
            ..scaleByDouble(hovered ? 1.02 : 1.0, hovered ? 1.02 : 1.0, 1.0, 1.0)
            ..translateByDouble(0, hovered ? -4 : 0, 0, 1),
          transformAlignment: Alignment.center,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: color.withValues(alpha: hovered ? 0.12 : 0.06),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: color.withValues(alpha: 0.35), width: 1.2),
            boxShadow: hovered
                ? [
                    BoxShadow(
                      color: color.withValues(alpha: 0.2),
                      blurRadius: 18,
                      offset: const Offset(0, 8),
                    ),
                  ]
                : null,
          ),
          child: Column(
            children: [
              Icon(icon, color: color, size: 18),
              const SizedBox(height: 4),
              Text(
                '$value',
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 11,
                  color: Colors.black.withValues(alpha: 0.5),
                ),
              ),
            ],
          ),
        ),
      );
    },);
  }

  Widget _taskKpiCard(String label, dynamic value, IconData icon, Color color) {
    var hovered = false;
    return StatefulBuilder(builder: (context, setState) {
      return MouseRegion(
        onEnter: (_) {
          if (!hovered) {
            hovered = true;
            setState(() {});
          }
        },
        onExit: (_) {
          if (hovered) {
            hovered = false;
            setState(() {});
          }
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          transform: Matrix4.identity()
            ..scaleByDouble(hovered ? 1.02 : 1.0, hovered ? 1.02 : 1.0, 1.0, 1.0)
            ..translateByDouble(0, hovered ? -4 : 0, 0, 1),
          transformAlignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
          decoration: BoxDecoration(
            color: color.withValues(alpha: hovered ? 0.12 : 0.06),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: color.withValues(alpha: 0.35), width: 1.2),
            boxShadow: hovered
                ? [
                    BoxShadow(
                      color: color.withValues(alpha: 0.2),
                      blurRadius: 18,
                      offset: const Offset(0, 8),
                    ),
                  ]
                : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: color, size: 24),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '$value',
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Colors.black.withValues(alpha: 0.6),
                ),
              ),
            ],
          ),
        ),
      );
    },);
  }

  Widget _taskReportCard(String title, IconData icon, Color color, {required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withValues(alpha: 0.4), width: 1.4),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }

  Widget _chartDataList(List<ChartData> data) {
    if (data.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: Text(
            'No data',
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 13,
              color: Colors.black.withValues(alpha: 0.4),
            ),
          ),
        ),
      );
    }
    final total = data.fold<int>(0, (sum, d) => sum + d.value);
    final colors = [_green, const Color(0xFF1565C0), const Color(0xFFE08600), const Color(0xFF6A4BC4), const Color(0xFFD32F2F)];

    return Column(
      children: [
        for (var i = 0; i < data.length; i++)
          Padding(
            padding: EdgeInsets.only(bottom: i < data.length - 1 ? 10 : 0),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: colors[i % colors.length],
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _formatLabel(data[i].label),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 12,
                          color: Colors.black.withValues(alpha: 0.7),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${data[i].value}',
                      style: const TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: total > 0 ? data[i].value / total : 0,
                    backgroundColor: Colors.grey.shade200,
                    valueColor: AlwaysStoppedAnimation(colors[i % colors.length]),
                    minHeight: 6,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  String _formatLabel(String label) {
    return label
        .replaceAll('_', ' ')
        .split(' ')
        .map((w) => w.isNotEmpty ? '${w[0].toUpperCase()}${w.substring(1)}' : '')
        .join(' ');
  }

  Widget _trendChart(List<TrendData> data) {
    if (data.isEmpty) {
      return const SizedBox(height: 100, child: Center(child: Text('No data')));
    }
    final maxValue = data.fold<int>(0, (max, d) => d.created > max ? d.created : (d.completed > max ? d.completed : max));
    const height = 180.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            _legendDot('Created', const Color(0xFF1565C0)),
            const SizedBox(width: 16),
            _legendDot('Completed', _green),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: height + 32,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < data.length; i++) ...[
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Tooltip(
                            message: 'Created: ${data[i].created}',
                            child: Container(
                              width: 12,
                              height: maxValue > 0 ? (data[i].created / maxValue) * height : 0,
                              decoration: BoxDecoration(
                                color: const Color(0xFF1565C0),
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                          const SizedBox(width: 3),
                          Tooltip(
                            message: 'Completed: ${data[i].completed}',
                            child: Container(
                              width: 12,
                              height: maxValue > 0 ? (data[i].completed / maxValue) * height : 0,
                              decoration: BoxDecoration(
                                color: _green,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          data[i].date.length >= 5 ? data[i].date.substring(5) : data[i].date,
                          maxLines: 1,
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 10,
                            color: Colors.black.withValues(alpha: 0.5),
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
      ],
    );
  }

  Widget _legendDot(String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontFamily: 'Montserrat',
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: Colors.black.withValues(alpha: 0.65),
          ),
        ),
      ],
    );
  }

  // Technician Performance Report
  Widget _webTechnicianPerformance() {
    final async = ref.watch(technicianPerformanceReportProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator(color: _green)),
      error: (e, _) => _errorState('$e'),
      data: (data) => _webTechnicianContent(data),
    );
  }

  Widget _webTechnicianContent(TechnicianPerformanceReport data) {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _webHeader('Technician Performance', 'Service engineer analytics'),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(child: _techKpiCard('Avg Resolution', '${data.averageResolutionTime}h', Icons.timer_outlined, const Color(0xFF00897B))),
              const SizedBox(width: 12),
              Expanded(child: _techKpiCard(
                'SLA Compliance',
                data.overallSlaCompliance == null ? 'Not measured' : '${data.overallSlaCompliance}%',
                Icons.verified,
                _green,
              )),
              const SizedBox(width: 12),
              Expanded(child: _techKpiCard('Technicians', '${data.technicians.length}', Icons.engineering, const Color(0xFF1565C0))),
            ],
          ),
          const SizedBox(height: 16),
          _dashboardCard(
            'Performance Table',
            Icons.table_chart,
            child: _technicianTable(data.technicians),
          ),
        ],
      ),
    );
  }

  Widget _technicianTable(List<TechnicianPerformance> technicians) {
    if (technicians.isEmpty) {
      return const Center(child: Text('No technicians'));
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: DataTable(
              columnSpacing: 12,
              horizontalMargin: 12,
        headingTextStyle: const TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: Color(0xFF14201A),
        ),
        dataTextStyle: const TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 13,
        ),
        columns: const [
          DataColumn(label: SizedBox(width: 120, child: Text('Name'))),
          DataColumn(label: Text('Assigned'), numeric: true),
          DataColumn(label: Text('Completed'), numeric: true),
          DataColumn(label: Text('Avg Hours'), numeric: true),
          DataColumn(label: Text('Rating'), numeric: true),
          DataColumn(label: Text('SLA %'), numeric: true),
        ],
        rows: technicians.map((t) => DataRow(cells: [
          DataCell(Text(t.name)),
          DataCell(Text('${t.totalAssigned}')),
          DataCell(Text('${t.completed}')),
          DataCell(Text('${t.avgResolutionHours}')),
          DataCell(Text(t.avgRating != null ? '${t.avgRating}' : '-')),
          DataCell(Text(t.slaCompliance == null ? 'Not measured' : '${t.slaCompliance}%')),
        ],),).toList(),
      ),   // DataTable
      ),   // ConstrainedBox
    );     // SingleChildScrollView
  },       // builder
);         // LayoutBuilder
  }

  // AMC Status Report
  Widget _webAmcStatus() {
    final async = ref.watch(amcStatusReportProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator(color: _green)),
      error: (e, _) => _errorState('$e'),
      data: (data) => _webAmcContent(data),
    );
  }

  Widget _webAmcContent(AmcStatusReport data) {
    final companies = ref.watch(companiesProvider).valueOrNull;
    final counts = companies == null
        ? null
        : companyAmcCounts(_companiesInRange(companies));
    final total = counts?.total ?? data.totalAmcs;
    final active = counts?.active ?? data.activeAmcs;
    final inactive = counts == null
        ? data.inactiveAmcs
        : counts.total - counts.active;
    final expiring = counts?.expiringSoon ?? data.expiringSoon;
    final expired = counts?.expired ?? data.expired;
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _webHeader('AMC Status Report', 'Contract analytics'),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(child: _amcCardButton('Total', total, Icons.handshake, const Color(0xFF1565C0))),
              const SizedBox(width: 12),
              Expanded(child: _amcCardButton('Active', active, Icons.check_circle, _green)),
              const SizedBox(width: 12),
              Expanded(child: _amcCardButton('Inactive', inactive, Icons.pause_circle, const Color(0xFFD32F2F))),
              const SizedBox(width: 12),
              Expanded(child: _amcCardButton('Expiring', expiring, Icons.warning, const Color(0xFFE08600))),
              const SizedBox(width: 12),
              Expanded(child: _amcCardButton('Expired', expired, Icons.cancel, const Color(0xFFD32F2F))),
            ],
          ),
          if (_amcCard != null) ...[
            const SizedBox(height: 24),
            _dashboardCard(
              _amcCard!,
              Icons.list_alt,
              child: companies == null
                  ? Text(
                      _isWeb ? 'Loading AMCs...' : 'Loading companies...',
                      style: const TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 13,
                      ),
                    )
                  : _amcCompanyList(_companiesForCard(companies)),
            ),
          ],
          const SizedBox(height: 24),
          if (_amcCard == null && data.expiringContracts.isNotEmpty)
            _dashboardCard(
              'Expiring Soon',
              Icons.notification_important,
              child: _expiringList(data.expiringContracts),
            ),
        ],
      ),
    );
  }

  Widget _amcCardButton(String label, int value, IconData icon, Color color) {
    return _summaryCard(
      label,
      value,
      icon,
      color: color,
      selected: _amcCard == label,
      onTap: () => setState(() => _amcCard = _amcCard == label ? null : label),
    );
  }

  List<Company> _companiesForCard(List<Company>? companies) {
    final list = _companiesInRange(companies ?? const <Company>[]).toList();
    bool match(Company company) {
      switch (_amcCard) {
        case 'Active':
          return company.hasActiveStatus;
        case 'Inactive':
          return !company.hasActiveStatus;
        case 'Expiring':
          return company.isExpiringSoon;
        case 'Expired':
          return company.isContractExpired;
        default:
          return true;
      }
    }
    list.retainWhere(match);
    list.sort((a, b) => a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()));
    return list;
  }

  String _companyStatusLabel(Company company) {
    if (company.isContractExpired) return 'Expired';
    if (!company.hasActiveStatus) return 'Inactive';
    if (company.isExpiringSoon) return 'Expiring';
    return 'Active';
  }

  Widget _amcCompanyList(List<Company> companies) {
    if (companies.isEmpty) {
      return Text(
        _isWeb ? 'No AMCs in this group' : 'No companies in this group',
        style: TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 13,
          color: Colors.black.withValues(alpha: 0.45),
        ),
      );
    }
    return Column(
      children: [
        for (final company in companies)
          InkWell(
            onTap: () => context.push('${Routes.companyDetails}/${company.id}'),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  const Icon(Icons.business, size: 18, color: _green),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          company.displayName,
                          style: const TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          company.amcEndDay == null
                              ? 'No end date'
                              : 'Ends ${company.amcEndDay!.year}-${company.amcEndDay!.month.toString().padLeft(2, '0')}-${company.amcEndDay!.day.toString().padLeft(2, '0')}',
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 11,
                            color: Colors.black.withValues(alpha: 0.5),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    _companyStatusLabel(company),
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _expiringList(List<ExpiringContract> contracts) {
    return Column(
      children: contracts.map((c) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: const Color(0xFFE08600).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.business, size: 20, color: Color(0xFFE08600)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.companyName,
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    'Expires: ${c.endDate}',
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 11,
                      color: Colors.black.withValues(alpha: 0.5),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFE08600).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '${c.daysRemaining} days',
                style: const TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFFE08600),
                ),
              ),
            ),
          ],
        ),
      ),).toList(),
    );
  }

  // Equipment Health Report
  Widget _webEquipmentHealth() {
    final async = ref.watch(equipmentHealthReportProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator(color: _green)),
      error: (e, _) => _errorState('$e'),
      data: (data) => _webEquipmentContent(data),
    );
  }

  Widget _webEquipmentContent(EquipmentHealthReport data) {
    final equipment = ref.watch(equipmentsProvider(null)).valueOrNull;
    final inRange = equipment == null ? null : _equipmentInRange(equipment);
    final total = inRange?.length ?? data.totalEquipment;
    final operational = inRange == null
        ? data.operational
        : inRange.where((e) => e.status == EquipmentCondition.operational).length;
    final maintenance = inRange == null
        ? data.underMaintenance
        : inRange.where((e) => e.status == EquipmentCondition.underMaintenance).length;
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _webHeader('Equipment Health', 'Equipment status analytics'),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(child: _equipmentCardButton('Total', total, Icons.precision_manufacturing, const Color(0xFF1565C0))),
              const SizedBox(width: 12),
              Expanded(child: _equipmentCardButton('Operational', operational, Icons.check_circle, _green)),
              const SizedBox(width: 12),
              Expanded(child: _equipmentCardButton('Maintenance', maintenance, Icons.build, const Color(0xFFE08600))),
            ],
          ),
          if (_equipmentCard != null) ...[
            const SizedBox(height: 24),
            _dashboardCard(
              _equipmentCard!,
              Icons.list_alt,
              child: inRange == null
                  ? const Text(
                      'Loading equipment...',
                      style: TextStyle(fontFamily: 'Montserrat', fontSize: 13),
                    )
                  : _equipmentList(_equipmentForCard(inRange)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _equipmentCardButton(String label, int value, IconData icon, Color color) {
    return _summaryCard(
      label,
      value,
      icon,
      color: color,
      padding: 20,
      selected: _equipmentCard == label,
      onTap: () => setState(() => _equipmentCard = _equipmentCard == label ? null : label),
    );
  }

  List<Equipment> _equipmentInRange(List<Equipment> equipment) {
    final active = equipment.where((item) => item.isActive);
    final range = ref.watch(reportDateRangeProvider);
    if (range.isAll) return active.toList();
    final from = DateTime(range.from!.year, range.from!.month, range.from!.day);
    final to = DateTime(range.to!.year, range.to!.month, range.to!.day);
    return active.where((item) {
      final created = item.createdAt?.toLocal();
      if (created == null) return false;
      final day = DateTime(created.year, created.month, created.day);
      return !day.isBefore(from) && !day.isAfter(to);
    }).toList();
  }

  List<Equipment> _equipmentForCard(List<Equipment> equipment) {
    final list = equipment.where((item) {
      switch (_equipmentCard) {
        case 'Operational':
          return item.status == EquipmentCondition.operational;
        case 'Maintenance':
          return item.status == EquipmentCondition.underMaintenance;
        default:
          return true;
      }
    }).toList();
    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  Widget _equipmentList(List<Equipment> equipment) {
    if (equipment.isEmpty) {
      return Text(
        'No equipment in this group',
        style: TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 13,
          color: Colors.black.withValues(alpha: 0.45),
        ),
      );
    }
    final height = (equipment.length * 52.0).clamp(52.0, 420.0);
    return SizedBox(
      height: height,
      child: ListView.builder(
        itemCount: equipment.length,
        itemBuilder: (context, index) {
          final item = equipment[index];
          final company = item.company?.displayName ?? 'No company';
          return InkWell(
            onTap: () => context.push('${Routes.equipmentDetails}/${item.id}'),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  const Icon(Icons.precision_manufacturing, size: 18, color: _green),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          company,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 11,
                            color: Colors.black.withValues(alpha: 0.5),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    item.status.label,
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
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

  // SLA Compliance Report
  Widget _webSlaCompliance() {
    final async = ref.watch(slaComplianceReportProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator(color: _green)),
      error: (e, _) => _errorState('$e'),
      data: (data) => _webSlaContent(data),
    );
  }

  Widget _webSlaContent(SlaComplianceReport data) {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _webHeader('SLA Compliance', 'Service level analytics'),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(child: _statCard(
                'Compliance',
                data.complianceRate == null ? 'Not measured' : '${data.complianceRate}%',
                Icons.verified,
                color: _green,
              )),
              const SizedBox(width: 12),
              Expanded(child: _statCard('Within SLA', data.withinSla, Icons.check_circle, color: _green)),
              const SizedBox(width: 12),
              Expanded(child: _statCard('Breached', data.slaBreached, Icons.cancel, color: const Color(0xFFD32F2F))),
              const SizedBox(width: 12),
              Expanded(child: _statCard('Avg Response', '${data.avgResponseTime}h', Icons.timer)),
            ],
          ),
          const SizedBox(height: 24),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _dashboardCard(
                  'By Priority',
                  Icons.flag,
                  child: _priorityComplianceList(data.complianceByPriority),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _dashboardCard(
                  'Holds & escalations',
                  Icons.report_problem,
                  child: _chartDataList(data.breachReasons),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _priorityComplianceList(List<PriorityCompliance> data) {
    if (data.isEmpty) return const Center(child: Text('No data'));
    return Column(
      children: data.map((p) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          children: [
            Text(
              _formatLabel(p.priority),
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 13,
                color: Colors.black.withValues(alpha: 0.7),
              ),
            ),
            const Spacer(),
            Text(
              p.rate == null
                  ? (p.total == 0 ? 'No tasks' : 'Not measured')
                  : '${p.rate}%',
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: p.rate == null
                    ? Colors.black.withValues(alpha: 0.4)
                    : (p.rate! >= 80
                        ? _green
                        : (p.rate! >= 60 ? const Color(0xFFE08600) : const Color(0xFFD32F2F))),
              ),
            ),
          ],
        ),
      ),).toList(),
    );
  }

  Widget _errorState(String error) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.error_outline, size: 48, color: Colors.grey.shade400),
          const SizedBox(height: 16),
          Text(
            'Failed to load report',
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: Colors.grey.shade600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            error,
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 12,
              color: Colors.grey.shade500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _mobileBuild() {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.black),
          onPressed: () => context.pop(),
        ),
        title: const Text(
          'Reports',
          style: TextStyle(
            fontFamily: 'Montserrat',
            fontWeight: FontWeight.w600,
            color: Colors.black,
          ),
        ),
      ),
      body: const Center(
        child: Text(
          'Reports are optimized for web.\nPlease use a desktop browser.',
          textAlign: TextAlign.center,
          style: TextStyle(fontFamily: 'Montserrat'),
        ),
      ),
    );
  }
}

class _PieChartPainter extends CustomPainter {
  final List<(double, Color)> segments;

  _PieChartPainter(this.segments);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;
    var startAngle = -1.5708; // -90 degrees in radians

    for (final segment in segments) {
      final sweepAngle = segment.$1 * 6.2832; // 2*pi
      final paint = Paint()
        ..color = segment.$2
        ..style = PaintingStyle.stroke
        ..strokeWidth = 20
        ..strokeCap = StrokeCap.round;

      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius - 10),
        startAngle,
        sweepAngle - 0.05,
        false,
        paint,
      );
      startAngle += sweepAngle;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}


class _HoverKpiCard extends StatefulWidget {
  const _HoverKpiCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    required this.subtitle,
  });

  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final String subtitle;

  @override
  State<_HoverKpiCard> createState() => _HoverKpiCardState();
}

class _HoverKpiCardState extends State<_HoverKpiCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final color = widget.color;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        transform: _hovered
            ? (Matrix4.identity()..translateByDouble(0.0, -2.0, 0.0, 1.0))
            : Matrix4.identity(),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: _hovered
                ? color.withValues(alpha: 0.5)
                : color.withValues(alpha: 0.35),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: _hovered
                  ? color.withValues(alpha: 0.18)
                  : Colors.black.withValues(alpha: 0.03),
              blurRadius: _hovered ? 16 : 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: InkWell(
          onTap: () {},
          borderRadius: BorderRadius.circular(18),
          splashColor: color.withValues(alpha: 0.08),
          highlightColor: Colors.transparent,
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(widget.icon, color: color, size: 26),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Colors.black.withValues(alpha: 0.5),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      widget.value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF14201A),
                      ),
                    ),
                    Text(
                      widget.subtitle,
                      style: TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: color,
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
