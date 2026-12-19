import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/features/amcs/data/amc_provider.dart';
import 'package:evergreen/features/amcs/presentation/screens/amcs_screen.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:evergreen/web/screens/web_companies_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingAmcRepository implements AmcRepository {
  final List<(int id, DateTime start, DateTime end, AmcType? amcType)>
      renewCalls = [];
  final List<(int id, bool isActive)> activeCalls = [];

  @override
  Future<Company?> renewCompany(
    Company company, {
    required DateTime startDate,
    required DateTime endDate,
    AmcType? amcType,
  }) async {
    renewCalls.add((company.id, startDate, endDate, amcType));
    return company;
  }

  @override
  Future<void> setCompanyActive(int id, {required bool isActive}) async {
    activeCalls.add((id, isActive));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final expiredEnd = today.subtract(const Duration(days: 15));
  final pastStart = today.subtract(const Duration(days: 380));
  final futureEnd = today.add(const Duration(days: 180));

  final expiredAmc = Company(
    id: 101,
    name: 'ColdTech Foods',
    branchName: 'Hyd',
    serviceType: CompanyServiceType.amc,
    amcType: AmcType.cAmc,
    startDate: pastStart,
    endDate: expiredEnd,
    isActive: true,
  );

  final activeAmc = Company(
    id: 102,
    name: 'FreshCool Dairy',
    branchName: 'Blr',
    serviceType: CompanyServiceType.amc,
    amcType: AmcType.ncAmc,
    startDate: pastStart,
    endDate: futureEnd,
    isActive: true,
  );

  final inactiveRegular = Company(
    id: 103,
    name: 'SubZero Logistics',
    branchName: 'Chennai',
    serviceType: CompanyServiceType.regular,
    isActive: false,
  );

  Widget buildList({
    required bool web,
    required List<Company> companies,
    required AmcRepository repo,
  }) {
    return ProviderScope(
      overrides: [
        currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
        currentUserProvider.overrideWithValue(
          const User(
            id: '1',
            name: 'Admin',
            email: 'admin@test.com',
            role: UserRole.superAdmin,
          ),
        ),
        companiesProvider.overrideWith((ref) async => companies),
        amcRepositoryProvider.overrideWithValue(repo),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: web ? const WebCompaniesScreen() : const AmcsScreen(),
      ),
    );
  }

  for (final isWeb in const [false, true]) {
    final surface = isWeb ? 'web' : 'mobile';

    testWidgets(
        'Company list ($surface) shows Mark as Active for inactive/expired companies and requires extending date before activating AMC',
        (tester) async {
      tester.view.physicalSize =
          isWeb ? const Size(1400, 1000) : const Size(430, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final repo = _RecordingAmcRepository();
      await tester.pumpWidget(
        buildList(web: isWeb, companies: [expiredAmc], repo: repo),
      );
      await tester.pumpAndSettle();

      expect(find.text('ColdTech Foods'), findsOneWidget);
      expect(find.text('Inactive'), findsWidgets);

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();

      expect(find.text('Mark as Active'), findsOneWidget);
      expect(find.text('Mark Inactive'), findsNothing);

      await tester.tap(find.text('Mark as Active'));
      await tester.pumpAndSettle();

      expect(find.text('Extend Date & Activate'), findsOneWidget);

      // Trying to activate without extending the end date is blocked.
      await tester.tap(
        find.byKey(const ValueKey('company-extend-activate-button')),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Please select an extended end date before activating'),
        findsOneWidget,
      );
      expect(repo.renewCalls, isEmpty);
      expect(repo.activeCalls, isEmpty);

      // Choose an extension term, then activate.
      await tester.tap(find.text('+1 Year'));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('company-extend-activate-button')),
      );
      await tester.pumpAndSettle();

      expect(repo.renewCalls, hasLength(1));
      expect(repo.renewCalls.first.$1, expiredAmc.id);
      expect(repo.renewCalls.first.$3.isAfter(today), isTrue);
      expect(repo.activeCalls, [(expiredAmc.id, true)]);
    });

    testWidgets(
        'Company list ($surface) shows Mark Inactive for active company and marks inactive on confirm',
        (tester) async {
      tester.view.physicalSize =
          isWeb ? const Size(1400, 1000) : const Size(430, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final repo = _RecordingAmcRepository();
      await tester.pumpWidget(
        buildList(web: isWeb, companies: [activeAmc], repo: repo),
      );
      await tester.pumpAndSettle();

      expect(find.text('Active'), findsWidgets);

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();

      expect(find.text('Mark Inactive'), findsOneWidget);
      expect(find.text('Mark as Active'), findsNothing);

      await tester.tap(find.text('Mark Inactive'));
      await tester.pumpAndSettle();

      expect(find.text('Mark company inactive?'), findsOneWidget);
      await tester.tap(find.text('Mark Inactive').last);
      await tester.pumpAndSettle();

      expect(repo.renewCalls, isEmpty);
      expect(repo.activeCalls, [(activeAmc.id, false)]);
    });

    testWidgets(
        'Company list ($surface) activates inactive Regular company directly via confirmation',
        (tester) async {
      tester.view.physicalSize =
          isWeb ? const Size(1400, 1000) : const Size(430, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final repo = _RecordingAmcRepository();
      await tester.pumpWidget(
        buildList(web: isWeb, companies: [inactiveRegular], repo: repo),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();

      expect(find.text('Mark as Active'), findsOneWidget);
      await tester.tap(find.text('Mark as Active'));
      await tester.pumpAndSettle();

      expect(find.text('Activate company?'), findsOneWidget);
      await tester.tap(find.text('Activate'));
      await tester.pumpAndSettle();

      expect(repo.renewCalls, isEmpty);
      expect(repo.activeCalls, [(inactiveRegular.id, true)]);
    });
  }
}
