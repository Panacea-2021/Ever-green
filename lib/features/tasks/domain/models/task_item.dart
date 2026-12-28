import '../../../../core/data/evergreen_repository.dart' show mediaUrl;
import '../../../../core/models/backend_models.dart' as backend;
import '../../../../core/utils/date_parse.dart';

/// The backend's five-state status (`open`, `hold`, `in_progress`,
/// `completed`, `closed`). [TaskStatus] is the design's four-state view.
typedef ServiceStatus = backend.TaskStatus;

/// Workflow status of a task.
///
/// The backend `completed` state (work done, awaiting confirmation) shows as
/// [TaskStatus.closed] with [ApprovalState.completed], as in the design.
enum TaskStatus { open, hold, inProgress, closed }

extension TaskStatusX on TaskStatus {
  String get label {
    switch (this) {
      case TaskStatus.open:
        return 'Open';
      case TaskStatus.hold:
        return 'Hold';
      case TaskStatus.inProgress:
        return 'In Progress';
      case TaskStatus.closed:
        return 'Closed';
    }
  }

  String get key => name;

  static TaskStatus fromKey(String? key) {
    // Accept both enum names and the human labels used by the legacy screen.
    switch (key) {
      case 'open':
      case 'Open':
        return TaskStatus.open;
      case 'hold':
      case 'Hold':
        return TaskStatus.hold;
      case 'inProgress':
      case 'In Progress':
        return TaskStatus.inProgress;
      case 'closed':
      case 'Closed':
        return TaskStatus.closed;
      default:
        return TaskStatus.open;
    }
  }
}

/// Business priority, drives SLA hours and sort order.
enum TaskPriority { low, medium, high, critical }

extension TaskPriorityX on TaskPriority {
  String get label {
    switch (this) {
      case TaskPriority.low:
        return 'Low';
      case TaskPriority.medium:
        return 'Medium';
      case TaskPriority.high:
        return 'High';
      case TaskPriority.critical:
        return 'Critical';
    }
  }

  /// Default SLA window in hours per priority.
  int get slaHours {
    switch (this) {
      case TaskPriority.low:
        return 72;
      case TaskPriority.medium:
        return 48;
      case TaskPriority.high:
        return 24;
      case TaskPriority.critical:
        return 8;
    }
  }

  int get rank {
    switch (this) {
      case TaskPriority.critical:
        return 3;
      case TaskPriority.high:
        return 2;
      case TaskPriority.medium:
        return 1;
      case TaskPriority.low:
        return 0;
    }
  }

  String get key => name;

  static TaskPriority fromKey(String? key) {
    return TaskPriority.values.firstWhere(
      (p) => p.name == key,
      orElse: () => TaskPriority.medium,
    );
  }

  static TaskPriority fromBackend(backend.TaskPriorityLevel p) {
    switch (p) {
      case backend.TaskPriorityLevel.low:
        return TaskPriority.low;
      case backend.TaskPriorityLevel.medium:
        return TaskPriority.medium;
      case backend.TaskPriorityLevel.high:
        return TaskPriority.high;
      case backend.TaskPriorityLevel.critical:
        return TaskPriority.critical;
    }
  }
}

/// Approval workflow state:
/// requested (by client) -> approved (manager) -> assigned -> inService
/// -> completed (technician) -> confirmed (client confirms/rates).
enum ApprovalState {
  requested,
  approved,
  assigned,
  inService,
  completed,
  confirmed,
  rejected,
}

extension ApprovalStateX on ApprovalState {
  String get label {
    switch (this) {
      case ApprovalState.requested:
        return 'Requested';
      case ApprovalState.approved:
        return 'Approved';
      case ApprovalState.assigned:
        return 'Assigned';
      case ApprovalState.inService:
        return 'In Service';
      case ApprovalState.completed:
        return 'Completed';
      case ApprovalState.confirmed:
        return 'Confirmed';
      case ApprovalState.rejected:
        return 'Rejected';
    }
  }

  String get key => name;

  static ApprovalState fromKey(String? key) {
    return ApprovalState.values.firstWhere(
      (s) => s.name == key,
      orElse: () => ApprovalState.requested,
    );
  }

  static ApprovalState fromBackend(backend.ApprovalStage a) {
    switch (a) {
      case backend.ApprovalStage.requested:
        return ApprovalState.requested;
      case backend.ApprovalStage.approved:
        return ApprovalState.approved;
      case backend.ApprovalStage.assigned:
        return ApprovalState.assigned;
      case backend.ApprovalStage.inService:
        return ApprovalState.inService;
      case backend.ApprovalStage.completed:
        return ApprovalState.completed;
      case backend.ApprovalStage.confirmed:
        return ApprovalState.confirmed;
      case backend.ApprovalStage.rejected:
        return ApprovalState.rejected;
    }
  }
}

/// Null when [value] is a valid contact number: 10–15 digits, optionally
/// prefixed with '+'. Spaces and dashes are ignored.
String? validateContactPhone(String value) {
  final v = normalizeContactPhone(value);
  if (v.isEmpty) return 'Please enter a mobile number';
  if (!RegExp(r'^\+?\d{10,15}$').hasMatch(v)) {
    return 'Enter a valid mobile number (10–15 digits)';
  }
  return null;
}

/// [value] with spaces and dashes removed.
String normalizeContactPhone(String value) =>
    value.trim().replaceAll(RegExp(r'[\s-]'), '');

/// The Ticket Queue's tabs. A ticket can be in more than one
/// (see [TaskItem.inQueueTab]).
enum QueueTab { unassigned, awaiting, assigned, escalation }

/// A ticket as the UI sees it. Built from a backend [backend.ServiceTask]
/// (see [TaskItem.fromService]); [source] keeps the full row so screens can
/// read ids, hold reasons, feedback, etc.
class TaskItem {
  /// Backend `tasks.id` as a string (used in `/task-details/:taskId`).
  final String id;
  final String title;
  final String equipment;
  final String companyName;
  final String ticketNo;
  final TaskStatus status;
  final TaskPriority priority;
  final ApprovalState approval;
  final String assignee; // technician name or '-' if unassigned
  final String managerName; // manager overseeing the task
  final String clientName;
  final DateTime createdAt;
  /// Last status / assignment change time (falls back to [createdAt]).
  final DateTime updatedAt;
  final DateTime? assignedAt; // when a technician was assigned
  final DateTime? acceptedAt; // when that technician accepted/claimed it
  final DateTime? dueDate;
  final DateTime? closedAt;
  final bool escalated;
  final int? rating; // 1..5, set by client on confirm
  final String? feedback;
  final List<String> attachments; // task image URLs
  final List<String> screenshotUrls; // uploaded screenshot URLs
  final String imageUrl;
  final String? resolutionNotes; // technician's work-done summary
  final DateTime? startedAt; // when the technician began work on-site
  final DateTime? resolvedAt; // when the technician marked work complete

  /// Person / address of an individual ticket ('' for equipment tickets).
  final String contactName;
  final String contactPhone;
  final String address;
  final String branch;

  // Accepted-by information (from backend's `accepted_by` field), nullable.
  final String? acceptedByName;
  final int? acceptedById;
  final String? acceptedByPhone;

  // Raised-by information (from backend's `raised_by` field), nullable.
  final String? raisedByName;
  final String? raisedByPhone;

  // Assigned-by information (from backend's `assigned_by` field), nullable.
  final String? assignedByName;

  final backend.ServiceTask? source;

  const TaskItem({
    required this.id,
    required this.title,
    required this.equipment,
    required this.companyName,
    required this.ticketNo,
    required this.status,
    this.priority = TaskPriority.medium,
    this.approval = ApprovalState.assigned,
    this.assignee = '-',
    this.managerName = '',
    this.clientName = '',
    required this.createdAt,
    DateTime? updatedAt,
    this.assignedAt,
    this.acceptedAt,
    this.dueDate,
    this.closedAt,
    this.escalated = false,
    this.rating,
    this.feedback,
    this.attachments = const [],
    this.screenshotUrls = const [],
    this.imageUrl = 'assets/images/login_bg.webp',
    this.resolutionNotes,
    this.startedAt,
    this.resolvedAt,
    this.contactName = '',
    this.contactPhone = '',
    this.address = '',
    this.branch = '',
    this.acceptedByName,
    this.acceptedById,
    this.acceptedByPhone,
    this.raisedByName,
    this.raisedByPhone,
    this.assignedByName,
    this.source,
  }) : updatedAt = updatedAt ?? createdAt;

  factory TaskItem.fromService(backend.ServiceTask t) {
    final images = t.images.map(mediaUrl).where((u) => u.isNotEmpty).toList();
    final equipmentImage = mediaUrl(t.equipment?.imageUrl);
    final tech = t.technician;
    final hasTech = tech != null;
    final finished =
        t.status == ServiceStatus.completed || t.status == ServiceStatus.closed;
    final resolvedCompanyName = (t.company?.displayName ?? '').trim();
    return TaskItem(
      id: '${t.id}',
      title: t.name.isNotEmpty ? t.name : 'Ticket ${t.displayTicketNo}',
      equipment: t.equipment?.name ?? '',
      companyName: resolvedCompanyName.isNotEmpty
          ? resolvedCompanyName
          : (t.companyName ?? ''),
      ticketNo: t.ticketNo,
      status: _designStatus(t.status),
      priority: TaskPriorityX.fromBackend(t.priority),
      approval: ApprovalStateX.fromBackend(t.approval),
      // An assigned engineer without a name still owns the ticket.
      assignee: !hasTech
          ? '-'
          : tech.name.trim().isNotEmpty
              ? tech.name
              : tech.phone.trim().isNotEmpty
                  ? tech.phone
                  : 'Service Engineer #${tech.id}',
      managerName: t.manager?.name ?? '',
      clientName: t.client?.name ?? '',
      createdAt:
          t.createdAt ?? t.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0),
      updatedAt: t.updatedAt ??
          t.createdAt ??
          DateTime.fromMillisecondsSinceEpoch(0),
      assignedAt: hasTech ? t.assignedAt : null,
      acceptedAt: hasTech ? t.acceptedAt : null,
      dueDate: t.dueDate,
      // Rows closed before close times were recorded fall back to the
      // resolution time, then to the row's last update.
      closedAt: finished
          ? t.closedAt ??
              t.resolvedAt ??
              (t.status == ServiceStatus.closed ? t.updatedAt : null)
          : null,
      escalated: t.escalated,
      rating: t.rating,
      feedback: t.feedback,
      attachments: images,
      screenshotUrls:
          t.outImages.map(mediaUrl).where((u) => u.isNotEmpty).toList(),
      imageUrl: images.isNotEmpty
          ? images.first
          : equipmentImage.isNotEmpty
              ? equipmentImage
              : 'assets/images/login_bg.webp',
      resolutionNotes: t.resolutionNotes ?? t.actionTaken,
      startedAt: t.startedAt,
      resolvedAt: t.resolvedAt,
      contactName: t.contactName ?? '',
      contactPhone: t.contactPhone ?? '',
      address: t.address ?? '',
      branch: t.branchName ?? '',
      source: t,
      acceptedByName: t.acceptedBy?.name,
      acceptedById: t.acceptedBy?.id,
      acceptedByPhone: t.acceptedBy?.phone,
      raisedByName: t.raisedBy?.name,
      raisedByPhone: t.raisedBy?.phone,
      assignedByName: t.assignedBy,
    );
  }

  static TaskStatus _designStatus(ServiceStatus s) {
    switch (s) {
      case ServiceStatus.open:
        return TaskStatus.open;
      case ServiceStatus.hold:
        return TaskStatus.hold;
      case ServiceStatus.inProgress:
        return TaskStatus.inProgress;
      case ServiceStatus.completed:
      case ServiceStatus.closed:
        return TaskStatus.closed;
    }
  }

  // ---- Backend views ----

  /// Exact backend status, including `completed`.
  ServiceStatus get serviceStatus {
    final s = source;
    if (s != null) return s.status;
    switch (status) {
      case TaskStatus.open:
        return ServiceStatus.open;
      case TaskStatus.hold:
        return ServiceStatus.hold;
      case TaskStatus.inProgress:
        return ServiceStatus.inProgress;
      case TaskStatus.closed:
        return approval == ApprovalState.completed
            ? ServiceStatus.completed
            : ServiceStatus.closed;
    }
  }

  /// Backend `tasks.id`.
  int get taskId => source?.id ?? int.tryParse(id) ?? 0;

  /// Backend `task_user.id` of the latest assignment row.
  int? get taskUserId => source?.taskUserId;

  int? get technicianId => source?.technician?.id;

  /// The user id of the technician who owns this task: the accepter if the
  /// task has been accepted, otherwise the assigned technician. Null when
  /// the task is unassigned.
  int? get ownerId => acceptedById ?? technicianId;

  /// Technician visibility rule:
  /// - Assigned/accepted tasks are visible only to their owner.
  /// - Unassigned open tasks are visible only to eligible technicians matching
  ///   the task's branch/location (when both sides carry branch metadata).
  bool visibleToTechnician(
    int userId, {
    String? technicianBranch,
    String? technicianLocation,
    Iterable<String> technicianCompanyBranches = const [],
    Iterable<String> knownBranches = const [],
  }) {
    if (ownerId == userId) return true;
    if (ownerId != null) return false;
    if (status != TaskStatus.open) return false;
    return matchesTechnicianBranch(
      technicianBranch: technicianBranch,
      technicianLocation: technicianLocation,
      technicianCompanyBranches: technicianCompanyBranches,
      knownBranches: knownBranches,
    );
  }

  /// Explicit branch name attached to this ticket or its company/equipment.
  String get branchName {
    final explicit = source?.branchName?.trim() ?? '';
    if (explicit.isNotEmpty) return explicit;
    final companyBranch = source?.company?.branchName.trim() ?? '';
    if (companyBranch.isNotEmpty) return companyBranch;
    final raw = source?.raw;
    if (raw != null) {
      final direct = (raw['branch_name'] ?? raw['branchName'])?.toString().trim() ?? '';
      if (direct.isNotEmpty) return direct;
      final taskMap = raw['task'];
      if (taskMap is Map) {
        final nested =
            (taskMap['branch_name'] ?? taskMap['branchName'])?.toString().trim() ?? '';
        if (nested.isNotEmpty) return nested;
      }
    }
    return '';
  }

  /// Canonical branch/city key for this task (`''` when undetermined).
  ///
  /// When the task's own `location` explicitly specifies a city or managed branch
  /// (e.g. "Bangalore" or "Hitech City, Hyderabad"), that takes precedence so
  /// edits to a ticket's location re-target the matching city's engineers.
  String resolveBranchKey({Iterable<String> knownBranches = const []}) {
    final taskLocKey = extractKnownBranchKeyFromText(
      source?.location,
      knownBranches: knownBranches,
    );
    if (taskLocKey.isNotEmpty) return taskLocKey;

    final explicit = normalizeBranchLocationKey(branchName);
    if (explicit.isNotEmpty) return explicit;

    for (final candidate in [
      source?.address,
      address,
      source?.equipment?.location,
      companyName,
    ]) {
      final key = extractKnownBranchKeyFromText(
        candidate,
        knownBranches: knownBranches,
      );
      if (key.isNotEmpty) return key;
    }
    return '';
  }

  /// True when a technician with [technicianBranch]/[technicianLocation] is
  /// eligible for a ticket in this task's branch/location.
  bool matchesTechnicianBranch({
    String? technicianBranch,
    String? technicianLocation,
    Iterable<String> technicianCompanyBranches = const [],
    Iterable<String> knownBranches = const [],
  }) {
    final taskKey = resolveBranchKey(knownBranches: knownBranches);
    if (taskKey.isEmpty) return true;
    final techKey = resolveUserBranchKey(
      branchName: technicianBranch,
      location: technicianLocation,
      companyBranches: technicianCompanyBranches,
      knownBranches: knownBranches,
    );
    if (techKey.isEmpty) return true;
    return taskKey == techKey;
  }

  /// Name of the assigned technician (from `technician`), if available.
  String? get assignedToDisplayName {
    final tech = source?.technician;
    if (tech == null) return null;
    final name = tech.name.trim();
    if (name.isNotEmpty) return name;
    final phone = tech.phone.trim();
    if (phone.isNotEmpty) return phone;
    return null;
  }
  String get technicianPhone => source?.technician?.phone ?? '';
  int? get managerId => source?.manager?.id;
  int? get clientId => source?.client?.id;
  String get clientPhone => source?.client?.phone ?? '';
  int? get companyId =>
      source?.company?.id ?? source?.equipment?.companyId ?? source?.companyId;
  int? get equipmentId => source?.equipment?.id;
  backend.CallType? get callType => source?.callType;
  backend.HoldReason? get activeHold => source?.activeHold;
  String get description => source?.description ?? '';
  String? get escalationReason => source?.escalationReason;
  String? get rejectionReason => source?.rejectionReason;

  /// Non-empty image URLs uploaded when the task was created/updated
  /// (excludes fallback equipment/asset images).
  List<String> get attachedImages => attachments
      .map((u) => u.trim())
      .where((u) => u.isNotEmpty)
      .toList();

  /// Raw stored attachment strings deduplicated by their resolved [mediaUrl]
  /// so edit forms can display previews and preserve or remove existing ones.
  List<String> get editableImageValues {
    final raw = (source?.images.isNotEmpty ?? false)
        ? source!.images
        : attachments;
    final seen = <String>{};
    final result = <String>[];
    for (final item in raw) {
      final trimmed = item.trim();
      if (trimmed.isEmpty) continue;
      final normalized = mediaUrl(trimmed);
      if (normalized.isEmpty) continue;
      if (seen.add(normalized)) {
        result.add(trimmed);
      }
    }
    return result;
  }

  bool get hasAttachedImages => attachedImages.isNotEmpty;

  /// Normalized, deduplicated technician screenshot URLs (`out_images` and any
  /// hold-reason images added while servicing the task).
  List<String> get technicianScreenshots {
    final seen = <String>{};
    final result = <String>[];
    void addNormalized(String? raw) {
      final url = mediaUrl(raw);
      if (url.isNotEmpty && seen.add(url)) {
        result.add(url);
      }
    }

    for (final u in screenshotUrls) {
      addNormalized(u);
    }
    for (final h in source?.holdReasons ?? const <backend.HoldReason>[]) {
      addNormalized(h.image);
    }
    return result;
  }

  bool get hasTechnicianScreenshots => technicianScreenshots.isNotEmpty;

  /// All task images (creation attachments followed by technician screenshots),
  /// deduplicated for card thumbnails and viewers.
  List<String> get allMediaImages {
    final seen = <String>{};
    final result = <String>[];
    for (final url in [...attachedImages, ...technicianScreenshots]) {
      if (seen.add(url)) result.add(url);
    }
    return result;
  }

  /// Work done, awaiting confirmation (backend `completed`).
  bool get isCompleted => serviceStatus == ServiceStatus.completed;

  /// Raised for a person (contact + address) instead of company equipment.
  bool get isIndividual {
    final s = source;
    if (s != null) return s.isIndividual;
    return equipment.isEmpty && contactName.isNotEmpty;
  }

  /// Ticket number formatted with at least 5 numeric digits on display.
  String get displayTicketNo => backend.formatTicketNo(ticketNo);

  /// Who / where the ticket is for: the company for equipment tickets, the
  /// contact person for individual ones.
  String get partyName => isIndividual ? contactName : companyName;

  /// Case-insensitive free-text match used by the task lists' search bars.
  bool matchesQuery(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return [
      title,
      equipment,
      companyName,
      assignee,
      clientName,
      ticketNo,
      displayTicketNo,
      lifecycleLabel,
      priority.label,
      contactName,
      contactPhone,
      address,
    ].any((f) => f.toLowerCase().contains(q));
  }

  bool get isBreakdown => callType == backend.CallType.breakdown;

  /// SLA deadline = createdAt + priority SLA (or explicit dueDate).
  DateTime get slaDeadline =>
      dueDate ?? createdAt.add(Duration(hours: priority.slaHours));

  bool get isClosed => status == TaskStatus.closed;
  bool get isDeleted => source?.deletedAt != null;

  /// True when no technician owns the ticket yet (raised but not accepted).
  bool get isUnassigned => !isClosed && (assignee.isEmpty || assignee == '-');

  /// Open and assigned to a technician but work hasn't started yet.
  /// Drives the "Assigned" group within the Open tab.
  bool get isAssignedNotStarted =>
      status == TaskStatus.open && hasAssignee && startedAt == null;

  /// A human label for the task's position in the lifecycle, used by the
  /// board grouping and the details timeline:
  /// Open -> Not Assigned -> Assigned -> In Progress -> Hold -> Closed.
  String get lifecycleLabel {
    switch (status) {
      case TaskStatus.closed:
        return 'Closed';
      case TaskStatus.hold:
        return 'Hold';
      case TaskStatus.inProgress:
        return 'In Progress';
      case TaskStatus.open:
        // Accepted/assigned tickets keep their Open status; only an explicit
        // status change moves them to In Progress / Completed.
        return 'Open';
    }
  }

  /// Whether the technician has submitted a resolution (work complete).
  bool get isResolved => resolvedAt != null || resolutionNotes != null;

  /// Minutes a technician has to accept an assigned ticket before it is
  /// considered stale and should be auto-reassigned.
  static const int acceptanceWindowMinutes = 5;

  bool get hasAssignee => assignee.isNotEmpty && assignee != '-';

  /// Accepted explicitly, or implicitly by starting / progressing the work.
  bool get isAccepted =>
      acceptedAt != null || startedAt != null || status != TaskStatus.open;

  /// Assigned to someone but they haven't accepted yet (still open).
  bool get isAwaitingAcceptance => !isClosed && hasAssignee && !isAccepted;

  /// Minutes an open ticket may sit with no Service Engineer before it shows
  /// in the queue's "Awaiting" tab.
  static const int unassignedWaitMinutes = 15;

  /// Hours a ticket may keep the same status before it shows in the queue's
  /// "Escalation" tab.
  static const int staleStatusHours = 6;

  /// Backend `closed`: the only state that never needs another move.
  bool get isFinal => serviceStatus == ServiceStatus.closed;

  /// Latest recorded status move. The backend keeps no timestamp for
  /// resuming from hold, so a resumed ticket counts from when it was put on
  /// hold.
  DateTime get statusChangedAt {
    final holds = source?.holdReasons ?? const <backend.HoldReason>[];
    final times = <DateTime?>[
      createdAt,
      assignedAt,
      acceptedAt,
      startedAt,
      resolvedAt,
      closedAt,
      for (final h in holds) ...[h.createdAt, h.updatedAt],
    ].whereType<DateTime>();
    return times.reduce((a, b) => a.isAfter(b) ? a : b);
  }

  /// Time since [statusChangedAt] (zero if in the future).
  Duration statusAge([DateTime? now]) {
    final d = (now ?? DateTime.now()).difference(statusChangedAt);
    return d.isNegative ? Duration.zero : d;
  }

  /// Open / hold / in progress with no status move for [staleStatusHours].
  bool isStatusStale([DateTime? now]) {
    final active = serviceStatus == ServiceStatus.open ||
        serviceStatus == ServiceStatus.hold ||
        serviceStatus == ServiceStatus.inProgress;
    return active && statusAge(now).inHours >= staleStatusHours;
  }

  /// Minutes an open ticket has had no Service Engineer (0 otherwise).
  int unassignedMinutes([DateTime? now]) {
    if (hasAssignee || serviceStatus != ServiceStatus.open) return 0;
    final mins = (now ?? DateTime.now()).difference(createdAt).inMinutes;
    return mins < 0 ? 0 : mins;
  }

  /// Ticket queue membership:
  /// - unassigned: open tickets with no Service Engineer assigned;
  /// - awaiting: open / hold / in progress with no status move for
  ///   [staleStatusHours] (6h);
  /// - assigned: any ticket with an engineer that isn't closed;
  /// - escalation: not closed and manually escalated.
  bool inQueueTab(QueueTab tab, [DateTime? now]) {
    switch (tab) {
      case QueueTab.unassigned:
        return serviceStatus == ServiceStatus.open && !hasAssignee;
      case QueueTab.awaiting:
        return isStatusStale(now);
      case QueueTab.assigned:
        return hasAssignee && !isFinal;
      case QueueTab.escalation:
        return !isFinal && escalated;
    }
  }

  /// When the current assignment started. Rows assigned before
  /// `assigned_at` was recorded fall back to the assignment row's update
  /// time, then to the ticket's creation.
  DateTime get assignedSince => assignedAt ?? source?.updatedAt ?? createdAt;

  /// Minutes elapsed since assignment while still unaccepted (0 if n/a).
  int pendingAcceptanceMinutes([DateTime? now]) {
    if (!isAwaitingAcceptance) return 0;
    final mins = (now ?? DateTime.now()).difference(assignedSince).inMinutes;
    return mins < 0 ? 0 : mins;
  }

  /// Assigned but not accepted past the acceptance window — a candidate for
  /// auto / manual reassignment.
  bool isAcceptanceOverdue([DateTime? now]) =>
      isAwaitingAcceptance &&
      pendingAcceptanceMinutes(now) >= acceptanceWindowMinutes;

  /// Overdue when past SLA deadline and not yet closed.
  bool isOverdue([DateTime? now]) {
    if (isClosed) return false;
    return (now ?? DateTime.now()).isAfter(slaDeadline);
  }

  /// Hours remaining to SLA (negative when overdue).
  int hoursToSla([DateTime? now]) {
    return slaDeadline.difference(now ?? DateTime.now()).inHours;
  }

  /// Latest update timestamp across creation, task edits, assignments, holds,
  /// work start, resolution, and closing.
  DateTime get lastUpdated {
    final candidates = <DateTime>[
      updatedAt,
      if (source?.updatedAt != null) source!.updatedAt!,
      if (source?.taskUpdatedAt != null) source!.taskUpdatedAt!,
      if (source?.createdAt != null) source!.createdAt!,
      if (createdAt.millisecondsSinceEpoch > 0) createdAt,
      if (assignedAt != null) assignedAt!,
      if (acceptedAt != null) acceptedAt!,
      if (startedAt != null) startedAt!,
      if (resolvedAt != null) resolvedAt!,
      if (closedAt != null) closedAt!,
      for (final h in source?.holdReasons ?? const []) ...[
        if (h.createdAt != null) h.createdAt!,
        if (h.updatedAt != null) h.updatedAt!,
      ],
    ];
    candidates.sort((a, b) => a.compareTo(b));
    return candidates.last;
  }

  /// Resolution time in hours for closed tasks.
  int? get resolutionHours => closedAt?.difference(createdAt).inHours;

  TaskItem copyWith({
    String? title,
    String? equipment,
    String? companyName,
    String? ticketNo,
    TaskStatus? status,
    TaskPriority? priority,
    ApprovalState? approval,
    String? assignee,
    String? managerName,
    String? clientName,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? assignedAt,
    DateTime? acceptedAt,
    DateTime? dueDate,
    DateTime? closedAt,
    bool? escalated,
    int? rating,
    String? feedback,
    List<String>? attachments,
    List<String>? screenshotUrls,
    String? imageUrl,
    String? resolutionNotes,
    DateTime? startedAt,
    DateTime? resolvedAt,
    String? contactName,
    String? contactPhone,
    String? address,
    String? branch,
    String? acceptedByName,
    int? acceptedById,
    String? acceptedByPhone,
    String? raisedByName,
    String? raisedByPhone,
    String? assignedByName,
    // Explicit null-outs (copyWith's ?? cannot clear a nullable field).
    bool clearAssignedAt = false,
    bool clearAcceptedAt = false,
    bool clearStartedAt = false,
    bool clearResolvedAt = false,
    bool clearResolutionNotes = false,
    bool clearClosedAt = false,
  }) {
    return TaskItem(
      id: id,
      title: title ?? this.title,
      equipment: equipment ?? this.equipment,
      companyName: companyName ?? this.companyName,
      ticketNo: ticketNo ?? this.ticketNo,
      status: status ?? this.status,
      priority: priority ?? this.priority,
      approval: approval ?? this.approval,
      assignee: assignee ?? this.assignee,
      managerName: managerName ?? this.managerName,
      clientName: clientName ?? this.clientName,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      assignedAt: clearAssignedAt ? null : (assignedAt ?? this.assignedAt),
      acceptedAt: clearAcceptedAt ? null : (acceptedAt ?? this.acceptedAt),
      dueDate: dueDate ?? this.dueDate,
      closedAt: clearClosedAt ? null : (closedAt ?? this.closedAt),
      escalated: escalated ?? this.escalated,
      rating: rating ?? this.rating,
      feedback: feedback ?? this.feedback,
      attachments: attachments ?? this.attachments,
      screenshotUrls: screenshotUrls ?? this.screenshotUrls,
      imageUrl: imageUrl ?? this.imageUrl,
      resolutionNotes: clearResolutionNotes
          ? null
          : (resolutionNotes ?? this.resolutionNotes),
      startedAt: clearStartedAt ? null : (startedAt ?? this.startedAt),
      resolvedAt: clearResolvedAt ? null : (resolvedAt ?? this.resolvedAt),
      contactName: contactName ?? this.contactName,
      contactPhone: contactPhone ?? this.contactPhone,
      address: address ?? this.address,
      branch: branch ?? this.branch,
      source: source,
      acceptedByName: acceptedByName ?? this.acceptedByName,
      acceptedById: acceptedById ?? this.acceptedById,
      acceptedByPhone: acceptedByPhone ?? this.acceptedByPhone,
      raisedByName: raisedByName ?? this.raisedByName,
      raisedByPhone: raisedByPhone ?? this.raisedByPhone,
      assignedByName: assignedByName ?? this.assignedByName,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'equipment': equipment,
        'companyName': companyName,
        'ticketNo': ticketNo,
        'status': status.key,
        'priority': priority.key,
        'approval': approval.key,
        'assignee': assignee,
        'managerName': managerName,
        'clientName': clientName,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'assignedAt': assignedAt?.toIso8601String(),
        'acceptedAt': acceptedAt?.toIso8601String(),
        'dueDate': dueDate?.toIso8601String(),
        'closedAt': closedAt?.toIso8601String(),
        'escalated': escalated,
        'rating': rating,
        'feedback': feedback,
        'attachments': attachments,
        'screenshotUrls': screenshotUrls,
        'imageUrl': imageUrl,
        'resolutionNotes': resolutionNotes,
        'startedAt': startedAt?.toIso8601String(),
        'resolvedAt': resolvedAt?.toIso8601String(),
        'contactName': contactName,
        'contactPhone': contactPhone,
        'address': address,
        'branch': branch,
        'acceptedByName': acceptedByName,
        'acceptedById': acceptedById,
        'acceptedByPhone': acceptedByPhone,
        'raisedByName': raisedByName,
        'raisedByPhone': raisedByPhone,
        'assignedByName': assignedByName,
      };

  factory TaskItem.fromJson(Map<String, dynamic> json) {
    DateTime? date(String key) => parseBackendDateTime(json[key]);
    final created =
        date('createdAt') ?? DateTime.fromMillisecondsSinceEpoch(0);
    return TaskItem(
      id: json['id'] as String,
      title: json['title'] as String? ?? '',
      equipment: json['equipment'] as String? ?? '',
      companyName: json['companyName'] as String? ?? '',
      ticketNo: json['ticketNo'] as String? ?? '',
      status: TaskStatusX.fromKey(json['status'] as String?),
      priority: TaskPriorityX.fromKey(json['priority'] as String?),
      approval: ApprovalStateX.fromKey(json['approval'] as String?),
      assignee: json['assignee'] as String? ?? '-',
      managerName: json['managerName'] as String? ?? '',
      clientName: json['clientName'] as String? ?? '',
      createdAt: created,
      updatedAt: date('updatedAt') ?? created,
      assignedAt: date('assignedAt'),
      acceptedAt: date('acceptedAt'),
      dueDate: date('dueDate'),
      closedAt: date('closedAt'),
      escalated: json['escalated'] as bool? ?? false,
      rating: json['rating'] as int?,
      feedback: json['feedback'] as String?,
      attachments:
          (json['attachments'] as List<dynamic>?)?.cast<String>() ?? const [],
      screenshotUrls:
          (json['screenshotUrls'] as List<dynamic>?)?.cast<String>() ?? const [],
      imageUrl: json['imageUrl'] as String? ?? 'assets/images/login_bg.webp',
      resolutionNotes: json['resolutionNotes'] as String?,
      startedAt: date('startedAt'),
      resolvedAt: date('resolvedAt'),
      contactName: json['contactName'] as String? ?? '',
      contactPhone: json['contactPhone'] as String? ?? '',
      address: json['address'] as String? ?? '',
      branch: json['branch'] as String? ?? '',
      acceptedByName: json['acceptedByName'] as String?,
      acceptedById: json['acceptedById'] as int?,
      acceptedByPhone: json['acceptedByPhone'] as String?,
      raisedByName: json['raisedByName'] as String?,
      raisedByPhone: json['raisedByPhone'] as String?,
      assignedByName: json['assignedByName'] as String?,
    );
  }
}

const Map<String, String> _branchLocationAliases = {
  'hyd': 'hyderabad',
  'hyderabad': 'hyderabad',
  'hyderbad': 'hyderabad',
  'blr': 'bangalore',
  'bangalore': 'bangalore',
  'bengaluru': 'bangalore',
  'bengalore': 'bangalore',
  'benglore': 'bangalore',
  'banglore': 'bangalore',
  'chn': 'chennai',
  'chennai': 'chennai',
  'madras': 'chennai',
  'mum': 'mumbai',
  'mumbai': 'mumbai',
  'bombay': 'mumbai',
  'pun': 'pune',
  'pune': 'pune',
  'del': 'delhi',
  'delhi': 'delhi',
  'new delhi': 'delhi',
};

/// Normalizes a branch or city name so aliases like `HYD` / `Hyderabad` or
/// `Bangalore` / `Bengaluru` / `Bengalore` / `BLR` compare identically.
String normalizeBranchLocationKey(String? raw) {
  final trimmed = (raw ?? '').trim().toLowerCase();
  if (trimmed.isEmpty) return '';
  final compact = trimmed.replaceAll(RegExp(r'[\s._-]+'), ' ').trim();
  return _branchLocationAliases[compact] ?? compact;
}

/// Extracts a canonical branch/city key from free-text location, address,
/// or notification text when it matches a known city alias or [knownBranches].
String extractKnownBranchKeyFromText(
  String? raw, {
  Iterable<String> knownBranches = const [],
}) {
  final text = (raw ?? '').trim();
  if (text.isEmpty) return '';
  final compact = normalizeBranchLocationKey(text);
  final normalizedKnown = <String>{
    for (final b in knownBranches)
      if (normalizeBranchLocationKey(b).isNotEmpty)
        normalizeBranchLocationKey(b),
  };
  if (_branchLocationAliases.containsValue(compact) ||
      normalizedKnown.contains(compact)) {
    return compact;
  }
  final lower = text.toLowerCase();
  final candidates = <MapEntry<String, String>>[
    for (final b in normalizedKnown) MapEntry(b, b),
    ..._branchLocationAliases.entries,
  ]..sort((a, b) => b.key.length.compareTo(a.key.length));

  String? bestKey;
  var bestIndex = -1;
  for (final entry in candidates) {
    final pattern = RegExp('\\b${RegExp.escape(entry.key)}\\b');
    final match = pattern.allMatches(lower).lastOrNull;
    if (match != null && match.start >= bestIndex) {
      if (match.start > bestIndex ||
          bestKey == null ||
          entry.key.length > bestKey.length) {
        bestIndex = match.start;
        bestKey = entry.value;
      }
    }
  }
  return bestKey ?? '';
}

/// Resolves a technician's canonical branch key from explicit `branchName`,
/// linked `companyBranches`, or known branch/city `location`.
String resolveUserBranchKey({
  String? branchName,
  String? location,
  Iterable<String> companyBranches = const [],
  Iterable<String> knownBranches = const [],
}) {
  final explicit = normalizeBranchLocationKey(branchName);
  if (explicit.isNotEmpty) return explicit;
  for (final b in companyBranches) {
    final key = normalizeBranchLocationKey(b);
    if (key.isNotEmpty) return key;
  }
  return extractKnownBranchKeyFromText(
    location,
    knownBranches: knownBranches,
  );
}
