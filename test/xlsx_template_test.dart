import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:evergreen/features/upload/data/xlsx_template.dart';

void main() {
  final samples = {
    'equipment': (equipmentTemplateHeaders, equipmentSampleRows),
    'company': (companyTemplateHeaders, companySampleRows),
    'service_engineer': (technicianTemplateHeaders, technicianSampleRows),
  };

  test('template is a zip with the workbook parts', () {
    final bytes = buildXlsxTemplate(equipmentTemplateHeaders);
    expect(bytes.sublist(0, 4), [0x50, 0x4B, 0x03, 0x04]);
    final text = String.fromCharCodes(bytes);
    expect(text, contains('xl/worksheets/sheet1.xml'));
    expect(text, contains('>EG Serial Number</t>'));
    expect(text, isNot(contains('<row r="2">')));
  });

  test('data rows follow the header row and skip blank cells', () {
    final text = String.fromCharCodes(
      buildXlsxTemplate(
        ['A', 'B', 'C'],
        rows: [
          ['x & y', '', 'z'],
        ],
      ),
    );
    expect(text, contains('<c r="A1" t="inlineStr" s="1">'));
    expect(
      text,
      contains(
        '<c r="A2" t="inlineStr"><is><t xml:space="preserve">x &amp; y</t>',
      ),
    );
    expect(text, isNot(contains('r="B2"')));
    expect(text, contains('<c r="C2" t="inlineStr">'));
  });

  test('every sample row matches its header count', () {
    for (final entry in samples.entries) {
      final (headers, rows) = entry.value;
      expect(rows, isNotEmpty, reason: entry.key);
      for (final row in rows) {
        expect(row.length, headers.length, reason: entry.key);
      }
    }
  });

  test('company sample carries the service type columns', () {
    for (final h in ['Service Type', 'AMC Category', 'Start Date', 'End Date']) {
      expect(companyTemplateHeaders, contains(h));
    }
    final type = companyTemplateHeaders.indexOf('Service Type');
    expect(companySampleRows.map((r) => r[type]), ['amc', 'non_amc']);
  });

  test('company sample matches Create Company UI field names and includes Image URL without Admin Location',
      () {
    expect(companyTemplateHeaders, [
      'Company Name',
      'Branch Name',
      'Company Email',
      'GST Number',
      'Company Address',
      'Image URL',
      'Service Type',
      'AMC Category',
      'Start Date',
      'End Date',
      'Manager Name',
      'Mobile Number',
      'Manager Email',
      'Password',
    ]);
    expect(companyTemplateHeaders, isNot(contains('Admin Location')));
    expect(companyUploadHeaderAliases.containsKey('admin_location'), isFalse);

    final gstIndex = companyTemplateHeaders.indexOf('GST Number');
    final gstPattern =
        RegExp(r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$');
    for (final row in companySampleRows) {
      expect(row[gstIndex], matches(gstPattern));
    }
    final text = String.fromCharCodes(
      buildXlsxTemplate(companyTemplateHeaders, rows: companySampleRows),
    );
    expect(text, contains('>GST Number</t>'));
    expect(text, contains('>Image URL</t>'));
    expect(text, contains('>36AAACC1234F1Z5</t>'));
  });

  test(
      'normalizeCompanyUploadWorkbook maps Image URL to image_url and strips Admin Location column',
      () {
    final built = buildXlsxTemplate(
      [
        ...companyTemplateHeaders,
        'Admin Location',
      ],
      rows: [
        [
          'Acme Cooling',
          'Main',
          'acme@co.com',
          '36AAACC1234F1Z5',
          'Road 1, Hyd',
          'https://cdn.example.com/acme.png',
          'Non-AMC',
          'C-AMC',
          '2026-01-01',
          '2027-01-01',
          'Sita',
          '9876543210',
          'sita@co.com',
          'Pass@123',
          'Hyderabad',
        ],
      ],
    );
    final normalized = normalizeCompanyUploadWorkbook(built);
    final archive = ZipDecoder().decodeBytes(normalized);
    final sheetXml = utf8.decode(
      archive.findFile('xl/worksheets/sheet1.xml')!.readBytes()!,
    );
    for (final expected in [
      '>company_name</t>',
      '>branch_name</t>',
      '>company_email</t>',
      '>gst_number</t>',
      '>company_location</t>',
      '>image_url</t>',
      '>https://cdn.example.com/acme.png</t>',
      '>service_type</t>',
      '>amc_type</t>',
      '>start_date</t>',
      '>end_date</t>',
      '>admin_name</t>',
      '>admin_phone</t>',
      '>admin_email</t>',
      '>admin_password</t>',
      '>non_amc</t>',
      '>c_amc</t>',
    ]) {
      expect(sheetXml, contains(expected));
    }
    expect(sheetXml, isNot(contains('Admin Location')));
    expect(sheetXml, isNot(contains('admin_location')));
    expect(sheetXml, isNot(contains('>Hyderabad</t>')));
  });

  test(
      'normalizeCompanyUploadWorkbook also handles Excel sharedStrings headers',
      () {
    const sharedStringsXml = '<?xml version="1.0" encoding="UTF-8"?>'
        '<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="4" uniqueCount="4">'
        '<si><t>Company Name</t></si>'
        '<si><t>Company Address</t></si>'
        '<si><t>Mobile Number</t></si>'
        '<si><t>AMC Category</t></si>'
        '</sst>';
    const sheetXml = '<?xml version="1.0" encoding="UTF-8"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<sheetData>'
        '<row r="1">'
        '<c r="A1" t="s"><v>0</v></c>'
        '<c r="B1" t="s"><v>1</v></c>'
        '<c r="C1" t="s"><v>2</v></c>'
        '<c r="D1" t="s"><v>3</v></c>'
        '</row>'
        '<row r="2">'
        '<c r="A2" t="inlineStr"><is><t>Co</t></is></c>'
        '<c r="B2" t="inlineStr"><is><t>Addr</t></is></c>'
        '<c r="C2" t="inlineStr"><is><t>9876543210</t></is></c>'
        '<c r="D2" t="inlineStr"><is><t>NC-AMC</t></is></c>'
        '</row>'
        '</sheetData></worksheet>';
    final src = Archive()
      ..addFile(ArchiveFile.string('xl/sharedStrings.xml', sharedStringsXml))
      ..addFile(ArchiveFile.string('xl/worksheets/sheet1.xml', sheetXml));
    final inputBytes = ZipEncoder().encode(src);
    final out = normalizeCompanyUploadWorkbook(Uint8List.fromList(inputBytes));
    final outArchive = ZipDecoder().decodeBytes(out);
    final outXml = utf8.decode(
      outArchive.findFile('xl/worksheets/sheet1.xml')!.readBytes()!,
    );
    expect(outXml, contains('>company_name</t>'));
    expect(outXml, contains('>company_location</t>'));
    expect(outXml, contains('>admin_phone</t>'));
    expect(outXml, contains('>amc_type</t>'));
    expect(outXml, contains('>nc_amc</t>'));
  });

  test(
      'normalizeCompanyUploadWorkbook normalizes branch_name casing and findInvalidBranchesInCompanyWorkbook flags unknown branches',
      () {
    final built = buildXlsxTemplate(
      companyTemplateHeaders,
      rows: [
        [
          'Acme Cooling',
          'hyderabad',
          'acme@co.com',
          '36ABCDE1234F1Z5',
          'Road 1',
          '',
          'AMC',
          'C-AMC',
          '2026-01-01',
          '2027-01-01',
          'Ravi',
          '9876543210',
          'ravi@acme.com',
          'Pass@123',
        ],
        [
          'Beta Cold',
          'UnknownCity',
          'beta@co.com',
          '36ABCDE1234F1Z6',
          'Road 2',
          '',
          'Regular',
          '',
          '',
          '',
          '',
          '',
          '',
          '',
        ],
      ],
    );

    const active = ['Hyderabad', 'Bangalore', 'Chennai'];
    expect(
      findInvalidBranchesInCompanyWorkbook(built, active),
      ['UnknownCity'],
    );

    final normalized = normalizeCompanyUploadWorkbook(
      built,
      activeBranches: active,
    );
    final archive = ZipDecoder().decodeBytes(normalized);
    final sheetXml = utf8.decode(
      archive.findFile('xl/worksheets/sheet1.xml')!.readBytes()!,
    );
    expect(sheetXml, contains('>Hyderabad</t>'));
    expect(sheetXml, isNot(contains('>hyderabad</t>')));
  });

  test('service engineer designations and excluded Location column', () {
    expect(technicianTemplateHeaders, [
      'Name',
      'Phone',
      'Email',
      'Password',
      'Designation',
    ]);
    expect(technicianTemplateHeaders, isNot(contains('Location')));
    final i = technicianTemplateHeaders.indexOf('Designation');
    expect(technicianSampleRows.map((r) => r[i]), [
      'Senior Service Engineer',
      'Service Engineer',
    ]);
  });

  test(
      'normalizeTechnicianUploadWorkbook maps headers/designations and strips Location column',
      () {
    final built = buildXlsxTemplate(
      ['Name', 'Mobile Number', 'Email', 'Password', 'Role', 'Location'],
      rows: [
        [
          'Ravi Teja',
          '9876543210',
          'ravi@co.com',
          'Pass@123',
          'Jr. Service Engineer',
          'Hyderabad',
        ],
      ],
    );
    final normalized = normalizeTechnicianUploadWorkbook(built);
    final archive = ZipDecoder().decodeBytes(normalized);
    final sheetXml = utf8.decode(
      archive.findFile('xl/worksheets/sheet1.xml')!.readBytes()!,
    );
    expect(sheetXml, contains('>name</t>'));
    expect(sheetXml, contains('>phone</t>'));
    expect(sheetXml, contains('>email</t>'));
    expect(sheetXml, contains('>password</t>'));
    expect(sheetXml, contains('>designation</t>'));
    expect(sheetXml, contains('>Senior Service Engineer</t>'));
    expect(sheetXml, isNot(contains('Location')));
    expect(sheetXml, isNot(contains('>Hyderabad</t>')));
  });

  test('equipment sample frequencies use PM Frequency header and valid keys', () {
    const allowed = {
      'daily', 'weekly', 'biweekly', 'monthly', 'bi_monthly', //
      'tri_monthly', 'quarterly', 'semi_annual', 'annual',
    };
    expect(equipmentTemplateHeaders, isNot(contains('TM Frequency')));
    final i = equipmentTemplateHeaders.indexOf('PM Frequency');
    expect(i, isNonNegative);
    for (final row in equipmentSampleRows) {
      expect(allowed, contains(row[i]));
    }
  });

  test('equipment sample has a Service Type column', () {
    final i = equipmentTemplateHeaders.indexOf('Service Type');
    expect(i, isNonNegative);
    expect(equipmentSampleRows.map((r) => r[i]), ['HVAC', '']);
  });

  test(
      'equipment sample excludes Specifications and includes Floor and Image URL',
      () {
    expect(equipmentTemplateHeaders, isNot(contains('Specifications')));
    final locIndex = equipmentTemplateHeaders.indexOf('Location');
    final floorIndex = equipmentTemplateHeaders.indexOf('Floor');
    final imageIndex = equipmentTemplateHeaders.indexOf('Image URL');
    expect(locIndex, isNonNegative);
    expect(floorIndex, locIndex + 1);
    expect(imageIndex, isNonNegative);
    expect(equipmentSampleRows.map((r) => r[floorIndex]), [
      'Ground Floor',
      'Top Floor',
    ]);
  });

  test(
      'normalizeEquipmentUploadWorkbook maps PM Frequency, Floor and Image URLs and strips Specifications column',
      () {
    final built = buildXlsxTemplate(
      [
        'Name',
        'Specifications',
        'Location',
        'Floor',
        'PM Frequency',
        'Image URLs',
      ],
      rows: [
        [
          'Split AC',
          'Legacy Spec',
          'Lobby',
          'First Floor',
          '3 Months',
          'https://cdn.example.com/ac.png',
        ],
        [
          'Chiller',
          'Old Spec',
          'Terrace',
          'Top Floor',
          '6 Months',
          '',
        ],
        [
          'AHU',
          '',
          'Basement',
          'B1',
          'Yearly',
          '',
        ],
      ],
    );
    final normalized = normalizeEquipmentUploadWorkbook(built);
    final archive = ZipDecoder().decodeBytes(normalized);
    final sheetXml = utf8.decode(
      archive.findFile('xl/worksheets/sheet1.xml')!.readBytes()!,
    );
    expect(sheetXml, contains('>Name</t>'));
    expect(sheetXml, contains('>Location</t>'));
    expect(sheetXml, contains('>floor</t>'));
    expect(sheetXml, contains('>First Floor</t>'));
    expect(sheetXml, contains('>tm_frequency</t>'));
    expect(sheetXml, contains('>quarterly</t>'));
    expect(sheetXml, contains('>semi_annual</t>'));
    expect(sheetXml, contains('>annual</t>'));
    expect(sheetXml, contains('>image_url</t>'));
    expect(sheetXml, contains('>https://cdn.example.com/ac.png</t>'));
    expect(sheetXml, isNot(contains('Specifications')));
    expect(sheetXml, isNot(contains('Legacy Spec')));
  });

  test(
      'normalizeCompanyUploadWorkbook mirrors Image URL to companion logo, resolves hyperlinks/formulas, and is idempotent',
      () {
    const relsXml = '<?xml version="1.0" encoding="UTF-8"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink" Target="https://cdn.example.com/linked.png" TargetMode="External"/>'
        '</Relationships>';
    const sheetXml = '<?xml version="1.0" encoding="UTF-8"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<dimension ref="A1:D3"/>'
        '<sheetData>'
        '<row r="1">'
        '<c r="A1" t="inlineStr"><is><t>Company Name</t></is></c>'
        '<c r="B1" t="inlineStr"><is><t>Branch Name</t></is></c>'
        '<c r="C1" t="inlineStr"><is><t>Image URL</t></is></c>'
        '<c r="D1" t="inlineStr"><is><t>Mobile Number</t></is></c>'
        '</row>'
        '<row r="2">'
        '<c r="A2" t="inlineStr"><is><t>Acme</t></is></c>'
        '<c r="B2" t="inlineStr"><is><t>Hyderabad</t></is></c>'
        '<c r="C2" t="str"><f>HYPERLINK("https://cdn.example.com/formula.png", "View Logo")</f><v>View Logo</v></c>'
        '<c r="D2" t="inlineStr"><is><t>9876543210</t></is></c>'
        '</row>'
        '<row r="3">'
        '<c r="A3" t="inlineStr"><is><t>Beta</t></is></c>'
        '<c r="B3" t="inlineStr"><is><t>Chennai</t></is></c>'
        '<c r="C3" t="inlineStr"><is><t>Click Logo</t></is></c>'
        '<c r="D3" t="inlineStr"><is><t>9123456789</t></is></c>'
        '</row>'
        '</sheetData>'
        '<hyperlinks><hyperlink ref="C3" r:id="rId1"/></hyperlinks>'
        '</worksheet>';
    final src = Archive()
      ..addFile(ArchiveFile.string('xl/worksheets/sheet1.xml', sheetXml))
      ..addFile(
        ArchiveFile.string('xl/worksheets/_rels/sheet1.xml.rels', relsXml),
      );
    final inputBytes = Uint8List.fromList(ZipEncoder().encode(src));

    final firstPass = normalizeCompanyUploadWorkbook(inputBytes);
    final secondPass = normalizeCompanyUploadWorkbook(firstPass);

    final outArchive = ZipDecoder().decodeBytes(secondPass);
    final outXml = utf8.decode(
      outArchive.findFile('xl/worksheets/sheet1.xml')!.readBytes()!,
    );
    expect(outXml, contains('ref="A1:E3"'));
    expect(outXml, contains('<c r="C1" t="inlineStr"><is><t xml:space="preserve">image_url</t></is></c>'));
    expect(outXml, contains('<c r="E1" t="inlineStr"><is><t xml:space="preserve">logo</t></is></c>'));
    expect(outXml, contains('<c r="C2" t="inlineStr"><is><t xml:space="preserve">https://cdn.example.com/formula.png</t></is></c>'));
    expect(outXml, contains('<c r="E2" t="inlineStr"><is><t xml:space="preserve">https://cdn.example.com/formula.png</t></is></c>'));
    expect(outXml, contains('<c r="C3" t="inlineStr"><is><t xml:space="preserve">https://cdn.example.com/linked.png</t></is></c>'));
    expect(outXml, contains('<c r="E3" t="inlineStr"><is><t xml:space="preserve">https://cdn.example.com/linked.png</t></is></c>'));
    expect(outXml, isNot(contains('<f>')));
    expect(outXml, isNot(contains('>F1<')));
  });

  test(
      'findDuplicateCompanyIssuesInWorkbook & enrichCompanyUploadOutcome identify Company Email, Manager Email, and Mobile Number duplicates',
      () {
    final built = buildXlsxTemplate(
      companyTemplateHeaders,
      rows: [
        [
          'Acme Cooling',
          'Hyderabad',
          'dup-company@acme.com',
          '36ABCDE1234F1Z5',
          'Road 1',
          'https://cdn.example.com/acme.png',
          'AMC',
          'C-AMC',
          '2026-01-01',
          '2027-01-01',
          'Ravi',
          '9876543210',
          'fresh-mgr@acme.com',
          'Pass@123',
        ],
        [
          'Beta Cold',
          'Bangalore',
          'beta@co.com',
          '36ABCDE1234F1Z6',
          'Road 2',
          '',
          'Regular',
          '',
          '',
          '',
          'Anita',
          '9123456789',
          'dup-mgr@co.com',
          'Pass@123',
        ],
        [
          'Gamma Chill',
          'Chennai',
          'same@gamma.com',
          '36ABCDE1234F1Z7',
          'Road 3',
          '',
          'Regular',
          '',
          '',
          '',
          'Sita',
          '9876543210',
          'same@gamma.com',
          'Pass@123',
        ],
      ],
    );

    final issues = findDuplicateCompanyIssuesInWorkbook(
      built,
      existingEmails: {'dup-company@acme.com', 'dup-mgr@co.com'},
      existingMobiles: {'9123456789'},
      existingGsts: {'36ABCDE1234F1Z5'},
    );
    expect(issues.length, 3);
    expect(
      issues[0],
      allOf(
        contains('Row 2 (Acme Cooling)'),
        contains('Duplicate Company Email (dup-company@acme.com)'),
        contains('Duplicate GST Number (36ABCDE1234F1Z5)'),
      ),
    );
    expect(
      issues[1],
      allOf(
        contains('Row 3 (Beta Cold)'),
        contains('Duplicate Company Manager Email (dup-mgr@co.com)'),
        contains('Duplicate Mobile Number (9123456789)'),
      ),
    );
    expect(
      issues[2],
      allOf(
        contains('Row 4 (Gamma Chill)'),
        contains('Company Email and Company Manager Email are both the same (same@gamma.com)'),
        contains('Duplicate Mobile Number (9876543210)'),
      ),
    );

    final enriched = enrichCompanyUploadOutcome(
      message: 'Upload complete',
      added: 0,
      skipped: 2,
      errors: ['Duplicate skipped: Row 2 (Acme Cooling)', 'Duplicate skipped: Beta Cold'],
      xlsxBytes: built,
      existingEmails: {'dup-company@acme.com', 'dup-mgr@co.com'},
      existingMobiles: {'9123456789'},
    );
    expect(enriched.errors.first, contains('Duplicate Company Email (dup-company@acme.com)'));
    expect(
      enriched.errors[1],
      allOf(
        contains('Duplicate Company Manager Email (dup-mgr@co.com)'),
        contains('Duplicate Mobile Number (9123456789)'),
      ),
    );
  });

  // XLSX_TEMPLATE_OUT=<dir> writes the samples for checking with ExcelJS.
  test('writes samples when asked', () {
    final out = Platform.environment['XLSX_TEMPLATE_OUT'];
    if (out == null) return;
    for (final entry in samples.entries) {
      final (headers, rows) = entry.value;
      File('$out/${entry.key}_upload_sample.xlsx')
          .writeAsBytesSync(buildXlsxTemplate(headers, rows: rows));
    }
  });
}
