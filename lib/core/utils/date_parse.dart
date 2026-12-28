/// Parses a backend timestamp value into the device's local timezone.
///
/// Supports [DateTime] instances, ISO-8601 strings (with or without explicit
/// timezone suffixes), SQL timestamps such as `2026-12-19 06:30:00`, trailing
/// `UTC`/`GMT` labels, compact numeric offsets (`+00`, `+0530`), and Unix
/// epochs (seconds or milliseconds).
///
/// Datetime strings that include a time component but no timezone indicator
/// are interpreted as UTC before calling [DateTime.toLocal], whereas date-only
/// strings (`YYYY-MM-DD`) remain local calendar dates.
DateTime? parseBackendDateTime(dynamic raw) {
  if (raw == null) return null;
  if (raw is DateTime) return raw.toLocal();
  if (raw is num) {
    final n = raw.toInt();
    if (n <= 0) return null;
    final ms = n < 100000000000 ? n * 1000 : n;
    return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
  }

  var s = '$raw'.trim();
  if (s.isEmpty || s.toLowerCase() == 'null') return null;

  if (RegExp(r'^\d+$').hasMatch(s)) {
    final n = int.tryParse(s);
    if (n == null || n <= 0) return null;
    final ms = n < 100000000000 ? n * 1000 : n;
    return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
  }

  if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s)) {
    return DateTime.tryParse(s);
  }

  s = s.replaceFirst(RegExp(r'\s+(UTC|GMT)$', caseSensitive: false), 'Z');
  s = s.replaceFirstMapped(
    RegExp(r'([+-]\d{2})(\d{2})$'),
    (m) => '${m.group(1)}:${m.group(2)}',
  );
  s = s.replaceFirstMapped(
    RegExp(r'([+-]\d{2})$'),
    (m) => '${m.group(1)}:00',
  );

  final hasTime = RegExp(r'[T ]\d{2}:\d{2}').hasMatch(s);
  final hasZone =
      RegExp(r'(Z|[+-]\d{2}:\d{2})$', caseSensitive: false).hasMatch(s);
  if (hasTime && !hasZone) {
    final normalized =
        s.contains(' ') && !s.contains('T') ? s.replaceFirst(' ', 'T') : s;
    final parsedUtc = DateTime.tryParse('${normalized}Z');
    if (parsedUtc != null) return parsedUtc.toLocal();
  }

  return DateTime.tryParse(s)?.toLocal();
}
