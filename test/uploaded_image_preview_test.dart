import 'dart:typed_data';

import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/features/amcs/presentation/screens/add_task_screen.dart';
import 'package:evergreen/features/amcs/presentation/screens/create_amc_screen.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/tasks/data/task_provider.dart';
import 'package:evergreen/features/tasks/presentation/screens/create_individual_task_screen.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:evergreen/shared/widgets/uploaded_image_preview.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

void main() {
  testWidgets(
      'RemovableImageThumb renders top-right cross and preview popup Remove Image works',
      (tester) async {
    var removedCount = 0;
    final sample = XFile('/tmp/nonexistent-sample.png', name: 'sample.png');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: RemovableImageThumb(
                file: sample,
                size: 84,
                removeButtonKey: const ValueKey('test-cross'),
                onTap: () => showUploadedImagePreviewDialog(
                  context,
                  file: sample,
                  title: 'Preview Photo',
                  onRemove: () => removedCount++,
                ),
                onRemove: () => removedCount++,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Cross symbol is positioned at top-right of the thumbnail.
    final thumbRect = tester.getRect(find.byType(RemovableImageThumb));
    final crossRect = tester.getRect(find.byKey(const ValueKey('test-cross')));
    expect(crossRect.top, lessThanOrEqualTo(thumbRect.top));
    expect(crossRect.right, greaterThanOrEqualTo(thumbRect.right));
    expect(find.byIcon(Icons.close), findsOneWidget);

    // Tapping the image opens the compact preview popup containing Remove Image.
    await tester.tap(find.byType(ClipRRect));
    await tester.pumpAndSettle();

    expect(find.text('Preview Photo'), findsOneWidget);
    final dialogCard = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(Material),
    );
    expect(tester.getSize(dialogCard.first).width, lessThanOrEqualTo(350));
    expect(
      find.byKey(const ValueKey('popup-remove-image-button')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('popup-remove-image-button')));
    await tester.pumpAndSettle();
    expect(removedCount, 1);

    // Tapping the top-right cross removes the image directly.
    await tester.tap(find.byKey(const ValueKey('test-cross')));
    await tester.pump();
    expect(removedCount, 2);
  });

  testWidgets(
      'CreateAmcScreen edit mode displays cross on uploaded logo and Remove Image in popup',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const company = Company(
      id: 55,
      name: 'Acme Cooling',
      branchName: 'Hyderabad',
      gstNumber: '29ABCDE1234F1Z5',
      location: 'Hitech City',
      imageUrl: 'https://example.com/logo.png',
      raw: {'logo': 'https://example.com/logo.png'},
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
        ],
        child: const MaterialApp(
          home: CreateAmcScreen(
            editCompany: {'company': company},
            isWebOverride: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Cross button is shown on top of the uploaded company image.
    final crossFinder = find.byKey(const ValueKey('company-image-remove-cross'));
    expect(crossFinder, findsOneWidget);

    // Opening the upload popup shows options without a Remove Image button;
    // the top-right cross on the image handles direct removal cleanly.
    await tester.ensureVisible(find.byType(RemovableImageThumb));
    await tester.tap(find.text('Image Selected'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('picker-remove-image-option')),
      findsNothing,
    );
    await tester.tap(find.byType(ModalBarrier).last);
    await tester.pumpAndSettle();

    await tester.tap(crossFinder);
    await tester.pumpAndSettle();

    // After removing via cross, the cross disappears and upload prompt returns.
    expect(crossFinder, findsNothing);
    expect(find.text('Please upload Company image here'), findsOneWidget);
  });

  testWidgets(
      'showImageUploadDialog renders compact Choose from Gallery and Take Photo without Remove Image',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    var galleryTapped = false;
    var cameraTapped = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => showImageUploadDialog(
                  context,
                  onGallery: () => galleryTapped = true,
                  onCamera: () => cameraTapped = true,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Upload Image'), findsOneWidget);
    expect(find.text('Choose from Gallery'), findsOneWidget);
    expect(find.text('Take Photo'), findsOneWidget);
    expect(find.text('Remove Image'), findsNothing);

    final dialogCard = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(Material),
    );
    expect(tester.getSize(dialogCard.first).width, lessThanOrEqualTo(350));

    await tester.tap(find.text('Choose from Gallery'));
    await tester.pumpAndSettle();
    expect(galleryTapped, isTrue);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take Photo'));
    await tester.pumpAndSettle();
    expect(cameraTapped, isTrue);
  });

  test('validateUploadImageSize accepts <= 5 MB and rejects > 5 MB', () async {
    final exactFiveMb = XFile.fromData(
      Uint8List(maxUploadImageBytes),
      name: 'exact.png',
    );
    await expectLater(validateUploadImageSize(exactFiveMb), completes);

    final oversized = XFile.fromData(
      Uint8List(maxUploadImageBytes + 1),
      name: 'too_big.png',
    );
    await expectLater(
      validateUploadImageSize(oversized),
      throwsA(
        isA<RepositoryException>().having(
          (e) => e.message,
          'message',
          imageSizeLimitMessage,
        ),
      ),
    );
  });

  testWidgets('AddTaskScreen rejects images larger than 5 MB and shows error',
      (tester) async {
    final oversized = XFile.fromData(
      Uint8List(maxUploadImageBytes + 1024),
      name: 'big.jpg',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.manager),
          companiesProvider.overrideWith((ref) async => const []),
          issueTypesProvider.overrideWith((ref) async => const []),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AddTaskScreen(
            companyId: 'new',
            isWebOverride: false,
            imagePickerOverride: (_) async => oversized,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Attach Images'));
    await tester.tap(find.textContaining('Jpg,Png upto 5MB'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gallery'));
    await tester.pumpAndSettle();

    expect(find.text(imageSizeLimitMessage), findsOneWidget);
    expect(find.text('1/3 images • Jpg,Png upto 5MB'), findsNothing);
  });

  testWidgets('CreateIndividualTaskScreen rejects images larger than 5 MB',
      (tester) async {
    final oversized = XFile.fromData(
      Uint8List(maxUploadImageBytes + 1024),
      name: 'big.jpg',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.manager),
          issueTypesProvider.overrideWith((ref) async => const []),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CreateIndividualTaskScreen(
            imagePickerOverride: (_) async => oversized,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.textContaining('Jpg,Png upto 5MB'));
    await tester.tap(find.textContaining('Jpg,Png upto 5MB'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gallery'));
    await tester.pumpAndSettle();

    expect(find.text(imageSizeLimitMessage), findsOneWidget);
    expect(find.text('1/3 images • Jpg,Png upto 5MB'), findsNothing);
  });
}
