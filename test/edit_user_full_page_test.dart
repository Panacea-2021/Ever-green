import 'package:dio/dio.dart';
import 'package:evergreen/core/data/evergreen_repository.dart' as repo;
import 'package:evergreen/core/errors/failures.dart';
import 'package:evergreen/core/models/backend_models.dart' as backend;
import 'package:evergreen/core/network/api_client.dart';
import 'package:evergreen/core/router/routes.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/branches/data/branch_provider.dart';
import 'package:evergreen/features/branches/domain/branch.dart';
import 'package:evergreen/features/users/data/user_provider.dart';
import 'package:evergreen/features/users/data/users_repository.dart';
import 'package:evergreen/features/users/presentation/screens/add_user_screen.dart';
import 'package:evergreen/features/users/presentation/screens/users_list_screen.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';

class _FakeApi implements ApiClient {
  String? lastPutPath;
  Map<String, dynamic>? lastPutData;

  @override
  Future<Either<Failure, T>> put<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    T Function(dynamic data)? parser,
  }) async {
    lastPutPath = path;
    lastPutData = Map<String, dynamic>.from(data as Map);
    return right({'success': 200, 'message': 'User updated'} as T);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _EditingUsersRepository implements UsersRepository {
  _EditingUsersRepository(this.users);

  final List<User> users;
  int? lastId;
  Map<String, dynamic>? lastPayload;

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
    lastId = id;
    lastPayload = {
      if (name != null) 'name': name,
      if (phone != null) 'phone': phone,
      if (email != null) 'email': email,
      if (role != null) 'role': role.name,
      if (companyIds != null) 'companyIds': companyIds,
      if (location != null) 'location': location,
      if (branchName != null) 'branchName': branchName,
      if (address != null) 'address': address,
      if (avatarUrl != null) 'avatarUrl': avatarUrl,
      if (designation != null) 'designation': designation,
      if (password != null) 'password': password,
    };
    final index = users.indexWhere((u) => u.backendId == id);
    if (index >= 0) {
      final old = users[index];
      users[index] = old.copyWith(
        name: name ?? old.name,
        phone: phone ?? old.phone,
        email: email ?? old.email,
        role: role ?? old.role,
        branchName: branchName ?? old.branchName,
        address: address ?? old.address,
        location: location ?? old.location,
        designation: designation ?? old.designation,
        profilePictureUrl: avatarUrl ?? old.profilePictureUrl,
      );
    }
    return const Right('User updated successfully!');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _editableUser = User(
  id: '25',
  name: 'Ramesh Kumar',
  phone: '9876543210',
  email: 'ramesh@polar.com',
  role: UserRole.technician,
  designation: 'Service Engineer',
  branchName: 'Hyderabad',
  address: 'Plot 12, Banjara Hills',
  location: 'Hyderabad',
  companies: [UserCompany(id: 10, name: 'Polar Foods', branchName: 'Hyd')],
  isActive: true,
  profilePictureUrl: 'uploads/avatar/ramesh.png',
);

void main() {
  for (final isWeb in [false, true]) {
    final surface = isWeb ? 'web' : 'mobile';

    testWidgets(
        'Update User ($surface) is a full page with prefilled data, keeps blank password and returns updated list',
        (tester) async {
      tester.view.physicalSize =
          isWeb ? const Size(1280, 1000) : const Size(430, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final users = <User>[_editableUser];
      final usersRepo = _EditingUsersRepository(users);
      final router = GoRouter(
        initialLocation: Routes.usersList,
        routes: [
          GoRoute(
            path: Routes.usersList,
            builder: (_, __) => UsersListScreen(
              initialTab: 0,
              isWebOverride: isWeb,
            ),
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
            usersRepositoryProvider.overrideWithValue(usersRepo),
            currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
            currentUserProvider.overrideWithValue(
              const User(
                id: '1',
                name: 'Super Admin',
                email: 'admin@evergreen.com',
                role: UserRole.superAdmin,
              ),
            ),
            repo.companiesProvider.overrideWith((ref) async => const [
                  backend.Company(
                    id: 10,
                    name: 'Polar Foods',
                    branchName: 'Hyd',
                    serviceType: backend.CompanyServiceType.amc,
                  ),
                ]),
            branchesProvider.overrideWith(
              (ref) async => const [Branch(id: 1, name: 'Hyderabad')],
            ),
            usersListProvider.overrideWith((ref) async => users),
          ],
          child: MaterialApp.router(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ramesh Kumar'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit user').last);
      await tester.pumpAndSettle();

      // Full-page Update User form, not the old dialog.
      expect(find.byType(AlertDialog), findsNothing);
      if (!isWeb) expect(find.text('Update User'), findsOneWidget);
      expect(find.text('Update'), findsOneWidget);
      expect(find.text('Create'), findsNothing);

      final nameField = find.byKey(const ValueKey('edit-user-name-field'));
      final emailField = find.byWidgetPredicate(
        (w) => w is TextFormField && w.controller?.text == 'ramesh@polar.com',
      );
      expect(nameField, findsOneWidget);
      expect(tester.widget<TextFormField>(nameField).controller!.text,
          'Ramesh Kumar');
      expect(emailField, findsOneWidget);
      expect(find.text('9876543210'), findsWidgets);
      // Existing avatar is shown as changeable rather than "Add".
      expect(find.text('Change photo'), findsOneWidget);

      await tester.enterText(nameField, 'Ramesh Updated');
      await tester.enterText(emailField, 'ramesh.updated@polar.com');
      await tester.pump();

      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();

      expect(usersRepo.lastId, 25);
      expect(usersRepo.lastPayload?['name'], 'Ramesh Updated');
      expect(usersRepo.lastPayload?['email'], 'ramesh.updated@polar.com');
      expect(usersRepo.lastPayload?['phone'], '9876543210');
      // Blank password field keeps the stored password (not sent).
      expect(usersRepo.lastPayload?.containsKey('password'), isFalse);
      // Unchanged branch/address/location are not resent.
      expect(usersRepo.lastPayload?.containsKey('branchName'), isFalse);
      expect(usersRepo.lastPayload?.containsKey('address'), isFalse);

      // Back on the Users List with the updated details shown immediately.
      expect(find.text('Ramesh Updated'), findsOneWidget);
      expect(find.text('Update User'), findsNothing);
      expect(users.first.name, 'Ramesh Updated');
    });
  }

  testWidgets('Update User reloads the selected user by id on page refresh',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final users = <User>[_editableUser];
    final usersRepo = _EditingUsersRepository(users);
    final router = GoRouter(
      initialLocation: '${Routes.editUser}/25',
      routes: [
        GoRoute(
          path: Routes.usersList,
          builder: (_, __) => const UsersListScreen(initialTab: 0),
        ),
        GoRoute(
          path: Routes.editUserPath,
          builder: (context, state) {
            final extra = state.extra;
            return AddUserScreen(
              editingUserId: state.pathParameters['id'],
              initialUser: extra is User ? extra : null,
            );
          },
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          usersRepositoryProvider.overrideWithValue(usersRepo),
          currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
          currentUserProvider.overrideWithValue(
            const User(
              id: '1',
              name: 'Super Admin',
              email: 'admin@evergreen.com',
              role: UserRole.superAdmin,
            ),
          ),
          repo.companiesProvider.overrideWith((ref) async => const [
                backend.Company(
                  id: 10,
                  name: 'Polar Foods',
                  branchName: 'Hyd',
                  serviceType: backend.CompanyServiceType.amc,
                ),
              ]),
          branchesProvider.overrideWith(
            (ref) async => const [Branch(id: 1, name: 'Hyderabad')],
          ),
          usersListProvider.overrideWith((ref) async => users),
        ],
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Update User'), findsOneWidget);
    final nameField = find.byKey(const ValueKey('edit-user-name-field'));
    expect(tester.widget<TextFormField>(nameField).controller!.text,
        'Ramesh Kumar');
    expect(find.text('ramesh@polar.com'), findsOneWidget);

    // Entering a new password sends it while blank did not.
    final passwordHint = find.byWidgetPredicate(
      (w) =>
          w is InputDecorator &&
          w.decoration.hintText == 'Leave blank to keep the current password',
    );
    final passwordField = find.ancestor(
      of: passwordHint,
      matching: find.byType(TextFormField),
    );
    expect(passwordField, findsOneWidget);
    await tester.enterText(passwordField, 'NewPass123');
    await tester.enterText(nameField, 'Ramesh Password');
    await tester.pump();
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();

    expect(usersRepo.lastPayload?['password'], 'NewPass123');
    expect(usersRepo.lastPayload?['name'], 'Ramesh Password');
  });

  testWidgets('Update User back arrow returns without saving', (tester) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final users = <User>[_editableUser];
    final usersRepo = _EditingUsersRepository(users);
    final router = GoRouter(
      initialLocation: Routes.usersList,
      routes: [
        GoRoute(
          path: Routes.usersList,
          builder: (_, __) => const UsersListScreen(initialTab: 0),
        ),
        GoRoute(
          path: Routes.editUserPath,
          builder: (context, state) {
            final extra = state.extra;
            return AddUserScreen(
              editingUserId: state.pathParameters['id'],
              initialUser: extra is User ? extra : null,
            );
          },
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          usersRepositoryProvider.overrideWithValue(usersRepo),
          currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
          currentUserProvider.overrideWithValue(
            const User(
              id: '1',
              name: 'Super Admin',
              email: 'admin@evergreen.com',
              role: UserRole.superAdmin,
            ),
          ),
          repo.companiesProvider.overrideWith((ref) async => const []),
          branchesProvider.overrideWith((ref) async => const []),
          usersListProvider.overrideWith((ref) async => users),
        ],
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit user').last);
    await tester.pumpAndSettle();
    expect(find.text('Update User'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    expect(usersRepo.lastId, isNull);
    expect(find.text('Ramesh Kumar'), findsOneWidget);
    expect(find.text('Update User'), findsNothing);
  });

  testWidgets('updateUser repository sends branch/address only when provided',
      (tester) async {
    final api = _FakeApi();
    final repository = UsersRepository(api);

    final result = await repository.updateUser(
      25,
      name: 'Ramesh Updated',
      branchName: 'Bangalore',
      address: 'Whitefield',
    );

    expect(result.isRight(), isTrue);
    expect(api.lastPutPath, 'user/updateUser/25');
    expect(api.lastPutData?['branch_name'], 'Bangalore');
    expect(api.lastPutData?['address'], 'Whitefield');

    final unchanged = await repository.updateUser(25, name: 'Ramesh Updated');
    expect(unchanged.isRight(), isTrue);
    expect(api.lastPutData?.containsKey('branch_name'), isFalse);
    expect(api.lastPutData?.containsKey('address'), isFalse);
  });
}
