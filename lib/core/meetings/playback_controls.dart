import 'package:flutter/services.dart';

/// What the system's own controls show: the lock screen, Control Center, a headset's buttons, the Mac's Now Playing.
typedef NowPlaying = ({String title, Duration position, Duration? length, double speed, bool playing});

/// The person used one of those controls.
abstract interface class PlaybackCommands {
  void onPlay();
  void onPause();
  void onSeek(Duration to);
  void onSkip(Duration by);
}

/// The system's playback controls, one player at a time. On Android they also keep the sound going with the app in the
/// background. A platform without them (a test) ignores all of it.
class PlaybackControls {
  static const _channel = MethodChannel('agentconnect/playback');
  static PlaybackCommands? _owner;

  Future<void> show(PlaybackCommands owner, NowPlaying now) {
    _owner = owner;
    _channel.setMethodCallHandler(_command);
    return _tell('show', {
      'title': now.title,
      'positionMs': now.position.inMilliseconds,
      'lengthMs': now.length?.inMilliseconds,
      'speed': now.speed,
      'playing': now.playing,
    });
  }

  Future<void> hide(PlaybackCommands owner) async {
    if (!identical(_owner, owner)) return;
    _owner = null;
    await _tell('hide');
  }

  static Future<void> _tell(String method, [Object? args]) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } on MissingPluginException catch (_) {
      // No such controls here.
    } on PlatformException catch (_) {
      // The sound plays all the same.
    }
  }

  static Future<void> _command(MethodCall call) async {
    final ms = Duration(milliseconds: call.arguments is num ? (call.arguments as num).round() : 0);
    switch (call.method) {
      case 'play':
        _owner?.onPlay();
      case 'pause':
        _owner?.onPause();
      case 'seek':
        _owner?.onSeek(ms);
      case 'skip':
        _owner?.onSkip(ms);
    }
  }
}
