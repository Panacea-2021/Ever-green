import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/auth/permissions.dart';
import '../../../../core/data/evergreen_repository.dart';
import '../../../../core/models/backend_models.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/create_confirmation_poll.dart';
import '../../../../core/utils/password_generator.dart';
import '../../../../core/utils/validators.dart';
import '../../../../features/branches/data/branch_provider.dart';
import '../../../../features/branches/domain/branch.dart';
import '../../../../features/branches/presentation/widgets/branch_picker.dart';
import '../../../../shared/providers/auth_state_provider.dart';
import '../../../../shared/widgets/uploaded_image_preview.dart';
import '../../../../web/widgets/web_form_kit.dart';
import '../../../../web/widgets/web_header_actions.dart';
import '../../../../web/widgets/web_success_toast.dart';
import '../../../audit/data/audit_logger.dart';
import '../../../audit/domain/models/audit_log_entry.dart';
import '../../../users/data/user_provider.dart';
import '../../data/amc_provider.dart';
import '../../domain/models/amc_contract.dart';

class CreateAmcScreen extends ConsumerStatefulWidget {
  /// When provided, the screen runs in "edit" mode: the title reads
  /// "Update Company", the fields are pre-filled from the company, and the
  /// primary button calls `user/updateCompany/:id`.
  /// Keys: `company` ([Company]) and/or `companyId` (int or String).
  final Map<String, dynamic>? editCompany;

  /// Test-only override to exercise the Web layout and validation on VM.
  final bool? isWebOverride;

  /// Optional test hook overriding camera/gallery selection.
  final Future<XFile?> Function(ImageSource source)? imagePickerOverride;

  const CreateAmcScreen({
    super.key,
    this.editCompany,
    @visibleForTesting this.isWebOverride,
    @visibleForTesting this.imagePickerOverride,
  });

  bool get isEdit => editCompany != null;

  @override
  ConsumerState<CreateAmcScreen> createState() => _CreateAmcScreenState();
}

class _CreateAmcScreenState extends ConsumerState<CreateAmcScreen>
    with WebHeaderActionsMixin {
  final _formKey = GlobalKey<FormState>();

  static final RegExp _gstPattern =
      RegExp(r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$');

  /// Company Manager Name: letters, spaces, hyphens, apostrophes only.
  /// Blocks digits/symbols on typing and paste.
  static final TextInputFormatter _managerNameFormatter =
      FilteringTextInputFormatter.allow(RegExp(r"[a-zA-Z\s\-']"));

  static bool _isValidMobile(String value) =>
      Validators.isValidMobileNumber(value);

  // Company Information
  final _companyController = TextEditingController();
  final _companyEmailController = TextEditingController();
  final _gstController = TextEditingController();
  final _addressController = TextEditingController();
  DateTime? _startDate;
  DateTime? _endDate;
  Timer? _pollTimer;

  // Web keeps the integrated selector's AMC default; mobile requires an
  // explicit service classification.
  bool get _isWeb => widget.isWebOverride ?? kIsWeb;

  late CompanyServiceType? _serviceType =
      _isWeb ? CompanyServiceType.amc : null;
  AmcType? _amcType;

  // Dynamic branch selection (persisted as company.branchName)
  String? _selectedBranch;
  String? _legacyBranchName;
  static const List<String> _serviceTypeOptions = [
    'AMC',
    'Non-AMC',
    'Regular',
  ];
  static const List<String> _amcCategoryOptions = ['NC-AMC', 'C-AMC'];
  static const String _serviceTypeHint = 'AMC (AMC / Non-AMC / Regular)';
  bool _serviceTypeSelected = false;

  /// Only AMC companies (including NC/C AMC) carry a contract date range.
  bool get _isAmc => _serviceType == CompanyServiceType.amc;

  /// AMC sub-category shown in the AMC Category dropdown: 'NC AMC' / 'C AMC'
  /// when the company is an AMC and a category is chosen, else null (shows the
  /// placeholder).
  String? get _amcCategoryValue {
    if (_serviceType != CompanyServiceType.amc || _amcType == null) return null;
    return _amcType!.label.replaceAll('-', ' ');
  }

  void _setServiceType(String? value) {
    if (value == null) return;
    setState(() {
      _serviceTypeSelected = true;
      switch (value) {
        case 'AMC':
          _serviceType = CompanyServiceType.amc;
        case 'Non-AMC':
          _serviceType = CompanyServiceType.nonAmc;
          _amcType = null;
          _startDate = null;
          _endDate = null;
        case 'Regular':
          _serviceType = CompanyServiceType.regular;
          _amcType = null;
          _startDate = null;
          _endDate = null;
      }
    });
  }

  void _setAmcCategory(String? value) {
    if (value != AmcType.ncAmc.label && value != AmcType.cAmc.label) return;
    setState(() {
      _serviceTypeSelected = true;
      _serviceType = CompanyServiceType.amc;
      _amcType = value == AmcType.ncAmc.label ? AmcType.ncAmc : AmcType.cAmc;
    });
  }

  /// Main options are AMC / Non-AMC / Regular. Tapping AMC expands NC-AMC and
  /// C-AMC in the same menu (not a second field).
  ///
  /// - `categoryOnly`: AMC Category menu -> NC-AMC / C-AMC only.
  /// - `!categoryOnly && !amcEntry`: AMC dropdown menu -> Non-AMC / Regular only
  ///   (plain AMC lives in the field display, categories in the category dropdown).
  /// - `!categoryOnly && amcEntry`: legacy AMC menu -> AMC (expands to NC-AMC /
  ///   C-AMC) / Non-AMC / Regular.

  void _openServiceTypeMenu({
    required LayerLink link,
    required double fieldWidth,
    double offsetY = 56,
    bool categoryOnly = false,
  }) {
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (overlayContext) {
        return StatefulBuilder(
          builder: (context, setOverlayState) {
            Widget row({
              required String label,
              required VoidCallback onTap,
              bool indent = false,
              bool selected = false,
            }) {
              return InkWell(
                onTap: onTap,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(indent ? 28 : 16, 12, 16, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 14,
                            fontWeight:
                                selected ? FontWeight.w600 : FontWeight.w500,
                            color: Colors.black87,
                          ),
                        ),
                      ),
                      if (selected)
                        const Icon(
                          Icons.check,
                          size: 18,
                          color: Color(0xFF106220),
                        ),
                    ],
                  ),
                ),
              );
            }

            void pick(String value) {
              entry.remove();
              if (categoryOnly) {
                // AMC category pick: NC-AMC / C-AMC only, keeps the AMC type
                // and marks the service type as explicitly chosen.
                setState(() {
                  _serviceTypeSelected = true;
                  _serviceType = CompanyServiceType.amc;
                  _amcType = value == 'NC-AMC' ? AmcType.ncAmc : AmcType.cAmc;
                });
                return;
              }
              _setServiceType(value);
            }

            return Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    onTap: () => entry.remove(),
                    behavior: HitTestBehavior.translucent,
                    child: const SizedBox.expand(),
                  ),
                ),
                CompositedTransformFollower(
                  link: link,
                  showWhenUnlinked: false,
                  offset: Offset(0, offsetY),
                  child: Material(
                    elevation: 8,
                    borderRadius: BorderRadius.circular(12),
                    color: Colors.white,
                    child: SizedBox(
                      width: fieldWidth,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 320),
                        child: ListView(
                          shrinkWrap: true,
                          padding: EdgeInsets.zero,
                          children: [
                            if (!categoryOnly) ...[
                              row(
                                label: 'AMC',
                                selected: _isAmc,
                                onTap: () => pick('AMC'),
                              ),
                              row(
                                label: 'Non-AMC',
                                selected:
                                    _serviceType == CompanyServiceType.nonAmc,
                                onTap: () => pick('Non-AMC'),
                              ),
                              row(
                                label: 'Regular',
                                selected:
                                    _serviceType == CompanyServiceType.regular,
                                onTap: () => pick('Regular'),
                              ),
                            ],
                            if (categoryOnly) ...[
                              row(
                                label: 'NC-AMC',
                                indent: true,
                                selected: _amcType == AmcType.ncAmc,
                                onTap: () => pick('NC-AMC'),
                              ),
                              row(
                                label: 'C-AMC',
                                indent: true,
                                selected: _amcType == AmcType.cAmc,
                                onTap: () => pick('C-AMC'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
    Overlay.of(context, rootOverlay: true).insert(entry);
  }

  // Client Details
  final _nameController = TextEditingController();
  final _mobileController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _isPasswordVisible = false;
  bool _sendCredentials = true;
  bool _saving = false;
  final Map<String, String> _webErrors = {};
  final ScrollController _webScrollController = ScrollController();

  /// Newly picked local logo file (uploaded on save).
  XFile? _selectedImage;

  /// Upload of [_selectedImage] started as soon as it was picked, so Save does
  /// not wait for the file transfer.
  Future<String>? _logoUpload;
  XFile? _logoUploadFor;

  /// Logo already stored on the company (edit mode).
  String? _existingLogo;

  Company? _company;
  bool _loadingEditCompany = false;

  @override
  void initState() {
    super.initState();
    if (widget.isEdit) {
      _company = _resolveCompany();
      if (_company != null) {
        _applyEditData();
      } else {
        _loadingEditCompany = true;
        _loadEditCompany();
      }
    } else {
      _passwordController.text = generatePassword();
      _isPasswordVisible = true;
    }
  }

  Future<void> _loadEditCompany() async {
    final id = int.tryParse('${widget.editCompany?['companyId'] ?? ''}');
    if (id == null) {
      if (mounted) setState(() => _loadingEditCompany = false);
      return;
    }
    try {
      final companies = await ref.read(companiesProvider.future);
      Company? found;
      for (final c in companies) {
        if (c.id == id) {
          found = c;
          break;
        }
      }
      if (!mounted) return;
      setState(() {
        _company = found;
        _loadingEditCompany = false;
        if (_company != null) {
          _applyEditData();
        }
      });
    } catch (_) {
      if (mounted) setState(() => _loadingEditCompany = false);
    }
  }

  Company? _resolveCompany() {
    final d = widget.editCompany!;
    final given = d['company'];
    if (given is Company) return given;
    final id = int.tryParse('${d['companyId'] ?? ''}');
    if (id == null) return null;
    final companies = ref.read(companiesProvider).valueOrNull ?? const [];
    for (final c in companies) {
      if (c.id == id) return c;
    }
    return null;
  }

  void _applyEditData() {
    final c = _company;
    if (c == null) return;
    _companyController.text = c.name;
    final existingBranch = c.branchName.trim();
    _selectedBranch = existingBranch.isEmpty ? null : existingBranch;
    _legacyBranchName = existingBranch.isEmpty ? null : existingBranch;
    _companyEmailController.text = c.email;
    _gstController.text = c.gstNumber ?? '';
    _addressController.text = c.location ?? '';
    _nameController.text =
        c.managerName.isNotEmpty ? c.managerName : (c.poc?.name ?? '');
    _mobileController.text =
        c.managerPhone.isNotEmpty ? c.managerPhone : (c.poc?.phone ?? '');
    _emailController.text = c.pocEmail ?? '';
    _passwordController.clear();
    _serviceType = c.serviceType ?? (_isWeb ? CompanyServiceType.amc : null);
    _serviceTypeSelected = c.serviceType != null;
    _amcType = c.isAmc ? c.amcType : null;
    _startDate = c.isAmc ? c.amcStartDay : null;
    _endDate = c.isAmc ? c.amcEndDay : null;
    _existingLogo = c.logo ?? c.imageUrl;
    _selectedImage = null;
    _logoUpload = null;
    _logoUploadFor = null;
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _companyController.dispose();
    _companyEmailController.dispose();
    _gstController.dispose();
    _addressController.dispose();
    _nameController.dispose();
    _mobileController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _selectDate(BuildContext context, bool isStartDate) async {
    final now = DateTime.now();
    final current = isStartDate ? _startDate : _endDate;
    final first =
        isStartDate || _startDate == null ? DateTime(2000) : _startDate!;
    var initial = current ?? (isStartDate ? now : (_startDate ?? now));
    if (initial.isBefore(first)) initial = first;
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: DateTime(2100),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: AppColors.primary,
              onPrimary: Colors.white,
              onSurface: Colors.black87,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() {
        if (isStartDate) {
          _startDate = picked;
          if (_endDate != null && _endDate!.isBefore(picked)) _endDate = null;
        } else {
          _endDate = picked;
        }
      });
    }
  }

  String _formatDate(DateTime? date) => date == null ? '' : displayDate(date);

  void _showError(String msg) {
    _showTopNotification(context, message: msg, type: _NotifType.error);
  }

  void _showTopNotification(
    BuildContext ctx, {
    required String message,
    required _NotifType type,
  }) {
    final overlay = Overlay.of(ctx, rootOverlay: true);
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _TopNotification(
        message: message,
        type: type,
        onDismiss: () => entry.remove(),
      ),
    );
    overlay.insert(entry);
  }

  bool get _hasLinkedAdmin =>
      _company?.poc != null ||
      (_company?.managerName.trim().isNotEmpty ?? false) ||
      (_company?.pocEmail?.trim().isNotEmpty ?? false) ||
      (_company?.managerCount ?? 0) > 0;

  /// Mirrors the backend's createCompany / updateCompany validation so the
  /// user gets the message before a round trip.
  String? _validate() {
    final name = _companyController.text.trim();
    final branch = (_selectedBranch ?? '').trim();
    final gst = _gstController.text.trim().toUpperCase();
    final email = _companyEmailController.text.trim();
    final address = _addressController.text.trim();
    final companyNameError = Validators.companyName(name);
    if (companyNameError != null) {
      setState(() {
        _webErrors
          ..clear()
          ..['companyName'] = companyNameError;
      });
      return companyNameError;
    }
    if (branch.isEmpty) return 'Please enter branch name';
    if (email.isNotEmpty && Validators.email(email) != null) {
      return 'Please enter a valid company email';
    }
    if (gst.isEmpty) return 'Please enter GST number';
    if (!_gstPattern.hasMatch(gst)) {
      return 'Please enter a valid GST number';
    }
    final dupGst = _duplicateGstError();
    if (dupGst != null) {
      setState(() {
        _webErrors
          ..clear()
          ..['gst'] = dupGst;
      });
      return dupGst;
    }
    if (address.isEmpty) return 'Please enter company address';

    final shouldValidateAmcFields = (_serviceTypeSelected ||
            _amcType != null ||
            _startDate != null ||
            _endDate != null) &&
        _isAmc;
    if (shouldValidateAmcFields) {
      if (_amcType == null) return 'Please select AMC category';
      if (_startDate == null) return 'Please select start date';
      if (_endDate == null) return 'Please select end date';
      if (!_endDate!.isAfter(_startDate!)) {
        return 'End date must be after the start date';
      }
    } else if (_isAmc &&
        _startDate != null &&
        _endDate != null &&
        !_endDate!.isAfter(_startDate!)) {
      return 'End date must be after the start date';
    }

    final dupEmails = _duplicateEmailErrors();
    if (dupEmails.containsKey('companyEmail')) {
      setState(() {
        _webErrors
          ..clear()
          ..addAll(dupEmails);
      });
      return dupEmails['companyEmail'];
    }

    final mgrErrors = _managerFieldErrors();
    if (mgrErrors.isNotEmpty) {
      setState(() {
        _webErrors
          ..clear()
          ..addAll(mgrErrors);
      });
      return mgrErrors.values.first;
    }
    if (dupEmails.isNotEmpty) {
      setState(() {
        _webErrors
          ..clear()
          ..addAll(dupEmails);
      });
      return dupEmails.values.first;
    }
    return null;
  }

  /// Checks whether Company Email and Company Manager Email match each other,
  /// or whether either email collides with an existing company or user in the
  /// loaded caches so the user knows which email field is conflicting before submitting.
  Map<String, String> _duplicateEmailErrors() {
    final errors = <String, String>{};
    final companyEmail = _companyEmailController.text.trim();
    final mgrEmail = _emailController.text.trim();
    final normalizedCompanyEmail = companyEmail.toLowerCase();
    final normalizedMgrEmail = mgrEmail.toLowerCase();

    final currentCompanyId = _company?.id;
    final currentPocId = _company?.poc?.id;
    final currentCompanyEmail = (_company?.email ?? '').trim().toLowerCase();
    final currentPocEmail = (_company?.pocEmail ?? '').trim().toLowerCase();

    if (normalizedCompanyEmail.isNotEmpty &&
        normalizedMgrEmail.isNotEmpty &&
        normalizedCompanyEmail == normalizedMgrEmail &&
        Validators.email(companyEmail) == null) {
      final isUnchangedLegacySame = widget.isEdit &&
          currentCompanyEmail == normalizedCompanyEmail &&
          currentPocEmail == normalizedMgrEmail;
      if (!isUnchangedLegacySame) {
        final msg =
            'Company Email and Company Manager Email are both the same ($companyEmail). Please enter different emails.';
        errors['companyEmail'] = msg;
        errors['managerEmail'] = msg;
        return errors;
      }
    }

    final companies = ref.read(companiesProvider).valueOrNull ?? const <Company>[];
    final users = ref.read(usersListProvider).valueOrNull ?? const [];

    if (normalizedCompanyEmail.isNotEmpty &&
        Validators.email(companyEmail) == null) {
      final usedByCompany = companies.any(
        (c) =>
            c.id != currentCompanyId &&
            (c.email.trim().toLowerCase() == normalizedCompanyEmail ||
                (c.pocEmail ?? '').trim().toLowerCase() ==
                    normalizedCompanyEmail),
      );
      final usedByUser = users.any(
        (u) =>
            u.email.trim().toLowerCase() == normalizedCompanyEmail &&
            (currentPocId == null || u.backendId != currentPocId),
      );
      if (usedByCompany || usedByUser) {
        errors['companyEmail'] =
            'Company Email ($companyEmail) already exists. Please enter a different Company Email.';
      }
    }

    if (normalizedMgrEmail.isNotEmpty && Validators.email(mgrEmail) == null) {
      final isUnchangedOwnEmail =
          widget.isEdit && currentPocEmail == normalizedMgrEmail;
      if (!isUnchangedOwnEmail) {
        final usedByCompany = companies.any(
          (c) =>
              c.id != currentCompanyId &&
              ((c.pocEmail ?? '').trim().toLowerCase() == normalizedMgrEmail ||
                  c.email.trim().toLowerCase() == normalizedMgrEmail),
        );
        final usedByUser = users.any(
          (u) =>
              u.email.trim().toLowerCase() == normalizedMgrEmail &&
              (currentPocId == null || u.backendId != currentPocId),
        );
        if (usedByCompany || usedByUser) {
          errors['managerEmail'] =
              'Company Manager Email ($mgrEmail) already exists. Please enter a different Email.';
        }
      }
    }
    return errors;
  }

  String? _duplicateMobileError() {
    final mgrMobile = _mobileController.text.trim();
    if (mgrMobile.isEmpty || !_isValidMobile(mgrMobile)) return null;

    final currentCompanyId = _company?.id;
    final currentPocId = _company?.poc?.id;
    final currentPocPhone = normalizeMobileDigits(
      _company?.poc?.phone ?? _company?.managerPhone ?? '',
    );
    final normalizedTarget = normalizeMobileDigits(mgrMobile);
    if (widget.isEdit &&
        currentPocPhone.isNotEmpty &&
        currentPocPhone == normalizedTarget) {
      return null;
    }

    final companies =
        ref.read(companiesProvider).valueOrNull ?? const <Company>[];
    final users = ref.read(usersListProvider).valueOrNull ?? const [];
    return duplicateMobileConflictMessage(
      phone: mgrMobile,
      users: users,
      companies: companies,
      excludeUserId: currentPocId?.toString(),
      excludeCompanyId: currentCompanyId,
      excludePhone: widget.isEdit ? currentPocPhone : null,
    );
  }

  String? _duplicateGstError() {
    final gst = _gstController.text.trim().toUpperCase();
    if (gst.isEmpty || !_gstPattern.hasMatch(gst)) return null;
    final currentCompanyId = _company?.id;
    final companies =
        ref.read(companiesProvider).valueOrNull ?? const <Company>[];
    final duplicate = companies.any(
      (c) =>
          c.id != currentCompanyId &&
          (c.gstNumber ?? '').trim().toUpperCase() == gst,
    );
    if (!duplicate) return null;
    return 'GST Number ($gst) already exists. Please enter a different GST Number.';
  }

  ({Map<String, String> fieldErrors, String displayMessage})?
      _mapBackendGstError(String raw) {
    final lower = raw.toLowerCase();
    final mentionsGst = lower.contains('gst');
    final mentionsConflict = lower.contains('already') ||
        lower.contains('exists') ||
        lower.contains('duplicate') ||
        lower.contains('unique') ||
        lower.contains('in use');
    if (!mentionsGst || !mentionsConflict) return null;

    final gst = _gstController.text.trim().toUpperCase();
    final fieldMsg = gst.isNotEmpty
        ? 'GST Number ($gst) is already registered. Please enter a different GST Number.'
        : raw;
    return (fieldErrors: {'gst': fieldMsg}, displayMessage: raw);
  }

  ({Map<String, String> fieldErrors, String displayMessage})?
      _mapBackendMobileError(String raw) {
    final lower = raw.toLowerCase();
    final mentionsMobile = lower.contains('mobile') ||
        lower.contains('phone') ||
        lower.contains('contact');
    final mentionsConflict = lower.contains('already') ||
        lower.contains('exists') ||
        lower.contains('duplicate') ||
        lower.contains('registered') ||
        lower.contains('unique') ||
        lower.contains('in use');
    if (!mentionsMobile || !mentionsConflict) return null;

    final mgrMobile = _mobileController.text.trim();
    final msg = mgrMobile.isNotEmpty
        ? 'Mobile number ($mgrMobile) already exists ($raw). Please use a different mobile number.'
        : raw;
    return (fieldErrors: {'managerMobile': msg}, displayMessage: msg);
  }

  ({Map<String, String> fieldErrors, String displayMessage})?
      _mapBackendEmailError(String raw) {
    final lower = raw.toLowerCase();
    if (!lower.contains('email')) return null;

    final companyEmail = _companyEmailController.text.trim();
    final mgrEmail = _emailController.text.trim();
    final normCompany = companyEmail.toLowerCase();
    final normMgr = mgrEmail.toLowerCase();

    final mentionsCompanyEmail =
        lower.contains('company email') || lower.contains('company_email');
    final mentionsManagerEmail = lower.contains('manager') ||
        lower.contains('admin') ||
        lower.contains('poc') ||
        lower.contains('user');

    if (mentionsCompanyEmail && !mentionsManagerEmail) {
      final msg = companyEmail.isNotEmpty
          ? 'Company Email ($companyEmail) is invalid or already exists ($raw).'
          : 'Company Email error: $raw';
      return (fieldErrors: {'companyEmail': msg}, displayMessage: msg);
    }
    if (mentionsManagerEmail && !mentionsCompanyEmail) {
      final msg = mgrEmail.isNotEmpty
          ? 'Company Manager Email ($mgrEmail) is invalid or already exists ($raw).'
          : 'Company Manager Email error: $raw';
      return (fieldErrors: {'managerEmail': msg}, displayMessage: msg);
    }

    if (normCompany.isNotEmpty &&
        lower.contains(normCompany) &&
        normCompany != normMgr) {
      final msg =
          'Company Email ($companyEmail) is invalid or already exists ($raw).';
      return (fieldErrors: {'companyEmail': msg}, displayMessage: msg);
    }
    if (normMgr.isNotEmpty &&
        lower.contains(normMgr) &&
        normMgr != normCompany) {
      final msg =
          'Company Manager Email ($mgrEmail) is invalid or already exists ($raw).';
      return (fieldErrors: {'managerEmail': msg}, displayMessage: msg);
    }

    final cacheMatches = _duplicateEmailErrors();
    if (cacheMatches.isNotEmpty) {
      return (
        fieldErrors: cacheMatches,
        displayMessage: cacheMatches.values.join(' '),
      );
    }

    if (companyEmail.isNotEmpty && mgrEmail.isEmpty) {
      final msg =
          'Company Email ($companyEmail) is invalid or already exists ($raw).';
      return (fieldErrors: {'companyEmail': msg}, displayMessage: msg);
    }
    if (mgrEmail.isNotEmpty && companyEmail.isEmpty) {
      final msg =
          'Company Manager Email ($mgrEmail) is invalid or already exists ($raw).';
      return (fieldErrors: {'managerEmail': msg}, displayMessage: msg);
    }
    if (companyEmail.isNotEmpty && mgrEmail.isNotEmpty) {
      if (normCompany == normMgr) {
        return (
          fieldErrors: {
            'companyEmail':
                'Company Email ($companyEmail) and Company Manager Email cannot use the same existing email ($raw).',
            'managerEmail':
                'Company Manager Email ($mgrEmail) and Company Email cannot use the same existing email ($raw).',
          },
          displayMessage:
              'Company Email and Company Manager Email both use $companyEmail ($raw). Please check which email needs to be changed.',
        );
      }
      return (
        fieldErrors: {
          'companyEmail': 'Check Company Email ($companyEmail): $raw',
          'managerEmail': 'Check Company Manager Email ($mgrEmail): $raw',
        },
        displayMessage:
            '$raw — please check Company Email ($companyEmail) and Company Manager Email ($mgrEmail).',
      );
    }
    return null;
  }

  void _onCompanyNameChanged(String value) {
    final v = value.trim();
    final err = v.isEmpty
        ? null
        : Validators.companyName(
            v,
            emptyMessage: _isWeb
                ? 'Please fill Company Name'
                : 'Please enter company name',
          );
    setState(() {
      if (err != null) {
        _webErrors['companyName'] = err;
      } else {
        _webErrors.remove('companyName');
      }
    });
  }

  void _onManagerNameChanged(String value) {
    final v = value.trim();
    final err = v.isNotEmpty && RegExp(r'\d').hasMatch(v)
        ? 'Name must contain only characters, not numbers'
        : null;
    setState(() {
      if (err != null) {
        _webErrors['managerName'] = err;
      } else {
        _webErrors.remove('managerName');
      }
    });
  }

  void _onManagerMobileChanged(String value) {
    final v = value.trim();
    final err = Validators.mobileInput(v) ??
        (v.length == 10 ? _duplicateMobileError() : null);
    setState(() {
      if (err != null) {
        _webErrors['managerMobile'] = err;
      } else {
        _webErrors.remove('managerMobile');
      }
    });
  }

  void _onEmailsChanged(String _) {
    final dupEmails = _duplicateEmailErrors();
    setState(() {
      if (dupEmails.containsKey('companyEmail')) {
        _webErrors['companyEmail'] = dupEmails['companyEmail']!;
      } else {
        _webErrors.remove('companyEmail');
      }
      if (dupEmails.containsKey('managerEmail')) {
        _webErrors['managerEmail'] = dupEmails['managerEmail']!;
      } else {
        _webErrors.remove('managerEmail');
      }
    });
  }

  Widget _withMobileError(String key, Widget child) {
    final err = _webErrors[key];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        child,
        if (err != null) ...[
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Text(
              err,
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 12,
                color: Color(0xFFD32F2F),
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// Validates Company Manager Details only when the user enters any manager
  /// field (or edits a password). The pre-filled auto-generated create password
  /// alone keeps the section optional, and clearing all manager fields during
  /// edit removes the requirement so the company can still be updated.
  Map<String, String> _managerFieldErrors() {
    final errors = <String, String>{};
    final mgrName = _nameController.text.trim();
    final mgrMobile = _mobileController.text.trim();
    final mgrEmail = _emailController.text.trim();
    final mgrPassword = _passwordController.text.trim();
    final anyManagerInput = mgrName.isNotEmpty ||
        mgrMobile.isNotEmpty ||
        mgrEmail.isNotEmpty ||
        (widget.isEdit && mgrPassword.isNotEmpty);
    if (!anyManagerInput) return errors;

    if (mgrName.isEmpty) {
      errors['managerName'] = 'Please fill Name';
    } else if (RegExp(r'\d').hasMatch(mgrName)) {
      errors['managerName'] = 'Name must contain only characters, not numbers';
    }
    if (mgrMobile.isEmpty) {
      errors['managerMobile'] = 'Please fill Mobile Number';
    } else if (!_isValidMobile(mgrMobile)) {
      errors['managerMobile'] = 'Please enter a valid Mobile Number';
    } else {
      final dupMobile = _duplicateMobileError();
      if (dupMobile != null) errors['managerMobile'] = dupMobile;
    }
    if (mgrEmail.isEmpty) {
      errors['managerEmail'] = 'Please enter Email';
    } else if (Validators.email(mgrEmail) != null) {
      errors['managerEmail'] = 'Please enter a valid Email';
    }
    final passwordRequired = !widget.isEdit || !_hasLinkedAdmin;
    if (passwordRequired && mgrPassword.isEmpty) {
      errors['managerPassword'] = 'Please enter Password';
    } else if (mgrPassword.isNotEmpty &&
        (mgrPassword.length < 6 || mgrPassword.length > 20)) {
      errors['managerPassword'] = 'Password must be 6 to 20 characters';
    }
    return errors;
  }

  void _clearManagerDetails() {
    _nameController.clear();
    _mobileController.clear();
    _emailController.clear();
    _passwordController.clear();
    final dupEmails = _duplicateEmailErrors();
    setState(() {
      _webErrors.remove('managerName');
      _webErrors.remove('managerMobile');
      _webErrors.remove('managerEmail');
      _webErrors.remove('managerPassword');
      if (dupEmails.containsKey('companyEmail')) {
        _webErrors['companyEmail'] = dupEmails['companyEmail']!;
      } else {
        _webErrors.remove('companyEmail');
      }
    });
  }

  Widget _buildClearManagerDetailsButton({Key? buttonKey}) {
    if (!widget.isEdit) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([
        _nameController,
        _mobileController,
        _emailController,
        _passwordController,
      ]),
      builder: (context, _) {
        final hasAny = _nameController.text.isNotEmpty ||
            _mobileController.text.isNotEmpty ||
            _emailController.text.isNotEmpty ||
            _passwordController.text.isNotEmpty;
        if (!hasAny) return const SizedBox.shrink();
        return Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            key: buttonKey,
            onPressed: _clearManagerDetails,
            icon: const Icon(
              Icons.close_rounded,
              size: 16,
              color: Color(0xFFD32F2F),
            ),
            label: const Text(
              'Remove Details',
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Color(0xFFD32F2F),
              ),
            ),
          ),
        );
      },
    );
  }

  /// A new client admin is being created (no POC linked yet), so their
  /// login details can be emailed.
  bool get _offersCredentialsEmail => _company?.poc == null;

  bool get _hasAdminDetails => [
        _nameController,
        _mobileController,
        _emailController,
      ].every((c) => c.text.trim().isNotEmpty);

  bool _validateWebFields() {
    final errors = <String, String>{};

    final name = _companyController.text.trim();
    final branch = (_selectedBranch ?? '').trim();
    final companyEmail = _companyEmailController.text.trim();
    final gst = _gstController.text.trim().toUpperCase();
    final address = _addressController.text.trim();

    final companyNameError = Validators.companyName(
      name,
      emptyMessage: 'Please fill Company Name',
    );
    if (companyNameError != null) errors['companyName'] = companyNameError;
    if (branch.isEmpty) errors['branchName'] = 'Please fill Branch Name';
    if (gst.isEmpty) {
      errors['gst'] = 'Please fill GST Number';
    } else if (!_gstPattern.hasMatch(gst)) {
      errors['gst'] = 'Please enter a valid GST Number';
    } else if (_duplicateGstError() case final dupGst?) {
      errors['gst'] = dupGst;
    }
    if (address.isEmpty) errors['address'] = 'Please fill Company Address';
    if (companyEmail.isNotEmpty && Validators.email(companyEmail) != null) {
      errors['companyEmail'] = 'Please enter a valid Company Email';
    }
    if (_startDate != null &&
        _endDate != null &&
        !_endDate!.isAfter(_startDate!)) {
      errors['endDate'] = 'End Date must be after Start Date';
    }

    final shouldValidateAmcFields = _isAmc &&
        (_serviceTypeSelected ||
            _amcType != null ||
            _startDate != null ||
            _endDate != null);
    if (shouldValidateAmcFields) {
      if (_amcType == null) {
        errors['amcCategory'] = 'Please select AMC Category';
      }
      if (_startDate == null) {
        errors['startDate'] = 'Please select Start Date';
      }
      if (_endDate == null && !errors.containsKey('endDate')) {
        errors['endDate'] = 'Please select End Date';
      }
    }

    errors.addAll(_managerFieldErrors());
    for (final entry in _duplicateEmailErrors().entries) {
      errors.putIfAbsent(entry.key, () => entry.value);
    }

    setState(() {
      _webErrors
        ..clear()
        ..addAll(errors);
    });
    if (errors.isNotEmpty && _webScrollController.hasClients) {
      _webScrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
    return errors.isEmpty;
  }

  Widget _withWebError(
    String key,
    Widget child, {
    bool showBoxBorder = false,
  }) {
    final err = _webErrors[key];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showBoxBorder && err != null)
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: const Color(0xFFD32F2F),
                width: 1.2,
              ),
            ),
            child: child,
          )
        else
          child,
        if (err != null) ...[
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text(
              err,
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 12,
                color: Color(0xFFD32F2F),
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _handleSave() async {
    if (_saving) return;
    if (widget.isEdit && _company == null) {
      _showError('Company not found. Go back and try again.');
      return;
    }
    if (_isWeb && !_validateWebFields()) {
      return;
    }
    final error = _validate();
    if (error != null) {
      _showError(error);
      return;
    }

    setState(() => _saving = true);
    final repo = ref.read(amcRepositoryProvider);
    final company = _companyController.text.trim();
    final branch = (_selectedBranch ?? '').trim();
    final original = _company;

    // On edit, only send client admin fields that changed so an unchanged
    // POC isn't rewritten (and the password stays as-is when left blank).
    String changed(String value, String? before) =>
        original != null && value.trim() == (before ?? '').trim() ? '' : value;

    try {
      String? logo;
      if (_selectedImage != null) {
        logo = await _logoUrlFor(_selectedImage!);
      }

      final webCreate = _isWeb && original == null;
      // The website create form (and edits for legacy companies with no
      // service type) shows AMC as a placeholder until the user picks a type.
      // Don't send that placeholder as a real service type.
      final isPlaceholderAmc = _isAmc &&
          !_serviceTypeSelected &&
          _amcType == null &&
          _startDate == null &&
          _endDate == null;
      final CompanyServiceType? service =
          (_isWeb && isPlaceholderAmc) ? null : _serviceType;
      final bothDates = _startDate != null && _endDate != null;
      final includeAmcFields = service == CompanyServiceType.amc;
      final input = CompanyInput(
        name: company,
        branchName: branch,
        email: _companyEmailController.text,
        gstNumber: _gstController.text,
        address: _addressController.text,
        serviceType: service,
        amcType: includeAmcFields ? _amcType : null,
        startDate: includeAmcFields && bothDates ? _startDate : null,
        endDate: includeAmcFields && bothDates ? _endDate : null,
        logo: logo,
        adminName: changed(_nameController.text, original?.poc?.name),
        adminPhone: changed(_mobileController.text, original?.poc?.phone),
        adminEmail: changed(_emailController.text, original?.pocEmail),
        adminPassword:
            widget.isEdit || _hasAdminDetails ? _passwordController.text : '',
        sendCredentials: !_hasAdminDetails ? false : _sendCredentials,
      );

      final ({Company? company, bool emailSent}) saved;
      if (original != null) {
        saved = await repo.updateCompany(original.id, input);
      } else {
        final targetName = company.toLowerCase();
        final targetBranch = branch.toLowerCase();
        final targetGst = _gstController.text.trim().toUpperCase();
        bool matchesCompany(Company c) {
          if (c.name.trim().toLowerCase() != targetName) return false;
          if (c.branchName.trim().toLowerCase() != targetBranch) return false;
          if (targetGst.isNotEmpty &&
              (c.gstNumber ?? '').trim().toUpperCase() != targetGst) {
            return false;
          }
          return true;
        }

        final cached = ref.read(companiesProvider).valueOrNull;
        final baselineIds = cached?.map((c) => c.id).toSet();
        // Only run background confirmation polling when we have a baseline ID
        // snapshot; otherwise a slow validation failure could match an older row.
        final skipPoll =
            baselineIds == null || cached!.any(matchesCompany);

        saved = await runWithCreateConfirmationPoll<
            ({Company? company, bool emailSent})>(
          alreadyExisted: skipPoll,
          canContinue: () => mounted,
          onTimerChanged: (t) => _pollTimer = t,
          // Each poll refetches the full company list (~2 s) and competes with
          // the create request, so only poll when the response is stalled.
          initialDelay: const Duration(seconds: 6),
          interval: const Duration(seconds: 2),
          submit: () => repo.createCompany(input, omitEmptyOptionals: webCreate),
          checkCreated: () async {
            ref.invalidate(companiesProvider);
            final list = await ref.read(companiesProvider.future);
            for (final c in list) {
              if (baselineIds != null && baselineIds.contains(c.id)) continue;
              if (matchesCompany(c)) {
                return (company: c, emailSent: true);
              }
            }
            return null;
          },
        );
      }
      final emailFailed = _offersCredentialsEmail &&
          _hasAdminDetails &&
          _sendCredentials &&
          !saved.emailSent;
      ref.invalidate(companiesProvider);

      ref.logAudit(
        action: original != null ? AuditAction.updated : AuditAction.created,
        entity: AuditEntity.amc,
        entityName: company,
        details:
            original != null ? 'Company details updated' : 'Branch: $branch',
      );

      final successMsg = (original != null
              ? 'Company updated successfully!'
              : 'Company created successfully.') +
          (emailFailed
              ? ' The login email to the company manager could not be sent.'
              : '');
      if (!mounted) return;
      if (_isWeb && original == null) {
        showWebSuccessToast(context, successMsg);
        if (context.canPop()) {
          context.pop('created');
        } else {
          context.go(Routes.amcs);
        }
        return;
      }
      _showTopNotification(
        context,
        message: successMsg,
        type: emailFailed ? _NotifType.warning : _NotifType.success,
      );
      if (mounted) {
        try {
          if (context.canPop()) {
            context.pop(true);
          } else {
            context.go(Routes.amcs);
          }
        } catch (_) {
          context.go(Routes.amcs);
        }
      }
    } catch (e) {
      if (mounted) {
        final mappedEmail = _mapBackendEmailError('$e');
        final mappedMobile = _mapBackendMobileError('$e');
        final mappedGst = _mapBackendGstError('$e');
        final mapped = mappedEmail ?? mappedMobile ?? mappedGst;
        setState(() {
          _saving = false;
          if (mapped != null) {
            _webErrors
              ..clear()
              ..addAll(mapped.fieldErrors);
          }
        });
        _showError(mapped?.displayMessage ?? '$e');
      }
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final file = await pickValidatedUploadImage(
        source,
        context: context,
        imagePickerOverride: widget.imagePickerOverride,
      );
      if (file == null || !mounted) return;
      if (mounted) {
        setState(() {
          _selectedImage = file;
          _webErrors.remove('companyImage');
        });
        _logoUploadFor = file;
        _logoUpload = ref.read(amcRepositoryProvider).uploadLogo(file)
          ..ignore();
      }
    } on RepositoryException catch (e) {
      if (mounted) {
        setState(() => _webErrors['companyImage'] = e.message);
        _showError(e.message);
      }
    } catch (e) {
      if (mounted) {
        _showError(
          source == ImageSource.camera
              ? 'Could not open camera: $e'
              : 'Could not pick image: $e',
        );
      }
    }
  }

  /// The uploaded URL for [file], reusing the upload started when it was
  /// picked and retrying once if that attempt failed.
  Future<String> _logoUrlFor(XFile file) async {
    final pending = identical(_logoUploadFor, file) ? _logoUpload : null;
    if (pending != null) {
      try {
        return await pending;
      } catch (_) {}
    }
    final retry = ref.read(amcRepositoryProvider).uploadLogo(file);
    _logoUploadFor = file;
    _logoUpload = retry..ignore();
    return retry;
  }

  void _removeCompanyImage() {
    _logoUpload = null;
    _logoUploadFor = null;
    setState(() {
      _selectedImage = null;
      _existingLogo = null;
      _webErrors.remove('companyImage');
    });
  }

  bool get _hasCompanyImage =>
      _selectedImage != null || (_existingLogo?.trim().isNotEmpty ?? false);

  String? get _existingLogoUrl {
    final raw = _existingLogo?.trim();
    if (raw == null || raw.isEmpty) return null;
    final resolved = mediaUrl(raw);
    return resolved.isEmpty ? null : resolved;
  }

  void _openCompanyImagePreview() {
    if (!_hasCompanyImage) return;
    showUploadedImagePreviewDialog(
      context,
      file: _selectedImage,
      networkUrl: _selectedImage == null ? _existingLogoUrl : null,
      title: 'Company Image',
      onRemove: _removeCompanyImage,
    );
  }

  void _handleImageUpload() {
    if (kIsWeb) {
      showImageUploadDialog(
        context,
        title: 'Upload Company Image',
        onGallery: () => _pickImage(ImageSource.gallery),
        onCamera: () => _pickImage(ImageSource.camera),
      );
      return;
    }
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => Container(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Upload Company Image',
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 20),
            if (!kIsWeb)
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE8F5E9),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.camera_alt, color: AppColors.primary),
                ),
                title: const Text(
                  'Take Photo',
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontWeight: FontWeight.w500,
                  ),
                ),
                onTap: () {
                  Navigator.pop(context);
                  _pickImage(ImageSource.camera);
                },
              ),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFE8F5E9),
                  borderRadius: BorderRadius.circular(10),
                ),
                child:
                    const Icon(Icons.photo_library, color: AppColors.primary),
              ),
              title: const Text(
                'Choose from Gallery',
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontWeight: FontWeight.w500,
                ),
              ),
              onTap: () {
                Navigator.pop(context);
                _pickImage(ImageSource.gallery);
              },
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isEdit) {
      // Keep companiesProvider alive while Create is open so confirmation
      // polling always has an accurate baseline ID snapshot.
      ref.watch(companiesProvider);
      ref.watch(usersListProvider);
    }
    if (_isWeb) return _webBuild();
    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        backgroundColor: Colors.white,
        resizeToAvoidBottomInset: true,
        body: Stack(
          children: [
            // Faint background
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
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          children: [
                            _buildCompanyInfoCard(),
                            const SizedBox(height: 20),
                            _buildClientDetailsCard(),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: _buildBottomButtons(),
      ),
    );
  }

  static const double _webMaxWidth = double.infinity;
  static const Color _webLine = Color(0xFFE2E8E3);
  static const Color _webFieldBorder = Color(0xFFD9E2DB);
  static const Color _webInk = Color(0xFF14201A);

  Widget _webBuild() {
    // Register header title and actions for web
    setPageTitle(widget.isEdit ? 'Update Company' : null);
    final showBulkUpload = !widget.isEdit &&
        Permissions.canBulkUpload(ref.watch(currentUserRoleProvider));
    setHeaderActions([
      if (showBulkUpload)
        WebHeaderAction(
          label: 'Bulk Upload',
          icon: Icons.cloud_upload_outlined,
          onPressed: () => context.push(Routes.uploadAmc),
          isPrimary: false,
        ),
    ]);

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F8F4),
        body: Stack(
          children: [
            Positioned.fill(
              child: Image.asset(
                'assets/images/home_bg.webp',
                fit: BoxFit.cover,
                color: const Color(0xFFF5F8F4).withValues(alpha: 0.9),
                colorBlendMode: BlendMode.srcOver,
                errorBuilder: (_, __, ___) =>
                    Container(color: const Color(0xFFF5F8F4)),
              ),
            ),
            if (_loadingEditCompany)
              const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: Color(0xFF106220)),
                    SizedBox(height: 14),
                    Text(
                      'Loading company details...',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF4B5A50),
                      ),
                    ),
                  ],
                ),
              )
            else
              Form(
                key: _formKey,
                child: SingleChildScrollView(
                  controller: _webScrollController,
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: _webMaxWidth),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _webSection(
                            icon: Icons.apartment,
                            title: 'Company Information',
                            subtitle: 'Provide basic details of the company',
                            children: _webCompanyFields(),
                          ),
                          const SizedBox(height: 24),
                          _webSection(
                            icon: Icons.person_outline,
                            title: 'Company Manager Details',
                            subtitle: 'Enter primary contact details (Optional)',
                            children: _webClientFields(),
                          ),
                          const SizedBox(height: 24),
                          Align(
                            alignment: Alignment.centerRight,
                            child: SizedBox(
                              height: 48,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: const Color(0xFF106220),
                                  borderRadius: BorderRadius.circular(14),
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(0xFF106220)
                                          .withValues(alpha: 0.32),
                                      blurRadius: 12,
                                      offset: const Offset(0, 5),
                                    ),
                                  ],
                                ),
                                child: Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: _saving ? null : _handleSave,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 24,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            widget.isEdit
                                                ? Icons.check_rounded
                                                : Icons.add_business_outlined,
                                            color: Colors.white,
                                            size: 20,
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            widget.isEdit ? 'Update' : 'Create',
                                            style: const TextStyle(
                                              fontFamily: 'Montserrat',
                                              fontSize: 14,
                                              fontWeight: FontWeight.w700,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _webSection({
    required IconData icon,
    required String title,
    required String subtitle,
    required List<Widget> children,
  }) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _webLine),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(24, 26, 24, 22),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFFE8F4EB), Colors.white],
              ),
              border: Border(bottom: BorderSide(color: _webLine)),
            ),
            child: Column(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: const Color(0xFFCFE3D4)),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF278245).withValues(alpha: 0.15),
                        blurRadius: 14,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Icon(icon, size: 27, color: const Color(0xFF278245)),
                ),
                const SizedBox(height: 14),
                Text(
                  title,
                  style: const TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: _webInk,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: Colors.black.withValues(alpha: 0.45),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 26, 28, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ],
      ),
    );
  }

  Widget _webPair(Widget a, Widget b) {
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth < 560) {
          return Column(children: [a, const SizedBox(height: 18), b]);
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: a),
            const SizedBox(width: 18),
            Expanded(child: b),
          ],
        );
      },
    );
  }

  List<Widget> _webCompanyFields() {
    return [
      _webPair(
        _withWebError(
          'companyName',
          WebForm.labeledField(
            'Company Name *',
            _webField(
              controller: _companyController,
              hint: 'Enter company name',
              icon: Icons.business_outlined,
              hasError: _webErrors.containsKey('companyName'),
              onChanged: _onCompanyNameChanged,
            ),
          ),
        ),
        _withWebError(
          'branchName',
          WebForm.labeledField(
            'Enter Branch Name *',
            _buildWebBranchPicker(
              hasError: _webErrors.containsKey('branchName'),
            ),
          ),
        ),
      ),
      const SizedBox(height: 18),
      _webPair(
        _withWebError(
          'companyEmail',
          WebForm.labeledField(
            'Company Email',
            _webField(
              controller: _companyEmailController,
              hint: 'Enter company email',
              icon: Icons.mail_outline,
              keyboardType: TextInputType.emailAddress,
              hasError: _webErrors.containsKey('companyEmail'),
              onChanged: _onEmailsChanged,
            ),
          ),
        ),
        _withWebError(
          'gst',
          WebForm.labeledField(
            'GST Number *',
            _webField(
              controller: _gstController,
              hint: 'Enter GST number',
              icon: Icons.receipt_long_outlined,
              capitalization: TextCapitalization.characters,
              hasError: _webErrors.containsKey('gst'),
            ),
          ),
        ),
      ),
      const SizedBox(height: 18),
      _withWebError(
        'address',
        WebForm.labeledField(
          'Company Address *',
          _webField(
            controller: _addressController,
            hint: 'Enter company address',
            icon: Icons.location_on_outlined,
            keyboardType: TextInputType.streetAddress,
            hasError: _webErrors.containsKey('address'),
          ),
        ),
      ),
      const SizedBox(height: 18),
      if (!widget.isEdit && !_isAmc)
        WebForm.labeledField(
          'Service Type',
          _withWebError(
            'serviceType',
            _webServiceTypeField(),
            showBoxBorder: true,
          ),
        )
      else
        _webPair(
          WebForm.labeledField(
            'Service Type',
            _withWebError(
              'serviceType',
              _webServiceTypeField(),
              showBoxBorder: true,
            ),
          ),
          WebForm.labeledField(
            'AMC Category',
            _withWebError(
              'amcCategory',
              _webAmcCategoryField(),
              showBoxBorder: true,
            ),
          ),
        ),
      if (_isAmc) ...[
        const SizedBox(height: 18),
        _webPair(
          WebForm.labeledField(
            'Start Date',
            _withWebError(
              'startDate',
              _webDate(
                hint: 'Select start date',
                value: _formatDate(_startDate),
                onTap: () => _selectDate(context, true),
              ),
              showBoxBorder: true,
            ),
          ),
          WebForm.labeledField(
            'End Date',
            _withWebError(
              'endDate',
              _webDate(
                hint: 'Select end date',
                value: _formatDate(_endDate),
                onTap: () => _selectDate(context, false),
              ),
              showBoxBorder: true,
            ),
          ),
        ),
      ],
      const SizedBox(height: 22),
      WebForm.labeledField(
        'Company Image',
        _withWebError(
          'companyImage',
          _webUploadArea(),
          showBoxBorder: true,
        ),
      ),
    ];
  }

  List<Widget> _webClientFields() {
    return [
      _webPair(
        _withWebError(
          'managerName',
          WebForm.labeledField(
            'Name',
            _webField(
              key: const ValueKey('create-company-manager-name-field'),
              controller: _nameController,
              hint: 'Enter name',
              icon: Icons.person_outline,
              hasError: _webErrors.containsKey('managerName'),
              onChanged: _onManagerNameChanged,
              inputFormatters: [_managerNameFormatter],
            ),
          ),
        ),
        _withWebError(
          'managerMobile',
          WebForm.labeledField(
            'Mobile Number',
            _webField(
              controller: _mobileController,
              hint: 'Enter 10-digit mobile number',
              icon: Icons.phone_outlined,
              keyboardType: TextInputType.phone,
              hasError: _webErrors.containsKey('managerMobile'),
              onChanged: _onManagerMobileChanged,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(10),
              ],
            ),
          ),
        ),
      ),
      const SizedBox(height: 18),
      _webPair(
        _withWebError(
          'managerEmail',
          WebForm.labeledField(
            'Email',
            _webField(
              controller: _emailController,
              hint: 'Enter email',
              icon: Icons.alternate_email,
              keyboardType: TextInputType.emailAddress,
              hasError: _webErrors.containsKey('managerEmail'),
              onChanged: _onEmailsChanged,
            ),
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            _withWebError(
              'managerPassword',
              WebForm.labeledField(
                'Password',
                _webField(
                  controller: _passwordController,
                  hint: widget.isEdit
                      ? 'Leave blank to keep existing'
                      : 'Enter password',
                  icon: Icons.lock_outline,
                  isPassword: true,
                  hasError: _webErrors.containsKey('managerPassword'),
                ),
              ),
            ),
            TextButton.icon(
              key: const Key('webRegeneratePassword'),
              onPressed: () => setState(() {
                _passwordController.text = generatePassword();
                _isPasswordVisible = true;
              }),
              icon: const Icon(
                Icons.autorenew,
                size: 16,
                color: AppColors.primary,
              ),
              label: const Text(
                'Generate New Password',
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: AppColors.primary,
                ),
              ),
            ),
          ],
        ),
      ),
      _buildClearManagerDetailsButton(
        buttonKey: const Key('webClearManagerDetails'),
      ),
    ];
  }

  TextStyle get _webHintStyle => TextStyle(
        fontFamily: 'Montserrat',
        fontSize: 14.5,
        fontWeight: FontWeight.w500,
        color: Colors.black.withValues(alpha: 0.4),
      );

  static const TextStyle _webValueStyle = TextStyle(
    fontFamily: 'Montserrat',
    fontSize: 14.5,
    fontWeight: FontWeight.w500,
    color: _webInk,
  );

  BoxDecoration get _webBoxDecoration => BoxDecoration(
        color: const Color(0xFFFAFCFA),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _webFieldBorder),
      );

  Widget _webIcon(IconData icon) =>
      Icon(icon, size: 20, color: const Color(0xFF278245));

  Widget _webField({
    Key? key,
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    TextInputType keyboardType = TextInputType.text,
    bool isPassword = false,
    TextCapitalization capitalization = TextCapitalization.none,
    List<TextInputFormatter>? inputFormatters,
    bool hasError = false,
    ValueChanged<String>? onChanged,
  }) {
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: color, width: width),
        );
    const errorRed = Color(0xFFD32F2F);
    return TextField(
      key: key,
      controller: controller,
      keyboardType: keyboardType,
      textCapitalization: capitalization,
      obscureText: isPassword && !_isPasswordVisible,
      inputFormatters: inputFormatters,
      onChanged: onChanged,
      cursorColor: AppColors.primary,
      textAlignVertical: TextAlignVertical.center,
      style: _webValueStyle,
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: const Color(0xFFFAFCFA),
        hintText: hint,
        hintStyle: _webHintStyle,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
        prefixIcon: _webIcon(icon),
        prefixIconConstraints: const BoxConstraints(minWidth: 46),
        suffixIcon: isPassword
            ? IconButton(
                icon: Icon(
                  _isPasswordVisible
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  color: Colors.black.withValues(alpha: 0.4),
                  size: 20,
                ),
                onPressed: () =>
                    setState(() => _isPasswordVisible = !_isPasswordVisible),
              )
            : null,
        enabledBorder:
            hasError ? border(errorRed, 1.4) : border(_webFieldBorder),
        border: hasError ? border(errorRed, 1.4) : border(_webFieldBorder),
        focusedBorder:
            hasError ? border(errorRed, 1.6) : border(AppColors.primary, 1.5),
      ),
    );
  }

  Widget _webServiceTypeField() {
    final key = GlobalKey();
    final link = LayerLink();
    return CompositedTransformTarget(
      link: link,
      child: Container(
        key: key,
        height: 52,
        padding: const EdgeInsets.only(left: 13, right: 12),
        decoration: _webBoxDecoration,
        child: Row(
          children: [
            _webIcon(Icons.design_services_outlined),
            const SizedBox(width: 12),
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  final box =
                      key.currentContext?.findRenderObject() as RenderBox?;
                  if (box == null || !box.attached) return;
                  _openServiceTypeMenu(
                    link: link,
                    fieldWidth: box.size.width,
                  );
                },
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text.rich(
                    TextSpan(
                      style: _webValueStyle,
                      children: [
                        TextSpan(
                          text: _isAmc
                              ? 'AMC'
                              : (_serviceType?.label ?? _serviceTypeHint),
                          style: !widget.isEdit &&
                                  !_serviceTypeSelected &&
                                  _isAmc &&
                                  _amcType == null
                              ? _webHintStyle
                              : _webValueStyle,
                        ),
                        if (!widget.isEdit &&
                            !_serviceTypeSelected &&
                            _isAmc &&
                            _amcType == null)
                          TextSpan(
                            text: ' (Non-AMC / Regular)',
                            style: _webHintStyle,
                          ),
                      ],
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              color: Colors.black.withValues(alpha: 0.55),
            ),
          ],
        ),
      ),
    );
  }

  List<String> _selectableBranchOptions() {
    final branchesAsync = ref.watch(branchesProvider);
    final companies =
        ref.watch(companiesProvider).valueOrNull ?? const <Company>[];
    final legacy = widget.isEdit ? _legacyBranchName : null;
    return mergeDatabaseBranches(
      allBranches: branchesAsync.valueOrNull ?? const <Branch>[],
      branchesLoaded: branchesAsync.hasValue,
      companies: companies,
      selectedBranch: legacy,
    );
  }

  Future<void> _pickBranch() async {
    final options = _selectableBranchOptions();
    final picked = await showSearchableBranchPicker(
      context,
      ref,
      branches: options,
      selectedBranch: _selectedBranch,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _selectedBranch = picked;
      _webErrors.remove('branchName');
    });
  }

  Widget _buildWebBranchPicker({bool hasError = false}) {
    final options = _selectableBranchOptions();
    final displayBranch = matchManagedBranchName(_selectedBranch, options) ??
        (_selectedBranch?.trim().isNotEmpty == true ? _selectedBranch : null);
    const errorRed = Color(0xFFD32F2F);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const Key('companyBranchDropdown'),
        borderRadius: BorderRadius.circular(14),
        onTap: _pickBranch,
        child: Container(
          height: 52,
          padding: const EdgeInsets.only(left: 13, right: 12),
          decoration: BoxDecoration(
            color: const Color(0xFFFAFCFA),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: hasError ? errorRed : _webFieldBorder,
              width: hasError ? 1.4 : 1,
            ),
          ),
          child: Row(
            children: [
              _webIcon(Icons.account_tree_outlined),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  displayBranch ?? 'Select branch',
                  style: displayBranch == null ? _webHintStyle : _webValueStyle,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                color: Colors.black.withValues(alpha: 0.55),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMobileBranchPicker({bool hasError = false}) {
    final options = _selectableBranchOptions();
    final displayBranch = matchManagedBranchName(_selectedBranch, options) ??
        (_selectedBranch?.trim().isNotEmpty == true ? _selectedBranch : null);
    return Material(
      color: Colors.white,
      elevation: 2,
      shadowColor: Colors.black.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(32),
      child: InkWell(
        key: const Key('companyBranchDropdown'),
        borderRadius: BorderRadius.circular(32),
        onTap: _pickBranch,
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(32),
            border: hasError
                ? Border.all(color: const Color(0xFFD32F2F), width: 1.4)
                : null,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  displayBranch ?? 'Select branch',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: displayBranch == null
                        ? Colors.black.withValues(alpha: 0.4)
                        : Colors.black,
                  ),
                ),
              ),
              Icon(
                Icons.arrow_drop_down,
                color: Colors.black.withValues(alpha: 0.6),
                size: 26,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _webAmcCategoryField() {
    final key = GlobalKey();
    final link = LayerLink();
    return CompositedTransformTarget(
      link: link,
      child: Container(
        key: key,
        height: 52,
        padding: const EdgeInsets.only(left: 13, right: 12),
        decoration: _webBoxDecoration,
        child: Row(
          children: [
            _webIcon(Icons.category_outlined),
            const SizedBox(width: 12),
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  final box =
                      key.currentContext?.findRenderObject() as RenderBox?;
                  if (box == null || !box.attached) return;
                  _openServiceTypeMenu(
                    link: link,
                    fieldWidth: box.size.width,
                    categoryOnly: true,
                  );
                },
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _amcCategoryValue ?? 'AMC Category (NC AMC / C AMC)',
                    style: _amcCategoryValue == null
                        ? _webHintStyle
                        : _webValueStyle,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              color: Colors.black.withValues(alpha: 0.55),
            ),
          ],
        ),
      ),
    );
  }

  Widget _webDropdown({
    required String hint,
    required IconData icon,
    required String? value,
    required List<String> items,
    required ValueChanged<String?> onChanged,
  }) {
    final key = GlobalKey();
    final link = LayerLink();
    final selectedName = value;
    return CompositedTransformTarget(
      link: link,
      child: Container(
        key: key,
        height: 52,
        padding: const EdgeInsets.only(left: 13, right: 12),
        decoration: _webBoxDecoration,
        child: Row(
          children: [
            _webIcon(icon),
            const SizedBox(width: 12),
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: items.isEmpty
                    ? null
                    : () {
                        final renderBox = key.currentContext?.findRenderObject()
                            as RenderBox?;
                        if (renderBox == null || !renderBox.attached) return;
                        final fieldWidth = renderBox.size.width;
                        final overlay = Overlay.of(context, rootOverlay: true);
                        late OverlayEntry oe;
                        oe = OverlayEntry(
                          builder: (_) => Stack(
                            children: [
                              Positioned.fill(
                                child: GestureDetector(
                                  onTap: () => oe.remove(),
                                  behavior: HitTestBehavior.translucent,
                                  child: const SizedBox.expand(),
                                ),
                              ),
                              CompositedTransformFollower(
                                link: link,
                                showWhenUnlinked: false,
                                offset: const Offset(0, 56),
                                child: Material(
                                  elevation: 8,
                                  borderRadius: BorderRadius.circular(12),
                                  child: SizedBox(
                                    width: fieldWidth,
                                    child: ConstrainedBox(
                                      constraints:
                                          const BoxConstraints(maxHeight: 300),
                                      child: ListView(
                                        shrinkWrap: true,
                                        padding: EdgeInsets.zero,
                                        children: [
                                          for (final item in items)
                                            InkWell(
                                              onTap: () {
                                                oe.remove();
                                                onChanged(item);
                                              },
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 16,
                                                  vertical: 12,
                                                ),
                                                child: Text(
                                                  item,
                                                  style: _webValueStyle,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                        overlay.insert(oe);
                      },
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    selectedName ?? hint,
                    style:
                        selectedName == null ? _webHintStyle : _webValueStyle,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _webDate({
    required String hint,
    required String value,
    required VoidCallback onTap,
  }) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _webFieldBorder),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  value.isEmpty ? hint : value,
                  style: value.isEmpty ? _webHintStyle : _webValueStyle,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _webUploadArea() {
    final hasImage = _hasCompanyImage;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: _handleImageUpload,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
          decoration: BoxDecoration(
            color: const Color(0xFFF3F8F4),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFB9D5BF), width: 1.2),
          ),
          child: Row(
            children: [
              if (hasImage)
                RemovableImageThumb(
                  file: _selectedImage,
                  networkUrl: _selectedImage == null ? _existingLogoUrl : null,
                  size: 64,
                  removeButtonKey: const ValueKey('company-image-remove-cross'),
                  onTap: _openCompanyImagePreview,
                  onRemove: _removeCompanyImage,
                )
              else
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFCFE3D4)),
                  ),
                  child: const Icon(
                    Icons.cloud_upload_outlined,
                    color: Color(0xFF278245),
                    size: 26,
                  ),
                ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hasImage
                          ? 'Image Selected'
                          : 'Please upload Company image here',
                      style: const TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: _webInk,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _selectedImage?.name ?? 'Jpg,Png upto 5MB',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: Colors.black.withValues(alpha: 0.5),
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: Color(0xFF278245),
              ),
            ],
          ),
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
          Text(
            widget.isEdit ? 'Update Company' : 'Create Company',
            style: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: Colors.black,
              letterSpacing: -0.6,
            ),
          ),
        ],
      ),
    );
  }

  // Pill-shaped text field with soft shadow (matches Figma)
  Widget _pillField({
    required TextEditingController controller,
    required String hint,
    TextInputType keyboardType = TextInputType.text,
    bool isPassword = false,
    TextCapitalization capitalization = TextCapitalization.none,
    List<TextInputFormatter>? inputFormatters,
    bool hasError = false,
    ValueChanged<String>? onChanged,
  }) {
    final errorBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(32),
      borderSide: const BorderSide(color: Color(0xFFD32F2F), width: 1.5),
    );
    return Material(
      color: Colors.white,
      elevation: 2,
      shadowColor: Colors.black.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(32),
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        textCapitalization: capitalization,
        obscureText: isPassword && !_isPasswordVisible,
        inputFormatters: inputFormatters,
        onChanged: onChanged,
        cursorColor: AppColors.primary,
        textAlignVertical: TextAlignVertical.center,
        style: const TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 15,
          fontWeight: FontWeight.w500,
          color: Colors.black,
        ),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: Colors.white,
          hintText: hint,
          hintStyle: TextStyle(
            fontFamily: 'Montserrat',
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: Colors.black.withValues(alpha: 0.4),
          ),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          suffixIcon: isPassword
              ? IconButton(
                  icon: Icon(
                    _isPasswordVisible
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    color: Colors.black.withValues(alpha: 0.4),
                    size: 20,
                  ),
                  onPressed: () =>
                      setState(() => _isPasswordVisible = !_isPasswordVisible),
                )
              : null,
          enabledBorder: hasError
              ? errorBorder
              : OutlineInputBorder(
                  borderRadius: BorderRadius.circular(32),
                  borderSide: BorderSide.none,
                ),
          focusedBorder: hasError
              ? errorBorder
              : OutlineInputBorder(
                  borderRadius: BorderRadius.circular(32),
                  borderSide:
                      const BorderSide(color: AppColors.primary, width: 1.5),
                ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(32),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }

  // Pill-shaped dropdown matching the text fields.
  Widget _pillDropdown({
    required String hint,
    required String? value,
    required List<String> items,
    required ValueChanged<String?> onChanged,
  }) {
    return Material(
      color: Colors.white,
      elevation: 2,
      shadowColor: Colors.black.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(32),
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: value,
            isExpanded: true,
            borderRadius: BorderRadius.circular(16),
            icon: Icon(
              Icons.keyboard_arrow_down_rounded,
              color: Colors.black.withValues(alpha: 0.55),
            ),
            hint: Text(
              hint,
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: Colors.black.withValues(alpha: 0.4),
              ),
            ),
            items: items
                .map(
                  (e) => DropdownMenuItem<String>(
                    value: e,
                    child: Text(
                      e,
                      style: const TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: Colors.black,
                      ),
                    ),
                  ),
                )
                .toList(),
            onChanged: onChanged,
          ),
        ),
      ),
    );
  }

  // Pill-shaped date field with calendar icon
  Widget _pillDateField({
    required String hint,
    required String value,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Material(
        color: Colors.white,
        elevation: 2,
        shadowColor: Colors.black.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(32),
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          alignment: Alignment.centerLeft,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  value.isEmpty ? hint : value,
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: value.isEmpty
                        ? Colors.black.withValues(alpha: 0.4)
                        : Colors.black,
                  ),
                ),
              ),
              Icon(
                Icons.calendar_month,
                size: 22,
                color: Colors.black.withValues(alpha: 0.55),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCompanyInfoCard() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 32,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
        child: Column(
          children: [
            // Company Icon - Green circle with building icon
            Container(
              width: 51,
              height: 51,
              decoration: const BoxDecoration(
                color: Color(0xFFDCEBDD),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.apartment,
                size: 26,
                color: Color(0xFF278245),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Company Information',
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: Colors.black,
                letterSpacing: -0.54,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Provide basic details of the company',
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: Colors.black.withValues(alpha: 0.4),
                letterSpacing: -0.45,
              ),
            ),
            const SizedBox(height: 22),

            _withMobileError(
              'companyName',
              WebForm.labeledField(
                'Company Name *',
                _pillField(
                  controller: _companyController,
                  hint: 'Enter company name',
                  hasError: _webErrors.containsKey('companyName'),
                  onChanged: _onCompanyNameChanged,
                ),
              ),
            ),
            const SizedBox(height: 16),
            WebForm.labeledField(
              'Enter Branch Name *',
              _buildMobileBranchPicker(
                hasError: _webErrors.containsKey('branchName'),
              ),
            ),
            const SizedBox(height: 16),
            _withMobileError(
              'companyEmail',
              WebForm.labeledField(
                'Company Email',
                _pillField(
                  controller: _companyEmailController,
                  hint: 'Enter company email',
                  keyboardType: TextInputType.emailAddress,
                  hasError: _webErrors.containsKey('companyEmail'),
                  onChanged: _onEmailsChanged,
                ),
              ),
            ),
            const SizedBox(height: 16),
            WebForm.labeledField(
              'GST Number *',
              _pillField(
                controller: _gstController,
                hint: 'Enter GST number',
                capitalization: TextCapitalization.characters,
              ),
            ),
            const SizedBox(height: 16),
            WebForm.labeledField(
              'Company Address *',
              _pillField(
                controller: _addressController,
                hint: 'Enter company address',
                keyboardType: TextInputType.streetAddress,
              ),
            ),
            const SizedBox(height: 16),

            WebForm.labeledField(
              'Service Type',
              _pillDropdown(
                hint: _serviceTypeHint,
                value: _serviceType?.label,
                items: _serviceTypeOptions,
                onChanged: _setServiceType,
              ),
            ),

            // AMC category and contract dates are available only for AMC.
            if (_isAmc) ...[
              const SizedBox(height: 16),
              WebForm.labeledField(
                'AMC Category',
                _pillDropdown(
                  hint: 'Select AMC category (NC-AMC / C-AMC)',
                  value: _amcType?.label,
                  items: _amcCategoryOptions,
                  onChanged: _setAmcCategory,
                ),
              ),
              const SizedBox(height: 16),
              WebForm.labeledField(
                'Start Date',
                _pillDateField(
                  hint: 'Select start date',
                  value: _formatDate(_startDate),
                  onTap: () => _selectDate(context, true),
                ),
              ),
              const SizedBox(height: 16),
              WebForm.labeledField(
                'End Date',
                _pillDateField(
                  hint: 'Select end date',
                  value: _formatDate(_endDate),
                  onTap: () => _selectDate(context, false),
                ),
              ),
            ],
            const SizedBox(height: 16),

            WebForm.labeledField('Company Image', _buildImageUploadArea()),
          ],
        ),
      ),
    );
  }

  Widget _buildClientDetailsCard() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 32,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
        child: Column(
          children: [
            // Client icon - green circle
            Container(
              width: 51,
              height: 51,
              decoration: const BoxDecoration(
                color: Color(0xFFDCEBDD),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.person_outline,
                size: 26,
                color: Color(0xFF278245),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Company Manager Details',
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: Colors.black,
                letterSpacing: -0.54,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Enter primary contact details (Optional)',
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: Colors.black.withValues(alpha: 0.4),
                letterSpacing: -0.45,
              ),
            ),
            const SizedBox(height: 22),

            _withMobileError(
              'managerName',
              WebForm.labeledField(
                'Name',
                _pillField(
                  controller: _nameController,
                  hint: 'Enter name',
                  hasError: _webErrors.containsKey('managerName'),
                  onChanged: _onManagerNameChanged,
                  inputFormatters: [_managerNameFormatter],
                ),
              ),
            ),
            const SizedBox(height: 16),
            _withMobileError(
              'managerMobile',
              WebForm.labeledField(
                'Mobile Number',
                _pillField(
                  controller: _mobileController,
                  hint: 'Enter 10-digit mobile number',
                  keyboardType: TextInputType.phone,
                  hasError: _webErrors.containsKey('managerMobile'),
                  onChanged: _onManagerMobileChanged,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(10),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            _withMobileError(
              'managerEmail',
              WebForm.labeledField(
                'Email',
                _pillField(
                  controller: _emailController,
                  hint: 'Enter email',
                  keyboardType: TextInputType.emailAddress,
                  hasError: _webErrors.containsKey('managerEmail'),
                  onChanged: _onEmailsChanged,
                ),
              ),
            ),
            const SizedBox(height: 16),
            WebForm.labeledField(
              'Password',
              _pillField(
                controller: _passwordController,
                hint: widget.isEdit
                    ? 'Leave blank to keep existing'
                    : 'Enter password',
                isPassword: true,
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                key: const Key('regeneratePassword'),
                onPressed: () => setState(() {
                  _passwordController.text = generatePassword();
                  _isPasswordVisible = true;
                }),
                icon: const Icon(
                  Icons.autorenew,
                  size: 18,
                  color: AppColors.primary,
                ),
                label: const Text(
                  'Generate new password',
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    color: AppColors.primary,
                  ),
                ),
              ),
            ),
            _buildClearManagerDetailsButton(
              buttonKey: const Key('clearManagerDetails'),
            ),
            if (_offersCredentialsEmail)
              Material(
                type: MaterialType.transparency,
                child: CheckboxListTile(
                  key: const Key('sendCredentialsCheckbox'),
                  value: _sendCredentials,
                  onChanged: (v) =>
                      setState(() => _sendCredentials = v ?? false),
                  activeColor: AppColors.primary,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text(
                    'Send the company manager these login details by email',
                    style: TextStyle(fontFamily: 'Montserrat', fontSize: 14),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildImageUploadArea() {
    return GestureDetector(
      onTap: _handleImageUpload,
      child: Container(
        width: double.infinity,
        height: 150,
        decoration: BoxDecoration(
          color: const Color(0xFFEBEDFF),
          borderRadius: BorderRadius.circular(16),
        ),
        child: _hasCompanyImage
            ? Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  RemovableImageThumb(
                    file: _selectedImage,
                    networkUrl:
                        _selectedImage == null ? _existingLogoUrl : null,
                    size: 76,
                    removeButtonKey:
                        const ValueKey('company-image-remove-cross'),
                    onTap: _openCompanyImagePreview,
                    onRemove: _removeCompanyImage,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _selectedImage?.name ?? 'Image Selected',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: Colors.black87,
                    ),
                  ),
                ],
              )
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.06),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: Icon(
                        Icons.cloud_upload_outlined,
                        color: Colors.black.withValues(alpha: 0.55),
                        size: 24,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Please upload Company image here',
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Jpg,Png upto 5MB',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 12,
                      fontWeight: FontWeight.w400,
                      color: Colors.black.withValues(alpha: 0.5),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildBottomButtons() {
    final showBulkUpload = !widget.isEdit &&
        Permissions.canBulkUpload(ref.watch(currentUserRoleProvider));
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      decoration: const BoxDecoration(
        color: Colors.white,
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            if (showBulkUpload) ...[
              Expanded(
                child: GestureDetector(
                  onTap: () => context.push(Routes.uploadAmc),
                  child: Container(
                    height: 46,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(32),
                      border: Border.all(
                        color: const Color(0x80155622),
                        width: 1,
                      ),
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.cloud_upload_outlined,
                          color: Color(0xFF0E501B),
                          size: 18,
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Bulk Upload',
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF0E501B),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
            ],
            // Save Button (gradient)
            Expanded(
              child: GestureDetector(
                onTap: _saving ? null : _handleSave,
                child: Container(
                  height: 46,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF138A2A), Color(0xFF106220)],
                    ),
                    borderRadius: BorderRadius.circular(32),
                  ),
                  child: Center(
                    child: _saving
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
                          )
                        : Text(
                            widget.isEdit ? 'Save' : 'Create',
                            style: const TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                              color: Colors.white,
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _NotifType { success, warning, error }

class _TopNotification extends StatefulWidget {
  const _TopNotification({
    required this.message,
    required this.type,
    required this.onDismiss,
  });

  final String message;
  final _NotifType type;
  final VoidCallback onDismiss;

  @override
  State<_TopNotification> createState() => _TopNotificationState();
}

class _TopNotificationState extends State<_TopNotification>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  )..forward();
  Timer? _dismissTimer;

  @override
  void initState() {
    super.initState();
    _dismissTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) {
        _ctrl.reverse().then((_) {
          if (mounted) widget.onDismiss();
        });
      }
    });
  }

  @override
  void dispose() {
    _dismissTimer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg, IconData icon) = switch (widget.type) {
      _NotifType.success => (
          const Color(0xFF106220),
          Colors.white,
          Icons.check_circle
        ),
      _NotifType.warning => (
          const Color(0xFFF59E0B),
          Colors.white,
          Icons.warning_amber_rounded
        ),
      _NotifType.error => (
          const Color(0xFFD32F2F),
          Colors.white,
          Icons.error_outline
        ),
    };
    return Positioned(
      top: MediaQuery.paddingOf(context).top + 16,
      right: 16,
      child: FadeTransition(
        opacity: _ctrl,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0.2, 0),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOut)),
          child: Material(
            color: bg,
            borderRadius: BorderRadius.circular(12),
            elevation: 6,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 420),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, color: fg, size: 22),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      widget.message,
                      style: TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: fg,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: widget.onDismiss,
                    child: Icon(Icons.close, color: fg, size: 18),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
