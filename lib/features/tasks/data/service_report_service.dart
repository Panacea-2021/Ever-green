import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../core/data/evergreen_repository.dart' show mediaUrl;
import '../domain/models/task_event.dart';
import '../domain/models/task_item.dart';

/// Generates a printable / shareable "Service Report" PDF for a task, matching
/// the Evergreen report layout: a navy company header, service + ticket info,
/// an equipment table, the issue, a timeline of events, photos, customer
/// confirmation, and the service cost.
class ServiceReportService {
  const ServiceReportService._();

  static const PdfColor _navy = PdfColor.fromInt(0xFF102A43);
  static const PdfColor _navyBar = PdfColor.fromInt(0xFF143A5A);
  static const PdfColor _blue = PdfColor.fromInt(0xFF1F6FEB);
  static const PdfColor _grey = PdfColor.fromInt(0xFF6B7280);
  static const PdfColor _light = PdfColor.fromInt(0xFFF1F4F8);
  static const PdfColor _red = PdfColor.fromInt(0xFFD32F2F);

  static String _optimizeImageUrl(String url) {
    if (url.contains('res.cloudinary.com/') &&
        url.contains('/image/upload/') &&
        !url.contains('/image/upload/w_')) {
      return url.replaceFirst(
        '/image/upload/',
        '/image/upload/w_600,q_auto:good,f_jpg/',
      );
    }
    return url;
  }

  static Future<List<(String, pw.MemoryImage?)>> _loadAttachmentImages(
    TaskItem task,
  ) async {
    final seen = <String>{};
    final sources = <String>[];
    for (final raw in [...task.attachments, ...task.screenshotUrls]) {
      final resolved = mediaUrl(raw).trim();
      if (resolved.isNotEmpty && seen.add(resolved)) {
        sources.add(resolved);
      }
    }
    if (sources.isEmpty) return const [];

    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 3),
        receiveTimeout: const Duration(seconds: 4),
        responseType: ResponseType.bytes,
      ),
    );

    const maxEmbedded = 10;
    return Future.wait(
      List.generate(sources.length, (i) async {
        final src = sources[i];
        final label = src.split(RegExp(r'[?#]')).first.split('/').last;
        final safeLabel = label.isEmpty ? 'Attachment ${i + 1}' : label;
        if (i >= maxEmbedded || !src.startsWith('http')) {
          return (safeLabel, null);
        }
        try {
          final resp = await dio.get<List<int>>(_optimizeImageUrl(src));
          final data = resp.data;
          if (data != null && data.length >= 4) {
            return (safeLabel, pw.MemoryImage(Uint8List.fromList(data)));
          }
        } catch (_) {}
        return (safeLabel, null);
      }),
    );
  }

  /// Build the PDF bytes for [task]. [events] (the ticket's timeline)
  /// supply who raised, assigned, accepted, started, completed and closed it.
  static Future<Uint8List> build(
    TaskItem task, {
    List<TaskEvent> events = const [],
  }) async {
    final loadedAttachments = await _loadAttachmentImages(task);
    final doc = pw.Document();

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        footer: (_) => pw.Padding(
          padding: const pw.EdgeInsets.only(top: 8),
          child: pw.Text(
            'Evergreen Enterprises Sainathnagar, Hyderabad service.9@example.com',
            style: const pw.TextStyle(fontSize: 7, color: _grey),
          ),
        ),
        build: (context) => [
          _header(task),
          _infoStrip(task),
          pw.SizedBox(height: 10),
          _threeColumn(task),
          pw.SizedBox(height: 12),
          _sectionBar(task.isIndividual ? 'TASK' : 'EQUIPMENT'),
          _equipmentTable(task),
          pw.SizedBox(height: 12),
          _sectionBar('ISSUE'),
          _issue(task),
          pw.SizedBox(height: 12),
          _sectionBar('TIMELINE OF EVENTS'),
          _timeline(task, events),
          pw.SizedBox(height: 12),
          _sectionBar('TASK PHOTOS / ATTACHMENTS'),
          _attachments(loadedAttachments),
          pw.SizedBox(height: 12),
          _sectionBar('CUSTOMER CONFIRMATION'),
          _confirmation(task),
          pw.SizedBox(height: 12),
          _sectionBar('SERVICE COST'),
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 6),
            child: pw.Text('-', style: const pw.TextStyle(fontSize: 10)),
          ),
        ],
      ),
    );

    return doc.save();
  }

  /// Suggested PDF file name for [task].
  static String fileName(TaskItem task) => 'Ticket_${_fileTicket(task)}.pdf';

  /// Generate and open the native share sheet for [task]. [bytes] is a
  /// ready-made report (e.g. the backend's PDF); otherwise one is built.
  static Future<void> share(
    TaskItem task, {
    Uint8List? bytes,
    List<TaskEvent> events = const [],
  }) async {
    final pdf = bytes ?? await build(task, events: events);
    await Printing.sharePdf(
      bytes: pdf,
      filename: fileName(task),
    );
  }

  /// Open the system print / preview dialog for [task].
  static Future<void> open(
    TaskItem task, {
    Uint8List? bytes,
    List<TaskEvent> events = const [],
  }) async {
    await Printing.layoutPdf(
      name: 'Ticket_${_fileTicket(task)}',
      onLayout: (format) async => bytes ?? await build(task, events: events),
    );
  }

  static String _fileTicket(TaskItem t) =>
      (t.ticketNo.isEmpty ? '${t.taskId}' : t.ticketNo)
          .replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

  // --- PDF sections --------------------------------------------------------

  static pw.Widget _header(TaskItem t) {
    return pw.Container(
      color: _navy,
      padding: const pw.EdgeInsets.all(14),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'EVERGREEN ENTERPRISES',
                    style: const pw.TextStyle(
                      color: PdfColors.white,
                      fontSize: 15,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    'Imported and Indian Equipment Spares and Service',
                    style:
                        const pw.TextStyle(color: PdfColors.white, fontSize: 8),
                  ),
                ],
              ),
              pw.Container(
                color: _blue,
                padding:
                    const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                child: pw.Text(
                  'SERVICE REPORT',
                  style: const pw.TextStyle(
                    color: PdfColors.white,
                    fontSize: 8,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static pw.Widget _infoStrip(TaskItem t) {
    return pw.Container(
      color: _navy,
      padding: const pw.EdgeInsets.fromLTRB(14, 0, 14, 12),
      child: pw.Row(
        children: [
          _stripCol(
            'Service Report',
            t.ticketNo,
            statusLabel: t.lifecycleLabel,
          ),
          _stripCol('Ticket', t.ticketNo),
          _stripCol('Created', _createdOn(t)),
        ],
      ),
    );
  }

  static pw.Widget _stripCol(
    String label,
    String value, {
    String? statusLabel,
  }) {
    return pw.Expanded(
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            label.toUpperCase(),
            style: const pw.TextStyle(color: PdfColors.white, fontSize: 7),
          ),
          pw.SizedBox(height: 2),
          pw.Text(
            value,
            style: const pw.TextStyle(
              color: PdfColors.white,
              fontSize: 10,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          if (statusLabel != null) ...[
            pw.SizedBox(height: 3),
            pw.Container(
              color: _red,
              padding:
                  const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: pw.Text(
                statusLabel,
                style: const pw.TextStyle(color: PdfColors.white, fontSize: 7),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static pw.Widget _threeColumn(TaskItem t) {
    pw.Widget col(String title, List<String> lines) {
      return pw.Expanded(
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Container(
              width: double.infinity,
              color: _light,
              padding:
                  const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: pw.Text(
                title.toUpperCase(),
                style: const pw.TextStyle(
                  fontSize: 7,
                  color: _navy,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
            pw.SizedBox(height: 4),
            for (final l in lines)
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 2),
                child: pw.Text(l, style: const pw.TextStyle(fontSize: 8.5)),
              ),
          ],
        ),
      );
    }

    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        if (t.isIndividual)
          col('Contact', [
            _dash(t.contactName),
            _dash(t.contactPhone),
            _dash(t.address),
          ])
        else
          col('Company', [
            _dash(t.companyName),
            _dash(t.source?.company?.location ?? t.source?.equipment?.location),
          ]),
        pw.SizedBox(width: 8),
        col('Raised By', [
          _dash(t.clientName),
          'Created by ${_dash(t.managerName)}',
        ]),
        pw.SizedBox(width: 8),
        col('Service Engineer', [
          t.hasAssignee ? t.assignee : 'Not assigned',
          t.hasAssignee
              ? (t.technicianPhone.isEmpty
                  ? 'Assigned Service Engineer'
                  : t.technicianPhone)
              : '-',
        ]),
      ],
    );
  }

  static pw.Widget _sectionBar(String title) {
    return pw.Container(
      width: double.infinity,
      color: _navyBar,
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: pw.Text(
        title,
        style: const pw.TextStyle(
          color: PdfColors.white,
          fontSize: 8,
          fontWeight: pw.FontWeight.bold,
        ),
      ),
    );
  }

  static pw.Widget _equipmentTable(TaskItem t) {
    pw.Widget cell(String k, String v) {
      return pw.Expanded(
        child: pw.Row(
          children: [
            pw.SizedBox(
              width: 58,
              child: pw.Text(
                k,
                style: const pw.TextStyle(fontSize: 8, color: _grey),
              ),
            ),
            pw.Expanded(
              child: pw.Text(v, style: const pw.TextStyle(fontSize: 8.5)),
            ),
          ],
        ),
      );
    }

    pw.Widget row(List<pw.Widget> cells) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 3),
          child: pw.Row(children: cells),
        );

    final e = t.source?.equipment;
    final serial = [e?.egSerialNumber ?? '', e?.serialNumber ?? '']
        .where((s) => s.isNotEmpty)
        .join(' / ');
    return pw.Padding(
      padding: const pw.EdgeInsets.only(top: 4),
      child: pw.Column(
        children: [
          if (e != null) ...[
            row([
              cell('Name', _dash(t.equipment)),
              cell('Make', _dash(e.make)),
            ]),
            row([
              cell('Model', _dash(e.model)),
              cell('Serial No.', _dash(serial)),
            ]),
          ],
          row([
            cell('Call type', _dash(t.callType?.label)),
            cell('Created on', _equipmentCreatedOn(t)),
          ]),
        ],
      ),
    );
  }

  static pw.Widget _issue(TaskItem t) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 6),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            t.title,
            style: const pw.TextStyle(
              fontSize: 10,
              color: _blue,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          pw.SizedBox(height: 2),
          pw.Text(
            t.description.isNotEmpty
                ? t.description
                : t.equipment.isNotEmpty
                    ? '${t.equipment} issue'
                    : '-',
            style: const pw.TextStyle(fontSize: 8, color: _grey),
          ),
        ],
      ),
    );
  }

  /// Raised, assigned / accepted, work started, completed and closed. From
  /// [timeline] when available, else from the ticket's timestamps.
  static pw.Widget _timeline(TaskItem t, List<TaskEvent> timeline) {
    final events = timeline.isNotEmpty
        ? [
            for (final (at, title, detail) in reportSteps(timeline))
              (title, at as DateTime?, detail),
          ]
        : _timestampSteps(t);
    return _timelineList(events);
  }

  static List<(String, DateTime?, String)> _timestampSteps(TaskItem t) {
    return <(String, DateTime?, String)>[
      ('Task created', t.source?.createdAt, 'Ticket ${t.ticketNo} was raised.'),
      if (t.hasAssignee)
        (
          'Service Engineer assigned',
          t.assignedAt,
          '${t.assignee} ${t.acceptedAt != null ? 'accepted this task' : 'was assigned'}.'
        ),
      if (t.startedAt != null)
        ('Work started', t.startedAt, 'Service Engineer started work on-site.'),
      if (t.escalated)
        (
          'Escalated',
          t.source?.updatedAt,
          t.escalationReason != null && t.escalationReason!.trim().isNotEmpty
              ? 'Reason: ${t.escalationReason!.trim()}'
              : 'Ticket escalated.'
        ),
      if (t.resolvedAt != null)
        (
          'Work completed',
          t.resolvedAt,
          t.resolutionNotes ?? 'Work completed.'
        ),
      if (t.serviceStatus == ServiceStatus.closed)
        ('Closed', t.closedAt, 'Ticket closed.'),
    ];
  }

  static pw.Widget _timelineList(List<(String, DateTime?, String)> events) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(top: 6),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          for (final e in events)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 6),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Container(
                    width: 6,
                    height: 6,
                    margin: const pw.EdgeInsets.only(top: 2, right: 6),
                    decoration: const pw.BoxDecoration(
                      color: _blue,
                      shape: pw.BoxShape.circle,
                    ),
                  ),
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          e.$2 != null ? _fmtDateTime(e.$2!) : '-',
                          style: const pw.TextStyle(fontSize: 7, color: _grey),
                        ),
                        pw.Text(
                          e.$1,
                          style: const pw.TextStyle(
                            fontSize: 9,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        pw.Text(e.$3, style: const pw.TextStyle(fontSize: 8)),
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

  static pw.Widget _attachments(List<(String, pw.MemoryImage?)> items) {
    if (items.isEmpty) {
      return pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 6),
        child: pw.Text(
          'No attachments.',
          style: const pw.TextStyle(fontSize: 8.5, color: _grey),
        ),
      );
    }
    final photos = items.where((item) => item.$2 != null).toList();
    final textOnly = items.where((item) => item.$2 == null).toList();
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 6),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          if (photos.isNotEmpty)
            pw.Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final item in photos)
                  pw.Container(
                    width: 258,
                    padding: const pw.EdgeInsets.all(4),
                    decoration: pw.BoxDecoration(
                      border: pw.Border.all(color: _light, width: 1),
                      color: PdfColors.grey50,
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Container(
                          width: 250,
                          height: 135,
                          alignment: pw.Alignment.center,
                          child: pw.Image(
                            item.$2!,
                            fit: pw.BoxFit.contain,
                          ),
                        ),
                        pw.SizedBox(height: 3),
                        pw.Text(
                          item.$1,
                          maxLines: 1,
                          style: const pw.TextStyle(fontSize: 7.5, color: _grey),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          if (textOnly.isNotEmpty) ...[
            if (photos.isNotEmpty) pw.SizedBox(height: 6),
            for (final item in textOnly)
              pw.Text(
                '• ${item.$1}',
                style: const pw.TextStyle(fontSize: 8.5, color: _blue),
              ),
          ],
        ],
      ),
    );
  }

  static pw.Widget _confirmation(TaskItem t) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 6),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            'Serviced to satisfaction : ${_yesNo(t.source?.serviceSatisfactory)}',
            style: const pw.TextStyle(fontSize: 9, color: _blue),
          ),
          pw.SizedBox(height: 2),
          pw.Text(
            'Comments : ${_dash(t.feedback)}',
            style: const pw.TextStyle(fontSize: 9, color: _blue),
          ),
          pw.SizedBox(height: 2),
          pw.Text(
            'Rating : ${t.rating != null ? '${t.rating} / 5' : '-'}',
            style: const pw.TextStyle(fontSize: 9, color: _blue),
          ),
        ],
      ),
    );
  }

  // --- helpers -------------------------------------------------------------

  static String _dash(String? s) => (s == null || s.trim().isEmpty) ? '-' : s;

  static String _yesNo(bool? v) => v == null ? '-' : (v ? 'Yes' : 'No');

  /// When this task's equipment was added. Not the task time and not the
  /// clock at the moment the report is opened.
  static String _equipmentCreatedOn(TaskItem t) {
    final at = t.source?.equipment?.createdAt;
    if (at == null) return '-';
    return _fmtDateTime(at);
  }

  /// Task creation time. Never the clock at the moment the report is opened.
  static String _createdOn(TaskItem t) {
    final at = t.source?.createdAt;
    if (at == null) return '-';
    return _fmtDateTime(at);
  }

  static String _fmtDateTime(DateTime d) {
    final local = d.toLocal();
    final h = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final ampm = local.hour < 12 ? 'AM' : 'PM';
    final date =
        '${local.day.toString().padLeft(2, '0')} ${_month(local.month)} ${local.year}';
    return '$date, ${h.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')} $ampm';
  }

  static String _month(int m) => const [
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
      ][m - 1];
}
