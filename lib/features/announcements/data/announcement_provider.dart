import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/permissions.dart';
import '../../../core/data/evergreen_repository.dart'
    show FailureException, cacheFor, listCacheDuration, unwrap;
import '../../../core/models/backend_models.dart' show dataList;
import '../../../core/network/api_client.dart';
import '../../../shared/providers/auth_state_provider.dart';
import '../../auth/domain/models/user_model.dart';
import '../domain/announcement.dart';

final announcementControllerProvider =
    AsyncNotifierProvider<AnnouncementController, AnnouncementState>(
  AnnouncementController.new,
);

class AnnouncementController extends AsyncNotifier<AnnouncementState> {
  bool _writing = false;

  @override
  Future<AnnouncementState> build() async {
    final user = ref.watch(currentUserProvider);
    if (user == null || !user.isActive) return const AnnouncementState();
    return _load(user);
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final user = ref.read(currentUserProvider);
      if (user == null || !user.isActive) return const AnnouncementState();
      return _load(user);
    });
  }

  Future<AnnouncementState> _load(User user) async {
    if (!user.isActive) return const AnnouncementState();
    final api = ref.read(apiClientProvider);
    final inboxBody = unwrap(await api.get<dynamic>('announcements/inbox'));
    final inbox = _parseInbox(inboxBody);
    final announcementsById = inbox.announcementsById;

    final recipients = <AnnouncementRecipient>[];
    String? managementError;
    if (Permissions.canCreateAnnouncements(user.role)) {
      if (kIsWeb) {
        try {
          final recipientsRes = await api.get<dynamic>('announcements/recipients');
          final recipientRows = dataList(unwrap(recipientsRes));
          final seenIds = <String>{};
          for (final row in recipientRows) {
            final recipient = AnnouncementRecipient.fromBackend(row);
            if (!recipient.isActive) continue;
            if (seenIds.add(recipient.id)) {
              recipients.add(recipient);
            }
          }
        } on Exception catch (error) {
          managementError = error is FailureException
              ? error.failure.displayMessage
              : error.toString();
        }
        try {
          final historyRes = await api.get<dynamic>('announcements/history');
          for (final row in dataList(unwrap(historyRes))) {
            final announcement = Announcement.fromBackend(row);
            announcementsById.putIfAbsent(announcement.id, () => announcement);
          }
        } on Exception catch (error) {
          managementError ??= error is FailureException
              ? error.failure.displayMessage
              : error.toString();
        }
      } else {
        final results = await Future.wait([
          api.get<dynamic>('announcements/recipients'),
          api.get<dynamic>('announcements/history'),
        ]);
        final recipientRows = dataList(unwrap(results[0]));
        // Drop exact duplicate recipient rows (same id) returned by the backend.
        final seenIds = <String>{};
        for (final row in recipientRows) {
          final recipient = AnnouncementRecipient.fromBackend(row);
          if (!recipient.isActive) continue;
          if (seenIds.add(recipient.id)) {
            recipients.add(recipient);
          }
        }
        for (final row in dataList(unwrap(results[1]))) {
          final announcement = Announcement.fromBackend(row);
          announcementsById.putIfAbsent(announcement.id, () => announcement);
        }
      }
    }

    return AnnouncementState(
      announcements: announcementsById.values.toList(),
      notifications: inbox.notifications,
      recipientDirectory: recipients,
      managementError: managementError,
    );
  }

  Future<void> refreshInbox() async {
    if (_inboxRefreshing || _writing) return;
    _inboxRefreshing = true;
    try {
      final user = ref.read(currentUserProvider);
      if (user == null || !user.isActive) return;
      final current = state.valueOrNull;
      if (current == null) {
        await refresh();
        return;
      }

      final body = unwrap(
        await ref.read(apiClientProvider).get<dynamic>('announcements/inbox'),
      );
      final inbox = _parseInbox(body);
      final latest = state.valueOrNull ?? current;
      final announcementsById = {
        for (final announcement in latest.announcements)
          announcement.id: announcement,
        ...inbox.announcementsById,
      };
      state = AsyncData(
        AnnouncementState(
          announcements: announcementsById.values.toList(),
          notifications: inbox.notifications,
          recipientDirectory: latest.recipientDirectory,
          managementError: latest.managementError,
        ),
      );
    } finally {
      _inboxRefreshing = false;
    }
  }

  bool _inboxRefreshing = false;

  ({
    Map<String, Announcement> announcementsById,
    List<AnnouncementNotification> notifications,
  }) _parseInbox(dynamic body) {
    final announcementsById = <String, Announcement>{};
    final notifications = <AnnouncementNotification>[];
    for (final row in dataList(body)) {
      final notification =
          Map<String, dynamic>.from(row['notification'] as Map);
      final announcement =
          Map<String, dynamic>.from(row['announcement'] as Map);
      final parsedAnnouncement = Announcement.fromBackend(announcement);
      announcementsById.putIfAbsent(
        parsedAnnouncement.id,
        () => parsedAnnouncement,
      );
      notifications.add(AnnouncementNotification.fromBackend(notification));
    }
    return (
      announcementsById: announcementsById,
      notifications: notifications,
    );
  }

  Future<void> send({
    required String title,
    required String message,
    required List<AnnouncementRecipient> recipients,
  }) async {
    final user = ref.read(currentUserProvider);
    if (user == null ||
        !user.isActive ||
        !Permissions.canCreateAnnouncements(user.role)) {
      throw StateError('Your role cannot create announcements.');
    }
    final uniqueRecipients = {
      for (final recipient in recipients) recipient.id: recipient,
    }.values.toList();
    if (uniqueRecipients.isEmpty) {
      throw StateError('Select at least one recipient.');
    }
    if (uniqueRecipients.any((recipient) => !recipient.isActive)) {
      throw StateError('Inactive users cannot receive announcements.');
    }
    if (uniqueRecipients.any(
      (recipient) =>
          !AnnouncementPolicy.canSelectRecipient(user.role, recipient.role),
    )) {
      throw StateError('A selected role is not permitted for this sender.');
    }
    final recipientIds = uniqueRecipients.map((recipient) {
      final id = int.tryParse(recipient.id);
      if (id == null || id <= 0) {
        throw StateError('A selected recipient has an invalid ID.');
      }
      return id;
    }).toList();

    await _runMutation(() async {
      final response = unwrap(
        await ref.read(apiClientProvider).post<dynamic>(
          'announcements',
          data: {
            'title': title.trim(),
            'message': message.trim(),
            'recipient_ids': recipientIds,
          },
        ),
      );
      final rawAnnouncement = response is Map ? response['data'] : null;
      if (rawAnnouncement is! Map) {
        throw const FormatException(
          'The server returned an invalid announcement response.',
        );
      }
      final created = Announcement.fromBackend(
        Map<String, dynamic>.from(rawAnnouncement),
      );
      final current = state.valueOrNull;
      if (current == null) {
        throw StateError('Announcements are not ready.');
      }
      state = AsyncData(
        AnnouncementState(
          announcements: [
            created,
            ...current.announcements
                .where((announcement) => announcement.id != created.id),
          ],
          notifications: current.notifications,
          recipientDirectory: current.recipientDirectory,
          managementError: current.managementError,
        ),
      );
    });
  }

  Future<int> fetchUnreadCount() async {
    final body = unwrap(
      await ref.read(apiClientProvider).get<dynamic>('announcements/unread-count'),
    );
    if (body is Map) {
      final v = body['count'] ?? body['unread_count'] ?? body['unreadCount'] ?? body['data'];
      if (v is num) return v.toInt();
      if (v is String) return int.tryParse(v) ?? 0;
      if (v is Map) {
        final c = v['count'] ?? v['unread_count'] ?? v['unreadCount'];
        if (c is num) return c.toInt();
        if (c is String) return int.tryParse(c) ?? 0;
      }
    }
    if (body is num) return body.toInt();
    return 0;
  }

  Future<void> markRead(String announcementId) async {
    final user = ref.read(currentUserProvider);
    if (user == null) throw StateError('Sign in to read notifications.');

    await _runMutation(() async {
      unwrap(
        await ref.read(apiClientProvider).post<dynamic>(
              'announcements/$announcementId/read',
            ),
      );
      final current = state.valueOrNull;
      if (current == null) {
        throw StateError('Announcements are not ready.');
      }
      final notification = current.notifications.firstWhere(
        (item) =>
            item.announcementId == announcementId &&
            item.recipientId == user.id,
      );
      state = AsyncData(current.markRead(notification.id, user.id));
    });
  }

  Future<void> _runMutation(Future<void> Function() mutation) async {
    if (_writing) {
      throw StateError('Another announcement update is in progress.');
    }
    _writing = true;
    try {
      await mutation();
    } finally {
      _writing = false;
    }
  }
}

/// Backend-provided unread announcement count (refreshed on demand).
final announcementUnreadCountProvider =
    FutureProvider.autoDispose<int>((ref) async {
  cacheFor(ref, listCacheDuration);
  final user = ref.watch(currentUserProvider);
  if (user == null || !user.isActive) return 0;
  try {
    return await ref.read(announcementControllerProvider.notifier).fetchUnreadCount();
  } catch (_) {
    return 0;
  }
});
