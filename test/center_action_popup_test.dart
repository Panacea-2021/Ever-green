import 'package:evergreen/features/tasks/presentation/widgets/task_workflow.dart';
import 'package:evergreen/web/widgets/web_success_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'runTaskAction and showSuccessToast display a centered popup for accept, start work, and errors',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            WebSuccessToastHost(child: child ?? const SizedBox.shrink()),
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                TextButton(
                  onPressed: () => runTaskAction(
                    context,
                    () async {},
                    success: 'You accepted "Compressor Fault"',
                  ),
                  child: const Text('Accept Action'),
                ),
                TextButton(
                  onPressed: () => runTaskAction(
                    context,
                    () async {},
                    success: 'Work started on "Compressor Fault"',
                  ),
                  child: const Text('Start Work Action'),
                ),
                TextButton(
                  onPressed: () => runTaskAction(
                    context,
                    () async => throw Exception('Permission denied'),
                    success: 'Should not show',
                  ),
                  child: const Text('Fail Action'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Accept action popup appears in the middle of the screen.
    await tester.tap(find.text('Accept Action'));
    await tester.pumpAndSettle();

    final popupFinder = find.byKey(const ValueKey('center-action-popup'));
    expect(popupFinder, findsOneWidget);
    expect(find.text('You accepted "Compressor Fault"'), findsOneWidget);

    final acceptCenter = tester.getCenter(popupFinder);
    expect((acceptCenter.dx - 640).abs(), lessThan(1.0));
    expect((acceptCenter.dy - 400).abs(), lessThan(1.0));

    // Dismiss with OK button.
    await tester.tap(find.text('OK'));
    await tester.pump();
    expect(popupFinder, findsNothing);

    // 2. Start Work popup appears in the middle of the screen & auto-dismisses.
    await tester.tap(find.text('Start Work Action'));
    await tester.pumpAndSettle();

    expect(popupFinder, findsOneWidget);
    expect(find.text('Work started on "Compressor Fault"'), findsOneWidget);
    final startCenter = tester.getCenter(popupFinder);
    expect((startCenter.dx - 640).abs(), lessThan(1.0));
    expect((startCenter.dy - 400).abs(), lessThan(1.0));

    await tester.pump(const Duration(seconds: 4));
    expect(popupFinder, findsNothing);

    // 3. Failed action popup also appears centered in the middle of the screen.
    await tester.tap(find.text('Fail Action'));
    await tester.pumpAndSettle();

    expect(popupFinder, findsOneWidget);
    expect(find.textContaining('Permission denied'), findsOneWidget);
    final errCenter = tester.getCenter(popupFinder);
    expect((errCenter.dx - 640).abs(), lessThan(1.0));
    expect((errCenter.dy - 400).abs(), lessThan(1.0));

    await tester.tap(find.text('OK'));
    await tester.pump();
    expect(popupFinder, findsNothing);
  });
}
