import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/permissions.dart';
import '../../../core/data/evergreen_repository.dart';
import '../../../core/models/backend_models.dart' show Company;
import '../../../core/router/routes.dart';
import '../../../shared/providers/auth_state_provider.dart';
import '../../auth/domain/models/user_model.dart';

/// `user/getAllUser` answers EverGreen admins (all users) and client admins
/// (users of their companies); the screen must also be routable.
bool canListUsers(UserRole role) =>
    _canQueryUsers(role) && Permissions.canAccessRoute(role, Routes.usersList);

bool _canQueryUsers(UserRole role) =>
    role == UserRole.superAdmin ||
    role == UserRole.manager ||
    role == UserRole.clientAdmin;

bool canDeleteUsers(UserRole role) => role == UserRole.superAdmin;

/// Roles an actor is allowed to assign when creating or editing a user.
/// - Only Super Admin may create another Super Admin (on Web).
/// - EG Manager cannot create or promote users to EG Manager or Super Admin.
/// - Company Manager (client admin) may only create Company POCs.
List<UserRole> creatableUserRolesFor(
  UserRole actor, {
  bool allowSuperAdmin = false,
}) =>
    UserRole.values.where((r) {
      if (r == UserRole.superAdmin &&
          !(allowSuperAdmin && actor == UserRole.superAdmin)) {
        return false;
      }
      if (actor == UserRole.manager &&
          (r == UserRole.manager || r == UserRole.superAdmin)) {
        return false;
      }
      if (actor == UserRole.clientAdmin) return r == UserRole.client;
      return true;
    }).toList();

/// Users visible to the signed-in admin (backend-scoped for client admins).
/// Empty for roles the backend refuses.
final usersListProvider = FutureProvider.autoDispose<List<User>>((ref) {
  cacheFor(ref, listCacheDuration);
  final role = ref.watch(currentUserRoleProvider);
  if (!_canQueryUsers(role)) {
    return Future.value(const <User>[]);
  }
  // Company Managers (client admins) only manage POC users of their companies.
  final accessLevel = role == UserRole.clientAdmin ? 'client' : null;
  return ref
      .watch(evergreenRepositoryProvider)
      .getUsers(accessLevel: accessLevel);
});

/// Returns the existing Company Manager's display name for [company] if one is
/// already assigned (excluding [excludeUserId] when editing that user), or null
/// when the company has no Company Manager.
String? existingCompanyManagerName({
  required Company company,
  required List<User> users,
  bool usersLoaded = true,
  String? excludeUserId,
}) {
  for (final u in users) {
    if (u.role != UserRole.clientAdmin) continue;
    if (excludeUserId != null && u.id == excludeUserId) continue;
    if (u.companies.any((c) => c.id == company.id)) {
      final name = u.name.trim();
      if (name.isNotEmpty) return name;
      final email = u.email.trim();
      return email.isNotEmpty ? email : 'Assigned';
    }
  }
  if (!usersLoaded &&
      (company.managerCount > 0 ||
          company.managerName.trim().isNotEmpty ||
          company.poc != null)) {
    final pocId = company.poc?.id.toString();
    if (excludeUserId != null && pocId == excludeUserId) return null;
    if (company.managerName.trim().isNotEmpty)
      return company.managerName.trim();
    if (company.poc != null && company.poc!.name.trim().isNotEmpty) {
      return company.poc!.name.trim();
    }
    return 'Assigned';
  }
  return null;
}

/// Maps `companyId -> existing Company Manager name` across [companies].
Map<int, String> existingCompanyManagersByCompany({
  required List<Company> companies,
  required List<User> users,
  bool usersLoaded = true,
  String? excludeUserId,
}) {
  final map = <int, String>{};
  for (final c in companies) {
    final name = existingCompanyManagerName(
      company: c,
      users: users,
      usersLoaded: usersLoaded,
      excludeUserId: excludeUserId,
    );
    if (name != null) map[c.id] = name;
  }
  return map;
}

/// Normalizes a phone string to digits only (taking the last 10 digits when a
/// country prefix such as +91 is included).
String normalizeMobileDigits(String raw) {
  final digits = raw.replaceAll(RegExp(r'\D'), '');
  if (digits.length > 10) return digits.substring(digits.length - 10);
  return digits;
}

/// Collects normalized 10-digit mobile numbers already belonging to [users] and
/// [companies], excluding [excludeUserId], [excludeCompanyId], and
/// [excludePhone].
Set<String> existingMobileNumbers({
  Iterable<User> users = const [],
  Iterable<Company> companies = const [],
  String? excludeUserId,
  int? excludeCompanyId,
  String? excludePhone,
}) {
  final result = <String>{};
  final excludedId = excludeUserId?.trim();
  final excludedPhoneNorm =
      excludePhone == null ? '' : normalizeMobileDigits(excludePhone);

  void addPhone(String? raw) {
    if (raw == null || raw.trim().isEmpty) return;
    final norm = normalizeMobileDigits(raw);
    if (norm.length != 10) return;
    if (excludedPhoneNorm.isNotEmpty && norm == excludedPhoneNorm) return;
    result.add(norm);
  }

  for (final u in users) {
    if (excludedId != null &&
        excludedId.isNotEmpty &&
        (u.id == excludedId || '${u.backendId}' == excludedId)) {
      continue;
    }
    addPhone(u.phone);
  }

  for (final c in companies) {
    if (excludeCompanyId != null && c.id == excludeCompanyId) continue;
    final pocId = c.poc?.id.toString();
    final pocMatchesExcluded =
        excludedId != null && excludedId.isNotEmpty && pocId == excludedId;
    if (!pocMatchesExcluded) {
      addPhone(c.poc?.phone);
    }
    addPhone(c.managerPhone);
    for (final client in c.clients) {
      final clientId = client['id']?.toString();
      if (excludedId != null &&
          excludedId.isNotEmpty &&
          clientId == excludedId) {
        continue;
      }
      addPhone('${client['phone'] ?? client['mobile'] ?? ''}');
    }
  }
  return result;
}

/// Returns a conflict message if [phone] already exists on another user or
/// company contact (excluding [excludeUserId], [excludeCompanyId], and
/// [excludePhone]), or `null` when unique.
String? duplicateMobileConflictMessage({
  required String phone,
  Iterable<User> users = const [],
  Iterable<Company> companies = const [],
  String? excludeUserId,
  int? excludeCompanyId,
  String? excludePhone,
}) {
  final normalized = normalizeMobileDigits(phone);
  if (normalized.length != 10) return null;
  final existing = existingMobileNumbers(
    users: users,
    companies: companies,
    excludeUserId: excludeUserId,
    excludeCompanyId: excludeCompanyId,
    excludePhone: excludePhone,
  );
  if (existing.contains(normalized)) {
    return 'Mobile number ($normalized) already exists. Please use a different mobile number.';
  }
  return null;
}

/// A managed application user (distinct from the logged-in auth [User]).
class AppUser {
  final String id;
  final String name;
  final String mobile;
  final UserRole role;

  /// Backend `is_active`; inactive users cannot sign in.
  final bool active;
  final String email;
  final String location;
  final String? designation;
  final List<UserCompany> companies;
  final String? avatarUrl;
  final DateTime? createdAt;
  final String? createdBy;

  const AppUser({
    required this.id,
    required this.name,
    required this.mobile,
    required this.role,
    this.active = true,
    this.email = '',
    this.location = '',
    this.designation,
    this.companies = const [],
    this.avatarUrl,
    this.createdAt,
    this.createdBy,
  });

  factory AppUser.fromUser(User user) => AppUser(
        id: user.id,
        name: user.name,
        mobile: user.phone,
        role: user.role,
        active: user.isActive,
        email: user.email,
        location: user.location,
        designation: user.designation,
        companies: user.companies,
        avatarUrl: user.profilePictureUrl,
        createdAt: user.createdAt,
        createdBy: user.createdBy,
      );

  bool get isActive => active;

  int get backendId => int.tryParse(id) ?? 0;

  String get companyNames => companies
      .map((c) => c.branchName.isEmpty ? c.name : '${c.name} - ${c.branchName}')
      .join(', ');

  AppUser copyWith({
    String? name,
    String? mobile,
    UserRole? role,
    bool? active,
  }) {
    return AppUser(
      id: id,
      name: name ?? this.name,
      mobile: mobile ?? this.mobile,
      role: role ?? this.role,
      active: active ?? this.active,
      email: email,
      location: location,
      designation: designation,
      companies: companies,
      avatarUrl: avatarUrl,
      createdAt: createdAt,
      createdBy: createdBy,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'mobile': mobile,
        'role': role.key,
        'active': active,
        'email': email,
      };

  factory AppUser.fromJson(Map<String, dynamic> json) {
    return AppUser(
      id: '${json['id']}',
      name: json['name'] as String? ?? '',
      mobile: json['mobile'] as String? ?? '',
      role: UserRoleX.fromKey(json['role'] as String?),
      active: parseUserIsActive(json),
      email: json['email'] as String? ?? '',
    );
  }
}

/// Mirrors [usersListProvider] as a plain list for widgets that only need the
/// current snapshot. To change users, call the backend and invalidate
/// [usersListProvider].
class UserNotifier extends StateNotifier<List<AppUser>> {
  UserNotifier() : super(const []);

  void setAll(List<AppUser> users) => state = users;

  void add(AppUser user) => state = [user, ...state];

  void toggleActive(String id) {
    state = [
      for (final u in state)
        if (u.id == id) u.copyWith(active: !u.active) else u,
    ];
  }

  void changeRole(String id, UserRole role) {
    state = [
      for (final u in state)
        if (u.id == id) u.copyWith(role: role) else u,
    ];
  }
}

final userProvider = StateNotifierProvider<UserNotifier, List<AppUser>>((ref) {
  final notifier = UserNotifier();
  ref.listen<AsyncValue<List<User>>>(
    usersListProvider,
    (_, next) => next.whenData(
      (users) => notifier.setAll(users.map(AppUser.fromUser).toList()),
    ),
    fireImmediately: true,
  );
  return notifier;
});

/// Counts of users per role, derived from [userProvider].
final userCountsByRoleProvider = Provider<Map<UserRole, int>>((ref) {
  final users = ref.watch(userProvider);
  final counts = <UserRole, int>{
    for (final r in UserRole.values) r: 0,
  };
  for (final u in users) {
    counts[u.role] = (counts[u.role] ?? 0) + 1;
  }
  return counts;
});

/// Technicians for assignment pickers (admins only; see [usersListProvider]).
final techniciansProvider = Provider<List<AppUser>>((ref) {
  return ref
      .watch(userProvider)
      .where((u) => u.role.isTechnicianLevel && u.active)
      .toList();
});
