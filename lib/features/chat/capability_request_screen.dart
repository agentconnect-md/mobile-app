import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/api/capability_requests.dart';
import '../../core/auth/app_state.dart';
import '../../core/auth/native.dart';
import '../../core/push/push.dart' show requestTag;
import '../../core/webchat/chat_controller.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/theme.dart';
import 'capability_card.dart';

/// One capability request on its own, as a `request` push opens it: the conversation's card, read by its id.
class CapabilityRequestScreen extends StatefulWidget {
  const CapabilityRequestScreen({super.key, required this.requestId, this.load, this.open});
  final String requestId;

  /// Reads the request (default: the open account's client).
  final Future<CapabilityRequest> Function(String requestId)? load;

  /// Opens the request's page in the web console (default: the browser).
  final Future<void> Function()? open;

  @override
  State<CapabilityRequestScreen> createState() => _CapabilityRequestScreenState();
}

class _CapabilityRequestScreenState extends State<CapabilityRequestScreen> {
  CapabilityRequest? _first;
  bool _gone = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  /// A request found settled takes its notification with it.
  Future<CapabilityRequest> _read(String id) async {
    final CapabilityRequest r;
    if (widget.load != null) {
      r = await widget.load!(id);
    } else {
      final app = AppScope.read(context);
      final org = app.current?.orgId;
      if (org == null) throw StateError('signed out');
      r = await app.client.capabilityRequest(org, id);
    }
    if (!r.open) Native.clearNotifications([requestTag(id)]);
    return r;
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _gone = false;
      _failed = false;
    });
    try {
      final r = await _read(widget.requestId);
      if (mounted) setState(() => _first = r);
    } catch (e) {
      if (mounted) setState(() => e is ApiException && e.status == 404 ? _gone = true : _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final r = _first;
    final agent = r?.agentName ?? '';
    final Widget body;
    if (r != null) {
      final item = LiveItem(LiveKind.capability, '')
        ..capability = CapabilityCard(
          requestId: r.id,
          generation: r.generation,
          summary: r.summary,
          reason: r.reason,
        );
      body = ListView(
        padding: readablePadding(context, const EdgeInsets.all(16)),
        children: [CapabilityCardView(item: item, initial: r, load: _read, open: widget.open)],
      );
    } else if (_gone || _failed) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_gone ? l.capRequestGone : l.capStatusUnavailable,
                textAlign: TextAlign.center, style: TextStyle(color: p.secondary, fontSize: 15, height: 1.4)),
            if (_failed) ...[
              const SizedBox(height: 12),
              TextButton(onPressed: _load, child: Text(l.tryAgain)),
            ],
          ]),
        ),
      );
    } else {
      body = const Center(child: Spinner());
    }
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: navTitleAlign, children: [
          Text(l.capRequestTitle),
          if (agent.isNotEmpty)
            Text(agent, maxLines: 1, overflow: TextOverflow.ellipsis, style: mono(context, size: 12)),
        ]),
      ),
      body: SafeArea(top: false, child: body),
    );
  }
}
