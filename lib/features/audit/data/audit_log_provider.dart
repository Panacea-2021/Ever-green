import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/evergreen_repository.dart';
import '../../../core/errors/failures.dart';
import '../../../core/models/backend_models.dart';
import '../../../shared/providers/auth_state_provider.dart';
import '../../auth/domain/models/user_model.dart';
import '../domain/models/audit_log_entry.dart';

/// One loaded window of the server-side audit trail (`getAuditLogs`).
class AuditLogFeed {
  final List<AuditLogEntry> items;
  final int total;
  final int page;
  final bool hasMore;
  final bool loadingMore;
  final Object? loadMoreError;
  final bool filteredByOwner;

  const AuditLogFeed({
    required this.items,
    required this.total,
    required this.page,
    required this.hasMore,
    this.loadingMore = false,
    this.loadMoreError,
    this.filteredByOwner = false,
  });

  AuditLogFeed copyWith({
    List<AuditLogEntry>? items,
    int? total,
    int? page,
    bool? hasMore,
    bool? loadingMore,
    Object? loadMoreError,
    bool? filteredByOwner,
  }) {
    return AuditLogFeed(
      items: items ?? this.items,
      total: total ?? this.total,
      page: page ?? this.page,
      hasMore: hasMore ?? this.hasMore,
      loadingMore: loadingMore ?? this.loadingMore,
      loadMoreError: loadMoreError,
      filteredByOwner: filteredByOwner ?? this.filteredByOwner,
    );
  }
}

/// A 403 either in the response body (`{status: 403}`) or as the HTTP status
/// (mapped to "Access denied" by the error handler).
bool isAccessDenied(Failure? failure) => switch (failure) {
      ServerFailure(statusCode: 403) => true,
      AuthenticationFailure(message: 'Access denied') => true,
      _ => false,
    };

class AuditLogRepository {
  final EvergreenRepository _repo;

  AuditLogRepository(this._repo);

  static const pageSize = 30;

  /// Admins see every row; a Client Admin sees rows by their companies'
  /// users; POCs and service engineers see only their own actions. Newest
  /// first. A backend that still refuses the role (403) yields an empty page.
  Future<(List<AuditLogEntry>, int)> getPage(
    int page, {
    AuditEntity? entity,
    DateTime? dateFrom,
    DateTime? dateTo,
    String? search,
  }) async {
    final result = await _repo.api.post<dynamic>(
      'user/getAuditLogs',
      data: {
        'page': page,
        'limit': pageSize,
        if (entity != null) 'entity': entity.key,
        if (dateFrom != null) 'date_from': dateFrom.toUtc().toIso8601String(),
        if (dateTo != null) 'date_to': dateTo.toUtc().toIso8601String(),
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    if (isAccessDenied(result.getLeft().toNullable())) {
      return (const <AuditLogEntry>[], 0);
    }
    final body = unwrap(result);
    // `{data: [...], total}` either at the top level or inside `data`.
    final inner = body is Map && body['data'] is Map ? body['data'] : body;
    final rows = dataList(inner).map(AuditLogEntry.fromBackend).toList();
    final rawTotal = inner is Map ? inner['total'] : null;
    final total =
        rawTotal is num ? rawTotal.toInt() : int.tryParse('$rawTotal');
    return (rows, total ?? rows.length);
  }
}

final auditLogRepositoryProvider = Provider<AuditLogRepository>((ref) {
  return AuditLogRepository(ref.watch(evergreenRepositoryProvider));
});

/// The audit trail for one entity filter (null = all), paged from the server.
class AuditLogFilter {
  final AuditEntity? entity;
  final DateTime? dateFrom;
  final DateTime? dateTo;
  final String search;

  const AuditLogFilter({
    this.entity,
    this.dateFrom,
    this.dateTo,
    this.search = '',
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AuditLogFilter &&
          entity == other.entity &&
          dateFrom == other.dateFrom &&
          dateTo == other.dateTo &&
          search == other.search;

  @override
  int get hashCode => Object.hash(entity, dateFrom, dateTo, search);
}

class AuditLogController
    extends AutoDisposeFamilyAsyncNotifier<AuditLogFeed, AuditLogFilter> {
  static const int _maxBackfillPagesPerBatch = 10;

  Future<({List<AuditLogEntry> items, int lastPage, int serverTotal, bool hasMore, bool filteredOut})>
      _fetchOwnedBatch({
    required int startPage,
    required AuditLogFilter filter,
    required User? user,
    List<AuditLogEntry> initialItems = const [],
    bool initialFilteredOut = false,
  }) async {
    if (user == null) {
      return (
        items: const <AuditLogEntry>[],
        lastPage: startPage,
        serverTotal: 0,
        hasMore: false,
        filteredOut: false,
      );
    }
    final repo = ref.read(auditLogRepositoryProvider);
    final seen = initialItems.map((e) => e.id).toSet();
    final collected = List<AuditLogEntry>.from(initialItems);
    var page = startPage;
    var serverTotal = initialItems.length;
    var serverHasMore = false;
    var filteredOut = initialFilteredOut;
    var pagesFetched = 0;
    var addedThisBatch = 0;

    while (pagesFetched < _maxBackfillPagesPerBatch) {
      final (rows, total) = await repo.getPage(
        page,
        entity: filter.entity,
        dateFrom: filter.dateFrom,
        dateTo: filter.dateTo,
        search: filter.search,
      );
      pagesFetched++;
      serverTotal = total;
      for (final row in rows) {
        if (row.isOwnedByUser(user)) {
          if (seen.add(row.id)) {
            collected.add(row);
            addedThisBatch++;
          }
        } else {
          filteredOut = true;
        }
      }
      serverHasMore = rows.length >= AuditLogRepository.pageSize &&
          page * AuditLogRepository.pageSize < serverTotal;
      if (!serverHasMore || addedThisBatch >= AuditLogRepository.pageSize) {
        break;
      }
      page++;
    }

    return (
      items: collected,
      lastPage: page,
      serverTotal: serverTotal,
      hasMore: serverHasMore,
      filteredOut: filteredOut,
    );
  }

  @override
  Future<AuditLogFeed> build(AuditLogFilter filter) async {
    final user = ref.watch(currentUserProvider);
    // Keep repository watch so Riverpod disposes/rebuilds on repo changes.
    ref.watch(auditLogRepositoryProvider);
    final batch = await _fetchOwnedBatch(
      startPage: 1,
      filter: filter,
      user: user,
    );
    return AuditLogFeed(
      items: batch.items,
      total: batch.filteredOut ? batch.items.length : batch.serverTotal,
      page: batch.lastPage,
      hasMore: batch.hasMore,
      filteredByOwner: batch.filteredOut,
    );
  }

  Future<void> loadMore() async {
    final feed = state.valueOrNull;
    if (feed == null || !feed.hasMore || feed.loadingMore) return;
    final user = ref.read(currentUserProvider);
    state = AsyncData(feed.copyWith(loadingMore: true));
    try {
      final batch = await _fetchOwnedBatch(
        startPage: feed.page + 1,
        filter: arg,
        user: user,
        initialItems: feed.items,
        initialFilteredOut: feed.filteredByOwner,
      );
      state = AsyncData(
        feed.copyWith(
          items: batch.items,
          total: batch.filteredOut ? batch.items.length : batch.serverTotal,
          page: batch.lastPage,
          hasMore: batch.hasMore,
          loadingMore: false,
          filteredByOwner: batch.filteredOut,
        ),
      );
    } catch (e) {
      state = AsyncData(feed.copyWith(loadingMore: false, loadMoreError: e));
    }
  }
}

final auditLogProvider = AsyncNotifierProvider.autoDispose
    .family<AuditLogController, AuditLogFeed, AuditLogFilter>(
  AuditLogController.new,
);
