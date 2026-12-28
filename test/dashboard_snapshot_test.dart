import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/dashboard/data/dashboard_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('dashboard snapshot survives a JSON round trip', () {
    const snapshot = DashboardSnapshot(
      taskCounts: {TaskStatus.open: 4, TaskStatus.closed: 9},
      usersByRole: {UserRole.manager: 2, UserRole.client: 30},
      companyCount: 45,
    );

    final restored = DashboardSnapshot.fromJson(snapshot.toJson());

    expect(restored.tasks!.total, 13);
    expect(restored.tasks!.of(TaskStatus.open), 4);
    expect(restored.usersByRole[UserRole.client], 30);
    expect(restored.totalUsers, 32);
    expect(restored.companyCount, 45);
  });

  test('an empty snapshot offers no totals', () {
    final empty = DashboardSnapshot.fromJson(const {});
    expect(empty.tasks, isNull);
    expect(empty.totalUsers, isNull);
    expect(empty.companyCount, isNull);
  });
}
