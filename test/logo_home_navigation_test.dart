import 'package:evergreen/core/router/routes.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/landing/presentation/screens/landing_page.dart';
import 'package:evergreen/features/landing/presentation/sections/landing_site_header.dart';
import 'package:evergreen/features/landing/presentation/sections/services/services_bottom_sections.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:evergreen/shared/widgets/app_drawer.dart'
    show drawerCompaniesCountProvider, drawerUsersCountProvider;
import 'package:evergreen/web/widgets/web_side_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets(
      'LandingSiteHeader logo navigates to home page on desktop and mobile widths',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    for (final width in [1280.0, 420.0]) {
      tester.view.physicalSize = Size(width, 800);
      final router = GoRouter(
        initialLocation: Routes.about,
        routes: [
          GoRoute(
            path: Routes.home,
            builder: (_, __) => const Scaffold(body: Text('Home Landing')),
          ),
          GoRoute(
            path: Routes.about,
            builder: (_, __) => const Scaffold(
              body: Column(
                children: [
                  LandingSiteHeader(activeNav: 'About'),
                ],
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Evergreen').first);
      await tester.pumpAndSettle();

      expect(
        find.text('Home Landing'),
        findsOneWidget,
        reason: 'width=$width should navigate to home when logo tapped',
      );
    }
  });

  testWidgets('ServicesFooter logo navigates to home page', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final router = GoRouter(
      initialLocation: Routes.services,
      routes: [
        GoRoute(
          path: Routes.home,
          builder: (_, __) => const Scaffold(body: Text('Home Landing')),
        ),
        GoRoute(
          path: Routes.services,
          builder: (_, __) => Scaffold(
            body: SingleChildScrollView(
              child: ServicesFooter(onBook: () {}),
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    final logo = find.text('Evergreen').first;
    await tester.ensureVisible(logo);
    await tester.tap(logo);
    await tester.pumpAndSettle();

    expect(find.text('Home Landing'), findsOneWidget);
  });

  testWidgets('WebSideNav company logo navigates to web dashboard home',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    for (final width in [1280.0, 900.0]) {
      tester.view.physicalSize = Size(width, 800);
      String? navigatedTo;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
            drawerCompaniesCountProvider.overrideWithValue(0),
            drawerUsersCountProvider.overrideWith((ref) async => 0),
          ],
          child: MaterialApp(
            home: Row(
              children: [
                WebSideNav(
                  activeRoute: Routes.tasks,
                  onNavigate: (r) => navigatedTo = r,
                  onSignOut: () async {},
                ),
                const Expanded(child: SizedBox.expand()),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('web-side-nav-logo')));
      await tester.pumpAndSettle();

      expect(
        navigatedTo,
        Routes.webDashboard,
        reason: 'width=$width should navigate to web dashboard when logo tapped',
      );
    }
  });

  testWidgets(
      'LandingPage navigation bar stays sticky on scroll and logo scrolls back to top',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          // Ahem test font renders taller glyphs than Inter; scale down text
          // so unrelated landing sections do not hit Ahem-only overflows.
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(0.65),
            ),
            child: child!,
          ),
          home: const LandingPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final headerFinder = find.byType(LandingSiteHeader);
    expect(headerFinder, findsOneWidget);
    final initialHeaderTop = tester.getTopLeft(headerFinder).dy;

    final scrollerFinder = find.byType(SingleChildScrollView).first;
    final controller =
        tester.widget<SingleChildScrollView>(scrollerFinder).controller!;

    await tester.drag(scrollerFinder, const Offset(0, -600));
    await tester.pumpAndSettle();

    expect(controller.offset, greaterThan(300));
    expect(tester.getTopLeft(headerFinder).dy, initialHeaderTop);

    // Tapping the Evergreen logo while scrolled down returns to top of homepage.
    await tester.tap(
      find.descendant(of: headerFinder, matching: find.text('Evergreen')),
    );
    await tester.pumpAndSettle();
    expect(controller.offset, closeTo(0, 1.0));
    expect(tester.getTopLeft(headerFinder).dy, initialHeaderTop);
  });
}
