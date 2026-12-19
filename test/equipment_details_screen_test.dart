import 'package:evergreen/core/config/environment_config.dart';
import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/features/amcs/data/equipment_provider.dart';
import 'package:evergreen/features/amcs/presentation/screens/equipment_details_screen.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(() => EnvironmentConfig.initialize(Environment.dev));

  testWidgets(
      'EquipmentDetailsScreen shows matching Add Equipment fields clearly without duplicates',
      (tester) async {
    tester.view.physicalSize = const Size(500, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final equipment = Equipment.fromJson({
      'id': 15,
      'name': 'Main Chiller',
      'make': 'Carrier',
      'model': '30XA',
      'serial_number': '',
      'eg_serial_number': 'EG-150',
      'location': 'Block B',
      'floor': '2nd Floor',
      'manufacturer_date': '2023-05-01T00:00:00Z',
      'tm_frequency': 'monthly',
      'description': 'Primary cooling plant',
      'company': {'id': 3, 'name': 'Evergreen Cold', 'branch_name': 'BLR'},
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
          companiesProvider.overrideWith((ref) async => const []),
          equipmentInfoProvider('15').overrideWith(
            (ref) async => EquipmentInfo(equipment: equipment),
          ),
        ],
        child: const MaterialApp(
          home: EquipmentDetailsScreen(equipmentId: '15'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Block B • 2nd Floor'), findsOneWidget);
    expect(
      find.textContaining(
        'Company  :  Evergreen Cold - BLR',
        findRichText: true,
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('Equipment Name  :  Main Chiller', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining('Make  :  Carrier', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining('Model Number  :  30XA', findRichText: true),
      findsOneWidget,
    );
    // Empty serial_number shows '-' instead of duplicating eg_serial_number.
    expect(
      find.textContaining('Serial Number  :  -', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining('Location  :  Block B', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining('Floor  :  2nd Floor', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining('Manufacturer Year  :  2023', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining('PM Frequency  :  Monthly', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining('EG Serial Number  :  EG-150', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'Description  :  Primary cooling plant',
        findRichText: true,
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('Maintainance', findRichText: true),
      findsNothing,
    );
    expect(find.textContaining('S.No', findRichText: true), findsNothing);
  });

  testWidgets('mobile back button renders and pops navigation stack',
      (tester) async {
    tester.view.physicalSize = const Size(500, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const EquipmentDetailsScreen(
                          equipmentId: 'eq-mobile-back',
                          equipmentName: 'Chiller 1',
                          location: 'Roof',
                          make: 'Carrier',
                          model: '30XA',
                          serialNumber: 'SN-100',
                          companyId: 'comp-1',
                          companyName: 'Acme Corp',
                        ),
                      ),
                    );
                  },
                  child: const Text('Open Equipment'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Equipment'));
    await tester.pumpAndSettle();

    final backButtonFinder =
        find.byKey(const Key('equipmentDetailsMobileBackButton'));
    expect(backButtonFinder, findsOneWidget);
    expect(find.byIcon(Icons.arrow_back_ios_new_rounded), findsOneWidget);

    await tester.tap(backButtonFinder);
    await tester.pumpAndSettle();

    expect(find.text('Open Equipment'), findsOneWidget);
    expect(backButtonFinder, findsNothing);
  });
}
