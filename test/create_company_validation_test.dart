import 'dart:async';

import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/errors/failures.dart';
import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/features/amcs/data/amc_provider.dart';
import 'package:evergreen/features/amcs/presentation/screens/create_amc_screen.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/users/data/user_provider.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingAmcRepository implements AmcRepository {
  int createCalls = 0;
  int updateCalls = 0;
  CompanyInput? lastInput;
  Object? error;

  @override
  Future<({Company? company, bool emailSent})> createCompany(
    CompanyInput input, {
    bool omitEmptyOptionals = false,
  }) async {
    createCalls++;
    lastInput = input;
    if (error != null) throw error!;
    return (
      company: Company(
        id: 777,
        name: input.name,
        branchName: input.branchName,
        email: input.email,
        gstNumber: input.gstNumber,
      ),
      emailSent: true,
    );
  }

  @override
  Future<({Company? company, bool emailSent})> updateCompany(
    int id,
    CompanyInput input,
  ) async {
    updateCalls++;
    lastInput = input;
    if (error != null) throw error!;
    return (
      company: Company(
        id: id,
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

Future<void> _selectBranch(WidgetTester tester, String branch) async {
  final picker = find.byKey(const Key('companyBranchDropdown'));
  await tester.ensureVisible(picker);
  await tester.tap(picker);
  await tester.pumpAndSettle();
  await tester.tap(find.text(branch).last);
  await tester.pumpAndSettle();
}

Future<void> _pumpWebCreate(
  WidgetTester tester, {
  required UserRole role,
  required _RecordingAmcRepository repo,
  List<Company> initialCompanies = const [],
  Future<List<Company>> Function(Ref ref)? companiesOverride,
}) async {
  tester.view.physicalSize = const Size(1280, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentUserRoleProvider.overrideWithValue(role),
        companiesProvider.overrideWith(
          companiesOverride ?? (ref) async => initialCompanies,
        ),
        amcRepositoryProvider.overrideWithValue(repo),
      ],
      child: const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CreateAmcScreen(isWebOverride: true),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final role in const [UserRole.superAdmin, UserRole.manager]) {
    testWidgets(
        '$role Web CreateAmcScreen validates required fields, AMC category/dates, and manager fields',
        (tester) async {
      final repo = _RecordingAmcRepository();
      await _pumpWebCreate(tester, role: role, repo: repo);

      Future<void> tapCreate() async {
        final btn = find.text('Create');
        await tester.ensureVisible(btn);
        await tester.tap(btn);
        await tester.pumpAndSettle();
      }

      // 1. Submitting blank form fails validation on mandatory Company fields
      // and never calls createCompany. Company Email, AMC/Dates, and Company
      // Manager Details remain optional.
      await tapCreate();
      expect(repo.createCalls, 0);
      expect(find.text('Company Name *'), findsOneWidget);
      expect(find.text('Enter Branch Name *'), findsOneWidget);
      expect(find.text('GST Number *'), findsOneWidget);
      expect(find.text('Company Address *'), findsOneWidget);
      expect(find.text('Name'), findsOneWidget);
      expect(find.text('Mobile Number'), findsOneWidget);
      expect(find.text('Email'), findsOneWidget);
      expect(find.text('Password'), findsOneWidget);
      expect(find.text('Company Email'), findsOneWidget);

      expect(find.text('Please fill Company Name'), findsOneWidget);
      expect(find.text('Please fill Branch Name'), findsOneWidget);
      expect(find.text('Please fill GST Number'), findsOneWidget);
      expect(find.text('Please fill Company Address'), findsOneWidget);
      expect(find.text('Please fill Name'), findsNothing);
      expect(find.text('Please fill Mobile Number'), findsNothing);
      expect(find.text('Please enter Email'), findsNothing);
      expect(find.text('Please enter Password'), findsNothing);

      final fields = find.byType(TextField);

      // 2. Fill mandatory Company fields, pick AMC Category -> requires Start/End Dates.
      // Partially/invalidly filling Company Manager triggers manager validation.
      await tester.enterText(fields.at(0), 'Frostline Foods');
      await _selectBranch(tester, 'Hyderabad');
      await tester.enterText(fields.at(2), '29ABCDE1234F1Z5');
      await tester.enterText(fields.at(3), 'Plot 14, Madhapur');
      await tester.enterText(fields.at(4), 'Priya');
      await tester.enterText(fields.at(5), '12345');
      await tester.enterText(fields.at(6), 'not-an-email');
      await tester.enterText(fields.at(7), '123');
      await tester.pump();

      final catField = find.text('AMC Category (NC AMC / C AMC)');
      await tester.ensureVisible(catField);
      await tester.tap(catField);
      await tester.pumpAndSettle();
      await tester.tap(find.text('C-AMC').last);
      await tester.pumpAndSettle();

      await tapCreate();
      expect(repo.createCalls, 0);
      expect(find.text('Please select Start Date'), findsOneWidget);
      expect(find.text('Please select End Date'), findsOneWidget);
      expect(find.text('Please enter a valid Mobile Number'), findsOneWidget);
      expect(find.text('Please enter a valid Email'), findsOneWidget);
      expect(find.text('Password must be 6 to 20 characters'), findsOneWidget);

      // 10-digit numbers not starting with 6-9 (e.g. 1000000000) or all
      // identical digits (e.g. 9999999999) are also rejected.
      await tester.enterText(fields.at(5), '1000000000');
      await tester.enterText(fields.at(6), 'priya@frostline.com');
      await tester.enterText(fields.at(7), 'Strong123');
      await tapCreate();
      expect(repo.createCalls, 0);
      expect(find.text('Please enter a valid Mobile Number'), findsOneWidget);

      await tester.enterText(fields.at(5), '9999999999');
      await tapCreate();
      expect(repo.createCalls, 0);
      expect(find.text('Please enter a valid Mobile Number'), findsOneWidget);

      await tester.enterText(fields.at(5), '9000000000');
      await tapCreate();
      expect(repo.createCalls, 0);
      expect(find.text('Please enter a valid Mobile Number'), findsOneWidget);

      // Clearing Password while manager fields are entered requires Password.
      await tester.enterText(fields.at(7), '');
      await tapCreate();
      expect(find.text('Please enter Password'), findsOneWidget);

      // 3. Switch to Regular & fix Manager details (leaving Company Email and
      // AMC Category/Dates optional) -> createCompany succeeds once.
      final svcField = find.text('AMC');
      await tester.ensureVisible(svcField);
      await tester.tap(svcField);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Regular').last);
      await tester.pumpAndSettle();

      await tester.enterText(fields.at(5), '9876543210');
      await tester.enterText(fields.at(6), 'priya@frostline.com');
      await tester.enterText(fields.at(7), 'Strong123');
      await tester.pump();

      await tapCreate();
      expect(repo.createCalls, 1);
      expect(repo.lastInput?.name, 'Frostline Foods');
      expect(repo.lastInput?.branchName, 'Hyderabad');
      expect(repo.lastInput?.serviceType, CompanyServiceType.regular);
      expect(repo.lastInput?.adminPassword, 'Strong123');

      // Let the 4-second _TopNotification timer settle cleanly.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets(
        '$role Web CreateAmcScreen submits with only mandatory fields (AMC, Company Email & Manager Details optional)',
        (tester) async {
      final repo = _RecordingAmcRepository();
      await _pumpWebCreate(tester, role: role, repo: repo);

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'Frostline Foods');
      await _selectBranch(tester, 'Hyderabad');
      await tester.enterText(fields.at(2), '29ABCDE1234F1Z5');
      await tester.enterText(fields.at(3), 'Plot 14, Madhapur');
      await tester.pump();

      final createBtn = find.text('Create');
      await tester.ensureVisible(createBtn);
      await tester.tap(createBtn);
      await tester.pumpAndSettle();

      expect(repo.createCalls, 1);
      expect(repo.lastInput?.email, isEmpty);
      expect(repo.lastInput?.serviceType, isNull);
      expect(repo.lastInput?.adminName, isEmpty);
      expect(repo.lastInput?.adminPhone, isEmpty);
      expect(repo.lastInput?.adminEmail, isEmpty);
      expect(repo.lastInput?.adminPassword, isEmpty);
      expect(repo.lastInput?.sendCredentials, isFalse);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets(
        '$role Web Update Company enforces mandatory * labels and optional Company Email & Manager Details',
        (tester) async {
      final repo = _RecordingAmcRepository();
      tester.view.physicalSize = const Size(1280, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      const existing = Company(
        id: 77,
        name: 'Frostline Foods',
        branchName: 'Hyderabad',
        gstNumber: '29ABCDE1234F1Z5',
        location: 'Madhapur',
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(role),
            companiesProvider.overrideWith((ref) async => const [existing]),
            amcRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CreateAmcScreen(
              isWebOverride: true,
              editCompany: {'company': existing},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Company Name *'), findsOneWidget);
      expect(find.text('Enter Branch Name *'), findsOneWidget);
      expect(find.text('GST Number *'), findsOneWidget);
      expect(find.text('Company Address *'), findsOneWidget);
      expect(find.text('Name'), findsOneWidget);
      expect(find.text('Mobile Number'), findsOneWidget);
      expect(find.text('Email'), findsOneWidget);
      expect(find.text('Password'), findsOneWidget);
      expect(find.text('Company Email'), findsOneWidget);
      expect(find.text('Start Date'), findsOneWidget);
      expect(find.text('End Date'), findsOneWidget);

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(2), ''); // Clear GST
      final updateBtn = find.text('Update');
      await tester.ensureVisible(updateBtn);
      await tester.tap(updateBtn);
      await tester.pumpAndSettle();

      expect(find.text('Please fill GST Number'), findsOneWidget);
      expect(find.text('Please fill Name'), findsNothing);
      expect(find.text('Please fill Mobile Number'), findsNothing);
      expect(find.text('Please enter Email'), findsNothing);
      expect(find.text('Please enter Password'), findsNothing);
      expect(find.text('Please enter Company Email'), findsNothing);
    });

    testWidgets(
        '$role Web Update Company with existing linked manager preserves password when blank',
        (tester) async {
      final repo = _RecordingAmcRepository();
      tester.view.physicalSize = const Size(1280, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      const linkedExisting = Company(
        id: 78,
        name: 'Frostline Foods',
        branchName: 'Hyderabad',
        gstNumber: '29ABCDE1234F1Z5',
        location: 'Madhapur',
        poc: TaskPerson(id: 501, name: 'Priya', phone: '9876543210'),
        pocEmail: 'priya@frostline.com',
        managerName: 'Priya',
        managerPhone: '9876543210',
        managerCount: 1,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(role),
            companiesProvider
                .overrideWith((ref) async => const [linkedExisting]),
            amcRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CreateAmcScreen(
              isWebOverride: true,
              editCompany: {'company': linkedExisting},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(3), 'Hitech City, Hyderabad');
      final updateBtn = find.text('Update');
      await tester.ensureVisible(updateBtn);
      await tester.tap(updateBtn);
      await tester.pumpAndSettle();

      expect(repo.updateCalls, 1);
      expect(repo.lastInput?.address, 'Hitech City, Hyderabad');
      expect(repo.lastInput?.adminPassword, isEmpty);

      // Edit mode also supports Generate New Password and submits the generated password.
      final genBtn = find.byKey(const Key('webRegeneratePassword'));
      expect(genBtn, findsOneWidget);
      await tester.ensureVisible(genBtn);
      await tester.tap(genBtn);
      await tester.pumpAndSettle();
      await tester.ensureVisible(updateBtn);
      await tester.tap(updateBtn);
      await tester.pumpAndSettle();
      expect(repo.updateCalls, 2);
      expect(repo.lastInput?.adminPassword, isNotEmpty);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets(
        '$role Web CreateAmcScreen does not bypass backend validation error when companies cache was empty/cold',
        (tester) async {
      final companiesCompleter = Completer<List<Company>>();
      final repo = _RecordingAmcRepository()
        ..error = FailureException(
          ServerFailure(message: 'GST already exists', statusCode: 400),
        );

      await _pumpWebCreate(
        tester,
        role: role,
        repo: repo,
        companiesOverride: (_) => companiesCompleter.future,
      );

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'Existing Co');
      await _selectBranch(tester, 'Hyderabad');
      await tester.enterText(fields.at(2), '29ABCDE1234F1Z5');
      await tester.enterText(fields.at(3), 'Hyderabad');
      await tester.enterText(fields.at(4), 'Existing Manager');
      await tester.enterText(fields.at(5), '9876543210');
      await tester.enterText(fields.at(6), 'mgr@existing.com');
      await tester.pump();

      final createBtn = find.text('Create');
      await tester.ensureVisible(createBtn);
      await tester.tap(createBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pumpAndSettle();

      // Backend 400 error surfaces cleanly instead of being bypassed by polling.
      expect(repo.createCalls, 1);
      expect(find.textContaining('GST already exists'), findsOneWidget);
      expect(find.byType(CreateAmcScreen), findsOneWidget);

      if (!companiesCompleter.isCompleted) {
        companiesCompleter.complete(const [
          Company(
            id: 1,
            name: 'Existing Co',
            branchName: '',
            gstNumber: '29ABCDE1234F1Z5',
          ),
        ]);
      }
      // Allow _TopNotification timer (4s) to settle cleanly.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });
  }

  testWidgets(
      'Mobile CreateAmcScreen rejects dummy 10-digit numbers like 1000000000 and 9000000000',
      (tester) async {
    tester.view.physicalSize = const Size(600, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final repo = _RecordingAmcRepository();
    await tester.pumpWidget(
      ProviderScope(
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
          amcRepositoryProvider.overrideWithValue(repo),
          companiesProvider.overrideWith((ref) async => const []),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const CreateAmcScreen(isWebOverride: false),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder byHint(String hint) => find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.hintText == hint,
        );

    await tester.enterText(byHint('Enter company name'), 'Frostline Foods');
    await _selectBranch(tester, 'Hyderabad');
    await tester.enterText(byHint('Enter GST number'), '29ABCDE1234F1Z5');
    await tester.enterText(
      byHint('Enter company address'),
      'Plot 14, Madhapur',
    );
    await tester.enterText(byHint('Enter name'), 'Priya');
    await tester.enterText(byHint('Enter email'), 'priya@frostline.com');
    await tester.enterText(byHint('Enter password'), 'Strong123');

    Future<void> tapCreate() async {
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
    }

    for (final invalid in const ['1000000000', '9000000000', '9999999999']) {
      await tester.ensureVisible(byHint('Enter 10-digit mobile number'));
      await tester.enterText(byHint('Enter 10-digit mobile number'), invalid);
      await tester.pump();
      await tapCreate();
      expect(repo.createCalls, 0);
      expect(find.text('Please enter a valid Mobile Number'), findsWidgets);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }

    await tester.ensureVisible(byHint('Enter 10-digit mobile number'));
    await tester.enterText(byHint('Enter 10-digit mobile number'), '9876543210');
    await tester.pump();
    await tapCreate();
    expect(repo.createCalls, 1);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  for (final isWeb in [true, false]) {
    testWidgets(
        'CreateAmcScreen identifies which email already exists (Company Email vs Company Manager Email) on ${isWeb ? "web" : "mobile"}',
        (tester) async {
      tester.view.physicalSize =
          isWeb ? const Size(1280, 1200) : const Size(600, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final repo = _RecordingAmcRepository();
      const existingCompany = Company(
        id: 10,
        name: 'Existing Co',
        branchName: 'Main',
        email: 'company@existing.com',
        pocEmail: 'poc@existing.com',
      );
      const existingUser = User(
        id: '55',
        name: 'Existing Mgr',
        email: 'manager@existing.com',
        role: UserRole.clientAdmin,
      );

      await tester.pumpWidget(
        ProviderScope(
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
            amcRepositoryProvider.overrideWithValue(repo),
            companiesProvider.overrideWith((ref) async => const [existingCompany]),
            usersListProvider.overrideWith((ref) async => const [existingUser]),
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

      await tester.enterText(
        byHint('Enter company name'),
        'New Co',
      );
      await _selectBranch(tester, 'Hyderabad');
      await tester.enterText(
        byHint('Enter GST number'),
        '29ABCDE1234F1Z5',
      );
      await tester.enterText(
        byHint('Enter company address'),
        'Plot 1',
      );
      await tester.enterText(byHint('Enter name'), 'New Manager');
      await tester.ensureVisible(byHint('Enter 10-digit mobile number'));
      await tester.enterText(byHint('Enter 10-digit mobile number'), '9876543210');
      await tester.enterText(byHint('Enter password'), 'Strong123');

      Future<void> tapCreate() async {
        final btn = find.text('Create');
        await tester.ensureVisible(btn);
        await tester.tap(btn);
        await tester.pumpAndSettle();
      }

      // 1) Duplicate Company Email identifies Company Email specifically.
      await tester.ensureVisible(byHint('Enter company email'));
      await tester.enterText(
        byHint('Enter company email'),
        'company@existing.com',
      );
      await tester.ensureVisible(byHint('Enter email'));
      await tester.enterText(byHint('Enter email'), 'fresh.mgr@newco.com');
      await tester.pump();
      await tapCreate();

      expect(repo.createCalls, 0);
      expect(
        find.textContaining('Company Email (company@existing.com) already exists'),
        findsWidgets,
      );
      expect(find.textContaining('Company Manager Email'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // 2) Valid Company Email + duplicate Manager Email identifies Company Manager Email specifically.
      await tester.ensureVisible(byHint('Enter company email'));
      await tester.enterText(byHint('Enter company email'), 'fresh@newco.com');
      await tester.ensureVisible(byHint('Enter email'));
      await tester.enterText(byHint('Enter email'), 'manager@existing.com');
      await tester.pump();
      await tapCreate();

      expect(repo.createCalls, 0);
      expect(
        find.textContaining(
          'Company Manager Email (manager@existing.com) already exists',
        ),
        findsWidgets,
      );
      expect(find.textContaining('Company Email (fresh@newco.com)'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });
  }

  testWidgets(
      'Web CreateAmcScreen maps backend duplicate email error to the matching email field',
      (tester) async {
    final repo = _RecordingAmcRepository()
      ..error = FailureException(
        ServerFailure(
          message: 'Email company@dup.com already exists',
          statusCode: 400,
        ),
      );

    await _pumpWebCreate(
      tester,
      role: UserRole.superAdmin,
      repo: repo,
      companiesOverride: (_) async => const [],
    );

    Finder byHint(String hint) => find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.hintText == hint,
        );

    await tester.enterText(byHint('Enter company name'), 'Dup Co');
    await _selectBranch(tester, 'Hyderabad');
    await tester.enterText(byHint('Enter company email'), 'company@dup.com');
    await tester.enterText(byHint('Enter GST number'), '29ABCDE1234F1Z5');
    await tester.enterText(byHint('Enter company address'), 'Hyd');
    await tester.enterText(byHint('Enter name'), 'Manager');
    await tester.enterText(byHint('Enter 10-digit mobile number'), '9876543210');
    await tester.enterText(byHint('Enter email'), 'mgr@unique.com');
    await tester.pump();

    final createBtn = find.text('Create');
    await tester.ensureVisible(createBtn);
    await tester.tap(createBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pumpAndSettle();

    expect(repo.createCalls, 1);
    expect(
      find.textContaining('Company Email (company@dup.com) is invalid or already exists'),
      findsWidgets,
    );
    expect(find.textContaining('Company Manager Email'), findsNothing);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  for (final isWeb in [true, false]) {
    testWidgets(
        'CreateAmcScreen shows live error immediately when entering 1000000000/9000000000/9999999999 (web=$isWeb)',
        (tester) async {
      final repo = _RecordingAmcRepository();
      tester.view.physicalSize = const Size(1280, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
            companiesProvider.overrideWith((ref) async => const []),
            usersListProvider.overrideWith((ref) async => const []),
            amcRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CreateAmcScreen(isWebOverride: isWeb),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final mobileField = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            w.decoration?.hintText == 'Enter 10-digit mobile number',
      );
      await tester.ensureVisible(mobileField);

      for (final dummy in ['1000000000', '9000000000', '9999999999']) {
        await tester.enterText(mobileField, dummy);
        await tester.pump();
        expect(find.text('Please enter a valid Mobile Number'), findsOneWidget);
        if (isWeb) {
          // Ensure no outer DecoratedBox draws a second red border around
          // both the 'Mobile Number' label and the TextField.
          final outerRedBoxes = find.byWidgetPredicate(
            (w) =>
                w is DecoratedBox &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).border?.top.color ==
                    const Color(0xFFD32F2F),
          );
          expect(outerRedBoxes, findsNothing);
        }
      }

      await tester.enterText(mobileField, '9876543210');
      await tester.pump();
      expect(find.text('Please enter a valid Mobile Number'), findsNothing);
    });
  }

  for (final isWeb in [true, false]) {
    testWidgets(
        'Update Company Service Type shows only AMC, Non-AMC, Regular (not NC-AMC/C-AMC) on ${isWeb ? "web" : "mobile"}',
        (tester) async {
      final repo = _RecordingAmcRepository();
      tester.view.physicalSize =
          isWeb ? const Size(1280, 1200) : const Size(600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      const nonAmcExisting = Company(
        id: 88,
        name: 'Arctic Kitchens',
        branchName: 'Main',
        gstNumber: '29ABCDE1234F1Z5',
        location: 'Hyd',
        serviceType: CompanyServiceType.nonAmc,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
            companiesProvider
                .overrideWith((ref) async => const [nonAmcExisting]),
            usersListProvider.overrideWith((ref) async => const []),
            amcRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CreateAmcScreen(
              isWebOverride: isWeb,
              editCompany: const {'company': nonAmcExisting},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final serviceDropdown = find.text('Non-AMC').last;
      await tester.ensureVisible(serviceDropdown);
      await tester.tap(serviceDropdown);
      await tester.pumpAndSettle();

      for (final option in ['AMC', 'Non-AMC', 'Regular']) {
        expect(find.text(option), findsWidgets);
      }
      expect(find.text('NC-AMC'), findsNothing);
      expect(find.text('C-AMC'), findsNothing);

      await tester.tap(find.text('AMC').last);
      await tester.pumpAndSettle();

      expect(find.text('AMC Category'), findsOneWidget);
      expect(find.text('Start Date'), findsOneWidget);
      expect(find.text('End Date'), findsOneWidget);
    });

    testWidgets(
        'Update Company allows removing Company Manager Details and updates cleanly on ${isWeb ? "web" : "mobile"}',
        (tester) async {
      final repo = _RecordingAmcRepository();
      tester.view.physicalSize =
          isWeb ? const Size(1280, 1200) : const Size(600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      const linkedCompany = Company(
        id: 89,
        name: 'Evergreen Coolers',
        branchName: 'Hyderabad',
        gstNumber: '29ABCDE1234F1Z5',
        location: 'Madhapur',
        poc: TaskPerson(id: 502, name: 'Priya', phone: '9876543210'),
        pocEmail: 'priya@evergreen.com',
        managerName: 'Priya',
        managerPhone: '9876543210',
        managerCount: 1,
      );

      await tester.pumpWidget(
        ProviderScope(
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
            companiesProvider
                .overrideWith((ref) async => const [linkedCompany]),
            usersListProvider.overrideWith((ref) async => const []),
            amcRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CreateAmcScreen(
              isWebOverride: isWeb,
              editCompany: const {'company': linkedCompany},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Priya'), findsOneWidget);
      expect(find.text('9876543210'), findsOneWidget);
      expect(find.text('priya@evergreen.com'), findsOneWidget);

      final removeBtn = find.byKey(
        Key(isWeb ? 'webClearManagerDetails' : 'clearManagerDetails'),
      );
      expect(removeBtn, findsOneWidget);
      await tester.ensureVisible(removeBtn);
      await tester.tap(removeBtn);
      await tester.pumpAndSettle();

      expect(removeBtn, findsNothing);
      expect(find.text('Priya'), findsNothing);
      expect(find.text('9876543210'), findsNothing);
      expect(find.text('priya@evergreen.com'), findsNothing);

      final updateBtn = find.text(isWeb ? 'Update' : 'Save');
      await tester.ensureVisible(updateBtn);
      await tester.tap(updateBtn);
      await tester.pumpAndSettle();

      expect(find.text('Please fill Name'), findsNothing);
      expect(find.text('Please fill Mobile Number'), findsNothing);
      expect(find.text('Please enter Email'), findsNothing);
      expect(repo.updateCalls, 1);
      expect(repo.lastInput?.name, 'Evergreen Coolers');
      expect(repo.lastInput?.adminName, isEmpty);
      expect(repo.lastInput?.adminPhone, isEmpty);
      expect(repo.lastInput?.adminEmail, isEmpty);
      expect(repo.lastInput?.adminPassword, isEmpty);
      expect(repo.lastInput?.sendCredentials, isFalse);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets(
        'CreateAmcScreen rejects identical Company Email and Company Manager Email live and on submit (web=$isWeb)',
        (tester) async {
      final repo = _RecordingAmcRepository();
      tester.view.physicalSize =
          isWeb ? const Size(1280, 1200) : const Size(600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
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
            companiesProvider.overrideWith((ref) async => const []),
            usersListProvider.overrideWith((ref) async => const []),
            amcRepositoryProvider.overrideWithValue(repo),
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

      await tester.enterText(byHint('Enter company name'), 'Same Email Co');
      await _selectBranch(tester, 'Hyderabad');
      await tester.enterText(byHint('Enter GST number'), '29ABCDE1234F1Z5');
      await tester.enterText(byHint('Enter company address'), 'Madhapur');
      await tester.enterText(byHint('Enter name'), 'Priya');
      await tester.ensureVisible(byHint('Enter 10-digit mobile number'));
      await tester.enterText(
        byHint('Enter 10-digit mobile number'),
        '9876543210',
      );
      await tester.enterText(byHint('Enter password'), 'Strong123');

      await tester.ensureVisible(byHint('Enter company email'));
      await tester.enterText(
        byHint('Enter company email'),
        'same@company.com',
      );
      await tester.ensureVisible(byHint('Enter email'));
      await tester.enterText(byHint('Enter email'), 'SAME@company.com');
      await tester.pump();

      const msgPrefix =
          'Company Email and Company Manager Email are both the same';
      // Both email fields show the inline error immediately while typing.
      expect(find.textContaining(msgPrefix), findsNWidgets(2));

      final createBtn = find.text('Create');
      await tester.ensureVisible(createBtn);
      await tester.tap(createBtn);
      await tester.pumpAndSettle();

      expect(repo.createCalls, 0);
      expect(find.textContaining(msgPrefix), findsWidgets);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // Changing Company Manager Email clears the error and allows creation.
      await tester.ensureVisible(byHint('Enter email'));
      await tester.enterText(byHint('Enter email'), 'manager@company.com');
      await tester.pump();
      expect(find.textContaining(msgPrefix), findsNothing);

      await tester.ensureVisible(createBtn);
      await tester.tap(createBtn);
      await tester.pumpAndSettle();

      expect(repo.createCalls, 1);
      expect(repo.lastInput?.email, 'same@company.com');
      expect(repo.lastInput?.adminEmail, 'manager@company.com');

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets(
        'CreateAmcScreen rejects duplicate GST Number before submit (web=$isWeb)',
        (tester) async {
      final repo = _RecordingAmcRepository();
      tester.view.physicalSize =
          isWeb ? const Size(1280, 1200) : const Size(600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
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
            companiesProvider.overrideWith(
              (ref) async => const [
                Company(
                  id: 77,
                  name: 'Existing Co',
                  branchName: 'Hyderabad',
                  gstNumber: '29ABCDE1234F1Z5',
                ),
              ],
            ),
            usersListProvider.overrideWith((ref) async => const []),
            amcRepositoryProvider.overrideWithValue(repo),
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
      await _selectBranch(tester, 'Hyderabad');
      await tester.enterText(byHint('Enter GST number'), '29ABCDE1234F1Z5');
      await tester.ensureVisible(byHint('Enter company address'));
      await tester.enterText(byHint('Enter company address'), 'Road 1');

      final createBtn = find.text('Create');
      await tester.ensureVisible(createBtn);
      await tester.tap(createBtn);
      await tester.pumpAndSettle();

      expect(repo.createCalls, 0);
      expect(
        find.textContaining('GST Number (29ABCDE1234F1Z5) already exists'),
        findsWidgets,
      );
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });
  }

  for (final role in const [UserRole.superAdmin, UserRole.manager]) {
    for (final isWeb in const [true, false]) {
      testWidgets(
          '$role ${isWeb ? 'web' : 'mobile'} CreateAmcScreen rejects integers in Company Name',
          (tester) async {
        final repo = _RecordingAmcRepository();
        tester.view.physicalSize =
            isWeb ? const Size(1280, 1200) : const Size(480, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserRoleProvider.overrideWithValue(role),
              currentUserProvider.overrideWithValue(
                User(
                  id: '1',
                  name: 'User',
                  email: 'user@test.com',
                  role: role,
                ),
              ),
              companiesProvider.overrideWith((ref) async => const []),
              usersListProvider.overrideWith((ref) async => const []),
              amcRepositoryProvider.overrideWithValue(repo),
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

        await tester.enterText(byHint('Enter company name'), '12345');
        await tester.pump();
        expect(find.text('Company name must not contain numbers'), findsOneWidget);

        await tester.enterText(byHint('Enter company name'), 'Acme 99');
        await _selectBranch(tester, 'Hyderabad');
        await tester.enterText(byHint('Enter GST number'), '29ABCDE1234F1Z5');
        await tester.ensureVisible(byHint('Enter company address'));
        await tester.enterText(byHint('Enter company address'), 'Road 1');

        final createBtn = find.text('Create');
        await tester.ensureVisible(createBtn);
        await tester.tap(createBtn);
        await tester.pumpAndSettle();

        expect(repo.createCalls, 0);
        expect(
          find.text('Company name must not contain numbers'),
          findsWidgets,
        );
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      });
    }
  }
}
