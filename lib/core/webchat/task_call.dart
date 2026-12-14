import 'dart:convert';

import '../api/models.dart';

enum TaskCallPhase { starting, created }

class TaskCall {
  const TaskCall(this.messageId, this.title, this.phase);

  final String messageId;
  final String title;
  final TaskCallPhase phase;
}

const _sendMessageTitles = {
  'sendMessage',
  'agentconnect: sendMessage',
  'agentconnect.sendMessage',
  'agentconnect/sendMessage',
  'agentconnect · sendMessage',
  'mcp__agentconnect__sendMessage',
  'mcp_agentconnect_sendMessage',
  'mcp.agentconnect.sendMessage',
  'sendMessage (agentconnect MCP Server)',
};
final _sendMessageId = RegExp(
  r'^(?:runtime:)?(?:mcp__agentconnect__sendMessage-|mcp_agentconnect_sendMessage__).+',
);

bool isCoordinatorSendMessage(String title, String id) =>
    id.isNotEmpty && (_sendMessageTitles.contains(title.trim()) || _sendMessageId.hasMatch(id));

bool _starting(String? status) => status == 'running' || status == 'in_progress';

Map<String, dynamic> _object(Object? value) {
  if (value is String) {
    try {
      value = jsonDecode(value);
    } on FormatException {
      return const {};
    }
  }
  return asMap(value);
}

bool _creationSucceeded(Object? value, [int depth = 0]) {
  if (depth > 3) return false;
  final result = _object(value);
  if (result['isError'] == true) return false;
  if (result.containsKey('ok')) {
    final id = result['taskId'];
    return result['ok'] == true && id is String && id.trim().isNotEmpty;
  }
  return asList(result['content']).any((part) => _creationSucceeded(_object(part)['text'], depth + 1));
}

/// Interpret the daemon's tool metadata and keep only what can appear on a card.
TaskCall? coordinatorTaskCall({
  required String title,
  required String id,
  required String? status,
  required String? body,
  bool truncated = false,
}) {
  if (truncated || !isCoordinatorSendMessage(title, id)) return null;
  final data = _object(body);
  if (data['toolCallId'] != id || data['truncated'] == true) return null;
  final raw = _object(data['rawInput']);
  final wrapped = raw.containsKey('server') || raw.containsKey('tool');
  if (wrapped && (raw['server'] != 'agentconnect' || raw['tool'] != 'sendMessage')) return null;
  final input = wrapped ? _object(raw['arguments']) : raw;
  final message = input['messageId'];
  final name = input['title'];
  if (input['action'] != 'delegateTask' ||
      message is! String ||
      name is! String ||
      !message.startsWith('msg-') ||
      message.length <= 4 ||
      message.trim() != message ||
      message.substring(4).trim().isEmpty) {
    return null;
  }

  final storedStatus = asStr(data['status']);
  final phase = status ?? storedStatus;
  // A live notification and a tool-body read can straddle the same update.
  if (_starting(phase) && (storedStatus == null || _starting(storedStatus))) {
    return TaskCall(message.substring(4), name.trim(), TaskCallPhase.starting);
  }
  if (phase == 'completed' &&
      (storedStatus == null || storedStatus == 'completed') &&
      _creationSucceeded(data['rawOutput'])) {
    return TaskCall(message.substring(4), name.trim(), TaskCallPhase.created);
  }
  return null;
}
