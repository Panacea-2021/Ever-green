import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/data/evergreen_repository.dart';
import '../../../../core/models/backend_models.dart';
import '../../../../web/widgets/web_upload_content.dart';
import '../../../amcs/data/amc_provider.dart';
import '../../../auth/domain/models/user_model.dart';
import '../../../branches/data/branch_provider.dart';
import '../../../users/data/user_provider.dart';
import '../../data/xlsx_template.dart';

typedef PickedXlsxFile = ({String name, String? path, Uint8List? bytes});

class UploadAmcScreen extends ConsumerStatefulWidget {
  const UploadAmcScreen({
    super.key,
    this.pickFileOverride,
    this.readPathBytesOverride,
  });

  /// Optional test hook to supply an `.xlsx` file without platform channels.
  final Future<PickedXlsxFile?> Function()? pickFileOverride;

  /// Optional test hook to read file bytes from a mobile file path cleanly
  /// under `FakeAsync`.
  final Future<Uint8List?> Function(String path)? readPathBytesOverride;

  @override
  ConsumerState<UploadAmcScreen> createState() => _UploadAmcScreenState();
}

class _UploadAmcScreenState extends ConsumerState<UploadAmcScreen> {
  String? uploadedFileName;
  String? _filePath;
  Uint8List? _fileBytes;
  bool isUploading = false;
  CompanyUploadResult? _result;

  static const Color _green = Color(0xFF106220);
  static const Color _lavender = Color(0xFFEBEDFF);
  static const Color _webUploadSurface = Color(0xFFF0F6F0);

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        backgroundColor: kIsWeb ? const Color(0xFFF3F7F3) : Colors.white,
        resizeToAvoidBottomInset: true,
        body: Stack(
          children: [
            if (!kIsWeb)
              Positioned.fill(
                child: Image.asset(
                  'assets/images/home_bg.webp',
                  fit: BoxFit.cover,
                  color: Colors.white.withValues(alpha: 0.78),
                  colorBlendMode: BlendMode.srcOver,
                  errorBuilder: (_, __, ___) => Container(color: Colors.white),
                ),
              ),
            SafeArea(
              bottom: false,
              child: Column(
                children: [
                  if (!kIsWeb) _buildHeader(),
                  Expanded(
                    child: kIsWeb
                        ? WebUploadContent(child: _buildCard())
                        : SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                            child: _buildCard(),
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 16, 10),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => context.pop(),
            child: const Icon(Icons.arrow_back, color: Colors.black, size: 24),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Text(
              'Upload Company Excel Data',
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: Colors.black,
                letterSpacing: -0.6,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCard() {
    const compact = kIsWeb;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(compact ? 20 : 16),
        boxShadow: [
          BoxShadow(
            color: compact
                ? const Color(0xFF173B22).withValues(alpha: 0.08)
                : Colors.black.withValues(alpha: 0.1),
            blurRadius: compact ? 24 : 32,
            offset: const Offset(0, compact ? 8 : 4),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(
        compact ? 20 : 16,
        compact ? 12 : 20,
        compact ? 20 : 16,
        compact ? 14 : 24,
      ),
      child: Column(
        mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
        children: [
          Image.asset(
            'assets/images/upload_illustration.webp',
            width: compact ? 76 : 180,
            height: compact ? 76 : 180,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const Icon(
              Icons.cloud_upload_outlined,
              size: 90,
              color: Color(0xFF42A5F5),
            ),
          ),
          const SizedBox(height: compact ? 8 : 16),

          // Download Sample Excel
          _buildDownloadTemplateCard(),
          const SizedBox(height: compact ? 8 : 19),

          // File upload box
          _buildFileUploadArea(),
          const SizedBox(height: compact ? 10 : 24),

          // Submit button
          _buildSubmitButton(),

          if (_result != null) ...[
            const SizedBox(height: compact ? 10 : 20),
            _buildResult(_result!),
          ],
        ],
      ),
    );
  }

  Widget _buildDownloadTemplateCard() {
    return GestureDetector(
      onTap: _downloadTemplate,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(kIsWeb ? 10 : 16),
        decoration: BoxDecoration(
          color: kIsWeb ? _webUploadSurface : _lavender,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            // Excel icon in light circle
            Container(
              width: kIsWeb ? 38 : 48,
              height: kIsWeb ? 38 : 48,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.7),
                shape: BoxShape.circle,
              ),
              child: Center(
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: const Color(0xFF217346),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: const Center(
                    child: Text(
                      'X',
                      style: TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: kIsWeb ? 10 : 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Download Sample Excel',
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Colors.black,
                    ),
                  ),
                  const SizedBox(height: kIsWeb ? 2 : 4),
                  Text(
                    'Click to Download',
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: Colors.black.withValues(alpha: 0.5),
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.download, color: Colors.black, size: kIsWeb ? 20 : 24),
          ],
        ),
      ),
    );
  }

  /// Saves the sample .xlsx (headers `user/uploadCompanyData` reads plus
  /// example rows).
  Future<void> _downloadTemplate() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final saved = await saveXlsxTemplate(
        'company_upload_sample.xlsx',
        companyTemplateHeaders,
        rows: companySampleRows,
      );
      if (!mounted || (saved == null && !kIsWeb)) return;
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Sample Excel saved. Replace the example rows with your companies.',
          ),
          backgroundColor: _green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Could not save the sample Excel: $e'),
          backgroundColor: const Color(0xFFD32F2F),
        ),
      );
    }
  }

  Widget _buildFileUploadArea() {
    return GestureDetector(
      onTap: isUploading ? null : _pickFile,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(
          vertical: kIsWeb ? 10 : 28,
          horizontal: 20,
        ),
        decoration: BoxDecoration(
          color: kIsWeb ? _webUploadSurface : _lavender,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: kIsWeb ? 38 : 48,
              height: kIsWeb ? 38 : 48,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.7),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.cloud_upload_outlined,
                color: Colors.black.withValues(alpha: 0.55),
                size: 24,
              ),
            ),
            const SizedBox(height: kIsWeb ? 6 : 14),
            if (uploadedFileName != null) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.insert_drive_file,
                    color: Color(0xFF217346),
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  if (kIsWeb)
                    SizedBox(
                      width: (MediaQuery.sizeOf(context).width - 200)
                          .clamp(0.0, 420.0)
                          .toDouble(),
                      child: Text(
                        uploadedFileName!,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Colors.black,
                        ),
                      ),
                    )
                  else
                    Flexible(
                      child: Text(
                        uploadedFileName!,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Colors.black,
                        ),
                      ),
                    ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: isUploading ? null : _clearFile,
                    child: const Icon(Icons.close, color: Colors.red, size: 18),
                  ),
                ],
              ),
            ] else ...[
              const Text(
                'Drop your File here',
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Colors.black,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Supports .xlsx',
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: Colors.black.withValues(alpha: 0.5),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _clearFile() {
    setState(() {
      uploadedFileName = null;
      _filePath = null;
      _fileBytes = null;
    });
  }

  Future<void> _pickFile() async {
    try {
      if (widget.pickFileOverride != null) {
        final picked = await widget.pickFileOverride!();
        if (picked == null || !mounted) return;
        setState(() {
          uploadedFileName = picked.name;
          _filePath = picked.path;
          _fileBytes = picked.bytes;
          _result = null;
        });
        return;
      }
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['xlsx'],
        withData: kIsWeb,
      );
      final file = picked?.files.single;
      if (file == null || !mounted) return;
      setState(() {
        uploadedFileName = file.name;
        _filePath = kIsWeb ? null : file.path;
        _fileBytes = file.bytes;
        _result = null;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not open file: $e'),
          backgroundColor: const Color(0xFFD32F2F),
        ),
      );
    }
  }

  Widget _buildSubmitButton() {
    return GestureDetector(
      onTap: isUploading ? null : _submitForm,
      child: Container(
        width: double.infinity,
        height: 47,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF138A2A), _green],
          ),
          borderRadius: BorderRadius.circular(32),
        ),
        child: Center(
          child: isUploading
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2,
                  ),
                )
              : const Text(
                  'Submit',
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    color: Colors.white,
                  ),
                ),
        ),
      ),
    );
  }

  Future<void> _submitForm() async {
    final name = uploadedFileName;
    final messenger = ScaffoldMessenger.of(context);
    if (name == null || (_filePath == null && _fileBytes == null)) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Please choose an .xlsx file first'),
          backgroundColor: Color(0xFFD32F2F),
        ),
      );
      return;
    }
    setState(() {
      isUploading = true;
      _result = null;
    });
    Uint8List? checkBytes = _fileBytes;
    Set<String> existingEmails = const {};
    Set<String> existingMobiles = const {};
    Set<String> existingGsts = const {};
    try {
      if (checkBytes == null && _filePath != null) {
        try {
          checkBytes = widget.readPathBytesOverride != null
              ? await widget.readPathBytesOverride!(_filePath!)
              : Uint8List.fromList(await XFile(_filePath!).readAsBytes());
        } catch (_) {}
      }

      List<String>? activeBranchNames;
      try {
        final active = await ref.read(activeBranchesProvider.future);
        activeBranchNames = [
          for (final b in active)
            if (b.name.trim().isNotEmpty) b.name.trim(),
        ];
      } catch (_) {}

      List<Company> companies =
          ref.read(companiesProvider).valueOrNull ?? const [];
      List<User> users = ref.read(usersListProvider).valueOrNull ?? const [];
      try {
        companies = await ref.refresh(companiesProvider.future);
      } catch (_) {
        if (companies.isEmpty) {
          try {
            companies = await ref.read(companiesProvider.future);
          } catch (_) {}
        }
      }
      try {
        users = await ref.refresh(usersListProvider.future);
      } catch (_) {
        if (users.isEmpty) {
          try {
            users = await ref.read(usersListProvider.future);
          } catch (_) {}
        }
      }
      existingEmails = _collectExistingEmails(companies: companies, users: users);
      existingMobiles = existingMobileNumbers(users: users, companies: companies);
      existingGsts = _collectExistingGsts(companies: companies);

      if (checkBytes != null &&
          activeBranchNames != null &&
          activeBranchNames.isNotEmpty) {
        final invalidBranches = findInvalidBranchesInCompanyWorkbook(
          checkBytes,
          activeBranchNames,
        );
        if (invalidBranches.isNotEmpty) {
          if (!mounted) return;
          setState(() => isUploading = false);
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                'Unknown or inactive branch(es): ${invalidBranches.join(', ')}. Please add or activate them in Branches first.',
              ),
              backgroundColor: const Color(0xFFD32F2F),
            ),
          );
          return;
        }
      }

      if (checkBytes != null) {
        final rows = extractCompanyUploadRows(checkBytes);
        final duplicatesByRow = findDuplicateCompanyFieldsByRow(
          rows,
          existingEmails: existingEmails,
          existingMobiles: existingMobiles,
          existingGsts: existingGsts,
        );
        if (duplicatesByRow.isNotEmpty) {
          final issues = findDuplicateCompanyIssuesInWorkbook(
            checkBytes,
            existingEmails: existingEmails,
            existingMobiles: existingMobiles,
            existingGsts: existingGsts,
          );
          if (!mounted) return;
          final conflictSummary = issues.first;
          setState(() {
            isUploading = false;
            _result = CompanyUploadResult(
              message: conflictSummary,
              added: 0,
              skipped: duplicatesByRow.length,
              errors: issues,
            );
          });
          messenger.showSnackBar(
            SnackBar(
              content: Text(conflictSummary),
              backgroundColor: const Color(0xFFD32F2F),
            ),
          );
          return;
        }
      }

      final uploadBytes = checkBytes != null
          ? normalizeCompanyUploadWorkbook(
              checkBytes,
              activeBranches: activeBranchNames,
            )
          : _fileBytes;

      final rawResult = await ref.read(amcRepositoryProvider).uploadCompanyData(
            path: _filePath,
            bytes: uploadBytes,
            fileName: name,
          );
      final enriched = enrichCompanyUploadOutcome(
        message: rawResult.message,
        added: rawResult.added,
        skipped: rawResult.skipped,
        errors: rawResult.errors,
        xlsxBytes: checkBytes,
        existingEmails: existingEmails,
        existingMobiles: existingMobiles,
        existingGsts: existingGsts,
      );
      final result = CompanyUploadResult(
        message: enriched.message,
        added: enriched.added,
        skipped: enriched.skipped,
        errors: enriched.errors,
      );
      if (result.added > 0) {
        ref.invalidate(companiesProvider);
        ref.invalidate(usersListProvider);
      }
      if (!mounted) return;
      if (result.errors.isEmpty && result.skipped == 0) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Company data uploaded successfully!'),
            backgroundColor: _green,
          ),
        );
        context.pop();
        return;
      }
      setState(() {
        isUploading = false;
        _result = result;
      });
      final hasOnlyDuplicates = result.errors.isNotEmpty &&
          result.errors.every((e) => e.startsWith('Duplicate'));
      final snackColor = (result.skipped > 0 && hasOnlyDuplicates) ||
              (result.skipped > 0 && result.errors.isEmpty)
          ? const Color(0xFFE08600)
          : (result.errors.isNotEmpty ? const Color(0xFFD32F2F) : _green);
      messenger.showSnackBar(
        SnackBar(
          content: Text(result.message),
          backgroundColor: snackColor,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      final rawErr = '$e';
      final enrichedMsg = enrichCompanyUploadErrorMessage(
        rawErr,
        xlsxBytes: checkBytes,
        existingEmails: existingEmails,
        existingMobiles: existingMobiles,
        existingGsts: existingGsts,
      );
      final workbookDupes = checkBytes == null
          ? const <String>[]
          : findDuplicateCompanyIssuesInWorkbook(
              checkBytes,
              existingEmails: existingEmails,
              existingMobiles: existingMobiles,
              existingGsts: existingGsts,
            );
      setState(() {
        isUploading = false;
        if (workbookDupes.isNotEmpty || enrichedMsg != rawErr) {
          _result = CompanyUploadResult(
            message: enrichedMsg,
            added: 0,
            skipped: workbookDupes.length,
            errors: workbookDupes.isNotEmpty ? workbookDupes : [enrichedMsg],
          );
        }
      });
      messenger.showSnackBar(
        SnackBar(
          content: Text(enrichedMsg),
          backgroundColor: const Color(0xFFD32F2F),
        ),
      );
    }
  }

  static Set<String> _collectExistingEmails({
    required List<Company> companies,
    required List<User> users,
  }) {
    final result = <String>{};
    void addEmail(dynamic v) {
      if (v == null) return;
      final trimmed = '$v'.trim().toLowerCase();
      if (trimmed.isNotEmpty) result.add(trimmed);
    }

    for (final u in users) {
      addEmail(u.email);
    }
    for (final c in companies) {
      addEmail(c.email);
      addEmail(c.pocEmail);
      addEmail(c.raw['company_email']);
      addEmail(c.raw['admin_email']);
      addEmail(c.raw['manager_email']);
      for (final client in c.clients) {
        addEmail(client['email']);
      }
    }
    return result;
  }

  static Set<String> _collectExistingGsts({required List<Company> companies}) {
    final result = <String>{};
    for (final c in companies) {
      final gst = (c.gstNumber ?? c.raw['gst_number']?.toString() ?? '')
          .trim()
          .toUpperCase();
      if (gst.isNotEmpty) result.add(gst);
    }
    return result;
  }

  Widget _buildResult(CompanyUploadResult r) {
    Widget stat(String label, int value, Color color) => Expanded(
          child: Column(
            children: [
              Text(
                '$value',
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: Colors.black.withValues(alpha: 0.5),
                ),
              ),
            ],
          ),
        );

    final rowErrors = r.errors.length -
        r.errors.where((e) => e.startsWith('Duplicate')).length;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F7F4),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            r.message,
            style: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: Colors.black,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              stat('Added', r.added, _green),
              stat('Duplicates', r.skipped, const Color(0xFFE08600)),
              stat('Errors', rowErrors, const Color(0xFFD32F2F)),
            ],
          ),
          if (r.errors.isNotEmpty) ...[
            const SizedBox(height: 14),
            for (final e in r.errors)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      e.startsWith('Duplicate')
                          ? Icons.content_copy
                          : Icons.error_outline,
                      size: 15,
                      color: e.startsWith('Duplicate')
                          ? const Color(0xFFE08600)
                          : const Color(0xFFD32F2F),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        e,
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 12,
                          color: Colors.black.withValues(alpha: 0.7),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
