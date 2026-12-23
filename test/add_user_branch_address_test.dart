import 'package:evergreen/core/config/environment_config.dart';
import 'package:evergreen/core/data/evergreen_repository.dart' as repo;
import 'package:evergreen/core/errors/failures.dart';
import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/core/network/api_client.dart';
import 'package:evergreen/core/storage/key_value_store.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/branches/data/branch_provider.dart';
import 'package:evergreen/features/branches/domain/branch.dart';
import 'package:evergreen/features/users/data/user_provider.dart';
import 'package:evergreen/features/users/data/users_repository.dart';
import 'package:evergreen/features/users/presentation/screens/add_user_screen.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';

class _DummyApiClient implements ApiClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MemoryKeyValueStore implements KeyValueStore {
  final Map<String, String> data = {};
  @override
  Future<String?> read(String key) async => data[key];
  @override
  Future<void> write(String key, String value) async => data[key] = value;
  @override
  Future<void> remove(String key) async => data.remove(key);
}

class _StubBranchRepo extends BranchRepository {
  _StubBranchRepo(this.branches)
      : super(
          api: _DummyApiClient(),
          store: _MemoryKeyValueStore(),
          seedBranchNames: () => const [],
        );

  final List<Branch> branches;

  @override
  Future<List<Branch>> getBranches({bool includeInactive = false}) async {
    return branches
        .where((b) => includeInactive || b.isActive)
        .toList();
  }
}

class _RecordingUsersRepo implements UsersRepository {
  int createCalls = 0;
  UserRole? lastRole;
  String? lastBranchName;
  String? lastAddress;
  String? lastLocation;
  List<int>? lastCompanyIds;

  @override
  Future<Either<Failure, String>> createUser({
    required String name,
    required String phone,
    required String email,
    required String password,
    required UserRole role,
    String branchName = '',
    String address = '',
    String location = '',
    List<int> companyIds = const [],
    bool sendCredentials = true,
    String? designation,
    String? avatarUrl,
  }) async {
    createCalls++;
    lastRole = role;
    lastBranchName = branchName;
    lastAddress = address;
    lastLocation = location;
    lastCompanyIds = companyIds;
    return const Right('User created');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _selectAccessType(
  WidgetTester tester, {
  required bool isWeb,
  required UserRole role,
}) async {
  if (isWeb) {
    final accessTap = find
        .ancestor(
          of: find.text('Access Type').last,
          matching: find.byType(GestureDetector),
        )
        .first;
    await tester.ensureVisible(accessTap);
    await tester.tap(accessTap);
    await tester.pumpAndSettle();

    final listScrollable = find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .last;
    await tester.scrollUntilVisible(
      find.text(role.label),
      80,
      scrollable: listScrollable,
    );
    await tester.tap(find.text(role.label).last);
    await tester.pumpAndSettle();
  } else {
    final accessField = find.widgetWithText(TextFormField, 'Select access type');
    await tester.ensureVisible(accessField);
    await tester.tap(accessField);
    await tester.pumpAndSettle();
    await tester.tap(find.text(role.label).last);
    await tester.pumpAndSettle();
  }
}

void main() {
  setUpAll(() => EnvironmentConfig.initialize(Environment.dev));

  const companies = [
    Company(
      id: 101,
      name: 'Arctic Coolers',
      branchName: 'Vizag',
      location: 'MVP Colony, Vizag',
    ),
    Company(
      id: 102,
      name: 'Glacier Cold Chain',
      branchName: 'Mumbai',
      location: 'Andheri East, Mumbai',
    ),
  ];

  const companyManagerForGlacier = User(
    id: '88',
    email: 'glacier.mgr@example.com',
    name: 'Glacier Manager',
    phone: '9876501122',
    role: UserRole.clientAdmin,
    branchName: 'Mumbai',
    address: 'Unit 14, MIDC Industrial Estate',
    location: 'Mumbai West',
    companies: [
      UserCompany(id: 102, name: 'Glacier Cold Chain', branchName: 'Mumbai'),
    ],
  );

  for (final isWeb in [true, false]) {
    testWidgets(
        'Super Admin adding EG Manager and Technicians sees dynamic Branch dropdown from DB & branches (web=$isWeb)',
        (tester) async {
      tester.view.physicalSize =
          isWeb ? const Size(1280, 1000) : const Size(520, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final usersRepo = _RecordingUsersRepo();
      final branchRepo = _StubBranchRepo(const [
        Branch(id: 1, name: 'Hyderabad', isActive: true),
        Branch(id: 2, name: 'OldArchived', isActive: false),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
            currentUserProvider.overrideWithValue(
              const User(
                id: '1',
                name: 'Super Admin',
                email: 'sa@test.com',
                role: UserRole.superAdmin,
              ),
            ),
            repo.companiesProvider.overrideWith((ref) async => companies),
            usersListProvider.overrideWith((ref) async => const []),
            branchRepositoryProvider.overrideWithValue(branchRepo),
            usersRepositoryProvider.overrideWithValue(usersRepo),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: AddUserScreen(isWebOverride: isWeb),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, isWeb ? 'Name' : 'Full name'),
        'Suresh Kumar',
      );
      await tester.enterText(
        find.widgetWithText(
          TextFormField,
          isWeb ? 'Mobile Number' : '10-digit number',
        ),
        '9876543210',
      );
      await tester.enterText(
        find.widgetWithText(
          TextFormField,
          isWeb ? 'Email ID' : 'Enter email address',
        ),
        'suresh@eg.com',
      );

      // Pick EG Manager (Web: 'EG Manager', Mobile: 'Manager') -> Branch dropdown appears.
      await _selectAccessType(tester, isWeb: isWeb, role: UserRole.manager);
      expect(find.byKey(const Key('addUserBranchDropdown')), findsOneWidget);
      expect(find.byKey(const Key('addUserAddressField')), findsNothing);
      expect(find.byKey(const Key('addUserLocationField')), findsNothing);

      // Also switch to Technician -> dynamic Branch dropdown stays visible with DB company branches.
      await _selectAccessType(tester, isWeb: isWeb, role: UserRole.technician);
      final branchDropdown = find.byKey(const Key('addUserBranchDropdown'));
      await tester.ensureVisible(branchDropdown);
      await tester.tap(branchDropdown);
      await tester.pumpAndSettle();

      expect(find.text('Hyderabad'), findsWidgets);
      expect(find.text('Vizag'), findsWidgets); // Came dynamically from DB Company!
      expect(find.text('Mumbai'), findsWidgets); // Came dynamically from DB Company!
      expect(find.text('OldArchived'), findsNothing);

      await tester.tap(find.text('Vizag').last);
      await tester.pumpAndSettle();

      final createBtn = find.text('Create');
      await tester.ensureVisible(createBtn);
      await tester.tap(createBtn);
      await tester.pumpAndSettle();

      expect(usersRepo.createCalls, 1);
      expect(usersRepo.lastRole, UserRole.technician);
      expect(usersRepo.lastBranchName, 'Vizag');
    });

    testWidgets(
        'Super Admin adding Company Manager sees Branch dropdown, Address, and Location fields (web=$isWeb)',
        (tester) async {
      tester.view.physicalSize =
          isWeb ? const Size(1280, 1100) : const Size(520, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final usersRepo = _RecordingUsersRepo();
      final branchRepo = _StubBranchRepo(const [
        Branch(id: 1, name: 'Hyderabad', isActive: true),
        Branch(id: 2, name: 'Bangalore', isActive: true),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
            currentUserProvider.overrideWithValue(
              const User(
                id: '1',
                name: 'Super Admin',
                email: 'sa@test.com',
                role: UserRole.superAdmin,
              ),
            ),
            repo.companiesProvider.overrideWith((ref) async => companies),
            usersListProvider.overrideWith((ref) async => const []),
            branchRepositoryProvider.overrideWithValue(branchRepo),
            usersRepositoryProvider.overrideWithValue(usersRepo),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: AddUserScreen(isWebOverride: isWeb),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, isWeb ? 'Name' : 'Full name'),
        'Meena Rao',
      );
      await tester.enterText(
        find.widgetWithText(
          TextFormField,
          isWeb ? 'Mobile Number' : '10-digit number',
        ),
        '9876543211',
      );
      await tester.enterText(
        find.widgetWithText(
          TextFormField,
          isWeb ? 'Email ID' : 'Enter email address',
        ),
        'meena@arctic.com',
      );

      await _selectAccessType(tester, isWeb: isWeb, role: UserRole.clientAdmin);

      expect(find.byKey(const Key('addUserBranchDropdown')), findsOneWidget);
      expect(find.byKey(const Key('addUserAddressField')), findsOneWidget);
      expect(find.byKey(const Key('addUserLocationField')), findsOneWidget);

      // Pick Arctic Coolers (branch Vizag)
      if (isWeb) {
        final companyTap = find
            .ancestor(
              of: find.text('Search and select AMC'),
              matching: find.byType(GestureDetector),
            )
            .first;
        await tester.ensureVisible(companyTap);
        await tester.tap(companyTap);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Arctic Coolers - Vizag'));
        await tester.pumpAndSettle();
      } else {
        final companyField =
            find.widgetWithText(TextFormField, 'Search and select AMC');
        await tester.ensureVisible(companyField);
        await tester.tap(companyField);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Arctic Coolers - Vizag').last);
        await tester.pumpAndSettle();
      }

      // Select Branch 'Bangalore' from dropdown and enter Address & Location
      final branchDropdown = find.byKey(const Key('addUserBranchDropdown'));
      await tester.ensureVisible(branchDropdown);
      await tester.tap(branchDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bangalore').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('addUserAddressField')));
      await tester.enterText(
        find.byKey(const Key('addUserAddressField')),
        'Plot 45, Whitefield',
      );
      await tester.ensureVisible(find.byKey(const Key('addUserLocationField')));
      await tester.enterText(
        find.byKey(const Key('addUserLocationField')),
        'Bangalore East',
      );

      final createBtn = find.text('Create');
      await tester.ensureVisible(createBtn);
      await tester.tap(createBtn);
      await tester.pumpAndSettle();

      expect(usersRepo.createCalls, 1);
      expect(usersRepo.lastRole, UserRole.clientAdmin);
      expect(usersRepo.lastBranchName, 'Bangalore');
      expect(usersRepo.lastAddress, 'Plot 45, Whitefield');
      expect(usersRepo.lastLocation, 'Bangalore East');
      expect(usersRepo.lastCompanyIds, [101]);
    });

    testWidgets(
        'Adding POC auto-fills Branch, Address, and Location from Company Manager automatically (web=$isWeb)',
        (tester) async {
      tester.view.physicalSize =
          isWeb ? const Size(1280, 1100) : const Size(520, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final usersRepo = _RecordingUsersRepo();
      final branchRepo = _StubBranchRepo(const [
        Branch(id: 1, name: 'Mumbai', isActive: true),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
            currentUserProvider.overrideWithValue(
              const User(
                id: '1',
                name: 'Super Admin',
                email: 'sa@test.com',
                role: UserRole.superAdmin,
              ),
            ),
            repo.companiesProvider.overrideWith((ref) async => companies),
            usersListProvider
                .overrideWith((ref) async => [companyManagerForGlacier]),
            branchRepositoryProvider.overrideWithValue(branchRepo),
            usersRepositoryProvider.overrideWithValue(usersRepo),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: AddUserScreen(isWebOverride: isWeb),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, isWeb ? 'Name' : 'Full name'),
        'Rohan POC',
      );
      await tester.enterText(
        find.widgetWithText(
          TextFormField,
          isWeb ? 'Mobile Number' : '10-digit number',
        ),
        '9876543212',
      );
      await tester.enterText(
        find.widgetWithText(
          TextFormField,
          isWeb ? 'Email ID' : 'Enter email address',
        ),
        'rohan@glacier.com',
      );

      await _selectAccessType(tester, isWeb: isWeb, role: UserRole.client);

      if (isWeb) {
        final companyTap = find
            .ancestor(
              of: find.text('Search and select AMC'),
              matching: find.byType(GestureDetector),
            )
            .first;
        await tester.ensureVisible(companyTap);
        await tester.tap(companyTap);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Glacier Cold Chain - Mumbai'));
        await tester.pumpAndSettle();
      } else {
        final companyField =
            find.widgetWithText(TextFormField, 'Search and select AMC');
        await tester.ensureVisible(companyField);
        await tester.tap(companyField);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Glacier Cold Chain - Mumbai').last);
        await tester.pumpAndSettle();
      }

      // Locked auto-populated Branch, Address & Location come automatically from Glacier Manager!
      expect(find.byKey(const Key('addUserBranchLockedField')), findsOneWidget);
      expect(find.byKey(const Key('addUserAddressLockedField')), findsOneWidget);
      expect(find.byKey(const Key('addUserLocationLockedField')), findsOneWidget);
      expect(find.text('Mumbai'), findsWidgets);
      expect(find.text('Unit 14, MIDC Industrial Estate'), findsOneWidget);
      expect(find.text('Mumbai West'), findsOneWidget);

      final createBtn = find.text('Create');
      await tester.ensureVisible(createBtn);
      await tester.tap(createBtn);
      await tester.pumpAndSettle();

      expect(usersRepo.createCalls, 1);
      expect(usersRepo.lastRole, UserRole.client);
      expect(usersRepo.lastBranchName, 'Mumbai');
      expect(usersRepo.lastAddress, 'Unit 14, MIDC Industrial Estate');
      expect(usersRepo.lastLocation, 'Mumbai West');
      expect(usersRepo.lastCompanyIds, [102]);
    });

    testWidgets(
        'Company Manager login adding POC automatically pre-fills Branch, Address, and Location (web=$isWeb)',
        (tester) async {
      tester.view.physicalSize =
          isWeb ? const Size(1280, 1100) : const Size(520, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final usersRepo = _RecordingUsersRepo();
      final branchRepo = _StubBranchRepo(const [
        Branch(id: 1, name: 'Mumbai', isActive: true),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.clientAdmin),
            currentUserProvider.overrideWithValue(companyManagerForGlacier),
            repo.companiesProvider.overrideWith((ref) async => companies),
            usersListProvider
                .overrideWith((ref) async => [companyManagerForGlacier]),
            branchRepositoryProvider.overrideWithValue(branchRepo),
            usersRepositoryProvider.overrideWithValue(usersRepo),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: AddUserScreen(isWebOverride: isWeb),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Mumbai'), findsOneWidget);
      expect(find.text('Unit 14, MIDC Industrial Estate'), findsOneWidget);
      expect(find.text('Mumbai West'), findsOneWidget);
    });
  }
}
