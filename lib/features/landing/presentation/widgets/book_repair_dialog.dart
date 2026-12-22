import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/data/evergreen_repository.dart';
import '../../../../core/utils/validators.dart';
import '../../data/guest_repair_bookings_repository.dart';
import 'searchable_option_picker.dart';

/// Shows a "Book a Repair" dialog.
///
/// Collects the booking user's details and displays the reference returned
/// after submitting the enquiry.
Future<void> showBookRepairDialog(
  BuildContext context, {
  String? technicianName,
  String? technicianImage,
  String? technicianPhone,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Book a Repair',
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 200),
    pageBuilder: (_, __, ___) => const _BookRepairDialog(),
    transitionBuilder: (_, animation, __, child) {
      return FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.95, end: 1.0).animate(
            CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
          ),
          child: child,
        ),
      );
    },
  );
}

// Design constants
abstract class _Styles {
  static const green = Color(0xFF0B5D1E);
  static const accentGreen = Color(0xFF6BD35A);
  static const brandTint = Color(0xFF04230C);
  static const titleText = Color(0xFF111827);
  static const subtitleText = Color(0xFF6B7280);
  static const hintText = Color(0xFF9CA3AF);
  static const fieldBorder = Color(0xFFE5E7EB);
  static const closeButton = Color(0xFFF1F2F4);
  static const errorRed = Color(0xFFDC2626);

  static const wideBreakpoint = 780.0;
  static const maxWideWidth = 900.0;
  static const maxNarrowWidth = 420.0;
  static const maxWideHeight = 540.0;
  static const maxNarrowHeight = 620.0;
  static const cardRadius = 24.0;
  static const fieldRadius = 14.0;
  static const buttonHeight = 52.0;

  static const brandImage = 'assets/images/login_bg.webp';
  static const logoImage = 'assets/images/logo.webp';

  static List<BoxShadow> get cardShadow => [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.25),
          blurRadius: 40,
          offset: const Offset(0, 16),
        ),
      ];

  static LinearGradient get brandOverlay => LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          brandTint.withValues(alpha: 0.92),
          brandTint.withValues(alpha: 0.70),
          brandTint.withValues(alpha: 0.35),
        ],
      );

  static const _font = 'Montserrat';

  static const brandName = TextStyle(
    fontFamily: _font,
    fontSize: 22,
    fontWeight: FontWeight.w700,
    color: Colors.white,
  );

  static const headline = TextStyle(
    fontFamily: _font,
    fontSize: 28,
    height: 1.2,
    fontWeight: FontWeight.w700,
    color: Colors.white,
  );

  static const tagline = TextStyle(
    fontFamily: _font,
    fontSize: 14,
    height: 1.5,
    fontWeight: FontWeight.w500,
    color: Colors.white70,
  );

  static const title = TextStyle(
    fontFamily: _font,
    fontSize: 26,
    fontWeight: FontWeight.w700,
    color: titleText,
    letterSpacing: -0.5,
  );

  static const subtitle = TextStyle(
    fontFamily: _font,
    fontSize: 14,
    height: 1.5,
    fontWeight: FontWeight.w500,
    color: subtitleText,
  );

  static const fieldText = TextStyle(
    fontFamily: _font,
    fontSize: 15,
    fontWeight: FontWeight.w500,
    color: titleText,
  );

  static const fieldHint = TextStyle(
    fontFamily: _font,
    fontSize: 15,
    fontWeight: FontWeight.w500,
    color: hintText,
  );

  static const fieldLabel = TextStyle(
    fontFamily: _font,
    fontSize: 13,
    fontWeight: FontWeight.w600,
    color: titleText,
  );

  static const button = TextStyle(
    fontFamily: _font,
    fontSize: 16,
    fontWeight: FontWeight.w600,
  );

  static OutlineInputBorder fieldBorderOf(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(fieldRadius),
        borderSide: BorderSide(color: color, width: width),
      );

  static InputDecoration fieldDecoration({
    required String hintText,
    required IconData icon,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      hintText: hintText,
      hintStyle: fieldHint,
      prefixIcon: Icon(icon, color: titleText, size: 20),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
      border: fieldBorderOf(fieldBorder),
      enabledBorder: fieldBorderOf(fieldBorder),
      focusedBorder: fieldBorderOf(green, 1.5),
      errorBorder: fieldBorderOf(errorRed),
      focusedErrorBorder: fieldBorderOf(errorRed, 1.5),
    );
  }

  static ButtonStyle get primaryButton => ElevatedButton.styleFrom(
        backgroundColor: green,
        foregroundColor: Colors.white,
        disabledBackgroundColor: green.withValues(alpha: 0.6),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(fieldRadius),
        ),
      );
}

class _BookRepairDialog extends ConsumerStatefulWidget {
  const _BookRepairDialog();

  @override
  ConsumerState<_BookRepairDialog> createState() => _BookRepairDialogState();
}

class _BookRepairDialogState extends ConsumerState<_BookRepairDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _otherEquipmentController = TextEditingController();
  final _otherServiceController = TextEditingController();
  final _nameFocusNode = FocusNode();
  final _phoneFocusNode = FocusNode();
  final _emailFocusNode = FocusNode();

  List<GuestRepairEquipment> _equipment = const [];
  List<String> _services = const [];
  GuestRepairEquipment? _selectedEquipment;
  String? _selectedService;
  bool _isOtherEquipment = false;
  bool _isOtherService = false;
  String? _reference;
  String? _idempotencyKey;
  String? _equipmentError;
  String? _servicesError;
  bool _loadingEquipment = true;
  bool _loadingServices = true;
  bool _issuing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadEquipment());
    unawaited(_loadServices());
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _otherEquipmentController.dispose();
    _otherServiceController.dispose();
    _nameFocusNode.dispose();
    _phoneFocusNode.dispose();
    _emailFocusNode.dispose();
    super.dispose();
  }

  Future<void> _loadEquipment() async {
    setState(() {
      _loadingEquipment = true;
      _equipmentError = null;
    });
    try {
      final rawEquipment =
          await ref.read(guestRepairBookingsRepositoryProvider).getEquipment();
      final seenNames = <String>{};
      final equipment = <GuestRepairEquipment>[
        for (final item in rawEquipment)
          if (seenNames.add(item.name.trim().toLowerCase())) item,
      ];
      if (!mounted) return;
      setState(() {
        _equipment = equipment;
        _loadingEquipment = false;
        if (_selectedEquipment != null) {
          final selected = equipment.where(
            (item) => item.id == _selectedEquipment!.id,
          );
          _selectedEquipment = selected.isEmpty ? null : selected.first;
        }
      });
    } catch (error, stackTrace) {
      if (!mounted) return;
      _reportUnexpectedError(error, stackTrace);
      setState(() {
        _loadingEquipment = false;
        _equipmentError = _errorMessage(error, 'Unable to load equipment.');
      });
    }
  }

  Future<void> _loadServices() async {
    setState(() {
      _loadingServices = true;
      _servicesError = null;
    });
    try {
      final services =
          await ref.read(guestRepairBookingsRepositoryProvider).getServices();
      if (!mounted) return;
      setState(() {
        _services = services;
        _loadingServices = false;
        if (_selectedService != null && !services.contains(_selectedService)) {
          _selectedService = null;
        }
      });
    } catch (error, stackTrace) {
      if (!mounted) return;
      _reportUnexpectedError(error, stackTrace);
      setState(() {
        _loadingServices = false;
        _servicesError = _errorMessage(error, 'Unable to load services.');
      });
    }
  }

  String _errorMessage(Object error, String fallback) {
    if (error is FailureException) return error.failure.displayMessage;
    if (error is RepositoryException) return error.message;
    return fallback;
  }

  void _reportUnexpectedError(Object error, StackTrace stackTrace) {
    if (error is FailureException || error is RepositoryException) return;
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'Book a Repair popup',
      ),
    );
  }

  String _newIdempotencyKey() {
    const characters =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-';
    final random = Random.secure();
    return List.generate(
      32,
      (_) => characters[random.nextInt(characters.length)],
    ).join();
  }

  String get _effectiveEquipmentName => _isOtherEquipment
      ? _otherEquipmentController.text.trim()
      : (_selectedEquipment?.name ?? '');

  String get _effectiveService => _isOtherService
      ? _otherServiceController.text.trim()
      : (_selectedService ?? '');

  Future<void> _submitEnquiry() async {
    if (!_formKey.currentState!.validate()) return;
    if (_isOtherEquipment && _otherEquipmentController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter equipment name'),
          backgroundColor: _Styles.errorRed,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (!_isOtherEquipment && _selectedEquipment == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select equipment first'),
          backgroundColor: _Styles.errorRed,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (_isOtherService && _otherServiceController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter service type'),
          backgroundColor: _Styles.errorRed,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (!_isOtherService && _selectedService == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a service first'),
          backgroundColor: _Styles.errorRed,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final idempotencyKey = _idempotencyKey ?? _newIdempotencyKey();
    setState(() {
      _issuing = true;
      _idempotencyKey = idempotencyKey;
    });
    try {
      final response =
          await ref.read(guestRepairBookingsRepositoryProvider).submitBooking(
                name: _nameController.text,
                phone: _phoneController.text,
                email: _emailController.text,
                equipmentId: _isOtherEquipment ? null : _selectedEquipment!.id,
                equipmentName: _isOtherEquipment
                    ? _otherEquipmentController.text.trim()
                    : null,
                service: _effectiveService,
                idempotencyKey: idempotencyKey,
              );
      if (!mounted) return;
      setState(() => _reference = response.reference);
    } catch (error, stackTrace) {
      if (!mounted) return;
      _reportUnexpectedError(error, stackTrace);
      final message = _errorMessage(error, 'Unable to submit your enquiry.');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: _Styles.errorRed,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _issuing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isWide = size.width >= _Styles.wideBreakpoint;
    final width = isWide
        ? (size.width - 48).clamp(0.0, _Styles.maxWideWidth)
        : (size.width - 32).clamp(0.0, _Styles.maxNarrowWidth);
    final height = (size.height - 48).clamp(
      0.0,
      isWide ? _Styles.maxWideHeight : _Styles.maxNarrowHeight,
    );

    return Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(16),
      child: SizedBox(
        width: width,
        height: height,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(_Styles.cardRadius),
            boxShadow: _Styles.cardShadow,
          ),
          child: Stack(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (isWide) Expanded(flex: 45, child: _buildBrandPanel()),
                  Expanded(
                    flex: 55,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      child: _reference == null
                          ? _buildFormPanel(isWide)
                          : _buildSuccessPanel(isWide),
                    ),
                  ),
                ],
              ),
              Positioned(
                top: 12,
                right: 12,
                child: Material(
                  color: _Styles.closeButton,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => Navigator.of(context).pop(),
                    child: const Padding(
                      padding: EdgeInsets.all(8),
                      child: Icon(Icons.close, color: Colors.black87, size: 20),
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

  Widget _buildBrandPanel() {
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.asset(
          _Styles.brandImage,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
        ),
        DecoratedBox(
          decoration: BoxDecoration(gradient: _Styles.brandOverlay),
        ),
        Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Image.asset(
                    _Styles.logoImage,
                    height: 36,
                    filterQuality: FilterQuality.high,
                  ),
                  const SizedBox(width: 10),
                  const Text('Evergreen', style: _Styles.brandName),
                ],
              ),
              const Spacer(),
              const Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: 'Expert Repairs\nfor Your '),
                    TextSpan(
                      text: 'Home',
                      style: TextStyle(color: _Styles.accentGreen),
                    ),
                  ],
                ),
                style: _Styles.headline,
              ),
              const SizedBox(height: 16),
              const Text(
                'Fast, reliable service from\ncertified technicians.',
                style: _Styles.tagline,
              ),
              const SizedBox(height: 24),
              _buildFeature(Icons.schedule_rounded, 'Quick Response'),
              const SizedBox(height: 12),
              _buildFeature(Icons.verified_user_rounded, 'Certified Experts'),
              const SizedBox(height: 12),
              _buildFeature(Icons.thumb_up_rounded, 'Satisfaction Guaranteed'),
              const Spacer(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFeature(IconData icon, String label) {
    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: 0.15),
          ),
          child: Icon(icon, color: Colors.white, size: 18),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: Colors.white,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFormPanel(bool isWide) {
    return Form(
      key: _formKey,
      child: Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: isWide ? 36 : 24,
            vertical: 24,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Book a Repair', style: _Styles.title),
              const SizedBox(height: 6),
              const Text(
                'Fill in your details and we\'ll get back to you shortly.',
                style: _Styles.subtitle,
              ),
              const SizedBox(height: 24),

              // Name field
              TextFormField(
                controller: _nameController,
                focusNode: _nameFocusNode,
                textInputAction: TextInputAction.next,
                onChanged: (_) => _idempotencyKey = null,
                onFieldSubmitted: (_) => _phoneFocusNode.requestFocus(),
                cursorColor: _Styles.green,
                style: _Styles.fieldText,
                decoration: _Styles.fieldDecoration(
                  hintText: 'Full Name',
                  icon: Icons.person_outline_rounded,
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Name is required' : null,
              ),
              const SizedBox(height: 14),

              // Phone field
              TextFormField(
                controller: _phoneController,
                focusNode: _phoneFocusNode,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
                onChanged: (_) => _idempotencyKey = null,
                onFieldSubmitted: (_) => _emailFocusNode.requestFocus(),
                cursorColor: _Styles.green,
                style: _Styles.fieldText,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(10),
                ],
                decoration: _Styles.fieldDecoration(
                  hintText: 'Phone Number',
                  icon: Icons.phone_outlined,
                ),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) {
                    return 'Phone number is required';
                  }
                  if (v.trim().length < 10) {
                    return 'Enter a valid 10-digit number';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),

              // Email field
              TextFormField(
                controller: _emailController,
                focusNode: _emailFocusNode,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.done,
                onChanged: (_) => _idempotencyKey = null,
                cursorColor: _Styles.green,
                style: _Styles.fieldText,
                decoration: _Styles.fieldDecoration(
                  hintText: 'Email (optional)',
                  icon: Icons.email_outlined,
                ),
                validator: Validators.optionalEmail,
              ),
              const SizedBox(height: 18),

              // Equipment searchable dropdown with Other option
              _buildDropdownSection(
                label: 'Select Equipment',
                isLoading: _loadingEquipment,
                error: _equipmentError,
                retryTooltip: 'Retry equipment loading',
                onRetry: _loadEquipment,
                isEmpty: _equipment.isEmpty,
                child: SearchableOptionPicker<int>(
                  fieldKey: const ValueKey('book-repair-equipment-picker'),
                  searchFieldKey:
                      const ValueKey('book-repair-equipment-search'),
                  otherFieldKey:
                      const ValueKey('book-repair-equipment-other'),
                  options: [
                    for (final e in _equipment)
                      SearchablePickerOption<int>(value: e.id, label: e.name),
                  ],
                  value: _selectedEquipment?.id,
                  isOtherSelected: _isOtherEquipment,
                  otherController: _otherEquipmentController,
                  enabled: !_loadingEquipment && _equipmentError == null,
                  hintText: _loadingEquipment
                      ? 'Loading equipment...'
                      : _equipmentError != null
                          ? 'Equipment unavailable'
                          : 'Choose equipment',
                  searchHintText: 'Search equipment...',
                  otherHintText: 'Enter equipment name',
                  prefixIcon: Icons.kitchen_outlined,
                  borderRadius: _Styles.fieldRadius,
                  borderColor: _Styles.fieldBorder,
                  focusedBorderColor: _Styles.green,
                  errorBorderColor: _Styles.errorRed,
                  textStyle: _Styles.fieldText,
                  hintStyle: _Styles.fieldHint,
                  contentPadding: const EdgeInsets.symmetric(
                    vertical: 16,
                    horizontal: 16,
                  ),
                  validator: () {
                    if (!_isOtherEquipment && _selectedEquipment == null) {
                      return 'Please select equipment';
                    }
                    return null;
                  },
                  otherValidator: (v) {
                    if (_isOtherEquipment && (v == null || v.trim().isEmpty)) {
                      return 'Please enter equipment name';
                    }
                    return null;
                  },
                  onOtherTextChanged: (_) => _idempotencyKey = null,
                  onSelected: (id) {
                    final selected = _equipment.where((e) => e.id == id);
                    setState(() {
                      _isOtherEquipment = false;
                      _otherEquipmentController.clear();
                      _selectedEquipment =
                          selected.isEmpty ? null : selected.first;
                      _idempotencyKey = null;
                    });
                  },
                  onOtherSelected: () {
                    setState(() {
                      _isOtherEquipment = true;
                      _selectedEquipment = null;
                      _idempotencyKey = null;
                    });
                  },
                ),
              ),
              const SizedBox(height: 14),

              // Service searchable dropdown with Other option
              _buildDropdownSection(
                label: 'Select Service',
                isLoading: _loadingServices,
                error: _servicesError,
                retryTooltip: 'Retry services loading',
                onRetry: _loadServices,
                isEmpty: _services.isEmpty,
                child: SearchableOptionPicker<String>(
                  fieldKey: const ValueKey('book-repair-service-picker'),
                  searchFieldKey:
                      const ValueKey('book-repair-service-search'),
                  otherFieldKey: const ValueKey('book-repair-service-other'),
                  options: [
                    for (final s in _services)
                      SearchablePickerOption<String>(value: s, label: s),
                  ],
                  value: _selectedService,
                  isOtherSelected: _isOtherService,
                  otherController: _otherServiceController,
                  enabled: !_loadingServices && _servicesError == null,
                  hintText: _loadingServices
                      ? 'Loading services...'
                      : _servicesError != null
                          ? 'Services unavailable'
                          : 'Choose a service',
                  searchHintText: 'Search service...',
                  otherHintText: 'Enter service name',
                  prefixIcon: Icons.build_outlined,
                  borderRadius: _Styles.fieldRadius,
                  borderColor: _Styles.fieldBorder,
                  focusedBorderColor: _Styles.green,
                  errorBorderColor: _Styles.errorRed,
                  textStyle: _Styles.fieldText,
                  hintStyle: _Styles.fieldHint,
                  contentPadding: const EdgeInsets.symmetric(
                    vertical: 16,
                    horizontal: 16,
                  ),
                  validator: () {
                    if (!_isOtherService && _selectedService == null) {
                      return 'Please select a service';
                    }
                    return null;
                  },
                  otherValidator: (v) {
                    if (_isOtherService && (v == null || v.trim().isEmpty)) {
                      return 'Please enter service name';
                    }
                    return null;
                  },
                  onOtherTextChanged: (_) => _idempotencyKey = null,
                  onSelected: (v) => setState(() {
                    _isOtherService = false;
                    _otherServiceController.clear();
                    _selectedService = v;
                    _idempotencyKey = null;
                  }),
                  onOtherSelected: () => setState(() {
                    _isOtherService = true;
                    _selectedService = null;
                    _idempotencyKey = null;
                  }),
                ),
              ),
              const SizedBox(height: 24),

              // Submit button
              SizedBox(
                height: _Styles.buttonHeight,
                child: ElevatedButton(
                  onPressed: _issuing ? null : _submitEnquiry,
                  style: _Styles.primaryButton,
                  child: _issuing
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text('Submit Request', style: _Styles.button),
                            SizedBox(width: 8),
                            Icon(Icons.arrow_forward_rounded, size: 20),
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDropdownSection({
    required String label,
    required bool isLoading,
    required String? error,
    required String retryTooltip,
    required VoidCallback onRetry,
    required bool isEmpty,
    required Widget child,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(label, style: _Styles.fieldLabel),
            const Spacer(),
            if (isLoading)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: _Styles.green,
                ),
              )
            else if (error != null)
              IconButton(
                tooltip: '$error $retryTooltip',
                onPressed: onRetry,
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(
                  minWidth: 32,
                  minHeight: 32,
                ),
                icon: const Icon(
                  Icons.refresh_rounded,
                  size: 16,
                  color: _Styles.errorRed,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        child,
      ],
    );
  }

  Widget _buildSuccessPanel(bool isWide) {
    final name = _nameController.text.trim();
    final phone = _phoneController.text.trim();
    final email = _emailController.text.trim();

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: isWide ? 36 : 24,
          vertical: 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _Styles.green.withValues(alpha: 0.1),
              ),
              child: const Icon(
                Icons.check_circle_rounded,
                color: _Styles.green,
                size: 48,
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'Request Submitted!',
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: _Styles.titleText,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Your booking reference is',
              style: _Styles.subtitle,
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              decoration: BoxDecoration(
                color: _Styles.green.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _Styles.green.withValues(alpha: 0.3)),
              ),
              child: Text(
                _reference!,
                style: const TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2,
                  color: _Styles.green,
                ),
              ),
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFF9FAFB),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  _buildInfoRow(Icons.person_outline, name),
                  const SizedBox(height: 8),
                  _buildInfoRow(Icons.phone_outlined, phone),
                  if (email.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    _buildInfoRow(Icons.email_outlined, email),
                  ],
                  const SizedBox(height: 8),
                  _buildInfoRow(
                    Icons.kitchen_outlined,
                    _effectiveEquipmentName,
                  ),
                  const SizedBox(height: 8),
                  _buildInfoRow(Icons.build_outlined, _effectiveService),
                ],
              ),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: _Styles.buttonHeight,
              child: ElevatedButton(
                onPressed: () {
                  Navigator.of(context).pop();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Booking submitted successfully!'),
                      backgroundColor: _Styles.green,
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                },
                style: _Styles.primaryButton,
                child: const Text('Done', style: _Styles.button),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoRow(IconData icon, String text) {
    return Row(
      children: [
        Icon(icon, size: 18, color: _Styles.subtitleText),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: _Styles.titleText,
            ),
          ),
        ),
      ],
    );
  }
}
