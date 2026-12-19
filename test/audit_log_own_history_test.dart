import 'package:evergreen/features/audit/data/audit_log_provider.dart';
import 'package:evergreen/features/audit/domain/models/audit_log_entry.dart';
import 'package:evergreen/features/audit/presentation/screens/audit_log_screen.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _PagedAuditRepo implements AuditLogRepository {
  _PagedAuditRepo(this.pages);

  final Map<int, List<AuditLogEntry>> pages;
  final List<int> requestedPages = <int>[];

  @override
  Future<(List<AuditLogEntry>, int)> getPage(
    int page, {
    AuditEntity? entity,
    DateTime? dateFrom,
    DateTime? dateTo,
    String? search,
  }) async {
    requestedPages.add(page);
    final rows = pages[page] ?? const <AuditLogEntry>[];
    final total =
        pages.values.fold<int>(0, (sum, list) => sum + list.length);
    return (rows, total);
  }
}

void main() {
  test('AuditLogEntry.isOwnedByUser matches by id, phone, email, and name+role',
      () {
    const alice = User(
      id: '25',
      email: 'alice@evergreen.com',
      phone: '+919876543210',
      name: 'Alice',
      role: UserRole.manager,
    );

    final byId = AuditLogEntry.fromBackend({
      'id': '1',
      'actor_id': 25,
      'actor_name': 'Alice Old Name',
      'actor_role': 'eg_admin',
      'action': 'updated',
      'entity': 'task',
      'entity_name': 'Own by ID',
      'created_at': '2026-12-18T10:00:00Z',
    });
    final otherByIdSameName = AuditLogEntry.fromBackend({
      'id': '2',
      'actor_id': 99,
      'actor_name': 'Alice',
      'actor_role': 'eg_admin',
      'action': 'created',
      'entity': 'task',
      'entity_name': 'Other Alice',
      'created_at': '2026-12-18T10:00:00Z',
    });
    final byPhone = AuditLogEntry.fromBackend({
      'id': '3',
      'actor_name': 'Alice',
      'actor_phone': '9876543210',
      'actor_role': 'eg_admin',
      'action': 'created',
      'entity': 'user',
      'entity_name': 'Own by Phone',
      'created_at': '2026-12-18T10:00:00Z',
    });
    final otherByRole = AuditLogEntry(
      id: '4',
      actorName: 'Alice',
      actorRole: 'POC',
      action: AuditAction.created,
      entity: AuditEntity.task,
      entityName: 'Other Role Alice',
      timestamp: DateTime(2026, 12, 18),
    );

    expect(byId.isOwnedByUser(alice), isTrue);
    expect(otherByIdSameName.isOwnedByUser(alice), isFalse);
    expect(byPhone.isOwnedByUser(alice), isTrue);
    expect(otherByRole.isOwnedByUser(alice), isFalse);
    expect(byId.isOwnedByUser(null), isFalse);
  });

  test(
      'Company Manager does not see EG Manager logs even when target user_id/phone/email match Company Manager',
      () {
    const companyManager = User(
      id: '42',
      email: 'cm@client.com',
      phone: '9876501234',
      name: 'Ramesh CM',
      role: UserRole.clientAdmin,
    );

    final egManagerTargetingCm = AuditLogEntry.fromBackend({
      'id': '91',
      'actor_name': 'Ajay EG',
      'actor_role': 'eg_admin',
      'user_id': 42,
      'user_phone': '9876501234',
      'user_email': 'cm@client.com',
      'action': 'updated',
      'entity': 'user',
      'entity_name': 'Ramesh CM',
      'created_at': '2026-12-19T10:00:00Z',
    });

    final egManagerWithSameActorIdBug = AuditLogEntry.fromBackend({
      'id': '92',
      'actor_id': 42,
      'actor_name': 'Ajay EG',
      'actor_role': 'eg_admin',
      'action': 'created',
      'entity': 'task',
      'entity_name': 'Task for Client',
      'created_at': '2026-12-19T10:05:00Z',
    });

    final companyManagerOwn = AuditLogEntry.fromBackend({
      'id': '93',
      'actor_id': 42,
      'actor_name': 'Ramesh CM',
      'actor_role': 'client_admin',
      'action': 'created',
      'entity': 'task',
      'entity_name': 'Own CM Ticket',
      'created_at': '2026-12-19T10:10:00Z',
    });

    expect(egManagerTargetingCm.isOwnedByUser(companyManager), isFalse);
    expect(egManagerWithSameActorIdBug.isOwnedByUser(companyManager), isFalse);
    expect(companyManagerOwn.isOwnedByUser(companyManager), isTrue);
  });

  test(
      'EG Manager does not see Super Admin logs even when target/actor role fields vary',
      () {
    const egManager = User(
      id: '10',
      email: 'eg@evergreen.com',
      phone: '9876543210',
      name: 'Ajay EG',
      role: UserRole.manager,
    );

    final superAdminTargetUserRow = AuditLogEntry.fromBackend({
      'id': '201',
      'actor_name': 'Super Boss',
      'actor_role': 'eg_super_admin',
      'user_id': 10,
      'user_phone': '9876543210',
      'user_email': 'eg@evergreen.com',
      'action': 'updated',
      'entity': 'user',
      'entity_name': 'Ajay EG',
      'created_at': '2026-12-19T10:00:00Z',
    });

    final superAdminNestedRoleRow = AuditLogEntry.fromBackend({
      'id': '202',
      'actor': {
        'id': 1,
        'name': 'Super Boss',
        'role': 'eg_super_admin',
      },
      'action': 'created',
      'entity': 'amc',
      'entity_name': 'New AMC',
      'created_at': '2026-12-19T10:05:00Z',
    });

    final egManagerOwnRow = AuditLogEntry.fromBackend({
      'id': '203',
      'actor_id': 10,
      'actor_name': 'Ajay EG',
      'actor_role': 'eg_admin',
      'action': 'created',
      'entity': 'task',
      'entity_name': 'EG Own Task',
      'created_at': '2026-12-19T10:10:00Z',
    });

    expect(superAdminTargetUserRow.isOwnedByUser(egManager), isFalse);
    expect(superAdminNestedRoleRow.isOwnedByUser(egManager), isFalse);
    expect(egManagerOwnRow.isOwnedByUser(egManager), isTrue);
  });

  test(
      'AuditLogController backfills across pages until signed-in user own logs are found',
      () async {
    final otherPage1 = List.generate(
      AuditLogRepository.pageSize,
      (i) => AuditLogEntry(
        id: 'other-$i',
        actorId: 999,
        actorName: 'Someone Else',
        actorRole: 'Service Engineer',
        action: AuditAction.updated,
        entity: AuditEntity.task,
        entityName: 'Foreign Task $i',
        timestamp: DateTime(2026, 12, 18),
      ),
    );
    final ownPage2 = [
      AuditLogEntry(
        id: 'mine-1',
        actorId: 7,
        actorName: 'Super User',
        actorRole: 'Super Admin',
        action: AuditAction.created,
        entity: AuditEntity.task,
        entityName: 'My Backfilled Ticket',
        timestamp: DateTime(2026, 12, 18),
      ),
    ];

    final repo = _PagedAuditRepo({
      1: otherPage1,
      2: ownPage2,
    });

    final container = ProviderContainer(
      overrides: [
        auditLogRepositoryProvider.overrideWithValue(repo),
        currentUserProvider.overrideWithValue(
          const User(
            id: '7',
            email: 'admin@evergreen.com',
            name: 'Super User',
            role: UserRole.superAdmin,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final feed = await container.read(auditLogProvider(const AuditLogFilter()).future);
    expect(repo.requestedPages, [1, 2]);
    expect(feed.items.map((e) => e.entityName), ['My Backfilled Ticket']);
    expect(feed.total, 1);
  });

  for (final role in UserRole.values) {
    testWidgets('$role sees only their own Activity History in AuditLogScreen',
        (tester) async {
      final me = User(
        id: '101',
        email: '${role.name}@evergreen.com',
        name: 'Current ${role.name}',
        role: role,
      );
      final repo = _PagedAuditRepo({
        1: [
          AuditLogEntry(
            id: 'own-1',
            actorId: 101,
            actorName: me.name,
            actorRole: role.label,
            action: AuditAction.created,
            entity: AuditEntity.task,
            entityName: 'Own Action ${role.name}',
            details: 'Performed by self',
            timestamp: DateTime(2026, 12, 18, 9),
          ),
          AuditLogEntry(
            id: 'other-1',
            actorId: 202,
            actorName: 'Another User',
            actorRole: 'Super Admin',
            action: AuditAction.deleted,
            entity: AuditEntity.user,
            entityName: 'Other User Action',
            details: 'Performed by someone else',
            timestamp: DateTime(2026, 12, 18, 8),
          ),
        ],
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(role),
            currentUserProvider.overrideWithValue(me),
            auditLogRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(home: AuditLogScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Own Action ${role.name}'), findsOneWidget);
      expect(find.text('Other User Action'), findsNothing);
    });
  }
}
