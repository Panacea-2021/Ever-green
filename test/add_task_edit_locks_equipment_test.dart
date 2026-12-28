import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart' as backend;
import 'package:evergreen/features/amcs/presentation/screens/add_task_screen.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/tasks/data/task_provider.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:evergreen/web/widgets/web_header_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingTaskActions extends TaskActions {
  _RecordingTaskActions(super.ref);

  int? updatedEquipmentId;
  String? updatedName;
  int updateCalls = 0;

  @override
  Future<void> update(
    TaskItem t, {
    String? name,
    String? description,
    backend.IssueType? issueType,
    String? issueTypeName,
    int? equipmentId,
    String? location,
    String? branchName,
    TaskPriority? priority,
    DateTime? dueDate,
    String? companyName,
    String? contactName,
    String? contactPhone,
    String? address,
    List imageFiles = const [],
    List<String>? retainedImages,
  }) async {
    updateCalls++;
    updatedEquipmentId = equipmentId;
    updatedName = name;
  }
}

void main() {
  const company = backend.Company(
    id: 10,
    name: 'Acme Cold Storage',
    branchName: 'Hyderabad',
    serviceType: backend.CompanyServiceType.amc,
  );
  const equipment = backend.Equipment(
    id: 42,
    name: 'Walk-in Freezer',
    egSerialNumber: 'EG-42',
    companyId: 10,
  );
  const secondEquipment = backend.Equipment(
    id: 43,
    name: 'Blast Chiller',
    egSerialNumber: 'EG-43',
    companyId: 10,
  );

  final existingTask = TaskItem.fromService(
    backend.ServiceTask.fromJson({
      'id': 501,
      'status': 'open',
      'updated_at': '2026-10-03T12:00:00Z',
      'task': {
        'id': 50,
        'ticket_no': 'EG-50',
        'name': 'Freezer coil frost',
        'description': 'Heavy ice buildup',
        'call_type': 'breakdown',
        'priority': 'high',
        'approval': 'approved',
        'company_link': 10,
        'equipment_link': 42,
        'equipment': {
          'id': 42,
          'name': 'Walk-in Freezer',
          'eg_serial_number': 'EG-42',
          'company_link': 10,
        },
        'issue_type': {'id': 7, 'name': 'Cooling'},
        'created_at': '2026-10-01T10:00:00Z',
      },
    }),
  );

  for (final isWeb in const [false, true]) {
    final surface = isWeb ? 'web' : 'mobile';

    testWidgets(
        'AddTaskScreen ($surface) locks Equipment field in edit mode and keeps original equipment on Save',
        (tester) async {
      tester.view.physicalSize =
          isWeb ? const Size(1280, 1200) : const Size(430, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      late _RecordingTaskActions actions;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
            currentUserProvider.overrideWithValue(
              const User(
                id: '1',
                name: 'Admin',
                email: 'admin@test.com',
                role: UserRole.superAdmin,
              ),
            ),
            companiesProvider.overrideWith((ref) async => const [company]),
            equipmentsProvider(10).overrideWith(
              (ref) async => const [equipment, secondEquipment],
            ),
            issueTypesProvider.overrideWith(
              (ref) async => const [backend.IssueType(id: 7, name: 'Cooling')],
            ),
            taskItemsProvider.overrideWithValue(AsyncData([existingTask])),
            taskActionsProvider.overrideWith((ref) {
              actions = _RecordingTaskActions(ref);
              return actions;
            }),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: AddTaskScreen(
              companyId: '',
              isEdit: true,
              editTask: {'taskId': existingTask.id},
              isWebOverride: isWeb,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final equipmentField = find.byKey(const ValueKey('task-equipment-field'));
      expect(equipmentField, findsOneWidget);
      expect(
        find.descendant(
          of: equipmentField,
          matching: find.text('Walk-in Freezer (EG-42)'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: equipmentField,
          matching: find.byIcon(Icons.lock_outline),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: equipmentField,
          matching: find.byIcon(Icons.chevron_right),
        ),
        findsNothing,
      );

      // Tapping the locked equipment field does not open the equipment picker.
      await tester.ensureVisible(equipmentField);
      await tester.tap(equipmentField);
      await tester.pumpAndSettle();
      expect(find.text('Blast Chiller'), findsNothing);
      expect(find.text('Walk-in Freezer (EG-42)'), findsOneWidget);

      // Update subject and save: equipmentId remains unchanged (42).
      final subjectField = find.widgetWithText(TextField, 'Freezer coil frost');
      await tester.ensureVisible(subjectField);
      await tester.enterText(subjectField, 'Updated coil defrost');
      await tester.pump();

      if (isWeb) {
        final container = ProviderScope.containerOf(
          tester.element(equipmentField),
        );
        final updateAction = container
            .read(webHeaderActionsProvider)
            .actions
            .firstWhere((a) => a.label == 'Update');
        updateAction.onPressed();
        await tester.pumpAndSettle();
      } else {
        final saveButton = find.text('Save');
        await tester.ensureVisible(saveButton);
        await tester.tap(saveButton);
        await tester.pumpAndSettle();
      }

      expect(actions.updateCalls, 1);
      expect(actions.updatedName, 'Updated coil defrost');
      expect(actions.updatedEquipmentId, 42);
    });

    testWidgets(
        'AddTaskScreen ($surface) allows picking Equipment when creating a new task',
        (tester) async {
      tester.view.physicalSize =
          isWeb ? const Size(1280, 1200) : const Size(430, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
            currentUserProvider.overrideWithValue(
              const User(
                id: '1',
                name: 'Admin',
                email: 'admin@test.com',
                role: UserRole.superAdmin,
              ),
            ),
            companiesProvider.overrideWith((ref) async => const [company]),
            equipmentsProvider(10).overrideWith(
              (ref) async => const [equipment, secondEquipment],
            ),
            issueTypesProvider.overrideWith(
              (ref) async => const [backend.IssueType(id: 7, name: 'Cooling')],
            ),
            tasksProvider.overrideWith((ref) async => const []),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: AddTaskScreen(
              companyId: '10',
              companyName: 'Acme Cold Storage',
              isEdit: false,
              isWebOverride: isWeb,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final equipmentField = find.byKey(const ValueKey('task-equipment-field'));
      expect(equipmentField, findsOneWidget);
      expect(
        find.descendant(
          of: equipmentField,
          matching: find.byIcon(Icons.chevron_right),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: equipmentField,
          matching: find.byIcon(Icons.lock_outline),
        ),
        findsNothing,
      );
    });
  }
}
