import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/token_storage.dart';
import '../domain/models/permission_models.dart';
import 'admin_repository.dart';

// ============================================
// PERMISSIONS PROVIDERS
// ============================================

/// All permissions in the system
final permissionsProvider = FutureProvider<List<Permission>>((ref) async {
  return ref.watch(adminRepositoryProvider).getPermissions();
});

/// Permissions grouped by module
final permissionsByModuleProvider =
    FutureProvider<Map<PermissionModule, List<Permission>>>((ref) async {
  return ref.watch(adminRepositoryProvider).getPermissionsByModule();
});

// ============================================
// ROLES PROVIDERS
// ============================================

/// All roles in the system
final rolesProvider = FutureProvider<List<Role>>((ref) async {
  return ref.watch(adminRepositoryProvider).getRoles();
});

/// Single role by ID
final roleProvider = FutureProvider.family<Role, int>((ref, roleId) async {
  return ref.watch(adminRepositoryProvider).getRole(roleId);
});

/// System roles only
final systemRolesProvider = Provider<AsyncValue<List<Role>>>((ref) {
  return ref.watch(rolesProvider).whenData(
        (roles) => roles.where((r) => r.isSystem).toList(),
      );
});

/// Custom roles only
final customRolesProvider = Provider<AsyncValue<List<Role>>>((ref) {
  return ref.watch(rolesProvider).whenData(
        (roles) => roles.where((r) => !r.isSystem).toList(),
      );
});

// ============================================
// USER PERMISSIONS PROVIDERS
// ============================================

/// Current user's permissions - tries cached first, then fetches from API
final myPermissionsProvider = FutureProvider<UserPermissions>((ref) async {
  // First try to get cached permissions from storage
  final storage = ref.read(tokenStorageProvider);
  final cachedPerms = await storage.getPermissions();
  final cachedRoles = await storage.getRoles();
  
  // If we have cached permissions, use them (fast startup)
  if (cachedPerms.isNotEmpty) {
    final roles = cachedRoles.map((r) => Role(
      id: r['id'] as int? ?? 0,
      code: r['code'] as String? ?? '',
      name: r['name'] as String? ?? '',
    ),).toList();
    
    return UserPermissions(
      userId: 0, // Will be updated on next fetch
      accessLevel: '',
      permissions: cachedPerms,
      roles: roles,
    );
  }
  
  // Otherwise fetch from API
  try {
    final perms = await ref.watch(adminRepositoryProvider).getMyPermissions();
    // Cache for next time
    await storage.savePermissions(perms.permissions);
    return perms;
  } catch (e) {
    // Return empty permissions on error (user may not have admin access)
    return const UserPermissions(userId: 0, accessLevel: '', permissions: [], roles: []);
  }
});

/// All users with their permission overview
final usersWithPermissionsProvider =
    FutureProvider<List<UserWithPermissions>>((ref) async {
  return ref.watch(adminRepositoryProvider).getUsersWithPermissions();
});

/// Single user's permission details
final userPermissionDetailsProvider =
    FutureProvider.family<Map<String, dynamic>, int>((ref, userId) async {
  return ref.watch(adminRepositoryProvider).getUserPermissions(userId);
});

// ============================================
// ADMIN ACTIONS
// ============================================

/// Actions for admin management (mutations)
class AdminActions {
  final Ref _ref;
  AdminRepository get _repo => _ref.read(adminRepositoryProvider);

  AdminActions(this._ref);

  /// Create a new custom role
  Future<Role> createRole({
    required String code,
    required String name,
    String? description,
    List<int> permissionIds = const [],
  }) async {
    final role = await _repo.createRole(
      code: code,
      name: name,
      description: description,
      permissionIds: permissionIds,
    );
    _ref.invalidate(rolesProvider);
    return role;
  }

  /// Update an existing role
  Future<Role> updateRole({
    required int roleId,
    String? name,
    String? description,
    List<int>? permissionIds,
    bool? isActive,
  }) async {
    final role = await _repo.updateRole(
      roleId: roleId,
      name: name,
      description: description,
      permissionIds: permissionIds,
      isActive: isActive,
    );
    _ref.invalidate(rolesProvider);
    _ref.invalidate(roleProvider(roleId));
    return role;
  }

  /// Delete a custom role
  Future<void> deleteRole(int roleId) async {
    await _repo.deleteRole(roleId);
    _ref.invalidate(rolesProvider);
  }

  /// Assign a role to a user
  Future<void> assignRole(int userId, int roleId) async {
    await _repo.assignRole(userId, roleId);
    _ref.invalidate(usersWithPermissionsProvider);
    _ref.invalidate(userPermissionDetailsProvider(userId));
  }

  /// Remove a role from a user
  Future<void> removeRole(int userId, int roleId) async {
    await _repo.removeRole(userId, roleId);
    _ref.invalidate(usersWithPermissionsProvider);
    _ref.invalidate(userPermissionDetailsProvider(userId));
  }

  /// Grant a direct permission to a user
  Future<void> grantPermission(int userId, int permissionId, {String? reason}) async {
    await _repo.grantPermission(userId, permissionId, reason: reason);
    _ref.invalidate(usersWithPermissionsProvider);
    _ref.invalidate(userPermissionDetailsProvider(userId));
  }

  /// Revoke a permission from a user
  Future<void> revokePermission(int userId, int permissionId, {String? reason}) async {
    await _repo.revokePermission(userId, permissionId, reason: reason);
    _ref.invalidate(usersWithPermissionsProvider);
    _ref.invalidate(userPermissionDetailsProvider(userId));
  }

  /// Remove a permission override
  Future<void> removePermissionOverride(int userId, int permissionId) async {
    await _repo.removePermissionOverride(userId, permissionId);
    _ref.invalidate(usersWithPermissionsProvider);
    _ref.invalidate(userPermissionDetailsProvider(userId));
  }

  /// Refresh all admin data
  void refresh() {
    _ref.invalidate(permissionsProvider);
    _ref.invalidate(permissionsByModuleProvider);
    _ref.invalidate(rolesProvider);
    _ref.invalidate(usersWithPermissionsProvider);
  }
}

final adminActionsProvider = Provider<AdminActions>((ref) {
  return AdminActions(ref);
});

// ============================================
// PERMISSION CHECK HELPERS
// ============================================

/// Check if current user has a specific permission
final hasPermissionProvider = Provider.family<bool, String>((ref, code) {
  final perms = ref.watch(myPermissionsProvider);
  return perms.maybeWhen(
    data: (data) => data.hasPermission(code),
    orElse: () => false,
  );
});

/// Check if current user has any of the specified permissions
final hasAnyPermissionProvider = Provider.family<bool, List<String>>((ref, codes) {
  final perms = ref.watch(myPermissionsProvider);
  return perms.maybeWhen(
    data: (data) => data.hasAnyPermission(codes),
    orElse: () => false,
  );
});

/// Check if current user has all of the specified permissions
final hasAllPermissionsProvider = Provider.family<bool, List<String>>((ref, codes) {
  final perms = ref.watch(myPermissionsProvider);
  return perms.maybeWhen(
    data: (data) => data.hasAllPermissions(codes),
    orElse: () => false,
  );
});

/// Check if current user can access admin panel
final canAccessAdminProvider = Provider<bool>((ref) {
  return ref.watch(hasPermissionProvider('admin.view'));
});

/// Check if current user can manage roles
final canManageRolesProvider = Provider<bool>((ref) {
  return ref.watch(hasAnyPermissionProvider([
    'admin.roles.view',
    'admin.roles.create',
    'admin.roles.update',
    'admin.roles.delete',
  ]),);
});

/// Check if current user can assign permissions
final canAssignPermissionsProvider = Provider<bool>((ref) {
  return ref.watch(hasPermissionProvider('admin.permissions.assign'));
});
