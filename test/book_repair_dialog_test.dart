import 'dart:async';

import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/features/landing/data/guest_repair_bookings_repository.dart';
import 'package:evergreen/features/landing/presentation/widgets/book_repair_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'loads API choices, searches equipment & service, submits selected equipment ID with an idempotency key',
    (tester) async {
      final repository = _FakeGuestRepairBookingsRepository();
      final equipmentResponse = Completer<List<GuestRepairEquipment>>();

      repository.equipmentResponse = equipmentResponse.future;
      await tester.pumpWidget(_app(repository));
      await tester.tap(find.text('Open Book a Repair'));
      await tester.pump();

      expect(find.text('Loading equipment...'), findsOneWidget);
      equipmentResponse.complete(const [
        GuestRepairEquipment(id: 41, name: 'Walk-in Cooler'),
        GuestRepairEquipment(id: 42, name: 'Live API Oven'),
      ]);
      await tester.pumpAndSettle();

      // Open equipment picker, search for "Oven", verify filtering, and select.
      final eqPicker =
          find.byKey(const ValueKey('book-repair-equipment-picker'));
      await tester.ensureVisible(eqPicker);
      await tester.tap(eqPicker);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('book-repair-equipment-search')),
        'Oven',
      );
      await tester.pumpAndSettle();
      expect(find.text('Walk-in Cooler'), findsNothing);
      await tester.tap(find.text('Live API Oven').last);
      await tester.pumpAndSettle();

      // Open service picker, search for "Repair", and select.
      final svcPicker =
          find.byKey(const ValueKey('book-repair-service-picker'));
      await tester.ensureVisible(svcPicker);
      await tester.tap(svcPicker);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('book-repair-service-search')),
        'Repair',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Live API Repair').last);
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(0), 'Jordan Lee');
      await tester.enterText(find.byType(TextFormField).at(1), '+14155550123');
      await tester.enterText(
        find.byType(TextFormField).at(2),
        'jordan@example.com',
      );
      await tester.ensureVisible(find.text('Submit Request'));
      await tester.tap(find.text('Submit Request'));
      await tester.pumpAndSettle();

      expect(repository.submittedEquipmentId, 42);
      expect(repository.submittedEquipmentName, isNull);
      expect(repository.submittedService, 'Live API Repair');
      expect(repository.submittedEmail, 'jordan@example.com');
      expect(
        repository.submittedIdempotencyKey,
        matches(RegExp(r'^[A-Za-z0-9_-]{16,128}$')),
      );
      expect(find.text('EG-0123456789ABCDEF'), findsOneWidget);
      expect(find.text('Request Submitted!'), findsOneWidget);
    },
  );

  testWidgets(
    'Other option for Equipment and Service shows typable inputs and submits custom values',
    (tester) async {
      final repository = _FakeGuestRepairBookingsRepository();
      await tester.pumpWidget(_app(repository));
      await tester.tap(find.text('Open Book a Repair'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(0), 'Alex Rivera');
      await tester.enterText(find.byType(TextFormField).at(1), '9876543210');

      // Pick Other for Equipment.
      final eqPicker =
          find.byKey(const ValueKey('book-repair-equipment-picker'));
      await tester.ensureVisible(eqPicker);
      await tester.tap(eqPicker);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Other').last);
      await tester.pumpAndSettle();

      // Pick Other for Service.
      final svcPicker =
          find.byKey(const ValueKey('book-repair-service-picker'));
      await tester.ensureVisible(svcPicker);
      await tester.tap(svcPicker);
      await tester.pumpAndSettle();
      final otherServiceOpt = find.text('Other').last;
      await tester.ensureVisible(otherServiceOpt);
      await tester.tap(otherServiceOpt);
      await tester.pumpAndSettle();

      // Empty Other fields fail validation.
      await tester.ensureVisible(find.text('Submit Request'));
      await tester.tap(find.text('Submit Request'));
      await tester.pumpAndSettle();
      expect(find.text('Please enter equipment name'), findsOneWidget);
      expect(find.text('Please enter service name'), findsOneWidget);
      expect(repository.submittedService, isNull);

      // Type custom equipment & service and submit.
      await tester.enterText(
        find.byKey(const ValueKey('book-repair-equipment-other')),
        'Blast Chiller Pro',
      );
      await tester.enterText(
        find.byKey(const ValueKey('book-repair-service-other')),
        'Gas Refill',
      );
      await tester.ensureVisible(find.text('Submit Request'));
      await tester.tap(find.text('Submit Request'));
      await tester.pumpAndSettle();

      expect(repository.submittedEquipmentId, isNull);
      expect(repository.submittedEquipmentName, 'Blast Chiller Pro');
      expect(repository.submittedService, 'Gas Refill');
      expect(find.text('Request Submitted!'), findsOneWidget);
      expect(find.text('Blast Chiller Pro'), findsOneWidget);
      expect(find.text('Gas Refill'), findsOneWidget);
    },
  );

  testWidgets('shows option errors and retries loading from the API', (
    tester,
  ) async {
    final repository = _FakeGuestRepairBookingsRepository()
      ..equipmentFailuresRemaining = 1;
    await tester.pumpWidget(_app(repository));
    await tester.tap(find.text('Open Book a Repair'));
    await tester.pumpAndSettle();

    expect(find.text('Equipment unavailable'), findsOneWidget);
    await tester.tap(
      find.byTooltip('Equipment endpoint unavailable. Retry equipment loading'),
    );
    await tester.pumpAndSettle();

    expect(repository.equipmentCalls, 2);
    final eqPicker =
        find.byKey(const ValueKey('book-repair-equipment-picker'));
    await tester.ensureVisible(eqPicker);
    await tester.tap(eqPicker);
    await tester.pumpAndSettle();
    expect(find.text('Live API Oven'), findsOneWidget);
    expect(find.text('Other'), findsOneWidget);
  });
}

Widget _app(_FakeGuestRepairBookingsRepository repository) {
  return ProviderScope(
    overrides: [
      guestRepairBookingsRepositoryProvider.overrideWithValue(repository),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showBookRepairDialog(context),
            child: const Text('Open Book a Repair'),
          ),
        ),
      ),
    ),
  );
}

class _FakeGuestRepairBookingsRepository
    implements GuestRepairBookingsRepository {
  int equipmentCalls = 0;
  int equipmentFailuresRemaining = 0;
  Future<List<GuestRepairEquipment>>? equipmentResponse;
  int? submittedEquipmentId;
  String? submittedEquipmentName;
  String? submittedEmail;
  String? submittedIdempotencyKey;
  String? submittedService;

  @override
  Future<List<GuestRepairEquipment>> getEquipment() async {
    equipmentCalls++;
    if (equipmentFailuresRemaining > 0) {
      equipmentFailuresRemaining--;
      throw const RepositoryException('Equipment endpoint unavailable.');
    }
    final response = equipmentResponse;
    if (response != null) return response;
    return const [GuestRepairEquipment(id: 42, name: 'Live API Oven')];
  }

  @override
  Future<List<String>> getServices() async =>
      const ['Live API Repair', 'Maintenance'];

  @override
  Future<GuestRepairBookingResponse> submitBooking({
    required String name,
    required String phone,
    required String email,
    int? equipmentId,
    String? equipmentName,
    required String service,
    required String idempotencyKey,
  }) async {
    submittedEquipmentId = equipmentId;
    submittedEquipmentName = equipmentName;
    submittedEmail = email;
    submittedIdempotencyKey = idempotencyKey;
    submittedService = service;
    return GuestRepairBookingResponse(
      reference: 'EG-0123456789ABCDEF',
      status: 'pending',
      createdAt: DateTime.utc(2026, 11, 16),
    );
  }
}
