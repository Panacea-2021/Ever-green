import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/evergreen_repository.dart';
import '../../../core/network/api_client.dart';
import '../../auth/domain/models/user_model.dart';
import '../domain/enquiry.dart';

/// Admin enquiry endpoints (guest repair bookings + free estimates).
///
/// Uses the existing authenticated ApiClient (Bearer token).
class EnquiriesRepository {
  final ApiClient api;

  EnquiriesRepository(this.api);

  // Guest Repair Bookings
  Future<List<Enquiry>> fetchGuestRepairBookings({
    int page = 1,
    int limit = 20,
  }) async {
    final body = unwrap(
      await api.get<dynamic>(
        'guest-repair-bookings',
        queryParameters: {'page': page, 'limit': limit},
      ),
    );
    dynamic data = body;
    if (data is Map) {
      data = data['data'] ?? data['items'] ?? data['results'] ?? data;
      if (data is Map) data = data['data'] ?? data['items'] ?? data['results'] ?? data;
    }
    if (data is List) {
      return data.whereType<Map<String, dynamic>>().map((json) {
        final e = Enquiry.fromJson(json);
        return Enquiry(
          tokenId: e.tokenId,
          customerName: e.customerName,
          phone: e.phone,
          email: e.email,
          equipment: e.equipment,
          service: e.service,
          requestType: (e.requestType == null || e.requestType!.trim().isEmpty)
              ? 'Book a Repair'
              : e.requestType,
          problemDescription: e.problemDescription,
          photos: e.photos,
          submissionDate: e.submissionDate,
          status: e.status,
          assignedTechnicianId: e.assignedTechnicianId,
          assignedTechnician: e.assignedTechnician,
          convertedTaskId: e.convertedTaskId,
        );
      }).toList();
    }
    return const [];
  }

  Future<Enquiry> fetchGuestRepairBooking(String id) async {
    final body = unwrap(await api.get<dynamic>('guest-repair-bookings/$id'));
    final data = body is Map ? (body['data'] ?? body) : body;
    if (data is Map<String, dynamic>) return Enquiry.fromJson(data);
    throw const RepositoryException('Enquiry not found');
  }

  Future<void> updateGuestRepairBookingStatus(String id, EnquiryStatus status) async {
    unwrap(await api.patch<dynamic>('guest-repair-bookings/$id/status', data: {'status': status.key}));
  }

  Future<void> updateGuestRepairBooking(String id, Map<String, dynamic> data) async {
    unwrap(await api.patch<dynamic>('guest-repair-bookings/$id', data: data));
  }

  Future<void> deleteGuestRepairBooking(String id) async {
    unwrap(await api.delete<dynamic>('guest-repair-bookings/$id'));
  }

  // Free Estimates
  Future<List<Enquiry>> fetchFreeEstimates() async {
    final body = unwrap(await api.get<dynamic>('free-estimates'));
    dynamic data = body;
    if (data is Map) {
      data = data['data'] ?? data['items'] ?? data['results'] ?? data;
      if (data is Map) data = data['data'] ?? data['items'] ?? data['results'] ?? data;
    }
    if (data is List) {
      return data.whereType<Map<String, dynamic>>().map((json) {
        final e = Enquiry.fromJson(json);
        return Enquiry(
          tokenId: e.tokenId,
          customerName: e.customerName,
          phone: e.phone,
          email: e.email,
          equipment: e.equipment,
          service: e.service,
          requestType: e.requestType ?? 'Get Estimate',
          problemDescription: e.problemDescription,
          photos: e.photos,
          submissionDate: e.submissionDate,
          status: e.status,
          assignedTechnicianId: e.assignedTechnicianId,
          assignedTechnician: e.assignedTechnician,
          convertedTaskId: e.convertedTaskId,
        );
      }).toList();
    }
    return const [];
  }

  Future<Enquiry> fetchFreeEstimate(String id) async {
    final body = unwrap(await api.get<dynamic>('free-estimates/$id'));
    final data = body is Map ? (body['data'] ?? body) : body;
    if (data is Map<String, dynamic>) {
      final e = Enquiry.fromJson(data);
      return Enquiry(
        tokenId: e.tokenId,
        customerName: e.customerName,
        phone: e.phone,
        email: e.email,
        equipment: e.equipment,
        service: e.service,
        requestType: e.requestType ?? 'Get Estimate',
        problemDescription: e.problemDescription,
        photos: e.photos,
        submissionDate: e.submissionDate,
        status: e.status,
        assignedTechnicianId: e.assignedTechnicianId,
        assignedTechnician: e.assignedTechnician,
        convertedTaskId: e.convertedTaskId,
      );
    }
    throw const RepositoryException('Enquiry not found');
  }

  Future<void> updateFreeEstimate(String id, Map<String, dynamic> data) async {
    unwrap(await api.patch<dynamic>('free-estimates/$id', data: data));
  }

  Future<void> updateFreeEstimateStatus(String id, EnquiryStatus status) async {
    unwrap(await api.patch<dynamic>('free-estimates/$id/status', data: {'status': status.key}));
  }

  Future<void> deleteFreeEstimate(String id) async {
    unwrap(await api.delete<dynamic>('free-estimates/$id'));
  }

  // Assign Technician APIs
  Future<void> assignTechnicianToGuestRepairBooking(String id, int? technicianId) async {
    unwrap(await api.patch<dynamic>(
      'guest-repair-bookings/$id/assign-technician',
      data: {'technician_id': technicianId},
    ),);
  }

  Future<void> assignTechnicianToFreeEstimate(String id, int? technicianId) async {
    unwrap(await api.patch<dynamic>(
      'free-estimates/$id/assign-technician',
      data: {'technician_id': technicianId},
    ),);
  }

  // Convert to Task APIs
  Future<Map<String, dynamic>> convertGuestRepairBookingToTask(String id) async {
    final body = unwrap(await api.post<dynamic>('guest-repair-bookings/$id/convert-to-task'));
    final data = body is Map ? (body['data'] ?? body) : body;
    if (data is Map<String, dynamic>) return data;
    return {};
  }

  Future<Map<String, dynamic>> convertFreeEstimateToTask(String id) async {
    final body = unwrap(await api.post<dynamic>('free-estimates/$id/convert-to-task'));
    final data = body is Map ? (body['data'] ?? body) : body;
    if (data is Map<String, dynamic>) return data;
    return {};
  }

  // Fetch technicians for assignment dropdown
  Future<List<Map<String, dynamic>>> fetchTechnicians() async {
    final body = unwrap(await api.post<dynamic>('user/getAllUser'));
    dynamic data = body;
    if (data is Map) {
      data = data['data'] ?? data['users'] ?? data['items'] ?? data;
    }
    if (data is List) {
      // Filter only technicians and admins who are active
      return data.whereType<Map<String, dynamic>>().where((user) {
        final accessLevel = '${user['access_level'] ?? ''}'.toLowerCase();
        final isActive = parseUserIsActive(user, defaultValue: false);
        return isActive && (accessLevel == 'technician' || 
               accessLevel == 'eg_admin' || 
               accessLevel == 'eg_super_admin');
      }).toList();
    }
    return const [];
  }
}

final enquiriesRepositoryProvider = Provider<EnquiriesRepository>((ref) {
  return EnquiriesRepository(ref.watch(evergreenRepositoryProvider).api);
});

/// Cached merged enquiries feed (guest repair bookings + free estimates),
/// keeping the Enquiries module instant when revisiting between tabs.
final enquiriesListProvider =
    FutureProvider.autoDispose<List<Enquiry>>((ref) async {
  cacheFor(ref, listCacheDuration);
  final repo = ref.watch(enquiriesRepositoryProvider);
  final results = await Future.wait([
    repo.fetchGuestRepairBookings(page: 1),
    repo.fetchFreeEstimates(),
  ]);
  // Bookings and estimates are numbered separately (both start at 1), so a
  // duplicate is only the same id within the same source.
  final seen = <String>{};
  final all = <Enquiry>[];
  for (final (source, list) in [('repair', results[0]), ('estimate', results[1])]) {
    for (final e in list) {
      if (seen.add('$source:${e.tokenId}')) all.add(e);
    }
  }
  all.sort((a, b) {
    final da = a.submissionDate;
    final db = b.submissionDate;
    if (da == null && db == null) return 0;
    if (da == null) return 1;
    if (db == null) return -1;
    return db.compareTo(da);
  });
  return all;
});
