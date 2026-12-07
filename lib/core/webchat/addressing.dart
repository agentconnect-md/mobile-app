// Who a composer send addresses in a multi-agent conversation: a port of the console's conversation-addressing.ts.

/// One roster member as the composer names it.
class RosterName {
  const RosterName(this.agentId, this.name);
  final String agentId;
  final String name;
}

/// A `/` skill picked from the list, owned by [agentId]: it narrows the send while its token still leads.
class CommandPick {
  const CommandPick(this.agentId, this.name);
  final String agentId;
  final String name;
}

/// What still counts as the same name one character later: Unicode letters, digits and underscore.
final _nameChar = RegExp(r'[\p{L}\p{N}_]', unicode: true);
final _space = RegExp(r'\s');

bool _isNameChar(String c) => _nameChar.hasMatch(c);

/// [c] would glue an `@` right after it to its word (so the `@` would address no one).
bool isMentionNameChar(String c) => _isNameChar(c);

/// Each `@` offset that addresses someone: the longest roster name there and who answers to it.
Map<int, ({int len, List<String> ids})> _claims(List<RosterName> roster, String text) {
  final claims = <int, ({int len, List<String> ids})>{};
  if (roster.length <= 1) return claims;
  for (final p in roster) {
    final name = p.name.trim();
    if (name.isEmpty) continue;
    final at = RegExp('@${RegExp.escape(name)}(?![\\p{L}\\p{N}_])', caseSensitive: false, unicode: true);
    for (final m in at.allMatches(text)) {
      final start = m.start;
      // An `@` welded to the word before it is an address, not a mention.
      if (start > 0 && _isNameChar(text[start - 1])) continue;
      final len = m.end - m.start;
      final claim = claims[start];
      if (claim == null || len > claim.len) {
        claims[start] = (len: len, ids: [p.agentId]);
      } else if (len == claim.len && !claim.ids.contains(p.agentId)) {
        // Two members sharing a display name are ambiguous: both are woken.
        claim.ids.add(p.agentId);
      }
    }
  }
  return claims;
}

/// The roster members the `@Name`s typed in [text] address, in roster order; empty means no narrowing.
List<String> typedMentionIds(List<RosterName> roster, String text) {
  final mentioned = {for (final c in _claims(roster, text).values) ...c.ids};
  return [for (final p in roster) if (mentioned.contains(p.agentId)) p.agentId];
}

/// Where the recognized `@Name`s sit in [text] (start, end), in order: the same matching as [typedMentionIds].
List<(int, int)> mentionRanges(List<RosterName> roster, String text) {
  final claims = _claims(roster, text).entries.toList()..sort((a, b) => a.key - b.key);
  return [for (final c in claims) (c.key, c.key + c.value.len)];
}

/// The wire `mentions` of one send: typed ones as they are, else the whole roster of a multi-agent room.
List<String> wireMentions(List<String> roster, List<String> typed) {
  if (typed.isNotEmpty || roster.length <= 1) return [...typed];
  return [...roster];
}

/// The `@` mention being typed at [caret]: the `@`'s offset and the text after it, or null.
({int start, String query})? mentionQueryAt(String text, int caret) {
  if (caret < 0 || caret > text.length) return null;
  final upto = text.substring(0, caret);
  final at = upto.lastIndexOf('@');
  if (at == -1) return null;
  final query = upto.substring(at + 1);
  if (_space.hasMatch(query)) return null;
  if (at > 0 && _isNameChar(upto[at - 1])) return null;
  return (start: at, query: query);
}

/// The end of the token starting at [start] (its sigil): the run of non-space characters after it.
int mentionSpanEnd(String text, int start) {
  var end = start + 1;
  while (end < text.length && !_space.hasMatch(text[end])) {
    end++;
  }
  return end;
}

/// The `/token` [text] leads with (after whitespace only), as the daemon's command gate reads it.
String? leadingCommandToken(String text) => RegExp(r'^\s*/(\S+)').firstMatch(text)?.group(1);

/// One send's explicit mentions: typed `@Name`s, plus a picked skill's owner while its token leads and it is a member.
List<String> sendMentions(List<RosterName> roster, String text, CommandPick? pick) {
  final typed = typedMentionIds(roster, text);
  final owner = pick != null &&
          roster.length > 1 &&
          roster.any((p) => p.agentId == pick.agentId) &&
          leadingCommandToken(text) == pick.name &&
          !typed.contains(pick.agentId)
      ? [pick.agentId]
      : const <String>[];
  return [...typed, ...owner];
}
