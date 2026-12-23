import 'package:dio/dio.dart';
import 'package:evergreen/core/config/environment_config.dart';
import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/errors/failures.dart';
import 'package:evergreen/core/models/backend_models.dart' as backend;
import 'package:evergreen/core/network/api_client.dart';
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

class _FakeUsersApi implements ApiClient {
  String? lastPutPath;
  Map<String, dynamic>? lastPutData;
  String currentName = 'Old Name';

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
    if (lastPutData?['name'] is String) {
      currentName = lastPutData!['name'] as String;
    }
    return right({'success': 200, 'message': 'User updated'} as T);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() => EnvironmentConfig.initialize(Environment.dev));

  testWidgets(
      'EditUserDialog pre-fills Name, validates letters only, and submits updated name',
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
                    userName: 'Raju Kumar',
                    initialPhone: '9876543210',
                    initialEmail: 'raju@evergreen.com',
                    initialRole: UserRole.technician,
                    roleChoices: [
                      UserRole.technician,
                      UserRole.seniorTechnician
                    ],
                    companies: <backend.Company>[],
                    initialCompanyIds: <int>{},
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

    final nameField = find.byKey(const ValueKey('edit-user-name-field'));
    expect(nameField, findsOneWidget);
    expect(tester.widget<TextField>(nameField).controller!.text, 'Raju Kumar');

    // Digits are stripped by formatter; empty fails validation.
    await tester.enterText(nameField, '123');
    await tester.pump();
    expect(tester.widget<TextField>(nameField).controller!.text, '');

    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    expect(find.text('Please enter name'), findsOneWidget);
    expect(submitted, isNull);

    await tester.enterText(nameField, 'Priyansh Reddy');
    await tester.pump();
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();

    expect(submitted, isNotNull);
    expect(submitted!.name, 'Priyansh Reddy');
    expect(submitted!.phone, '9876543210');
    expect(submitted!.email, 'raju@evergreen.com');
  });

  testWidgets('UsersListScreen edit persists updated Name via updateUser',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final fakeApi = _FakeUsersApi();
    final repo = UsersRepository(fakeApi);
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
          usersRepositoryProvider.overrideWithValue(repo),
          currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
          currentUserProvider.overrideWithValue(
            const User(
              id: '1',
              name: 'Super Admin',
              email: 'admin@evergreen.com',
              role: UserRole.superAdmin,
            ),
          ),
          companiesProvider.overrideWith((ref) async => const []),
          usersListProvider.overrideWith(
            (ref) async => [
              User(
                id: '15',
                name: fakeApi.currentName,
                phone: '9876543210',
                email: 'user@evergreen.com',
                role: UserRole.technician,
                isActive: true,
              ),
            ],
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

    expect(find.text('Old Name'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit user').last);
    await tester.pumpAndSettle();

    // Edit opens as a full page (Update User), never the old dialog.
    expect(find.byType(EditUserDialog), findsNothing);
    expect(find.text('Update User'), findsOneWidget);
    expect(find.text('Update'), findsOneWidget);

    final nameField = find.byKey(const ValueKey('edit-user-name-field'));
    expect(
      tester.widget<TextFormField>(nameField).controller!.text,
      'Old Name',
    );
    await tester.enterText(nameField, 'Updated User Name');
    await tester.pump();
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();

    expect(fakeApi.lastPutPath, 'user/updateUser/15');
    expect(fakeApi.lastPutData?['name'], 'Updated User Name');
    expect(find.text('Updated User Name'), findsOneWidget);
    expect(find.text('Update User'), findsNothing);
  });
}
