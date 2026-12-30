import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';

/// Plays one local sound file at a time. The player's tests bring their own.
abstract class AudioEngine {
  /// Opens [file] paused at [at] and returns its length when known. Throws when it can't be played.
  Future<Duration?> open(File file, {Duration at = Duration.zero});
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration to);
  Future<void> setSpeed(double speed);
  Duration get position;
  bool get playing;

  /// It began or stopped, here or for the system (a call, headphones pulled out), or came to its end.
  Stream<void> get changes;

  /// The file has played to its end.
  bool get ended;
  Future<void> dispose();
}

/// The platform's own player. It pauses for a call or another app's sound and when headphones are pulled out, and goes
/// on after a short interruption.
class SystemAudioEngine implements AudioEngine {
  final _player = AudioPlayer();

  @override
  Future<Duration?> open(File file, {Duration at = Duration.zero}) async {
    // Each time: the live view of an agent's browser may have set up the session its own way since.
    await (await AudioSession.instance).configure(const AudioSessionConfiguration.speech());
    return _player.setFilePath(file.path, initialPosition: at);
  }

  @override
  Future<void> play() async {
    // Its future ends with the playing, which is told by [changes].
    unawaited(_player.play().catchError((_) {}));
  }

  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> seek(Duration to) => _player.seek(to);
  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);
  @override
  Duration get position => _player.position;
  @override
  bool get playing => _player.playing && !ended;
  @override
  bool get ended => _player.processingState == ProcessingState.completed;
  @override
  Stream<void> get changes => _player.playerStateStream;
  @override
  Future<void> dispose() => _player.dispose();
}
