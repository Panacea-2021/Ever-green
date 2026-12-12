import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

final ValueNotifier<String?> _webSuccessToastMessage =
    ValueNotifier<String?>(null);
Timer? _webSuccessToastTimer;

/// Consistent Evergreen green success toast for website create/edit operations.
///
/// Rendered by [WebSuccessToastHost] above the root Navigator so it is never
/// cleared by `context.pop()` / `context.go()` and never clipped by any route.
void showWebSuccessToast(BuildContext context, String message) {
  if (!kIsWeb) return;
  final trimmed = message.trim();
  if (trimmed.isEmpty) return;

  _webSuccessToastTimer?.cancel();
  _webSuccessToastMessage.value = trimmed;
  _webSuccessToastTimer = Timer(const Duration(seconds: 3), () {
    _webSuccessToastMessage.value = null;
  });
}

/// Top-level host mounted inside `MaterialApp.builder` on web so success toasts
/// always appear at the bottom of the viewport above all page content.
class WebSuccessToastHost extends StatelessWidget {
  const WebSuccessToastHost({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        child,
        Positioned(
          left: 24,
          right: 24,
          bottom: 28,
          child: IgnorePointer(
            child: ValueListenableBuilder<String?>(
              valueListenable: _webSuccessToastMessage,
              builder: (_, message, __) {
                if (message == null || message.isEmpty) {
                  return const SizedBox.shrink();
                }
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
                          color: const Color(0xFF106220),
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
                            const Icon(
                              Icons.check_circle_outline,
                              color: Colors.white,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                message,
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
