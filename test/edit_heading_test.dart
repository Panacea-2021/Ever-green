import 'dart:async';

import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart' as model;
import 'package:evergreen/core/router/routes.dart';
import 'package:evergreen/features/amcs/presentation/screens/create_amc_screen.dart';
import 'package:evergreen/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/auth/domain/repositories/auth_repository.dart';
import 'package:evergreen/features/notifications/data/notifications_provider.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:evergreen/web/widgets/web_header_actions.dart';
import 'package:evergreen/web/widgets/web_module_frame.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _PendingAuthRepository implements AuthRepository {
  @override
  Future<bool> isAuthenticated() => Completer<bool>().future;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _AuthenticatedStateNotifier extends AuthStateNotifier {
  _AuthenticatedStateNotifier(super.ref, [this._role = UserRole.superAdmin]) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: User(
        id: '1',
        email: 'admin@example.com',
        name: 'Admin User',
        role: _role,
      ),
    );
  }

  final UserRole _role;
}

Finder _topHeading(String text) => find.byWidgetPredicate(
      (widget) =>
          widget is Text &&
          widget.data == text &&
          widget.style?.fontSize == 20,
    );

Future<ProviderContainer> _mount(
  WidgetTester tester,
  String initialLocation, {
  List<GoRoute>? extraRoutes,
  Widget Function(BuildContext, GoRouterState)? createAmcBuilder,
  UserRole role = UserRole.superAdmin,
  List<Override> extraOverrides = const [],
}) async {
  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: '/add-task/edit',
        builder: (_, __) => const Scaffold(body: Text('task edit form')),
      ),
      GoRoute(
        path: Routes.createAmc,
        builder: createAmcBuilder ??
            (_, __) => const Scaffold(body: Text('company form')),
      ),
      GoRoute(
        path: '${Routes.addEquipment}/:companyId',
        builder: (_, __) => const Scaffold(body: Text('equipment form')),
      ),
      ...?extraRoutes,
    ],
  );
  addTearDown(router.dispose);

  final container = ProviderContainer(
    overrides: [
      authRepositoryProvider.overrideWithValue(_PendingAuthRepository()),
      authStateProvider.overrideWith(
        (ref) => _AuthenticatedStateNotifier(ref, role),
      ),
      unreadNotificationsCountProvider.overrideWith((ref) async => 0),
      // WebModuleFrame warms these; override without cacheFor so tests do not
      // leave Riverpod keep-alive Timers pending.
      companiesProvider.overrideWith((ref) async => const <model.Company>[]),
      issueTypesProvider.overrideWith((ref) async => const <model.IssueType>[]),
      ...extraOverrides,
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
        builder: (context, child) => WebModuleFrame(
          router: router,
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  testWidgets('task edit URL keeps the Update heading after a reload',
      (tester) async {
    await _mount(tester, '${Routes.addTask}/edit?taskId=42');

    expect(_topHeading('Update Task'), findsOneWidget);
    expect(_topHeading('Create Task'), findsNothing);
  });

  testWidgets('company heading switches on the company id query',
      (tester) async {
    await _mount(tester, Routes.createAmc);
    expect(_topHeading('Create Company'), findsOneWidget);
    expect(_topHeading('Update Company'), findsNothing);
  });

  testWidgets('company edit query shows the Update heading', (tester) async {
    await _mount(tester, '${Routes.createAmc}?companyId=47');

    expect(_topHeading('Update Company'), findsOneWidget);
    expect(_topHeading('Create Company'), findsNothing);
  });

  testWidgets('equipment create keeps Add; edit title override wins',
      (tester) async {
    final container = await _mount(tester, '${Routes.addEquipment}/new');
    expect(_topHeading('Add Equipment'), findsOneWidget);
    expect(_topHeading('Update Equipment'), findsNothing);

    container
        .read(webHeaderActionsProvider)
        .setTitle('Update Equipment', pageKey: 'equipment-edit');
    await tester.pumpAndSettle();

    expect(_topHeading('Update Equipment'), findsOneWidget);
    expect(_topHeading('Add Equipment'), findsNothing);
  });

  for (final role in const [UserRole.superAdmin, UserRole.manager]) {
    testWidgets(
        '$role Update Company form shows Update Company heading instead of Create Company',
        (tester) async {
      const company = model.Company(
        id: 47,
        name: 'Frostline Foods',
        branchName: 'Hyderabad',
      );
      await _mount(
        tester,
        Routes.createAmc,
        role: role,
        extraOverrides: [
          companiesProvider.overrideWith((ref) async => const [company]),
        ],
        createAmcBuilder: (_, __) => const CreateAmcScreen(
          isWebOverride: true,
          editCompany: {'companyId': 47, 'company': company},
        ),
      );

      expect(_topHeading('Update Company'), findsOneWidget);
      expect(_topHeading('Create Company'), findsNothing);
    });
  }
}
