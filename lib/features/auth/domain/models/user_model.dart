import 'package:flutter/foundation.dart' show kIsWeb;

/// The four access levels in the app. Drives RBAC gating of menu items,
/// routes and the audit-log actor role.
enum UserRole {
  superAdmin,
  manager,
  seniorTechnician,
  technician,
  coldRoomTechnician,
  clientAdmin,
  client,
}

extension UserRoleX on UserRole {
  /// Human-readable label shown in the UI (drawer, profile, audit log).
  String get label {
    switch (this) {
      case UserRole.superAdmin:
        return 'Super Admin';
      case UserRole.manager:
        return kIsWeb ? 'EG Manager' : 'Manager';
      case UserRole.seniorTechnician:
        return 'Jr. Service Engineer';
      case UserRole.technician:
        return 'Service Engineer';
      case UserRole.coldRoomTechnician:
        return 'Cold Room Service Engineer';
      case UserRole.clientAdmin:
        return 'Company Manager';
      case UserRole.client:
        return 'POC';
    }
  }

  /// True for any technician-level role (field staff).
  bool get isTechnicianLevel =>
      this == UserRole.technician ||
      this == UserRole.seniorTechnician ||
      this == UserRole.coldRoomTechnician;

  /// True for any client-side role.
  bool get isClientSide =>
      this == UserRole.client || this == UserRole.clientAdmin;

  /// Stable key used for serialization (== enum name).
  String get key => name;

  /// Unknown keys fall back to the least-privileged role.
  static UserRole fromKey(String? key) {
    return UserRole.values.firstWhere(
      (r) => r.name == key,
      orElse: () => UserRole.client,
    );
  }

  /// Maps the backend `access_level` (+ technician `designation`) to a role.
  static UserRole fromBackend(String? accessLevel, String? designation) {
    final normalized = accessLevel?.trim().toLowerCase() ?? '';
    switch (normalized) {
      case 'eg_super_admin':
      case 'super_admin':
      case 'superadmin':
      case 'super admin':
      case 'eg super admin':
        return UserRole.superAdmin;
      case 'eg_admin':
      case 'eg_manager':
      case 'eg manager':
      case 'manager':
        return UserRole.manager;
      case 'technician':
        final normDesignation = designation?.trim();
        if (normDesignation == seniorDesignation) {
          return UserRole.seniorTechnician;
        }
        if (normDesignation == coldRoomDesignation) {
          return UserRole.coldRoomTechnician;
        }
        return UserRole.technician;
      case 'seniortechnician':
      case 'senior_technician':
        return UserRole.seniorTechnician;
      case 'coldroomtechnician':
      case 'cold_room_technician':
        return UserRole.coldRoomTechnician;
      case 'client_admin':
      case 'clientadmin':
      case 'company_manager':
      case 'company manager':
        return UserRole.clientAdmin;
      default:
        return UserRole.client;
    }
  }

  /// Backend `access_level` value for this role.
  String get accessLevel {
    switch (this) {
      case UserRole.superAdmin:
        return 'eg_super_admin';
      case UserRole.manager:
        return 'eg_admin';
      case UserRole.seniorTechnician:
      case UserRole.technician:
      case UserRole.coldRoomTechnician:
        return 'technician';
      case UserRole.clientAdmin:
        return 'client_admin';
      case UserRole.client:
        return 'client';
    }
  }

  /// Backend technician `designation` for this role, or null.
  String? get designation {
    switch (this) {
      case UserRole.seniorTechnician:
        return seniorDesignation;
      case UserRole.technician:
        return juniorDesignation;
      case UserRole.coldRoomTechnician:
        return coldRoomDesignation;
      default:
        return null;
    }
  }

  static const seniorDesignation = 'Senior Service Engineer';
  static const juniorDesignation = 'Service Engineer';
  static const coldRoomDesignation = 'Cold Room Service Engineer';

  /// Designations still possible on older backend rows; parsed as
  /// [juniorDesignation].
  static const legacyJuniorDesignations = [
    'Junior Service Engineer',
    'Junior Technician',
  ];

  /// Whether [designation] is the (non-senior) Service Engineer designation,
  /// current or legacy.
  static bool isJuniorDesignation(String? designation) =>
      designation == juniorDesignation ||
      legacyJuniorDesignations.contains(designation);
}

/// A company the user is linked to through `company_user`.
class UserCompany {
  final int id;
  final String name;
  final String branchName;

  const UserCompany({
    required this.id,
    required this.name,
    this.branchName = '',
  });

  factory UserCompany.fromJson(Map<String, dynamic> json) {
    final rawId = json['id'] ?? json['company_id'] ?? json['company_link'];
    final id = rawId is num ? rawId.toInt() : int.tryParse('$rawId') ?? 0;
    return UserCompany(
      id: id,
      name: (json['name'] ?? json['company_name'])?.toString() ?? '',
      branchName: (json['branch_name'] ?? json['branchName'])?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'branch_name': branchName};
}

/// Parses `is_active` / `isActive` / `active` / `status` defensively so inactive
/// values (`false`, `0`, `'0'`, `'false'`, `'inactive'`, etc.) never slip
/// through as active.
bool parseUserIsActive(Map<String, dynamic> json, {bool defaultValue = true}) {
  final raw = json.containsKey('is_active')
      ? json['is_active']
      : (json.containsKey('isActive') ? json['isActive'] : json['active']);
  if (raw != null) {
    if (raw is bool) return raw;
    if (raw is num) return raw != 0;
    final normalized = raw.toString().trim().toLowerCase();
    if (normalized == 'false' ||
        normalized == '0' ||
        normalized == 'no' ||
        normalized == 'inactive' ||
        normalized == 'deactivated' ||
        normalized == 'disabled') {
      return false;
    }
    if (normalized == 'true' ||
        normalized == '1' ||
        normalized == 'yes' ||
        normalized == 'active') {
      return true;
    }
  }
  final status = json['status']?.toString().trim().toLowerCase();
  if (status == 'inactive' ||
      status == 'deactivated' ||
      status == 'disabled') {
    return false;
  }
  if (status == 'active') return true;
  return defaultValue;
}

class User {
  /// Backend `user.id` as a string.
  final String id;
  final String email;
  final String name;
  final UserRole role;
  final String phone;
  final String branchName;
  final String address;
  final String location;
  final String? designation;
  final List<UserCompany> companies;
  final bool isActive;
  final String? bio;
  final DateTime? dateOfBirth;
  final String? profilePictureUrl;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? createdBy;

  const User({
    required this.id,
    required this.email,
    required this.name,
    this.role = UserRole.client,
    this.phone = '',
    this.branchName = '',
    this.address = '',
    this.location = '',
    this.designation,
    this.companies = const [],
    this.isActive = true,
    this.bio,
    this.dateOfBirth,
    this.profilePictureUrl,
    this.createdAt,
    this.updatedAt,
    this.createdBy,
  });

  int get backendId => int.tryParse(id) ?? 0;

  /// The first linked company, used to lock company pickers for client roles.
  UserCompany? get primaryCompany => companies.isEmpty ? null : companies.first;

  /// Parses a backend user row (`auth/signIn` data, `auth/me`, `getAllUser`).
  factory User.fromBackend(Map<String, dynamic> json) {
    final links = json['company_user'];
    final companies = <UserCompany>[];
    if (links is List) {
      for (final link in links) {
        if (link is! Map) continue;
        final company = link['company'];
        if (company is Map) {
          final parsed = UserCompany.fromJson(
            Map<String, dynamic>.from(company),
          );
          if (parsed.id > 0) companies.add(parsed);
        } else {
          final linkId = link['company_link'] ?? link['company_id'];
          final id =
              linkId is num ? linkId.toInt() : int.tryParse('$linkId') ?? 0;
          if (id > 0) {
            companies.add(UserCompany(id: id, name: ''));
          }
        }
      }
    }
    // `getAllUser` flattens the links into `companies`.
    final flat = json['companies'];
    if (companies.isEmpty && flat is List) {
      for (final c in flat.whereType<Map>()) {
        final parsed = UserCompany.fromJson(Map<String, dynamic>.from(c));
        if (parsed.id > 0) companies.add(parsed);
      }
    }
    if (companies.isEmpty && json['company'] is Map) {
      final parsed = UserCompany.fromJson(
        Map<String, dynamic>.from(json['company'] as Map),
      );
      if (parsed.id > 0) companies.add(parsed);
    }
    if (companies.isEmpty) {
      final directId = json['company_link'] ?? json['company_id'];
      final id =
          directId is num ? directId.toInt() : int.tryParse('$directId') ?? 0;
      if (id > 0) {
        companies.add(
          UserCompany(
            id: id,
            name: json['company_name']?.toString() ?? '',
          ),
        );
      }
    }
    final designation = json['designation']?.toString();
    final rawBranch =
        (json['branch_name'] ?? json['branchName'])?.toString().trim();
    final resolvedBranch = (rawBranch != null && rawBranch.isNotEmpty)
        ? rawBranch
        : (companies.isNotEmpty ? companies.first.branchName : '');
    final isSuperAdminFlag =
        json['is_super_admin'] == true || json['isSuperAdmin'] == true;
    String? rawAccessLevel;
    for (final candidate in [
      json['access_level'],
      json['accessLevel'],
      json['role'],
    ]) {
      final text = candidate?.toString().trim() ?? '';
      if (text.isNotEmpty) {
        rawAccessLevel = text;
        break;
      }
    }
    return User(
      id: '${json['id']}',
      email: json['email']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      role: isSuperAdminFlag
          ? UserRole.superAdmin
          : UserRoleX.fromBackend(rawAccessLevel, designation),
      phone: json['phone']?.toString() ?? '',
      branchName: resolvedBranch,
      address: (json['address'] ?? json['company_address'])?.toString() ?? '',
      location: json['location']?.toString() ?? '',
      designation: designation,
      companies: companies,
      isActive: parseUserIsActive(json),
      bio: json['bio']?.toString(),
      dateOfBirth: DateTime.tryParse(json['date_of_birth']?.toString() ?? ''),
      profilePictureUrl: json['avatar_url']?.toString(),
      createdAt: DateTime.tryParse(json['created_at']?.toString() ?? ''),
      updatedAt: DateTime.tryParse(json['updated_at']?.toString() ?? ''),
      // Prefer created_by_name (the resolved name from getAllUser) over created_by (the ID/phone)
      createdBy: json['created_by_name']?.toString() ?? json['created_by']?.toString() ?? json['createdBy']?.toString(),
    );
  }

  /// Local session format (see [toJson]).
  factory User.fromJson(Map<String, dynamic> json) {
    return User(
      id: '${json['id']}',
      email: json['email']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      role: UserRoleX.fromKey(json['role'] as String?),
      phone: json['phone']?.toString() ?? '',
      branchName: (json['branchName'] ?? json['branch_name'])?.toString() ?? '',
      address: json['address']?.toString() ?? '',
      location: json['location']?.toString() ?? '',
      designation: json['designation']?.toString(),
      companies: (json['companies'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(UserCompany.fromJson)
          .toList(),
      isActive: parseUserIsActive(json),
      bio: json['bio']?.toString(),
      dateOfBirth: DateTime.tryParse(json['dateOfBirth']?.toString() ?? ''),
      profilePictureUrl: json['profilePictureUrl'] as String?,
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? ''),
      updatedAt: DateTime.tryParse(json['updatedAt']?.toString() ?? ''),
      createdBy: json['createdBy']?.toString() ?? json['created_by']?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'email': email,
      'name': name,
      'role': role.key,
      'phone': phone,
      'branchName': branchName,
      'address': address,
      'location': location,
      'designation': designation,
      'companies': companies.map((c) => c.toJson()).toList(),
      'isActive': isActive,
      'bio': bio,
      'dateOfBirth': dateOfBirth?.toIso8601String(),
      'profilePictureUrl': profilePictureUrl,
      'createdAt': createdAt?.toIso8601String(),
      'updatedAt': updatedAt?.toIso8601String(),
      'createdBy': createdBy,
    };
  }

  User copyWith({
    String? id,
    String? email,
    String? name,
    UserRole? role,
    String? phone,
    String? branchName,
    String? address,
    String? location,
    String? designation,
    List<UserCompany>? companies,
    bool? isActive,
    String? bio,
    DateTime? dateOfBirth,
    String? profilePictureUrl,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? createdBy,
  }) {
    return User(
      id: id ?? this.id,
      email: email ?? this.email,
      name: name ?? this.name,
      role: role ?? this.role,
      phone: phone ?? this.phone,
      branchName: branchName ?? this.branchName,
      address: address ?? this.address,
      location: location ?? this.location,
      designation: designation ?? this.designation,
      companies: companies ?? this.companies,
      isActive: isActive ?? this.isActive,
      bio: bio ?? this.bio,
      dateOfBirth: dateOfBirth ?? this.dateOfBirth,
      profilePictureUrl: profilePictureUrl ?? this.profilePictureUrl,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      createdBy: createdBy ?? this.createdBy,
    );
  }
}

class AuthTokens {
  final String accessToken;
  final String refreshToken;

  const AuthTokens({
    required this.accessToken,
    required this.refreshToken,
  });

  factory AuthTokens.fromJson(Map<String, dynamic> json) {
    return AuthTokens(
      accessToken: json['accessToken'] as String,
      refreshToken: json['refreshToken'] as String,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'accessToken': accessToken,
      'refreshToken': refreshToken,
    };
  }
}

class LoginRequest {
  final String email;
  final String password;

  const LoginRequest({
    required this.email,
    required this.password,
  });

  Map<String, dynamic> toJson() {
    return {
      'email': email,
      'password': password,
    };
  }
}

class RegisterRequest {
  final String email;
  final String password;
  final String name;

  const RegisterRequest({
    required this.email,
    required this.password,
    required this.name,
  });

  Map<String, dynamic> toJson() {
    return {
      'email': email,
      'password': password,
      'name': name,
    };
  }
}

class AuthResponse {
  final User user;
  final AuthTokens tokens;

  const AuthResponse({
    required this.user,
    required this.tokens,
  });

  factory AuthResponse.fromJson(Map<String, dynamic> json) {
    return AuthResponse(
      user: User.fromJson(json['user'] as Map<String, dynamic>),
      tokens: AuthTokens.fromJson(json['tokens'] as Map<String, dynamic>),
    );
  }
}
