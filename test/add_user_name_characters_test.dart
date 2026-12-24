import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/core/utils/validators.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/users/data/user_provider.dart';
import 'package:evergreen/features/users/presentation/screens/add_user_screen.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Validators.personName', () {
    test('accepts letters and common name punctuation, rejects digits', () {
      expect(Validators.personName('Ravi Kumar'), isNull);
      expect(Validators.personName('A. K. Nair'), isNull);
      expect(Validators.personName("O'Connor"), isNull);
      expect(Validators.personName('Anne-Marie'), isNull);

      expect(Validators.personName(''), isNotNull);
      expect(Validators.personName('12345'), isNotNull);
      expect(Validators.personName('Ravi123'), isNotNull);
      expect(Validators.personName('12Ravi'), isNotNull);
      expect(Validators.personName('@John'), isNotNull);
    });
  });

  for (final actorRole in [
    UserRole.superAdmin,
    UserRole.manager,
    UserRole.clientAdmin,
  ]) {
    for (final isWeb in [true, false]) {
      testWidgets(
          'AddUserScreen strips integers from Name field for $actorRole (web=$isWeb)',
          (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserRoleProvider.overrideWithValue(actorRole),
              currentUserProvider.overrideWithValue(
                User(
                  id: '1',
                  name: 'Actor',
                  email: 'actor@test.com',
                  role: actorRole,
                  companies: const [
                    UserCompany(id: 10, name: 'Acme', branchName: 'Hyd'),
                  ],
                ),
              ),
              companiesProvider.overrideWith((ref) async => const <Company>[]),
              usersListProvider.overrideWith((ref) async => const <User>[]),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: AddUserScreen(isWebOverride: isWeb),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final hint = isWeb ? 'Name' : 'Full name';
        final nameFinder = find.widgetWithText(TextFormField, hint);
        expect(nameFinder, findsOneWidget);

        await tester.enterText(nameFinder, 'Ravi123 Kumar456');
        await tester.pump();

        final field = tester.widget<TextFormField>(nameFinder);
        expect(field.controller!.text, 'Ravi Kumar');

        // Digits-only input leaves field empty and fails validation on save.
        await tester.enterText(nameFinder, '98765');
        await tester.pump();
        expect(field.controller!.text, '');

        await tester.tap(find.text('Create'));
        await tester.pumpAndSettle();
        expect(find.text('Please enter name'), findsOneWidget);
      });
    }
  }
}
