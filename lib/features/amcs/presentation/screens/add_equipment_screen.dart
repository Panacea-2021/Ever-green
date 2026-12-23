import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/auth/permissions.dart';
import '../../../../core/data/evergreen_repository.dart';
import '../../../../core/models/backend_models.dart';
import '../../../../core/router/routes.dart';
import '../../../../shared/providers/auth_state_provider.dart';
import '../../../../shared/widgets/uploaded_image_preview.dart';
import '../../../../web/widgets/web_header_actions.dart';
import '../../../../web/widgets/web_success_toast.dart';
import '../../../pickers/presentation/screens/company_picker_screen.dart';
import '../../data/equipment_provider.dart';
import '../../../../web/widgets/web_form_kit.dart';
import '../../domain/models/amc_contract.dart';
import '../../domain/models/equipment_item.dart';

class AddEquipmentScreen extends ConsumerStatefulWidget {
  final String companyId;
  final String? companyName;

  /// When provided, the screen runs in "edit" mode: title "Update Equipment",
  /// fields pre-filled from this data, and Save calls `updateEquipment`.
  /// Keys: id (required for edit), companyId, name, make, model,
  /// serialNumber, location, year, frequency ([TmFrequency.key]),
  /// description, imageUrl, status ([EquipmentCondition.key]), type,
  /// installedAt (ISO), serviceTypeId, serviceTypeName. Pops `true` after
  /// saving.
  final Map<String, dynamic>? editEquipment;

  /// Optional test hook overriding camera/gallery selection.
  final Future<XFile?> Function(ImageSource source)? imagePickerOverride;

  /// Test-only override to exercise the Web layout on VM.
  final bool? isWebOverride;

  const AddEquipmentScreen({
    super.key,
    required this.companyId,
    this.companyName,
    this.editEquipment,
    @visibleForTesting this.imagePickerOverride,
    @visibleForTesting this.isWebOverride,
  });

  bool get isEdit => editEquipment != null;

  @override
  ConsumerState<AddEquipmentScreen> createState() => _AddEquipmentScreenState();
}

class _AddEquipmentScreenState extends ConsumerState<AddEquipmentScreen>
    with WebHeaderActionsMixin {
  final _equipmentNameController = TextEditingController();
  final _makeController = TextEditingController();
  final _modelController = TextEditingController();
  final _serialNumberController = TextEditingController();
  final _locationController = TextEditingController();
  final _floorController = TextEditingController();
  final _descriptionController = TextEditingController();

  String? _selectedYear;
  String? _selectedFrequency;

  final FocusNode _yearFocus = FocusNode();
  final FocusNode _frequencyFocus = FocusNode();
  final GlobalKey _pmFreqKey = GlobalKey();
  final LayerLink _pmFreqLink = LayerLink();
  OverlayEntry? _pmFrequencyEntry;
  int? _serviceTypeId;
  String? _serviceTypeName;
  int? _companyId;
  String? _imageUrl;
  bool _uploadingImage = false;
  bool _saving = false;
  bool _pickingCompany = false;
  final Map<String, String> _webErrors = {};

  /// Edit data comes from the navigation `extra`; the URL also carries the
  /// equipment id so a browser refresh can rebuild the same edit page from
  /// the existing `getEquipmentInfo` API.
  Map<String, dynamic>? _editData;
  String? _routeEquipmentId;
  bool _routeEditChecked = false;
  bool _restoringEdit = false;

  bool get _isEdit => _editData != null;
  bool get _isWeb => widget.isWebOverride ?? kIsWeb;

  static const Color _green = Color(0xFF106220);
  static const Color _resetBorder = Color(0x80155622); // rgba(21,86,34,0.5)

  /// PM frequency labels shown in the form and their backend values.
  static const Map<String, TmFrequency> _frequencyValues = {
    'Daily': TmFrequency.daily,
    'Weekly': TmFrequency.weekly,
    'Bi-Weekly': TmFrequency.biweekly,
    'Monthly': TmFrequency.monthly,
    'Bi-Monthly': TmFrequency.biMonthly,
    '3 Months': TmFrequency.quarterly,
    '6 Months': TmFrequency.semiAnnual,
    'Yearly': TmFrequency.annual,
  };

  static const int _firstManufacturerYear = 1970;

  List<String> get _frequencies {
    final labels = _frequencyValues.keys.toList();
    if (_selectedFrequency != null && !labels.contains(_selectedFrequency)) {
      labels.add(_selectedFrequency!);
    }
    return labels;
  }

  bool get _needsCompany =>
      !_isEdit && int.tryParse(widget.companyId) == null;

  @override
  void initState() {
    super.initState();
    _editData = widget.editEquipment;
    _companyId = int.tryParse(widget.companyId);
    if (_editData != null) _applyEditData(_editData!);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_routeEditChecked) return;
    _routeEditChecked = true;
    if (!kIsWeb) return;
    final raw = GoRouterState.of(context).uri.queryParameters['equipmentId'];
    final trimmed = raw?.trim();
    _routeEquipmentId =
        (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    if (_editData == null) {
      final id = int.tryParse(_routeEquipmentId ?? '');
      if (id != null) _restoreEdit(id);
    }
  }

  /// Rebuilds the edit form after a page refresh, when GoRouter's in-memory
  /// `extra` is gone but the URL still carries `?equipmentId=`.
  Future<void> _restoreEdit(int id) async {
    setState(() => _restoringEdit = true);
    try {
      final info = await ref.read(equipmentApiProvider).getInfo('$id');
      final e = info.equipment;
      final data = <String, dynamic>{
        'id': e.id,
        'companyId': (e.companyId ?? _companyId)?.toString(),
        'name': e.name,
        'make': e.make,
        'model': e.model,
        'serialNumber': e.serialNumber,
        'location': e.location,
        'floor': e.floor,
        'year': e.manufacturerDate?.year.toString(),
        'frequency': e.tmFrequency?.key,
        'description': e.description,
        'imageUrl': e.imageUrl,
        'status': e.status.key,
        'type': e.type,
        'installedAt': e.installedAt?.toIso8601String(),
        'serviceTypeId': e.serviceType?.id,
        'serviceTypeName': e.serviceType?.name,
      };
      if (!mounted) return;
      setState(() {
        _editData = data;
        _applyEditData(data);
        _restoringEdit = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _restoringEdit = false);
      _snack('Could not load equipment: $e', error: true);
    }
  }

  String _frequencyLabel(TmFrequency f) {
    for (final e in _frequencyValues.entries) {
      if (e.value == f) return e.key;
    }
    return f.label;
  }

  TmFrequency? _frequencyFor(String? label) {
    if (label == null) return null;
    final known = _frequencyValues[label];
    if (known != null) return known;
    for (final f in TmFrequency.values) {
      if (f.label == label) return f;
    }
    return null;
  }

  void _applyEditData(Map<String, dynamic> d) {
    String s(String k) => d[k]?.toString().trim() ?? '';
    _equipmentNameController.text = s('name');
    _makeController.text = s('make');
    _modelController.text = s('model');
    _serialNumberController.text = s('serialNumber');
    _locationController.text = s('location');
    _floorController.text = s('floor');
    _descriptionController.text = s('description');
    final year = s('year');
    _selectedYear = year.isEmpty ? null : year;
    final freq = TmFrequency.fromKey(s('frequency'));
    _selectedFrequency = freq == null ? null : _frequencyLabel(freq);
    _companyId = int.tryParse(s('companyId')) ?? int.tryParse(widget.companyId);
    final image = s('imageUrl');
    _imageUrl = image.isEmpty ? null : image;
    _serviceTypeId = int.tryParse(s('serviceTypeId'));
    final serviceType = s('serviceTypeName');
    _serviceTypeName = serviceType.isEmpty ? null : serviceType;
  }

  @override
  void dispose() {
    _equipmentNameController.dispose();
    _makeController.dispose();
    _modelController.dispose();
    _serialNumberController.dispose();
    _locationController.dispose();
    _floorController.dispose();
    _descriptionController.dispose();
    _closePmFrequencyMenu();
    _yearFocus.dispose();
    _frequencyFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Register header actions for web
    if (_isWeb) {
      // While a refreshed edit page reloads its record, keep the edit heading
      // and hide the create-only actions so the page never flashes "Add".
      final editing = _isEdit || _restoringEdit;
      final showBulkUpload = !editing &&
          Permissions.canBulkUpload(ref.watch(currentUserRoleProvider));
      setHeaderActions([
        WebHeaderAction(
          label: 'Reset',
          icon: Icons.refresh_rounded,
          onPressed: _resetForm,
          isPrimary: false,
        ),
        if (showBulkUpload)
          WebHeaderAction(
            label: 'Bulk Upload',
            icon: Icons.cloud_upload_outlined,
            onPressed: () => context.push(Routes.uploadEquipments),
            isPrimary: false,
          ),
        if (_isEdit)
          WebHeaderAction(
            label: 'Update',
            icon: Icons.check_rounded,
            onPressed: () {
              if (!_saving) _saveEquipment();
            },
            isPrimary: true,
          ),
      ]);
      // The edit route shares its URL with the create form, so the screen
      // supplies the edit-specific heading to the module frame.
      setPageTitle(editing ? 'Update Equipment' : null);
    }

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        backgroundColor: _isWeb ? const Color(0xFFF7F9F7) : Colors.white,
        resizeToAvoidBottomInset: true,
        body: Stack(
          children: [
            Positioned.fill(
              child: _isWeb
                  ? Opacity(
                      opacity: 0.25,
                      child: Image.asset(
                        'assets/images/home_bg.webp',
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    )
                  : Image.asset(
                      'assets/images/home_bg.webp',
                      fit: BoxFit.cover,
                      color: Colors.white.withValues(alpha: 0.78),
                      colorBlendMode: BlendMode.srcOver,
                      errorBuilder: (_, __, ___) =>
                          Container(color: Colors.white),
                    ),
            ),
            SafeArea(
              bottom: false,
              child: Column(
                children: [
                  if (!_isWeb) _buildHeader(context),
                  Expanded(
                    child: _restoringEdit
                        ? const Center(child: CircularProgressIndicator())
                        : _isWeb
                            ? SingleChildScrollView(
                                padding:
                                    const EdgeInsets.fromLTRB(24, 24, 24, 32),
                                child: _webFormCard(),
                              )
                            : SingleChildScrollView(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 4, 16, 20),
                                child: _buildFormCard(),
                              ),
                  ),
                  if (!_isWeb) _buildBottomButtons(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Header
  // ---------------------------------------------------------------------------
  Widget _buildHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 16, 12),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => context.pop(),
            child: const Icon(Icons.arrow_back, color: Colors.black, size: 24),
          ),
          const SizedBox(width: 14),
          Flexible(
            child: Text(
              _isEdit ? 'Update Equipment' : 'Add Equipment',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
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

  // ---------------------------------------------------------------------------
  // Form card
  // ---------------------------------------------------------------------------
  Widget _buildFormCard() {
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
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
      child: Column(
        children: [
          // Icon
          Container(
            width: 51,
            height: 51,
            decoration: const BoxDecoration(
              color: Color(0xFFDCEBDD),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.apartment, color: _green, size: 26),
          ),
          const SizedBox(height: 14),
          const Text(
            'Equipment Information',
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
            'Provide basic details of the Equipment',
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 15,
              fontWeight: FontWeight.w500,
              color: Colors.black.withValues(alpha: 0.4),
              letterSpacing: -0.45,
            ),
          ),
          const SizedBox(height: 22),

          if (_needsCompany) ...[
            WebForm.labeledField('Company *', _buildCompanyPicker()),
            const SizedBox(height: 16),
          ],

          // Fields (every field carries a persistent label above the box so
          // the field name stays visible after typing or selecting a value).
          WebForm.labeledField(
            'Equipment Name *',
            _pillField(_equipmentNameController, 'Enter equipment name'),
          ),
          const SizedBox(height: 16),
          WebForm.labeledField(
            'Make',
            _pillField(_makeController, 'Enter make'),
          ),
          const SizedBox(height: 16),
          WebForm.labeledField(
            'Model Number',
            _pillField(_modelController, 'Enter model number'),
          ),
          const SizedBox(height: 16),
          WebForm.labeledField(
            'Serial Number',
            _pillField(_serialNumberController, 'Enter serial number'),
          ),
          const SizedBox(height: 19),

          // Upload box
          _buildUploadBox(),
          const SizedBox(height: 19),

          // Location
          WebForm.labeledField(
            'Location',
            _pillField(_locationController, 'Enter location'),
          ),
          const SizedBox(height: 16),
          // Floor (optional)
          WebForm.labeledField(
            'Floor',
            _pillField(_floorController, 'Enter floor'),
          ),
          const SizedBox(height: 16),

          WebForm.labeledField(
            'Manufacturer Year',
            _keyboardClearable(
              focusNode: _yearFocus,
              onClear: () => setState(() => _selectedYear = null),
              child: _dropdownField(
                'Select manufacturer year',
                _selectedYear,
                const [],
                (_) {},
                onTapOverride: _pickYear,
              ),
            ),
          ),
          const SizedBox(height: 16),

          // PM Frequency dropdown
          WebForm.labeledField(
            'PM Frequency',
            _keyboardClearable(
              focusNode: _frequencyFocus,
              onClear: () => setState(() => _selectedFrequency = null),
              child: _dropdownField(
                'Select PM frequency',
                _selectedFrequency,
                _frequencies,
                (v) => setState(() => _selectedFrequency = v),
              ),
            ),
          ),
          const SizedBox(height: 16),
          // Description
          WebForm.labeledField('Description', _buildDescriptionField()),
        ],
      ),
    );
  }

  bool _validateWebEquipment() {
    final errors = <String, String>{};
    // Only Company, Equipment Name and Serial Number are mandatory. Every
    // other field (make, model, location, floor, year, PM frequency,
    // description, image) is optional on the website.
    if (_needsCompany && _companyId == null) {
      errors['company'] = 'Please select Company';
    }
    if (_equipmentNameController.text.trim().isEmpty) {
      errors['name'] = 'Please fill Equipment Name';
    }
    if (_serialNumberController.text.trim().isEmpty) {
      errors['serial'] = 'Please enter Serial Number';
    }
    setState(() {
      _webErrors
        ..clear()
        ..addAll(errors);
    });
    return errors.isEmpty;
  }

  Widget _withWebError(String key, Widget child) {
    final err = _webErrors[key];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: err != null
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: const Color(0xFFD32F2F),
                    width: 1.2,
                  ),
                )
              : const BoxDecoration(),
          child: child,
        ),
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

  static const _webLine = Color(0xFFE2E8E3);

  void _resetForm() {
    setState(() {
      _webErrors.clear();
      if (_isEdit) {
        final edit = widget.editEquipment;
        if (edit != null) {
          _applyEditData(edit);
        }
        return;
      }
      if (_needsCompany) _companyId = null;
      _equipmentNameController.clear();
      _makeController.clear();
      _modelController.clear();
      _serialNumberController.clear();
      _locationController.clear();
      _floorController.clear();
      _descriptionController.clear();
      _selectedYear = null;
      _selectedFrequency = null;
      _imageUrl = null;
    });
  }

  /// Web layout: matches Create Task's two-card split with left-icon labelled
  /// fields and primary CTA aligned right.
  Widget _webFormCard() {
    return WebForm.split(
      _webSection(
        header: true,
        children: [
          if (_needsCompany) ...[
            _webLabelled(
              'Company *',
              _withWebError('company', _buildCompanyPicker()),
              Icons.apartment_rounded,
            ),
            const SizedBox(height: 18),
          ],
          _webLabelled(
            'Equipment Name *',
            _withWebError(
              'name',
              _pillField(_equipmentNameController, 'Enter equipment name'),
            ),
            Icons.precision_manufacturing_outlined,
          ),
          const SizedBox(height: 18),
          _webLabelled(
            'Make',
            _withWebError(
              'make',
              _pillField(_makeController, 'Enter make'),
            ),
            Icons.factory_outlined,
          ),
          const SizedBox(height: 18),
          _webLabelled(
            'Model Number',
            _withWebError(
              'model',
              _pillField(_modelController, 'Enter model number'),
            ),
            Icons.qr_code_2_outlined,
          ),
          const SizedBox(height: 18),
          _webLabelled(
            'Serial Number *',
            _withWebError(
              'serial',
              _pillField(_serialNumberController, 'Enter serial number'),
            ),
            Icons.pin_outlined,
          ),
        ],
      ),
      _webSection(
        children: [
          _webLabelled(
            'Location',
            _withWebError(
              'location',
              _pillField(_locationController, 'Enter location'),
            ),
            Icons.location_on_outlined,
          ),
          const SizedBox(height: 18),
          _webLabelled(
            'Floor',
            _withWebError(
              'floor',
              _pillField(_floorController, 'Enter floor'),
            ),
            Icons.layers_outlined,
          ),
          const SizedBox(height: 18),
          WebForm.row(
            _webLabelled(
              'Manufacturer Year',
              _withWebError(
                'year',
                _keyboardClearable(
                  focusNode: _yearFocus,
                  onClear: () => setState(() => _selectedYear = null),
                  child: _dropdownField(
                    'Select manufacturer year',
                    _selectedYear,
                    const [],
                    (_) {},
                    onTapOverride: _pickYear,
                  ),
                ),
              ),
              Icons.calendar_today_outlined,
            ),
            _webLabelled(
              'PM Frequency',
              _withWebError(
                'frequency',
                _keyboardClearable(
                  focusNode: _frequencyFocus,
                  onClear: () => setState(() => _selectedFrequency = null),
                  child: _dropdownField(
                    'Select PM frequency',
                    _selectedFrequency,
                    const [],
                    (_) {},
                    onTapOverride: _pickPmFrequency,
                  ),
                ),
              ),
              Icons.event_repeat_outlined,
            ),
          ),
          const SizedBox(height: 18),
          _webLabelled(
            'Description',
            _withWebError('description', _buildDescriptionField()),
            Icons.notes_rounded,
          ),
          const SizedBox(height: 20),
          WebForm.labeledField(
            'Attach Image',
            _withWebError('image', _buildUploadBox()),
          ),
          if (!_isEdit) ...[
            const SizedBox(height: 24),
            Align(
              alignment: Alignment.centerRight,
              child: _buildWebAddButton(),
            ),
          ],
        ],
      ),
      leftFlex: 2,
      rightFlex: 3,
    );
  }

  Widget _webSection({bool header = false, required List<Widget> children}) {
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
                    Icons.precision_manufacturing_outlined,
                    color: Color(0xFF278245),
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Equipment Information',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF14201A),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Provide basic details of the Equipment',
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
    final hasStar = label.endsWith(' *');
    final base = hasStar ? label.substring(0, label.length - 2) : label;
    const baseStyle = TextStyle(
      fontFamily: 'Montserrat',
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: Color(0xFF3F4D44),
    );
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
                  hasStar
                      ? Text.rich(
                          TextSpan(
                            style: baseStyle,
                            children: [
                              TextSpan(text: base),
                              const TextSpan(
                                text: ' *',
                                style: TextStyle(color: Color(0xFFD32F2F)),
                              ),
                            ],
                          ),
                        )
                      : Text(label, style: baseStyle),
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

  Widget _buildWebAddButton() {
    return SizedBox(
      height: 48,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFF106220),
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF106220).withValues(alpha: 0.32),
              blurRadius: 12,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: _saving ? null : _saveEquipment,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.add, color: Colors.white, size: 20),
                  SizedBox(width: 8),
                  Text(
                    'Add',
                    style: TextStyle(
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
    );
  }

  Widget _buildCompanyPicker() {
    final async = ref.watch(companiesProvider);
    final companies = async.valueOrNull ?? const <Company>[];
    Company? selected;
    for (final c in companies) {
      if (c.id == _companyId) selected = c;
    }
    final hasError = !async.hasValue && async.hasError;
    return _dropdownField(
      hasError
          ? _isWeb
              ? 'Select company'
              : 'Company (tap to retry)'
          : _isWeb && _pickingCompany
              ? 'Loading companies...'
              : 'Select company',
      selected?.displayName,
      const [],
      (_) {},
      onTapOverride: _isWeb
          ? _pickCompany
          : hasError
              ? _retryCompanies
              : _pickCompany,
    );
  }

  void _retryCompanies() => ref.invalidate(companiesProvider);

  Future<void> _pickCompany() async {
    if (_pickingCompany) return;
    setState(() => _pickingCompany = true);
    try {
      if (kIsWeb) {
        ref.invalidate(companiesProvider);
      }
      if (!mounted) return;
      final picked = await CompanyPickerScreen.open(
        context,
        selectedId: _companyId,
        disableInactive: !_isEdit,
      );
      if (picked != null && mounted) setState(() => _companyId = picked.id);
    } catch (error) {
      if (mounted) _snack('Could not load companies: $error', error: true);
    } finally {
      if (mounted) setState(() => _pickingCompany = false);
    }
  }

  // Pill-shaped text field with soft shadow, no border
  Widget _pillField(TextEditingController controller, String hint) {
    return Material(
      color: Colors.white,
      elevation: kIsWeb ? 0 : 2,
      shadowColor: Colors.black.withValues(alpha: 0.08),
      shape: WebForm.fieldShape(32),
      child: TextField(
        controller: controller,
        cursorColor: _green,
        textAlignVertical: TextAlignVertical.center,
        style: const TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 16,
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
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(WebForm.radius(32)),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(WebForm.radius(32)),
            borderSide: const BorderSide(color: _green, width: 1.5),
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(WebForm.radius(32)),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }

  Widget _dropdownField(
    String hint,
    String? value,
    List<String> items,
    Function(String?) onChanged, {
    VoidCallback? onTapOverride,
  }) {
    return GestureDetector(
      onTap: onTapOverride ??
          () => _showDropdownSheet(hint, items, value, onChanged),
      child: Material(
        color: Colors.white,
        elevation: kIsWeb ? 0 : 2,
        shadowColor: Colors.black.withValues(alpha: 0.08),
        shape: WebForm.fieldShape(32),
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          alignment: Alignment.centerLeft,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  value ?? hint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: value != null
                        ? Colors.black
                        : Colors.black.withValues(alpha: 0.4),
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

  /// Wraps a dropdown field so Backspace/Delete clear the selection on web.
  Widget _keyboardClearable({
    required FocusNode focusNode,
    required Widget child,
    required VoidCallback onClear,
  }) {
    if (!kIsWeb) return child;
    return Focus(
      focusNode: focusNode,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.backspace ||
                event.logicalKey == LogicalKeyboardKey.delete)) {
          onClear();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: child,
    );
  }

  Widget _webPmFrequencyField() {
    return CompositedTransformTarget(
      link: _pmFreqLink,
      child: Material(
        key: _pmFreqKey,
        color: Colors.white,
        elevation: 0,
        shape: WebForm.fieldShape(32),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          onTap: _frequencies.isEmpty ? null : _openWebPmFrequencyMenu,
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _selectedFrequency ?? 'PM Frequency',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: _selectedFrequency == null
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

  Future<void> _openWebPmFrequencyMenu() async {
    if (_pmFrequencyEntry != null) {
      _closePmFrequencyMenu();
      return;
    }

    final fieldContext = _pmFreqKey.currentContext;
    if (fieldContext == null) return;
    final overlay = Overlay.of(context, rootOverlay: true);
    final overlayObject = overlay.context.findRenderObject();
    final fieldObject = fieldContext.findRenderObject();
    if (overlayObject is! RenderBox ||
        fieldObject is! RenderBox ||
        !overlayObject.hasSize ||
        !fieldObject.hasSize) {
      return;
    }

    final updatedField = fieldContext.findRenderObject();
    final updatedOverlay = overlay.context.findRenderObject();
    if (updatedOverlay is! RenderBox ||
        updatedField is! RenderBox ||
        !updatedOverlay.hasSize ||
        !updatedField.hasSize) {
      return;
    }

    // If there is not enough room below, try to bring the field into view.
    await Scrollable.ensureVisible(
      fieldContext,
      alignment: 0.2,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
    );
    if (!mounted || !fieldContext.mounted || !overlay.mounted) return;

    final fieldTop = updatedField.localToGlobal(Offset.zero).dy -
        updatedOverlay.localToGlobal(Offset.zero).dy;

    // Compact height for all 5 options (~38px each + 8px padding = ~198px).
    const double itemHeight = 38.0;
    final double fullMenuHeight = _frequencies.length * itemHeight + 8.0;

    final availableBelow = updatedOverlay.size.height -
        fieldTop -
        updatedField.size.height -
        12;
    final availableAbove = fieldTop - 12;
    final bool openUpwards =
        availableBelow < fullMenuHeight && availableAbove > availableBelow;
    final double maxHeight =
        (openUpwards ? availableAbove : availableBelow)
            .clamp(120.0, fullMenuHeight)
            .toDouble();

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: _closePmFrequencyMenu,
              behavior: HitTestBehavior.translucent,
              child: const SizedBox.expand(),
            ),
          ),
          CompositedTransformFollower(
            link: _pmFreqLink,
            showWhenUnlinked: false,
            targetAnchor:
                openUpwards ? Alignment.topLeft : Alignment.bottomLeft,
            followerAnchor:
                openUpwards ? Alignment.bottomLeft : Alignment.topLeft,
            offset: Offset(0, openUpwards ? -4 : 4),
            child: Material(
              color: Colors.white,
              elevation: 4,
              shadowColor: Colors.black.withValues(alpha: 0.12),
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: Color(0xFFE5E7EB)),
              ),
              child: SizedBox(
                width: updatedField.size.width,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxHeight),
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    children: [
                      for (final frequency in _frequencies)
                        InkWell(
                          hoverColor: const Color(0xFFF3F4F6),
                          onTap: () {
                            _closePmFrequencyMenu();
                            setState(() => _selectedFrequency = frequency);
                          },
                          child: Container(
                            height: itemHeight,
                            alignment: Alignment.centerLeft,
                            color: _selectedFrequency == frequency
                                ? const Color(0xFFF3F4F6)
                                : null,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                            ),
                            child: Text(
                              frequency,
                              style: const TextStyle(
                                fontFamily: 'Montserrat',
                                fontSize: 14,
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
    _pmFrequencyEntry = entry;
    overlay.insert(entry);
  }

  void _closePmFrequencyMenu() {
    final entry = _pmFrequencyEntry;
    _pmFrequencyEntry = null;
    if (entry == null) return;
    if (entry.mounted) entry.remove();
    entry.dispose();
  }
  Widget _buildDescriptionField() {
    return Material(
      color: Colors.white,
      elevation: kIsWeb ? 0 : 2,
      shadowColor: Colors.black.withValues(alpha: 0.08),
      shape: WebForm.fieldShape(24),
      child: TextField(
        controller: _descriptionController,
        cursorColor: _green,
        maxLines: kIsWeb ? 4 : 6,
        style: const TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 15,
          fontWeight: FontWeight.w500,
          color: Colors.black,
        ),
        decoration: InputDecoration(
          filled: true,
          fillColor: Colors.white,
          hintText: 'Enter description',
          hintStyle: TextStyle(
            fontFamily: 'Montserrat',
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: Colors.black.withValues(alpha: 0.4),
          ),
          contentPadding: const EdgeInsets.all(16),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(WebForm.radius(24)),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(WebForm.radius(24)),
            borderSide: const BorderSide(color: _green, width: 1.5),
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(WebForm.radius(24)),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Upload box (light lavender)
  // ---------------------------------------------------------------------------
  Widget _buildUploadBox() {
    final image = mediaUrl(_imageUrl);
    final hasImage = image.isNotEmpty;
    return GestureDetector(
      onTap: _uploadingImage ? null : _showImagePickerDialog,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: kIsWeb ? 28 : 20),
        decoration: kIsWeb
            ? WebForm.uploadDecoration()
            : BoxDecoration(
                color: const Color(0xFFEBEDFF),
                borderRadius: BorderRadius.circular(16),
              ),
        child: Column(
          children: [
            _equipmentImagePreview(image, hasImage),
            const SizedBox(height: 14),
            Text(
              hasImage
                  ? 'Tap to change the equipment image'
                  : _isEdit
                      ? 'Please upload your image here'
                      // The image is optional on the website, so avoid the
                      // "(required)" wording there while keeping mobile as-is.
                      : kIsWeb
                          ? 'Equipment image'
                          : 'Equipment image (required)',
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Colors.black,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Jpg,Png upto 5MB',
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
    );
  }

  Widget _uploadIcon() {
    return Icon(
      Icons.cloud_upload_outlined,
      color: Colors.black.withValues(alpha: 0.55),
      size: 24,
    );
  }

  /// Image already chosen. On the phone a cross clears it so another photo
  /// can be added. The website keeps the plain preview.
  Widget _equipmentImagePreview(String image, bool hasImage) {
    final preview = Container(
      width: hasImage ? 140 : 48,
      height: hasImage ? 140 : 48,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.06),
        shape: hasImage ? BoxShape.rectangle : BoxShape.circle,
        borderRadius: hasImage ? BorderRadius.circular(12) : null,
      ),
      child: _uploadingImage
          ? const Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: _green,
                ),
              ),
            )
          : hasImage
              ? Image.network(
                  image,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => _uploadIcon(),
                )
              : _uploadIcon(),
    );
    if (kIsWeb || !hasImage || _uploadingImage) return preview;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        preview,
        Positioned(
          top: -6,
          right: -6,
          child: GestureDetector(
            onTap: () => setState(() => _imageUrl = null),
            child: Container(
              width: 22,
              height: 22,
              decoration: const BoxDecoration(
                color: Color(0xFFD32F2F),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.close, size: 14, color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Bottom buttons
  // ---------------------------------------------------------------------------
  Widget _buildBottomButtons({bool webTop = false}) {
    final showBulkUpload = !_isEdit &&
        Permissions.canBulkUpload(ref.watch(currentUserRoleProvider));
    final bulkUploadButton = GestureDetector(
      onTap: () {
        if (GoRouter.maybeOf(context) != null) {
          context.push(Routes.uploadEquipments);
        }
      },
      child: Container(
        height: kIsWeb ? 40 : 46,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: kIsWeb ? const Color(0xFFF4F8F4) : Colors.white,
          borderRadius: BorderRadius.circular(kIsWeb ? 12 : 32),
          border: Border.all(
            color: kIsWeb ? const Color(0xFFD5E3D7) : _resetBorder,
            width: 1,
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: const FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.cloud_upload_outlined,
                color: Color(0xFF0E501B),
                size: kIsWeb ? 16 : 18,
              ),
              SizedBox(width: kIsWeb ? 6 : 8),
              Text(
                'Bulk Upload',
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: kIsWeb ? 13 : 16,
                  fontWeight: kIsWeb ? FontWeight.w600 : FontWeight.w500,
                  color: Color(0xFF0E501B),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final saveButton = GestureDetector(
      onTap: _saving ? null : _saveEquipment,
      child: Container(
        height: kIsWeb ? 40 : 46,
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
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: Center(
          child: _saving
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : kIsWeb
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.check_rounded,
                          size: 16,
                          color: Colors.white,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _isEdit ? 'Save' : 'Add',
                          style: const TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    )
                  : Text(
                      _isEdit ? 'Save' : 'Add',
                      style: const TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                        color: Colors.white,
                      ),
                    ),
        ),
      ),
    );
    final buttons = Row(
      children: [
        if (showBulkUpload) ...[
          Expanded(child: bulkUploadButton),
          const SizedBox(width: kIsWeb ? 10 : 16),
        ],
        Expanded(child: saveButton),
      ],
    );

    return Container(
      decoration: kIsWeb
          ? webTop
              ? const BoxDecoration(
                  color: Colors.white,
                  border: Border(bottom: BorderSide(color: WebForm.line)),
                )
              : WebForm.barDecoration
          : const BoxDecoration(color: Colors.white),
      padding: kIsWeb
          ? WebForm.barPadding
          : const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: SafeArea(
        top: false,
        child: kIsWeb
            ? Align(
                alignment: Alignment.centerRight,
                child: SizedBox(
                  width: showBulkUpload ? 300 : 180,
                  child: buttons,
                ),
              )
            : buttons,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Dialogs / actions
  // ---------------------------------------------------------------------------
  void _showDropdownSheet(
    String title,
    List<String> items,
    String? selectedValue,
    Function(String?) onChanged,
  ) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        margin: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selectedValue != null)
                GestureDetector(
                  onTap: () {
                    onChanged(null);
                    Navigator.pop(context);
                  },
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    decoration: const BoxDecoration(
                      borderRadius:
                          BorderRadius.vertical(top: Radius.circular(16)),
                    ),
                    child: const Center(
                      child: Text(
                        'Clear selection',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFD32F2F),
                        ),
                      ),
                    ),
                  ),
                ),
              ...items.asMap().entries.map((entry) {
              final i = entry.key;
              final item = entry.value;
              final isSelected = item == selectedValue;
              return GestureDetector(
                onTap: () {
                  onChanged(item);
                  Navigator.pop(context);
                },
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? const Color(0xFFE8F5E9)
                        : Colors.transparent,
                    borderRadius: i == 0
                        ? const BorderRadius.vertical(top: Radius.circular(16))
                        : i == items.length - 1
                            ? const BorderRadius.vertical(
                                bottom: Radius.circular(16),
                              )
                            : null,
                  ),
                  child: Center(
                    child: Text(
                      item,
                      style: TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 16,
                        fontWeight:
                            isSelected ? FontWeight.w600 : FontWeight.w400,
                        color: Colors.black87,
                      ),
                    ),
                  ),
                ),
              );
            }),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickYear() async {
    final now = DateTime.now();
    final current = int.tryParse(_selectedYear ?? '');
    final firstYear = current != null && current < _firstManufacturerYear
        ? current
        : _firstManufacturerYear;
    final lastYear = current != null && current > now.year ? current : now.year;
    final picked = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(
          'Manufacturer Year',
          style:
              TextStyle(fontFamily: 'Montserrat', fontWeight: FontWeight.w600),
        ),
        contentPadding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
        content: SizedBox(
          width: 300,
          height: 320,
          child: Theme(
            data: Theme.of(context).copyWith(
              colorScheme: Theme.of(context).colorScheme.copyWith(
                    primary: _green,
                    onPrimary: Colors.white,
                  ),
            ),
            child: YearPicker(
              firstDate: DateTime(firstYear),
              lastDate: DateTime(lastYear),
              selectedDate: DateTime(current ?? now.year),
              onChanged: (date) => Navigator.pop(context, date.year),
            ),
          ),
        ),
        actions: [
          if (_selectedYear != null)
            TextButton(
              onPressed: () => Navigator.pop(context, -1),
              child: const Text('Clear',
                  style: TextStyle(color: Color(0xFFD32F2F)),),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (picked == -1) {
      if (mounted) setState(() => _selectedYear = null);
    } else if (picked != null && mounted) {
      setState(() => _selectedYear = '$picked');
    }
  }

  Future<void> _pickPmFrequency() async {
    const clearSentinel = '__clear__';
    final picked = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(
          'PM Frequency',
          style: TextStyle(
            fontFamily: 'Montserrat',
            fontWeight: FontWeight.w600,
          ),
        ),
        contentPadding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
        content: SizedBox(
          width: 300,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 380),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final frequency in _frequencies)
                    ListTile(
                      dense: true,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      selected: _selectedFrequency == frequency,
                      selectedTileColor: _green.withValues(alpha: 0.12),
                      title: Text(
                        frequency,
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 14,
                          fontWeight: _selectedFrequency == frequency
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: _selectedFrequency == frequency
                              ? _green
                              : Colors.black87,
                        ),
                      ),
                      trailing: _selectedFrequency == frequency
                          ? const Icon(Icons.check, color: _green, size: 18)
                          : null,
                      onTap: () => Navigator.pop(context, frequency),
                    ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          if (_selectedFrequency != null)
            TextButton(
              onPressed: () => Navigator.pop(context, clearSentinel),
              child: const Text(
                'Clear',
                style: TextStyle(color: Color(0xFFD32F2F)),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (picked == clearSentinel) {
      if (mounted) setState(() => _selectedFrequency = null);
    } else if (picked != null && mounted) {
      setState(() => _selectedFrequency = picked);
    }
  }

  void _showImagePickerDialog() {
    if (kIsWeb) {
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Choose One',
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
                  _pickerOption(
                    icon: Icons.photo_library_outlined,
                    label: 'Gallery',
                    onTap: () {
                      Navigator.pop(context);
                      _pickImage(ImageSource.gallery);
                    },
                  ),
                  _pickerOption(
                    icon: Icons.camera_alt_outlined,
                    label: 'Camera',
                    onTap: () {
                      Navigator.pop(context);
                      _pickImage(ImageSource.camera);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      );
      return;
    }
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        margin: const EdgeInsets.all(16),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Choose One',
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
                _pickerOption(
                  icon: Icons.photo_library_outlined,
                  label: 'Gallery',
                  onTap: () {
                    Navigator.pop(context);
                    _pickImage(ImageSource.gallery);
                  },
                ),
                _pickerOption(
                  icon: Icons.camera_alt_outlined,
                  label: 'Camera',
                  onTap: () {
                    Navigator.pop(context);
                    _pickImage(ImageSource.camera);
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

  Widget _pickerOption({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: const BoxDecoration(
              color: Color(0xFFEBEDFF),
              shape: BoxShape.circle,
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

  Future<void> _pickImage(ImageSource source) async {
    final XFile? file;
    try {
      file = await pickValidatedUploadImage(
        source,
        context: context,
        imagePickerOverride: widget.imagePickerOverride,
      );
    } on RepositoryException catch (e) {
      _snack(e.message, error: true);
      return;
    } catch (e) {
      _snack('Could not open ${source.name}: $e', error: true);
      return;
    }
    if (file == null || !mounted) return;
    setState(() => _uploadingImage = true);
    try {
      final url = await ref
          .read(evergreenRepositoryProvider)
          .uploadFile(
            file,
            folderName: 'equipment_info',
            fromBytes: !kIsWeb,
          );
      if (mounted) setState(() => _imageUrl = url);
    } catch (e) {
      _snack('Image upload failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _uploadingImage = false);
    }
  }

  void _snack(String message, {bool error = false}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (!kIsWeb) {
      messenger.hideCurrentSnackBar();
    }
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(
            fontFamily: 'Montserrat',
            fontWeight: FontWeight.w500,
          ),
        ),
        backgroundColor: error ? Colors.red.shade400 : _green,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }

  static const _inactiveCompanyMessage =
      'This company is inactive. Task and Equipment creation is not allowed.';

  /// Uses the cached company list on mobile instead of blocking Save on a
  /// full `getAllCompanies` refetch (the backend also enforces active status).
  /// Edit and the website keep their current checks.
  bool _mobileCreateBlockedForInactiveCompany() {
    if (_isWeb || _isEdit || _companyId == null) return false;
    final cached = ref.read(companiesProvider).valueOrNull ?? const <Company>[];
    for (final company in cached) {
      if (company.id == _companyId) return !company.hasActiveStatus;
    }
    return false;
  }

  Future<void> _saveEquipment() async {
    if (_isWeb && !_validateWebEquipment()) {
      return;
    }
    // The cached list is enough here: the backend also refuses inactive
    // companies, so Save does not wait on a full getAllCompanies refetch.
    if (_isWeb && !_isEdit && _companyId != null) {
      final cached =
          ref.read(companiesProvider).valueOrNull ?? const <Company>[];
      Company? matched;
      for (final c in cached) {
        if (c.id == _companyId) {
          matched = c;
          break;
        }
      }
      if (matched != null && !matched.isActive) {
        const msg =
            'Cannot add equipment to an inactive company. Please select an active company.';
        setState(() => _webErrors['company'] = msg);
        _snack(msg, error: true);
        return;
      }
    }
    if (_mobileCreateBlockedForInactiveCompany()) {
      if (!mounted) return;
      _snack(_inactiveCompanyMessage, error: true);
      return;
    }
    final name = _equipmentNameController.text.trim();
    if (name.isEmpty) {
      _snack('Please enter equipment name', error: true);
      return;
    }
    final edit = _editData;
    final editId = int.tryParse('${edit?['id'] ?? ''}');
    if (_isEdit && editId == null) {
      _snack('Missing equipment id', error: true);
      return;
    }
    if (!_isEdit && _companyId == null) {
      _snack('Please select a company', error: true);
      return;
    }
    final year = int.tryParse(_selectedYear ?? '');
    if (_uploadingImage) {
      _snack('Please wait for the image to finish uploading', error: true);
      return;
    }
    if (!_isWeb && !_isEdit && (_imageUrl ?? '').isEmpty) {
      _snack('Please upload an equipment image', error: true);
      _showImagePickerDialog();
      return;
    }

    String? text(TextEditingController c) {
      final v = c.text.trim();
      return v.isEmpty ? null : v;
    }

    final make = text(_makeController);
    final model = text(_modelController);
    final frequency = _frequencyFor(_selectedFrequency);
    final status = _isEdit
        ? EquipmentStatusX.fromKey(edit?['status']?.toString())
        : EquipmentStatus.operational;
    final editType = edit?['type']?.toString().trim() ?? '';
    final type =
        _isEdit ? (editType.isEmpty ? null : editType) : (model ?? make);
    final installedAt = _isEdit
        ? DateTime.tryParse('${edit?['installedAt'] ?? ''}')
        : DateTime.now();

    final fields = <String, dynamic>{
      'name': name,
      'make': make,
      'model': model,
      // updateEquipment falls back to specifications when serial_number is
      // null, so always send a string.
      'serial_number': _serialNumberController.text.trim(),
      'location': text(_locationController),
      'floor': text(_floorController),
      'description': text(_descriptionController),
      if (year != null)
        'manufacturer_date': DateTime.utc(year).toIso8601String(),
      if (frequency != null) 'tm_frequency': frequency.key,
      if (_imageUrl != null) 'image_url': _imageUrl,
      'status': status.condition.key,
      if (type != null) 'type': type,
      'service_type_link': _serviceTypeId,
      if (installedAt != null)
        'installed_at': installedAt.toUtc().toIso8601String(),
    };

    setState(() => _saving = true);
    try {
      final api = ref.read(equipmentApiProvider);
      if (_isEdit) {
        await api.update(editId!, fields);
      } else {
        await api.create({...fields, 'company_link': _companyId});
      }
      final successMsg = _isEdit
          ? 'Equipment updated successfully!'
          : 'Equipment added successfully!';
      if (_isWeb) {
        ref.invalidate(equipmentsProvider);
        ref.invalidate(equipmentInfoProvider);
        if (_isEdit) ref.invalidate(tasksProvider);
        showWebSuccessToast(context, successMsg);
      } else {
        _snack(successMsg);
        ref.invalidate(equipmentsProvider);
        ref.invalidate(equipmentInfoProvider);
        if (_isEdit) ref.invalidate(tasksProvider);
      }
      if (mounted) {
        final createdFor = _companyId;
        if (!_isEdit && createdFor != null) {
          // After creating equipment, show that company's equipment list.
          // If we were opened from that same list, just go back to it.
          final openedFromThisList =
              int.tryParse(widget.companyId) == createdFor && context.canPop();
          if (openedFromThisList) {
            context.pop(true);
          } else {
            String? companyName;
            final companies =
                ref.read(companiesProvider).valueOrNull ?? const <Company>[];
            for (final c in companies) {
              if (c.id == createdFor) companyName = c.name;
            }
            context.go(
              '${Routes.companyEquipments}/$createdFor',
              extra: {'companyName': companyName},
            );
          }
        } else if (context.canPop()) {
          context.pop(true);
        } else {
          context.go(Routes.amcs);
        }
      }
    } catch (e) {
      _snack('$e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}