import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/admin/data/admin_provider.dart';

/// Widget that shows/hides its child based on user permissions.
/// 
/// Example usage:
/// ```dart
/// PermissionGuard(
///   permissions: ['tasks.create'],
///   child: ElevatedButton(
///     onPressed: () => createTask(),
///     child: Text('Create Task'),
///   ),
/// )
/// ```
class PermissionGuard extends ConsumerWidget {
  /// The permission codes required to show the child.
  final List<String> permissions;
  
  /// If true, ALL permissions are required. If false (default), ANY permission suffices.
  final bool requireAll;
  
  /// The widget to show if the user has the required permissions.
  final Widget child;
  
  /// Optional widget to show if the user lacks permissions.
  /// If null, nothing is rendered when permissions are denied.
  final Widget? fallback;
  
  /// If true, shows a loading indicator while permissions are being fetched.
  final bool showLoading;

  const PermissionGuard({
    super.key,
    required this.permissions,
    required this.child,
    this.requireAll = false,
    this.fallback,
    this.showLoading = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasPermission = requireAll
        ? ref.watch(hasAllPermissionsProvider(permissions))
        : ref.watch(hasAnyPermissionProvider(permissions));

    // Check if still loading
    final permsAsync = ref.watch(myPermissionsProvider);
    if (permsAsync.isLoading && showLoading) {
      return const SizedBox(
        width: 24,
        height: 24,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }

    if (hasPermission) {
      return child;
    }

    return fallback ?? const SizedBox.shrink();
  }
}

/// Widget that wraps a button and disables it if the user lacks permissions.
/// Unlike [PermissionGuard], this always shows the button but disables interaction.
class PermissionButton extends ConsumerWidget {
  final List<String> permissions;
  final bool requireAll;
  final Widget child;
  final VoidCallback? onPressed;
  final String? disabledTooltip;

  const PermissionButton({
    super.key,
    required this.permissions,
    required this.child,
    this.onPressed,
    this.requireAll = false,
    this.disabledTooltip,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasPermission = requireAll
        ? ref.watch(hasAllPermissionsProvider(permissions))
        : ref.watch(hasAnyPermissionProvider(permissions));

    final button = ElevatedButton(
      onPressed: hasPermission ? onPressed : null,
      child: child,
    );

    if (!hasPermission && disabledTooltip != null) {
      return Tooltip(
        message: disabledTooltip!,
        child: button,
      );
    }

    return button;
  }
}

/// A builder widget that provides permission checking in its builder function.
/// Useful for more complex conditional rendering.
class PermissionBuilder extends ConsumerWidget {
  final List<String> permissions;
  final bool requireAll;
  final Widget Function(BuildContext context, bool hasPermission) builder;

  const PermissionBuilder({
    super.key,
    required this.permissions,
    required this.builder,
    this.requireAll = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasPermission = requireAll
        ? ref.watch(hasAllPermissionsProvider(permissions))
        : ref.watch(hasAnyPermissionProvider(permissions));

    return builder(context, hasPermission);
  }
}

/// Extension methods on WidgetRef for easy permission checking.
extension PermissionRefExtension on WidgetRef {
  /// Check if the current user has a specific permission.
  bool hasPermission(String code) {
    return watch(hasPermissionProvider(code));
  }

  /// Check if the current user has ANY of the specified permissions.
  bool hasAnyPermission(List<String> codes) {
    return watch(hasAnyPermissionProvider(codes));
  }

  /// Check if the current user has ALL of the specified permissions.
  bool hasAllPermissions(List<String> codes) {
    return watch(hasAllPermissionsProvider(codes));
  }

  /// Check if the current user can access the admin panel.
  bool get canAccessAdmin => watch(canAccessAdminProvider);

  /// Check if the current user can manage roles.
  bool get canManageRoles => watch(canManageRolesProvider);

  /// Check if the current user can assign permissions.
  bool get canAssignPermissions => watch(canAssignPermissionsProvider);
}

// ============================================
// PREDEFINED PERMISSION GUARDS
// ============================================

/// Guard for dashboard access
class DashboardGuard extends PermissionGuard {
  const DashboardGuard({super.key, required super.child, super.fallback})
      : super(permissions: const ['dashboard.view']);
}

/// Guard for creating tasks
class CreateTaskGuard extends PermissionGuard {
  const CreateTaskGuard({super.key, required super.child, super.fallback})
      : super(permissions: const ['tasks.create']);
}

/// Guard for assigning tasks
class AssignTaskGuard extends PermissionGuard {
  const AssignTaskGuard({super.key, required super.child, super.fallback})
      : super(permissions: const ['tasks.assign']);
}

/// Guard for approving tasks
class ApproveTaskGuard extends PermissionGuard {
  const ApproveTaskGuard({super.key, required super.child, super.fallback})
      : super(permissions: const ['tasks.approve']);
}

/// Guard for managing users
class ManageUsersGuard extends PermissionGuard {
  const ManageUsersGuard({super.key, required super.child, super.fallback})
      : super(permissions: const ['users.view', 'users.create', 'users.update']);
}

/// Guard for managing companies
class ManageCompaniesGuard extends PermissionGuard {
  const ManageCompaniesGuard({super.key, required super.child, super.fallback})
      : super(permissions: const ['companies.view', 'companies.create', 'companies.update']);
}

/// Guard for managing equipment
class ManageEquipmentGuard extends PermissionGuard {
  const ManageEquipmentGuard({super.key, required super.child, super.fallback})
      : super(permissions: const ['equipment.view', 'equipment.create', 'equipment.update']);
}

/// Guard for viewing reports
class ViewReportsGuard extends PermissionGuard {
  const ViewReportsGuard({super.key, required super.child, super.fallback})
      : super(permissions: const ['reports.view']);
}

/// Guard for viewing audit logs
class ViewAuditGuard extends PermissionGuard {
  const ViewAuditGuard({super.key, required super.child, super.fallback})
      : super(permissions: const ['audit.view']);
}

/// Guard for admin access
class AdminGuard extends PermissionGuard {
  const AdminGuard({super.key, required super.child, super.fallback})
      : super(permissions: const ['admin.view']);
}
