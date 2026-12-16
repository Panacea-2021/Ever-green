import 'package:flutter_test/flutter_test.dart';
import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/dashboard/data/analytics_history_provider.dart';
import 'package:evergreen/features/dashboard/data/analytics_provider.dart';
import 'package:evergreen/features/dashboard/data/dashboard_repository.dart';

void main() {
  group('DashboardAnalytics totals + CSV', () {
    final a = DashboardAnalytics(
      usersByRole: usersByRoleOf(
        stats: UserStats.fromRows(const [
          {'access_level': 'eg_super_admin', 'count': 1},
          {'access_level': 'eg_admin', 'count': 3},
          {'access_level': 'technician', 'count': 8},
          {'access_level': 'client', 'count': 9},
        ]),
      ),
      tasksByStatus: tasksByStatusOf(
        TaskCounts.fromJson(const {
          'open': 4,
          'hold': 2,
          'in_progress': 3,
          'completed': 1,
          'closed': 1,
        }),
      ),
      amcsByStatus: const {
        AmcHealth.active: 5,
        AmcHealth.inactive: 1,
      },
      equipmentByStatus: const {
        EquipmentCondition.operational: 9,
        EquipmentCondition.underMaintenance: 2,
        EquipmentCondition.faulty: 1,
        EquipmentCondition.retired: 0,
      },
    );

    test('totals sum their segments', () {
      expect(a.totalUsers, 21);
      expect(a.totalTasks, 11);
      expect(a.totalAmcs, 6);
      expect(a.totalEquipment, 12);
    });

    test('completed tasks are distinct from closed tasks', () {
      expect(a.tasksByStatus['Completed'], 1);
      expect(a.tasksByStatus['Closed'], 1);
    });

    test('CSV has header + one row per segment + totals', () {
      final csv = a.toCsv();
      final lines = csv.trim().split('\n');
      expect(lines.first, 'Category,Segment,Count');
      expect(csv, contains('Users,Super Admin,1'));
      expect(csv, contains('Tasks,Completed,1'));
      expect(csv, contains('Tasks,Closed,1'));
      expect(csv, contains('AMCs,Inactive,1'));
      expect(csv, contains('Totals,Users,21'));
      expect(csv, contains('Totals,AMCs,6'));
      expect(csv, contains('Equipment,Operational,9'));
      expect(csv, contains('Totals,Equipment,12'));
    });

    test('a user list splits senior and junior technicians', () {
      final counts = usersByRoleOf(
        users: const [
          User(id: '1', email: 'a', name: 'A', role: UserRole.seniorTechnician),
          User(id: '2', email: 'b', name: 'B', role: UserRole.technician),
          User(id: '3', email: 'c', name: 'C', role: UserRole.technician),
        ],
      );
      expect(counts[UserRole.seniorTechnician], 1);
      expect(counts[UserRole.technician], 2);
    });
  });

  group('Analytics history', () {
    final now = DateTime(2026, 10, 15);

    test('covers January two years back through the current month', () {
      final h = buildAnalyticsHistory(now: now);
      expect(h.first.date, DateTime(2024));
      expect(h.last.date, DateTime(2026, 10));
      expect(h.length, 34);
    });

    test('user totals accumulate by created_at', () {
      final h = buildAnalyticsHistory(
        now: now,
        users: [
          User(
            id: '1',
            email: 'a',
            name: 'A',
            role: UserRole.client,
            createdAt: DateTime(2026, 8, 3),
          ),
          User(
            id: '2',
            email: 'b',
            name: 'B',
            role: UserRole.clientAdmin,
            createdAt: DateTime(2026, 10, 1),
          ),
          User(
            id: '3',
            email: 'c',
            name: 'C',
            role: UserRole.technician,
            createdAt: DateTime(2026, 9, 20),
          ),
        ],
      );
      final sep = h[h.length - 2];
      final oct = h.last;
      expect(sep.poc, 1);
      expect(sep.companyManagers, 0);
      expect(sep.technicians, 1);
      expect(oct.companyManagers, 1);
      expect(oct.poc, 1);
    });

    test('the current month matches the live user list', () {
      final h = buildAnalyticsHistory(
        now: now,
        users: [
          User(
            id: '1',
            email: 'a',
            name: 'A',
            role: UserRole.technician,
            isActive: false,
            createdAt: DateTime(2026, 12, 1),
          ),
          User(
            id: '2',
            email: 'b',
            name: 'B',
            role: UserRole.clientAdmin,
          ),
          User(
            id: '3',
            email: 'c',
            name: 'C',
            role: UserRole.technician,
            createdAt: DateTime(2026, 9, 2),
          ),
        ],
      );
      final sep = h[h.length - 2];
      final oct = h.last;
      expect(sep.technicians, 1);
      expect(sep.companyManagers, 1);
      expect(oct.technicians, 2);
      expect(oct.companyManagers, 1);
    });

    test('database monthly stats override the loaded lists', () {
      final stats = MonthlyStats.fromJson({
        'months': [
          {
            'month': '2026-10',
            'tasks_created': 9,
            'tasks_closed': 4,
            'service_engineers': 12,
            'company_managers': 8,
            'equipment': 40,
            'amcs': 3,
          },
        ],
      });
      final h = buildAnalyticsHistory(
        now: now,
        monthlyStats: stats,
        users: [
          User(
            id: '1',
            email: 'a',
            name: 'A',
            role: UserRole.technician,
            createdAt: DateTime(2026, 9, 2),
          ),
        ],
        tasks: [
          ServiceTask(
            id: 1,
            ticketNo: 'TK-1',
            status: TaskStatus.open,
            createdAt: DateTime(2026, 10, 2),
          ),
        ],
      );
      final oct = h.last;
      expect(oct.technicians, 12);
      expect(oct.companyManagers, 8);
      expect(oct.openTasks, 9);
      expect(oct.closedTasks, 4);
      expect(oct.equipment, 40);
      expect(oct.amcs, 3);
      expect(h[h.length - 2].technicians, 1);
    });

    test('monthly stats drive task flow when available', () {
      final stats = MonthlyStats.fromJson({
        'months': [
          {'month': '2026-09', 'tasks_created': 5, 'tasks_closed': 3},
          {'month': '2026-10', 'tasks_created': 7, 'tasks_closed': 4},
        ],
      });
      final h = buildAnalyticsHistory(now: now, monthlyStats: stats);
      expect(h.last.openTasks, 7);
      expect(h.last.closedTasks, 4);
      expect(h[h.length - 2].openTasks, 5);
    });

    test('distinct tasks drive Task Throughput open/closed counts accurately', () {
      final h = buildAnalyticsHistory(
        now: now,
        tasks: [
          // Created in Sep, closed in Oct -> no longer counted in Sep Open, counts in Oct Closed.
          ServiceTask(
            id: 1,
            ticketNo: 'TK-1',
            status: TaskStatus.closed,
            createdAt: DateTime(2026, 9, 10),
            closedAt: DateTime(2026, 10, 4),
          ),
          // Created in Sep, still Open -> counts in Sep Open.
          ServiceTask(
            id: 4,
            ticketNo: 'TK-4',
            status: TaskStatus.open,
            createdAt: DateTime(2026, 9, 15),
          ),
          // Duplicate row for TK-4 -> deduplicated.
          ServiceTask(
            id: 4,
            ticketNo: 'TK-4',
            status: TaskStatus.open,
            createdAt: DateTime(2026, 9, 15),
          ),
          // Soft-deleted Open task in Oct -> excluded.
          ServiceTask(
            id: 5,
            ticketNo: 'TK-5',
            status: TaskStatus.open,
            createdAt: DateTime(2026, 10, 5),
            deletedAt: DateTime(2026, 10, 7),
          ),
          // Created in Oct, awaiting confirmation (completed) -> neither Open nor Closed.
          ServiceTask(
            id: 2,
            ticketNo: 'TK-2',
            status: TaskStatus.completed,
            createdAt: DateTime(2026, 10, 6),
            resolvedAt: DateTime(2026, 10, 8),
          ),
          // Created in Oct, currently open -> opened in Oct, not closed even if resolvedAt exists.
          ServiceTask(
            id: 3,
            ticketNo: 'TK-3',
            status: TaskStatus.open,
            createdAt: DateTime(2026, 10, 12),
            resolvedAt: DateTime(2026, 10, 13),
          ),
        ],
      );
      final sep = h[h.length - 2];
      final oct = h.last;
      expect(sep.openTasks, 1);
      expect(sep.closedTasks, 0);
      expect(oct.openTasks, 1);
      expect(oct.closedTasks, 1);
    });

    test('AMC history counts only active non-expired AMC companies', () {
      final h = buildAnalyticsHistory(
        now: now,
        companies: [
          Company(
            id: 1,
            name: 'Alpha Active AMC',
            serviceType: CompanyServiceType.amc,
            endDate: DateTime(2027, 1, 1),
            raw: {'created_at': '2026-09-05T10:00:00Z'},
          ),
          Company(
            id: 2,
            name: 'Beta Regular',
            serviceType: CompanyServiceType.regular,
            raw: {'createdAt': '2026-10-02T10:00:00Z'},
          ),
          Company(
            id: 3,
            name: 'Gamma Non-AMC',
            serviceType: CompanyServiceType.nonAmc,
            raw: {'created_at': '2026-10-08T10:00:00Z'},
          ),
          Company(
            id: 4,
            name: 'Delta Expired AMC',
            serviceType: CompanyServiceType.amc,
            endDate: DateTime(2026, 1, 1),
            raw: {'created_at': '2026-10-01T10:00:00Z'},
          ),
          Company(
            id: 5,
            name: 'Epsilon Inactive AMC',
            serviceType: CompanyServiceType.amc,
            isActive: false,
            endDate: DateTime(2027, 1, 1),
            raw: {'created_at': '2026-10-03T10:00:00Z'},
          ),
          Company(
            id: 6,
            name: 'Zeta Active AMC',
            serviceType: CompanyServiceType.amc,
            endDate: DateTime(2027, 2, 1),
            raw: {'created_at': '2026-10-04T10:00:00Z'},
          ),
          Company(
            id: 7,
            name: 'Eta Legacy AMC Type',
            amcType: AmcType.cAmc,
            raw: {'created_at': '2026-10-06T10:00:00Z'},
          ),
        ],
      );
      final sep = h[h.length - 2];
      final oct = h.last;
      expect(sep.amcs, 1);
      expect(oct.amcs, 3);
    });
  });

  group('Trend', () {
    test('percent change and direction', () {
      expect(const Trend(12, 10).percent, 20);
      expect(const Trend(12, 10).isPositive, isTrue);
      expect(const Trend(8, 10).isPositive, isFalse);
      expect(const Trend(0, 0).label, '0% vs Last Month');
      expect(const Trend(3, 0).percent, 100);
    });
  });
}
