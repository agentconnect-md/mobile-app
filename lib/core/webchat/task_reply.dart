import 'dart:convert';

/// Provenance on a published post or a saved text row. Only sessionId is an
/// outward session id. Neither the task key nor the request identifies a result.
class TaskReply {
  const TaskReply._(this.taskId, this.messageId, this.inReplyTo, this.sessionId, this.title, this.internal);

  final String taskId;
  final String messageId;
  final String inReplyTo;
  final String? sessionId;
  final String? title;
  final bool internal;

  static TaskReply? fromBody(String? body) {
    if (body == null || !body.contains('taskReply')) return null;
    try {
      return fromEnvelope(jsonDecode(body));
    } on FormatException {
      return null;
    }
  }

  static TaskReply? fromEnvelope(Object? envelope) {
    if (envelope is! Map) return null;
    final facts = envelope['taskReply'];
    if (facts is! Map) return null;
    String? field(String key) {
      final value = facts[key];
      return value is String && value.trim().isNotEmpty ? value : null;
    }

    final task = field('taskId'), result = field('messageId'), request = field('inReplyTo');
    if (task == null || result == null || request == null) return null;
    return TaskReply._(task, result, request, field('sessionId'), field('title'), envelope['sessionMessage'] != null);
  }
}
