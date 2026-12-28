import 'package:flutter/material.dart';

/// An item displayed by [SearchableOptionPicker].
class SearchablePickerOption<T> {
  const SearchablePickerOption({
    required this.value,
    required this.label,
  });

  final T value;
  final String label;
}

/// Inline searchable single-select dropdown with an always-available "Other"
/// option pinned to the top of the list. Selecting it reveals and focuses a
/// typable text input.
class SearchableOptionPicker<T> extends StatefulWidget {
  const SearchableOptionPicker({
    super.key,
    required this.options,
    required this.value,
    required this.isOtherSelected,
    required this.otherController,
    required this.hintText,
    required this.searchHintText,
    required this.otherHintText,
    required this.prefixIcon,
    required this.onSelected,
    required this.onOtherSelected,
    this.onOtherTextChanged,
    this.enabled = true,
    this.otherLabel = 'Other',
    this.showOtherOption = true,
    this.borderRadius = 12,
    this.borderColor = const Color(0xFFDCE5DE),
    this.focusedBorderColor = const Color(0xFF0B5D1E),
    this.errorBorderColor = const Color(0xFFDC2626),
    this.textStyle,
    this.hintStyle,
    this.contentPadding = const EdgeInsets.symmetric(
      vertical: 14,
      horizontal: 14,
    ),
    this.validator,
    this.otherValidator,
    this.fieldKey,
    this.searchFieldKey,
    this.otherFieldKey,
  });

  final List<SearchablePickerOption<T>> options;
  final T? value;
  final bool isOtherSelected;
  final TextEditingController otherController;
  final String hintText;
  final String searchHintText;
  final String otherHintText;
  final IconData prefixIcon;
  final ValueChanged<T> onSelected;
  final VoidCallback onOtherSelected;
  final ValueChanged<String>? onOtherTextChanged;
  final bool enabled;
  final String otherLabel;

  /// When false, no extra "Other" row with a manual text field is added.
  /// Used by service pickers, where "Other" is a normal selectable service.
  final bool showOtherOption;
  final double borderRadius;
  final Color borderColor;
  final Color focusedBorderColor;
  final Color errorBorderColor;
  final TextStyle? textStyle;
  final TextStyle? hintStyle;
  final EdgeInsetsGeometry contentPadding;
  final String? Function()? validator;
  final String? Function(String?)? otherValidator;
  final Key? fieldKey;
  final Key? searchFieldKey;
  final Key? otherFieldKey;

  @override
  State<SearchableOptionPicker<T>> createState() =>
      _SearchableOptionPickerState<T>();
}

class _SearchableOptionPickerState<T> extends State<SearchableOptionPicker<T>> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final FocusNode _otherFocusNode = FocusNode();
  bool _isOpen = false;
  String _query = '';

  @override
  void didUpdateWidget(covariant SearchableOptionPicker<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _isOpen) {
      _isOpen = false;
      _query = '';
      _searchController.clear();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    _otherFocusNode.dispose();
    super.dispose();
  }

  String? get _selectedLabel {
    if (widget.isOtherSelected) return widget.otherLabel;
    final val = widget.value;
    if (val == null) return null;
    for (final opt in widget.options) {
      if (opt.value == val) return opt.label;
    }
    return null;
  }

  void _toggle() {
    if (!widget.enabled) return;
    setState(() {
      _isOpen = !_isOpen;
      if (_isOpen) {
        _query = '';
        _searchController.clear();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_isOpen) return;
          Scrollable.ensureVisible(
            context,
            duration: const Duration(milliseconds: 180),
            alignment: 0.1,
          );
          _searchFocusNode.requestFocus();
        });
      }
    });
  }

  void _close() {
    if (!_isOpen) return;
    setState(() {
      _isOpen = false;
      _query = '';
      _searchController.clear();
    });
  }

  OutlineInputBorder _inputBorder(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        borderSide: BorderSide(color: color, width: width),
      );

  @override
  Widget build(BuildContext context) {
    final effectiveTextStyle = widget.textStyle ??
        const TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 15,
          fontWeight: FontWeight.w500,
          color: Color(0xFF111827),
        );
    final effectiveHintStyle = widget.hintStyle ??
        const TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 15,
          fontWeight: FontWeight.w500,
          color: Color(0xFF9CA3AF),
        );
    final selectedLabel = _selectedLabel;
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? widget.options
        : widget.options
            .where(
              (opt) =>
                  opt.label.toLowerCase().contains(q) ||
                  (!widget.showOtherOption &&
                      opt.label.trim().toLowerCase() == 'other'),
            )
            .toList(growable: false);

    return FormField<String>(
      initialValue: selectedLabel,
      validator: (_) => widget.validator?.call(),
      builder: (fieldState) {
        final hasError = fieldState.hasError;
        final activeBorderColor = hasError
            ? widget.errorBorderColor
            : _isOpen
                ? widget.focusedBorderColor
                : widget.borderColor;
        final activeBorderWidth = (_isOpen || hasError) ? 1.5 : 1.0;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Material(
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(widget.borderRadius),
                side: BorderSide(
                  color: activeBorderColor,
                  width: activeBorderWidth,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  InkWell(
                    key: widget.fieldKey,
                    onTap: widget.enabled ? _toggle : null,
                    child: Padding(
                      padding: widget.contentPadding,
                      child: Row(
                        children: [
                          Icon(
                            widget.prefixIcon,
                            size: 20,
                            color: widget.enabled
                                ? const Color(0xFF111827)
                                : const Color(0xFF9CA3AF),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              selectedLabel ?? widget.hintText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: selectedLabel == null
                                  ? effectiveHintStyle
                                  : effectiveTextStyle,
                            ),
                          ),
                          Icon(
                            _isOpen
                                ? Icons.keyboard_arrow_up_rounded
                                : Icons.keyboard_arrow_down_rounded,
                            color: widget.enabled
                                ? const Color(0xFF4B5563)
                                : const Color(0xFF9CA3AF),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_isOpen) ...[
                    Divider(height: 1, color: widget.borderColor),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
                      child: TextField(
                        key: widget.searchFieldKey,
                        controller: _searchController,
                        focusNode: _searchFocusNode,
                        onChanged: (v) => setState(() => _query = v),
                        style: effectiveTextStyle.copyWith(fontSize: 14),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: widget.searchHintText,
                          hintStyle: effectiveHintStyle.copyWith(fontSize: 14),
                          prefixIcon: Icon(
                            Icons.search_rounded,
                            size: 18,
                            color: widget.focusedBorderColor,
                          ),
                          prefixIconConstraints: const BoxConstraints(
                            minWidth: 36,
                            minHeight: 36,
                          ),
                          suffixIcon: _query.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Clear search',
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _query = '');
                                  },
                                  icon: const Icon(Icons.close, size: 16),
                                ),
                          filled: true,
                          fillColor: const Color(0xFFF9FAFB),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: widget.borderColor),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: widget.borderColor),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(
                              color: widget.focusedBorderColor,
                            ),
                          ),
                        ),
                      ),
                    ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 200),
                      child: ListView.builder(
                        shrinkWrap: true,
                        padding: const EdgeInsets.only(bottom: 4),
                        itemCount:
                            filtered.length + (widget.showOtherOption ? 1 : 0),
                        itemBuilder: (context, index) {
                          // "Other" is always the first row in equipment and
                          // service lists on Book a Repair and Get Estimate.
                          final isOtherRow =
                              widget.showOtherOption && index == 0;
                          if (isOtherRow) {
                            return ListTile(
                              dense: true,
                              selected: widget.isOtherSelected,
                              selectedTileColor: widget.focusedBorderColor
                                  .withValues(alpha: 0.08),
                              leading: Icon(
                                Icons.edit_outlined,
                                size: 18,
                                color: widget.focusedBorderColor,
                              ),
                              title: Text(
                                widget.otherLabel,
                                style: effectiveTextStyle.copyWith(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: widget.focusedBorderColor,
                                ),
                              ),
                              trailing: widget.isOtherSelected
                                  ? Icon(
                                      Icons.check_circle,
                                      size: 18,
                                      color: widget.focusedBorderColor,
                                    )
                                  : null,
                              onTap: () {
                                _close();
                                widget.onOtherSelected();
                                fieldState.didChange(widget.otherLabel);
                                WidgetsBinding.instance
                                    .addPostFrameCallback((_) {
                                  if (mounted) _otherFocusNode.requestFocus();
                                });
                              },
                            );
                          }
                          final opt = filtered[
                              widget.showOtherOption ? index - 1 : index];
                          final selected =
                              !widget.isOtherSelected && widget.value == opt.value;
                          return ListTile(
                            dense: true,
                            selected: selected,
                            selectedTileColor: widget.focusedBorderColor
                                .withValues(alpha: 0.08),
                            title: Text(
                              opt.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: effectiveTextStyle.copyWith(fontSize: 14),
                            ),
                            trailing: selected
                                ? Icon(
                                    Icons.check_circle,
                                    size: 18,
                                    color: widget.focusedBorderColor,
                                  )
                                : null,
                            onTap: () {
                              _close();
                              widget.onSelected(opt.value);
                              fieldState.didChange(opt.label);
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (hasError) ...[
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Text(
                  fieldState.errorText!,
                  style: TextStyle(
                    fontFamily: effectiveTextStyle.fontFamily,
                    fontSize: 12,
                    color: widget.errorBorderColor,
                  ),
                ),
              ),
            ],
            if (widget.showOtherOption && widget.isOtherSelected) ...[
              const SizedBox(height: 10),
              TextFormField(
                key: widget.otherFieldKey,
                controller: widget.otherController,
                focusNode: _otherFocusNode,
                onChanged: widget.onOtherTextChanged,
                cursorColor: widget.focusedBorderColor,
                style: effectiveTextStyle,
                validator: widget.otherValidator,
                decoration: InputDecoration(
                  hintText: widget.otherHintText,
                  hintStyle: effectiveHintStyle,
                  prefixIcon: Icon(
                    Icons.edit_outlined,
                    size: 19,
                    color: widget.focusedBorderColor,
                  ),
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: widget.contentPadding,
                  border: _inputBorder(widget.borderColor),
                  enabledBorder: _inputBorder(widget.borderColor),
                  focusedBorder: _inputBorder(widget.focusedBorderColor, 1.5),
                  errorBorder: _inputBorder(widget.errorBorderColor),
                  focusedErrorBorder: _inputBorder(
                    widget.errorBorderColor,
                    1.5,
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}
