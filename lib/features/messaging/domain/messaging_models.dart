import '../../auth/domain/models/user_model.dart';

/// Maximum allowed characters per text-only message.
const int maxTextMessageLength = 2000;

/// Only these 4 logins may access the Messaging service.
bool isRoleAllowedInMessaging(UserRole role) =>
    role == UserRole.superAdmin ||
    role == UserRole.manager ||
    role == UserRole.clientAdmin ||
    role == UserRole.client;

/// Display role label shown in the Messaging directory and chat headers.
String messagingRoleLabel(UserRole role) {
  switch (role) {
    case UserRole.superAdmin:
      return 'Super Admin';
    case UserRole.manager:
      return 'EG Manager';
    case UserRole.clientAdmin:
      return 'Company Manager';
    case UserRole.client:
      return 'Client';
    case UserRole.seniorTechnician:
    case UserRole.technician:
    case UserRole.coldRoomTechnician:
      return role.label;
  }
}

/// Validates and normalizes a text-only chat message.
///
/// Strips unsafe control characters (preserving tabs and newlines), trims
/// outer whitespace, and enforces non-empty text up to [maxTextMessageLength].
({String? text, String? error}) validateTextOnlyMessage(String raw) {
  final normalized = raw
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'), '')
      .trim();
  if (normalized.isEmpty) {
    return (text: null, error: 'Please enter a message');
  }
  if (normalized.length > maxTextMessageLength) {
    return (
      text: null,
      error: 'Message must be $maxTextMessageLength characters or fewer',
    );
  }
  return (text: normalized, error: null);
}

/// True when [currentUser] is allowed to message [candidate].
///
/// - Technicians are never eligible on either side.
/// - Inactive users and self are excluded.
/// - Super Admin and EG Manager can communicate with all 4 eligible roles.
/// - Company Manager and Client can communicate with Super Admin, EG Manager,
///   and active Company Managers/Clients belonging to the same company.
bool isMessagingPeerEligible(User currentUser, User candidate) {
  if (!currentUser.isActive || !candidate.isActive) return false;
  if (candidate.id.trim().isEmpty || candidate.id == currentUser.id) {
    return false;
  }
  if (!isRoleAllowedInMessaging(currentUser.role) ||
      !isRoleAllowedInMessaging(candidate.role)) {
    return false;
  }
  if (currentUser.role == UserRole.superAdmin ||
      currentUser.role == UserRole.manager) {
    return true;
  }
  if (candidate.role == UserRole.superAdmin ||
      candidate.role == UserRole.manager) {
    return true;
  }
  final currentCompanies = {
    for (final c in currentUser.companies)
      if (c.id > 0) c.id,
  };
  if (currentCompanies.isEmpty) return false;
  return candidate.companies.any(
    (c) => c.id > 0 && currentCompanies.contains(c.id),
  );
}

/// Deterministic conversation id between two users.
String directConversationIdFor(String userAId, String userBId) {
  final a = userAId.trim();
  final b = userBId.trim();
  return a.compareTo(b) <= 0 ? 'direct:$a:$b' : 'direct:$b:$a';
}

/// A participant eligible for text-only messaging.
class MessagingParticipant {
  final String id;
  final String name;
  final UserRole role;
  final String email;
  final String phone;
  final String branchName;
  final List<UserCompany> companies;
  final bool isActive;

  const MessagingParticipant({
    required this.id,
    required this.name,
    required this.role,
    this.email = '',
    this.phone = '',
    this.branchName = '',
    this.companies = const [],
    this.isActive = true,
  });

  MessagingParticipant copyWith({
    String? id,
    String? name,
    UserRole? role,
    String? email,
    String? phone,
    String? branchName,
    List<UserCompany>? companies,
    bool? isActive,
  }) =>
      MessagingParticipant(
        id: id ?? this.id,
        name: name ?? this.name,
        role: role ?? this.role,
        email: email ?? this.email,
        phone: phone ?? this.phone,
        branchName: branchName ?? this.branchName,
        companies: companies ?? this.companies,
        isActive: isActive ?? this.isActive,
      );

  factory MessagingParticipant.fromUser(User u) => MessagingParticipant(
        id: u.id,
        name: u.name.trim().isEmpty ? u.email : u.name.trim(),
        role: u.role,
        email: u.email,
        phone: u.phone,
        branchName: u.branchName,
        companies: u.companies,
        isActive: u.isActive,
      );

  User toUser() => User(
        id: id,
        email: email,
        name: name,
        role: role,
        phone: phone,
        branchName: branchName,
        companies: companies,
        isActive: isActive,
      );

  String get companySummary {
    if (companies.isEmpty) return branchName;
    final primary = companies.first;
    final label = primary.branchName.trim().isEmpty
        ? primary.name.trim()
        : '${primary.name.trim()} - ${primary.branchName.trim()}';
    if (companies.length > 1 && label.isNotEmpty) {
      return '$label (+${companies.length - 1})';
    }
    return label;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'role': role.key,
        'email': email,
        'phone': phone,
        'branchName': branchName,
        'companies': [for (final c in companies) c.toJson()],
        'isActive': isActive,
      };

  factory MessagingParticipant.fromJson(Map<String, dynamic> json) {
    final isSuperAdminFlag =
        json['is_super_admin'] == true || json['isSuperAdmin'] == true;
    final roleRaw = json['role']?.toString().trim();
    final accessRaw =
        (json['access_level'] ?? json['accessLevel'])?.toString().trim();
    final role = isSuperAdminFlag
        ? UserRole.superAdmin
        : (roleRaw != null && UserRole.values.any((r) => r.key == roleRaw)
            ? UserRoleX.fromKey(roleRaw)
            : UserRoleX.fromBackend(
                (accessRaw != null && accessRaw.isNotEmpty)
                    ? accessRaw
                    : roleRaw,
                json['designation']?.toString(),
              ));
    final rawCompanies = json['companies'] as List? ?? const [];
    return MessagingParticipant(
      id: '${json['id'] ?? ''}',
      name: (json['name'] ?? json['email'] ?? '').toString().trim(),
      role: role,
      email: json['email']?.toString() ?? '',
      phone: json['phone']?.toString() ?? '',
      branchName:
          (json['branchName'] ?? json['branch_name'])?.toString() ?? '',
      companies: [
        for (final c in rawCompanies)
          if (c is Map) UserCompany.fromJson(Map<String, dynamic>.from(c)),
      ],
      isActive: parseUserIsActive(json),
    );
  }
}

/// A single text-only message inside a conversation.
class ChatMessage {
  final String id;
  final String conversationId;
  final String senderId;
  final String senderName;
  final UserRole senderRole;
  final String recipientId;
  final String text;
  final DateTime createdAt;
  final bool isRead;
  final int? ticketId;
  final String? ticketNo;

  const ChatMessage({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.senderName,
    required this.senderRole,
    required this.recipientId,
    required this.text,
    required this.createdAt,
    this.isRead = false,
    this.ticketId,
    this.ticketNo,
  });

  ChatMessage copyWith({
    bool? isRead,
    UserRole? senderRole,
    int? ticketId,
    String? ticketNo,
  }) =>
      ChatMessage(
        id: id,
        conversationId: conversationId,
        senderId: senderId,
        senderName: senderName,
        senderRole: senderRole ?? this.senderRole,
        recipientId: recipientId,
        text: text,
        createdAt: createdAt,
        isRead: isRead ?? this.isRead,
        ticketId: ticketId ?? this.ticketId,
        ticketNo: ticketNo ?? this.ticketNo,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'conversationId': conversationId,
        'senderId': senderId,
        'senderName': senderName,
        'senderRole': senderRole.key,
        'recipientId': recipientId,
        'text': text,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'isRead': isRead,
        'ticketId': ticketId,
        'ticketNo': ticketNo,
      };

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final senderId =
        '${json['senderId'] ?? json['sender_id'] ?? json['from_id'] ?? ''}';
    final recipientId =
        '${json['recipientId'] ?? json['recipient_id'] ?? json['to_id'] ?? ''}';
    final isSuperAdminFlag = json['sender_is_super_admin'] == true ||
        json['is_super_admin'] == true ||
        json['isSuperAdmin'] == true;
    final roleRaw =
        (json['senderRole'] ?? json['sender_role'])?.toString().trim();
    final accessRaw =
        (json['sender_access_level'] ?? json['access_level'] ?? json['accessLevel'])
            ?.toString()
            .trim();
    final senderRole = isSuperAdminFlag
        ? UserRole.superAdmin
        : (roleRaw != null && UserRole.values.any((r) => r.key == roleRaw)
            ? UserRoleX.fromKey(roleRaw)
            : UserRoleX.fromBackend(
                (accessRaw != null && accessRaw.isNotEmpty)
                    ? accessRaw
                    : roleRaw,
                json['sender_designation']?.toString(),
              ));
    final rawText = (json['text'] ??
            json['message'] ??
            json['body'] ??
            json['content'] ??
            '')
        .toString();
    final validated = validateTextOnlyMessage(rawText);
    final convId =
        (json['conversationId'] ?? json['conversation_id'])?.toString() ?? '';
    return ChatMessage(
      id: '${json['id'] ?? json['message_id'] ?? DateTime.now().microsecondsSinceEpoch}',
      conversationId: convId.isNotEmpty
          ? convId
          : directConversationIdFor(senderId, recipientId),
      senderId: senderId,
      senderName:
          (json['senderName'] ?? json['sender_name'] ?? '').toString().trim(),
      senderRole: senderRole,
      recipientId: recipientId,
      text: validated.text ?? rawText.trim(),
      createdAt: DateTime.tryParse(
            (json['createdAt'] ?? json['created_at'] ?? '').toString(),
          )?.toLocal() ??
          DateTime.now(),
      isRead: json['isRead'] == true || json['is_read'] == true,
      ticketId: int.tryParse(
        '${json['ticketId'] ?? json['ticket_id'] ?? ''}',
      ),
      ticketNo: (json['ticketNo'] ??
              json['ticket_no'])
          ?.toString()
          .trim(),
    );
  }
}

/// Thread summary shown in the Messaging sidebar / inbox.
class MessagingConversation {
  final String id;
  final MessagingParticipant participant;
  final ChatMessage? lastMessage;
  final int unreadCount;

  const MessagingConversation({
    required this.id,
    required this.participant,
    this.lastMessage,
    this.unreadCount = 0,
  });
}

class MessagingWorkspaceState {
  final List<MessagingParticipant> contacts;
  final List<MessagingConversation> conversations;
  final String? selectedPeerId;
  final List<ChatMessage> activeMessages;
  final bool sending;

  const MessagingWorkspaceState({
    this.contacts = const [],
    this.conversations = const [],
    this.selectedPeerId,
    this.activeMessages = const [],
    this.sending = false,
  });

  int get totalUnread =>
      conversations.fold(0, (sum, c) => sum + c.unreadCount);

  MessagingParticipant? get selectedParticipant {
    final targetId = selectedPeerId;
    if (targetId == null || targetId.isEmpty) return null;
    for (final c in conversations) {
      if (c.participant.id == targetId) return c.participant;
    }
    for (final p in contacts) {
      if (p.id == targetId) return p;
    }
    return null;
  }

  MessagingWorkspaceState copyWith({
    List<MessagingParticipant>? contacts,
    List<MessagingConversation>? conversations,
    String? selectedPeerId,
    bool clearSelectedPeer = false,
    List<ChatMessage>? activeMessages,
    bool? sending,
  }) {
    return MessagingWorkspaceState(
      contacts: contacts ?? this.contacts,
      conversations: conversations ?? this.conversations,
      selectedPeerId:
          clearSelectedPeer ? null : (selectedPeerId ?? this.selectedPeerId),
      activeMessages: activeMessages ?? this.activeMessages,
      sending: sending ?? this.sending,
    );
  }
}
