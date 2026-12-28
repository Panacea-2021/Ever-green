import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart' as backend;
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/branches/data/branch_provider.dart';
import 'package:evergreen/features/branches/domain/branch.dart';
import 'package:evergreen/features/dashboard/data/analytics_history_provider.dart';
import 'package:evergreen/features/dashboard/presentation/screens/home_screen.dart';
import 'package:evergreen/features/notifications/data/notifications_provider.dart';
import 'package:evergreen/features/tasks/data/task_provider.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:evergreen/web/screens/web_dashboard_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

backend.ServiceTask _companyTask({
  required int id,
  required String status,
  int clientId = 1,
  int? companyId,
  String? companyName,
  bool isIndividual = false,
  bool deleted = false,
}) {
  return backend.ServiceTask.fromJson({
    'id': id,
    'ticket_no': 'EG-000$id',
    'name': 'Company Task $id',
    'status': status,
    if (isIndividual && companyId != null) 'company_link': companyId,
    if (companyName != null) 'company_name': companyName,
    if (deleted) 'deleted_at': '2026-12-18T10:00:00Z',
    'created_at': '2026-12-18T10:00:00Z',
    'client': {'id': clientId, 'name': 'User $clientId', 'phone': '9000000001'},
    if (!isIndividual)
      'equipment': {
        'id': 100 + id,
        'name': 'Chiller $id',
        'eg_serial_number': 'EG-EQ-$id',
        if (companyId != null) 'company_link': companyId,
        if (companyId != null)
          'company': {
            'id': companyId,
            'name': companyName ?? 'Acme Corp',
            'branch_name': 'Hyderabad',
          },
      },
  });
}

void main() {
  const pocUser = User(
    id: '25',
    email: 'poc@acme.com',
    name: 'Acme POC',
    role: UserRole.client,
    companies: [
      UserCompany(id: 5, name: 'Acme Corp', branchName: 'Hyderabad'),
    ],
  );

  List<backend.ServiceTask> mixedTasks() => [
        // Own POC task (clientId=25)
        _companyTask(id: 1, status: 'open', clientId: 25, companyId: 5),
        // Company task raised by Company Manager (clientId=10)
        _companyTask(id: 2, status: 'in_progress', clientId: 10, companyId: 5),
        // Company task raised by Super Admin (clientId=1)
        _companyTask(id: 3, status: 'completed', clientId: 1, companyId: 5),
        // Company task without equipment link, matched via direct company_link
        _companyTask(
          id: 4,
          status: 'hold',
          clientId: 2,
          companyId: 5,
          isIndividual: true,
        ),
        // Individual task matched via company_name
        _companyTask(
          id: 5,
          status: 'closed',
          clientId: 2,
          companyName: 'Acme Corp - Hyderabad',
          isIndividual: true,
        ),
        // Other company's task — must remain excluded
        _companyTask(id: 6, status: 'open', clientId: 99, companyId: 88, companyName: 'Other Co'),
        // Soft-deleted task of Acme Corp — excluded on mobile dashboard/board
        _companyTask(
          id: 7,
          status: 'open',
          clientId: 10,
          companyId: 5,
          deleted: true,
        ),
      ];

  test('scopeTasksForUserBoard reflects all company tasks for POC on both web and mobile', () {
    final items = mixedTasks().map(TaskItem.fromService).toList();

    final webScoped = scopeTasksForUserBoard(
      items,
      user: pocUser,
      role: UserRole.client,
      isWeb: true,
    );
    expect(webScoped.map((t) => t.taskId), containsAll([1, 2, 3, 4, 5]));
    expect(webScoped.map((t) => t.taskId), isNot(contains(6)));

    final mobileScoped = scopeTasksForUserBoard(
      items,
      user: pocUser,
      role: UserRole.client,
      isWeb: false,
    );
    expect(mobileScoped.map((t) => t.taskId), [1, 2, 3, 4, 5]);
    expect(mobileScoped.map((t) => t.taskId), isNot(contains(6)));
    expect(mobileScoped.map((t) => t.taskId), isNot(contains(7)));
  });

  testWidgets('WebDashboardScreen reflects POC company tasks created by managers/admins', (tester) async {
    tester.view.physicalSize = const Size(1440, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.client),
          currentUserProvider.overrideWithValue(pocUser),
          tasksProvider.overrideWith((ref) async => mixedTasks()),
          branchesProvider.overrideWith(
            (ref) async => const [Branch(id: 1, name: 'Hyderabad', isActive: true)],
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: WebDashboardScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Open includes task 1 (and task 7 on web unless filtered by backend, while
    // tasks 2=In Progress, 3=Completed, 4=Hold, 5=Confirmed were raised by
    // Company Manager / Admin and MUST all be 1 each!).
    for (final label in ['Open', 'In Progress', 'Hold', 'Completed', 'Confirmed']) {
      final legend = find.byKey(ValueKey('web-dashboard-status-$label'));
      expect(legend, findsOneWidget);
      if (label != 'Open') {
        expect(
          find.descendant(of: legend, matching: find.text('1')),
          findsOneWidget,
          reason: '$label count should be 1 from company task',
        );
      }
    }
  });

  testWidgets('HomeScreen (mobile) reflects POC company tasks in dashboard counts', (tester) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.client),
          currentUserProvider.overrideWithValue(pocUser),
          tasksProvider.overrideWith((ref) async => mixedTasks()),
          branchesProvider.overrideWith(
            (ref) async => const [Branch(id: 1, name: 'Hyderabad', isActive: true)],
          ),
          unreadNotificationsCountProvider.overrideWith((ref) async => 0),
          analyticsHistoryProvider.overrideWith((ref) async => const []),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: HomeScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 5 non-deleted company tasks total (1 Open, 1 In Progress, 1 Hold,
    // 1 Completed, 1 Confirmed) across POC + Manager + Admin.
    expect(find.text('My Service Tasks'), findsOneWidget);
    expect(find.text('1 open task'), findsOneWidget);
    expect(find.text('My Tasks'), findsOneWidget);
    expect(find.text('5'), findsWidgets);
  });
}
