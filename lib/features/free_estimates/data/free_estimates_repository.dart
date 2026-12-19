import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/environment_config.dart';
import '../../../core/data/evergreen_repository.dart';

/// Guest (unauthenticated) Free Estimate endpoints.
///
/// POST /free-estimates is public (no JWT), like the guest repair booking
/// endpoints. Equipment and service options are loaded from the same public
/// dropdown endpoints used by "Book a Repair".
class FreeEstimatesRepository {
  final Dio _dio;

  List<Map<String, dynamic>>? _equipmentCache;
  List<dynamic>? _servicesCache;
  DateTime? _equipmentCacheAt;
  DateTime? _servicesCacheAt;
  static const _cacheTtl = Duration(minutes: 5);

  FreeEstimatesRepository()
      : _dio = Dio(BaseOptions(
          baseUrl: EnvironmentConfig.backendUrl,
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 15),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
        ),);

  Future<List<Map<String, dynamic>>> fetchEquipment() async {
    final now = DateTime.now();
    if (_equipmentCache != null &&
        _equipmentCacheAt != null &&
        now.difference(_equipmentCacheAt!) < _cacheTtl) {
      return _equipmentCache!;
    }
    final res = await _dio.get<dynamic>('/guest-repair-bookings/equipment');
    final data = res.data;
    final list = data is Map ? data['data'] : data;
    if (list is List) {
      final result = list.whereType<Map<String, dynamic>>().toList();
      _equipmentCache = result;
      _equipmentCacheAt = now;
      return result;
    }
    return const [];
  }

  Future<List<dynamic>> fetchServices() async {
    final now = DateTime.now();
    if (_servicesCache != null &&
        _servicesCacheAt != null &&
        now.difference(_servicesCacheAt!) < _cacheTtl) {
      return _servicesCache!;
    }
    final res = await _dio.get<dynamic>('/guest-repair-bookings/services');
    final data = res.data;
    final list = data is Map ? data['data'] : data;
    if (list is List) {
      _servicesCache = list;
      _servicesCacheAt = now;
      return list;
    }
    return const [];
  }

  /// Submits a free estimate. Returns the reference/token if provided.
  ///
  /// Sends JSON when [photos] is empty, otherwise multipart/form-data with
  /// repeated field name `photos` (max 5). When custom ("Other") equipment or
  /// service values are submitted, it first sends the typed values and falls
  /// back to embedding them in `problem_description` if the backend requires an
  /// existing `equipment_id >= 1` or preset `service`.
  Future<String?> submit({
    int? equipmentId,
    String? customEquipment,
    required String service,
    bool isCustomService = false,
    int? fallbackEquipmentId,
    String? fallbackService,
    required String problemDescription,
    required String customerName,
    required String phoneNumber,
    List<PlatformFile> photos = const [],
  }) async {
    final limited = photos.take(5).toList();
    for (final photo in limited) {
      await validateUploadPlatformFileSize(photo);
    }
    final trimmedCustomEquipment = customEquipment?.trim() ?? '';
    final trimmedService = service.trim();
    final isCustomEquipment =
        (equipmentId == null || equipmentId <= 0) &&
        trimmedCustomEquipment.isNotEmpty;

    Future<String?> send({
      required int? resolvedEquipmentId,
      String? resolvedCustomEquipment,
      required String resolvedService,
      required String resolvedDescription,
    }) async {
      if (limited.isEmpty) {
        final res = await _dio.post<dynamic>(
          '/free-estimates',
          data: {
            if (resolvedEquipmentId != null && resolvedEquipmentId > 0)
              'equipment_id': resolvedEquipmentId,
            if ((resolvedEquipmentId == null || resolvedEquipmentId <= 0) &&
                (resolvedCustomEquipment?.isNotEmpty ?? false))
              'equipment_name': resolvedCustomEquipment,
            'service': resolvedService,
            'problem_description': resolvedDescription,
            'customer_name': customerName,
            'phone_number': phoneNumber,
          },
        );
        return _extractReference(res.data);
      }

      final form = FormData();
      if (resolvedEquipmentId != null && resolvedEquipmentId > 0) {
        form.fields.add(MapEntry('equipment_id', '$resolvedEquipmentId'));
      } else if (resolvedCustomEquipment?.isNotEmpty ?? false) {
        form.fields.add(MapEntry('equipment_name', resolvedCustomEquipment!));
      }
      form.fields.add(MapEntry('service', resolvedService));
      form.fields.add(MapEntry('problem_description', resolvedDescription));
      form.fields.add(MapEntry('customer_name', customerName));
      form.fields.add(MapEntry('phone_number', phoneNumber));
      for (final photo in limited) {
        if (photo.bytes != null) {
          form.files.add(
            MapEntry(
              'photos',
              MultipartFile.fromBytes(
                photo.bytes!,
                filename: photo.name.isEmpty ? 'photo.jpg' : photo.name,
              ),
            ),
          );
        } else if (photo.path != null && photo.path!.isNotEmpty) {
          form.files.add(
            MapEntry(
              'photos',
              await MultipartFile.fromFile(photo.path!, filename: photo.name),
            ),
          );
        }
      }
      final res = await _dio.post<dynamic>('/free-estimates', data: form);
      return _extractReference(res.data);
    }

    try {
      return await send(
        resolvedEquipmentId: equipmentId,
        resolvedCustomEquipment: trimmedCustomEquipment,
        resolvedService: trimmedService,
        resolvedDescription: problemDescription,
      );
    } on DioException catch (e) {
      final code = e.response?.statusCode ?? 0;
      if ((code == 400 || code == 422) &&
          (isCustomEquipment || isCustomService)) {
        final notes = <String>[
          if (isCustomEquipment) 'Other Equipment: $trimmedCustomEquipment',
          if (isCustomService) 'Other Service: $trimmedService',
          problemDescription,
        ];
        final resolvedId =
            (equipmentId != null && equipmentId > 0)
                ? equipmentId
                : (fallbackEquipmentId != null && fallbackEquipmentId > 0)
                    ? fallbackEquipmentId
                    : 1;
        final resolvedSvc = isCustomService
            ? ((fallbackService?.trim().isNotEmpty ?? false)
                ? fallbackService!.trim()
                : 'Repair')
            : trimmedService;
        return await send(
          resolvedEquipmentId: resolvedId,
          resolvedService: resolvedSvc,
          resolvedDescription: notes.join('\n'),
        );
      }
      rethrow;
    }
  }

  String? _extractReference(dynamic data) {
    if (data is Map) {
      final d = data['data'];
      if (d is Map) return d['reference']?.toString() ?? d['id']?.toString() ?? d['token_id']?.toString();
      return data['reference']?.toString() ?? data['id']?.toString() ?? data['token_id']?.toString();
    }
    return null;
  }
}

final freeEstimatesRepositoryProvider = Provider<FreeEstimatesRepository>((ref) {
  return FreeEstimatesRepository();
});
