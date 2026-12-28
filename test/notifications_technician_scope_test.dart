import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/notifications/data/notifications_provider.dart';
import 'package:evergreen/features/notifications/presentation/screens/notifications_screen.dart';
import 'package:evergreen/features/tasks/data/task_provider.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeNotificationsRepo implements NotificationsRepository {
  _FakeNotificationsRepo(this.items);

  final List<NotificationEntry> items;

  @override
  Future<(List<NotificationEntry>, bool, int?)> getPage(int page) async =>
      (List.of(items), false, items.length);

  @override
  Future<int> getUnreadCount() async =>
      items.where((e) => !e.notification.isRead).length;

  @override
  Future<void> markRead({List<int>? ids}) async {}
}

const _ravi = User(
  id: '7',
  email: 'ravi@example.com',
  name: 'Ravi Kumar',
  role: UserRole.technician,
  phone: '9876543210',
  location: 'Bengaluru',
);

const _manager = User(
  id: '2',
  email: 'mgr@example.com',
  name: 'Ananya',
  role: UserRole.manager,
  phone: '9876543211',
  location: 'Bengaluru',
);

void main() {
  test('NotificationEntry.fromJson extracts engineerId and acceptedBy', () {
    final fromAssigned = NotificationEntry.fromJson({
      'id': 1,
      'title': 'Task Assigned',
      'description': 'Ticket #101 assigned',
      'task_link': 101,
      'assigned_to': {'id': 12, 'name': 'Suresh'},
    });
    expect(fromAssigned.engineerId, 12);
    expect(fromAssigned.acceptedBy, 'Suresh');

    final fromNestedTask = NotificationEntry.fromJson({
      'id': 2,
      'title': 'Task Assigned',
      'description': 'Ticket #102 assigned',
      'task': {
        'id': 102,
        'technician_link': 15,
        'technician': {'id': 15, 'name': 'Mahesh'},
      },
    });
    expect(fromNestedTask.engineerId, 15);
    expect(fromNestedTask.acceptedBy, 'Mahesh');
  });

  testWidgets(
      'technician notifications hide other engineers assignments and engineer badge',
      (tester) async {
    final entries = <NotificationEntry>[
      const NotificationEntry(
        AppNotification(
          id: 1,
          title: 'Own Assigned Task',
          description: 'Task #101 assigned to Ravi Kumar',
          taskId: 101,
          isRead: false,
        ),
        acceptedBy: 'Ravi Kumar',
        engineerId: 7,
      ),
      const NotificationEntry(
        AppNotification(
          id: 2,
          title: 'Other Engineer By Id',
          description: 'Task #102 assigned to Suresh',
          taskId: 102,
          isRead: false,
        ),
        acceptedBy: 'Suresh',
        engineerId: 12,
      ),
      const NotificationEntry(
        AppNotification(
          id: 3,
          title: 'Other Engineer By Name',
          description: 'Task #103 accepted',
          taskId: 103,
          isRead: false,
        ),
        acceptedBy: 'Mahesh',
      ),
      const NotificationEntry(
        AppNotification(
          id: 4,
          title: 'Other Engineer By Task Ownership',
          description: 'Ticket #104 status updated',
          taskId: 104,
          isRead: false,
        ),
      ),
      const NotificationEntry(
        AppNotification(
          id: 5,
          title: 'Other Engineer By Description',
          description: 'Task #105 was assigned to Vikram for repair',
          taskId: 105,
          isRead: false,
        ),
      ),
      const NotificationEntry(
        AppNotification(
          id: 6,
          title: 'New Unassigned Ticket',
          description: 'Chiller issue raised at Acme',
          taskId: 106,
          isRead: true,
        ),
      ),
    ];

    final tasks = [
      const ServiceTask(
        id: 104,
        ticketNo: 'EG-00104',
        status: TaskStatus.inProgress,
        name: 'Task 104',
        technician: TaskPerson(id: 99, name: 'Other Tech'),
      ),
      const ServiceTask(
        id: 106,
        ticketNo: 'EG-00106',
        status: TaskStatus.open,
        name: 'Task 106',
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(_ravi),
          currentUserRoleProvider.overrideWithValue(UserRole.technician),
          notificationsRepositoryProvider
              .overrideWithValue(_FakeNotificationsRepo(entries)),
          unreadNotificationsCountProvider.overrideWith((ref) async => 5),
          tasksProvider.overrideWith((ref) async => tasks),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const NotificationsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Own Assigned Task'), findsOneWidget);
    expect(find.text('New Unassigned Ticket'), findsOneWidget);

    expect(find.text('Other Engineer By Id'), findsNothing);
    expect(find.text('Other Engineer By Name'), findsNothing);
    expect(find.text('Other Engineer By Task Ownership'), findsNothing);
    expect(find.text('Other Engineer By Description'), findsNothing);
    expect(find.textContaining('Service Engineer :'), findsNothing);
  });

  testWidgets(
      'manager notifications still display all notifications and engineer badges',
      (tester) async {
    final entries = <NotificationEntry>[
      const NotificationEntry(
        AppNotification(
          id: 1,
          title: 'Task Assigned to Ravi',
          description: 'Task #101 assigned',
          taskId: 101,
        ),
        acceptedBy: 'Ravi Kumar',
        engineerId: 7,
      ),
      const NotificationEntry(
        AppNotification(
          id: 2,
          title: 'Task Assigned to Suresh',
          description: 'Task #102 assigned',
          taskId: 102,
        ),
        acceptedBy: 'Suresh',
        engineerId: 12,
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(_manager),
          currentUserRoleProvider.overrideWithValue(UserRole.manager),
          notificationsRepositoryProvider
              .overrideWithValue(_FakeNotificationsRepo(entries)),
          unreadNotificationsCountProvider.overrideWith((ref) async => 2),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const NotificationsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Task Assigned to Ravi'), findsOneWidget);
    expect(find.text('Task Assigned to Suresh'), findsOneWidget);
    expect(find.text('Service Engineer : Ravi Kumar'), findsOneWidget);
    expect(find.text('Service Engineer : Suresh'), findsOneWidget);
  });
}
