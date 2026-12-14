import '../../core/webchat/chat_controller.dart';
import 'bubbles.dart';
import 'live_turn.dart';

/// The relay acknowledges the post that will be saved. Leave any other
/// person's identical message visible when replacing that post with its live copy.
List<Entry> storedBesideCoordinatorTurn(List<Entry> stored, int mark, List<LiveItem> live) {
  final acknowledged = {
    for (final item in live)
      if (item.kind == LiveKind.user) ?item.postId,
  };
  final unacknowledged = live.where((i) => i.kind != LiveKind.user || i.postId == null).toList();
  return [
    for (final row in storedBesideLive(stored, mark, unacknowledged))
      if (row is! UserEntry || !acknowledged.contains(row.postId) || (row.seq ?? mark) <= mark) row,
  ];
}

bool coordinatorTurnStored(List<Entry> tail, List<LiveItem> live, {required bool waited}) {
  final sent = lastTurnMessage(live);
  final postId = sent?.postId;
  if (postId == null) return liveTurnStored(tail, live, waited: waited);
  final root = tail.indexWhere((row) => row is UserEntry && row.postId == postId);
  if (root < 0) return false;
  final text = live.lastWhere((item) => item.kind == LiveKind.user).text.trim();
  return liveTurnStored(
    [
      // The acknowledged row supplies identity even if the saved text was rewritten.
      UserEntry(text, null),
      for (final row in tail.skip(root + 1))
        if (row is! UserEntry || row.text.trim() != text) row,
    ],
    live,
    waited: waited,
  );
}
