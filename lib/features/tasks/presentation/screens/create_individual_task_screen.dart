import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/data/evergreen_repository.dart';
import '../../../../core/models/backend_models.dart' show IssueType;
import '../../../../core/router/routes.dart';
import '../../../../core/utils/validators.dart';
import '../../../../shared/providers/auth_state_provider.dart';
import '../../../../shared/widgets/uploaded_image_preview.dart';
import '../../../../web/widgets/web_header_actions.dart';
import '../../../auth/domain/models/user_model.dart';
import '../../../branches/data/branch_provider.dart';
import '../../data/task_provider.dart';
import '../../domain/models/task_item.dart';
import '../../../../web/widgets/web_form_kit.dart';
import '../widgets/task_workflow.dart';

/// Raise a ticket for a person rather than a company's equipment
/// (`user/createTask` without `equipment_link`). Super Admin / Manager only.
class CreateIndividualTaskScreen extends ConsumerStatefulWidget {
  const CreateIndividualTaskScreen({
    super.key,
    this.isEdit = false,
    this.editTask,
    this.editTaskId,
    this.initialData,
    @visibleForTesting this.imagePickerOverride,
    @visibleForTesting this.isWebOverride,
  });

  final bool isEdit;

  /// Existing individual task when editing from Task Details.
  final TaskItem? editTask;

  /// Task id from query parameters (`?taskId=...`) used when reloading edit mode.
  final String? editTaskId;

  /// Optional prefill values (e.g. when launched from an Enquiry row).
  final Map<String, dynamic>? initialData;

  /// Optional test hook overriding [pickImageFrom].
  final Future<XFile?> Function(ImageSource)? imagePickerOverride;

  /// Optional test hook forcing web or mobile layout.
  final bool? isWebOverride;

  @override
  ConsumerState<CreateIndividualTaskScreen> createState() =>
      _CreateIndividualTaskScreenState();
}

class _CreateIndividualTaskScreenState
    extends ConsumerState<CreateIndividualTaskScreen>
    with WebHeaderActionsMixin {
  static const Color _green = Color(0xFF106220);

  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _nameController = TextEditingController();
  final _companyNameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _addressController = TextEditingController();
  final _issueTypeController = TextEditingController();
  int? _pendingEditIssueTypeId;
  String? _phoneError;
  String? _selectedBranch;
  TaskPriority? _priority;
  bool _didPrefillEditTask = false;

  static String _prefillPhoneDigits(String raw) {
    final trimmed = raw.trim();
    final digits = trimmed.replaceAll(RegExp(r'\D'), '');
    if (digits.length > 10) {
      return digits.substring(digits.length - 10);
    }
    return digits.isNotEmpty ? digits : trimmed;
  }

  TaskItem? get _resolvedEditTask {
    if (widget.editTask != null) return widget.editTask;
    final id = widget.editTaskId?.trim() ?? '';
    if (id.isEmpty) return null;
    final tasks = ref.read(taskItemsProvider).valueOrNull ?? const <TaskItem>[];
    for (final t in tasks) {
      if (t.id == id || '${t.taskId}' == id) return t;
    }
    return null;
  }

  void _applyEditTask(TaskItem t) {
    _nameController.text = t.contactName;
    _companyNameController.text = t.companyName;
    _phoneController.text = _prefillPhoneDigits(t.contactPhone);
    _phoneError = _validateMobileInput(_phoneController.text);
    _addressController.text = t.address;
    final existingBranch = t.branchName.trim().isNotEmpty
        ? t.branchName.trim()
        : t.branch.trim();
    _selectedBranch = existingBranch.isNotEmpty ? existingBranch : null;
    _titleController.text = t.title;
    _descriptionController.text = t.description;
    final issueName = t.source?.issueTypeLabel ?? '';
    if (issueName.isNotEmpty) {
      _issueTypeController.text = issueName;
      _pendingEditIssueTypeId = null;
    } else {
      _issueTypeController.clear();
      _pendingEditIssueTypeId = t.source?.issueTypeId;
    }
    _priority = t.priority;
    _existingImages
      ..clear()
      ..addAll(t.editableImageValues);
    _didPrefillEditTask = true;
  }

  @override
  void initState() {
    super.initState();
    if (widget.editTask != null) {
      _applyEditTask(widget.editTask!);
    }
    final data = widget.initialData;
    if (data != null && !_didPrefillEditTask) {
      final name = '${data['contactName'] ?? ''}'.trim();
      final companyName = '${data['companyName'] ?? ''}'.trim();
      final phone = _prefillPhoneDigits('${data['contactPhone'] ?? ''}');
      final address = '${data['address'] ?? ''}'.trim();
      final branch = '${data['branch'] ?? data['branchName'] ?? ''}'.trim();
      final title = '${data['title'] ?? ''}'.trim();
      final description = '${data['description'] ?? ''}'.trim();
      if (name.isNotEmpty) _nameController.text = name;
      if (companyName.isNotEmpty) _companyNameController.text = companyName;
      if (phone.isNotEmpty) _phoneController.text = phone;
      if (address.isNotEmpty) _addressController.text = address;
      if (branch.isNotEmpty) _selectedBranch = branch;
      if (title.isNotEmpty) _titleController.text = title;
      if (description.isNotEmpty) _descriptionController.text = description;
    }
  }

  // Persistent key so the priority dropdown overlay always anchors to THIS
  // field's render box (a GlobalKey created inside build() changes identity on
  // every rebuild and lets the anchor go stale).
  final GlobalKey _priorityKey = GlobalKey();

  // LayerLink for robust overlay anchoring (CompositedTransformFollower
  // converts coordinates automatically, avoiding manual global->overlay math).
  final LayerLink _priorityLink = LayerLink();

  /// Existing server images retained when editing a raised task.
  final List<String> _existingImages = [];

  /// Locally picked images (uploaded on save).
  final List<XFile> _selectedImages = [];

  int get _totalImagesCount => _existingImages.length + _selectedImages.length;

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _nameController.dispose();
    _companyNameController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _issueTypeController.dispose();
    super.dispose();
  }

  String? _validateMobileInput(String raw, {bool requireComplete = false}) =>
      Validators.mobileInput(raw, requireComplete: requireComplete);

  void _snack(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  void _resetForm() {
    setState(() {
      final target = widget.isEdit ? _resolvedEditTask : null;
      if (target != null) {
        _applyEditTask(target);
        _selectedImages.clear();
        return;
      }
      _titleController.clear();
      _descriptionController.clear();
      _nameController.clear();
      _companyNameController.clear();
      _phoneController.clear();
      _phoneError = null;
      _selectedBranch = null;
      _addressController.clear();
      _issueTypeController.clear();
      _pendingEditIssueTypeId = null;
      _priority = null;
      _existingImages.clear();
      _selectedImages.clear();
    });
  }

  IssueType? _matchIssueType(List<IssueType> types, String normalizedName) {
    for (final it in types) {
      if (it.name.trim().toLowerCase() == normalizedName) {
        return it;
      }
    }
    return null;
  }

  Future<IssueType?> _resolveTypedIssueType(
    String rawText,
    List<IssueType> cachedIssueTypes,
  ) async {
    final name = rawText.trim();
    final normalized = name.toLowerCase();
    final cachedMatch = _matchIssueType(cachedIssueTypes, normalized);
    if (cachedMatch != null) return cachedMatch;

    final role = ref.read(currentUserRoleProvider);
    if (role != UserRole.superAdmin && role != UserRole.manager) {
      return null;
    }

    final repo = ref.read(evergreenRepositoryProvider);
    try {
      final created = await repo.createIssueType(name);
      ref.invalidate(issueTypesProvider);
      ref.invalidate(allIssueTypesProvider);
      if (created != null && created.id > 0) {
        return created;
      }
      final refreshed = await repo.getIssueTypes();
      final matched = _matchIssueType(refreshed, normalized);
      if (matched != null) return matched;
      final allRefreshed = await repo.getIssueTypes(includeInactive: true);
      final inactiveMatch = _matchIssueType(allRefreshed, normalized);
      if (inactiveMatch != null) return inactiveMatch;
      return null;
    } catch (_) {
      try {
        final existing = await repo.getIssueTypes();
        final match = _matchIssueType(existing, normalized);
        if (match != null) return match;
        final allExisting = await repo.getIssueTypes(includeInactive: true);
        final inactiveMatch = _matchIssueType(allExisting, normalized);
        if (inactiveMatch != null) return inactiveMatch;
      } catch (_) {}
      return null;
    }
  }

  Future<void> _save() async {
    final title = _titleController.text.trim();
    final name = _nameController.text.trim();
    final companyName = _companyNameController.text.trim();
    final phone = _phoneController.text.trim();
    final address = _addressController.text.trim();
    final issueTypeText = _issueTypeController.text.trim();
    if (title.isEmpty) return _snack('Please enter a task title');
    if (name.isEmpty) return _snack('Please enter the person name');
    final phoneError = _validateMobileInput(phone, requireComplete: true);
    setState(() => _phoneError = phoneError);
    if (phoneError != null) return _snack(phoneError);
    if (address.isEmpty) return _snack('Please enter the address');
    if (issueTypeText.length > 60) {
      return _snack('Issue type must be at most 60 characters');
    }
    IssueType? issueType;
    if (issueTypeText.isNotEmpty) {
      final cachedTypes =
          ref.read(issueTypesProvider).valueOrNull ?? const <IssueType>[];
      issueType = await _resolveTypedIssueType(issueTypeText, cachedTypes);
      if (!mounted) return;
    }

    final branchArg = _resolveBranchName(address);
    if (widget.isEdit) {
      final target = _resolvedEditTask;
      if (target == null) {
        return _snack('Task could not be loaded for editing');
      }
      final ok = await runTaskAction(
        context,
        () => ref.read(taskActionsProvider).update(
              target,
              name: title,
              description: _descriptionController.text.trim(),
              issueType: issueType,
              issueTypeName: issueTypeText.isEmpty ? null : issueTypeText,
              branchName: branchArg,
              priority: _priority,
              companyName: companyName,
              contactName: name,
              contactPhone: normalizeContactPhone(phone),
              address: address,
              imageFiles: List.of(_selectedImages),
              retainedImages: List.of(_existingImages),
            ),
        success: 'Task updated successfully',
      );
      if (ok && mounted) {
        ref.invalidate(tasksProvider);
        final router = GoRouter.maybeOf(context);
        if (router != null) {
          if (context.canPop()) {
            context.pop(true);
          } else {
            context.go(Routes.tasks);
          }
        } else {
          await Navigator.of(context).maybePop();
        }
      }
      return;
    }

    final ok = await runTaskAction(
      context,
      () => ref.read(taskActionsProvider).createIndividual(
            name: title,
            description: _descriptionController.text.trim(),
            issueType: issueType,
            issueTypeName: issueTypeText.isEmpty ? null : issueTypeText,
            branchName: branchArg,
            priority: _priority,
            companyName: companyName.isNotEmpty ? companyName : null,
            contactName: name,
            contactPhone: normalizeContactPhone(phone),
            address: address,
            imageFiles: List.of(_selectedImages),
          ),
      success: 'Task created successfully',
    );
    if (ok && mounted) {
      ref.invalidate(tasksProvider);
      // Sidebar opens this page with go(), so pop often no-ops — leave to Task Board.
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        context.go(Routes.tasks);
      } else {
        await Navigator.of(context).maybePop();
      }
    }
  }

  void _showMaxImagesMessage() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(maxTaskImagesMessage),
          backgroundColor: _green,
        ),
      );
  }

  Future<void> _addImage(ImageSource source) async {
    if (_totalImagesCount >= maxTaskImages) {
      _showMaxImagesMessage();
      return;
    }
    try {
      final picker = widget.imagePickerOverride;
      final image = picker != null
          ? await picker(source)
          : await pickImageFrom(source, context: context);
      if (image != null) {
        await validateUploadImageSize(image);
        if (!mounted) return;
        if (_totalImagesCount >= maxTaskImages) {
          _showMaxImagesMessage();
          return;
        }
        setState(() => _selectedImages.add(image));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('$e'),
              backgroundColor: Colors.red,
            ),
          );
      }
    }
  }

  Widget _issueTypeTextField() => _buildTextField(
        key: const ValueKey('create-individual-task-issue-type-field'),
        controller: _issueTypeController,
        hintText: 'Enter issue type',
        textCapitalization: TextCapitalization.words,
        inputFormatters: [LengthLimitingTextInputFormatter(60)],
      );

  Widget _webPriorityField() {
    final selectedName = _priority?.label;
    final overlay = Overlay.of(context, rootOverlay: true);

    return CompositedTransformTarget(
      link: _priorityLink,
      child: Material(
        key: _priorityKey,
        color: Colors.white,
        elevation: 0,
        shape: WebForm.fieldShape(32),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          onTap: () {
            final renderBox =
                _priorityKey.currentContext?.findRenderObject() as RenderBox?;
            final fieldWidth = renderBox?.size.width ?? 200.0;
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
                    link: _priorityLink,
                    showWhenUnlinked: false,
                    offset: const Offset(0, 52),
                    child: Material(
                      elevation: 8,
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox(
                        width: fieldWidth,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 300),
                          child: ListView(
                            shrinkWrap: true,
                            padding: EdgeInsets.zero,
                            children: [
                              for (final p in TaskPriority.values)
                                InkWell(
                                  onTap: () {
                                    oe.remove();
                                    setState(() => _priority = p);
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 12,
                                    ),
                                    child: Text(
                                      p.label,
                                      style: const TextStyle(
                                        fontFamily: 'Montserrat',
                                        fontSize: 15,
                                        fontWeight: FontWeight.w500,
                                        color: Colors.black,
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
            );
            overlay.insert(oe);
          },
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    selectedName ?? 'Select priority',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: selectedName == null
                          ? Colors.black.withValues(alpha: 0.4)
                          : Colors.black,
                    ),
                  ),
                ),
                const Icon(Icons.arrow_drop_down, color: Color(0xFF6B6B6B)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _nameField() => WebForm.labeledField(
        'Person Name *',
        _buildTextField(
          controller: _nameController,
          hintText: 'Enter person name',
          textCapitalization: TextCapitalization.words,
        ),
      );

  Widget _companyNameField() => WebForm.labeledField(
        'Company Name',
        _buildTextField(
          controller: _companyNameController,
          hintText: 'Enter company name',
          textCapitalization: TextCapitalization.words,
        ),
      );

  Widget _phoneField() => WebForm.labeledField(
        'Mobile Number *',
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildTextField(
              key: const ValueKey('create-individual-task-phone-field'),
              controller: _phoneController,
              hintText: 'Enter mobile number',
              keyboardType: TextInputType.phone,
              hasError: _phoneError != null,
              onChanged: (v) {
                final err = _validateMobileInput(v);
                if (err != _phoneError) {
                  setState(() => _phoneError = err);
                }
              },
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(10),
              ],
            ),
            if (_phoneError != null) ...[
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Text(
                  _phoneError!,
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
        ),
      );

  String? _resolveBranchName(String address) {
    final selected = _selectedBranch?.trim() ?? '';
    if (selected.isNotEmpty) return selected;
    final knownBranches = ref.exists(branchesProvider)
        ? [
            for (final b
                in ref.read(branchesProvider).valueOrNull ?? const <Never>[])
              b.name,
          ]
        : const <String>[];
    final key = extractKnownBranchKeyFromText(
      address,
      knownBranches: knownBranches,
    );
    if (key.isEmpty) return null;
    for (final b in knownBranches) {
      if (normalizeBranchLocationKey(b) == key) return b;
    }
    return '${key[0].toUpperCase()}${key.substring(1)}';
  }

  Widget _branchField() {
    final branchItems = (ref.watch(branchesProvider).valueOrNull ?? const <Never>[])
        .where((b) => b.isActive)
        .map((b) => b.name.trim())
        .where((n) => n.isNotEmpty)
        .toList();
    final current = _selectedBranch?.trim();
    if (current != null &&
        current.isNotEmpty &&
        !branchItems.any((b) => b.toLowerCase() == current.toLowerCase())) {
      branchItems.insert(0, current);
    }
    String? dropdownValue;
    if (current != null && current.isNotEmpty) {
      for (final b in branchItems) {
        if (b.toLowerCase() == current.toLowerCase()) {
          dropdownValue = b;
          break;
        }
      }
    }
    return WebForm.labeledField(
      'Branch',
      Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(WebForm.radius(32)),
          border: Border.all(
            color: const Color(0xFFB3BEB5).withValues(alpha: 0.7),
            width: 1,
          ),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String?>(
            key: const ValueKey('create-individual-task-branch-field'),
            isExpanded: true,
            value: dropdownValue,
            hint: Text(
              'Select branch (optional)',
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: Colors.black.withValues(alpha: 0.4),
              ),
            ),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text(
                  'Auto from address',
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 14,
                    color: Color(0xFF6B6B6B),
                  ),
                ),
              ),
              for (final branch in branchItems)
                DropdownMenuItem<String?>(
                  value: branch,
                  child: Text(
                    branch,
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: Colors.black,
                    ),
                  ),
                ),
            ],
            onChanged: (v) => setState(() => _selectedBranch = v),
          ),
        ),
      ),
    );
  }

  Widget _addressField() => WebForm.labeledField(
        'Address *',
        _buildTextField(
          controller: _addressController,
          hintText: 'Enter address',
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
        ),
      );

  /// Web layout: centred task form with header actions and bottom Save/Create.
  Widget _webBuild() {
    setPageTitle(widget.isEdit ? 'Update Individual Task' : null);
    // Register header actions for the page header bar
    setHeaderActions([
      WebHeaderAction(
        label: 'Reset',
        icon: Icons.refresh_rounded,
        onPressed: _resetForm,
        isPrimary: false,
      ),
    ]);

    return Scaffold(
      backgroundColor: const Color(0xFFF2F6F2),
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFF6F9F6), Color(0xFFEDF4EE)],
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              top: -150,
              right: -120,
              child: IgnorePointer(
                child: Container(
                  width: 360,
                  height: 360,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF73B980).withValues(alpha: 0.08),
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: -180,
              left: -140,
              child: IgnorePointer(
                child: Container(
                  width: 400,
                  height: 400,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF73B980).withValues(alpha: 0.06),
                  ),
                ),
              ),
            ),
            // Content without the buttons bar (buttons are now in header)
            WebForm.page(
              [
                WebForm.split(
                  _individualTaskSection(
                    icon: Icons.person_outline,
                    title: 'Contact Information',
                    subtitle: 'Who and where the work is for',
                    children: [
                      _nameField(),
                      const SizedBox(height: WebForm.gap),
                      _companyNameField(),
                      const SizedBox(height: WebForm.gap),
                      _phoneField(),
                      const SizedBox(height: WebForm.gap),
                      _branchField(),
                      const SizedBox(height: WebForm.gap),
                      _addressField(),
                    ],
                  ),
                  _individualTaskSection(
                    children: [
                      WebForm.row(
                        WebForm.labeledField('Issue Type *', _issueTypeTextField()),
                        WebForm.labeledField('Priority', _webPriorityField()),
                      ),
                      const SizedBox(height: WebForm.gap),
                      WebForm.labeledField(
                        'Task Title *',
                        _buildTextField(
                          controller: _titleController,
                          hintText: 'Enter task title',
                        ),
                      ),
                      const SizedBox(height: WebForm.gap),
                      WebForm.labeledField(
                        'Description',
                        _buildTextField(
                          controller: _descriptionController,
                          hintText: 'Enter description',
                          maxLines: 4,
                        ),
                      ),
                      const SizedBox(height: 20),
                      WebForm.labeledField(
                        'Attach Images',
                        _buildImageUploadSection(),
                      ),
                    ],
                  ),
                  leftFlex: 2,
                  rightFlex: 3,
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: SizedBox(
                    height: 40,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xFF106220),
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF106220).withValues(alpha: 0.25),
                            blurRadius: 8,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          key: const ValueKey('individual-task-save-button'),
                          borderRadius: BorderRadius.circular(12),
                          onTap: _save,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 18),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  widget.isEdit
                                      ? Icons.check_rounded
                                      : Icons.add_task,
                                  color: Colors.white,
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  widget.isEdit ? 'Save' : 'Create',
                                  style: const TextStyle(
                                    fontFamily: 'Montserrat',
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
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
              maxWidth: 1120,
            ),
          ],
        ),
      ),
    );
  }

  Widget _individualTaskSection({
    IconData? icon,
    String? title,
    String? subtitle,
    required List<Widget> children,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(26, 24, 26, 26),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white, Color(0xFFFCFEFC)],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFDCE7DE)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF174A24).withValues(alpha: 0.07),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[
            Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFFE7F3E9), Color(0xFFD8EBDD)],
                    ),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    icon,
                    color: const Color(0xFF187333),
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF14201A),
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            color: Colors.black.withValues(alpha: 0.48),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            const Divider(height: 1, color: Color(0xFFE2E8E3)),
            const SizedBox(height: 22),
          ],
          ...children,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isEdit && !_didPrefillEditTask) {
      ref.watch(taskItemsProvider);
      final target = _resolvedEditTask;
      if (target != null) _applyEditTask(target);
    }
    final issueTypes =
        ref.watch(issueTypesProvider).valueOrNull ?? const <IssueType>[];
    final pendingIssueTypeId = _pendingEditIssueTypeId;
    if (pendingIssueTypeId != null && issueTypes.isNotEmpty) {
      _pendingEditIssueTypeId = null;
      if (_issueTypeController.text.trim().isEmpty) {
        for (final it in issueTypes) {
          if (it.id == pendingIssueTypeId) {
            _issueTypeController.text = it.name;
            break;
          }
        }
      }
    }
    if (widget.isWebOverride ?? kIsWeb) return _webBuild();
    return Scaffold(
      backgroundColor: const Color(0xFFF7F9F7),
      body: Stack(
        children: [
          Positioned.fill(
            child: Opacity(
              opacity: 0.25,
              child: Image.asset(
                'assets/images/home_bg.webp',
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                if (!(widget.isWebOverride ?? kIsWeb)) _buildHeader(),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        _buildContactCard(),
                        const SizedBox(height: 16),
                        WebForm.labeledField('Issue Type *', _issueTypeTextField()),
                        const SizedBox(height: 16),
                        WebForm.labeledField('Priority', _webPriorityField()),
                        const SizedBox(height: 16),
                        WebForm.labeledField(
                          'Task Title *',
                          _buildTextField(
                            controller: _titleController,
                            hintText: 'Enter task title',
                          ),
                        ),
                        const SizedBox(height: 16),
                        WebForm.labeledField(
                          'Description',
                          _buildTextField(
                            controller: _descriptionController,
                            hintText: 'Enter description',
                            maxLines: 4,
                          ),
                        ),
                        const SizedBox(height: 16),
                        WebForm.labeledField(
                          'Attach Images',
                          _buildImageUploadSection(),
                        ),
                        const SizedBox(height: 100),
                      ],
                    ),
                  ),
                ),
                _buildBottomButtons(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
      child: Row(
        children: [
          IconButton(
            onPressed: () {
              if (GoRouter.maybeOf(context) != null) {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go(Routes.tasks);
                }
              } else {
                Navigator.of(context).maybePop();
              }
            },
            icon: const Icon(Icons.arrow_back, color: Colors.black87, size: 24),
          ),
          Text(
            widget.isEdit ? 'Update Individual Task' : 'Create Individual Task',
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

  Widget _buildContactCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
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
      child: Column(
        children: [
          Container(
            width: 51,
            height: 51,
            decoration: const BoxDecoration(
              color: Color(0xFFDCEBDD),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.person_outline,
              color: Color(0xFF278245),
              size: 26,
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Contact Information',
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
            'Who and where the work is for',
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 15,
              fontWeight: FontWeight.w500,
              color: Colors.black.withValues(alpha: 0.4),
              letterSpacing: -0.45,
            ),
          ),
          const SizedBox(height: 22),
          _nameField(),
          const SizedBox(height: 16),
          _companyNameField(),
          const SizedBox(height: 16),
          _phoneField(),
          const SizedBox(height: 16),
          _branchField(),
          const SizedBox(height: 16),
          _addressField(),
        ],
      ),
    );
  }

  Widget _buildTextField({
    Key? key,
    required TextEditingController controller,
    required String hintText,
    int maxLines = 1,
    TextInputType? keyboardType,
    List<TextInputFormatter>? inputFormatters,
    TextCapitalization textCapitalization = TextCapitalization.none,
    ValueChanged<String>? onChanged,
    bool hasError = false,
  }) {
    final radius = WebForm.radius(maxLines > 1 ? 24.0 : 32.0);
    const errorColor = Color(0xFFD32F2F);
    Widget? hintWidget;
    if (hintText.contains(' *')) {
      final idx = hintText.lastIndexOf(' *');
      final base = hintText.substring(0, idx);
      hintWidget = Text.rich(
        TextSpan(
          style: TextStyle(
            fontFamily: 'Montserrat',
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: Colors.black.withValues(alpha: 0.4),
          ),
          children: [
            TextSpan(text: base),
            const TextSpan(
              text: ' *',
              style: TextStyle(color: Color(0xFFE57373)),
            ),
          ],
        ),
      );
    }
    return Material(
      color: Colors.white,
      elevation: kIsWeb ? 0 : 2,
      shadowColor: Colors.black.withValues(alpha: 0.08),
      shape: WebForm.fieldShape(radius),
      child: TextField(
        key: key,
        controller: controller,
        maxLines: maxLines,
        keyboardType: maxLines > 1 ? TextInputType.multiline : keyboardType,
        inputFormatters: inputFormatters,
        textCapitalization: textCapitalization,
        onChanged: onChanged,
        cursorColor: _green,
        style: const TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 15,
          fontWeight: FontWeight.w500,
          color: Colors.black,
        ),
        decoration: InputDecoration(
          hintText: hintWidget == null ? hintText : null,
          hint: hintWidget,
          hintStyle: hintWidget == null
              ? TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: Colors.black.withValues(alpha: 0.4),
                )
              : null,
          filled: true,
          fillColor: Colors.white,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(radius),
            borderSide: hasError
                ? const BorderSide(color: errorColor, width: 1.5)
                : BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(radius),
            borderSide: BorderSide(
              color: hasError ? errorColor : _green,
              width: 1.5,
            ),
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(radius),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }

  void _openExistingImagePreview(int index) {
    if (index < 0 || index >= _existingImages.length) return;
    showUploadedImagePreviewDialog(
      context,
      networkUrl: mediaUrl(_existingImages[index]),
      title: 'Uploaded Image ${index + 1}',
      onRemove: () => setState(() => _existingImages.removeAt(index)),
    );
  }

  void _openImagePreview(int index) {
    if (index < 0 || index >= _selectedImages.length) return;
    showUploadedImagePreviewDialog(
      context,
      file: _selectedImages[index],
      title: 'Uploaded Image ${_existingImages.length + index + 1}',
      onRemove: () => setState(() => _selectedImages.removeAt(index)),
    );
  }

  void _showImagePickerDialog() {
    if (_totalImagesCount >= maxTaskImages) {
      _showMaxImagesMessage();
      return;
    }
    if (kIsWeb) {
      showImageUploadDialog(
        context,
        onGallery: () => _addImage(ImageSource.gallery),
        onCamera: () => _addImage(ImageSource.camera),
      );
      return;
    }
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheet) => Container(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'Upload Image',
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: Colors.black87,
              ),
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _imagePickerOption(Icons.camera_alt, 'Camera', () {
                  Navigator.pop(sheet);
                  _addImage(ImageSource.camera);
                }),
                _imagePickerOption(Icons.photo_library, 'Gallery', () {
                  Navigator.pop(sheet);
                  _addImage(ImageSource.gallery);
                }),
              ],
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _imagePickerOption(IconData icon, String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: const Color(0xFFE8F5E9),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, color: _green, size: 28),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: Colors.black87,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImageUploadSection() {
    final showMobileInlinePreviews = !kIsWeb && _totalImagesCount > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          onTap: _showImagePickerDialog,
          child: Container(
            width: double.infinity,
            height: showMobileInlinePreviews ? null : 169,
            constraints: showMobileInlinePreviews
                ? const BoxConstraints(minHeight: 169)
                : null,
            padding: showMobileInlinePreviews
                ? const EdgeInsets.symmetric(horizontal: 14, vertical: 14)
                : null,
            decoration: kIsWeb
                ? WebForm.uploadDecoration()
                : BoxDecoration(
                    color: const Color(0xFFEBEDFF),
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.08),
                        blurRadius: 16,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
            child: showMobileInlinePreviews
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (int index = 0;
                              index < _existingImages.length;
                              index++)
                            RemovableImageThumb(
                              networkUrl: mediaUrl(_existingImages[index]),
                              size: 84,
                              borderColor: const Color(0xFFD0D5EE),
                              removeButtonKey: ValueKey(
                                'individual-existing-image-remove-cross-$index',
                              ),
                              onTap: () => _openExistingImagePreview(index),
                              onRemove: () => setState(
                                () => _existingImages.removeAt(index),
                              ),
                            ),
                          for (int index = 0;
                              index < _selectedImages.length;
                              index++)
                            RemovableImageThumb(
                              file: _selectedImages[index],
                              size: 84,
                              borderColor: const Color(0xFFD0D5EE),
                              removeButtonKey: ValueKey(
                                'individual-image-remove-cross-$index',
                              ),
                              onTap: () => _openImagePreview(index),
                              onRemove: () => setState(
                                () => _selectedImages.removeAt(index),
                              ),
                            ),
                          if (_totalImagesCount < maxTaskImages)
                            Container(
                              width: 92,
                              height: 92,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.78),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: const Color(0xFF9AC2A3),
                                  width: 1.2,
                                ),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.add_photo_alternate_outlined,
                                    color: const Color(0xFF106220)
                                        .withValues(alpha: 0.85),
                                    size: 24,
                                  ),
                                  const SizedBox(height: 6),
                                  const Text(
                                    'Add image',
                                    style: TextStyle(
                                      fontFamily: 'Montserrat',
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF106220),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '$_totalImagesCount/$maxTaskImages images • Jpg,Png upto 5MB',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: Colors.black.withValues(alpha: 0.55),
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
                        child: Icon(
                          Icons.cloud_upload_outlined,
                          color: Colors.black.withValues(alpha: 0.55),
                          size: 24,
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Please upload your image here',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: Colors.black,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _totalImagesCount > 0
                            ? '$_totalImagesCount/$maxTaskImages images • Jpg,Png upto 5MB'
                            : 'Jpg,Png upto 5MB (Max 3 images)',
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
        ),
        if (kIsWeb && _totalImagesCount > 0) ...[
          const SizedBox(height: 16),
          SizedBox(
            height: 112,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(top: 8),
              children: [
                for (int index = 0; index < _existingImages.length; index++)
                  Container(
                    margin: const EdgeInsets.only(right: 14),
                    child: RemovableImageThumb(
                      networkUrl: mediaUrl(_existingImages[index]),
                      size: 88,
                      borderColor: Colors.black.withValues(alpha: 0.45),
                      removeButtonKey: ValueKey(
                        'individual-existing-image-remove-cross-$index',
                      ),
                      onTap: () => _openExistingImagePreview(index),
                      onRemove: () =>
                          setState(() => _existingImages.removeAt(index)),
                    ),
                  ),
                for (int index = 0; index < _selectedImages.length; index++)
                  Container(
                    margin: const EdgeInsets.only(right: 14),
                    child: RemovableImageThumb(
                      file: _selectedImages[index],
                      size: 88,
                      borderColor: Colors.black.withValues(alpha: 0.45),
                      removeButtonKey: ValueKey(
                        'individual-image-remove-cross-$index',
                      ),
                      onTap: () => _openImagePreview(index),
                      onRemove: () =>
                          setState(() => _selectedImages.removeAt(index)),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildBottomButtons({bool webTop = false}) {
    final buttons = Row(
      children: [
        Expanded(
          child: GestureDetector(
            onTap: _resetForm,
            child: Container(
              height: kIsWeb ? 40 : 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: kIsWeb ? const Color(0xFFF4F8F4) : Colors.white,
                borderRadius: BorderRadius.circular(kIsWeb ? 12 : 32),
                border: Border.all(
                  color: kIsWeb
                      ? const Color(0xFFD5E3D7)
                      : const Color(0x80155622),
                ),
              ),
              child: kIsWeb
                  ? const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.refresh_rounded,
                            size: 16, color: Color(0xFF416B49),),
                        SizedBox(width: 6),
                        Text(
                          'Reset',
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF416B49),
                          ),
                        ),
                      ],
                    )
                  : const Text(
                      'Reset',
                      style: TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF0E501B),
                      ),
                    ),
            ),
          ),
        ),
        const SizedBox(width: kIsWeb ? 10 : 16),
        Expanded(
          child: GestureDetector(
            key: const ValueKey('individual-task-save-button'),
            onTap: _save,
            child: Container(
              height: kIsWeb ? 40 : 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF138A2A), _green],
                ),
                borderRadius: BorderRadius.circular(kIsWeb ? 12 : 32),
                boxShadow: kIsWeb
                    ? [
                        BoxShadow(
                          color: _green.withValues(alpha: 0.18),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ]
                    : null,
              ),
              child: kIsWeb
                  ? const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.check_rounded,
                            size: 16, color: Colors.white,),
                        SizedBox(width: 6),
                        Text(
                          'Save',
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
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
      ],
    );

    return Container(
      padding: kIsWeb
          ? WebForm.barPadding
          : const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: kIsWeb
          ? webTop
              ? const BoxDecoration(
                  color: Colors.white,
                  border: Border(bottom: BorderSide(color: WebForm.line)),
                )
              : WebForm.barDecoration
          : const BoxDecoration(color: Colors.white),
      child: SafeArea(
        top: false,
        child: kIsWeb
            ? Align(
                alignment: Alignment.centerRight,
                child: SizedBox(
                  width: 300,
                  child: buttons,
                ),
              )
            : buttons,
      ),
    );
  }
}
