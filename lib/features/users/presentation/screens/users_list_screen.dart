import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../../../../l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/data/evergreen_repository.dart' as repo;
import '../../../../core/models/backend_models.dart' as backend;
import '../../../../core/router/routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../shared/widgets/count_badge.dart';
import '../../../../shared/providers/auth_state_provider.dart';
import '../../../auth/domain/models/user_model.dart';
import '../../../auth/data/repositories/auth_repository_impl.dart';
import '../../data/user_provider.dart';
import '../../data/users_repository.dart';
import '../widgets/edit_user_dialog.dart';
import '../../../../web/widgets/web_filter_tiles.dart';
import '../../../../web/widgets/web_header_actions.dart';
import '../../../../web/widgets/web_success_toast.dart';

class UsersListScreen extends ConsumerStatefulWidget {
  const UsersListScreen({
    super.key,
    this.initialTab = 0,
    @visibleForTesting this.isWebOverride,
  });

  /// Tab opened first: 0 All Users, 1 Company Managers, 2 POCs,
  /// 3 Service Engineers, 4 Managers.
  final int initialTab;

  /// Test-only override to exercise the Web layout on VM.
  final bool? isWebOverride;

  @override
  ConsumerState<UsersListScreen> createState() => _UsersListScreenState();
}

class _UsersListScreenState extends ConsumerState<UsersListScreen>
    with WebHeaderActionsMixin {
  bool get _isWeb => widget.isWebOverride ?? kIsWeb;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  late int _selectedTab = widget.initialTab.clamp(0, _tabs.length - 1);
  String? _selectedUserId;
  String? _hoveredUserId;
  final ScrollController _tabsScrollController = ScrollController();

  /// User whose active flag / deletion is in flight.
  String? _busyId;

  static const Color _green = Color(0xFF125420);
  static const Color _addGreen = Color(0xFF106220);
  static const Color _footerBg = Color(0xFFEBF0EA);

  List<String> get _tabs {
    final role = ref.read(currentUserRoleProvider);
    if (role == UserRole.clientAdmin) {
      return const ['POCs'];
    }
    return const [
      'All Users',
      'Super Admin',
      'EG Managers',
      'Company Managers',
      'POCs',
      'Service Engineers',
    ];
  }

  @override
  void dispose() {
    _searchController.dispose();
    _tabsScrollController.dispose();
    super.dispose();
  }

  /// Company Managers = client admins, POCs = client users, Managers =
  /// EverGreen admins.
  bool _inTab(UserRole role) {
    final currentUserRole = ref.read(currentUserRoleProvider);
    if (currentUserRole == UserRole.clientAdmin) {
      // Company Managers see only POC users.
      return role == UserRole.client;
    }
    switch (_selectedTab) {
      case 0:
        return role == UserRole.clientAdmin ||
            role == UserRole.client ||
            role.isTechnicianLevel ||
            role == UserRole.superAdmin ||
            role == UserRole.manager;
      case 1:
        return role == UserRole.superAdmin;
      case 2:
        return role == UserRole.manager;
      case 3:
        return role == UserRole.clientAdmin;
      case 4:
        return role == UserRole.client;
      case 5:
        return role.isTechnicianLevel;
      default:
        return true;
    }
  }

  List<AppUser> _filterUsers(List<User> all) {
    final q = _searchQuery.toLowerCase();
    return all.map(AppUser.fromUser).where((u) {
      if (!_inTab(u.role)) return false;
      if (q.isEmpty) return true;
      return u.name.toLowerCase().contains(q) ||
          u.email.toLowerCase().contains(q) ||
          u.mobile.toLowerCase().contains(q) ||
          u.companyNames.toLowerCase().contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final usersAsync = ref.watch(usersListProvider);
    final users = _filterUsers(usersAsync.valueOrNull ?? const []);

    if (_isWeb) return _webBuild(usersAsync, users);
    users.sort((a, b) {
      final at = a.createdAt;
      final bt = b.createdAt;
      if (at == null && bt == null) return 0;
      if (at == null) return 1;
      if (bt == null) return -1;
      return bt.compareTo(at);
    });
    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        backgroundColor: Colors.white,
        resizeToAvoidBottomInset: true,
        body: Stack(
          children: [
            // Faint background
            Positioned.fill(
              child: Image.asset(
                'assets/images/home_bg.png',
                fit: BoxFit.cover,
                color: Colors.white.withValues(alpha: 0.78),
                colorBlendMode: BlendMode.srcOver,
                errorBuilder: (_, __, ___) => Container(color: Colors.white),
              ),
            ),
            SafeArea(
              bottom: false,
              child: Column(
                children: [
                  _buildHeader(),
                  const SizedBox(height: 4),
                  _buildSearchBar(),
                  const SizedBox(height: 18),
                  _buildTabs(),
                  const SizedBox(height: 14),
                  _buildResultHeader(users.length),
                  const SizedBox(height: 6),
                  Expanded(
                    child: usersAsync.isLoading && !usersAsync.hasValue
                        ? const Center(
                            child: CircularProgressIndicator(color: _addGreen),
                          )
                        : usersAsync.hasError && !usersAsync.hasValue
                            ? _buildEmptyState(
                                message: usersAsync.error.toString(),
                                onRetry: () =>
                                    ref.invalidate(usersListProvider),
                              )
                            : RefreshIndicator(
                                color: _addGreen,
                                onRefresh: () =>
                                    ref.refresh(usersListProvider.future),
                                child: users.isEmpty
                                    ? LayoutBuilder(
                                        builder: (context, constraints) =>
                                            SingleChildScrollView(
                                          physics:
                                              const AlwaysScrollableScrollPhysics(),
                                          child: SizedBox(
                                            height: constraints.maxHeight,
                                            child: _buildEmptyState(),
                                          ),
                                        ),
                                      )
                                    : ListView.builder(
                                        physics:
                                            const AlwaysScrollableScrollPhysics(),
                                        padding: const EdgeInsets.fromLTRB(
                                          17,
                                          4,
                                          17,
                                          24,
                                        ),
                                        itemCount: users.length,
                                        itemBuilder: (context, index) =>
                                            _buildUserCard(users[index]),
                                      ),
                              ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Web layout
  // ---------------------------------------------------------------------------
  static const Color _webLine = Color(0xFFE2E8E3);
  static const Color _webInk = Color(0xFF14201A);
  static const _webTabMeta = [
    (Icons.people_alt_outlined, Color(0xFF106220)),
    (Icons.shield_outlined, Color(0xFF106220)),
    (Icons.manage_accounts_outlined, Color(0xFF106220)),
    (Icons.business_center_outlined, Color(0xFF106220)),
    (Icons.contact_phone_outlined, Color(0xFF106220)),
    (Icons.engineering_outlined, Color(0xFF106220)),
  ];

  bool _webInTab(UserRole role, int tab) {
    switch (tab) {
      case 0:
        return role == UserRole.clientAdmin ||
            role == UserRole.client ||
            role.isTechnicianLevel ||
            role == UserRole.superAdmin ||
            role == UserRole.manager;
      case 1:
        return role == UserRole.superAdmin;
      case 2:
        return role == UserRole.manager;
      case 3:
        return role == UserRole.clientAdmin;
      case 4:
        return role == UserRole.client;
      case 5:
        return role.isTechnicianLevel;
      default:
        return true;
    }
  }

  int _webTabCount(List<User> all, int tab) {
    final currentUserRole = ref.read(currentUserRoleProvider);
    final q = _searchQuery.toLowerCase();
    return all.map(AppUser.fromUser).where((u) {
      if (currentUserRole == UserRole.clientAdmin) {
        if (!_inTab(u.role)) return false;
      } else if (!_webInTab(u.role, tab)) {
        return false;
      }
      if (q.isEmpty) return true;
      return u.name.toLowerCase().contains(q) ||
          u.email.toLowerCase().contains(q) ||
          u.mobile.toLowerCase().contains(q) ||
          u.companyNames.toLowerCase().contains(q);
    }).length;
  }

  Widget _webBuild(AsyncValue<List<User>> usersAsync, List<AppUser> users) {
    // Only while Users List is the visible route. If Add User was pushed on
    // top, this screen stays mounted and must not re-show "+ Add".
    final path = GoRouter.maybeOf(context) != null
        ? GoRouterState.of(context).uri.path
        : Routes.usersList;
    final onUsersList =
        path == Routes.usersList || path.startsWith('${Routes.usersList}/');
    if (onUsersList) {
      setHeaderActions([
        WebHeaderAction(
          label: 'Add',
          icon: Icons.add_rounded,
          isPrimary: true,
          onPressed: () async {
            final result = await context.push<String>(Routes.addUser);
            // Re-register this page's header actions after coming back.
            if (!mounted) return;
            setState(() {});
            _showCreateResult(result);
          },
        ),
      ]);
    }

    final all = usersAsync.valueOrNull;
    Widget body;
    if (usersAsync.isLoading && !usersAsync.hasValue) {
      body = const Center(child: CircularProgressIndicator(color: _addGreen));
    } else if (usersAsync.hasError && !usersAsync.hasValue) {
      body = _buildEmptyState(
        message: usersAsync.error.toString(),
        onRetry: () => ref.invalidate(usersListProvider),
      );
    } else {
      body = RefreshIndicator(
        color: _addGreen,
        onRefresh: () => ref.refresh(usersListProvider.future),
        child: LayoutBuilder(
          builder: (context, c) {
            if (users.isEmpty) {
              return SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: SizedBox(
                  height: c.maxHeight,
                  child: _buildEmptyState(),
                ),
              );
            }
            const gap = 24.0;
            final inner = c.maxWidth - 32;
            final cols = inner >= 1100
                ? 2
                : inner >= 640
                    ? 2
                    : 1;
            final w = (inner - gap * (cols - 1)) / cols;
            if (_selectedTab == 0) {
              final grouped = <String, List<AppUser>>{};
              for (final u in users) {
                String section;
                if (u.role == UserRole.superAdmin) {
                  section = AppLocalizations.of(context)?.superAdmins ??
                      'Super Admins';
                } else if (u.role == UserRole.manager) {
                  section = AppLocalizations.of(context)?.egManagersSection ??
                      'EG Managers';
                } else if (u.role == UserRole.clientAdmin) {
                  section =
                      AppLocalizations.of(context)?.companyManagersSection ??
                          'Company Managers';
                } else if (u.role == UserRole.client) {
                  section = AppLocalizations.of(context)?.pocsSection ?? 'POCs';
                } else if (u.role.isTechnicianLevel) {
                  section =
                      AppLocalizations.of(context)?.serviceEngineersSection ??
                          'Service Engineers';
                } else {
                  section =
                      AppLocalizations.of(context)?.othersSection ?? 'Others';
                }
                grouped.putIfAbsent(section, () => []).add(u);
              }
              final l10n = AppLocalizations.of(context);
              final sectionOrder = [
                l10n?.superAdmins ?? 'Super Admins',
                l10n?.egManagersSection ?? 'EG Managers',
                l10n?.companyManagersSection ?? 'Company Managers',
                l10n?.pocsSection ?? 'POCs',
                l10n?.serviceEngineersSection ?? 'Service Engineers',
                l10n?.othersSection ?? 'Others',
              ];
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                children: [
                  for (final section in sectionOrder)
                    if (grouped.containsKey(section) &&
                        grouped[section]!.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 8, bottom: 10),
                        child: Row(
                          children: [
                            Text(
                              section,
                              style: const TextStyle(
                                fontFamily: 'Montserrat',
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF14201A),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE8F5E9),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '${grouped[section]!.length}',
                                style: const TextStyle(
                                  fontFamily: 'Montserrat',
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF106220),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: [
                          for (final u in grouped[section]!)
                            SizedBox(width: w, child: _webUserCard(u)),
                        ],
                      ),
                      const SizedBox(height: 12),
                    ],
                ],
              );
            }
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
              children: [
                Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final u in users)
                      SizedBox(width: w, child: _webUserCard(u)),
                  ],
                ),
              ],
            );
          },
        ),
      );
    }

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F8F4),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: _webToolbar(),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: WebFilterTiles(
                unselectedColor: const Color(0xFFE8F5E9),
                compact: true,
                minTileWidth: _tabs.length > 1 ? 150 : null,
                scrollController:
                    _tabs.length > 1 ? _tabsScrollController : null,
                options: [
                  for (var i = 0; i < _tabs.length; i++)
                    WebFilterOption(
                      label: _localizedTabLabel(context, _tabs[i]),
                      icon: (ref.read(currentUserRoleProvider) ==
                                  UserRole.clientAdmin
                              ? _webTabMeta[4]
                              : _webTabMeta[i])
                          .$1,
                      color: (ref.read(currentUserRoleProvider) ==
                                  UserRole.clientAdmin
                              ? _webTabMeta[4]
                              : _webTabMeta[i])
                          .$2,
                      selected: _selectedTab == i,
                      count: all == null ? null : _webTabCount(all, i),
                      onTap: () => setState(() => _selectedTab = i),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            if (_selectedTab != 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _buildResultHeader(users.length),
              ),
            if (_selectedTab != 0) const SizedBox(height: 12),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }

  Widget _webToolbar() {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _webLine),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: TextField(
        controller: _searchController,
        cursorColor: _addGreen,
        textAlignVertical: TextAlignVertical.center,
        onChanged: (v) => setState(() => _searchQuery = v),
        style: const TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 14.5,
          fontWeight: FontWeight.w500,
          color: _webInk,
        ),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: const Color(0xFFF7FAF8),
          hintText: AppLocalizations.of(context)?.searchUsers ?? 'Search Users',
          hintStyle: TextStyle(
            fontFamily: 'Montserrat',
            fontSize: 14.5,
            fontWeight: FontWeight.w500,
            color: Colors.black.withValues(alpha: 0.35),
          ),
          prefixIcon: const Icon(
            Icons.search_rounded,
            size: 21,
            color: _addGreen,
          ),
          suffixIcon: _searchQuery.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.close_rounded, size: 18),
                  color: Colors.black45,
                  onPressed: () => setState(() {
                    _searchController.clear();
                    _searchQuery = '';
                  }),
                ),
          contentPadding: const EdgeInsets.symmetric(vertical: 15),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: _webLine),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: _addGreen, width: 1.4),
          ),
        ),
      ),
    );
  }

  static Color _roleBadgeColor(UserRole role) {
    switch (role) {
      case UserRole.technician:
        return const Color(0xFFDCEAFB); // light blue
      case UserRole.seniorTechnician:
        return const Color(0xFFEDE7F6); // light purple
      case UserRole.coldRoomTechnician:
        return const Color(0xFFFFF3E0); // light orange
      default:
        return const Color(0xFFF0F0F0);
    }
  }

  Widget _webUserCard(AppUser user) {
    final selected = _selectedUserId == user.id;
    final hovered = _hoveredUserId == user.id;
    final bg = selected
        ? const Color(0xFFE8F5E9)
        : hovered
            ? const Color(0xFFF1F8F1)
            : Colors.white;
    return MouseRegion(
      onEnter: (_) => setState(() => _hoveredUserId = user.id),
      onExit: (_) => setState(() => _hoveredUserId = null),
      child: GestureDetector(
        onTap: () => setState(() => _selectedUserId = user.id),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? const Color(0xFF106220) : _webLine,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 10, 16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: SizedBox(
                        width: 86,
                        height: 104,
                        child: FittedBox(
                          fit: BoxFit.cover,
                          clipBehavior: Clip.hardEdge,
                          child: _buildAvatar(user),
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  user.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: 'Montserrat',
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: _webInk,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 32,
                                height: 28,
                                child: Center(
                                  child: _busyId == user.id
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: _addGreen,
                                          ),
                                        )
                                      : _buildMoreMenu(user),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: user.isActive
                                      ? _footerBg
                                      : const Color(0xFFFDECEC),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        color: user.isActive
                                            ? _green
                                            : const Color(0xFFC62828),
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      user.isActive
                                          ? (AppLocalizations.of(context)
                                                  ?.active ??
                                              'Active')
                                          : (AppLocalizations.of(context)
                                                  ?.inactive ??
                                              'Inactive'),
                                      style: TextStyle(
                                        fontFamily: 'Montserrat',
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: user.isActive
                                            ? _green
                                            : const Color(0xFFC62828),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (user.role.isTechnicianLevel)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _roleBadgeColor(user.role),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    user.role.label,
                                    style: const TextStyle(
                                      fontFamily: 'Montserrat',
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF14201A),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          _webInfoRow(
                            Icons.email_outlined,
                            AppLocalizations.of(context)?.email ?? 'Email',
                            user.email.isEmpty ? '-' : user.email,
                          ),
                          const SizedBox(height: 7),
                          _webInfoRow(
                            Icons.phone_outlined,
                            AppLocalizations.of(context)?.mobile ?? 'Mobile',
                            user.mobile,
                          ),
                          const SizedBox(height: 7),
                          _webInfoRow(
                            Icons.business_outlined,
                            AppLocalizations.of(context)?.company ?? 'Company',
                            user.companyNames.isEmpty
                                ? (AppLocalizations.of(context)?.notAssigned ??
                                    'Not Assigned')
                                : user.companyNames,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                decoration: const BoxDecoration(
                  color: Color(0xFFF5F9F5),
                  border: Border(top: BorderSide(color: _webLine)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.calendar_today_outlined,
                      size: 14,
                      color: _addGreen,
                    ),
                    const SizedBox(width: 8),
                    RichText(
                      text: TextSpan(
                        style: const TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                        children: [
                          TextSpan(
                            text: 'Created On ',
                            style: TextStyle(
                              color: Colors.black.withValues(alpha: 0.45),
                            ),
                          ),
                          TextSpan(
                            text: ':  ${_formatDate(user.createdAt)}',
                            style: const TextStyle(color: _webInk),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.person_add_alt_1_outlined,
                          size: 14,
                          color: _addGreen,
                        ),
                        const SizedBox(width: 6),
                        RichText(
                          text: TextSpan(
                            style: const TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                            children: [
                              TextSpan(
                                text:
                                    '${AppLocalizations.of(context)?.createdBy ?? 'Created By'}: ',
                                style: TextStyle(
                                  color: Colors.black.withValues(alpha: 0.45),
                                ),
                              ),
                              TextSpan(
                                text: _creatorName(user.createdBy) ?? 'null',
                                style: const TextStyle(
                                  color: Color(0xFF1A1A1A),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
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

  Widget _webInfoRow(IconData icon, String label, String value) {
    return Row(
      children: [
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: _addGreen.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Icon(icon, size: 13, color: _addGreen),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: RichText(
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            text: TextSpan(
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
              children: [
                TextSpan(
                  text: '$label ',
                  style: TextStyle(color: Colors.black.withValues(alpha: 0.45)),
                ),
                TextSpan(
                  text: ': $value',
                  style: const TextStyle(color: _webInk),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Header
  // ---------------------------------------------------------------------------
  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 16, 10),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => context.pop(),
            child: const Icon(Icons.arrow_back, color: Colors.black, size: 24),
          ),
          const SizedBox(width: 14),
          const Text(
            'Users',
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: Colors.black,
              letterSpacing: -0.6,
            ),
          ),
          const Spacer(),
          GestureDetector(
            onTap: () async {
              final result = await context.push<String>(Routes.addUser);
              if (!mounted) return;
              _showCreateResult(result);
            },
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: _addGreen, width: 1),
                borderRadius: BorderRadius.circular(30),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Add',
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: _addGreen,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    width: 24,
                    height: 24,
                    decoration: const BoxDecoration(
                      color: _addGreen,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.add, color: Colors.white, size: 16),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Result header (count of users in the selected tab)
  // ---------------------------------------------------------------------------
  Widget _buildResultHeader(int count) {
    return CountHeader(label: _tabs[_selectedTab], count: count);
  }

  // ---------------------------------------------------------------------------
  // Search
  // ---------------------------------------------------------------------------
  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: Colors.white,
        elevation: 2,
        shadowColor: Colors.black.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(32),
        child: TextField(
          controller: _searchController,
          cursorColor: _addGreen,
          textAlignVertical: TextAlignVertical.center,
          onChanged: (v) => setState(() => _searchQuery = v),
          style: const TextStyle(
            fontFamily: 'Montserrat',
            fontSize: 16,
            fontWeight: FontWeight.w500,
            color: Colors.black,
          ),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: Colors.white,
            hintText:
                AppLocalizations.of(context)?.searchUsers ?? 'Search Users',
            hintStyle: TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 16,
              fontWeight: FontWeight.w500,
              color: Colors.black.withValues(alpha: 0.2),
            ),
            prefixIcon: Icon(
              Icons.search,
              size: 24,
              color: Colors.black.withValues(alpha: 0.4),
            ),
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(32),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(32),
              borderSide: const BorderSide(color: _addGreen, width: 1.5),
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(32),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Tabs
  // ---------------------------------------------------------------------------
  Widget _buildTabs() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_tabsScrollController.hasClients) return;
      _tabsScrollController.animateTo(
        (_selectedTab * 110.0).clamp(
          0.0,
          _tabsScrollController.position.maxScrollExtent,
        ),
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
    return SizedBox(
      height: 40,
      child: ListView.separated(
        controller: _tabsScrollController,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: _tabs.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final isSelected = _selectedTab.clamp(0, _tabs.length - 1) == index;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _selectedTab = index),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isSelected ? const Color(0xFF11682E) : Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: isSelected
                      ? const Color(0xFF11682E)
                      : const Color(0xFF11682E).withValues(alpha: 0.2),
                  width: 1,
                ),
                boxShadow: isSelected
                    ? [
                        BoxShadow(
                          color:
                              const Color(0xFF11682E).withValues(alpha: 0.25),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ]
                    : null,
              ),
              child: Text(
                _tabs[index],
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: isSelected
                      ? Colors.white
                      : Colors.black.withValues(alpha: 0.6),
                  letterSpacing: -0.3,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildEmptyState({String? message, VoidCallback? onRetry}) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.people_outline, size: 72, color: Colors.grey.shade300),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              message ?? 'No users found',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 16,
                fontWeight: FontWeight.w500,
                color: Colors.grey.shade500,
              ),
            ),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, color: _addGreen),
              label: const Text('Retry', style: TextStyle(color: _addGreen)),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // User card (AMCs style)
  // ---------------------------------------------------------------------------
  Widget _buildUserCard(AppUser user) {
    return Container(
      height: 221,
      margin: const EdgeInsets.only(bottom: 17),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(32),
        boxShadow: const [
          BoxShadow(
            color: Color(0xFFE0D9EE),
            blurRadius: 32,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Stack(
        children: [
          // Avatar image - left
          Positioned(
            left: 15,
            top: 19,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: _buildAvatar(user),
            ),
          ),

          // Name
          Positioned(
            left: 138,
            right: 44,
            top: 16,
            child: Text(
              user.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: Colors.black,
                letterSpacing: -0.51,
              ),
            ),
          ),

          // More options
          Positioned(
            right: 23,
            top: 20,
            child: _busyId == user.id
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: _addGreen,
                    ),
                  )
                : _buildMoreMenu(user),
          ),

          // Status badge (+ technician role badge beside it)
          Positioned(
            left: 138,
            right: 12,
            top: 44,
            child: Row(
              children: [
                Container(
                  height: 25,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: user.isActive ? _footerBg : const Color(0xFFF0F0F0),
                    borderRadius: BorderRadius.circular(48),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: user.isActive ? _green : Colors.grey,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        user.isActive ? 'Active' : 'Inactive',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: user.isActive ? _green : Colors.grey,
                        ),
                      ),
                    ],
                  ),
                ),
                if (user.role.isTechnicianLevel) ...[
                  const SizedBox(width: 6),
                  Flexible(child: _buildTechnicianRoleBadge(user.role)),
                ],
              ],
            ),
          ),

          // Email row
          Positioned(
            left: 137,
            right: 12,
            top: 79,
            child: _infoRow(
              Icons.email,
              'Email',
              user.email.isEmpty ? '-' : user.email,
            ),
          ),
          // Mobile row
          Positioned(
            left: 137,
            right: 12,
            top: 108,
            child: _infoRow(Icons.phone, 'Mobile', user.mobile),
          ),
          // Company row
          Positioned(
            left: 137,
            right: 12,
            top: 137,
            child: _infoRow(
              Icons.business,
              'Company',
              user.companyNames.isEmpty ? 'Not Assigned' : user.companyNames,
            ),
          ),

          // Footer - Created On & Created By
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              height: 52,
              decoration: const BoxDecoration(
                color: _footerBg,
                borderRadius: BorderRadius.only(
                  bottomLeft: Radius.circular(32),
                  bottomRight: Radius.circular(32),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 19),
                child: Row(
                  children: [
                    Flexible(
                      flex: 0,
                      child: RichText(
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        text: TextSpan(
                          style: const TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.35,
                          ),
                          children: [
                            TextSpan(
                              text: 'Created On ',
                              style: TextStyle(
                                color: Colors.black.withValues(alpha: 0.4),
                              ),
                            ),
                            TextSpan(
                              text: ':  ${_formatDate(user.createdAt)}',
                              style: const TextStyle(color: Colors.black),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const Spacer(),
                    Material(
                      color: Colors.white.withValues(alpha: 0.8),
                      borderRadius: BorderRadius.circular(999),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => _showCreatedByDialog(user),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: _green.withValues(alpha: 0.25),
                            ),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.person_outline,
                                size: 13.5,
                                color: _green,
                              ),
                              SizedBox(width: 4),
                              Text(
                                'Created By',
                                style: TextStyle(
                                  fontFamily: 'Montserrat',
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: _green,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showCreatedByDialog(AppUser user) {
    final creator = (user.createdBy == null || user.createdBy!.trim().isEmpty)
        ? 'null'
        : user.createdBy!.trim();
    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
        contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: _footerBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.person_outline,
                color: _green,
                size: 18,
              ),
            ),
            const SizedBox(width: 10),
            const Text(
              'Created By',
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Colors.black87,
              ),
            ),
          ],
        ),
        content: Text(
          creator,
          style: const TextStyle(
            fontFamily: 'Montserrat',
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: Colors.black87,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            style: TextButton.styleFrom(
              foregroundColor: _green,
              textStyle: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _buildTechnicianRoleBadge(UserRole role) {
    final (Color bg, Color fg) = switch (role) {
      UserRole.technician => (const Color(0xFFE8F1FD), const Color(0xFF1565C0)),
      UserRole.seniorTechnician => (
          const Color(0xFFFFF3E0),
          const Color(0xFFE65100),
        ),
      UserRole.coldRoomTechnician => (
          const Color(0xFFE0F7FA),
          const Color(0xFF00695C),
        ),
      _ => (const Color(0xFFF0F0F0), Colors.black54),
    };

    return Container(
      height: 25,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(48),
      ),
      alignment: Alignment.center,
      child: Text(
        role.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }

  Widget _infoRow(IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, color: Colors.black54, size: 14),
        const SizedBox(width: 7),
        Flexible(
          child: RichText(
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            text: TextSpan(
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.36,
              ),
              children: [
                TextSpan(
                  text: '$label ',
                  style: TextStyle(color: Colors.black.withValues(alpha: 0.4)),
                ),
                TextSpan(
                  text: ': $value',
                  style: const TextStyle(color: Colors.black),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAvatar(AppUser user) {
    Widget fallback() => Image.asset(
          'assets/images/user_avatar.png',
          width: 108,
          height: 135,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) {
            return Container(
              width: 108,
              height: 135,
              decoration: BoxDecoration(
                color: const Color(0xFF4FC3F7),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Icon(Icons.person, color: Colors.white, size: 48),
            );
          },
        );
    final url = repo.mediaUrl(user.avatarUrl);
    if (url.isEmpty) return fallback();
    return Image.network(
      url,
      width: 108,
      height: 135,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => fallback(),
    );
  }

  /// setUserActive rules: admins may toggle anyone (super admins only by a
  /// super admin), client admins only client-side users; never yourself.
  bool _canToggleActive(UserRole viewer, AppUser target, String? meId) {
    if (target.id == meId) return false;
    switch (viewer) {
      case UserRole.superAdmin:
        return true;
      case UserRole.manager:
        return target.role != UserRole.superAdmin;
      case UserRole.clientAdmin:
        return target.role.isClientSide;
      default:
        return false;
    }
  }

  bool _canEditUser(UserRole viewer, AppUser target) {
    if (viewer == UserRole.superAdmin) return true;
    if (viewer == UserRole.clientAdmin) {
      return target.role == UserRole.client;
    }
    if (viewer != UserRole.manager) return false;
    return target.role.isTechnicianLevel ||
        target.role == UserRole.clientAdmin ||
        target.role == UserRole.client;
  }

  Widget _buildMoreMenu(AppUser user) {
    final viewer = ref.watch(currentUserRoleProvider);
    final meId = ref.watch(currentUserProvider)?.id;
    final canEdit = _canEditUser(viewer, user);
    final canToggle = _canToggleActive(viewer, user, meId);
    final canDelete = canDeleteUsers(viewer) && user.id != meId;

    return PopupMenuButton<String>(
      enabled: canEdit || canToggle || canDelete,
      padding: EdgeInsets.zero,
      tooltip: 'More options',
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      onSelected: (value) {
        if (value == 'toggle') _toggleActive(user);
        if (value == 'delete') _confirmDelete(user);
        if (value == 'edit') _editUser(user);
      },
      itemBuilder: (_) => [
        if (canEdit)
          const PopupMenuItem(
            value: 'edit',
            child:
                Text('Edit user', style: TextStyle(fontFamily: 'Montserrat')),
          ),
        if (canToggle)
          PopupMenuItem(
            value: 'toggle',
            child: Text(
              user.isActive ? 'Mark Inactive' : 'Mark Active',
              style: const TextStyle(fontFamily: 'Montserrat'),
            ),
          ),
        if (canDelete)
          const PopupMenuItem(
            value: 'delete',
            child: Text(
              'Delete user',
              style: TextStyle(
                fontFamily: 'Montserrat',
                color: AppColors.error,
              ),
            ),
          ),
      ],
      child: const Icon(Icons.more_vert, color: Colors.black54, size: 16),
    );
  }

  Future<void> _editUser(AppUser user) async {
    // Super Admin may set a new password for any user. Stored passwords are
    // bcrypt hashes and cannot be shown, so the field starts empty: leaving it
    // empty keeps the current password, typing or generating one replaces it.
    final actorRole = ref.read(currentUserRoleProvider);
    final viewerIsSuperAdmin = actorRole == UserRole.superAdmin;
    final roleChoices = creatableUserRolesFor(
      actorRole,
      allowSuperAdmin: _isWeb && viewerIsSuperAdmin,
    );
    final selectedCompanies = user.companies.map((c) => c.id).toSet();
    List<backend.Company> companies;
    try {
      companies = await ref.read(repo.companiesProvider.future);
    } catch (e) {
      if (mounted) _snack('Could not load companies: $e', error: true);
      return;
    }
    if (!mounted) return;
    final signedInUser = ref.read(currentUserProvider);
    final ownCompanyIds = {
      for (final c in signedInUser?.companies ?? const <UserCompany>[]) c.id,
    };
    var dialogCompanies =
        actorRole == UserRole.clientAdmin && ownCompanyIds.isNotEmpty
            ? companies.where((c) => ownCompanyIds.contains(c.id)).toList()
            : companies;
    if (actorRole == UserRole.clientAdmin &&
        dialogCompanies.isEmpty &&
        user.companies.isNotEmpty) {
      dialogCompanies = [
        for (final c in user.companies)
          if (ownCompanyIds.isEmpty || ownCompanyIds.contains(c.id))
            backend.Company(id: c.id, name: c.name, branchName: c.branchName),
      ];
    }
    final usersAsync = ref.read(usersListProvider);
    final enforceSingleManager = _isWeb &&
        (actorRole == UserRole.superAdmin || actorRole == UserRole.manager);
    final existingManagersByCompany = enforceSingleManager
        ? existingCompanyManagersByCompany(
            companies: companies,
            users: usersAsync.valueOrNull ?? const <User>[],
            usersLoaded: usersAsync.hasValue,
            excludeUserId: user.id,
          )
        : const <int, String>{};
    final existingPhones = existingMobileNumbers(
      users: usersAsync.valueOrNull ?? const <User>[],
      companies: companies,
      excludeUserId: user.id,
      excludePhone: user.mobile,
    );
    final edit = await showDialog<EditUserDialogResult>(
      context: context,
      builder: (dialogContext) => EditUserDialog(
        userName: user.name,
        initialPhone: user.mobile,
        initialEmail: user.email,
        initialRole: user.role,
        initialAccessType: user.designation,
        roleChoices: roleChoices,
        companies: dialogCompanies,
        initialCompanyIds: selectedCompanies,
        initialAvatarUrl: user.avatarUrl,
        showPassword: viewerIsSuperAdmin,
        existingManagersByCompany: existingManagersByCompany,
        existingPhones: existingPhones,
      ),
    );
    if (edit == null || !mounted) return;
    setState(() => _busyId = user.id);
    String? avatarUrl;
    try {
      if (edit.pickedAvatar != null) {
        avatarUrl = await ref.read(repo.evergreenRepositoryProvider).uploadFile(
              edit.pickedAvatar!,
              folderName: 'avatar',
              fromBytes: !kIsWeb,
            );
      } else if (edit.clearAvatar) {
        avatarUrl = '';
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _busyId = null);
      _snack('Photo upload failed: $e', error: true);
      return;
    }
    final result = await ref.read(usersRepositoryProvider).updateUser(
          user.backendId,
          name: edit.name,
          phone: edit.phone,
          email: edit.email,
          role: edit.role,
          companyIds: edit.companyIds,
          designation: edit.designation,
          password: edit.password,
          avatarUrl: avatarUrl,
        );
    if (!mounted) return;
    setState(() => _busyId = null);
    result.fold(
      (failure) => _snack(failure.displayMessage, error: true),
      (message) async {
        if (_isWeb) {
          showWebSuccessToast(
            context,
            message.isNotEmpty ? message : 'User updated successfully!',
          );
        } else {
          _snack(message);
        }
        final signedIn = ref.read(currentUserProvider);
        if (signedIn?.id == user.id) {
          ref.read(authStateProvider.notifier).updateUser(
                signedIn!.copyWith(
                  name: edit.name,
                  phone: edit.phone,
                  email: edit.email,
                  role: edit.role,
                  designation: edit.designation ?? edit.role.designation,
                  profilePictureUrl: avatarUrl ?? signedIn.profilePictureUrl,
                  companies: [
                    for (final company in companies)
                      if (edit.companyIds.contains(company.id))
                        UserCompany(
                          id: company.id,
                          name: company.name,
                          branchName: company.branchName,
                        ),
                  ],
                ),
              );
          if (signedIn.phone != edit.phone) {
            _snack('Mobile number updated. Sign in again with the new number.');
            await ref.read(authRepositoryProvider).logout();
            ref.read(authStateProvider.notifier).logout();
            if (mounted) context.go(Routes.login);
            return;
          }
        }
        ref.invalidate(usersListProvider);
        ref.invalidate(repo.techniciansProvider);
        ref.invalidate(repo.companiesProvider);
      },
    );
  }

  String _localizedTabLabel(BuildContext context, String label) {
    final l10n = AppLocalizations.of(context);
    switch (label) {
      case 'All Users':
        return l10n?.allUsersCount ?? label;
      case 'Super Admin':
        return l10n?.superAdmins ?? label;
      case 'EG Managers':
        return l10n?.egManagersSection ?? label;
      case 'Company Managers':
        return l10n?.companyManagersSection ?? label;
      case 'POCs':
        return l10n?.pocsSection ?? label;
      case 'Service Engineers':
        return l10n?.serviceEngineersSection ?? label;
      default:
        return label;
    }
  }

  String _formatDate(DateTime? date) {
    if (date == null) return '-';
    final d = date.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.day)}-${two(d.month)}-${d.year}';
  }

  /// Resolves a creator id to a display name using the already-loaded users.
  /// Returns null when no creator id is available or it cannot be resolved,
  /// so the caller can show "Not Available" instead of guessing.
  String? _creatorName(String? createdBy) {
    if (createdBy == null || createdBy.trim().isEmpty) return null;
    final id = createdBy.trim();
    // Resolve against the loaded users by id OR phone, since older records
    // may store the creator's phone instead of an id.
    final users = ref.read(userProvider);
    for (final u in users) {
      if (u.id == id || u.mobile == id) return u.name;
    }
    final async = ref.read(usersListProvider);
    final list = async.valueOrNull;
    if (list != null) {
      for (final u in list) {
        if (u.id == id || u.phone == id) return u.name;
      }
    }
    // If it cannot be resolved to a known user, show the raw stored value.
    return id;
  }

  /// Open tickets currently owned by [user] from the cached task list.
  List<TechnicianActiveTask> _localActiveTasksFor(AppUser user) {
    final id = user.backendId;
    if (id <= 0) return const [];
    final tasks = ref.read(repo.tasksProvider).valueOrNull ?? const [];
    return [
      for (final t in tasks)
        if (t.deletedAt == null &&
            t.status != backend.TaskStatus.closed &&
            t.status != backend.TaskStatus.completed &&
            (t.technician?.id == id || t.acceptedBy?.id == id))
          TechnicianActiveTask(
            taskId: t.id,
            ticketNo: t.ticketNo,
            name: t.name,
            status: t.status.name,
          ),
    ];
  }

  Future<void> _deactivateWithReassign(
    AppUser user,
    List<TechnicianActiveTask> activeTasks,
  ) async {
    setState(() => _busyId = null);
    final reassignTo = await _askReassignBeforeDeactivate(user, activeTasks);
    if (reassignTo == null || !mounted) return;
    setState(() => _busyId = user.id);
    final retry = await ref.read(usersRepositoryProvider).setUserActive(
          user.backendId,
          isActive: false,
          reassignTo: reassignTo,
        );
    if (!mounted) return;
    setState(() => _busyId = null);
    retry.fold(
      (f) => _snack(f.displayMessage, error: true),
      (message) {
        _snack(message);
        ref.invalidate(usersListProvider);
        ref.invalidate(repo.techniciansProvider);
        ref.invalidate(repo.tasksProvider);
      },
    );
  }

  Future<void> _toggleActive(AppUser user) async {
    setState(() => _busyId = user.id);
    final makingInactive = user.isActive;

    // Show reassign UI before hitting the API when we already know this
    // service engineer owns open tickets (avoids silent deactivate if the
    // backend conflict payload is missing).
    if (makingInactive && user.role.isTechnicianLevel) {
      final localActive = _localActiveTasksFor(user);
      if (localActive.isNotEmpty) {
        await _deactivateWithReassign(user, localActive);
        return;
      }
    }

    final result = await ref.read(usersRepositoryProvider).setUserActive(
          user.backendId,
          isActive: !user.isActive,
        );
    if (!mounted) return;

    if (makingInactive && user.role.isTechnicianLevel && result.isLeft()) {
      final failure = result.fold((l) => l, (_) => null);
      if (failure != null && UsersRepository.isActiveTasksConflict(failure)) {
        await _deactivateWithReassign(
          user,
          UsersRepository.activeTasksFromFailure(failure),
        );
        return;
      }
    }

    setState(() => _busyId = null);
    result.fold(
      (failure) => _snack(failure.displayMessage, error: true),
      (message) {
        _snack(message);
        ref.invalidate(usersListProvider);
        ref.invalidate(repo.techniciansProvider);
      },
    );
  }

  /// Lists the technician's open tickets and returns the replacement engineer
  /// id, or null when cancelled.
  Future<int?> _askReassignBeforeDeactivate(
    AppUser user,
    List<TechnicianActiveTask> tasks,
  ) async {
    final candidates = ref
        .read(techniciansProvider)
        .where((t) => t.backendId != user.backendId && t.isActive)
        .toList();
    if (candidates.isEmpty) {
      _snack(
        'No other active service engineer is available to take these tasks.',
        error: true,
      );
      return null;
    }

    int? selectedId = candidates.first.backendId;
    return showDialog<int>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setLocal) {
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: const Text(
                'Active tasks on this engineer',
                style: TextStyle(
                  fontFamily: 'Montserrat',
                  fontWeight: FontWeight.w700,
                  fontSize: 17,
                ),
              ),
              content: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      tasks.isEmpty
                          ? '${user.name} still has active task(s). '
                              'Reassign them to another service engineer to mark '
                              'this account inactive.'
                          : '${user.name} still has ${tasks.length} active '
                              '${tasks.length == 1 ? 'task' : 'tasks'}. '
                              'Reassign ${tasks.length == 1 ? 'it' : 'them'} to another '
                              'service engineer to mark this account inactive.',
                      style: const TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 13.5,
                        height: 1.35,
                      ),
                    ),
                    if (tasks.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 160),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: tasks.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 6),
                          itemBuilder: (_, index) {
                            final task = tasks[index];
                            final label = task.ticketNo.isNotEmpty
                                ? task.ticketNo
                                : '#${task.taskId}';
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF6F8F6),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: const Color(0xFFE2E8E3),
                                ),
                              ),
                              child: Text(
                                '$label · ${task.name.isEmpty ? 'Task' : task.name} · ${task.status}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'Montserrat',
                                  fontSize: 12.5,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    const Text(
                      'Reassign to',
                      style: TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<int>(
                      initialValue: selectedId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                      items: [
                        for (final tech in candidates)
                          DropdownMenuItem(
                            value: tech.backendId,
                            child: Text(
                              tech.name,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontFamily: 'Montserrat'),
                            ),
                          ),
                      ],
                      onChanged: (value) {
                        if (value == null) return;
                        setLocal(() => selectedId = value);
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: selectedId == null
                      ? null
                      : () => Navigator.pop(ctx, selectedId),
                  style: FilledButton.styleFrom(
                    backgroundColor: _addGreen,
                  ),
                  child: const Text('Reassign & deactivate'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _confirmDelete(AppUser user) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Delete user',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        content: Text(
          'Delete ${user.name} (${user.mobile})? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busyId = user.id);
    final result =
        await ref.read(usersRepositoryProvider).deleteUser(user.backendId);
    if (!mounted) return;
    setState(() => _busyId = null);

    result.fold(
      (failure) => _snack(failure.displayMessage, error: true),
      (message) {
        _snack(message);
        ref.invalidate(usersListProvider);
        ref.invalidate(repo.techniciansProvider);
      },
    );
  }

  void _showCreateResult(String? result) {
    if (result == 'poc_created') {
      if (kIsWeb) {
        showWebSuccessToast(context, 'POC created successfully.');
      } else {
        _showMobileCreateSnack('POC created successfully.');
      }
    } else if (result == 'created') {
      if (kIsWeb) {
        showWebSuccessToast(context, 'User created successfully!');
      } else {
        _showMobileCreateSnack('User created successfully.');
      }
    } else if (result == 'email_failed') {
      if (kIsWeb) {
        showWebSuccessToast(
          context,
          'User created successfully! The login email could not be sent.',
        );
      } else {
        _showMobileCreateSnack(
          'User created, but the login email could not be sent.',
        );
      }
    }
  }

  /// Shown after Add User has popped. A snackbar fired during that pop is
  /// cleared with the route, so this waits until the list is current again
  /// and floats above the system navigation bar.
  void _showMobileCreateSnack(String message) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final bottom = MediaQuery.viewPaddingOf(context).bottom;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              message,
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
            backgroundColor: _addGreen,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
            margin: EdgeInsets.fromLTRB(16, 0, 16, bottom + 16),
          ),
        );
    });
  }

  void _snack(String message, {bool error = false, bool warning = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(color: Colors.white),
        ),
        backgroundColor: error
            ? AppColors.error
            : warning
                ? Colors.orange.shade800
                : _addGreen,
      ),
    );
  }
}

/// Lifts its child slightly while hovered (web cards).
class _WebUserHover extends StatefulWidget {
  const _WebUserHover({required this.child});
  final Widget child;

  @override
  State<_WebUserHover> createState() => _WebUserHoverState();
}

class _WebUserHoverState extends State<_WebUserHover> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        transform: Matrix4.translationValues(0, _hover ? -3 : 0, 0),
        child: widget.child,
      ),
    );
  }
}
