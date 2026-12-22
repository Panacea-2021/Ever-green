import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../shared/providers/auth_state_provider.dart';
import '../../data/announcement_provider.dart';
import '../../domain/announcement.dart';
import '../../../auth/domain/models/user_model.dart';

class AnnouncementDetailsScreen extends ConsumerStatefulWidget {
  const AnnouncementDetailsScreen({
    super.key,
    required this.announcementId,
    this.history = false,
  });

  final String announcementId;
  final bool history;

  @override
  ConsumerState<AnnouncementDetailsScreen> createState() =>
      _AnnouncementDetailsScreenState();
}

class _AnnouncementDetailsScreenState
    extends ConsumerState<AnnouncementDetailsScreen> {
  bool _requestedRefresh = false;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(announcementControllerProvider);
    final state = async.valueOrNull;
    final announcement = state?.announcements
        .where((a) => a.id == widget.announcementId)
        .cast<Announcement?>()
        .firstWhere((_) => true, orElse: () => null);

    if (announcement == null && !_requestedRefresh && !async.isLoading) {
      _requestedRefresh = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(announcementControllerProvider.notifier).refresh();
        }
      });
    }

    final user = ref.watch(currentUserProvider);
    final notification = (state == null || user == null)
        ? null
        : state.notifications
            .where((n) =>
                n.announcementId == widget.announcementId &&
                n.recipientId == user.id)
            .cast<AnnouncementNotification?>()
            .firstWhere((_) => true, orElse: () => null);
    final isRead = notification?.isRead ?? widget.history;

    return Scaffold(
      backgroundColor: const Color(0xFFF3F8F4),
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            kIsWeb ? 24 : 16,
            kIsWeb ? 16 : 12,
            kIsWeb ? 24 : 16,
            kIsWeb ? 24 : 16,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Builder(
                  builder: (context) {
                    if (announcement == null) {
                      if (async.isLoading) {
                        return const Center(
                          child: CircularProgressIndicator(color: AppColors.primary),
                        );
                      }
                      if (async.hasError) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.error_outline,
                                    size: 48, color: Colors.grey),
                                const SizedBox(height: 12),
                                const Text('Could not load this announcement.',
                                    style: TextStyle(fontFamily: 'Montserrat')),
                                const SizedBox(height: 12),
                                TextButton(
                                  onPressed: () => ref
                                      .read(announcementControllerProvider.notifier)
                                      .refresh(),
                                  child: const Text('Retry'),
                                ),
                              ],
                            ),
                          ),
                        );
                      }
                      return const Center(
                        child: Text('Announcement not found.',
                            style: TextStyle(fontFamily: 'Montserrat')),
                      );
                    }

                    return Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1120),
                        child: SizedBox(
                          width: double.infinity,
                          height: double.infinity,
                          child: _AnnouncementCard(
                            announcement: announcement,
                            isRead: isRead,
                            history: widget.history,
                            formattedDate: _formatDate(announcement.createdAt),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }



  String _formatDate(DateTime value) {
    final local = value.toLocal();
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    final year = local.year.toString();
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final period = local.hour >= 12 ? 'PM' : 'AM';
    return '$month/$day/$year $hour:$minute $period';
  }
}

class _AnnouncementCard extends StatelessWidget {
  const _AnnouncementCard({
    required this.announcement,
    required this.isRead,
    required this.history,
    required this.formattedDate,
  });

  final Announcement announcement;
  final bool isRead;
  final bool history;
  final String formattedDate;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        kIsWeb ? 36 : 20,
        kIsWeb ? 34 : 24,
        kIsWeb ? 36 : 20,
        24,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE7EAE8)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(width: 28),
              const Expanded(child: SizedBox()),
              _BellIllustration(),
              const Expanded(child: SizedBox()),
              _StatusIndicator(isRead: isRead),
            ],
          ),
          const SizedBox(height: 36),
          Text(
            announcement.title,
            style: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 28,
              fontWeight: FontWeight.w500,
              color: Color(0xFF2B2B2B),
              height: 1.2,
            ),
          ),
          const SizedBox(height: 18),
          Text(
            announcement.message,
            style: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 16,
              fontWeight: FontWeight.w400,
              color: Color(0xFF4A4A4A),
              height: 1.7,
            ),
          ),
          if (history && announcement.recipients.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text(
              'Recipients (${announcement.recipients.length})',
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Color(0xFF1F1F1F),
              ),
            ),
            const SizedBox(height: 6),
            for (final r in announcement.recipients)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '${r.name} • ${r.role.label}',
                  style: const TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 12,
                    color: Color(0xFF6B6B6B),
                  ),
                ),
              ),
          ],
          const Spacer(),
          Align(
            alignment: Alignment.bottomRight,
            child: Text(
              formattedDate,
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: Color(0xFF7A7A7A),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BellIllustration extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 170,
      height: 120,
      alignment: Alignment.center,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            top: 28,
            child: Container(
              width: 120,
              height: 72,
              decoration: BoxDecoration(
                color: const Color(0xFFF2F2F2),
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          Positioned(
            top: 0,
            child: Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: const Color(0xFFFFD95A),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFFFD95A).withValues(alpha: 0.35),
                    blurRadius: 14,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: const Icon(
                Icons.notifications,
                color: Color(0xFF2E7D32),
                size: 38,
              ),
            ),
          ),
          Positioned(
            top: 10,
            right: 28,
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: const Color(0xFFFF5A5A),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
              alignment: Alignment.center,
              child: const Text(
                '1',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusIndicator extends StatelessWidget {
  const _StatusIndicator({required this.isRead});
  final bool isRead;

  @override
  Widget build(BuildContext context) {
    final color = isRead ? const Color(0xFFBDBDBD) : const Color(0xFF2E7D32);
    final bg = isRead ? const Color(0xFFF2F2F2) : const Color(0xFFE8F5E9);
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: bg,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
      ),
      child: Center(
        child: Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
      ),
    );
  }
}
