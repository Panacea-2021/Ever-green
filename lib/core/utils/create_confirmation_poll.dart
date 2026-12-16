import 'dart:async';

import '../data/evergreen_repository.dart';
import '../errors/failures.dart';

/// Returns true when [error] represents a timeout, connectivity loss, or 5xx
/// response after the backend may already have committed the write.
bool isRecoverableCreateError(Object error) {
  final failure = error is FailureException ? error.failure : error;
  return failure is TimeoutFailure ||
      failure is NetworkFailure ||
      failure is NoConnectionFailure ||
      (failure is ServerFailure && failure.statusCode >= 500);
}

/// Runs [submit] while concurrently polling [checkCreated] after [initialDelay]
/// every [interval] (up to [maxAttempts]).
///
/// The backend persists new records quickly and often stalls HTTP responses on
/// synchronous email/push delivery. Resolving as soon as either [submit] returns
/// or [checkCreated] observes the new record avoids multi-second/60s waits
/// while guarding against duplicate-entry false positives via [alreadyExisted].
Future<T> runWithCreateConfirmationPoll<T>({
  required Future<T> Function() submit,
  required bool alreadyExisted,
  required Future<T?> Function() checkCreated,
  bool Function()? canContinue,
  void Function(Timer?)? onTimerChanged,
  Duration initialDelay = const Duration(milliseconds: 800),
  Duration interval = const Duration(milliseconds: 1200),
  int maxAttempts = 35,
}) {
  final completer = Completer<T>();
  Timer? timer;
  var settled = false;
  var checking = false;
  var attempts = 0;

  void clearTimer() {
    timer?.cancel();
    timer = null;
    onTimerChanged?.call(null);
  }

  void finishValue(T value) {
    if (settled) return;
    settled = true;
    clearTimer();
    if (!completer.isCompleted) completer.complete(value);
  }

  void finishError(Object error, StackTrace stackTrace) {
    if (settled) return;
    settled = true;
    clearTimer();
    if (!completer.isCompleted) completer.completeError(error, stackTrace);
  }

  bool active() => !settled && (canContinue?.call() ?? true);

  void scheduleNext(Duration delay) {
    if (!active() || attempts >= maxAttempts) return;
    timer?.cancel();
    timer = Timer(delay, () async {
      if (!active()) return;
      if (!checking) {
        checking = true;
        attempts++;
        try {
          final created = await checkCreated();
          if (created != null) {
            finishValue(created);
            return;
          }
        } catch (_) {
          // Transient poll failures must not abort the main submit request.
        } finally {
          checking = false;
        }
      }
      scheduleNext(interval);
    });
    onTimerChanged?.call(timer);
  }

  if (!alreadyExisted) {
    scheduleNext(initialDelay);
  }

  submit().then(
    finishValue,
    onError: (Object error, StackTrace stackTrace) async {
      if (settled) return;
      clearTimer();
      if (!alreadyExisted && isRecoverableCreateError(error) && active()) {
        try {
          final created = await checkCreated();
          if (created != null) {
            finishValue(created);
            return;
          }
        } catch (_) {}
      }
      finishError(error, stackTrace);
    },
  );

  return completer.future;
}
