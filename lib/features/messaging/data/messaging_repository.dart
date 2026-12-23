import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/evergreen_repository.dart';
import '../../../core/errors/failures.dart';
import '../../../core/models/backend_models.dart';
import '../../../core/network/api_client.dart';
import '../../../core/storage/key_value_store.dart';
import '../../../shared/providers/auth_state_provider.dart';
import '../../auth/domain/models/user_model.dart';
import '../../tasks/domain/models/task_event.dart';
import '../domain/messaging_models.dart';

final messagingRepositoryProvider = Provider<MessagingRepository>((ref) {
  final api = ref.watch(apiClientProvider);
  final evergreenRepo = ref.watch(evergreenRepositoryProvider);
  return MessagingRepository(
    api: api,
    evergreenRepo: evergreenRepo,
    store: ref.watch(keyValueStoreProvider),
    readCachedTasks: () => ref.read(tasksProvider).valueOrNull ?? const [],
    fetchTasksFallback: evergreenRepo.getTasks,
    fetchTaskTimeline: (taskId) async {
      final body = unwrap(
        await api.post<dynamic>(
          'user/getTaskTimeline',
          data: {'task_link': taskId},
        ),
      );
      return dataList(body).map(TaskEvent.fromJson).toList();
    },
  );
});

final messagingControllerProvider =
    AsyncNotifierProvider<MessagingController, MessagingWorkspaceState>(
  MessagingController.new,
);

/// Total unread text messages for the signed-in eligible user (`0` otherwise).
final messagingUnreadCountProvider = Provider<int>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null || !user.isActive || !isRoleAllowedInMessaging(user.role)) {
    return 0;
  }
  return ref.watch(messagingControllerProvider).valueOrNull?.totalUnread ?? 0;
});

/// Handles text-only messaging between Super Admin, EG Manager, Company Manager,
/// and Client (POC). Calls dedicated backend endpoints when deployed and falls
/// back cleanly to local [KeyValueStore] persistence otherwise.
class MessagingRepository {
  MessagingRepository({
    required this.api,
    required this.evergreenRepo,
    required this.store,
    this.readCachedTasks,
    this.fetchTasksFallback,
    this.fetchTaskTimeline,
  });

  final ApiClient api;
  final EvergreenRepository evergreenRepo;
  final KeyValueStore store;
  final List<ServiceTask> Function()? readCachedTasks;
  final Future<List<ServiceTask>> Function()? fetchTasksFallback;
  final Future<List<TaskEvent>> Function(int taskId)? fetchTaskTimeline;

  static const _messagesStorageKey = 'evergreen_text_messages_v1';
  static const _directoryStorageKey = 'evergreen_messaging_directory_v1';

  bool _useLocalFallback = false;

  bool _isMissingEndpointError(Object error) {
    if (error is FailureException) {
      final f = error.failure;
      if (f is ServerFailure &&
          (f.statusCode == 404 || f.statusCode == 405 || f.statusCode == 501)) {
        return true;
      }
      final lower = f.message.toLowerCase();
      return lower.contains('not found') ||
          lower.contains('cannot get') ||
          lower.contains('cannot post');
    }
    return false;
  }

  Future<List<MessagingParticipant>> _readDirectoryCache() async {
    final raw = await store.read(_directoryStorageKey);
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return [
        for (final item in decoded)
          if (item is Map)
            MessagingParticipant.fromJson(Map<String, dynamic>.from(item)),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> _mergeIntoDirectoryCache(
    Iterable<MessagingParticipant> additions,
  ) async {
    final existing = await _readDirectoryCache();
    final byId = <String, MessagingParticipant>{
      for (final p in existing)
        if (p.id.trim().isNotEmpty) p.id: p,
    };
    for (final p in additions) {
      if (p.id.trim().isEmpty) continue;
      final existing = byId[p.id];
      if (existing != null) {
        final existingIsRich =
            existing.email.trim().isNotEmpty ||
            existing.role == UserRole.superAdmin;
        final incomingIsFallbackStub =
            p.email.trim().isEmpty && p.role == UserRole.manager;
        if (existingIsRich && incomingIsFallbackStub) {
          continue;
        }
      }
      byId[p.id] = p;
    }
    try {
      await store.write(
        _directoryStorageKey,
        jsonEncode([for (final p in byId.values) p.toJson()]),
      );
    } catch (_) {}
  }

  Future<List<ChatMessage>> _readLocalMessages() async {
    final raw = await store.read(_messagesStorageKey);
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return [
        for (final item in decoded)
          if (item is Map) ChatMessage.fromJson(Map<String, dynamic>.from(item)),
      ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    } catch (_) {
      return const [];
    }
  }

  Future<void> _writeLocalMessages(List<ChatMessage> messages) async {
    try {
      await store.write(
        _messagesStorageKey,
        jsonEncode([for (final m in messages) m.toJson()]),
      );
    } catch (_) {}
  }

  Future<List<MessagingParticipant>> fetchEligibleContacts(
    User currentUser,
  ) async {
    if (!currentUser.isActive || !isRoleAllowedInMessaging(currentUser.role)) {
      return const [];
    }

    if (!_useLocalFallback) {
      try {
        final body = unwrap(await api.get<dynamic>('messages/contacts'));
        final rows = dataList(body);
        final contacts = rows
            .map(User.fromBackend)
            .where((u) => isMessagingPeerEligible(currentUser, u))
            .map(MessagingParticipant.fromUser)
            .toList()
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        return contacts;
      } catch (e) {
        if (!_isMissingEndpointError(e)) rethrow;
        _useLocalFallback = true;
      }
    }

    // Record the signed-in eligible user in the shared contact cache only in
    // local-fallback mode so Client (POC) sessions on the same device can reply.
    await _mergeIntoDirectoryCache([MessagingParticipant.fromUser(currentUser)]);

    final merged = <String, User>{};
    final authoritativeIds = <String>{currentUser.id};
    // Admin / Company Manager can list eligible users via getAllUser.
    if (currentUser.role == UserRole.superAdmin ||
        currentUser.role == UserRole.manager ||
        currentUser.role == UserRole.clientAdmin) {
      try {
        final users = await evergreenRepo.getUsers();
        for (final u in users) {
          if (u.isActive && isRoleAllowedInMessaging(u.role)) {
            merged[u.id] = u;
            authoritativeIds.add(u.id);
          }
        }
        // Some backends return only non-super-admin rows on unfiltered getAllUser
        // calls from EG Manager or Company Manager; request eg_super_admin explicitly
        // when none came back in the general list.
        if (!merged.values.any((u) => u.role == UserRole.superAdmin)) {
          try {
            final superAdmins =
                await evergreenRepo.getUsers(accessLevel: 'eg_super_admin');
            for (final u in superAdmins) {
              if (u.isActive && isRoleAllowedInMessaging(u.role)) {
                merged[u.id] = u;
                authoritativeIds.add(u.id);
              }
            }
          } catch (_) {}
        }
        await _mergeIntoDirectoryCache(
          merged.values.map(MessagingParticipant.fromUser),
        );
      } catch (_) {}
    }

    // Merge remembered directory cache before task-derived fallback hints so
    // an authoritative Super Admin / role entry is never shadowed by a generic
    // task.manager guess.
    for (final p in await _readDirectoryCache()) {
      merged.putIfAbsent(p.id, p.toUser);
    }

    // Fallback hints from cached tasks (or fetch tasks once when Messages opens
    // on a cold page load). First apply people with an explicit backend
    // `access_level` (upgrading any earlier email-less fallback stub), then
    // resolve any remaining `task.manager` without `access_level` via task
    // timeline actor roles (`user/getTaskTimeline`), and only fall back to
    // `UserRole.manager` when no authoritative role exists anywhere.
    var tasks = readCachedTasks?.call() ?? const <ServiceTask>[];
    if (tasks.isEmpty && fetchTasksFallback != null) {
      try {
        tasks = await fetchTasksFallback!();
      } catch (_) {}
    }

    final repairedFromTasks = <MessagingParticipant>[];
    void applyResolvedPerson({
      required String id,
      required String name,
      required String phone,
      required UserRole resolvedRole,
    }) {
      if (!isRoleAllowedInMessaging(resolvedRole)) return;
      final existing = merged[id];
      if (existing == null) {
        final resolvedUser = User(
          id: id,
          email: '',
          name: name,
          role: resolvedRole,
          phone: phone,
        );
        merged[id] = resolvedUser;
        repairedFromTasks.add(MessagingParticipant.fromUser(resolvedUser));
      } else if (!authoritativeIds.contains(id) &&
          existing.email.trim().isEmpty &&
          existing.role != resolvedRole) {
        final updatedUser = User(
          id: id,
          email: existing.email,
          name: existing.name.trim().isNotEmpty ? existing.name.trim() : name,
          role: resolvedRole,
          phone: existing.phone.isNotEmpty ? existing.phone : phone,
          branchName: existing.branchName,
          companies: existing.companies,
          isActive: existing.isActive,
        );
        merged[id] = updatedUser;
        repairedFromTasks.add(MessagingParticipant.fromUser(updatedUser));
      }
    }

    for (final task in tasks) {
      final extraPersons = <TaskPerson?>[
        task.manager,
        task.raisedBy,
        task.client,
        task.acceptedBy,
        for (final key in const ['assigned_by', 'created_by', 'super_admin'])
          TaskPerson.fromJson(
            task.raw[key] ??
                (task.raw['task'] is Map
                    ? (task.raw['task'] as Map)[key]
                    : null),
          ),
      ];
      for (final person in extraPersons) {
        if (person == null || person.id <= 0 || person.name.trim().isEmpty) {
          continue;
        }
        final rawLevel = person.accessLevel?.trim() ?? '';
        if (rawLevel.isEmpty) continue;
        final resolvedRole = UserRoleX.fromBackend(rawLevel, null);
        applyResolvedPerson(
          id: '${person.id}',
          name: person.name.trim(),
          phone: person.phone,
          resolvedRole: resolvedRole,
        );
        authoritativeIds.add('${person.id}');
      }
    }

    // Resolve `task.manager` entries that lacked `access_level` using task
    // timeline actor roles (`eg_super_admin`, `eg_admin`, etc.) when available.
    if (fetchTaskTimeline != null) {
      final pendingManagers = <String, ({TaskPerson person, int taskId})>{};
      for (final task in tasks) {
        final mgr = task.manager;
        if (mgr == null || mgr.id <= 0 || mgr.name.trim().isEmpty) continue;
        final id = '${mgr.id}';
        final existing = merged[id];
        final needsResolution = existing == null ||
            (!authoritativeIds.contains(id) &&
                existing.email.trim().isEmpty &&
                existing.role == UserRole.manager);
        if (needsResolution && task.id > 0) {
          pendingManagers.putIfAbsent(id, () => (person: mgr, taskId: task.id));
        }
      }
      if (pendingManagers.isNotEmpty) {
        final probes = pendingManagers.values.take(5).toList();
        final timelines = await Future.wait([
          for (final p in probes)
            fetchTaskTimeline!(p.taskId).catchError((_) => const <TaskEvent>[]),
        ]);
        for (var i = 0; i < probes.length; i++) {
          final mgr = probes[i].person;
          final mgrName = mgr.name.trim().toLowerCase();
          for (final e in timelines[i]) {
            final roleStr = e.actorRole.trim();
            if (roleStr.isEmpty) continue;
            final matchesId = e.actorId != null && e.actorId == mgr.id;
            final matchesName = e.actorId == null &&
                e.actorName.trim().toLowerCase() == mgrName;
            if (!matchesId && !matchesName) continue;
            final resolvedRole = UserRoleX.fromBackend(roleStr, null);
            applyResolvedPerson(
              id: '${mgr.id}',
              name: mgr.name.trim(),
              phone: mgr.phone,
              resolvedRole: resolvedRole,
            );
            authoritativeIds.add('${mgr.id}');
            break;
          }
        }
      }
    }

    if (repairedFromTasks.isNotEmpty) {
      await _mergeIntoDirectoryCache(repairedFromTasks);
    }

    for (final task in tasks) {
      final mgr = task.manager;
      if (mgr != null && mgr.id > 0 && mgr.name.trim().isNotEmpty) {
        final rawLevel = mgr.accessLevel?.trim() ?? '';
        if (rawLevel.isNotEmpty) continue;
        merged.putIfAbsent(
          '${mgr.id}',
          () => User(
            id: '${mgr.id}',
            email: '',
            name: mgr.name.trim(),
            role: UserRole.manager,
            phone: mgr.phone,
          ),
        );
      }
    }

    final result = merged.values
        .where((u) => isMessagingPeerEligible(currentUser, u))
        .map(MessagingParticipant.fromUser)
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return result;
  }

  Future<List<MessagingConversation>> fetchConversations(
    User currentUser, {
    required List<MessagingParticipant> contacts,
  }) async {
    if (!currentUser.isActive || !isRoleAllowedInMessaging(currentUser.role)) {
      return const [];
    }

    final contactsById = {
      for (final p in contacts) p.id: p,
    };

    if (!_useLocalFallback) {
      try {
        final body = unwrap(await api.get<dynamic>('messages/conversations'));
        final rows = dataList(body);
        final list = <MessagingConversation>[];
        for (final row in rows) {
          final peerMap = row['participant'] is Map
              ? Map<String, dynamic>.from(row['participant'] as Map)
              : row['user'] is Map
                  ? Map<String, dynamic>.from(row['user'] as Map)
                  : null;
          final parsedPeer = peerMap != null
              ? MessagingParticipant.fromJson(peerMap)
              : contactsById['${row['peer_id'] ?? row['participant_id'] ?? ''}'];
          if (parsedPeer == null) continue;
          final knownPeer = contactsById[parsedPeer.id];
          final peer = knownPeer != null &&
                  (knownPeer.role == UserRole.superAdmin ||
                      (peerMap != null &&
                          peerMap['role'] == null &&
                          peerMap['access_level'] == null &&
                          peerMap['accessLevel'] == null))
              ? parsedPeer.copyWith(role: knownPeer.role)
              : parsedPeer;
          if (!isMessagingPeerEligible(currentUser, peer.toUser())) continue;
          final lastRaw = row['last_message'] ?? row['lastMessage'];
          final lastMsg = lastRaw is Map
              ? ChatMessage.fromJson(Map<String, dynamic>.from(lastRaw))
              : null;
          final unreadRaw = row['unread_count'] ?? row['unreadCount'] ?? 0;
          final unread = unreadRaw is num
              ? unreadRaw.toInt()
              : int.tryParse('$unreadRaw') ?? 0;
          list.add(
            MessagingConversation(
              id: '${row['id'] ?? directConversationIdFor(currentUser.id, peer.id)}',
              participant: peer,
              lastMessage: lastMsg,
              unreadCount: unread,
            ),
          );
        }
        return list;
      } catch (e) {
        if (!_isMissingEndpointError(e)) rethrow;
        _useLocalFallback = true;
      }
    }

    final all = await _readLocalMessages();
    final grouped = <String, List<ChatMessage>>{};
    for (final m in all) {
      if (m.senderId == currentUser.id && m.recipientId.isNotEmpty) {
        grouped.putIfAbsent(m.recipientId, () => []).add(m);
      } else if (m.recipientId == currentUser.id && m.senderId.isNotEmpty) {
        grouped.putIfAbsent(m.senderId, () => []).add(m);
      }
    }

    final conversations = <MessagingConversation>[];
    for (final entry in grouped.entries) {
      final peerId = entry.key;
      final msgs = entry.value..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      final latest = msgs.last;
      final peer = contactsById[peerId] ??
          MessagingParticipant(
            id: peerId,
            name: latest.senderId == peerId
                ? (latest.senderName.isNotEmpty ? latest.senderName : 'User #$peerId')
                : 'User #$peerId',
            role: latest.senderId == peerId ? latest.senderRole : UserRole.client,
          );
      if (!isMessagingPeerEligible(currentUser, peer.toUser())) continue;
      final unread = msgs
          .where((m) => m.recipientId == currentUser.id && !m.isRead)
          .length;
      conversations.add(
        MessagingConversation(
          id: directConversationIdFor(currentUser.id, peerId),
          participant: peer,
          lastMessage: latest,
          unreadCount: unread,
        ),
      );
    }
    conversations.sort((a, b) {
      final ta = a.lastMessage?.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final tb = b.lastMessage?.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return tb.compareTo(ta);
    });
    return conversations;
  }

  Future<List<ChatMessage>> fetchThread(
    User currentUser,
    MessagingParticipant peer,
  ) async {
    if (!isMessagingPeerEligible(currentUser, peer.toUser())) {
      throw const RepositoryException(
        'You do not have permission to message this user.',
      );
    }
    if (!_useLocalFallback) {
      try {
        final body = unwrap(
          await api.get<dynamic>(
            'messages/thread/${peer.id}',
          ),
        );
        return dataList(body).map(ChatMessage.fromJson).map((m) {
          if (m.senderId == currentUser.id) {
            return m.copyWith(senderRole: currentUser.role);
          }
          if (m.senderId == peer.id) {
            return m.copyWith(senderRole: peer.role);
          }
          return m;
        }).toList()
          ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      } catch (e) {
        if (!_isMissingEndpointError(e)) rethrow;
        _useLocalFallback = true;
      }
    }

    final all = await _readLocalMessages();
    var repaired = false;
    final updatedAll = <ChatMessage>[];
    final thread = <ChatMessage>[];
    for (final m in all) {
      var msg = m;
      if (m.senderId == currentUser.id && m.senderRole != currentUser.role) {
        msg = m.copyWith(senderRole: currentUser.role);
        repaired = true;
      } else if (m.senderId == peer.id && m.senderRole != peer.role) {
        msg = m.copyWith(senderRole: peer.role);
        repaired = true;
      }
      updatedAll.add(msg);
      if ((msg.senderId == currentUser.id && msg.recipientId == peer.id) ||
          (msg.senderId == peer.id && msg.recipientId == currentUser.id)) {
        thread.add(msg);
      }
    }
    if (repaired) {
      await _writeLocalMessages(updatedAll);
    }
    return thread..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  }

  Future<ChatMessage> sendTextMessage({
    required User currentUser,
    required MessagingParticipant recipient,
    required String rawText,
    int? ticketId,
    String? ticketNo,
  }) async {
    if (!isMessagingPeerEligible(currentUser, recipient.toUser())) {
      throw const RepositoryException(
        'You do not have permission to message this user.',
      );
    }
    final validated = validateTextOnlyMessage(rawText);
    if (validated.error != null || validated.text == null) {
      throw RepositoryException(validated.error ?? 'Please enter a message');
    }
    final cleanText = validated.text!;

    if (!_useLocalFallback) {
      try {
        final body = unwrap(
          await api.post<dynamic>(
            'messages/send',
            data: {
              'recipient_id': int.tryParse(recipient.id) ?? recipient.id,
              'text': cleanText,
              'message_type': 'text',
              if (ticketId != null) 'ticket_id': ticketId,
              if (ticketNo != null && ticketNo.trim().isNotEmpty)
                'ticket_no': ticketNo.trim(),
            },
          ),
        );
        final data = body is Map ? body['data'] : null;
        if (data is Map) {
          return ChatMessage.fromJson(Map<String, dynamic>.from(data));
        }
      } catch (e) {
        if (!_isMissingEndpointError(e)) rethrow;
        _useLocalFallback = true;
      }
    }

    await _mergeIntoDirectoryCache([
      MessagingParticipant.fromUser(currentUser),
      recipient,
    ]);

    final now = DateTime.now();
    final msg = ChatMessage(
      id: '${now.microsecondsSinceEpoch}',
      conversationId: directConversationIdFor(currentUser.id, recipient.id),
      senderId: currentUser.id,
      senderName: currentUser.name.trim().isEmpty
          ? messagingRoleLabel(currentUser.role)
          : currentUser.name.trim(),
      senderRole: currentUser.role,
      recipientId: recipient.id,
      text: cleanText,
      createdAt: now,
      isRead: false,
      ticketId: ticketId,
      ticketNo: ticketNo?.trim(),
    );
    final all = await _readLocalMessages();
    await _writeLocalMessages([...all, msg]);
    return msg;
  }

  Future<List<Map<String, dynamic>>> searchTasksByTicketId(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    if (_useLocalFallback) {
      return [
        for (final task in readCachedTasks?.call() ?? const <ServiceTask>[])
          if ('${task.ticketNo} ${task.id}'.toLowerCase().contains(q.toLowerCase()))
            {
              'id': task.id,
              'ticket_no': task.ticketNo,
              'name': task.name,
              'description': task.description,
              'status': task.status.key,
            },
      ];
    }
    try {
      final body = unwrap(
        await api.get<dynamic>(
          'messages/tasks/search',
          queryParameters: {'ticketId': q},
        ),
      );
      return [
        for (final row in dataList(body)) Map<String, dynamic>.from(row),
      ];
    } catch (e) {
      if (!_isMissingEndpointError(e)) rethrow;
      _useLocalFallback = true;
      return [
        for (final task in readCachedTasks?.call() ?? const <ServiceTask>[])
          if ('${task.ticketNo} ${task.id}'.toLowerCase().contains(q.toLowerCase()))
            {
              'id': task.id,
              'ticket_no': task.ticketNo,
              'name': task.name,
              'description': task.description,
              'status': task.status.key,
            },
      ];
    }
  }

  Future<void> markConversationRead(
    User currentUser,
    MessagingParticipant peer,
  ) async {
    if (!_useLocalFallback) {
      try {
        await api.post<dynamic>(
          'messages/read',
          data: {'peer_id': int.tryParse(peer.id) ?? peer.id},
        );
        return;
      } catch (e) {
        if (!_isMissingEndpointError(e)) rethrow;
        _useLocalFallback = true;
      }
    }

    final all = await _readLocalMessages();
    var changed = false;
    final updated = [
      for (final m in all)
        if (m.senderId == peer.id && m.recipientId == currentUser.id && !m.isRead)
          () {
            changed = true;
            return m.copyWith(isRead: true);
          }()
        else
          m,
    ];
    if (changed) {
      await _writeLocalMessages(updated);
    }
  }
}

class MessagingController extends AsyncNotifier<MessagingWorkspaceState> {
  MessagingRepository get _repo => ref.read(messagingRepositoryProvider);
  bool _isRefreshing = false;

  @override
  Future<MessagingWorkspaceState> build() async {
    final user = ref.watch(currentUserProvider);
    if (user == null || !user.isActive || !isRoleAllowedInMessaging(user.role)) {
      return const MessagingWorkspaceState();
    }
    return _loadWorkspace(user, selectedPeerId: null, includeContacts: true);
  }

  List<MessagingConversation> _upsertConversation(
    List<MessagingConversation> conversations, {
    required User currentUser,
    required MessagingParticipant peer,
    required ChatMessage lastMessage,
    int? unreadCount,
  }) {
    final idx = conversations.indexWhere((c) => c.participant.id == peer.id);
    final updatedConv = MessagingConversation(
      id: directConversationIdFor(currentUser.id, peer.id),
      participant: peer,
      lastMessage: lastMessage,
      unreadCount: unreadCount ?? (idx >= 0 ? conversations[idx].unreadCount : 0),
    );
    final next = [
      updatedConv,
      for (var i = 0; i < conversations.length; i++)
        if (i != idx) conversations[i],
    ];
    return next;
  }

  List<MessagingConversation> _clearUnreadFor(
    List<MessagingConversation> conversations,
    String peerId,
  ) {
    var changed = false;
    final next = [
      for (final c in conversations)
        if (c.participant.id == peerId && c.unreadCount > 0)
          () {
            changed = true;
            return MessagingConversation(
              id: c.id,
              participant: c.participant,
              lastMessage: c.lastMessage,
              unreadCount: 0,
            );
          }()
        else
          c,
    ];
    return changed ? next : conversations;
  }

  Future<MessagingWorkspaceState> _loadWorkspace(
    User user, {
    required String? selectedPeerId,
    required bool includeContacts,
    List<MessagingParticipant> cachedContacts = const [],
  }) async {
    late final List<MessagingParticipant> contacts;
    late final List<MessagingConversation> conversations;

    if (includeContacts) {
      final results = await Future.wait<dynamic>([
        _repo.fetchEligibleContacts(user),
        _repo.fetchConversations(user, contacts: cachedContacts),
      ]);
      contacts = results[0] as List<MessagingParticipant>;
      conversations = _reconcileWithContacts(
        results[1] as List<MessagingConversation>,
        contacts,
      );
    } else {
      contacts = cachedContacts;
      final peer = selectedPeerId == null || selectedPeerId.isEmpty
          ? null
          : _findPeer(selectedPeerId, state.valueOrNull);
      if (peer != null) {
        final results = await Future.wait<dynamic>([
          _repo.fetchConversations(user, contacts: contacts),
          _repo.fetchThread(user, peer),
        ]);
        conversations = results[0] as List<MessagingConversation>;
        final activeMessages = results[1] as List<ChatMessage>;
        final hasUnread = activeMessages.any(
          (m) => m.senderId == peer.id && m.recipientId == user.id && !m.isRead,
        );
        if (hasUnread) {
          unawaited(
            _repo.markConversationRead(user, peer).catchError((_) {}),
          );
        }
        return MessagingWorkspaceState(
          contacts: contacts,
          conversations:
              hasUnread ? _clearUnreadFor(conversations, peer.id) : conversations,
          selectedPeerId: selectedPeerId,
          activeMessages: hasUnread
              ? [
                  for (final m in activeMessages)
                    if (m.senderId == peer.id && !m.isRead)
                      m.copyWith(isRead: true)
                    else
                      m,
                ]
              : activeMessages,
        );
      }
      conversations = await _repo.fetchConversations(user, contacts: contacts);
    }

    return MessagingWorkspaceState(
      contacts: contacts,
      conversations: conversations,
      selectedPeerId: selectedPeerId,
      activeMessages: selectedPeerId == null
          ? const []
          : (state.valueOrNull?.activeMessages ?? const []),
    );
  }

  /// Conversations load in parallel with contacts, so they could not use the
  /// freshly resolved roles. Apply them now: a Super Admin contact, or any
  /// contact replacing an email-less stub built from a cached message, wins.
  List<MessagingConversation> _reconcileWithContacts(
    List<MessagingConversation> conversations,
    List<MessagingParticipant> contacts,
  ) {
    final byId = {for (final p in contacts) p.id: p};
    return [
      for (final c in conversations)
        if (byId[c.participant.id] case final known?
            when known.role != c.participant.role &&
                (known.role == UserRole.superAdmin ||
                    c.participant.email.trim().isEmpty))
          MessagingConversation(
            id: c.id,
            participant: c.participant.email.trim().isEmpty
                ? known
                : c.participant.copyWith(role: known.role),
            lastMessage: c.lastMessage,
            unreadCount: c.unreadCount,
          )
        else
          c,
    ];
  }

  MessagingParticipant? _findPeer(
    String peerId,
    MessagingWorkspaceState? current,
  ) {
    if (current == null) return null;
    for (final c in current.conversations) {
      if (c.participant.id == peerId) return c.participant;
    }
    for (final p in current.contacts) {
      if (p.id == peerId) return p;
    }
    return null;
  }

  Future<void> refresh({
    bool preserveSelection = true,
    bool includeContacts = true,
  }) async {
    if (_isRefreshing) return;
    final user = ref.read(currentUserProvider);
    if (user == null || !user.isActive || !isRoleAllowedInMessaging(user.role)) {
      state = const AsyncData(MessagingWorkspaceState());
      return;
    }
    final previous = state.valueOrNull;
    final selectedPeer = preserveSelection ? previous?.selectedPeerId : null;
    final needContacts =
        includeContacts || previous == null || previous.contacts.isEmpty;
    _isRefreshing = true;
    try {
      final loaded = await _loadWorkspace(
        user,
        selectedPeerId: selectedPeer,
        includeContacts: needContacts,
        cachedContacts: previous?.contacts ?? const [],
      );
      // Keep any optimistic messages that are still in flight.
      final latest = state.valueOrNull;
      if (latest != null && latest.selectedPeerId == loaded.selectedPeerId) {
        final pending = latest.activeMessages
            .where((m) => m.id.startsWith('temp:'))
            .toList();
        if (pending.isNotEmpty) {
          state = AsyncData(
            loaded.copyWith(activeMessages: [...loaded.activeMessages, ...pending]),
          );
          return;
        }
      }
      state = AsyncData(loaded);
    } catch (e, st) {
      if (previous == null) {
        state = AsyncError(e, st);
      }
    } finally {
      _isRefreshing = false;
    }
  }

  Future<void> selectPeer(MessagingParticipant peer) async {
    final user = ref.read(currentUserProvider);
    if (user == null || !isMessagingPeerEligible(user, peer.toUser())) {
      return;
    }
    final current = state.valueOrNull ?? const MessagingWorkspaceState();
    final existingConv = current.conversations
        .where((c) => c.participant.id == peer.id)
        .firstOrNull;
    final hadUnread = (existingConv?.unreadCount ?? 0) > 0;

    // Show the selected conversation immediately without waiting on the network.
    state = AsyncData(
      current.copyWith(
        selectedPeerId: peer.id,
        activeMessages: current.selectedPeerId == peer.id
            ? current.activeMessages
            : const [],
        conversations:
            hadUnread ? _clearUnreadFor(current.conversations, peer.id) : current.conversations,
      ),
    );

    if (hadUnread) {
      unawaited(_repo.markConversationRead(user, peer).catchError((_) {}));
    }

    final messages = await _repo.fetchThread(user, peer);
    // Discard stale responses if the user switched to another chat meanwhile.
    final latest = state.valueOrNull;
    if (latest == null || latest.selectedPeerId != peer.id) return;

    final threadHasUnread = messages.any(
      (m) => m.senderId == peer.id && m.recipientId == user.id && !m.isRead,
    );
    if (threadHasUnread && !hadUnread) {
      unawaited(_repo.markConversationRead(user, peer).catchError((_) {}));
    }

    state = AsyncData(
      latest.copyWith(
        activeMessages: threadHasUnread
            ? [
                for (final m in messages)
                  if (m.senderId == peer.id && !m.isRead)
                    m.copyWith(isRead: true)
                  else
                    m,
              ]
            : messages,
        conversations: threadHasUnread
            ? _clearUnreadFor(latest.conversations, peer.id)
            : latest.conversations,
      ),
    );
  }

  void clearSelection() {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(
      current.copyWith(clearSelectedPeer: true, activeMessages: const []),
    );
  }

  Future<void> sendText(
    String rawText, {
    int? ticketId,
    String? ticketNo,
  }) async {
    final user = ref.read(currentUserProvider);
    final current = state.valueOrNull;
    final peer = current?.selectedParticipant;
    if (user == null || current == null || peer == null) {
      throw const RepositoryException('Please select a recipient first');
    }
    final validated = validateTextOnlyMessage(rawText);
    if (validated.error != null || validated.text == null) {
      throw RepositoryException(validated.error ?? 'Please enter a message');
    }

    // Optimistic insert: display the bubble immediately like WhatsApp.
    final tempId = 'temp:${DateTime.now().microsecondsSinceEpoch}';
    final optimistic = ChatMessage(
      id: tempId,
      conversationId: directConversationIdFor(user.id, peer.id),
      senderId: user.id,
      senderName: user.name.trim().isEmpty
          ? messagingRoleLabel(user.role)
          : user.name.trim(),
      senderRole: user.role,
      recipientId: peer.id,
      text: validated.text!,
      createdAt: DateTime.now(),
      isRead: false,
      ticketId: ticketId,
      ticketNo: ticketNo,
    );
    state = AsyncData(
      current.copyWith(
        activeMessages: [...current.activeMessages, optimistic],
        conversations: _upsertConversation(
          current.conversations,
          currentUser: user,
          peer: peer,
          lastMessage: optimistic,
          unreadCount: 0,
        ),
        sending: true,
      ),
    );

    try {
      final saved = await _repo.sendTextMessage(
        currentUser: user,
        recipient: peer,
        rawText: validated.text!,
        ticketId: ticketId,
        ticketNo: ticketNo,
      );
      final latest = state.valueOrNull;
      if (latest == null) return;
      final updatedMessages = latest.selectedPeerId == peer.id
          ? [
              for (final m in latest.activeMessages)
                m.id == tempId ? saved : m,
            ]
          : latest.activeMessages;
      state = AsyncData(
        latest.copyWith(
          conversations: _upsertConversation(
            latest.conversations,
            currentUser: user,
            peer: peer,
            lastMessage: saved,
            unreadCount: 0,
          ),
          activeMessages: updatedMessages,
          sending: false,
        ),
      );
    } catch (_) {
      final latest = state.valueOrNull;
      if (latest != null) {
        final rolledBack = latest.activeMessages
            .where((m) => m.id != tempId)
            .toList();
        state = AsyncData(
          latest.copyWith(activeMessages: rolledBack, sending: false),
        );
      }
      rethrow;
    }
  }
}
