import 'package:evergreen/features/free_estimates/data/free_estimates_repository.dart';
import 'package:evergreen/features/landing/presentation/widgets/get_estimate_dialog.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeFreeEstimatesRepository extends FreeEstimatesRepository {
  int? submittedEquipmentId;
  String? submittedCustomEquipment;
  String? submittedService;
  bool? submittedIsCustomService;
  int? submittedFallbackEquipmentId;
  String? submittedFallbackService;
  String? submittedProblemDescription;

  @override
  Future<List<Map<String, dynamic>>> fetchEquipment() async => const [
        {'id': 10, 'name': 'Walk-in Cooler'},
        {'id': 20, 'name': 'Cold Room Unit'},
      ];

  @override
  Future<List<dynamic>> fetchServices() async =>
      const ['Repair', 'Maintenance'];

  @override
  Future<String?> submit({
    int? equipmentId,
    String? customEquipment,
    required String service,
    bool isCustomService = false,
    int? fallbackEquipmentId,
    String? fallbackService,
    required String problemDescription,
    required String customerName,
    required String phoneNumber,
    List<PlatformFile> photos = const [],
  }) async {
    submittedEquipmentId = equipmentId;
    submittedCustomEquipment = customEquipment;
    submittedService = service;
    submittedIsCustomService = isCustomService;
    submittedFallbackEquipmentId = fallbackEquipmentId;
    submittedFallbackService = fallbackService;
    submittedProblemDescription = problemDescription;
    return 'EST-999001';
  }
}

void main() {
  testWidgets('estimate dialog shows and validates all required fields',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final repo = _FakeFreeEstimatesRepository();
    await tester.pumpWidget(_estimateHost(repo: repo));
    await tester.tap(find.text('Get Estimate'));
    await tester.pumpAndSettle();

    expect(find.text('Get a Free Estimate'), findsOneWidget);
    expect(find.text('Select Equipment'), findsOneWidget);
    expect(find.text('Select Service'), findsOneWidget);
    expect(find.text('Describe the Problem'), findsOneWidget);
    expect(find.text('Upload Photos (Optional)'), findsOneWidget);
    expect(find.text('Customer Details'), findsOneWidget);
    expect(find.text('Customer Name'), findsOneWidget);
    expect(find.text('Phone Number'), findsOneWidget);
    expect(
      find.text('Briefly explain the issue with your machinery...'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Our team will review your details and contact you with an estimated repair cost.',
      ),
      findsOneWidget,
    );

    await tester.ensureVisible(find.text('Request Free Estimate'));
    await tester.tap(find.text('Request Free Estimate'));
    await tester.pumpAndSettle();

    expect(find.text('Equipment is required'), findsOneWidget);
    expect(find.text('Service is required'), findsOneWidget);
    expect(find.text('Problem description is required'), findsOneWidget);
    expect(find.text('Customer name is required'), findsOneWidget);
    expect(find.text('Phone number is required'), findsOneWidget);
    expect(find.byKey(const ValueKey('get-estimate-dialog')), findsOneWidget);

    await tester
        .ensureVisible(find.byKey(const ValueKey('get-estimate-close')));
    await tester.tap(find.byKey(const ValueKey('get-estimate-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('get-estimate-dialog')), findsNothing);
  });

  testWidgets(
      'estimate dialog supports searching equipment/services and typing Other option',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final repo = _FakeFreeEstimatesRepository();
    await tester.pumpWidget(_estimateHost(repo: repo));
    await tester.tap(find.text('Get Estimate'));
    await tester.pumpAndSettle();

    // Search equipment and pick Other.
    await tester.tap(find.byKey(const ValueKey('get-estimate-equipment-picker')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('get-estimate-equipment-search')),
      'Cold',
    );
    await tester.pumpAndSettle();
    expect(find.text('Walk-in Cooler'), findsNothing);
    expect(find.text('Cold Room Unit'), findsOneWidget);
    await tester.tap(find.text('Other').last);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('get-estimate-equipment-other')),
      'Deep Blast Freezer',
    );

    // Search service and pick Other.
    await tester.tap(find.byKey(const ValueKey('get-estimate-service-picker')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('get-estimate-service-search')),
      'Maint',
    );
    await tester.pumpAndSettle();
    expect(find.text('Repair'), findsNothing);
    expect(find.text('Maintenance'), findsOneWidget);
    await tester.tap(find.text('Other').last);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('get-estimate-service-other')),
      'Compressor Overhaul',
    );

    await tester.enterText(
      find.widgetWithText(
        TextFormField,
        'Briefly explain the issue with your machinery...',
      ),
      'Unit is frosting unevenly',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Customer Name'),
      'Surya Rao',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Phone Number'),
      '9876543210',
    );

    await tester.ensureVisible(find.text('Request Free Estimate'));
    await tester.tap(find.text('Request Free Estimate'));
    await tester.pumpAndSettle();

    expect(repo.submittedEquipmentId, isNull);
    expect(repo.submittedCustomEquipment, 'Deep Blast Freezer');
    expect(repo.submittedService, 'Compressor Overhaul');
    expect(repo.submittedIsCustomService, isTrue);
    expect(repo.submittedFallbackEquipmentId, 10);
    expect(repo.submittedFallbackService, 'Repair');
    expect(find.text('Estimate requested!'), findsOneWidget);
    expect(find.text('EST-999001'), findsOneWidget);
  });

  testWidgets('estimate dialog fits and scrolls on a phone-sized viewport',
      (tester) async {
    tester.view.physicalSize = const Size(375, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final repo = _FakeFreeEstimatesRepository();
    await tester.pumpWidget(_estimateHost(repo: repo));
    await tester.tap(find.text('Get Estimate'));
    await tester.pumpAndSettle();

    expect(find.text('Get a Free Estimate'), findsOneWidget);
    await tester.ensureVisible(find.text('Request Free Estimate'));
    expect(tester.takeException(), isNull);
  });
}

Widget _estimateHost({_FakeFreeEstimatesRepository? repo}) {
  return ProviderScope(
    overrides: [
      if (repo != null)
        freeEstimatesRepositoryProvider.overrideWithValue(repo),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => showGetEstimateDialog(context),
              child: const Text('Get Estimate'),
            ),
          ),
        ),
      ),
    ),
  );
}
