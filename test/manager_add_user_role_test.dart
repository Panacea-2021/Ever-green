import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/users/data/user_provider.dart';
import 'package:evergreen/features/users/presentation/screens/add_user_screen.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('creatableUserRolesFor blocks EG Manager from creating EG Manager or Super Admin', () {
    final managerRoles = creatableUserRolesFor(UserRole.manager);
    expect(managerRoles, isNot(contains(UserRole.manager)));
    expect(managerRoles, isNot(contains(UserRole.superAdmin)));
    expect(
      managerRoles,
      containsAll([
        UserRole.clientAdmin,
        UserRole.client,
        UserRole.seniorTechnician,
        UserRole.technician,
        UserRole.coldRoomTechnician,
      ]),
    );

    final superAdminRoles = creatableUserRolesFor(UserRole.superAdmin);
    expect(superAdminRoles, contains(UserRole.manager));
    expect(superAdminRoles, isNot(contains(UserRole.superAdmin)));
    expect(
      creatableUserRolesFor(UserRole.superAdmin, allowSuperAdmin: true),
      contains(UserRole.superAdmin),
    );

    expect(creatableUserRolesFor(UserRole.clientAdmin), [UserRole.client]);
  });

  testWidgets('AddUserScreen hides EG Manager option when signed in as EG Manager',
      (tester) async {
    const egManager = User(
      id: '2',
      email: 'manager@example.com',
      name: 'EG Manager',
      role: UserRole.manager,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.manager),
          currentUserProvider.overrideWithValue(egManager),
          companiesProvider.overrideWith((ref) async => const <Company>[]),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AddUserScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final accessField = find.widgetWithText(TextFormField, 'Select access type');
    await tester.ensureVisible(accessField);
    await tester.tap(accessField);
    await tester.pumpAndSettle();

    expect(find.text(UserRole.manager.label), findsNothing);
    expect(find.text(UserRole.superAdmin.label), findsNothing);
    expect(find.text(UserRole.clientAdmin.label), findsOneWidget);
    expect(find.text(UserRole.client.label), findsOneWidget);
    expect(find.text(UserRole.technician.label), findsOneWidget);
  });

  testWidgets('AddUserScreen shows EG Manager option when signed in as Super Admin',
      (tester) async {
    const superAdmin = User(
      id: '1',
      email: 'admin@example.com',
      name: 'Super Admin',
      role: UserRole.superAdmin,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
          currentUserProvider.overrideWithValue(superAdmin),
          companiesProvider.overrideWith((ref) async => const <Company>[]),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AddUserScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final accessField = find.widgetWithText(TextFormField, 'Select access type');
    await tester.ensureVisible(accessField);
    await tester.tap(accessField);
    await tester.pumpAndSettle();

    expect(find.text(UserRole.manager.label), findsOneWidget);
    expect(find.text(UserRole.superAdmin.label), findsNothing);
  });
}
