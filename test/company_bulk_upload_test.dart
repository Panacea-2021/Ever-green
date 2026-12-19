import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/features/amcs/data/amc_provider.dart';
import 'package:evergreen/features/amcs/domain/models/amc_contract.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/branches/data/branch_provider.dart';
import 'package:evergreen/features/branches/domain/branch.dart';
import 'package:evergreen/features/upload/data/xlsx_template.dart';
import 'package:evergreen/features/upload/presentation/screens/upload_amc_screen.dart';
import 'package:evergreen/features/users/data/user_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

class _RecordingAmcRepository implements AmcRepository {
  _RecordingAmcRepository({this.result});

  final CompanyUploadResult? result;
  int uploadCalls = 0;
  Uint8List? uploadedBytes;
  String? uploadedFileName;

  @override
  Future<CompanyUploadResult> uploadCompanyData({
    String? path,
    List<int>? bytes,
    required String fileName,
  }) async {
    uploadCalls++;
    uploadedFileName = fileName;
    if (bytes != null) {
      uploadedBytes = normalizeCompanyUploadWorkbook(Uint8List.fromList(bytes));
    } else if (path != null) {
      final raw = File(path).readAsBytesSync();
      uploadedBytes = normalizeCompanyUploadWorkbook(raw);
    }
    return result ??
        const CompanyUploadResult(
          message: 'Upload complete',
          added: 1,
          skipped: 0,
          errors: [],
        );
  }

  @override
  Future<({Company? company, bool emailSent})> createCompany(
    CompanyInput input, {
    bool omitEmptyOptionals = false,
  }) async =>
      (company: null, emailSent: false);

  @override
  Future<({Company? company, bool emailSent})> updateCompany(
    int id,
    CompanyInput input,
  ) async =>
      (company: null, emailSent: false);

  @override
  Future<Company?> renewCompany(
    Company company, {
    required DateTime startDate,
    required DateTime endDate,
    AmcType? amcType,
  }) async =>
      null;

  @override
  Future<void> setCompanyActive(int id, {required bool isActive}) async {}

  @override
  Future<void> rejectTask(int taskId, String reason) async {}

  @override
  Future<String> uploadLogo(XFile file) async => '';
}

void main() {
  test('Company.logo resolves logo, image_url, imageUrl, and trimmed mediaUrl', () {
    const withImageUrlOnly = Company(
      id: 1,
      name: 'Acme',
      imageUrl: ' https://cdn.example.com/acme.png ',
      raw: {'image_url': ' https://cdn.example.com/acme.png '},
    );
    expect(withImageUrlOnly.logo, 'https://cdn.example.com/acme.png');
    expect(
      mediaUrl(withImageUrlOnly.logo),
      'https://cdn.example.com/acme.png',
    );

    const withLogo = Company(
      id: 2,
      name: 'Beta',
      imageUrl: 'uploads/logo/beta.png',
      raw: {'logo': 'uploads/logo/beta.png'},
    );
    expect(withLogo.logo, 'uploads/logo/beta.png');
    expect(
      mediaUrl(withLogo.logo),
      endsWith('uploads/logo/beta.png'),
    );
  });

  testWidgets(
      'UploadAmcScreen mirrors Image URL to logo when clean (web bytes)',
      (tester) async {
    final cleanBytes = buildXlsxTemplate(
      companyTemplateHeaders,
      rows: [
        [
          'Clean Cooling',
          'hyderabad',
          'clean-co@alpha.com',
          '36CLEAN1234F1Z5',
          'Road 1',
          'https://cdn.example.com/alpha.png',
          'Regular',
          '',
          '',
          '',
          'Ravi',
          '9876500001',
          'ravi.clean@alpha.com',
          'Pass@123',
        ],
      ],
    );
    final cleanRepo = _RecordingAmcRepository(
      result: const CompanyUploadResult(
        message: 'Upload complete',
        added: 1,
        skipped: 1,
        errors: ['Duplicate skipped: Row 2 (Clean Cooling)'],
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          amcRepositoryProvider.overrideWithValue(cleanRepo),
          activeBranchesProvider.overrideWith(
            (ref) async => const [Branch(id: 1, name: 'Hyderabad', isActive: true)],
          ),
          companiesProvider.overrideWith((ref) async => const <Company>[]),
          usersListProvider.overrideWith((ref) async => const <User>[]),
        ],
        child: MaterialApp(
          home: UploadAmcScreen(
            pickFileOverride: () async => (
              name: 'clean.xlsx',
              path: null,
              bytes: cleanBytes,
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Drop your File here'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();

    expect(cleanRepo.uploadCalls, 1);
    expect(cleanRepo.uploadedBytes, isNotNull);
    final uploadedXml = utf8.decode(
      ZipDecoder()
          .decodeBytes(cleanRepo.uploadedBytes!)
          .findFile('xl/worksheets/sheet1.xml')!
          .readBytes()!,
    );
    expect(uploadedXml, contains('>image_url</t>'));
    expect(uploadedXml, contains('>logo</t>'));
    expect(uploadedXml, contains('>https://cdn.example.com/alpha.png</t>'));
    expect(uploadedXml, contains('>Hyderabad</t>'));
  });

  testWidgets(
      'UploadAmcScreen blocks existing duplicate Email, Mobile Number, and GST Number before upload (web bytes)',
      (tester) async {
    final dupBytes = buildXlsxTemplate(
      companyTemplateHeaders,
      rows: [
        [
          'Alpha Cooling',
          'hyderabad',
          'dup-company@alpha.com',
          '36ABCDE1234F1Z5',
          'Road 1',
          'https://cdn.example.com/alpha.png',
          'Regular',
          '',
          '',
          '',
          'Ravi',
          '9876543210',
          'ravi@alpha.com',
          'Pass@123',
        ],
        [
          'Beta Cooling',
          'Hyderabad',
          'beta@co.com',
          '36ABCDE1234F1Z6',
          'Road 2',
          '',
          'Regular',
          '',
          '',
          '',
          'Sita',
          '9988776655',
          'sita@beta.com',
          'Pass@123',
        ],
      ],
    );

    final blockedRepo = _RecordingAmcRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          amcRepositoryProvider.overrideWithValue(blockedRepo),
          activeBranchesProvider.overrideWith(
            (ref) async => const [Branch(id: 1, name: 'Hyderabad', isActive: true)],
          ),
          companiesProvider.overrideWith(
            (ref) async => const [
              Company(
                id: 10,
                name: 'Existing Co',
                email: 'dup-company@alpha.com',
                gstNumber: '36ABCDE1234F1Z5',
                managerPhone: '9988776655',
              ),
            ],
          ),
          usersListProvider.overrideWith((ref) async => const <User>[]),
        ],
        child: MaterialApp(
          home: UploadAmcScreen(
            pickFileOverride: () async => (
              name: 'companies.xlsx',
              path: null,
              bytes: dupBytes,
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Drop your File here'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();

    expect(blockedRepo.uploadCalls, 0);
    expect(
      find.textContaining('Duplicate Company Email (dup-company@alpha.com)'),
      findsWidgets,
    );
    expect(
      find.textContaining('Duplicate GST Number (36ABCDE1234F1Z5)'),
      findsWidgets,
    );
    expect(
      find.textContaining('Duplicate Mobile Number (9988776655)'),
      findsWidgets,
    );
  });

  testWidgets(
      'UploadAmcScreen mobile file path flow blocks existing duplicate Mail and GST Number before upload',
      (tester) async {
    final sheetBytes = buildXlsxTemplate(
      companyTemplateHeaders,
      rows: [
        [
          'Alpha Cooling',
          'hyderabad',
          'dup-company@alpha.com',
          '36ABCDE1234F1Z5',
          'Road 1',
          'https://cdn.example.com/alpha.png',
          'Regular',
          '',
          '',
          '',
          'Ravi',
          '9876543210',
          'ravi@alpha.com',
          'Pass@123',
        ],
        [
          'Beta Cooling',
          'Hyderabad',
          'beta@co.com',
          '36ABCDE1234F1Z6',
          'Road 2',
          '',
          'Regular',
          '',
          '',
          '',
          'Sita',
          '9988776655',
          'sita@beta.com',
          'Pass@123',
        ],
      ],
    );

    final tempDir = Directory.systemTemp.createTempSync('upload_amc_test_');
    addTearDown(() => tempDir.deleteSync(recursive: true));
    final tempFile = File('${tempDir.path}/mobile_companies.xlsx')
      ..writeAsBytesSync(sheetBytes);

    final blockedRepo = _RecordingAmcRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          amcRepositoryProvider.overrideWithValue(blockedRepo),
          activeBranchesProvider.overrideWith(
            (ref) async => const [Branch(id: 1, name: 'Hyderabad', isActive: true)],
          ),
          companiesProvider.overrideWith(
            (ref) async => const [
              Company(
                id: 10,
                name: 'Existing Co',
                email: 'dup-company@alpha.com',
                gstNumber: '36ABCDE1234F1Z5',
                managerPhone: '9988776655',
              ),
            ],
          ),
          usersListProvider.overrideWith((ref) async => const <User>[]),
        ],
        child: MaterialApp(
          home: UploadAmcScreen(
            pickFileOverride: () async => (
              name: 'mobile_companies.xlsx',
              path: tempFile.path,
              bytes: null,
            ),
            readPathBytesOverride: (path) async => File(path).readAsBytesSync(),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Drop your File here'));
    await tester.pumpAndSettle();
    expect(find.text('mobile_companies.xlsx'), findsOneWidget);

    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();

    expect(blockedRepo.uploadCalls, 0);
    expect(
      find.textContaining('Duplicate Company Email (dup-company@alpha.com)'),
      findsWidgets,
    );
    expect(
      find.textContaining('Duplicate GST Number (36ABCDE1234F1Z5)'),
      findsWidgets,
    );
    expect(
      find.textContaining('Duplicate Mobile Number (9988776655)'),
      findsWidgets,
    );
  });
}
