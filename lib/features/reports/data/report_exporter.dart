import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/utils/file_download.dart';
import '../domain/models/report_models.dart';

/// One titled table inside an exported report.
class ReportSheet {
  const ReportSheet(this.title, this.headers, this.rows);

  final String title;
  final List<String> headers;
  final List<List<String>> rows;
}

/// Downloads the open report as CSV, Excel, or PDF.
Future<void> downloadReport({
  required String kind,
  required String filenameBase,
  required String period,
  required List<ReportSheet> sheets,
}) async {
  switch (kind) {
    case 'pdf':
      final bytes = await _pdfBytes(period, sheets);
      await downloadBytes(
        bytes,
        '$filenameBase.pdf',
        mimeType: 'application/pdf',
      );
    case 'excel':
      final bytes = Uint8List.fromList(
        utf8.encode(_excelHtml(period, sheets)),
      );
      await downloadBytes(
        bytes,
        '$filenameBase.xls',
        mimeType: 'application/vnd.ms-excel',
      );
    default:
      final bytes = Uint8List.fromList(
        utf8.encode('\uFEFF${_csv(period, sheets)}'),
      );
      await downloadBytes(
        bytes,
        '$filenameBase.csv',
        mimeType: 'text/csv;charset=utf-8',
      );
  }
}

List<ReportSheet> dashboardSheets(ReportsDashboard data) {
  final tasks = data.tasksSummary;
  final techs = data.techniciansSummary;
  final amcs = data.amcsSummary;
  final equipment = data.equipmentSummary;
  return [
    ReportSheet('Summary', const ['Metric', 'Value'], [
      ['Total tasks', '${tasks.total}'],
      ['Open tasks', '${tasks.open}'],
      ['Hold tasks', '${tasks.hold}'],
      ['In progress tasks', '${tasks.inProgress}'],
      ['Completed tasks', '${tasks.completed}'],
      ['Confirmed tasks', '${tasks.confirmed}'],
      ['Deleted tasks', '${tasks.deleted}'],
      ['Technicians', '${techs.total}'],
      ['Active technicians', '${techs.active}'],
      ['Average technician performance', '${techs.avgPerformance}%'],
      ['Total AMCs', '${amcs.total}'],
      ['Active AMCs', '${amcs.active}'],
      ['Inactive AMCs', '${amcs.inactive}'],
      ['AMCs expiring soon', '${amcs.expiringSoon}'],
      ['Total equipment', '${equipment.total}'],
      ['Active equipment', '${equipment.active}'],
      ['Deactive equipment', '${equipment.deactive}'],
      ['SLA compliance', '${data.slaCompliance}%'],
    ]),
    ReportSheet(
      'Recent activity',
      const ['Type', 'Description', 'When'],
      [
        for (final item in data.recentActivity)
          [item.type, item.description, _when(item.timestamp)],
      ],
    ),
  ];
}

List<ReportSheet> taskSummarySheets(TaskSummaryReport data) => [
      ReportSheet('Task summary', const ['Metric', 'Value'], [
        ['Total tasks', '${data.totalTasks}'],
        ['Open', '${data.openTasks}'],
        ['In progress', '${data.inProgressTasks}'],
        ['Completed', '${data.completedTasks}'],
        ['Confirmed', '${data.closedTasks}'],
        ['On hold', '${data.holdTasks}'],
        ['Deleted', '${data.deletedTasks}'],
        ['Overdue', '${data.overdueCount}'],
        ['Escalated', '${data.escalatedCount}'],
        ['Average resolution (hours)', '${data.avgResolutionHours}'],
      ]),
      _chartSheet('Tasks by priority', data.tasksByPriority),
      _chartSheet('Tasks by status', data.tasksByStatus),
      ReportSheet(
        'Daily trend',
        const ['Date', 'Created', 'Completed'],
        [
          for (final day in data.dailyTrend)
            [day.date, '${day.created}', '${day.completed}'],
        ],
      ),
    ];

List<ReportSheet> technicianSheets(TechnicianPerformanceReport data) => [
      ReportSheet('Overview', const ['Metric', 'Value'], [
        ['Average resolution time (hours)', '${data.averageResolutionTime}'],
        ['Overall SLA compliance', data.overallSlaCompliance == null ? 'Not measured' : '${data.overallSlaCompliance}%'],
      ]),
      ReportSheet(
        'Technicians',
        const [
          'Name',
          'Assigned',
          'Completed',
          'In progress',
          'Avg resolution (hours)',
          'Rating',
          'SLA %',
          'Escalations',
        ],
        [
          for (final tech in data.technicians)
            [
              tech.name,
              '${tech.totalAssigned}',
              '${tech.completed}',
              '${tech.inProgress}',
              '${tech.avgResolutionHours}',
              tech.avgRating?.toStringAsFixed(1) ?? '-',
              tech.slaCompliance == null ? 'Not measured' : '${tech.slaCompliance}',
              '${tech.escalations}',
            ],
        ],
      ),
      ReportSheet(
        'Top performers',
        const ['Name', 'Score'],
        [
          for (final person in data.topPerformers)
            [person.name, person.score.toStringAsFixed(1)],
        ],
      ),
    ];

List<ReportSheet> amcSheets(AmcStatusReport data) => [
      ReportSheet('AMC status', const ['Metric', 'Value'], [
        ['Total AMCs', '${data.totalAmcs}'],
        ['Active', '${data.activeAmcs}'],
        ['Inactive', '${data.inactiveAmcs}'],
        ['Expiring soon', '${data.expiringSoon}'],
        ['Expired', '${data.expired}'],
        ['Renewals due', '${data.renewalsDue}'],
      ]),
      _chartSheet('AMCs by type', data.amcsByType),
      _chartSheet('AMCs by service type', data.amcsByServiceType),
      ReportSheet(
        'Expiring contracts',
        const ['Company', 'End date', 'Days remaining'],
        [
          for (final contract in data.expiringContracts)
            [
              contract.companyName,
              contract.endDate,
              '${contract.daysRemaining}',
            ],
        ],
      ),
      _chartSheet('Monthly revenue', data.monthlyRevenue),
    ];

List<ReportSheet> equipmentSheets(EquipmentHealthReport data) => [
      ReportSheet('Equipment health', const ['Metric', 'Value'], [
        ['Total equipment', '${data.totalEquipment}'],
        ['Operational', '${data.operational}'],
        ['Under maintenance', '${data.underMaintenance}'],
      ]),
    ];

List<ReportSheet> slaSheets(SlaComplianceReport data) => [
      ReportSheet('SLA compliance', const ['Metric', 'Value'], [
        ['Total tickets', '${data.totalTickets}'],
        ['Within SLA', '${data.withinSla}'],
        ['SLA breached', '${data.slaBreached}'],
        ['Compliance rate', data.complianceRate == null ? 'Not measured' : '${data.complianceRate}%'],
        ['Average response time (hours)', '${data.avgResponseTime}'],
        ['Average resolution time (hours)', '${data.avgResolutionTime}'],
      ]),
      ReportSheet(
        'Compliance by priority',
        const ['Priority', 'Total', 'Compliant', 'Rate %'],
        [
          for (final row in data.complianceByPriority)
            [
              row.priority,
              '${row.total}',
              '${row.compliant}',
              row.rate == null
                  ? (row.total == 0 ? 'No tasks' : 'Not measured')
                  : '${row.rate}',
            ],
        ],
      ),
      ReportSheet(
        'Compliance by technician',
        const ['Technician', 'Total', 'Compliant', 'Rate %'],
        [
          for (final row in data.complianceByTechnician)
            [
              row.technicianName,
              '${row.total}',
              '${row.compliant}',
              row.rate == null ? 'Not measured' : '${row.rate}',
            ],
        ],
      ),
      _chartSheet('Holds and escalations', data.breachReasons),
      ReportSheet(
        'Monthly trend',
        const ['Month', 'Rate %'],
        [
          for (final month in data.monthlyTrend)
            [month.month, month.rate == null ? 'Not measured' : '${month.rate}'],
        ],
      ),
    ];

ReportSheet _chartSheet(String title, List<ChartData> items) => ReportSheet(
      title,
      const ['Label', 'Count'],
      [
        for (final item in items) [item.label, '${item.value}'],
      ],
    );

String _when(DateTime value) {
  final local = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}

String _csvCell(String value) {
  final escaped = value.replaceAll('"', '""');
  if (escaped.contains(',') ||
      escaped.contains('"') ||
      escaped.contains('\n')) {
    return '"$escaped"';
  }
  return escaped;
}

String _csv(String period, List<ReportSheet> sheets) {
  final buffer = StringBuffer()
    ..writeln('${_csvCell('Period')},${_csvCell(period)}');
  for (final sheet in sheets) {
    buffer
      ..writeln()
      ..writeln(_csvCell(sheet.title))
      ..writeln(sheet.headers.map(_csvCell).join(','));
    for (final row in sheet.rows) {
      buffer.writeln(row.map(_csvCell).join(','));
    }
  }
  return buffer.toString();
}

String _html(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');

String _excelHtml(String period, List<ReportSheet> sheets) {
  final buffer = StringBuffer()
    ..writeln('<html><head><meta charset="utf-8"></head><body>')
    ..writeln('<p>Period: ${_html(period)}</p>');
  for (final sheet in sheets) {
    buffer.writeln('<h2>${_html(sheet.title)}</h2><table border="1"><tr>');
    for (final header in sheet.headers) {
      buffer.write('<th>${_html(header)}</th>');
    }
    buffer.writeln('</tr>');
    for (final row in sheet.rows) {
      buffer.write('<tr>');
      for (final cell in row) {
        buffer.write('<td>${_html(cell)}</td>');
      }
      buffer.writeln('</tr>');
    }
    buffer.writeln('</table>');
  }
  buffer.writeln('</body></html>');
  return buffer.toString();
}

Future<Uint8List> _pdfBytes(String period, List<ReportSheet> sheets) async {
  final doc = pw.Document();
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      build: (context) => [
        pw.Text(
          'EverGreen report',
          style: const pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 4),
        pw.Text(period, style: const pw.TextStyle(fontSize: 10)),
        pw.SizedBox(height: 16),
        for (final sheet in sheets) ...[
          pw.Text(
            sheet.title,
            style: const pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          if (sheet.rows.isEmpty)
            pw.Text('No rows.', style: const pw.TextStyle(fontSize: 9))
          else
            pw.TableHelper.fromTextArray(
              headers: sheet.headers,
              data: sheet.rows,
              headerStyle: const pw.TextStyle(
                fontSize: 8,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
              headerDecoration: const pw.BoxDecoration(
                color: PdfColor.fromInt(0xFF106220),
              ),
              cellStyle: const pw.TextStyle(fontSize: 8),
              cellAlignment: pw.Alignment.centerLeft,
            ),
          pw.SizedBox(height: 14),
        ],
      ],
    ),
  );
  return doc.save();
}
