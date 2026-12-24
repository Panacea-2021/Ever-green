import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/features/amcs/data/amc_provider.dart';
import 'package:evergreen/features/amcs/domain/models/amc_contract.dart';
import 'package:evergreen/features/amcs/presentation/screens/amc_renewals_screen.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/users/data/user_provider.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';

/// A production-shaped company row: `service_type` / `amc_type` NULL (created
/// before the field existed) but with contract dates.
Company legacyCompany({
  int id = 4,
  String? start = '2026-10-01T00:00:00.000Z',
  String? end = '2026-10-30T00:00:00.000Z',
  bool isActive = true,
}) {
  return Company.fromJson({
    'id': id,
    'name': 'sai testing',
    'branch_name': '9963477567',
    'email': 'co@x.com',
    'gst_number': '36AAAAA0000A1Z5',
    'location': 'Hyderabad',
    'logo': 'uploads/logo/a.png',
    'service_type': null,
    'amc_type': null,
    'start_date': start,
    'end_date': end,
    'is_active': isActive,
    'poc_details': null,
  });
}

void main() {
  final now = DateTime(2026, 10, 27, 9, 30);

  group('legacy AMC mapping (NULL service_type)', () {
    test('a NULL-service-type company with an end date is an AMC', () {
      final c = legacyCompany();
      expect(c.serviceType, isNull);
      expect(c.isLegacyAmc, isTrue);
      expect(c.isAmc, isTrue);

      final contract = AmcContract.fromCompany(c)!;
      expect(contract.id, '4');
      expect(contract.startDate, DateTime(2026, 10, 1));
      expect(contract.endDate, DateTime(2026, 10, 30));
      expect(contract.serviceType, 'AMC');
      expect(contract.amcCategory, '');
    });

    test('an expired contract shows as inactive', () {
      final expired = legacyCompany(end: '2026-10-01T00:00:00.000Z');
      final current = legacyCompany(end: '2099-10-01T00:00:00.000Z');
      final markedOff = legacyCompany(isActive: false, end: '2099-10-01T00:00:00.000Z');
      expect(expired.isContractExpired, isTrue);
      expect(expired.hasActiveStatus, isFalse);
      expect(current.hasActiveStatus, isTrue);
      expect(markedOff.hasActiveStatus, isFalse);
    });

    test('a NULL-service-type company without an end date is not', () {
      final c = legacyCompany(start: null, end: null);
      expect(c.isAmc, isFalse);
      expect(AmcContract.fromCompany(c), isNull);
    });

    test('explicit Non-AMC / Regular companies stay excluded', () {
      for (final type in ['non_amc', 'regular']) {
        final c = Company.fromJson({
          'id': 1,
          'name': 'X',
          'service_type': type,
          'end_date': '2026-10-30T00:00:00.000Z',
        });
        expect(c.isAmc, isFalse, reason: type);
        expect(AmcContract.fromCompany(c), isNull, reason: type);
      }
    });

    test('production rows: only "sai testing" is due for renewal', () {
      final contracts = amcContractsFrom([
        legacyCompany(id: 1, end: '2038-10-04T00:00:00.000Z'),
        legacyCompany(id: 2, end: '2033-10-03T00:00:00.000Z'),
        legacyCompany(id: 3, end: '2027-11-30T00:00:00.000Z'),
        legacyCompany(id: 4, end: '2026-10-30T00:00:00.000Z'),
      ]);
      expect(contracts, hasLength(4));
      final sai = contracts.singleWhere((c) => c.id == '4');
      expect(sai.daysUntilExpiry(now), 3);
      expect(sai.status(now), AmcStatus.expiringSoon);
      expect(
        contracts.where((c) => c.status(now) != AmcStatus.active).map((c) => c.id),
        ['4'],
      );
    });
  });

  group('expiry windows', () {
    AmcContract endingOn(String day) =>
        AmcContract.fromCompany(legacyCompany(end: '${day}T00:00:00.000Z'))!;

    test('ends today: expiring soon, 0 days', () {
      final c = endingOn('2026-10-27');
      expect(c.daysUntilExpiry(now), 0);
      expect(c.status(now), AmcStatus.expiringSoon);
    });

    test('30 days out is expiring soon, 31 is active', () {
      expect(endingOn('2026-11-26').status(now), AmcStatus.expiringSoon);
      expect(endingOn('2026-11-27').status(now), AmcStatus.active);
    });

    test('ended yesterday is expired', () {
      final c = endingOn('2026-10-26');
      expect(c.daysUntilExpiry(now), -1);
      expect(c.status(now), AmcStatus.expired);
    });

    test('renewalsFrom drops inactive companies and active contracts', () {
      final contracts = amcContractsFrom([
        legacyCompany(id: 1, end: '2099-01-01T00:00:00.000Z'),
        legacyCompany(id: 2, end: '2020-01-01T00:00:00.000Z'),
        legacyCompany(id: 3, end: '2020-01-01T00:00:00.000Z', isActive: false),
      ]);
      final due = renewalsFrom(contracts);
      expect(due.map((c) => c.id), ['2']);
    });
  });

  group('renewCompanyBody', () {
    test('legacy company: sends AMC service type, chosen AMC type, dates', () {
      final body = renewCompanyBody(
        legacyCompany(),
        startDate: DateTime(2026, 10, 30),
        endDate: DateTime(2027, 10, 30),
        amcType: AmcType.cAmc,
      );
      expect(body, {
        'company_name': 'sai testing',
        'branch_name': '9963477567',
        'service_type': 'amc',
        'amc_type': 'c_amc',
        'start_date': '2026-10-30',
        'end_date': '2027-10-30',
      });
    });

    test('never sends fields the backend would overwrite', () {
      final body = renewCompanyBody(
        legacyCompany(),
        startDate: DateTime(2026, 10, 30),
        endDate: DateTime(2027, 10, 30),
        amcType: AmcType.ncAmc,
      );
      for (final key in [
        'company_email',
        'company_location',
        'gst_number',
        'logo',
        'name',
        'phone',
        'email',
        'password',
      ]) {
        expect(body.containsKey(key), isFalse, reason: key);
      }
    });

    test('typed AMC company keeps its stored AMC type', () {
      final c = Company.fromJson({
        'id': 9,
        'name': 'A',
        'branch_name': 'B',
        'service_type': 'amc',
        'amc_type': 'nc_amc',
        'start_date': '2025-01-01T00:00:00.000Z',
        'end_date': '2025-12-31T00:00:00.000Z',
      });
      final body = renewCompanyBody(
        c,
        startDate: DateTime(2026, 1, 1),
        endDate: DateTime(2026, 12, 31),
      );
      expect(body['amc_type'], 'nc_amc');
      expect(body['service_type'], 'amc');
    });

    test('legacy company without a chosen AMC type is rejected', () {
      expect(
        () => renewCompanyBody(
          legacyCompany(),
          startDate: DateTime(2026, 10, 30),
          endDate: DateTime(2027, 10, 30),
        ),
        throwsArgumentError,
      );
    });

    test('end before start is rejected', () {
      expect(
        () => renewCompanyBody(
          legacyCompany(),
          startDate: DateTime(2027, 1, 1),
          endDate: DateTime(2026, 1, 1),
          amcType: AmcType.cAmc,
        ),
        throwsArgumentError,
      );
    });
  });

  group('report AMC counts', () {
    Company row({
      required int id,
      String? serviceType,
      String? end,
      bool isActive = true,
    }) {
      return Company.fromJson({
        'id': id,
        'name': 'Co $id',
        'branch_name': 'Main',
        'service_type': serviceType,
        'end_date': end,
        'is_active': isActive,
      });
    }

    test('every company counts, and an expired AMC is not active', () {
      final today = DateTime.now();
      String day(int offset) {
        final d = DateTime(today.year, today.month, today.day + offset);
        final m = d.month.toString().padLeft(2, '0');
        final dd = d.day.toString().padLeft(2, '0');
        return '${d.year}-$m-${dd}T00:00:00.000Z';
      }

      final counts = companyAmcCounts([
        row(id: 1, serviceType: 'amc', end: day(40)),
        row(id: 2, serviceType: 'amc', end: day(10)),
        row(id: 3, serviceType: 'amc', end: day(-2)),
        row(id: 4, serviceType: 'regular'),
        row(id: 5, serviceType: 'non_amc', isActive: false),
      ]);

      expect(counts.total, 5);
      expect(counts.active, 3);
      expect(counts.expired, 1);
      expect(counts.expiringSoon, 1);
    });
  });

  group('addMonthsClamped', () {
    test('plain months', () {
      expect(addMonthsClamped(DateTime(2026, 10, 30), 12), DateTime(2027, 10, 30));
      expect(addMonthsClamped(DateTime(2026, 10, 30), 24), DateTime(2028, 10, 30));
    });

    test('clamps to the end of a shorter month', () {
      expect(addMonthsClamped(DateTime(2026, 8, 31), 6), DateTime(2027, 2, 28));
      expect(addMonthsClamped(DateTime(2027, 8, 31), 6), DateTime(2028, 2, 29));
      expect(addMonthsClamped(DateTime(2028, 2, 29), 12), DateTime(2029, 2, 28));
    });
  });

  group('AmcRenewalsScreen (mobile matches web)', () {
    String isoDayOffset(int offset) {
      final now = DateTime.now();
      final d = DateTime(now.year, now.month, now.day + offset);
      final m = d.month.toString().padLeft(2, '0');
      final dd = d.day.toString().padLeft(2, '0');
      return '${d.year}-$m-${dd}T00:00:00.000Z';
    }

    Company amcCompany({
      required int id,
      required String name,
      required String branch,
      required int endOffsetDays,
      bool isActive = true,
      String? pocName,
    }) {
      return Company.fromJson({
        'id': id,
        'name': name,
        'branch_name': branch,
        'service_type': 'amc',
        'amc_type': 'c_amc',
        'start_date': isoDayOffset(endOffsetDays - 365),
        'end_date': isoDayOffset(endOffsetDays),
        'is_active': isActive,
        if (pocName != null)
          'poc_details': {
            'user': {'id': 900 + id, 'name': pocName, 'phone': '9000000000'},
          },
      });
    }

    testWidgets(
      'shows 4 filter tiles with counts and Company Manager / Mobile Number matching web',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final companies = [
          amcCompany(
            id: 10,
            name: 'Expired Co',
            branch: 'Hyderabad',
            endOffsetDays: -5,
            pocName: 'Old POC Name',
          ),
          amcCompany(
            id: 20,
            name: 'Due Today Co',
            branch: 'Bangalore',
            endOffsetDays: 0,
          ),
          amcCompany(
            id: 30,
            name: 'Expiring Soon Co',
            branch: 'Chennai',
            endOffsetDays: 10,
          ),
          // Active (>30d) and inactive should be excluded from renewals.
          amcCompany(
            id: 40,
            name: 'Active Co',
            branch: 'Pune',
            endOffsetDays: 90,
          ),
          amcCompany(
            id: 50,
            name: 'Inactive Co',
            branch: 'Mumbai',
            endOffsetDays: -2,
            isActive: false,
          ),
        ];

        final users = [
          const User(
            id: '101',
            email: 'mgr@expired.co',
            name: 'Ramesh Manager',
            role: UserRole.clientAdmin,
            phone: '9876543210',
            companies: [UserCompany(id: 10, name: 'Expired Co')],
          ),
        ];

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
              companiesProvider.overrideWith((ref) async => companies),
              usersListProvider.overrideWith((ref) async => users),
            ],
            child: const MaterialApp(home: AmcRenewalsScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // All 4 web filter tiles are present with exact counts.
        expect(find.byKey(const ValueKey('web-filter-All')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('web-filter-Expiring Soon')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('web-filter-Expired')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('web-filter-Due')), findsOneWidget);

        expect(
          find.descendant(
            of: find.byKey(const ValueKey('web-filter-All')),
            matching: find.text('3'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('web-filter-Expiring Soon')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('web-filter-Expired')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('web-filter-Due')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );

        // No misleading "<allCount> due" badge in the header.
        expect(find.text('3 due'), findsNothing);

        // Card displays Company Manager & Mobile Number like web (not POC).
        expect(find.text('Expired Co'), findsOneWidget);
        expect(find.text('Company Manager: Ramesh Manager'), findsOneWidget);
        expect(find.text('Mobile Number: 9876543210'), findsOneWidget);
        expect(find.textContaining('POC Old POC Name'), findsNothing);

        // Unassigned company falls back identically to web.
        expect(find.text('Due Today Co'), findsOneWidget);
        expect(find.text('Company Manager: Not Assigned'), findsWidgets);
        expect(find.text('Mobile Number: Not Available'), findsWidgets);

        // Active & inactive companies are excluded.
        expect(find.text('Active Co'), findsNothing);
        expect(find.text('Inactive Co'), findsNothing);

        // Tapping filter tiles narrows the visible list identically to web.
        await tester.tap(find.byKey(const ValueKey('web-filter-Due')));
        await tester.pumpAndSettle();
        expect(find.text('Due Today Co'), findsOneWidget);
        expect(find.text('Expired Co'), findsNothing);
        expect(find.text('Expiring Soon Co'), findsNothing);

        await tester.tap(
          find.byKey(const ValueKey('web-filter-Expiring Soon')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Expiring Soon Co'), findsOneWidget);
        expect(find.text('Due Today Co'), findsNothing);

        await tester.tap(find.byKey(const ValueKey('web-filter-Expired')));
        await tester.pumpAndSettle();
        expect(find.text('Expired Co'), findsOneWidget);
        expect(find.text('Expiring Soon Co'), findsNothing);

        await tester.tap(find.byKey(const ValueKey('web-filter-All')));
        await tester.pumpAndSettle();
        expect(find.text('Expired Co'), findsOneWidget);
        expect(find.text('Due Today Co'), findsOneWidget);
      },
    );
  });
}
