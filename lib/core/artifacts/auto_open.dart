import '../api/artifacts.dart';

/// Opening on publish (artifacts.md D23, §11.2; the Mac only): which card, if any, opens the viewer by itself.
/// Only a card that arrives after the transcript's first page opens, never one from history loaded on demand
/// (the caller leaves those out), never a revision the person closed during the visit, and not a card for the
/// artifact the viewer already shows (the viewer follows it, §11.4).
class ArtifactAutoOpen {
  String? _session;
  Set<String>? _seen;
  final Set<String> _closed = {};

  static String _key(String artifactId, int revision) => '$artifactId:$revision';

  /// The cards of [sessionId]'s transcript now. The first call for a session only records what is there; later
  /// calls return the newest card that arrived since, or null.
  ArtifactMarker? arrived(String sessionId, Iterable<ArtifactMarker> cards, {String? showing}) {
    final keys = [for (final c in cards) (_key(c.artifactId, c.revision), c)];
    if (_session != sessionId || _seen == null) {
      _session = sessionId;
      _seen = {for (final (k, _) in keys) k};
      return null;
    }
    ArtifactMarker? newest;
    for (final (k, c) in keys) {
      if (_seen!.add(k) && !_closed.contains(k)) newest = c;
    }
    if (newest == null || newest.artifactId == showing) return null;
    return newest;
  }

  /// The person closed this revision's viewer: it doesn't open by itself again during the visit.
  void closed(String artifactId, int revision) => _closed.add(_key(artifactId, revision));

  /// Another conversation: start over.
  void reset() {
    _session = null;
    _seen = null;
    _closed.clear();
  }
}
