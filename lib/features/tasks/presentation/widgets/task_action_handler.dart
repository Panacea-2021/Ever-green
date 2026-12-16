import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:printing/printing.dart';

import '../../../../core/models/backend_models.dart' show HoldType;
import '../../../../shared/providers/auth_state_provider.dart';
import '../../../../web/widgets/web_success_toast.dart';
import '../../../auth/domain/models/user_model.dart';
import '../../data/service_report_service.dart';
import '../../data/task_provider.dart';
import '../../domain/models/task_event.dart';
import '../../domain/models/task_item.dart';
import 'task_workflow.dart';

const Color _green = Color(0xFF106220);

enum _ReportChoice { view, share, print }

/// Runs the role-based task actions (sheets, dialogs and backend calls) for a
/// screen. Shared by the Task Board card buttons and the Task Details actions.
class TaskActionHandler {
  TaskActionHandler(this.context, this.ref, {this.bottomInset = 12});

  final BuildContext context;
  final WidgetRef ref;

  /// Extra bottom padding for sheets (e.g. the bottom nav overhang).
  final double bottomInset;

  TaskActions get _actions => ref.read(taskActionsProvider);

  /// Dispatches [action] for [t]. [onDeleted] runs after a successful delete.
  Future<void> run(
    TaskItem t,
    TaskAction action, {
    VoidCallback? onDeleted,
  }) async {
    switch (action) {
      case TaskAction.serviceReport:
        await serviceReport(t);
      case TaskAction.approve:
        await runTaskAction(
          context,
          () => _actions.approveRequest(t),
          success: '${t.title} approved',
        );
      case TaskAction.reject:
        await _reject(t);
      case TaskAction.reassign:
        await assign(t, reassign: true);
      case TaskAction.unassign:
        await runTaskAction(
          context,
          () => _actions.unassign(t),
          success: '${t.title} returned to the unassigned queue',
        );
      case TaskAction.assign:
        await assign(t);
      case TaskAction.priority:
        await _prioritySheet(t);
      case TaskAction.status:
        await _statusSheet(t);
      case TaskAction.escalate:
        await _escalateSheet(t);
        break;
      case TaskAction.deescalate:
        await runTaskAction(
          context,
          () => _actions.deescalate(t),
          success: '${t.title} de-escalated',
        );
      case TaskAction.accept:
        await runTaskAction(
          context,
          () => _actions.accept(t),
          success: 'You accepted "${t.title}"',
        );
      case TaskAction.addScreenshot:
        await _addScreenshot(t);
      case TaskAction.complete:
        await _resolutionSheet(t);
      case TaskAction.hold:
        await _holdSheet(t);
      case TaskAction.startWork:
        await runTaskAction(
          context,
          () => _actions.startWork(t),
          success: 'Work started on "${t.title}"',
        );
      case TaskAction.rate:
        await _rateSheet(t);
      case TaskAction.confirmWork:
        await _confirmWorkDialog(t);
      case TaskAction.markCompleted:
      case TaskAction.closeTask:
        final closing = action == TaskAction.closeTask;
        final role = ref.read(currentUserRoleProvider);
        final isManagerial =
            role == UserRole.superAdmin || role == UserRole.manager;
        final note = await askTaskFinishNote(
          context,
          t,
          closing: closing,
          requireNote: closing && isManagerial,
        );
        if (note == null || !context.mounted) return;
        await runTaskAction(
          context,
          () => _actions.setStatus(
            t,
            closing && kIsWeb ? ServiceStatus.closed : ServiceStatus.completed,
            note: note,
          ),
          success: closing && kIsWeb
              ? '${t.title} closed'
              : '${t.title} moved to completed',
        );
      case TaskAction.delete:
        if (ref.read(currentUserRoleProvider) != UserRole.superAdmin) {
          _snack('Only Super Admin can delete tasks');
          return;
        }
        final reason = await askTaskDeleteReason(context, t);
        if (reason == null || !context.mounted) return;
        final deleted = await runTaskAction(
          context,
          () => _actions.delete(t, reason),
          success: 'Task deleted',
        );
        if (deleted) onDeleted?.call();
    }
  }

  /// Star toggle: high / critical -> medium, anything else -> high.
  Future<void> togglePriority(TaskItem t) {
    final isHigh =
        t.priority == TaskPriority.high || t.priority == TaskPriority.critical;
    final next = isHigh ? TaskPriority.medium : TaskPriority.high;
    return runTaskAction(
      context,
      () => _actions.update(t, priority: next),
      success: 'Priority -> ${next.label}',
    );
  }

  /// Shows a priority picker dialog/sheet allowing selection of all 4 priority levels.
  Future<void> showPriorityPicker(BuildContext ctx, TaskItem t) async {
    await _prioritySheet(t);
  }

  // ---- Service report ----

  /// "Service Report" dialog: View opens the report directly in-app, Share
  /// opens the share sheet, Print opens the system print / preview dialog.
  Future<void> serviceReport(TaskItem t) async {
    final choice = kIsWeb
        ? await showDialog<_ReportChoice>(
            context: context,
            barrierColor: Colors.black.withValues(alpha: 0.4),
            builder: (_) => _WebReportDialog(title: t.title),
          )
        : await showDialog<_ReportChoice>(
            context: context,
            builder: (ctx) => AlertDialog(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),),
              title: const Text(
                'Service Report',
                style: TextStyle(
                    fontFamily: 'Montserrat', fontWeight: FontWeight.w600,),
              ),
              content: Text(
                'Generate service report for "${t.title}"?',
                style: const TextStyle(fontFamily: 'Montserrat'),
              ),
              actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
              actions: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: TaskDialogButton(
                        label: 'View',
                        icon: Icons.visibility_outlined,
                        onPressed: () =>
                            Navigator.pop(ctx, _ReportChoice.view),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TaskDialogButtons([
                      TaskDialogButton(
                        label: 'Share',
                        icon: Icons.share_outlined,
                        filled: false,
                        onPressed: () =>
                            Navigator.pop(ctx, _ReportChoice.share),
                      ),
                      TaskDialogButton(
                        label: 'Print',
                        icon: Icons.print_outlined,
                        filled: false,
                        onPressed: () =>
                            Navigator.pop(ctx, _ReportChoice.print),
                      ),
                    ]),
                    const SizedBox(height: 4),
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text(
                        'Cancel',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF545454),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
    if (choice == null || !context.mounted) return;
    await _runReport(t, choice: choice);
  }

  /// Fetches the backend PDF for admins, or builds the local PDF otherwise.
  Future<Uint8List> _loadReportBytes(TaskItem t) async {
    final role = ref.read(currentUserRoleProvider);
    Uint8List? bytes;
    if (role == UserRole.superAdmin || role == UserRole.manager) {
      try {
        bytes = await _actions.serviceReportPdf(t);
      } catch (_) {
        bytes = null;
      }
    }
    if (bytes != null) return bytes;
    var events = const <TaskEvent>[];
    var localScreenshots = <({String name, Uint8List bytes})>[];
    if (t.taskId > 0) {
      try {
        events = await ref.read(taskTimelineProvider(t.taskId).future);
      } catch (_) {}
    }
    final staged = ref.read(pendingScreenshotsProvider)[t.id] ?? const [];
    for (final file in staged) {
      try {
        final fileBytes = await file.readAsBytes();
        if (fileBytes.isNotEmpty) {
          localScreenshots.add((
            name: file.name.isEmpty ? 'screenshot.png' : file.name,
            bytes: fileBytes,
          ));
        }
      } catch (_) {}
    }
    return ServiceReportService.build(
      t,
      events: events,
      localScreenshots: localScreenshots,
    );
  }

  /// Admins get the backend-generated report; everyone else (and admins when
  /// the backend cannot produce one) gets the locally rendered report.
  Future<void> _runReport(TaskItem t, {required _ReportChoice choice}) async {
    if (choice == _ReportChoice.view) {
      if (!context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _ServiceReportViewerScreen(
            title: t.ticketNo.isNotEmpty
                ? 'Service Report • ${t.ticketNo}'
                : 'Service Report',
            fileName: ServiceReportService.fileName(t),
            loadPdf: () => _loadReportBytes(t),
          ),
        ),
      );
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    try {
      final bytes = await _loadReportBytes(t);
      if (choice == _ReportChoice.share) {
        await ServiceReportService.share(t, bytes: bytes);
      } else {
        await ServiceReportService.open(t, bytes: bytes);
      }
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not generate report'),
          backgroundColor: Color(0xFFD32F2F),
        ),
      );
    }
  }

  // ---- Assign ----

  /// Service Engineer picker; busy engineers need a confirmation.
  Future<void> assign(TaskItem t, {bool reassign = false}) async {
    Widget technicianChoices(BuildContext ctx) => TechnicianChoices(
          builder: (techs, stats) => Column(
            children: [
              for (final tech in techs)
                _technicianTile(ctx, tech, statsFor(tech, stats)),
            ],
          ),
        );

    final title =
        reassign ? 'Reassign Service Engineer' : 'Assign to Service Engineer';
    final picked = kIsWeb
        ? await _pickSheet<(User, TechnicianStats)>(
            title: title,
            width: 620,
            maxWidth: 620,
            maxHeight: 640,
            tiles: (ctx) => [
              if (reassign && t.hasAssignee)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Currently: ${t.assignee}',
                      style: const TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF6B6B6B),
                      ),
                    ),
                  ),
                ),
              technicianChoices(ctx),
            ],
          )
        : await showModalBottomSheet<(User, TechnicianStats)>(
            context: context,
            backgroundColor: Colors.white,
            isScrollControlled: true,
            useSafeArea: true,
            shape: _sheetShape,
            builder: (ctx) => ListView(
              shrinkWrap: true,
              padding: EdgeInsets.fromLTRB(20, 20, 20, _inset(ctx) + 8),
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (reassign && t.hasAssignee) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Currently: ${t.assignee}',
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF6B6B6B),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                technicianChoices(ctx),
              ],
            ),
          );
    if (picked == null || !context.mounted) return;
    final (tech, s) = picked;
    if (s.isOverloaded) {
      final ok = await _confirmOverload(tech.name, s.active);
      if (ok != true || !context.mounted) return;
    }
    await runTaskAction(
      context,
      () => _actions.assign(t, tech.backendId),
      success: reassign && t.hasAssignee
          ? 'Reassigned to ${tech.name}'
          : 'Assigned to ${tech.name}',
    );
  }

  Widget _technicianTile(BuildContext ctx, User tech, TechnicianStats s) {
    final overloaded = s.isOverloaded;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: const Color(0xFFEBF0EA),
        child: Text(
          tech.name.isNotEmpty ? tech.name[0] : '?',
          style: const TextStyle(color: _green),
        ),
      ),
      title: Text(tech.name, style: const TextStyle(fontFamily: 'Montserrat')),
      subtitle: Text(
        '${s.active} active task(s)',
        style: TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 12,
          color: overloaded ? const Color(0xFFD32F2F) : const Color(0xFF6B6B6B),
        ),
      ),
      trailing: overloaded
          ? const Text(
              'Busy',
              style: TextStyle(
                fontFamily: 'Montserrat',
                color: Color(0xFFD32F2F),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            )
          : const Icon(Icons.chevron_right),
      onTap: () => Navigator.pop(ctx, (tech, s)),
    );
  }

  Future<bool?> _confirmOverload(String name, int active) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Service Engineer is busy',
          style:
              TextStyle(fontFamily: 'Montserrat', fontWeight: FontWeight.w600),
        ),
        content: Text(
          '$name already has $active active tasks. Assign anyway?',
          style: const TextStyle(fontFamily: 'Montserrat'),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        actions: [
          TaskDialogButtons([
            TaskDialogButton.cancel(onPressed: () => Navigator.pop(ctx, false)),
            TaskDialogButton(
              label: 'Assign anyway',
              onPressed: () => Navigator.pop(ctx, true),
            ),
          ]),
        ],
      ),
    );
  }

  // ---- Workflow sheets ----

  Future<void> _reject(TaskItem t) async {
    final reason = await askTaskReason(
      context,
      title: 'Reject request',
      hint: 'Reason for rejecting',
      confirmLabel: 'Reject',
    );
    if (reason == null || !context.mounted) return;
    await runTaskAction(
      context,
      () => _actions.rejectRequest(t, reason: reason),
      success: '${t.title} rejected',
    );
  }

  Future<XFile?> _pickTaskImage() async {
    try {
      final picker = ImagePicker();
      return await picker.pickImage(source: ImageSource.gallery, imageQuality: 85);
    } catch (e) {
      if (context.mounted) _snack('Could not open image picker: $e');
      return null;
    }
  }

  Future<XFile?> _pickAndConfirmScreenshot({required String title}) async {
    final picked = await _pickTaskImage();
    if (picked == null || !context.mounted) return null;
    final bytes = await picked.readAsBytes();
    if (!context.mounted) return null;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(title, style: const TextStyle(fontFamily: 'Montserrat', fontWeight: FontWeight.w700, fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.memory(bytes, height: 180, width: double.infinity, fit: BoxFit.contain),
            ),
            const SizedBox(height: 8),
            Text(picked.name, style: const TextStyle(fontFamily: 'Montserrat', fontSize: 12, color: Color(0xFF808080))),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: _green, foregroundColor: Colors.white),
            child: const Text('Upload'),
          ),
        ],
      ),
    );
    if (confirmed != true) return null;
    return picked;
  }

  /// Start Work flow: prompt for screenshot (Add Screenshot), upload it to the
  /// task so it is saved/persisted, then start work.
  Future<void> _startWorkWithScreenshot(TaskItem t) async {
    final picked = await _pickAndConfirmScreenshot(title: 'Add Screenshot');
    if (!context.mounted) return;
    if (picked != null) {
      final role = ref.read(currentUserRoleProvider);
      final canUpdateTask = role == UserRole.superAdmin || role == UserRole.manager;
      if (canUpdateTask) {
        final uploaded = await runTaskAction(
          context,
          () => _actions.update(t, imageFiles: [picked]),
          success: 'Screenshot uploaded successfully.',
        );
        if (!uploaded || !context.mounted) return;
      } else {
        // Technicians/Client Admin cannot call user/updateTask (backend rejects
        // "can't update task"). Stage locally; uploaded on Complete Work via the
        // existing updateTaskFeedback flow.
        final notifier = ref.read(pendingScreenshotsProvider.notifier);
        final list = [...?notifier.state[t.id], picked];
        notifier.state = {...notifier.state, t.id: list};
        _snack('Screenshot selected. It will be uploaded when work is submitted.');
      }
    }
    await runTaskAction(
      context,
      () => _actions.startWork(t),
      success: 'Work started on "${t.title}"',
    );
  }

  /// Picks a screenshot and uploads it to the task immediately so it is saved.
  Future<void> _addScreenshot(TaskItem t) async {
    final picked = await _pickAndConfirmScreenshot(title: 'Add Screenshot');
    if (picked == null || !context.mounted) return;
    final role = ref.read(currentUserRoleProvider);
    final canUpdateTask = role == UserRole.superAdmin || role == UserRole.manager;
    if (canUpdateTask) {
      await runTaskAction(
        context,
        () => _actions.update(t, imageFiles: [picked]),
        success: 'Screenshot uploaded successfully.',
      );
      return;
    }
    // Technicians/Client Admin cannot call user/updateTask (backend rejects
    // "can't update task"). Stage locally; uploaded on Complete Work via the
    // existing updateTaskFeedback flow.
    final notifier = ref.read(pendingScreenshotsProvider.notifier);
    final list = [...?notifier.state[t.id], picked];
    notifier.state = {...notifier.state, t.id: list};
    _snack('Screenshot selected. It will be uploaded when work is submitted.');
  }

  /// Hold needs a reason on the backend: pick one of its hold types and optional reason.
  Future<void> _holdSheet(TaskItem t) async {
    // Show a dialog/sheet with hold type selection AND a reason text field
    HoldType? selectedType;
    final reasonController = TextEditingController();
    
    final result = await (kIsWeb
        ? showDialog<(HoldType, String)>(
            context: context,
            barrierColor: Colors.black.withValues(alpha: 0.4),
            builder: (ctx) => StatefulBuilder(
              builder: (ctx, setDialogState) => Dialog(
                backgroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420, maxHeight: 520),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 18, 12, 10),
                        child: Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Hold Task',
                                style: TextStyle(
                                  fontFamily: 'Montserrat',
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: () => Navigator.pop(ctx),
                              icon: const Icon(Icons.close, color: Color(0xFF8A988E)),
                              tooltip: 'Close',
                            ),
                          ],
                        ),
                      ),
                      const Divider(height: 1),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                        child: Text(
                          'Select hold reason type:',
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey.shade700,
                          ),
                        ),
                      ),
                      for (final h in HoldType.values)
                        RadioListTile<HoldType>(
                          value: h,
                          groupValue: selectedType,
                          onChanged: (val) => setDialogState(() => selectedType = val),
                          activeColor: _green,
                          title: Text(h.label, style: _tileStyle(selectedType == h)),
                          secondary: Icon(
                            switch (h) {
                              HoldType.spareRequired => Icons.build_circle_outlined,
                              HoldType.expertServiceRequired => Icons.engineering_outlined,
                              HoldType.others => Icons.more_horiz,
                            },
                            color: selectedType == h ? _green : const Color(0xFF9A9A9A),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                        child: Text(
                          'Additional details (optional):',
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey.shade700,
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                        child: TextField(
                          controller: reasonController,
                          maxLines: 3,
                          maxLength: 300,
                          textCapitalization: TextCapitalization.sentences,
                          style: const TextStyle(fontFamily: 'Montserrat', fontSize: 14),
                          decoration: InputDecoration(
                            hintText: 'Enter reason for hold...',
                            filled: true,
                            fillColor: Colors.grey.shade50,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: Colors.grey.shade200),
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                        child: SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: ElevatedButton(
                            onPressed: selectedType == null
                                ? null
                                : () => Navigator.pop(ctx, (selectedType!, reasonController.text.trim())),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _green,
                              disabledBackgroundColor: Colors.grey.shade300,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: const Text(
                              'Hold Task',
                              style: TextStyle(
                                fontFamily: 'Montserrat',
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          )
        : showModalBottomSheet<(HoldType, String)>(
            context: context,
            backgroundColor: Colors.white,
            isScrollControlled: true,
            useSafeArea: true,
            shape: _sheetShape,
            builder: (_) => StatefulBuilder(
              builder: (ctx, setSheetState) => Padding(
                padding: EdgeInsets.fromLTRB(20, 20, 20, _inset(ctx) + 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Hold Task',
                      style: TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Select reason type and add details',
                      style: TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 12.5,
                        color: Colors.grey.shade600,
                      ),
                    ),
                    const SizedBox(height: 14),
                    for (final h in HoldType.values)
                      RadioListTile<HoldType>(
                        value: h,
                        groupValue: selectedType,
                        onChanged: (val) => setSheetState(() => selectedType = val),
                        activeColor: _green,
                        contentPadding: EdgeInsets.zero,
                        title: Text(h.label, style: _tileStyle(selectedType == h)),
                        secondary: Icon(
                          switch (h) {
                            HoldType.spareRequired => Icons.build_circle_outlined,
                            HoldType.expertServiceRequired => Icons.engineering_outlined,
                            HoldType.others => Icons.more_horiz,
                          },
                          color: selectedType == h ? _green : const Color(0xFF9A9A9A),
                        ),
                      ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: reasonController,
                      maxLines: 3,
                      maxLength: 300,
                      textCapitalization: TextCapitalization.sentences,
                      style: const TextStyle(fontFamily: 'Montserrat', fontSize: 14),
                      decoration: InputDecoration(
                        labelText: 'Additional details (optional)',
                        hintText: 'Enter reason for hold...',
                        filled: true,
                        fillColor: Colors.grey.shade50,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: Colors.grey.shade200),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        onPressed: selectedType == null
                            ? null
                            : () => Navigator.pop(ctx, (selectedType!, reasonController.text.trim())),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _green,
                          disabledBackgroundColor: Colors.grey.shade300,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text(
                          'Hold Task',
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ));
    
    if (result == null || !context.mounted) return;
    final (type, reason) = result;
    await runTaskAction(
      context,
      () => _actions.hold(t, type: type, reason: reason ?? ''),
      success: 'Status -> ${TaskStatus.hold.label}',
    );
  }

  /// Escalate task with a reason - shows dialog to enter escalation reason.
  Future<void> _escalateSheet(TaskItem t) async {
    final reasonController = TextEditingController(
      text: t.isOverdue() ? 'Overdue by ${-t.hoursToSla()}h (SLA)' : '',
    );
    
    final reason = kIsWeb
        ? await showDialog<String>(
            context: context,
            barrierColor: Colors.black.withValues(alpha: 0.4),
            builder: (ctx) => Dialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: const Color(0xFFD32F2F).withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.priority_high,
                              color: Color(0xFFD32F2F),
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: 14),
                          const Expanded(
                            child: Text(
                              'Escalate Task',
                              style: TextStyle(
                                fontFamily: 'Montserrat',
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(ctx),
                            icon: const Icon(Icons.close, color: Color(0xFF8A988E)),
                            tooltip: 'Close',
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'This task will be escalated to the Manager. Please provide a reason for escalation.',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 13.5,
                          height: 1.5,
                          color: Colors.grey.shade700,
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: reasonController,
                        maxLines: 3,
                        maxLength: 300,
                        textCapitalization: TextCapitalization.sentences,
                        style: const TextStyle(fontFamily: 'Montserrat', fontSize: 14),
                        decoration: InputDecoration(
                          labelText: 'Escalation Reason',
                          hintText: 'Enter reason for escalation...',
                          filled: true,
                          fillColor: Colors.grey.shade50,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: Colors.grey.shade200),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(ctx),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                side: BorderSide(color: Colors.grey.shade400),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: const Text(
                                'Cancel',
                                style: TextStyle(
                                  fontFamily: 'Montserrat',
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF545454),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () {
                                final text = reasonController.text.trim();
                                if (text.isEmpty) {
                                  ScaffoldMessenger.of(ctx).showSnackBar(
                                    const SnackBar(
                                      content: Text('Please provide an escalation reason'),
                                      backgroundColor: Color(0xFFD32F2F),
                                    ),
                                  );
                                  return;
                                }
                                Navigator.pop(ctx, text);
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFD32F2F),
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: const Text(
                                'Escalate',
                                style: TextStyle(
                                  fontFamily: 'Montserrat',
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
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
          )
        : await showModalBottomSheet<String>(
            context: context,
            backgroundColor: Colors.white,
            isScrollControlled: true,
            useSafeArea: true,
            shape: _sheetShape,
            builder: (ctx) => Padding(
              padding: EdgeInsets.fromLTRB(20, 20, 20, _inset(ctx) + 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: const Color(0xFFD32F2F).withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.priority_high,
                          color: Color(0xFFD32F2F),
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Text(
                        'Escalate Task',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'This task will be escalated to the Manager.',
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 12.5,
                      color: Colors.grey.shade600,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: reasonController,
                    maxLines: 3,
                    maxLength: 300,
                    textCapitalization: TextCapitalization.sentences,
                    style: const TextStyle(fontFamily: 'Montserrat', fontSize: 14),
                    decoration: InputDecoration(
                      labelText: 'Escalation Reason',
                      hintText: 'Enter reason for escalation...',
                      filled: true,
                      fillColor: Colors.grey.shade50,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: Colors.grey.shade200),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      onPressed: () {
                        final text = reasonController.text.trim();
                        if (text.isEmpty) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(
                              content: Text('Please provide an escalation reason'),
                              backgroundColor: Color(0xFFD32F2F),
                            ),
                          );
                          return;
                        }
                        Navigator.pop(ctx, text);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFD32F2F),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text(
                        'Escalate',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
    
    if (reason == null || reason.isEmpty || !context.mounted) return;
    await runTaskAction(
      context,
      () => _actions.escalate(t, reason: reason),
      success: '${t.title} escalated to Manager',
    );
  }

  /// Status change (Super Admin / Manager): any lifecycle stage, including
  /// reopening a closed task.
  /// Note: Prevents backward transitions from hold/inProgress to open.
  Future<void> _statusSheet(TaskItem t) async {
    // Determine which statuses are allowed based on current status
    // Open -> can go anywhere
    // Hold -> can go to inProgress or closed, NOT back to open
    // InProgress -> can go to hold or closed, NOT back to open
    // Closed -> can reopen (special case for admins)
    final allowedStatuses = <TaskStatus>[];
    for (final s in TaskStatus.values) {
      // Allow selecting current status (shows as checked)
      if (s == t.status) {
        allowedStatuses.add(s);
        continue;
      }
      // Check if transition is allowed
      if (t.status == TaskStatus.hold || t.status == TaskStatus.inProgress) {
        // From hold or inProgress, cannot go back to open
        if (s == TaskStatus.open) continue;
      }
      allowedStatuses.add(s);
    }
    
    final s = await _pickSheet<TaskStatus>(
      title: 'Change status',
      tiles: (ctx) => [
        for (final s in allowedStatuses)
          ListTile(
            leading: Icon(
              _statusIcon(s),
              color: s == t.status ? _green : const Color(0xFF9A9A9A),
            ),
            title: Text(s.label, style: _tileStyle(s == t.status)),
            trailing: s == t.status
                ? const Icon(Icons.check, color: _green, size: 18)
                : null,
            onTap: () => Navigator.pop(ctx, s),
          ),
      ],
    );
    if (s == null || s == t.status || !context.mounted) return;
    switch (s) {
      case TaskStatus.hold:
        await _holdSheet(t);
      case TaskStatus.inProgress:
        await runTaskAction(
          context,
          () => _actions.startWork(t),
          success: 'Status -> ${s.label}',
        );
      case TaskStatus.open:
        await runTaskAction(
          context,
          () => _actions.setStatus(t, ServiceStatus.open),
          success: t.isClosed ? '${t.title} reopened' : 'Status -> ${s.label}',
        );
      case TaskStatus.closed:
        await runTaskAction(
          context,
          () => _actions.setStatus(
            t,
            kIsWeb ? ServiceStatus.closed : ServiceStatus.completed,
          ),
          success: kIsWeb ? 'Status -> ${s.label}' : 'Status -> Completed',
        );
    }
  }

  Future<void> _prioritySheet(TaskItem t) async {
    final p = await _pickSheet<TaskPriority>(
      title: 'Set priority',
      tiles: (ctx) => [
        for (final p in TaskPriority.values)
          ListTile(
            leading: Icon(Icons.flag, color: _priorityColor(p)),
            title: Text(
              '${p.label}  (SLA ${p.slaHours}h)',
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontWeight: FontWeight.w600,
              ),
            ),
            onTap: () => Navigator.pop(ctx, p),
          ),
      ],
    );
    if (p == null || !context.mounted) return;
    await runTaskAction(
      context,
      () => _actions.update(t, priority: p),
      success: 'Priority -> ${p.label}',
    );
  }

  /// Work-done notes plus screenshots; on submit the work report is sent and
  /// the task is completed (pending client confirmation / rating).
  Future<void> _resolutionSheet(TaskItem t) async {
    final notesController =
        TextEditingController(text: t.resolutionNotes ?? '');
    final notes = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: _sheetShape,
      builder: (_) => Consumer(
        builder: (ctx, sheetRef, _) {
          final pending =
              sheetRef.watch(pendingScreenshotsProvider)[t.id] ?? const [];
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 20, 20, _inset(ctx) + 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Complete work',
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Describe the work done. The POC will see this.',
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 12.5,
                    color: Colors.grey.shade600,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: notesController,
                  maxLines: 4,
                  style:
                      const TextStyle(fontFamily: 'Montserrat', fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Work done, parts replaced, observations…',
                    filled: true,
                    fillColor: Colors.grey.shade50,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: Colors.grey.shade200),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Icon(
                      Icons.image_outlined,
                      size: 18,
                      color: Colors.grey.shade600,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${t.technicianScreenshots.length + pending.length} '
                      'screenshot(s) attached',
                      style: TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 12.5,
                        color: Colors.grey.shade700,
                      ),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () => _addScreenshot(t),
                      icon: const Icon(
                        Icons.add_a_photo_outlined,
                        size: 18,
                        color: _green,
                      ),
                      label: const Text(
                        'Add',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          color: _green,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    onPressed: () {
                      final notes = notesController.text.trim();
                      if (notes.isEmpty) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(
                            content: Text('Please describe the work done'),
                          ),
                        );
                        return;
                      }
                      Navigator.pop(ctx, notes);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _green,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: const Text(
                      'Submit & Close',
                      style: TextStyle(
                        fontFamily: 'Montserrat',
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (notes == null || !context.mounted) return;
    final pending = ref.read(pendingScreenshotsProvider)[t.id] ?? const [];
    final role = ref.read(currentUserRoleProvider);
    final ok = await runTaskAction(
      context,
      () => _actions.complete(
        t,
        actionTaken: notes,
        imageFiles: pending,
        asTechnician: role.isTechnicianLevel,
      ),
      success: 'Work submitted for "${t.title}"',
    );
    if (ok && context.mounted) {
      final notifier = ref.read(pendingScreenshotsProvider.notifier);
      notifier.state = {...notifier.state}..remove(t.id);
    }
  }

  Future<void> _rateSheet(TaskItem t) async {
    int stars = 5;
    final commentController = TextEditingController();
    final submitted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: _sheetShape,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setSheet) => SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 20, 20, _inset(ctx) + 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Rate this service',
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (t.hasTechnicianScreenshots ||
                  (t.resolutionNotes?.trim().isNotEmpty ?? false)) ...[
                const SizedBox(height: 12),
                _TechnicianWorkPreview(task: t),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  for (int i = 1; i <= 5; i++)
                    IconButton(
                      onPressed: () => setSheet(() => stars = i),
                      icon: Icon(
                        i <= stars ? Icons.star : Icons.star_border,
                        color: const Color(0xFFFFB300),
                        size: 32,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: commentController,
                maxLines: 3,
                style: const TextStyle(fontFamily: 'Montserrat', fontSize: 14),
                decoration: InputDecoration(
                  hintText: 'Optional feedback',
                  filled: true,
                  fillColor: Colors.grey.shade50,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: Colors.grey.shade200),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _green,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'Submit',
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (submitted != true || !context.mounted) return;
    final comment = commentController.text.trim();
    await runTaskAction(
      context,
      () => _actions.confirm(
        t,
        rating: stars,
        feedback: comment.isEmpty ? null : comment,
      ),
      success: 'Thanks for your feedback!',
    );
  }

  /// "Confirm Work" dialog for Super Admin, Manager, or Client Admin
  /// to confirm that work has been completed satisfactorily.
  /// This moves the task from "completed" to "closed/confirmed".
  Future<void> _confirmWorkDialog(TaskItem t) async {
    final noteController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.4),
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: _green.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.verified_outlined, color: _green, size: 24),
            ),
            const SizedBox(width: 14),
            const Expanded(
              child: Text(
                'Confirm Work',
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Confirm that the work on "${t.title}" (Ticket ${t.ticketNo}) '
                  'has been completed satisfactorily?\n\n'
                  'This will close the task and notify all parties.',
                  style: const TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 13.5,
                    height: 1.5,
                  ),
                ),
                if (t.hasTechnicianScreenshots ||
                    (t.resolutionNotes?.trim().isNotEmpty ?? false)) ...[
                  const SizedBox(height: 14),
                  _TechnicianWorkPreview(task: t),
                ],
                const SizedBox(height: 16),
                TextField(
                  controller: noteController,
                  minLines: 2,
                  maxLines: 4,
                  maxLength: 300,
                  textCapitalization: TextCapitalization.sentences,
                  style: const TextStyle(fontFamily: 'Montserrat', fontSize: 14),
                  decoration: InputDecoration(
                    labelText: 'Confirmation note (optional)',
                    hintText: 'Any remarks about the completed work...',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        actions: [
          TaskDialogButtons([
            TaskDialogButton.cancel(onPressed: () => Navigator.pop(ctx, false)),
            TaskDialogButton(
              label: 'Confirm',
              icon: Icons.check,
              onPressed: () => Navigator.pop(ctx, true),
            ),
          ]),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final note = noteController.text.trim();
    await runTaskAction(
      context,
      () => _actions.confirmWork(t, note: note.isEmpty ? null : note),
      success: 'Work confirmed for "${t.title}"',
    );
  }

  // ---- Helpers ----

  static const _sheetShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
  );

  double _inset(BuildContext ctx) =>
      MediaQuery.of(ctx).viewInsets.bottom + bottomInset;

  /// A titled bottom sheet of choices returning the picked value.
  /// On web, shows as a centered dialog instead of bottom sheet.
  Future<T?> _pickSheet<T>({
    required String title,
    required List<Widget> Function(BuildContext ctx) tiles,
    double? width,
    double maxWidth = 380,
    double maxHeight = 500,
  }) {
    // On web, show as a dialog for better UX
    if (kIsWeb) {
      return showDialog<T>(
        context: context,
        barrierColor: Colors.black.withValues(alpha: 0.4),
        builder: (ctx) => Dialog(
          backgroundColor: Colors.white,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: SizedBox(
            width: width,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: maxWidth,
                maxHeight: maxHeight,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 12, 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: const TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          icon: const Icon(
                            Icons.close,
                            color: Color(0xFF8A988E),
                          ),
                          tooltip: 'Close',
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: tiles(ctx),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ),
      );
    }
    // On mobile, use bottom sheet
    return showModalBottomSheet<T>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      useSafeArea: true,
      shape: _sheetShape,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.only(bottom: _inset(ctx)),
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
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              ...tiles(ctx),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  TextStyle _tileStyle(bool selected) => TextStyle(
        fontFamily: 'Montserrat',
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        color: selected ? _green : const Color(0xFF1F1F1F),
      );

  IconData _statusIcon(TaskStatus s) => switch (s) {
        TaskStatus.open => Icons.inbox_outlined,
        TaskStatus.hold => Icons.pause_circle_outline,
        TaskStatus.inProgress => Icons.engineering_outlined,
        TaskStatus.closed => Icons.check_circle_outline,
      };

  Color _priorityColor(TaskPriority p) => switch (p) {
        TaskPriority.critical => const Color(0xFFD32F2F),
        TaskPriority.high => const Color(0xFFE08600),
        TaskPriority.medium => const Color(0xFF1565C0),
        TaskPriority.low => const Color(0xFF6B6B6B),
      };

  void _snack(String msg) {
    if (context.mounted) {
      showSuccessToast(context, msg, centered: true);
    }
  }
}

/// Web layout of the "Service Report" dialog: same texts and choices, with
/// Share / Print as two large option tiles. Pops true for Share, false for
/// Print, null for Cancel.
class _WebReportDialog extends StatelessWidget {
  const _WebReportDialog({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(26, 24, 26, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: _green.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.description_outlined,
                      color: _green,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Text(
                      'Service Report',
                      style: TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF14201A),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cancel',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, color: Color(0xFF8A988E)),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'Generate service report for "$title"?',
                style: const TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 14,
                  height: 1.5,
                  color: Color(0xFF4B5A50),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: _ReportOption(
                      icon: Icons.visibility_outlined,
                      label: 'View',
                      onTap: () => Navigator.pop(context, _ReportChoice.view),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _ReportOption(
                      icon: Icons.share,
                      label: 'Share',
                      onTap: () => Navigator.pop(context, _ReportChoice.share),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _ReportOption(
                      icon: Icons.print,
                      label: 'Print',
                      onTap: () => Navigator.pop(context, _ReportChoice.print),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text(
                    'Cancel',
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF4B5A50),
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
}

/// Shows the technician's completion notes and uploaded screenshots inside
/// confirmation/rating dialogs so `client_admin` / POC can review them.
class _TechnicianWorkPreview extends StatelessWidget {
  const _TechnicianWorkPreview({required this.task});

  final TaskItem task;

  @override
  Widget build(BuildContext context) {
    final notes = task.resolutionNotes?.trim() ?? '';
    final screenshots = task.technicianScreenshots;
    if (notes.isEmpty && screenshots.isEmpty) {
      return const SizedBox.shrink();
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF6F9F6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE0E8E1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (notes.isNotEmpty) ...[
            const Text(
              'Work Done',
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF4B5A50),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              notes,
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 13,
                color: Color(0xFF14201A),
              ),
            ),
          ],
          if (notes.isNotEmpty && screenshots.isNotEmpty)
            const SizedBox(height: 10),
          if (screenshots.isNotEmpty) ...[
            Text(
              screenshots.length == 1
                  ? 'Technician Screenshot'
                  : 'Technician Screenshots (${screenshots.length})',
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF4B5A50),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < screenshots.length; i++)
                  InkWell(
                    key: ValueKey('confirm-screenshot-${task.id}-$i'),
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => showTaskImageViewer(
                      context,
                      screenshots,
                      initial: i,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        width: 68,
                        height: 68,
                        color: const Color(0xFFE4ECE5),
                        child: Image.network(
                          screenshots[i],
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const Icon(
                            Icons.broken_image_outlined,
                            color: Color(0xFF8A988E),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ReportOption extends StatefulWidget {
  const _ReportOption({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  State<_ReportOption> createState() => _ReportOptionState();
}

class _ReportOptionState extends State<_ReportOption> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: 18),
          decoration: BoxDecoration(
            color: _hover ? _green : const Color(0xFFF4F7F2),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _hover ? _green : const Color(0xFFE2E8E3),
            ),
          ),
          child: Column(
            children: [
              Icon(
                widget.icon,
                size: 24,
                color: _hover ? Colors.white : _green,
              ),
              const SizedBox(height: 8),
              Text(
                widget.label,
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: _hover ? Colors.white : const Color(0xFF14201A),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-screen in-app PDF viewer for a service report, with built-in zoom,
/// share, and print controls.
class _ServiceReportViewerScreen extends StatefulWidget {
  const _ServiceReportViewerScreen({
    required this.title,
    required this.fileName,
    required this.loadPdf,
  });

  final String title;
  final String fileName;
  final Future<Uint8List> Function() loadPdf;

  @override
  State<_ServiceReportViewerScreen> createState() =>
      _ServiceReportViewerScreenState();
}

class _ServiceReportViewerScreenState
    extends State<_ServiceReportViewerScreen> {
  late final Future<Uint8List> _pdfFuture = widget.loadPdf();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: _green,
        foregroundColor: Colors.white,
        title: Text(
          widget.title,
          style: const TextStyle(
            fontFamily: 'Montserrat',
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: PdfPreview(
        build: (_) => _pdfFuture,
        pdfFileName: widget.fileName,
        dpi: 150,
        allowPrinting: true,
        allowSharing: true,
        canChangeOrientation: false,
        canChangePageFormat: false,
        canDebug: false,
        loadingWidget: const Center(
          child: CircularProgressIndicator(color: _green),
        ),
      ),
    );
  }
}
