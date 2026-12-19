import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show Uint8List, kIsWeb;
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart';
import 'package:image_picker/image_picker.dart';

import '../config/environment_config.dart';
import '../errors/failures.dart';
import '../models/backend_models.dart';
import '../network/api_client.dart';
import '../../features/auth/domain/models/user_model.dart';

final evergreenRepositoryProvider = Provider<EvergreenRepository>((ref) {
  return EvergreenRepository(ref.watch(apiClientProvider));
});

/// Shared reads used by several modules. Each call throws [Failure]-carrying
/// exceptions via [unwrap], so FutureProviders surface errors as AsyncError.
class EvergreenRepository {
  final ApiClient api;

  EvergreenRepository(this.api);

  Future<List<Company>> getCompanies() async {
    final body = unwrap(await api.get<dynamic>('user/getAllCompanies'));
    return dataList(body).map(Company.fromJson).toList();
  }

  Future<List<Equipment>> getEquipments({int? companyId}) async {
    final body = unwrap(
      await api.post<dynamic>(
        'user/getAllEquipments',
        data: {if (companyId != null) 'company_link': companyId},
      ),
    );
    return dataList(body).map(Equipment.fromJson).toList();
  }

  /// `getAllTasks` is already scoped by the backend: technicians get their
  /// own tickets, client roles get their companies' tickets.
  /// [deleted] lists only soft-deleted tickets (admins / managers).
  Future<List<ServiceTask>> getTasks({
    TaskStatus? status,
    bool deleted = false,
  }) async {
    final body = unwrap(
      await api.post<dynamic>(
        'user/getAllTasks',
        data: {
          if (status != null) 'status': status.key,
          if (deleted) 'deleted': true,
        },
      ),
    );
    return dataList(body).map(ServiceTask.fromJson).toList();
  }

  /// The equipment's ticket that is not closed or deleted, or null.
  Future<ActiveEquipmentTask?> getActiveTaskForEquipment(
      int equipmentId,) async {
    if (equipmentId <= 0) return null;
    final body = unwrap(
      await api.post<dynamic>(
        'user/getActiveTaskForEquipment',
        data: {'equipment_link': equipmentId},
      ),
    );
    final data = body is Map ? body['data'] : null;
    if (data is! Map) return null;
    final parsed = ActiveEquipmentTask.fromJson(
      Map<String, dynamic>.from(data),
    );
    // Empty/malformed payloads must not block raising a ticket.
    if (parsed.id <= 0 || parsed.ticketNo.trim().isEmpty) return null;
    // Ignore a mismatched equipment_link if the API ever returns one.
    if (parsed.equipmentId != null && parsed.equipmentId != equipmentId) {
      return null;
    }
    return parsed;
  }

  /// Active issue types, or every one when [includeInactive] (admins).
  Future<List<IssueType>> getIssueTypes({bool includeInactive = false}) async {
    final body = unwrap(
      await api.post<dynamic>(
        'user/getIssueTypes',
        data: {if (includeInactive) 'include_inactive': true},
      ),
    );
    return dataList(body).map(IssueType.fromJson).toList();
  }

  Future<IssueType?> createIssueType(String name) async {
    final body = unwrap(
      await api.post<dynamic>('user/createIssueType', data: {'name': name}),
    );
    final data = body is Map ? body['data'] : null;
    return data is Map<String, dynamic> ? IssueType.fromJson(data) : null;
  }

  Future<void> updateIssueType(int id, {String? name, bool? isActive}) async {
    unwrap(
      await api.post<dynamic>(
        'user/updateIssueType',
        data: {
          'issue_type_link': id,
          if (name != null) 'name': name,
          if (isActive != null) 'is_active': isActive,
        },
      ),
    );
  }

  /// Active service types, or every one when [includeInactive] (admins).
  Future<List<ServiceType>> getServiceTypes({
    bool includeInactive = false,
  }) async {
    final body = unwrap(
      await api.post<dynamic>(
        'user/getServiceTypes',
        data: {if (includeInactive) 'include_inactive': true},
      ),
    );
    return dataList(body).map(ServiceType.fromJson).toList();
  }

  Future<void> createServiceType(String name) async {
    unwrap(
      await api.post<dynamic>('user/createServiceType', data: {'name': name}),
    );
  }

  Future<void> updateServiceType(int id, {String? name, bool? isActive}) async {
    unwrap(
      await api.post<dynamic>(
        'user/updateServiceType',
        data: {
          'service_type_link': id,
          if (name != null) 'name': name,
          if (isActive != null) 'is_active': isActive,
        },
      ),
    );
  }

  /// Admin-only on the backend.
  Future<List<User>> getUsers(
      {String? accessLevel, String? designation,}) async {
    final body = unwrap(
      await api.post<dynamic>(
        'user/getAllUser',
        data: {
          if (accessLevel != null) 'access_level': accessLevel,
          if (designation != null) 'designation': designation,
        },
      ),
    );
    return dataList(body).map(User.fromBackend).toList();
  }

  /// Uploads one file to `upload-file` and returns the stored URL/path.
  /// [fromBytes] reads the file into memory first. EG Manager profile photos
  /// on mobile use it because the gallery picker can return a path that
  /// `MultipartFile.fromFile` cannot open.
  Future<String> uploadFile(
    XFile file, {
    required String folderName,
    bool fromBytes = false,
  }) async {
    await validateUploadImageSize(file);
    final Uint8List? bytes =
        (kIsWeb || fromBytes || file.path.isEmpty)
            ? await file.readAsBytes()
            : null;
    if (bytes != null && bytes.length > maxUploadImageBytes) {
      throw const RepositoryException(imageSizeLimitMessage);
    }
    final fallbackName = file.name.isEmpty ? 'upload.jpg' : file.name;
    final parsedContentType =
        file.mimeType == null ? null : DioMediaType.parse(file.mimeType!);
    MultipartFile multipartFile;
    if (bytes != null) {
      multipartFile = MultipartFile.fromBytes(
        bytes,
        filename: fallbackName,
        contentType: parsedContentType,
      );
    } else {
      try {
        multipartFile = await MultipartFile.fromFile(
          file.path,
          filename: file.name.isEmpty ? null : file.name,
          contentType: parsedContentType,
        );
      } catch (_) {
        final fallbackBytes = await file.readAsBytes();
        if (fallbackBytes.length > maxUploadImageBytes) {
          throw const RepositoryException(imageSizeLimitMessage);
        }
        multipartFile = MultipartFile.fromBytes(
          fallbackBytes,
          filename: fallbackName,
          contentType: parsedContentType,
        );
      }
    }
    final form = FormData.fromMap({'file': multipartFile});
    final body = unwrap(
      await api.post<dynamic>(
        'user/upload-file',
        data: form,
        queryParameters: {'folderName': folderName},
      ),
    );
    String? url;
    if (body is Map) {
      url = (body['image_url'] ?? body['url'] ?? body['imageUrl'] ?? body['path'] ?? body['file'])
          ?.toString();
      // Some APIs nest the payload.
      final data = body['data'];
      if ((url == null || url.isEmpty) && data is Map) {
        url = (data['image_url'] ?? data['url'] ?? data['imageUrl'] ?? data['path'] ?? data['file'])
            ?.toString();
      }
    } else if (body is String && body.trim().isNotEmpty) {
      url = body.trim();
    }
    if (url == null || url.isEmpty) {
      throw const RepositoryException('Upload returned no file URL');
    }
    return url;
  }
}

/// Turns a stored image/file value (Cloudinary URL or `uploads/...` path)
/// into a loadable URL.
String mediaUrl(String? value) {
  final v = value?.trim();
  if (v == null || v.isEmpty) return '';
  if (v.startsWith('http://') || v.startsWith('https://')) return v;
  final path = v.replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '');
  return '${EnvironmentConfig.backendUrl}$path';
}

/// Returns the value or throws the failure as a [FailureException].
T unwrap<T>(Either<Failure, T> result) =>
    result.fold((failure) => throw FailureException(failure), (value) => value);

class FailureException implements Exception {
  final Failure failure;
  const FailureException(this.failure);
  @override
  String toString() => failure.displayMessage;
}

class RepositoryException implements Exception {
  final String message;
  const RepositoryException(this.message);
  @override
  String toString() => message;
}

/// Maximum size allowed for uploaded images (5 MB).
const int maxUploadImageBytes = 5 * 1024 * 1024;
const String imageSizeLimitMessage = 'Image size must be 5 MB or less.';

/// Maximum number of attachments allowed on a task.
const int maxTaskImages = 3;
const String maxTaskImagesMessage = 'Maximum 3 images allowed';

/// Ensures [file] does not exceed [maxUploadImageBytes].
Future<void> validateUploadImageSize(XFile file) async {
  var size = 0;
  try {
    size = await file.length();
  } catch (_) {}
  if (size <= 0) {
    try {
      size = (await file.readAsBytes()).length;
    } catch (_) {}
  }
  if (size > maxUploadImageBytes) {
    throw const RepositoryException(imageSizeLimitMessage);
  }
}

/// Ensures a picked [PlatformFile] image does not exceed [maxUploadImageBytes].
Future<void> validateUploadPlatformFileSize(PlatformFile file) async {
  var size = math.max(file.bytes?.length ?? 0, file.size);
  if (size <= 0 && file.path != null && file.path!.isNotEmpty) {
    try {
      final xfile = XFile(file.path!);
      try {
        size = await xfile.length();
      } catch (_) {}
      if (size <= 0) {
        size = (await xfile.readAsBytes()).length;
      }
    } catch (_) {}
  }
  if (size > maxUploadImageBytes) {
    throw const RepositoryException(imageSizeLimitMessage);
  }
}

/// How long reference lists stay cached after the last screen using them
/// closes. Saves invalidate these providers, so edits still show at once.
const listCacheDuration = Duration(minutes: 5);

/// Keeps an auto-dispose provider's value for [duration] after its last
/// listener leaves, so moving between screens does not refetch it.
/// Closes immediately if the provider emits an [AsyncError] so transient
/// failures are never stuck in cache.
void cacheFor(Ref ref, Duration duration) {
  final link = ref.keepAlive();
  Timer? timer;
  ref.listenSelf((_, next) {
    if (next is AsyncError) {
      timer?.cancel();
      timer = null;
      link.close();
    }
  });
  ref.onCancel(() {
    timer?.cancel();
    // `flutter test` sets the FLUTTER_TEST env var (not a dart-define).
    // Skip the keep-alive Timer so widget tests do not fail on
    // `!timersPending` after the tree is disposed.
    if (_runningFlutterTest) {
      link.close();
      return;
    }
    timer = Timer(duration, link.close);
  });
  ref.onResume(() {
    timer?.cancel();
    timer = null;
  });
  ref.onDispose(() {
    timer?.cancel();
    timer = null;
  });
}

bool get _runningFlutterTest {
  // Avoid importing flutter_test from app code; the test binding's runtime
  // type is enough to skip keep-alive Timers under `flutter test`.
  try {
    final name = WidgetsBinding.instance.runtimeType.toString();
    return name.contains('TestWidgetsFlutterBinding') ||
        name.contains('AutomatedTestWidgetsFlutterBinding');
  } catch (_) {
    return const bool.fromEnvironment('FLUTTER_TEST');
  }
}

final companiesProvider = FutureProvider.autoDispose<List<Company>>((ref) {
  // Keep the result cached briefly so returning to the Dashboard shows the
  // previously fetched companies immediately instead of refetching.
  cacheFor(ref, listCacheDuration);
  return ref.watch(evergreenRepositoryProvider).getCompanies();
});

final tasksProvider = FutureProvider.autoDispose<List<ServiceTask>>((ref) {
  cacheFor(ref, listCacheDuration);
  return ref.watch(evergreenRepositoryProvider).getTasks();
});

/// Soft-deleted tickets (admins / managers only).
final deletedTasksProvider =
    FutureProvider.autoDispose<List<ServiceTask>>((ref) {
  cacheFor(ref, listCacheDuration);
  return ref.watch(evergreenRepositoryProvider).getTasks(deleted: true);
});

/// Issue types offered when raising a task.
final issueTypesProvider = FutureProvider.autoDispose<List<IssueType>>((ref) {
  cacheFor(ref, listCacheDuration);
  return ref.watch(evergreenRepositoryProvider).getIssueTypes();
});

/// Every issue type, including deactivated ones (admins / managers).
final allIssueTypesProvider =
    FutureProvider.autoDispose<List<IssueType>>((ref) {
  cacheFor(ref, listCacheDuration);
  return ref
      .watch(evergreenRepositoryProvider)
      .getIssueTypes(includeInactive: true);
});

/// Service types offered when adding or editing equipment.
final serviceTypesProvider =
    FutureProvider.autoDispose<List<ServiceType>>((ref) {
  cacheFor(ref, listCacheDuration);
  return ref.watch(evergreenRepositoryProvider).getServiceTypes();
});

/// Every service type, including deactivated ones (admins / managers).
final allServiceTypesProvider =
    FutureProvider.autoDispose<List<ServiceType>>((ref) {
  cacheFor(ref, listCacheDuration);
  return ref
      .watch(evergreenRepositoryProvider)
      .getServiceTypes(includeInactive: true);
});

/// The equipment's active ticket (not closed or deleted), or null.
final activeTaskForEquipmentProvider = FutureProvider.autoDispose
    .family<ActiveEquipmentTask?, int>((ref, equipmentId) {
  cacheFor(ref, listCacheDuration);
  return ref
      .watch(evergreenRepositoryProvider)
      .getActiveTaskForEquipment(equipmentId);
});

/// All equipment visible to the user, or one company's when [companyId] is set.
final AutoDisposeFutureProviderFamily<List<Equipment>, int?>
    equipmentsProvider =
    FutureProvider.autoDispose.family<List<Equipment>, int?>((ref, companyId) {
  cacheFor(ref, listCacheDuration);
  if (companyId != null) {
    final all = ref.watch(equipmentsProvider(null)).valueOrNull;
    if (all != null) {
      return Future.value(
        all
            .where((e) => (e.companyId ?? e.company?.id) == companyId)
            .toList(),
      );
    }
  }
  return ref
      .watch(evergreenRepositoryProvider)
      .getEquipments(companyId: companyId);
});

final techniciansProvider = FutureProvider.autoDispose<List<User>>((ref) {
  cacheFor(ref, listCacheDuration);
  return ref
      .watch(evergreenRepositoryProvider)
      .getUsers(accessLevel: 'technician');
});
