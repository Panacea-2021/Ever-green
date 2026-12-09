import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/file_download.dart';
import '../../features/free_estimates/data/free_estimates_repository.dart';
import '../../features/landing/data/guest_repair_bookings_repository.dart';

enum BulkEnquiryType {
  getEstimate('Get Estimate'),
  bookRepair('Book a Repair');

  const BulkEnquiryType(this.label);
  final String label;
}

enum BulkTemplateFormat {
  csv('CSV (.csv)', 'csv', 'text/csv;charset=utf-8'),
  tsv('Excel TSV (.tsv)', 'tsv', 'text/tab-separated-values;charset=utf-8');

  const BulkTemplateFormat(this.label, this.ext, this.mime);
  final String label;
  final String ext;
  final String mime;
}

Future<bool?> showEnquiryBulkUploadDialog(BuildContext context) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _EnquiryBulkUploadDialog(),
  );
}

class _EnquiryBulkUploadDialog extends ConsumerStatefulWidget {
  const _EnquiryBulkUploadDialog();

  @override
  ConsumerState<_EnquiryBulkUploadDialog> createState() =>
      _EnquiryBulkUploadDialogState();
}

class _EnquiryBulkUploadDialogState
    extends ConsumerState<_EnquiryBulkUploadDialog> {
  static const Color _green = Color(0xFF106220);

  BulkEnquiryType _type = BulkEnquiryType.getEstimate;
  BulkTemplateFormat _format = BulkTemplateFormat.csv;
  PlatformFile? _selectedFile;
  bool _uploading = false;
  int _doneCount = 0;
  int _totalCount = 0;
  int _successCount = 0;
  final List<String> _rowErrors = [];
  String? _statusMessage;

  List<String> get _headers => _type == BulkEnquiryType.getEstimate
      ? const [
          'Customer Name',
          'Phone Number',
          'Equipment',
          'Service',
          'Problem Description',
        ]
      : const [
          'Customer Name',
          'Phone Number',
          'Email',
          'Equipment',
          'Service',
        ];

  Future<void> _downloadTemplate() async {
    String sampleEquipment = '2 Door Freezer';
    String sampleService = 'Repair';
    try {
      final bookingRepo = ref.read(guestRepairBookingsRepositoryProvider);
      final eqs = await bookingRepo.getEquipment();
      final svcs = await bookingRepo.getServices();
      if (eqs.isNotEmpty) sampleEquipment = eqs.first.name;
      if (svcs.isNotEmpty) sampleService = svcs.first;
    } catch (_) {
      // Fallback sample values are fine.
    }

    final sep = _format == BulkTemplateFormat.csv ? ',' : '\t';
    final sampleRow = _type == BulkEnquiryType.getEstimate
        ? [
            'Rahul Sharma',
            '9876543210',
            sampleEquipment,
            sampleService,
            'Cooling not working properly',
          ]
        : [
            'Rahul Sharma',
            '9876543210',
            'rahul@example.com',
            sampleEquipment,
            sampleService,
          ];

    String esc(String v) {
      if (v.contains(sep) || v.contains('"') || v.contains('\n')) {
        return '"${v.replaceAll('"', '""')}"';
      }
      return v;
    }

    final content =
        '${_headers.map(esc).join(sep)}\n${sampleRow.map(esc).join(sep)}\n';
    final prefix = _type == BulkEnquiryType.getEstimate
        ? 'get_estimate_template'
        : 'book_a_repair_template';
    await downloadBytes(
      Uint8List.fromList(utf8.encode(content)),
      '$prefix.${_format.ext}',
      mimeType: _format.mime,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Downloaded $prefix.${_format.ext}'),
        backgroundColor: _green,
      ),
    );
  }

  Future<void> _pickFile() async {
    final res = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['csv', 'tsv', 'txt'],
      withData: true,
    );
    if (res == null || res.files.isEmpty) return;
    setState(() {
      _selectedFile = res.files.first;
      _statusMessage = null;
      _rowErrors.clear();
    });
  }

  List<List<String>> _parseDelimited(String raw, String delimiter) {
    final rows = <List<String>>[];
    final current = <String>[];
    final buf = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < raw.length; i++) {
      final ch = raw[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < raw.length && raw[i + 1] == '"') {
            buf.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          buf.write(ch);
        }
      } else if (ch == '"') {
        inQuotes = true;
      } else if (ch == delimiter) {
        current.add(buf.toString().trim());
        buf.clear();
      } else if (ch == '\r' || ch == '\n') {
        if (ch == '\r' && i + 1 < raw.length && raw[i + 1] == '\n') i++;
        current.add(buf.toString().trim());
        buf.clear();
        if (current.any((cell) => cell.isNotEmpty)) {
          rows.add(List<String>.from(current));
        }
        current.clear();
      } else {
        buf.write(ch);
      }
    }
    if (buf.isNotEmpty || current.isNotEmpty) {
      current.add(buf.toString().trim());
      if (current.any((cell) => cell.isNotEmpty)) {
        rows.add(List<String>.from(current));
      }
    }
    return rows;
  }

  Future<void> _upload() async {
    final file = _selectedFile;
    if (file == null || file.bytes == null) {
      setState(() => _statusMessage = 'Please select a CSV or TSV file first.');
      return;
    }

    setState(() {
      _uploading = true;
      _doneCount = 0;
      _totalCount = 0;
      _successCount = 0;
      _rowErrors.clear();
      _statusMessage = null;
    });

    try {
      final raw = utf8.decode(file.bytes!, allowMalformed: true);
      final firstLine = raw.split(RegExp(r'\r?\n')).first;
      final delimiter = firstLine.contains('\t') ? '\t' : ',';
      final rows = _parseDelimited(raw, delimiter);
      if (rows.length < 2) {
        setState(() {
          _uploading = false;
          _statusMessage = 'File must contain a header row and at least 1 data row.';
        });
        return;
      }

      final headerIndex = <String, int>{};
      for (var i = 0; i < rows.first.length; i++) {
        headerIndex[rows.first[i].toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '')] = i;
      }

      String col(List<String> row, List<String> keys) {
        for (final k in keys) {
          final idx = headerIndex[k];
          if (idx != null && idx < row.length) return row[idx].trim();
        }
        return '';
      }

      final bookingRepo = ref.read(guestRepairBookingsRepositoryProvider);
      final estimateRepo = ref.read(freeEstimatesRepositoryProvider);
      final equipments = await bookingRepo.getEquipment();
      final services = await bookingRepo.getServices();

      int? resolveEquipmentId(String rawEq) {
        final trimmed = rawEq.trim();
        if (trimmed.isEmpty) return equipments.isNotEmpty ? equipments.first.id : null;
        final asInt = int.tryParse(trimmed);
        if (asInt != null) return asInt;
        final lower = trimmed.toLowerCase();
        for (final eq in equipments) {
          if (eq.name.toLowerCase() == lower) return eq.id;
        }
        for (final eq in equipments) {
          if (eq.name.toLowerCase().contains(lower) ||
              lower.contains(eq.name.toLowerCase())) {
            return eq.id;
          }
        }
        return equipments.isNotEmpty ? equipments.first.id : null;
      }

      String resolveService(String rawSvc) {
        final trimmed = rawSvc.trim();
        if (trimmed.isEmpty) return services.isNotEmpty ? services.first : 'Repair';
        final lower = trimmed.toLowerCase();
        for (final s in services) {
          if (s.toLowerCase() == lower) return s;
        }
        return trimmed;
      }

      final dataRows = rows.sublist(1);
      setState(() => _totalCount = dataRows.length);

      for (var i = 0; i < dataRows.length; i++) {
        final r = dataRows[i];
        final rowNum = i + 2;
        final name = col(r, const ['customername', 'name', 'customer']);
        final phone = col(r, const ['phonenumber', 'phone', 'mobile', 'mobilenumber']);
        final email = col(r, const ['email', 'emailaddress']);
        final eqRaw = col(r, const ['equipment', 'equipmentid', 'equipmentname']);
        final svcRaw = col(r, const ['service', 'servicetype']);
        final problem = col(r, const ['problemdescription', 'problem', 'description', 'issue']);

        if (name.isEmpty || phone.isEmpty) {
          _rowErrors.add('Row $rowNum: Customer Name and Phone Number are required.');
          setState(() => _doneCount = i + 1);
          continue;
        }

        final eqId = resolveEquipmentId(eqRaw);
        if (eqId == null) {
          _rowErrors.add('Row $rowNum: Could not resolve equipment.');
          setState(() => _doneCount = i + 1);
          continue;
        }
        final svc = resolveService(svcRaw);

        try {
          if (_type == BulkEnquiryType.getEstimate) {
            await estimateRepo.submit(
              equipmentId: eqId,
              service: svc,
              problemDescription:
                  problem.isEmpty ? 'Estimate requested via bulk upload' : problem,
              customerName: name,
              phoneNumber: phone,
            );
          } else {
            await bookingRepo.submitBooking(
              name: name,
              phone: phone,
              email: email,
              equipmentId: eqId,
              service: svc,
              idempotencyKey:
                  'bulk-${DateTime.now().microsecondsSinceEpoch}-$rowNum',
            );
          }
          _successCount++;
        } catch (e) {
          _rowErrors.add('Row $rowNum: $e');
        }
        if (mounted) setState(() => _doneCount = i + 1);
      }

      if (mounted) {
        setState(() {
          _uploading = false;
          _statusMessage =
              'Uploaded $_successCount of $_totalCount ${_type.label} enquiries'
              '${_rowErrors.isEmpty ? '.' : ' (${_rowErrors.length} failed).'}';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _uploading = false;
          _statusMessage = 'Upload failed: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      backgroundColor: Colors.white,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Icon(Icons.cloud_upload_outlined, color: _green),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Bulk Upload Enquiries',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontWeight: FontWeight.w700,
                          fontSize: 18,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: _uploading
                          ? null
                          : () => Navigator.of(context).pop(_successCount > 0),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
              const Text(
                '1. Select Enquiry Type',
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (final t in BulkEnquiryType.values) ...[
                    Expanded(
                      child: InkWell(
                        onTap: _uploading
                            ? null
                            : () => setState(() {
                                  _type = t;
                                  _statusMessage = null;
                                }),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: _type == t
                                ? _green.withValues(alpha: 0.14)
                                : Colors.white,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: _type == t ? _green : Colors.grey.shade300,
                              width: _type == t ? 1.5 : 1,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            t.label,
                            style: TextStyle(
                              fontFamily: 'Montserrat',
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                              color: _type == t
                                  ? _green
                                  : const Color(0xFF4B5A50),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (t != BulkEnquiryType.values.last)
                      const SizedBox(width: 10),
                  ],
                ],
              ),
              const SizedBox(height: 16),
              const Text(
                '2. Choose Format & Download Sample',
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<BulkTemplateFormat>(
                      value: _format,
                      decoration: InputDecoration(
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      items: [
                        for (final f in BulkTemplateFormat.values)
                          DropdownMenuItem(value: f, child: Text(f.label)),
                      ],
                      onChanged: _uploading
                          ? null
                          : (v) {
                              if (v != null) setState(() => _format = v);
                            },
                    ),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: _uploading ? null : _downloadTemplate,
                    icon: const Icon(Icons.download_outlined, size: 18),
                    label: const Text('Download Format'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _green,
                      side: const BorderSide(color: _green),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Columns: ${_headers.join(', ')}',
                style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
              ),
              const SizedBox(height: 16),
              const Text(
                '3. Upload File',
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 8),
              InkWell(
                onTap: _uploading ? null : _pickFile,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF6FAF6),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _selectedFile != null
                          ? _green
                          : Colors.grey.shade300,
                    ),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        _selectedFile != null
                            ? Icons.description_outlined
                            : Icons.upload_file_outlined,
                        color: _green,
                        size: 32,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _selectedFile?.name ?? 'Click to choose CSV or TSV file',
                        style: const TextStyle(
                          fontFamily: 'Montserrat',
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_uploading) ...[
                const SizedBox(height: 14),
                LinearProgressIndicator(
                  color: _green,
                  value: _totalCount > 0 ? _doneCount / _totalCount : null,
                ),
                const SizedBox(height: 6),
                Text(
                  'Uploading $_doneCount / $_totalCount...',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
              if (_statusMessage != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _rowErrors.isEmpty
                        ? _green.withValues(alpha: 0.08)
                        : Colors.orange.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _statusMessage!,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: _rowErrors.isEmpty ? _green : Colors.orange.shade900,
                    ),
                  ),
                ),
              ],
              if (_rowErrors.isNotEmpty) ...[
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 110),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: _rowErrors.length,
                    itemBuilder: (_, i) => Text(
                      '• ${_rowErrors[i]}',
                      style: const TextStyle(fontSize: 11.5, color: Colors.red),
                    ),
                  ),
                ),
              ],
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: _uploading
                          ? null
                          : () => Navigator.of(context).pop(_successCount > 0),
                      child: Text(_successCount > 0 ? 'Done' : 'Cancel'),
                    ),
                    const SizedBox(width: 10),
                    ElevatedButton.icon(
                      onPressed:
                          (_uploading || _selectedFile == null) ? null : _upload,
                      icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                      label: Text('Upload ${_type.label}'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _green,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
