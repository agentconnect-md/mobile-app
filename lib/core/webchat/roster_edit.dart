import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../api/models.dart' show RosterEntry;
import '../coordinator.dart' show roomCap;
import 'chat_controller.dart';
import 'frames.dart';

/// An add or a removal the server refused, or that couldn't reach it.
class RosterFailure {
  const RosterFailure({required this.adding, required this.agentId, this.message});
  final bool adding;
  final String agentId;

  /// The server's reason (a 409's message), shown as it is; null: none came.
  final String? message;
}

/// A new-chat page's roster (design §5.1 `canEditRoster`): local before the first send, then changed on the server.
class RosterEdit extends ChangeNotifier {
  RosterEdit({required this.client, required this.orgId, required List<String> roster}) : _ids = [...roster];
  final ApiClient client;
  final String orgId;

  /// Agent ids, primary first.
  List<String> get ids => List.unmodifiable(_ids);
  List<String> _ids;

  ChatController? _chat;

  /// The page's chat, once it has one (it is created on the first send).
  void attach(ChatController chat) {
    _chat = chat;
    chat.newRoster = [..._ids];
  }

  /// A change is on its way to the server: sending waits for it.
  bool get pending => _pending;
  bool _pending = false;

  /// The last change that failed, shown above the message box until dismissed or the next change.
  RosterFailure? get failure => _failure;
  RosterFailure? _failure;

  bool get full => _ids.length >= roomCap;

  /// A reply is being written or messages wait: the roster can't change now (web refuses likewise).
  bool get locked {
    final c = _chat;
    return _pending || (c != null && !c.idle);
  }

  /// The roster can be added to now.
  bool get canAdd => !locked && !full;

  void dismissFailure() {
    if (_failure == null) return;
    _failure = null;
    notifyListeners();
  }

  /// Adds [agentId]; [notice] goes in the transcript once it joined a conversation that exists. False on failure.
  Future<bool> add(String agentId, {required String notice}) => _change(agentId, true, notice);

  /// Removes [agentId] (never the primary); [notice] as for [add].
  Future<bool> remove(String agentId, {required String notice}) {
    if (_ids.isEmpty || _ids.first == agentId) return Future.value(false);
    return _change(agentId, false, notice);
  }

  Future<bool> _change(String agentId, bool adding, String notice) async {
    if (adding == _ids.contains(agentId)) return true;
    if (locked || (adding && full)) return false;
    _failure = null;
    final chat = _chat;
    final conversation = chat?.conversationId;
    if (chat == null || conversation == null) {
      // Not created yet: the change is what the first send creates.
      if (adding) {
        _ids.add(agentId);
      } else {
        _ids.remove(agentId);
      }
      chat?.newRoster = [..._ids];
      notifyListeners();
      return true;
    }
    _pending = true;
    notifyListeners();
    final List<RosterEntry> next;
    try {
      next = adding
          ? await client.addConversationAgent(orgId, conversation, agentId)
          : await client.removeConversationAgent(orgId, conversation, agentId);
    } catch (e) {
      _pending = false;
      _failure = RosterFailure(adding: adding, agentId: agentId, message: e is ApiException ? e.message : null);
      notifyListeners();
      return false;
    }
    _ids = [for (final p in next) p.agentId];
    _pending = false;
    notifyListeners();
    await chat.changeRoster([for (final p in next) Participant(p.agentId, primary: p.primary)], notice: notice);
    return true;
  }
}
