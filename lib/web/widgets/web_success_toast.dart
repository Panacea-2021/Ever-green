import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

typedef _ToastPayload = ({
  String message,
  bool isWarning,
  bool isError,
  bool centered,
});

final ValueNotifier<_ToastPayload?> _toastPayload =
    ValueNotifier<_ToastPayload?>(null);
Timer? _toastTimer;
int _mountedHostCount = 0;

/// Dismisses any visible action popup or toast banner.
void dismissSuccessToast() {
  _toastTimer?.cancel();
  _toastPayload.value = null;
}

/// Consistent Evergreen green toast for website create/edit operations shown at
/// the top of the viewport.
///
/// Rendered by [WebSuccessToastHost] above the root Navigator so it is never
/// cleared by `context.pop()` / `context.go()` and never clipped by any route.
void showWebSuccessToast(BuildContext context, String message) {
  if (!kIsWeb) return;
  showSuccessToast(context, message);
}

/// Cross-platform (website + mobile) Evergreen notification toast/popup
/// rendered by [WebSuccessToastHost] above the root Navigator so it survives
/// `context.pop()` / `context.go()`.
///
/// By default (`centered: false`), banners appear at the top of the screen.
/// Task workflow actions (Accept, Start Work, Hold, etc.) pass `centered: true`
/// so their confirmation popup appears in the middle of the screen.
///
/// Falls back to [ScaffoldMessenger] if [WebSuccessToastHost] is not mounted
/// (for example, in isolated widget tests).
void showSuccessToast(
  BuildContext context,
  String message, {
  bool isWarning = false,
  bool isError = false,
  bool centered = false,
}) {
  final trimmed = message.trim();
  if (trimmed.isEmpty) return;

  if (_mountedHostCount == 0) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger != null) {
      final fallbackColor = isError
          ? const Color(0xFFD32F2F)
          : isWarning
              ? const Color(0xFFD97706)
              : const Color(0xFF106220);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              trimmed,
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: Colors.white,
              ),
            ),
            backgroundColor: fallbackColor,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 4),
          ),
        );
      return;
    }
  }

  _toastTimer?.cancel();
  _toastPayload.value = (
    message: trimmed,
    isWarning: isWarning,
    isError: isError,
    centered: centered,
  );
  _toastTimer = Timer(const Duration(seconds: 3), () {
    _toastPayload.value = null;
  });
}

/// Top-level host mounted inside `MaterialApp.builder` (both web and mobile)
/// so top toast banners and middle-of-screen task popups appear above all
/// page content and survive route transitions.
class WebSuccessToastHost extends StatefulWidget {
  const WebSuccessToastHost({super.key, required this.child});

  final Widget child;

  @override
  State<WebSuccessToastHost> createState() => _WebSuccessToastHostState();
}

class _WebSuccessToastHostState extends State<WebSuccessToastHost> {
  @override
  void initState() {
    super.initState();
    _mountedHostCount++;
  }

  @override
  void dispose() {
    _mountedHostCount = math.max(0, _mountedHostCount - 1);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    final topOffset = kIsWeb ? 20.0 : topPad + 12.0;
    const horizontalInset = kIsWeb ? 24.0 : 16.0;

    return Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: ValueListenableBuilder<_ToastPayload?>(
            valueListenable: _toastPayload,
            builder: (_, payload, __) {
              if (payload == null || payload.message.isEmpty) {
                return const SizedBox.shrink();
              }
              final accentColor = payload.isError
                  ? const Color(0xFFD32F2F)
                  : payload.isWarning
                      ? const Color(0xFFD97706)
                      : const Color(0xFF106220);
              final icon = payload.isError
                  ? Icons.error_outline
                  : payload.isWarning
                      ? Icons.warning_amber_rounded
                      : Icons.check_circle_outline;

              if (!payload.centered) {
                return Align(
                  alignment: Alignment.topCenter,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      horizontalInset,
                      topOffset,
                      horizontalInset,
                      0,
                    ),
                    child: IgnorePointer(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: Material(
                          color: Colors.transparent,
                          child: Container(
                            key: const ValueKey('top-toast-banner'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 14,
                            ),
                            decoration: BoxDecoration(
                              color: accentColor,
                              borderRadius: BorderRadius.circular(12),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.2),
                                  blurRadius: 16,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(icon, color: Colors.white, size: 20),
                                const SizedBox(width: 10),
                                Flexible(
                                  child: Text(
                                    payload.message,
                                    style: const TextStyle(
                                      fontFamily: 'Montserrat',
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }

              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Material(
                    color: Colors.transparent,
                    child: Container(
                      key: const ValueKey('center-action-popup'),
                      margin: const EdgeInsets.symmetric(horizontal: 24),
                      padding: const EdgeInsets.fromLTRB(24, 22, 24, 16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: accentColor.withValues(alpha: 0.35),
                          width: 1.5,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.18),
                            blurRadius: 28,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: accentColor.withValues(alpha: 0.12),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(icon, color: accentColor, size: 28),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            payload.message,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF14201A),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextButton(
                            onPressed: dismissSuccessToast,
                            style: TextButton.styleFrom(
                              foregroundColor: accentColor,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 8,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: const Text(
                              'OK',
                              style: TextStyle(
                                fontFamily: 'Montserrat',
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
