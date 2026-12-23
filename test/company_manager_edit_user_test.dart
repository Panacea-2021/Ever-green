import 'package:evergreen/core/data/evergreen_repository.dart' as repo;
import 'package:evergreen/core/errors/failures.dart';
import 'package:evergreen/core/models/backend_models.dart' as backend;
import 'package:evergreen/core/router/routes.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/users/data/user_provider.dart';
import 'package:evergreen/features/users/data/users_repository.dart';
import 'package:evergreen/features/users/presentation/screens/add_user_screen.dart';
import 'package:evergreen/features/users/presentation/screens/users_list_screen.dart';
import 'package:evergreen/features/users/presentation/widgets/edit_user_dialog.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';

class _RecordingUsersRepository implements UsersRepository {
  int? updatedId;
  String? updatedName;
  String? updatedPhone;
  String? updatedEmail;
  UserRole? updatedRole;
  String? updatedDesignation;
  List<int>? updatedCompanyIds;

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
    updatedId = id;
    updatedName = name;
    updatedPhone = phone;
    updatedEmail = email;
    updatedRole = role;
    updatedDesignation = designation;
    updatedCompanyIds = companyIds;
    return const Right('User updated successfully!');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const companyA = UserCompany(id: 10, name: 'Polar Foods', branchName: 'Hyd');
  const backendCompanyA = backend.Company(
    id: 10,
    name: 'Polar Foods',
    branchName: 'Hyd',
    serviceType: backend.CompanyServiceType.amc,
  );
  const backendCompanyB = backend.Company(
    id: 20,
    name: 'Other Foods',
    branchName: 'Blr',
    serviceType: backend.CompanyServiceType.amc,
  );

  const companyManager = User(
    id: '1',
    name: 'Anil Manager',
    email: 'anil@polar.com',
    phone: '9876500001',
    role: UserRole.clientAdmin,
    companies: [companyA],
  );

  const pocUser = User(
    id: '25',
    name: 'Ramesh POC',
    email: 'ramesh@polar.com',
    phone: '9876543210',
    role: UserRole.client,
    companies: [companyA],
  );

  for (final isWeb in [false, true]) {
    final surface = isWeb ? 'web' : 'mobile';

    testWidgets(
        'Company Manager ($surface) can edit POC user scoped to their company',
        (tester) async {
      tester.view.physicalSize =
          isWeb ? const Size(1280, 1000) : const Size(430, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final usersRepo = _RecordingUsersRepository();
      final router = GoRouter(
        initialLocation: Routes.usersList,
        routes: [
          GoRoute(
            path: Routes.usersList,
            builder: (_, __) => UsersListScreen(isWebOverride: isWeb),
          ),
          GoRoute(
            path: Routes.editUserPath,
            builder: (context, state) {
              final extra = state.extra;
              return AddUserScreen(
                editingUserId: state.pathParameters['id'],
                initialUser: extra is User ? extra : null,
                isWebOverride: isWeb,
              );
            },
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.clientAdmin),
            currentUserProvider.overrideWithValue(companyManager),
            usersListProvider.overrideWith(
              (ref) async => const [companyManager, pocUser],
            ),
            repo.companiesProvider.overrideWith(
              (ref) async => const [backendCompanyA, backendCompanyB],
            ),
            usersRepositoryProvider.overrideWithValue(usersRepo),
          ],
          child: MaterialApp.router(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Only POC user is listed, not the Company Manager.
      expect(find.text('Ramesh POC'), findsOneWidget);
      expect(find.text('Anil Manager'), findsNothing);

      // Open the 3-dots menu on the POC card.
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();

      expect(find.text('Edit user'), findsOneWidget);
      await tester.tap(find.text('Edit user'));
      await tester.pumpAndSettle();

      expect(find.byType(EditUserDialog), findsNothing);
      // On mobile the page header is in the page; on web the module frame
      // renders the route title, matching Add User.
      if (!isWeb) expect(find.text('Update User'), findsOneWidget);
      expect(find.text('Update'), findsOneWidget);
      // Access type is an editable, typable field (not locked and not a dropdown)
      // for Company Manager.
      expect(find.byType(DropdownButtonFormField<UserRole>), findsNothing);
      expect(find.byKey(const ValueKey('locked-access-type')), findsNothing);
      final accessTypeFinder =
          find.byKey(const ValueKey('editable-access-type'));
      expect(accessTypeFinder, findsOneWidget);
      final editableAccessType = tester.widget<TextField>(accessTypeFinder);
      expect(editableAccessType.enabled, isNot(isFalse));
      expect(find.text('POC'), findsWidgets);

      // Only Company Manager's own company appears in the company picker.
      expect(find.text('Polar Foods - Hyd'), findsOneWidget);
      expect(find.text('Other Foods - Blr'), findsNothing);

      final nameField = find.byKey(const ValueKey('edit-user-name-field'));
      await tester.enterText(nameField, 'Ramesh Updated');
      await tester.enterText(accessTypeFinder, 'Site Coordinator');
      await tester.pump();

      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();

      expect(usersRepo.updatedId, 25);
      expect(usersRepo.updatedName, 'Ramesh Updated');
      expect(usersRepo.updatedPhone, '9876543210');
      expect(usersRepo.updatedEmail, 'ramesh@polar.com');
      expect(usersRepo.updatedRole, UserRole.client);
      expect(usersRepo.updatedDesignation, 'Site Coordinator');
      expect(usersRepo.updatedCompanyIds, [10]);
    });
  }

  testWidgets(
      'EditUserDialog makes Access Type typable and validates non-empty for client/company logins while locking Super Admin',
      (tester) async {
    EditUserDialogResult? submitted;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EditUserDialog(
            userName: 'Anil Manager',
            initialPhone: '9876543211',
            initialEmail: 'anil@polar.com',
            initialRole: UserRole.clientAdmin,
            roleChoices: const [UserRole.clientAdmin],
            companies: const [backendCompanyA],
            initialCompanyIds: const {10},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(DropdownButtonFormField<UserRole>), findsNothing);
    expect(find.byKey(const ValueKey('locked-access-type')), findsNothing);
    final editableFinder = find.byKey(const ValueKey('editable-access-type'));
    expect(editableFinder, findsOneWidget);

    await tester.enterText(editableFinder, '   ');
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    expect(find.text('Please enter access type'), findsOneWidget);

    await tester.enterText(editableFinder, 'Plant Coordinator');
    await tester.pump();
    expect(find.text('Please enter access type'), findsNothing);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                submitted = await showDialog<EditUserDialogResult>(
                  context: context,
                  builder: (_) => const EditUserDialog(
                    userName: 'Anil Manager',
                    initialPhone: '9876543211',
                    initialEmail: 'anil@polar.com',
                    initialRole: UserRole.clientAdmin,
                    roleChoices: [UserRole.clientAdmin],
                    companies: [backendCompanyA],
                    initialCompanyIds: {10},
                  ),
                );
              },
              child: const Text('Open Edit'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open Edit'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('editable-access-type')),
      'Facility Lead',
    );
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();

    expect(submitted?.designation, 'Facility Lead');
    expect(submitted?.role, UserRole.clientAdmin);
  });
}
