import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../web/widgets/web_success_toast.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/data/evergreen_repository.dart';
import '../../../../core/utils/camera_capture.dart';
import '../../../../shared/providers/auth_state_provider.dart';
import '../../../auth/domain/models/user_model.dart';
import '../../../branches/data/branch_provider.dart';
import '../../data/task_provider.dart';
import '../../domain/models/task_item.dart';

const Color _green = Color(0xFF106220);
const Color _danger = Color(0xFFD32F2F);

/// Visual style of a task action button.
enum TaskButtonKind { filled, outline, danger }

/// Task card actions from the design, in display order.
enum TaskAction {
  serviceReport('Service Report', Icons.description_outlined),
  approve('Approve', Icons.check_circle_outline),
  reject('Reject', Icons.cancel_outlined),
  reassign('Reassign', Icons.swap_horiz_rounded),
  unassign('Unassign', Icons.person_remove_alt_1_outlined),
  assign('Assign', Icons.person_add_alt_1_outlined),
  priority('Priority', Icons.flag_outlined),
  status('Status', Icons.sync_alt_rounded),
  escalate('Escalate', Icons.trending_up_rounded),
  deescalate('De-escalate', Icons.trending_down_rounded),
  accept('Accept', Icons.task_alt_rounded),
  addScreenshot('Add Image', Icons.add_a_photo_outlined),
  complete('Complete Work', Icons.done_all_rounded),
  hold('Hold', Icons.pause_rounded),
  startWork('Start Work', Icons.play_arrow_rounded),
  resume('Resume', Icons.play_arrow_rounded),
  rate('Confirm & Rate', Icons.star_rounded),
  confirmWork('Confirm Work', Icons.verified_outlined),
  markCompleted('Mark Completed', Icons.done_rounded),
  closeTask('Close Task', Icons.lock_outline_rounded),
  delete('Delete', Icons.delete_outline);

  const TaskAction(this.label, this.icon);
  final String label;
  final IconData icon;
}

class TaskButton {
  final TaskAction action;
  final TaskButtonKind kind;
  const TaskButton(this.action, [this.kind = TaskButtonKind.outline]);
}

/// Overflow-menu entries on a task card.
enum TaskMenuItem { assign, status, edit, delete }

/// The design's role rules for the task card buttons:
/// - everyone: Service Report, in every phase
/// - admins and senior technicians: Approve / Reject incoming requests
/// - Super Admin (every tab) / Manager (active tasks): assign, unassign,
///   priority, status, escalate when overdue
/// - Senior Technician: assign / reassign while open
/// - the assigned technician: accept, start, hold, screenshots, complete
/// - client-side roles: confirm & rate completed work
/// - Super Admin, Manager, POC and Client Admin: mark completed / close once
///   an engineer is assigned
List<TaskButton> taskButtonsFor(TaskItem t, User? user) {
  final role = user?.role ?? UserRole.client;
  final isSuperAdmin = role == UserRole.superAdmin;
  final isManagerial = isSuperAdmin || role == UserRole.manager;
  final isMine = t.technicianId != null && t.technicianId == user?.backendId;
  final buttons = <TaskButton>[];
  void add(TaskAction a, [TaskButtonKind kind = TaskButtonKind.outline]) =>
      buttons.add(TaskButton(a, kind));

  add(TaskAction.serviceReport, TaskButtonKind.filled);

  // Deleted tasks are read-only: no assignment, priority, escalation,
  // completion, status change or close actions.
  if (t.isDeleted) {
    return buttons;
  }

  if ((isManagerial || role == UserRole.seniorTechnician) &&
      !t.isClosed &&
      t.approval == ApprovalState.requested) {
    add(TaskAction.approve, TaskButtonKind.filled);
    add(TaskAction.reject, TaskButtonKind.danger);
  }

  if (isSuperAdmin || isManagerial) {
    if (!t.isClosed) {
      if (t.hasAssignee) {
        add(TaskAction.reassign);
      } else {
        add(TaskAction.assign, TaskButtonKind.filled);
      }
    }
    // Priority and Change Status are hidden for closed tickets (all roles).
    if (!t.isClosed) {
      add(TaskAction.priority);
      add(TaskAction.status);
    }
    if (!t.escalated && !t.isClosed) {
      add(TaskAction.escalate, TaskButtonKind.danger);
    }
    if (t.escalated && !t.isClosed) {
      add(TaskAction.deescalate, TaskButtonKind.danger);
    }
  }

  // Client Admin and POC can also set priority on non-closed tasks.
  if ((role == UserRole.clientAdmin || role == UserRole.client) &&
      !t.isClosed) {
    add(TaskAction.priority);
  }

  // Technicians: claim open unassigned tickets, or progress their own.
  if (role.isTechnicianLevel && !t.isClosed) {
    if (t.isUnassigned && t.status == TaskStatus.open) {
      add(TaskAction.accept, TaskButtonKind.filled);
    } else if (isMine) {
      if (t.isAwaitingAcceptance) {
        add(TaskAction.accept, TaskButtonKind.filled);
      } else if (t.status == TaskStatus.inProgress) {
        add(TaskAction.addScreenshot);
        add(TaskAction.complete, TaskButtonKind.filled);
        add(TaskAction.hold);
      } else if (t.status == TaskStatus.hold) {
        add(TaskAction.resume, TaskButtonKind.filled);
      } else {
        add(TaskAction.startWork, TaskButtonKind.filled);
        add(TaskAction.hold);
      }
    }
    if (!t.escalated &&
        (isMine || (t.isUnassigned && t.status == TaskStatus.open))) {
      add(TaskAction.escalate, TaskButtonKind.danger);
    }
  }

  final isOwnClientTask =
      t.clientId != null && t.clientId == user?.backendId;
  // Client Admin, the POC who owns the task, EG Manager, and Super Admin
  // can leave a rating. Task details shows that rating to every role.
  final canRate = role == UserRole.superAdmin ||
      role == UserRole.manager ||
      role == UserRole.clientAdmin ||
      (role == UserRole.client && isOwnClientTask);
  final rates = canRate &&
      t.approval == ApprovalState.completed &&
      t.rating == null;
  if (rates) add(TaskAction.rate, TaskButtonKind.filled);

  // Confirm Work stays available after completion. Confirm & Rate is a
  // separate action and does not replace it.
  if (canConfirmWork(t, role, userId: user?.backendId)) {
    add(TaskAction.confirmWork, TaskButtonKind.filled);
  }

  if (canFinishTask(t, role, userId: user?.backendId)) {
    if (t.serviceStatus != ServiceStatus.completed) {
      add(TaskAction.markCompleted);
    }
    // Mobile: Mark Completed already stores Completed, so Close Task is hidden.
    // Website keeps it.
    if (kIsWeb &&
        !rates &&
        !canConfirmWork(t, role, userId: user?.backendId)) {
      add(TaskAction.closeTask, TaskButtonKind.filled);
    }
  }

  return buttons;
}

/// Super Admin, Manager, Client Admin, or the POC who created the task can
/// confirm work when a task is in the "completed" state (work done by
/// technician, awaiting confirmation). Moves the task from completed -> closed.
bool canConfirmWork(TaskItem t, UserRole role, {int? userId}) {
  // Only available when task is in "completed" state (work done, awaiting confirmation)
  if (t.serviceStatus != ServiceStatus.completed) return false;
  if (role == UserRole.superAdmin ||
      role == UserRole.manager ||
      role == UserRole.clientAdmin) {
    return true;
  }
  if (role == UserRole.client) {
    return userId != null && t.clientId != null && t.clientId == userId;
  }
  return false;
}

/// Super Admin, Manager, Client Admin, and the POC who created the task may
/// mark a ticket completed or close it once an engineer is assigned (the
/// backend also limits client-side roles to their own company).
bool canFinishTask(TaskItem t, UserRole role, {int? userId}) {
  if (!t.hasAssignee || t.serviceStatus == ServiceStatus.closed) return false;
  if (role == UserRole.superAdmin ||
      role == UserRole.manager ||
      role == UserRole.clientAdmin) {
    return true;
  }
  if (role == UserRole.client) {
    return userId != null && t.clientId != null && t.clientId == userId;
  }
  return false;
}

/// Asks to confirm marking [t] completed ([closing] false) or closing it,
/// with an optional note for the timeline. Null when cancelled.
Future<String?> askTaskFinishNote(
  BuildContext context,
  TaskItem t, {
  required bool closing,
  bool requireNote = false,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _FinishTaskDialog(task: t, closing: closing, requireNote: requireNote),
  );
}

class _FinishTaskDialog extends StatefulWidget {
  const _FinishTaskDialog({
    required this.task,
    required this.closing,
    this.requireNote = false,
  });

  final TaskItem task;
  final bool closing;
  final bool requireNote;

  @override
  State<_FinishTaskDialog> createState() => _FinishTaskDialogState();
}

class _FinishTaskDialogState extends State<_FinishTaskDialog> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.task;
    final verb = widget.closing ? 'Close' : 'Mark Completed';
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        widget.closing ? 'Close Task' : 'Mark Task Completed',
        style: const TextStyle(
          fontFamily: 'Montserrat',
          fontWeight: FontWeight.w700,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${widget.closing ? 'Close' : 'Mark completed'} "${t.title}" '
            '(Ticket ${t.displayTicketNo})? The POC, company manager and engineer '
            'will be notified.',
            style: const TextStyle(fontFamily: 'Montserrat', fontSize: 13.5),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const Key('finishNoteField'),
            controller: _note,
            minLines: 1,
            maxLines: 3,
            maxLength: 300,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: widget.requireNote ? 'Note (required)' : 'Note (optional)',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
      actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
      actions: [
        TaskDialogButtons([
          TaskDialogButton.cancel(onPressed: () => Navigator.pop(context)),
          TaskDialogButton(
            label: verb,
            onPressed: (widget.requireNote && _note.text.trim().isEmpty)
                ? null
                : () => Navigator.pop(context, _note.text.trim()),
          ),
        ]),
      ],
    );
  }
}

/// Just the actions of [taskButtonsFor].
List<TaskAction> taskActionsFor(TaskItem t, User? user) =>
    [for (final b in taskButtonsFor(t, user)) b.action];

/// Which overflow-menu items apply to [role].
List<TaskMenuItem> taskMenuFor(UserRole role) {
  final isManagerial = role == UserRole.superAdmin || role == UserRole.manager;
  return [
    if (isManagerial) TaskMenuItem.assign,
    if (isManagerial) TaskMenuItem.status,
    if (isManagerial) TaskMenuItem.edit,
    if (role == UserRole.superAdmin) TaskMenuItem.delete,
  ];
}

/// Task Details actions: every [taskButtonsFor] action (except the standalone
/// [TaskAction.addScreenshot] button, since images are attached in Work/Complete)
/// plus Delete for the roles whose task menu allows it.
List<TaskButton> taskDetailButtonsFor(TaskItem t, User? user) {
  final role = user?.role ?? UserRole.client;
  return [
    for (final b in taskButtonsFor(t, user))
      if (b.action != TaskAction.addScreenshot) b,
    if (taskMenuFor(role).contains(TaskMenuItem.delete) &&
        canDeleteTask(t) &&
        !t.isDeleted)
      const TaskButton(TaskAction.delete, TaskButtonKind.danger),
  ];
}

/// The backend only deletes tickets that are still open (raised or
/// assigned, work not started).
bool canDeleteTask(TaskItem t) => t.serviceStatus == ServiceStatus.open;

/// Only Super Admin may delete open tasks (EG Manager cannot delete anything).
bool canRoleDeleteTask(TaskItem t, UserRole role) =>
    role == UserRole.superAdmin && canDeleteTask(t);

/// Just the actions of [taskDetailButtonsFor].
List<TaskAction> taskDetailActionsFor(TaskItem t, User? user) =>
    [for (final b in taskDetailButtonsFor(t, user)) b.action];

/// Only Super Admin, Manager, Client Admin, and POC can change task priority.
bool canToggleTaskPriority(TaskItem t, UserRole role) {
  if (t.isDeleted || t.isClosed) return false;
  return role == UserRole.superAdmin ||
      role == UserRole.manager ||
      role == UserRole.clientAdmin ||
      role == UserRole.client;
}

/// Whether the board card shows Assign / Reassign for [role].
bool canAssignFromCard(TaskItem t, UserRole role) {
  if (t.isDeleted) return false;
  if (t.isClosed) return false;
  if (role == UserRole.superAdmin) return true;
  return role == UserRole.manager;
}

/// Technicians must open Task Details before accepting a ticket, so Task Board
/// cards and rows never expose a direct Accept button.
bool canAcceptFromCard(TaskItem t, User? user) => false;

/// Runs [action] behind a blocking spinner, then shows [success] or the
/// failure message. Returns whether it succeeded.
Future<bool> runTaskAction(
  BuildContext context,
  Future<void> Function() action, {
  required String success,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final messenger = ScaffoldMessenger.of(context);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    useRootNavigator: true,
    builder: (_) => const PopScope(
      canPop: false,
      child: Center(child: CircularProgressIndicator(color: Colors.white)),
    ),
  );
  try {
    await action();
    navigator.pop();
    if (context.mounted) {
      showSuccessToast(context, success, centered: true);
    } else {
      messenger.showSnackBar(
        SnackBar(
          content: Text(success, style: const TextStyle(color: Colors.white)),
          backgroundColor: _green,
        ),
      );
    }
    return true;
  } catch (e) {
    navigator.pop();
    if (context.mounted) {
      showSuccessToast(context, '$e', isError: true, centered: true);
    } else {
      messenger.showSnackBar(
        SnackBar(content: Text('$e'), backgroundColor: _danger),
      );
    }
    return false;
  }
}

/// Active technicians a ticket can be assigned to, with loading / error
/// states. A Senior Technician assigns to junior technicians only.
class TechnicianChoices extends ConsumerWidget {
  const TechnicianChoices({
    super.key,
    required this.builder,
    this.task,
    this.emptyText = 'No active Service Engineers available.',
  });

  final Widget Function(List<User> techs, List<TechnicianStats> stats) builder;
  final TaskItem? task;
  final String emptyText;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(techniciansProvider);
    final stats = ref.watch(technicianStatsProvider);
    final role = ref.watch(currentUserRoleProvider);
    if (!async.hasValue && async.isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Center(child: CircularProgressIndicator(color: _green)),
      );
    }
    if (!async.hasValue && async.hasError) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(
          children: [
            Text(
              '${async.error}',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Montserrat',
                color: Color(0xFF6B6B6B),
              ),
            ),
            TextButton(
              onPressed: () => ref.invalidate(techniciansProvider),
              child: const Text('Retry', style: TextStyle(color: _green)),
            ),
          ],
        ),
      );
    }
    final rawTechs = (async.value ?? const <User>[])
        .where((u) => u.isActive)
        .where(
          (u) =>
              role != UserRole.seniorTechnician ||
              (u.role.isTechnicianLevel && u.role != UserRole.seniorTechnician),
        )
        .toList();
    final knownBranches = ref.exists(branchesProvider)
        ? [
            for (final b
                in ref.watch(branchesProvider).valueOrNull ?? const <Never>[])
              b.name,
          ]
        : const <String>[];
    final targetTask = task;
    final taskBranchKey = targetTask?.resolveBranchKey(
          knownBranches: knownBranches,
        ) ??
        '';
    final List<User> techs;
    if (taskBranchKey.isEmpty) {
      techs = rawTechs;
    } else {
      final hasBranchedTech = rawTechs.any(
        (u) => resolveUserBranchKey(
          branchName: u.branchName,
          location: u.location,
          companyBranches: u.companies.map((c) => c.branchName),
          knownBranches: knownBranches,
        ).isNotEmpty,
      );
      techs = hasBranchedTech
          ? rawTechs
              .where(
                (u) =>
                    resolveUserBranchKey(
                      branchName: u.branchName,
                      location: u.location,
                      companyBranches: u.companies.map((c) => c.branchName),
                      knownBranches: knownBranches,
                    ) ==
                    taskBranchKey,
              )
              .toList()
          : rawTechs;
    }
    if (techs.isEmpty) {
      final branchLabel = targetTask?.branchName.trim().isNotEmpty == true
          ? targetTask!.branchName.trim()
          : taskBranchKey;
      final effectiveEmptyText = taskBranchKey.isNotEmpty &&
              emptyText == 'No active Service Engineers available.'
          ? 'No active Service Engineers available for $branchLabel.'
          : emptyText;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Text(
          effectiveEmptyText,
          style: const TextStyle(
            fontFamily: 'Montserrat',
            color: Color(0xFF6B6B6B),
          ),
        ),
      );
    }
    return builder(techs, stats);
  }
}

/// Stats for [tech], or zeros when they have no tickets yet.
TechnicianStats statsFor(User tech, List<TechnicianStats> stats) {
  for (final s in stats) {
    if (s.technicianId == tech.backendId) return s;
  }
  return TechnicianStats(
    name: tech.name,
    technicianId: tech.backendId,
    active: 0,
    completed: 0,
    avgResolutionHours: 0,
    avgRating: 0,
  );
}

/// Asks for a short reason (reject / disable). Returns null when cancelled.
Future<String?> askTaskReason(
  BuildContext context, {
  required String title,
  required String hint,
  required String confirmLabel,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _ReasonDialog(
      title: title,
      hint: hint,
      confirmLabel: confirmLabel,
    ),
  );
}

class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({
    required this.title,
    required this.hint,
    required this.confirmLabel,
  });

  final String title;
  final String hint;
  final String confirmLabel;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(
        widget.title,
        style: const TextStyle(
          fontFamily: 'Montserrat',
          fontWeight: FontWeight.w600,
        ),
      ),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLines: 3,
        style: const TextStyle(fontFamily: 'Montserrat', fontSize: 14),
        decoration: InputDecoration(
          hintText: widget.hint,
          filled: true,
          fillColor: Colors.grey.shade50,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Colors.grey.shade200),
          ),
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
      actions: [
        TaskDialogButtons([
          TaskDialogButton.cancel(onPressed: () => Navigator.pop(context)),
          TaskDialogButton(
            label: widget.confirmLabel,
            color: _danger,
            onPressed: () {
              final reason = _controller.text.trim();
              if (reason.isEmpty) return;
              Navigator.pop(context, reason);
            },
          ),
        ]),
      ],
    );
  }
}

/// Maximum length of a delete reason (matches the backend).
const int taskDeleteReasonMax = 500;

/// Red "Delete Task" dialog that requires a reason. Returns the trimmed
/// reason when confirmed, null when cancelled.
Future<String?> askTaskDeleteReason(BuildContext context, TaskItem t) {
  return showGeneralDialog<String>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Delete Task',
    barrierColor: Colors.black.withValues(alpha: 0.35),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (_, __, ___) => const SizedBox.shrink(),
    transitionBuilder: (ctx, anim, __, ___) {
      final curved = CurvedAnimation(
        parent: anim,
        curve: Curves.easeOutBack,
        reverseCurve: Curves.easeIn,
      );
      return BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: 3 * anim.value,
          sigmaY: 3 * anim.value,
        ),
        child: Opacity(
          opacity: anim.value.clamp(0.0, 1.0),
          child: Transform.scale(
            scale: 0.85 + 0.15 * curved.value,
            child: _DeleteTaskDialog(task: t),
          ),
        ),
      );
    },
  );
}

class _DeleteTaskDialog extends StatefulWidget {
  final TaskItem task;
  const _DeleteTaskDialog({required this.task});

  @override
  State<_DeleteTaskDialog> createState() => _DeleteTaskDialogState();
}

class _DeleteTaskDialogState extends State<_DeleteTaskDialog> {
  final _reason = TextEditingController();
  bool _showError = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _submit() {
    final reason = _reason.text.trim();
    if (reason.isEmpty) {
      setState(() => _showError = true);
      return;
    }
    Navigator.pop(context, reason);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.task;
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.only(
          left: 32,
          right: 32,
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Material(
          color: Colors.transparent,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: kIsWeb ? 640 : double.infinity,
            ),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(26),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33D32F2F),
                    blurRadius: 36,
                    offset: Offset(0, 14),
                  ),
                ],
              ),
              padding: const EdgeInsets.fromLTRB(
                kIsWeb ? 30 : 24,
                kIsWeb ? 28 : 26,
                kIsWeb ? 30 : 24,
                kIsWeb ? 26 : 22,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 62,
                    height: 62,
                    decoration: const BoxDecoration(
                      color: Color(0xFFFDE8E8),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.delete_outline,
                      color: _danger,
                      size: 30,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Delete Task',
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1F1F1F),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Delete "${t.title}" (Ticket ${t.displayTicketNo})?\n'
                    'The raiser, company manager and engineer will be notified.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 13.5,
                      height: 1.45,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF6B6B6B),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    key: const Key('deleteReasonField'),
                    controller: _reason,
                    autofocus: true,
                    minLines: 2,
                    maxLines: 4,
                    maxLength: taskDeleteReasonMax,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) {
                      if (_showError) setState(() => _showError = false);
                    },
                    style:
                        const TextStyle(fontFamily: 'Montserrat', fontSize: 14),
                    decoration: InputDecoration(
                      labelText: 'Reason for deleting *',
                      errorText: _showError ? 'Please enter a reason' : null,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 48,
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(context),
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: Color(0xFFD8D8D8)),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: const Text(
                              'Cancel',
                              style: TextStyle(
                                fontFamily: 'Montserrat',
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF545454),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: SizedBox(
                          height: 48,
                          child: ElevatedButton(
                            onPressed: _submit,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _danger,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: const Text(
                              'Delete',
                              style: TextStyle(
                                fontFamily: 'Montserrat',
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A dialog button in the Delete Task dialog's style. Labels shrink to fit
/// on one line instead of wrapping inside the button.
class TaskDialogButton extends StatelessWidget {
  const TaskDialogButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.color = _green,
    this.filled = true,
    this.borderColor,
  });

  /// The grey outlined Cancel button.
  const TaskDialogButton.cancel({super.key, required this.onPressed})
      : label = 'Cancel',
        icon = null,
        color = const Color(0xFF545454),
        filled = false,
        borderColor = const Color(0xFFD8D8D8);

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color color;
  final bool filled;

  /// Outline colour of an unfilled button; defaults to [color].
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final foreground = filled ? Colors.white : color;
    final content = FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: foreground),
            const SizedBox(width: 8),
          ],
          Text(
            label,
            maxLines: 1,
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 14,
              fontWeight: filled ? FontWeight.w700 : FontWeight.w600,
              color: foreground,
            ),
          ),
        ],
      ),
    );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
    );
    const padding = EdgeInsets.symmetric(horizontal: 10);
    return SizedBox(
      height: 48,
      child: filled
          ? ElevatedButton(
              onPressed: onPressed,
              style: ElevatedButton.styleFrom(
                backgroundColor: color,
                padding: padding,
                shape: shape,
              ),
              child: content,
            )
          : OutlinedButton(
              onPressed: onPressed,
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: borderColor ?? color),
                padding: padding,
                shape: shape,
              ),
              child: content,
            ),
    );
  }
}

/// [buttons] side by side with equal widths and a 12 px gap.
class TaskDialogButtons extends StatelessWidget {
  const TaskDialogButtons(this.buttons, {super.key});

  final List<Widget> buttons;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < buttons.length; i++) ...[
          if (i > 0) const SizedBox(width: 12),
          Expanded(child: buttons[i]),
        ],
      ],
    );
  }
}

/// Picks one image from [source] for preview and upload. On web, camera
/// capture uses the browser webcam ([captureWebPhoto]) instead of opening the
/// file gallery picker.
Future<XFile?> pickImageFrom(
  ImageSource source, {
  BuildContext? context,
}) async {
  final XFile? file;
  if (kIsWeb && source == ImageSource.camera && context != null) {
    file = await captureWebPhoto(context);
  } else {
    file = await ImagePicker().pickImage(source: source, imageQuality: 70);
  }
  if (file != null) {
    await validateUploadImageSize(file);
  }
  return file;
}

/// Asks for camera or gallery and returns the picked image.
Future<XFile?> pickTaskImage(BuildContext context) async {
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            margin: const EdgeInsets.only(top: 10, bottom: 4),
            width: 42,
            height: 4,
            decoration: BoxDecoration(
              color: const Color(0xFFDADADA),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.camera_alt, color: _green),
            title: const Text(
              'Camera',
              style: TextStyle(fontFamily: 'Montserrat'),
            ),
            onTap: () => Navigator.pop(ctx, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library, color: _green),
            title: const Text(
              'Gallery',
              style: TextStyle(fontFamily: 'Montserrat'),
            ),
            onTap: () => Navigator.pop(ctx, ImageSource.gallery),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (source == null || !context.mounted) return null;
  return pickImageFrom(source, context: context);
}

/// Thumbnail for a locally picked image.
Widget localImageThumb(XFile file, {double size = 72}) {
  final fallback = Container(
    width: size,
    height: size,
    color: Colors.grey.shade200,
    child: Icon(Icons.image, color: Colors.grey.shade400),
  );
  return ClipRRect(
    borderRadius: BorderRadius.circular(10),
    child: kIsWeb
        ? Image.network(
            file.path,
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => fallback,
          )
        : Image.file(
            File(file.path),
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => fallback,
          ),
  );
}

/// Network image for a stored backend file, asset paths otherwise.
Widget taskImage(
  String url, {
  BoxFit fit = BoxFit.cover,
  required Widget fallback,
}) {
  if (url.startsWith('http://') || url.startsWith('https://')) {
    return Image.network(url, fit: fit, errorBuilder: (_, __, ___) => fallback);
  }
  if (url.isEmpty) return fallback;
  return Image.asset(url, fit: fit, errorBuilder: (_, __, ___) => fallback);
}

/// "Edit Task" bottom sheet. Equipment tickets edit the title (equipment and
/// company are shown read-only); individual tickets also edit the contact
/// name, mobile number and address.
Future<void> showEditTaskSheet(
  BuildContext context,
  TaskItem t, {
  double bottomInset = 12,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _EditTaskSheet(
      task: t,
      bottomInset: bottomInset,
      parentContext: context,
    ),
  );
}

class _EditTaskSheet extends ConsumerStatefulWidget {
  const _EditTaskSheet({
    required this.task,
    required this.bottomInset,
    required this.parentContext,
  });

  final TaskItem task;
  final double bottomInset;
  final BuildContext parentContext;

  @override
  ConsumerState<_EditTaskSheet> createState() => _EditTaskSheetState();
}

class _EditTaskSheetState extends ConsumerState<_EditTaskSheet> {
  late final _title = TextEditingController(text: widget.task.title);
  late final _equipment = TextEditingController(text: widget.task.equipment);
  late final _company = TextEditingController(text: widget.task.companyName);
  late final _name = TextEditingController(text: widget.task.contactName);
  late final _phone = TextEditingController(text: widget.task.contactPhone);
  late final _address = TextEditingController(text: widget.task.address);

  @override
  void dispose() {
    for (final c in [_title, _equipment, _company, _name, _phone, _address]) {
      c.dispose();
    }
    super.dispose();
  }

  void _error(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: _danger),
    );
  }

  void _save() {
    final t = widget.task;
    final title = _title.text.trim();
    if (title.isEmpty) return _error('Title is required');
    String? companyName, name, phone, address;
    if (t.isIndividual) {
      companyName = _company.text.trim();
      name = _name.text.trim();
      phone = normalizeContactPhone(_phone.text);
      address = _address.text.trim();
      if (name.isEmpty) return _error('Person name is required');
      final phoneError = validateContactPhone(phone);
      if (phoneError != null) return _error(phoneError);
      if (address.isEmpty) return _error('Address is required');
      if (companyName == t.companyName) companyName = null;
      if (name == t.contactName) name = null;
      if (phone == t.contactPhone) phone = null;
      if (address == t.address) address = null;
    }
    final newTitle = title == t.title ? null : title;
    Navigator.pop(context);
    if (newTitle == null &&
        companyName == null &&
        name == null &&
        phone == null &&
        address == null) {
      return;
    }
    final actions = ref.read(taskActionsProvider);
    runTaskAction(
      widget.parentContext,
      () => actions.update(
        t,
        name: newTitle,
        companyName: companyName,
        contactName: name,
        contactPhone: phone,
        address: address,
      ),
      success: 'Task updated',
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.task;
    final keyboard = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding:
          EdgeInsets.fromLTRB(20, 8, 20, keyboard + widget.bottomInset + 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 10, bottom: 4),
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFDADADA),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Edit Task',
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            _field('Task title', _title),
            if (t.isIndividual) ...[
              const SizedBox(height: 12),
              _field('Person name', _name),
              const SizedBox(height: 12),
              _field('Company name', _company),
              const SizedBox(height: 12),
              _field(
                'Mobile number',
                _phone,
                keyboardType: TextInputType.phone,
              ),
              const SizedBox(height: 12),
              _field('Address', _address, maxLines: 3),
            ] else ...[
              const SizedBox(height: 12),
              _field('Equipment', _equipment, enabled: false),
              const SizedBox(height: 12),
              _field('Company', _company, enabled: false),
            ],
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF125420), _green],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  ),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: _green.withValues(alpha: 0.3),
                      blurRadius: 12,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: _save,
                    child: const Center(
                      child: Text(
                        'Save Changes',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(
    String label,
    TextEditingController c, {
    bool enabled = true,
    int maxLines = 1,
    TextInputType? keyboardType,
  }) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: Colors.grey.shade200),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontFamily: 'Montserrat',
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: Color(0xFF8A8A8A),
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: c,
          enabled: enabled,
          maxLines: maxLines,
          keyboardType: maxLines > 1 ? TextInputType.multiline : keyboardType,
          style: const TextStyle(fontFamily: 'Montserrat', fontSize: 14),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: Colors.grey.shade50,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            border: border,
            enabledBorder: border,
            disabledBorder: border,
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: _green, width: 1.4),
            ),
          ),
        ),
      ],
    );
  }
}

/// Opens a full-size swipeable/zoomable viewer for attached task images.
void showTaskImageViewer(
  BuildContext context,
  List<String> images, {
  int initial = 0,
}) {
  final valid = images.map((u) => u.trim()).where((u) => u.isNotEmpty).toList();
  if (valid.isEmpty) return;
  showDialog<void>(
    context: context,
    barrierColor: Colors.black87,
    builder: (_) => _TaskImageViewer(images: valid, initial: initial),
  );
}

class _TaskImageViewer extends StatefulWidget {
  final List<String> images;
  final int initial;

  const _TaskImageViewer({required this.images, this.initial = 0});

  @override
  State<_TaskImageViewer> createState() => _TaskImageViewerState();
}

class _TaskImageViewerState extends State<_TaskImageViewer> {
  late final PageController _page;
  late int _index;

  @override
  void initState() {
    super.initState();
    _index = widget.initial.clamp(0, widget.images.length - 1);
    _page = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  void _goTo(int next) {
    final target = next.clamp(0, widget.images.length - 1);
    if (target == _index) return;
    _page.animateToPage(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  Widget _navButton({
    required Key key,
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return Material(
      key: key,
      color: Colors.black.withValues(alpha: 0.62),
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, color: Colors.white, size: 28),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final hasMultiple = widget.images.length > 1;
    return Focus(
      autofocus: true,
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.arrowRight &&
            _index < widget.images.length - 1) {
          _goTo(_index + 1);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft && _index > 0) {
          _goTo(_index - 1);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          Navigator.of(context).pop();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: EdgeInsets.symmetric(
          horizontal: kIsWeb ? 48 : 12,
          vertical: kIsWeb ? 32 : 16,
        ),
        child: SizedBox(
          width: kIsWeb ? 860 : size.width,
          height: kIsWeb ? size.height * 0.82 : size.height * 0.88,
          child: Column(
            children: [
              Row(
                children: [
                  Text(
                    '${_index + 1} of ${widget.images.length}',
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, color: Colors.white),
                    tooltip: 'Close',
                  ),
                ],
              ),
              Expanded(
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    ScrollConfiguration(
                      behavior: const MaterialScrollBehavior().copyWith(
                        dragDevices: {
                          PointerDeviceKind.touch,
                          PointerDeviceKind.mouse,
                          PointerDeviceKind.trackpad,
                        },
                      ),
                      child: PageView.builder(
                        controller: _page,
                        itemCount: widget.images.length,
                        onPageChanged: (i) => setState(() => _index = i),
                        itemBuilder: (context, index) => InteractiveViewer(
                          child: Center(
                            child: Image.network(
                              mediaUrl(widget.images[index]),
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) => const Icon(
                                Icons.broken_image_outlined,
                                color: Colors.white70,
                                size: 48,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (hasMultiple && _index > 0)
                      Positioned(
                        left: 8,
                        child: _navButton(
                          key: const ValueKey('image-viewer-prev'),
                          icon: Icons.chevron_left_rounded,
                          tooltip: 'Previous image',
                          onPressed: () => _goTo(_index - 1),
                        ),
                      ),
                    if (hasMultiple && _index < widget.images.length - 1)
                      Positioned(
                        right: 8,
                        child: _navButton(
                          key: const ValueKey('image-viewer-next'),
                          icon: Icons.chevron_right_rounded,
                          tooltip: 'Next image',
                          onPressed: () => _goTo(_index + 1),
                        ),
                      ),
                  ],
                ),
              ),
              if (hasMultiple) ...[
                const SizedBox(height: 10),
                SizedBox(
                  height: 60,
                  child: Center(
                    child: ListView.separated(
                      shrinkWrap: true,
                      scrollDirection: Axis.horizontal,
                      itemCount: widget.images.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (context, i) {
                        final selected = i == _index;
                        return GestureDetector(
                          key: ValueKey('image-viewer-thumb-$i'),
                          onTap: () => _goTo(i),
                          child: MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: Container(
                              width: 60,
                              height: 60,
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(
                                color: const Color(0xFF1F2722),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: selected
                                      ? const Color(0xFF66BB6A)
                                      : Colors.white38,
                                  width: selected ? 2.5 : 1,
                                ),
                              ),
                              child: Image.network(
                                mediaUrl(widget.images[i]),
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => const Icon(
                                  Icons.image_outlined,
                                  color: Colors.white70,
                                  size: 24,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
