import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

typedef _ToastPayload = ({String message, bool isWarning});

final ValueNotifier<_ToastPayload?> _toastPayload =
    ValueNotifier<_ToastPayload?>(null);
Timer? _toastTimer;
int _mountedHostCount = 0;

/// Consistent Evergreen green success toast for website create/edit operations.
///
/// Rendered by [WebSuccessToastHost] above the root Navigator so it is never
/// cleared by `context.pop()` / `context.go()` and never clipped by any route.
void showWebSuccessToast(BuildContext context, String message) {
  if (!kIsWeb) return;
  showSuccessToast(context, message);
}

/// Cross-platform (website + mobile) Evergreen success/warning toast rendered
/// by [WebSuccessToastHost] above the root Navigator so it survives
/// `context.pop()` / `context.go()`.
///
/// Falls back to [ScaffoldMessenger] if [WebSuccessToastHost] is not mounted
/// (for example, in isolated widget tests).
void showSuccessToast(
  BuildContext context,
  String message, {
  bool isWarning = false,
}) {
  final trimmed = message.trim();
  if (trimmed.isEmpty) return;

  if (_mountedHostCount == 0) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger != null) {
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
            backgroundColor:
                isWarning ? const Color(0xFFD97706) : const Color(0xFF106220),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 4),
          ),
        );
      return;
    }
  }

  _toastTimer?.cancel();
  _toastPayload.value = (message: trimmed, isWarning: isWarning);
  _toastTimer = Timer(const Duration(seconds: 4), () {
    _toastPayload.value = null;
  });
}

/// Top-level host mounted inside `MaterialApp.builder` (both web and mobile)
/// so success toasts always appear above all page content and survive route
/// transitions.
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
    final media = MediaQuery.of(context);
    final bottomOffset = kIsWeb
        ? 28.0
        : math.max(
            media.viewPadding.bottom + 92.0,
            media.viewInsets.bottom + 20.0,
          );
    const horizontalInset = kIsWeb ? 24.0 : 16.0;

    return Stack(
      children: [
        widget.child,
        Positioned(
          left: horizontalInset,
          right: horizontalInset,
          bottom: bottomOffset,
          child: IgnorePointer(
            child: ValueListenableBuilder<_ToastPayload?>(
              valueListenable: _toastPayload,
              builder: (_, payload, __) {
                if (payload == null || payload.message.isEmpty) {
                  return const SizedBox.shrink();
                }
                final bgColor = payload.isWarning
                    ? const Color(0xFFD97706)
                    : const Color(0xFF106220);
                final icon = payload.isWarning
                    ? Icons.warning_amber_rounded
                    : Icons.check_circle_outline;
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: Material(
                      color: Colors.transparent,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: bgColor,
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
                            Icon(
                              icon,
                              color: Colors.white,
                              size: 20,
                            ),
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
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
