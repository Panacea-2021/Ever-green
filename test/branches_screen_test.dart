import 'package:dio/dio.dart';
import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/errors/failures.dart';
import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/core/network/api_client.dart';
import 'package:evergreen/core/storage/key_value_store.dart';
import 'package:evergreen/features/amcs/data/amc_provider.dart';
import 'package:evergreen/features/amcs/domain/models/amc_contract.dart';
import 'package:evergreen/features/amcs/presentation/screens/amcs_screen.dart';
import 'package:evergreen/features/amcs/presentation/screens/create_amc_screen.dart';
import 'package:evergreen/features/amcs/presentation/screens/equipment_list_screen.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/branches/data/branch_provider.dart';
import 'package:evergreen/features/branches/domain/branch.dart';
import 'package:evergreen/features/branches/presentation/screens/branches_screen.dart';
import 'package:evergreen/features/users/data/user_provider.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:evergreen/web/screens/web_companies_screen.dart';
import 'package:evergreen/web/widgets/web_header_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';

class _MemoryKeyValueStore implements KeyValueStore {
  final Map<String, String> data = {};

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async => data[key] = value;

  @override
  Future<void> remove(String key) async => data.remove(key);
}

class _DummyApiClient implements ApiClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubApiClient implements ApiClient {
  _StubApiClient({required this.onPost, this.onGet, this.onPut});

  final Future<Either<Failure, Response<dynamic>>> Function(
    String path,
    dynamic data,
  ) onPost;
  final Future<Either<Failure, Response<dynamic>>> Function(String path)? onGet;
  final Future<Either<Failure, Response<dynamic>>> Function(
    String path,
    dynamic data,
  )? onPut;

  @override
  Future<Either<Failure, T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    T Function(dynamic data)? parser,
  }) async {
    final res = await onPost(path, data);
    return res.map((r) => (parser != null ? parser(r.data) : r.data) as T);
  }

  @override
  Future<Either<Failure, T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
    T Function(dynamic data)? parser,
  }) async {
    if (onGet == null) {
      return Left(Failure.server(message: 'Route not found', statusCode: 404));
    }
    final res = await onGet!(path);
    return res.map((r) => (parser != null ? parser(r.data) : r.data) as T);
  }

  @override
  Future<Either<Failure, T>> put<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    T Function(dynamic data)? parser,
  }) async {
    if (onPut == null) {
      return Left(Failure.server(message: 'Route not found', statusCode: 404));
    }
    final res = await onPut!(path, data);
    return res.map((r) => (parser != null ? parser(r.data) : r.data) as T);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _InMemoryBranchRepository extends BranchRepository {
  _InMemoryBranchRepository({List<Branch>? initial})
      : _items = List<Branch>.from(
          initial ??
              [
                const Branch(id: 1, name: 'Hyderabad', isActive: true),
                const Branch(id: 2, name: 'Bangalore', isActive: true),
                const Branch(id: 3, name: 'Chennai', isActive: true),
              ],
        ),
        super(
          api: _DummyApiClient(),
          store: _MemoryKeyValueStore(),
          seedBranchNames: () => const [],
        );

  final List<Branch> _items;
  int createCalls = 0;
  int updateCalls = 0;

  @override
  Future<List<Branch>> getBranches({bool includeInactive = false}) async {
    final list = _items
        .where((b) => includeInactive || b.isActive)
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  @override
  Future<Branch> createBranch(String name) async {
    final clean = BranchRepository.validateBranchName(name);
    if (_items.any((b) => b.name.toLowerCase() == clean.toLowerCase())) {
      throw const RepositoryException('Branch name already exists');
    }
    createCalls++;
    final nextId = _items.isEmpty
        ? 1
        : _items.map((b) => b.id).reduce((a, b) => a > b ? a : b) + 1;
    final created = Branch(id: nextId, name: clean, isActive: true);
    _items.add(created);
    return created;
  }

  @override
  Future<Branch> updateBranch(
    int id, {
    String? name,
    bool? isActive,
  }) async {
    final clean = name == null ? null : BranchRepository.validateBranchName(name);
    final idx = _items.indexWhere((b) => b.id == id);
    if (idx < 0) throw const RepositoryException('Branch not found');
    if (clean != null &&
        _items.any((b) => b.id != id && b.name.toLowerCase() == clean.toLowerCase())) {
      throw const RepositoryException('Branch name already exists');
    }
    updateCalls++;
    final updated = _items[idx].copyWith(
      name: clean ?? _items[idx].name,
      isActive: isActive ?? _items[idx].isActive,
    );
    _items[idx] = updated;
    return updated;
  }

  @override
  Future<Branch> setBranchActive(int id, {required bool isActive}) =>
      updateBranch(id, isActive: isActive);
}

class _FakeAmcRepository implements AmcRepository {
  CompanyInput? lastInput;
  int createCalls = 0;

  @override
  Future<({Company? company, bool emailSent})> createCompany(
    CompanyInput input, {
    bool omitEmptyOptionals = false,
  }) async {
    createCalls++;
    lastInput = input;
    return (
      company: Company(
        id: 501,
        name: input.name,
        branchName: input.branchName,
        email: input.email,
        gstNumber: input.gstNumber,
      ),
      emailSent: false,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('BranchRepository', () {
    test('falls back on 404 to KeyValueStore seeded with defaults + companies',
        () async {
      final store = _MemoryKeyValueStore();
      final repo = BranchRepository(
        api: _StubApiClient(
          onPost: (_, __) async =>
              Left(Failure.server(message: 'Route not found', statusCode: 404)),
        ),
        store: store,
        seedBranchNames: () => ['Mumbai', 'hyderabad'],
      );

      final seeded = await repo.getBranches(includeInactive: true);
      expect(
        seeded.map((b) => b.name).toList(),
        ['Bangalore', 'Chennai', 'Hyderabad', 'Mumbai'],
      );

      final created = await repo.createBranch('Pune');
      expect(created.name, 'Pune');

      await expectLater(
        () => repo.createBranch('  pune '),
        throwsA(isA<RepositoryException>()),
      );

      await repo.setBranchActive(created.id, isActive: false);
      final activeOnly = await repo.getBranches(includeInactive: false);
      expect(activeOnly.map((b) => b.name), isNot(contains('Pune')));

      final all = await repo.getBranches(includeInactive: true);
      expect(all.where((b) => b.name == 'Pune').single.isActive, isFalse);

      await repo.updateBranch(created.id, name: 'Vizag', isActive: true);
      final afterEdit = await repo.getBranches(includeInactive: false);
      expect(afterEdit.map((b) => b.name), contains('Vizag'));
    });

    test('parses live API branch payload when backend responds 200', () async {
      final repo = BranchRepository(
        api: _StubApiClient(
          onPost: (path, _) async {
            expect(path, 'user/getBranches');
            return Right(
              Response(
                requestOptions: RequestOptions(path: path),
                statusCode: 200,
                data: {
                  'data': [
                    {'id': 11, 'name': 'Kochi', 'is_active': true},
                    {'id': 12, 'name': 'Archived', 'is_active': false},
                  ],
                },
              ),
            );
          },
        ),
        store: _MemoryKeyValueStore(),
        seedBranchNames: () => const [],
      );

      final activeOnly = await repo.getBranches(includeInactive: false);
      expect(activeOnly.map((b) => b.name).toList(), ['Kochi']);

      final all = await repo.getBranches(includeInactive: true);
      expect(all.map((b) => b.name).toList(), ['Archived', 'Kochi']);
    });

    test('updateBranch tries PUT user/updateBranch/:id when POST returns 404 and does not latch fallback on business errors',
        () async {
      final putPaths = <String>[];
      var postGetCalls = 0;
      final repo = BranchRepository(
        api: _StubApiClient(
          onPost: (path, _) async {
            if (path == 'user/getBranches') {
              postGetCalls++;
              return Right(
                Response(
                  requestOptions: RequestOptions(path: path),
                  statusCode: 200,
                  data: {
                    'data': [
                      {'id': 5, 'name': 'OldName', 'is_active': true},
                    ],
                  },
                ),
              );
            }
            return Left(Failure.server(message: 'Cannot POST', statusCode: 404));
          },
          onPut: (path, data) async {
            putPaths.add(path);
            return Right(
              Response(
                requestOptions: RequestOptions(path: path),
                statusCode: 200,
                data: {
                  'data': {'id': 5, 'name': 'NewName', 'is_active': true},
                },
              ),
            );
          },
        ),
        store: _MemoryKeyValueStore(),
        seedBranchNames: () => const [],
      );

      final updated = await repo.updateBranch(5, name: 'NewName');
      expect(updated.name, 'NewName');
      expect(putPaths, ['user/updateBranch/5']);
      await repo.getBranches(includeInactive: true);
      expect(postGetCalls, 2);
    });
  });

  group('BranchesScreen', () {
    for (final isWeb in [true, false]) {
      testWidgets(
          'Super Admin creates, searches, edits, and toggles branches on ${isWeb ? "web" : "mobile"}',
          (tester) async {
        tester.view.physicalSize =
            isWeb ? const Size(1280, 960) : const Size(520, 960);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final branchRepo = _InMemoryBranchRepository();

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
              branchRepositoryProvider.overrideWithValue(branchRepo),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: isWeb
                  ? Column(
                      children: [
                        Consumer(
                          builder: (_, ref, __) {
                            final actions =
                                ref.watch(webHeaderActionsProvider).actions;
                            return Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                for (final a in actions)
                                  FilledButton.icon(
                                    key: const Key('webHeaderAddBranchButton'),
                                    onPressed: a.onPressed,
                                    icon: Icon(a.icon),
                                    label: Text(a.label),
                                  ),
                              ],
                            );
                          },
                        ),
                        Expanded(
                          child: BranchesScreen(isWebOverride: isWeb),
                        ),
                      ],
                    )
                  : BranchesScreen(isWebOverride: isWeb),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Hyderabad'), findsOneWidget);
        expect(find.text('Bangalore'), findsOneWidget);
        expect(find.text('Chennai'), findsOneWidget);
        expect(find.byKey(const Key('addBranchWebButton')), findsNothing);

        // Create branch + duplicate validation
        await tester.tap(
          find.byKey(
            Key(
              isWeb ? 'webHeaderAddBranchButton' : 'addBranchMobileButton',
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(find.byKey(const Key('branchNameInput')), 'hyderabad');
        await tester.tap(find.byKey(const Key('saveBranchDialogButton')));
        await tester.pumpAndSettle();
        expect(find.text('Branch name already exists'), findsOneWidget);

        await tester.enterText(find.byKey(const Key('branchNameInput')), 'Pune');
        await tester.tap(find.byKey(const Key('saveBranchDialogButton')));
        await tester.pumpAndSettle();

        expect(branchRepo.createCalls, 1);
        expect(find.text('Pune'), findsOneWidget);

        // Search filter
        await tester.enterText(find.byType(TextField).first, 'Pune');
        await tester.pumpAndSettle();
        expect(find.text('Pune'), findsWidgets);
        expect(find.text('Chennai'), findsNothing);

        // Clear search
        await tester.enterText(find.byType(TextField).first, '');
        await tester.pumpAndSettle();

        // Mark Pune Inactive (id == 4)
        final toggleKey = find.byKey(const Key('toggleBranch-4'));
        await tester.ensureVisible(toggleKey);
        await tester.tap(toggleKey);
        await tester.pumpAndSettle();
        expect(find.text('Inactive'), findsWidgets);

        // Rename Bangalore (id == 2) -> Bengaluru
        final editKey = find.byKey(const Key('editBranch-2'));
        await tester.ensureVisible(editKey);
        await tester.tap(editKey);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('branchNameInput')),
          'Bengaluru',
        );
        await tester.tap(find.byKey(const Key('saveBranchDialogButton')));
        await tester.pumpAndSettle();
        expect(find.text('Bengaluru'), findsOneWidget);
      });
    }

    for (final role in [
      UserRole.manager,
      UserRole.seniorTechnician,
      UserRole.technician,
      UserRole.clientAdmin,
      UserRole.client,
    ]) {
      testWidgets('$role is blocked from BranchesScreen', (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserRoleProvider.overrideWithValue(role),
            ],
            child: const MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: BranchesScreen(isWebOverride: false),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Access Denied'), findsOneWidget);
        expect(find.byKey(const Key('addBranchMobileButton')), findsNothing);
      });
    }
  });

  group('Dynamic Branch Selection in Create / Edit Company', () {
    for (final isWeb in [true, false]) {
      testWidgets(
          'Create Company selects active managed branch & supports Super Admin inline + Add Branch on ${isWeb ? "web" : "mobile"}',
          (tester) async {
        tester.view.physicalSize =
            isWeb ? const Size(1280, 1200) : const Size(600, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final branchRepo = _InMemoryBranchRepository(
          initial: const [
            Branch(id: 1, name: 'Mumbai', isActive: true),
            Branch(id: 2, name: 'ArchivedCity', isActive: false),
          ],
        );
        final amcRepo = _FakeAmcRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
              companiesProvider.overrideWith((ref) async => const []),
              usersListProvider.overrideWith((ref) async => const []),
              branchRepositoryProvider.overrideWithValue(branchRepo),
              amcRepositoryProvider.overrideWithValue(amcRepo),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: CreateAmcScreen(isWebOverride: isWeb),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open dynamic branch picker
        final pickerBtn = find.byKey(const Key('companyBranchDropdown'));
        await tester.ensureVisible(pickerBtn);
        await tester.tap(pickerBtn);
        await tester.pumpAndSettle();

        expect(find.text('Mumbai'), findsOneWidget);
        expect(find.text('ArchivedCity'), findsNothing);
        expect(find.byKey(const Key('inlineAddBranchButton')), findsOneWidget);

        // Super Admin adds 'Kochi' inline
        await tester.tap(find.byKey(const Key('inlineAddBranchButton')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const Key('branchNameInput')), 'Kochi');
        await tester.tap(find.byKey(const Key('saveBranchDialogButton')));
        await tester.pumpAndSettle();

        expect(branchRepo.createCalls, 1);
        expect(find.text('Kochi'), findsOneWidget);
      });

      testWidgets(
          'Edit Company preserves legacy branchName when not active on ${isWeb ? "web" : "mobile"}',
          (tester) async {
        tester.view.physicalSize =
            isWeb ? const Size(1280, 1200) : const Size(600, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final branchRepo = _InMemoryBranchRepository(
          initial: const [
            Branch(id: 1, name: 'Hyderabad', isActive: true),
            Branch(id: 2, name: 'Chennai', isActive: true),
          ],
        );
        const legacyCompany = Company(
          id: 99,
          name: 'Legacy Refrigeration',
          branchName: 'Secunderabad',
          gstNumber: '36ABCDE1234F1Z5',
          location: 'Paradise',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserRoleProvider.overrideWithValue(UserRole.manager),
              companiesProvider
                  .overrideWith((ref) async => const [legacyCompany]),
              usersListProvider.overrideWith((ref) async => const []),
              branchRepositoryProvider.overrideWithValue(branchRepo),
              amcRepositoryProvider.overrideWithValue(_FakeAmcRepository()),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: CreateAmcScreen(
                isWebOverride: isWeb,
                editCompany: const {'company': legacyCompany},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Secunderabad'), findsOneWidget);

        final pickerBtn = find.byKey(const Key('companyBranchDropdown'));
        await tester.ensureVisible(pickerBtn);
        await tester.tap(pickerBtn);
        await tester.pumpAndSettle();

        expect(find.text('Secunderabad'), findsWidgets);
        expect(find.text('Hyderabad'), findsOneWidget);
        expect(find.text('Chennai'), findsOneWidget);
        // Non-Super Admin does not see inline + Add Branch
        expect(find.byKey(const Key('inlineAddBranchButton')), findsNothing);
      });
    }
  });

  group('Branch Filtering across Companies & Equipment', () {
    testWidgets('WebCompaniesScreen filters companies by branch', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      const c1 = Company(
        id: 1,
        name: 'Alpha Cold',
        branchName: 'Hyderabad',
        serviceType: CompanyServiceType.regular,
      );
      const c2 = Company(
        id: 2,
        name: 'Beta Cold',
        branchName: 'Chennai',
        serviceType: CompanyServiceType.regular,
      );
      final branchRepo = _InMemoryBranchRepository();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
            companiesProvider.overrideWith((ref) async => const [c1, c2]),
            branchRepositoryProvider.overrideWithValue(branchRepo),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: WebCompaniesScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Alpha Cold'), findsWidgets);
      expect(find.textContaining('Beta Cold'), findsWidgets);

      await tester.tap(find.byKey(const Key('branchFilterDropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chennai').last);
      await tester.pumpAndSettle();

      expect(find.textContaining('Beta Cold'), findsWidgets);
      expect(find.textContaining('Alpha Cold'), findsNothing);
    });

    testWidgets('AmcsScreen filters companies by branch on mobile',
        (tester) async {
      tester.view.physicalSize = const Size(480, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      const c1 = Company(
        id: 1,
        name: 'Alpha Cold',
        branchName: 'Hyderabad',
        serviceType: CompanyServiceType.regular,
      );
      const c2 = Company(
        id: 2,
        name: 'Beta Cold',
        branchName: 'Chennai',
        serviceType: CompanyServiceType.regular,
      );
      final branchRepo = _InMemoryBranchRepository();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
            companiesProvider.overrideWith((ref) async => const [c1, c2]),
            branchRepositoryProvider.overrideWithValue(branchRepo),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: AmcsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Alpha Cold'), findsOneWidget);
      expect(find.textContaining('Beta Cold'), findsOneWidget);

      final chipFinder = find.byKey(const Key('branchFilterChip-Chennai'));
      await tester.ensureVisible(chipFinder);
      await tester.tap(chipFinder);
      await tester.pumpAndSettle();

      expect(find.textContaining('Beta Cold'), findsOneWidget);
      expect(find.textContaining('Alpha Cold'), findsNothing);
    });

    testWidgets('EquipmentListScreen filters equipment by branch',
        (tester) async {
      tester.view.physicalSize = const Size(480, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      const e1 = Equipment(
        id: 1,
        name: 'Chiller Unit A',
        egSerialNumber: 'EG-001',
        company: Company(id: 1, name: 'Alpha Cold', branchName: 'Hyderabad'),
      );
      const e2 = Equipment(
        id: 2,
        name: 'Cold Room B',
        egSerialNumber: 'EG-002',
        company: Company(id: 2, name: 'Beta Cold', branchName: 'Chennai'),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.clientAdmin),
            equipmentsProvider(null).overrideWith((ref) async => const [e1, e2]),
            branchRepositoryProvider.overrideWithValue(
              _InMemoryBranchRepository(),
            ),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: EquipmentListScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Chiller Unit A'), findsOneWidget);
      expect(find.text('Cold Room B'), findsOneWidget);

      await tester.tap(find.text('Chennai'));
      await tester.pumpAndSettle();

      expect(find.text('Cold Room B'), findsOneWidget);
      expect(find.text('Chiller Unit A'), findsNothing);
    });
  });
}
