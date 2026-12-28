import 'package:evergreen/main_staging.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

Future<void> _pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 15),
  Duration step = const Duration(milliseconds: 200),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(step);
    if (finder.evaluate().isNotEmpty) {
      return;
    }
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('unauthenticated startup navigates to Login and validates form',
      (tester) async {
    await app.main();
    await tester.pump();

    // Wait for SplashScreen to resolve auth state and move to GetStartedScreen.
    final getStartedFinder = find.text('Get Started');
    await _pumpUntilFound(tester, getStartedFinder);
    expect(getStartedFinder, findsOneWidget);

    // Navigate to LoginScreen.
    await tester.tap(getStartedFinder);
    await tester.pumpAndSettle();

    final signInFinder = find.text('Sign In');
    expect(signInFinder, findsOneWidget);

    // Empty submit shows required field errors.
    await tester.ensureVisible(signInFinder);
    await tester.tap(signInFinder);
    await tester.pumpAndSettle();

    expect(find.text('Mobile number is required'), findsOneWidget);
    expect(find.text('Password is required'), findsOneWidget);

    // Short mobile number shows 10-digit validation message.
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Mobile Number'),
      '12345',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'wrongpass',
    );
    await tester.ensureVisible(signInFinder);
    await tester.tap(signInFinder);
    await tester.pumpAndSettle();

    expect(find.text('Mobile number must be 10 digits'), findsOneWidget);
  });
}
