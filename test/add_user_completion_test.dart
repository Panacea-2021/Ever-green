import 'dart:async';

import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/errors/failures.dart';
import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/core/router/routes.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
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

class _StubUsersRepository implements UsersRepository {
  _StubUsersRepository(this._onCreate);

  final Future<Either<Failure, String>> Function() _onCreate;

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
  }) =>
      _onCreate();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _fillAndSubmitTechnician(
  WidgetTester tester, {
  required String email,
}) async {
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Full name'),
    'Ravi Kumar',
  );
  await tester.enterText(
    find.widgetWithText(TextFormField, '10-digit number'),
    '9876543210',
  );
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Enter email address'),
    email,
  );

  final accessField = find.widgetWithText(TextFormField, 'Select access type');
  await tester.ensureVisible(accessField);
  await tester.tap(accessField);
  await tester.pumpAndSettle();

  await tester.tap(find.text(UserRole.technician.label).last);
  await tester.pumpAndSettle();

  final createBtn = find.text('Create');
  await tester.ensureVisible(createBtn);
  await tester.tap(createBtn);
  await tester.pump();
}

void main() {
  for (final actorRole in const [UserRole.superAdmin, UserRole.manager]) {
    testWidgets(
        '$actorRole AddUserScreen resolves slow createUser via fast poll and shows success message in UsersListScreen',
        (tester) async {
      final completer = Completer<Either<Failure, String>>();
      final users = <User>[];
      const newEmail = 'newtech@example.com';

      final actor = User(
        id: '1',
        email: '${actorRole.name}@example.com',
        name: 'Actor',
        role: actorRole,
      );

      final router = GoRouter(
        initialLocation: Routes.usersList,
        routes: [
          GoRoute(
            path: Routes.usersList,
            builder: (_, __) => const UsersListScreen(initialTab: 0),
          ),
          GoRoute(
            path: Routes.addUser,
            builder: (_, __) => const AddUserScreen(),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(actorRole),
            currentUserProvider.overrideWithValue(actor),
            companiesProvider.overrideWith((ref) async => const <Company>[]),
            usersListProvider.overrideWith((ref) async => List.of(users)),
            usersRepositoryProvider.overrideWithValue(
              _StubUsersRepository(() {
                // Backend inserted user quickly, while HTTP response is still hanging.
                users.add(
                  const User(
                    id: '99',
                    email: newEmail,
                    name: 'Ravi Kumar',
                    phone: '9876543210',
                    role: UserRole.technician,
                  ),
                );
                return completer.future;
              }),
            ),
          ],
          child: MaterialApp.router(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();

      await _fillAndSubmitTechnician(tester, email: newEmail);

      // Advance past the 1.5s initial poll timer while HTTP createUser is still pending.
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pumpAndSettle();

      expect(find.text('User created successfully.'), findsOneWidget);
      expect(find.text('Ravi Kumar'), findsWidgets);

      if (!completer.isCompleted) {
        completer.complete(const Right('User created'));
      }
      await tester.pumpAndSettle();
    });

    testWidgets(
        '$actorRole AddUserScreen recovers on TimeoutFailure when user exists in list and shows success message',
        (tester) async {
      final users = <User>[];
      const newEmail = 'timeouttech@example.com';

      final actor = User(
        id: '1',
        email: '${actorRole.name}@example.com',
        name: 'Actor',
        role: actorRole,
      );

      final router = GoRouter(
        initialLocation: Routes.usersList,
        routes: [
          GoRoute(
            path: Routes.usersList,
            builder: (_, __) => const UsersListScreen(initialTab: 0),
          ),
          GoRoute(
            path: Routes.addUser,
            builder: (_, __) => const AddUserScreen(),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(actorRole),
            currentUserProvider.overrideWithValue(actor),
            companiesProvider.overrideWith((ref) async => const <Company>[]),
            usersListProvider.overrideWith((ref) async => List.of(users)),
            usersRepositoryProvider.overrideWithValue(
              _StubUsersRepository(() async {
                users.add(
                  const User(
                    id: '100',
                    email: newEmail,
                    name: 'Ravi Kumar',
                    phone: '9876543210',
                    role: UserRole.technician,
                  ),
                );
                return const Left(TimeoutFailure());
              }),
            ),
          ],
          child: MaterialApp.router(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();

      await _fillAndSubmitTechnician(tester, email: newEmail);
      await tester.pumpAndSettle();

      expect(find.text('User created successfully.'), findsOneWidget);
      expect(find.text('Ravi Kumar'), findsWidgets);
    });
  }

  testWidgets(
      'AddUserScreen cancels poll timer on fast success and does not mask duplicate email errors',
      (tester) async {
    const existingEmail = 'existing@example.com';
    const existingUser = User(
      id: '7',
      email: existingEmail,
      name: 'Existing User',
      role: UserRole.technician,
    );
    const admin = User(
      id: '1',
      email: 'admin@example.com',
      name: 'Super Admin',
      role: UserRole.superAdmin,
    );

    final router = GoRouter(
      initialLocation: Routes.usersList,
      routes: [
        GoRoute(
          path: Routes.usersList,
          builder: (_, __) => const UsersListScreen(initialTab: 0),
        ),
        GoRoute(
          path: Routes.addUser,
          builder: (_, __) => const AddUserScreen(),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
          currentUserProvider.overrideWithValue(admin),
          companiesProvider.overrideWith((ref) async => const <Company>[]),
          usersListProvider.overrideWith((ref) async => const [existingUser]),
          usersRepositoryProvider.overrideWithValue(
            _StubUsersRepository(
              () async => Left(
                ServerFailure(
                  message: 'Email already exists',
                  statusCode: 400,
                ),
              ),
            ),
          ),
        ],
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    await _fillAndSubmitTechnician(tester, email: existingEmail);
    await tester.pumpAndSettle();

    expect(find.text('Email already exists'), findsOneWidget);
    expect(find.text('User created successfully.'), findsNothing);
  });
}
