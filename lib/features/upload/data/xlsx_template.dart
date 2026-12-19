import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';

// The backend bulk uploads read the first row of every sheet as headers,
// matched case-insensitively with spaces as underscores, so each sample keeps
// a single sheet. Every cell is written as text; dates are YYYY-MM-DD.

/// `uploadEquipmentData` headers. Name is required; Make, Model, Serial Number,
/// Location, Floor, Description, Manufacturer Date, and Image URL may be blank.
/// A blank EG Serial Number is generated. PM Frequency is one of daily, weekly,
/// biweekly, monthly, bi_monthly, tri_monthly, quarterly, semi_annual,
/// annual (or Add Equipment labels such as 3 Months, 6 Months, Yearly).
/// Service Type is the name of an active service type (any case) or blank.
const equipmentTemplateHeaders = [
  'Name',
  'Make',
  'Model',
  'EG Serial Number',
  'Serial Number',
  'Location',
  'Floor',
  'Description',
  'PM Frequency',
  'Service Type',
  'Manufacturer Date',
  'Image URL',
];

const equipmentSampleRows = [
  [
    'Split AC',
    'Daikin',
    'FTKF50',
    '',
    '',
    'Billing Area',
    'Ground Floor',
    'Main billing counter AC',
    'quarterly',
    'HVAC',
    '2025-06-15',
    '',
  ],
  [
    'Chiller',
    'Carrier',
    '30XA-252',
    'EG-SAMPLE-0002',
    '',
    'Terrace',
    'Top Floor',
    'Central cooling plant',
    'monthly',
    '',
    '2024-11-01',
    '',
  ],
];

/// `uploadCompanyData` headers matching the Create Company UI fields.
/// Company Name, Branch Name, GST Number, Company Address, and optional
/// Image URL are company details; Manager Name/Mobile Number/Manager
/// Email/Password are optional (if supplied, Name, Mobile Number and Email
/// are needed).
/// service_type: amc, non_amc or regular; amc_type / AMC Category: c_amc or
/// nc_amc; dates are YYYY-MM-DD.
const companyTemplateHeaders = [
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
];

const companySampleRows = [
  [
    'Croma',
    'Madhapur',
    'madhapur@croma.example.com',
    '36AAACC1234F1Z5',
    'Plot 12, Hitech City Road, Madhapur, Hyderabad',
    '',
    'amc',
    'c_amc',
    '2026-11-01',
    '2027-10-31',
    'Ravi Kumar',
    '9876543210',
    'ravi.kumar@example.com',
    'Ravi@123',
  ],
  [
    'DMart',
    'Kukatpally',
    'kukatpally@dmart.example.com',
    '36AAACD5678G1Z2',
    'KPHB Colony, Kukatpally, Hyderabad',
    '',
    'non_amc',
    '',
    '',
    '',
    'Anita Sharma',
    '9123456780',
    'anita.sharma@example.com',
    'Anita@123',
  ],
];

/// `uploadTechnicianData` headers (service engineers). Password is optional;
/// blank password uses a temporary default. Designation can be Senior Service
/// Engineer, Service Engineer, or Cold Room Service Engineer.
const technicianTemplateHeaders = [
  'Name',
  'Phone',
  'Email',
  'Password',
  'Designation',
];

/// Supported designations include Senior Service Engineer, Service Engineer,
/// and Cold Room Service Engineer.
const technicianSampleRows = [
  [
    'Suresh Reddy',
    '9988776655',
    'suresh.reddy@example.com',
    'Suresh@123',
    'Senior Service Engineer',
  ],
  [
    'Kiran Rao',
    '9876501234',
    'kiran.rao@example.com',
    'Kiran@123',
    'Service Engineer',
  ],
];

/// Builds an .xlsx workbook with one sheet: a bold [headers] row followed by
/// [rows] (text cells; empty strings leave the cell blank).
Uint8List buildXlsxTemplate(
  List<String> headers, {
  List<List<String>> rows = const [],
  String sheetName = 'Sheet1',
}) {
  String esc(String v) => const HtmlEscape(HtmlEscapeMode.element).convert(v);
  String col(int i) {
    var n = i + 1;
    var s = '';
    while (n > 0) {
      final r = (n - 1) % 26;
      s = String.fromCharCode(65 + r) + s;
      n = (n - 1) ~/ 26;
    }
    return s;
  }

  String row(int r, List<String> values, {bool bold = false}) {
    final cells = [
      for (var i = 0; i < values.length; i++)
        if (values[i].isNotEmpty)
          '<c r="${col(i)}$r" t="inlineStr"${bold ? ' s="1"' : ''}>'
              '<is><t xml:space="preserve">${esc(values[i])}</t></is></c>',
    ].join();
    return '<row r="$r">$cells</row>';
  }

  final sheetRows = [
    row(1, headers, bold: true),
    for (var r = 0; r < rows.length; r++) row(r + 2, rows[r]),
  ].join();
  final widths = [
    for (var i = 0; i < headers.length; i++)
      '<col min="${i + 1}" max="${i + 1}" width="24" customWidth="1"/>',
  ].join();

  const xmlHead = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
  final files = <String, String>{
    '[Content_Types].xml': '$xmlHead'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        '</Types>',
    '_rels/.rels': '$xmlHead'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>',
    'xl/workbook.xml': '$xmlHead'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="${esc(sheetName)}" sheetId="1" r:id="rId1"/></sheets>'
        '</workbook>',
    'xl/_rels/workbook.xml.rels': '$xmlHead'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
        '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
        '</Relationships>',
    'xl/styles.xml': '$xmlHead'
        '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font>'
        '<font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
        '<fills count="2"><fill><patternFill patternType="none"/></fill>'
        '<fill><patternFill patternType="gray125"/></fill></fills>'
        '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '<cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
        '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs>'
        '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
        '</styleSheet>',
    'xl/worksheets/sheet1.xml': '$xmlHead'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<cols>$widths</cols>'
        '<sheetData>$sheetRows</sheetData>'
        '</worksheet>',
  };
  return _storedZip({
    for (final e in files.entries) e.key: utf8.encode(e.value),
  });
}

/// Maps website/mobile Create Company Excel headers (lowercased, punctuation &
/// spaces normalized to underscores) to backend `uploadCompanyData` keys.
const Map<String, String> companyUploadHeaderAliases = {
  'company_name': 'company_name',
  'branch_name': 'branch_name',
  'enter_branch_name': 'branch_name',
  'company_email': 'company_email',
  'gst_number': 'gst_number',
  'gst': 'gst_number',
  'gstin': 'gst_number',
  'gstin_number': 'gst_number',
  'company_address': 'company_location',
  'company_location': 'company_location',
  'address': 'company_location',
  'image_url': 'image_url',
  'image': 'image_url',
  'company_image': 'image_url',
  'company_image_url': 'image_url',
  'imageurl': 'image_url',
  'logo': 'image_url',
  'logo_url': 'image_url',
  'logourl': 'image_url',
  'company_logo': 'image_url',
  'company_logo_url': 'image_url',
  'photo': 'image_url',
  'service_type': 'service_type',
  'amc_category': 'amc_type',
  'amc_type': 'amc_type',
  'start_date': 'start_date',
  'end_date': 'end_date',
  'manager_name': 'admin_name',
  'company_manager_name': 'admin_name',
  'admin_name': 'admin_name',
  'name': 'admin_name',
  'mobile_number': 'admin_phone',
  'manager_mobile': 'admin_phone',
  'manager_mobile_number': 'admin_phone',
  'phone': 'admin_phone',
  'admin_phone': 'admin_phone',
  'manager_email': 'admin_email',
  'company_manager_email': 'admin_email',
  'email': 'admin_email',
  'admin_email': 'admin_email',
  'password': 'admin_password',
  'manager_password': 'admin_password',
  'admin_password': 'admin_password',
};

String _unescapeXml(String raw) => raw
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

String _escapeXml(String raw) =>
    const HtmlEscape(HtmlEscapeMode.element).convert(raw);

List<String> _parseSharedStrings(String xml) {
  final siRe = RegExp(r'<si\b[^>]*>(.*?)</si>', dotAll: true);
  final tRe = RegExp(r'<t\b[^>]*>(.*?)</t>', dotAll: true);
  return [
    for (final si in siRe.allMatches(xml))
      [
        for (final t in tRe.allMatches(si.group(1) ?? ''))
          _unescapeXml(t.group(1) ?? ''),
      ].join(),
  ];
}

String? _extractHyperlinkFormulaUrl(String inner) {
  final fMatch = RegExp(r'<f\b[^>]*>(.*?)</f>', dotAll: true).firstMatch(inner);
  if (fMatch == null) return null;
  final formula = _unescapeXml(fMatch.group(1) ?? '').trim();
  final m = RegExp(
    r'''^=?HYPERLINK\(\s*["']([^"']+)["']''',
    caseSensitive: false,
  ).firstMatch(formula);
  final url = m?.group(1)?.trim();
  return (url == null || url.isEmpty) ? null : url;
}

bool _looksLikeMediaPathOrUrl(String value) {
  final lower = value.trim().toLowerCase();
  return lower.startsWith('http://') ||
      lower.startsWith('https://') ||
      lower.startsWith('uploads/');
}

int _colNameToIndex(String col) {
  var result = 0;
  for (final code in col.toUpperCase().codeUnits) {
    if (code < 65 || code > 90) continue;
    result = result * 26 + (code - 64);
  }
  return result;
}

String _indexToColName(int index) {
  var n = index;
  var s = '';
  while (n > 0) {
    final r = (n - 1) % 26;
    s = String.fromCharCode(65 + r) + s;
    n = (n - 1) ~/ 26;
  }
  return s;
}

Map<String, String> _readWorksheetHyperlinks(
  Archive archive,
  String sheetPath,
  String sheetXml,
) {
  final result = <String, String>{};
  final fileName = sheetPath.split('/').last;
  final relPath = 'xl/worksheets/_rels/$fileName.rels';
  final rIdToTarget = <String, String>{};
  for (final f in archive) {
    if (f.isFile && f.name == relPath) {
      final raw = f.readBytes();
      if (raw != null) {
        final relXml = utf8.decode(raw);
        final relRe = RegExp(r'<Relationship\b([^>]+)/?>', dotAll: true);
        final idRe = RegExp(r'''\bId="([^"]+)"''');
        final targetRe = RegExp(r'''\bTarget="([^"]+)"''');
        for (final m in relRe.allMatches(relXml)) {
          final attrs = m.group(1) ?? '';
          final id = idRe.firstMatch(attrs)?.group(1);
          final target = targetRe.firstMatch(attrs)?.group(1);
          if (id != null && target != null && target.trim().isNotEmpty) {
            rIdToTarget[id] = _unescapeXml(target).trim();
          }
        }
      }
      break;
    }
  }
  if (rIdToTarget.isEmpty) return result;
  final linkRe = RegExp(r'<hyperlink\b([^>]+)/?>', dotAll: true);
  final refRe = RegExp(r'''\bref="([^"]+)"''');
  final rIdRe = RegExp(r'''\br:id="([^"]+)"''');
  for (final m in linkRe.allMatches(sheetXml)) {
    final attrs = m.group(1) ?? '';
    final ref = refRe.firstMatch(attrs)?.group(1);
    final rId = rIdRe.firstMatch(attrs)?.group(1);
    if (ref != null && rId != null && rIdToTarget.containsKey(rId)) {
      result[ref] = rIdToTarget[rId]!;
    }
  }
  return result;
}

String? _readCellText(
  String attrs,
  String inner,
  List<String> sharedStrings, {
  String? cellRef,
  Map<String, String> sheetHyperlinks = const {},
  bool resolveUrl = false,
}) {
  final typeMatch = RegExp(r'''\bt="([^"]+)"''').firstMatch(attrs);
  final type = typeMatch?.group(1);
  String? baseText;
  if (type == 'inlineStr') {
    final tRe = RegExp(r'<t\b[^>]*>(.*?)</t>', dotAll: true);
    final parts = [
      for (final m in tRe.allMatches(inner)) _unescapeXml(m.group(1) ?? ''),
    ];
    baseText = parts.join();
  } else {
    final vMatch = RegExp(r'<v\b[^>]*>(.*?)</v>', dotAll: true).firstMatch(inner);
    if (vMatch != null) {
      final rawVal = vMatch.group(1) ?? '';
      if (type == 's') {
        final idx = int.tryParse(rawVal.trim());
        if (idx != null && idx >= 0 && idx < sharedStrings.length) {
          baseText = sharedStrings[idx];
        }
      } else if (type == 'str' || type == null) {
        baseText = _unescapeXml(rawVal);
      }
    }
  }
  if (resolveUrl) {
    final trimmed = baseText?.trim() ?? '';
    if (_looksLikeMediaPathOrUrl(trimmed)) return trimmed;
    final formulaUrl = _extractHyperlinkFormulaUrl(inner);
    if (formulaUrl != null && formulaUrl.isNotEmpty) return formulaUrl;
    final linkTarget = cellRef == null ? null : sheetHyperlinks[cellRef];
    if (linkTarget != null && _looksLikeMediaPathOrUrl(linkTarget)) {
      return linkTarget.trim();
    }
    if (trimmed.isNotEmpty) return trimmed;
    return linkTarget?.trim();
  }
  if (baseText != null) return baseText;
  return _extractHyperlinkFormulaUrl(inner);
}

/// Maps website/mobile Service Engineer Excel headers (lowercased, punctuation
/// & spaces normalized to underscores) to backend `uploadTechnicianData` keys.
const Map<String, String> technicianUploadHeaderAliases = {
  'name': 'name',
  'full_name': 'name',
  'engineer_name': 'name',
  'technician_name': 'name',
  'phone': 'phone',
  'mobile': 'phone',
  'mobile_number': 'phone',
  'phone_number': 'phone',
  'contact_number': 'phone',
  'email': 'email',
  'email_address': 'email',
  'password': 'password',
  'designation': 'designation',
  'role': 'designation',
  'access_type': 'designation',
};

/// Normalizes an uploaded service engineer `.xlsx` workbook so header aliases
/// (e.g. `Mobile Number`, `Role`), designation labels (`Jr. Service Engineer`),
/// map to backend `uploadTechnicianData` values and any `Location` column is
/// removed.
Uint8List normalizeTechnicianUploadWorkbook(Uint8List xlsxBytes) {
  return _normalizeWorkbook(
    xlsxBytes,
    headerAliases: technicianUploadHeaderAliases,
    removedHeaderKeys: const {'location'},
    valueMapper: (mappedHeader, normalizedValue) {
      if (mappedHeader == 'designation') {
        return switch (normalizedValue) {
          'senior_service_engineer' ||
          'jr_service_engineer' ||
          'jr._service_engineer' ||
          'senior_technician' =>
            'Senior Service Engineer',
          'service_engineer' ||
          'junior_service_engineer' ||
          'junior_technician' ||
          'technician' =>
            'Service Engineer',
          'cold_room_service_engineer' ||
          'cold_room_technician' =>
            'Cold Room Service Engineer',
          _ => null,
        };
      }
      return null;
    },
  );
}

/// Maps website/mobile Equipment Excel headers (lowercased, punctuation &
/// spaces normalized to underscores) to backend `uploadEquipmentData` keys.
const Map<String, String> equipmentUploadHeaderAliases = {
  'floor': 'floor',
  'floor_name': 'floor',
  'floor_number': 'floor',
  'equipment_floor': 'floor',
  'image_url': 'image_url',
  'image_urls': 'image_url',
  'imageurl': 'image_url',
  'imageurls': 'image_url',
  'image': 'image_url',
  'images': 'image_url',
  'photo': 'image_url',
  'pm_frequency': 'tm_frequency',
  'tm_frequency': 'tm_frequency',
  'maintenance_frequency': 'tm_frequency',
  'frequency': 'tm_frequency',
};

/// Normalizes an uploaded company `.xlsx` workbook so headers matching the
/// Create Company UI (e.g. `Company Address`, `AMC Category`, `Manager Name`,
/// `Mobile Number`, `Manager Email`, `Password`, `Image URL`) and UI values
/// (`Non-AMC`, `C-AMC`, `NC-AMC`) are converted to the backend
/// `uploadCompanyData` keys, resolves Excel hyperlinks/formulas in `image_url`,
/// mirrors `image_url` to a companion `logo` column so both backend field names
/// work, and strips any legacy `admin_location` column. When [activeBranches]
/// is provided, matching `branch_name` cells are normalized to their canonical
/// active branch casing.
Uint8List normalizeCompanyUploadWorkbook(
  Uint8List xlsxBytes, {
  Iterable<String>? activeBranches,
}) {
  final canonicalBranches = <String, String>{
    for (final b in activeBranches ?? const <String>[])
      if (b.trim().isNotEmpty) b.trim().toLowerCase(): b.trim(),
  };
  return _normalizeWorkbook(
    xlsxBytes,
    headerAliases: companyUploadHeaderAliases,
    removedHeaderKeys: const {'admin_location'},
    companionHeaderDuplicates: const {'image_url': 'logo'},
    urlHeaders: const {'image_url', 'logo'},
    valueMapper: (mappedHeader, normalizedValue) {
      if (mappedHeader == 'branch_name' && canonicalBranches.isNotEmpty) {
        final rawKey = normalizedValue.replaceAll('_', ' ').trim();
        return canonicalBranches[rawKey] ?? canonicalBranches[normalizedValue];
      }
      if (mappedHeader == 'service_type') {
        return switch (normalizedValue) {
          'amc' => 'amc',
          'non_amc' => 'non_amc',
          'regular' => 'regular',
          _ => null,
        };
      }
      if (mappedHeader == 'amc_type') {
        return switch (normalizedValue) {
          'c_amc' => 'c_amc',
          'nc_amc' => 'nc_amc',
          _ => null,
        };
      }
      return null;
    },
  );
}

/// Normalizes a phone string to its comparable 10-digit Indian mobile number
/// (taking the trailing 10 digits when prefixes like `+91` or `0` are present).
String normalizeCompanyPhoneDigits(String raw) {
  final digits = raw.replaceAll(RegExp(r'\D'), '');
  if (digits.length > 10) {
    return digits.substring(digits.length - 10);
  }
  return digits;
}

/// Parsed company row from an uploaded company `.xlsx` workbook.
class CompanyUploadRow {
  final int rowNumber;
  final String companyName;
  final String branchName;
  final String companyEmail;
  final String gstNumber;
  final String managerEmail;
  final String mobileNumber;
  final String imageUrl;

  const CompanyUploadRow({
    required this.rowNumber,
    required this.companyName,
    required this.branchName,
    required this.companyEmail,
    this.gstNumber = '',
    required this.managerEmail,
    required this.mobileNumber,
    required this.imageUrl,
  });

  String get displayLabel => companyName.trim().isNotEmpty
      ? 'Row $rowNumber (${companyName.trim()})'
      : 'Row $rowNumber';
}

/// Reads row 2+ of an uploaded company `.xlsx` workbook into typed
/// [CompanyUploadRow] records for pre-upload validation and error enrichment.
List<CompanyUploadRow> extractCompanyUploadRows(Uint8List xlsxBytes) {
  if (xlsxBytes.isEmpty) return const [];
  try {
    final archive = ZipDecoder().decodeBytes(xlsxBytes);
    var sharedStrings = const <String>[];
    for (final f in archive) {
      if (f.isFile && f.name == 'xl/sharedStrings.xml') {
        final raw = f.readBytes();
        if (raw != null) {
          sharedStrings = _parseSharedStrings(utf8.decode(raw));
        }
        break;
      }
    }
    final rowRe = RegExp(
      r'<row\b[^>]*\br="(\d+)"[^>]*>(.*?)</row>',
      dotAll: true,
    );
    final cellRe = RegExp(
      r'<c\b([^>]*)>(.*?)</c>|<c\b([^/>]*)\s*/>',
      dotAll: true,
    );
    final refRe = RegExp(r'''\br="([A-Z]+)\d+"''');
    final fullRefRe = RegExp(r'''\br="([^"]+)"''');

    final rows = <CompanyUploadRow>[];
    for (final f in archive) {
      if (!f.isFile ||
          !f.name.startsWith('xl/worksheets/sheet') ||
          !f.name.endsWith('.xml')) {
        continue;
      }
      final rawBytes = f.readBytes();
      if (rawBytes == null) continue;
      final xml = utf8.decode(rawBytes);
      final sheetHyperlinks = _readWorksheetHyperlinks(archive, f.name, xml);
      final colToField = <String, String>{};

      for (final rowMatch in rowRe.allMatches(xml)) {
        final rowNum = int.tryParse(rowMatch.group(1) ?? '') ?? 0;
        final rowBody = rowMatch.group(2) ?? '';
        final values = <String, String>{};
        for (final cellMatch in cellRe.allMatches(rowBody)) {
          final attrs = cellMatch.group(1) ?? cellMatch.group(3) ?? '';
          final inner = cellMatch.group(2);
          if (inner == null) continue;
          final col = refRe.firstMatch(attrs)?.group(1);
          final fullRef = fullRefRe.firstMatch(attrs)?.group(1);
          if (col == null) continue;
          if (rowNum == 1) {
            final text = _readCellText(attrs, inner, sharedStrings);
            if (text == null) continue;
            final key = text
                .trim()
                .replaceAll('*', '')
                .trim()
                .toLowerCase()
                .replaceAll(RegExp(r'[\s\-_]+'), '_');
            final mapped = companyUploadHeaderAliases[key];
            if (mapped != null) {
              colToField[col] = mapped;
            }
          } else if (rowNum > 1 && colToField.containsKey(col)) {
            final field = colToField[col]!;
            final text = _readCellText(
              attrs,
              inner,
              sharedStrings,
              cellRef: fullRef,
              sheetHyperlinks: sheetHyperlinks,
              resolveUrl: field == 'image_url',
            );
            if (text != null && text.trim().isNotEmpty) {
              values[field] = text.trim();
            }
          }
        }
        if (rowNum > 1 && values.isNotEmpty) {
          rows.add(
            CompanyUploadRow(
              rowNumber: rowNum,
              companyName: values['company_name'] ?? '',
              branchName: values['branch_name'] ?? '',
              companyEmail: values['company_email'] ?? '',
              gstNumber: values['gst_number'] ?? '',
              managerEmail: values['admin_email'] ?? '',
              mobileNumber: values['admin_phone'] ?? '',
              imageUrl: values['image_url'] ?? '',
            ),
          );
        }
      }
    }
    return rows;
  } catch (_) {
    return const [];
  }
}

/// Detects duplicate Company Email, Company Manager Email, Mobile Number, and
/// GST Number entries (both against [existingEmails]/[existingMobiles]/
/// [existingGsts] and within the uploaded Excel sheet), returning per-row issue
/// descriptions keyed by row number.
Map<int, List<String>> findDuplicateCompanyFieldsByRow(
  List<CompanyUploadRow> rows, {
  Set<String> existingEmails = const {},
  Set<String> existingMobiles = const {},
  Set<String> existingGsts = const {},
}) {
  final normalizedExistingEmails = <String>{
    for (final e in existingEmails)
      if (e.trim().isNotEmpty) e.trim().toLowerCase(),
  };
  final normalizedExistingMobiles = <String>{
    for (final m in existingMobiles)
      if (normalizeCompanyPhoneDigits(m).length == 10)
        normalizeCompanyPhoneDigits(m),
  };
  final normalizedExistingGsts = <String>{
    for (final g in existingGsts)
      if (g.trim().isNotEmpty) g.trim().toUpperCase(),
  };

  final seenEmails = <String, ({int rowNumber, String label, String field})>{};
  final seenMobiles = <String, ({int rowNumber, String label})>{};
  final seenGsts = <String, ({int rowNumber, String label})>{};
  final issuesByRow = <int, List<String>>{};

  void addIssue(int rowNumber, String issue) {
    final list = issuesByRow.putIfAbsent(rowNumber, () => []);
    if (!list.contains(issue)) list.add(issue);
  }

  for (final row in rows) {
    final companyEmail = row.companyEmail.trim();
    final companyEmailLower = companyEmail.toLowerCase();
    final mgrEmail = row.managerEmail.trim();
    final mgrEmailLower = mgrEmail.toLowerCase();
    final phone = row.mobileNumber.trim();
    final normPhone = normalizeCompanyPhoneDigits(phone);
    final normGst = row.gstNumber.trim().toUpperCase();

    if (companyEmailLower.isNotEmpty &&
        mgrEmailLower.isNotEmpty &&
        companyEmailLower == mgrEmailLower) {
      addIssue(
        row.rowNumber,
        'Company Email and Company Manager Email are both the same ($companyEmail)',
      );
    }

    if (companyEmailLower.isNotEmpty) {
      if (normalizedExistingEmails.contains(companyEmailLower)) {
        addIssue(
          row.rowNumber,
          'Duplicate Company Email ($companyEmail) already exists',
        );
      } else {
        final prior = seenEmails[companyEmailLower];
        if (prior != null && prior.rowNumber != row.rowNumber) {
          addIssue(
            row.rowNumber,
            'Duplicate Company Email ($companyEmail) already used as ${prior.field} in ${prior.label}',
          );
        } else {
          seenEmails[companyEmailLower] = (
            rowNumber: row.rowNumber,
            label: row.displayLabel,
            field: 'Company Email',
          );
        }
      }
    }

    if (mgrEmailLower.isNotEmpty && mgrEmailLower != companyEmailLower) {
      if (normalizedExistingEmails.contains(mgrEmailLower)) {
        addIssue(
          row.rowNumber,
          'Duplicate Company Manager Email ($mgrEmail) already exists',
        );
      } else {
        final prior = seenEmails[mgrEmailLower];
        if (prior != null && prior.rowNumber != row.rowNumber) {
          addIssue(
            row.rowNumber,
            'Duplicate Company Manager Email ($mgrEmail) already used as ${prior.field} in ${prior.label}',
          );
        } else {
          seenEmails[mgrEmailLower] = (
            rowNumber: row.rowNumber,
            label: row.displayLabel,
            field: 'Company Manager Email',
          );
        }
      }
    }

    if (normPhone.length == 10) {
      if (normalizedExistingMobiles.contains(normPhone)) {
        addIssue(
          row.rowNumber,
          'Duplicate Mobile Number ($normPhone) already exists',
        );
      } else {
        final prior = seenMobiles[normPhone];
        if (prior != null && prior.rowNumber != row.rowNumber) {
          addIssue(
            row.rowNumber,
            'Duplicate Mobile Number ($normPhone) already used in ${prior.label}',
          );
        } else {
          seenMobiles[normPhone] = (
            rowNumber: row.rowNumber,
            label: row.displayLabel,
          );
        }
      }
    }

    if (normGst.isNotEmpty) {
      if (normalizedExistingGsts.contains(normGst)) {
        addIssue(
          row.rowNumber,
          'Duplicate GST Number ($normGst) already exists',
        );
      } else {
        final prior = seenGsts[normGst];
        if (prior != null && prior.rowNumber != row.rowNumber) {
          addIssue(
            row.rowNumber,
            'Duplicate GST Number ($normGst) already used in ${prior.label}',
          );
        } else {
          seenGsts[normGst] = (
            rowNumber: row.rowNumber,
            label: row.displayLabel,
          );
        }
      }
    }
  }
  return issuesByRow;
}

/// Returns human-readable `Duplicate skipped — Row N (Company): ...` lines
/// identifying whether each duplicate is Company Email, Company Manager Email,
/// Mobile Number, or GST Number.
List<String> findDuplicateCompanyIssuesInWorkbook(
  Uint8List xlsxBytes, {
  Set<String> existingEmails = const {},
  Set<String> existingMobiles = const {},
  Set<String> existingGsts = const {},
}) {
  final rows = extractCompanyUploadRows(xlsxBytes);
  final byRow = findDuplicateCompanyFieldsByRow(
    rows,
    existingEmails: existingEmails,
    existingMobiles: existingMobiles,
    existingGsts: existingGsts,
  );
  final out = <String>[];
  for (final row in rows) {
    final issues = byRow[row.rowNumber];
    if (issues == null || issues.isEmpty) continue;
    out.add('Duplicate skipped — ${row.displayLabel}: ${issues.join('; ')}');
  }
  return out;
}

bool _looksLikeDuplicateError(String msg) {
  final lower = msg.toLowerCase();
  return lower.contains('duplicate') ||
      lower.contains('already exists') ||
      lower.contains('already registered') ||
      lower.contains('already in use') ||
      lower.contains('skipped');
}

String _inferDuplicateDetailFromRow(String rawError, CompanyUploadRow row) {
  final lower = rawError.toLowerCase();
  final mentionsPhone = lower.contains('phone') ||
      lower.contains('mobile') ||
      lower.contains('contact') ||
      lower.contains('number');
  final mentionsCompanyEmail = lower.contains('company_email') ||
      lower.contains('company email');
  final mentionsManagerEmail = lower.contains('admin_email') ||
      lower.contains('manager_email') ||
      lower.contains('manager email') ||
      lower.contains('user email');
  final mentionsGst = lower.contains('gst');
  final mentionsEmail = lower.contains('email') || lower.contains('mail');

  final details = <String>[];
  final phone = normalizeCompanyPhoneDigits(row.mobileNumber);
  if (mentionsPhone && row.mobileNumber.trim().isNotEmpty) {
    details.add(
      'Duplicate Mobile Number (${phone.isNotEmpty ? phone : row.mobileNumber.trim()})',
    );
  }
  if (mentionsGst && row.gstNumber.trim().isNotEmpty) {
    details.add('Duplicate GST Number (${row.gstNumber.trim().toUpperCase()})');
  }
  if (mentionsCompanyEmail && row.companyEmail.trim().isNotEmpty) {
    details.add('Duplicate Company Email (${row.companyEmail.trim()})');
  }
  if (mentionsManagerEmail && row.managerEmail.trim().isNotEmpty) {
    details.add(
      'Duplicate Company Manager Email (${row.managerEmail.trim()})',
    );
  }
  if (mentionsEmail &&
      !mentionsCompanyEmail &&
      !mentionsManagerEmail) {
    final ce = row.companyEmail.trim();
    final me = row.managerEmail.trim();
    if (ce.isNotEmpty && me.isNotEmpty && ce.toLowerCase() == me.toLowerCase()) {
      details.add(
        'Company Email and Company Manager Email are both the same ($ce)',
      );
    } else if (ce.isNotEmpty && me.isNotEmpty) {
      details.add(
        'Duplicate Email — check Company Email ($ce) or Company Manager Email ($me)',
      );
    } else if (ce.isNotEmpty) {
      details.add('Duplicate Company Email ($ce)');
    } else if (me.isNotEmpty) {
      details.add('Duplicate Company Manager Email ($me)');
    }
  }
  return details.join('; ');
}

CompanyUploadRow? _matchRowForError(
  String rawError,
  List<CompanyUploadRow> rows,
) {
  final lower = rawError.toLowerCase();
  final rowMatch = RegExp(
    r'\b(?:row|line)\s*#?\s*(\d+)\b',
    caseSensitive: false,
  ).firstMatch(rawError);
  if (rowMatch != null) {
    final rowNum = int.tryParse(rowMatch.group(1) ?? '');
    if (rowNum != null) {
      for (final r in rows) {
        if (r.rowNumber == rowNum) return r;
      }
    }
  }
  for (final r in rows) {
    final phone = normalizeCompanyPhoneDigits(r.mobileNumber);
    if (phone.length == 10 && rawError.contains(phone)) return r;
    final ce = r.companyEmail.trim().toLowerCase();
    if (ce.isNotEmpty && lower.contains(ce)) return r;
    final me = r.managerEmail.trim().toLowerCase();
    if (me.isNotEmpty && lower.contains(me)) return r;
    final gst = r.gstNumber.trim().toLowerCase();
    if (gst.isNotEmpty && lower.contains(gst)) return r;
  }
  CompanyUploadRow? nameMatch;
  for (final r in rows) {
    final name = r.companyName.trim().toLowerCase();
    if (name.isEmpty) continue;
    if (lower.contains(name)) {
      if (nameMatch != null) return null; // ambiguous across multiple rows
      nameMatch = r;
    }
  }
  return nameMatch;
}

/// Enriches backend `uploadCompanyData` duplicate/conflict messages with exact
/// field identification (**Company Email**, **Company Manager Email**, and/or
/// **Mobile Number**) from [xlsxBytes] and loaded caches.
({
  String message,
  int added,
  int skipped,
  List<String> errors,
}) enrichCompanyUploadOutcome({
  required String message,
  required int added,
  required int skipped,
  required List<String> errors,
  Uint8List? xlsxBytes,
  Set<String> existingEmails = const {},
  Set<String> existingMobiles = const {},
  Set<String> existingGsts = const {},
}) {
  final rows = xlsxBytes == null ? const <CompanyUploadRow>[] : extractCompanyUploadRows(xlsxBytes);
  final detectedByRow = findDuplicateCompanyFieldsByRow(
    rows,
    existingEmails: existingEmails,
    existingMobiles: existingMobiles,
    existingGsts: existingGsts,
  );
  final enrichedErrors = <String>[];
  final matchedRows = <int>{};

  for (final raw in errors) {
    if (!_looksLikeDuplicateError(raw)) {
      enrichedErrors.add(raw);
      continue;
    }
    final alreadySpecific = raw.contains('Company Email (') ||
        raw.contains('Company Manager Email (') ||
        raw.contains('Mobile Number (') ||
        raw.contains('GST Number (');
    if (alreadySpecific) {
      enrichedErrors.add(raw);
      continue;
    }
    final row = _matchRowForError(raw, rows);
    if (row != null) {
      matchedRows.add(row.rowNumber);
      final known = detectedByRow[row.rowNumber];
      final detail = (known != null && known.isNotEmpty)
          ? known.join('; ')
          : _inferDuplicateDetailFromRow(raw, row);
      if (detail.isNotEmpty) {
        enrichedErrors.add('Duplicate skipped — ${row.displayLabel}: $detail');
        continue;
      }
    }
    // No single row matched; if message omits whether email vs phone conflicted,
    // keep raw message plus any overall workbook duplicate matches if unambiguous.
    final fallbackDetails = <String>[
      for (final r in rows)
        if ((detectedByRow[r.rowNumber] ?? const []).isNotEmpty)
          '${r.displayLabel}: ${detectedByRow[r.rowNumber]!.join('; ')}',
    ];
    if (fallbackDetails.isNotEmpty &&
        !raw.toLowerCase().contains('company email') &&
        !raw.toLowerCase().contains('mobile number')) {
      enrichedErrors.add('Duplicate skipped — ${fallbackDetails.join(' | ')}');
    } else {
      enrichedErrors.add(raw);
    }
  }

  for (final r in rows) {
    if (matchedRows.contains(r.rowNumber)) continue;
    final issues = detectedByRow[r.rowNumber];
    if (issues == null || issues.isEmpty) continue;
    if (skipped > 0 || enrichedErrors.isEmpty && skipped > 0) {
      enrichedErrors.add(
        'Duplicate skipped — ${r.displayLabel}: ${issues.join('; ')}',
      );
    }
  }

  if (enrichedErrors.isEmpty && skipped > 0) {
    for (final r in rows) {
      final issues = detectedByRow[r.rowNumber];
      if (issues != null && issues.isNotEmpty) {
        enrichedErrors.add(
          'Duplicate skipped — ${r.displayLabel}: ${issues.join('; ')}',
        );
      }
    }
  }

  final outMessage = (skipped > 0 && enrichedErrors.isNotEmpty)
      ? enrichedErrors.first
      : message;
  return (
    message: outMessage,
    added: added,
    skipped: skipped,
    errors: enrichedErrors,
  );
}

/// Enriches a thrown upload exception when the backend rejects a bulk company
/// sheet due to duplicate email or mobile number without naming which field.
String enrichCompanyUploadErrorMessage(
  String rawError, {
  Uint8List? xlsxBytes,
  Set<String> existingEmails = const {},
  Set<String> existingMobiles = const {},
  Set<String> existingGsts = const {},
}) {
  if (xlsxBytes == null || xlsxBytes.isEmpty) return rawError;
  final rows = extractCompanyUploadRows(xlsxBytes);
  final detected = findDuplicateCompanyIssuesInWorkbook(
    xlsxBytes,
    existingEmails: existingEmails,
    existingMobiles: existingMobiles,
    existingGsts: existingGsts,
  );
  if (_looksLikeDuplicateError(rawError) ||
      rawError.toLowerCase().contains('email') ||
      rawError.toLowerCase().contains('gst') ||
      rawError.toLowerCase().contains('phone') ||
      rawError.toLowerCase().contains('mobile')) {
    final row = _matchRowForError(rawError, rows);
    if (row != null) {
      final inferred = _inferDuplicateDetailFromRow(rawError, row);
      if (inferred.isNotEmpty) {
        return '${row.displayLabel}: $inferred ($rawError)';
      }
    }
    if (detected.isNotEmpty) {
      return '${detected.join('\n')}\n($rawError)';
    }
  }
  return rawError;
}

/// Returns the distinct non-empty branch names in row 2+ of an uploaded
/// company `.xlsx` workbook that do not match any entry in [activeBranches]
/// (case-insensitive). Returns an empty list if all branches match or
/// [activeBranches] is empty.
List<String> findInvalidBranchesInCompanyWorkbook(
  Uint8List xlsxBytes,
  Iterable<String> activeBranches,
) {
  final allowed = <String>{
    for (final b in activeBranches)
      if (b.trim().isNotEmpty) b.trim().toLowerCase(),
  };
  if (xlsxBytes.isEmpty || allowed.isEmpty) return const [];
  try {
    final archive = ZipDecoder().decodeBytes(xlsxBytes);
    var sharedStrings = const <String>[];
    for (final f in archive) {
      if (f.isFile && f.name == 'xl/sharedStrings.xml') {
        final raw = f.readBytes();
        if (raw != null) {
          sharedStrings = _parseSharedStrings(utf8.decode(raw));
        }
        break;
      }
    }
    final rowRe = RegExp(
      r'<row\b[^>]*\br="(\d+)"[^>]*>(.*?)</row>',
      dotAll: true,
    );
    final cellRe = RegExp(
      r'<c\b([^>]*)>(.*?)</c>|<c\b([^/>]*)\s*/>',
      dotAll: true,
    );
    final refRe = RegExp(r'''\br="([A-Z]+)\d+"''');

    final seenInvalid = <String>{};
    final invalid = <String>[];

    for (final f in archive) {
      if (!f.isFile ||
          !f.name.startsWith('xl/worksheets/sheet') ||
          !f.name.endsWith('.xml')) {
        continue;
      }
      final rawBytes = f.readBytes();
      if (rawBytes == null) continue;
      final xml = utf8.decode(rawBytes);

      String? branchCol;
      for (final rowMatch in rowRe.allMatches(xml)) {
        final rowNum = int.tryParse(rowMatch.group(1) ?? '') ?? 0;
        final rowBody = rowMatch.group(2) ?? '';
        for (final cellMatch in cellRe.allMatches(rowBody)) {
          final attrs = cellMatch.group(1) ?? cellMatch.group(3) ?? '';
          final inner = cellMatch.group(2);
          if (inner == null) continue;
          final text = _readCellText(attrs, inner, sharedStrings);
          if (text == null) continue;
          final col = refRe.firstMatch(attrs)?.group(1);
          if (col == null) continue;
          if (rowNum == 1) {
            final key = text
                .trim()
                .replaceAll('*', '')
                .trim()
                .toLowerCase()
                .replaceAll(RegExp(r'[\s\-_]+'), '_');
            if (companyUploadHeaderAliases[key] == 'branch_name') {
              branchCol = col;
            }
          } else if (branchCol != null && col == branchCol) {
            final val = text.trim();
            if (val.isNotEmpty && !allowed.contains(val.toLowerCase())) {
              if (seenInvalid.add(val.toLowerCase())) {
                invalid.add(val);
              }
            }
          }
        }
      }
    }
    return invalid;
  } catch (_) {
    return const [];
  }
}

/// Normalizes an uploaded equipment `.xlsx` workbook so `PM Frequency`,
/// `Floor`, and `Image URL` / `Image URLs` headers map to `tm_frequency` /
/// `floor` / `image_url`, Add Equipment frequency labels (e.g. `3 Months`,
/// `6 Months`, `Yearly`) map to backend keys, and any legacy `Specifications`
/// column is stripped.
Uint8List normalizeEquipmentUploadWorkbook(Uint8List xlsxBytes) {
  return _normalizeWorkbook(
    xlsxBytes,
    headerAliases: equipmentUploadHeaderAliases,
    removedHeaderKeys: const {'specifications', 'specification'},
    valueMapper: (mappedHeader, normalizedValue) {
      if (mappedHeader == 'tm_frequency') {
        return switch (normalizedValue) {
          'bi_weekly' => 'biweekly',
          '3_months' => 'quarterly',
          '6_months' => 'semi_annual',
          'semi_annually' => 'semi_annual',
          'yearly' => 'annual',
          _ => null,
        };
      }
      return null;
    },
  );
}

Uint8List _normalizeWorkbook(
  Uint8List xlsxBytes, {
  required Map<String, String> headerAliases,
  Set<String> removedHeaderKeys = const {},
  Map<String, String> companionHeaderDuplicates = const {},
  Set<String> urlHeaders = const {},
  String? Function(String mappedHeader, String normalizedValue)? valueMapper,
}) {
  if (xlsxBytes.isEmpty) return xlsxBytes;
  try {
    final archive = ZipDecoder().decodeBytes(xlsxBytes);
    var sharedStrings = const <String>[];
    for (final f in archive) {
      if (f.isFile && f.name == 'xl/sharedStrings.xml') {
        final raw = f.readBytes();
        if (raw != null) {
          sharedStrings = _parseSharedStrings(utf8.decode(raw));
        }
        break;
      }
    }

    final rowRe = RegExp(
      r'(<row\b[^>]*\br="(\d+)"[^>]*>)(.*?)(</row>)',
      dotAll: true,
    );
    final cellRe = RegExp(
      r'<c\b([^>]*)>(.*?)</c>|<c\b([^/>]*)\s*/>',
      dotAll: true,
    );
    final refRe = RegExp(r'''\br="([A-Z]+)\d+"''');
    final fullRefRe = RegExp(r'''\br="([^"]+)"''');
    final styleRe = RegExp(r'''\bs="([^"]+)"''');
    final dimRe = RegExp(r'''(<dimension\b[^>]*\bref="[A-Z]+\d+:)([A-Z]+)(\d+"[^>]*/>)''');

    var anyModified = false;
    final updatedFiles = <String, Uint8List>{};

    for (final f in archive) {
      if (!f.isFile ||
          !f.name.startsWith('xl/worksheets/sheet') ||
          !f.name.endsWith('.xml')) {
        continue;
      }
      final rawBytes = f.readBytes();
      if (rawBytes == null) continue;
      final xml = utf8.decode(rawBytes);
      final sheetHyperlinks = _readWorksheetHyperlinks(archive, f.name, xml);
      var sheetModified = false;
      final colToMappedHeader = <String, String>{};
      final removedCols = <String>{};

      // Inspect row 1 upfront so we know which headers exist (e.g. both
      // `image_url` and companion `logo`) and the highest column index.
      final existingNormalizedHeaders = <String>{};
      final mappedHeadersPresent = <String>{};
      var maxColIndex = 0;
      for (final rowMatch in rowRe.allMatches(xml)) {
        final rowNum = int.tryParse(rowMatch.group(2) ?? '') ?? 0;
        if (rowNum != 1) continue;
        final rowBody = rowMatch.group(3)!;
        for (final cellMatch in cellRe.allMatches(rowBody)) {
          final attrs = cellMatch.group(1) ?? cellMatch.group(3) ?? '';
          final colLetter = refRe.firstMatch(attrs)?.group(1);
          if (colLetter != null) {
            final idx = _colNameToIndex(colLetter);
            if (idx > maxColIndex) maxColIndex = idx;
          }
          final inner = cellMatch.group(2);
          if (inner == null) continue;
          final text = _readCellText(attrs, inner, sharedStrings);
          if (text == null) continue;
          final normalizedKey = text
              .trim()
              .replaceAll('*', '')
              .trim()
              .toLowerCase()
              .replaceAll(RegExp(r'[\s\-_]+'), '_');
          if (!removedHeaderKeys.contains(normalizedKey)) {
            existingNormalizedHeaders.add(normalizedKey);
            final mapped = headerAliases[normalizedKey];
            if (mapped != null) mappedHeadersPresent.add(mapped);
          }
        }
        break;
      }

      // Compute any missing companion columns (e.g. add `logo` next to `image_url`).
      // Source mapped header -> companion column letter + companion header name.
      final companionsToAdd =
          <String, ({String colLetter, String headerName})>{};
      final preserveExactHeaders = <String>{};
      for (final entry in companionHeaderDuplicates.entries) {
        final srcMapped = entry.key;
        final companionHeader = entry.value;
        if (mappedHeadersPresent.contains(srcMapped)) {
          if (existingNormalizedHeaders.contains(companionHeader)) {
            preserveExactHeaders.add(companionHeader);
          } else {
            maxColIndex += 1;
            companionsToAdd[srcMapped] = (
              colLetter: _indexToColName(maxColIndex),
              headerName: companionHeader,
            );
          }
        }
      }

      var rewritten = xml.replaceAllMapped(rowRe, (rowMatch) {
        final rowOpen = rowMatch.group(1)!;
        final rowNum = int.tryParse(rowMatch.group(2) ?? '') ?? 0;
        final rowBody = rowMatch.group(3)!;
        final rowClose = rowMatch.group(4)!;

        if (rowNum == 1) {
          var newBody = rowBody.replaceAllMapped(cellRe, (cellMatch) {
            final attrs = cellMatch.group(1) ?? cellMatch.group(3) ?? '';
            final inner = cellMatch.group(2);
            if (inner == null) return cellMatch.group(0)!;
            final text = _readCellText(attrs, inner, sharedStrings);
            if (text == null) return cellMatch.group(0)!;
            final normalizedKey = text
                .trim()
                .replaceAll('*', '')
                .trim()
                .toLowerCase()
                .replaceAll(RegExp(r'[\s\-_]+'), '_');
            final colLetter = refRe.firstMatch(attrs)?.group(1);
            if (removedHeaderKeys.contains(normalizedKey)) {
              if (colLetter != null) removedCols.add(colLetter);
              sheetModified = true;
              return '';
            }
            if (preserveExactHeaders.contains(normalizedKey)) {
              if (colLetter != null) {
                colToMappedHeader[colLetter] = normalizedKey;
              }
              return cellMatch.group(0)!;
            }
            final mapped = headerAliases[normalizedKey];
            if (mapped == null) return cellMatch.group(0)!;

            if (colLetter != null &&
                (valueMapper != null ||
                    urlHeaders.contains(mapped) ||
                    companionsToAdd.containsKey(mapped))) {
              colToMappedHeader[colLetter] = mapped;
            }

            if (mapped == text.trim()) return cellMatch.group(0)!;
            sheetModified = true;
            final fullRef = fullRefRe.firstMatch(attrs)?.group(1);
            final style = styleRe.firstMatch(attrs)?.group(1);
            final rAttr = fullRef != null ? ' r="$fullRef"' : '';
            final sAttr = style != null ? ' s="$style"' : '';
            return '<c$rAttr$sAttr t="inlineStr">'
                '<is><t xml:space="preserve">${_escapeXml(mapped)}</t></is></c>';
          });
          if (companionsToAdd.isNotEmpty) {
            sheetModified = true;
            final extraCells = [
              for (final c in companionsToAdd.values)
                '<c r="${c.colLetter}1" t="inlineStr">'
                    '<is><t xml:space="preserve">${_escapeXml(c.headerName)}</t></is></c>',
            ].join();
            newBody = '$newBody$extraCells';
          }
          return '$rowOpen$newBody$rowClose';
        }

        if (rowNum > 1 &&
            (colToMappedHeader.isNotEmpty || removedCols.isNotEmpty)) {
          final companionValues = <String, String>{};
          var newBody = rowBody.replaceAllMapped(cellRe, (cellMatch) {
            final attrs = cellMatch.group(1) ?? cellMatch.group(3) ?? '';
            final colLetter = refRe.firstMatch(attrs)?.group(1);
            if (colLetter != null && removedCols.contains(colLetter)) {
              sheetModified = true;
              return '';
            }
            final inner = cellMatch.group(2);
            if (inner == null) return cellMatch.group(0)!;
            final mappedHeader =
                colLetter != null ? colToMappedHeader[colLetter] : null;
            if (mappedHeader == null) return cellMatch.group(0)!;
            final fullRef = fullRefRe.firstMatch(attrs)?.group(1);
            final isUrlCol = urlHeaders.contains(mappedHeader);
            final text = _readCellText(
              attrs,
              inner,
              sharedStrings,
              cellRef: fullRef,
              sheetHyperlinks: sheetHyperlinks,
              resolveUrl: isUrlCol,
            );
            if (text == null) return cellMatch.group(0)!;

            if (isUrlCol) {
              final cleaned = text.trim();
              final companion = companionsToAdd[mappedHeader];
              if (companion != null && cleaned.isNotEmpty) {
                companionValues[companion.colLetter] = cleaned;
              }
              final hadFormula = inner.contains('<f');
              final rawPlain =
                  _readCellText(attrs, inner, sharedStrings) ?? '';
              if (cleaned.isNotEmpty &&
                  (hadFormula || cleaned != rawPlain || cleaned != text)) {
                sheetModified = true;
                final style = styleRe.firstMatch(attrs)?.group(1);
                final rAttr = fullRef != null ? ' r="$fullRef"' : '';
                final sAttr = style != null ? ' s="$style"' : '';
                return '<c$rAttr$sAttr t="inlineStr">'
                    '<is><t xml:space="preserve">${_escapeXml(cleaned)}</t></is></c>';
              }
              return cellMatch.group(0)!;
            }

            if (valueMapper == null) return cellMatch.group(0)!;
            final key = text
                .trim()
                .toLowerCase()
                .replaceAll(RegExp(r'[\s\-_]+'), '_');
            final mappedValue = valueMapper(mappedHeader, key);
            if (mappedValue == null || mappedValue == text.trim()) {
              return cellMatch.group(0)!;
            }
            sheetModified = true;
            final style = styleRe.firstMatch(attrs)?.group(1);
            final rAttr = fullRef != null ? ' r="$fullRef"' : '';
            final sAttr = style != null ? ' s="$style"' : '';
            return '<c$rAttr$sAttr t="inlineStr">'
                '<is><t xml:space="preserve">${_escapeXml(mappedValue)}</t></is></c>';
          });
          if (companionValues.isNotEmpty) {
            sheetModified = true;
            final extraCells = [
              for (final entry in companionValues.entries)
                '<c r="${entry.key}$rowNum" t="inlineStr">'
                    '<is><t xml:space="preserve">${_escapeXml(entry.value)}</t></is></c>',
            ].join();
            newBody = '$newBody$extraCells';
          }
          return '$rowOpen$newBody$rowClose';
        }

        return cellMatchFallback(rowMatch);
      });

      if (companionsToAdd.isNotEmpty) {
        final maxColLetter = _indexToColName(maxColIndex);
        rewritten = rewritten.replaceFirstMapped(dimRe, (m) {
          final existingEnd = _colNameToIndex(m.group(2)!);
          if (existingEnd >= maxColIndex) return m.group(0)!;
          return '${m.group(1)}$maxColLetter${m.group(3)}';
        });
      }

      if (sheetModified) {
        anyModified = true;
        updatedFiles[f.name] = Uint8List.fromList(utf8.encode(rewritten));
      }
    }

    if (!anyModified) return xlsxBytes;

    final outArchive = Archive();
    for (final f in archive) {
      if (!f.isFile) continue;
      final data = updatedFiles[f.name] ?? f.readBytes() ?? const <int>[];
      outArchive.addFile(ArchiveFile(f.name, data.length, data));
    }
    return Uint8List.fromList(ZipEncoder().encode(outArchive));
  } catch (_) {
    return xlsxBytes;
  }
}

String cellMatchFallback(Match m) => m.group(0)!;

/// Lets the user save the sample workbook; returns the saved path, or null
/// when cancelled.
Future<String?> saveXlsxTemplate(
  String fileName,
  List<String> headers, {
  List<List<String>> rows = const [],
}) {
  return FilePicker.saveFile(
    dialogTitle: 'Save sample Excel',
    fileName: fileName,
    type: FileType.custom,
    allowedExtensions: const ['xlsx'],
    bytes: buildXlsxTemplate(headers, rows: rows),
  );
}

/// A zip archive with uncompressed (stored) entries.
Uint8List _storedZip(Map<String, List<int>> entries) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  void u16(BytesBuilder b, int v) => b.add([v & 0xFF, (v >> 8) & 0xFF]);
  void u32(BytesBuilder b, int v) => b.add([
        v & 0xFF,
        (v >> 8) & 0xFF,
        (v >> 16) & 0xFF,
        (v >> 24) & 0xFF,
      ]);

  for (final entry in entries.entries) {
    final name = utf8.encode(entry.key);
    final data = entry.value;
    final crc = _crc32(data);
    final offset = out.length;

    u32(out, 0x04034b50);
    u16(out, 20);
    u16(out, 0x0800);
    u16(out, 0);
    u16(out, 0);
    u16(out, 0x21);
    u32(out, crc);
    u32(out, data.length);
    u32(out, data.length);
    u16(out, name.length);
    u16(out, 0);
    out.add(name);
    out.add(data);

    u32(central, 0x02014b50);
    u16(central, 20);
    u16(central, 20);
    u16(central, 0x0800);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0x21);
    u32(central, crc);
    u32(central, data.length);
    u32(central, data.length);
    u16(central, name.length);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0);
    u32(central, 0);
    u32(central, offset);
    central.add(name);
  }

  final centralOffset = out.length;
  final centralBytes = central.toBytes();
  out.add(centralBytes);
  u32(out, 0x06054b50);
  u16(out, 0);
  u16(out, 0);
  u16(out, entries.length);
  u16(out, entries.length);
  u32(out, centralBytes.length);
  u32(out, centralOffset);
  u16(out, 0);
  return out.toBytes();
}

int _crc32(List<int> data) {
  var crc = 0xFFFFFFFF;
  for (final byte in data) {
    crc ^= byte;
    for (var k = 0; k < 8; k++) {
      crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1;
    }
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}
