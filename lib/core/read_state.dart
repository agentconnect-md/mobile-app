import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api/models.dart';
import 'streaming/live_updates.dart';

/// Home's Recent sessions: the member's own web chats, or every conversation.
enum RecentScope { mine, all }

/// Unread rows first, each group in the list's own order (as the console's
/// `unreadFirst`).
List<T> unreadFirst<T>(Iterable<T> rows, bool Function(T row) unread) =>
    [...rows.where(unread), ...rows.where((r) => !unread(r))];

/// A read the app sent: hides the row's `unread` from list data older than it.
class _Mark {
  _Mark(this.at);
  final DateTime at;

  /// [ReadState.tick] once the server answered (or the call failed); null while it is on its way.
  int? done;
}

/// The signed-in member's read / unread state of web chats, shared with the
/// web console through the Control Plane (`unread` on session rows, `PUT
/// /sessions/read-state`), for one organization.
///
/// What is on screen is registered here by the screens that show it ([show],
/// [showConversation]); while the app is in front ([front]) those sessions
/// are being read. They are marked read on the server, as the console does:
///
///  * when they come on screen,
///  * when they show new activity while on screen (a live event for one of
///    them, or a list that still says `unread`),
///  * once more when they leave the screen or the app leaves the front.
///
/// Every call is best effort and never blocks the UI. Until the server
/// confirms a mark, the rows it covers read as read here: [isUnread] takes
/// the [tick] at which a list was requested and hides `unread` from list data
/// requested before the mark was answered.
class ReadState extends ChangeNotifier {
  ReadState({
    required this.send,
    Stream<LiveEvent>? events,
    this.throttle = const Duration(seconds: 2),
  }) {
    _sub = events?.listen(_onEvent);
  }

  /// Tells the server these sessions are read (`PUT /sessions/read-state`).
  final Future<void> Function(List<String> ids) send;
  StreamSubscription<LiveEvent>? _sub;

  /// Least time between two marks of what is on screen for new activity.
  final Duration throttle;

  /// What each screen shows: session ids, and web chat conversation ids
  /// whose sessions are not known yet (a new chat).
  final Map<Object, Set<String>> _shown = {};
  final Map<Object, String> _shownConversations = {};

  /// The Mac: the conversation the window shows beside the Sessions list. A
  /// screen's sessions count only while they meet it (a hidden destination
  /// keeps its screens alive). Null on phones: whatever is registered is on
  /// screen.
  Set<String>? _visible;

  /// The Mac: the window shows a new chat beside the list. A chat registered
  /// by its conversation ([showConversation]) counts only then. Ignored on
  /// phones ([_visible] null).
  bool _visibleNewChat = false;

  bool _front = true;
  Set<String> _reading = const {};
  final Map<String, _Mark> _marks = {};
  int _tick = 0;
  Timer? _again;
  DateTime? _lastActivityMark;
  bool _disposed = false;

  /// Finds a web chat conversation's sessions in the lists the app holds.
  Set<String> Function(String conversationId)? resolve;

  /// Moves once for every mark the server answered: a list read with the
  /// value it had when it was requested is newer than the marks up to it.
  int get tick => _tick;

  /// The sessions being read now: on screen with the app in front.
  Set<String> get reading => _reading;

  /// The app (the Mac: its window) is in front.
  bool get front => _front;
  set front(bool v) {
    if (v == _front) return;
    _front = v;
    _update();
  }

  /// The Mac only, see [_visible]: what the window shows (no new chat).
  set desktopVisible(Set<String>? ids) => desktopShows(ids);

  /// The Mac only: the window shows the conversation of [ids], or a new chat
  /// ([newChat]) beside the Sessions list; nothing while another destination
  /// is on screen. Null: a phone.
  void desktopShows(Set<String>? ids, {bool newChat = false}) {
    _visible = ids;
    _visibleNewChat = newChat;
    _update();
  }

  /// [owner] shows [sessionIds] (a conversation's sessions, and the tasks shown in it).
  void show(Object owner, Set<String> sessionIds) {
    _shown[owner] = {...sessionIds.where((id) => id.isNotEmpty)};
    _update();
  }

  /// [owner] shows the web chat [conversationId] whose session it doesn't
  /// know (a chat started here): its sessions count once a list holds them.
  void showConversation(Object owner, String conversationId) {
    if (_shownConversations[owner] == conversationId) return;
    _shownConversations[owner] = conversationId;
    _update();
  }

  /// [owner] left the screen.
  void hide(Object owner) {
    final had = _shown.remove(owner) != null;
    if (_shownConversations.remove(owner) != null || had) _update();
  }

  /// The lists the app holds changed ([rows], requested at [asOf]): a new
  /// chat may have a session now, and a list that still says `unread` for
  /// what is on screen is activity seen there (a coordinator's task replied).
  void listsChanged({Iterable<SessionRow> rows = const [], int asOf = 0}) {
    _update();
    if (rows.any((r) => r.unread && _reading.contains(r.sessionId) && !_hides(r.sessionId, asOf))) {
      _activity();
    }
  }

  /// Whether [row] reads as unread here, from list data requested at [asOf].
  bool isUnread(SessionRow row, int asOf) =>
      row.unread && !_reading.contains(row.sessionId) && !_hides(row.sessionId, asOf);

  /// A conversation is unread while any of its sessions is.
  bool conversationUnread(Conversation c, int asOf) => c.sessions.any((s) => isUnread(s, asOf));

  bool _hides(String id, int asOf) {
    final m = _marks[id];
    if (m == null) return false;
    final done = m.done;
    return done == null || done > asOf;
  }

  Set<String> _computeReading() {
    if (!_front) return const {};
    final visible = _visible;
    final out = <String>{...?visible};
    for (final ids in _shown.values) {
      if (visible == null || ids.any(visible.contains)) out.addAll(ids);
    }
    final resolve = this.resolve;
    // The Mac keeps a new chat's page alive under another destination.
    if (resolve != null && (visible == null || _visibleNewChat)) {
      for (final conv in _shownConversations.values) {
        out.addAll(resolve(conv));
      }
    }
    return out;
  }

  void _update() {
    if (_disposed) return;
    final next = _computeReading();
    final before = _reading;
    if (setEquals(next, before)) return;
    _reading = next;
    // Arriving marks what came on screen; leaving (or the app going to the
    // back) marks what was there up to that moment.
    final changed = {...next.difference(before), ...before.difference(next)};
    _mark(changed);
    notifyListeners();
  }

  void _onEvent(LiveEvent e) {
    final id = e.sessionId;
    if (id != null && _reading.contains(id)) _activity();
  }

  /// New activity in what is on screen: mark it read again, at most once per [throttle].
  void _activity() {
    if (_reading.isEmpty || _disposed) return;
    final last = _lastActivityMark;
    final now = DateTime.now();
    final wait = last == null ? Duration.zero : throttle - now.difference(last);
    if (wait <= Duration.zero) {
      _again?.cancel();
      _again = null;
      _lastActivityMark = now;
      _mark(_reading);
    } else {
      _again ??= Timer(wait, () {
        _again = null;
        _lastActivityMark = DateTime.now();
        _mark(_reading);
      });
    }
  }

  /// Marks [ids] read on the server (best effort) and here at once.
  void markRead(Iterable<String> ids) => _mark(ids.toSet());

  void _mark(Set<String> ids) {
    if (ids.isEmpty || _disposed) return;
    final now = DateTime.now();
    // Old answered marks are dropped: every list has been read again since.
    _marks.removeWhere((_, m) => m.done != null && now.difference(m.at) > const Duration(minutes: 10));
    final marks = {for (final id in ids) id: _marks[id] = _Mark(now)};
    notifyListeners();
    unawaited(send(ids.toList()).catchError((Object _) {}).whenComplete(() {
      if (_disposed) return;
      _tick++;
      for (final m in marks.values) {
        m.done = _tick;
      }
      notifyListeners();
    }));
  }

  bool _notifyQueued = false;

  /// Listeners hear of a change after the current frame: screens register
  /// what they show while they build.
  @override
  void notifyListeners() {
    if (_disposed || _notifyQueued) return;
    _notifyQueued = true;
    scheduleMicrotask(() {
      _notifyQueued = false;
      if (!_disposed) super.notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _sub?.cancel();
    _again?.cancel();
    super.dispose();
  }
}
