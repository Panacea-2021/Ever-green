/// Master Branch entity managed by Super Admin and referenced across
/// Companies, Tasks, Equipment, and Filters.
class Branch {
  final int id;
  final String name;
  final bool isActive;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const Branch({
    required this.id,
    required this.name,
    this.isActive = true,
    this.createdAt,
    this.updatedAt,
  });

  factory Branch.fromJson(Map<String, dynamic> json) {
    final rawId = json['id'] ?? json['branch_id'] ?? json['branch_link'];
    final parsedId =
        rawId is int ? rawId : int.tryParse(rawId?.toString() ?? '') ?? 0;

    final rawName =
        (json['name'] ?? json['branch_name'] ?? json['branchName'] ?? '')
            .toString()
            .trim();

    final rawActive = json['is_active'] ?? json['isActive'];
    bool active = true;
    if (rawActive is bool) {
      active = rawActive;
    } else if (rawActive is num) {
      active = rawActive != 0;
    } else if (rawActive is String) {
      final lower = rawActive.trim().toLowerCase();
      if (lower == 'false' || lower == '0' || lower == 'inactive') {
        active = false;
      }
    } else if (json['status'] is String) {
      active = json['status'].toString().trim().toLowerCase() != 'inactive';
    }

    DateTime? parseDate(dynamic v) {
      if (v is DateTime) return v;
      if (v is String && v.trim().isNotEmpty) {
        return DateTime.tryParse(v.trim());
      }
      return null;
    }

    return Branch(
      id: parsedId,
      name: rawName,
      isActive: active,
      createdAt: parseDate(json['created_at'] ?? json['createdAt']),
      updatedAt: parseDate(json['updated_at'] ?? json['updatedAt']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'is_active': isActive,
        if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
        if (updatedAt != null) 'updated_at': updatedAt!.toIso8601String(),
      };

  Branch copyWith({
    int? id,
    String? name,
    bool? isActive,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Branch(
      id: id ?? this.id,
      name: name ?? this.name,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Branch &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          name == other.name &&
          isActive == other.isActive;

  @override
  int get hashCode => Object.hash(id, name, isActive);
}
