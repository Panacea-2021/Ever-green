import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart';

import '../../../core/errors/failures.dart';
import '../../../core/network/api_client.dart';
import '../../auth/domain/models/user_model.dart';

final usersRepositoryProvider = Provider<UsersRepository>((ref) {
  return UsersRepository(ref.watch(apiClientProvider));
});

/// User account writes on `user/*`. Every method returns the backend
/// `message` on success so screens can show it verbatim.
class UsersRepository {
  final ApiClient _api;

  UsersRepository(this._api);

  /// `POST user/createUser`. Technician company links record their allocated
  /// sites without changing technician permissions. With
  /// [sendCredentials] the backend emails the login details; the returned
  /// message says so when that email could not be sent.
  Future<Either<Failure, String>> createUser({
    required String name,
    required String phone,
    required String email,
    required String password,
    required UserRole role,
    String branchName = '',
    String address = '',
    String location = '',
    List<int> companyIds = const [],
    bool sendCredentials = true,
    String? designation,
    String? avatarUrl,
  }) async {
    final result = await _api.post<dynamic>(
      'user/createUser',
      data: {
        'name': name,
        'phone': phone,
        'email': email,
        'password': password,
        'location': location,
        if (branchName.trim().isNotEmpty) 'branch_name': branchName.trim(),
        if (address.trim().isNotEmpty) 'address': address.trim(),
        'access_level': role.accessLevel,
        if (designation != null && designation.trim().isNotEmpty)
          'designation': designation.trim()
        else if (role.designation != null)
          'designation': role.designation,
        if (companyIds.isNotEmpty) 'company_link': companyIds,
        'send_credentials': sendCredentials,
        if (avatarUrl != null && avatarUrl.trim().isNotEmpty)
          'avatar_url': avatarUrl.trim(),
      },
    );
    return result.map((body) {
      final message = _message(body, 'User created');
      return sendCredentials && !emailSent(body)
          ? '$message, but the login email could not be sent'
          : message;
    });
  }

  /// `PUT user/updateUser/:id`. Self-updates may change name, email,
  /// location, bio, date of birth and avatar; the backend ignores role/company
  /// changes then. [password] (Super Admin only in the Users List) is hashed
  /// by the backend; pass null/empty to leave the current password unchanged.
  Future<Either<Failure, String>> updateUser(
    int id, {
    String? name,
    String? phone,
    String? email,
    UserRole? role,
    List<int>? companyIds,
    String? location,
    String? branchName,
    String? address,
    String? bio,
    DateTime? dateOfBirth,
    String? avatarUrl,
    String? designation,
    String? password,
  }) async {
    final result = await _api.put<dynamic>(
      'user/updateUser/$id',
      data: {
        if (name != null) 'name': name,
        if (phone != null) 'phone': phone,
        if (email != null) 'email': email,
        if (role != null) 'access_level': role.accessLevel,
        if (designation != null && designation.trim().isNotEmpty)
          'designation': designation.trim()
        else if (role?.designation != null)
          'designation': role!.designation,
        if (companyIds != null) 'company_link': companyIds,
        if (location != null) 'location': location,
        if (branchName != null) 'branch_name': branchName.trim(),
        if (address != null) 'address': address.trim(),
        if (bio != null) 'bio': bio,
        if (dateOfBirth != null)
          'date_of_birth': DateTime.utc(
            dateOfBirth.year,
            dateOfBirth.month,
            dateOfBirth.day,
          ).toIso8601String(),
        if (avatarUrl != null) 'avatar_url': avatarUrl,
        if (password != null && password.isNotEmpty) 'password': password,
      },
    );
    return result.map((body) => _message(body, 'Profile updated'));
  }

  /// `POST user/setUserActive {user_link, is_active}`.
  /// When deactivating a service engineer who still has live tickets, pass
  /// [reassignTo] so those tickets move before the account is closed.
  Future<Either<Failure, String>> setUserActive(
    int id, {
    required bool isActive,
    int? reassignTo,
  }) async {
    final result = await _api.post<dynamic>(
      'user/setUserActive',
      data: {
        'user_link': id,
        'is_active': isActive,
        if (reassignTo != null) 'reassign_to': reassignTo,
      },
    );
    return result.map(
      (body) =>
          _message(body, isActive ? 'User activated' : 'User deactivated'),
    );
  }

  /// Active tickets from a setUserActive conflict (`errors.active_tasks`).
  static List<TechnicianActiveTask> activeTasksFromFailure(Failure failure) {
    if (failure is! ServerFailure) return const [];
    final raw = failure.errors?['active_tasks'];
    if (raw is! List) return const [];
    return [
      for (final row in raw)
        if (row is Map)
          TechnicianActiveTask(
            taskId: int.tryParse('${row['task_id']}') ?? 0,
            ticketNo: '${row['ticket_no'] ?? ''}',
            name: '${row['name'] ?? ''}',
            status: '${row['status'] ?? ''}',
          ),
    ].where((t) => t.taskId > 0).toList();
  }

  /// True when deactivate was blocked because the engineer still has live work.
  static bool isActiveTasksConflict(Failure failure) {
    if (failure is! ServerFailure) return false;
    if (activeTasksFromFailure(failure).isNotEmpty) return true;
    if (failure.statusCode == 409) return true;
    final code = failure.errors?['code']?.toString();
    if (code == 'ACTIVE_TASKS') return true;
    return failure.message.toLowerCase().contains('active task');
  }

  /// `POST user/deleteUser {user_link}`.
  Future<Either<Failure, String>> deleteUser(int id) async {
    final result =
        await _api.post<dynamic>('user/deleteUser', data: {'user_link': id});
    return result.map((body) => _message(body, 'User deleted'));
  }

  /// `POST user/changePassword {current_password, new_password}` for the
  /// signed-in user. New password must be 6-20 characters.
  Future<Either<Failure, String>> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final result = await _api.post<dynamic>(
      'user/changePassword',
      data: {'current_password': currentPassword, 'new_password': newPassword},
    );
    return result.map((body) => _message(body, 'Password updated'));
  }

  /// `POST user/forgetPassword {phone}`. The backend emails the account's
  /// existing password to its registered email address.
  Future<Either<Failure, String>> forgotPassword(String phone) async {
    final result =
        await _api.post<dynamic>('user/forgetPassword', data: {'phone': phone});
    return result.map(
      (body) => _message(body, 'Password sent to your registered email'),
    );
  }

  /// Whether the backend reported the credentials email as sent.
  static bool emailSent(dynamic body) {
    if (body is! Map) return false;
    final sent = body['email_sent'] ??
        (body['data'] is Map ? body['data']['email_sent'] : null);
    return sent == true || sent == 'true';
  }

  String _message(dynamic body, String fallback) {
    final message = body is Map ? body['message']?.toString().trim() : null;
    return (message == null || message.isEmpty) ? fallback : message;
  }
}

/// One live ticket still assigned to a service engineer being deactivated.
class TechnicianActiveTask {
  const TechnicianActiveTask({
    required this.taskId,
    required this.ticketNo,
    required this.name,
    required this.status,
  });

  final int taskId;
  final String ticketNo;
  final String name;
  final String status;
}
