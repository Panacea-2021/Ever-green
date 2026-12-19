class Validators {
  Validators._();

  static final RegExp _emailRegex = RegExp(
    r'^[a-zA-Z0-9._%+-]+@(?:[a-zA-Z0-9-]+\.)+[a-zA-Z]{2,}$',
  );

  static final RegExp _phoneRegex = RegExp(
    r'^[0-9]{10}$',
  );
  static final RegExp _indianMobileRegex = RegExp(r'^[6-9]\d{9}$');
  static final RegExp _repeatedDigitsRegex = RegExp(r'^(\d)\1{9}$');
  static final RegExp _trailingRepeatRegex = RegExp(r'^\d(\d)\1{8}$');

  /// Validates Indian 10-digit mobile numbers (`^[6-9]\d{9}$`) and rejects
  /// dummy/repeated numbers such as `1000000000`, `9000000000`, `9999999999`.
  static bool isValidMobileNumber(String value) =>
      _indianMobileRegex.hasMatch(value) &&
      !_repeatedDigitsRegex.hasMatch(value) &&
      !_trailingRepeatRegex.hasMatch(value);

  /// Validates mobile input with live-typing support ([requireComplete]=false)
  /// or final submit validation ([requireComplete]=true).
  static String? mobileInput(String? value, {bool requireComplete = false}) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) {
      return requireComplete ? 'Mobile number is required' : null;
    }
    if (!RegExp(r'^[6-9]').hasMatch(v)) {
      return 'Please enter a valid Mobile Number';
    }
    if (!RegExp(r'^\d+$').hasMatch(v) || v.length != 10) {
      if (v.length < 10 && !requireComplete) return null;
      return 'Mobile number must be 10 digits';
    }
    if (!isValidMobileNumber(v)) {
      return 'Please enter a valid Mobile Number';
    }
    return null;
  }

  static final RegExp _personNameRegex = RegExp(r"^[a-zA-Z][a-zA-Z\s.'-]*$");

  static String? personName(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Please enter name';
    }
    if (RegExp(r'\d').hasMatch(trimmed)) {
      return 'Name must contain only characters, not numbers';
    }
    if (!_personNameRegex.hasMatch(trimmed)) {
      return 'Please enter a valid name using letters only';
    }
    return null;
  }

  /// Validates company names (required, and must not contain digits/integers).
  static String? companyName(
    String? value, {
    String emptyMessage = 'Please enter company name',
  }) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) return emptyMessage;
    if (RegExp(r'\d').hasMatch(trimmed)) {
      return 'Company name must not contain numbers';
    }
    return null;
  }

  static String? email(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Email is required';
    }
    final atIndex = trimmed.indexOf('@');
    if (!_emailRegex.hasMatch(trimmed) ||
        trimmed.contains('..') ||
        atIndex <= 0 ||
        trimmed[0] == '.' ||
        trimmed[atIndex - 1] == '.') {
      return 'Please enter a valid email address';
    }
    return null;
  }

  /// Validates an optional email field: blank passes, non-empty must match [email].
  static String? optionalEmail(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    return email(value);
  }

  static String? phone(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Mobile number is required';
    }
    if (!_phoneRegex.hasMatch(trimmed)) {
      return 'Mobile number must be 10 digits';
    }
    return null;
  }

  static String? password(String? value) {
    if (value == null || value.isEmpty) {
      return 'Password is required';
    }
    if (value.length < 8) {
      return 'Password must be at least 8 characters';
    }
    return null;
  }

  /// Sign-in only checks presence; existing backend passwords predate the
  /// 8-character rule.
  static String? loginPassword(String? value) {
    if (value == null || value.isEmpty) {
      return 'Password is required';
    }
    return null;
  }

  static String? confirmPassword(String? value, String? password) {
    if (value == null || value.isEmpty) {
      return 'Please confirm your password';
    }
    if (value != password) {
      return 'Passwords do not match';
    }
    return null;
  }

  static String? required(String? value, [String fieldName = 'This field']) {
    if (value == null || value.trim().isEmpty) {
      return 'Please enter this value';
    }
    return null;
  }

  static String? minLength(
    String? value,
    int minLength, [
    String fieldName = 'This field',
  ]) {
    if (value == null || value.isEmpty) {
      return null; // Let required validator handle empty values
    }
    if (value.length < minLength) {
      return '$fieldName must be at least $minLength characters';
    }
    return null;
  }

  static String? maxLength(
    String? value,
    int maxLength, [
    String fieldName = 'This field',
  ]) {
    if (value == null || value.isEmpty) {
      return null;
    }
    if (value.length > maxLength) {
      return '$fieldName must be at most $maxLength characters';
    }
    return null;
  }

  static String? combine(List<String? Function()> validators) {
    for (final validator in validators) {
      final error = validator();
      if (error != null) {
        return error;
      }
    }
    return null;
  }
}
