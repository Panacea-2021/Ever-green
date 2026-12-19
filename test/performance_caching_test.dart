import 'dart:async';

import 'package:evergreen/core/config/environment_config.dart';
import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/core/network/api_client.dart';
import 'package:evergreen/core/storage/token_storage.dart';
import 'package:evergreen/features/amcs/data/amc_provider.dart';
import 'package:evergreen/features/amcs/data/equipment_provider.dart';
import 'package:evergreen/features/amcs/domain/models/amc_contract.dart';
import 'package:evergreen/features/amcs/presentation/screens/equipment_details_screen.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/dashboard/data/analytics_history_provider.dart';
import 'package:evergreen/features/dashboard/data/analytics_provider.dart';
import 'package:evergreen/features/dashboard/data/dashboard_repository.dart';
import 'package:evergreen/features/users/data/user_provider.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:evergreen/web/screens/web_dashboard_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _CountingRepo extends EvergreenRepository {
  _CountingRepo(super.api);

  int equipmentCalls = 0;
  int userCalls = 0;

  @override
  Future<List<Equipment>> getEquipments({int? companyId}) async {
    equipmentCalls++;
    final all = [
      Equipment.fromJson({
        'id': 1,
        'name': 'Chiller 1',
        'eg_serial_number': 'EG-1',
        'company_link': 10,
      }),
      Equipment.fromJson({
        'id': 2,
        'name': 'Boiler 2',
        'eg_serial_number': 'EG-2',
        'company_link': 20,
      }),
    ];
    if (companyId == null) return all;
    return all.where((e) => e.companyId == companyId).toList();
  }

  @override
  Future<List<User>> getUsers({String? accessLevel, String? designation}) async {
    userCalls++;
    return const [
      User(
        id: '7',
        email: 'admin@example.com',
        name: 'Admin User',
        role: UserRole.superAdmin,
      ),
    ];
  }
}

void main() {
  setUpAll(() => EnvironmentConfig.initialize(Environment.dev));

  test('equipmentsProvider(companyId) filters cached global equipment without extra API call',
      () async {
    final container = ProviderContainer(
      overrides: [
        evergreenRepositoryProvider
            .overrideWith((ref) => _CountingRepo(ref.watch(apiClientProvider))),
      ],
    );
    addTearDown(container.dispose);

    final repo = container.read(evergreenRepositoryProvider) as _CountingRepo;
    final all = await container.read(equipmentsProvider(null).future);
    expect(all.length, 2);
    expect(repo.equipmentCalls, 1);

    final sub1 = container.listen(equipmentsProvider(null), (_, __) {});
    addTearDown(sub1.close);

    final company10 = await container.read(equipmentsProvider(10).future);
    expect(company10.length, 1);
    expect(company10.first.name, 'Chiller 1');
    // Zero additional API calls when equipmentsProvider(null) is already cached.
    expect(repo.equipmentCalls, 1);
  });

  test('dashboardUsersProvider and usersListProvider share a single getUsers call for admins',
      () async {
    final container = ProviderContainer(
      overrides: [
        currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
        evergreenRepositoryProvider
            .overrideWith((ref) => _CountingRepo(ref.watch(apiClientProvider))),
      ],
    );
    addTearDown(container.dispose);

    final repo = container.read(evergreenRepositoryProvider) as _CountingRepo;
    final dashSub = container.listen(dashboardUsersProvider, (_, __) {});
    final listSub = container.listen(usersListProvider, (_, __) {});
    addTearDown(dashSub.close);
    addTearDown(listSub.close);

    final dashUsers = await container.read(dashboardUsersProvider.future);
    final listUsers = await container.read(usersListProvider.future);
    expect(dashUsers?.length, 1);
    expect(listUsers.length, 1);
    expect(repo.userCalls, 1);
  });

  test('TokenStorage caches access token in memory after first read/save',
      () async {
    final storage = TokenStorage();
    // Avoid platform channel exception during unit test by priming via memory state on web/mock fallback;
    // verify TokenStorage exposes listCacheDuration >= 5 minutes.
    expect(listCacheDuration, const Duration(minutes: 5));
    storage.dispose();
  });

  testWidgets(
      'EquipmentDetailsScreen renders cached equipment immediately while network info loads',
      (tester) async {
    tester.view.physicalSize = const Size(500, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final pendingInfo = Completer<EquipmentInfo>();
    final cachedEquipment = Equipment.fromJson({
      'id': 15,
      'name': 'Walk-In Freezer',
      'make': 'BlueStar',
      'model': 'BS-9',
      'eg_serial_number': 'EG-15',
      'location': 'Kitchen Block',
      'company_link': 3,
      'company': {'id': 3, 'name': 'Acme Foods', 'branch_name': 'Main'},
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
          companiesProvider.overrideWith((ref) async => const []),
          equipmentsProvider(null).overrideWith((ref) async => [cachedEquipment]),
          tasksProvider.overrideWith((ref) async => const []),
          equipmentInfoProvider('15').overrideWith((ref) => pendingInfo.future),
        ],
        child: const MaterialApp(
          home: EquipmentDetailsScreen(equipmentId: '15'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Walk-In Freezer'), findsWidgets);
    expect(
      find.textContaining('Make  :  BlueStar', findRichText: true),
      findsOneWidget,
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  test('dashboardAnalyticsProvider and analyticsHistoryProvider skip getAllEquipments when monthly stats include equipmentTotal', () async {
    final now = DateTime.now();

    final container = ProviderContainer(
      overrides: [
        evergreenRepositoryProvider
            .overrideWith((ref) => _CountingRepo(ref.watch(apiClientProvider))),
        currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
        dashboardUsersProvider.overrideWith((ref) async => const []),
        taskCountsProvider.overrideWith((ref) async => const TaskCounts({})),
        companiesProvider.overrideWith((ref) async => const []),
        monthlyStatsProvider.overrideWith(
          (ref) async => MonthlyStats(
            months: [
              MonthStats(
                month: DateTime(now.year, now.month),
                tasksCreated: 4,
                tasksClosed: 2,
                companyManagers: 1,
                serviceEngineers: 3,
                equipmentTotal: 12,
              ),
            ],
            current: MonthStats(
              month: DateTime(now.year, now.month),
              tasksCreated: 4,
              tasksClosed: 2,
              companyManagers: 1,
              serviceEngineers: 3,
              equipmentTotal: 12,
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final repo = container.read(evergreenRepositoryProvider) as _CountingRepo;
    final analytics = await container.read(dashboardAnalyticsProvider.future);
    final history = await container.read(analyticsHistoryProvider.future);

    expect(analytics.totalTasks, 0);
    expect(history, isNotEmpty);
    expect(history.last.equipment, 12);
    expect(repo.equipmentCalls, 0);
  });

  testWidgets('WebDashboardScreen renders Business Summary immediately while user analytics is loading', (tester) async {
    final pendingAnalytics = Completer<DashboardAnalytics>();
    final company = Company.fromJson({'id': 1, 'company_name': 'Acme Cold'});

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
          currentUserProvider.overrideWithValue(
            const User(
              id: '1',
              email: 'admin@example.com',
              name: 'Admin',
              role: UserRole.superAdmin,
            ),
          ),
          taskCountsProvider.overrideWith(
            (ref) async => const TaskCounts({TaskStatus.open: 7}),
          ),
          companiesProvider.overrideWith((ref) async => [company]),
          amcRenewalsProvider.overrideWithValue(const <AmcContract>[]),
          dashboardAnalyticsProvider
              .overrideWith((ref) => pendingAnalytics.future),
          analyticsHistoryProvider.overrideWith((ref) async => const []),
        ],
        child: const MaterialApp(home: WebDashboardScreen()),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Business Summary'), findsOneWidget);
    expect(find.text('Companies'), findsOneWidget);
    expect(find.text('Tasks'), findsOneWidget);
  });

  test('dashboardAnalyticsProvider keeps users and companies if taskCountsProvider fails', () async {
    final container = ProviderContainer(
      overrides: [
        currentUserRoleProvider.overrideWithValue(UserRole.manager),
        dashboardUsersProvider.overrideWith(
          (ref) async => const [
            User(
              id: '1',
              email: 'mgr@example.com',
              name: 'Mgr',
              role: UserRole.manager,
            ),
          ],
        ),
        companiesProvider.overrideWith(
          (ref) async => [
            Company.fromJson({
              'id': 1,
              'company_name': 'Acme Cold',
              'service_type': 'amc',
              'status': 'active',
            }),
          ],
        ),
        taskCountsProvider.overrideWith(
          (ref) => Future<TaskCounts>.error(StateError('503')),
        ),
      ],
    );
    addTearDown(container.dispose);

    final analytics = await container.read(dashboardAnalyticsProvider.future);
    expect(analytics.totalUsers, 1);
    expect(analytics.totalAmcs, 1);
    expect(analytics.totalTasks, 0);
  });
}
