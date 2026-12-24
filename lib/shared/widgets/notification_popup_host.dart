import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../core/push/notification_sound.dart';

class NotificationPopupData {
  final int id;
  final String title;
  final String body;
  final VoidCallback? onTap;

  const NotificationPopupData({
    required this.id,
    required this.title,
    required this.body,
    this.onTap,
  });
}

int _nextPopupId = 1;
final ValueNotifier<List<NotificationPopupData>> _activeNotificationPopups =
    ValueNotifier<List<NotificationPopupData>>(const []);
final Map<int, Timer> _popupTimers = <int, Timer>{};
final Map<String, DateTime> _recentPopupShownAt = <String, DateTime>{};
const Duration _duplicateWindow = Duration(seconds: 30);

/// Shows a single floating notification popup card at the top of the screen.
/// Duplicate payloads arriving within [_duplicateWindow] are ignored, and at
/// most one notification card is visible on screen at a time.
void showNotificationPopup({
  required String title,
  required String body,
  VoidCallback? onTap,
  Duration duration = const Duration(seconds: 6),
}) {
  final cleanTitle = title.trim();
  final cleanBody = body.trim();
  if (cleanTitle.isEmpty && cleanBody.isEmpty) return;

  final resolvedTitle = cleanTitle.isEmpty ? 'EverGreen' : cleanTitle;
  final dedupKey =
      '${resolvedTitle.toLowerCase()}|${cleanBody.toLowerCase()}';
  final now = DateTime.now();
  _recentPopupShownAt.removeWhere(
    (_, shownAt) => now.difference(shownAt) >= _duplicateWindow,
  );
  final lastShown = _recentPopupShownAt[dedupKey];
  if (lastShown != null && now.difference(lastShown) < _duplicateWindow) {
    return;
  }
  _recentPopupShownAt[dedupKey] = now;

  final popup = NotificationPopupData(
    id: _nextPopupId++,
    title: resolvedTitle,
    body: cleanBody,
    onTap: onTap,
  );

  // Soft chime with every live notification (web + mobile).
  unawaited(NotificationSound.play());

  // Only show one notification card at a time on screen.
  for (final timer in _popupTimers.values) {
    timer.cancel();
  }
  _popupTimers.clear();
  _activeNotificationPopups.value = [popup];

  _popupTimers[popup.id] = Timer(duration, () {
    dismissNotificationPopupById(popup.id);
  });
}

void dismissNotificationPopupById(int id) {
  _popupTimers.remove(id)?.cancel();
  final next =
      _activeNotificationPopups.value.where((p) => p.id != id).toList();
  _activeNotificationPopups.value = next;
}

void dismissNotificationPopup() {
  for (final timer in _popupTimers.values) {
    timer.cancel();
  }
  _popupTimers.clear();
  _recentPopupShownAt.clear();
  _activeNotificationPopups.value = const [];
}

/// Top-level overlay host that renders push/in-app notification popups above
/// all routes without needing a Navigator/Scaffold ancestor.
class NotificationPopupHost extends StatelessWidget {
  const NotificationPopupHost({super.key, required this.child});

  final Widget child;

  static const _green = Color(0xFF106220);

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    return Stack(
      children: [
        child,
        Positioned(
          top: kIsWeb ? 16 : topPad + 10,
          left: 16,
          right: 16,
          child: Align(
            alignment: Alignment.topCenter,
            child: ValueListenableBuilder<List<NotificationPopupData>>(
              valueListenable: _activeNotificationPopups,
              builder: (context, popups, _) {
                if (popups.isEmpty) return const SizedBox.shrink();
                return ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: kIsWeb ? 420 : 380,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < popups.length; i++) ...[
                        if (i > 0) const SizedBox(height: 10),
                        _PopupCard(
                          key: ValueKey('notification-popup-${popups[i].id}'),
                          data: popups[i],
                          isPrimary: i == popups.length - 1,
                          green: _green,
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _PopupCard extends StatelessWidget {
  const _PopupCard({
    super.key,
    required this.data,
    required this.isPrimary,
    required this.green,
  });

  final NotificationPopupData data;
  final bool isPrimary;
  final Color green;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: isPrimary
            ? const ValueKey('notification-popup-card')
            : ValueKey('notification-popup-card-${data.id}'),
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          final cb = data.onTap;
          dismissNotificationPopupById(data.id);
          cb?.call();
        },
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: green.withValues(alpha: 0.28),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.16),
                blurRadius: 22,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: green.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  Icons.notifications_active_outlined,
                  color: green,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      data.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1A1A1A),
                      ),
                    ),
                    if (data.body.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        data.body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 12.5,
                          color: Color(0xFF555555),
                          height: 1.35,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                key: isPrimary
                    ? const ValueKey('notification-popup-close')
                    : ValueKey('notification-popup-close-${data.id}'),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(
                  minWidth: 28,
                  minHeight: 28,
                ),
                icon: const Icon(
                  Icons.close,
                  size: 18,
                  color: Color(0xFF777777),
                ),
                onPressed: () => dismissNotificationPopupById(data.id),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
