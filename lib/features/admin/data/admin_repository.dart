import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/evergreen_repository.dart';
import '../domain/models/permission_models.dart';

/// Repository for admin management API calls
class AdminRepository {
  final EvergreenRepository _repo;

  AdminRepository(this._repo);

  // ============================================
  // PERMISSIONS
  // ============================================

  /// Get all available permissions
  Future<List<Permission>> getPermissions() async {
    final response = await _repo.api.post<dynamic>('admin/getPermissions');
    final data = _unwrap(response);
    final list = data['data'] as List<dynamic>? ?? [];
    return list.map((p) => Permission.fromJson(p as Map<String, dynamic>)).toList();
  }

  /// Get permissions grouped by module
  Future<Map<PermissionModule, List<Permission>>> getPermissionsByModule() async {
    final response = await _repo.api.post<dynamic>('admin/getPermissionsByModule');
    final data = _unwrap(response);
    final grouped = data['data'] as Map<String, dynamic>? ?? {};
    
    final result = <PermissionModule, List<Permission>>{};
    for (final entry in grouped.entries) {
      final module = PermissionModuleX.fromString(entry.key);
      final perms = (entry.value as List<dynamic>)
          .map((p) => Permission.fromJson(p as Map<String, dynamic>))
          .toList();
      result[module] = perms;
    }
    return result;
  }

  // ============================================
  // ROLES
  // ============================================

  /// Get all roles
  Future<List<Role>> getRoles({bool includeInactive = false}) async {
    final response = await _repo.api.post<dynamic>(
      'admin/getRoles',
      data: {'includeInactive': includeInactive},
    );
    final data = _unwrap(response);
    final list = data['data'] as List<dynamic>? ?? [];
    return list.map((r) => Role.fromJson(r as Map<String, dynamic>)).toList();
  }

  /// Get a single role by ID
  Future<Role> getRole(int roleId) async {
    final response = await _repo.api.post<dynamic>(
      'admin/getRole',
      data: {'role_id': roleId},
    );
    final data = _unwrap(response);
    return Role.fromJson(data['data'] as Map<String, dynamic>);
  }

  /// Create a new role
  Future<Role> createRole({
    required String code,
    required String name,
    String? description,
    List<int> permissionIds = const [],
  }) async {
    final response = await _repo.api.post<dynamic>(
      'admin/createRole',
      data: {
        'code': code,
        'name': name,
        if (description != null) 'description': description,
        'permission_ids': permissionIds,
      },
    );
    final data = _unwrap(response);
    return Role.fromJson(data['data'] as Map<String, dynamic>);
  }

  /// Update an existing role
  Future<Role> updateRole({
    required int roleId,
    String? name,
    String? description,
    List<int>? permissionIds,
    bool? isActive,
  }) async {
    final response = await _repo.api.post<dynamic>(
      'admin/updateRole',
      data: {
        'role_id': roleId,
        if (name != null) 'name': name,
        if (description != null) 'description': description,
        if (permissionIds != null) 'permission_ids': permissionIds,
        if (isActive != null) 'is_active': isActive,
      },
    );
    final data = _unwrap(response);
    return Role.fromJson(data['data'] as Map<String, dynamic>);
  }

  /// Delete a custom role
  Future<void> deleteRole(int roleId) async {
    final response = await _repo.api.post<dynamic>(
      'admin/deleteRole',
      data: {'role_id': roleId},
    );
    _unwrap(response);
  }

  // ============================================
  // USER ROLE ASSIGNMENT
  // ============================================

  /// Assign a role to a user
  Future<void> assignRole(int userId, int roleId) async {
    final response = await _repo.api.post<dynamic>(
      'admin/assignRole',
      data: {'user_id': userId, 'role_id': roleId},
    );
    _unwrap(response);
  }

  /// Remove a role from a user
  Future<void> removeRole(int userId, int roleId) async {
    final response = await _repo.api.post<dynamic>(
      'admin/removeRole',
      data: {'user_id': userId, 'role_id': roleId},
    );
    _unwrap(response);
  }

  // ============================================
  // USER PERMISSION OVERRIDES
  // ============================================

  /// Grant a direct permission to a user
  Future<void> grantPermission(int userId, int permissionId, {String? reason}) async {
    final response = await _repo.api.post<dynamic>(
      'admin/grantPermission',
      data: {
        'user_id': userId,
        'permission_id': permissionId,
        if (reason != null) 'reason': reason,
      },
    );
    _unwrap(response);
  }

  /// Revoke a permission from a user
  Future<void> revokePermission(int userId, int permissionId, {String? reason}) async {
    final response = await _repo.api.post<dynamic>(
      'admin/revokePermission',
      data: {
        'user_id': userId,
        'permission_id': permissionId,
        if (reason != null) 'reason': reason,
      },
    );
    _unwrap(response);
  }

  /// Remove a permission override from a user
  Future<void> removePermissionOverride(int userId, int permissionId) async {
    final response = await _repo.api.post<dynamic>(
      'admin/removePermissionOverride',
      data: {'user_id': userId, 'permission_id': permissionId},
    );
    _unwrap(response);
  }

  // ============================================
  // USER PERMISSIONS QUERIES
  // ============================================

  /// Get current user's permissions
  Future<UserPermissions> getMyPermissions() async {
    final response = await _repo.api.post<dynamic>('admin/getMyPermissions');
    final data = _unwrap(response);
    return UserPermissions.fromJson(data['data'] as Map<String, dynamic>);
  }

  /// Get a specific user's permissions (admin only)
  Future<Map<String, dynamic>> getUserPermissions(int userId) async {
    final response = await _repo.api.post<dynamic>(
      'admin/getUserPermissions',
      data: {'user_id': userId},
    );
    final data = _unwrap(response);
    return data['data'] as Map<String, dynamic>;
  }

  /// Get all users with their permission overview
  Future<List<UserWithPermissions>> getUsersWithPermissions() async {
    final response = await _repo.api.post<dynamic>('admin/getUsersWithPermissions');
    final data = _unwrap(response);
    final list = data['data'] as List<dynamic>? ?? [];
    return list
        .map((u) => UserWithPermissions.fromJson(u as Map<String, dynamic>))
        .toList();
  }

  /// Check if current user has specific permissions
  Future<Map<String, bool>> checkPermissions(List<String> permissions) async {
    final response = await _repo.api.post<dynamic>(
      'admin/checkPermissions',
      data: {'permissions': permissions},
    );
    final data = _unwrap(response);
    final permsMap = data['data']['permissions'] as Map<String, dynamic>? ?? {};
    return permsMap.map((k, v) => MapEntry(k, v as bool));
  }

  /// Unwrap API response and throw on error
  Map<String, dynamic> _unwrap(dynamic response) {
    if (response == null) {
      throw Exception('Empty response from server');
    }
    
    final data = response.data as Map<String, dynamic>?;
    if (data == null) {
      throw Exception('Invalid response format');
    }

    final status = data['status'] as int? ?? 500;
    if (status >= 400) {
      throw Exception(data['message'] as String? ?? 'Request failed');
    }

    return data;
  }
}

/// Provider for AdminRepository
final adminRepositoryProvider = Provider<AdminRepository>((ref) {
  return AdminRepository(ref.watch(evergreenRepositoryProvider));
});
