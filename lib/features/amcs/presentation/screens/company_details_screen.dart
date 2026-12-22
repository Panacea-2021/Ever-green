import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/data/evergreen_repository.dart';
import '../../../../core/models/backend_models.dart';
import '../../../../core/router/routes.dart';
import '../../domain/models/amc_contract.dart';


const Color _trendDown = Color(0xFFBF0F0F);
const Color _trendUp = Color(0xFF106220);

/// Real count for a stat card plus its month-over-month trend, with the
/// loading / error state.
class _Stat {
  const _Stat(this.value, this.caption, {this.down = false, this.onRetry});
  final String value;
  final String caption;
  final bool down;
  final VoidCallback? onRetry;

  Color get trendColor => down || onRetry != null ? _trendDown : _trendUp;
}

/// Items created this calendar month vs last month, e.g. `50% vs Last Month`.
_Stat _trend(int total, Iterable<DateTime?> created, [DateTime? now]) {
  final today = now ?? DateTime.now();
  final thisMonth = DateTime(today.year, today.month);
  final lastMonth = DateTime(today.year, today.month - 1);
  var current = 0;
  var previous = 0;
  for (final d in created) {
    if (d == null) continue;
    final local = d.toLocal();
    if (!local.isBefore(thisMonth)) {
      current++;
    } else if (!local.isBefore(lastMonth)) {
      previous++;
    }
  }
  final pct = previous == 0
      ? (current == 0 ? 0 : 100)
      : (((current - previous) / previous) * 100).round().abs();
  return _Stat(
    '$total',
    '$pct% vs Last Month',
    down: current < previous,
  );
}

_Stat _statOf<T>(
  AsyncValue<List<T>> async, {
  required bool Function(T) where,
  required DateTime? Function(T) createdAt,
  required VoidCallback onRetry,
}) {
  return async.when(
    skipLoadingOnRefresh: true,
    loading: () => const _Stat('…', 'Loading'),
    error: (_, __) => _Stat('–', 'Failed to load · Retry', onRetry: onRetry),
    data: (all) {
      final items = all.where(where).toList();
      return _trend(items.length, items.map(createdAt));
    },
  );
}

class CompanyDetailsScreen extends ConsumerWidget {
  final String companyId;
  final String? companyName;
  final String? location;
  final String? imageUrl;

  const CompanyDetailsScreen({
    super.key,
    required this.companyId,
    this.companyName,
    this.location,
    this.imageUrl,
  });

  /// Stock header used when the company has no image or it fails to load.
  static Widget _defaultHeader() => Image.asset(
        'assets/images/company_header_bg.webp',
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.orange.shade400, Colors.orange.shade700],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = int.tryParse(companyId);
    final companiesAsync = ref.watch(companiesProvider);
    Company? company;
    for (final c in companiesAsync.valueOrNull ?? const <Company>[]) {
      if (c.id == id) company = c;
    }
    final name = company?.name ?? companyName ?? '';
    final place = company == null
        ? (location ?? '')
        : (company.branchName.isNotEmpty
            ? company.branchName
            : (company.location ?? ''));
    final tasks = _statOf<ServiceTask>(
      ref.watch(tasksProvider),
      where: (t) => id != null && t.company?.id == id,
      createdAt: (t) => t.createdAt,
      onRetry: () => ref.invalidate(tasksProvider),
    );
    final equipments = _statOf<Equipment>(
      ref.watch(equipmentsProvider(id)),
      where: (e) => true,
      createdAt: (e) => DateTime.tryParse('${e.raw['created_at'] ?? ''}'),
      onRetry: () => ref.invalidate(equipmentsProvider),
    );

    final headerImage = mediaUrl(company?.imageUrl ?? company?.logo ?? imageUrl);

    return Scaffold(
      backgroundColor: Colors.white,
      body: SingleChildScrollView(
        child: Column(
          children: [
            SizedBox(
              width: double.infinity,
              height: 780,
              child: Stack(
          children: [
            // Header Image - 344px height, full width
            Positioned(
              left: 0,
              top: 0,
              right: 0,
              height: 344,
              child: headerImage.startsWith('http')
                  ? Image.network(
                      headerImage,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => _defaultHeader(),
                    )
                  : _defaultHeader(),
            ),

            // Back Arrow - left: 16px, top: 54px, size: 24px
            Positioned(
              left: 16,
              top: 54,
              child: GestureDetector(
                onTap: () => context.pop(),
                child: SvgPicture.asset(
                  'assets/images/arrow_back_white.svg',
                  width: 24,
                  height: 24,
                ),
              ),
            ),

            // Title "Company Details" - centered, top: 54px
            const Positioned(
              left: 0,
              right: 0,
              top: 54,
              child: Center(
                child: Text(
                  'Company Details',
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                    letterSpacing: -0.6,
                  ),
                ),
              ),
            ),

            // Company Name - left: 16px, positioned cleanly below the 344px header image
            Positioned(
              left: 16,
              top: 362,
              right: 16,
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  color: Colors.black,
                  letterSpacing: -0.6,
                ),
              ),
            ),

            // Location Icon - left: 16px, top: 398px, size: 16px
            Positioned(
              left: 16,
              top: 398,
              child: SvgPicture.asset(
                'assets/images/location_green.svg',
                width: 16,
                height: 16,
              ),
            ),

            // Location Text - left: 38px, top: 397px
            Positioned(
              left: 38,
              top: 397,
              right: 16,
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

            // Tasks Card - left: 16px, top: 444px, w: 361px, h: 151px
            Positioned(
              left: 16,
              top: 444,
              child: _buildStatCard(
                context,
                title: 'Tasks',
                stat: tasks,
                iconAsset: 'assets/images/icon_task.svg',
                chevronLeft: 308, // Tasks card chevron position
                onTap: () {
                  context.push(
                    '${Routes.companyTasks}/$companyId',
                    extra: {'companyName': name},
                  );
                },
              ),
            ),

            // Equipments Card - left: 16px, top: 610px, w: 361px, h: 151px
            Positioned(
              left: 16,
              top: 610,
              child: _buildStatCard(
                context,
                title: 'Equipments',
                stat: equipments,
                iconAsset: 'assets/images/icon_wrench.svg',
                chevronLeft: 312, // Equipments card chevron position
                onTap: () {
                  context.push(
                    '${Routes.companyEquipments}/$companyId',
                    extra: {'companyName': name},
                  );
                },
              ),
            ),
          ],
        ),
            ),
            _CompanyContactsSection(
              company: company,
              loading: companiesAsync.isLoading && company == null,
            ),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  Widget _buildStatCard(
    BuildContext context, {
    required String title,
    required _Stat stat,
    required String iconAsset,
    required double chevronLeft,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 361,
        height: 151,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(32),
          boxShadow: const [
            BoxShadow(
              color: Color(0xBFE0D9EE), // rgba(224,217,238,0.75)
              blurRadius: 32,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // Blue Circle Background - left: 15px, top: 17px, size: 34px
            Positioned(
              left: 15,
              top: 17,
              child: Container(
                width: 34,
                height: 34,
                decoration: const BoxDecoration(
                  color: Color(0xFFEAF5FA),
                  shape: BoxShape.circle,
                ),
              ),
            ),

            // Icon inside circle - left: 23px, top: 24px (for task), left: 24px, top: 26px (for wrench)
            Positioned(
              left: title == 'Tasks' ? 23 : 24,
              top: title == 'Tasks' ? 24 : 26,
              child: SvgPicture.asset(
                iconAsset,
                width: title == 'Tasks' ? 18 : 16,
                height: title == 'Tasks' ? 18 : 16,
                colorFilter: const ColorFilter.mode(
                  Color(0xFF5B899E),
                  BlendMode.srcIn,
                ),
              ),
            ),

            // Title - left: 63px, top: 24px
            Positioned(
              left: 63,
              top: 24,
              child: Text(
                title,
                style: const TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Color(0x99000000), // rgba(0,0,0,0.6)
                  letterSpacing: -0.48,
                ),
              ),
            ),

            // Green Chevron Button - right side, top: 22px, size: 24px
            Positioned(
              left: chevronLeft,
              top: 22,
              child: SvgPicture.asset(
                'assets/images/chevron_right_green.svg',
                width: 24,
                height: 24,
              ),
            ),

            // Value - left: 23px, top: 63px
            Positioned(
              left: 23,
              top: 63,
              child: Text(
                stat.value,
                style: const TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 32,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF5B899E),
                  letterSpacing: -0.96,
                ),
              ),
            ),

            // Bar Chart Image - positioned at bottom right
            // Tasks: left: 271px, top: 89px, w: 61px, h: 41px
            // Equipments: left: 278px, top: 93px, w: 61px, h: 41px
            Positioned(
              left: title == 'Tasks' ? 271 : 278,
              top: title == 'Tasks' ? 89 : 93,
              child: Transform.flip(
                flipY: true,
                child: Transform.rotate(
                  angle: 3.14159, // 180 degrees
                  child: Image.asset(
                    'assets/images/bar_chart.webp',
                    width: 61,
                    height: 41,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
            ),

            // Trend arrow - left: 18px, top: 114px, size: 20px
            // (asset points up; flipped for a decrease)
            if (stat.onRetry == null)
              Positioned(
                left: 18,
                top: 114,
                child: Transform.flip(
                  flipY: stat.down,
                  child: SvgPicture.asset(
                    'assets/images/arrow_down_red.svg',
                    width: 20,
                    height: 20,
                    colorFilter: ColorFilter.mode(
                      stat.trendColor,
                      BlendMode.srcIn,
                    ),
                  ),
                ),
              ),

            // Change Text - left: 42px, top: 116px
            Positioned(
              left: stat.onRetry == null ? 42 : 23,
              top: 116,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: stat.onRetry,
                child: Text(
                  stat.caption,
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: stat.trendColor,
                    letterSpacing: -0.36,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The company's manager and POCs, read from the company already loaded
/// for this page. That list includes them, so contacts do not wait for
/// every user in the system.
class _CompanyContactsSection extends StatelessWidget {
  const _CompanyContactsSection({
    required this.company,
    required this.loading,
  });

  final Company? company;
  final bool loading;

  static const Color _green = Color(0xFF106220);

  @override
  Widget build(BuildContext context) {
    final manager = _managerOf(company);
    final pocs = _pocsOf(company);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Company Contacts',
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: Colors.black,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 12),
          if (loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            _card(
              icon: Icons.manage_accounts_outlined,
              title: 'Company Manager',
              children: [
                if (manager == null)
                  _row(Icons.person_outline, 'Name', 'Not Assigned')
                else ..._person(manager),
              ],
            ),
            const SizedBox(height: 16),
            _card(
              icon: Icons.people_outline,
              title: 'Points of Contact',
              count: pocs.length,
              children: [
                if (pocs.isEmpty)
                  _row(Icons.person_outline, 'POC', 'Not Assigned')
                else
                  for (var i = 0; i < pocs.length; i++) ...[
                    if (i > 0) ...[
                      const SizedBox(height: 12),
                      const Divider(height: 1),
                      const SizedBox(height: 12),
                    ],
                    ..._person(pocs[i]),
                  ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  static _Contact? _managerOf(Company? company) {
    if (company == null) return null;
    final name = company.managerName.trim();
    final email = (company.pocEmail ?? '').trim();
    final phone = company.managerPhone.trim();
    if (name.isEmpty && email.isEmpty && phone.isEmpty) return null;
    return _Contact(name: name, email: email, phone: phone);
  }

  static List<_Contact> _pocsOf(Company? company) {
    if (company == null) return const [];
    final pocs = <_Contact>[];
    for (final raw in company.clients) {
      final name = '${raw['name'] ?? raw['full_name'] ?? ''}'.trim();
      final email = '${raw['email'] ?? ''}'.trim();
      final phone = '${raw['phone'] ?? ''}'.trim();
      if (name.isEmpty && email.isEmpty && phone.isEmpty) continue;
      pocs.add(_Contact(name: name, email: email, phone: phone));
    }
    return pocs;
  }

  List<Widget> _person(_Contact u) {
    final name = u.name.isNotEmpty ? u.name : 'Unknown';
    final email = u.email.isEmpty ? 'Not Available' : u.email;
    final mobile = u.phone.isEmpty ? 'Not Available' : u.phone;
    return [
      _row(Icons.person_outline, 'Name', name),
      const SizedBox(height: 8),
      _row(Icons.email_outlined, 'Email', email),
      const SizedBox(height: 8),
      _row(Icons.phone_outlined, 'Mobile', mobile),
    ];
  }

  Widget _card({
    required IconData icon,
    required String title,
    required List<Widget> children,
    int? count,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0xBFE0D9EE),
            blurRadius: 32,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: _green.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: _green, size: 20),
              ),
              const SizedBox(width: 12),
              Text(
                title,
                style: const TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Color(0x99000000),
                ),
              ),
              if (count != null && count > 0) ...[
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: _green.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$count',
                    style: const TextStyle(
                      fontFamily: 'Montserrat',
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: _green,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }

  Widget _row(IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, size: 16, color: _green),
        const SizedBox(width: 8),
        Text(
          '$label: ',
          style: const TextStyle(
            fontFamily: 'Montserrat',
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Color(0x99000000),
          ),
        ),
        Expanded(
          child: Text(
            value,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: 'Montserrat',
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Colors.black,
            ),
          ),
        ),
      ],
    );
  }
}

class _Contact {
  const _Contact({
    required this.name,
    required this.email,
    required this.phone,
  });

  final String name;
  final String email;
  final String phone;
}
