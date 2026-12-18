import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Soft two-tone chime played whenever a live notification arrives.
///
/// On mobile, sound is skipped when the phone is on **Silent** or **Vibrate**
/// (Android ringer mode). On iOS the audio session uses `respectSilence` so
/// the hardware mute switch is honoured.
class NotificationSound {
  NotificationSound._();

  static final AudioPlayer _player = AudioPlayer();
  static DateTime? _lastPlayedAt;
  static const _minGap = Duration(milliseconds: 450);
  static const _deviceChannel = MethodChannel('com.evergreen/device');
  static bool _audioContextReady = false;

  /// Plays [assets/sounds/notification_chime.wav]. Rapid duplicates are
  /// coalesced so a burst of catch-up alerts does not overlap harshly.
  static Future<void> play() async {
    final now = DateTime.now();
    final last = _lastPlayedAt;
    if (last != null && now.difference(last) < _minGap) return;
    if (!await _shouldPlayAudibleSound()) return;
    _lastPlayedAt = now;
    try {
      await _ensureAudioContext();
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

  /// False when Android ringer is silent/vibrate so we never force a chime.
  static Future<bool> _shouldPlayAudibleSound() async {
    if (kIsWeb) return true;
    if (defaultTargetPlatform != TargetPlatform.android) return true;
    try {
      final mode = await _deviceChannel.invokeMethod<String>('getRingerMode');
      if (mode == 'silent' || mode == 'vibrate') {
        if (kDebugMode) {
          debugPrint('NotificationSound skipped (ringer=$mode)');
        }
        return false;
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('NotificationSound ringer check failed: $e');
      }
    }
    return true;
  }

  static Future<void> _ensureAudioContext() async {
    if (_audioContextReady || kIsWeb) return;
    _audioContextReady = true;
    try {
      // iOS: ambient category respects the mute switch.
      // Android: notificationRingtone usage also follows ringer settings.
      await _player.setAudioContext(
        AudioContextConfig(respectSilence: true).build(),
      );
    } catch (e) {
      if (kDebugMode) {
        debugPrint('NotificationSound audio context failed: $e');
      }
    }
  }
}
