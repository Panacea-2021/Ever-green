import 'dart:async';

import 'package:evergreen/core/router/routes.dart';
import 'package:evergreen/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:evergreen/features/auth/domain/repositories/auth_repository.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/notifications/data/notifications_provider.dart';
import 'package:evergreen/features/tasks/data/task_provider.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:evergreen/features/tasks/presentation/screens/task_board_screen.dart'
    show TaskBoardScope;
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:evergreen/web/widgets/web_header_actions.dart';
import 'package:evergreen/web/widgets/web_module_frame.dart';
import 'package:evergreen/web/screens/web_task_board_screen.dart';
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
  _AuthenticatedStateNotifier(
    super.ref, {
    UserRole role = UserRole.superAdmin,
  }) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: User(
        id: '1',
        email: 'admin@example.com',
        name: 'Admin User',
        role: role,
      ),
    );
  }
}

void main() {
  testWidgets('task pages show only the unchanged top-bar heading',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final routes = [
      (Routes.tasks, 'Task Board', const WebTaskBoardScreen()),
      (
        Routes.myTasks,
        'My Tasks',
        const WebTaskBoardScreen(scope: TaskBoardScope.assignedToMe),
      ),
      (
        Routes.myServiceTasks,
        'My Service Tasks',
        const WebTaskBoardScreen(scope: TaskBoardScope.raisedByMe),
      ),
    ];
    final router = GoRouter(
      initialLocation: routes.first.$1,
      routes: [
        for (final (path, _, screen) in routes)
          GoRoute(path: path, builder: (_, __) => screen),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(_PendingAuthRepository()),
          authStateProvider.overrideWith(
            (ref) => _AuthenticatedStateNotifier(ref),
          ),
          unreadNotificationsCountProvider.overrideWith((ref) async => 0),
          taskItemsProvider.overrideWithValue(
            const AsyncData(<TaskItem>[]),
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => WebModuleFrame(
            router: router,
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      ),
    );

    for (final (path, title, _) in routes) {
      router.go(path);
      await tester.pumpAndSettle();
      final heading = find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            widget.data == title &&
            widget.style?.fontSize == 20,
      );
      expect(heading, findsOneWidget);
      expect(tester.getTopLeft(heading).dy, lessThan(40));
    }
  });

  testWidgets('dashboard notification and profile buttons open their pages',
      (tester) async {
    final router = GoRouter(
      initialLocation: Routes.webDashboard,
      routes: [
        GoRoute(
          path: Routes.webDashboard,
          builder: (context, state) => const Scaffold(body: Text('Dashboard')),
        ),
        GoRoute(
          path: Routes.notifications,
          builder: (context, state) =>
              const Scaffold(body: Text('Notification page')),
        ),
        GoRoute(
          path: Routes.profile,
          builder: (context, state) =>
              const Scaffold(body: Text('Profile page')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(_PendingAuthRepository()),
          authStateProvider.overrideWith(
            (ref) => _AuthenticatedStateNotifier(ref),
          ),
          unreadNotificationsCountProvider.overrideWith((ref) async => 0),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => WebModuleFrame(
            router: router,
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('web-notifications-button')));
    await tester.pumpAndSettle();
    expect(find.text('Notification page'), findsOneWidget);

    router.go(Routes.webDashboard);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('web-profile-button')));
    await tester.pumpAndSettle();
    expect(find.text('Profile page'), findsOneWidget);
  });

  testWidgets(
      'main pages hide Back button and sub-pages show it for all roles',
      (tester) async {
    const mainPages = [
      Routes.webDashboard,
      Routes.amcs,
      Routes.tasks,
      Routes.ticketQueue,
      Routes.myServiceTasks,
      Routes.globalSearch,
      Routes.announcements,
      Routes.auditLog,
      Routes.settings,
    ];
    const subPages = [
      '${Routes.companyDetails}/1',
      Routes.createAmc,
      '${Routes.addEquipment}/new',
      '${Routes.taskDetails}/1',
      '${Routes.equipmentDetails}/1',
    ];
    final router = GoRouter(
      initialLocation: Routes.webDashboard,
      routes: [
        for (final path in mainPages)
          GoRoute(
            path: path,
            builder: (context, state) =>
                Scaffold(body: Text('Main page: $path')),
          ),
        GoRoute(
          path: '${Routes.companyDetails}/:companyId',
          builder: (context, state) =>
              const Scaffold(body: Text('Company Details body')),
        ),
        GoRoute(
          path: Routes.createAmc,
          builder: (context, state) =>
              const Scaffold(body: Text('Create Company body')),
        ),
        GoRoute(
          path: '${Routes.addEquipment}/:companyId',
          builder: (context, state) =>
              const Scaffold(body: Text('Add Equipment body')),
        ),
        GoRoute(
          path: '${Routes.taskDetails}/:taskId',
          builder: (context, state) =>
              const Scaffold(body: Text('Task Details body')),
        ),
        GoRoute(
          path: '${Routes.equipmentDetails}/:equipmentId',
          builder: (context, state) =>
              const Scaffold(body: Text('Equipment Details body')),
        ),
      ],
    );
    addTearDown(router.dispose);

    Future<void> pumpFor(UserRole role) async {
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey(role),
          overrides: [
            authRepositoryProvider.overrideWithValue(_PendingAuthRepository()),
            authStateProvider.overrideWith(
              (ref) => _AuthenticatedStateNotifier(ref, role: role),
            ),
            unreadNotificationsCountProvider.overrideWith((ref) async => 0),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            builder: (context, child) => WebModuleFrame(
              router: router,
              child: child ?? const SizedBox.shrink(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final role in UserRole.values) {
      await pumpFor(role);
      for (final path in mainPages) {
        router.go(path);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('web-module-back-button')),
          findsNothing,
          reason: '${role.name} should hide the Back button on $path',
        );
      }

      for (final path in subPages) {
        // Navigate from a main page to the sub-page so history has a target.
        router.go(Routes.tasks);
        await tester.pumpAndSettle();
        router.go(path);
        await tester.pumpAndSettle();
        final backButton = find.byKey(const ValueKey('web-module-back-button'));
        expect(
          backButton,
          findsOneWidget,
          reason: '${role.name} should show the Back button on $path',
        );
        await tester.tap(backButton);
        await tester.pumpAndSettle();
        expect(
          find.text('Main page: ${Routes.tasks}'),
          findsOneWidget,
          reason: '${role.name} tapping Back on $path should navigate back',
        );
      }
    }
  });

  testWidgets('Add User suppresses list-page header actions', (tester) async {
    late GoRouter router;
    late ProviderContainer container;

    Future<void> mount(String initialLocation) async {
      router = GoRouter(
        initialLocation: initialLocation,
        routes: [
          GoRoute(
            path: Routes.tasks,
            builder: (_, __) => const Scaffold(body: Text('Tasks')),
          ),
          GoRoute(
            path: Routes.addUser,
            builder: (_, __) => const Scaffold(body: Text('Add User')),
          ),
        ],
      );
      container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_PendingAuthRepository()),
          authStateProvider.overrideWith(
            (ref) => _AuthenticatedStateNotifier(ref),
          ),
          unreadNotificationsCountProvider.overrideWith((ref) async => 0),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: router,
            builder: (context, child) => WebModuleFrame(
              router: router,
              child: child ?? const SizedBox.shrink(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      container.read(webHeaderActionsProvider).setActions([
        WebHeaderAction(label: 'Add', onPressed: () {}),
      ]);
      await tester.pumpAndSettle();
    }

    await mount(Routes.tasks);
    expect(find.text('Add'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    router.dispose();
    container.dispose();

    await mount(Routes.addUser);
    expect(find.text('Add'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    router.dispose();
    container.dispose();
  });
}
