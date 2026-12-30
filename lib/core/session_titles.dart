import 'package:flutter/foundation.dart';

import 'api/models.dart';

/// A saved rename (`PUT /sessions/{id}/title`): what the server answered, and which conversation it names.
class SessionRename {
  const SessionRename(
      {required this.sessionId,
      required this.title,
      required this.manual,
      this.members = const {},
      this.webchatPrimary = false});
  final String sessionId;

  /// The title the session is shown by now: the rename, or the automatic title after a clear (null: none yet).
  final String? title;

  /// A person's rename is in force; false once it was cleared.
  final bool manual;

  /// The sessions of the conversation, when it has several.
  final Set<String> members;

  /// [sessionId] is a webchat conversation's primary, whose title is always the conversation's.
  final bool webchatPrimary;

  /// The one title of a conversation of several sessions, as the server's list gives it: null leaves each its own.
  String? get conversationTitle => manual || webchatPrimary ? title : null;
}

/// Renames made in this app, for one organization. The server sends no event for a rename, so every list and page
/// that holds rows of its own takes it from here at once, and a list requested before the rename was saved is
/// corrected when it arrives ([apply] with the [tick] at its request); one requested later is the server's word.
class SessionTitles extends ChangeNotifier {
  final Map<String, (int, SessionRename)> _renames = {};
  int _tick = 0;
  bool _disposed = false;

  /// Moves once for every saved rename.
  int get tick => _tick;

  /// The last rename, for a listener.
  SessionRename? get last => _last;
  SessionRename? _last;

  void renamed(SessionRename r) {
    // The save can answer after the organization was left.
    if (_disposed) return;
    _renames[r.sessionId] = (++_tick, r);
    _last = r;
    notifyListeners();
  }

  /// [c] as read at [asOf], with the renames saved since.
  Conversation apply(Conversation c, int asOf) {
    for (final (at, r) in _renames.values) {
      if (at <= asOf) continue;
      if (!c.sessions.any((s) => s.sessionId == r.sessionId || r.members.contains(s.sessionId))) continue;
      c = Conversation(
        key: c.key,
        platform: c.platform,
        sessions: [for (final s in c.sessions) s.sessionId == r.sessionId ? s.withTitle(r.title) : s],
        serverTitle: r.members.length > 1 ? r.conversationTitle : c.serverTitle,
        memberCount: c.memberCount,
        representativeId: c.representativeId,
      );
    }
    return c;
  }

  List<Conversation> applyAll(List<Conversation> list, int asOf) =>
      asOf >= _tick ? list : [for (final c in list) apply(c, asOf)];

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
