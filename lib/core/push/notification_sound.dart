import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// Soft two-tone chime played whenever a live notification arrives.
class NotificationSound {
  NotificationSound._();

  static final AudioPlayer _player = AudioPlayer();
  static DateTime? _lastPlayedAt;
  static const _minGap = Duration(milliseconds: 450);

  /// Plays [assets/sounds/notification_chime.wav]. Rapid duplicates are
  /// coalesced so a burst of catch-up alerts does not overlap harshly.
  static Future<void> play() async {
    final now = DateTime.now();
    final last = _lastPlayedAt;
    if (last != null && now.difference(last) < _minGap) return;
    _lastPlayedAt = now;
    try {
      await _player.stop();
      await _player.setReleaseMode(ReleaseMode.stop);
      await _player.setVolume(0.9);
      await _player.play(AssetSource('sounds/notification_chime.wav'));
    } catch (e) {
      if (kDebugMode) {
        debugPrint('NotificationSound.play failed: $e');
      }
    }
  }
}
