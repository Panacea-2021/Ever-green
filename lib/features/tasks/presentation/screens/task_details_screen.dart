import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/data/evergreen_repository.dart' show mediaUrl;
import '../../../../core/router/routes.dart';
import '../../../../shared/providers/auth_state_provider.dart';
import '../../../auth/domain/models/user_model.dart';
import '../../data/task_provider.dart';
import '../../../users/data/user_provider.dart' show usersListProvider;
import '../../domain/models/task_item.dart';
import '../widgets/task_timeline.dart';
import '../widgets/task_action_button.dart';
import '../widgets/task_action_handler.dart';
import '../widgets/task_workflow.dart';
import '../../../../web/widgets/web_header_actions.dart';

/// Task details screen matching Figma design with:
/// - Hero image header with title overlay
/// - Task title, location, status badge
/// - Company Information card
/// - Task Details card with footer
/// - Role-based Actions card (the workflow moved off the board cards)
/// - Edit controls for Super Admin / Manager
class TaskDetailsScreen extends ConsumerWidget {
  final String taskId;

  final String? taskTitle;
  final String? location;
  final String? status;
  final String? imageUrl;
  final String? companyName;
  final String? clientName;
  final String? mobile;
  final String? technician;
  final String? technicianMobile;
  final String? createdOn;
  final String? serialNumber;
  final String? description;
  final String? lastUpdatedOn;

  const TaskDetailsScreen({
    super.key,
    required this.taskId,
    this.taskTitle,
    this.location,
    this.status,
    this.imageUrl,
    this.companyName,
    this.clientName,
    this.mobile,
    this.technician,
    this.technicianMobile,
    this.createdOn,
    this.serialNumber,
    this.description,
    this.lastUpdatedOn,
  });

  static const Color _green = Color(0xFF106220);
  static const Color _greenTitle = Color(0xFF11682E);
  static const Color _blueTitle = Color(0xFF5B899E);
  static const Color _lightGreenBg = Color(0xFFEBF0EA);
  static const String _defaultImage = 'assets/images/task_img_1.png';

  static String _fmt(DateTime? d) {
    if (d == null) return '';
    final l = d.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(l.day)}-${two(l.month)}-${l.year}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(taskItemsProvider);
    final tasks = async.value ?? const <TaskItem>[];
    final match = tasks.where((t) => t.id == taskId).toList();

    // Use passed values or fallback to provider data
    final task = match.isNotEmpty ? match.first : null;

    if (task == null && async.isLoading) {
      return const Scaffold(
        backgroundColor: Colors.white,
        body: Center(child: CircularProgressIndicator(color: _green)),
      );
    }

    final equipment = task?.source?.equipment;
    final serial = equipment == null
        ? ''
        : [equipment.egSerialNumber, equipment.serialNumber ?? '']
            .where((s) => s.isNotEmpty)
            .join(' / ');
    final taskImg = task?.imageUrl ?? '';

    final individual = task?.isIndividual ?? false;
    final title = taskTitle ?? task?.title ?? 'Task';
    final taskLocation = task?.source?.location ?? '';
    final loc = location ??
        (taskLocation.isNotEmpty ? taskLocation : null) ??
        (individual ? task?.address : null) ??
        task?.source?.company?.location ??
        equipment?.location ??
        '';
    final stat = status ?? task?.lifecycleLabel ?? 'Not Started';
    final img =
        imageUrl ?? (taskImg.startsWith('http') ? taskImg : _defaultImage);
    final company = companyName ?? task?.companyName ?? '';
    final companyContact = task?.source?.company?.poc;
    final hasCompany = task?.source?.company != null;
    final allUsers = ref.watch(usersListProvider).valueOrNull ?? const [];
    User? userById(int? id) {
      if (id == null) return null;
      for (final u in allUsers) {
        if (u.backendId == id) return u;
      }
      return null;
    }
    final clientUser = userById(task?.source?.client?.id);
    final techUser = userById(task?.source?.technician?.id);
    final client = hasCompany
        ? (companyContact?.name ?? '')
        : (clientUser?.name ?? clientName ?? task?.clientName ?? '');
    final mob = hasCompany
        ? (companyContact?.phone ?? '')
        : (clientUser?.phone ?? mobile ?? task?.clientPhone ?? '');
    final raisedByName = task?.raisedByName ?? '';
    final raisedByPhone = task?.raisedByPhone ?? '';
    final acceptedByName = task?.acceptedByName;
    final acceptedByPhone = task?.acceptedByPhone;
    final tech =
        technician ?? (task != null && task.hasAssignee ? task.assignee : '');
    final resolvedTech = techUser?.name ?? tech;
    final techMob = technicianMobile ?? task?.technicianPhone ?? '';
    final resolvedTechMob = techUser?.phone ?? techMob;
    // Show "Accepted by" only when technician has actually accepted the task,
    // otherwise show "Assigned to"
    final isActuallyAccepted = task?.isAccepted ?? false;
    final technicianLabel = isActuallyAccepted ? 'Accepted By' : 'Assigned To';
    final acceptedBy = task != null && task.hasAssignee ? resolvedTech : null;
    final created = createdOn ?? _fmt(task?.createdAt);
    final sNo = serialNumber ?? serial;
    final desc = description ?? task?.description ?? '';
    final lastUpdated = lastUpdatedOn ?? _fmt(task?.source?.updatedAt);

    final user = ref.watch(currentUserProvider);
    final role = user?.role ?? UserRole.client;
    // Access control: technicians may only open tasks they own or unassigned
    // open tasks. Block direct navigation to other technicians' tasks.
    if (task != null &&
        role.isTechnicianLevel &&
        !task.visibleToTechnician(user?.backendId ?? 0)) {
      return Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_outline, size: 48, color: Colors.grey),
              const SizedBox(height: 12),
              const Text('You do not have access to this task.'),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Go back'),
              ),
            ],
          ),
        ),
      );
    }
    final actions =
        task == null ? const <TaskButton>[] : taskDetailButtonsFor(task, user);
    final canEdit = taskMenuFor(role).contains(TaskMenuItem.edit);

    final editButton = canEdit
        ? _buildBottomButtons(context, ref, task, title, loc, stat, company,
            client, mob, tech, techMob, created, sNo, desc,)
        : null;

    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHeroHeader(context, img),
        if (task != null && task.attachments.length > 1)
          _buildImageGallery(task.attachments),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Text(
            title,
            style: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: Colors.black,
              letterSpacing: -0.6,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Row(
            children: [
              const Icon(Icons.location_on, color: Color(0xFF125420), size: 16),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  loc,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF125420),
                    letterSpacing: -0.42,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              _buildStatusBadge(stat),
            ],
          ),
        ),
        const SizedBox(height: kIsWeb ? 14 : 20),
        if (individual)
          _buildContactCard(context, task!, resolvedTechMob, acceptedBy, technicianLabel: technicianLabel)
        else
          _buildCompanyCard(
            company,
            client,
            mob,
            techMobile: resolvedTechMob,
            acceptedBy: acceptedBy,
            technicianLabel: technicianLabel,
            raisedBy: raisedByName.trim().isNotEmpty ? raisedByName.trim() : null,
            imageUrl: mediaUrl(task?.source?.company?.imageUrl),
          ),
        const SizedBox(height: kIsWeb ? 14 : 20),
        _buildTaskDetailsCard(
          task?.ticketNo ?? '',
          task?.source?.issueTypeLabel ?? '',
          resolvedTech,
          created,
          individual ? null : sNo,
          desc,
          lastUpdated,
          task?.source?.equipment?.serviceType?.name,
          equipmentImageUrl: task?.source?.equipment?.imageUrl,
        ),
        if (task != null && actions.isNotEmpty) ...[
          const SizedBox(height: kIsWeb ? 14 : 20),
          _buildActionsCard(context, ref, task, actions),
        ],
        if (task != null && task.isDeleted) ...[
          SizedBox(height: kIsWeb ? 14 : 20),
          _buildDeletionInfoCard(task),
        ],
        if (task != null && task.taskId > 0) ...[
          const SizedBox(height: kIsWeb ? 14 : 20),
          TaskTimelineCard(taskId: task.taskId),
        ],
        const SizedBox(height: 24),
      ],
    );

    // On web, register the Edit action in the module header so there is a
    // single "Task Details" heading (the frame's) with the Edit button on the
    // right, instead of a duplicate heading inside the page.
    if (kIsWeb && canEdit && task != null) {
      void editTask() {
        if (task.isIndividual) {
          showEditTaskSheet(context, task);
          return;
        }
        context.push(
          '${Routes.addTask}/edit',
          extra: {
            'isEdit': true,
            'companyName': company,
            'editTask': {
              'taskId': taskId,
              'taskTitle': title,
              'location': loc,
              'status': stat,
              'companyName': company,
              'clientName': client,
              'mobile': mob,
              'technician': tech,
              'technicianMobile': techMob,
              'createdOn': created,
              'serialNumber': sNo,
              'description': desc,
            },
          },
        );
      }

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        if (ModalRoute.of(context)?.isCurrent != true) return;
        ref.read(webHeaderActionsProvider).setActions([
          WebHeaderAction(
            label: 'Edit',
            icon: Icons.edit,
            isPrimary: true,
            onPressed: editTask,
          ),
        ]);
      });
    }

    return Scaffold(
      backgroundColor: kIsWeb ? const Color(0xFFF3F7F3) : Colors.white,
      body: kIsWeb
          ? SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1040),
                  child: details,
                ),
              ),
            )
          : Column(
              children: [
                Expanded(child: SingleChildScrollView(child: details)),
                if (editButton != null) editButton,
              ],
            ),
    );
  }

  Widget _buildHeroHeader(BuildContext context, String img) {
    final fallback = Container(
      color: const Color(0xFF87CEEB),
      child: const Center(
        child: Icon(Icons.build, size: 80, color: Colors.white54),
      ),
    );
    return SizedBox(
      height: kIsWeb ? 200 : 344,
      child: Stack(
        children: [
          // Hero Image
          Positioned.fill(
            child: taskImage(img, fit: BoxFit.contain, fallback: fallback),
          ),

          // Gradient overlay for text readability
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.center,
                  colors: [
                    Colors.black.withValues(alpha: 0.3),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),

          // Title only (back icon removed per design); web shows the heading
          // in the header row instead of over the banner.
          if (!kIsWeb)
            const SafeArea(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Text(
                    'Task Details',
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                      letterSpacing: -0.6,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImageGallery(List<String> images) {
    return SizedBox(
      height: 116,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        scrollDirection: Axis.horizontal,
        itemCount: images.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) => ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.network(
            mediaUrl(images[index]),
            width: 120,
            height: 92,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => Container(
              width: 120,
              color: Colors.black12,
              child: const Icon(Icons.broken_image_outlined),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStatusBadge(String status) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: _lightGreenBg,
        borderRadius: BorderRadius.circular(48),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: const BoxDecoration(
                color: Color(0xFF125420), shape: BoxShape.circle,),
          ),
          const SizedBox(width: 6),
          Text(
            status,
            style: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Color(0xFF125420),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompanyCard(String company, String client, String mobile,
      {String? imageUrl, String techMobile = '', String? acceptedBy, String technicianLabel = 'Accepted By', String? raisedBy,}) {
    return Container(
      width: kIsWeb ? null : double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 11),
      padding: const EdgeInsets.fromLTRB(15, 18, 15, 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFE0D9EE).withValues(alpha: 0.75),
            blurRadius: 32,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          // Icon / image
          Container(
            width: 51,
            height: 51,
            decoration: BoxDecoration(
              color: _greenTitle.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            clipBehavior: Clip.antiAlias,
            child: (imageUrl != null && imageUrl.isNotEmpty)
                ? Image.network(
                    imageUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) =>
                        const Icon(Icons.business, color: _greenTitle, size: 26),
                  )
                : const Icon(Icons.business, color: _greenTitle, size: 26),
          ),
          const SizedBox(height: 14),

          // Title
          const Text(
            'Company Information',
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: _greenTitle,
              letterSpacing: -0.54,
            ),
          ),
          const SizedBox(height: 24),

          // Name / Mobile on the left; Raised By, then Assigned To/Accepted By
          // + Mobile on the right.
          _buildContactRow(
            left: [
              _infoField('Name', company.isEmpty ? '-' : company),
              _infoField('Mobile', mobile.isEmpty ? '-' : mobile),
            ],
            raisedBy: raisedBy ?? (client.isEmpty ? '' : client),
            acceptedBy: acceptedBy,
            techMobile: techMobile,
            technicianLabel: technicianLabel,
          ),
        ],
      ),
    );
  }

  /// Individual tickets: the person, a tap-to-copy mobile number and the
  /// address, in place of the company / equipment details.
  Widget _buildContactCard(
      BuildContext context, TaskItem task, String techMobile, String? acceptedBy, {String technicianLabel = 'Accepted By',}) {
    final phone = task.contactPhone;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 11),
      padding: const EdgeInsets.fromLTRB(15, 18, 15, 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFE0D9EE).withValues(alpha: 0.75),
            blurRadius: 32,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            width: 51,
            height: 51,
            decoration: BoxDecoration(
              color: _greenTitle.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child:
                const Icon(Icons.person_outline, color: _greenTitle, size: 26),
          ),
          const SizedBox(height: 14),
          const Text(
            'Contact',
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: _greenTitle,
              letterSpacing: -0.54,
            ),
          ),
          const SizedBox(height: 24),
          // Contact details on the left, Accepted By + Mobile on the right.
          _buildContactRow(
            left: [
              _infoField(
                'Name',
                task.contactName.isEmpty ? '-' : task.contactName,
              ),
              phone.isEmpty
                  ? _infoField('Mobile', '-')
                  : InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        await Clipboard.setData(ClipboardData(text: phone));
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text('Mobile number copied'),
                            backgroundColor: _green,
                          ),
                        );
                      },
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                              child: _infoField('Mobile', phone, link: true),),
                          const SizedBox(width: 6),
                          const Icon(Icons.copy_rounded, size: 16, color: _green),
                        ],
                      ),
                    ),
            ],
            raisedBy: (task.raisedByName ?? '').trim().isNotEmpty
                ? task.raisedByName!.trim()
                : (task.clientName.isNotEmpty
                    ? task.clientName
                    : (task.contactName.isNotEmpty
                        ? task.contactName
                        : 'Not Available')),
            acceptedBy: acceptedBy,
            techMobile: techMobile,
            technicianLabel: technicianLabel,
          ),
        ],
      ),
    );
  }

  /// Lays out the top card fields: the contact details on the left and
  /// Accepted By + Mobile stacked on the right. On narrow screens the right
  /// side wraps below the left content instead of overflowing.
  Widget _buildContactRow({
    required List<Widget> left,
    required String techMobile,
    String? acceptedBy,
    String technicianLabel = 'Accepted By',
    String? raisedBy,
  }) {
    final leftColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < left.length; i++) ...[
          if (i > 0) const SizedBox(height: 14),
          left[i],
        ],
      ],
    );
    final rightColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Who raised the ticket, shown above Assigned To / Accepted By.
        if (raisedBy != null) ...[
          _infoField('Raised By', raisedBy.isEmpty ? '-' : raisedBy),
          const SizedBox(height: 14),
        ],
        _infoField(
          technicianLabel,
          (acceptedBy == null || acceptedBy.isEmpty) ? '-' : acceptedBy,
        ),
        const SizedBox(height: 14),
        _infoField('Mobile', techMobile.isEmpty ? '-' : techMobile),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 420) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              leftColumn,
              const SizedBox(height: 14),
              rightColumn,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 2, child: leftColumn),
            const SizedBox(width: 16),
            Expanded(flex: 1, child: rightColumn),
          ],
        );
      },
    );
  }

  Widget _buildDeletionInfoCard(TaskItem task) {
    final deletedBy = task.source?.deletedByName ?? 'Unknown';
    final deletedAt = task.source?.deletedAt;
    final reason = task.source?.deleteReason;
    String fmt(DateTime? d) {
      if (d == null) return 'Not Available';
      final l = d.toLocal();
      String two(int n) => n.toString().padLeft(2, '0');
      return '${two(l.day)}-${two(l.month)}-${l.year} '
          '${two(l.hour)}:${two(l.minute)}';
    }

    Widget row(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 140,
                child: Text(
                  label,
                  style: const TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF4B5A50),
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  value,
                  style: const TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 12.5,
                    color: Color(0xFF14201A),
                  ),
                ),
              ),
            ],
          ),
        );

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8E3)),
        boxShadow: const [
          BoxShadow(color: Color(0x0F000000), blurRadius: 12, offset: Offset(0, 4)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: const Color(0xFFD32F2F).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.delete_outline, color: Color(0xFFD32F2F), size: 22),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Deletion Information',
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF14201A),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          row('Deleted By', deletedBy),
          row('Deleted Date & Time', fmt(deletedAt)),
          row('Deletion Reason',
              (reason == null || reason.trim().isEmpty) ? 'Not Available' : reason),
        ],
      ),
    );
  }

  Widget _buildTaskDetailsCard(
    String ticketNo,
    String issueType,
    String technician,
    String createdOn,
    String? serialNo,
    String description,
    String lastUpdated,
    String? serviceType, {
    String? equipmentImageUrl,
  }) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 11),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFE0D9EE).withValues(alpha: 0.75),
            blurRadius: 32,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: kIsWeb
          ? SelectionArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(15, 20, 15, 0),
                    child: Column(
                      children: [
                        // Icon / image
                        Container(
                          width: 47,
                          height: 47,
                          decoration: BoxDecoration(
                            color: _blueTitle.withValues(alpha: 0.1),
                            shape: BoxShape.circle,
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: (equipmentImageUrl != null &&
                                  equipmentImageUrl.isNotEmpty)
                              ? Image.network(
                                  equipmentImageUrl,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => const Icon(
                                    Icons.build_outlined,
                                    color: _blueTitle,
                                    size: 24,
                                  ),
                                )
                              : const Icon(
                                  Icons.build_outlined,
                                  color: _blueTitle,
                                  size: 24,
                                ),
                        ),
                        const SizedBox(height: 12),
                        const SizedBox(height: 24),

                        Align(
                          alignment: Alignment.centerLeft,
                          child: _infoField(
                            'Ticket ID',
                            ticketNo.isEmpty ? '-' : ticketNo,
                          ),
                        ),
                        const SizedBox(height: 12),

                        Align(
                          alignment: Alignment.centerLeft,
                          child: _infoField(
                            'Issue Type',
                            issueType.isEmpty ? '-' : issueType,
                          ),
                        ),
                        const SizedBox(height: 12),

                        if (serviceType != null) ...[
                          Align(
                            alignment: Alignment.centerLeft,
                            child: _infoField('Service Type', serviceType),
                          ),
                          const SizedBox(height: 12),
                        ],

                        // Technician
                        Align(
                          alignment: Alignment.centerLeft,
                          child: _infoField(
                            'Service Engineer',
                            technician.isEmpty ? '-' : technician,
                          ),
                        ),
                        const SizedBox(height: 12),

                        // Created on
                        Align(
                          alignment: Alignment.centerLeft,
                          child: _infoField(
                            'Created on',
                            createdOn.isEmpty ? '-' : createdOn,
                          ),
                        ),
                        const SizedBox(height: 12),

                        if (serialNo != null) ...[
                          Align(
                            alignment: Alignment.centerLeft,
                            child: _infoField(
                              'Equipment S.No',
                              serialNo.isEmpty ? '-' : serialNo,
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],

                        // Description
                        Align(
                          alignment: Alignment.centerLeft,
                          child: _infoField(
                            'Description',
                            description.isEmpty ? '-' : description,
                          ),
                        ),
                        const SizedBox(height: kIsWeb ? 14 : 20),
                      ],
                    ),
                  ),

                  // Last Updated Footer
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 16,
                    ),
                    decoration: const BoxDecoration(
                      color: _lightGreenBg,
                      borderRadius: BorderRadius.only(
                        bottomLeft: Radius.circular(16),
                        bottomRight: Radius.circular(16),
                      ),
                    ),
                    child: Text.rich(
                      TextSpan(
                        style: const TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.45,
                        ),
                        children: [
                          TextSpan(
                            text: 'Last Updated on : ',
                            style: TextStyle(
                              color: Colors.black.withValues(alpha: 0.4),
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                          TextSpan(
                            text: lastUpdated.isEmpty ? '-' : lastUpdated,
                            style: const TextStyle(color: Colors.black),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(15, 20, 15, 0),
                  child: Column(
                    children: [
                      // Icon / image
                      Container(
                        width: 47,
                        height: 47,
                        decoration: BoxDecoration(
                          color: _blueTitle.withValues(alpha: 0.1),
                          shape: BoxShape.circle,
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: (equipmentImageUrl != null &&
                                equipmentImageUrl.isNotEmpty)
                            ? Image.network(
                                equipmentImageUrl,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => const Icon(
                                  Icons.build_outlined,
                                  color: _blueTitle,
                                  size: 24,
                                ),
                              )
                            : const Icon(
                                Icons.build_outlined,
                                color: _blueTitle,
                                size: 24,
                              ),
                      ),
                      const SizedBox(height: 12),
                      const SizedBox(height: 24),

                      Align(
                        alignment: Alignment.centerLeft,
                        child: _infoField(
                          'Ticket ID',
                          ticketNo.isEmpty ? '-' : ticketNo,
                        ),
                      ),
                      const SizedBox(height: 12),

                      Align(
                        alignment: Alignment.centerLeft,
                        child: _infoField(
                          'Issue Type',
                          issueType.isEmpty ? '-' : issueType,
                        ),
                      ),
                      const SizedBox(height: 12),

                      if (serviceType != null) ...[
                        Align(
                          alignment: Alignment.centerLeft,
                          child: _infoField('Service Type', serviceType),
                        ),
                        const SizedBox(height: 12),
                      ],

                      // Technician
                      Align(
                        alignment: Alignment.centerLeft,
                        child: _infoField(
                          'Service Engineer',
                          technician.isEmpty ? '-' : technician,
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Created on
                      Align(
                        alignment: Alignment.centerLeft,
                        child: _infoField(
                          'Created on',
                          createdOn.isEmpty ? '-' : createdOn,
                        ),
                      ),
                      const SizedBox(height: 12),

                      if (serialNo != null) ...[
                        Align(
                          alignment: Alignment.centerLeft,
                          child: _infoField(
                            'Equipment S.No',
                            serialNo.isEmpty ? '-' : serialNo,
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],

                      // Description
                      Align(
                        alignment: Alignment.centerLeft,
                        child: _infoField(
                          'Description',
                          description.isEmpty ? '-' : description,
                        ),
                      ),
                      const SizedBox(height: kIsWeb ? 14 : 20),
                    ],
                  ),
                ),

                // Last Updated Footer
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 16,
                  ),
                  decoration: const BoxDecoration(
                    color: _lightGreenBg,
                    borderRadius: BorderRadius.only(
                      bottomLeft: Radius.circular(16),
                      bottomRight: Radius.circular(16),
                    ),
                  ),
                  child: RichText(
                    text: TextSpan(
                      style: const TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.45,
                      ),
                      children: [
                        TextSpan(
                          text: 'Last Updated on : ',
                          style: TextStyle(
                            color: Colors.black.withValues(alpha: 0.4),
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                        TextSpan(
                          text: lastUpdated.isEmpty ? '-' : lastUpdated,
                          style: const TextStyle(color: Colors.black),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  /// Role-based workflow actions (accept, start, hold, complete, approve,
  /// assign, status, escalate, rate, delete, ...) from [taskDetailButtonsFor].
  Widget _buildActionsCard(
    BuildContext context,
    WidgetRef ref,
    TaskItem task,
    List<TaskButton> buttons,
  ) {
    final handler = TaskActionHandler(context, ref);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 11),
      padding: const EdgeInsets.fromLTRB(15, 20, 15, 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFE0D9EE).withValues(alpha: 0.75),
            blurRadius: 32,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            width: 47,
            height: 47,
            decoration: BoxDecoration(
              color: _greenTitle.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.bolt_rounded, color: _greenTitle, size: 24),
          ),
          const SizedBox(height: 12),
          const Text(
            'Actions',
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: _greenTitle,
              letterSpacing: -0.54,
            ),
          ),
          const SizedBox(height: 18),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final b in buttons)
                TaskActionButton(
                  key: ValueKey('task-action-${b.action.name}'),
                  label: _actionLabel(b.action),
                  icon: b.action.icon,
                  kind: b.kind,
                  onTap: () => handler.run(
                    task,
                    b.action,
                    onDeleted: () {
                      if (context.mounted) context.pop();
                    },
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  static String _actionLabel(TaskAction action) => switch (action) {
        TaskAction.status => 'Change Status',
        TaskAction.delete => 'Delete Task',
        _ => action.label,
      };

  Widget _infoField(String label, String value, {bool link = false}) {
    final span = TextSpan(
      style: const TextStyle(
        fontFamily: 'Montserrat',
        fontSize: 15,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.45,
      ),
      children: [
        TextSpan(
          text: '$label : ',
          style: TextStyle(color: Colors.black.withValues(alpha: 0.4)),
        ),
        TextSpan(
          text: value,
          style: TextStyle(color: link ? _green : Colors.black),
        ),
      ],
    );
    return kIsWeb ? Text.rich(span) : RichText(text: span);
  }

  Widget _webEditButton(
    BuildContext context,
    WidgetRef ref,
    TaskItem? task,
    String title,
    String loc,
    String stat,
    String company,
    String client,
    String mob,
    String tech,
    String techMob,
    String created,
    String sNo,
    String desc,
  ) {
    void editTask() {
      if (task != null && task.isIndividual) {
        showEditTaskSheet(context, task);
        return;
      }
      context.push(
        '${Routes.addTask}/edit',
        extra: {
          'isEdit': true,
          'companyName': company,
          'editTask': {
            'taskId': taskId,
            'taskTitle': title,
            'location': loc,
            'status': stat,
            'companyName': company,
            'clientName': client,
            'mobile': mob,
            'technician': tech,
            'technicianMobile': techMob,
            'createdOn': created,
            'serialNumber': sNo,
            'description': desc,
          },
        },
      );
    }

    return Material(
      color: _green,
      borderRadius: BorderRadius.circular(12),
      elevation: 2,
      shadowColor: _green.withValues(alpha: 0.4),
      child: InkWell(
        onTap: editTask,
        borderRadius: BorderRadius.circular(12),
        hoverColor: Colors.white.withValues(alpha: 0.12),
        splashColor: Colors.white.withValues(alpha: 0.2),
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.edit_outlined, color: Colors.white, size: 18),
              SizedBox(width: 8),
              Text(
                'Edit',
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomButtons(
    BuildContext context,
    WidgetRef ref,
    TaskItem? task,
    String title,
    String loc,
    String stat,
    String company,
    String client,
    String mob,
    String tech,
    String techMob,
    String created,
    String sNo,
    String desc,
  ) {
    void editTask() {
      if (task != null && task.isIndividual) {
        showEditTaskSheet(context, task);
        return;
      }
      context.push(
        '${Routes.addTask}/edit',
        extra: {
          'isEdit': true,
          'companyName': company,
          'editTask': {
            'taskId': taskId,
            'taskTitle': title,
            'location': loc,
            'status': stat,
            'companyName': company,
            'clientName': client,
            'mobile': mob,
            'technician': tech,
            'technicianMobile': techMob,
            'createdOn': created,
            'serialNumber': sNo,
            'description': desc,
          },
        },
      );
    }

    final button = Material(
      color: _green,
      borderRadius: BorderRadius.circular(12),
      elevation: 2,
      shadowColor: _green.withValues(alpha: 0.4),
      child: InkWell(
        onTap: editTask,
        borderRadius: BorderRadius.circular(12),
        hoverColor: Colors.white.withValues(alpha: 0.12),
        splashColor: Colors.white.withValues(alpha: 0.2),
        child: Container(
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.edit_outlined, color: Colors.white, size: 18),
              SizedBox(width: 8),
              Text(
                'Edit',
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (kIsWeb) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          border: const Border(top: BorderSide(color: Color(0xFFE2E8E3))),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 10,
              offset: const Offset(0, -3),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1040),
              child: Align(
                alignment: Alignment.centerRight,
                child: SizedBox(width: 180, child: button),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(child: button),
          ],
        ),
      ),
    );
  }
}
