import 'package:flutter/material.dart';

import '../../core/api/models.dart';
import '../../core/api/runtime_catalog.dart';
import '../../core/coordinator.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../chat/run_settings.dart';
import 'agent_basics_sheet.dart';
import 'agent_editor.dart';
import 'choice_sheet.dart';
import 'edit_sheet.dart';

/// What the console calls a runtime; an id it has no name for shows as itself.
String? runtimeName(String? id) => switch (id) {
      'claude-acp' || 'claude' => 'Claude Code',
      'codex-acp' || 'codex' => 'Codex',
      _ => id,
    };

/// A permission mode's name where the runtime's own names are not at hand.
String permissionModeName(AppLocalizations l, String? runtime, String? mode) => switch (mode) {
      null => l.agentModeRuntimeDefault,
      'read-only' => l.agentModeReadOnly,
      'workspace-write' => l.agentModeWorkspace,
      'agent' => l.agentModeAutoReview,
      'agent-full-access' => l.agentModeFullAccess,
      _ => permissionLabel(l, mode).$1,
    };

/// What was chosen and not saved yet.
class RunDraft {
  RunChoice? choice;

  /// The agent it was chosen over; see [BasicsDraft.base].
  Agent? base;

  /// Someone else changed these settings under the choice.
  bool changed = false;

  void clear() {
    choice = null;
    base = null;
    changed = false;
  }
}

/// Edits an agent's runtime, model, effort, Fast mode and permission mode, saved together. True when saved.
Future<bool?> showAgentRunSheet(BuildContext context, AgentEditor editor, Agent agent, RunDraft draft) =>
    showAppSheet<bool>(
      context: context,
      ownClose: true,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => AgentRunSheet(editor: editor, agent: agent, draft: draft),
    );

class AgentRunSheet extends StatefulWidget {
  const AgentRunSheet({super.key, required this.editor, required this.agent, required this.draft});
  final AgentEditor editor;
  final Agent agent;
  final RunDraft draft;

  @override
  State<AgentRunSheet> createState() => _AgentRunSheetState();
}

class _AgentRunSheetState extends State<AgentRunSheet> {
  late Agent _base = widget.draft.base ?? widget.agent;
  late RunChoice _choice = widget.draft.choice ?? RunChoice.of(_base);

  /// What the agent's daemon has, each runtime as this agent's strategy starts it; null until read.
  List<RuntimeProfile>? _profiles;
  bool _failed = false;
  bool _cloud = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// The agent as it is now, then what its daemon offers.
  Future<void> _load() async {
    setState(() => _failed = false);
    await _readAgain();
    await _readProfiles();
  }

  Future<void> _readProfiles() async {
    final machines = widget.editor.data?.machines;
    final source = machines == null ? null : capabilitySource(_base, machines);
    final id = source?.id ?? _base.daemonId;
    _cloud = source?.cloud ?? false;
    try {
      final all = id == null ? const <RuntimeProfile>[] : await widget.editor.client.runtimeProfiles(widget.editor.orgId, id);
      if (!mounted) return;
      setState(() {
        _profiles = [for (final p in all) _cloud ? p : p.under(_base.execution)];
        _failed = false;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
    if (mounted) _settle();
  }

  /// Drops what the agent, as read again, can no longer be given.
  void _settle() {
    final fits = _choice.settled(_base, _failed ? null : _profiles, locked: _modelLocked);
    if (fits == _choice) return;
    _choose(fits);
    if (widget.draft.choice == null) {
      _startedOver = true;
      setState(() => _error = AppLocalizations.of(context).agentErrRuntimeChanged);
    }
  }

  Future<bool> _readAgain() async {
    try {
      final now = await widget.editor.read();
      if (mounted) _adopt(now);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// The runtime was changed under choices that belong to the old one.
  bool _startedOver = false;

  void _adopt(Agent now) {
    final was = RunChoice.of(_base), is_ = RunChoice.of(now), mine = _choice;
    _startedOver = false;
    RunChoice next;
    if (mine == was) {
      next = is_;
    } else if (is_.runtime != was.runtime && mine.runtime != is_.runtime) {
      next = is_;
      _startedOver = true;
    } else {
      // What I left alone follows theirs; what I chose stays.
      T keep<T>(T Function(RunChoice) f) => f(mine) == f(was) ? f(is_) : f(mine);
      next = mine.runtime != was.runtime
          ? mine
          : RunChoice(
              runtime: is_.runtime,
              model: keep((c) => c.model),
              effort: keep((c) => c.effort),
              fastMode: keep((c) => c.fastMode),
              permissionMode: keep((c) => c.permissionMode));
    }
    _base = now;
    _choose(next);
    if (_startedOver) {
      _error = AppLocalizations.of(context).agentErrRuntimeChanged;
    } else if (widget.draft.choice != null && is_ != was) {
      widget.draft.changed = true;
    }
  }

  void _choose(RunChoice c) {
    if (c == RunChoice.of(_base)) {
      widget.draft.clear();
    } else {
      widget.draft
        ..choice = c
        ..base = _base;
    }
    setState(() => _choice = c);
  }

  RuntimeProfile? get _profile => _profiles?.where((p) => p.runtime == _choice.runtime).firstOrNull;

  /// The runtime and model are decided elsewhere; only the permission mode can be chosen here.
  bool get _modelLocked => _base.modelByDecision || (_base.savedCredentials && !_cloud);

  Future<void> _save() async {
    final l = AppLocalizations.of(context);
    final changes = _choice.changesTo(_base);
    final mode = _choice.permissionMode;
    if (neverAsks(mode) && (changes.containsKey('permissionMode') || changes.containsKey('runtime'))) {
      final ok = await confirmDialog(
        context,
        title: l.agentNeverAskTitle(_base.label),
        body: l.agentNeverAskBody(_modeName(l, mode!)),
        cancel: l.cancel,
        confirm: l.agentNeverAskConfirm,
        destructive: true,
      );
      if (ok != true || !mounted) return;
    }
    setState(() {
      _busy = true;
      _error = null;
      widget.draft.changed = false;
    });
    try {
      await widget.editor.save(_base, changes);
      widget.draft.clear();
      if (mounted) closeEditSheet(context);
    } catch (e) {
      var text = agentEditError(l, e);
      if (isAgentConflict(e) && await _readAgain() && mounted) {
        await _readProfiles();
        if (_startedOver) text = l.agentErrRuntimeChanged;
      }
      if (mounted) setState(() => _error = text);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _modeName(AppLocalizations l, String mode) =>
      _profile?.permissionModes.where((m) => m.value == mode).firstOrNull?.name ??
      permissionModeName(l, _choice.runtime, mode);

  Future<void> _pickRuntime(List<RuntimeProfile> all) async {
    final l = AppLocalizations.of(context);
    final picked = await showChoiceSheet<String>(context, title: l.fieldRuntime, current: _choice.runtime, choices: [
      for (final p in all)
        Choice(p.runtime, runtimeName(p.runtime)!,
            enabled: !p.missing || p.runtime == _choice.runtime,
            note: p.missing
                ? l.agentRuntimeMissing
                : p.loginRequired
                    ? l.agentRuntimeLogin
                    : null),
    ]);
    if (picked == null || !mounted) return;
    // Back to what is saved: its own model and mode, not the runtime's first ones.
    if (picked == _base.runtime && picked != _choice.runtime) return _choose(RunChoice.of(_base));
    _choose(_choice.withRuntime(all.firstWhere((p) => p.runtime == picked)));
  }

  Future<void> _pickModel(RuntimeProfile p) async {
    final l = AppLocalizations.of(context);
    final picked = await showChoiceSheet<String>(context,
        title: l.fieldModel,
        monoTitle: true,
        current: _choice.model ?? p.preferredModel,
        choices: [
          for (final m in p.models)
            Choice(m, m, detail: p.capability(m)?.description ?? p.capability(m)?.name),
        ]);
    if (picked != null && mounted) _choose(_choice.withModel(p, picked));
  }

  Future<void> _pickEffort(List<RuntimeOption> efforts, String? shown) async {
    final l = AppLocalizations.of(context);
    final names = _effortNames(l, efforts);
    final picked = await showChoiceSheet<String>(context, title: l.effort, current: shown, choices: [
      for (final (i, e) in efforts.indexed) Choice(e.value, names[i], detail: e.description),
    ]);
    if (picked != null && mounted) _choose(_choice.withEffort(picked));
  }

  /// The runtime's names, without a prefix it repeats on every one ("Thinking: low").
  static List<String> _effortNames(AppLocalizations l, List<RuntimeOption> efforts) {
    final names = [for (final e in efforts) e.name ?? effortLabel(l, e.value)];
    final cut = names.first.indexOf(': ') + 2;
    if (names.length < 2 || cut < 2) return names;
    final prefix = names.first.substring(0, cut);
    if (names.any((n) => !n.startsWith(prefix) || n.length == cut)) return names;
    return [for (final n in names) effortLabel(l, n.substring(cut))];
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final all = _profiles == null ? null : selectableRuntimes(_profiles!, _base.runtime);
    final profile = _profile;
    final loading = _profiles == null && !_failed;
    final locked = _modelLocked || _busy;
    final model = _choice.model ?? profile?.preferredModel;
    final capability = profile?.capability(model);
    final efforts = capability?.efforts ?? const <RuntimeOption>[];
    final effort = _choice.effort ??
        (efforts.any((e) => e.value == 'default') ? 'default' : capability?.defaultEffort);
    final at = efforts.indexWhere((e) => e.value == effort);
    final modes = profile?.permissionModes ?? const <RuntimeOption>[];
    final mode = _choice.permissionMode ?? profile?.defaultPermissionMode;
    final changed = _choice.changesTo(_base).isNotEmpty;
    Text note(String t) => Text(t, style: TextStyle(fontSize: 13, color: p.secondary, height: 1.4));

    return EditSheet(
      title: l.agentRunTitle,
      busy: _busy,
      error: _error ?? (widget.draft.changed ? l.agentErrChanged : null),
      onSave: changed && !loading ? _save : null,
      children: [
        if (_modelLocked) ...[
          note(_base.modelByDecision ? l.agentByDecisionNote : l.agentCredentialsNote),
          const SizedBox(height: 12),
        ] else if (_failed || (all != null && all.isEmpty)) ...[
          note(_failed ? l.agentChoicesFailed : l.agentChoicesNone),
          if (_failed) Align(alignment: AlignmentDirectional.centerStart, child: TextButton(onPressed: _load, child: Text(l.tryAgain))),
          const SizedBox(height: 12),
        ],
        GroupCard(children: [
          SettingRow(
            l.fieldRuntime,
            _base.modelByDecision ? l.agentByDecision : runtimeName(_choice.runtime) ?? '—',
            note: profile == null || _base.modelByDecision
                ? null
                : profile.missing
                    ? l.agentRuntimeMissing
                    : profile.loginRequired
                        ? l.agentRuntimeLogin
                        : null,
            onTap: locked || all == null || all.every((x) => x.runtime == _choice.runtime) ? null : () => _pickRuntime(all),
          ),
          SettingRow(
            l.fieldModel,
            _base.modelByDecision ? l.agentByDecision : model ?? '—',
            onTap: locked || (profile?.models.isEmpty ?? true) ? null : () => _pickModel(profile!),
          ),
          if (!_base.modelByDecision && (efforts.isNotEmpty || _choice.effort != null))
            SettingRow(
              l.effort,
              at >= 0
                  ? _effortNames(l, efforts)[at]
                  : effort == null
                      ? l.agentModeRuntimeDefault
                      : effortLabel(l, effort),
              onTap: locked || efforts.isEmpty ? null : () => _pickEffort(efforts, effort),
            ),
          if (!_modelLocked && (capability?.fastMode ?? false))
            SwitchListTile.adaptive(
              contentPadding: const EdgeInsets.symmetric(horizontal: 14),
              title: Text(l.agentFastMode, style: const TextStyle(fontSize: 15)),
              subtitle: Text(l.agentFastModeBody, style: TextStyle(fontSize: 13, color: p.secondary)),
              value: _choice.fastMode,
              onChanged: _busy ? null : (v) => _choose(_choice.withFast(v)),
            ),
        ]),
        SectionHeader(l.agentPermissionMode),
        if (loading)
          const Padding(padding: EdgeInsets.all(16), child: Center(child: Spinner()))
        else if (modes.isEmpty)
          GroupCard(children: [
            SettingRow(l.agentPermissionMode, permissionModeName(l, _choice.runtime, _choice.permissionMode)),
          ])
        else
          GroupCard(children: [
            for (final m in modes)
              ChoiceRow(
                choice: Choice(m.value, _modeName(l, m.value),
                    detail: m.description ?? permissionLabel(l, m.value).$2, warn: neverAsks(m.value)),
                selected: m.value == mode,
                onTap: _busy ? null : () => _choose(_choice.withPermission(m.value)),
              ),
          ]),
        if (!loading && modes.isEmpty && !_failed && profile != null) ...[
          const SizedBox(height: 8),
          note(l.agentModeUnknown),
        ],
        const SizedBox(height: 12),
        note(agentAppliesText(l, _base)),
      ],
    );
  }
}
