import 'package:evergreen/core/config/environment_config.dart';
import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart' as backend;
import 'package:evergreen/features/amcs/presentation/screens/add_task_screen.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/tasks/data/task_provider.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  setUpAll(() => EnvironmentConfig.initialize(Environment.dev));

  testWidgets(
      'tapping Equipment field opens Select Equipment immediately while refreshing',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const company = backend.Company(
      id: 10,
      name: 'Acme Cold Storage',
      branchName: 'Hyderabad',
      location: 'Madhapur',
    );
    const equipment = backend.Equipment(
      id: 42,
      name: 'Chiller Unit',
      egSerialNumber: 'EG-42',
      companyId: 10,
    );

    var fetchCount = 0;

    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, __) => const AddTaskScreen(
            companyId: '10',
            companyName: 'Acme Cold Storage',
            isWebOverride: true,
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
          currentUserProvider.overrideWithValue(
            const User(
              id: '1',
              name: 'Super Admin',
              email: 'admin@evergreen.com',
              role: UserRole.superAdmin,
            ),
          ),
          companiesProvider.overrideWith((ref) async => const [company]),
          // Family(companyId) may read the null-key cache first.
          equipmentsProvider(null).overrideWith((ref) async {
            fetchCount++;
            return const [equipment];
          }),
          equipmentsProvider(10).overrideWith((ref) async {
            fetchCount++;
            return const [equipment];
          }),
          issueTypesProvider.overrideWith((ref) async => const []),
          tasksProvider.overrideWith((ref) async => const []),
          taskItemsProvider.overrideWithValue(
            const AsyncData(<TaskItem>[]),
          ),
        ],
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final equipmentField = find.text('Equipment').last;
    await tester.ensureVisible(equipmentField);
    await tester.tap(equipmentField);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Cached equipment list is shown immediately — Create Task no longer
    // invalidates the provider on open (that made the picker feel slow).
    expect(find.text('Select Equipment'), findsOneWidget);
    expect(find.text('Chiller Unit'), findsOneWidget);
    expect(fetchCount, greaterThan(0));
  });
}
