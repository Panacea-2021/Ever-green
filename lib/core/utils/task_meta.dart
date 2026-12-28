/// Small, structured markers stored in a ticket's free-text location.
///
/// `user/getAllTasks` does not always return an `issue_type` relation or an
/// equipment `floor`, so Task Details used to render "-" immediately after a
/// ticket was raised/edited. The create/update form appends the values it
/// already has to `location`; the backend persists that field, and readers
/// strip/parse the markers. No value is invented or hardcoded here.

const String taskMetaSeparator = ' · ';

const List<String> _taskMetaLabels = ['Issue Type', 'Floor'];

String? _valueAfterLabel(String text, String label) {
  final match = RegExp(
    '$label\\s*:\\s*([^\\n]*)',
    caseSensitive: false,
  ).firstMatch(text);
  if (match == null) return null;
  var value = match.group(1)!.trim();
  final nextMarker = value.indexOf(taskMetaSeparator);
  if (nextMarker >= 0) value = value.substring(0, nextMarker).trim();
  if (value.isEmpty) return null;
  return value;
}

String? taskIssueTypeFromLocation(String? location) =>
    _valueAfterLabel(location ?? '', 'Issue Type');

String? taskFloorFromLocation(String? location) =>
    _valueAfterLabel(location ?? '', 'Floor');

/// The location shown in forms/reports, without the internal markers.
String stripTaskMetaFromLocation(String? location) {
  final parts = (location ?? '')
      .split(taskMetaSeparator)
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty);
  final kept = parts.where(
    (part) => !_taskMetaLabels.any(
      (label) => part.toLowerCase().startsWith('${label.toLowerCase()}:'),
    ),
  );
  return kept.join(taskMetaSeparator);
}

/// Appends the supplied values once, so they survive a backend refresh.
String withTaskMeta(
  String location, {
  String? issueType,
  String? floor,
}) {
  final source = location.trim();
  final base = stripTaskMetaFromLocation(source);
  final parts = <String>[if (base.isNotEmpty) base];

  void add(String label, String? value) {
    final cleaned = value?.trim() ?? '';
    if (cleaned.isEmpty) return;
    final existing = _valueAfterLabel(source, label);
    // The base has the markers stripped, so re-add them (unchanged or updated)
    // instead of dropping them on an edit where the values did not change.
    final stored =
        existing != null && existing.toLowerCase() == cleaned.toLowerCase()
            ? existing
            : cleaned;
    parts.add('$label: $stored');
  }

  add('Issue Type', issueType);
  add('Floor', floor);
  return parts.join(taskMetaSeparator);
}
