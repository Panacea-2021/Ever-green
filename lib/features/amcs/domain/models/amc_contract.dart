import '../../../../core/models/backend_models.dart';

/// Renewal status derived from an AMC's end date relative to "now".
enum AmcStatus { active, expiringSoon, expired }

extension AmcStatusX on AmcStatus {
  String get label {
    switch (this) {
      case AmcStatus.active:
        return 'Active';
      case AmcStatus.expiringSoon:
        return 'Expiring Soon';
      case AmcStatus.expired:
        return 'Expired';
    }
  }

  String get key => name;

  static AmcStatus fromKey(String? key) {
    return AmcStatus.values.firstWhere(
      (s) => s.name == key,
      orElse: () => AmcStatus.active,
    );
  }
}

/// Date-only helpers for a backend [Company]. The backend stores contract
/// dates as UTC midnight, so the calendar day is read from the raw
/// `YYYY-MM-DD` prefix instead of converting to local time (which can shift
/// the day in negative-offset time zones).
/// AMC totals used by Reports. Every company counts. Active matches the
/// company list: stored active, and an AMC whose end day is already past
/// counts as inactive.
class CompanyAmcCounts {
  final int total;
  final int active;
  final int expiringSoon;
  final int expired;

  const CompanyAmcCounts({
    required this.total,
    required this.active,
    required this.expiringSoon,
    required this.expired,
  });
}

CompanyAmcCounts companyAmcCounts(Iterable<Company> companies) {
  final list = companies.toList();
  return CompanyAmcCounts(
    total: list.length,
    active: list.where((c) => c.hasActiveStatus).length,
    expiringSoon: list.where((c) => c.isExpiringSoon).length,
    expired: list.where((c) => c.isContractExpired).length,
  );
}

/// Deduplicated active AMC companies (`C-AMC` / `NC-AMC` / legacy AMC whose
/// status is active and whose contract is not expired).
List<Company> activeAmcCompanies(Iterable<Company> companies) {
  final seen = <int>{};
  return [
    for (final c in companies)
      if ((c.id <= 0 || seen.add(c.id)) && c.isAmc && c.hasActiveStatus) c,
  ];
}

extension CompanyAmcX on Company {
  /// AMC companies, plus legacy rows created before `service_type` existed
  /// (NULL service type) that still carry an AMC type or contract end date.
  bool get isAmc => serviceType == CompanyServiceType.amc || isLegacyAmc;

  bool get isLegacyAmc =>
      serviceType == null && (amcType != null || amcEndDay != null);

  /// The contract end day is already before today. Non-AMC and Regular
  /// companies do not expire.
  bool get isContractExpired {
    if (!isAmc) return false;
    final end = amcEndDay;
    if (end == null) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return end.isBefore(today);
  }

  /// Shown status: Inactive when the company was marked inactive, or its
  /// contract has expired.
  bool get hasActiveStatus => isActive && !isContractExpired;

  /// An AMC contract whose end day is today or within the next 30 days.
  /// Non-AMC and Regular companies are never expiring.
  bool get isExpiringSoon {
    if (!isActive || !isAmc) return false;
    final end = amcEndDay;
    if (end == null) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final days = DateTime(end.year, end.month, end.day).difference(today).inDays;
    return days >= 0 && days <= AmcContract.expiryWindowDays;
  }

  DateTime? get amcStartDay => _day(raw['start_date']) ?? _local(startDate);
  DateTime? get amcEndDay => _day(raw['end_date']) ?? _local(endDate);

  String? get logo {
    for (final v in [
      raw['logo'],
      raw['logo_url'],
      raw['image_url'],
      raw['imageUrl'],
      raw['avatar_url'],
      raw['photo'],
      raw['image'],
      imageUrl,
    ]) {
      if (v != null && '$v'.trim().isNotEmpty) return '$v'.trim();
    }
    return null;
  }

  static DateTime? _day(dynamic v) {
    if (v == null) return null;
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch('$v');
    if (m == null) return null;
    return DateTime(
      int.parse(m.group(1)!),
      int.parse(m.group(2)!),
      int.parse(m.group(3)!),
    );
  }

  static DateTime? _local(DateTime? d) =>
      d == null ? null : DateTime(d.year, d.month, d.day);
}

/// `YYYY-MM-DD`, the format the backend expects for company dates.
String apiDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// [start] plus [months], clamped to the last day of the target month
/// (31 Aug + 6 months = 28/29 Feb, not 3 Mar).
DateTime addMonthsClamped(DateTime start, int months) {
  final firstOfTarget = DateTime(start.year, start.month + months);
  final lastDay = DateTime(firstOfTarget.year, firstOfTarget.month + 1, 0).day;
  return DateTime(
    firstOfTarget.year,
    firstOfTarget.month,
    start.day > lastDay ? lastDay : start.day,
  );
}

/// `dd-MM-yyyy` for display.
String displayDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';

const List<String> _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sept', 'Oct', 'Nov', 'Dec',
];

/// `07 Sept 2027`, the design's long date style.
String longDate(DateTime d) {
  final m = (d.month >= 1 && d.month <= _months.length) ? _months[d.month - 1] : '';
  return '${d.day.toString().padLeft(2, '0')} $m ${d.year}'.trim();
}

/// One AMC company's contract, viewed through the renewal lens. Built from a
/// backend [Company] via [AmcContract.fromCompany]; only AMC companies with
/// contract dates have one. [id] is the company id as a string.
class AmcContract {
  final String id;
  final String companyName;
  final String branchName;
  final String pocName;
  final String mobile;
  final String managerName;
  final String managerPhone;
  final int managerCount;
  final String email;
  final DateTime startDate;
  final DateTime endDate;
  final String? imageUrl;

  /// Service classification label: 'AMC', 'Non-AMC', or 'Regular'.
  final String serviceType;

  /// AMC sub-category label when [serviceType] is 'AMC': 'NC AMC' or 'C AMC'
  /// (empty otherwise).
  final String amcCategory;

  /// The backend company this contract was built from, if any.
  final Company? company;

  const AmcContract({
    required this.id,
    required this.companyName,
    required this.branchName,
    required this.pocName,
    required this.mobile,
    this.managerName = '',
    this.managerPhone = '',
    this.managerCount = 0,
    required this.email,
    required this.startDate,
    required this.endDate,
    this.imageUrl,
    this.serviceType = 'AMC',
    this.amcCategory = '',
    this.company,
  });

  /// Returns null for Non-AMC / Regular companies and for AMC companies
  /// missing an end date.
  static AmcContract? fromCompany(Company c) {
    if (!c.isAmc) return null;
    final end = c.amcEndDay;
    if (end == null) return null;
    return AmcContract(
      id: '${c.id}',
      companyName: c.name,
      branchName: c.branchName,
      pocName: c.poc?.name ?? '',
      mobile: c.poc?.phone ?? '',
      managerName: c.managerName,
      managerPhone: c.managerPhone,
      managerCount: c.managerCount,
      email: c.pocEmail ?? c.email,
      startDate: c.amcStartDay ?? end,
      endDate: end,
      imageUrl: c.logo,
      serviceType: CompanyServiceType.amc.label,
      amcCategory: c.amcType?.label ?? '',
      company: c,
    );
  }

  int? get companyId => company?.id ?? int.tryParse(id);

  /// Number of days until the contract ends (negative if already expired).
  int daysUntilExpiry([DateTime? now]) {
    final today = _dateOnly(now ?? DateTime.now());
    final end = _dateOnly(endDate);
    return end.difference(today).inDays;
  }

  /// Contracts within this many days of expiry are flagged "Expiring Soon".
  static const int expiryWindowDays = 30;

  AmcStatus status([DateTime? now]) {
    final days = daysUntilExpiry(now);
    if (days < 0) return AmcStatus.expired;
    if (days <= expiryWindowDays) return AmcStatus.expiringSoon;
    return AmcStatus.active;
  }

  // UTC-normalised so a DST change between the two dates can't drop a day.
  static DateTime _dateOnly(DateTime d) => DateTime.utc(d.year, d.month, d.day);

  AmcContract copyWith({
    String? id,
    String? companyName,
    String? branchName,
    String? pocName,
    String? mobile,
    String? managerName,
    String? managerPhone,
    int? managerCount,
    String? email,
    DateTime? startDate,
    DateTime? endDate,
    String? imageUrl,
    String? serviceType,
    String? amcCategory,
  }) {
    return AmcContract(
      id: id ?? this.id,
      companyName: companyName ?? this.companyName,
      branchName: branchName ?? this.branchName,
      pocName: pocName ?? this.pocName,
      mobile: mobile ?? this.mobile,
      managerName: managerName ?? this.managerName,
      managerPhone: managerPhone ?? this.managerPhone,
      managerCount: managerCount ?? this.managerCount,
      email: email ?? this.email,
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
      imageUrl: imageUrl ?? this.imageUrl,
      serviceType: serviceType ?? this.serviceType,
      amcCategory: amcCategory ?? this.amcCategory,
      company: company,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'companyName': companyName,
      'branchName': branchName,
      'pocName': pocName,
      'mobile': mobile,
      'managerName': managerName,
      'managerPhone': managerPhone,
      'managerCount': managerCount,
      'email': email,
      'startDate': startDate.toIso8601String(),
      'endDate': endDate.toIso8601String(),
      'imageUrl': imageUrl,
      'serviceType': serviceType,
      'amcCategory': amcCategory,
    };
  }

  factory AmcContract.fromJson(Map<String, dynamic> json) {
    return AmcContract(
      id: '${json['id'] ?? ''}',
      companyName: '${json['companyName'] ?? ''}',
      branchName: '${json['branchName'] ?? ''}',
      pocName: '${json['pocName'] ?? ''}',
      mobile: '${json['mobile'] ?? ''}',
      managerName: '${json['managerName'] ?? ''}',
      managerPhone: '${json['managerPhone'] ?? ''}',
      managerCount: json['managerCount'] is num
          ? (json['managerCount'] as num).toInt()
          : int.tryParse('${json['managerCount']}') ?? 0,
      email: '${json['email'] ?? ''}',
      startDate: DateTime.tryParse('${json['startDate'] ?? ''}') ?? DateTime.now(),
      endDate: DateTime.tryParse('${json['endDate'] ?? ''}') ?? DateTime.now(),
      imageUrl: json['imageUrl']?.toString(),
      serviceType: '${json['serviceType'] ?? 'AMC'}',
      amcCategory: '${json['amcCategory'] ?? ''}',
    );
  }
}
