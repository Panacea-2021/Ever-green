import 'package:flutter/foundation.dart' show kIsWeb;

/// Permission module categories matching backend enum
enum PermissionModule {
  dashboard,
  users,
  companies,
  equipment,
  tasks,
  reports,
  announcements,
  settings,
  audit,
  admin,
}

extension PermissionModuleX on PermissionModule {
  String get label {
    switch (this) {
      case PermissionModule.dashboard:
        return 'Dashboard';
      case PermissionModule.users:
        return 'Users';
      case PermissionModule.companies:
        return kIsWeb ? 'AMCs' : 'Companies';
      case PermissionModule.equipment:
        return 'Equipment';
      case PermissionModule.tasks:
        return 'Tasks';
      case PermissionModule.reports:
        return 'Reports';
      case PermissionModule.announcements:
        return 'Announcements';
      case PermissionModule.settings:
        return 'Settings';
      case PermissionModule.audit:
        return 'Audit';
      case PermissionModule.admin:
        return 'Admin';
    }
  }

  static PermissionModule fromString(String? value) {
    return PermissionModule.values.firstWhere(
      (m) => m.name == value,
      orElse: () => PermissionModule.dashboard,
    );
  }
}

/// Permission action types matching backend enum
enum PermissionAction {
  view,
  create,
  update,
  delete,
  assign,
  approve,
  export,
}

extension PermissionActionX on PermissionAction {
  String get label {
    switch (this) {
      case PermissionAction.view:
        return 'View';
      case PermissionAction.create:
        return 'Create';
      case PermissionAction.update:
        return 'Update';
      case PermissionAction.delete:
        return 'Delete';
      case PermissionAction.assign:
        return 'Assign';
      case PermissionAction.approve:
        return 'Approve';
      case PermissionAction.export:
        return 'Export';
    }
  }

  static PermissionAction fromString(String? value) {
    return PermissionAction.values.firstWhere(
      (a) => a.name == value,
      orElse: () => PermissionAction.view,
    );
  }
}

/// A single permission in the system
class Permission {
  final int id;
  final String code;
  final String name;
  final String? description;
  final PermissionModule module;
  final PermissionAction action;
  final bool isActive;

  const Permission({
    required this.id,
    required this.code,
    required this.name,
    this.description,
    required this.module,
    required this.action,
    this.isActive = true,
  });

  factory Permission.fromJson(Map<String, dynamic> json) {
    return Permission(
      id: json['id'] as int,
      code: json['code'] as String,
      name: json['name'] as String,
      description: json['description'] as String?,
      module: PermissionModuleX.fromString(json['module'] as String?),
      action: PermissionActionX.fromString(json['action'] as String?),
      isActive: json['is_active'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'name': name,
        'description': description,
        'module': module.name,
        'action': action.name,
        'is_active': isActive,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Permission && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;
}

/// A role in the system (system or custom)
class Role {
  final int id;
  final String code;
  final String name;
  final String? description;
  final bool isSystem;
  final bool isActive;
  final List<Permission> permissions;
  final int userCount;
  final DateTime? createdAt;
  final String? createdBy;

  const Role({
    required this.id,
    required this.code,
    required this.name,
    this.description,
    this.isSystem = false,
    this.isActive = true,
    this.permissions = const [],
    this.userCount = 0,
    this.createdAt,
    this.createdBy,
  });

  factory Role.fromJson(Map<String, dynamic> json) {
    final permList = json['permissions'] as List<dynamic>? ?? [];
    return Role(
      id: json['id'] as int,
      code: json['code'] as String,
      name: json['name'] as String,
      description: json['description'] as String?,
      isSystem: json['is_system'] as bool? ?? false,
      isActive: json['is_active'] as bool? ?? true,
      permissions: permList
          .map((p) => Permission.fromJson(p as Map<String, dynamic>))
          .toList(),
      userCount: json['userCount'] as int? ?? json['_count']?['user_roles'] as int? ?? 0,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'] as String)
          : null,
      createdBy: json['created_by'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'name': name,
        'description': description,
        'is_system': isSystem,
        'is_active': isActive,
        'permissions': permissions.map((p) => p.toJson()).toList(),
        'userCount': userCount,
      };

  Role copyWith({
    int? id,
    String? code,
    String? name,
    String? description,
    bool? isSystem,
    bool? isActive,
    List<Permission>? permissions,
    int? userCount,
  }) {
    return Role(
      id: id ?? this.id,
      code: code ?? this.code,
      name: name ?? this.name,
      description: description ?? this.description,
      isSystem: isSystem ?? this.isSystem,
      isActive: isActive ?? this.isActive,
      permissions: permissions ?? this.permissions,
      userCount: userCount ?? this.userCount,
      createdAt: createdAt,
      createdBy: createdBy,
    );
  }
}

/// A user's permission override (grant or revoke)
class UserPermissionOverride {
  final int id;
  final Permission permission;
  final bool isGranted;
  final DateTime? grantedAt;
  final String? grantedBy;
  final String? reason;

  const UserPermissionOverride({
    required this.id,
    required this.permission,
    required this.isGranted,
    this.grantedAt,
    this.grantedBy,
    this.reason,
  });

  factory UserPermissionOverride.fromJson(Map<String, dynamic> json) {
    return UserPermissionOverride(
      id: json['id'] as int,
      permission: Permission.fromJson(json['permission'] as Map<String, dynamic>),
      isGranted: json['is_granted'] as bool? ?? true,
      grantedAt: json['granted_at'] != null
          ? DateTime.tryParse(json['granted_at'] as String)
          : null,
      grantedBy: json['granted_by'] as String?,
      reason: json['reason'] as String?,
    );
  }
}

/// User with their permission info
class UserWithPermissions {
  final int id;
  final String name;
  final String phone;
  final String? email;
  final String accessLevel;
  final String? designation;
  final List<Role> additionalRoles;
  final List<UserPermissionOverride> directPermissions;

  const UserWithPermissions({
    required this.id,
    required this.name,
    required this.phone,
    this.email,
    required this.accessLevel,
    this.designation,
    this.additionalRoles = const [],
    this.directPermissions = const [],
  });

  factory UserWithPermissions.fromJson(Map<String, dynamic> json) {
    final rolesList = json['additionalRoles'] as List<dynamic>? ?? [];
    final permsList = json['directPermissions'] as List<dynamic>? ?? [];

    return UserWithPermissions(
      id: json['id'] as int,
      name: json['name'] as String? ?? '',
      phone: json['phone'] as String? ?? '',
      email: json['email'] as String?,
      accessLevel: json['accessLevel'] as String? ?? 'client',
      designation: json['designation'] as String?,
      additionalRoles: rolesList.map((r) {
        if (r is Map<String, dynamic>) {
          return Role(
            id: r['id'] as int,
            code: r['code'] as String,
            name: r['name'] as String,
          );
        }
        return const Role(id: 0, code: '', name: '');
      }).toList(),
      directPermissions: permsList
          .map((p) => _parseDirectPermission(p as Map<String, dynamic>))
          .toList(),
    );
  }

  static UserPermissionOverride _parseDirectPermission(Map<String, dynamic> json) {
    return UserPermissionOverride(
      id: json['id'] as int? ?? 0,
      permission: Permission(
        id: json['id'] as int? ?? 0,
        code: json['code'] as String? ?? '',
        name: json['name'] as String? ?? '',
        module: PermissionModule.dashboard,
        action: PermissionAction.view,
      ),
      isGranted: json['isGranted'] as bool? ?? true,
    );
  }

  String get accessLevelLabel {
    switch (accessLevel) {
      case 'eg_super_admin':
        return 'Super Admin';
      case 'eg_admin':
        return 'Admin';
      case 'technician':
        return designation ?? 'Technician';
      case 'client_admin':
        return 'Company Manager';
      case 'client':
        return 'Client';
      default:
        return accessLevel;
    }
  }
}

/// Current user's effective permissions
class UserPermissions {
  final int userId;
  final String accessLevel;
  final List<String> permissions;
  final List<Role> roles;

  const UserPermissions({
    required this.userId,
    required this.accessLevel,
    this.permissions = const [],
    this.roles = const [],
  });

  factory UserPermissions.fromJson(Map<String, dynamic> json) {
    final permsList = json['permissions'] as List<dynamic>? ?? [];
    final rolesList = json['roles'] as List<dynamic>? ?? [];

    return UserPermissions(
      userId: json['userId'] as int? ?? 0,
      accessLevel: json['accessLevel'] as String? ?? 'client',
      permissions: permsList.map((p) => p.toString()).toList(),
      roles: rolesList.map((r) {
        if (r is Map<String, dynamic>) {
          return Role(
            id: r['id'] as int? ?? 0,
            code: r['code'] as String? ?? '',
            name: r['name'] as String? ?? '',
          );
        }
        return const Role(id: 0, code: '', name: '');
      }).toList(),
    );
  }

  bool hasPermission(String code) => permissions.contains(code);
  
  bool hasAnyPermission(List<String> codes) =>
      codes.any((code) => permissions.contains(code));
  
  bool hasAllPermissions(List<String> codes) =>
      codes.every((code) => permissions.contains(code));

  bool hasRole(String roleCode) => roles.any((r) => r.code == roleCode);
}
