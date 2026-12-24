import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/errors/failures.dart';
import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/features/amcs/data/amc_provider.dart';
import 'package:evergreen/features/amcs/presentation/screens/create_amc_screen.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/profile/presentation/screens/edit_profile_screen.dart';
import 'package:evergreen/features/users/data/user_provider.dart';
import 'package:evergreen/features/users/data/users_repository.dart';
import 'package:evergreen/features/users/presentation/screens/add_user_screen.dart';
import 'package:evergreen/features/users/presentation/widgets/edit_user_dialog.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';

class _RecordingUsersRepo implements UsersRepository {
  int createCalls = 0;
  int updateCalls = 0;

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
    return right('User created');
  }

  @override
  Future<Either<Failure, String>> updateUser(
    int id, {
    String? name,
    String? phone,
    String? email,
    UserRole? role,
    List<int>? companyIds,
    String? location,
    String? branchName,
    String? address,
    String? bio,
    DateTime? dateOfBirth,
    String? avatarUrl,
    String? designation,
    String? password,
  }) async {
    updateCalls++;
    return right('Profile updated');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingAmcRepo implements AmcRepository {
  int createCalls = 0;
  Object? error;

  @override
  Future<({Company? company, bool emailSent})> createCompany(
    CompanyInput input, {
    bool omitEmptyOptionals = false,
  }) async {
    createCalls++;
    if (error != null) throw error!;
    return (
      company: Company(
        id: 500,
        name: input.name,
        branchName: input.branchName,
      ),
      emailSent: true,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
      'duplicateMobileConflictMessage checks users and companies with exclusions',
      () {
    const existingUsers = [
      User(
        id: '10',
        name: 'Anita',
        email: 'anita@test.com',
        phone: '+91 9876543210',
        role: UserRole.technician,
      ),
    ];
    const existingCompanies = [
      Company(
        id: 20,
        name: 'Frostline',
        managerPhone: '9876500001',
        poc: TaskPerson(id: 30, name: 'Ravi', phone: '9876500002'),
        clients: [
          {'id': 40, 'name': 'Client POC', 'phone': '9876500003'},
        ],
      ),
    ];

    expect(
      duplicateMobileConflictMessage(
        phone: '9876543210',
        users: existingUsers,
        companies: existingCompanies,
      ),
      contains('9876543210'),
    );
    expect(
      duplicateMobileConflictMessage(
        phone: '9876543210',
        users: existingUsers,
        companies: existingCompanies,
        excludeUserId: '10',
      ),
      isNull,
    );
    expect(
      duplicateMobileConflictMessage(
        phone: '9876500001',
        users: existingUsers,
        companies: existingCompanies,
      ),
      contains('9876500001'),
    );
    expect(
      duplicateMobileConflictMessage(
        phone: '9876500002',
        users: existingUsers,
        companies: existingCompanies,
        excludeUserId: '30',
      ),
      isNull,
    );
    expect(
      duplicateMobileConflictMessage(
        phone: '9876500003',
        users: existingUsers,
        companies: existingCompanies,
      ),
      contains('9876500003'),
    );
    expect(
      duplicateMobileConflictMessage(
        phone: '9876599999',
        users: existingUsers,
        companies: existingCompanies,
      ),
      isNull,
    );
  });

  for (final isWeb in [true, false]) {
    testWidgets('AddUserScreen rejects duplicate mobile numbers (web=$isWeb)',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final usersRepo = _RecordingUsersRepo();
      const existing = [
        User(
          id: '2',
          name: 'Existing Tech',
          email: 'tech@test.com',
          phone: '9876543210',
          role: UserRole.technician,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
            currentUserProvider.overrideWithValue(
              const User(
                id: '1',
                name: 'Super Admin',
                email: 'admin@test.com',
                role: UserRole.superAdmin,
              ),
            ),
            usersListProvider.overrideWith((ref) async => existing),
            companiesProvider.overrideWith((ref) async => const <Company>[]),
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
        'New Tech',
      );
      final phoneField = find.widgetWithText(
        TextFormField,
        isWeb ? 'Mobile Number' : '10-digit number',
      );
      await tester.enterText(phoneField, '9876543210');
      await tester.pump();

      expect(
        find.text(
          'Mobile number (9876543210) already exists. Please use a different mobile number.',
        ),
        findsOneWidget,
      );

      await tester.enterText(
        find.widgetWithText(
          TextFormField,
          isWeb ? 'Email ID' : 'Enter email address',
        ),
        'unique@test.com',
      );
      final accessField = isWeb
          ? find
              .ancestor(
                of: find.text('Access Type').last,
                matching: find.byType(GestureDetector),
              )
              .first
          : find.widgetWithText(TextFormField, 'Select access type');
      await tester.ensureVisible(accessField);
      await tester.tap(accessField);
      await tester.pumpAndSettle();
      await tester.tap(find.text(UserRole.technician.label).last);
      await tester.pumpAndSettle();

      final createBtn = find.text('Create');
      await tester.ensureVisible(createBtn);
      await tester.tap(createBtn);
      await tester.pumpAndSettle();

      expect(usersRepo.createCalls, 0);
    });
  }

  testWidgets('EditUserDialog rejects duplicate mobile numbers and keeps own',
      (tester) async {
    EditUserDialogResult? submitted;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                submitted = await showDialog<EditUserDialogResult>(
                  context: context,
                  builder: (_) => const EditUserDialog(
                    userName: 'Test User',
                    initialPhone: '9876511111',
                    initialEmail: 'user@test.com',
                    initialRole: UserRole.technician,
                    roleChoices: [UserRole.technician],
                    companies: <Company>[],
                    initialCompanyIds: <int>{},
                    existingPhones: {'9876543210'},
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    final phoneField = find.byWidgetPredicate(
      (w) =>
          w is TextField &&
          w.decoration?.hintText == 'Enter 10-digit mobile number',
    );
    await tester.enterText(phoneField, '9876543210');
    await tester.pump();

    expect(
      find.text(
        'Mobile number (9876543210) already exists. Please use a different mobile number.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    expect(submitted, isNull);

    await tester.enterText(phoneField, '9876511111');
    await tester.pump();
    expect(find.textContaining('already exists'), findsNothing);

    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    expect(submitted?.phone, '9876511111');
  });

  for (final isWeb in [true, false]) {
    testWidgets(
        'CreateAmcScreen rejects duplicate mobile number live and on submit (web=$isWeb)',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final amcRepo = _RecordingAmcRepo();
      const existingUsers = [
        User(
          id: '5',
          name: 'Existing User',
          email: 'exists@test.com',
          phone: '9876543210',
          role: UserRole.clientAdmin,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
            usersListProvider.overrideWith((ref) async => existingUsers),
            companiesProvider.overrideWith((ref) async => const <Company>[]),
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

      Finder byHint(String hint) => find.byWidgetPredicate(
            (w) => w is TextField && w.decoration?.hintText == hint,
          );

      await tester.enterText(byHint('Enter company name'), 'New Co');
      final branchPicker = find.byKey(const Key('companyBranchDropdown'));
      await tester.ensureVisible(branchPicker);
      await tester.tap(branchPicker);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hyderabad').last);
      await tester.pumpAndSettle();
      await tester.enterText(byHint('Enter GST number'), '29ABCDE1234F1Z5');
      await tester.enterText(byHint('Enter company address'), 'Hyd');
      await tester.enterText(byHint('Enter name'), 'Manager');
      await tester.enterText(byHint('Enter email'), 'fresh@newco.com');

      final mobileField = byHint('Enter 10-digit mobile number');
      await tester.ensureVisible(mobileField);
      await tester.enterText(mobileField, '9876543210');
      await tester.pump();

      expect(
        find.text(
          'Mobile number (9876543210) already exists. Please use a different mobile number.',
        ),
        findsOneWidget,
      );

      final createBtn = find.text('Create');
      await tester.ensureVisible(createBtn);
      await tester.tap(createBtn);
      await tester.pumpAndSettle();

      expect(amcRepo.createCalls, 0);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });
  }

  testWidgets('EditProfileScreen blocks updating to another user phone number',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final usersRepo = _RecordingUsersRepo();
    const current = User(
      id: '1',
      name: 'Current User',
      email: 'me@test.com',
      phone: '9876500000',
      role: UserRole.manager,
    );
    const other = User(
      id: '2',
      name: 'Other User',
      email: 'other@test.com',
      phone: '9876543210',
      role: UserRole.technician,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(current),
          currentUserRoleProvider.overrideWithValue(UserRole.manager),
          usersListProvider.overrideWith((ref) async => [current, other]),
          companiesProvider.overrideWith((ref) async => const <Company>[]),
          usersRepositoryProvider.overrideWithValue(usersRepo),
        ],
        child: const MaterialApp(
          home: EditProfileScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final phoneField = find.byWidgetPredicate(
      (w) => w is TextField && w.keyboardType == TextInputType.phone,
    );
    await tester.ensureVisible(phoneField);
    await tester.enterText(phoneField, '9876543210');
    await tester.pump();

    final saveBtn = find.text('Save Changes');
    await tester.ensureVisible(saveBtn);
    await tester.tap(saveBtn);
    await tester.pumpAndSettle();

    expect(usersRepo.updateCalls, 0);
    expect(
      find.text(
        'Mobile number (9876543210) already exists. Please use a different mobile number.',
      ),
      findsWidgets,
    );
  });
}
