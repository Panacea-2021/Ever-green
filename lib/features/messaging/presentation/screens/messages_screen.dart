import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/data/evergreen_repository.dart' show RepositoryException;
import '../../../../shared/providers/auth_state_provider.dart';
import '../../../auth/domain/models/user_model.dart';
import '../../data/messaging_repository.dart';
import '../../domain/messaging_models.dart';

class _TicketAttachment {
  final int id;
  final String ticketNo;
  final String name;

  const _TicketAttachment({
    required this.id,
    required this.ticketNo,
    this.name = '',
  });
}

/// Text-only direct messaging workspace for Super Admin, EG Manager,
/// Company Manager, and Client (POC).
class MessagesScreen extends ConsumerStatefulWidget {
  const MessagesScreen({super.key, this.isWebOverride});

  @visibleForTesting
  final bool? isWebOverride;

  @override
  ConsumerState<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends ConsumerState<MessagesScreen> {
  static const Color _green = Color(0xFF106220);
  static const Color _greenSoft = Color(0xFFEAF3EC);
  static const Color _surface = Color(0xFFF6F9F6);
  static const Color _ink = Color(0xFF14201A);
  static const Color _muted = Color(0xFF66736B);
  static const Color _border = Color(0xFFDCE5DE);

  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _composerController = TextEditingController();
  final FocusNode _composerFocusNode = FocusNode();
  final ScrollController _threadScrollController = ScrollController();

  UserRole? _roleFilter;
  String _searchQuery = '';
  String? _composerError;
  _TicketAttachment? _selectedTicket;
  Timer? _pollTimer;

  bool get _isWebLayout => widget.isWebOverride ?? kIsWeb;

  @override
  void initState() {
    super.initState();
    // Lightweight non-overlapping background poll (conversations + open thread only).
    _pollTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) {
        ref
            .read(messagingControllerProvider.notifier)
            .refresh(includeContacts: false);
      }
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _searchController.dispose();
    _composerController.dispose();
    _composerFocusNode.dispose();
    _threadScrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_threadScrollController.hasClients) return;
      _threadScrollController.jumpTo(
        _threadScrollController.position.maxScrollExtent,
      );
    });
  }

  Future<void> _sendMessage() async {
    final validated = validateTextOnlyMessage(_composerController.text);
    if (validated.error != null || validated.text == null) {
      setState(() => _composerError = validated.error);
      return;
    }
    final text = validated.text!;
    setState(() => _composerError = null);
    // Clear and scroll immediately for instant WhatsApp-like feedback.
    _composerController.clear();
    _composerFocusNode.requestFocus();
    _scrollToBottom();
    try {
      await ref.read(messagingControllerProvider.notifier).sendText(
        text,
        ticketId: _selectedTicket?.id,
        ticketNo: _selectedTicket?.ticketNo,
      );
      if (mounted) setState(() => _selectedTicket = null);
      if (!mounted) return;
      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;
      if (_composerController.text.isEmpty) {
        _composerController.text = text;
        _composerController.selection = TextSelection.fromPosition(
          TextPosition(offset: text.length),
        );
      }
      final message =
          e is RepositoryException ? e.message : 'Could not send message';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: const Color(0xFFD32F2F),
        ),
      );
    }
  }

  List<MessagingConversation> _filteredConversations(
    MessagingWorkspaceState data,
  ) {
    final q = _searchQuery.trim().toLowerCase();
    return data.conversations.where((c) {
      final p = c.participant;
      if (_roleFilter != null && p.role != _roleFilter) return false;
      if (q.isEmpty) return true;
      return p.name.toLowerCase().contains(q) ||
          messagingRoleLabel(p.role).toLowerCase().contains(q) ||
          p.companySummary.toLowerCase().contains(q) ||
          (c.lastMessage?.text.toLowerCase().contains(q) ?? false);
    }).toList();
  }

  List<MessagingParticipant> _filteredOtherContacts(
    MessagingWorkspaceState data,
  ) {
    final activeIds = {
      for (final c in data.conversations) c.participant.id,
    };
    final q = _searchQuery.trim().toLowerCase();
    return data.contacts.where((p) {
      if (activeIds.contains(p.id)) return false;
      if (_roleFilter != null && p.role != _roleFilter) return false;
      if (q.isEmpty) return true;
      return p.name.toLowerCase().contains(q) ||
          messagingRoleLabel(p.role).toLowerCase().contains(q) ||
          p.companySummary.toLowerCase().contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final role = user?.role ?? UserRole.client;
    if (user == null || !isRoleAllowedInMessaging(role)) {
      return Scaffold(
        backgroundColor: Colors.white,
        appBar: _isWebLayout
            ? null
            : AppBar(
                title: const Text('Messages'),
                backgroundColor: _green,
                foregroundColor: Colors.white,
              ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Messaging is available only for Super Admin, EG Manager, Company Manager, and Client.',
              textAlign: TextAlign.center,
              style: TextStyle(fontFamily: 'Montserrat', color: _muted),
            ),
          ),
        ),
      );
    }

    final workspaceAsync = ref.watch(messagingControllerProvider);
    final content = workspaceAsync.when(
      loading: () => const Center(
        child: CircularProgressIndicator(color: _green),
      ),
      error: (err, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 42, color: _muted),
              const SizedBox(height: 12),
              Text(
                '$err',
                textAlign: TextAlign.center,
                style: const TextStyle(fontFamily: 'Montserrat', color: _muted),
              ),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: () =>
                    ref.read(messagingControllerProvider.notifier).refresh(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _green,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(120, 44),
                ),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
      data: (data) => LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 820;
          if (wide) {
            return _buildWideLayout(user, data);
          }
          return _buildNarrowLayout(user, data);
        },
      ),
    );

    if (_isWebLayout) {
      return ColoredBox(
        color: _surface,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: content,
        ),
      );
    }

    final selectedPeer = workspaceAsync.valueOrNull?.selectedParticipant;
    return Scaffold(
      backgroundColor: _surface,
      appBar: AppBar(
        backgroundColor: _green,
        foregroundColor: Colors.white,
        elevation: 0,
        leading: selectedPeer != null
            ? IconButton(
                key: const ValueKey('messages-mobile-back-button'),
                icon: const Icon(Icons.arrow_back),
                onPressed: () => ref
                    .read(messagingControllerProvider.notifier)
                    .clearSelection(),
              )
            : null,
        title: selectedPeer != null
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    selectedPeer.name,
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    selectedPeer.companySummary.isEmpty
                        ? messagingRoleLabel(selectedPeer.role)
                        : '${messagingRoleLabel(selectedPeer.role)} • ${selectedPeer.companySummary}',
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 11.5,
                      color: Color(0xFFDDEEE0),
                    ),
                  ),
                ],
              )
            : const Text(
                'Messages',
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontWeight: FontWeight.w600,
                ),
              ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: () =>
                ref.read(messagingControllerProvider.notifier).refresh(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: content,
    );
  }

  Widget _buildWideLayout(User user, MessagingWorkspaceState data) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          SizedBox(
            width: 340,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(right: BorderSide(color: _border)),
              ),
              child: _buildDirectoryPane(user, data),
            ),
          ),
          Expanded(
            child: data.selectedParticipant == null
                ? _buildEmptyThreadPlaceholder()
                : _buildThreadPane(user, data, showHeader: true),
          ),
        ],
      ),
    );
  }

  Widget _buildNarrowLayout(User user, MessagingWorkspaceState data) {
    if (data.selectedParticipant != null) {
      return _buildThreadPane(user, data, showHeader: false);
    }
    return ColoredBox(
      color: Colors.white,
      child: _buildDirectoryPane(user, data),
    );
  }

  Widget _buildDirectoryPane(User currentUser, MessagingWorkspaceState data) {
    final conversations = _filteredConversations(data);
    final otherContacts = _filteredOtherContacts(data);
    final availableRoles = <UserRole>[
      UserRole.superAdmin,
      UserRole.manager,
      UserRole.clientAdmin,
      UserRole.client,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Conversations',
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: _ink,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: _greenSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  'Text Only',
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: _green,
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            key: const ValueKey('messages-search-field'),
            controller: _searchController,
            onChanged: (v) => setState(() => _searchQuery = v),
            decoration: InputDecoration(
              hintText: 'Search contacts or messages',
              hintStyle: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 13,
                color: _muted,
              ),
              prefixIcon: const Icon(Icons.search, size: 18, color: _muted),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              filled: true,
              fillColor: _surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: _border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: _border),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              _roleChip(label: 'All', role: null),
              for (final r in availableRoles) ...[
                const SizedBox(width: 6),
                _roleChip(label: messagingRoleLabel(r), role: r),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        const Divider(height: 1, color: _border),
        Expanded(
          child: (conversations.isEmpty && otherContacts.isEmpty)
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'No eligible contacts found.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontFamily: 'Montserrat', color: _muted),
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  children: [
                    if (conversations.isNotEmpty) ...[
                      const Padding(
                        padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
                        child: Text(
                          'RECENT CHATS',
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                            color: _muted,
                          ),
                        ),
                      ),
                      for (final conv in conversations)
                        _contactTile(
                          participant: conv.participant,
                          subtitle: conv.lastMessage?.text,
                          trailingTime: conv.lastMessage?.createdAt,
                          unreadCount: conv.unreadCount,
                          selected: data.selectedPeerId == conv.participant.id,
                          onTap: () => _openPeer(conv.participant),
                        ),
                    ],
                    if (otherContacts.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                        child: Text(
                          conversations.isEmpty
                              ? 'START A CONVERSATION'
                              : 'OTHER CONTACTS',
                          style: const TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                            color: _muted,
                          ),
                        ),
                      ),
                      for (final peer in otherContacts)
                        _contactTile(
                          participant: peer,
                          selected: data.selectedPeerId == peer.id,
                          onTap: () => _openPeer(peer),
                        ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  Future<void> _openPeer(MessagingParticipant peer) async {
    await ref.read(messagingControllerProvider.notifier).selectPeer(peer);
    if (mounted) _scrollToBottom();
  }

  Widget _roleChip({required String label, required UserRole? role}) {
    final selected = _roleFilter == role;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: selected ? Colors.white : _ink,
        ),
      ),
      selected: selected,
      selectedColor: _green,
      backgroundColor: _surface,
      side: BorderSide(color: selected ? _green : _border),
      visualDensity: VisualDensity.compact,
      onSelected: (_) => setState(() => _roleFilter = role),
    );
  }

  Widget _contactTile({
    required MessagingParticipant participant,
    String? subtitle,
    DateTime? trailingTime,
    int unreadCount = 0,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final badge = _roleBadgeColors(participant.role);
    final secondary = subtitle?.trim().isNotEmpty == true
        ? subtitle!.trim()
        : (participant.companySummary.isNotEmpty
            ? participant.companySummary
            : messagingRoleLabel(participant.role));
    return Material(
      color: selected ? _greenSoft : Colors.transparent,
      child: InkWell(
        key: ValueKey('messages-contact-${participant.id}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: badge.bg,
                child: Text(
                  participant.name.isEmpty
                      ? '?'
                      : participant.name[0].toUpperCase(),
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontWeight: FontWeight.w700,
                    color: badge.fg,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            participant.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: _ink,
                            ),
                          ),
                        ),
                        if (trailingTime != null) ...[
                          const SizedBox(width: 6),
                          Text(
                            _formatTime(trailingTime),
                            style: const TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: 11,
                              color: _muted,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: badge.bg,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            messagingRoleLabel(participant.role),
                            style: TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: badge.fg,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            secondary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: 12,
                              color: _muted,
                            ),
                          ),
                        ),
                        if (unreadCount > 0) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: _green,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '$unreadCount',
                              style: const TextStyle(
                                fontFamily: 'Montserrat',
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyThreadPlaceholder() {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.chat_bubble_outline_rounded,
              size: 52,
              color: Color(0xFFB3C3B7),
            ),
            SizedBox(height: 14),
            Text(
              'Select a contact to start messaging',
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: _ink,
              ),
            ),
            SizedBox(height: 6),
            Text(
              'Text-only messaging between Super Admin, EG Manager, Company Manager, and Client.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 13,
                color: _muted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildThreadPane(
    User currentUser,
    MessagingWorkspaceState data, {
    required bool showHeader,
  }) {
    final peer = data.selectedParticipant!;
    final badge = _roleBadgeColors(peer.role);
    final messages = data.activeMessages;

    return Column(
      children: [
        if (showHeader)
          Container(
            padding: const EdgeInsets.fromLTRB(20, 14, 16, 14),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(bottom: BorderSide(color: _border)),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 19,
                  backgroundColor: badge.bg,
                  child: Text(
                    peer.name.isEmpty ? '?' : peer.name[0].toUpperCase(),
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontWeight: FontWeight.w700,
                      color: badge.fg,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        peer.name,
                        style: const TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: _ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        peer.companySummary.isEmpty
                            ? messagingRoleLabel(peer.role)
                            : '${messagingRoleLabel(peer.role)} • ${peer.companySummary}',
                        style: const TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 12,
                          color: _muted,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: _greenSoft,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.text_fields_rounded, size: 14, color: _green),
                      SizedBox(width: 5),
                      Text(
                        'Text Only',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: _green,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Refresh messages',
                  onPressed: () =>
                      ref.read(messagingControllerProvider.notifier).refresh(),
                  icon: const Icon(Icons.refresh, color: _muted),
                ),
              ],
            ),
          ),
        Expanded(
          child: ColoredBox(
            color: _surface,
            child: messages.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Say hello to ${peer.name}. Only text messages are allowed.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 13.5,
                          color: _muted,
                        ),
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _threadScrollController,
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                    itemCount: messages.length,
                    itemBuilder: (_, index) {
                      final msg = messages[index];
                      final isMine = msg.senderId == currentUser.id;
                      return _messageBubble(
                        msg,
                        isMine: isMine,
                        peerRole: peer.role,
                      );
                    },
                  ),
          ),
        ),
        _buildTextOnlyComposer(sending: data.sending),
      ],
    );
  }

  Widget _messageBubble(
    ChatMessage msg, {
    required bool isMine,
    UserRole? peerRole,
  }) {
    final effectiveRole = (!isMine && peerRole != null) ? peerRole : msg.senderRole;
    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 460),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
        decoration: BoxDecoration(
          color: isMine ? _green : Colors.white,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(isMine ? 16 : 4),
            bottomRight: Radius.circular(isMine ? 4 : 16),
          ),
          border: isMine ? null : Border.all(color: _border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isMine) ...[
              Text(
                '${msg.senderName.isEmpty ? messagingRoleLabel(effectiveRole) : msg.senderName} • ${messagingRoleLabel(effectiveRole)}',
                style: const TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: _green,
                ),
              ),
              const SizedBox(height: 3),
            ],
            SelectableText(
              msg.text,
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 13.5,
                height: 1.4,
                color: isMine ? Colors.white : _ink,
              ),
            ),
            if (msg.ticketNo != null && msg.ticketNo!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: 320,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: isMine
                      ? Colors.white.withValues(alpha: 0.14)
                      : _greenSoft,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isMine
                        ? Colors.white.withValues(alpha: 0.28)
                        : _border,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.confirmation_number_outlined,
                      size: 17,
                      color: isMine ? Colors.white : _green,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        'Ticket ${msg.ticketNo}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: isMine ? Colors.white : _green,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  _formatTime(msg.createdAt),
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 10,
                    color: isMine
                        ? Colors.white.withValues(alpha: 0.78)
                        : _muted,
                  ),
                ),
                if (isMine) ...[
                  const SizedBox(width: 4),
                  Tooltip(
                    message: msg.isRead ? 'Seen' : 'Sent',
                    child: Icon(
                      Icons.done_all_rounded,
                      size: 15,
                      color: msg.isRead
                          ? const Color(0xFF8ECFFF)
                          : Colors.white.withValues(alpha: 0.72),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showTicketPicker() async {
    final controller = TextEditingController();
    final repo = ref.read(messagingRepositoryProvider);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            final query = controller.text.trim();
            return AlertDialog(
              title: const Text(
                'Attach a ticket',
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontWeight: FontWeight.w700,
                ),
              ),
              content: SizedBox(
                width: 460,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: controller,
                      autofocus: true,
                      onChanged: (_) => setDialogState(() {}),
                      decoration: const InputDecoration(
                        hintText: 'Search by Ticket ID',
                        prefixIcon: Icon(Icons.search),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 280,
                      child: query.isEmpty
                          ? const Center(
                              child: Text(
                                'Enter a Ticket ID to search.',
                                style: TextStyle(
                                  fontFamily: 'Montserrat',
                                  color: _muted,
                                ),
                              ),
                            )
                          : FutureBuilder<List<Map<String, dynamic>>>(
                              future: repo.searchTasksByTicketId(query),
                              builder: (context, snapshot) {
                                if (snapshot.connectionState ==
                                    ConnectionState.waiting) {
                                  return const Center(
                                    child: CircularProgressIndicator(
                                      color: _green,
                                    ),
                                  );
                                }
                                if (snapshot.hasError) {
                                  return const Center(
                                    child: Text(
                                      'Could not search tickets.',
                                      style: TextStyle(color: _muted),
                                    ),
                                  );
                                }
                                final rows = snapshot.data ?? const [];
                                if (rows.isEmpty) {
                                  return const Center(
                                    child: Text(
                                      'No matching tickets found.',
                                      style: TextStyle(color: _muted),
                                    ),
                                  );
                                }
                                return ListView.separated(
                                  itemCount: rows.length,
                                  separatorBuilder: (_, __) =>
                                      const Divider(height: 1),
                                  itemBuilder: (_, index) {
                                    final row = rows[index];
                                    final id = row['id'] is num
                                        ? (row['id'] as num).toInt()
                                        : int.tryParse('${row['id']}') ?? 0;
                                    final ticketNo =
                                        '${row['ticket_no'] ?? ''}'.trim();
                                    final name =
                                        '${row['name'] ?? ''}'.trim();
                                    return ListTile(
                                      leading: const Icon(
                                        Icons.confirmation_number_outlined,
                                        color: _green,
                                      ),
                                      title: Text(
                                        ticketNo.isEmpty
                                            ? 'Ticket #$id'
                                            : 'Ticket $ticketNo',
                                        style: const TextStyle(
                                          fontFamily: 'Montserrat',
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      subtitle: name.isEmpty ? null : Text(name),
                                      onTap: () {
                                        setState(() {
                                          _selectedTicket = _TicketAttachment(
                                            id: id,
                                            ticketNo: ticketNo.isEmpty
                                                ? '#$id'
                                                : ticketNo,
                                            name: name,
                                          );
                                        });
                                        Navigator.of(dialogContext).pop();
                                      },
                                    );
                                  },
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancel'),
                ),
              ],
            );
          },
        );
      },
    );
    controller.dispose();
  }

  Widget _buildTextOnlyComposer({required bool sending}) {
    return Container(
      padding: EdgeInsets.fromLTRB(
        16,
        10,
        16,
        10 + (kIsWeb ? 0 : MediaQuery.of(context).padding.bottom),
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: _border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_selectedTicket != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Container(
                constraints: const BoxConstraints(maxWidth: 420),
                padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
                decoration: BoxDecoration(
                  color: _greenSoft,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.confirmation_number_outlined,
                      size: 17,
                      color: _green,
                    ),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        'Ticket ${_selectedTicket!.ticketNo}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: _green,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove ticket',
                      onPressed: () =>
                          setState(() => _selectedTicket = null),
                      icon: const Icon(Icons.close, size: 16),
                      color: _muted,
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              IconButton(
                tooltip: 'Attach a ticket (optional)',
                onPressed: sending ? null : _showTicketPicker,
                icon: const Icon(
                  Icons.confirmation_number_outlined,
                  color: _green,
                ),
                style: IconButton.styleFrom(
                  backgroundColor: _greenSoft,
                  minimumSize: const Size(44, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Focus(
                  onKeyEvent: (_, event) {
                    if (_isWebLayout &&
                        event is KeyDownEvent &&
                        event.logicalKey == LogicalKeyboardKey.enter &&
                        !HardwareKeyboard.instance.isShiftPressed) {
                      if (!sending) _sendMessage();
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                  child: TextField(
                    key: const ValueKey('messages-text-input'),
                    controller: _composerController,
                    focusNode: _composerFocusNode,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: maxTextMessageLength,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) {
                      if (!sending) _sendMessage();
                    },
                    onChanged: (_) {
                      if (_composerError != null) {
                        setState(() => _composerError = null);
                      }
                    },
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 13.5,
                      color: _ink,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Type a message...',
                      counterText: '',
                      hintStyle: const TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 13.5,
                        color: _muted,
                      ),
                      filled: true,
                      fillColor: _surface,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: _border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: _border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide:
                            const BorderSide(color: _green, width: 1.4),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                height: 44,
                child: ElevatedButton.icon(
                  key: const ValueKey('messages-send-button'),
                  onPressed: sending ? null : _sendMessage,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _green,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    // Override AppTheme's global `Size(double.infinity, 48)` so
                    // the button doesn't break Row layout and hide the input.
                    minimumSize: const Size(0, 44),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: sending
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.send_rounded, size: 18),
                  label: const Text(
                    'Send',
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (_composerError != null) ...[
            const SizedBox(height: 6),
            Text(
              _composerError!,
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 12,
                color: Color(0xFFD32F2F),
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _formatTime(DateTime dt) {
    final now = DateTime.now();
    if (now.year == dt.year && now.month == dt.month && now.day == dt.day) {
      return DateFormat('hh:mm a').format(dt);
    }
    return DateFormat('dd MMM, hh:mm a').format(dt);
  }

  ({Color bg, Color fg}) _roleBadgeColors(UserRole role) {
    switch (role) {
      case UserRole.superAdmin:
        return (bg: const Color(0xFFEDE7F6), fg: const Color(0xFF5E35B1));
      case UserRole.manager:
        return (bg: const Color(0xFFE8F5E9), fg: const Color(0xFF106220));
      case UserRole.clientAdmin:
        return (bg: const Color(0xFFE3F2FD), fg: const Color(0xFF1565C0));
      case UserRole.client:
        return (bg: const Color(0xFFFFF3E0), fg: const Color(0xFFE65100));
      case UserRole.seniorTechnician:
      case UserRole.technician:
      case UserRole.coldRoomTechnician:
        return (bg: const Color(0xFFECEFF1), fg: const Color(0xFF455A64));
    }
  }
}
