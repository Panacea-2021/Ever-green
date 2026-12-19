import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/errors/failures.dart';
import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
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

class _RecordingUsersRepository implements UsersRepository {
  int createCalls = 0;
  List<int> lastCompanyIds = const [];
  UserRole? lastRole;
  String lastBranchName = '';
  String lastAddress = '';
  String lastLocation = '';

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
    lastCompanyIds = companyIds;
    lastBranchName = branchName;
    lastAddress = address;
    lastLocation = location;
    return const Right('User created');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _companyWithManager = Company(
  id: 101,
  name: 'Acme Cold Storage',
  branchName: 'Hyderabad',
);

const _companyWithoutManager = Company(
  id: 102,
  name: 'Fresh Foods Ltd',
  branchName: 'Pune',
);

const _existingManager = User(
  id: '10',
  email: 'alice@acme.com',
  name: 'Alice Manager',
  role: UserRole.clientAdmin,
  companies: [
    UserCompany(id: 101, name: 'Acme Cold Storage', branchName: 'Hyderabad'),
  ],
);

const _existingPoc = User(
  id: '11',
  email: 'poc@fresh.com',
  name: 'Bob POC',
  role: UserRole.client,
  companies: [
    UserCompany(id: 102, name: 'Fresh Foods Ltd', branchName: 'Pune'),
  ],
);

void main() {
  test('existingCompanyManagerName enforces one Company Manager per company cleanly', () {
    final map = existingCompanyManagersByCompany(
      companies: const [_companyWithManager, _companyWithoutManager],
      users: const [_existingManager, _existingPoc],
    );
    expect(map, {101: 'Alice Manager'});

    final editingSelf = existingCompanyManagersByCompany(
      companies: const [_companyWithManager, _companyWithoutManager],
      users: const [_existingManager, _existingPoc],
      excludeUserId: _existingManager.id,
    );
    expect(editingSelf, isEmpty);

    const metadataCompany = Company(
      id: 103,
      name: 'Fallback Co',
      managerCount: 1,
      managerName: 'Meta Manager',
    );
    expect(
      existingCompanyManagerName(
        company: metadataCompany,
        users: const [],
        usersLoaded: false,
      ),
      'Meta Manager',
    );
    expect(
      existingCompanyManagerName(
        company: metadataCompany,
        users: const [],
        usersLoaded: true,
      ),
      isNull,
    );
  });

  for (final actorRole in const [UserRole.superAdmin, UserRole.manager]) {
    testWidgets(
        'Web AddUserScreen for $actorRole blocks creating a second Company Manager for a company that already has one',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final repo = _RecordingUsersRepository();
      final actor = User(
        id: '1',
        email: '${actorRole.name}@example.com',
        name: 'Admin Actor',
        role: actorRole,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(actorRole),
            currentUserProvider.overrideWithValue(actor),
            companiesProvider.overrideWith(
              (ref) async => const [_companyWithManager, _companyWithoutManager],
            ),
            usersListProvider.overrideWith(
              (ref) async => const [_existingManager, _existingPoc],
            ),
            usersRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: AddUserScreen(isWebOverride: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Name'),
        'Second Manager',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Mobile Number'),
        '9988776655',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email ID'),
        'second.mgr@acme.com',
      );

      // Select Access Type -> Company Manager.
      final accessTapTarget = find
          .ancestor(
            of: find.text('Access Type').last,
            matching: find.byType(GestureDetector),
          )
          .first;
      await tester.ensureVisible(accessTapTarget);
      await tester.tap(accessTapTarget);
      await tester.pumpAndSettle();

      await tester.tap(find.text(UserRole.clientAdmin.label).last);
      await tester.pumpAndSettle();

      // Open Company / AMC dropdown.
      final companyTapTarget = find
          .ancestor(
            of: find.text('Search and select AMC'),
            matching: find.byType(GestureDetector),
          )
          .first;
      await tester.ensureVisible(companyTapTarget);
      await tester.tap(companyTapTarget);
      await tester.pumpAndSettle();

      // Company 101 can be selected in the dropdown without pre-emptive blocking.
      expect(
        find.text('Already has Company Manager: Alice Manager'),
        findsNothing,
      );
      await tester.tap(find.text('Acme Cold Storage - Hyderabad'));
      await tester.pumpAndSettle();

      // Clicking Create shows the conflict error and does not call createUser.
      final saveBtn = find.byKey(const Key('add-user-save'));
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(repo.createCalls, 0);
      expect(
        find.text(
          'This company already has a Company Manager (Alice Manager). Only one Company Manager is allowed per company.',
        ),
        findsWidgets,
      );

      // Dismiss the SnackBar before interacting with the form again.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // Re-open Company / AMC dropdown and select Company 102 (only has a POC).
      final selectedCompanyTapTarget = find
          .ancestor(
            of: find.text('Acme Cold Storage - Hyderabad').first,
            matching: find.byType(GestureDetector),
          )
          .first;
      await tester.ensureVisible(selectedCompanyTapTarget);
      await tester.tap(selectedCompanyTapTarget);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Fresh Foods Ltd - Pune'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(repo.createCalls, 1);
      expect(repo.lastRole, UserRole.clientAdmin);
      expect(repo.lastCompanyIds, [102]);
    });

    testWidgets(
        'Web AddUserScreen for $actorRole validates conflicting company on Create when switching Access Type to Company Manager',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final repo = _RecordingUsersRepository();
      final actor = User(
        id: '1',
        email: '${actorRole.name}@example.com',
        name: 'Admin Actor',
        role: actorRole,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(actorRole),
            currentUserProvider.overrideWithValue(actor),
            companiesProvider.overrideWith(
              (ref) async => const [_companyWithManager, _companyWithoutManager],
            ),
            usersListProvider.overrideWith(
              (ref) async => const [_existingManager, _existingPoc],
            ),
            usersRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: AddUserScreen(isWebOverride: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Name'),
        'Second Manager',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Mobile Number'),
        '9988776655',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email ID'),
        'second.mgr@acme.com',
      );

      // Pick POC first and select company 101 (allowed for POC).
      final accessTapTarget = find
          .ancestor(
            of: find.text('Access Type').last,
            matching: find.byType(GestureDetector),
          )
          .first;
      await tester.ensureVisible(accessTapTarget);
      await tester.tap(accessTapTarget);
      await tester.pumpAndSettle();
      final roleScrollable = find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .last;
      await tester.scrollUntilVisible(
        find.text(UserRole.client.label),
        80,
        scrollable: roleScrollable,
      );
      await tester.tap(find.text(UserRole.client.label).last);
      await tester.pumpAndSettle();

      final companyTapTarget = find
          .ancestor(
            of: find.text('Search and select AMC'),
            matching: find.byType(GestureDetector),
          )
          .first;
      await tester.ensureVisible(companyTapTarget);
      await tester.tap(companyTapTarget);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Acme Cold Storage - Hyderabad'));
      await tester.pumpAndSettle();

      // Switch role to Company Manager -> keeps company selected and shows error on Create.
      final selectedRoleTarget = find
          .ancestor(
            of: find.text(UserRole.client.label).last,
            matching: find.byType(GestureDetector),
          )
          .first;
      await tester.ensureVisible(selectedRoleTarget);
      await tester.tap(selectedRoleTarget);
      await tester.pumpAndSettle();
      await tester.tap(find.text(UserRole.clientAdmin.label).last);
      await tester.pumpAndSettle();

      expect(find.text('Acme Cold Storage - Hyderabad'), findsOneWidget);

      final saveBtn = find.byKey(const Key('add-user-save'));
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(repo.createCalls, 0);
      expect(
        find.text(
          'This company already has a Company Manager (Alice Manager). Only one Company Manager is allowed per company.',
        ),
        findsWidgets,
      );
    });
  }

  testWidgets(
      'EditUserDialog blocks assigning a second Company Manager to a company that already has one',
      (tester) async {
    EditUserDialogResult? submitted;

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: EditUserDialog(
            userName: 'Bob POC',
            initialPhone: '9876543210',
            initialEmail: 'bob@acme.com',
            initialRole: UserRole.client,
            roleChoices: [UserRole.client, UserRole.clientAdmin],
            companies: [_companyWithManager, _companyWithoutManager],
            initialCompanyIds: {101},
            existingManagersByCompany: {101: 'Alice Manager'},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Switch role from POC to Company Manager while company 101 is checked.
    await tester.ensureVisible(find.text(UserRole.client.label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(UserRole.client.label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(UserRole.clientAdmin.label).last);
    await tester.pumpAndSettle();

    expect(
      find.text('Already has Company Manager: Alice Manager'),
      findsOneWidget,
    );

    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();

    expect(submitted, isNull);
    expect(
      find.text(
        'Acme Cold Storage - Hyderabad already has a Company Manager (Alice Manager). Only one Company Manager is allowed per company.',
      ),
      findsOneWidget,
    );
  });
}
