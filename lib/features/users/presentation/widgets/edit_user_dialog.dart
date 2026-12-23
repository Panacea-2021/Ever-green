import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/data/evergreen_repository.dart'
    show RepositoryException, mediaUrl;
import '../../../../core/models/backend_models.dart' as backend;
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/password_generator.dart';
import '../../../../core/utils/validators.dart';
import '../../../../shared/widgets/uploaded_image_preview.dart';
import '../../../auth/domain/models/user_model.dart';
import '../../data/user_provider.dart';

/// Everything the caller needs to persist an edit made in [EditUserDialog].
class EditUserDialogResult {
  const EditUserDialogResult({
    required this.name,
    required this.phone,
    required this.email,
    required this.role,
    required this.companyIds,
    this.designation,
    this.password,
    this.pickedAvatar,
    this.clearAvatar = false,
  });

  final String name;
  final String phone;
  final String email;
  final UserRole role;
  final List<int> companyIds;

  /// Editable access-type / designation text when single-role mode is active.
  final String? designation;

  /// Null when the viewer cannot set passwords or left the field blank.
  final String? password;

  /// Newly picked photo to upload before saving.
  final XFile? pickedAvatar;

  /// True when the existing photo should be removed.
  final bool clearAvatar;
}

/// Edit-user form shown as a dialog. Uses labels above the inputs instead of
/// floating labels, so text can never collide with the field outline, and
/// groups the form into clear sections with consistent spacing.
class EditUserDialog extends StatefulWidget {
  const EditUserDialog({
    super.key,
    required this.userName,
    required this.initialPhone,
    required this.initialEmail,
    required this.initialRole,
    required this.roleChoices,
    required this.companies,
    required this.initialCompanyIds,
    this.initialAccessType,
    this.initialAvatarUrl,
    this.showPassword = false,
    this.existingManagersByCompany = const {},
    this.existingPhones = const {},
    this.imagePickerOverride,
  });

  final String userName;
  final String initialPhone;
  final String initialEmail;
  final UserRole initialRole;
  final List<UserRole> roleChoices;
  final List<backend.Company> companies;
  final Set<int> initialCompanyIds;

  /// Custom initial text for the typable Access Type field (falls back to
  /// `initialRole.label` when null or blank).
  final String? initialAccessType;

  /// Existing profile picture URL, if any.
  final String? initialAvatarUrl;

  /// Super Admin only: show the "set a new password" field.
  final bool showPassword;

  /// Web-only (Super Admin / EG Manager): maps `companyId -> managerName` for
  /// companies that already have another Company Manager assigned.
  final Map<int, String> existingManagersByCompany;

  /// Normalized 10-digit mobile numbers already used by other users/companies.
  final Set<String> existingPhones;

  /// Optional test hook overriding camera/gallery selection.
  final Future<XFile?> Function(ImageSource source)? imagePickerOverride;

  @override
  State<EditUserDialog> createState() => _EditUserDialogState();
}

class _EditUserDialogState extends State<EditUserDialog> {
  late final TextEditingController _name =
      TextEditingController(text: widget.userName);
  late final TextEditingController _phone =
      TextEditingController(text: widget.initialPhone);
  late final TextEditingController _email =
      TextEditingController(text: widget.initialEmail);
  final TextEditingController _password = TextEditingController();
  late UserRole _role = widget.initialRole;
  late final TextEditingController _accessType = TextEditingController(
    text: (widget.initialAccessType?.trim().isNotEmpty ?? false)
        ? widget.initialAccessType!.trim()
        : widget.initialRole.label,
  );
  late final TextEditingController _companySearch = TextEditingController();
  late final Set<int> _selectedCompanies = {...widget.initialCompanyIds};
  String _companyQuery = '';
  bool _passwordVisible = true;
  String? _nameError;
  String? _phoneError;
  String? _emailError;
  String? _passwordError;
  String? _accessTypeError;
  String? _companyError;
  XFile? _pickedAvatar;
  bool _clearAvatar = false;
  bool _pickingAvatar = false;
  String? _avatarError;

  /// Super Admin, EG Manager and every service engineer are not assigned to a
  /// company from this form. Company Manager and POC still are.
  bool get _hidesCompanyAssignment => !_role.isClientSide;

  /// Locks Access type only when editing a Super Admin account.
  bool get _locksRoleSelection => widget.initialRole == UserRole.superAdmin;

  /// Company/client logins (single assignable role) show an unlocked typable
  /// Access Type text field instead of a dropdown or locked field.
  bool get _usesTypableAccessType =>
      !_locksRoleSelection &&
      widget.roleChoices.length <= 1 &&
      (widget.roleChoices.isEmpty ||
          widget.roleChoices.contains(widget.initialRole));

  Widget _lockedReadOnlyField({
    required String label,
    required String value,
    Key? fieldKey,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            _fieldLabel(label),
            const SizedBox(width: 6),
            Icon(
              Icons.lock_outline,
              size: 13,
              color: Colors.grey.shade500,
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextFormField(
          key: fieldKey,
          initialValue: value,
          enabled: false,
          readOnly: true,
          style: const TextStyle(
            fontFamily: 'Montserrat',
            fontSize: 14,
            color: Color(0xFF808080),
          ),
          decoration: _inputDecoration().copyWith(
            filled: true,
            fillColor: const Color(0xFFF3F4F6),
            disabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.divider),
            ),
          ),
        ),
      ],
    );
  }

  String _lockedCompanyLabel() {
    if (widget.initialRole.isClientSide || _selectedCompanies.isEmpty) {
      return 'EverGreen';
    }
    final matched = [
      for (final c in widget.companies)
        if (_selectedCompanies.contains(c.id)) c.displayName,
    ];
    return matched.isEmpty ? 'EverGreen' : matched.join(', ');
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    _password.dispose();
    _accessType.dispose();
    _companySearch.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    final phone = _phone.text.trim();
    final email = _email.text.trim();
    final password = widget.showPassword ? _password.text.trim() : '';
    String? companyError;
    if (_role == UserRole.clientAdmin &&
        widget.existingManagersByCompany.isNotEmpty) {
      for (final cid in _selectedCompanies) {
        final existingManager = widget.existingManagersByCompany[cid];
        if (existingManager != null) {
          var companyLabel = 'This company';
          for (final c in widget.companies) {
            if (c.id == cid) {
              companyLabel = c.displayName;
              break;
            }
          }
          companyError =
              '$companyLabel already has a Company Manager ($existingManager). Only one Company Manager is allowed per company.';
          break;
        }
      }
    }
    final normPhone = normalizeMobileDigits(phone);
    final initialNorm = normalizeMobileDigits(widget.initialPhone);
    String? phoneError = Validators.mobileInput(phone, requireComplete: true);
    if (phoneError == null &&
        normPhone != initialNorm &&
        widget.existingPhones.contains(normPhone)) {
      phoneError =
          'Mobile number ($normPhone) already exists. Please use a different mobile number.';
    }
    final typedAccess = _accessType.text.trim();
    final accessTypeError = _usesTypableAccessType && typedAccess.isEmpty
        ? 'Please enter access type'
        : null;
    setState(() {
      _nameError = Validators.personName(name);
      _phoneError = phoneError;
      _emailError = Validators.email(email);
      _passwordError =
          password.isNotEmpty && (password.length < 6 || password.length > 20)
              ? 'Password must be 6 to 20 characters'
              : null;
      _accessTypeError = accessTypeError;
      _companyError = companyError;
    });
    if (_nameError != null ||
        _phoneError != null ||
        _emailError != null ||
        _passwordError != null ||
        _accessTypeError != null ||
        _companyError != null) {
      return;
    }

    Navigator.pop(
      context,
      EditUserDialogResult(
        name: name,
        phone: phone,
        email: email,
        role: _role,
        companyIds: !_role.isClientSide && widget.initialRole.isClientSide
            ? const <int>[]
            : _selectedCompanies.toList(),
        designation: _usesTypableAccessType ? typedAccess : _role.designation,
        password: password.isEmpty ? null : password,
        pickedAvatar: _pickedAvatar,
        clearAvatar: _clearAvatar,
      ),
    );
  }

  String? get _displayAvatarUrl {
    if (_clearAvatar || _pickedAvatar != null) return null;
    final url = mediaUrl(widget.initialAvatarUrl);
    return url.isEmpty ? null : url;
  }

  Future<void> _pickAvatar() async {
    if (_pickingAvatar) return;
    final hasPhoto = _pickedAvatar != null ||
        (!_clearAvatar &&
            (widget.initialAvatarUrl?.trim().isNotEmpty ?? false));
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Profile picture',
          style:
              TextStyle(fontFamily: 'Montserrat', fontWeight: FontWeight.w700),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt, color: AppColors.primary),
              title: const Text('Take photo',
                  style: TextStyle(fontFamily: 'Montserrat')),
              onTap: () => Navigator.pop(ctx, 'camera'),
            ),
            ListTile(
              leading:
                  const Icon(Icons.photo_library, color: AppColors.primary),
              title: const Text(
                'Choose from gallery',
                style: TextStyle(fontFamily: 'Montserrat'),
              ),
              onTap: () => Navigator.pop(ctx, 'gallery'),
            ),
            if (hasPhoto)
              ListTile(
                leading:
                    const Icon(Icons.delete_outline, color: AppColors.error),
                title: const Text(
                  'Remove photo',
                  style: TextStyle(fontFamily: 'Montserrat'),
                ),
                onTap: () => Navigator.pop(ctx, 'remove'),
              ),
          ],
        ),
      ),
    );
    if (choice == null) return;
    if (choice == 'remove') {
      setState(() {
        _pickedAvatar = null;
        _clearAvatar = true;
        _avatarError = null;
      });
      return;
    }
    final source =
        choice == 'camera' ? ImageSource.camera : ImageSource.gallery;
    setState(() {
      _pickingAvatar = true;
      _avatarError = null;
    });
    try {
      final file = await pickValidatedUploadImage(
        source,
        context: context,
        imagePickerOverride: widget.imagePickerOverride,
      );
      if (!mounted) return;
      if (file != null) {
        setState(() {
          _pickedAvatar = file;
          _clearAvatar = false;
          _avatarError = null;
        });
      }
    } on RepositoryException catch (e) {
      if (!mounted) return;
      setState(() => _avatarError = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _avatarError = 'Could not pick image. Please try again.');
    } finally {
      if (mounted) setState(() => _pickingAvatar = false);
    }
  }

  Widget _buildAvatarPicker() {
    Widget child;
    if (_pickedAvatar != null) {
      child = kIsWeb
          ? Image.network(_pickedAvatar!.path, fit: BoxFit.cover)
          : Image.file(File(_pickedAvatar!.path), fit: BoxFit.cover);
    } else if (_displayAvatarUrl != null) {
      child = Image.network(
        _displayAvatarUrl!,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => const Icon(
          Icons.person_outline,
          color: AppColors.primary,
          size: 36,
        ),
      );
    } else {
      child = const Icon(
        Icons.person_outline,
        color: AppColors.primary,
        size: 36,
      );
    }

    return Center(
      child: Column(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: _pickAvatar,
                  borderRadius: BorderRadius.circular(44),
                  child: Container(
                    width: 88,
                    height: 88,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFFF2F7F3),
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.3),
                        width: 2,
                      ),
                    ),
                    child: ClipOval(child: child),
                  ),
                ),
              ),
              Positioned(
                bottom: 0,
                right: 0,
                child: Material(
                  color: AppColors.primary,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: _pickAvatar,
                    child: SizedBox(
                      width: 30,
                      height: 30,
                      child: _pickingAvatar
                          ? const Padding(
                              padding: EdgeInsets.all(7),
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(
                              Icons.camera_alt,
                              color: Colors.white,
                              size: 15,
                            ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            (_pickedAvatar != null || _displayAvatarUrl != null)
                ? 'Change photo'
                : 'Add profile picture',
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondaryLight,
            ),
          ),
          if (_avatarError != null) ...[
            const SizedBox(height: 6),
            Text(
              _avatarError!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: Color(0xFFD32F2F),
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.sizeOf(context);
    // 88 = dialog inset padding (2 x 20) + content padding (2 x 24).
    final contentWidth = (media.width - 88).clamp(260.0, 440.0);

    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
      contentPadding: const EdgeInsets.fromLTRB(24, 18, 24, 0),
      actionsPadding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Row(
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: AppColors.primary.withValues(alpha: 0.10),
            child: const Icon(
              Icons.person_outline,
              color: AppColors.primary,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Update ${widget.userName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _hidesCompanyAssignment
                      ? 'Update contact details and access'
                      : 'Update contact details, access and assignments',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    color: AppColors.textSecondaryLight,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: contentWidth,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildAvatarPicker(),
              const SizedBox(height: 18),
              _sectionLabel('Contact details'),
              const SizedBox(height: 12),
              _field(
                fieldKey: const ValueKey('edit-user-name-field'),
                label: 'Name',
                controller: _name,
                keyboardType: TextInputType.name,
                textCapitalization: TextCapitalization.words,
                hintText: 'Enter full name',
                errorText: _nameError,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r"[a-zA-Z\s.'-]")),
                ],
              ),
              const SizedBox(height: 16),
              _field(
                label: 'Mobile number',
                controller: _phone,
                keyboardType: TextInputType.phone,
                hintText: 'Enter 10-digit mobile number',
                errorText: _phoneError,
                onChanged: (value) {
                  final norm = normalizeMobileDigits(value);
                  final initialNorm =
                      normalizeMobileDigits(widget.initialPhone);
                  String? nextErr = Validators.mobileInput(norm);
                  if (nextErr == null &&
                      norm.length == 10 &&
                      norm != initialNorm &&
                      widget.existingPhones.contains(norm)) {
                    nextErr =
                        'Mobile number ($norm) already exists. Please use a different mobile number.';
                  }
                  if (nextErr != _phoneError) {
                    setState(() => _phoneError = nextErr);
                  }
                },
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(10),
                ],
              ),
              const SizedBox(height: 16),
              _field(
                label: 'Email address',
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                hintText: 'Enter email address',
                errorText: _emailError,
              ),
              if (widget.showPassword) ...[
                const SizedBox(height: 24),
                _sectionLabel('Password'),
                const SizedBox(height: 12),
                StatefulBuilder(
                  builder: (context, fieldState) => _field(
                    label: 'New password',
                    controller: _password,
                    hintText: 'Leave blank to keep the current password',
                    helperText: 'Use 6 to 20 characters.',
                    errorText: _passwordError,
                    obscureText: !_passwordVisible,
                    suffix: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: _passwordVisible
                              ? 'Hide password'
                              : 'Show password',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            _passwordVisible
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                            size: 19,
                          ),
                          onPressed: () => fieldState(
                            () => _passwordVisible = !_passwordVisible,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Generate new password',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.refresh, size: 19),
                          onPressed: () {
                            _password.text = generatePassword();
                            fieldState(() => _passwordVisible = true);
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              _sectionLabel('Access & assignment'),
              const SizedBox(height: 12),
              if (_locksRoleSelection) ...[
                _lockedReadOnlyField(
                  fieldKey: const ValueKey('locked-access-type'),
                  label: 'Access type',
                  value: _role.label,
                ),
              ] else if (_usesTypableAccessType) ...[
                _field(
                  fieldKey: const ValueKey('editable-access-type'),
                  label: 'Access type',
                  controller: _accessType,
                  hintText: 'Enter access type',
                  errorText: _accessTypeError,
                  onChanged: (value) {
                    if (_accessTypeError != null && value.trim().isNotEmpty) {
                      setState(() => _accessTypeError = null);
                    }
                  },
                ),
              ] else ...[
                _fieldLabel('Access type'),
                const SizedBox(height: 8),
                DropdownButtonFormField<UserRole>(
                  initialValue: _role,
                  isExpanded: true,
                  style: const TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 14,
                    color: AppColors.textPrimaryLight,
                  ),
                  decoration: _inputDecoration(hintText: 'Select access type'),
                  items: [
                    for (final role in widget.roleChoices)
                      DropdownMenuItem(
                        value: role,
                        child:
                            Text(role.label, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (role) {
                    if (role != null) {
                      setState(() {
                        _role = role;
                        _companyError = null;
                      });
                    }
                  },
                ),
              ],
              const SizedBox(height: 16),
              if (_hidesCompanyAssignment) ...[
                _lockedReadOnlyField(
                  fieldKey: ValueKey('locked-company-${_role.name}'),
                  label: 'Company',
                  value: _lockedCompanyLabel(),
                ),
              ] else ...[
                _fieldLabel('Assign to company / AMC'),
                const SizedBox(height: 8),
                _companyPicker(),
                if (_companyError != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _companyError!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.error,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          style: TextButton.styleFrom(
            foregroundColor: AppColors.textSecondaryLight,
            textStyle: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          ),
          child: const Text('Update'),
        ),
      ],
    );
  }

  Widget _companyPicker() {
    final query = _companyQuery.trim().toLowerCase();
    final filtered = query.isEmpty
        ? widget.companies
        : widget.companies.where((c) {
            return [c.name, c.branchName, c.location ?? '', c.gstNumber ?? '']
                .any((f) => f.toLowerCase().contains(query));
          }).toList();

    return Material(
      color: const Color(0xFFF8FAF7),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: AppColors.divider),
        borderRadius: BorderRadius.circular(10),
      ),
      child: widget.companies.isEmpty
          ? const Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'No companies available',
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondaryLight,
                ),
              ),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                  child: TextField(
                    controller: _companySearch,
                    onChanged: (v) => setState(() => _companyQuery = v),
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 13.5,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Search company / AMC…',
                      hintStyle: TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 13,
                        color: Colors.grey.shade400,
                      ),
                      prefixIcon: const Icon(Icons.search, size: 18),
                      isDense: true,
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                    ),
                  ),
                ),
                if (filtered.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(14),
                    child: Text(
                      'No companies found',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondaryLight,
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 176),
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const Divider(
                        height: 1,
                        indent: 12,
                        endIndent: 12,
                        color: AppColors.divider,
                      ),
                      itemBuilder: (context, index) {
                        final company = filtered[index];
                        final checked = _selectedCompanies.contains(company.id);
                        final existingManager = _role == UserRole.clientAdmin
                            ? widget.existingManagersByCompany[company.id]
                            : null;
                        final blocked = existingManager != null && !checked;
                        return CheckboxListTile(
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          controlAffinity: ListTileControlAffinity.leading,
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 8),
                          title: Text(
                            company.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              color: blocked ? Colors.grey : null,
                            ),
                          ),
                          subtitle: existingManager != null
                              ? Text(
                                  'Already has Company Manager: $existingManager',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: AppColors.error,
                                  ),
                                )
                              : null,
                          value: checked,
                          onChanged: blocked
                              ? null
                              : (value) => setState(() {
                                    _companyError = null;
                                    if (value == true) {
                                      _selectedCompanies.add(company.id);
                                    } else {
                                      _selectedCompanies.remove(company.id);
                                    }
                                  }),
                        );
                      },
                    ),
                  ),
              ],
            ),
    );
  }

  /// Small caps heading that groups the fields inside the dialog.
  Widget _sectionLabel(String text) => Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(
          text.toUpperCase(),
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
            color: AppColors.textSecondaryLight,
          ),
        ),
      );

  /// Field label drawn above the input so it can never collide with the
  /// outline the way a floating label can.
  Widget _fieldLabel(String text) => Text(
        text,
        style: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: AppColors.textPrimaryLight,
        ),
      );

  InputDecoration _inputDecoration({
    String? hintText,
    String? helperText,
    String? errorText,
    Widget? suffix,
  }) =>
      InputDecoration(
        isDense: true,
        hintText: hintText,
        helperText: helperText,
        errorText: errorText,
        helperMaxLines: 2,
        errorMaxLines: 2,
        suffixIcon: suffix,
        suffixIconConstraints: suffix == null
            ? null
            : const BoxConstraints(minWidth: 0, minHeight: 0),
        filled: true,
        fillColor: const Color(0xFFF8FAF7),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.divider),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.divider),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.error, width: 1.5),
        ),
        hintStyle: const TextStyle(fontSize: 13.5, color: AppColors.disabled),
      );

  Widget _field({
    Key? fieldKey,
    required String label,
    required TextEditingController controller,
    TextInputType? keyboardType,
    TextCapitalization textCapitalization = TextCapitalization.none,
    String? hintText,
    String? helperText,
    String? errorText,
    bool obscureText = false,
    Widget? suffix,
    List<TextInputFormatter>? inputFormatters,
    ValueChanged<String>? onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _fieldLabel(label),
        const SizedBox(height: 8),
        TextField(
          key: fieldKey,
          controller: controller,
          keyboardType: keyboardType,
          textCapitalization: textCapitalization,
          obscureText: obscureText,
          inputFormatters: inputFormatters,
          onChanged: onChanged,
          style: const TextStyle(fontSize: 14),
          decoration: _inputDecoration(
            hintText: hintText,
            helperText: helperText,
            errorText: errorText,
            suffix: suffix,
          ),
        ),
      ],
    );
  }
}
