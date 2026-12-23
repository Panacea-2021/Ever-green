import 'dart:convert';

import 'package:evergreen/core/config/environment_config.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:evergreen/features/tasks/presentation/widgets/task_action_handler.dart';
import 'package:evergreen/features/tasks/presentation/widgets/task_workflow.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:evergreen/shared/widgets/uploaded_image_preview.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

// Valid 1x1 transparent PNG bytes so Image.memory renders cleanly in tests.
final _pngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

void main() {
  setUpAll(() => EnvironmentConfig.initialize(Environment.dev));

  testWidgets(
      'Complete work Add screenshot offers Camera (Take Photo) and Gallery options and stages captured photo',
      (tester) async {
    final sourcesPicked = <ImageSource>[];
    final task = TaskItem(
      id: '5',
      title: 'Toaster Inspection',
      equipment: 'Toaster',
      companyName: 'Evergreen',
      ticketNo: 'EG-5',
      status: TaskStatus.inProgress,
      createdAt: DateTime(2026, 12, 17),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.technician),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => Center(
                child: ElevatedButton(
                  onPressed: () => TaskActionHandler(
                    context,
                    ref,
                    imagePickerOverride: (source) async {
                      sourcesPicked.add(source);
                      return XFile.fromData(
                        _pngBytes,
                        mimeType: 'image/png',
                        name: '${source.name}_photo.png',
                      );
                    },
                  ).run(task, TaskAction.complete),
                  child: const Text('Complete Work'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Complete Work'));
    await tester.pumpAndSettle();

    expect(TaskAction.addScreenshot.label, 'Add Image');
    expect(find.text('Complete work'), findsOneWidget);
    expect(find.text('0 image(s) attached'), findsOneWidget);

    // Tap Add -> should offer both Take Photo (camera) and Choose from Gallery.
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(find.text('Upload Image'), findsOneWidget);
    expect(find.text('Choose from Gallery'), findsOneWidget);
    expect(find.text('Take Photo'), findsOneWidget);

    // Pick Take Photo (camera) -> confirmation popup shows Add Image.
    await tester.tap(find.text('Take Photo'));
    await tester.pumpAndSettle();

    expect(sourcesPicked, [ImageSource.camera]);
    expect(find.text('Add Image'), findsOneWidget);
    expect(find.text('Upload'), findsOneWidget);

    await tester.tap(find.text('Upload'));
    await tester.pumpAndSettle();

    expect(find.text('1 image(s) attached'), findsOneWidget);
    expect(find.byType(RemovableImageThumb), findsOneWidget);

    // Also allow Choose from Gallery.
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose from Gallery'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Upload'));
    await tester.pumpAndSettle();

    expect(sourcesPicked, [ImageSource.camera, ImageSource.gallery]);
    expect(find.text('2 image(s) attached'), findsOneWidget);
    expect(find.byType(RemovableImageThumb), findsNWidgets(2));

    // Preview popup for attached image uses Image title, not Screenshot.
    await tester.tap(find.byType(RemovableImageThumb).first);
    await tester.pumpAndSettle();
    expect(find.text('Image 1'), findsOneWidget);
  });

  testWidgets(
      'Complete work shows inline Please enter description error when submitting empty description',
      (tester) async {
    final task = TaskItem(
      id: '6',
      title: 'Freezer Check',
      equipment: 'Freezer',
      companyName: 'Evergreen',
      ticketNo: 'EG-6',
      status: TaskStatus.inProgress,
      createdAt: DateTime(2026, 12, 18),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.technician),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => Center(
                child: ElevatedButton(
                  onPressed: () =>
                      TaskActionHandler(context, ref).run(task, TaskAction.complete),
                  child: const Text('Complete Work'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Complete Work'));
    await tester.pumpAndSettle();

    // Submitting with blank / whitespace description keeps sheet open and shows error inline.
    await tester.enterText(
      find.byKey(const Key('completeWorkDescriptionField')),
      '   ',
    );
    await tester.tap(find.text('Submit & Close'));
    await tester.pumpAndSettle();

    expect(find.text('Complete work'), findsOneWidget);
    expect(find.text('Please enter description'), findsOneWidget);

    // Entering valid text clears the inline validation error.
    await tester.enterText(
      find.byKey(const Key('completeWorkDescriptionField')),
      'Replaced compressor relay',
    );
    await tester.pumpAndSettle();

    expect(find.text('Please enter description'), findsNothing);
  });
}
