import 'dart:async';

/// When a meeting's notes are read again: every ten seconds during the call and for half an hour after it, while the
/// agent goes over them, and only while [active].
class NotesFollow {
  NotesFollow(this._read, {DateTime Function()? now}) : _now = now ?? DateTime.now;
  final void Function() _read;
  final DateTime Function() _now;

  static const _every = Duration(seconds: 10);
  static const _after = Duration(minutes: 30);

  bool _active = false;
  bool _live = false;
  DateTime? _endedAt;
  Timer? _timer;

  bool get _due => _live || (_endedAt != null && _now().isBefore(_endedAt!.add(_after)));

  /// The page is on screen and the app in front. Coming back to it reads at once.
  set active(bool on) {
    if (on == _active) return;
    _active = on;
    if (on && _due) _read();
    _set();
  }

  /// The meeting's transcript still grows, or when its call ended.
  void meeting({required bool live, DateTime? endedAt}) {
    if (live == _live && endedAt == _endedAt) return;
    _live = live;
    _endedAt = endedAt;
    _set();
  }

  void _set() {
    final on = _active && _due;
    if (on == (_timer != null)) return;
    _timer?.cancel();
    _timer = !on
        ? null
        : Timer.periodic(_every, (_) {
            if (_due) return _read();
            _timer?.cancel();
            _timer = null;
          });
  }

  void dispose() => _timer?.cancel();
}
