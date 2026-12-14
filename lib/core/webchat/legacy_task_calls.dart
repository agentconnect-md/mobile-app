import 'dart:convert';

import '../api/models.dart';
import 'task_call.dart';

/// Tool outputs arrive without bodies on the legacy socket. Keep a small,
/// session-scoped window of evidence across turn settlement and reconnects.
class LegacyTaskCalls {
  LegacyTaskCalls(this.sessionId, this.read, this.onChanged);

  final String sessionId;
  final Future<ToolBodyChunk> Function(String id, int offset) read;
  final void Function() onChanged;
  final _calls = <String, _Probe>{};
  bool _reading = false;
  bool _closed = false;
  bool _working = false;
  bool _ready = false;

  Map<String, ({String? status, TaskCall? call})> get evidence => {
    for (final e in _calls.entries)
      e.key: !_working && e.value.running
          ? (status: null, call: null)
          : (status: e.value.status, call: e.value.call),
  };

  void observe({
    required Iterable<({String id, String title, String? status})> tools,
    required bool working,
    required bool ready,
  }) {
    _working = working;
    if (ready && !_ready) {
      for (final probe in _calls.values) {
        if (probe.call == null && !probe.loading) probe.attempted = false;
      }
    }
    _ready = ready;
    final recent = tools.toList().reversed.take(32).toList();
    for (final tool in recent.reversed) {
      final status = tool.status == 'in_progress' ? 'running' : tool.status;
      final previous = _calls[tool.id];
      if (previous?.status == status ||
          (previous?.terminal == true && (status == 'running' || status == 'pending' || status == null))) {
        continue;
      }
      _calls.remove(tool.id);
      final probe = _Probe(tool.title, status);
      if (status == 'completed' && previous?.running == true) probe.call = previous?.call;
      _calls[tool.id] = probe;
    }
    while (_calls.length > 64) {
      _calls.remove(_calls.keys.first);
    }
    _next();
  }

  void dispose() => _closed = true;

  Future<void> _next() async {
    if (_closed || !_ready || _reading) return;
    MapEntry<String, _Probe>? candidate;
    for (final e in _calls.entries) {
      if (!e.value.attempted && (e.value.status == 'completed' || (_working && e.value.running))) candidate = e;
    }
    if (candidate == null) return;
    final id = candidate.key;
    final probe = candidate.value;
    _reading = probe.loading = probe.attempted = true;
    TaskCall? call;
    try {
      final body = await _body(id);
      call = coordinatorTaskCall(title: probe.title, id: id, status: probe.status, body: body);
    } catch (_) {
      // History and task summaries can still supply confirmed state.
    } finally {
      _reading = probe.loading = false;
      if (!_closed && identical(_calls[id], probe) && (probe.call != null || call != null)) {
        probe.call = call;
        onChanged();
      }
      _next();
    }
  }

  Future<String?> _body(String id) async {
    const maxBytes = 128 * 1024;
    final body = StringBuffer();
    var offset = 0;
    for (var count = 0; count < 2; count++) {
      if (_closed) return null;
      final chunk = await read(id, offset);
      if ((chunk.sessionId != null && chunk.sessionId != sessionId) ||
          (chunk.toolCallId != null && chunk.toolCallId != id)) {
        return null;
      }
      offset += utf8.encode(chunk.data).length;
      if (offset > maxBytes) return null;
      body.write(chunk.data);
      if (chunk.nextOffset == null) return body.toString();
      if (chunk.data.isEmpty || chunk.nextOffset != offset) return null;
    }
    return null;
  }
}

class _Probe {
  _Probe(this.title, this.status);

  final String title;
  final String? status;
  bool attempted = false;
  bool loading = false;
  TaskCall? call;
  bool get running => status == 'running';
  bool get terminal => status == 'completed' || status == 'failed' || status == 'cancelled';
}
