import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart' as backend;
import 'package:evergreen/core/utils/validators.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/landing/data/guest_repair_bookings_repository.dart';
import 'package:evergreen/features/landing/presentation/widgets/book_repair_dialog.dart';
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
  group('Validators.email & Validators.optionalEmail', () {
    test('accepts valid emails and rejects malformed ones', () {
      expect(Validators.email('user@example.com'), isNull);
      expect(Validators.email('  user.name+1@sub.example.co.in  '), isNull);

      expect(Validators.email(''), isNotNull);
      expect(Validators.email('   '), isNotNull);
      expect(Validators.email('not-an-email'), isNotNull);
      expect(Validators.email('user@'), isNotNull);
      expect(Validators.email('@example.com'), isNotNull);
      expect(Validators.email('user@domain..com'), isNotNull);
      expect(Validators.email('user@.com'), isNotNull);
      expect(Validators.email('.user@example.com'), isNotNull);
      expect(Validators.email('user.@example.com'), isNotNull);
      expect(Validators.email('user@example'), isNotNull);

      expect(Validators.optionalEmail(''), isNull);
      expect(Validators.optionalEmail('   '), isNull);
      expect(Validators.optionalEmail('bad-email'), isNotNull);
      expect(Validators.optionalEmail('ok@example.com'), isNull);
    });
  });

  group('EditUserDialog email validation', () {
    testWidgets('blocks empty or invalid email and submits valid email',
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
                      initialPhone: '9876543210',
                      initialEmail: 'invalid-email',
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
      expect(find.text('Please enter a valid email address'), findsOneWidget);
      expect(submitted, isNull);

      final emailField = find.byWidgetPredicate(
        (w) =>
            w is TextField && w.keyboardType == TextInputType.emailAddress,
      );
      await tester.enterText(emailField, '');
      await tester.pump();
      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();
      expect(find.text('Email is required'), findsOneWidget);
      expect(submitted, isNull);

      await tester.enterText(emailField, 'valid.user@evergreen.com');
      await tester.pump();
      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();

      expect(submitted, isNotNull);
      expect(submitted!.email, 'valid.user@evergreen.com');
    });
  });

  group('EditProfileScreen email validation', () {
    testWidgets('rejects invalid email on Save Changes', (tester) async {
      tester.view.physicalSize = const Size(1280, 1200);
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

      final emailField = find.byWidgetPredicate(
        (w) => w is TextField && w.keyboardType == TextInputType.emailAddress,
      );
      await tester.ensureVisible(emailField);
      await tester.enterText(emailField, 'bad-email');
      await tester.pump();

      final saveBtn = find.text('Save Changes');
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(find.text('Please enter a valid email address'), findsOneWidget);
    });
  });

  group('AddUserScreen email validation', () {
    testWidgets('rejects invalid email on web AddUserScreen', (tester) async {
      tester.view.physicalSize = const Size(1280, 1100);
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
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: AddUserScreen(isWebOverride: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final emailField = find.byWidgetPredicate(
        (w) => w is TextField && w.keyboardType == TextInputType.emailAddress,
      );
      await tester.ensureVisible(emailField);
      await tester.enterText(emailField, 'invalid@bad');
      await tester.pump();

      final createBtn = find.text('Create');
      await tester.ensureVisible(createBtn);
      await tester.tap(createBtn);
      await tester.pumpAndSettle();

      expect(find.text('Please enter a valid email address'), findsOneWidget);
    });
  });

  group('BookRepairDialog optional email validation', () {
    testWidgets('rejects malformed non-empty email on Book Repair',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            guestRepairBookingsRepositoryProvider
                .overrideWithValue(_StubGuestRepairBookingsRepository()),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showBookRepairDialog(context),
                  child: const Text('Book'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Book'));
      await tester.pumpAndSettle();

      final emailField = find.byWidgetPredicate(
        (w) => w is TextField && w.keyboardType == TextInputType.emailAddress,
      );
      await tester.ensureVisible(emailField);
      await tester.enterText(emailField, 'not-valid');
      await tester.pump();

      final submitBtn = find.text('Submit Request');
      await tester.ensureVisible(submitBtn);
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      expect(find.text('Please enter a valid email address'), findsOneWidget);
    });
  });
}

class _StubGuestRepairBookingsRepository
    implements GuestRepairBookingsRepository {
  @override
  Future<List<GuestRepairEquipment>> getEquipment() async =>
      const [GuestRepairEquipment(id: 1, name: 'Freezer')];

  @override
  Future<List<String>> getServices() async => const ['Repair'];

  @override
  Future<GuestRepairBookingResponse> submitBooking({
    required String name,
    required String phone,
    required String email,
    int? equipmentId,
    String? equipmentName,
    required String service,
    required String idempotencyKey,
  }) {
    throw UnimplementedError();
  }
}
