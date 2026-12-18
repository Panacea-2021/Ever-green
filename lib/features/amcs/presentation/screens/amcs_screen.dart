import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/auth/permissions.dart';
import '../../../../core/data/evergreen_repository.dart';
import '../../../../core/models/backend_models.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/widgets/scaffold_with_bottom_nav.dart';
import '../../../../shared/providers/auth_state_provider.dart';
import '../../../../shared/widgets/app_drawer.dart';
import '../../../../shared/widgets/count_badge.dart';
import '../../../../shared/widgets/custom_menu_icon.dart';
import '../../domain/models/amc_contract.dart';
import '../../../branches/data/branch_provider.dart';
import '../../../branches/domain/branch.dart';
import '../../../branches/presentation/widgets/branch_picker.dart';
import '../widgets/amc_async_states.dart';
import '../widgets/company_status_dialogs.dart';

/// Service-type filter chips: label -> predicate.
enum _TypeFilter {
  all('All'),
  cAmc('C-AMC'),
  ncAmc('NC-AMC'),
  nonAmc('Non AMC'),
  regular('Regular');

  const _TypeFilter(this.label);
  final String label;

  bool matches(Company c) => switch (this) {
        _TypeFilter.all => true,
        _TypeFilter.cAmc => c.isAmc && c.amcType == AmcType.cAmc,
        _TypeFilter.ncAmc => c.isAmc && c.amcType == AmcType.ncAmc,
        _TypeFilter.nonAmc => c.serviceType == CompanyServiceType.nonAmc,
        _TypeFilter.regular => c.serviceType == CompanyServiceType.regular,
      };
}

class AmcsScreen extends ConsumerStatefulWidget {
  const AmcsScreen({super.key});

  @override
  ConsumerState<AmcsScreen> createState() => _AmcsScreenState();
}

class _AmcsScreenState extends ConsumerState<AmcsScreen> {
  final TextEditingController _searchController = TextEditingController();
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  String _searchQuery = '';
  String? _branchFilter;
  _TypeFilter _serviceTypeFilter = _TypeFilter.all;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.invalidate(companiesProvider);
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool _matchesBranch(Company c) {
    final bf = _branchFilter?.trim().toLowerCase();
    if (bf == null || bf.isEmpty) return true;
    return c.branchName.trim().toLowerCase() == bf;
  }

  List<Company> _visible(List<Company> companies) => _searched(companies)
      .where(_matchesBranch)
      .where(_serviceTypeFilter.matches)
      .toList();

  /// [companies] matching the search box, before the service-type filter.
  List<Company> _searched(List<Company> companies) {
    final q = _searchQuery.trim().toLowerCase();
    return companies.where((c) {
      if (q.isEmpty) return true;
      return [
        c.name,
        c.branchName,
        c.location ?? '',
        c.email,
        c.poc?.name ?? '',
        c.poc?.phone ?? '',
        c.pocEmail ?? '',
        c.serviceLabel,
        c.parentCompanyName ?? '',
      ].any((v) => v.toLowerCase().contains(q));
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final companiesAsync = ref.watch(companiesProvider);
    final managedBranches =
        ref.watch(branchesProvider).valueOrNull ?? const <Branch>[];
    final canManage =
        Permissions.canManageAmcs(ref.watch(currentUserRoleProvider));
    final allCompanies = companiesAsync.valueOrNull ?? const <Company>[];
    final branchOptions = collectBranchFilterOptions(
      managedBranches: managedBranches,
      itemBranches: allCompanies.map((c) => c.branchName),
    );
    final searched = _searched(allCompanies);
    final branchMatched = searched.where(_matchesBranch).toList();
    final counts = {
      for (final t in _TypeFilter.values)
        t: branchMatched.where(t.matches).length,
    };
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
          _scaffoldKey.currentState?.closeDrawer();
          return;
        }
        context.go(Routes.home);
      },
      child: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: Scaffold(
          key: _scaffoldKey,
          backgroundColor: Colors.white,
        resizeToAvoidBottomInset: true,
        drawer: const AppDrawer(),
        body: Stack(
          children: [
            // Background image - separate layer
            Positioned.fill(
              child: Image.asset(
                'assets/images/home_bg.png',
                fit: BoxFit.cover,
                color: Colors.white.withValues(alpha: 0.7),
                colorBlendMode: BlendMode.srcOver,
                errorBuilder: (context, error, stackTrace) {
                  return Container(color: Colors.white);
                },
              ),
            ),
            // Main content
            SafeArea(
              bottom: false,
              child: Column(
                children: [
                  // Header
                  _buildHeader(context),

                  // Search Bar
                  _buildSearchBar(),

                  // Service-type filter chips (C AMC / NC AMC / Non-AMC / Regular)
                  _buildTypeFilter(
                    companiesAsync.hasValue ? counts : const {},
                  ),
                  if (branchOptions.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    BranchFilterStrip(
                      branches: branchOptions,
                      selectedBranch: _branchFilter,
                      onSelected: (v) => setState(() => _branchFilter = v),
                    ),
                  ],

                  const SizedBox(height: 12),

                  if (companiesAsync.hasValue) ...[
                    CountHeader(
                      label: _serviceTypeFilter == _TypeFilter.all
                          ? 'Companies'
                          : _serviceTypeFilter.label,
                      count: counts[_serviceTypeFilter] ?? 0,
                    ),
                    const SizedBox(height: 10),
                  ],

                  // Company Cards List — filtered by search + service type
                  Expanded(
                    child: companiesAsync.when(
                      skipLoadingOnRefresh: true,
                      loading: () => const AmcLoadingState(),
                      error: (e, _) => AmcErrorState(
                        error: e,
                        onRetry: () => ref.invalidate(companiesProvider),
                      ),
                      data: (companies) {
                        final visible = _visible(companies);
                        return RefreshIndicator(
                          color: _green,
                          onRefresh: () =>
                              ref.refresh(companiesProvider.future),
                          child: visible.isEmpty
                              ? ListView(
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  children: [
                                    SizedBox(
                                      height: 260,
                                      child: AmcEmptyState(
                                        message: companies.isEmpty
                                            ? canManage
                                                ? 'No companies yet'
                                                : 'No companies are linked to your account. Ask your administrator to link your user to the company.'
                                            : 'No companies found',
                                      ),
                                    ),
                                  ],
                                )
                              : ListView.builder(
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  padding: EdgeInsets.fromLTRB(
                                    17,
                                    0,
                                    17,
                                    ScaffoldWithBottomNav.bottomInset(context),
                                  ),
                                  itemCount: visible.length,
                                  itemBuilder: (context, index) {
                                    return _buildCompanyCard(visible[index]);
                                  },
                                ),
                        );
                      },
                    ),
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
  // ---------------------------------------------------------------------------
  //  Company card 3-dots menu
  // ---------------------------------------------------------------------------

  static const Color _green = Color(0xFF106220);
  static const Color _danger = Color(0xFFD32F2F);

  Future<void> _showCompanyMenu(Company company, Offset at) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final size = overlay.size;
    final position = RelativeRect.fromLTRB(
      (at.dx - 200).clamp(8.0, size.width - 8),
      at.dy + 8,
      size.width - at.dx,
      size.height - at.dy,
    );

    final choice = await showMenu<String>(
      context: context,
      position: position,
      color: Colors.white,
      elevation: 10,
      constraints: const BoxConstraints(minWidth: 210, maxWidth: 260),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      items: [
        _companyPopupItem('edit', Icons.edit_outlined, 'Edit Company'),
        if (company.hasActiveStatus)
          _companyPopupItem(
            'inactive',
            Icons.block,
            'Mark Inactive',
            danger: true,
          )
        else
          _companyPopupItem(
            'active',
            Icons.check_circle_outline,
            'Mark as Active',
          ),
      ],
    );

    if (choice == null || !mounted) return;
    switch (choice) {
      case 'edit':
        _editCompany(company);
      case 'inactive':
        handleCompanyStatusChange(context, ref, company, activate: false);
      case 'active':
        handleCompanyStatusChange(context, ref, company, activate: true);
    }
  }

  PopupMenuItem<String> _companyPopupItem(
    String value,
    IconData icon,
    String label, {
    bool danger = false,
  }) {
    final color = danger ? _danger : const Color(0xFF1F1F1F);
    return PopupMenuItem<String>(
      value: value,
      height: 46,
      child: Row(
        children: [
          Icon(icon, size: 19, color: danger ? _danger : _green),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _editCompany(Company company) async {
    await context.push<Object?>(
      '${Routes.createAmc}?companyId=${company.id}',
      extra: <String, dynamic>{'companyId': company.id, 'company': company},
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Menu Icon
          Builder(
            builder: (context) => CustomMenuIcon(
              onTap: () => Scaffold.of(context).openDrawer(),
            ),
          ),

          // Title
          const Text(
            'Companies',
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: Colors.black,
              letterSpacing: -0.6,
            ),
          ),

          // Right Icons
          Row(
            children: [
              GestureDetector(
                onTap: () => context.push(Routes.scanner),
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: const BoxDecoration(
                    color: Color(0xFFF5F5F5),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.qr_code_scanner,
                    color: Colors.black54,
                    size: 20,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: () => context.push(Routes.notifications),
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: const BoxDecoration(
                    color: Color(0xFFF5F5F5),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.notifications_outlined,
                    color: Colors.black54,
                    size: 20,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Chips with the number of (searched) companies of each type.
  Widget _buildTypeFilter(Map<_TypeFilter, int> counts) {
    const types = _TypeFilter.values;
    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: types.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (_, i) {
          final type = types[i];
          final sel = _serviceTypeFilter == type;
          return GestureDetector(
            onTap: () => setState(() => _serviceTypeFilter = type),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
              decoration: BoxDecoration(
                color: sel ? _green : Colors.white,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: sel ? _green : const Color(0xFFE0E0E0),
                  width: 1.2,
                ),
                boxShadow: sel
                    ? [
                        BoxShadow(
                          color: _green.withValues(alpha: 0.25),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ]
                    : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    type.label,
                    style: TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: sel ? Colors.white : const Color(0xFF1F1F1F),
                    ),
                  ),
                  if (counts[type] != null) ...[
                    const SizedBox(width: 6),
                    CountBadge(
                      counts[type]!,
                      key: Key('companyTypeCount-${type.name}'),
                      onDark: sel,
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      child: TextField(
        controller: _searchController,
        onChanged: (v) => setState(() => _searchQuery = v),
        cursorColor: const Color(0xFF2E7D32),
        textAlignVertical: TextAlignVertical.center,
        style: const TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 16,
          fontWeight: FontWeight.w500,
          color: Colors.black87,
        ),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: Colors.white,
          hintText: 'Search Companies',
          hintStyle: TextStyle(
            fontFamily: 'Montserrat',
            fontSize: 16,
            fontWeight: FontWeight.w400,
            color: Colors.black.withValues(alpha: 0.25),
          ),
          prefixIcon: Icon(
            Icons.search,
            color: Colors.black.withValues(alpha: 0.3),
            size: 24,
          ),
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(32),
            borderSide: const BorderSide(
              color: Color(0xFF2E7D32),
              width: 1.5,
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(32),
            borderSide: const BorderSide(
              color: Color(0xFF2E7D32),
              width: 1.5,
            ),
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(32),
            borderSide: const BorderSide(
              color: Color(0xFF2E7D32),
              width: 1.5,
            ),
          ),
        ),
      ),
    );
  }

  Widget _infoRow(
    IconData icon,
    String label,
    String value, {
    double size = 14,
  }) {
    return Row(
      children: [
        Icon(icon, color: Colors.black54, size: size),
        const SizedBox(width: 7),
        Expanded(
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
                  text: label,
                  style: TextStyle(color: Colors.black.withValues(alpha: 0.4)),
                ),
                TextSpan(
                  text: ' : ${value.isEmpty ? '—' : value}',
                  style: const TextStyle(color: Colors.black),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _footerDate(String label, String value) {
    return RichText(
      text: TextSpan(
        style: const TextStyle(
          fontFamily: 'Montserrat',
          fontSize: 14,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.42,
        ),
        children: [
          TextSpan(
            text: label,
            style: TextStyle(color: Colors.black.withValues(alpha: 0.4)),
          ),
          TextSpan(
            text: ': $value',
            style: const TextStyle(color: Colors.black),
          ),
        ],
      ),
    );
  }

  Widget _buildCompanyCard(Company company) {
    final place = [company.branchName, company.location]
        .whereType<String>()
        .where((value) => value.trim().isNotEmpty)
        .toSet()
        .join(' · ');
    final start = company.amcStartDay;
    final end = company.amcEndDay;
    final canManage =
        Permissions.canManageAmcs(ref.watch(currentUserRoleProvider));
    final active = company.hasActiveStatus;

    return GestureDetector(
      onTap: () {
        context.push(
          '${Routes.companyDetails}/${company.id}',
          extra: {
            'companyName': company.name,
            'location': place,
            'imageUrl': mediaUrl(company.logo),
          },
        );
      },
      child: Container(
        height: 221,
        margin: const EdgeInsets.only(bottom: 17),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(32),
          boxShadow: const [
            BoxShadow(
              color: Color(0xFFE0D9EE), // Purple shadow from Figma
              blurRadius: 32,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: Stack(
          children: [
            // Company logo - left side
            Positioned(
              left: 15,
              top: 19,
              child: CompanyLogo(
                url: mediaUrl(company.logo),
                width: 108,
                height: 135,
              ),
            ),

            // Company Name
            Positioned(
              left: 138,
              top: 16,
              right: canManage ? 44 : 16,
              child: Text(
                company.name,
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

            // More options button (admin roles only)
            if (canManage)
              Positioned(
                right: 12,
                top: 10,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (details) => _showCompanyMenu(company, details.globalPosition),
                  child: const Padding(
                    padding: EdgeInsets.all(10),
                    child: Icon(
                      Icons.more_vert,
                      color: Colors.black54,
                      size: 18,
                    ),
                  ),
                ),
              ),

            // Location icon
            const Positioned(
              left: 136,
              top: 48,
              child: Icon(
                Icons.location_on,
                color: Color(0xFF125420),
                size: 16,
              ),
            ),

            // Location text (kept clear of the badge at left: 242)
            Positioned(
              left: 158,
              top: 47,
              width: 80,
              child: Text(
                place,
                maxLines: 1,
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

            // Active badge
            Positioned(
              left: 242,
              right: 12,
              top: 44,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  constraints:
                      const BoxConstraints(minWidth: 70, minHeight: 25),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: active
                        ? const Color(0xFFEBF0EA)
                        : (kIsWeb
                            ? const Color(0xFFFDECEC)
                            : const Color(0xFFFFE4E6)),
                    border: (!kIsWeb && !active)
                        ? Border.all(color: const Color(0xFFFECDD3), width: 1)
                        : null,
                    borderRadius: BorderRadius.circular(48),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: active
                              ? const Color(0xFF125420)
                              : (kIsWeb
                                  ? const Color(0xFFC62828)
                                  : const Color(0xFFB91C1C)),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          active ? 'Active' : 'Inactive',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: active
                                ? const Color(0xFF125420)
                                : (kIsWeb
                                    ? const Color(0xFFC62828)
                                    : const Color(0xFFB91C1C)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Parent and child companies are shown from the linked hierarchy.
            Positioned(
              left: 137,
              top: 79,
              right: 12,
              child: company.isUndertaking
                  ? _infoRow(
                      Icons.account_tree_outlined,
                      'Sites',
                      '${company.childCompanyCount} linked companies',
                    )
                  : company.parentCompanyName != null
                      ? _infoRow(
                          Icons.account_tree_outlined,
                          'Under',
                          company.parentCompanyName!,
                        )
                      : _infoRow(
                          Icons.person,
                          'POC',
                          company.poc?.name ?? '',
                        ),
            ),

            // Email row
            Positioned(
              left: 137,
              top: 108,
              right: 12,
              child: _infoRow(
                Icons.email,
                'Company email',
                company.email,
              ),
            ),

            // Mobile row
            Positioned(
              left: 139,
              top: 138,
              right: 12,
              child: _infoRow(
                Icons.phone,
                'Mobile',
                company.poc?.phone ?? '',
                size: 12,
              ),
            ),

            // Footer with dates (only AMC companies carry contract dates)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                height: 52,
                decoration: const BoxDecoration(
                  color: Color(0xFFEBF0EA),
                  borderRadius: BorderRadius.only(
                    bottomLeft: Radius.circular(32),
                    bottomRight: Radius.circular(32),
                  ),
                ),
                child: Row(
                  children: [
                    const SizedBox(width: 19),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: _footerDate(
                          'Start ',
                          company.isAmc && start != null
                              ? '${displayDate(start)} '
                              : '— ',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: _footerDate(
                          'End ',
                          company.isAmc && end != null ? longDate(end) : '—',
                        ),
                      ),
                    ),
                    const SizedBox(width: 19),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
