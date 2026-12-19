import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/features/amcs/data/equipment_provider.dart';
import 'package:evergreen/features/amcs/presentation/screens/add_equipment_screen.dart';
import 'package:evergreen/features/amcs/presentation/screens/add_task_screen.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/tasks/data/task_provider.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:evergreen/features/tasks/presentation/screens/task_details_screen.dart';
import 'package:evergreen/features/users/data/user_provider.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:evergreen/web/widgets/web_header_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _CapturingEquipmentApi extends Fake implements EquipmentApi {
  int? updatedId;
  Map<String, dynamic>? updatedFields;

  @override
  Future<void> update(int equipmentId, Map<String, dynamic> fields) async {
    updatedId = equipmentId;
    updatedFields = fields;
  }
}

Future<void> _pumpAdd(
  WidgetTester tester, {
  String companyId = '3',
  List<Company> companies = const [],
  Map<String, dynamic>? editEquipment,
  EquipmentApi? equipmentApi,
}) async {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentUserRoleProvider.overrideWithValue(UserRole.manager),
        serviceTypesProvider.overrideWith((ref) async => const []),
        companiesProvider.overrideWith((ref) async => companies),
        if (equipmentApi != null)
          equipmentApiProvider.overrideWithValue(equipmentApi),
      ],
      child: MaterialApp(
        home: AddEquipmentScreen(
          companyId: companyId,
          editEquipment: editEquipment,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openYearPicker(WidgetTester tester) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump();
  await tester.drag(
    find.byType(SingleChildScrollView).first,
    const Offset(0, -600),
  );
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text('Select manufacturer year'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Select manufacturer year'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('labels and placeholders show Equipment Name, Location, and Floor',
      (tester) async {
    await _pumpAdd(tester);
    expect(find.textContaining('Equipment Name'), findsOneWidget);
    expect(find.text('Location'), findsOneWidget);
    expect(find.text('Floor'), findsOneWidget);
    expect(find.text('Enter equipment name'), findsOneWidget);
    expect(find.text('Enter location'), findsOneWidget);
    expect(find.text('Enter floor'), findsOneWidget);
    expect(find.text('Fridge'), findsNothing);
    expect(find.text('Hyderabad'), findsNothing);
  });

  testWidgets('company picker displays available companies', (tester) async {
    await _pumpAdd(
      tester,
      companyId: 'new',
      companies: const [Company(id: 1, name: 'Evergreen Foods')],
    );
    await tester.ensureVisible(find.text('Select company'));
    await tester.tap(find.text('Select company').first);
    await tester.pumpAndSettle();

    expect(find.text('Select Company'), findsOneWidget);
    expect(find.text('Evergreen Foods'), findsOneWidget);
  });

  testWidgets('manufacturer year picker scrolls back to older years',
      (tester) async {
    await _pumpAdd(tester);
    await _openYearPicker(tester);
    expect(find.byType(YearPicker), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('1995'),
      -300,
      scrollable: find.descendant(
        of: find.byType(YearPicker),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(find.text('1995'));
    await tester.pumpAndSettle();
    expect(find.byType(YearPicker), findsNothing);
    expect(find.text('1995'), findsOneWidget);
  });

  testWidgets('saving without an image asks for one', (tester) async {
    await _pumpAdd(tester);
    await tester.enterText(find.byType(TextField).first, 'Chiller');
    await _openYearPicker(tester);
    await tester.tap(find.text('${DateTime.now().year}'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Add'));
    await tester.tap(find.text('Add'));
    await tester.pump();
    expect(find.text('Please upload an equipment image'), findsOneWidget);
    expect(find.text('Choose One'), findsOneWidget);
  });

  test('Equipment.fromJson parses floor aliases', () {
    expect(
      Equipment.fromJson(const {'id': 1, 'name': 'Unit A', 'floor': '2nd'})
          .floor,
      '2nd',
    );
    expect(
      Equipment.fromJson(
        const {'id': 2, 'name': 'Unit B', 'floor_name': 'Basement 1'},
      ).floor,
      'Basement 1',
    );
    expect(
      Equipment.fromJson(
        const {'id': 3, 'name': 'Unit C', 'floorName': 'Rooftop'},
      ).floor,
      'Rooftop',
    );
  });

  testWidgets('edit equipment pre-fills Floor and submits updated floor',
      (tester) async {
    final fakeApi = _CapturingEquipmentApi();
    await _pumpAdd(
      tester,
      equipmentApi: fakeApi,
      editEquipment: const {
        'id': 42,
        'companyId': 3,
        'name': 'Walk-In Chiller',
        'location': 'Kitchen Wing',
        'floor': '1st Floor',
        'year': '2024',
      },
    );

    expect(find.text('1st Floor'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, '1st Floor'), '3rd Floor');
    await tester.pump();

    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(fakeApi.updatedId, 42);
    expect(fakeApi.updatedFields?['floor'], '3rd Floor');
  });

  testWidgets('TaskDetailsScreen displays equipment Floor directly',
      (tester) async {
    final directTask = TaskItem.fromService(
      ServiceTask.fromJson({
        'id': 91,
        'status': 'open',
        'task': {
          'id': 901,
          'ticket_no': 'EG-00901',
          'name': 'Freezer Check',
          'equipment': {
            'id': 42,
            'name': 'Walk-In Chiller',
            'location': 'Kitchen Wing',
            'floor': '2nd Floor',
            'eg_serial_number': 'EG-42',
          },
        },
      }),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.manager),
          currentUserProvider.overrideWithValue(
            const User(
              id: '1',
              email: 'mgr@example.com',
              name: 'Manager',
              role: UserRole.manager,
            ),
          ),
          taskItemsProvider.overrideWithValue(AsyncData([directTask])),
          usersListProvider.overrideWith((ref) async => const []),
          taskTimelineProvider(901).overrideWith((ref) async => const []),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TaskDetailsScreen(taskId: '901'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Floor'), findsOneWidget);
    expect(find.text('2nd Floor'), findsOneWidget);
    expect(find.text('Kitchen Wing · Floor: 2nd Floor'), findsOneWidget);
  });

  testWidgets(
      'TaskDetailsScreen displays Floor via equipmentInfoProvider fallback',
      (tester) async {
    final fallbackTask = TaskItem.fromService(
      ServiceTask.fromJson({
        'id': 92,
        'status': 'open',
        'task': {
          'id': 902,
          'ticket_no': 'EG-00902',
          'name': 'Chiller Noise',
          'equipment': {
            'id': 43,
            'name': 'Rooftop Chiller',
            'location': 'East Block',
            'eg_serial_number': 'EG-43',
          },
        },
      }),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.manager),
          currentUserProvider.overrideWithValue(
            const User(
              id: '1',
              email: 'mgr@example.com',
              name: 'Manager',
              role: UserRole.manager,
            ),
          ),
          taskItemsProvider.overrideWithValue(AsyncData([fallbackTask])),
          usersListProvider.overrideWith((ref) async => const []),
          taskTimelineProvider(902).overrideWith((ref) async => const []),
          equipmentInfoProvider('43').overrideWith(
            (ref) async => EquipmentInfo(
              equipment: Equipment.fromJson(const {
                'id': 43,
                'name': 'Rooftop Chiller',
                'location': 'East Block',
                'floor': '5th Floor',
              }),
              history: const [],
            ),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TaskDetailsScreen(taskId: '902'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Floor'), findsOneWidget);
    expect(find.text('5th Floor'), findsOneWidget);
  });

  testWidgets('AddTaskScreen Equipment Specifications shows Floor',
      (tester) async {
    final equipment = Equipment.fromJson(const {
      'id': 77,
      'name': 'Cold Room',
      'company_link': 3,
      'location': 'Block B',
      'floor': 'Basement 2',
      'eg_serial_number': 'EG-77',
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.manager),
          currentUserProvider.overrideWithValue(
            const User(
              id: '1',
              email: 'mgr@example.com',
              name: 'Manager',
              role: UserRole.manager,
            ),
          ),
          companiesProvider.overrideWith(
            (ref) async => const [Company(id: 3, name: 'Acme Foods')],
          ),
          equipmentsProvider(3).overrideWith((ref) async => [equipment]),
          issueTypesProvider.overrideWith((ref) async => const []),
          activeTaskForEquipmentProvider(77).overrideWith((ref) async => null),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AddTaskScreen(
            companyId: '3',
            companyName: 'Acme Foods',
            preselectEquipmentId: 77,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Floor : '), findsOneWidget);
    expect(find.text('Basement 2'), findsOneWidget);
  });

  for (final isWeb in [false, true]) {
    final surface = isWeb ? 'web' : 'mobile';
    for (final (label, expectedKey) in const [
      ('3 Months', 'quarterly'),
      ('6 Months', 'semi_annual'),
      ('Yearly', 'annual'),
    ]) {
      testWidgets(
          'AddEquipmentScreen ($surface) exposes PM Frequency "$label" ($expectedKey) and sends it on Save',
          (tester) async {
        final api = _CapturingEquipmentApi();
        tester.view.physicalSize =
            isWeb ? const Size(1280, 1400) : const Size(800, 2000);
        tester.view.devicePixelRatio = isWeb ? 1 : 2.5;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserRoleProvider.overrideWithValue(UserRole.manager),
              serviceTypesProvider.overrideWith((ref) async => const []),
              companiesProvider.overrideWith((ref) async => const []),
              equipmentApiProvider.overrideWithValue(api),
            ],
            child: MaterialApp(
              home: AddEquipmentScreen(
                companyId: '3',
                isWebOverride: isWeb,
                editEquipment: const {
                  'id': 55,
                  'companyId': 3,
                  'name': 'Walk-in Cooler',
                  'serialNumber': 'SN-55',
                  'frequency': 'monthly',
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final freqDropdown = find.text('Monthly').last;
        await tester.ensureVisible(freqDropdown);
        await tester.tap(freqDropdown);
        await tester.pumpAndSettle();

        expect(find.text('3 Months'), findsWidgets);
        expect(find.text('6 Months'), findsWidgets);
        expect(find.text('Yearly'), findsWidgets);

        final optionFinder = find.text(label).last;
        await tester.ensureVisible(optionFinder);
        await tester.tap(optionFinder);
        await tester.pumpAndSettle();

        if (!isWeb) {
          final saveBtn = find.text('Save');
          await tester.ensureVisible(saveBtn);
          await tester.tap(saveBtn);
          await tester.pumpAndSettle();
        } else {
          final container = ProviderScope.containerOf(
            tester.element(find.text(label).last),
          );
          final updateAction = container
              .read(webHeaderActionsProvider)
              .actions
              .firstWhere((a) => a.label == 'Update');
          updateAction.onPressed();
          await tester.pumpAndSettle();
        }
        expect(api.updatedId, 55);
        expect(api.updatedFields?['tm_frequency'], expectedKey);
      });
    }
  }

  for (final isWeb in [false, true]) {
    final surface = isWeb ? 'web' : 'mobile';
    testWidgets(
        'AddEquipmentScreen ($surface) keeps all field labels visible after typing data',
        (tester) async {
      tester.view.physicalSize =
          isWeb ? const Size(1280, 1400) : const Size(800, 2000);
      tester.view.devicePixelRatio = isWeb ? 1 : 2.5;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
            serviceTypesProvider.overrideWith((ref) async => const []),
            companiesProvider.overrideWith(
              (ref) async => const [Company(id: 1, name: 'Evergreen Co')],
            ),
          ],
          child: MaterialApp(
            home: AddEquipmentScreen(
              companyId: 'new',
              isWebOverride: isWeb,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> enter(String hint, String value) async {
        final field = find.widgetWithText(TextField, hint);
        await tester.ensureVisible(field);
        await tester.enterText(field, value);
        await tester.pump();
      }

      await enter('Enter equipment name', 'Split Chiller 1');
      await enter('Enter make', 'Daikin');
      await enter('Enter model number', 'DX-200');
      await enter('Enter serial number', 'SN-9001');
      await enter('Enter location', 'Main Kitchen');
      await enter('Enter floor', '2nd Floor');
      await enter('Enter description', 'Main cold room cooling unit');

      for (final label in [
        'Company *',
        'Equipment Name *',
        'Make',
        'Model Number',
        'Location',
        'Floor',
        'Manufacturer Year',
        'PM Frequency',
        'Description',
      ]) {
        expect(find.text(label), findsOneWidget, reason: '$surface missing $label');
      }
      expect(
        find.text(isWeb ? 'Serial Number *' : 'Serial Number'),
        findsOneWidget,
      );
      expect(find.text('Split Chiller 1'), findsOneWidget);
      expect(find.text('Daikin'), findsOneWidget);
      expect(find.text('DX-200'), findsOneWidget);
      expect(find.text('SN-9001'), findsOneWidget);
      expect(find.text('Main Kitchen'), findsOneWidget);
      expect(find.text('2nd Floor'), findsOneWidget);
      expect(find.text('Main cold room cooling unit'), findsOneWidget);
    });
  }
}
