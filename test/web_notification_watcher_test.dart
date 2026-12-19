import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/core/push/push_service.dart';
import 'package:evergreen/features/notifications/data/notifications_provider.dart';
import 'package:evergreen/features/notifications/data/web_notification_watcher.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeNotificationsRepository implements NotificationsRepository {
  /// Newest first, like the real endpoint.
  List<NotificationEntry> items = [];

  @override
  Future<int> getUnreadCount() async =>
      items.where((e) => !e.notification.isRead).length;

  @override
  Future<(List<NotificationEntry>, bool, int?)> getPage(int page) async =>
      (List.of(items), false, items.length);

  @override
  Future<void> markRead({List<int>? ids}) async {}
}

NotificationEntry _entry(
  int id, {
  String? title,
  String? description,
  int? taskId,
  bool isRead = false,
  DateTime? createdAt,
}) =>
    NotificationEntry(
      AppNotification(
        id: id,
        title: title ?? 'Title $id',
        description: description ?? 'Description $id',
        taskId: taskId,
        isRead: isRead,
        createdAt: createdAt,
      ),
    );

class _Popup {
  const _Popup(this.title, this.body, this.tag, this.taskId);
  final String title;
  final String body;
  final String tag;
  final int? taskId;
}

void main() {
  late _FakeNotificationsRepository repo;
  late WidgetRef ref;
  late List<_Popup> popups;

  Future<WebNotificationWatcher> arrange(
    WidgetTester tester, {
    required bool popupEnabled,
  }) async {
    // checkNow clears muted-at via SharedPreferences (non-web key exists even
    // with no signed-in user). Without a mock the channel call hangs/fails in CI.
    SharedPreferences.setMockInitialValues({});
    repo = _FakeNotificationsRepository();
    popups = [];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [notificationsRepositoryProvider.overrideWithValue(repo)],
        child: Consumer(
          builder: (context, r, _) {
            ref = r;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    return WebNotificationWatcher(
      ref,
      popupEnabled: () async => popupEnabled,
      showPopup: (title, body, tag, taskId) =>
          popups.add(_Popup(title, body, tag, taskId)),
    );
  }

  Future<List<int>> listedIds() async {
    final feed = await ref.read(notificationsControllerProvider.future);
    return feed.items.map((e) => e.notification.id).toList();
  }

  testWidgets('push ON: refreshes the list and shows one popup per new item',
      (tester) async {
    final watcher = await arrange(tester, popupEnabled: true);
    repo.items = [_entry(1)];

    // First look only records what is already there.
    await watcher.checkNow(force: true);
    expect(popups, isEmpty);
    expect(await listedIds(), [1]);

    repo.items = [
      _entry(2, title: 'New task', description: 'Task #7 assigned', taskId: 7),
      ..._itemsOf(repo),
    ];
    await watcher.checkNow();

    expect(popups, hasLength(1));
    expect(popups.single.title, 'New task');
    expect(popups.single.body, 'Task #7 assigned');
    expect(popups.single.taskId, 7);
    expect(
      popups.single.tag,
      WebNotificationWatcher.popupTag('New task', 'Task #7 assigned'),
    );
    // The cached list was invalidated, so the new item shows up.
    expect(await listedIds(), [2, 1]);
  });

  testWidgets('push OFF: refreshes the list but never shows a popup',
      (tester) async {
    final watcher = await arrange(tester, popupEnabled: false);
    repo.items = [_entry(1)];
    await watcher.checkNow(force: true);
    expect(await listedIds(), [1]);

    repo.items = [_entry(2, taskId: 9), ..._itemsOf(repo)];
    await watcher.checkNow();

    expect(popups, isEmpty);
    expect(await listedIds(), [2, 1]);
  });

  testWidgets('a notification already announced is not popped up twice',
      (tester) async {
    final watcher = await arrange(tester, popupEnabled: true);
    repo.items = [_entry(1)];
    await watcher.checkNow(force: true);

    repo.items = [_entry(2), ..._itemsOf(repo)];
    await watcher.checkNow();
    await watcher.checkNow(force: true);
    await watcher.checkNow(force: true);

    expect(popups, hasLength(1));
  });

  testWidgets('read notifications never pop up', (tester) async {
    final watcher = await arrange(tester, popupEnabled: true);
    repo.items = [_entry(1)];
    await watcher.checkNow(force: true);

    repo.items = [_entry(2, isRead: true), ..._itemsOf(repo)];
    await watcher.checkNow(force: true);

    expect(popups, isEmpty);
  });

  testWidgets('at most three popups per check, oldest first', (tester) async {
    final watcher = await arrange(tester, popupEnabled: true);
    repo.items = [_entry(1)];
    await watcher.checkNow(force: true);

    repo.items = [
      _entry(6),
      _entry(5),
      _entry(4),
      _entry(3),
      _entry(2),
      ..._itemsOf(repo),
    ];
    await watcher.checkNow();

    expect(popups.map((p) => p.title), ['Title 2', 'Title 3', 'Title 4']);
    expect(await listedIds(), [6, 5, 4, 3, 2, 1]);
  });

  testWidgets(
      'push re-enabled: replays unread alerts from the muted window',
      (tester) async {
    // Start with popups off so priming does not wipe muted_at.
    final mutedWatcher = await arrange(tester, popupEnabled: false);
    final mutedSince =
        DateTime.now().subtract(const Duration(minutes: 5));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      'push_notifications_enabled_muted_at_ms',
      mutedSince.millisecondsSinceEpoch,
    );

    repo.items = [
      _entry(1, createdAt: mutedSince.subtract(const Duration(hours: 1))),
    ];
    await mutedWatcher.checkNow(force: true);
    expect(popups, isEmpty);
    // Mute window must survive priming while push is still off.
    expect(
      prefs.getInt('push_notifications_enabled_muted_at_ms'),
      mutedSince.millisecondsSinceEpoch,
    );

    // Arrival while muted — still no popup.
    repo.items = [
      _entry(
        2,
        title: 'While muted',
        description: 'Should replay on enable',
        createdAt: mutedSince.add(const Duration(minutes: 1)),
      ),
      ..._itemsOf(repo),
    ];
    await mutedWatcher.checkNow(force: true);
    expect(popups, isEmpty);

    // Turn push back on and bump catch-up epoch (same as Settings toggle).
    final onWatcher = WebNotificationWatcher(
      ref,
      popupEnabled: () async => true,
      showPopup: (title, body, tag, taskId) =>
          popups.add(_Popup(title, body, tag, taskId)),
    );
    ref.read(pushCatchupEpochProvider.notifier).state++;
    // checkNow awaits a 700ms stagger between catch-up popups; advance the
    // fake async clock or the test hangs waiting on Future.delayed.
    final catchup = onWatcher.checkNow(force: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await catchup;

    expect(popups, hasLength(1));
    expect(popups.single.title, 'While muted');
    expect(popups.single.body, 'Should replay on enable');
  });
}

List<NotificationEntry> _itemsOf(_FakeNotificationsRepository repo) =>
    List.of(repo.items);
