import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/api/pull_request.dart';
import '../../l10n/app_localizations.dart';
import '../chat/chat_view.dart';
import '../../ui/adaptive.dart';
import '../../ui/errors.dart';
import '../../ui/icons.dart';
import '../../ui/platform.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'pull_request_probe.dart';

/// The pull request's two writes, bound to one session (mobile-pr-panel.md §4).
class PullRequestActions {
  const PullRequestActions(
      {required this.merge, required this.setAutoMerge, required this.canWrite, this.turns});

  /// The session's chat, for Auto-fix and Create pull request; null where the caller can't send in this session or
  /// it has more than one agent (those actions are then not offered, as on the console).
  final ChatHandle? turns;

  /// Squash-merges, pinned to the head the person confirmed.
  final Future<bool> Function(String expectedHeadOid) merge;
  final Future<AutoMergeState> Function(bool enabled) setAutoMerge;

  /// The sign-in may write (`mcp:write`); a view-only one sees the bar disabled (decision 5).
  final bool canWrite;
}

/// Why the bar's controls are off, if they are; checked in this order.
String? mergeBarBlock(AppLocalizations l, SessionPullRequest pr, PullRequestActions actions) {
  if (pr.canMerge == false) return l.prMergeForbidden;
  // A CP older than #4630 has the write routes without the caller gate: no writes from the app (decision 12).
  if (pr.canMerge == null) return l.prMergeNeedsNewerServer;
  if (!actions.canWrite) return l.prViewOnlyMerge;
  if (!pr.canArmAutoMerge) return l.prAgentCantMerge;
  return null;
}

/// Merge and Merge-when-ready, pinned under the pull request (§3.2): open, not degraded.
class MergeBar extends StatefulWidget {
  const MergeBar({super.key, required this.probe, required this.actions});
  final PullRequestProbe probe;
  final PullRequestActions actions;
  @override
  State<MergeBar> createState() => _MergeBarState();
}

class _MergeBarState extends State<MergeBar> {
  bool _busy = false;
  String? _note;

  Future<void> _toggle(SessionPullRequest pr, bool on) async {
    final l = AppLocalizations.of(context);
    // Switching on is confirmed once; switching off is not (decision 3).
    if (on) {
      final ok = await confirmDialog(context,
          title: l.prAutoMergeConfirmTitle, body: l.prAutoMergeConfirmBody, cancel: l.cancel, confirm: l.prAutoMergeTurnOn);
      if (ok != true || !mounted) return;
    }
    setState(() {
      _busy = true;
      _note = null;
    });
    try {
      await widget.actions.setAutoMerge(on);
      if (on) Haptics.medium();
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == autoMergeAlreadyMergeable) {
        // Arming would merge on its first tick unconfirmed: the confirmed Merge instead (§4.2).
        if (pr.headOid != null && pr.isDraft != true) {
          setState(() => _busy = false);
          await openMergeSheet(context, widget.probe, widget.actions);
          return;
        }
        _note = l.prMergeableNow;
      } else if (e.code == autoMergeSandboxAsleep) {
        _note = l.prSandboxAsleep;
      } else {
        _note = e.readOnlyGrant ? l.prViewOnlyMerge : errorText(l, e);
      }
    } catch (e) {
      if (mounted) _note = errorText(l, e);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    await widget.probe.read();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final pr = widget.probe.view!;
    final block = mergeBarBlock(l, pr, widget.actions);
    final armed = pr.autoMergeArmed;
    final canMergeNow = block == null && pr.isDraft != true && pr.headOid != null && !_busy;
    final canToggle = block == null && armed != null && !_busy;
    final status = switch (armed) {
      null => l.prStatusUnknown,
      true => pr.autoMergeWaitingOn != null ? l.prStatusWaiting(pr.autoMergeWaitingOn!) : l.prStatusArmed,
      false => l.prStatusSquash,
    };
    final placement = armed != true
        ? null
        : switch (pr.autoMergePlacement) {
            'sandbox' => l.prWatchedSandbox,
            'daemon' => l.prWatchedDaemon,
            _ => null,
          };
    return Container(
      decoration: BoxDecoration(color: p.surface, border: Border(top: BorderSide(color: p.hairline))),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (pr.canMerge == false)
            Row(children: [
              Icon(AppIcons.lockOutline, size: 15, color: p.tertiary),
              const SizedBox(width: 8),
              Expanded(child: Text(l.prMergeForbidden, style: TextStyle(fontSize: 13, color: p.secondary))),
            ])
          else ...[
            Row(children: [
              FilledButton(
                onPressed: canMergeNow ? () => openMergeSheet(context, widget.probe, widget.actions) : null,
                child: Text(l.prMerge),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Semantics(
                  toggled: armed ?? false,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Switch.adaptive(
                      value: armed ?? false,
                      onChanged: canToggle ? (on) => _toggle(pr, on) : null,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(l.prMergeWhenReady,
                          maxLines: 2, style: TextStyle(fontSize: 14, color: canToggle ? p.ink : p.tertiary)),
                    ),
                    if (_busy) ...[const SizedBox(width: 6), const SizedBox(width: 14, height: 14, child: Spinner(strokeWidth: 2))],
                  ]),
                ),
              ),
            ]),
            const SizedBox(height: 4),
            Text(status, style: TextStyle(fontSize: 12, color: p.tertiary)),
            if (placement != null) Text(placement, style: TextStyle(fontSize: 12, color: p.tertiary)),
            if (armed == true && pr.autoMergeError != null)
              Text(l.prLastCheck(pr.autoMergeError!), style: TextStyle(fontSize: 12, color: p.error)),
            if (block != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(block, style: TextStyle(fontSize: 12.5, color: p.secondary)),
              )
            else if (pr.isDraft == true)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(l.prMergeDraft, style: TextStyle(fontSize: 12.5, color: p.secondary)),
              ),
            if (_note != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Semantics(
                  liveRegion: true,
                  child: Text(_note!, style: TextStyle(fontSize: 12.5, color: p.error)),
                ),
              ),
          ],
        ]),
      ),
    );
  }
}

/// The direct Merge (§4.2, decision 2): a sheet rendered from a fresh read it keeps as its own, confirmed with the
/// head it showed; a moved head re-reads and asks again. No biometrics.
Future<void> openMergeSheet(BuildContext context, PullRequestProbe probe, PullRequestActions actions) =>
    showAppSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => _MergeSheet(probe: probe, actions: actions),
    );

class _MergeSheet extends StatefulWidget {
  const _MergeSheet({required this.probe, required this.actions});
  final PullRequestProbe probe;
  final PullRequestActions actions;
  @override
  State<_MergeSheet> createState() => _MergeSheetState();
}

class _MergeSheetState extends State<_MergeSheet> {
  SessionPullRequest? _shown;
  bool _reading = true, _merging = false;
  String? _note;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reread();
    });
  }

  /// This read failed: Confirm stays off until a fresh read succeeds (never on an earlier snapshot).
  bool _readFailed = false;

  /// A fresh read the sheet keeps: later polls and turn ends do not change what it shows or sends. Only this
  /// request's own answer counts, not a view the probe kept from before.
  Future<void> _reread({String? note}) async {
    setState(() {
      _reading = true;
      _note = note;
    });
    final r = await widget.probe.read(refresh: true);
    if (!mounted) return;
    setState(() {
      _reading = false;
      _readFailed = !r.ok || r.pr == null;
      if (!_readFailed) _shown = r.pr;
    });
  }

  Future<void> _confirm() async {
    final l = AppLocalizations.of(context);
    final head = _shown?.headOid;
    if (head == null) return;
    setState(() => _merging = true);
    try {
      await widget.actions.merge(head);
      if (!mounted) return;
      Haptics.medium();
      Navigator.pop(context);
      widget.probe.read(refresh: true);
      return;
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _merging = false);
      if (e.code == prHeadMoved) return _reread(note: l.prHeadMoved);
      // Any other refusal may also mean the pull request changed: read again before offering Confirm.
      final reason = e.readOnlyGrant ? l.prViewOnlyMerge : (e.message ?? errorText(l, e));
      if (e.status == 409) return _reread(note: l.prMergeFailed(reason));
      setState(() => _note = l.prMergeFailed(reason));
    } catch (e) {
      if (mounted) {
        setState(() {
          _merging = false;
          _note = l.prMergeFailed(errorText(l, e));
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final pr = _shown;
    if (pr == null) {
      if (_readFailed) {
        return SizedBox(
          height: 220,
          child: StateView(icon: AppIcons.cloudOff, title: l.prUnavailable, actionLabel: l.prRetry, onAction: _reread),
        );
      }
      return const SizedBox(height: 200, child: Center(child: Spinner()));
    }
    final failed = pr.count('failure'), running = pr.count('pending'), passed = pr.count('success');
    final changes = pr.reviewDecision == 'changes_requested';
    final mergeable = pr.open && pr.isDraft != true && pr.headOid != null && pr.canMerge == true && !pr.degraded;
    TextStyle warn(bool on) => TextStyle(fontSize: 14, color: on ? p.error : p.ink, fontWeight: on ? FontWeight.w600 : null);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(l.prMergeTitle(pr.pullNumber), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Text(pr.title, style: const TextStyle(fontSize: 15)),
        const SizedBox(height: 6),
        Text('${pr.headRef} → ${pr.baseRef}', style: mono(context, size: 12, color: p.secondary)),
        const SizedBox(height: 12),
        GroupCard(children: [
          _line(AppIcons.mergeType, l.prSquashAndMerge, const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          if (failed > 0) _line(AppIcons.errorOutline, l.prChecksFailing(failed), warn(true)),
          if (running > 0) _line(AppIcons.timerOutlined, l.prChecksRunning(running), warn(false)),
          if (passed > 0) _line(AppIcons.checkCircleOutline, l.prChecksPassed(passed), warn(false)),
          if (pr.reviewDecision != null)
            _line(
              changes ? AppIcons.errorOutline : AppIcons.chatBubbleOutline,
              switch (pr.reviewDecision) {
                'approved' => l.prDecisionApproved,
                'changes_requested' => l.prDecisionChangesRequested,
                _ => l.prDecisionReviewRequired,
              },
              warn(changes),
            ),
        ]),
        if (pr.shared) ...[const SizedBox(height: 10), Text(l.prSharedCheckout, style: TextStyle(fontSize: 13, color: p.secondary))],
        if (pr.linkAmbiguous) ...[
          const SizedBox(height: 6),
          Text(pr.linkBranch == null ? l.prAmbiguousSession : l.prAmbiguousBranch(pr.linkBranch!),
              style: TextStyle(fontSize: 13, color: p.secondary)),
        ],
        if (_readFailed) ...[
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: Text(l.prUnavailable, style: TextStyle(fontSize: 13.5, color: p.error))),
            TextButton(onPressed: _reading ? null : () => _reread(note: _note), child: Text(l.prRetry)),
          ]),
        ],
        if (_note != null) ...[
          const SizedBox(height: 10),
          Semantics(liveRegion: true, child: Text(_note!, style: TextStyle(fontSize: 13.5, color: p.error))),
        ],
        const SizedBox(height: 16),
        Row(children: [
          Expanded(
            child: OutlinedButton(onPressed: _merging ? null : () => Navigator.pop(context), child: Text(l.cancel)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: p.error, foregroundColor: Colors.white),
              onPressed: mergeable && !_reading && !_merging && !_readFailed ? _confirm : null,
              child: _merging || _reading
                  ? const SizedBox(width: 16, height: 16, child: Spinner(strokeWidth: 2, onAccent: true))
                  : Text(l.prConfirmMerge),
            ),
          ),
        ]),
      ]),
    );
  }

  Widget _line(IconData icon, String text, TextStyle style) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(children: [
            Icon(icon, size: 16, color: style.color),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: style)),
          ]),
        ),
      );
}
