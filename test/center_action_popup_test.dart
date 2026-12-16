import 'package:evergreen/features/tasks/presentation/widgets/task_workflow.dart';
import 'package:evergreen/shared/widgets/notification_popup_host.dart';
import 'package:evergreen/web/widgets/web_success_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'NotificationPopupHost and general toasts appear at the top, while task action popups (Accept, Start Work, Hold) appear in the middle of the screen',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => NotificationPopupHost(
          child: WebSuccessToastHost(child: child ?? const SizedBox.shrink()),
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                TextButton(
                  onPressed: () => showSuccessToast(
                    context,
                    'Company created successfully.',
                  ),
                  child: const Text('General Toast'),
                ),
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
                    () async {},
                    success: 'Task put on hold',
                  ),
                  child: const Text('Hold Action'),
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

    // 1. Incoming notifications appear at the top of the screen.
    showNotificationPopup(
      title: 'New Task Assigned',
      body: 'Compressor check required',
      duration: const Duration(seconds: 10),
    );
    await tester.pump();
    final notifCard = find.byKey(const ValueKey('notification-popup-card'));
    expect(notifCard, findsOneWidget);
    expect(tester.getTopLeft(notifCard).dy, lessThan(120));
    dismissNotificationPopup();
    await tester.pump();

    // 2. General non-task toast appears at the top of the screen.
    await tester.tap(find.text('General Toast'));
    await tester.pump();
    final topBanner = find.byKey(const ValueKey('top-toast-banner'));
    expect(topBanner, findsOneWidget);
    expect(find.byKey(const ValueKey('center-action-popup')), findsNothing);
    expect(tester.getTopLeft(topBanner).dy, lessThan(120));
    dismissSuccessToast();
    await tester.pump();

    // 3. Task Accept popup appears in the middle of the screen.
    await tester.tap(find.text('Accept Action'));
    await tester.pumpAndSettle();
    final popupFinder = find.byKey(const ValueKey('center-action-popup'));
    expect(popupFinder, findsOneWidget);
    expect(find.text('You accepted "Compressor Fault"'), findsOneWidget);
    final acceptCenter = tester.getCenter(popupFinder);
    expect((acceptCenter.dx - 640).abs(), lessThan(1.0));
    expect((acceptCenter.dy - 400).abs(), lessThan(1.0));

    await tester.tap(find.text('OK'));
    await tester.pump();
    expect(popupFinder, findsNothing);

    // 4. Task Start Work popup appears in the middle of the screen & auto-dismisses.
    await tester.tap(find.text('Start Work Action'));
    await tester.pumpAndSettle();
    expect(popupFinder, findsOneWidget);
    expect(find.text('Work started on "Compressor Fault"'), findsOneWidget);
    final startCenter = tester.getCenter(popupFinder);
    expect((startCenter.dx - 640).abs(), lessThan(1.0));
    expect((startCenter.dy - 400).abs(), lessThan(1.0));
    await tester.pump(const Duration(seconds: 4));
    expect(popupFinder, findsNothing);

    // 5. Task Hold popup appears in the middle of the screen.
    await tester.tap(find.text('Hold Action'));
    await tester.pumpAndSettle();
    expect(popupFinder, findsOneWidget);
    expect(find.text('Task put on hold'), findsOneWidget);
    final holdCenter = tester.getCenter(popupFinder);
    expect((holdCenter.dx - 640).abs(), lessThan(1.0));
    expect((holdCenter.dy - 400).abs(), lessThan(1.0));
    await tester.tap(find.text('OK'));
    await tester.pump();

    // 6. Failed task action popup also appears centered.
    await tester.tap(find.text('Fail Action'));
    await tester.pumpAndSettle();
    expect(popupFinder, findsOneWidget);
    expect(find.textContaining('Permission denied'), findsOneWidget);
    final errCenter = tester.getCenter(popupFinder);
    expect((errCenter.dx - 640).abs(), lessThan(1.0));
    expect((errCenter.dy - 400).abs(), lessThan(1.0));
    await tester.tap(find.text('OK'));
    await tester.pump();
  });
}
