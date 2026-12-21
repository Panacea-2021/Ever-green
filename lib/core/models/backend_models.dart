// Typed views of EverGreen backend rows (Prisma snake_case JSON). Parsing is
// tolerant: unknown or missing fields fall back to empty values so one bad row
// never breaks a list.

import 'dart:convert' show jsonDecode;

import '../utils/date_parse.dart';
import '../utils/task_meta.dart';

int _int(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
int? _intOrNull(dynamic v) =>
    v == null ? null : (v is num ? v.toInt() : int.tryParse('$v'));
String _str(dynamic v) => v == null ? '' : '$v';
String? _strOrNull(dynamic v) {
  if (v == null) return null;
  final s = '$v'.trim();
  return s.isEmpty ? null : s;
}

DateTime? _date(dynamic v) => parseBackendDateTime(v);
bool? _boolOrNull(dynamic v) => v is bool ? v : null;
Map<String, dynamic>? _map(dynamic v) => v is Map<String, dynamic> ? v : null;

/// Returns the first non-null Map found under any of [keys] in [json],
/// unwrapping a nested `user`/`data` object when present is NOT done here;
/// callers handle nesting.
Map<String, dynamic>? _firstMap(Map<String, dynamic> json, List<String> keys) {
  for (final k in keys) {
    final v = json[k];
    if (v is Map<String, dynamic>) return v;
    if (v is Map) return v.map((kk, vv) => MapEntry('$kk', vv));
  }
  return null;
}

/// Extracts a deduplicated list of image URLs/paths from [candidates],
/// supporting lists, JSON-encoded arrays, maps with URL keys, and strings.
List<String> _extractImageUrls(List<dynamic> candidates) {
  final result = <String>[];
  final seen = <String>{};

  void addValue(String value) {
    final v = value.trim();
    if (v.isEmpty || v.toLowerCase() == 'null') return;
    if (seen.add(v)) result.add(v);
  }

  void collect(dynamic raw) {
    if (raw == null) return;
    if (raw is List) {
      for (final e in raw) {
        collect(e);
      }
      return;
    }
    if (raw is Map) {
      final url = raw['url'] ??
          raw['image_url'] ??
          raw['imageUrl'] ??
          raw['path'] ??
          raw['file'];
      collect(url);
      return;
    }
    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty || trimmed.toLowerCase() == 'null') return;
      if (trimmed.startsWith('[')) {
        try {
          final decoded = jsonDecode(trimmed);
          if (decoded is List) {
            collect(decoded);
            return;
          }
        } catch (_) {}
      }
      addValue(trimmed);
    }
  }

  for (final candidate in candidates) {
    collect(candidate);
  }
  return result;
}

int? _extractRating(Map<String, dynamic> task, Map<String, dynamic> json) {
  int? parseOne(dynamic v) {
    if (v == null) return null;
    if (v is num) {
      final r = v.round();
      return r > 0 ? r.clamp(1, 5) : null;
    }
    if (v is Map) {
      return parseOne(
        v['rating'] ?? v['client_rating'] ?? v['stars'] ?? v['score'],
      );
    }
    final s = '$v'.trim();
    if (s.isEmpty || s.toLowerCase() == 'null') return null;
    final n = num.tryParse(s);
    if (n == null) return null;
    final r = n.round();
    return r > 0 ? r.clamp(1, 5) : null;
  }

  final candidates = <dynamic>[
    task['rating'],
    task['client_rating'],
    task['task_rating'],
    task['stars'],
    task['rate'],
    _map(task['task_feedback'])?['rating'],
    _map(task['client_signature'])?['rating'],
    _map(task['service_report'])?['rating'],
    _map(task['report'])?['rating'],
    if (task['feedback'] is Map) task['feedback'],
    if (task['feedbacks'] is List)
      for (final f in (task['feedbacks'] as List).reversed)
        if (f is Map) f,
    json['rating'],
    json['client_rating'],
    json['task_rating'],
    json['stars'],
    json['rate'],
    _map(json['task_feedback'])?['rating'],
    _map(json['client_signature'])?['rating'],
    _map(json['service_report'])?['rating'],
    _map(json['report'])?['rating'],
    _map(json['task_user'])?['rating'],
    if (json['feedbacks'] is List)
      for (final f in (json['feedbacks'] as List).reversed)
        if (f is Map) f,
  ];
  for (final c in candidates) {
    final parsed = parseOne(c);
    if (parsed != null) return parsed;
  }
  return null;
}

String? _extractFeedback(Map<String, dynamic> task, Map<String, dynamic> json) {
  String? parseOne(dynamic v) {
    if (v == null) return null;
    if (v is Map) {
      return _firstNonEmpty([
        v['feedback'],
        v['client_feedback'],
        v['comment'],
        v['comments'],
        v['notes'],
      ]).trim().letOrNull();
    }
    return _strOrNull(v);
  }

  final candidates = <dynamic>[
    task['feedback'],
    task['client_feedback'],
    _map(task['task_feedback'])?['feedback'] ??
        _map(task['task_feedback'])?['comment'],
    _map(task['client_signature'])?['feedback'] ??
        _map(task['client_signature'])?['comment'],
    _map(task['service_report'])?['feedback'],
    _map(task['report'])?['feedback'],
    if (task['feedbacks'] is List)
      for (final f in (task['feedbacks'] as List).reversed)
        if (f is Map) f,
    json['feedback'],
    json['client_feedback'],
    _map(json['task_feedback'])?['feedback'] ??
        _map(json['task_feedback'])?['comment'],
    _map(json['client_signature'])?['feedback'] ??
        _map(json['client_signature'])?['comment'],
    _map(json['task_user'])?['feedback'],
    if (json['feedbacks'] is List)
      for (final f in (json['feedbacks'] as List).reversed)
        if (f is Map) f,
  ];
  for (final c in candidates) {
    final parsed = parseOne(c);
    if (parsed != null) return parsed;
  }
  return null;
}

extension _NonEmptyStringExt on String {
  String? letOrNull() => trim().isEmpty ? null : trim();
}

/// Returns the first non-empty string among [values].
String _firstNonEmpty(List<dynamic> values) {
  for (final v in values) {
    if (v == null) continue;
    final s = '$v'.trim();
    if (s.isNotEmpty && s.toLowerCase() != 'null') return s;
  }
  return '';
}

/// `company.service_type`.
enum CompanyServiceType {
  amc('amc', 'AMC'),
  nonAmc('non_amc', 'Non-AMC'),
  regular('regular', 'Regular');

  const CompanyServiceType(this.key, this.label);
  final String key;
  final String label;

  static CompanyServiceType? fromKey(dynamic key) {
    if (key == null) return null;
    final k = '$key'.trim().toLowerCase();
    for (final t in values) {
      if (t.key == k) return t;
    }
    return null;
  }
}

/// `company.amc_type` (only for AMC companies).
enum AmcType {
  cAmc('c_amc', 'C-AMC'),
  ncAmc('nc_amc', 'NC-AMC');

  const AmcType(this.key, this.label);
  final String key;
  final String label;

  static AmcType? fromKey(dynamic key) {
    if (key == null) return null;
    final k = '$key'.trim().toLowerCase();
    for (final t in values) {
      if (t.key == k) return t;
    }
    return null;
  }
}

/// `tasks.status` / `task_user.status`.
enum TaskStatus {
  open('open', 'Open'),
  hold('hold', 'On Hold'),
  inProgress('in_progress', 'In Progress'),
  completed('completed', 'Completed'),
  closed('closed', 'Closed');

  const TaskStatus(this.key, this.label);
  final String key;
  final String label;

  static TaskStatus fromKey(dynamic key) {
    for (final s in values) {
      if (s.key == key) return s;
    }
    return TaskStatus.open;
  }
}

/// `tasks.call_type`.
enum CallType {
  amcPreventiveMaintenance('amc_preventive_maintenance', 'AMC / PM'),
  breakdown('breakdown', 'Breakdown'),
  service('service', 'Service');

  const CallType(this.key, this.label);
  final String key;
  final String label;

  static CallType? fromKey(dynamic key) {
    final normalized = key == null ? '' : '$key'.trim().toLowerCase();
    if (normalized.isEmpty) return null;
    for (final c in values) {
      if (c.key == normalized || c.label.toLowerCase() == normalized) {
        return c;
      }
    }
    return null;
  }
}

/// A row of `issue_type`: the issue types offered when raising a task.
/// Built-in rows carry the legacy [callType] older apps still send.
class IssueType {
  final int id;
  final String name;
  final CallType? callType;
  final bool isActive;

  const IssueType({
    required this.id,
    required this.name,
    this.callType,
    this.isActive = true,
  });

  factory IssueType.fromJson(Map<String, dynamic> json) => IssueType(
        id: _int(json['id']),
        name: _str(json['name']),
        callType: CallType.fromKey(json['call_type']),
        isActive: json['is_active'] != false,
      );
}

/// Admin-managed service type set on equipment (e.g. "Chiller AMC").
class ServiceType {
  final int id;
  final String name;
  final bool isActive;

  const ServiceType({
    required this.id,
    required this.name,
    this.isActive = true,
  });

  factory ServiceType.fromJson(Map<String, dynamic> json) => ServiceType(
        id: _int(json['id']),
        name: _str(json['name']),
        isActive: json['is_active'] != false,
      );

  /// `equipment.service_type` (`{id, name}`), or null.
  static ServiceType? fromNullable(Object? json) {
    final m = _map(json);
    return m == null ? null : ServiceType.fromJson(m);
  }
}

final RegExp _ticketNumberDigitsRe = RegExp(r'\d+');

/// Formats a ticket number as `EG-XXXXX` with exactly 5 digits (zero-padded
/// or limited to the last 5 digits when longer, e.g. `1` -> `EG-00001`,
/// `TKT-12` -> `EG-00012`, `EG-202600042` -> `EG-00042`).
String formatTicketNo(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  final matches = _ticketNumberDigitsRe.allMatches(trimmed).toList();
  if (matches.isEmpty) return trimmed;
  final digits = matches.last.group(0)!;
  final normalized = digits.length > 5
      ? digits.substring(digits.length - 5)
      : digits.padLeft(5, '0');
  return 'EG-$normalized';
}

/// The ticket that blocks raising another one on the same equipment.
class ActiveEquipmentTask {
  final int id;
  final String ticketNo;
  final String name;
  final TaskStatus status;
  final int? equipmentId;

  String get displayTicketNo => formatTicketNo(ticketNo);

  const ActiveEquipmentTask({
    required this.id,
    required this.ticketNo,
    required this.name,
    required this.status,
    this.equipmentId,
  });

  factory ActiveEquipmentTask.fromJson(Map<String, dynamic> json) =>
      ActiveEquipmentTask(
        id: _int(json['id']),
        ticketNo: _str(json['ticket_no']),
        name: _str(json['name']),
        status: TaskStatus.fromKey(json['status']),
        equipmentId: json['equipment_link'] == null
            ? null
            : _int(json['equipment_link']),
      );
}

/// `hold_reason.hold`.
enum HoldType {
  spareRequired('spare_required', 'Spare required'),
  expertServiceRequired('expert_service_required', 'Expert service required'),
  gatePass('gate_pass', 'Gate pass'),
  clientHold('client_hold', 'Client hold'),
  others('others', 'Others');

  const HoldType(this.key, this.label);
  final String key;
  final String label;

  static HoldType fromKey(dynamic key) {
    final normalized =
        key?.toString().trim().toLowerCase().replaceAll(RegExp(r'[\s-]+'), '_');
    for (final h in values) {
      if (h.key == normalized) return h;
    }
    return HoldType.others;
  }
}

/// `equipment.tm_frequency`.
enum TmFrequency {
  daily('daily', 'Daily'),
  weekly('weekly', 'Weekly'),
  biweekly('biweekly', 'Bi-weekly'),
  monthly('monthly', 'Monthly'),
  biMonthly('bi_monthly', 'Bi-monthly'),
  triMonthly('tri_monthly', 'Tri-monthly'),
  quarterly('quarterly', 'Quarterly'),
  semiAnnual('semi_annual', 'Semi-annual'),
  annual('annual', 'Annual');

  const TmFrequency(this.key, this.label);
  final String key;
  final String label;

  static TmFrequency? fromKey(dynamic key) {
    for (final f in values) {
      if (f.key == key) return f;
    }
    return null;
  }
}

/// `tasks.priority`.
enum TaskPriorityLevel {
  low('low', 'Low'),
  medium('medium', 'Medium'),
  high('high', 'High'),
  critical('critical', 'Critical');

  const TaskPriorityLevel(this.key, this.label);
  final String key;
  final String label;

  static TaskPriorityLevel fromKey(dynamic key) {
    for (final p in values) {
      if (p.key == key) return p;
    }
    return TaskPriorityLevel.medium;
  }
}

/// `tasks.approval`.
enum ApprovalStage {
  requested('requested', 'Requested'),
  approved('approved', 'Approved'),
  assigned('assigned', 'Assigned'),
  inService('in_service', 'In Service'),
  completed('completed', 'Completed'),
  confirmed('confirmed', 'Confirmed'),
  rejected('rejected', 'Rejected');

  const ApprovalStage(this.key, this.label);
  final String key;
  final String label;

  static ApprovalStage fromKey(dynamic key) {
    for (final a in values) {
      if (a.key == key) return a;
    }
    return ApprovalStage.requested;
  }
}

/// `equipment.status`.
enum EquipmentCondition {
  operational('operational', 'Operational'),
  underMaintenance('under_maintenance', 'Under Maintenance'),
  faulty('faulty', 'Faulty'),
  retired('retired', 'Retired');

  const EquipmentCondition(this.key, this.label);
  final String key;
  final String label;

  static EquipmentCondition fromKey(dynamic key) {
    for (final c in values) {
      if (c.key == key) return c;
    }
    return EquipmentCondition.operational;
  }
}

class Company {
  final int id;
  final String name;
  final String branchName;
  final String email;
  final String? gstNumber;
  final String? location;
  final String? imageUrl;
  final CompanyServiceType? serviceType;
  final AmcType? amcType;
  final DateTime? startDate;
  final DateTime? endDate;
  final bool isActive;
  final List<Equipment> equipment;
  final bool isUndertaking;
  final String? parentCompanyName;
  final int childCompanyCount;

  /// Client admin linked to the company (`poc_details.user`), if any.
  final TaskPerson? poc;
  final String? pocEmail;

  /// All POC (client) users linked to this company, from `clients`.
  final List<Map<String, dynamic>> clients;

  /// Company manager (a linked user whose role contains "Manager"), if any.
  final String managerName;
  final String managerPhone;
  final int managerCount;

  final Map<String, dynamic> raw;

  const Company({
    required this.id,
    required this.name,
    this.branchName = '',
    this.email = '',
    this.gstNumber,
    this.location,
    this.imageUrl,
    this.serviceType,
    this.amcType,
    this.startDate,
    this.endDate,
    this.isActive = true,
    this.equipment = const [],
    this.isUndertaking = false,
    this.parentCompanyName,
    this.childCompanyCount = 0,
    this.poc,
    this.pocEmail,
    this.clients = const [],
    this.managerName = '',
    this.managerPhone = '',
    this.managerCount = 0,
    this.raw = const {},
  });

  String get displayName => branchName.isEmpty ? name : '$name - $branchName';

  /// "AMC · C AMC", "Non-AMC", or "" when unset.
  String get serviceLabel {
    if (serviceType == null) return '';
    if (serviceType == CompanyServiceType.amc) {
      // Show only the AMC category (C-AMC / NC-AMC). Plain AMC (no category)
      // shows nothing so the cell renders a dash instead of a bare "AMC".
      return amcType?.label ?? '';
    }
    return serviceType!.label;
  }

  /// Expired only once the end day is before today, so the last day itself is
  /// still valid and the company expires the next day. Compares dates only.
  bool get isAmcExpired {
    if (serviceType != CompanyServiceType.amc || endDate == null) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final end = DateTime(endDate!.year, endDate!.month, endDate!.day);
    return end.isBefore(today);
  }

  factory Company.fromJson(Map<String, dynamic> json) {
    // Accept several possible backend shapes for the linked company manager /
    // POC user so the name is recovered regardless of the exact key used.
    final pocUser = _firstMap(json, const [
      'poc_details',
      'pocDetails',
      'poc',
      'point_of_contact',
      'pointOfContact',
    ]);
    final managerUser = _firstMap(json, const [
      'manager_details',
      'managerDetails',
      'manager',
      'company_manager',
      'companyManager',
      'admin_details',
      'adminDetails',
      'admin',
      'client_admin',
      'clientAdmin',
    ]);
    final managerCount = json['managerCount'] != null
        ? _int(json['managerCount'])
        : (json['managers'] is List
            ? (json['managers'] as List).length
            : ((managerUser != null || pocUser != null) ? 1 : 0));
    return Company(
      id: _int(json['id']),
      name: _str(json['name']),
      branchName: _str(json['branch_name']),
      email: _str(json['email']),
      gstNumber: _strOrNull(json['gst_number']),
      location: _strOrNull(json['location']),
      imageUrl: _strOrNull(
        json['image_url'] ??
            json['imageUrl'] ??
            json['logo_url'] ??
            json['logo'] ??
            json['avatar_url'] ??
            json['photo'] ??
            json['image'],
      ),
      serviceType: CompanyServiceType.fromKey(json['service_type']),
      amcType: AmcType.fromKey(json['amc_type']),
      startDate: _date(json['start_date']),
      endDate: _date(json['end_date']),
      isActive: json['is_active'] != false,
      isUndertaking: json['is_undertaking'] == true,
      parentCompanyName: _strOrNull(_map(json['parent'])?['name']),
      childCompanyCount: (json['children'] as List? ?? const []).length,
      equipment: (json['equipment'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(Equipment.fromJson)
          .toList(),
      poc: TaskPerson.fromJson(pocUser?['user'] is Map
          ? pocUser!['user'] as Map<String, dynamic>
          : pocUser),
      pocEmail: _strOrNull(
          (pocUser?['user'] is Map ? pocUser!['user'] : pocUser)?['email']),
      clients: (json['clients'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(),
      managerName: _firstNonEmpty([
        json['managerName'],
        json['manager_name'],
        json['companyManagerName'],
        json['company_manager_name'],
        json['adminName'],
        json['admin_name'],
        json['pocName'],
        json['poc_name'],
        (managerUser?['user'] is Map ? managerUser!['user']['name'] : null),
        managerUser?['name'],
        managerUser?['full_name'],
        (pocUser?['user'] is Map ? pocUser!['user']['name'] : null),
        pocUser?['name'],
        pocUser?['full_name'],
      ]),
      managerPhone: _firstNonEmpty([
        json['managerPhone'],
        json['manager_phone'],
        json['companyManagerPhone'],
        json['company_manager_phone'],
        json['adminPhone'],
        json['admin_phone'],
        json['pocPhone'],
        json['poc_phone'],
        (managerUser?['user'] is Map ? managerUser!['user']['phone'] : null),
        managerUser?['phone'],
        (pocUser?['user'] is Map ? pocUser!['user']['phone'] : null),
        pocUser?['phone'],
      ]),
      managerCount: managerCount,
      raw: json,
    );
  }
}

class Equipment {
  final int id;
  final String name;
  final String? make;
  final String? model;
  final String egSerialNumber;
  final String? serialNumber;
  final String? specifications;
  final String? imageUrl;
  final DateTime? manufacturerDate;
  final String? location;
  final String? floor;
  final String? description;
  final TmFrequency? tmFrequency;
  final int? companyId;
  final Company? company;
  final String? manual;
  final bool isActive;
  final EquipmentCondition status;
  final String? type;
  final DateTime? installedAt;
  final DateTime? verifiedAt;
  final TaskPerson? verifier;
  final ServiceType? serviceType;
  final String? createdByName;
  final DateTime? createdAt;
  final Map<String, dynamic> raw;

  const Equipment({
    required this.id,
    required this.name,
    required this.egSerialNumber,
    this.make,
    this.model,
    this.serialNumber,
    this.specifications,
    this.imageUrl,
    this.manufacturerDate,
    this.location,
    this.floor,
    this.description,
    this.tmFrequency,
    this.companyId,
    this.company,
    this.manual,
    this.isActive = true,
    this.status = EquipmentCondition.operational,
    this.type,
    this.installedAt,
    this.verifiedAt,
    this.verifier,
    this.serviceType,
    this.createdByName,
    this.createdAt,
    this.raw = const {},
  });

  factory Equipment.fromJson(Map<String, dynamic> json) {
    final rawCompany =
        json['company'] ?? json['company_details'] ?? json['companyDetails'];
    final company = rawCompany is Map<String, dynamic>
        ? rawCompany
        : (rawCompany is Map
            ? rawCompany.map((k, v) => MapEntry('$k', v))
            : null);
    // If the backend returns the company as a plain string/address, treat it
    // as the company name so it is not lost.
    final companyFromString = rawCompany is String ? rawCompany : null;
    return Equipment(
      id: _int(json['id']),
      name: _str(json['name'] ??
          json['equipment_name'] ??
          json['equipmentName'] ??
          json['title'] ??
          json['equipmentName']),
      make: _strOrNull(json['make'] ?? json['manufacturer']),
      model: _strOrNull(
          json['model'] ?? json['model_number'] ?? json['modelNumber']),
      egSerialNumber: _str(json['eg_serial_number'] ??
          json['egSerialNumber'] ??
          json['serial'] ??
          json['asset_number']),
      serialNumber: _strOrNull(json['serial_number'] ?? json['serialNumber']),
      specifications: _strOrNull(json['specifications']),
      imageUrl: () {
        final extracted = _extractImageUrls([
          json['image_url'],
          json['imageUrl'],
          json['image_urls'],
          json['imageUrls'],
          json['photo'],
          json['image'],
          json['images'],
        ]);
        return extracted.isNotEmpty ? extracted.first : null;
      }(),
      manufacturerDate:
          _date(json['manufacturer_date'] ?? json['manufacturerDate']),
      location: _strOrNull(json['location'] ??
          json['address'] ??
          json['company_address'] ??
          json['site'] ??
          json['site_address']),
      floor:
          _strOrNull(json['floor'] ?? json['floor_name'] ?? json['floorName']),
      description: _strOrNull(json['description']),
      tmFrequency:
          TmFrequency.fromKey(json['tm_frequency'] ?? json['tmFrequency']),
      companyId: _intOrNull(
          json['company_link'] ?? json['companyId'] ?? json['company_id']),
      company: company == null && companyFromString == null
          ? null
          : (company == null
              ? Company(id: 0, name: companyFromString!, branchName: '')
              : Company.fromJson(company)),
      manual: _strOrNull(json['manual']),
      isActive: json['is_active'] != false,
      status: EquipmentCondition.fromKey(json['status']),
      type: _strOrNull(json['type'] ??
          json['category'] ??
          json['equipment_type'] ??
          json['equipmentType']),
      installedAt: _date(json['installed_at'] ?? json['installedAt']),
      verifiedAt: _date(json['verified_at'] ?? json['verifiedAt']),
      verifier: (json['verified_by'] ?? json['verifier']) is Map
          ? TaskPerson.fromJson(
              (json['verified_by'] ?? json['verifier']) as Map<String, dynamic>)
          : null,
      serviceType:
          ServiceType.fromNullable(json['service_type'] ?? json['serviceType']),
      createdByName:
          _strOrNull(json['created_by_name'] ?? json['createdByName']),
      createdAt: _date(json['created_at'] ?? json['createdAt']),
      raw: json,
    );
  }
}

class HoldReason {
  final int id;
  final HoldType hold;
  final bool isActive;
  final String? sparePartNumber;
  final String? image;
  final String? reason;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const HoldReason({
    required this.id,
    required this.hold,
    this.isActive = false,
    this.sparePartNumber,
    this.image,
    this.reason,
    this.createdAt,
    this.updatedAt,
  });

  factory HoldReason.fromJson(Map<String, dynamic> json) => HoldReason(
        id: _int(json['id']),
        hold: HoldType.fromKey(json['hold']),
        isActive: json['is_active'] == true,
        sparePartNumber: _strOrNull(json['spare_part_number']),
        image: _strOrNull(json['image']),
        reason: _strOrNull(json['reason']),
        createdAt: _date(json['created_at']),
        updatedAt: _date(json['updated_at']),
      );
}

/// A person attached to a task (`client` / `technician` in getAllTasks rows).
class TaskPerson {
  final int id;
  final String name;
  final String phone;
  final String? accessLevel;

  const TaskPerson({
    required this.id,
    required this.name,
    this.phone = '',
    this.accessLevel,
  });

  static TaskPerson? fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) return null;
    final rawAccessLevel =
        (json['is_super_admin'] == true || json['isSuperAdmin'] == true)
            ? 'eg_super_admin'
            : _strOrNull(
                json['access_level'] ??
                    json['accessLevel'] ??
                    json['role'] ??
                    _map(json['user'])?['access_level'],
              );
    return TaskPerson(
      id: _int(json['id']),
      name: _str(json['name']),
      phone: _str(json['phone']),
      accessLevel: rawAccessLevel,
    );
  }
}

/// One ticket. Built from a `getAllTasks` row (the latest `task_user` with the
/// task nested under `task`) or from a bare `tasks` row.
class ServiceTask {
  final int id;
  final int? taskUserId;
  final String ticketNo;
  final String name;
  final String description;
  final CallType? callType;
  final TaskStatus status;
  final String? otp;
  final String? feedback;
  final String? actionTaken;
  final String? reqDetails;
  final bool? followUp;
  final String? actionReqDetails;
  final bool? serviceSatisfactory;
  final bool? isRunningSmoothly;
  final String? notes;
  final int? rating;
  final String? statusReason;
  final List<String> images;
  final List<String> outImages;
  final List<HoldReason> holdReasons;
  final Equipment? equipment;
  final TaskPerson? client;
  final TaskPerson? technician;
  final TaskPerson? raisedBy;
  final TaskPerson? acceptedBy;
  final String? assignedBy;
  final TaskPerson? manager;
  final TaskPriorityLevel priority;
  final ApprovalStage approval;
  final DateTime? dueDate;
  final bool escalated;
  final String? escalationReason;
  final DateTime? assignedAt;
  final DateTime? acceptedAt;
  final DateTime? startedAt;
  final DateTime? resolvedAt;
  final DateTime? closedAt;
  final String? resolutionNotes;
  final String? rejectionReason;
  final int? companyId;

  /// Contact details of an individual ticket (one with no equipment).
  final String? companyName;
  final String? contactName;
  final String? contactPhone;
  final String? address;

  /// Where on site the work is (free text entered when raising).
  final String? location;
  final String? branchName;
  final int? issueTypeId;
  final String? issueTypeName;

  /// Soft-delete details (only on tickets from the deleted list).
  final DateTime? deletedAt;
  final String? deletedByName;
  final String? deleteReason;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? taskUpdatedAt;
  final Map<String, dynamic> raw;

  const ServiceTask({
    required this.id,
    required this.ticketNo,
    required this.status,
    this.taskUserId,
    this.name = '',
    this.description = '',
    this.callType,
    this.otp,
    this.feedback,
    this.actionTaken,
    this.reqDetails,
    this.followUp,
    this.actionReqDetails,
    this.serviceSatisfactory,
    this.isRunningSmoothly,
    this.notes,
    this.rating,
    this.statusReason,
    this.images = const [],
    this.outImages = const [],
    this.holdReasons = const [],
    this.equipment,
    this.client,
    this.technician,
    this.raisedBy,
    this.acceptedBy,
    this.assignedBy,
    this.manager,
    this.priority = TaskPriorityLevel.medium,
    this.approval = ApprovalStage.requested,
    this.dueDate,
    this.escalated = false,
    this.escalationReason,
    this.assignedAt,
    this.acceptedAt,
    this.startedAt,
    this.resolvedAt,
    this.closedAt,
    this.resolutionNotes,
    this.rejectionReason,
    this.companyId,
    this.companyName,
    this.contactName,
    this.contactPhone,
    this.address,
    this.location,
    this.branchName,
    this.issueTypeId,
    this.issueTypeName,
    this.deletedAt,
    this.deletedByName,
    this.deleteReason,
    this.createdAt,
    this.updatedAt,
    this.taskUpdatedAt,
    this.raw = const {},
  });

  /// The issue type's display name: the managed type, else the legacy one.
  String get issueTypeLabel {
    final named = issueTypeName?.trim() ?? '';
    if (named.isNotEmpty) return named;
    final fromLocation = taskIssueTypeFromLocation(location)?.trim() ?? '';
    if (fromLocation.isNotEmpty) return fromLocation;
    return callType?.label ?? '';
  }

  Company? get company => equipment?.company;

  /// A ticket raised for a person rather than a company's equipment.
  bool get isIndividual => equipment == null;
  HoldReason? get activeHold {
    for (final h in holdReasons) {
      if (h.isActive) return h;
    }
    return null;
  }

  factory ServiceTask.fromJson(Map<String, dynamic> json) {
    final nested = _map(json['task']);
    final task = nested ?? json;
    final equipment = _map(task['equipment']);
    return ServiceTask(
      id: _int(task['id']),
      taskUserId: nested != null ? _intOrNull(json['id']) : null,
      ticketNo: _str(task['ticket_no']),
      name: _str(task['name']),
      description: _str(task['description']),
      callType: CallType.fromKey(
        task['call_type'] ??
            task['callType'] ??
            json['call_type'] ??
            json['callType'],
      ),
      status: TaskStatus.fromKey(json['status'] ?? task['status']),
      otp: _strOrNull(task['otp']),
      feedback: _extractFeedback(task, json),
      actionTaken: _strOrNull(task['action_taken']),
      reqDetails: _strOrNull(task['req_details']),
      followUp: _boolOrNull(task['follow_up']),
      actionReqDetails: _strOrNull(task['action_req_details']),
      serviceSatisfactory: _boolOrNull(task['service_satisfactory']),
      isRunningSmoothly: _boolOrNull(task['is_running_smoothly']),
      notes: _strOrNull(task['notes']),
      rating: _extractRating(task, json),
      statusReason: nested != null ? _strOrNull(json['reason']) : null,
      images: _extractImageUrls([
        task['image'],
        task['images'],
        task['image_url'],
        task['imageUrl'],
        task['photo'],
        task['photos'],
        task['attachment'],
        task['attachments'],
        json['image'],
        json['images'],
        json['image_url'],
        json['imageUrl'],
      ]),
      outImages: _extractImageUrls([
        task['out_images'],
        task['outImages'],
        task['out_image'],
        task['outImage'],
        task['work_images'],
        task['workImages'],
        task['screenshot_images'],
        task['screenshots'],
        task['feedback_images'],
        task['completion_images'],
        _map(task['task_feedback'])?['out_images'],
        _map(task['feedback'])?['out_images'],
        if (task['feedbacks'] is List)
          for (final f in task['feedbacks'] as List)
            if (f is Map) f['out_images'] ?? f['outImages'] ?? f['screenshots'],
        _map(task['task_user'])?['out_images'],
        json['out_images'],
        json['outImages'],
        json['out_image'],
        json['screenshots'],
        _map(json['task_feedback'])?['out_images'],
        _map(json['task_user'])?['out_images'],
        if (json['feedbacks'] is List)
          for (final f in json['feedbacks'] as List)
            if (f is Map) f['out_images'] ?? f['outImages'] ?? f['screenshots'],
      ]),
      holdReasons: (task['hold_reason'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(HoldReason.fromJson)
          .toList(),
      equipment: () {
        if (equipment == null) return null;
        final locationText =
            _strOrNull(task['location']) ?? _strOrNull(json['location']) ?? '';
        final locationFloor = taskFloorFromLocation(locationText);
        final outerFloor = task['floor'] ??
            task['floor_name'] ??
            task['floorName'] ??
            json['floor'] ??
            json['floor_name'] ??
            json['floorName'] ??
            locationFloor;
        if (outerFloor != null &&
            '${equipment['floor'] ?? ''}'.trim().isEmpty) {
          return Equipment.fromJson({...equipment, 'floor': outerFloor});
        }
        return Equipment.fromJson(equipment);
      }(),
      client: TaskPerson.fromJson(json['client'] ?? task['client']),
      technician: TaskPerson.fromJson(json['technician'] ?? task['technician']),
      raisedBy: TaskPerson.fromJson(json['raised_by'] ?? task['raised_by']),
      acceptedBy:
          TaskPerson.fromJson(json['accepted_by'] ?? task['accepted_by']),
      assignedBy: _strOrNull(json['assigned_by'] ?? task['assigned_by']),
      manager: TaskPerson.fromJson(json['manager'] ?? task['manager']),
      priority: TaskPriorityLevel.fromKey(task['priority']),
      approval: ApprovalStage.fromKey(task['approval']),
      dueDate: _date(task['due_date']),
      escalated: task['escalated'] == true,
      escalationReason: _strOrNull(task['escalation_reason']),
      assignedAt: _date(
        task['assigned_at'] ??
            json['assigned_at'] ??
            task['assignedAt'] ??
            json['assignedAt'],
      ),
      acceptedAt: _date(
        task['accepted_at'] ??
            json['accepted_at'] ??
            task['acceptedAt'] ??
            json['acceptedAt'],
      ),
      startedAt: _date(
        task['started_at'] ??
            json['started_at'] ??
            task['startedAt'] ??
            json['startedAt'],
      ),
      resolvedAt: _date(
        task['resolved_at'] ??
            json['resolved_at'] ??
            task['resolvedAt'] ??
            json['resolvedAt'],
      ),
      closedAt: _date(
        task['closed_at'] ??
            json['closed_at'] ??
            task['closedAt'] ??
            json['closedAt'],
      ),
      resolutionNotes: _strOrNull(task['resolution_notes']),
      rejectionReason: _strOrNull(task['rejection_reason']),
      companyId: _intOrNull(task['company_link']) ??
          _intOrNull(task['company_id']) ??
          _intOrNull(task['companyId']) ??
          _intOrNull(_map(task['company'])?['id']) ??
          _intOrNull(json['company_link']) ??
          _intOrNull(json['company_id']) ??
          _intOrNull(json['companyId']) ??
          _intOrNull(_map(json['company'])?['id']) ??
          _intOrNull(equipment?['company_link']) ??
          _intOrNull(equipment?['company_id']) ??
          _intOrNull(equipment?['companyId']) ??
          _intOrNull(_map(equipment?['company'])?['id']),
      companyName: _strOrNull(task['company_name']) ??
          _strOrNull(task['companyName']) ??
          _strOrNull(_map(task['company'])?['company_name']) ??
          _strOrNull(_map(task['company'])?['name']) ??
          _strOrNull(task['company']) ??
          _strOrNull(json['company_name']),
      contactName: _strOrNull(task['contact_name']),
      contactPhone: _strOrNull(task['contact_phone']),
      address: _strOrNull(task['address']),
      location: _strOrNull(task['location']),
      branchName: _strOrNull(
        task['branch_name'] ??
            task['branchName'] ??
            json['branch_name'] ??
            json['branchName'] ??
            _map(task['company'])?['branch_name'] ??
            _map(task['company'])?['branchName'] ??
            _map(json['company'])?['branch_name'] ??
            _map(json['company'])?['branchName'] ??
            _map(equipment?['company'])?['branch_name'] ??
            _map(equipment?['company'])?['branchName'],
      ),
      issueTypeId: _intOrNull(task['issue_type_link']) ??
          _intOrNull(task['issue_type_id']) ??
          _intOrNull(task['issueTypeId']) ??
          _intOrNull(_map(task['issue_type'])?['id']) ??
          _intOrNull(_map(task['issueType'])?['id']) ??
          _intOrNull(task['issue_type']) ??
          _intOrNull(task['issueType']) ??
          _intOrNull(json['issue_type_link']) ??
          _intOrNull(json['issue_type_id']) ??
          _intOrNull(_map(json['issue_type'])?['id']) ??
          _intOrNull(json['issue_type']) ??
          _intOrNull(json['issueType']),
      issueTypeName: _strOrNull(
            _map(task['issue_type'])?['name'] ??
                _map(task['issue_type'])?['title'] ??
                _map(task['issue_type'])?['label'] ??
                _map(task['issue_type'])?['issue_type_name'],
          ) ??
          _strOrNull(
            _map(task['issueType'])?['name'] ??
                _map(task['issueType'])?['title'] ??
                _map(task['issueType'])?['label'],
          ) ??
          (task['issue_type'] is String
              ? _strOrNull(task['issue_type'])
              : null) ??
          (task['issueType'] is String
              ? _strOrNull(task['issueType'])
              : null) ??
          _strOrNull(task['issue_type_name']) ??
          _strOrNull(task['issueTypeName']) ??
          _strOrNull(
            _map(json['issue_type'])?['name'] ??
                _map(json['issue_type'])?['title'] ??
                _map(json['issue_type'])?['label'],
          ) ??
          (json['issue_type'] is String
              ? _strOrNull(json['issue_type'])
              : null) ??
          _strOrNull(json['issue_type_name']) ??
          _strOrNull(json['issueTypeName']),
      deletedAt: _date(task['deleted_at']),
      deletedByName: _strOrNull(_map(task['deleter'])?['name']),
      deleteReason: _strOrNull(task['delete_reason']),
      createdAt: _date(
        task['created_at'] ??
            json['created_at'] ??
            task['createdAt'] ??
            json['createdAt'],
      ),
      updatedAt: _date(json['updated_at'] ?? task['updated_at']),
      taskUpdatedAt: _date(
        task['updated_at'] ?? task['updatedAt'] ?? json['updatedAt'],
      ),
      raw: json,
    );
  }

  String get displayTicketNo => formatTicketNo(ticketNo);
}

class AppNotification {
  final int id;
  final String title;
  final String description;
  final String? imageUrl;
  final int? taskId;
  final bool isRead;
  final DateTime? createdAt;
  final String? branchName;
  final String? location;

  const AppNotification({
    required this.id,
    required this.title,
    required this.description,
    this.imageUrl,
    this.taskId,
    this.isRead = false,
    this.createdAt,
    this.branchName,
    this.location,
  });

  factory AppNotification.fromJson(Map<String, dynamic> json) {
    final nestedTask = _map(json['task']);
    final nestedCompany = _map(json['company']) ??
        _map(nestedTask?['company']) ??
        _map(_map(nestedTask?['equipment'])?['company']);
    return AppNotification(
      id: _int(json['id'] ?? json['notification_id'] ?? json['notificationId']),
      title: _str(json['title'] ?? json['subject'] ?? json['name']),
      description: _str(
        json['description'] ??
            json['message'] ??
            json['body'] ??
            json['content'] ??
            json['text'],
      ),
      imageUrl: _strOrNull(
        json['image_url'] ??
            json['imageUrl'] ??
            json['image'] ??
            json['avatar_url'],
      ),
      taskId: _intOrNull(
        json['task_link'] ?? json['task_id'] ?? json['taskId'] ?? json['task'],
      ),
      isRead: json['is_read'] == true ||
          json['isRead'] == true ||
          json['read'] == true ||
          json['read_at'] != null ||
          json['readAt'] != null,
      createdAt: _date(
        json['created_at'] ??
            json['createdAt'] ??
            json['timestamp'] ??
            json['time'] ??
            json['date'],
      ),
      branchName: _strOrNull(
        json['branch_name'] ??
            json['branchName'] ??
            nestedTask?['branch_name'] ??
            nestedTask?['branchName'] ??
            nestedCompany?['branch_name'] ??
            nestedCompany?['branchName'],
      ),
      location: _strOrNull(
        json['location'] ??
            json['branch_location'] ??
            json['city'] ??
            nestedTask?['location'] ??
            nestedTask?['address'] ??
            nestedCompany?['location'],
      ),
    );
  }
}

/// Extracts the list under `data` (or the body itself when it is a list).
List<Map<String, dynamic>> dataList(dynamic body, [String key = 'data']) {
  final data = body is Map ? body[key] : body;
  if (data is! List) return const [];
  return data.whereType<Map<String, dynamic>>().toList();
}
