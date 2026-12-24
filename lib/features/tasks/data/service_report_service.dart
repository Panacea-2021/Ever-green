import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../core/data/evergreen_repository.dart' show mediaUrl;
import '../../../core/utils/date_parse.dart';
import '../domain/models/task_event.dart';
import '../domain/models/task_item.dart';

typedef ReportImageLoader = Future<pw.ImageProvider?> Function(String url);

class _ResolvedPhoto {
  final String label;
  final pw.ImageProvider? image;

  const _ResolvedPhoto({required this.label, this.image});
}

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

  /// Build the PDF bytes for [task]. [events] (the ticket's timeline)
  /// supply who raised, assigned, accepted, started, completed and closed it.
  static Future<Uint8List> build(
    TaskItem task, {
    List<TaskEvent> events = const [],
    List<({String name, Uint8List bytes})> localScreenshots = const [],
    ReportImageLoader? imageLoader,
  }) async {
    final loader = imageLoader ?? _defaultImageLoader;
    final (:techUrls, :attachmentUrls) = _photoUrls(task);

    final resolved = await Future.wait([
      for (final url in [...attachmentUrls, ...techUrls])
        _loadPhoto(url, loader),
    ]);
    final resolvedAttachments = resolved.sublist(0, attachmentUrls.length);
    final resolvedTechPhotos = <_ResolvedPhoto>[
      ...resolved.sublist(attachmentUrls.length),
      for (final local in localScreenshots)
        if (local.bytes.isNotEmpty)
          _ResolvedPhoto(
            label: local.name,
            image: pw.MemoryImage(local.bytes),
          ),
    ];

    final members = taskMembers(task, events);
    final doc = pw.Document();
    const pageMargin = pw.EdgeInsets.fromLTRB(18, 16, 18, 14);
    final usableWidth = PdfPageFormat.a4.width - pageMargin.horizontal;

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: pageMargin,
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Expanded(
              child: pw.FittedBox(
                fit: pw.BoxFit.scaleDown,
                alignment: pw.Alignment.topCenter,
                child: pw.SizedBox(
                  width: usableWidth,
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                    mainAxisSize: pw.MainAxisSize.min,
                    children: [
                      _header(task),
                      _infoStrip(task, members),
                      pw.SizedBox(height: 6),
                      _threeColumn(task, members),
                      pw.SizedBox(height: 8),
                      _sectionBar(task.isIndividual ? 'TASK' : 'EQUIPMENT'),
                      _equipmentTable(task),
                      pw.SizedBox(height: 8),
                      _sectionBar('ISSUE'),
                      _issue(task),
                      pw.SizedBox(height: 8),
                      _sectionBar('TIMELINE OF EVENTS'),
                      _timeline(task, events),
                      pw.SizedBox(height: 8),
                      _sectionBar('TASK PHOTOS / ATTACHMENTS'),
                      _attachments(
                        attachments: resolvedAttachments,
                        technicianPhotos: resolvedTechPhotos,
                      ),
                      pw.SizedBox(height: 8),
                      _sectionBar('CUSTOMER CONFIRMATION'),
                      _confirmation(task),
                      pw.SizedBox(height: 8),
                      _sectionBar('SERVICE COST'),
                      pw.Padding(
                        padding: const pw.EdgeInsets.symmetric(vertical: 4),
                        child: pw.Text(
                          '-',
                          style: const pw.TextStyle(fontSize: 9.5),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 6),
              child: pw.Text(
                'Evergreen Enterprises Sainathnagar, Hyderabad service.9@example.com',
                style: const pw.TextStyle(fontSize: 7, color: _grey),
              ),
            ),
          ],
        ),
      ),
    );

    return doc.save();
  }

  /// Suggested PDF file name for [task].
  static String fileName(TaskItem task) => 'Ticket_${_fileTicket(task)}.pdf';

  /// Technician photos (screenshots, hold images) and other attachments of
  /// [task], each URL once.
  static ({List<String> techUrls, List<String> attachmentUrls}) _photoUrls(
    TaskItem task,
  ) {
    final techUrls = <String>{
      for (final u in task.screenshotUrls)
        if (mediaUrl(u).isNotEmpty) mediaUrl(u),
      for (final h in task.source?.holdReasons ?? const [])
        if (mediaUrl(h.image).isNotEmpty) mediaUrl(h.image),
    }.toList();
    final techSet = techUrls.toSet();
    final attachmentUrls = <String>{
      for (final u in task.attachedImages)
        if (mediaUrl(u).isNotEmpty && !techSet.contains(mediaUrl(u)))
          mediaUrl(u),
    }.toList();
    return (techUrls: techUrls, attachmentUrls: attachmentUrls);
  }

  static const _imageCacheLimit = 60;
  static final Map<String, Future<pw.ImageProvider?>> _imageCache = {};

  /// Downloads each photo once per session, so opening the same report again
  /// (or after [prefetchPhotos]) skips the network. Failed downloads are not
  /// kept, so they are retried next time.
  static Future<pw.ImageProvider?> _defaultImageLoader(String url) {
    final cached = _imageCache.remove(url);
    if (cached != null) return _imageCache[url] = cached;
    if (_imageCache.length >= _imageCacheLimit) {
      _imageCache.remove(_imageCache.keys.first);
    }
    final future = networkImage(url)
        .timeout(const Duration(seconds: 8))
        .then<pw.ImageProvider?>((image) => image)
        .catchError((Object _) {
      _imageCache.remove(url);
      return null;
    });
    return _imageCache[url] = future;
  }

  /// Starts downloading [task]'s report photos in the background.
  static void prefetchPhotos(TaskItem task) {
    final (:techUrls, :attachmentUrls) = _photoUrls(task);
    for (final url in [...attachmentUrls, ...techUrls]) {
      _defaultImageLoader(url);
    }
  }

  static Future<_ResolvedPhoto> _loadPhoto(
    String url,
    ReportImageLoader loader,
  ) async {
    final label = url.split('?').first.split('/').last;
    pw.ImageProvider? image;
    try {
      image = await loader(url);
    } catch (_) {
      image = null;
    }
    return _ResolvedPhoto(
      label: label.isEmpty ? 'image' : label,
      image: image,
    );
  }

  /// Generate and open the native share sheet for [task]. [bytes] is a
  /// ready-made report (e.g. the backend's PDF); otherwise one is built.
  static Future<void> share(
    TaskItem task, {
    Uint8List? bytes,
    List<TaskEvent> events = const [],
    List<({String name, Uint8List bytes})> localScreenshots = const [],
  }) async {
    final pdf = bytes ??
        await build(
          task,
          events: events,
          localScreenshots: localScreenshots,
        );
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
    List<({String name, Uint8List bytes})> localScreenshots = const [],
  }) async {
    await Printing.layoutPdf(
      name: 'Ticket_${_fileTicket(task)}',
      onLayout: (format) async =>
          bytes ??
          await build(
            task,
            events: events,
            localScreenshots: localScreenshots,
          ),
    );
  }

  static String _fileTicket(TaskItem t) =>
      (t.displayTicketNo.isEmpty ? '${t.taskId}' : t.displayTicketNo)
          .replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

  // --- PDF sections --------------------------------------------------------

  static pw.Widget _header(TaskItem t) {
    return pw.Container(
      color: _navy,
      padding: const pw.EdgeInsets.fromLTRB(12, 10, 12, 8),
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
                      fontSize: 14,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    'Imported and Indian Equipment Spares and Service',
                    style:
                        const pw.TextStyle(color: PdfColors.white, fontSize: 7.5),
                  ),
                ],
              ),
              pw.Container(
                color: _blue,
                padding:
                    const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 4),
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

  /// Returns the deduplicated list of service engineers / members working on
  /// or having worked on [task], combining [events] (timeline assignments and
  /// technician actions) with the ticket's own assignee / member fields.
  static List<({String name, String? phone})> taskMembers(
    TaskItem t, [
    List<TaskEvent> events = const [],
  ]) {
    final entries = <String, ({int? id, String name, String? phone})>{};
    final nameToKey = <String, String>{};
    final workedKeys = <String>{};

    bool isIgnoredName(String raw) {
      final lower = raw.trim().toLowerCase();
      return lower.isEmpty ||
          lower == '-' ||
          lower == 'unknown' ||
          lower == 'not assigned' ||
          lower == 'service engineer';
    }

    String? register({
      int? id,
      required String rawName,
      String? phone,
      bool worked = false,
    }) {
      final name = rawName.trim();
      if (isIgnoredName(name)) return null;
      final normName = name.toLowerCase();
      final validId = (id != null && id > 0) ? id : null;
      var key = validId != null
          ? 'id:$validId'
          : (nameToKey[normName] ?? 'name:$normName');

      // Merge an earlier name-only entry if we now have its numeric id.
      if (validId != null && !entries.containsKey(key)) {
        final legacyKey = nameToKey[normName];
        if (legacyKey != null && legacyKey != key) {
          final old = entries.remove(legacyKey);
          if (old != null) {
            if (workedKeys.remove(legacyKey)) workedKeys.add(key);
            entries[key] = (
              id: validId,
              name: old.name,
              phone: (phone?.trim().isNotEmpty ?? false)
                  ? phone!.trim()
                  : old.phone,
            );
          }
        }
      }

      final cleanPhone = phone?.trim();
      final existing = entries[key];
      if (existing == null) {
        entries[key] = (
          id: validId,
          name: name,
          phone: (cleanPhone != null && cleanPhone.isNotEmpty)
              ? cleanPhone
              : null,
        );
      } else {
        entries[key] = (
          id: existing.id ?? validId,
          name: existing.name,
          phone: (existing.phone != null && existing.phone!.isNotEmpty)
              ? existing.phone
              : (cleanPhone != null && cleanPhone.isNotEmpty
                  ? cleanPhone
                  : null),
        );
      }
      nameToKey[normName] = key;
      if (worked) workedKeys.add(key);
      return key;
    }

    final sorted = [...events]..sort((a, b) => a.at.compareTo(b.at));
    const nonTechRoles = {
      'eg_super_admin',
      'eg_admin',
      'client',
      'client_admin',
    };
    const workEventTypes = {
      TaskEventType.accepted,
      TaskEventType.started,
      TaskEventType.resumed,
      TaskEventType.hold,
      TaskEventType.completed,
    };

    for (final e in sorted) {
      if (e.type == TaskEventType.assigned ||
          e.type == TaskEventType.reassigned) {
        if (e.targetName != null) {
          register(id: e.targetId, rawName: e.targetName!);
        }
      } else if (e.type == TaskEventType.unassigned) {
        final norm = e.targetName?.trim().toLowerCase();
        final k = (e.targetId != null && e.targetId! > 0)
            ? 'id:${e.targetId}'
            : (norm != null ? nameToKey[norm] : null);
        if (k != null && !workedKeys.contains(k)) {
          final removed = entries.remove(k);
          if (removed != null) {
            nameToKey.remove(removed.name.toLowerCase());
          }
        }
      } else if (workEventTypes.contains(e.type)) {
        final normActor = e.actorName.trim().toLowerCase();
        final knownTechKey = (e.actorId != null && e.actorId! > 0)
            ? 'id:${e.actorId}'
            : nameToKey[normActor];
        final isKnownTech =
            knownTechKey != null && entries.containsKey(knownTechKey);
        if (!nonTechRoles.contains(e.actorRole) || isKnownTech) {
          register(id: e.actorId, rawName: e.actorName, worked: true);
        }
      }
    }

    void readMemberList(Object? candidate) {
      if (candidate is! List) return;
      for (final item in candidate) {
        if (item is String) {
          register(rawName: item, worked: true);
        } else if (item is Map) {
          final nested = item['user'] ?? item['technician'] ?? item;
          if (nested is Map) {
            final idVal = nested['id'] ?? item['technician_id'];
            final parsedId =
                idVal is num ? idVal.toInt() : int.tryParse('${idVal ?? ''}');
            final name = '${nested['name'] ?? nested['full_name'] ?? ''}';
            final phone = '${nested['phone'] ?? ''}';
            register(id: parsedId, rawName: name, phone: phone, worked: true);
          }
        }
      }
    }

    final raw = t.source?.raw;
    if (raw != null) {
      for (final map in [raw, if (raw['task'] is Map) raw['task'] as Map]) {
        for (final key in const [
          'technicians',
          'members',
          'assigned_technicians',
          'engineers',
          'task_users',
        ]) {
          readMemberList(map[key]);
        }
      }
    }

    final accepted = t.source?.acceptedBy;
    if (accepted != null) {
      register(
        id: accepted.id,
        rawName: accepted.name,
        phone: accepted.phone,
        worked: true,
      );
    }
    final tech = t.source?.technician;
    if (tech != null) {
      register(
        id: tech.id,
        rawName: tech.name.trim().isNotEmpty ? tech.name : t.assignee,
        phone: tech.phone,
      );
    } else if (t.hasAssignee) {
      register(rawName: t.assignee, phone: t.technicianPhone);
    }

    return [
      for (final entry in entries.values)
        (name: entry.name, phone: entry.phone),
    ];
  }

  static pw.Widget _infoStrip(
    TaskItem t,
    List<({String name, String? phone})> members,
  ) {
    final count = members.length;
    final memberText = count == 1 ? '1 Member' : '$count Members';
    return pw.Container(
      color: _navy,
      padding: const pw.EdgeInsets.fromLTRB(12, 0, 12, 9),
      child: pw.Row(
        children: [
          _stripCol(
            'Service Report',
            t.displayTicketNo,
            statusLabel: t.lifecycleLabel,
          ),
          _stripCol('Ticket', t.displayTicketNo),
          _stripCol('Created', _createdOn(t)),
          _stripCol('Members', memberText),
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

  static pw.Widget _threeColumn(
    TaskItem t,
    List<({String name, String? phone})> members,
  ) {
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

    final raisedName = t.source?.raisedBy?.name.trim() ?? '';
    final createdByName = raisedName.isNotEmpty
        ? raisedName
        : (t.clientName.trim().isNotEmpty ? t.clientName : t.managerName);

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
        col('Created By', [
          _dash(createdByName),
        ]),
        pw.SizedBox(width: 8),
        col(
          members.length == 1
              ? 'Service Engineer (1)'
              : 'Service Engineers (${members.length})',
          [
            if (members.isEmpty) ...[
              '0 members working',
              'Not assigned',
            ] else ...[
              '${members.length} ${members.length == 1 ? 'member working' : 'members working'}',
              for (var i = 0; i < members.length; i++)
                '${i + 1}. ${members[i].name}'
                    '${members[i].phone != null && members[i].phone!.isNotEmpty ? ' (${members[i].phone})' : ''}',
            ],
          ],
        ),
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
      padding: const pw.EdgeInsets.symmetric(vertical: 4),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            t.title,
            style: const pw.TextStyle(
              fontSize: 9.5,
              color: _blue,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          pw.SizedBox(height: 1),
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

  /// All visible timeline steps in chronological order (matching Task Details)
  /// when [timeline] is available, else derived from the ticket's timestamps.
  /// Unaccepted assignments that were later unassigned without any engineer
  /// activity are omitted so cancelled drafts do not clutter the report.
  static pw.Widget _timeline(TaskItem t, List<TaskEvent> timeline) {
    final events = timeline.isNotEmpty
        ? [
            for (final e in _reportTimelineEvents(timeline))
              (e.title, e.at as DateTime?, _eventDetail(e)),
          ]
        : _timestampSteps(t);
    return _timelineList(events);
  }

  static List<TaskEvent> _reportTimelineEvents(List<TaskEvent> timeline) {
    final sorted = visibleTimelineEvents(timeline);
    String? engineerKey(int? id, String? name) {
      if (id != null && id > 0) return 'id:$id';
      final clean = (name ?? '').trim().toLowerCase();
      return clean.isEmpty ? null : 'name:$clean';
    }

    const workTypes = {
      TaskEventType.accepted,
      TaskEventType.started,
      TaskEventType.resumed,
      TaskEventType.hold,
      TaskEventType.completed,
    };

    // Track whether a given engineer key performed work during an assignment
    // span ending in `unassigned`; if not, omit that span's assign/unassign.
    final activeSpanStart = <String, int>{};
    final spanHasWork = <String, bool>{};
    final droppedIndices = <int>{};

    for (var i = 0; i < sorted.length; i++) {
      final e = sorted[i];
      if (e.type == TaskEventType.assigned ||
          e.type == TaskEventType.reassigned) {
        final key = engineerKey(e.targetId, e.targetName);
        if (key != null) {
          activeSpanStart[key] = i;
          spanHasWork[key] = false;
        }
      } else if (workTypes.contains(e.type)) {
        final key = engineerKey(e.actorId, e.actorName);
        if (key != null && activeSpanStart.containsKey(key)) {
          spanHasWork[key] = true;
        }
      } else if (e.type == TaskEventType.unassigned) {
        final key = engineerKey(e.targetId, e.targetName);
        if (key != null && spanHasWork[key] == false) {
          final startIdx = activeSpanStart.remove(key);
          if (startIdx != null) droppedIndices.add(startIdx);
          droppedIndices.add(i);
          spanHasWork.remove(key);
        }
      }
    }

    return [
      for (var i = 0; i < sorted.length; i++)
        if (!droppedIndices.contains(i)) sorted[i],
    ];
  }

  static String _eventDetail(TaskEvent e) {
    final base = 'By ${e.actorLabel}';
    final note = e.note?.trim();
    if (note == null || note.isEmpty) return base;
    final prefix = switch (e.type) {
      TaskEventType.raised => 'Issue: ',
      TaskEventType.hold ||
      TaskEventType.rejected ||
      TaskEventType.escalated ||
      TaskEventType.deescalated ||
      TaskEventType.deleted =>
        'Reason: ',
      _ => 'Note: ',
    };
    return '$base · $prefix$note';
  }

  static DateTime? _taskCreatedAt(TaskItem t) {
    if (t.source?.createdAt != null) return t.source!.createdAt;
    return t.createdAt.millisecondsSinceEpoch > 0 ? t.createdAt : null;
  }

  static List<(String, DateTime?, String)> _timestampSteps(TaskItem t) {
    final acceptedName = (t.acceptedByName ?? '').trim().isNotEmpty
        ? t.acceptedByName!.trim()
        : t.assignee;
    final escalatedAt = parseBackendDateTime(
      t.source?.raw['escalated_at'] ?? t.source?.raw['escalatedAt'],
    );
    final rawSteps = <(String, DateTime?, String, int)>[];
    void add(String title, DateTime? at, String detail) {
      rawSteps.add((title, at, detail, rawSteps.length));
    }

    add(
      'Task created',
      _taskCreatedAt(t),
      'Ticket ${t.displayTicketNo} was raised.',
    );
    if (t.hasAssignee) {
      if (t.assignedAt != null) {
        add('Assigned', t.assignedAt, 'To ${t.assignee}.');
      }
      if (t.acceptedAt != null) {
        add('Accepted', t.acceptedAt, 'By $acceptedName.');
      }
      if (t.assignedAt == null && t.acceptedAt == null) {
        add('Service Engineer assigned', null, '${t.assignee} was assigned.');
      }
    }
    if (t.startedAt != null) {
      add('Work started', t.startedAt, 'Service Engineer started work on-site.');
    }
    for (final h in t.source?.holdReasons ?? const []) {
      final reason = h.reason.trim();
      add(
        'Put on hold',
        h.createdAt ?? h.updatedAt,
        reason.isNotEmpty ? 'Reason: $reason' : 'Reason: ${h.hold.label}',
      );
    }
    if (t.escalated) {
      add(
        'Escalated',
        escalatedAt,
        t.escalationReason != null && t.escalationReason!.trim().isNotEmpty
            ? 'Reason: ${t.escalationReason!.trim()}'
            : 'Ticket escalated.',
      );
    }
    if (t.resolvedAt != null) {
      add(
        'Work completed',
        t.resolvedAt,
        t.resolutionNotes ?? 'Work completed.',
      );
    }
    if (t.serviceStatus == ServiceStatus.closed) {
      add('Closed', t.closedAt, 'Ticket closed.');
    }

    // Sort steps that have real timestamps chronologically while keeping any
    // undated steps in their relative order.
    rawSteps.sort((a, b) {
      final at = a.$2;
      final bt = b.$2;
      if (at != null && bt != null) {
        final diff = at.compareTo(bt);
        return diff != 0 ? diff : a.$4.compareTo(b.$4);
      }
      return a.$4.compareTo(b.$4);
    });
    return [for (final s in rawSteps) (s.$1, s.$2, s.$3)];
  }

  static pw.Widget _timelineList(List<(String, DateTime?, String)> events) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(top: 4),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          for (final e in events)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 3),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Container(
                    width: 5,
                    height: 5,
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
                          style: const pw.TextStyle(fontSize: 6.5, color: _grey),
                        ),
                        pw.Text(
                          e.$1,
                          style: const pw.TextStyle(
                            fontSize: 8.5,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        pw.Text(e.$3, style: const pw.TextStyle(fontSize: 7.5)),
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

  static pw.Widget _attachments({
    required List<_ResolvedPhoto> attachments,
    required List<_ResolvedPhoto> technicianPhotos,
  }) {
    if (attachments.isEmpty && technicianPhotos.isEmpty) {
      return pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 4),
        child: pw.Text(
          'No attachments.',
          style: const pw.TextStyle(fontSize: 8, color: _grey),
        ),
      );
    }

    pw.Widget photoTile(_ResolvedPhoto photo) {
      if (photo.image == null) {
        return pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: pw.BoxDecoration(
            color: _light,
            borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
            border: pw.Border.all(color: PdfColors.grey300),
          ),
          child: pw.Text(
            '- ${photo.label}',
            style: const pw.TextStyle(fontSize: 8, color: _blue),
          ),
        );
      }
      return pw.Container(
        width: 100,
        padding: const pw.EdgeInsets.all(3),
        decoration: pw.BoxDecoration(
          color: _light,
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
          border: pw.Border.all(color: PdfColors.grey300),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Container(
              height: 62,
              width: double.infinity,
              alignment: pw.Alignment.center,
              color: PdfColors.white,
              child: pw.Image(photo.image!, fit: pw.BoxFit.contain),
            ),
            pw.SizedBox(height: 2),
            pw.Text(
              photo.label,
              maxLines: 1,
              style: const pw.TextStyle(fontSize: 6.5, color: _grey),
            ),
          ],
        ),
      );
    }

    pw.Widget group(String title, List<_ResolvedPhoto> items) {
      return pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            title,
            style: const pw.TextStyle(
              fontSize: 8,
              color: _navy,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [for (final p in items) photoTile(p)],
          ),
        ],
      );
    }

    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 5),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          if (attachments.isNotEmpty) group('Task Attachments', attachments),
          if (attachments.isNotEmpty && technicianPhotos.isNotEmpty)
            pw.SizedBox(height: 6),
          if (technicianPhotos.isNotEmpty)
            group('Completed Images', technicianPhotos),
        ],
      ),
    );
  }

  static pw.Widget _confirmation(TaskItem t) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 4),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            'Serviced to satisfaction : ${_yesNo(t.source?.serviceSatisfactory)}',
            style: const pw.TextStyle(fontSize: 8.5, color: _blue),
          ),
          pw.SizedBox(height: 1),
          pw.Text(
            'Comments : ${_dash(t.feedback)}',
            style: const pw.TextStyle(fontSize: 8.5, color: _blue),
          ),
          pw.SizedBox(height: 1),
          pw.Text(
            'Rating : ${t.rating != null ? '${t.rating} / 5' : '-'}',
            style: const pw.TextStyle(fontSize: 8.5, color: _blue),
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
    final at = _taskCreatedAt(t);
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
