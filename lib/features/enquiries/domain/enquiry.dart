/// Customer repair enquiry submitted through the "Book a Repair" popup.
///
/// Backend integration is pending: the fields below mirror the expected
/// contract documented at the bottom of this file. Until the backend ships
/// the endpoint, the repository returns an integration-pending error and the
/// screen shows an empty state.
String _phoneOf(Map<String, dynamic> json) {
  const keys = [
    'phone',
    'phone_number',
    'phoneNumber',
    'mobile',
    'mobile_number',
    'mobileNumber',
    'contact_number',
    'contactNumber',
    'contact_phone',
    'contactPhone',
    'phone_no',
    'phoneNo',
    'customer_phone',
    'customerPhone',
    'guest_phone',
    'guestPhone',
  ];
  for (final k in keys) {
    final v = json[k];
    if (v != null && '$v'.trim().isNotEmpty) return '$v'.trim();
  }
  // Nested objects
  for (final nestedKey in const ['customer', 'guest', 'user', 'contact']) {
    final nested = json[nestedKey];
    if (nested is Map<String, dynamic>) {
      final r = _phoneOf(nested);
      if (r.isNotEmpty) return r;
    }
  }
  return '';
}

String? _emailOf(Map<String, dynamic> json) {
  const keys = [
    'email',
    'email_id',
    'emailId',
    'customer_email',
    'customerEmail',
    'contact_email',
    'contactEmail',
    'guest_email',
    'guestEmail',
    'email_address',
    'emailAddress',
    'mail',
  ];
  for (final k in keys) {
    final v = json[k];
    if (v != null) {
      final s = '$v'.trim();
      if (s.isNotEmpty) return s;
    }
  }
  // Nested objects
  for (final nestedKey in const ['customer', 'guest', 'user', 'contact']) {
    final nested = json[nestedKey];
    if (nested is Map<String, dynamic>) {
      final r = _emailOf(nested);
      if (r != null && r.isNotEmpty) return r;
    }
  }
  return null;
}

/// Assigned technician details
class AssignedTechnician {
  const AssignedTechnician({
    required this.id,
    required this.name,
    this.phone,
  });

  final int id;
  final String name;
  final String? phone;

  factory AssignedTechnician.fromJson(Map<String, dynamic> json) {
    return AssignedTechnician(
      id: json['id'] as int,
      name: '${json['name'] ?? ''}',
      phone: json['phone']?.toString(),
    );
  }
}

class Enquiry {
  const Enquiry({
    required this.tokenId,
    required this.customerName,
    required this.phone,
    this.email,
    this.equipment,
    this.service,
    this.requestType,
    this.problemDescription,
    this.photos = const [],
    this.submissionDate,
    this.status = EnquiryStatus.pending,
    this.assignedTechnicianId,
    this.assignedTechnician,
    this.convertedTaskId,
  });

  final String tokenId;
  final String customerName;
  final String phone;
  final String? email;
  final String? equipment;
  final String? service;
  final String? requestType;
  final String? problemDescription;
  final List<String> photos;
  final DateTime? submissionDate;
  final EnquiryStatus status;
  final int? assignedTechnicianId;
  final AssignedTechnician? assignedTechnician;
  final int? convertedTaskId;

  /// Whether this enquiry has been converted to a task
  bool get isConverted => convertedTaskId != null;

  /// Whether a technician is assigned
  bool get hasTechnician => assignedTechnicianId != null || assignedTechnician != null;

  factory Enquiry.fromJson(Map<String, dynamic> json) {
    DateTime? parseDate(dynamic v) =>
        v == null ? null : DateTime.tryParse('$v')?.toLocal();
    final photosRaw = json['photos'] ?? json['images'] ?? json['uploaded_photos'] ?? json['free_estimate_photos'];
    final photos = photosRaw is List ? photosRaw.map((e) => '$e').toList() : const <String>[];
    
    // Parse assigned technician
    AssignedTechnician? assignedTechnician;
    final techJson = json['assigned_technician'] ?? json['assignedTechnician'];
    if (techJson is Map<String, dynamic> && techJson['id'] != null) {
      assignedTechnician = AssignedTechnician.fromJson(techJson);
    }
    
    return Enquiry(
      tokenId: '${json['token_id'] ?? json['tokenId'] ?? json['id'] ?? ''}',
      customerName: '${json['customer_name'] ?? json['customerName'] ?? json['name'] ?? json['customer'] ?? json['full_name'] ?? json['userName'] ?? json['user_name'] ?? json['guest_name'] ?? ''}',
      phone: _phoneOf(json),
      email: _emailOf(json),
      equipment: (json['equipment'] ?? json['equipment_name'] ?? json['equipmentName'] ?? json['equipment_id'] ?? json['equipmentId'])?.toString(),
      service: (json['service'] ?? json['service_name'] ?? json['serviceName'] ?? json['service_id'] ?? json['serviceId'])?.toString(),
      requestType: (json['request_type'] ?? json['requestType'] ?? json['type'] ?? json['booking_type'])?.toString(),
      problemDescription: (json['problem_description'] ?? json['problemDescription'] ?? json['description'])?.toString(),
      photos: photos,
      submissionDate: parseDate(json['submission_date'] ?? json['submissionDate'] ?? json['created_at']),
      status: EnquiryStatus.fromKey(json['status']),
      assignedTechnicianId: json['assigned_technician_id'] ?? json['assignedTechnicianId'],
      assignedTechnician: assignedTechnician,
      convertedTaskId: json['converted_task_id'] ?? json['convertedTaskId'],
    );
  }

  /// Create a copy with updated fields
  Enquiry copyWith({
    String? tokenId,
    String? customerName,
    String? phone,
    String? email,
    String? equipment,
    String? service,
    String? requestType,
    String? problemDescription,
    List<String>? photos,
    DateTime? submissionDate,
    EnquiryStatus? status,
    int? assignedTechnicianId,
    AssignedTechnician? assignedTechnician,
    int? convertedTaskId,
  }) {
    return Enquiry(
      tokenId: tokenId ?? this.tokenId,
      customerName: customerName ?? this.customerName,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      equipment: equipment ?? this.equipment,
      service: service ?? this.service,
      requestType: requestType ?? this.requestType,
      problemDescription: problemDescription ?? this.problemDescription,
      photos: photos ?? this.photos,
      submissionDate: submissionDate ?? this.submissionDate,
      status: status ?? this.status,
      assignedTechnicianId: assignedTechnicianId ?? this.assignedTechnicianId,
      assignedTechnician: assignedTechnician ?? this.assignedTechnician,
      convertedTaskId: convertedTaskId ?? this.convertedTaskId,
    );
  }
}

enum EnquiryStatus {
  pending('pending', 'Pending'),
  underReview('under_review', 'Under Review'),
  confirmed('confirmed', 'Confirmed'),
  rejected('rejected', 'Rejected'),
  completed('completed', 'Completed'),
  contacted('Contacted', 'Contacted'),
  cancelled('cancelled', 'Cancelled');

  const EnquiryStatus(this.key, this.label);
  final String key;
  final String label;

  static EnquiryStatus fromKey(dynamic key) {
    final s = '$key'.trim().toLowerCase().replaceAll(' ', '_');
    switch (s) {
      case 'pending':
      case 'new':
        return EnquiryStatus.pending;
      case 'under_review':
      case 'in_progress':
      case 'inprogress':
        return EnquiryStatus.underReview;
      case 'confirmed':
        return EnquiryStatus.confirmed;
      case 'rejected':
      case 'cancelled':
      case 'canceled':
        return s == 'cancelled' || s == 'canceled' ? EnquiryStatus.cancelled : EnquiryStatus.rejected;
      case 'completed':
      case 'done':
        return EnquiryStatus.completed;
      case 'contacted':
        return EnquiryStatus.contacted;
      default:
        return EnquiryStatus.pending;
    }
  }
}

/// ---------------------------------------------------------------------------
/// Backend API contract required (to be implemented by the backend team):
///
/// GET  /enquiries            (or /user/getAllEnquiries)
///   Query params (all optional):
///     - search: string (matches customer name, phone, email)
///     - status: 'new' | 'in_progress' | 'completed' | 'cancelled'
///     - page: int (1-based)
///     - pageSize: int
///   Auth: Bearer JWT (Super Admin / authorised Manager)
///   Response: { success, data: [Enquiry], total: int, page, pageSize }
///     Enquiry fields: token_id, customer_name, phone, email, equipment,
///     service, submission_date (ISO), status
///
/// GET  /enquiries/:tokenId   (or /user/getEnquiry/:tokenId)
///   Auth: Bearer JWT
///   Response: { success, data: Enquiry }
///
/// PATCH /enquiries/:tokenId/status   (or /user/updateEnquiryStatus/:tokenId)
///   Body: { status: 'new'|'in_progress'|'completed'|'cancelled' }
///   Auth: Bearer JWT
///   Response: { success, data: Enquiry }
/// ---------------------------------------------------------------------------
