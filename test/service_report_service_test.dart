import 'dart:convert';
import 'dart:typed_data';

import 'package:evergreen/core/models/backend_models.dart' as backend;
import 'package:evergreen/features/tasks/data/service_report_service.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;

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
  });
}
