import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/data/evergreen_repository.dart';
import '../../../../core/router/routes.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../core/models/backend_models.dart' hide TaskStatus;
import '../../../../core/utils/task_meta.dart';
import '../../../../shared/providers/auth_state_provider.dart';
import '../../../../shared/widgets/uploaded_image_preview.dart';
import '../../../../web/widgets/web_form_kit.dart';
import '../../../../web/widgets/web_header_actions.dart';
import '../../../auth/domain/models/user_model.dart';
import '../../../branches/data/branch_provider.dart';
import '../../../pickers/presentation/screens/location_picker_screen.dart';
import '../../domain/models/amc_contract.dart';
import '../../../pickers/presentation/screens/company_picker_screen.dart';
import '../../../pickers/presentation/screens/equipment_picker_screen.dart';
import '../../data/equipment_provider.dart' show equipmentInfoProvider;
import '../../../tasks/data/task_provider.dart';
import '../../../tasks/domain/models/task_item.dart';
import '../../../tasks/presentation/widgets/task_workflow.dart';

/// Raise a ticket (`user/createTask`) or edit one (`user/updateTask`).
///
/// Company and equipment come from the backend; client roles are limited to
/// their own companies (and locked when they have just one). The backend
/// generates the ticket number. Images are uploaded to the `tasks` folder
/// first and sent as URLs for both new and edited tickets.
class AddTaskScreen extends ConsumerStatefulWidget {
  /// Backend company id to preselect (non-numeric values are ignored).
  final String companyId;
  final String? companyName;

  /// When opened from an equipment's detail screen, prefer this id.
  final int? preselectEquipmentId;

  /// Fallback label when id is missing (legacy callers).
  final String? preselectEquipment;

  /// Optional make/model/serial/EG serial used to disambiguate same-name units.
  final Map<String, String>? preselectEquipmentSpecs;

  /// Edit mode: `{'taskId': <backend task id>}`.
  final Map<String, dynamic>? editTask;

  /// Whether this is edit mode
  final bool isEdit;

  /// Test-only override to exercise the Web layout on VM.
  final bool? isWebOverride;

  /// Optional test hook overriding [pickImageFrom].
  final Future<XFile?> Function(ImageSource)? imagePickerOverride;

  const AddTaskScreen({
    super.key,
    required this.companyId,
    this.companyName,
    this.preselectEquipmentId,
    this.preselectEquipment,
    this.preselectEquipmentSpecs,
    this.editTask,
    this.isEdit = false,
    @visibleForTesting this.isWebOverride,
    @visibleForTesting this.imagePickerOverride,
  });

  @override
  ConsumerState<AddTaskScreen> createState() => _AddTaskScreenState();
}

class _AddTaskScreenState extends ConsumerState<AddTaskScreen>
    with WebHeaderActionsMixin {
  /// Selected company name; each backend company row is one branch of it.
  String? _companyName;

  /// Selected branch (backend company id).
  int? _companyId;
  int? _equipmentId;

  /// Kept locally so Create Task does not need to watch the full company
  /// equipment list just to show the selected unit.
  Equipment? _pickedEquipment;
  final _issueTypeController = TextEditingController();
  final _locationController = TextEditingController();

  /// Once the user types a location, picking company / equipment no longer
  /// overwrites it.
  bool _locationEdited = false;
  final _subjectController = TextEditingController();
  final _descriptionController = TextEditingController();

  /// Existing server images retained when editing a raised task.
  final List<String> _existingImages = [];

  /// Locally picked images (uploaded on save).
  final List<XFile> _selectedImages = [];

  int get _totalImagesCount => _existingImages.length + _selectedImages.length;

  bool _prefilledEdit = false;
  bool _preselectedEquipment = false;
  bool _refreshedMissingEquipment = false;
  bool _refreshedMissingIssueType = false;
  bool _autoSelectedCompany = false;
  Company? _selectedCompany;

  /// Record id carried in the URL so an edit page survives a browser refresh
  /// (GoRouter's in-memory `extra` is lost on reload).
  String? _routeTaskId;
  bool _routeTaskIdChecked = false;

  String? get _editTaskId =>
      widget.editTask?['taskId']?.toString() ?? _routeTaskId;

  bool get _isEdit => widget.isEdit || _editTaskId != null;

  /// Legacy tickets or id-only payloads are resolved to their label once
  /// [issueTypesProvider] loads.
  int? _pendingEditIssueTypeId;
  CallType? _pendingEditCallType;

  bool get _isWebLayout => widget.isWebOverride ?? kIsWeb;

  @override
  void initState() {
    super.initState();
    _companyId = int.tryParse(widget.companyId);
    // Warm reference data in the background; the form paints immediately.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(companiesProvider.future);
      ref.read(issueTypesProvider.future);
      final companyId = _companyId;
      if (companyId != null) {
        ref.read(equipmentsProvider(companyId).future);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_routeTaskIdChecked) return;
    _routeTaskIdChecked = true;
    if (kIsWeb) {
      _routeTaskId =
          GoRouterState.of(context).uri.queryParameters['taskId']?.trim();
      if (_routeTaskId != null && _routeTaskId!.isEmpty) _routeTaskId = null;
    }
  }

  @override
  void dispose() {
    _issueTypeController.dispose();
    _locationController.dispose();
    _subjectController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  TaskItem? _editingTask(List<TaskItem> tasks) {
    final id = _editTaskId;
    if (!_isEdit || id == null) return null;
    for (final t in tasks) {
      if (t.id == id) return t;
    }
    return null;
  }

  String _extractIssueTypeFromTask(TaskItem t) {
    final direct = (t.source?.issueTypeLabel ?? '').trim();
    if (direct.isNotEmpty) return direct;
    final raw = t.source?.raw ?? const <String, dynamic>{};
    final rawTask = raw['task'] is Map ? raw['task'] as Map : raw;
    for (final container in [rawTask, raw]) {
      final nested = container['issue_type'] ?? container['issueType'];
      if (nested is Map) {
        for (final k in const ['name', 'title', 'label', 'issue_type_name']) {
          final v = '${nested[k] ?? ''}'.trim();
          if (v.isNotEmpty && v != 'null') return v;
        }
      } else if (nested is String) {
        final v = nested.trim();
        if (v.isNotEmpty && v != 'null') return v;
      }
      for (final key in const ['issue_type_name', 'issueTypeName']) {
        final v = '${container[key] ?? ''}'.trim();
        if (v.isNotEmpty && v != 'null') return v;
      }
      final call = CallType.fromKey(
        container['call_type'] ?? container['callType'],
      );
      if (call != null) return call.label;
    }
    return '';
  }

  /// Floor is an equipment attribute, not a form field. Resolve it from every
  /// source available at Save time so it can be stored with the ticket and
  /// redisplayed after refresh.
  String _resolveFloorForTask(TaskItem? editing) {
    String floorOf(Equipment? e) => (e?.floor ?? '').trim();
    final direct = floorOf(_pickedEquipment);
    if (direct.isNotEmpty) return direct;
    final original = floorOf(editing?.source?.equipment);
    if (original.isNotEmpty) return original;

    final equipmentId = _equipmentId ?? editing?.equipmentId;
    if (equipmentId != null && equipmentId > 0) {
      final infoFloor = floorOf(
        ref.read(equipmentInfoProvider('$equipmentId')).valueOrNull?.equipment,
      );
      if (infoFloor.isNotEmpty) return infoFloor;
      for (final companyId in <int?>[_companyId, null]) {
        final list = ref.read(equipmentsProvider(companyId)).valueOrNull ??
            const <Equipment>[];
        for (final e in list) {
          if (e.id == equipmentId) {
            final floor = floorOf(e);
            if (floor.isNotEmpty) return floor;
          }
        }
      }
    }
    final fromTicket = taskFloorFromLocation(editing?.source?.location) ?? '';
    return fromTicket.trim();
  }

  void _prefillFrom(TaskItem t) {
    _prefilledEdit = true;
    _companyId = t.companyId ?? _companyId;
    _equipmentId = t.equipmentId;
    final issueName = _extractIssueTypeFromTask(t);
    if (issueName.isNotEmpty) {
      _issueTypeController.text = issueName;
    } else if (t.source?.issueTypeId != null) {
      _pendingEditIssueTypeId = t.source!.issueTypeId;
    } else if (t.callType != null) {
      _pendingEditCallType = t.callType;
    }
    final location = stripTaskMetaFromLocation(t.source?.location ?? '');
    if (location.isNotEmpty) {
      _locationController.text = location;
      _locationEdited = true;
    }
    _subjectController.text = t.source?.name ?? t.title;
    _descriptionController.text = t.description;
    _existingImages
      ..clear()
      ..addAll(t.editableImageValues);
  }

  void _openExistingImagePreview(int index) {
    if (index < 0 || index >= _existingImages.length) return;
    showUploadedImagePreviewDialog(
      context,
      networkUrl: mediaUrl(_existingImages[index]),
      title: 'Uploaded Image ${index + 1}',
      onRemove: () => _removeExistingImage(index),
    );
  }

  void _openTaskImagePreview(int index) {
    if (index < 0 || index >= _selectedImages.length) return;
    showUploadedImagePreviewDialog(
      context,
      file: _selectedImages[index],
      title: 'Uploaded Image ${_existingImages.length + index + 1}',
      onRemove: () => _removeImage(index),
    );
  }

  void _showMaxImagesMessage() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(maxTaskImagesMessage),
          backgroundColor: Color(0xFF106220),
        ),
      );
  }

  void _showImagePickerDialog() {
    if (_totalImagesCount >= maxTaskImages) {
      _showMaxImagesMessage();
      return;
    }
    final l10n = AppLocalizations.of(context);
    if (kIsWeb) {
      showImageUploadDialog(
        context,
        title: l10n?.uploadImage ?? 'Upload Image',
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
      builder: (context) => Container(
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
            Text(
              l10n?.uploadImage ?? 'Upload Image',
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
                _buildImagePickerOption(
                  icon: Icons.camera_alt,
                  label: l10n?.camera ?? 'Camera',
                  onTap: () {
                    Navigator.pop(context);
                    _addImage(ImageSource.camera);
                  },
                ),
                _buildImagePickerOption(
                  icon: Icons.photo_library,
                  label: l10n?.gallery ?? 'Gallery',
                  onTap: () {
                    Navigator.pop(context);
                    _addImage(ImageSource.gallery);
                  },
                ),
              ],
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildImagePickerOption({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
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
            child: Icon(
              icon,
              color: const Color(0xFF106220),
              size: 28,
            ),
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

  void _removeExistingImage(int index) {
    setState(() {
      _existingImages.removeAt(index);
    });
  }

  void _removeImage(int index) {
    setState(() {
      _selectedImages.removeAt(index);
    });
  }

  void _resetForm() {
    setState(() {
      if (!_isEdit && !_companyLocked) {
        _companyName = null;
        _companyId = null;
      }
      _locationController.clear();
      _locationEdited = false;
      if (!_isEdit) {
        _equipmentId = null;
        _pickedEquipment = null;
        _preselectedEquipment = false;
      }
      _issueTypeController.clear();
      _pendingEditIssueTypeId = null;
      _pendingEditCallType = null;
      _subjectController.clear();
      _descriptionController.clear();
      _existingImages.clear();
      if (_isEdit) {
        final editing = _editingTask(
          ref.read(taskItemsProvider).valueOrNull ?? const [],
        );
        if (editing != null) {
          _existingImages.addAll(editing.editableImageValues);
        }
      }
      _selectedImages.clear();
    });
  }

  bool _companyLocked = false;

  void _snack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  static const _inactiveCompanyMessage =
      'This company is inactive. Task and Equipment creation is not allowed.';

  Future<List<Company>> _cachedOrFetchCompanies() async {
    final cached = ref.read(companiesProvider).valueOrNull;
    if (cached != null) return cached;
    try {
      return await ref.read(companiesProvider.future);
    } catch (_) {
      return const <Company>[];
    }
  }

  /// Company status from [companiesProvider] (using cached data when loaded to
  /// avoid an extra full-catalog round-trip before every create).
  Future<bool> _mobileCreateBlockedForInactiveCompany() async {
    if (kIsWeb || _isEdit || _companyId == null) return false;
    final latest = await _cachedOrFetchCompanies();
    if (!mounted) return true;
    for (final company in latest) {
      if (company.id == _companyId) return !company.hasActiveStatus;
    }
    return false;
  }

  Future<void> _saveTask(
    TaskItem? editing,
    List<IssueType> issueTypes,
    ActiveEquipmentTask? activeTask,
  ) async {
    final subject = _subjectController.text.trim();
    final l10n = AppLocalizations.of(context);
    if (_companyName == null)
      return _snack(l10n?.pleaseSelectCompany ?? 'Please select a company');
    if (_companyId == null)
      return _snack(l10n?.pleaseSelectBranch ?? 'Please select a branch');
    if (kIsWeb && !_isEdit) {
      final latestCompanies = await _cachedOrFetchCompanies();
      if (!mounted) return;
      Company? matched;
      for (final c in latestCompanies) {
        if (c.id == _companyId) {
          matched = c;
          break;
        }
      }
      if (matched != null && !matched.isActive) {
        _snack(
          'Cannot create a task for an inactive company. Please select an active company.',
        );
        return;
      }
    }
    if (await _mobileCreateBlockedForInactiveCompany()) {
      if (!mounted) return;
      _snack(_inactiveCompanyMessage);
      return;
    }
    if (_equipmentId == null)
      return _snack(l10n?.pleaseSelectEquipment ?? 'Please select equipment');
    if (!_isEdit && activeTask != null) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text(
            'Task already present',
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontWeight: FontWeight.w700,
              fontSize: 18,
            ),
          ),
          content: Text(
            'A task is already present on this equipment '
            '(Ticket ${activeTask.displayTicketNo} — ${activeTask.status.label}). '
            'Finish or close it before raising another.',
            style: const TextStyle(fontFamily: 'Montserrat', fontSize: 14),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }
    final issueTypeText = _issueTypeController.text.trim();
    if (issueTypeText.isEmpty) {
      return _snack(l10n?.pleaseChooseIssueType ?? 'Please enter issue type');
    }
    if (issueTypeText.length > 60) {
      return _snack('Issue type must be at most 60 characters');
    }
    if (subject.isEmpty)
      return _snack(l10n?.pleaseEnterSubject ?? 'Please enter a subject');
    // Free-text issue type for every role (incl. company manager / POC).
    // Backend find-or-creates via issue_type_name — do not call createIssueType
    // (that endpoint is admin-only and caused the permission toast). Still
    // attach an existing cached/all IssueType match when present so backends
    // that inspect issue_type_link / call_type also bind it immediately.
    IssueType? matchedIssueType;
    final normalizedIssueType = issueTypeText.toLowerCase();
    IssueType? matchIn(List<IssueType> list) {
      for (final it in list) {
        if (it.name.trim().toLowerCase() == normalizedIssueType ||
            (it.callType != null &&
                (it.callType!.label.toLowerCase() == normalizedIssueType ||
                    it.callType!.key == normalizedIssueType))) {
          return it;
        }
      }
      return null;
    }

    final candidateIssueTypes = <IssueType>[
      ...issueTypes,
      if (ref.exists(allIssueTypesProvider))
        ...(ref.read(allIssueTypesProvider).valueOrNull ?? const <IssueType>[]),
    ];
    matchedIssueType = matchIn(candidateIssueTypes);
    if (matchedIssueType == null) {
      try {
        final fresh = await ref.refresh(issueTypesProvider.future);
        matchedIssueType = matchIn(fresh);
      } catch (_) {}
    }
    if (matchedIssueType == null) {
      try {
        final freshAll = await ref.refresh(allIssueTypesProvider.future);
        matchedIssueType = matchIn(freshAll);
      } catch (_) {}
    }
    final location = _locationController.text.trim();
    final floor = _resolveFloorForTask(editing);
    // Persist the ticket values the list endpoint does not reliably return.
    // The markers are stripped when the form is reopened and read by Task
    // Details, so Issue Type and Floor survive a refresh.
    final persistedLocation = withTaskMeta(
      location,
      issueType: issueTypeText,
      floor: floor,
    );

    final actions = ref.read(taskActionsProvider);
    final description = _descriptionController.text.trim();
    final knownBranches = ref.exists(branchesProvider)
        ? [
            for (final b
                in ref.read(branchesProvider).valueOrNull ?? const <Never>[])
              b.name,
          ]
        : const <String>[];
    final companyBranch =
        _selectedCompany?.branchName.trim() ?? editing?.branchName.trim() ?? '';
    final locBranchKey = extractKnownBranchKeyFromText(
      location,
      knownBranches: knownBranches,
    );
    var resolvedBranch = companyBranch;
    if (locBranchKey.isNotEmpty) {
      final companyBranchKey = normalizeBranchLocationKey(companyBranch);
      if (companyBranchKey.isEmpty || companyBranchKey != locBranchKey) {
        resolvedBranch = location.trim();
        for (final b in knownBranches) {
          if (normalizeBranchLocationKey(b) == locBranchKey) {
            resolvedBranch = b;
            break;
          }
        }
      }
    }
    final branchArg =
        resolvedBranch.trim().isEmpty ? null : resolvedBranch.trim();

    final bool ok;
    if (_isEdit) {
      if (editing == null)
        return _snack(
            l10n?.taskNoLongerAvailable ?? 'This task is no longer available');
      ok = await runTaskAction(
        context,
        () => actions.update(
          editing,
          name: subject,
          description: description,
          issueType: matchedIssueType,
          issueTypeName: issueTypeText,
          equipmentId: editing.equipmentId ?? _equipmentId,
          location: persistedLocation,
          branchName: branchArg,
          imageFiles: List.of(_selectedImages),
          retainedImages: List.of(_existingImages),
        ),
        success: l10n?.taskUpdatedSuccessfully ?? 'Task updated successfully',
      );
    } else {
      final user = ref.read(currentUserProvider);
      if (user == null)
        return _snack(l10n?.pleaseSignInAgain ?? 'Please sign in again');
      ok = await runTaskAction(
        context,
        () => actions.create(
          equipmentId: _equipmentId!,
          name: subject,
          description: description,
          issueType: matchedIssueType,
          issueTypeName: issueTypeText,
          clientId: user.backendId,
          location: persistedLocation,
          branchName: branchArg,
          imageFiles: List.of(_selectedImages),
        ),
        success: l10n?.taskCreatedSuccessfully ?? 'Task created successfully',
      );
    }
    if (ok && mounted) {
      ref.invalidate(tasksProvider);
      if (!_isEdit) {
        // Drop local selection so a stuck Create Task page cannot show the
        // banner for the ticket that was just raised.
        final raisedOn = _equipmentId;
        setState(() {
          _equipmentId = null;
          _pickedEquipment = null;
          _preselectedEquipment = false;
          _issueTypeController.clear();
          _selectedImages.clear();
          _subjectController.clear();
          _descriptionController.clear();
        });
        if (raisedOn != null) {
          ref.invalidate(activeTaskForEquipmentProvider(raisedOn));
        }
        // Sidebar opens Create Task with go(), so pop often fails — leave.
        if (GoRouter.maybeOf(context) != null) {
          context.go(Routes.tasks);
        } else {
          await Navigator.of(context).maybePop(true);
        }
      } else if (GoRouter.maybeOf(context) != null) {
        if (context.canPop()) {
          context.pop(true);
        } else {
          context.go(Routes.tasks);
        }
      } else {
        await Navigator.of(context).maybePop(true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final user = ref.watch(currentUserProvider);
    final role = ref.watch(currentUserRoleProvider);
    final tasksAsync = ref.watch(taskItemsProvider);
    final editing = _editingTask(tasksAsync.valueOrNull ?? const []);
    if (editing != null && !_prefilledEdit) _prefillFrom(editing);

    // Client roles may only raise tickets for their own companies.
    var companies = ref.watch(companiesProvider);
    final userCompanies = user?.companies ?? const <UserCompany>[];
    final ownIds = userCompanies.map((c) => c.id).toSet();
    _allowedCompanyIds = role.isClientSide && ownIds.isNotEmpty ? ownIds : null;
    if (role.isClientSide && ownIds.isNotEmpty) {
      companies = companies.whenData(
        (list) => list.where((c) => ownIds.contains(c.id)).toList(),
      );
    }
    final companyList = companies.valueOrNull ?? const <Company>[];
    Company? selectedCompany;
    for (final c in companyList) {
      if (c.id == _companyId) selectedCompany = c;
    }

    // Editing an existing task locks company, branch, and equipment.
    if (_isEdit) {
      _companyLocked = true;
      if (selectedCompany != null) {
        _companyName ??= selectedCompany.name;
      }
    } else if (role.isClientSide && companyList.isNotEmpty) {
      final uniqueNames = {for (final c in companyList) c.name};
      _companyLocked = uniqueNames.length == 1 || companyList.length == 1;

      if (selectedCompany == null) {
        if (companyList.length == 1) {
          selectedCompany = companyList.first;
        } else if (uniqueNames.length == 1) {
          _companyName = uniqueNames.first;
          final named = [
            for (final c in companyList)
              if (c.name == _companyName) c,
          ];
          if (named.length == 1) selectedCompany = named.first;
        }
      }
      if (selectedCompany != null) {
        _companyId = selectedCompany.id;
        _companyName = selectedCompany.name;
        _autoSelectedCompany = true;
      }
    } else {
      _companyLocked = false;
      if (selectedCompany != null) {
        _companyName ??= selectedCompany.name;
      } else if (_companyName == null && companyList.isNotEmpty) {
        final pre = widget.companyName?.trim().toLowerCase();
        if (pre != null && pre.isNotEmpty) {
          for (final c in companyList) {
            if (c.name.toLowerCase() == pre) _companyName = c.name;
          }
        }
      }
    }
    _selectedCompany = selectedCompany;
    if (selectedCompany != null) {
      _companyName ??= selectedCompany.name;
    }

    // Do not watch the company equipment list on every Create Task open —
    // that network call made the module feel slow. Resolve when preselecting,
    // editing, or when the selected unit is missing Floor details.
    final needsEquipmentResolve = _companyId != null &&
        ((!_preselectedEquipment &&
                _pickedEquipment == null &&
                (widget.preselectEquipmentId != null ||
                    (widget.preselectEquipment?.trim().isNotEmpty ?? false) ||
                    (_isEdit && _equipmentId != null))) ||
            (_equipmentId != null &&
                ((_pickedEquipment?.floor ?? '').trim().isEmpty)));
    final equipments = needsEquipmentResolve
        ? ref.watch(equipmentsProvider(_companyId))
        : null;
    final equipmentList = equipments?.valueOrNull ?? const <Equipment>[];
    if (needsEquipmentResolve && equipmentList.isNotEmpty) {
      final byId = _equipmentId ??
          widget.preselectEquipmentId ??
          (_isEdit ? _equipmentId : null);
      final preName = widget.preselectEquipment?.trim().toLowerCase() ?? '';
      final specs = widget.preselectEquipmentSpecs ?? const <String, String>{};
      final preEg = (specs['egSerialNumber'] ?? '').trim().toLowerCase();
      final preSerial = (specs['serialNumber'] ?? '').trim().toLowerCase();

      Equipment? match;
      if (byId != null) {
        for (final e in equipmentList) {
          if (e.id == byId) {
            match = e;
            break;
          }
        }
        if (match == null && !_refreshedMissingEquipment) {
          // List is stale; refresh once and wait for the next build.
          _refreshedMissingEquipment = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || _preselectedEquipment) return;
            ref.invalidate(equipmentsProvider);
          });
        }
      } else if (preName.isNotEmpty) {
        final candidates = [
          for (final e in equipmentList)
            if (e.name.toLowerCase() == preName) e,
        ];
        if (preEg.isNotEmpty) {
          for (final e in candidates) {
            if (e.egSerialNumber.toLowerCase() == preEg) {
              match = e;
              break;
            }
          }
        }
        if (match == null && preSerial.isNotEmpty) {
          for (final e in candidates) {
            if ((e.serialNumber ?? '').toLowerCase() == preSerial) {
              match = e;
              break;
            }
          }
        }
        if (match == null && candidates.isNotEmpty) {
          match = candidates.reduce((a, b) => a.id >= b.id ? a : b);
        }
      }
      if (match != null) {
        _preselectedEquipment = true;
        _equipmentId = match.id;
        _pickedEquipment = match;
      }
    }
    Equipment? selectedEquipment = _pickedEquipment;
    if (selectedEquipment == null && _equipmentId != null) {
      for (final e in equipmentList) {
        if (e.id == _equipmentId) {
          selectedEquipment = e;
          break;
        }
      }
    }
    if (_equipmentId != null &&
        ((selectedEquipment?.floor ?? '').trim().isEmpty)) {
      final info =
          ref.watch(equipmentInfoProvider('$_equipmentId')).valueOrNull;
      final infoEq = info?.equipment;
      if (infoEq != null && (infoEq.floor ?? '').trim().isNotEmpty) {
        selectedEquipment = infoEq;
        _pickedEquipment = infoEq;
      }
    }
    if (_isEdit &&
        selectedEquipment == null &&
        editing?.source?.equipment != null) {
      selectedEquipment = editing!.source!.equipment;
    } else if (selectedEquipment != null &&
        (selectedEquipment.floor ?? '').trim().isNotEmpty) {
      _pickedEquipment = selectedEquipment;
    }
    if (!_locationEdited) {
      final loc = (selectedEquipment?.location ?? '').isNotEmpty
          ? selectedEquipment!.location!
          : selectedCompany?.location ?? '';
      if (_locationController.text != loc) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_locationEdited) _locationController.text = loc;
        });
      }
    }

    final issueTypesAsync = ref.watch(issueTypesProvider);
    final issueTypes = issueTypesAsync.valueOrNull ?? const <IssueType>[];
    final pendingIssueTypeId = _pendingEditIssueTypeId;
    final pendingCallType = _pendingEditCallType;
    if ((pendingIssueTypeId != null || pendingCallType != null) &&
        (issueTypesAsync.hasValue || issueTypesAsync.hasError)) {
      final allTypes = pendingIssueTypeId != null &&
              !issueTypes.any((it) => it.id == pendingIssueTypeId)
          ? (ref.watch(allIssueTypesProvider).valueOrNull ??
              const <IssueType>[])
          : const <IssueType>[];
      final combinedTypes = [...issueTypes, ...allTypes];
      var resolvedFromList = false;
      if (_issueTypeController.text.trim().isEmpty) {
        for (final it in combinedTypes) {
          if ((pendingIssueTypeId != null && it.id == pendingIssueTypeId) ||
              (pendingIssueTypeId == null && it.callType == pendingCallType)) {
            _issueTypeController.text = it.name;
            resolvedFromList = true;
            break;
          }
        }
        if (!resolvedFromList && pendingCallType != null) {
          _issueTypeController.text = pendingCallType.label;
          resolvedFromList = true;
        }
      } else {
        resolvedFromList = true;
      }
      if (resolvedFromList) {
        _pendingEditIssueTypeId = null;
        _pendingEditCallType = null;
      } else if (pendingIssueTypeId != null && !_refreshedMissingIssueType) {
        _refreshedMissingIssueType = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          ref.invalidate(issueTypesProvider);
        });
      }
    }

    final activeAsync = !_isEdit && _equipmentId != null
        ? ref.watch(activeTaskForEquipmentProvider(_equipmentId!))
        : null;
    // Only show after a successful fetch for this equipment id. Loading /
    // error must not reuse another unit's ticket.
    final activeTask = activeAsync?.asData?.value;

    final waitingForEdit = _isEdit &&
        editing == null &&
        tasksAsync.isLoading &&
        !tasksAsync.hasValue;

    if (_isWebLayout) {
      return _webBuild(
        companies,
        equipments,
        selectedEquipment,
        editing,
        waitingForEdit,
        issueTypes,
        activeTask,
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF7F9F7),
      body: Stack(
        children: [
          // Same patterned background treatment as the Home screen.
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
                // Header
                if (!kIsWeb) _buildHeader(),

                // Form Content
                Expanded(
                  child: waitingForEdit
                      ? const Center(
                          child: CircularProgressIndicator(
                            color: Color(0xFF106220),
                          ),
                        )
                      : SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            children: [
                              // Task Information Card
                              _buildTaskInformationCard(
                                companies,
                                _companyLocked,
                                equipments,
                                selectedEquipment,
                                activeTask,
                              ),

                              const SizedBox(height: 16),

                              WebForm.labeledField(
                                '${l10n?.issueType ?? 'Issue Type'} *',
                                _buildTextField(
                                  key: const ValueKey(
                                    'create-task-issue-type-field',
                                  ),
                                  label: l10n?.issueType ?? 'Issue Type',
                                  controller: _issueTypeController,
                                  hintText: 'Enter issue type',
                                  textCapitalization:
                                      TextCapitalization.sentences,
                                  inputFormatters: [
                                    LengthLimitingTextInputFormatter(60),
                                  ],
                                ),
                              ),

                              const SizedBox(height: 16),

                              // Subject Field
                              WebForm.labeledField(
                                '${l10n?.subject ?? 'Subject'} *',
                                _buildTextField(
                                  label: l10n?.subject ?? 'Subject',
                                  controller: _subjectController,
                                  hintText:
                                      l10n?.enterSubject ?? 'Enter subject',
                                ),
                              ),

                              const SizedBox(height: 16),

                              // Description Field
                              WebForm.labeledField(
                                l10n?.description ?? 'Description',
                                _buildTextField(
                                  label: l10n?.description ?? 'Description',
                                  controller: _descriptionController,
                                  hintText: l10n?.enterDescription ??
                                      'Enter description',
                                  maxLines: 4,
                                ),
                              ),

                              const SizedBox(height: 16),

                              // Image Upload Section
                              WebForm.labeledField(
                                'Attach Images',
                                _buildImageUploadSection(),
                              ),

                              const SizedBox(height: 100),
                            ],
                          ),
                        ),
                ),

                // Bottom Buttons
                _buildBottomButtons(editing, issueTypes, activeTask),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Web layout: labelled fields in two columns inside section cards, with the
  // actions right-aligned in a bottom bar.
  // ---------------------------------------------------------------------------

  static const _webLine = Color(0xFFE2E8E3);

  Widget _webBuild(
    AsyncValue<List<Company>> companies,
    AsyncValue<List<Equipment>>? equipments,
    Equipment? selectedEquipment,
    TaskItem? editing,
    bool waitingForEdit,
    List<IssueType> issueTypes,
    ActiveEquipmentTask? activeTask,
  ) {
    final l10n = AppLocalizations.of(context);
    // Register header actions for the page header bar
    setHeaderActions([
      WebHeaderAction(
        label: l10n?.reset ?? 'Reset',
        icon: Icons.refresh_rounded,
        onPressed: _resetForm,
        isPrimary: false,
      ),
      if (_isEdit)
        WebHeaderAction(
          label: 'Update',
          icon: Icons.check_rounded,
          onPressed: () => _saveTask(editing, issueTypes, activeTask),
          isPrimary: true,
        ),
    ]);
    setPageTitle(_isEdit ? 'Update Task' : null);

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
          // Content without the buttons bar (buttons are now in header)
          waitingForEdit
              ? const Center(
                  child: CircularProgressIndicator(
                    color: Color(0xFF106220),
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
                  child: WebForm.split(
                    _webSection(
                      header: true,
                      children: [
                        _webLabelled(
                          l10n?.company ?? 'Company',
                          _companyField(companies, _companyLocked),
                          Icons.apartment_rounded,
                        ),
                        const SizedBox(height: 18),
                        _webLabelled(
                          l10n?.branch ?? 'Branch',
                          _branchDropdown(
                            companies,
                            _companyLocked,
                          ),
                          Icons.account_tree_rounded,
                        ),
                        const SizedBox(height: 18),
                        _webLabelled(
                          l10n?.location ?? 'Location',
                          TextField(
                            controller: _locationController,
                            onChanged: (_) => _locationEdited = true,
                            decoration: InputDecoration(
                              hintText:
                                  'Enter location (e.g. Block B, 2nd Floor)',
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                          Icons.location_on_outlined,
                        ),
                        const SizedBox(height: 18),
                        _webLabelled(
                          '${l10n?.equipment ?? 'Equipment'} *',
                          _equipmentField(
                            equipments,
                            selectedEquipment,
                          ),
                          Icons.layers_outlined,
                        ),
                        if (selectedEquipment != null) ...[
                          const SizedBox(height: 18),
                          _buildEquipmentSpecifications(
                            selectedEquipment,
                          ),
                        ],
                      ],
                    ),
                    _webSection(
                      children: [
                        _webLabelled(
                          '${l10n?.issueType ?? 'Issue Type'} *',
                          _buildTextField(
                            key: const ValueKey(
                              'create-task-issue-type-field',
                            ),
                            label: l10n?.issueType ?? 'Issue Type',
                            controller: _issueTypeController,
                            hintText: 'Enter issue type',
                            textCapitalization: TextCapitalization.sentences,
                            inputFormatters: [
                              LengthLimitingTextInputFormatter(60),
                            ],
                          ),
                          Icons.sell_outlined,
                        ),
                        const SizedBox(height: 18),
                        _webLabelled(
                          '${l10n?.subject ?? 'Subject'} *',
                          _buildTextField(
                            label: l10n?.subject ?? 'Subject',
                            controller: _subjectController,
                            hintText: l10n?.enterSubject ?? 'Enter subject',
                          ),
                          Icons.edit_outlined,
                        ),
                        const SizedBox(height: 18),
                        _webLabelled(
                          'Description',
                          _buildTextField(
                            label: l10n?.description ?? 'Description',
                            controller: _descriptionController,
                            hintText:
                                l10n?.enterDescription ?? 'Enter description',
                            maxLines: 4,
                          ),
                          Icons.notes_rounded,
                        ),
                        const SizedBox(height: 20),
                        WebForm.labeledField(
                          'Attach Images',
                          _buildImageUploadSection(),
                        ),
                        const SizedBox(height: 24),
                        if (!_isEdit)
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
                                    onTap: () => _saveTask(
                                        editing, issueTypes, activeTask),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 24),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            Icons.add_task,
                                            color: Colors.white,
                                            size: 20,
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            'Create',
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
                    leftFlex: 2,
                    rightFlex: 3,
                  ),
                ),
        ],
      ),
    );
  }

  /// White section card; with [header], it opens with the Task Information
  /// badge, title and subtitle aligned to the left.
  Widget _webSection({bool header = false, required List<Widget> children}) {
    final l10n = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(26, 24, 26, 26),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _webLine),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (header) ...[
            Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: const Color(0xFFDCEBDD),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: const Icon(
                    Icons.check_box_outlined,
                    color: Color(0xFF278245),
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n?.taskInformation ?? 'Task Information',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF14201A),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        l10n?.provideBasicDetailsOfTask ??
                            'Provide basic details of the Task',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: Colors.black.withValues(alpha: 0.45),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            const Divider(height: 1, color: _webLine),
            const SizedBox(height: 22),
          ],
          ...children,
        ],
      ),
    );
  }

  Widget _webLabelled(String label, Widget field, IconData icon) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 38,
              height: 38,
              margin: const EdgeInsets.only(top: 18),
              decoration: BoxDecoration(
                color: const Color(0xFFEAF4EC),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                icon,
                size: 20,
                color: const Color(0xFF187333),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF3F4D44),
                    ),
                  ),
                  const SizedBox(height: 7),
                  field,
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Field outline: a soft bordered rectangle on web, the pill on mobile.
  ShapeBorder _fieldShape(double radius) => RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(_isWebLayout ? 12 : radius),
        side: _isWebLayout
            ? const BorderSide(color: Color(0xFFD9E2DB))
            : BorderSide.none,
      );

  /// Companies a client role may pick from (null = all).
  Set<int>? _allowedCompanyIds;

  Widget _companyField(AsyncValue<List<Company>> companies, bool locked) {
    // Always paint the company field immediately — never block the module
    // open behind "Loading companies…". Retry stays available on error.
    if (companies.hasError && !companies.hasValue) {
      return _statusField(
        'Couldn\'t load companies — tap to retry',
        onTap: () => ref.invalidate(companiesProvider),
      );
    }
    return _pickerField(
      label: 'Company',
      value: _companyName,
      onTap: locked ? null : _pickCompany,
      locked: locked,
    );
  }

  Future<void> _pickCompany() async {
    if (_isEdit) return;
    final picked = await CompanyPickerScreen.open(
      context,
      selectedId: _companyId,
      allowedIds: _allowedCompanyIds,
      disableInactive: !_isEdit,
    );
    if (picked == null || !mounted || picked.id == _companyId) return;
    setState(() {
      _companyName = picked.name;
      _companyId = picked.id;
      _equipmentId = null;
      _pickedEquipment = null;
      _preselectedEquipment = false;
    });
    // Warm the company equipment cache so Select Equipment opens instantly.
    ref.read(equipmentsProvider(picked.id).future);
  }

  Future<void> _pickLocation() async {
    final picked = await LocationPickerScreen.open(
      context,
      company: _selectedCompany,
      selected: _locationController.text,
    );
    if (picked == null || !mounted) return;
    _locationEdited = true;
    _locationController.text = picked;
  }

  Future<void> _pickEquipment() async {
    if (_isEdit) return;
    final companyId = _companyId;
    if (companyId == null) return;
    // Use the cached company equipment list — do not invalidate on open
    // (that forced a full network reload every time and made the picker slow).
    // PickerScaffold still shows cached items immediately.
    final picked = await EquipmentPickerScreen.open(
      context,
      companyId: companyId,
      selectedId: _equipmentId,
    );
    if (picked == null || !mounted) return;
    // Bind the selected id first so the UI cannot keep a previous unit's
    // active-task banner while the fresh check is in flight.
    setState(() {
      _equipmentId = picked.id;
      _pickedEquipment = picked;
      _preselectedEquipment = true;
    });
    ref.invalidate(activeTaskForEquipmentProvider(picked.id));
  }

  /// A pill field that opens a full-page picker; greyed out when [onTap] is
  /// null. Shows a lock icon when [locked] is true to indicate auto-selected value.
  Widget _pickerField({
    Key? key,
    required String label,
    required String? value,
    required VoidCallback? onTap,
    bool locked = false,
  }) {
    final enabled = onTap != null;
    return Material(
      key: key,
      color: enabled
          ? Colors.white
          : (locked ? const Color(0xFFF8FAF8) : const Color(0xFFF4F4F4)),
      elevation: enabled && !kIsWeb ? 2 : 0,
      shadowColor: Colors.black.withValues(alpha: 0.08),
      shape: _fieldShape(32),
      child: InkWell(
        borderRadius: BorderRadius.circular(kIsWeb ? 12 : 32),
        onTap: onTap,
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  value ?? label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: value != null
                        ? (locked ? const Color(0xFF2E7D32) : Colors.black)
                        : Colors.black.withValues(alpha: 0.4),
                  ),
                ),
              ),
              if (locked)
                const Icon(
                  Icons.lock_outline,
                  size: 18,
                  color: Color(0xFF2E7D32),
                )
              else
                Icon(
                  Icons.chevron_right,
                  color: enabled
                      ? const Color(0xFF6B6B6B)
                      : Colors.black.withValues(alpha: 0.2),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _branchDropdown(AsyncValue<List<Company>> companies, bool locked) {
    final l10n = AppLocalizations.of(context);
    if (companies.isLoading && !companies.hasValue) {
      return _statusField('Loading branches…', onTap: null);
    }
    if (companies.hasError && !companies.hasValue) {
      return _statusField(
        'Couldn\'t load branches — tap to retry',
        onTap: () => ref.invalidate(companiesProvider),
      );
    }
    final branches = (companies.valueOrNull ?? const <Company>[])
        .where((c) => c.name == _companyName)
        .toList();
    if (branches.isEmpty) {
      return _statusField(l10n?.noBranchesAvailable ?? 'No branches available',
          onTap: null);
    }
    // Company may be locked for client roles; branch stays selectable when
    // they have more than one linked branch.
    final branchLocked = _isEdit || (locked && branches.length <= 1);
    return _buildInlineDropdownField<int>(
      label: 'Branch',
      value: _companyId,
      items: [
        for (final c in branches)
          (c.id, c.branchName.isEmpty ? c.displayName : c.branchName),
      ],
      onChanged: branchLocked || _companyName == null
          ? null
          : (value) {
              setState(() {
                if (value != _companyId) {
                  _equipmentId = null;
                  _pickedEquipment = null;
                  _preselectedEquipment = false;
                }
                _companyId = value;
              });
              if (value != null) {
                ref.read(equipmentsProvider(value).future);
              }
            },
    );
  }

  /// A read-only field showing a locked/auto-selected value with lock icon.
  Widget _lockedField(String value) {
    return Material(
      color: const Color(0xFFF8FAF8),
      elevation: 0,
      shape: _fieldShape(32),
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Expanded(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF2E7D32),
                ),
              ),
            ),
            const Icon(
              Icons.lock_outline,
              size: 18,
              color: Color(0xFF2E7D32),
            ),
          ],
        ),
      ),
    );
  }

  Widget _equipmentField(
    AsyncValue<List<Equipment>>? equipments,
    Equipment? selected,
  ) {
    final e = selected ?? _pickedEquipment;
    if (_isEdit) {
      return _pickerField(
        key: const ValueKey('task-equipment-field'),
        label: '${AppLocalizations.of(context)?.equipment ?? 'Equipment'} *',
        value: e == null
            ? null
            : e.egSerialNumber.isEmpty
                ? e.name
                : '${e.name} (${e.egSerialNumber})',
        onTap: null,
        locked: true,
      );
    }
    if (_companyId == null) {
      return _pickerField(
        key: const ValueKey('task-equipment-field'),
        label: 'Equipment (select a company first)',
        value: null,
        onTap: null,
      );
    }
    // Equipment list is loaded by the picker itself — do not block this
    // field on equipmentsProvider.
    if (equipments != null &&
        equipments.hasError &&
        !equipments.hasValue &&
        selected == null) {
      return _statusField(
        'Couldn\'t load equipment — tap to retry',
        onTap: () => ref.invalidate(equipmentsProvider),
      );
    }
    return _pickerField(
      key: const ValueKey('task-equipment-field'),
      label: 'Equipment',
      value: e == null
          ? null
          : e.egSerialNumber.isEmpty
              ? e.name
              : '${e.name} (${e.egSerialNumber})',
      onTap: _pickEquipment,
    );
  }

  Widget _statusField(String text, {VoidCallback? onTap}) {
    return Material(
      color: Colors.white,
      elevation: kIsWeb ? 0 : 2,
      shadowColor: Colors.black.withValues(alpha: 0.08),
      shape: _fieldShape(32),
      child: InkWell(
        borderRadius: BorderRadius.circular(kIsWeb ? 12 : 32),
        onTap: onTap,
        child: Container(
          height: 48,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            text,
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 15,
              fontWeight: FontWeight.w500,
              color: Colors.black.withValues(alpha: 0.4),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
      child: Row(
        children: [
          IconButton(
            onPressed: () => context.pop(),
            icon: const Icon(
              Icons.arrow_back,
              color: Colors.black87,
              size: 24,
            ),
          ),
          Text(
            _isEdit
                ? (l10n?.editTaskTitle ?? 'Edit Task')
                : (l10n?.addTaskTitle ?? 'Add Task'),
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

  Widget _buildTaskInformationCard(
    AsyncValue<List<Company>> companies,
    bool lockCompany,
    AsyncValue<List<Equipment>>? equipments,
    Equipment? selectedEquipment,
    ActiveEquipmentTask? activeTask,
  ) {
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
          // Circular green icon badge (matches Figma).
          Container(
            width: 51,
            height: 51,
            decoration: const BoxDecoration(
              color: Color(0xFFDCEBDD),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.check_box_outlined,
              color: Color(0xFF278245),
              size: 26,
            ),
          ),

          const SizedBox(height: 14),

          // Title
          const Text(
            'Task Information',
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: Colors.black,
              letterSpacing: -0.54,
            ),
          ),

          const SizedBox(height: 6),

          // Subtitle
          Text(
            'Provide basic details of the Task',
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 15,
              fontWeight: FontWeight.w500,
              color: Colors.black.withValues(alpha: 0.4),
              letterSpacing: -0.45,
            ),
          ),

          const SizedBox(height: 22),

          WebForm.labeledField(
            AppLocalizations.of(context)?.company ?? 'Company',
            _companyField(companies, lockCompany),
          ),

          const SizedBox(height: 16),

          // Branch Dropdown
          WebForm.labeledField(
            AppLocalizations.of(context)?.branch ?? 'Branch',
            _branchDropdown(companies, lockCompany),
          ),

          const SizedBox(height: 16),

          WebForm.labeledField(
            AppLocalizations.of(context)?.equipment ?? 'Equipment',
            _equipmentField(equipments, selectedEquipment),
          ),

          const SizedBox(height: 16),

          WebForm.labeledField(
            AppLocalizations.of(context)?.location ?? 'Location',
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _locationController,
              builder: (context, value, _) => KeyedSubtree(
                key: const Key('taskLocationField'),
                child: _pickerField(
                  label: 'Location (e.g. Block B, 2nd floor)',
                  value: value.text.trim().isEmpty ? null : value.text.trim(),
                  onTap: _pickLocation,
                ),
              ),
            ),
          ),

          // Equipment Specifications (shown when equipment is selected)
          if (selectedEquipment != null) ...[
            const SizedBox(height: 16),
            _buildEquipmentSpecifications(selectedEquipment),
          ],
        ],
      ),
    );
  }

  Widget _buildInlineDropdownField<T>({
    required String label,
    required T? value,
    required List<(T, String)> items,
    required ValueChanged<T?>? onChanged,
    LayerLink? link,
  }) {
    if (!kIsWeb) {
      return Material(
        color: Colors.white,
        elevation: 2,
        shadowColor: Colors.black.withValues(alpha: 0.08),
        shape: _fieldShape(32),
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<T>(
              value: items.any((e) => e.$1 == value) ? value : null,
              hint: Text(
                label,
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: Colors.black.withValues(alpha: 0.4),
                ),
              ),
              isExpanded: true,
              borderRadius: BorderRadius.circular(16),
              icon: const Icon(
                Icons.arrow_drop_down,
                color: Color(0xFF6B6B6B),
              ),
              items: items.map((item) {
                return DropdownMenuItem<T>(
                  value: item.$1,
                  child: Text(
                    item.$2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: Colors.black,
                    ),
                  ),
                );
              }).toList(),
              onChanged: onChanged,
            ),
          ),
        ),
      );
    }

    // Web: anchor the popup to THIS field using a LayerLink so the
    // coordinate space is handled by the framework (no manual global math).
    final fieldLink = link ?? LayerLink();
    final key = GlobalKey();
    final selectedName =
        items.where((e) => e.$1 == value).map((e) => e.$2).firstOrNull;
    return CompositedTransformTarget(
      link: fieldLink,
      child: Material(
        key: key,
        color: Colors.white,
        elevation: 0,
        shape: _fieldShape(32),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          onTap: (onChanged == null || items.isEmpty)
              ? null
              : () {
                  final renderBox =
                      key.currentContext?.findRenderObject() as RenderBox?;
                  final fieldWidth = renderBox?.size.width ?? 200.0;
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
                          link: fieldLink,
                          showWhenUnlinked: false,
                          offset: const Offset(0, 52),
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
                                          onChanged(item.$1);
                                        },
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 12,
                                          ),
                                          child: Text(
                                            item.$2,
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
                    selectedName ?? label,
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

  Widget _buildEquipmentSpecifications(Equipment e) {
    String v(String? s) => (s == null || s.isEmpty) ? '-' : s;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF8F9FA),
        borderRadius: BorderRadius.circular(12),
        border:
            Border.all(color: const Color(0xFF106220).withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Equipment Specifications',
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: Color(0xFF106220),
            ),
          ),
          const SizedBox(height: 12),
          if (e.serviceType != null) ...[
            _buildSpecItem('Service Type', e.serviceType!.name),
            const SizedBox(height: 8),
          ],

          // Specs in two columns
          Row(
            children: [
              Expanded(child: _buildSpecItem('Make', v(e.make))),
              const SizedBox(width: 16),
              Expanded(child: _buildSpecItem('Model', v(e.model))),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _buildSpecItem('Location', v(e.location))),
              const SizedBox(width: 16),
              Expanded(child: _buildSpecItem('Floor', v(e.floor))),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _buildSpecItem('S.No', v(e.serialNumber))),
              const SizedBox(width: 16),
              Expanded(
                child: _buildSpecItem(
                  'Mfg.Year',
                  v(e.manufacturerDate?.year.toString()),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _buildSpecItem('Maintainance Frequency', v(e.tmFrequency?.label)),
          const SizedBox(height: 8),
          _buildSpecItem('EG Serial Number', v(e.egSerialNumber)),
          const SizedBox(height: 8),
          _buildSpecItem('Description', v(e.description ?? e.specifications)),
        ],
      ),
    );
  }

  Widget _buildSpecItem(String label, String value) {
    return Row(
      children: [
        Text(
          '$label : ',
          style: TextStyle(
            fontFamily: 'Montserrat',
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: Colors.grey.shade700,
          ),
        ),
        Flexible(
          child: Text(
            value,
            style: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Colors.black87,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _buildTextField({
    Key? key,
    required String label,
    required TextEditingController controller,
    String? hintText,
    int maxLines = 1,
    TextCapitalization textCapitalization = TextCapitalization.none,
    List<TextInputFormatter>? inputFormatters,
  }) {
    final radius = _isWebLayout ? 12.0 : (maxLines > 1 ? 24.0 : 32.0);
    return Material(
      color: Colors.white,
      elevation: _isWebLayout ? 0 : 2,
      shadowColor: Colors.black.withValues(alpha: 0.08),
      shape: _fieldShape(radius),
      child: TextField(
        key: key,
        controller: controller,
        maxLines: maxLines,
        textCapitalization: textCapitalization,
        inputFormatters: inputFormatters,
        cursorColor: const Color(0xFF106220),
        style: const TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 15,
          fontWeight: FontWeight.w500,
          color: Colors.black,
        ),
        decoration: InputDecoration(
          hintText: hintText ?? label,
          hintStyle: TextStyle(
            fontFamily: 'Montserrat',
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: Colors.black.withValues(alpha: 0.4),
          ),
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 14,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(radius),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(radius),
            borderSide: const BorderSide(color: Color(0xFF106220), width: 1.5),
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(radius),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }

  Widget _buildImageUploadSection() {
    final hasImages = _totalImagesCount > 0;
    final showInlinePreviews = hasImages;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Upload block (selected previews render neatly inside it).
        GestureDetector(
          onTap: _showImagePickerDialog,
          child: Container(
            width: double.infinity,
            height: (kIsWeb || showInlinePreviews) ? null : 169,
            constraints: (kIsWeb || showInlinePreviews)
                ? const BoxConstraints(minHeight: 169)
                : null,
            padding: (kIsWeb || showInlinePreviews)
                ? const EdgeInsets.symmetric(horizontal: 14, vertical: 14)
                : null,
            decoration: BoxDecoration(
              color: kIsWeb ? const Color(0xFFF3F8F4) : const Color(0xFFEBEDFF),
              borderRadius: BorderRadius.circular(16),
              border: kIsWeb
                  ? Border.all(color: const Color(0xFFB9D5BF), width: 1.2)
                  : null,
              boxShadow: kIsWeb
                  ? null
                  : [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.08),
                        blurRadius: 16,
                        offset: const Offset(0, 4),
                      ),
                    ],
            ),
            child: showInlinePreviews
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Wrap(
                        spacing: kIsWeb ? 14 : 12,
                        runSpacing: kIsWeb ? 14 : 12,
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (int index = 0;
                              index < _existingImages.length;
                              index++)
                            RemovableImageThumb(
                              networkUrl: mediaUrl(_existingImages[index]),
                              size: 84,
                              borderColor: kIsWeb
                                  ? const Color(0xFFB9D5BF)
                                  : const Color(0xFFD0D5EE),
                              removeButtonKey: ValueKey(
                                'task-existing-image-remove-cross-$index',
                              ),
                              onTap: () => _openExistingImagePreview(index),
                              onRemove: () => _removeExistingImage(index),
                            ),
                          for (int index = 0;
                              index < _selectedImages.length;
                              index++)
                            RemovableImageThumb(
                              file: _selectedImages[index],
                              size: 84,
                              borderColor: kIsWeb
                                  ? const Color(0xFFB9D5BF)
                                  : const Color(0xFFD0D5EE),
                              removeButtonKey: ValueKey(
                                'task-image-remove-cross-$index',
                              ),
                              onTap: () => _openTaskImagePreview(index),
                              onRemove: () => _removeImage(index),
                            ),
                          if (_totalImagesCount < maxTaskImages)
                            Container(
                              width: kIsWeb ? 96 : 92,
                              height: kIsWeb ? 96 : 92,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(
                                  alpha: kIsWeb ? 0.7 : 0.78,
                                ),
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
                                  Text(
                                    'Add image',
                                    style: TextStyle(
                                      fontFamily: 'Montserrat',
                                      fontSize: kIsWeb ? 11.5 : 11,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF106220),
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
                          fontWeight:
                              kIsWeb ? FontWeight.w400 : FontWeight.w500,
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
                        'Jpg,Png upto 5MB (Max 3 images)',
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
      ],
    );
  }

  Widget _buildBottomButtons(
    TaskItem? editing,
    List<IssueType> issueTypes,
    ActiveEquipmentTask? activeTask,
  ) {
    return Container(
      width: double.infinity,
      padding: kIsWeb
          ? const EdgeInsets.fromLTRB(24, 14, 24, 14)
          : const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: kIsWeb ? Border(top: BorderSide(color: _webLine)) : null,
      ),
      child: SafeArea(
        top: false,
        child: _webAlignActions(
          Row(
            children: [
              if (kIsWeb)
                SizedBox(
                  width: 112,
                  child: GestureDetector(
                    onTap: _resetForm,
                    child: Container(
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3F8F4),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFD4E3D6)),
                      ),
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.refresh_rounded, size: 18),
                          SizedBox(width: 7),
                          Text(
                            'Reset',
                            style: TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF0E501B),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                Expanded(
                  child: GestureDetector(
                    onTap: _resetForm,
                    child: Container(
                      height: 46,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(32),
                        border: Border.all(
                          color: const Color(0x80155622),
                          width: 1,
                        ),
                      ),
                      child: const Text(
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
              const SizedBox(width: 16),
              if (kIsWeb)
                SizedBox(
                  width: 148,
                  child: GestureDetector(
                    onTap: () => _saveTask(editing, issueTypes, activeTask),
                    child: Container(
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF138A2A), Color(0xFF106220)],
                        ),
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: [
                          BoxShadow(
                            color:
                                const Color(0xFF106220).withValues(alpha: 0.18),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.check_rounded,
                            size: 18,
                            color: Colors.white,
                          ),
                          SizedBox(width: 7),
                          Text(
                            'Save',
                            style: TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                Expanded(
                  child: GestureDetector(
                    onTap: () => _saveTask(editing, issueTypes, activeTask),
                    child: Container(
                      height: 46,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF138A2A), Color(0xFF106220)],
                        ),
                        borderRadius: BorderRadius.circular(32),
                      ),
                      child: Text(
                        _isEdit ? 'Save' : 'Create',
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
          ),
        ),
      ),
    );
  }

  /// On web the action buttons stay together on the right of the full bar.
  Widget _webAlignActions(Widget row) => kIsWeb
      ? SizedBox(
          width: double.infinity,
          child: Align(
            alignment: Alignment.centerRight,
            child: SizedBox(width: 276, child: row),
          ),
        )
      : row;
}
