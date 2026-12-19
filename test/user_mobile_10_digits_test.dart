import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart' as backend;
import 'package:evergreen/core/utils/validators.dart';
import 'package:evergreen/features/amcs/presentation/screens/create_amc_screen.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/profile/presentation/screens/edit_profile_screen.dart';
import 'package:evergreen/features/users/data/user_provider.dart';
import 'package:evergreen/features/users/presentation/screens/add_user_screen.dart';
import 'package:evergreen/features/users/presentation/widgets/edit_user_dialog.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Validators.phone', () {
    test('accepts exactly 10 integers and rejects 9 or 11 integers', () {
      expect(Validators.phone('9876543210'), isNull);

      expect(Validators.phone(''), isNotNull);
      expect(Validators.phone('987654321'), isNotNull);
      expect(Validators.phone('98765432101'), isNotNull);
      expect(Validators.phone('+919876543210'), isNotNull);
      expect(Validators.phone('98765abc10'), isNotNull);
    });
  });

  group('EditUserDialog 10-digit mobile enforcement', () {
    testWidgets('limits input to 10 integers and rejects 11-digit prefill',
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
                      initialPhone: '98765432101',
                      initialEmail: 'user@evergreen.com',
                      initialRole: UserRole.technician,
                      roleChoices: [UserRole.technician],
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

      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();
      expect(find.text('Mobile number must be 10 digits'), findsOneWidget);
      expect(submitted, isNull);

      final phoneField = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            w.decoration?.hintText == 'Enter 10-digit mobile number',
      );
      for (final dummy in ['1000000000', '9000000000', '9999999999']) {
        await tester.enterText(phoneField, dummy);
        await tester.pump();
        expect(find.text('Please enter a valid Mobile Number'), findsOneWidget);
        await tester.tap(find.text('Update'));
        await tester.pumpAndSettle();
        expect(submitted, isNull);
      }

      await tester.enterText(phoneField, '');
      await tester.pump();
      await tester.enterText(phoneField, '91234567890');
      await tester.pump();

      final controller = tester.widget<TextField>(phoneField).controller!;
      expect(controller.text, '9123456789');
      expect(find.text('Please enter a valid Mobile Number'), findsNothing);

      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();

      expect(submitted, isNotNull);
      expect(submitted!.phone, '9123456789');
    });
  });

  group('AddUserScreen 10-digit mobile enforcement', () {
    for (final isWeb in [true, false]) {
      testWidgets('drops 11th integer on AddUserScreen (web=$isWeb)',
          (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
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
              companiesProvider
                  .overrideWith((ref) async => const <backend.Company>[]),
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

        final mobileField = find.byWidgetPredicate(
          (w) =>
              w is TextField && w.keyboardType == TextInputType.phone,
        );
        await tester.enterText(mobileField.first, '98765432101');
        await tester.pump();

        final text = tester.widget<TextField>(mobileField.first).controller!.text;
        expect(text, '9876543210');

        for (final dummy in ['1000000000', '9000000000', '9999999999']) {
          await tester.enterText(mobileField.first, dummy);
          await tester.pump();
          expect(
            find.text('Please enter a valid Mobile Number'),
            findsOneWidget,
          );
        }

        await tester.enterText(mobileField.first, '9876543210');
        await tester.pump();
        expect(find.text('Please enter a valid Mobile Number'), findsNothing);
      });
    }
  });

  group('EditProfileScreen 10-digit mobile enforcement', () {
    testWidgets('limits Phone Number input to 10 integers', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(
              const User(
                id: '1',
                name: 'Admin',
                email: 'admin@test.com',
                phone: '9876543210',
                role: UserRole.superAdmin,
              ),
            ),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: EditProfileScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final phoneField = find.byWidgetPredicate(
        (w) => w is TextField && w.keyboardType == TextInputType.phone,
      );
      await tester.ensureVisible(phoneField);
      // Rejects replacing 10-digit value with an 11-digit string
      await tester.enterText(phoneField, '98765432101');
      await tester.pump();
      expect(
        tester.widget<TextField>(phoneField).controller!.text,
        '9876543210',
      );

      // Clearing and entering 11 digits truncates to 10 integers
      await tester.enterText(phoneField, '');
      await tester.pump();
      await tester.enterText(phoneField, '99887766554');
      await tester.pump();
      expect(
        tester.widget<TextField>(phoneField).controller!.text,
        '9988776655',
      );
    });

    testWidgets('hides duplicate inner back arrow button on web',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(
              const User(
                id: '1',
                name: 'Admin',
                email: 'admin@test.com',
                phone: '9876543210',
                role: UserRole.superAdmin,
              ),
            ),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: EditProfileScreen(isWebOverride: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.arrow_back_ios_new), findsNothing);
    });
  });

  group('CreateAmcScreen Company Manager 10-digit mobile enforcement', () {
    for (final isWeb in [true, false]) {
      testWidgets(
          'drops 11th integer on Company Manager Mobile Number (web=$isWeb)',
          (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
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
              companiesProvider
                  .overrideWith((ref) async => const <backend.Company>[]),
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
              w.keyboardType == TextInputType.phone &&
              w.decoration?.hintText == 'Enter 10-digit mobile number',
        );
        await tester.ensureVisible(mobileField);
        await tester.enterText(mobileField, '91234567890');
        await tester.pump();

        final text = tester.widget<TextField>(mobileField).controller!.text;
        expect(text, '9123456789');
      });
    }
  });
}
