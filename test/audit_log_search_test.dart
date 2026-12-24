import 'package:evergreen/features/audit/data/audit_log_provider.dart';
import 'package:evergreen/features/audit/domain/models/audit_log_entry.dart';
import 'package:evergreen/features/audit/presentation/screens/audit_log_screen.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingAuditLogRepository implements AuditLogRepository {
  final List<String?> recordedSearches = <String?>[];
  final List<AuditLogEntry> entries;

  _RecordingAuditLogRepository(this.entries);

  @override
  Future<(List<AuditLogEntry>, int)> getPage(
    int page, {
    AuditEntity? entity,
    DateTime? dateFrom,
    DateTime? dateTo,
    String? search,
  }) async {
    recordedSearches.add(search);
    final q = (search ?? '').trim().toLowerCase();
    final filtered = q.isEmpty
        ? entries
        : entries
            .where(
              (e) =>
                  e.actorName.toLowerCase().contains(q) ||
                  e.entityName.toLowerCase().contains(q) ||
                  e.displayDetails.toLowerCase().contains(q),
            )
            .toList();
    return (filtered, filtered.length);
  }
}

void main() {
  testWidgets(
    'client_admin Activity History search button, Enter, debounce, and clear work',
    (tester) async {
      final repo = _RecordingAuditLogRepository([
        AuditLogEntry(
          id: '1',
          actorName: 'Alice Manager',
          actorRole: 'Company Manager',
          action: AuditAction.created,
          entity: AuditEntity.task,
          entityName: 'Chiller Repair',
          details: 'Created ticket',
          timestamp: DateTime(2026, 10, 1, 10, 0),
        ),
        AuditLogEntry(
          id: '2',
          actorName: 'Alice Manager',
          actorRole: 'Company Manager',
          action: AuditAction.updated,
          entity: AuditEntity.user,
          entityName: 'Alice Profile',
          details: 'Updated phone',
          timestamp: DateTime(2026, 10, 2, 11, 0),
        ),
        AuditLogEntry(
          id: '3',
          actorName: 'Bob POC',
          actorRole: 'POC',
          action: AuditAction.created,
          entity: AuditEntity.task,
          entityName: 'Other User Ticket',
          details: 'Created by Bob',
          timestamp: DateTime(2026, 10, 3, 9, 0),
        ),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserRoleProvider.overrideWithValue(UserRole.clientAdmin),
            currentUserProvider.overrideWithValue(
              const User(
                id: '15',
                email: 'cm@example.com',
                name: 'Alice Manager',
                role: UserRole.clientAdmin,
              ),
            ),
            auditLogRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(home: AuditLogScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Initial unfiltered load shows only Alice's entries (never Bob POC's).
      expect(find.text('Chiller Repair'), findsOneWidget);
      expect(find.text('Alice Profile'), findsOneWidget);
      expect(find.text('Other User Ticket'), findsNothing);

      // Type into search field and tap the search button immediately.
      final field = find.byKey(const ValueKey('audit-mobile-search-field'));
      final searchBtn = find.byKey(const ValueKey('audit-mobile-search-button'));
      await tester.enterText(field, 'Chiller');
      await tester.pump();
      await tester.tap(searchBtn);
      await tester.pumpAndSettle();

      expect(repo.recordedSearches.last, 'Chiller');
      expect(find.text('Chiller Repair'), findsOneWidget);
      expect(find.text('Alice Profile'), findsNothing);

      // Clear search restores both owned entries.
      await tester.tap(find.byKey(const ValueKey('audit-mobile-search-clear')));
      await tester.pumpAndSettle();

      expect(repo.recordedSearches.last, '');
      expect(find.text('Chiller Repair'), findsOneWidget);
      expect(find.text('Alice Profile'), findsOneWidget);
      expect(find.text('Other User Ticket'), findsNothing);

      // Typing + debounce (350ms) also triggers search.
      await tester.enterText(field, 'Profile');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      expect(repo.recordedSearches.last, 'Profile');
      expect(find.text('Alice Profile'), findsOneWidget);
      expect(find.text('Chiller Repair'), findsNothing);
    },
  );
}
