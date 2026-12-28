import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/data/evergreen_repository.dart';
import '../../../../core/models/backend_models.dart';
import '../../data/amc_provider.dart';
import '../../domain/models/amc_contract.dart';

const Color _kGreen = Color(0xFF106220);
const Color _kDanger = Color(0xFFD32F2F);

/// Handles "Mark Inactive" and "Mark as Active" from the Company List on both
/// mobile and web.
///
/// Inactive AMC companies must have their contract end date extended to today or
/// a future date before they can be marked active again.
Future<void> handleCompanyStatusChange(
  BuildContext context,
  WidgetRef ref,
  Company company, {
  required bool activate,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final repo = ref.read(amcRepositoryProvider);

  if (activate && company.isAmc) {
    final extension = await showDialog<
        ({DateTime startDate, DateTime endDate, AmcType? amcType})>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (_) => ExtendCompanyDateDialog(company: company),
    );
    if (extension == null || !context.mounted) return;

    try {
      await repo.renewCompany(
        company,
        startDate: extension.startDate,
        endDate: extension.endDate,
        amcType: extension.amcType,
      );
      await repo.setCompanyActive(company.id, isActive: true);
      ref.invalidate(companiesProvider);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('${company.name} extended and marked active'),
            backgroundColor: _kGreen,
          ),
        );
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: _kDanger),
        );
    }
    return;
  }

  final confirmed = await showDialog<bool>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    builder: (_) => _CompanyStatusConfirmDialog(
      companyName: company.displayName,
      activate: activate,
    ),
  );
  if (confirmed != true || !context.mounted) return;

  try {
    await repo.setCompanyActive(company.id, isActive: activate);
    ref.invalidate(companiesProvider);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            activate
                ? '${company.name} marked active'
                : '${company.name} marked inactive',
          ),
          backgroundColor: activate ? _kGreen : _kDanger,
        ),
      );
  } catch (e) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('$e'), backgroundColor: _kDanger),
      );
  }
}

class _CompanyStatusConfirmDialog extends StatelessWidget {
  const _CompanyStatusConfirmDialog({
    required this.companyName,
    required this.activate,
  });

  final String companyName;
  final bool activate;

  @override
  Widget build(BuildContext context) {
    final accent = activate ? _kGreen : _kDanger;
    final title = activate ? 'Activate company?' : 'Mark company inactive?';
    final body = activate
        ? 'Set "$companyName" back to Active?'
        : 'Set "$companyName" to Inactive? It will be marked as not currently serviced.';

    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  activate ? Icons.check_circle_outline : Icons.block,
                  color: accent,
                  size: 26,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                style: const TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1A1A1A),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                body,
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 14,
                  height: 1.4,
                  color: Colors.black.withValues(alpha: 0.6),
                ),
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: Text(
                        'Cancel',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Colors.black.withValues(alpha: 0.55),
                        ),
                      ),
                    ),
                    ElevatedButton(
                      onPressed: () => Navigator.pop(context, true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        activate ? 'Activate' : 'Mark Inactive',
                        style: const TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dialog requiring the user to extend the contract end date before
/// activating an inactive AMC company.
class ExtendCompanyDateDialog extends StatefulWidget {
  const ExtendCompanyDateDialog({
    super.key,
    required this.company,
    this.todayOverride,
  });

  final Company company;

  @visibleForTesting
  final DateTime? todayOverride;

  @override
  State<ExtendCompanyDateDialog> createState() =>
      _ExtendCompanyDateDialogState();
}

class _ExtendCompanyDateDialogState extends State<ExtendCompanyDateDialog> {
  static const List<(String, int)> _quickTerms = [
    ('+6 Months', 6),
    ('+1 Year', 12),
    ('+2 Years', 24),
  ];

  late final DateTime _today;
  late DateTime _startDate;
  DateTime? _extendedEndDate;
  int? _selectedTermMonths;
  AmcType? _amcType;
  String? _dateError;
  String? _amcTypeError;

  bool get _needsAmcType => widget.company.amcType == null;

  @override
  void initState() {
    super.initState();
    final now = widget.todayOverride ?? DateTime.now();
    _today = DateTime(now.year, now.month, now.day);
    final existingStart = widget.company.amcStartDay;
    _startDate = existingStart ?? _today;
    _amcType = widget.company.amcType;
  }

  DateTime get _minExtendedEnd {
    final oldEnd = widget.company.amcEndDay;
    var minDate = _today;
    final afterStart = _startDate.add(const Duration(days: 1));
    if (afterStart.isAfter(minDate)) {
      minDate = afterStart;
    }
    // If an AMC company was manually marked inactive while its end date is
    // still today or in the future, require extending strictly past it.
    if (oldEnd != null && !oldEnd.isBefore(_today)) {
      final afterOldEnd = oldEnd.add(const Duration(days: 1));
      if (afterOldEnd.isAfter(minDate)) {
        minDate = afterOldEnd;
      }
    }
    return minDate;
  }

  String? _validateEndDate(DateTime? end) {
    if (end == null) {
      return 'Please select an extended end date before activating';
    }
    final normalized = DateTime(end.year, end.month, end.day);
    if (!normalized.isAfter(_startDate)) {
      return 'Extended end date must be after start date';
    }
    if (normalized.isBefore(_today)) {
      return 'Extended end date cannot be in the past';
    }
    final oldEnd = widget.company.amcEndDay;
    if (oldEnd != null &&
        !oldEnd.isBefore(_today) &&
        !normalized.isAfter(oldEnd)) {
      return 'Extended end date must be after ${longDate(oldEnd)}';
    }
    return null;
  }

  void _applyQuickTerm(int months) {
    final oldEnd = widget.company.amcEndDay;
    final base = (oldEnd != null && !oldEnd.isBefore(_today)) ? oldEnd : _today;
    if (_startDate.isAfter(base)) {
      _startDate = base;
    }
    final candidate = addMonthsClamped(base, months);
    setState(() {
      _selectedTermMonths = months;
      _extendedEndDate =
          candidate.isBefore(_minExtendedEnd) ? _minExtendedEnd : candidate;
      _dateError = null;
    });
  }

  Future<void> _pickStartDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _startDate,
      firstDate: DateTime(_today.year - 5),
      lastDate: DateTime(_today.year + 10),
      builder: _greenPickerTheme,
    );
    if (picked == null) return;
    setState(() {
      _startDate = DateTime(picked.year, picked.month, picked.day);
      if (_extendedEndDate != null) {
        _dateError = _validateEndDate(_extendedEndDate);
      }
    });
  }

  Future<void> _pickExtendedEndDate() async {
    final minDate = _minExtendedEnd;
    final initial = (_extendedEndDate != null &&
            !_extendedEndDate!.isBefore(minDate))
        ? _extendedEndDate!
        : addMonthsClamped(
            minDate.isAfter(_today) ? minDate : _today,
            12,
          );
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(minDate) ? minDate : initial,
      firstDate: minDate,
      lastDate: DateTime(_today.year + 15),
      builder: _greenPickerTheme,
    );
    if (picked == null) return;
    setState(() {
      _selectedTermMonths = null;
      _extendedEndDate = DateTime(picked.year, picked.month, picked.day);
      _dateError = _validateEndDate(_extendedEndDate);
    });
  }

  Widget _greenPickerTheme(BuildContext context, Widget? child) {
    return Theme(
      data: Theme.of(context).copyWith(
        colorScheme: const ColorScheme.light(
          primary: _kGreen,
          onPrimary: Colors.white,
          onSurface: Color(0xFF1F1F1F),
        ),
      ),
      child: child!,
    );
  }

  void _submit() {
    final dateErr = _validateEndDate(_extendedEndDate);
    final typeErr =
        _needsAmcType && _amcType == null ? 'Please select an AMC category' : null;
    setState(() {
      _dateError = dateErr;
      _amcTypeError = typeErr;
    });
    if (dateErr != null || typeErr != null) return;

    Navigator.pop(
      context,
      (
        startDate: _startDate,
        endDate: _extendedEndDate!,
        amcType: _amcType,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final oldEnd = widget.company.amcEndDay;
    final canActivate = _validateEndDate(_extendedEndDate) == null &&
        (!_needsAmcType || _amcType != null);

    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: _kGreen.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.event_repeat_rounded,
                      color: _kGreen,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Extend Date & Activate',
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1A1A1A),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.company.displayName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.black.withValues(alpha: 0.55),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF4F8F4),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFD6E5D8)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      oldEnd != null
                          ? 'Current End Date: ${longDate(oldEnd)}'
                          : 'No contract end date set',
                      style: const TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1F2D24),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Extend the contract end date to activate this company.',
                      style: TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 12.5,
                        color: Colors.black.withValues(alpha: 0.65),
                      ),
                    ),
                  ],
                ),
              ),
              if (_needsAmcType) ...[
                const SizedBox(height: 16),
                const Text(
                  'AMC Category *',
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF3F4D44),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final type in const [AmcType.ncAmc, AmcType.cAmc])
                      ChoiceChip(
                        label: Text(type.label),
                        selected: _amcType == type,
                        selectedColor: const Color(0xFFE6F0E8),
                        onSelected: (_) => setState(() {
                          _amcType = type;
                          _amcTypeError = null;
                        }),
                      ),
                  ],
                ),
                if (_amcTypeError != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _amcTypeError!,
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: _kDanger,
                    ),
                  ),
                ],
              ],
              const SizedBox(height: 16),
              const Text(
                'Quick Extend',
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF3F4D44),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (label, months) in _quickTerms)
                    ChoiceChip(
                      label: Text(label),
                      selected: _selectedTermMonths == months,
                      selectedColor: const Color(0xFFE6F0E8),
                      onSelected: (_) => _applyQuickTerm(months),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              _DateFieldButton(
                key: const ValueKey('company-activate-start-date'),
                label: 'Start Date',
                value: longDate(_startDate),
                onTap: _pickStartDate,
              ),
              const SizedBox(height: 12),
              _DateFieldButton(
                key: const ValueKey('company-activate-end-date'),
                label: 'Extended End Date *',
                value: _extendedEndDate != null
                    ? longDate(_extendedEndDate!)
                    : 'Select extended end date',
                isPlaceholder: _extendedEndDate == null,
                hasError: _dateError != null,
                onTap: _pickExtendedEndDate,
              ),
              if (_dateError != null) ...[
                const SizedBox(height: 6),
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Text(
                    _dateError!,
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: _kDanger,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(
                        'Cancel',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Colors.black.withValues(alpha: 0.55),
                        ),
                      ),
                    ),
                    ElevatedButton(
                      key: const ValueKey('company-extend-activate-button'),
                      onPressed: _submit,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: canActivate
                            ? _kGreen
                            : _kGreen.withValues(alpha: 0.55),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'Extend & Activate',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DateFieldButton extends StatelessWidget {
  const _DateFieldButton({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.isPlaceholder = false,
    this.hasError = false,
  });

  final String label;
  final String value;
  final VoidCallback onTap;
  final bool isPlaceholder;
  final bool hasError;

  @override
  Widget build(BuildContext context) {
    return Column(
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
        const SizedBox(height: 6),
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAF7),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: hasError ? _kDanger : const Color(0xFFD9E2DB),
                width: hasError ? 1.4 : 1,
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.calendar_today_outlined,
                  size: 18,
                  color: _kGreen,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    value,
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: isPlaceholder
                          ? Colors.black.withValues(alpha: 0.45)
                          : const Color(0xFF1A1A1A),
                    ),
                  ),
                ),
                Icon(
                  Icons.edit_calendar_outlined,
                  size: 18,
                  color: Colors.black.withValues(alpha: 0.45),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
