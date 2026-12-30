import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import '../../ui/platform.dart';
import '../api/api_client.dart';
import '../artifacts/files.dart';
import 'audio_engine.dart';
import 'ogg_caf.dart';
import 'playback_controls.dart';
import 'recording.dart';
import 'transcript.dart';

enum RecordingState {
  loading,

  /// [MeetingPlayer.recording] says what there is of it.
  ready,
  deleted,

  /// Not the caller's to hear, or the server has none.
  hidden,
  failed,
}

/// Plays one meeting's recording. A part is fetched whole into a temporary file when it is first wanted, with a client
/// that sends no app credentials, and the files are deleted with the player. Only one player sounds at a time.
class MeetingPlayer extends ChangeNotifier implements PlaybackCommands {
  MeetingPlayer({
    required this.client,
    required this.org,
    required this.meetingId,
    SignedFetch? fetch,
    AudioEngine Function()? engine,
    PlaybackControls? controls,
    bool? caf,
    Future<Directory> Function()? folder,
  })  : _fetch = fetch ?? SignedFetch(),
        _newEngine = engine ?? SystemAudioEngine.new,
        _controls = controls ?? PlaybackControls(),
        _caf = caf ?? isApple,
        _makeFolder = folder ?? _newFolder;
  final ApiClient client;
  final String org;
  final String meetingId;
  final SignedFetch _fetch;
  final AudioEngine Function() _newEngine;
  final PlaybackControls _controls;

  /// Apple's player doesn't read Ogg well.
  final bool _caf;

  final Future<Directory> Function() _makeFolder;

  static const speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
  static const _preparingEvery = Duration(seconds: 15);
  static MeetingPlayer? _sounding;

  // ── The recording ──

  RecordingState get state => _state;
  RecordingState _state = RecordingState.loading;

  MeetingRecording? get recording => _recording;
  MeetingRecording? _recording;

  Timer? _again;
  bool _active = false;
  bool _disposed = false;
  Future<void>? _loading;

  /// The page is on screen and the app in front: a recording in the making is asked for again.
  set active(bool on) {
    if (on == _active) return;
    _active = on;
    _schedule();
  }

  /// Reads the recording again, with links signed now. A failure keeps what was read before.
  Future<void> load() => _loading ??= _read().whenComplete(() => _loading = null);

  Future<void> _read() async {
    if (_recording == null && _state != RecordingState.loading) _set(() => _state = RecordingState.loading);
    try {
      final r = await client.meetingRecording(org, meetingId);
      _set(() {
        _recording = r;
        _state = RecordingState.ready;
      });
    } on ApiException catch (e) {
      if (e.status == 410 || e.status == 404) {
        _set(() {
          // Nobody offers its lines any more, nor waits for it to be prepared.
          _recording = null;
          _state = e.status == 410 ? RecordingState.deleted : RecordingState.hidden;
        });
        unawaited(_stop());
      } else if (_recording == null) {
        _set(() => _state = RecordingState.failed);
      }
    } catch (_) {
      if (_recording == null) _set(() => _state = RecordingState.failed);
    }
    _schedule();
  }

  void _schedule() {
    _again?.cancel();
    if (_active && !_disposed && (_recording?.preparing ?? false)) _again = Timer(_preparingEvery, load);
  }

  // ── Playing ──

  AudioEngine? _engine;
  StreamSubscription<void>? _changes;
  int? _chosen;

  /// The part the engine has open.
  int? _open;
  final Map<int, File> _files = {};
  final Map<int, Duration> _lengths = {};
  final Map<int, Duration> _places = {};
  Directory? _folder;
  Completer<void>? _cancel;

  /// The last thing asked for; an older one that was still loading gives way.
  int _asked = 0;
  bool _wanted = false;
  bool _busy = false;
  bool _problem = false;
  Timer? _spanTimer;
  Duration? _spanEnd;

  RecordingPart? get part {
    final parts = _recording?.parts ?? const [];
    return parts.where((p) => p.part == _chosen).firstOrNull ?? parts.firstOrNull;
  }

  bool get playing => _engine?.playing ?? false;

  /// Playing was asked for and its sound has not arrived.
  bool get loading => _busy && _wanted;

  /// The part can't be played.
  bool get problem => _problem;

  double get speed => _speed;
  double _speed = 1;

  /// The transcript line that plays, or is paused in the middle.
  TranscriptLine? get line => _line;
  TranscriptLine? _line;

  Duration get position {
    final p = part?.part;
    return p != null && p == _open && !_busy ? _engine!.position : _places[p] ?? Duration.zero;
  }

  Duration? get length => _lengths[part?.part] ?? part?.length;

  void toggle() => playing || loading ? pause() : _play();

  void _play() {
    final p = part;
    if (p == null) return;
    final end = length;
    // At its end it starts over.
    final over = (_open == p.part && _engine!.ended) || (end != null && position >= end);
    unawaited(_start(p, at: over ? Duration.zero : null, play: true));
  }

  void pause() {
    _wanted = false;
    unawaited(_engine?.pause());
    _changed();
  }

  /// Goes to a place in the part, out of any line that plays.
  void seek(Duration to) {
    final p = part;
    if (p == null) return;
    final end = length;
    final at = to < Duration.zero ? Duration.zero : (end != null && to > end ? end : to);
    _leaveLine();
    if (_open == p.part && !_busy) {
      unawaited(_engine!.seek(at).then((_) => _changed()));
    } else {
      // Kept for when it plays, also by a part still on its way.
      _places[p.part] = at;
    }
    _changed();
  }

  void setSpeed(double speed) {
    _speed = speed;
    unawaited(_engine?.setSpeed(speed));
    _changed();
  }

  /// Another part, at the place it was left.
  void show(RecordingPart p) {
    if (p.part == part?.part) return;
    _asked++;
    _leaveLine();
    _keepPlace();
    _cancelFetch();
    _wanted = _busy = _problem = false;
    unawaited(_engine?.pause());
    _chosen = p.part;
    _changed();
  }

  /// Whether [line] can be heard, and if not, whether that is because audio was off.
  RecordingSpan? spanOf(TranscriptLine line) =>
      line.chat || line.endMs <= line.startMs ? null : _recording?.spanOf(line.startMs, line.endMs);
  bool saidWhileOff(TranscriptLine line) =>
      !line.chat && line.endMs > line.startMs && (_recording?.saidWhileOff(line.startMs, line.endMs) ?? false);

  /// Plays one line and stops at its end; again pauses it, or goes on with it.
  void toggleLine(TranscriptLine line) {
    if (identical(line, _line)) return playing || loading ? pause() : _play();
    final span = spanOf(line);
    if (span == null) return;
    if (span.part.part != part?.part) show(span.part);
    _leaveLine();
    _line = line;
    _spanEnd = span.to;
    unawaited(_start(span.part, at: span.from, play: true));
  }

  Future<void> _start(RecordingPart p, {Duration? at, required bool play}) async {
    final ask = ++_asked;
    bool left() => _disposed || ask != _asked;
    if (!identical(_sounding, this)) _sounding?.pause();
    _sounding = this;
    _wanted = play;
    _problem = false;
    if (at != null) _places[p.part] = at;
    try {
      if (_open != p.part) {
        _busy = true;
        _changed();
        final file = await _fileOf(p);
        if (left()) return;
        final engine = _engine ??= _listen(_newEngine());
        _open = null;
        final length = await engine.open(file, at: _places[p.part] ?? Duration.zero);
        if (left()) return;
        if (length != null) _lengths[p.part] = length;
        await engine.setSpeed(_speed);
        // A place chosen while it loaded.
        final place = _places[p.part];
        if (place != null && place != engine.position) await engine.seek(place);
        if (left()) return;
        _open = p.part;
      } else if (at != null) {
        await _engine!.seek(at);
        if (left()) return;
      }
      _busy = false;
      if (_wanted) await _engine!.play();
    } on DownloadCancelled {
      return;
    } catch (e) {
      if (left()) return;
      _busy = _wanted = false;
      _leaveLine();
      // A deleted recording says so by itself.
      _problem = _state == RecordingState.ready;
    }
    _changed();
  }

  AudioEngine _listen(AudioEngine e) {
    _changes = e.changes.listen((_) {
      if (e.ended) {
        _wanted = false;
        _leaveLine();
        // It would sound again by itself after a jump back.
        unawaited(e.pause());
      }
      _changed();
    });
    return e;
  }

  Future<File> _fileOf(RecordingPart p) async {
    final have = _files[p.part];
    if (have != null) return have;
    _cancelFetch();
    final cancel = _cancel = Completer<void>();
    final folder = _folder ??= await _makeFolder();
    var from = p;
    for (var renewed = false;; renewed = true) {
      final ogg = File('${folder.path}/part-${p.part}-$_asked.ogg');
      try {
        await _fetch.toFile(from.url, ogg, cancel: cancel.future);
        final file = _caf ? await _toCaf(ogg) : ogg;
        if (_disposed) throw const DownloadCancelled();
        return _files[p.part] = file;
      } on SignedFetchException catch (e) {
        if ((e.status != 403 && e.status != 410) || renewed) rethrow;
        // The link expired, or the recording is gone: the server knows.
        await load();
        final next = _recording?.parts.where((x) => x.part == p.part).firstOrNull;
        if (_state != RecordingState.ready || next == null) rethrow;
        from = next;
      }
    }
  }

  static Future<File> _toCaf(File ogg) async {
    final caf = File('${ogg.path}.caf');
    final (a, b) = (ogg.path, caf.path);
    await Isolate.run(() => oggOpusToCaf(File(a), File(b)));
    await ogg.delete();
    return caf;
  }

  void _cancelFetch() {
    if (!(_cancel?.isCompleted ?? true)) _cancel!.complete();
  }

  void _keepPlace() {
    final open = _open;
    if (open != null) _places[open] = _engine!.position;
  }

  void _leaveLine() {
    _line = null;
    _spanEnd = null;
    _spanTimer?.cancel();
  }

  /// Ends a line at its end, however fast it plays.
  void _watchLine() {
    _spanTimer?.cancel();
    final end = _spanEnd;
    if (end == null || !playing) return;
    final rest = end - _engine!.position;
    if (rest > Duration.zero) {
      _spanTimer = Timer(rest * (1 / _speed), _watchLine);
      return;
    }
    _leaveLine();
    pause();
  }

  void _changed() {
    if (_disposed) return;
    _watchLine();
    if (identical(_sounding, this) && _open != null) {
      unawaited(_controls.show(this, (
        title: _title,
        position: position,
        length: length,
        speed: _speed,
        playing: playing,
      )));
    }
    notifyListeners();
  }

  /// What the system's controls call the recording.
  String title = '';
  String get _title => _recording?.title ?? title;

  @override
  void onPlay() => playing ? null : _play();
  @override
  void onPause() => pause();
  @override
  void onSeek(Duration to) => seek(to);
  @override
  void onSkip(Duration by) => seek(position + by);

  Future<void> _stop() async {
    _asked++;
    _wanted = _busy = false;
    _leaveLine();
    _cancelFetch();
    _open = null;
    final e = _engine;
    _engine = null;
    unawaited(_changes?.cancel());
    if (identical(_sounding, this)) _sounding = null;
    unawaited(_controls.hide(this));
    try {
      await e?.dispose();
    } catch (_) {
      // Nothing sounds any more.
    }
    _files.clear();
    final f = _folder;
    _folder = null;
    if (f != null) await _delete(f);
  }

  void _set(void Function() f) {
    if (_disposed) return;
    f();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _again?.cancel();
    unawaited(_stop());
    super.dispose();
  }

  // ── Files ──

  static Directory get _root => Directory('${Directory.systemTemp.path}/meeting-audio');

  static Future<Directory> _newFolder() async => (await _root.create(recursive: true)).createTemp('m-');

  /// Deletes what a player left behind: when the app starts, for one that was killed, and at sign-out.
  static Future<void> clearFiles() => _delete(_root);

  static Future<void> _delete(Directory d) async {
    try {
      if (await d.exists()) await d.delete(recursive: true);
    } catch (_) {
      // The next start tries again.
    }
  }
}
