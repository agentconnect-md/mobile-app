import 'package:flutter/material.dart';

import '../../core/api/models.dart';
import '../../core/api/runtime_efforts.dart';
import '../../core/api/runtime_models.dart';
import '../../core/auth/app_state.dart';
import '../../core/webchat/chat_controller.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../../ui/icons.dart';
import '../../ui/adaptive.dart';

/// Display name and description for a runtime permission preset id.
(String, String?) permissionLabel(AppLocalizations l, String id) => switch (id) {
      'default' || 'manual' => (l.permManual, l.permManualBody),
      'acceptEdits' || 'accept_edits' => (l.permAcceptEdits, l.permAcceptEditsBody),
      'plan' => (l.permPlan, l.permPlanBody),
      'auto' => (l.permAuto, l.permAutoBody),
      'bypassPermissions' || 'bypass' => (l.permBypass, l.permBypassBody),
      _ => (id, null),
    };

/// An effort level as the web console names it; Codex has names of its own.
String effortLabel(AppLocalizations l, String? runtime, String id) => switch (id) {
      'low' when isCodex(runtime) => l.effortLight,
      'xhigh' => isCodex(runtime) ? l.effortExtraHigh : l.effortExtra,
      'low' => l.effortLow,
      'medium' => l.effortMedium,
      'high' => l.effortHigh,
      _ => id.isEmpty ? id : id[0].toUpperCase() + id.substring(1),
    };

/// What the composer shows before the session reports a snapshot.
class RunDefaults {
  const RunDefaults({this.model, this.effort, this.permissionMode, this.agent});
  final String? model;
  final String? effort;
  final String? permissionMode;
  final Agent? agent;

  /// The model the conversation runs on: what it reported last, else what it was opened with.
  String? modelOf(ChatController? chat) => chat?.run?.model ?? model;

  /// The effort it runs with: what it reported last, else what it was opened with, else its agent's. Null: the model's.
  String? effortOf(ChatController? chat) {
    final e = chat?.run?.effort ?? effort ?? agent?.effort;
    return e == null || e.isEmpty ? null : e;
  }
}

/// "claude-sonnet… · high" and "Auto" chips under the message box.
class RunChips extends StatelessWidget {
  const RunChips(
      {super.key, required this.chat, required this.defaults, this.models = const [], required this.onOpen});
  final ChatController? chat;
  final RunDefaults defaults;

  /// The models offered, which name the one that runs.
  final List<RuntimeModel> models;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final run = chat?.run;
    final model = defaults.modelOf(chat);
    final effort = defaults.effortOf(chat);
    final perm = run?.permissionMode ?? defaults.permissionMode;
    Widget chip(Widget child) => InkWell(
          onTap: onOpen,
          borderRadius: BorderRadius.circular(999),
          child: Container(
            constraints: const BoxConstraints(minHeight: 32),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(color: p.sunken, borderRadius: BorderRadius.circular(999)),
            child: child,
          ),
        );
    return Semantics(
      button: true,
      label: l.runSettingsTooltip,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (model != null)
          Flexible(
            child: chip(Row(mainAxisSize: MainAxisSize.min, children: [
              AgentAvatar(
                  iconUrl: defaults.agent?.iconUrl,
                  runtime: defaults.agent?.runtime,
                  name: defaults.agent?.label ?? '',
                  size: 14,
                  showDot: false),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                    [
                      modelName(model, models),
                      if (effort != null) effortLabel(l, defaults.agent?.runtime, effort).toLowerCase(),
                    ].join(' · '),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: mono(context, size: 12, color: p.ink)),
              ),
            ])),
          ),
        if (perm != null) ...[
          const SizedBox(width: 6),
          chip(Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(AppIcons.shieldOutlined, size: 14, color: p.secondary),
            const SizedBox(width: 4),
            Text(permissionLabel(l, perm).$1, style: mono(context, size: 12, color: p.ink)),
          ])),
        ],
      ]),
    );
  }
}

/// The models to choose from (what the session reports, else what its runtime offers), and which one of them
/// [current] is. A model that is not offered comes first, so what runs is always in the list. Null: none known.
(List<String>?, String?) modelChoices(List<String>? reported, List<RuntimeModel> offered, String? current) {
  final ids = reported ?? (offered.isEmpty ? null : [for (final m in offered) m.id]);
  if (ids == null || current == null || current.isEmpty) return (ids, current);
  final known = runtimeModelFor(current, [
    for (final id in ids) offered.where((m) => m.id == id).firstOrNull ?? RuntimeModel(id),
  ]);
  if (known != null) return (ids, known.id);
  return (ids.isEmpty ? ids : [current, ...ids], current);
}

/// What a conversation may be set to and is set to: what its session reports, else what its runtime offers on the
/// agent's daemon (a list the session reports counts even when empty). Null lists: not known.
class RunOptions {
  RunOptions._(this.models, this.model, this.efforts, this.effort, this.permissions, this.permission, this.fastMode,
      this.fast);

  factory RunOptions.of(ChatController? chat, RunDefaults defaults, RuntimeOffer offer) {
    final run = chat?.run;
    final current = defaults.modelOf(chat);
    final (models, model) = modelChoices(run?.models, offer.models, current);
    final known = offer.model(current);
    final offered = run?.efforts ?? _effortsOf(defaults, known);
    final effort = effortShown(defaults.effortOf(chat), offered, known?.defaultEffort);
    return RunOptions._(
      models,
      model,
      // As in the console, a chat offers levels only when there is one to mark.
      effort == null || offered.isEmpty ? null : [if (!offered.contains(effort)) effort, ...offered],
      effort,
      run?.permissionModes ?? (offer.permissionModes.isEmpty ? null : offer.permissionModes),
      run?.permissionMode ?? defaults.permissionMode ?? offer.defaultPermissionMode,
      run?.fastModeAvailable ?? known?.fastMode ?? false,
      run?.fastMode == true,
    );
  }

  /// The levels [model] offers. Without a runtime of its own (By decision) only what is reported counts.
  static List<String> _effortsOf(RunDefaults defaults, RuntimeModel? model) =>
      model?.efforts ??
      ((defaults.agent?.modelByDecision ?? true) ? const [] : fixedEfforts(defaults.agent?.runtime));

  /// Changes the model, and the effort with it where the new one lacks the level. The one that runs changes nothing.
  static void setModel(ChatController chat, RunDefaults defaults, RuntimeOffer offer, String id) {
    if (id == RunOptions.of(chat, defaults, offer).model) return;
    final was = defaults.effortOf(chat);
    final to = offer.model(id);
    final effort = effortAfter(was, _effortsOf(defaults, to), to?.defaultEffort);
    chat.setModel(id);
    if (effort != was) chat.setEffort(effort ?? '');
  }

  final List<String>? models;
  final String? model;
  final List<String>? efforts;
  final String? effort;
  final List<String>? permissions;
  final String? permission;

  /// Fast mode can be switched here, and is on.
  final bool fastMode;
  final bool fast;
}

/// Model / Effort / Permission for the session's next turn, from what the
/// session reports or its runtime offers. Changes go over the live chat.
Future<void> showRunSettings(BuildContext context,
    {required ChatController chat, required RunDefaults defaults, RuntimeOffer offer = RuntimeOffer.none}) {
  final app = AppScope.read(context);
  return showAppSheet<void>(
    context: context,
    ownClose: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => AppScope(
      state: app,
      child: _RunSheet(chat: chat, defaults: defaults, offer: offer),
    ),
  );
}

class _RunSheet extends StatelessWidget {
  const _RunSheet({required this.chat, required this.defaults, required this.offer});
  final ChatController chat;
  final RunDefaults defaults;
  final RuntimeOffer offer;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final offered = offer.models;
    return ListenableBuilder(
      listenable: chat,
      builder: (context, _) {
        final RunOptions(:models, :model, :efforts, :effort, permissions: perms, permission: perm) =
            RunOptions.of(chat, defaults, offer);
        Widget radioRow(String title, String? sub, bool selected, VoidCallback onTap, {bool monoTitle = false, Color? color}) =>
            InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(children: [
                  Icon(selected ? AppIcons.radioButtonChecked : AppIcons.radioButtonOff,
                      size: 22, color: selected ? p.accent : p.borderStrong),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title,
                          style: monoTitle
                              ? mono(context, size: 14, color: color ?? p.ink, weight: FontWeight.w500)
                              : TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: color ?? p.ink)),
                      if (sub != null) Text(sub, style: TextStyle(fontSize: 13, color: p.secondary)),
                    ]),
                  ),
                ]),
              ),
            );
        return SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.8,
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
            Row(children: [
              Expanded(child: Text(l.runSettings, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600))),
              IconButton(onPressed: () => Navigator.pop(context), icon: Icon(AppIcons.close)),
            ]),
            if (models == null && efforts == null && perms == null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(l.runSettingsWaiting, style: TextStyle(color: p.secondary, fontSize: 14)),
              ),
            if (models != null && models.isNotEmpty) ...[
              SectionHeader(l.fieldModel, trailing: defaults.agent?.runtime),
              GroupCard(children: [
                for (final m in models) if (modelName(m, offered) case final name)
                    radioRow(name, null, m == model, () => RunOptions.setModel(chat, defaults, offer, m), monoTitle: name == m),
              ]),
            ],
            if (efforts != null && efforts.isNotEmpty) ...[
              SectionHeader(l.effort),
              Segmented<String>(
                items: [for (final e in efforts) (e, effortLabel(l, defaults.agent?.runtime, e))],
                value: effort!,
                onChanged: chat.setEffort,
              ),
            ],
            if (perms != null && perms.isNotEmpty) ...[
              SectionHeader(l.permission),
              GroupCard(children: [
                for (final m in perms)
                  () {
                    final (t, sub) = permissionLabel(l, m);
                    final risky = m == 'bypassPermissions' || m == 'bypass';
                    return radioRow(t, sub, m == perm, () => chat.setPermissionMode(m), color: risky ? p.paused : null);
                  }(),
              ]),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 14, 2, 0),
              child: Text(l.runSettingsFooter, style: TextStyle(fontSize: 13, color: p.secondary, height: 1.4)),
            ),
          ]),
        );
      },
    );
  }
}
