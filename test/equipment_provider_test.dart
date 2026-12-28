import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:evergreen/core/errors/failures.dart';
import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/core/network/api_client.dart';
import 'package:evergreen/features/amcs/data/equipment_provider.dart';
import 'package:evergreen/features/amcs/domain/models/equipment_item.dart';
import 'package:evergreen/features/upload/data/xlsx_template.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';

class _StubEquipmentApiClient implements ApiClient {
  FormData? lastFormData;
  String? lastPath;

  @override
  Future<Either<Failure, T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    T Function(dynamic data)? parser,
  }) async {
    lastPath = path;
    if (data is FormData) {
      lastFormData = data;
    }
    final res = {'message': 'Upload complete', 'added': 1, 'skipped': 0};
    return Right((parser != null ? parser(res) : res) as T);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('EquipmentItem.fromEquipment', () {
    test('maps backend row, status, type and installed_at', () {
      final item = EquipmentItem.fromEquipment(
        Equipment.fromJson({
          'id': 7,
          'name': 'Fridge',
          'make': 'LG',
          'model': 'X1',
          'eg_serial_number': 'EG-ABC',
          'status': 'under_maintenance',
          'type': 'Refrigeration',
          'installed_at': '2026-01-15T00:00:00.000Z',
          'company': {'id': 2, 'name': 'DMart', 'branch_name': 'Kukatpally'},
        }),
      );
      expect(item.id, '7');
      expect(item.type, 'Refrigeration');
      expect(item.serialNumber, 'EG-ABC');
      expect(item.companyName, 'DMart - Kukatpally');
      expect(item.status, EquipmentStatus.underMaintenance);
      expect(item.status.label, 'Under Maintenance');
      expect(item.installedAt.toUtc(), DateTime.utc(2026, 1, 15));
    });

    test('every backend status maps to its design status', () {
      const expected = {
        'operational': EquipmentStatus.operational,
        'under_maintenance': EquipmentStatus.underMaintenance,
        'faulty': EquipmentStatus.faulty,
        'retired': EquipmentStatus.retired,
      };
      expected.forEach((key, status) {
        final item = EquipmentItem.fromEquipment(
          Equipment.fromJson({'id': 1, 'name': 'AC', 'status': key}),
        );
        expect(item.status, status);
        expect(item.status.condition.key, key);
      });
    });

    test('missing status and type fall back to operational and make/model', () {
      final item = EquipmentItem.fromEquipment(
        Equipment.fromJson({
          'id': 1,
          'name': 'AC',
          'make': 'Daikin',
          'eg_serial_number': 'EG-1',
        }),
      );
      expect(item.status, EquipmentStatus.operational);
      expect(item.status.label, 'Operational');
      expect(item.type, 'Daikin');
    });
  });

  group('parseEquipmentCode', () {
    test('bare id as encoded by the backend sticker', () {
      expect(parseEquipmentCode(' 42 '), '42');
    });

    test('serial numbers pass through', () {
      expect(parseEquipmentCode('EG-26Q48TZZL0'), 'EG-26Q48TZZL0');
    });

    test('URLs use the id query parameter or last path segment', () {
      expect(parseEquipmentCode('https://x.com/equipment?id=9'), '9');
      expect(parseEquipmentCode('https://x.com/equipment/15'), '15');
    });

    test('JSON payloads', () {
      expect(parseEquipmentCode('{"equipment_link": 3}'), '3');
      expect(parseEquipmentCode('{"foo": 1}'), isNull);
    });

    test('empty values are rejected', () {
      expect(parseEquipmentCode('   '), isNull);
    });
  });

  group('Equipment.fromJson image aliases & bulk upload normalization', () {
    test('parses image_url, image, image_urls, and images list', () {
      expect(
        Equipment.fromJson({
          'id': 1,
          'name': 'AC',
          'eg_serial_number': 'EG-1',
          'image_url': 'https://cdn.example.com/1.png',
        }).imageUrl,
        'https://cdn.example.com/1.png',
      );
      expect(
        Equipment.fromJson({
          'id': 2,
          'name': 'AC',
          'eg_serial_number': 'EG-2',
          'image': 'uploads/eq/2.png',
        }).imageUrl,
        'uploads/eq/2.png',
      );
      expect(
        Equipment.fromJson({
          'id': 3,
          'name': 'AC',
          'eg_serial_number': 'EG-3',
          'image_urls': ['https://cdn.example.com/3.png'],
        }).imageUrl,
        'https://cdn.example.com/3.png',
      );
    });

    test(
        'uploadEquipmentExcel normalizes both web bytes and mobile filePath (strips Service Type & EG Serial Number and duplicates image_url -> image)',
        () async {
      final rawWorkbook = buildXlsxTemplate(
        [
          'Name',
          'EG Serial Number',
          'Service Type',
          'PM Frequency',
          'Image URL',
        ],
        rows: [
          [
            'Cold Room',
            'EG-LEGACY-1',
            'HVAC',
            '3 Months',
            'https://cdn.example.com/cold-room.png',
          ],
        ],
      );

      // Web flow (bytes provided)
      final webClient = _StubEquipmentApiClient();
      final webApi = EquipmentApi(webClient);
      final webRes = await webApi.uploadEquipmentExcel(
        filePath: null,
        fileBytes: rawWorkbook,
        fileName: 'equip.xlsx',
        companyId: 12,
      );
      expect(webRes.added, 1);
      expect(webClient.lastPath, 'user/uploadEquipmentData');
      final webFile = webClient.lastFormData!.files.single.value;
      final webUploadedBytes = await webFile.finalize().fold<List<int>>(
        <int>[],
        (prev, chunk) => prev..addAll(chunk),
      );
      final webXml = utf8.decode(
        ZipDecoder()
            .decodeBytes(webUploadedBytes)
            .findFile('xl/worksheets/sheet1.xml')!
            .readBytes()!,
      );
      expect(webXml, isNot(contains('EG-LEGACY-1')));
      expect(webXml, isNot(contains('EG Serial Number')));
      expect(webXml, isNot(contains('Service Type')));
      expect(webXml, isNot(contains('HVAC')));
      expect(webXml, contains('>image_url</t>'));
      expect(webXml, contains('>image</t>'));
      expect(webXml, contains('>https://cdn.example.com/cold-room.png</t>'));

      // Mobile flow (filePath provided, bytes null)
      final tempDir = await Directory.systemTemp.createTemp('eq_upload_test_');
      addTearDown(() => tempDir.delete(recursive: true));
      final tempFile = File('${tempDir.path}/equip.xlsx')
        ..writeAsBytesSync(rawWorkbook);
      final mobileClient = _StubEquipmentApiClient();
      final mobileApi = EquipmentApi(mobileClient);
      final mobileRes = await mobileApi.uploadEquipmentExcel(
        filePath: tempFile.path,
        fileBytes: null,
        fileName: 'equip.xlsx',
        companyId: 12,
      );
      expect(mobileRes.added, 1);
      final mobileFile = mobileClient.lastFormData!.files.single.value;
      final mobileUploadedBytes = await mobileFile.finalize().fold<List<int>>(
        <int>[],
        (prev, chunk) => prev..addAll(chunk),
      );
      final mobileXml = utf8.decode(
        ZipDecoder()
            .decodeBytes(mobileUploadedBytes)
            .findFile('xl/worksheets/sheet1.xml')!
            .readBytes()!,
      );
      expect(mobileXml, isNot(contains('EG-LEGACY-1')));
      expect(mobileXml, isNot(contains('Service Type')));
      expect(mobileXml, contains('>image_url</t>'));
      expect(mobileXml, contains('>image</t>'));
      expect(mobileXml, contains('>https://cdn.example.com/cold-room.png</t>'));
      expect(
        mobileFile.contentType.toString(),
        contains('spreadsheetml.sheet'),
      );

      // Android content-provider pick without .xlsx extension still sends .xlsx.
      final noExtClient = _StubEquipmentApiClient();
      final noExtApi = EquipmentApi(noExtClient);
      await noExtApi.uploadEquipmentExcel(
        filePath: tempFile.path,
        fileBytes: null,
        fileName: 'equipment_export',
        companyId: 12,
      );
      final noExtFile = noExtClient.lastFormData!.files.single.value;
      expect(noExtFile.filename, 'equipment_export.xlsx');
      expect(
        noExtFile.contentType.toString(),
        contains('spreadsheetml.sheet'),
      );
    });
  });
}
