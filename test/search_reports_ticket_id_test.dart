import 'package:evergreen/core/config/environment_config.dart';
import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/search/presentation/screens/global_search_screen.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(() => EnvironmentConfig.initialize(Environment.dev));

  testWidgets(
      'GlobalSearchScreen searches both Tasks and Reports by Ticket ID and opens Service Report',
      (tester) async {
    tester.view.physicalSize = const Size(500, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final tasks = [
      ServiceTask.fromJson({
        'id': 30,
        'status': 'completed',
        'technician': {'id': 4, 'name': 'Suresh Reddy', 'phone': '9000000001'},
        'task': {
          'id': 11,
          'ticket_no': 'TKT-1001',
          'name': 'Coil failure',
          'equipment': {
            'id': 5,
            'name': 'MRI Scanner',
            'company': {'id': 1, 'name': 'Apollo Hospitals'},
          },
        },
      }),
      ServiceTask.fromJson({
        'id': 31,
        'status': 'open',
        'task': {
          'id': 22,
          'ticket_no': 'TKT-2002',
          'name': 'Chiller leak',
          'equipment': {
            'id': 6,
            'name': 'Chiller',
            'company': {'id': 2, 'name': 'FreshMart'},
          },
        },
      }),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
          companiesProvider.overrideWith((ref) async => const []),
          equipmentsProvider.overrideWith((ref, id) async => const []),
          tasksProvider.overrideWith((ref) async => tasks),
          techniciansProvider.overrideWith((ref) async => const []),
        ],
        child: const MaterialApp(home: GlobalSearchScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tasks'), findsOneWidget);
    expect(find.text('Reports'), findsOneWidget);

    // Search by ticket ID "#TKT-1001"
    await tester.enterText(find.byType(TextField), '#TKT-1001');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    // Verify Tasks tab finds Coil failure (and not Chiller leak)
    await tester.ensureVisible(find.text('Tasks'));
    await tester.tap(find.text('Tasks'));
    await tester.pumpAndSettle();
    expect(find.text('Coil failure'), findsOneWidget);
    expect(find.text('Chiller leak'), findsNothing);

    // Verify Reports tab also finds #TKT-1001 and opens Service Report popup
    await tester.ensureVisible(find.text('Reports'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reports'));
    await tester.pumpAndSettle();
    expect(find.text('Coil failure · Report'), findsOneWidget);
    expect(find.text('Chiller leak · Report'), findsNothing);

    await tester.tap(find.text('Coil failure · Report'));
    await tester.pumpAndSettle();
    expect(find.text('Service Report'), findsOneWidget);
    expect(find.text('View'), findsOneWidget);
  });
}
