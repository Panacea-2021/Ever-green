import 'dart:typed_data';

import 'package:evergreen/core/config/environment_config.dart';
import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/features/amcs/presentation/screens/add_equipment_screen.dart';
import 'package:evergreen/features/amcs/presentation/screens/create_amc_screen.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/free_estimates/data/free_estimates_repository.dart';
import 'package:evergreen/features/landing/presentation/widgets/get_estimate_dialog.dart';
import 'package:evergreen/features/profile/presentation/screens/edit_profile_screen.dart';
import 'package:evergreen/features/profile/presentation/screens/profile_screen.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:evergreen/features/tasks/presentation/widgets/task_action_handler.dart';
import 'package:evergreen/features/tasks/presentation/widgets/task_workflow.dart';
import 'package:evergreen/features/users/data/user_provider.dart';
import 'package:evergreen/features/users/presentation/screens/add_user_screen.dart';
import 'package:evergreen/features/users/presentation/widgets/edit_user_dialog.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

class _StubFreeEstimatesRepository extends FreeEstimatesRepository {
  @override
  Future<List<Map<String, dynamic>>> fetchEquipment() async => const [
        {'id': 1, 'name': 'Walk-in Cooler'},
      ];

  @override
  Future<List<dynamic>> fetchServices() async => const ['Repair'];
}

XFile _oversizedXFile([String name = 'oversized.png']) => XFile.fromData(
      Uint8List(maxUploadImageBytes + 1024),
      mimeType: 'image/png',
      name: name,
    );

class _ThrowingLengthOversizedXFile extends XFile {
  _ThrowingLengthOversizedXFile() : super('missing_path.png');

  @override
  Future<int> length() => Future<int>.error(Exception('length unavailable'));

  @override
  Future<Uint8List> readAsBytes() async => Uint8List(maxUploadImageBytes + 512);
}

void main() {
  setUpAll(() => EnvironmentConfig.initialize(Environment.dev));

  test('validateUploadPlatformFileSize accepts <= 5 MB and rejects > 5 MB',
      () async {
    final valid = PlatformFile(
      name: 'exact.png',
      size: maxUploadImageBytes,
      bytes: Uint8List(maxUploadImageBytes),
    );
    await expectLater(validateUploadPlatformFileSize(valid), completes);

    final oversizedBySize = PlatformFile(
      name: 'big_size.png',
      size: maxUploadImageBytes + 1,
    );
    await expectLater(
      validateUploadPlatformFileSize(oversizedBySize),
      throwsA(
        isA<RepositoryException>().having(
          (e) => e.message,
          'message',
          imageSizeLimitMessage,
        ),
      ),
    );

    final oversizedByBytes = PlatformFile(
      name: 'big_bytes.png',
      size: 0,
      bytes: Uint8List(maxUploadImageBytes + 1),
    );
    await expectLater(
      validateUploadPlatformFileSize(oversizedByBytes),
      throwsA(
        isA<RepositoryException>().having(
          (e) => e.message,
          'message',
          imageSizeLimitMessage,
        ),
      ),
    );
  });

  test('FreeEstimatesRepository.submit rejects photos larger than 5 MB',
      () async {
    final repo = FreeEstimatesRepository();
    final oversized = PlatformFile(
      name: 'too_big.jpg',
      size: maxUploadImageBytes + 512,
      bytes: Uint8List(maxUploadImageBytes + 512),
    );

    await expectLater(
      repo.submit(
        equipmentId: 1,
        service: 'Repair',
        problemDescription: 'Compressor noise',
        customerName: 'Sam',
        phoneNumber: '9876543210',
        photos: [oversized],
      ),
      throwsA(
        isA<RepositoryException>().having(
          (e) => e.message,
          'message',
          imageSizeLimitMessage,
        ),
      ),
    );
  });

  testWidgets(
      'GetEstimateDialog rejects > 5 MB photos and retains <= 5 MB photos',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final validPhoto = PlatformFile(
      name: 'ok.jpg',
      size: 1024,
      bytes: Uint8List(1024),
    );
    final oversizedPhoto = PlatformFile(
      name: 'huge.png',
      size: maxUploadImageBytes + 1024,
      bytes: Uint8List(maxUploadImageBytes + 1024),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          freeEstimatesRepositoryProvider
              .overrideWithValue(_StubFreeEstimatesRepository()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showGetEstimateDialog(
                  context,
                  pickPhotosOverride: () async => [validPhoto, oversizedPhoto],
                ),
                child: const Text('Open Estimate'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Estimate'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Choose Photos'));
    await tester.tap(find.text('Choose Photos'));
    await tester.pumpAndSettle();

    expect(find.text(imageSizeLimitMessage), findsOneWidget);
    expect(find.text('ok.jpg'), findsOneWidget);
    expect(find.text('huge.png'), findsNothing);
  });

  for (final role in [
    UserRole.superAdmin,
    UserRole.manager,
    UserRole.technician,
    UserRole.clientAdmin,
  ]) {
    testWidgets(
        'ProfileScreen rejects > 5 MB photo before preview for ${role.name}',
        (tester) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final user = User(
        id: '10',
        email: 'user@evergreen.test',
        name: 'Test User',
        phone: '9876543210',
        role: role,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(user),
            currentUserRoleProvider.overrideWithValue(role),
          ],
          child: MaterialApp(
            home: ProfileScreen(
              imagePickerOverride: (_) async => _oversizedXFile(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add Photo'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Choose from Gallery'));
      await tester.pumpAndSettle();

      expect(find.text('Preview Profile Photo'), findsNothing);
      expect(find.text(imageSizeLimitMessage), findsOneWidget);
    });
  }

  testWidgets('EditProfileScreen rejects > 5 MB photo on pick', (tester) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const user = User(
      id: '22',
      email: 'tech@evergreen.test',
      name: 'Tech User',
      phone: '9876543210',
      role: UserRole.technician,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(user),
          currentUserRoleProvider.overrideWithValue(UserRole.technician),
        ],
        child: MaterialApp(
          home: EditProfileScreen(
            imagePickerOverride: (_) async => _oversizedXFile(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Change Photo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose from Gallery'));
    await tester.pumpAndSettle();

    expect(find.text(imageSizeLimitMessage), findsOneWidget);
  });

  for (final isWeb in [false, true]) {
    testWidgets(
        'CreateAmcScreen rejects > 5 MB company image (web=$isWeb)',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
            companiesProvider.overrideWith((ref) async => const []),
            usersListProvider.overrideWith((ref) async => const []),
          ],
          child: MaterialApp(
            home: CreateAmcScreen(
              isWebOverride: isWeb,
              imagePickerOverride: (_) async => _oversizedXFile('logo_big.png'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Please upload Company image here'));
      await tester.tap(find.text('Please upload Company image here'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Choose from Gallery'));
      await tester.pumpAndSettle();

      expect(find.text(imageSizeLimitMessage), findsWidgets);
      expect(find.text('Image Selected'), findsNothing);
    });
  }

  testWidgets('AddEquipmentScreen rejects > 5 MB image for manager login',
      (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.manager),
          serviceTypesProvider.overrideWith((ref) async => const []),
          companiesProvider.overrideWith((ref) async => const []),
        ],
        child: MaterialApp(
          home: AddEquipmentScreen(
            companyId: '3',
            imagePickerOverride: (_) async => _oversizedXFile('equip_big.png'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Jpg,Png upto 5MB'));
    await tester.tap(find.text('Jpg,Png upto 5MB'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gallery'));
    await tester.pumpAndSettle();

    expect(find.text(imageSizeLimitMessage), findsOneWidget);
  });

  testWidgets(
      'TaskActionHandler rejects > 5 MB image during Complete Work for technician',
      (tester) async {
    final task = TaskItem(
      id: '9',
      title: 'Chiller Repair',
      equipment: 'Chiller',
      companyName: 'Evergreen',
      ticketNo: 'EG-00009',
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
                  onPressed: () => TaskActionHandler(
                    context,
                    ref,
                    imagePickerOverride: (_) async => _oversizedXFile(),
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

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose from Gallery'));
    await tester.pumpAndSettle();

    expect(find.text(imageSizeLimitMessage), findsOneWidget);
    expect(find.text('0 image(s) attached'), findsOneWidget);
  });

  test('validateUploadImageSize falls back to readAsBytes when length() throws',
      () async {
    await expectLater(
      validateUploadImageSize(_ThrowingLengthOversizedXFile()),
      throwsA(
        isA<RepositoryException>().having(
          (e) => e.message,
          'message',
          imageSizeLimitMessage,
        ),
      ),
    );
  });

  for (final isWeb in [false, true]) {
    testWidgets(
        'AddUserScreen rejects > 5 MB profile photo on pick (web=$isWeb)',
        (tester) async {
      tester.view.physicalSize =
          isWeb ? const Size(1280, 1000) : const Size(600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
            companiesProvider.overrideWith((ref) async => const []),
            usersListProvider.overrideWith((ref) async => const []),
          ],
          child: MaterialApp(
            home: AddUserScreen(
              isWebOverride: isWeb,
              imagePickerOverride: (_) async => _oversizedXFile('avatar_big.png'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final avatarBtn = find.byIcon(Icons.camera_alt).first;
      await tester.ensureVisible(avatarBtn);
      await tester.tap(avatarBtn);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Choose from gallery'));
      await tester.pumpAndSettle();

      expect(find.text(imageSizeLimitMessage), findsWidgets);
      expect(find.text('Change photo'), findsNothing);
      expect(find.text('Add profile picture'), findsOneWidget);
    });
  }

  testWidgets('EditUserDialog rejects > 5 MB profile photo on pick',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EditUserDialog(
            userName: 'Priya',
            initialPhone: '9876543210',
            initialEmail: 'priya@evergreen.test',
            initialRole: UserRole.clientAdmin,
            roleChoices: const [UserRole.clientAdmin],
            companies: const [],
            initialCompanyIds: const {},
            imagePickerOverride: (_) async => _oversizedXFile('edit_big.png'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final avatarBtn = find.byIcon(Icons.camera_alt).first;
    await tester.ensureVisible(avatarBtn);
    await tester.tap(avatarBtn);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose from gallery'));
    await tester.pumpAndSettle();

    expect(find.text(imageSizeLimitMessage), findsOneWidget);
    expect(find.text('Change photo'), findsNothing);
    expect(find.text('Add profile picture'), findsOneWidget);
  });
}
