import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../ui/platform.dart';
import '../artifacts/files.dart';
import 'player.dart';
import 'recording.dart';
import 'shared_screens.dart';

/// What the page with the picture says about it.
enum ScreenEvent { loading, shown, failed, tapped }

/// The page a shared screen's picture plays in, without sound; replaced in tests.
abstract class ScreenPage {
  /// Whether it can play this at all. Asked first, because WebKit says nothing when it can't.
  Future<bool> canPlay(String type);
  Future<void> open(Uri url);

  /// Takes the picture away until the next [open].
  Future<void> clear();

  /// Where the sound is, in the video's own time. The page keeps the picture with it until told anew.
  Future<void> follow(Duration at, {required bool playing, required double speed});
  Widget view();
  void dispose();
}

typedef NewScreenPage = ScreenPage Function(void Function(ScreenEvent) onEvent);

enum PictureState {
  loading,
  shown,
  failed,

  /// This device can't play the video's format.
  unplayable,
}

/// The shared screens of a meeting's recording, in step with the sound of [player], which leads. Nothing is fetched
/// before [show]; then each file follows by itself.
class ScreenPlayer extends ChangeNotifier {
  ScreenPlayer({required this.player, required this.newPage, SignedFetch? fetch, bool? ranges})
      : _fetch = fetch ?? SignedFetch(),
        _ranges = ranges ?? isAndroid {
    player.addListener(_sync);
  }
  final MeetingPlayer player;
  final NewScreenPage newPage;
  final SignedFetch _fetch;

  /// The page reads a file piece by piece as it plays, so the link has to stay good; WebKit fetches it in one go.
  final bool _ranges;

  static const _tickEvery = Duration(milliseconds: 250);
  static const _tellEvery = 8;

  // ── What there is ──

  MeetingRecording? _of;
  int? _ofPart;
  List<ScreenShare> _shares = const [];

  /// The shares of the part that plays.
  List<ScreenShare> get shares {
    final (r, p) = (player.recording, player.part?.part);
    if (!identical(r, _of) || p != _ofPart) {
      _shares = r == null || p == null ? const [] : sharesOf(r.screens, p);
      _of = r;
      _ofPart = p;
    }
    return _shares;
  }

  int get _now => (player.part?.from ?? 0) + player.position.inMilliseconds;

  /// The shares with a picture at this moment.
  List<ScreenShare> get on {
    final now = _now;
    return [for (final s in shares) if (s.fileAt(now) != null) s];
  }

  /// The one shown: the newest unless another was chosen, which lasts until that share ends.
  ScreenShare? get share {
    final all = on;
    return all.where((s) => s.key == _chosen).firstOrNull ?? all.lastOrNull;
  }

  ScreenFile? get file => share?.fileAt(_now);

  /// The next share after this moment, or the first of them.
  ScreenShare? get next {
    final now = _now;
    return shares.where((s) => s.startMs > now).firstOrNull ?? shares.firstOrNull;
  }

  // ── Showing it ──

  String? _chosen;
  bool _showing = false;
  bool _active = true;
  bool _disposed = false;
  bool _enlarged = false;
  ScreenPage? _page;

  /// The file in the page, or on its way there.
  String? _file;

  /// The file in the page.
  String? _loaded;
  int _asked = 0;
  bool _renewed = false;
  PictureState _state = PictureState.loading;
  final _types = <String, String>{};
  final _playable = <String, bool>{};
  Timer? _tick;
  Timer? _renewal;
  int _ticks = 0;
  String _told = '';

  /// The link in the page is about to expire, and nobody looks.
  bool _stale = false;

  /// The person wants the picture; there is one while [file] isn't null.
  bool get showing => _showing;
  PictureState get state => _state;
  ScreenPage? get page => _page;

  /// The picture fills the screen, over the meeting's page.
  bool get enlarged => _enlarged;
  set enlarged(bool on) {
    if (on == _enlarged) return;
    _enlarged = on;
    _sync();
  }

  /// Called when the picture is tapped.
  VoidCallback? onTap;

  /// The meeting's page is on screen and the app in front. Out of sight the picture rests; the sound doesn't.
  set active(bool on) {
    if (on == _active) return;
    _active = on;
    // Said while the page is being laid out, so nobody is told.
    _drive();
  }

  bool get _seen => _active || _enlarged;

  /// Shows the picture, going to where one is if there is none at this moment.
  void show() {
    _showing = true;
    final to = next;
    if (file == null && to != null) {
      player.seek(Duration(milliseconds: to.startMs - (player.part?.from ?? 0)));
    }
    _sync();
  }

  void hide() {
    _showing = false;
    _enlarged = false;
    _close();
    _sync();
  }

  void choose(ScreenShare s) {
    _chosen = s.key;
    _sync();
  }

  void retry() {
    _close();
    _sync();
  }

  void _sync() {
    if (_disposed) return;
    _drive();
    notifyListeners();
  }

  void _drive() {
    if (_disposed) return;
    if (_chosen != null && !on.any((s) => s.key == _chosen)) _chosen = null;
    final f = _showing ? file : null;
    if (f == null) {
      if (_file != null) _close();
    } else if (f.key != _file) {
      unawaited(_open(f));
    } else if (_stale && _seen) {
      unawaited(_open(f, again: true));
    } else {
      _tell();
    }
    _told = _moment;
    final runs = _seen && player.playing && shares.isNotEmpty;
    if (runs != (_tick != null)) {
      _tick?.cancel();
      _tick = runs ? Timer.periodic(_tickEvery, (_) => _onTick()) : null;
    }
  }

  /// What the page shows of this moment.
  String get _moment => '${file?.key} ${[for (final s in on) s.key]} ${next?.key}';

  /// The player tells of changes, not of time going by.
  void _onTick() {
    if (_moment != _told) return _sync();
    if (++_ticks % _tellEvery == 0) _tell();
  }

  void _tell() {
    final f = file;
    if (f == null || f.key != _loaded) return;
    unawaited(_page
        ?.follow(Duration(milliseconds: _now - f.startMs), playing: player.playing && _seen, speed: player.speed)
        .catchError((_) {}));
  }

  Future<void> _open(ScreenFile f, {bool again = false}) async {
    final ask = ++_asked;
    bool left() => _disposed || ask != _asked;
    _file = f.key;
    _renewal?.cancel();
    _stale = false;
    if (!again) _renewed = false;
    _state = PictureState.loading;
    if (_loaded != f.key) {
      // Another's picture isn't shown under this one's name.
      _loaded = null;
      unawaited(_page?.clear().catchError((_) {}));
    }
    try {
      var from = f;
      if (again || (f.expiresAt?.isBefore(DateTime.now().add(const Duration(minutes: 1))) ?? false)) from = await _renew(f);
      if (left()) return;
      if (!_types.containsKey(f.key)) {
        try {
          _types[f.key] = await _typeOf(from);
        } on SignedFetchException catch (e) {
          if ((e.status != 403 && e.status != 410) || again) rethrow;
          from = await _renew(f);
          _types[f.key] = await _typeOf(from);
        }
        if (left()) return;
      }
      final type = _types[f.key]!;
      final playable = _playable[type] ??= await (_page ??= newPage(_onEvent)).canPlay(type);
      if (left()) return;
      if (!playable) {
        _close();
        // Kept, so it isn't asked again until another file's turn.
        _file = f.key;
        _set(PictureState.unplayable);
        return;
      }
      _loaded = f.key;
      await (_page ??= newPage(_onEvent)).open(from.url);
      if (left()) return;
      _tell();
      _renewLater(from);
      notifyListeners();
    } catch (_) {
      if (left()) return;
      _drop();
      _set(PictureState.failed);
    }
  }

  Future<String> _typeOf(ScreenFile f) async =>
      webmTypeOf((await _fetch.head(f.url, 64 * 1024)).bytes) ?? f.contentType;

  /// The same file with a link signed now.
  Future<ScreenFile> _renew(ScreenFile f) async {
    await player.load();
    return player.recording?.screens.where((x) => x.key == f.key).firstOrNull ??
        (throw StateError('The shared screen is gone'));
  }

  void _renewLater(ScreenFile f) {
    final until = f.expiresAt;
    if (!_ranges || until == null) return;
    final rest = until.difference(DateTime.now()) - const Duration(minutes: 1);
    _renewal = Timer(rest < const Duration(minutes: 1) ? const Duration(minutes: 1) : rest, () {
      if (_file != f.key || _page == null) return;
      if (_seen) {
        unawaited(_open(f, again: true));
      } else {
        _stale = true;
      }
    });
  }

  void _onEvent(ScreenEvent e) {
    if (_disposed || _file == null) return;
    switch (e) {
      case ScreenEvent.loading:
        _set(PictureState.loading);
      case ScreenEvent.shown:
        _renewed = false;
        _set(PictureState.shown);
      case ScreenEvent.failed:
        final f = file;
        // Its link may have expired: once more with a new one.
        if (f != null && f.key == _file && !_renewed) {
          _renewed = true;
          _drop();
          unawaited(_open(f, again: true));
          return;
        }
        _asked++;
        _drop();
        _set(PictureState.failed);
      case ScreenEvent.tapped:
        onTap?.call();
    }
  }

  void _set(PictureState s) {
    if (_disposed || s == _state && s == PictureState.shown) return;
    _state = s;
    notifyListeners();
  }

  /// Lets go of the page and what it downloads.
  void _drop() {
    _renewal?.cancel();
    _page?.dispose();
    _page = null;
    _loaded = null;
  }

  void _close() {
    _asked++;
    _stale = false;
    _file = null;
    _state = PictureState.loading;
    _drop();
  }

  @override
  void dispose() {
    _disposed = true;
    player.removeListener(_sync);
    _tick?.cancel();
    _close();
    super.dispose();
  }
}
