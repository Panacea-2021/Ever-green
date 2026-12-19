import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;

import '../../../auth/domain/models/user_model.dart';

/// The kind of action that was performed.
enum AuditAction { created, updated, deleted, loggedIn, loggedOut, assigned }

/// The type of entity the action was performed on.
enum AuditEntity { user, task, amc, equipment, auth, issueType }

extension AuditActionX on AuditAction {
  String get label {
    switch (this) {
      case AuditAction.created:
        return 'Created';
      case AuditAction.updated:
        return 'Updated';
      case AuditAction.deleted:
        return 'Deleted';
      case AuditAction.loggedIn:
        return 'Logged In';
      case AuditAction.loggedOut:
        return 'Logged Out';
      case AuditAction.assigned:
        return 'Assigned';
    }
  }

  String get key => name;

  static AuditAction fromKey(String key) {
    return AuditAction.values.firstWhere(
      (a) => a.name == key,
      orElse: () => AuditAction.updated,
    );
  }

  /// Backend `audit_action` value (`logged_in`, ...).
  String get backendKey =>
      name.replaceAllMapped(RegExp('[A-Z]'), (m) => '_${m[0]!.toLowerCase()}');

  static AuditAction fromBackend(dynamic key) {
    return AuditAction.values.firstWhere(
      (a) => a.backendKey == '$key' || a.name == '$key',
      orElse: () => AuditAction.updated,
    );
  }
}

extension AuditEntityX on AuditEntity {
  String get label {
    switch (this) {
      case AuditEntity.user:
        return 'User';
      case AuditEntity.task:
        return 'Task';
      case AuditEntity.amc:
        return 'AMC';
      case AuditEntity.equipment:
        return 'Equipment';
      case AuditEntity.auth:
        return 'Auth';
      case AuditEntity.issueType:
        return 'Issue Type';
    }
  }

  /// Backend `audit_entity` value (`issue_type`, ...).
  String get key => this == AuditEntity.issueType ? 'issue_type' : name;

  static AuditEntity fromKey(String key) {
    return AuditEntity.values.firstWhere(
      (e) => e.key == key || e.name == key,
      orElse: () => AuditEntity.task,
    );
  }
}

/// A single audit trail entry: who did what, to which entity, and when.
class AuditLogEntry {
  final String id;
  final int? actorId;
  final String actorName;
  final String actorRole;
  final String rawActorRole;
  final String actorPhone;
  final String actorEmail;
  final AuditAction action;
  final AuditEntity entity;
  final String entityName;
  final String? details;
  final DateTime timestamp;

  /// Converts JSON audit metadata into compact human-readable field changes.
  String get displayDetails {
    final raw = details?.trim();
    if (raw == null || raw.isEmpty) return '';
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final entries = decoded.entries.map((entry) {
          final key = entry.key.toString();
          final label = switch (key) {
            'is_active' => 'Status',
            'access_level' => 'Access type',
            _ => key
                .split('_')
                .map(
                  (part) => part.isEmpty
                      ? part
                      : '${part[0].toUpperCase()}${part.substring(1)}',
                )
                .join(' '),
          };
          final value = entry.value;
          final readable = key == 'is_active' && value is bool
              ? (value ? 'Active' : 'Inactive')
              : value is bool
                  ? (value ? 'Yes' : 'No')
                  : value == null
                      ? 'Cleared'
                      : value is Map || value is List
                          ? jsonEncode(value)
                          : '$value';
          return '$label: $readable';
        }).toList();
        if (entries.isNotEmpty) return entries.join(' · ');
      }
    } catch (_) {
      // Older audit rows contain plain text rather than JSON.
    }
    return raw;
  }

  const AuditLogEntry({
    required this.id,
    this.actorId,
    required this.actorName,
    required this.actorRole,
    this.rawActorRole = '',
    this.actorPhone = '',
    this.actorEmail = '',
    required this.action,
    required this.entity,
    required this.entityName,
    required this.timestamp,
    this.details,
  });

  static String _normalizePhone10(String raw) {
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return '';
    return digits.length > 10 ? digits.substring(digits.length - 10) : digits;
  }

  bool _matchesUserRole(UserRole role) {
    final raw = rawActorRole.trim().toLowerCase();
    final label = actorRole.trim().toLowerCase();
    if (raw.isEmpty && label.isEmpty) return true;
    final roleAccess = role.accessLevel.toLowerCase();
    if (raw.isNotEmpty) {
      if (raw == roleAccess) return true;
      if (role == UserRole.seniorTechnician && raw == 'senior_technician') {
        return true;
      }
      // Backend emits canonical role keys; if raw mismatches, reject.
      if (const {
        'eg_super_admin',
        'eg_admin',
        'senior_technician',
        'technician',
        'client_admin',
        'client',
      }.contains(raw)) {
        return false;
      }
    }
    if (label.isEmpty) return true;
    return switch (role) {
      UserRole.superAdmin => label == 'super admin' || label == 'eg_super_admin',
      UserRole.manager =>
        label == 'eg manager' || label == 'manager' || label == 'eg_admin',
      UserRole.seniorTechnician =>
        label == 'senior service engineer' ||
            label == 'jr. service engineer' ||
            label == 'service engineer' ||
            label == 'senior_technician' ||
            label == 'technician',
      UserRole.technician || UserRole.coldRoomTechnician =>
        label == 'service engineer' ||
            label == 'cold room service engineer' ||
            label == 'technician',
      UserRole.clientAdmin =>
        label == 'company manager' || label == 'client_admin',
      UserRole.client => label == 'poc' || label == 'client',
    };
  }

  /// True only when this audit entry was performed by [user].
  bool isOwnedByUser(User? user) {
    if (user == null) return false;
    if (!_matchesUserRole(user.role)) return false;
    final userBackendId = user.backendId;
    if (actorId != null && actorId! > 0 && userBackendId > 0) {
      return actorId == userBackendId;
    }

    final entryPhone = _normalizePhone10(actorPhone);
    final userPhone = _normalizePhone10(user.phone);
    if (entryPhone.isNotEmpty && userPhone.isNotEmpty) {
      return entryPhone == userPhone;
    }

    final entryEmail = actorEmail.trim().toLowerCase();
    final userEmail = user.email.trim().toLowerCase();
    if (entryEmail.isNotEmpty && userEmail.isNotEmpty) {
      return entryEmail == userEmail;
    }

    final entryName = actorName.trim().toLowerCase();
    final userName = user.name.trim().toLowerCase();
    if (entryName.isEmpty ||
        entryName == 'unknown' ||
        userName.isEmpty ||
        entryName != userName) {
      return false;
    }
    return _matchesUserRole(user.role);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'actorName': actorName,
        'actorRole': actorRole,
        'action': action.key,
        'entity': entity.key,
        'entityName': entityName,
        'details': details,
        'timestamp': timestamp.toIso8601String(),
      };

  factory AuditLogEntry.fromJson(Map<String, dynamic> json) {
    return AuditLogEntry(
      id: json['id'] as String,
      actorName: json['actorName'] as String? ?? 'Unknown',
      actorRole: json['actorRole'] as String? ?? '',
      action: AuditActionX.fromKey(json['action'] as String? ?? 'updated'),
      entity: AuditEntityX.fromKey(json['entity'] as String? ?? 'task'),
      entityName: json['entityName'] as String? ?? '',
      details: json['details'] as String?,
      timestamp: DateTime.tryParse(json['timestamp'] as String? ?? '') ??
          DateTime.now(),
    );
  }

  /// A `getAuditLogs` row.
  factory AuditLogEntry.fromBackend(Map<String, dynamic> json) {
    String str(dynamic v) => v == null ? '' : '$v'.trim();
    int? parseInt(dynamic v) {
      if (v is int) return v;
      if (v is num) return v.toInt();
      return int.tryParse(str(v));
    }

    final actorMap = json['actor'] is Map
        ? Map<String, dynamic>.from(json['actor'] as Map)
        : null;
    final rawRole = str(
      json['actor_role'] ??
          json['actorRole'] ??
          actorMap?['access_level'] ??
          actorMap?['role'] ??
          json['access_level'] ??
          json['role'],
    );
    final actorName =
        str(json['actor_name']).isNotEmpty ? str(json['actor_name']) : str(actorMap?['name']);
    return AuditLogEntry(
      id: str(json['id']),
      actorId: parseInt(
        json['actor_id'] ??
            json['actor_link'] ??
            actorMap?['id'],
      ),
      actorName: actorName.isEmpty ? 'Unknown' : actorName,
      actorRole: _roleLabel(rawRole),
      rawActorRole: rawRole,
      actorPhone: str(
        json['actor_phone'] ??
            json['actor_mobile'] ??
            actorMap?['phone'],
      ),
      actorEmail: str(
        json['actor_email'] ??
            actorMap?['email'],
      ),
      action: AuditActionX.fromBackend(json['action']),
      entity: AuditEntityX.fromKey(str(json['entity'])),
      entityName: str(json['entity_name']),
      details: str(json['details']).isEmpty ? null : str(json['details']),
      timestamp: DateTime.tryParse(str(json['created_at']))?.toLocal() ??
          DateTime.now(),
    );
  }

  /// Backend access levels shown with the app's role labels.
  static String _roleLabel(String role) {
    switch (role) {
      case 'eg_super_admin':
        return 'Super Admin';
      case 'eg_admin':
        return kIsWeb ? 'EG Manager' : 'Manager';
      case 'senior_technician':
        return 'Senior Service Engineer';
      case 'technician':
        return 'Service Engineer';
      case 'client_admin':
        return 'Company Manager';
      case 'client':
        return 'POC';
      default:
        return role;
    }
  }
}
