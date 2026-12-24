import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:evergreen/core/models/backend_models.dart' as backend;
import 'package:evergreen/features/tasks/data/service_report_service.dart';
import 'package:evergreen/features/tasks/domain/models/task_event.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;

String _extractPdfText(Uint8List pdfBytes) {
  final raw = latin1.decode(pdfBytes);
  final buf = StringBuffer();
  final streamRe = RegExp(r'stream\r?\n(.*?)\r?\nendstream', dotAll: true);
  final tokenRe = RegExp(r'\[\((.*?)\)\]TJ');
  for (final m in streamRe.allMatches(raw)) {
    final chunk = latin1.encode(m.group(1)!);
    try {
      final decoded = latin1.decode(const ZLibDecoder().decodeBytes(chunk));
      for (final tok in tokenRe.allMatches(decoded)) {
        buf
          ..write(tok.group(1)!.replaceAll(r'\(', '(').replaceAll(r'\)', ')'))
          ..write(' ');
      }
    } catch (_) {}
  }
  return buf.toString();
}

// Valid 1x1 transparent PNG.
final Uint8List _png1x1 = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
);

TaskItem _sampleTask({
  List<String> images = const [],
  List<String> outImages = const [],
  List<Map<String, dynamic>> holdReasons = const [],
}) {
  final serviceTask = backend.ServiceTask.fromJson({
    'id': 420,
    'status': 'completed',
    'client': {'id': 5, 'name': 'Client User', 'phone': '9000000000'},
    'technician': {'id': 7, 'name': 'Tech Engineer', 'phone': '8000000000'},
    'updated_at': '2026-10-02T10:00:00Z',
    'task': {
      'id': 42,
      'ticket_no': 'TKT-42',
      'name': 'Compressor issue',
      'description': 'High pressure trip',
      'call_type': 'breakdown',
      'priority': 'high',
      'approval': 'completed',
      'created_at': '2026-10-01T10:00:00Z',
      'images': images,
      'out_images': outImages,
      'hold_reason': holdReasons,
      'equipment': {
        'id': 3,
        'name': 'Chiller',
        'eg_serial_number': 'EG-42',
        'company_link': 9,
        'company': {'id': 9, 'name': 'Acme Foods', 'branch_name': 'Main'},
      },
    },
  });
  return TaskItem.fromService(serviceTask);
}

void main() {
  group('ServiceReportService.build', () {
    test('loads and embeds task attachments, technician screenshots, hold photos, and local screenshots',
        () async {
      final task = _sampleTask(
        images: const ['https://example.com/uploads/tasks/created.png'],
        outImages: const [
          'https://example.com/uploads/out_images/work1.png',
          'uploads/out_images/work2.png',
        ],
        holdReasons: const [
          {
            'id': 1,
            'hold_reason': 'spare_parts',
            'reason': 'Waiting for valve',
            'image': 'https://example.com/uploads/out_images/hold.png',
            'is_active': false,
          },
        ],
      );

      final loadedUrls = <String>[];
      final bytes = await ServiceReportService.build(
        task,
        localScreenshots: [(name: 'local_shot.png', bytes: _png1x1)],
        imageLoader: (url) async {
          loadedUrls.add(url);
          return pw.MemoryImage(_png1x1);
        },
      );

      // Should generate a valid non-empty PDF.
      expect(utf8.decode(bytes.sublist(0, 5)), '%PDF-');
      // Should fetch created attachment, both technician out_images, and hold image.
      expect(loadedUrls.length, 4);
      expect(
        loadedUrls,
        containsAll([
          'https://example.com/uploads/tasks/created.png',
          'https://example.com/uploads/out_images/work1.png',
          'https://example.com/uploads/out_images/hold.png',
        ]),
      );
      expect(
        loadedUrls.any((u) => u.endsWith('uploads/out_images/work2.png')),
        isTrue,
      );
    });

    test('falls back cleanly when image download fails', () async {
      final task = _sampleTask(
        outImages: const ['https://example.com/uploads/out_images/missing.png'],
      );

      final bytes = await ServiceReportService.build(
        task,
        imageLoader: (_) async => null,
      );

      expect(utf8.decode(bytes.sublist(0, 5)), '%PDF-');
      expect(bytes.length, greaterThan(500));
    });

    test('always produces a single-page PDF even with many photos and events',
        () async {
      final task = _sampleTask(
        images: const [
          'https://example.com/uploads/tasks/1.png',
          'https://example.com/uploads/tasks/2.png',
          'https://example.com/uploads/tasks/3.png',
        ],
        outImages: const [
          'https://example.com/uploads/out_images/1.png',
          'https://example.com/uploads/out_images/2.png',
          'https://example.com/uploads/out_images/3.png',
        ],
      );
      final bytes = await ServiceReportService.build(
        task,
        localScreenshots: [
          for (var i = 1; i <= 4; i++) (name: 'shot_$i.png', bytes: _png1x1),
        ],
        imageLoader: (_) async => pw.MemoryImage(_png1x1),
      );
      final raw = latin1.decode(bytes);
      final pageMatches =
          RegExp(r'/Type\s*/Page(?![s\w])').allMatches(raw).length;
      expect(pageMatches, 1);
    });

    test('shows count and names of members working on the task in the report',
        () async {
      final task = _sampleTask();
      final events = [
        TaskEvent(
          id: 1,
          type: TaskEventType.assigned,
          actorName: 'Admin',
          actorRole: 'eg_super_admin',
          targetId: 11,
          targetName: 'Ravi Kumar',
          at: DateTime(2026, 10, 1, 10),
        ),
        TaskEvent(
          id: 2,
          type: TaskEventType.accepted,
          actorId: 11,
          actorName: 'Ravi Kumar',
          actorRole: 'technician',
          at: DateTime(2026, 10, 1, 10, 15),
        ),
        TaskEvent(
          id: 3,
          type: TaskEventType.started,
          actorId: 11,
          actorName: 'Ravi Kumar',
          actorRole: 'technician',
          at: DateTime(2026, 10, 1, 10, 30),
        ),
        TaskEvent(
          id: 4,
          type: TaskEventType.assigned,
          actorName: 'Admin',
          actorRole: 'eg_super_admin',
          targetId: 12,
          targetName: 'Temp User',
          at: DateTime(2026, 10, 1, 11),
        ),
        TaskEvent(
          id: 5,
          type: TaskEventType.unassigned,
          actorName: 'Admin',
          actorRole: 'eg_super_admin',
          targetId: 12,
          targetName: 'Temp User',
          at: DateTime(2026, 10, 1, 11, 5),
        ),
        TaskEvent(
          id: 6,
          type: TaskEventType.reassigned,
          actorName: 'Admin',
          actorRole: 'eg_super_admin',
          targetId: 7,
          targetName: 'Tech Engineer',
          at: DateTime(2026, 10, 1, 12),
        ),
        TaskEvent(
          id: 7,
          type: TaskEventType.completed,
          actorId: 7,
          actorName: 'Tech Engineer',
          actorRole: 'technician',
          at: DateTime(2026, 10, 1, 14),
        ),
      ];

      final members = ServiceReportService.taskMembers(task, events);
      expect(members.map((m) => m.name), ['Ravi Kumar', 'Tech Engineer']);

      final bytes = await ServiceReportService.build(task, events: events);
      final pdfText = _extractPdfText(bytes);
      expect(pdfText, contains('2 Members'));
      expect(pdfText, contains('SERVICE ENGINEERS (2)'));
      expect(pdfText, contains('2 members working'));
      expect(pdfText, contains('1. Ravi Kumar'));
      expect(pdfText, contains('2. Tech Engineer'));
      expect(pdfText, isNot(contains('Temp User')));
    });

    test(
        'renders full chronological timeline with local times converted from naive UTC and keeps hold/resumed/reassigned steps',
        () async {
      String fmtExpected(DateTime d) {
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
        final l = d.toLocal();
        final h = l.hour % 12 == 0 ? 12 : l.hour % 12;
        final ampm = l.hour < 12 ? 'AM' : 'PM';
        return '${l.day.toString().padLeft(2, '0')} ${months[l.month - 1]} ${l.year}, '
            '${h.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')} $ampm';
      }

      final task = _sampleTask();
      final events = [
        TaskEvent.fromJson({
          'id': 1,
          'event': 'raised',
          'actor_name': 'Priya',
          'actor_role': 'client',
          'created_at': '2026-10-01 04:30:00',
        }),
        TaskEvent.fromJson({
          'id': 2,
          'event': 'assigned',
          'actor_name': 'Ajay',
          'actor_role': 'eg_super_admin',
          'target_name': 'Ravi',
          'created_at': '2026-10-01T04:40:00',
        }),
        TaskEvent.fromJson({
          'id': 3,
          'event': 'accepted',
          'actor_name': 'Ravi',
          'actor_role': 'technician',
          'created_at': '2026-10-01T04:45:00Z',
        }),
        TaskEvent.fromJson({
          'id': 4,
          'event': 'started',
          'actor_name': 'Ravi',
          'actor_role': 'technician',
          'created_at': '2026-10-01T05:00:00Z',
        }),
        TaskEvent.fromJson({
          'id': 5,
          'event': 'hold',
          'actor_name': 'Ravi',
          'actor_role': 'technician',
          'note': 'Spare Required',
          'created_at': '2026-10-01T05:30:00Z',
        }),
        TaskEvent.fromJson({
          'id': 6,
          'event': 'resumed',
          'actor_name': 'Ravi',
          'actor_role': 'technician',
          'created_at': '2026-10-01T06:15:00Z',
        }),
        TaskEvent.fromJson({
          'id': 7,
          'event': 'completed',
          'actor_name': 'Ravi',
          'actor_role': 'technician',
          'created_at': '2026-10-01T07:00:00Z',
        }),
      ];

      final bytes = await ServiceReportService.build(task, events: events);
      final pdfText = _extractPdfText(bytes);
      expect(pdfText, contains('Put on hold'));
      expect(pdfText, contains('Work resumed'));
      expect(
        pdfText,
        contains(fmtExpected(DateTime.utc(2026, 10, 1, 4, 30))),
      );
      expect(
        pdfText,
        contains(fmtExpected(DateTime.utc(2026, 10, 1, 4, 40))),
      );
      expect(
        pdfText,
        contains(fmtExpected(DateTime.utc(2026, 10, 1, 5, 30))),
      );
      expect(
        pdfText,
        contains(fmtExpected(DateTime.utc(2026, 10, 1, 6, 15))),
      );
    });

    test(
        'fallback timestamp steps separate Assigned and Accepted, include holds, and do not stamp Escalated with updatedAt',
        () async {
      final serviceTask = backend.ServiceTask.fromJson({
        'id': 420,
        'status': 'closed',
        'technician': {'id': 7, 'name': 'Tech Engineer', 'phone': '8000000000'},
        'accepted_by': {'id': 7, 'name': 'Tech Engineer', 'phone': '8000000000'},
        'updated_at': '2026-10-05T18:45:00Z',
        'task': {
          'id': 42,
          'ticket_no': 'TKT-42',
          'name': 'Compressor issue',
          'priority': 'high',
          'escalated': true,
          'escalation_reason': 'SLA breached',
          'created_at': '2026-10-01T10:00:00Z',
          'assigned_at': '2026-10-01T10:05:00Z',
          'accepted_at': '2026-10-01T10:15:00Z',
          'started_at': '2026-10-01T10:30:00Z',
          'resolved_at': '2026-10-01T12:00:00Z',
          'closed_at': '2026-10-01T12:30:00Z',
          'hold_reason': [
            {
              'id': 1,
              'hold_reason': 'spare_parts',
              'reason': 'Waiting for valve',
              'created_at': '2026-10-01T11:00:00Z',
              'is_active': false,
            },
          ],
        },
      });
      final task = TaskItem.fromService(serviceTask);
      final bytes = await ServiceReportService.build(task);
      final pdfText = _extractPdfText(bytes);
      expect(pdfText, contains('Assigned'));
      expect(pdfText, contains('Accepted'));
      expect(pdfText, contains('Put on hold'));
      expect(pdfText, contains('Escalated'));
      // Updated timestamp from 5 Oct must not be printed as Escalated time.
      expect(pdfText, isNot(contains('05 Oct 2026')));
    });
  });
}
