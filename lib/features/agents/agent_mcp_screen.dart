import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api/agent_mcp.dart';
import '../../core/api/api_client.dart';
import '../../core/api/models.dart';
import '../../core/api/runtime_catalog.dart';
import '../../core/auth/app_state.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/errors.dart';
import '../../ui/icons.dart';
import '../../ui/platform.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../nav.dart';
import 'agent_console.dart';
import 'agent_editor.dart';
import 'edit_sheet.dart';

/// The MCP servers an agent can use, each with a switch that saves at once, and what it may do with their tools.
/// Adding a server, signing in to one and changing a restriction happen in the console.
class AgentMcpScreen extends StatefulWidget {
  const AgentMcpScreen({super.key, required this.editor, required this.agent});
  final AgentEditor editor;
  final Agent agent;

  @override
  State<AgentMcpScreen> createState() => _AgentMcpScreenState();
}

class _AgentMcpScreenState extends State<AgentMcpScreen> with WidgetsBindingObserver {
  late Agent _agent = widget.editor.latest ?? widget.agent;
  List<McpRow>? _rows;
  Map<String, McpToolPolicy>? _policies;
  Object? _loadError;

  /// The server whose switch is being saved, and what it is being set to.
  (String, bool)? _saving;

  /// Counts saves. A read that began before one was answered may hold the agent as it was before.
  int _saves = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from the console: a server may have been added, signed in to or restricted there.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _saving == null) _load();
  }

  Future<void> _load() async {
    final e = widget.editor;
    final saves = _saves;
    try {
      final read = await e.read();
      final (providers, report, policies) = await (
        e.client.mcpProviders(e.orgId),
        // An unreachable daemon hides only its own servers.
        e.report(read).then<DaemonReport?>((r) => r, onError: (_) => null),
        e.client.mcpToolPolicies(e.orgId, e.agentId).then<Map<String, McpToolPolicy>?>((p) => p, onError: (_) => null),
      ).wait;
      if (!mounted) return;
      final agent = saves == _saves ? read : _agent;
      final profile = report?.profiles.where((p) => p.runtime == agent.runtime).firstOrNull;
      setState(() {
        _agent = agent;
        _policies = policies;
        _loadError = null;
        _rows = mcpRows(
          saved: agent.mcpServers ?? const [],
          providers: providers,
          daemonServers: report?.mcpServers ?? const {},
          takes: (t) => profile?.takesMcp(t) ?? true,
        );
      });
    } on ParallelWaitError catch (e) {
      _failed((e.errors as (AsyncError?, AsyncError?, AsyncError?)).$1?.error ?? e);
    } catch (e) {
      _failed(e);
    }
  }

  void _failed(Object e) {
    if (mounted) setState(() => _loadError = e);
  }

  /// Turns one server on or off. The list is saved whole, so it starts from the agent as it is now, and only this one
  /// name changes: servers this member can't see stay as they are.
  Future<void> _set(String name, bool on) async {
    final l = AppLocalizations.of(context);
    Haptics.selection();
    setState(() {
      _saving = (name, on);
      _error = null;
    });
    try {
      final saved = await _saveOne(name, on);
      _saves++;
      if (mounted) setState(() => _agent = saved);
    } catch (e) {
      if (mounted) setState(() => _error = isAgentConflict(e) ? l.mcpErrChanged : agentEditError(l, e));
    } finally {
      if (mounted) setState(() => _saving = null);
    }
  }

  Future<Agent> _saveOne(String name, bool on, {bool again = true}) async {
    final now = await widget.editor.read();
    final names = now.mcpServers ?? const <String>[];
    if (names.contains(name) == on) return now;
    try {
      return await widget.editor.save(now, {
        'mcpServers': on ? [...names, name] : [for (final n in names) if (n != name) n],
      });
    } on ApiException catch (e) {
      if (!again || e.code != ApiClient.agentChanged) rethrow;
      return _saveOne(name, on, again: false);
    }
  }

  bool _isOn(String name) =>
      _saving?.$1 == name ? _saving!.$2 : (_agent.mcpServers ?? const []).contains(name);

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final rows = _rows;
    final console = hasAgentConsole(AppScope.of(context));
    return Scaffold(
      appBar: AppBar(title: Text(l.mcpTitle)),
      body: rows == null
          ? _loadError == null
              ? const Center(child: Spinner())
              : StateView(
                  icon: AppIcons.errorOutline,
                  title: l.mcpErrLoad,
                  body: errorText(l, _loadError!),
                  actionLabel: l.tryAgain,
                  onAction: () {
                    setState(() => _loadError = null);
                    _load();
                  })
          : RefreshIndicator.adaptive(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: readablePadding(context, const EdgeInsets.fromLTRB(16, 16, 16, 24)),
                children: [
                  if (_error != null) ...[EditError(_error!), const SizedBox(height: 12)],
                  if (rows.isEmpty)
                    AppCard(child: Text(l.mcpNone, style: TextStyle(color: p.secondary, height: 1.4)))
                  else
                    GroupCard(children: [for (final r in rows) _row(l, r)]),
                  const SizedBox(height: 12),
                  Text(l.mcpFooter, style: TextStyle(fontSize: 13, color: p.secondary, height: 1.4)),
                  if (console) ...[
                    const SizedBox(height: 16),
                    ConsoleToolsButton(agentId: _agent.id, text: l.mcpConsoleNote),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _row(AppLocalizations l, McpRow r) {
    final p = context.pal;
    final on = _isOn(r.name);
    final provider = r.provider;
    final policy = provider == null ? null : _policies?[provider.id];
    final (String kind, bool warn) = switch ((r.gap, provider?.sign)) {
      (McpGap.hidden, _) => (l.mcpHidden, true),
      (McpGap.transport, _) => (l.mcpTransport, true),
      (_, McpSignIn.expired) => (l.mcpSignInExpired, true),
      (_, McpSignIn.pending) => (l.mcpSignInPending, true),
      _ => (provider == null ? l.mcpOnDaemon : provider.connector ? l.mcpConnector : l.mcpCustom, false),
    };
    final text = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(r.name, style: mono(context, size: 14, color: r.gap == null ? p.ink : p.secondary, weight: FontWeight.w500)),
      const SizedBox(height: 2),
      Row(children: [
        if (warn) ...[Icon(AppIcons.errorOutline, size: 14, color: p.paused), const SizedBox(width: 4)],
        Expanded(child: Text(kind, style: TextStyle(fontSize: 13, color: p.secondary))),
      ]),
      if (provider != null && _policies != null) ...[
        const SizedBox(height: 2),
        Row(children: [
          Flexible(
            child: Text(policy == null ? l.mcpFullAccess : policySummary(l, policy),
                style: TextStyle(fontSize: 13, color: p.brandText)),
          ),
          Icon(AppIcons.chevronRight, size: 16, color: p.brandText),
        ]),
      ],
    ]);
    return Row(children: [
      Expanded(
        child: InkWell(
          onTap: provider == null || _policies == null
              ? null
              : () => push(context, AgentMcpToolsScreen(editor: widget.editor, provider: provider, policy: policy)),
          child: Padding(padding: const EdgeInsets.fromLTRB(14, 12, 8, 12), child: text),
        ),
      ),
      Semantics(
        label: r.name,
        child: Switch.adaptive(
          value: on,
          // What no longer fits can be turned off, not on again.
          onChanged: _saving != null || (r.gap != null && !on) ? null : (v) => _set(r.name, v),
        ),
      ),
      const SizedBox(width: 10),
    ]);
  }
}

/// "3 allowed · 1 need approval · the rest blocked", as the console sums a restriction up.
String policySummary(AppLocalizations l, McpToolPolicy p) => [
      l.mcpSumAllowed(p.allow.length),
      if (p.approval.isNotEmpty) l.mcpSumApproval(p.approval.length),
      if (p.ask.isNotEmpty) l.mcpSumAsk(p.ask.length),
      l.mcpSumRest,
    ].join(' · ');

/// What is changed on the Tools tab of the agent's console page, and the way there.
class ConsoleToolsButton extends StatelessWidget {
  const ConsoleToolsButton({super.key, required this.agentId, required this.text});
  final String agentId;
  final String text;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(text, style: TextStyle(fontSize: 13, color: context.pal.secondary, height: 1.4)),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: () => openAgentConsole(context, agentId, tab: 'tools'),
        icon: Icon(AppIcons.openInNew, size: 18),
        label: Text(l.openInConsole),
      ),
    ]);
  }
}

/// One server's tools and what the agent may do with each; changed in the console.
class AgentMcpToolsScreen extends StatefulWidget {
  const AgentMcpToolsScreen({super.key, required this.editor, required this.provider, this.policy});
  final AgentEditor editor;
  final McpProvider provider;

  /// Null: every tool is allowed.
  final McpToolPolicy? policy;

  @override
  State<AgentMcpToolsScreen> createState() => _AgentMcpToolsScreenState();
}

class _AgentMcpToolsScreenState extends State<AgentMcpToolsScreen> with WidgetsBindingObserver {
  McpToolCatalog? _catalog;
  late McpToolPolicy? _policy = widget.policy;
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from the console: the restriction may have been changed there.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load(policyToo: true);
  }

  Future<void> _load({bool policyToo = false}) async {
    final e = widget.editor;
    try {
      final catalog = await e.client.mcpTools(e.orgId, widget.provider.id);
      final policies = policyToo ? await e.client.mcpToolPolicies(e.orgId, e.agentId) : null;
      if (!mounted) return;
      setState(() {
        _catalog = catalog;
        if (policies != null) _policy = policies[widget.provider.id];
        _error = null;
        _loading = false;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = _catalog == null ? err : null;
        _loading = false;
      });
    }
  }

  static (String, IconData) _access(AppLocalizations l, McpToolAccess a) => switch (a) {
        McpToolAccess.allow => (l.mcpAllow, AppIcons.check),
        McpToolAccess.approval => (l.mcpApproval, AppIcons.shieldOutlined),
        McpToolAccess.ask => (l.mcpAsk, AppIcons.shieldOutlined),
        McpToolAccess.block => (l.mcpBlocked, AppIcons.block),
      };

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final policy = _policy;
    final listed = _catalog?.tools ?? const <McpTool>[];
    // Named by the restriction but not listed by the server: still what the agent is held to.
    final known = {for (final t in listed) t.name};
    final unlisted = policy == null
        ? const <McpTool>[]
        : [
            for (final n in {...policy.allow, ...policy.approval, ...policy.ask})
              if (!known.contains(n)) McpTool(name: n)
          ];
    Text note(String t) => Text(t, style: TextStyle(fontSize: 13, color: p.secondary, height: 1.4));
    Widget group(String title, List<McpTool> tools) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SectionHeader(title, trailing: '${tools.length}'),
          GroupCard(children: [
            for (final t in tools)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: () {
                  final (word, icon) = _access(l, policy?.of(t.name) ?? McpToolAccess.allow);
                  return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(t.name, style: mono(context, size: 13, color: p.ink, weight: FontWeight.w500)),
                        if ((t.description ?? '').isNotEmpty)
                          Text(t.description!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13, color: p.secondary, height: 1.35)),
                      ]),
                    ),
                    const SizedBox(width: 12),
                    Icon(icon, size: 14, color: p.secondary),
                    const SizedBox(width: 4),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 110),
                      child: Text(word, style: TextStyle(fontSize: 13, color: p.secondary)),
                    ),
                  ]);
                }(),
              ),
          ]),
        ]);
    List<McpTool> of(McpToolGroup g) => [for (final t in listed) if (t.group == g) t];

    return Scaffold(
      appBar: AppBar(title: Text(widget.provider.name)),
      body: _loading
          ? const Center(child: Spinner())
          : ListView(
              padding: readablePadding(context, const EdgeInsets.fromLTRB(16, 16, 16, 24)),
              children: [
                AppCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(policy == null ? l.mcpFullAccess : l.mcpRestricted,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    note(policy == null ? l.mcpFullAccessBody : '${policySummary(l, policy)}. ${l.mcpRestrictedBody}'),
                  ]),
                ),
                if (hasAgentConsole(AppScope.of(context))) ...[
                  const SizedBox(height: 16),
                  ConsoleToolsButton(agentId: widget.editor.agentId, text: l.mcpRestrictNote),
                ],
                if (_error != null || _catalog == null || !_catalog!.listed || _catalog!.failed) ...[
                  const SizedBox(height: 16),
                  note(_error != null
                      ? errorText(l, _error!)
                      : _catalog?.listed ?? false
                          ? l.mcpToolsOld
                          : l.mcpToolsNone),
                ],
                for (final (g, title) in [
                  (McpToolGroup.readOnly, l.mcpGroupRead),
                  (McpToolGroup.write, l.mcpGroupWrite),
                  (McpToolGroup.other, l.mcpGroupOther),
                ])
                  if (of(g).isNotEmpty) group(title, of(g)),
                if (unlisted.isNotEmpty) group(l.mcpGroupUnlisted, unlisted),
              ],
            ),
    );
  }
}
