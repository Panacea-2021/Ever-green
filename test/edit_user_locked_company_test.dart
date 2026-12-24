import 'package:evergreen/core/models/backend_models.dart' as backend;
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/users/presentation/widgets/edit_user_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const companyA = backend.Company(
    id: 101,
    name: 'Acme Cold Storage',
    branchName: 'Hyderabad',
    serviceType: backend.CompanyServiceType.amc,
  );

  for (final role in [
    UserRole.superAdmin,
    UserRole.manager,
    UserRole.technician,
    UserRole.seniorTechnician,
    UserRole.coldRoomTechnician,
  ]) {
    testWidgets(
        'EditUserDialog locks Company field for ${role.label}',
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
                    builder: (_) => EditUserDialog(
                      userName: 'Test User',
                      initialPhone: '9876543210',
                      initialEmail: 'user@evergreen.com',
                      initialRole: role,
                      roleChoices: const [
                        UserRole.manager,
                        UserRole.seniorTechnician,
                        UserRole.technician,
                        UserRole.coldRoomTechnician,
                        UserRole.clientAdmin,
                        UserRole.client,
                      ],
                      companies: const [companyA],
                      initialCompanyIds: const {},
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

      expect(find.text('Assign to company / AMC'), findsNothing);
      expect(find.text('Company'), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline), findsWidgets);

      final lockedField = tester.widget<TextFormField>(
        find.byKey(ValueKey('locked-company-${role.name}')),
      );
      expect(lockedField.enabled, isFalse);
      expect(find.text('EverGreen'), findsOneWidget);

      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();

      expect(submitted, isNotNull);
      expect(submitted!.companyIds, isEmpty);
    });
  }

  testWidgets(
      'EditUserDialog keeps Assign to company / AMC editable for POC and Company Manager',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: EditUserDialog(
            userName: 'Client User',
            initialPhone: '9876543210',
            initialEmail: 'poc@acme.com',
            initialRole: UserRole.client,
            roleChoices: [UserRole.client, UserRole.clientAdmin],
            companies: [companyA],
            initialCompanyIds: {101},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Assign to company / AMC'), findsOneWidget);
    expect(find.text('Acme Cold Storage - Hyderabad'), findsOneWidget);
  });
}
