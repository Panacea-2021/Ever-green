import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/data/evergreen_repository.dart';
import '../../../free_estimates/data/free_estimates_repository.dart';
import '../landing_theme.dart';
import 'searchable_option_picker.dart';

Future<void> showGetEstimateDialog(
  BuildContext context, {
  Future<List<PlatformFile>?> Function()? pickPhotosOverride,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Get Estimate',
    transitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (_, __, ___) =>
        _GetEstimateDialog(pickPhotosOverride: pickPhotosOverride),
    transitionBuilder: (_, animation, __, child) =>
        FadeTransition(opacity: animation, child: child),
  );
}

class _GetEstimateDialog extends ConsumerStatefulWidget {
  const _GetEstimateDialog({this.pickPhotosOverride});

  final Future<List<PlatformFile>?> Function()? pickPhotosOverride;

  @override
  ConsumerState<_GetEstimateDialog> createState() => _GetEstimateDialogState();
}

class _GetEstimateDialogState extends ConsumerState<_GetEstimateDialog> {
  List<Map<String, dynamic>> _equipment = const [];
  List<dynamic> _services = const [];
  bool _loadingOptions = true;
  String? _optionsError;

  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _problemController = TextEditingController();
  final _otherEquipmentController = TextEditingController();
  final _otherServiceController = TextEditingController();

  String? _selectedEquipmentId;
  String? _selectedService;
  bool _isOtherEquipment = false;
  bool _isOtherService = false;
  List<PlatformFile> _photos = [];
  String? _photoError;

  bool _submitting = false;
  String? _submitError;
  String? _reference;

  @override
  void initState() {
    super.initState();
    _loadOptions();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _problemController.dispose();
    _otherEquipmentController.dispose();
    _otherServiceController.dispose();
    super.dispose();
  }

  Future<void> _loadOptions() async {
    setState(() {
      _loadingOptions = true;
      _optionsError = null;
    });
    try {
      final repo = ref.read(freeEstimatesRepositoryProvider);
      final results = await Future.wait<dynamic>([
        repo.fetchEquipment(),
        repo.fetchServices(),
      ]);
      if (!mounted) return;
      final rawEquipment = results[0] as List<Map<String, dynamic>>;
      final seenNames = <String>{};
      final uniqueEquipment = <Map<String, dynamic>>[
        for (final e in rawEquipment)
          if (seenNames.add(
            '${e['name'] ?? e['equipment'] ?? e['id']}'.trim().toLowerCase(),
          ))
            e,
      ];
      setState(() {
        _equipment = uniqueEquipment;
        _services = results[1] as List<dynamic>;
        _loadingOptions = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _optionsError = _formatEstimateError(e);
        _loadingOptions = false;
      });
    }
  }

  String _formatEstimateError(Object error) {
    if (error is RepositoryException) return error.message;
    if (error is DioException) {
      final status = error.response?.statusCode;
      if (status == 429) {
        return 'Too many estimate requests. Please wait a few minutes and try again.';
      }
      if (status == 413) {
        return 'Uploaded photo is too large. Please upload images up to 5 MB each.';
      }
      final data = error.response?.data;
      if (data is Map) {
        final raw = data['message'] ?? data['error'];
        final msg = raw is List
            ? raw.map((item) => '$item'.trim()).where((s) => s.isNotEmpty).join(', ')
            : '${raw ?? ''}'.trim();
        if (msg.isNotEmpty) {
          if (msg.toLowerCase().contains('throttlerexception') ||
              msg.toLowerCase().contains('too many requests')) {
            return 'Too many estimate requests. Please wait a few minutes and try again.';
          }
          return msg;
        }
      }
      switch (error.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
          return 'Request timed out. Please try again.';
        case DioExceptionType.connectionError:
          return 'Unable to connect to the server. Please check your connection and try again.';
        default:
          break;
      }
      if (status != null && status >= 500) {
        return 'Server error. Please try again in a moment.';
      }
      return 'Could not submit your estimate request. Please try again.';
    }
    return 'Something went wrong. Please try again.';
  }

  Future<void> _pickPhotos() async {
    try {
      final List<PlatformFile>? pickedFiles;
      final override = widget.pickPhotosOverride;
      if (override != null) {
        pickedFiles = await override();
      } else {
        final result = await FilePicker.pickFiles(
          type: FileType.image,
          allowMultiple: true,
          withData: true,
        );
        pickedFiles = result?.files;
      }
      if (!mounted || pickedFiles == null) return;
      final validFiles = <PlatformFile>[];
      var rejectedOversize = false;
      for (final file in pickedFiles) {
        try {
          await validateUploadPlatformFileSize(file);
          validFiles.add(file);
        } on RepositoryException {
          rejectedOversize = true;
        }
      }
      if (!mounted) return;
      setState(() {
        if (validFiles.isNotEmpty || !rejectedOversize) {
          _photos = validFiles.take(5).toList();
        }
        _photoError = rejectedOversize ? imageSizeLimitMessage : null;
      });
    } on PlatformException {
      if (!mounted) return;
      setState(() => _photoError = 'Could not open photos. Please try again.');
    }
  }

  String _serviceLabel(dynamic s) {
    if (s is Map) return '${s['name'] ?? s['service'] ?? s['id'] ?? ''}';
    return '$s';
  }

  Future<void> _requestEstimate() async {
    if (_submitting) return;
    if (!_formKey.currentState!.validate()) return;
    if (!_isOtherEquipment && _selectedEquipmentId == null) {
      setState(() => _submitError = 'Please select equipment first.');
      return;
    }
    if (_isOtherEquipment && _otherEquipmentController.text.trim().isEmpty) {
      setState(() => _submitError = 'Please enter equipment name.');
      return;
    }
    if (_selectedService == null) {
      setState(() => _submitError = 'Please select a service first.');
      return;
    }
    setState(() {
      _submitting = true;
      _submitError = null;
    });
    try {
      final repo = ref.read(freeEstimatesRepositoryProvider);
      final equipmentId = _isOtherEquipment
          ? null
          : int.tryParse(_selectedEquipmentId ?? '');
      final serviceValue = _selectedService!.trim();
      final reference = await repo.submit(
        equipmentId: equipmentId,
        customEquipment: _isOtherEquipment
            ? _otherEquipmentController.text.trim()
            : null,
        service: serviceValue,
        problemDescription: _problemController.text.trim(),
        customerName: _nameController.text.trim(),
        phoneNumber: _phoneController.text.trim(),
        photos: _photos,
      );
      if (!mounted) return;
      setState(() {
        _reference = reference ?? 'EG-${100000 + (DateTime.now().millisecondsSinceEpoch % 900000)}';
        _submitting = false;
        _submitError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _submitError = _formatEstimateError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);

    return Dialog(
      key: const ValueKey('get-estimate-dialog'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: SizedBox(
        width: size.width < 592 ? size.width - 32 : 560,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: size.height - 32),
          child: SingleChildScrollView(
            padding: EdgeInsets.all(size.width < 600 ? 20 : 28),
            child: _reference == null ? _buildForm(size) : _buildSuccess(),
          ),
        ),
      ),
    );
  }

  Widget _buildForm(Size size) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Get a Free Estimate',
                  style: TextStyle(
                    fontFamily: LandingTypography.fontFamily,
                    fontSize: size.width < 600 ? 21 : 24,
                    fontWeight: FontWeight.w700,
                    color: LandingColors.textPrimary,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('get-estimate-close'),
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          const SizedBox(height: 20),
          _sectionTitle('Select Equipment'),
          const SizedBox(height: 8),
          if (_loadingOptions)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            if (_optionsError != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(child: Text('Could not load options: $_optionsError', style: const TextStyle(color: Colors.red, fontSize: 12))),
                    TextButton(onPressed: _loadOptions, child: const Text('Retry')),
                  ],
                ),
              ),
            SearchableOptionPicker<String>(
              fieldKey: const ValueKey('get-estimate-equipment-picker'),
              searchFieldKey:
                  const ValueKey('get-estimate-equipment-search'),
              otherFieldKey: const ValueKey('get-estimate-equipment-other'),
              options: [
                for (final e in _equipment)
                  SearchablePickerOption<String>(
                    value: '${e['id']}',
                    label: '${e['name'] ?? e['equipment'] ?? e['id']}',
                  ),
              ],
              value: _selectedEquipmentId,
              isOtherSelected: _isOtherEquipment,
              otherController: _otherEquipmentController,
              hintText: 'Choose equipment',
              searchHintText: 'Search equipment...',
              otherHintText: 'Enter equipment name',
              prefixIcon: Icons.kitchen_outlined,
              borderRadius: 12,
              borderColor: const Color(0xFFD7E6DA),
              focusedBorderColor: LandingColors.borderActive,
              errorBorderColor: Theme.of(context).colorScheme.error,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
              validator: () => !_isOtherEquipment && _selectedEquipmentId == null
                  ? 'Equipment is required'
                  : null,
              otherValidator: (v) =>
                  _isOtherEquipment && (v == null || v.trim().isEmpty)
                      ? 'Equipment is required'
                      : null,
              onSelected: (value) => setState(() {
                _isOtherEquipment = false;
                _otherEquipmentController.clear();
                _selectedEquipmentId = value;
              }),
              onOtherSelected: () => setState(() {
                _isOtherEquipment = true;
                _selectedEquipmentId = null;
              }),
            ),
            const SizedBox(height: 18),
            _sectionTitle('Select Service'),
            const SizedBox(height: 8),
            SearchableOptionPicker<String>(
              fieldKey: const ValueKey('get-estimate-service-picker'),
              searchFieldKey: const ValueKey('get-estimate-service-search'),
              otherFieldKey: const ValueKey('get-estimate-service-other'),
              // "Other" is a backend service type, selected like any other
              // service, with no manual text entry.
              showOtherOption: false,
              options: [
                const SearchablePickerOption<String>(
                  value: 'Other',
                  label: 'Other',
                ),
                for (final s in _services)
                  if (_serviceLabel(s).trim().toLowerCase() != 'other')
                    SearchablePickerOption<String>(
                      value: _serviceLabel(s),
                      label: _serviceLabel(s),
                    ),
              ],
              value: _selectedService,
              isOtherSelected: false,
              otherController: _otherServiceController,
              hintText: 'Choose a service',
              searchHintText: 'Search service...',
              otherHintText: 'Enter service name',
              prefixIcon: Icons.build_outlined,
              borderRadius: 12,
              borderColor: const Color(0xFFD7E6DA),
              focusedBorderColor: LandingColors.borderActive,
              errorBorderColor: Theme.of(context).colorScheme.error,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
              validator: () => !_isOtherService && _selectedService == null
                  ? 'Service is required'
                  : null,
              otherValidator: (v) =>
                  _isOtherService && (v == null || v.trim().isEmpty)
                      ? 'Service is required'
                      : null,
              onSelected: (value) => setState(() {
                _isOtherService = false;
                _otherServiceController.clear();
                _selectedService = value;
              }),
              onOtherSelected: () => setState(() {
                _isOtherService = true;
                _selectedService = null;
              }),
            ),
          ],
          const SizedBox(height: 18),
          _sectionTitle('Describe the Problem'),
          const SizedBox(height: 8),
          TextFormField(
            controller: _problemController,
            minLines: 3,
            maxLines: 5,
            textAlignVertical: TextAlignVertical.top,
            decoration: _decoration(
              'Briefly explain the issue with your machinery...',
              alignLabelWithHint: true,
            ),
            validator: (value) => value == null || value.trim().isEmpty
                ? 'Problem description is required'
                : null,
          ),
          const SizedBox(height: 18),
          _sectionTitle('Upload Photos (Optional)'),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _pickPhotos,
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('Choose Photos'),
              style: OutlinedButton.styleFrom(
                foregroundColor: LandingColors.primary,
                side: const BorderSide(color: LandingColors.borderActive),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
          if (_photoError != null) ...[
            const SizedBox(height: 4),
            Text(
              _photoError!,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontSize: 12,
              ),
            ),
          ],
          if (_photos.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (var index = 0; index < _photos.length; index++)
                  InputChip(
                    label: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 220),
                      child: Text(
                        _photos[index].name,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    onDeleted: () {
                      setState(() => _photos.removeAt(index));
                    },
                  ),
              ],
            ),
          ],
          const SizedBox(height: 18),
          _sectionTitle('Customer Details'),
          const SizedBox(height: 8),
          TextFormField(
            controller: _nameController,
            textCapitalization: TextCapitalization.words,
            decoration: _decoration(null, labelText: 'Customer Name'),
            validator: (value) => value == null || value.trim().isEmpty
                ? 'Customer name is required'
                : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _phoneController,
            keyboardType: TextInputType.phone,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(10),
            ],
            decoration: _decoration(null, labelText: 'Phone Number'),
            validator: (value) {
              final phone = value?.trim() ?? '';
              if (phone.isEmpty) return 'Phone number is required';
              if (!RegExp(r'^\d{10}$').hasMatch(phone)) {
                return 'Enter a valid 10-digit mobile number';
              }
              return null;
            },
          ),
          if (_submitError != null) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFFDECEC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFF5B5B5)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.error_outline,
                    size: 18,
                    color: Color(0xFFD32F2F),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _submitError!,
                      style: const TextStyle(
                        fontFamily: LandingTypography.fontFamily,
                        fontSize: 13,
                        color: Color(0xFFB71C1C),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 20),
          SizedBox(
            height: 48,
            child: ElevatedButton(
              onPressed: _submitting ? null : _requestEstimate,
              style: ElevatedButton.styleFrom(
                backgroundColor: LandingColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                textStyle: const TextStyle(
                  fontFamily: LandingTypography.fontFamily,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: _submitting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Request Free Estimate'),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Our team will review your details and contact you with an estimated repair cost.',
            style: TextStyle(
              fontFamily: LandingTypography.fontFamily,
              fontSize: 13,
              height: 1.5,
              color: LandingColors.textSecondary,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildSuccess() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(
          Icons.check_circle,
          color: Color(0xFF106220),
          size: 56,
        ),
        const SizedBox(height: 12),
        const Text(
          'Estimate requested!',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: Color(0xFF1A1A1A),
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Your reference is',
          style: TextStyle(
            fontSize: 13,
            color: Color(0xFF5C6B60),
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFFE5F6EA),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF106220)),
          ),
          child: Text(
            _reference!,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              letterSpacing: 2,
              color: Color(0xFF106220),
            ),
          ),
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          height: 44,
          child: ElevatedButton(
            onPressed: () => Navigator.of(context).pop(),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF106220),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text('Done'),
          ),
        ),
      ],
    );
  }

  Widget _sectionTitle(String title) => Text(
        title,
        style: const TextStyle(
          fontFamily: LandingTypography.fontFamily,
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: LandingColors.textPrimary,
        ),
      );

  InputDecoration _decoration(
    String? hint, {
    String? labelText,
    bool alignLabelWithHint = false,
  }) {
    const border = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(12)),
      borderSide: BorderSide(color: Color(0xFFD7E6DA)),
    );
    return InputDecoration(
      hintText: hint,
      labelText: labelText,
      alignLabelWithHint: alignLabelWithHint,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: const BorderSide(color: LandingColors.borderActive),
      ),
    );
  }
}
