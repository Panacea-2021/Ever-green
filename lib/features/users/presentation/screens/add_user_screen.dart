import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/auth/permissions.dart';
import '../../../../core/data/evergreen_repository.dart' as repo;
import '../../../../core/models/backend_models.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/create_confirmation_poll.dart';
import '../../../../core/utils/password_generator.dart';
import '../../../../core/utils/validators.dart';
import '../../../../shared/providers/auth_state_provider.dart';
import '../../../../shared/widgets/uploaded_image_preview.dart';
import '../../../../web/widgets/web_header_actions.dart';
import '../../../../web/widgets/web_success_toast.dart';
import '../../../auth/data/repositories/auth_repository_impl.dart';
import '../../../auth/domain/models/user_model.dart';
import '../../../branches/data/branch_provider.dart';
import '../../../branches/domain/branch.dart';
import '../../../../features/users/data/user_provider.dart';
import '../../data/users_repository.dart';

class AddUserScreen extends ConsumerStatefulWidget {
  const AddUserScreen({
    super.key,
    this.editingUserId,
    this.initialUser,
    @visibleForTesting this.isWebOverride,
    @visibleForTesting this.imagePickerOverride,
  });

  /// Backend user id when this screen edits an existing user. When null the
  /// screen creates a new user (the original Add User flow).
  final String? editingUserId;

  /// Already-loaded user passed from the Users List so the form is populated
  /// immediately. On a page refresh this is null and the user is loaded from
  /// the users provider using [editingUserId].
  final User? initialUser;

  /// Test-only override to exercise the Web layout and Web-only rules on VM.
  final bool? isWebOverride;

  /// Optional test hook overriding camera/gallery selection.
  final Future<XFile?> Function(ImageSource source)? imagePickerOverride;

  @override
  ConsumerState<AddUserScreen> createState() => _AddUserScreenState();
}

class _AddUserScreenState extends ConsumerState<AddUserScreen>
    with WebHeaderActionsMixin {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _mobileController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _companyController = TextEditingController();
  final _addressController = TextEditingController();
  final _locationController = TextEditingController();

  UserRole? _selectedRole;
  int? _selectedCompanyId;
  String? _selectedBranch;
  bool _isPasswordVisible = true;
  bool _sendCredentials = true;
  bool _isSaving = false;
  String? _mobileDuplicateError;
  XFile? _pickedAvatar;

  /// Upload of [_pickedAvatar] started as soon as it was picked, so Save does
  /// not wait for the file transfer.
  Future<String>? _avatarUpload;
  XFile? _avatarUploadFor;
  bool _uploadingAvatar = false;
  String? _avatarError;

  /// Edit-mode state.
  User? _editUser;
  bool _loadingEditUser = false;
  String? _editLoadError;
  bool _prefilledEdit = false;
  String? _existingAvatarUrl;
  bool _clearAvatar = false;
  String? _accessTypeError;

  bool get _isEdit => widget.editingUserId != null;

  User? get _editingUser => _editUser ?? widget.initialUser;

  bool get _locksRoleSelection =>
      _isEdit && _editingUser?.role == UserRole.superAdmin;

  String? get _displayAvatarUrl {
    if (_clearAvatar || _pickedAvatar != null) return null;
    final resolved = repo.mediaUrl(_existingAvatarUrl);
    return resolved.isEmpty ? null : resolved;
  }

  @override
  void initState() {
    super.initState();
    if (_isEdit) {
      final initial = widget.initialUser;
      if (initial != null) {
        _editUser = initial;
        _prefillFromUser(initial);
      } else {
        _loadingEditUser = true;
        _loadEditUser();
      }
    } else {
      _passwordController.text = generatePassword();
    }
  }

  Future<void> _loadEditUser() async {
    final id = widget.editingUserId;
    if (id == null) return;
    try {
      final users = await ref.read(usersListProvider.future);
      if (!mounted) return;
      User? found;
      for (final u in users) {
        if (u.id == id) {
          found = u;
          break;
        }
      }
      if (found == null) {
        setState(() {
          _loadingEditUser = false;
          _editLoadError = 'User could not be found.';
        });
        return;
      }
      setState(() {
        _editUser = found;
        _prefillFromUser(found!);
        _loadingEditUser = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingEditUser = false;
        _editLoadError = 'Could not load user: $e';
      });
    }
  }

  void _prefillFromUser(User user) {
    if (_prefilledEdit) return;
    _prefilledEdit = true;
    _nameController.text = user.name;
    _mobileController.text = user.phone;
    _emailController.text = user.email;
    // Stored passwords are hashes: blank keeps the current password.
    _passwordController.text = '';
    _selectedRole = user.role;
    final designation = user.designation?.trim() ?? '';
    _accessTypeController.text =
        designation.isNotEmpty ? designation : user.role.label;
    _addressController.text = user.address;
    _locationController.text = user.location;
    final branch = user.branchName.trim();
    _selectedBranch = branch.isEmpty ? null : branch;
    if (user.companies.isNotEmpty) {
      final company = user.companies.first;
      _selectedCompanyId = company.id;
      _companyController.text = company.name.isEmpty
          ? ''
          : (company.branchName.isEmpty
              ? company.name
              : '${company.name} - ${company.branchName}');
    } else {
      _selectedCompanyId = null;
      _companyController.clear();
    }
    _existingAvatarUrl = user.profilePictureUrl;
    _clearAvatar = false;
    _pickedAvatar = null;
  }

  Future<String> _uploadAvatar(XFile file) =>
      ref.read(repo.evergreenRepositoryProvider).uploadFile(
            file,
            folderName: 'avatar',
            fromBytes: !kIsWeb,
          );

  /// The uploaded URL for [file], reusing the upload started when it was
  /// picked and retrying once if that attempt failed.
  Future<String> _avatarUrlFor(XFile file) async {
    final pending = identical(_avatarUploadFor, file) ? _avatarUpload : null;
    if (pending != null) {
      try {
        return await pending;
      } catch (_) {}
    }
    final retry = _uploadAvatar(file);
    _avatarUploadFor = file;
    _avatarUpload = retry..ignore();
    return retry;
  }

  String? _duplicateMobileError(
    String phone, {
    List<User>? usersOverride,
  }) {
    final users =
        usersOverride ?? ref.read(usersListProvider).valueOrNull ?? const [];
    final companies =
        ref.read(repo.companiesProvider).valueOrNull ?? const <Company>[];
    return duplicateMobileConflictMessage(
      phone: phone,
      users: users,
      companies: companies,
      excludeUserId: _isEdit ? _editingUser?.id : null,
      excludePhone: _isEdit ? _editingUser?.phone : null,
    );
  }

  void _onMobileChanged(String value) {
    final v = value.trim();
    final nextErr = Validators.mobileInput(v) ??
        (v.length == 10 ? _duplicateMobileError(v) : null);
    if (nextErr != _mobileDuplicateError) {
      setState(() => _mobileDuplicateError = nextErr);
    }
  }

  // Web-only embedded AMC picker state.
  bool _amcPickerOpen = false;
  final TextEditingController _amcSearchController = TextEditingController();
  String _amcQuery = '';
  final GlobalKey _amcCardKey = GlobalKey();
  final FocusNode _amcFocusNode = FocusNode();

  // Web-only embedded Access Type picker state.
  bool _accessTypePickerOpen = false;
  final GlobalKey _accessTypeCardKey = GlobalKey();
  final TextEditingController _accessTypeController = TextEditingController();

  static const Color _green = Color(0xFF106220);

  bool get _isWeb => widget.isWebOverride ?? kIsWeb;

  Timer? _pollTimer;

  void _cancelPollTimer() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  @override
  void dispose() {
    _cancelPollTimer();
    _nameController.dispose();
    _mobileController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _companyController.dispose();
    _addressController.dispose();
    _locationController.dispose();
    _amcSearchController.dispose();
    _amcFocusNode.dispose();
    _accessTypeController.dispose();
    super.dispose();
  }

  /// Opens/closes the AMC search inside the selection card and makes sure the
  /// expanded card is scrolled into view.
  void _toggleAmcPicker() {
    if (_amcPickerOpen) {
      FocusScope.of(context).unfocus();
      setState(() {
        _amcPickerOpen = false;
        _amcQuery = '';
      });
      _amcSearchController.clear();
      return;
    }

    setState(() => _amcPickerOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _amcFocusNode.requestFocus();
      final ctx = _amcCardKey.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 200),
          alignment: 0.05,
        );
      }
    });
  }

  bool _isSingleManagerActor(UserRole actor) =>
      actor == UserRole.superAdmin || actor == UserRole.manager;

  String _companyManagerConflictMessage(String managerName) =>
      'This company already has a Company Manager ($managerName). Only one Company Manager is allowed per company.';

  String? _existingManagerForCompany(
    Company company, {
    String? excludeUserId,
  }) {
    final usersAsync = ref.read(usersListProvider);
    return existingCompanyManagerName(
      company: company,
      users: usersAsync.valueOrNull ?? const <User>[],
      usersLoaded: usersAsync.hasValue,
      excludeUserId: excludeUserId,
    );
  }

  String? _existingManagerForCompanyId(
    int companyId, {
    String? excludeUserId,
  }) {
    final companies =
        ref.read(repo.companiesProvider).valueOrNull ?? const <Company>[];
    Company? target;
    for (final c in companies) {
      if (c.id == companyId) {
        target = c;
        break;
      }
    }
    return _existingManagerForCompany(
      target ?? Company(id: companyId, name: _companyController.text.trim()),
      excludeUserId: excludeUserId,
    );
  }

  List<String> _branchOptions() {
    final branchesAsync = ref.watch(branchesProvider);
    final companies =
        ref.watch(repo.companiesProvider).valueOrNull ?? const <Company>[];
    return mergeDatabaseBranches(
      allBranches: branchesAsync.valueOrNull ?? const <Branch>[],
      branchesLoaded: branchesAsync.hasValue,
      companies: companies,
      selectedBranch: _selectedBranch,
    );
  }

  List<String> _branchOptionsRead() {
    final branchesAsync = ref.read(branchesProvider);
    final companies =
        ref.read(repo.companiesProvider).valueOrNull ?? const <Company>[];
    return mergeDatabaseBranches(
      allBranches: branchesAsync.valueOrNull ?? const <Branch>[],
      branchesLoaded: branchesAsync.hasValue,
      companies: companies,
      selectedBranch: _selectedBranch,
    );
  }

  ({String branch, String address, String location}) _resolvePocDefaults(
    int companyId, {
    required List<Company> companies,
    required List<User> users,
    User? signedInUser,
  }) {
    Company? comp;
    for (final c in companies) {
      if (c.id == companyId) {
        comp = c;
        break;
      }
    }

    User? manager;
    if (signedInUser?.role == UserRole.clientAdmin &&
        (signedInUser!.companies.isEmpty ||
            signedInUser.companies.any((c) => c.id == companyId))) {
      manager = signedInUser;
    } else {
      for (final u in users) {
        if (u.role == UserRole.clientAdmin &&
            u.companies.any((c) => c.id == companyId)) {
          manager = u;
          break;
        }
      }
    }

    String pickFirst(Iterable<String?> candidates) {
      for (final c in candidates) {
        final v = c?.trim() ?? '';
        if (v.isNotEmpty) return v;
      }
      return '';
    }

    final managerCompany = manager?.companies
        .where((c) => c.id == companyId)
        .firstOrNull;
    final rawBranch = pickFirst([
      manager?.branchName,
      managerCompany?.branchName,
      comp?.branchName,
    ]);
    final branch = rawBranch.isEmpty
        ? ''
        : (matchManagedBranchName(rawBranch, _branchOptionsRead()) ?? rawBranch);
    final address = pickFirst([
      manager?.address,
      comp?.raw['address']?.toString(),
      comp?.location,
      manager?.location,
    ]);
    final location = pickFirst([
      manager?.location,
      comp?.raw['city']?.toString(),
      comp?.location,
    ]);
    return (branch: branch, address: address, location: location);
  }

  void _applyPocDefaultsForCompany(
    int companyId, {
    List<Company>? companiesOverride,
    List<User>? usersOverride,
    User? signedInUserOverride,
  }) {
    final companies = companiesOverride ??
        ref.read(repo.companiesProvider).valueOrNull ??
        const <Company>[];
    final users =
        usersOverride ?? ref.read(usersListProvider).valueOrNull ?? const <User>[];
    final signedIn = signedInUserOverride ?? ref.read(currentUserProvider);
    final resolved = _resolvePocDefaults(
      companyId,
      companies: companies,
      users: users,
      signedInUser: signedIn,
    );
    _selectedBranch = resolved.branch.isEmpty ? null : resolved.branch;
    if (_addressController.text != resolved.address) {
      _addressController.text = resolved.address;
    }
    if (_locationController.text != resolved.location) {
      _locationController.text = resolved.location;
    }
  }

  /// Keeps both the display name and the backend company id in the form state
  /// so the selection survives further edits and is sent on save.
  void _selectCompany(Company company) {
    FocusScope.of(context).unfocus();
    setState(() {
      _selectedCompanyId = company.id;
      _companyController.text = company.displayName;
      _amcPickerOpen = false;
      _amcQuery = '';
      if (!_isEdit && _selectedRole == UserRole.client) {
        _applyPocDefaultsForCompany(company.id);
      } else if (!_isEdit && _selectedRole == UserRole.clientAdmin) {
        final companyBranch = company.branchName.trim();
        if (companyBranch.isNotEmpty) {
          _selectedBranch =
              matchManagedBranchName(companyBranch, _branchOptionsRead()) ??
                  companyBranch;
        }
      }
    });
    _amcSearchController.clear();
  }

  /// Opens/closes the Access Type picker inside the selection card.
  void _toggleAccessTypePicker() {
    if (_accessTypePickerOpen) {
      FocusScope.of(context).unfocus();
      setState(() => _accessTypePickerOpen = false);
      return;
    }
    setState(() => _accessTypePickerOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _accessTypeCardKey.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 200),
          alignment: 0.05,
        );
      }
    });
  }

  /// Selects an Access Type, preserving the existing role-change side effects.
  void _selectAccessType(UserRole value) {
    FocusScope.of(context).unfocus();
    setState(() {
      _selectedRole = value;
      _accessTypeController.text = value.label;
      _accessTypeError = null;
      _accessTypePickerOpen = false;
      _amcPickerOpen = false;
      _amcQuery = '';
      _amcSearchController.clear();
      if (!value.isClientSide) {
        _selectedCompanyId = null;
        _companyController.clear();
        if (!_isEdit) {
          _addressController.clear();
          _locationController.clear();
        }
      } else if (!_isEdit &&
          value == UserRole.client &&
          _selectedCompanyId != null) {
        _applyPocDefaultsForCompany(_selectedCompanyId!);
      } else if (!_isEdit && value == UserRole.client) {
        _selectedBranch = null;
        _addressController.clear();
        _locationController.clear();
      }
    });
  }

  /// Roles the picker offers. In edit mode the existing role is always kept
  /// as an option and the web Super Admin role rules match the old edit flow.
  List<UserRole> _roleOptions(UserRole actor) {
    if (!_isEdit) return _creatableRoles(actor);
    final choices = creatableUserRolesFor(
      actor,
      allowSuperAdmin: _isWeb && actor == UserRole.superAdmin,
    ).toList();
    final current = _selectedRole;
    if (current != null && !choices.contains(current)) choices.add(current);
    return choices;
  }

  bool _usesTypableAccessType(UserRole actor) {
    if (!_isEdit || _locksRoleSelection) return false;
    final choices = _roleOptions(actor);
    final current = _selectedRole;
    return choices.length <= 1 &&
        (choices.isEmpty || (current != null && choices.contains(current)));
  }

  Widget _buildAccessTypeField(UserRole actorRole) {
    final options = _roleOptions(actorRole);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          key: _accessTypeCardKey,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _accessTypePickerOpen
                  ? _green
                  : const Color(0xFFDCE5DE),
              width: _accessTypePickerOpen ? 1.5 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                onTap: _isWeb ? _toggleAccessTypePicker : null,
                behavior: HitTestBehavior.opaque,
                child: AbsorbPointer(
                  child: TextFormField(
                    readOnly: true,
                    controller: _accessTypeController,
                    validator: (v) =>
                        _selectedRole == null ? 'Please select access type' : null,
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: Colors.black87,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Access Type',
                      hintStyle: TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                        color: Colors.grey.shade400,
                      ),
                      filled: true,
                      fillColor: kIsWeb ? Colors.white : Colors.grey.shade50,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: kIsWeb ? 14 : 16,
                      ),
                      suffixIcon: Icon(
                        _accessTypePickerOpen
                            ? Icons.close
                            : Icons.keyboard_arrow_down,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ),
                ),
              ),
              if (_isWeb && _accessTypePickerOpen) ...[
                const Divider(height: 1, color: Color(0xFFE6EDE7)),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 240),
                  child: Material(
                    type: MaterialType.transparency,
                    child: ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      itemCount: options.length,
                      itemBuilder: (context, index) {
                        final role = options[index];
                        final isSelected = role == _selectedRole;
                        return ListTile(
                          dense: true,
                          selected: isSelected,
                          selectedTileColor: _green.withValues(alpha: 0.06),
                          title: Text(
                            role.label,
                            style: const TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          trailing: isSelected
                              ? const Icon(
                                  Icons.check_circle,
                                  color: _green,
                                  size: 18,
                                )
                              : null,
                          onTap: () => _selectAccessType(role),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// Only a super admin may create another super admin; EG Manager cannot
  /// create another EG Manager; client admins only manage their company's POCs.
  List<UserRole> _creatableRoles(UserRole actor) => creatableUserRolesFor(actor);

  /// Edit-mode Access Type field for single-role client users: same visual
  /// style as the Add User inputs, but the text is editable as a designation.
  Widget _buildEditAccessTypeField({required bool isWeb}) {
    return TextField(
      key: const ValueKey('editable-access-type'),
      controller: _accessTypeController,
      onChanged: (value) {
        if (_accessTypeError != null && value.trim().isNotEmpty) {
          setState(() => _accessTypeError = null);
        }
      },
      style: const TextStyle(
        fontFamily: 'Montserrat',
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: Colors.black87,
      ),
      decoration: _formInputDecoration('Access type', isWeb: isWeb).copyWith(
        errorText: _accessTypeError,
      ),
    );
  }

  /// Company Manager (client admin) may only create POCs for their own company.
  bool get _isClientAdminActor =>
      ref.read(currentUserRoleProvider) == UserRole.clientAdmin;

  /// Locks Access Type = POC and the actor's company for Company Managers.
  void _applyClientAdminDefaults({
    required User? user,
    required List<Company> companies,
  }) {
    if (!_isClientAdminActor) return;

    _selectedRole = UserRole.client;
    if (_accessTypeController.text != UserRole.client.label) {
      _accessTypeController.text = UserRole.client.label;
    }

    final ownIds = {for (final c in user?.companies ?? const <UserCompany>[]) c.id};
    final scoped = ownIds.isEmpty
        ? companies
        : companies.where((c) => ownIds.contains(c.id)).toList();

    Company? pick;
    if (_selectedCompanyId != null) {
      for (final c in scoped) {
        if (c.id == _selectedCompanyId) {
          pick = c;
          break;
        }
      }
    }
    pick ??= scoped.length == 1 ? scoped.first : null;
    if (pick == null && user?.primaryCompany != null) {
      final primary = user!.primaryCompany!;
      for (final c in scoped) {
        if (c.id == primary.id) {
          pick = c;
          break;
        }
      }
      if (pick == null) {
        _selectedCompanyId = primary.id;
        final label = primary.branchName.isEmpty
            ? primary.name
            : '${primary.name} - ${primary.branchName}';
        if (_companyController.text != label) {
          _companyController.text = label;
        }
        return;
      }
    }
    if (pick != null) {
      _selectedCompanyId = pick.id;
      if (_companyController.text != pick.displayName) {
        _companyController.text = pick.displayName;
      }
    }
    if (_selectedCompanyId != null) {
      _applyPocDefaultsForCompany(
        _selectedCompanyId!,
        companiesOverride: companies,
        usersOverride: const <User>[],
        signedInUserOverride: user,
      );
    }
  }

  /// Read-only field for auto-filled Access Type / Company (client admin / POC).
  Widget _buildLockedValueField(String value, {Key? fieldKey}) {
    return Container(
      key: fieldKey,
      height: kIsWeb ? 48 : 52,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAF8),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFDCE5DE)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: Color(0xFF2E7D32),
              ),
            ),
          ),
          const Icon(Icons.lock_outline, size: 18, color: Color(0xFF2E7D32)),
        ],
      ),
    );
  }

  InputDecoration _formInputDecoration(String hintText, {bool isWeb = true}) {
    return InputDecoration(
      hintText: hintText,
      hintStyle: TextStyle(
        fontFamily: 'Montserrat',
        fontSize: isWeb ? 14 : 13.5,
        fontWeight: FontWeight.w400,
        color: Colors.grey.shade400,
      ),
      errorMaxLines: 2,
      filled: true,
      fillColor: isWeb ? Colors.white : const Color(0xFFF8FAF8),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFDCE5DE)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFDCE5DE)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: _green, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.red, width: 1),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.red, width: 1.5),
      ),
      contentPadding: EdgeInsets.symmetric(
        horizontal: isWeb ? 16 : 14,
        vertical: 14,
      ),
    );
  }

  Widget _buildBranchDropdown(List<String> branchOptions, {required bool isWeb}) {
    final current = _selectedBranch?.trim();
    final matched = matchManagedBranchName(current, branchOptions);
    final effectiveValue = matched ??
        ((current != null && current.isNotEmpty) ? current : null);
    final options = <String>[
      ...branchOptions,
      if (effectiveValue != null &&
          !branchOptions.any(
            (b) => b.toLowerCase() == effectiveValue.toLowerCase(),
          ))
        effectiveValue,
    ];
    return KeyedSubtree(
      key: const Key('addUserBranchDropdown'),
      child: DropdownButtonFormField<String>(
        key: ValueKey('addUserBranch-${effectiveValue ?? ''}'),
        initialValue: effectiveValue,
        isExpanded: true,
        dropdownColor: Colors.white,
        borderRadius: BorderRadius.circular(12),
        style: const TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: Colors.black87,
        ),
        decoration: _formInputDecoration('Select branch', isWeb: isWeb),
        hint: Text(
          options.isEmpty ? 'No branches available' : 'Select branch',
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'Montserrat',
            fontSize: isWeb ? 14 : 13.5,
            color: Colors.grey.shade400,
          ),
        ),
        items: [
          for (final b in options)
            DropdownMenuItem<String>(
              value: b,
              child: Text(b, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (value) => setState(() => _selectedBranch = value),
      ),
    );
  }

  /// Client-side users must belong to an AMC (company); technicians never do.
  bool get _needsCompany => _selectedRole?.isClientSide ?? false;

  /// Company/AMC selection is hidden for Super Admin, EG Manager and
  /// Technician/Service Engineer roles.
  bool get _hideCompanyField =>
      _selectedRole == UserRole.superAdmin ||
      _selectedRole == UserRole.manager ||
      (_selectedRole?.isTechnicianLevel ?? false);

  bool _showBranchField(UserRole actorRole) =>
      actorRole == UserRole.clientAdmin ||
      _selectedRole == UserRole.manager ||
      (_selectedRole?.isTechnicianLevel ?? false) ||
      (_selectedRole?.isClientSide ?? false);

  bool _showAddressLocationFields(UserRole actorRole) =>
      actorRole == UserRole.clientAdmin || (_selectedRole?.isClientSide ?? false);

  bool _isPocLocked(UserRole actorRole) =>
      actorRole == UserRole.clientAdmin || _selectedRole == UserRole.client;

  void _showErrorSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: AppColors.error,
        ),
      );
  }

  void _navigateBackAfterEdit(String message) {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      if (router.canPop()) {
        router.pop(message);
      } else {
        router.go(Routes.usersList);
      }
      return;
    }
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop(message);
      return;
    }
    if (!kIsWeb) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: _green,
          ),
        );
    }
  }

  Future<void> _handleEditSave() async {
    if (_isSaving) return;
    final user = _editingUser;
    if (user == null) {
      _showErrorSnack('User could not be loaded for editing.');
      return;
    }
    final actor = ref.read(currentUserRoleProvider);
    final role = _selectedRole ?? user.role;
    final viewerIsSuperAdmin = actor == UserRole.superAdmin;
    final typableAccess = _usesTypableAccessType(actor);
    final typedAccess = _accessTypeController.text.trim();
    final accessTypeError = typableAccess && typedAccess.isEmpty
        ? 'Please enter access type'
        : null;
    setState(() => _accessTypeError = accessTypeError);
    final formValid = _formKey.currentState?.validate() ?? false;
    if (accessTypeError != null || !formValid) {
      if (role == UserRole.clientAdmin &&
          _isSingleManagerActor(actor) &&
          _selectedCompanyId != null) {
        final existingManager = _existingManagerForCompanyId(
          _selectedCompanyId!,
          excludeUserId: user.id,
        );
        if (existingManager != null) {
          _showErrorSnack(_companyManagerConflictMessage(existingManager));
        }
      }
      return;
    }
    if (role == UserRole.superAdmin && user.role != UserRole.superAdmin) {
      _showErrorSnack('Super Admin cannot be assigned from this form.');
      return;
    }
    if (role != user.role && !_roleOptions(actor).contains(role)) {
      _showErrorSnack('You are not allowed to assign ${role.label} to this user.');
      return;
    }
    if (_needsCompany &&
        (_selectedCompanyId == null || _selectedCompanyId! <= 0)) {
      _showErrorSnack('Please select a company.');
      return;
    }
    if (role == UserRole.clientAdmin &&
        _isSingleManagerActor(actor) &&
        _selectedCompanyId != null) {
      final usersAsync = ref.read(usersListProvider);
      var users = usersAsync.valueOrNull ?? const <User>[];
      var usersLoaded = usersAsync.hasValue;
      if (!usersLoaded) {
        try {
          users = await ref.read(usersListProvider.future);
          usersLoaded = true;
        } catch (_) {}
      }
      if (!mounted) return;
      final companies =
          ref.read(repo.companiesProvider).valueOrNull ?? const <Company>[];
      Company? selectedCompany;
      for (final c in companies) {
        if (c.id == _selectedCompanyId) {
          selectedCompany = c;
          break;
        }
      }
      final existingManager = existingCompanyManagerName(
        company: selectedCompany ??
            Company(
              id: _selectedCompanyId!,
              name: _companyController.text.trim(),
            ),
        users: users,
        usersLoaded: usersLoaded,
        excludeUserId: user.id,
      );
      if (existingManager != null) {
        _formKey.currentState?.validate();
        _showErrorSnack(_companyManagerConflictMessage(existingManager));
        return;
      }
    }
    final usersAsync = ref.read(usersListProvider);
    var cachedUsers = usersAsync.valueOrNull;
    if (cachedUsers == null) {
      try {
        cachedUsers = await ref.read(usersListProvider.future);
      } catch (_) {}
      if (!mounted) return;
    }
    final duplicateMobile = duplicateMobileConflictMessage(
      phone: _mobileController.text.trim(),
      users: cachedUsers ?? const <User>[],
      companies: ref.read(repo.companiesProvider).valueOrNull ?? const <Company>[],
      excludeUserId: user.id,
      excludePhone: user.phone,
    );
    if (duplicateMobile != null) {
      setState(() => _mobileDuplicateError = duplicateMobile);
      _formKey.currentState?.validate();
      _showErrorSnack(duplicateMobile);
      return;
    }

    final password = viewerIsSuperAdmin ? _passwordController.text.trim() : '';
    setState(() => _isSaving = true);
    String? avatarUrl;
    try {
      if (_pickedAvatar != null) {
        avatarUrl = await _avatarUrlFor(_pickedAvatar!);
      } else if (_clearAvatar) {
        avatarUrl = '';
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      _showErrorSnack('Photo upload failed: $e');
      return;
    }
    if (!mounted) return;

    final showBranch = _showBranchField(actor);
    final showAddressLocation = _showAddressLocationFields(actor);
    final newBranch = (_selectedBranch ?? '').trim();
    final newAddress = _addressController.text.trim();
    final newLocation = _locationController.text.trim();
    final branchChanged = showBranch && newBranch != user.branchName.trim();
    final addressChanged =
        showAddressLocation && newAddress != user.address.trim();
    final locationChanged =
        showAddressLocation && newLocation != user.location.trim();

    final initialCompanyIds = [for (final c in user.companies) c.id];
    final initialPrimaryId =
        user.companies.isEmpty ? null : user.companies.first.id;
    List<int> companyIds;
    if (!role.isClientSide && user.role.isClientSide) {
      companyIds = const <int>[];
    } else if (!role.isClientSide) {
      companyIds = initialCompanyIds;
    } else if (initialPrimaryId != null &&
        _selectedCompanyId == initialPrimaryId) {
      companyIds = initialCompanyIds;
    } else if (_selectedCompanyId != null) {
      companyIds = [_selectedCompanyId!];
    } else {
      companyIds = const <int>[];
    }

    final designation = typableAccess ? typedAccess : null;
    final name = _nameController.text.trim();
    final phone = _mobileController.text.trim();
    final email = _emailController.text.trim();

    try {
      final result = await ref.read(usersRepositoryProvider).updateUser(
            user.backendId,
            name: name,
            phone: phone,
            email: email,
            role: role,
            companyIds: companyIds,
            designation: designation,
            password: password.isEmpty ? null : password,
            avatarUrl: avatarUrl,
            branchName: branchChanged ? newBranch : null,
            address: addressChanged ? newAddress : null,
            location: locationChanged ? newLocation : null,
          );
      if (!mounted) return;
      setState(() => _isSaving = false);
      await result.fold(
        (failure) async {
          final lowerMsg = failure.displayMessage.toLowerCase();
          final isPhoneConflict = (lowerMsg.contains('mobile') ||
                  lowerMsg.contains('phone')) &&
              (lowerMsg.contains('already') ||
                  lowerMsg.contains('exists') ||
                  lowerMsg.contains('duplicate') ||
                  lowerMsg.contains('registered'));
          if (isPhoneConflict) {
            setState(() => _mobileDuplicateError = failure.displayMessage);
          }
          _showErrorSnack(failure.displayMessage);
        },
        (message) async {
          final successMessage =
              message.isNotEmpty ? message : 'User updated successfully!';
          if (kIsWeb) {
            showWebSuccessToast(context, successMessage);
          }
          final signedIn = ref.read(currentUserProvider);
          if (signedIn?.id == user.id) {
            final companies =
                ref.read(repo.companiesProvider).valueOrNull ?? const <Company>[];
            ref.read(authStateProvider.notifier).updateUser(
                  signedIn!.copyWith(
                    name: name,
                    phone: phone,
                    email: email,
                    role: role,
                    designation: designation ?? role.designation,
                    profilePictureUrl:
                        avatarUrl ?? signedIn.profilePictureUrl,
                    companies: [
                      for (final company in companies)
                        if (companyIds.contains(company.id))
                          UserCompany(
                            id: company.id,
                            name: company.name,
                            branchName: company.branchName,
                          ),
                    ],
                  ),
                );
            if (signedIn.phone != phone) {
              _showErrorSnack(
                'Mobile number updated. Sign in again with the new number.',
              );
              await ref.read(authRepositoryProvider).logout();
              ref.read(authStateProvider.notifier).logout();
              if (mounted) context.go(Routes.login);
              return;
            }
          }
          ref.invalidate(usersListProvider);
          ref.invalidate(repo.techniciansProvider);
          ref.invalidate(repo.companiesProvider);
          if (!mounted) return;
          _navigateBackAfterEdit(successMessage);
        },
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      _showErrorSnack('$e');
    }
  }

  Future<void> _handleSave() async {
    if (_isSaving) return;
    if (_isEdit) {
      await _handleEditSave();
      return;
    }
    final actor = ref.read(currentUserRoleProvider);
    final role = _selectedRole ?? UserRole.client;
    if (!(_formKey.currentState?.validate() ?? false)) {
      if (_isWeb &&
          role == UserRole.clientAdmin &&
          _isSingleManagerActor(actor) &&
          _selectedCompanyId != null) {
        final existingManager = _existingManagerForCompanyId(_selectedCompanyId!);
        if (existingManager != null) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(_companyManagerConflictMessage(existingManager)),
                backgroundColor: AppColors.error,
              ),
            );
        }
      }
      return;
    }
    if (role == UserRole.superAdmin || !_creatableRoles(actor).contains(role)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            role == UserRole.superAdmin
                ? 'Super Admin cannot be created from this form.'
                : 'You are not allowed to create a ${role.label} user.',
          ),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    if (_needsCompany && (_selectedCompanyId == null || _selectedCompanyId! <= 0)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a company.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    if (_isWeb &&
        role == UserRole.clientAdmin &&
        _isSingleManagerActor(actor) &&
        _selectedCompanyId != null) {
      final usersAsync = ref.read(usersListProvider);
      var users = usersAsync.valueOrNull ?? const <User>[];
      var usersLoaded = usersAsync.hasValue;
      if (!usersLoaded) {
        try {
          users = await ref.read(usersListProvider.future);
          usersLoaded = true;
        } catch (_) {}
      }
      if (!mounted) return;
      final companies =
          ref.read(repo.companiesProvider).valueOrNull ?? const <Company>[];
      Company? selectedCompany;
      for (final c in companies) {
        if (c.id == _selectedCompanyId) {
          selectedCompany = c;
          break;
        }
      }
      final existingManager = existingCompanyManagerName(
        company: selectedCompany ??
            Company(id: _selectedCompanyId!, name: _companyController.text.trim()),
        users: users,
        usersLoaded: usersLoaded,
      );
      if (existingManager != null) {
        _formKey.currentState?.validate();
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(_companyManagerConflictMessage(existingManager)),
              backgroundColor: AppColors.error,
            ),
          );
        return;
      }
    }

    final isClientAdminPocCreate =
        actor == UserRole.clientAdmin && role == UserRole.client;
    final submittedEmail = _emailController.text.trim().toLowerCase();
    // Only check against the list if it is already loaded: fetching it here
    // would hold Save for seconds, and the backend rejects duplicate phones
    // and emails anyway.
    final cachedUsers = ref.read(usersListProvider).valueOrNull;
    final duplicateMobile = _duplicateMobileError(
      _mobileController.text.trim(),
      usersOverride: cachedUsers ?? const <User>[],
    );
    if (duplicateMobile != null) {
      setState(() => _mobileDuplicateError = duplicateMobile);
      _formKey.currentState?.validate();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(duplicateMobile),
            backgroundColor: AppColors.error,
          ),
        );
      return;
    }
    // Without a loaded list there is no baseline, so confirmation polling could
    // match an older account with the same email; skip it in that case.
    final existedBefore = cachedUsers == null ||
        cachedUsers.any((u) => u.email.trim().toLowerCase() == submittedEmail);

    _cancelPollTimer();
    setState(() => _isSaving = true);

    var resolved = false;

    String successMessageFor(String resultCode) {
      if (resultCode == 'poc_created') return 'POC created successfully.';
      if (resultCode == 'email_failed') {
        return 'User created successfully! The login email could not be sent.';
      }
      return 'User created successfully!';
    }

    void completeCreateSuccess(String resultCode) {
      if (resolved || !mounted) return;
      resolved = true;
      _cancelPollTimer();
      ref.invalidate(usersListProvider);
      if (role.isTechnicianLevel) ref.invalidate(repo.techniciansProvider);
      setState(() => _isSaving = false);

      final message = successMessageFor(resultCode);
      if (kIsWeb) {
        showWebSuccessToast(context, message);
      }

      final router = GoRouter.maybeOf(context);
      if (router != null) {
        if (router.canPop()) {
          router.pop(resultCode);
        } else {
          router.go(Routes.usersList);
        }
        return;
      }

      final navigator = Navigator.of(context);
      if (navigator.canPop()) {
        navigator.pop(resultCode);
        return;
      }

      if (!kIsWeb) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(message),
              backgroundColor: _green,
            ),
          );
      }
    }

    final pollResultCode = isClientAdminPocCreate ? 'poc_created' : 'created';
    try {
      final resultCode = await runWithCreateConfirmationPoll<String>(
        alreadyExisted: existedBefore,
        canContinue: () => mounted && !resolved,
        onTimerChanged: (t) => _pollTimer = t,
        // Each poll refetches the full user list (~2 s) and competes with the
        // create request, so only poll when the response is stalled.
        initialDelay: const Duration(seconds: 6),
        interval: const Duration(seconds: 2),
        submit: () async {
          String? avatarUrl;
          if (_pickedAvatar != null) {
            avatarUrl = await _avatarUrlFor(_pickedAvatar!);
          }
          final res = await ref.read(usersRepositoryProvider).createUser(
                name: _nameController.text.trim(),
                phone: _mobileController.text.trim(),
                email: _emailController.text.trim(),
                password: _passwordController.text,
                role: role,
                branchName: (_selectedBranch ?? '').trim(),
                address: _addressController.text.trim(),
                location: _locationController.text.trim(),
                companyIds: _needsCompany && _selectedCompanyId != null
                    ? [_selectedCompanyId!]
                    : const [],
                sendCredentials: _sendCredentials,
                designation: null,
                avatarUrl: avatarUrl,
              );
          return res.fold(
            (failure) => throw repo.FailureException(failure),
            (message) {
              if (isClientAdminPocCreate) return 'poc_created';
              return message.contains('could not be sent')
                  ? 'email_failed'
                  : 'created';
            },
          );
        },
        checkCreated: () async {
          ref.invalidate(usersListProvider);
          final users = await ref.read(usersListProvider.future);
          final found = users.any(
            (u) => u.email.trim().toLowerCase() == submittedEmail,
          );
          return found ? pollResultCode : null;
        },
      );
      completeCreateSuccess(resultCode);
    } on repo.FailureException catch (e) {
      resolved = true;
      _cancelPollTimer();
      if (!mounted) return;
      final lowerMsg = e.failure.displayMessage.toLowerCase();
      final isPhoneConflict = (lowerMsg.contains('mobile') ||
              lowerMsg.contains('phone')) &&
          (lowerMsg.contains('already') ||
              lowerMsg.contains('exists') ||
              lowerMsg.contains('duplicate') ||
              lowerMsg.contains('registered'));
      setState(() {
        _isSaving = false;
        if (isPhoneConflict) {
          _mobileDuplicateError = e.failure.displayMessage;
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.failure.displayMessage),
          backgroundColor: AppColors.error,
        ),
      );
    } catch (e) {
      resolved = true;
      _cancelPollTimer();
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$e'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isEdit && _editUser == null) {
      if (_isWeb) setHeaderActions(const []);
      final Widget body;
      if (_loadingEditUser) {
        body = const Center(
          child: CircularProgressIndicator(color: _green),
        );
      } else {
        body = Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _editLoadError ?? 'User could not be found.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 14,
                    color: Colors.black87,
                  ),
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () {
                    final router = GoRouter.maybeOf(context);
                    if (router != null && router.canPop()) {
                      router.pop();
                    } else if (router != null) {
                      router.go(Routes.usersList);
                    } else if (Navigator.of(context).canPop()) {
                      Navigator.of(context).pop();
                    }
                  },
                  child: const Text('Back to Users'),
                ),
              ],
            ),
          ),
        );
      }
      return Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(child: body),
      );
    }
    ref.listen<AsyncValue<List<User>>>(usersListProvider, (_, next) {
      if (!mounted || next.valueOrNull == null) return;
      if (!_isEdit &&
          _selectedRole == UserRole.client &&
          _selectedCompanyId != null) {
        setState(() {
          _applyPocDefaultsForCompany(
            _selectedCompanyId!,
            usersOverride: next.valueOrNull,
          );
        });
      }
    });
    if (_isWeb) return _buildWebScaffold();

    return Scaffold(
      backgroundColor: const Color(0xFFF6F9F6),
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(),
            Expanded(
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                child: _buildMobileFormCard(),
              ),
            ),
            _buildBottomButtons(),
          ],
        ),
      ),
    );
  }

  Widget _buildWebScaffold() {
    // We are already on the Add User form: hide the Users List "+ Add" button.
    setHeaderActions(const []);
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                    child: SizedBox(
                      width: constraints.maxWidth,
                      child: _buildFormCard(),
                    ),
                  );
                },
              ),
            ),
            _buildWebBottomButtons(),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back, color: Colors.black87),
            onPressed: () {
              final router = GoRouter.maybeOf(context);
              if (router != null && router.canPop()) {
                router.pop();
              } else if (router != null) {
                router.go(Routes.usersList);
              } else if (Navigator.of(context).canPop()) {
                Navigator.of(context).pop();
              }
            },
          ),
          Text(
            _isEdit ? 'Update User' : 'Add User',
            style: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: Colors.black87,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileFormCard() {
    final actorRole = ref.watch(currentUserRoleProvider);
    final user = ref.watch(currentUserProvider);
    final companies =
        ref.watch(repo.companiesProvider).valueOrNull ?? const <Company>[];
    if (_isSingleManagerActor(actorRole) ||
        actorRole == UserRole.clientAdmin) {
      ref.watch(usersListProvider);
    }
    if (actorRole == UserRole.clientAdmin && !_isEdit) {
      _applyClientAdminDefaults(user: user, companies: companies);
    }
    final pocLocked = _isPocLocked(actorRole);
    final branchOptions = _branchOptions();
    if (_showBranchField(actorRole)) {
      ref.watch(branchesProvider);
    }
    final canEditPassword = !_isEdit || actorRole == UserRole.superAdmin;

    Widget nameField() => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildMobileFieldLabel('Name'),
            const SizedBox(height: 6),
            _buildMobileTextField(
              fieldKey: _isEdit
                  ? const ValueKey('edit-user-name-field')
                  : null,
              controller: _nameController,
              hintText: 'Full name',
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r"[a-zA-Z\s.'-]")),
              ],
              validator: Validators.personName,
            ),
          ],
        );

    Widget mobileField() => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildMobileFieldLabel('Mobile Number'),
            const SizedBox(height: 6),
            _buildMobileTextField(
              controller: _mobileController,
              hintText: '10-digit number',
              keyboardType: TextInputType.phone,
              errorText: _mobileDuplicateError,
              onChanged: _onMobileChanged,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(10),
              ],
              validator: (value) {
                final mobileErr = Validators.mobileInput(
                  value,
                  requireComplete: true,
                );
                if (mobileErr != null) return mobileErr;
                return _duplicateMobileError(value!.trim());
              },
            ),
          ],
        );

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE4ECE5)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Form(
          key: _formKey,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final twoColNameMobile = constraints.maxWidth >= 320;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE8F5E9),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.assignment_ind,
                          color: _green,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'User Information',
                              style: TextStyle(
                                fontFamily: 'Montserrat',
                                fontSize: 16.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.black87,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Provide basic details of the user',
                              style: TextStyle(
                                fontFamily: 'Montserrat',
                                fontSize: 12.5,
                                fontWeight: FontWeight.w400,
                                color: Colors.grey.shade600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Center(child: _buildAvatarPicker(size: 84)),
                  const SizedBox(height: 18),
                  if (twoColNameMobile)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: nameField()),
                        const SizedBox(width: 12),
                        Expanded(child: mobileField()),
                      ],
                    )
                  else ...[
                    nameField(),
                    const SizedBox(height: 14),
                    mobileField(),
                  ],
                  const SizedBox(height: 14),
                  _buildMobileFieldLabel('Email ID'),
                  const SizedBox(height: 6),
                  _buildMobileTextField(
                    controller: _emailController,
                    hintText: 'Enter email address',
                    keyboardType: TextInputType.emailAddress,
                    validator: (value) => Validators.email(value?.trim()),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      _buildMobileFieldLabel('Password'),
                      const Spacer(),
                      if (canEditPassword)
                        TextButton.icon(
                          key: const Key('regeneratePassword'),
                          onPressed: () => setState(
                            () => _passwordController.text = generatePassword(),
                          ),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: const Icon(
                            Icons.autorenew,
                            size: 15,
                            color: _green,
                          ),
                          label: const Text(
                            'Generate new',
                            style: TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: _green,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (!canEditPassword)
                    _buildLockedValueField('••••••••')
                  else
                    _buildMobileTextField(
                      controller: _passwordController,
                      hintText: _isEdit
                          ? 'Leave blank to keep the current password'
                          : 'Enter password (6–20 chars)',
                      isPassword: true,
                      validator: (value) {
                        final v = value ?? '';
                        if (_isEdit) {
                          if (v.isEmpty) return null;
                          if (v.length < 6 || v.length > 20) {
                            return 'Password must be 6 to 20 characters';
                          }
                          return null;
                        }
                        if (v.isEmpty) {
                          return 'Please enter password';
                        }
                        if (v.length < 6 || v.length > 20) {
                          return 'Password must be 6 to 20 characters';
                        }
                        return null;
                      },
                    ),
                  if (!_isEdit) ...[
                    const SizedBox(height: 10),
                    Material(
                      type: MaterialType.transparency,
                      child: CheckboxListTile(
                        key: const Key('sendCredentialsCheckbox'),
                        value: _sendCredentials,
                        onChanged: (v) =>
                            setState(() => _sendCredentials = v ?? false),
                        activeColor: _green,
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: const Text(
                          'Send the user these login details by email',
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: Colors.black87,
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  _buildMobileFieldLabel('Access Type'),
                  const SizedBox(height: 6),
                  if (_locksRoleSelection)
                    _buildLockedValueField(
                      _selectedRole?.label ?? '',
                      fieldKey: const ValueKey('locked-access-type'),
                    )
                  else if (_usesTypableAccessType(actorRole))
                    _buildEditAccessTypeField(isWeb: false)
                  else if (actorRole == UserRole.clientAdmin)
                    _buildLockedValueField(UserRole.client.label)
                  else
                    _buildMobileAccessTypeField(actorRole),
                  if (_needsCompany ||
                      actorRole == UserRole.clientAdmin) ...[
                    const SizedBox(height: 14),
                    _buildMobileFieldLabel('Company / AMC'),
                    const SizedBox(height: 6),
                    if (actorRole == UserRole.clientAdmin)
                      _buildLockedValueField(
                        _companyController.text.isEmpty
                            ? '—'
                            : _companyController.text,
                      )
                    else
                      _buildMobileCompanyField(),
                  ],
                  if (_showBranchField(actorRole)) ...[
                    const SizedBox(height: 14),
                    _buildMobileFieldLabel('Branch'),
                    const SizedBox(height: 6),
                    if (pocLocked)
                      _buildLockedValueField(
                        (_selectedBranch ?? '').isEmpty
                            ? (_selectedCompanyId == null
                                ? 'Select Company / AMC'
                                : '—')
                            : _selectedBranch!,
                        fieldKey: const Key('addUserBranchLockedField'),
                      )
                    else
                      _buildBranchDropdown(branchOptions, isWeb: false),
                  ],
                  if (_showAddressLocationFields(actorRole)) ...[
                    const SizedBox(height: 14),
                    _buildMobileFieldLabel('Address'),
                    const SizedBox(height: 6),
                    if (pocLocked)
                      _buildLockedValueField(
                        _addressController.text.trim().isEmpty
                            ? (_selectedCompanyId == null
                                ? 'Select Company / AMC'
                                : '—')
                            : _addressController.text.trim(),
                        fieldKey: const Key('addUserAddressLockedField'),
                      )
                    else
                      _buildMobileTextField(
                        fieldKey: const Key('addUserAddressField'),
                        controller: _addressController,
                        hintText: 'Enter address',
                      ),
                    const SizedBox(height: 14),
                    _buildMobileFieldLabel('Location'),
                    const SizedBox(height: 6),
                    if (pocLocked)
                      _buildLockedValueField(
                        _locationController.text.trim().isEmpty
                            ? (_selectedCompanyId == null
                                ? 'Select Company / AMC'
                                : '—')
                            : _locationController.text.trim(),
                        fieldKey: const Key('addUserLocationLockedField'),
                      )
                    else
                      _buildMobileTextField(
                        fieldKey: const Key('addUserLocationField'),
                        controller: _locationController,
                        hintText: 'Enter location',
                      ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildMobileFieldLabel(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontFamily: 'Montserrat',
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: Colors.black87,
      ),
    );
  }

  Widget _buildMobileTextField({
    Key? fieldKey,
    required TextEditingController controller,
    required String hintText,
    TextInputType keyboardType = TextInputType.text,
    bool isPassword = false,
    String? Function(String?)? validator,
    List<TextInputFormatter>? inputFormatters,
    String? errorText,
    ValueChanged<String>? onChanged,
  }) {
    return TextFormField(
      key: fieldKey,
      controller: controller,
      keyboardType: keyboardType,
      obscureText: isPassword && !_isPasswordVisible,
      validator: validator,
      inputFormatters: inputFormatters,
      onChanged: onChanged,
      style: const TextStyle(
        fontFamily: 'Montserrat',
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: Colors.black87,
      ),
      decoration: InputDecoration(
        hintText: hintText,
        errorText: errorText,
        hintStyle: TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 13.5,
          fontWeight: FontWeight.w400,
          color: Colors.grey.shade400,
        ),
        errorMaxLines: 2,
        filled: true,
        fillColor: const Color(0xFFF8FAF8),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFDCE5DE)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFDCE5DE)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: _green, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.red, width: 1),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.red, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        suffixIcon: isPassword
            ? IconButton(
                icon: Icon(
                  _isPasswordVisible
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  color: Colors.grey.shade500,
                  size: 20,
                ),
                onPressed: () {
                  setState(() {
                    _isPasswordVisible = !_isPasswordVisible;
                  });
                },
              )
            : null,
      ),
    );
  }

  Future<void> _openMobileAccessTypeSheet(UserRole actorRole) async {
    FocusScope.of(context).unfocus();
    final options = _roleOptions(actorRole);
    final picked = await showModalBottomSheet<UserRole>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    'Select Access Type',
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Colors.black87,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                const Divider(height: 1, color: Color(0xFFE6EDE7)),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    itemCount: options.length,
                    separatorBuilder: (_, __) => const Divider(
                      height: 1,
                      color: Color(0xFFF0F4F0),
                    ),
                    itemBuilder: (_, index) {
                      final role = options[index];
                      final isSelected = role == _selectedRole;
                      return ListTile(
                        dense: true,
                        selected: isSelected,
                        selectedTileColor: _green.withValues(alpha: 0.08),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        title: Text(
                          role.label,
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 14,
                            fontWeight:
                                isSelected ? FontWeight.w600 : FontWeight.w500,
                            color: isSelected ? _green : Colors.black87,
                          ),
                        ),
                        trailing: isSelected
                            ? const Icon(
                                Icons.check_circle,
                                color: _green,
                                size: 20,
                              )
                            : null,
                        onTap: () => Navigator.of(sheetCtx).pop(role),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (picked != null && mounted) {
      _selectAccessType(picked);
    }
  }

  Future<void> _openMobileCompanySheet() async {
    FocusScope.of(context).unfocus();
    List<Company> loaded;
    try {
      loaded = await ref.read(repo.companiesProvider.future);
    } catch (_) {
      loaded = ref.read(repo.companiesProvider).valueOrNull ?? const <Company>[];
    }
    final companies = [...loaded]
      ..sort((a, b) => a.displayName.compareTo(b.displayName));

    final picked = await showModalBottomSheet<Company>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        String query = '';
        final searchCtrl = TextEditingController();
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final q = query.trim().toLowerCase();
            final filtered = q.isEmpty
                ? companies
                : companies
                    .where(
                      (c) => [
                        c.name,
                        c.branchName,
                        c.location ?? '',
                      ].any((f) => f.toLowerCase().contains(q)),
                    )
                    .toList();

            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(ctx).bottom,
              ),
              child: SafeArea(
                top: false,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(ctx).height * 0.72,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(
                              color: Colors.grey.shade300,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Select Company / AMC',
                                style: TextStyle(
                                  fontFamily: 'Montserrat',
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.black87,
                                ),
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.close, size: 20),
                              onPressed: () => Navigator.of(sheetCtx).pop(),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: searchCtrl,
                          onChanged: (v) => setSheetState(() => query = v),
                          style: const TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 14,
                          ),
                          decoration: InputDecoration(
                            hintText: 'Search company or branch…',
                            hintStyle: TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: 13.5,
                              color: Colors.grey.shade400,
                            ),
                            prefixIcon: const Icon(
                              Icons.search,
                              color: _green,
                              size: 20,
                            ),
                            suffixIcon: query.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear, size: 18),
                                    onPressed: () {
                                      searchCtrl.clear();
                                      setSheetState(() => query = '');
                                    },
                                  )
                                : null,
                            filled: true,
                            fillColor: const Color(0xFFF8FAF8),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide:
                                  const BorderSide(color: Color(0xFFDCE5DE)),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide:
                                  const BorderSide(color: Color(0xFFDCE5DE)),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide:
                                  const BorderSide(color: _green, width: 1.5),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (filtered.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 24),
                            child: Center(
                              child: Text(
                                'No companies found',
                                style: TextStyle(
                                  fontFamily: 'Montserrat',
                                  fontSize: 13.5,
                                  color: Colors.black54,
                                ),
                              ),
                            ),
                          )
                        else
                          Flexible(
                            child: ListView.separated(
                              shrinkWrap: true,
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              itemCount: filtered.length,
                              separatorBuilder: (_, __) => const Divider(
                                height: 1,
                                color: Color(0xFFF0F4F0),
                              ),
                              itemBuilder: (_, index) {
                                final c = filtered[index];
                                final location = c.location ?? '';
                                final isSelected = c.id == _selectedCompanyId;
                                return ListTile(
                                  dense: true,
                                  selected: isSelected,
                                  selectedTileColor:
                                      _green.withValues(alpha: 0.08),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  title: Text(
                                    c.displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: 'Montserrat',
                                      fontSize: 14,
                                      fontWeight: isSelected
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color:
                                          isSelected ? _green : Colors.black87,
                                    ),
                                  ),
                                  subtitle: location.isNotEmpty
                                      ? Text(
                                          location,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontFamily: 'Montserrat',
                                            fontSize: 12,
                                            color: Colors.black54,
                                          ),
                                        )
                                      : null,
                                  trailing: isSelected
                                      ? const Icon(
                                          Icons.check_circle,
                                          color: _green,
                                          size: 20,
                                        )
                                      : null,
                                  onTap: () => Navigator.of(sheetCtx).pop(c),
                                );
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
    if (picked != null && mounted) {
      _selectCompany(picked);
    }
  }

  Widget _buildMobileAccessTypeField(UserRole actorRole) {
    return TextFormField(
      readOnly: true,
      controller: _accessTypeController,
      onTap: () => _openMobileAccessTypeSheet(actorRole),
      validator: (v) =>
          _selectedRole == null ? 'Please select access type' : null,
      style: const TextStyle(
        fontFamily: 'Montserrat',
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: Colors.black87,
      ),
      decoration: InputDecoration(
        hintText: 'Select access type',
        hintStyle: TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 13.5,
          fontWeight: FontWeight.w400,
          color: Colors.grey.shade400,
        ),
        errorMaxLines: 2,
        filled: true,
        fillColor: const Color(0xFFF8FAF8),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFDCE5DE)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFDCE5DE)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: _green, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.red, width: 1),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.red, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        suffixIcon: IconButton(
          onPressed: () => _openMobileAccessTypeSheet(actorRole),
          icon: Icon(
            Icons.keyboard_arrow_down,
            color: Colors.grey.shade600,
          ),
        ),
      ),
    );
  }

  Widget _buildMobileCompanyField() {
    final isTech = _selectedRole?.isTechnicianLevel == true;

    return TextFormField(
      readOnly: true,
      controller: _companyController,
      onTap: _openMobileCompanySheet,
      validator: (v) => _needsCompany && _selectedCompanyId == null
          ? 'Please select a company'
          : null,
      style: const TextStyle(
        fontFamily: 'Montserrat',
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: Colors.black87,
      ),
      decoration: InputDecoration(
        hintText:
            isTech ? 'Allocated Site (optional)' : 'Search and select AMC',
        hintStyle: TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 13.5,
          fontWeight: FontWeight.w400,
          color: Colors.grey.shade400,
        ),
        errorMaxLines: 2,
        filled: true,
        fillColor: const Color(0xFFF8FAF8),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFDCE5DE)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFDCE5DE)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: _green, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.red, width: 1),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.red, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        suffixIcon: IconButton(
          onPressed: _openMobileCompanySheet,
          icon: Icon(
            Icons.search,
            color: Colors.grey.shade600,
            size: 20,
          ),
        ),
      ),
    );
  }

  Future<void> _pickAvatar() async {
    if (_isSaving || _uploadingAvatar) return;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Profile picture',
          style: TextStyle(fontFamily: 'Montserrat', fontWeight: FontWeight.w700),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt, color: _green),
              title: const Text('Take photo', style: TextStyle(fontFamily: 'Montserrat')),
              onTap: () => Navigator.pop(ctx, 'camera'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library, color: _green),
              title: const Text(
                'Choose from gallery',
                style: TextStyle(fontFamily: 'Montserrat'),
              ),
              onTap: () => Navigator.pop(ctx, 'gallery'),
            ),
            if (_pickedAvatar != null ||
                (_existingAvatarUrl != null &&
                    _existingAvatarUrl!.trim().isNotEmpty &&
                    !_clearAvatar))
              ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.red),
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
      _avatarUpload = null;
      _avatarUploadFor = null;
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
      _uploadingAvatar = true;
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
        _avatarUploadFor = file;
        _avatarUpload = _uploadAvatar(file)..ignore();
      }
    } on repo.RepositoryException catch (e) {
      if (!mounted) return;
      setState(() => _avatarError = e.message);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(e.message),
            backgroundColor: Colors.red.shade400,
          ),
        );
    } catch (e) {
      if (!mounted) return;
      final msg = 'Could not open ${source.name}: $e';
      setState(() => _avatarError = msg);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(msg),
            backgroundColor: Colors.red.shade400,
          ),
        );
    } finally {
      if (mounted) setState(() => _uploadingAvatar = false);
    }
  }

  Widget _buildAvatarPicker({double size = 88}) {
    final existingUrl = _displayAvatarUrl;
    final Widget? preview = _pickedAvatar != null
        ? (kIsWeb
            ? Image.network(
                _pickedAvatar!.path,
                width: size,
                height: size,
                fit: BoxFit.cover,
              )
            : Image.file(
                File(_pickedAvatar!.path),
                width: size,
                height: size,
                fit: BoxFit.cover,
              ))
        : existingUrl != null
            ? Image.network(
                existingUrl,
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Icon(
                  Icons.person_outline,
                  size: size * 0.45,
                  color: _green,
                ),
              )
            : null;
    return Column(
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: _pickAvatar,
                borderRadius: BorderRadius.circular(size / 2),
                child: Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFFF2F7F3),
                    border: Border.all(
                      color: _green.withValues(alpha: 0.35),
                      width: 2,
                    ),
                  ),
                  child: ClipOval(
                    child: preview ??
                        Icon(
                          Icons.person_outline,
                          size: size * 0.45,
                          color: _green,
                        ),
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: 0,
              right: 0,
              child: Material(
                color: _green,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: _pickAvatar,
                  child: SizedBox(
                    width: 30,
                    height: 30,
                    child: _uploadingAvatar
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
          _pickedAvatar != null || existingUrl != null
              ? 'Change photo'
              : 'Add profile picture',
          style: TextStyle(
            fontFamily: 'Montserrat',
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: Colors.grey.shade600,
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
    );
  }

  Widget _buildFormCard() {
    final actorRole = ref.watch(currentUserRoleProvider);
    final user = ref.watch(currentUserProvider);
    final companies =
        ref.watch(repo.companiesProvider).valueOrNull ?? const <Company>[];
    if (_isSingleManagerActor(actorRole) ||
        actorRole == UserRole.clientAdmin) {
      ref.watch(usersListProvider);
    }
    if (actorRole == UserRole.clientAdmin && !_isEdit) {
      _applyClientAdminDefaults(user: user, companies: companies);
    }
    final pocLocked = _isPocLocked(actorRole);
    final branchOptions = _branchOptions();
    if (_showBranchField(actorRole)) {
      ref.watch(branchesProvider);
    }
    final canEditPassword = !_isEdit || actorRole == UserRole.superAdmin;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.grey.shade200),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE8F5E9),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.assignment_ind,
                      color: _green,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'User Information',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: Colors.black87,
                        ),
                      ),
                      Text(
                        'Provide basic details of the User',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 13,
                          fontWeight: FontWeight.w400,
                          color: Colors.grey.shade500,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Center(child: _buildAvatarPicker()),
              const SizedBox(height: 20),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Name',
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Colors.black87,
                          ),
                        ),
                        const SizedBox(height: 6),
                        _buildTextField(
                          fieldKey: _isEdit
                              ? const ValueKey('edit-user-name-field')
                              : null,
                          controller: _nameController,
                          hintText: 'Name',
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                              RegExp(r"[a-zA-Z\s.'-]"),
                            ),
                          ],
                          validator: Validators.personName,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Mobile Number',
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Colors.black87,
                          ),
                        ),
                        const SizedBox(height: 6),
                        _buildTextField(
                          controller: _mobileController,
                          hintText: 'Mobile Number',
                          keyboardType: TextInputType.phone,
                          errorText: _mobileDuplicateError,
                          onChanged: _onMobileChanged,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(10),
                          ],
                          validator: (value) {
                            final mobileErr = Validators.mobileInput(
                              value,
                              requireComplete: true,
                            );
                            if (mobileErr != null) return mobileErr;
                            return _duplicateMobileError(value!.trim());
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Email ID',
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Colors.black87,
                          ),
                        ),
                        const SizedBox(height: 6),
                        _buildTextField(
                          controller: _emailController,
                          hintText: 'Email ID',
                          keyboardType: TextInputType.emailAddress,
                          validator: (value) => Validators.email(value?.trim()),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Password',
                              style: TextStyle(
                                fontFamily: 'Montserrat',
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Colors.black87,
                              ),
                            ),
                            if (canEditPassword)
                              TextButton.icon(
                                key: const Key('regeneratePassword'),
                                onPressed: () => setState(
                                  () => _passwordController.text =
                                      generatePassword(),
                                ),
                                icon: const Icon(
                                  Icons.autorenew,
                                  size: 16,
                                  color: _green,
                                ),
                                label: const Text(
                                  'Generate new password',
                                  style: TextStyle(
                                    fontFamily: 'Montserrat',
                                    fontSize: 12,
                                    color: _green,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        if (!canEditPassword)
                          _buildLockedValueField('••••••••')
                        else if (_isWeb)
                          _buildTextField(
                            controller: _passwordController,
                            hintText: _isEdit
                                ? 'Leave blank to keep the current password'
                                : 'Password',
                            isPassword: true,
                            validator: (value) {
                              final v = value ?? '';
                              if (_isEdit) {
                                if (v.isEmpty) return null;
                                if (v.length < 6 || v.length > 20) {
                                  return 'Password must be 6 to 20 characters';
                                }
                                return null;
                              }
                              if (v.isEmpty) {
                                return 'Please enter password';
                              }
                              if (v.length < 6 || v.length > 20) {
                                return 'Password must be 6 to 20 characters';
                              }
                              return null;
                            },
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              if (!_isEdit) ...[
                const SizedBox(height: 8),
                Material(
                  type: MaterialType.transparency,
                  child: CheckboxListTile(
                    key: const Key('sendCredentialsCheckbox'),
                    value: _sendCredentials,
                    onChanged: (v) =>
                        setState(() => _sendCredentials = v ?? false),
                    activeColor: _green,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text(
                      'Send the user these login details by email',
                      style: TextStyle(fontFamily: 'Montserrat', fontSize: 14),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Access Type',
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Colors.black87,
                          ),
                        ),
                        const SizedBox(height: 6),
                        if (_locksRoleSelection)
                          _buildLockedValueField(
                            _selectedRole?.label ?? '',
                            fieldKey: const ValueKey('locked-access-type'),
                          )
                        else if (_usesTypableAccessType(actorRole))
                          _buildEditAccessTypeField(isWeb: true)
                        else if (actorRole == UserRole.clientAdmin)
                          _buildLockedValueField(UserRole.client.label)
                        else
                          _buildAccessTypeField(actorRole),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!_hideCompanyField ||
                            actorRole == UserRole.clientAdmin) ...[
                          const Text(
                            'Company / AMC',
                            style: TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Colors.black87,
                            ),
                          ),
                          const SizedBox(height: 6),
                          if (actorRole == UserRole.clientAdmin)
                            _buildLockedValueField(
                              _companyController.text.isEmpty
                                  ? '—'
                                  : _companyController.text,
                            )
                          else
                            _buildCompanyField(),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              if (_showBranchField(actorRole)) ...[
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Branch',
                            style: TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Colors.black87,
                            ),
                          ),
                          const SizedBox(height: 6),
                          if (pocLocked)
                            _buildLockedValueField(
                              (_selectedBranch ?? '').isEmpty
                                  ? (_selectedCompanyId == null
                                      ? 'Select Company / AMC'
                                      : '—')
                                  : _selectedBranch!,
                              fieldKey: const Key('addUserBranchLockedField'),
                            )
                          else
                            _buildBranchDropdown(branchOptions, isWeb: true),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: _showAddressLocationFields(actorRole)
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Location',
                                  style: TextStyle(
                                    fontFamily: 'Montserrat',
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.black87,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                if (pocLocked)
                                  _buildLockedValueField(
                                    _locationController.text.trim().isEmpty
                                        ? (_selectedCompanyId == null
                                            ? 'Select Company / AMC'
                                            : '—')
                                        : _locationController.text.trim(),
                                    fieldKey:
                                        const Key('addUserLocationLockedField'),
                                  )
                                else
                                  _buildTextField(
                                    fieldKey: const Key('addUserLocationField'),
                                    controller: _locationController,
                                    hintText: 'Location',
                                  ),
                              ],
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ],
              if (_showAddressLocationFields(actorRole)) ...[
                const SizedBox(height: 16),
                const Text(
                  'Address',
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Colors.black87,
                  ),
                ),
                const SizedBox(height: 6),
                if (pocLocked)
                  _buildLockedValueField(
                    _addressController.text.trim().isEmpty
                        ? (_selectedCompanyId == null
                            ? 'Select Company / AMC'
                            : '—')
                        : _addressController.text.trim(),
                    fieldKey: const Key('addUserAddressLockedField'),
                  )
                else
                  _buildTextField(
                    fieldKey: const Key('addUserAddressField'),
                    controller: _addressController,
                    hintText: 'Address',
                  ),
              ],
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  /// Assign client users to an AMC, or optionally link technicians to an
  /// allocated site. Technician links are informational assignment metadata.
  Widget _buildCompanyField() {
    final companiesAsync = ref.watch(repo.companiesProvider);
    final companies = [...companiesAsync.valueOrNull ?? const <Company>[]]
      ..sort((a, b) => a.displayName.compareTo(b.displayName));
    final actorRole = ref.watch(currentUserRoleProvider);
    final enforceSingleManager = _isWeb &&
        _selectedRole == UserRole.clientAdmin &&
        _isSingleManagerActor(actorRole);
    // Warm up the users list while the form is open so clicking Create can
    // validate existing Company Managers immediately.
    if (enforceSingleManager) {
      ref.watch(usersListProvider);
    }
    final isTech = _selectedRole?.isTechnicianLevel == true;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          key: _amcCardKey,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _amcPickerOpen ? _green : const Color(0xFFDCE5DE),
              width: _amcPickerOpen ? 1.5 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                onTap: (_isWeb && !_amcPickerOpen) ? _toggleAmcPicker : null,
                behavior: HitTestBehavior.opaque,
                child: AbsorbPointer(
                  absorbing: !_isWeb || !_amcPickerOpen,
                  child: TextFormField(
                    controller: _amcPickerOpen
                        ? _amcSearchController
                        : _companyController,
                    focusNode: _amcPickerOpen ? _amcFocusNode : null,
                    onChanged: _amcPickerOpen
                        ? (v) => setState(() => _amcQuery = v)
                        : null,
                    validator: (v) {
                      if (_needsCompany && _selectedCompanyId == null) {
                        return 'Please select a company.';
                      }
                      if (enforceSingleManager && _selectedCompanyId != null) {
                        final existingManager = _existingManagerForCompanyId(
                          _selectedCompanyId!,
                          excludeUserId: _isEdit ? _editingUser?.id : null,
                        );
                        if (existingManager != null) {
                          return _companyManagerConflictMessage(
                            existingManager,
                          );
                        }
                      }
                      return null;
                    },
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: Colors.black87,
                    ),
                    decoration: InputDecoration(
                      hintText: _amcPickerOpen
                          ? 'Search AMC'
                          : (isTech
                              ? 'Allocated Site (optional)'
                              : 'Search and select AMC'),
                      hintStyle: TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                        color: Colors.grey.shade400,
                      ),
                      prefixIcon: _amcPickerOpen
                          ? const Icon(Icons.search, color: _green, size: 20)
                          : null,
                      suffixIcon: _isWeb
                          ? (_amcPickerOpen
                              ? IconButton(
                                  tooltip: 'Close search',
                                  onPressed: _toggleAmcPicker,
                                  icon: const Icon(
                                    Icons.close,
                                    color: Colors.grey,
                                    size: 20,
                                  ),
                                )
                              : const Icon(
                                  Icons.search,
                                  color: Colors.grey,
                                  size: 20,
                                ))
                          : const Icon(Icons.search, color: Colors.grey),
                      filled: true,
                      fillColor: kIsWeb ? Colors.white : Colors.grey.shade50,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: kIsWeb ? 14 : 16,
                      ),
                    ),
                  ),
                ),
              ),
              if (_isWeb && _amcPickerOpen) ...[
                const Divider(height: 1, color: Color(0xFFE6EDE7)),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 300),
                  child: Builder(
                    builder: (context) {
                      final q = _amcQuery.trim().toLowerCase();
                      final filtered = q.isEmpty
                          ? companies
                          : companies
                              .where(
                                (c) => [
                                  c.name,
                                  c.branchName,
                                  c.location ?? '',
                                ].any(
                                  (f) => f.toLowerCase().contains(q),
                                ),
                              )
                              .toList();
                      if (filtered.isEmpty) {
                        return const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text(
                            'No results found',
                            style: TextStyle(fontFamily: 'Montserrat'),
                          ),
                        );
                      }
                      return Material(
                        type: MaterialType.transparency,
                        child: ListView.builder(
                          shrinkWrap: true,
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          itemCount: filtered.length,
                          itemBuilder: (context, index) {
                            final c = filtered[index];
                            final location = c.location ?? '';
                            final isSelected = c.id == _selectedCompanyId;
                            return ListTile(
                              dense: true,
                              selected: isSelected,
                              selectedTileColor:
                                  _green.withValues(alpha: 0.06),
                              title: Text(
                                c.displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'Montserrat',
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              subtitle: location.isNotEmpty
                                  ? Text(
                                      location,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: 'Montserrat',
                                        fontSize: 12,
                                      ),
                                    )
                                  : null,
                              trailing: isSelected
                                  ? const Icon(
                                      Icons.check_circle,
                                      color: _green,
                                      size: 18,
                                    )
                                  : null,
                              onTap: () => _selectCompany(c),
                            );
                          },
                        ),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTextField({
    Key? fieldKey,
    required TextEditingController controller,
    required String hintText,
    TextInputType keyboardType = TextInputType.text,
    bool isPassword = false,
    String? Function(String?)? validator,
    List<TextInputFormatter>? inputFormatters,
    String? errorText,
    ValueChanged<String>? onChanged,
  }) {
    return TextFormField(
      key: fieldKey,
      controller: controller,
      keyboardType: keyboardType,
      obscureText: isPassword && !_isPasswordVisible,
      validator: validator,
      inputFormatters: inputFormatters,
      onChanged: onChanged,
      style: const TextStyle(
        fontFamily: 'Montserrat',
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: Colors.black87,
      ),
      decoration: InputDecoration(
        hintText: hintText,
        errorText: errorText,
        hintStyle: TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 14,
          fontWeight: FontWeight.w400,
          color: Colors.grey.shade400,
        ),
        filled: true,
        fillColor: kIsWeb ? Colors.white : Colors.grey.shade50,
        border: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(12)),
          borderSide: BorderSide(
            color: kIsWeb ? Color(0xFFDCE5DE) : Colors.transparent,
          ),
        ),
        enabledBorder: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(12)),
          borderSide: BorderSide(
            color: kIsWeb ? Color(0xFFDCE5DE) : Colors.transparent,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(
            color: _green,
            width: 1.5,
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(
            color: Colors.red,
            width: 1,
          ),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(
            color: Colors.red,
            width: 1.5,
          ),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: kIsWeb ? 14 : 16,
        ),
        suffixIcon: isPassword
            ? IconButton(
                icon: Icon(
                  _isPasswordVisible
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  color: Colors.grey.shade400,
                  size: 22,
                ),
                onPressed: () {
                  setState(() {
                    _isPasswordVisible = !_isPasswordVisible;
                  });
                },
              )
            : null,
      ),
    );
  }
  Widget _buildBottomButtons() {
    final showBulkUpload =
        Permissions.canBulkUpload(ref.watch(currentUserRoleProvider));
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(top: BorderSide(color: Color(0xFFE7ECE8))),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: Row(
        children: [
          if (showBulkUpload) ...[
            Expanded(
              child: GestureDetector(
                onTap: _isSaving
                    ? null
                    : () => context.push(Routes.uploadTechnicians),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(
                      color: _green,
                      width: 1.5,
                    ),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.cloud_upload_outlined,
                        color: _green,
                        size: 18,
                      ),
                      SizedBox(width: 8),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'Bulk Upload',
                            maxLines: 1,
                            style: TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: _green,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: GestureDetector(
              onTap: _isSaving ? null : _handleSave,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(
                  color: _isSaving ? _green.withValues(alpha: 0.7) : _green,
                  borderRadius: BorderRadius.circular(30),
                ),
                child: Center(
                  child: _isSaving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          _isEdit ? 'Update' : 'Create',
                          style: const TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWebBottomButtons() {
    final showBulkUpload =
        Permissions.canBulkUpload(ref.watch(currentUserRoleProvider));
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 540;
        final bulkButton = OutlinedButton.icon(
          key: const Key('add-user-bulk-upload'),
          onPressed:
              _isSaving ? null : () => context.push(Routes.uploadTechnicians),
          icon: const Icon(Icons.cloud_upload_outlined, size: 18),
          label: const Text('Bulk Upload'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 40),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            foregroundColor: _green,
            backgroundColor: Colors.white,
            side: const BorderSide(color: _green, width: 1.4),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            textStyle: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
        final saveButton = FilledButton(
          key: const Key('add-user-save'),
          onPressed: _isSaving ? null : _handleSave,
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 40),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            backgroundColor: _green,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            textStyle: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          child: _isSaving
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(_isEdit ? 'Update' : 'Create'),
        );

        return Container(
          padding: EdgeInsets.symmetric(
            horizontal: constraints.maxWidth < 600 ? 16 : 24,
            vertical: 14,
          ),
          decoration: BoxDecoration(
            color: Colors.white,
            border: const Border(
              top: BorderSide(color: Color(0xFFE7ECE8)),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 12,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: compact ? 360 : 600),
              child: compact
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (showBulkUpload) ...[
                          bulkButton,
                          const SizedBox(height: 10),
                        ],
                        saveButton,
                      ],
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (showBulkUpload) ...[
                          SizedBox(width: 135, height: 40, child: bulkButton),
                          const SizedBox(width: 12),
                        ],
                        SizedBox(width: 120, height: 40, child: saveButton),
                      ],
                    ),
            ),
          ),
        );
      },
    );
  }
}
