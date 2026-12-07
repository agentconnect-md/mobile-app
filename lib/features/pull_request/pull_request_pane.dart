import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/pull_request.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/icons.dart';
import '../../ui/platform.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'instructions.dart';
import 'merge_bar.dart';
import 'pull_request_probe.dart';

/// A session's pull request, read only (mobile-pr-panel.md §3.2–§3.4). [dense] is the phone's layout:
/// checks folded to a summary with failures and running ones listed, reviews folded to one row, the
/// description last and folded. The Mac passes false for the console's full lists (decision 10).
/// [active]: the view is on screen, which is when the probe polls.
class PullRequestPane extends StatefulWidget {
  const PullRequestPane({super.key, required this.probe, this.dense = true, this.active = true, this.actions});
  final PullRequestProbe probe;

  /// The writes; null shows the pull request without its merge bar.
  final PullRequestActions? actions;
  final bool dense;
  final bool active;
  @override
  State<PullRequestPane> createState() => _PullRequestPaneState();
}

class _PullRequestPaneState extends State<PullRequestPane> {
  bool _allChecks = false, _reviewsOpen = false, _bodyOpen = false;

  /// A turn this view posted is under way (Auto-fix or Create pull request); Create's button then reads "Ask again".
  bool _posted = false, _askedCreate = false;

  /// Posts [text] as a turn of its own (§4.3); the view re-reads when that turn ends (the screen's turn end).
  void _post(String text, {bool create = false}) {
    final turns = widget.actions?.turns;
    if (turns == null || !turns.post(text)) return;
    Haptics.light();
    setState(() {
      _posted = true;
      if (create) _askedCreate = true;
    });
  }

  // The probe tells its listeners (the session screen too) at once, so it hears about visibility after the frame.
  void _tell(PullRequestProbe probe, bool visible) =>
      WidgetsBinding.instance.addPostFrameCallback((_) => probe.setVisible(visible));

  @override
  void initState() {
    super.initState();
    _tell(widget.probe, widget.active);
  }

  @override
  void didUpdateWidget(PullRequestPane old) {
    super.didUpdateWidget(old);
    if (old.probe != widget.probe) _tell(old.probe, false);
    if (old.probe != widget.probe || old.active != widget.active) _tell(widget.probe, widget.active);
  }

  @override
  void dispose() {
    _tell(widget.probe, false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([widget.probe, ?widget.actions?.turns]),
        builder: (context, _) {
          final l = AppLocalizations.of(context);
          final pr = widget.probe.view;
          final turns = widget.actions?.turns;
          if (_posted && (turns?.ready ?? true)) _posted = false;
          if (pr == null && widget.probe.answer == PrAnswer.none && widget.probe.branch != null) {
            return _create(context, l, widget.probe.branch!);
          }
          if (pr == null) {
            if (widget.probe.answer == PrAnswer.failed) {
              return StateView(
                icon: AppIcons.cloudOff,
                title: l.prUnavailable,
                actionLabel: l.prRetry,
                onAction: () => widget.probe.read(refresh: true),
              );
            }
            return const Center(child: Spinner());
          }
          final list = RefreshIndicator.adaptive(
            onRefresh: () => widget.probe.read(refresh: true),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: _content(context, l, pr),
            ),
          );
          final actions = widget.actions;
          // The merge bar stays at the bottom, in thumb reach, for an open pull request GitHub answered for.
          if (actions == null || pr.degraded || !pr.open) return list;
          return Column(children: [
            Expanded(child: list),
            MergeBar(probe: widget.probe, actions: actions),
          ]);
        },
      );

  List<Widget> _content(BuildContext context, AppLocalizations l, SessionPullRequest pr) {
    final p = context.pal;
    final dense = widget.dense;
    final host = hostName(pr.provider);
    return [
      if (widget.probe.answer == PrAnswer.failed) _Notice(icon: AppIcons.cloudOff, text: l.prUnavailable),
      _Identity(pr: pr, host: host, loading: widget.probe.loading, onRefresh: () => widget.probe.read(refresh: true)),
      if (!dense && pr.body.trim().isNotEmpty) ...[const SizedBox(height: 12), _description(context, l, pr)],
      if (pr.shared) _Notice(icon: AppIcons.infoOutline, text: l.prSharedCheckout),
      if (pr.linkAmbiguous)
        _Notice(
          icon: AppIcons.infoOutline,
          text: pr.linkBranch == null ? l.prAmbiguousSession : l.prAmbiguousBranch(pr.linkBranch!),
        ),
      if (pr.degraded) ...[
        _Notice(icon: AppIcons.warningAmberRounded, text: degradedText(l, pr.degradedReason), warn: true),
        if (pr.agentReview != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(l.prRecordedReview(reviewWord(l, pr.agentReview!)),
                style: TextStyle(fontSize: 13, color: p.secondary)),
          ),
      ] else ...[
        _checks(context, l, pr, host),
        _reviews(context, l, pr),
        _threads(context, l, pr),
      ],
      if (dense) ...[SectionHeader(l.prDescription), _description(context, l, pr)],
    ];
  }

  Widget _checks(BuildContext context, AppLocalizations l, SessionPullRequest pr, String host) {
    final p = context.pal;
    final failed = pr.count('failure'), running = pr.count('pending'), passed = pr.count('success');
    // The phone lists what needs a look and folds the rest behind "Show all" (§3.2).
    final urgent = pr.checks.where((c) => c.state == 'failure' || c.state == 'pending').toList();
    final list = !widget.dense || _allChecks ? pr.checks : urgent;
    final summary = Row(mainAxisSize: MainAxisSize.min, children: [
      if (failed > 0) _Count(icon: AppIcons.close, color: p.error, count: failed),
      if (running > 0) _Count(icon: AppIcons.timerOutlined, color: p.paused, count: running),
      if (passed > 0) _Count(icon: AppIcons.check, color: p.online, count: passed),
    ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader(l.prChecks, leading: null, trailing: null),
      if (pr.checks.isEmpty)
        AppCard(child: Text(l.prNoChecks, style: TextStyle(color: p.secondary)))
      else ...[
        if (widget.dense) Padding(padding: const EdgeInsets.only(bottom: 8), child: summary),
        if (list.isNotEmpty)
          GroupCard(children: [for (final c in list) _CheckRow(check: c, host: host, dense: widget.dense)]),
        if (widget.dense && list.length < pr.checks.length)
          TextButton(
            onPressed: () => setState(() => _allChecks = true),
            child: Text(l.prShowAllChecks(pr.checks.length)),
          ),
        if (pr.checksTruncated) _Footnote(l.prChecksTruncated(pr.checks.length)),
      ],
    ]);
  }

  Widget _reviews(BuildContext context, AppLocalizations l, SessionPullRequest pr) {
    final p = context.pal;
    final decision = pr.reviewDecision;
    final open = !widget.dense || _reviewsOpen;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader(l.prReviews),
      if (pr.reviews.isEmpty && decision == null)
        AppCard(child: Text(l.prNoReviews, style: TextStyle(color: p.secondary)))
      else
        GroupCard(children: [
          InkWell(
            onTap: widget.dense && pr.reviews.isNotEmpty ? () => setState(() => _reviewsOpen = !_reviewsOpen) : null,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(children: [
                  if (decision != null) _DecisionPill(decision: decision) else const SizedBox.shrink(),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(l.prReviewers(pr.reviews.length),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: p.secondary)),
                  ),
                  if (widget.dense && pr.reviews.isNotEmpty)
                    Icon(open ? AppIcons.expandMore : AppIcons.chevronRight, size: 18, color: p.tertiary),
                ]),
              ),
            ),
          ),
          if (open) for (final r in pr.reviews) _ReviewRow(review: r),
        ]),
    ]);
  }

  /// Auto-fix and Create pull request, one tap each (decision 4); enabled only while a turn of their own can go.
  Widget? _turnButton(BuildContext context, AppLocalizations l, String label, String Function() text,
      {bool create = false}) {
    final actions = widget.actions;
    final turns = actions?.turns;
    if (actions == null || turns == null) return null;
    final ready = actions.canWrite && turns.ready && !_posted;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (_posted) const Padding(padding: EdgeInsets.only(right: 8), child: SizedBox(width: 14, height: 14, child: Spinner(strokeWidth: 2))),
      OutlinedButton.icon(
        onPressed: ready ? () => _post(text(), create: create) : null,
        icon: Icon(create ? AppIcons.mergeType : AppIcons.autoAwesomeOutlined, size: 16),
        label: Text(label),
      ),
    ]);
  }

  /// Why a turn action is off, under it; nothing while it can go or while its own turn runs.
  Widget? _turnHint(BuildContext context, AppLocalizations l) {
    final actions = widget.actions;
    final turns = actions?.turns;
    if (actions == null || turns == null || _posted) return null;
    final why = !actions.canWrite ? l.prViewOnlyTurn : (!turns.ready ? l.prTurnRunning : null);
    return why == null ? null : _Footnote(why);
  }

  Widget _create(BuildContext context, AppLocalizations l, PrBranch b) {
    final p = context.pal;
    final note = b.branch == null
        ? l.prSessionNoPullRequest
        : b.tracking == null
            ? l.prBranchNoRemote(b.branch!)
            : l.prBranchNoPullRequest(b.branch!, b.tracking!);
    final button = _turnButton(context, l, _askedCreate ? l.prAskAgain : l.prCreatePullRequest,
        () => createPullRequestInstruction(b.branch, b.tracking, b.base), create: true);
    return RefreshIndicator.adaptive(
      onRefresh: () => widget.probe.read(refresh: true),
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 24), children: [
        Text(note, style: TextStyle(fontSize: 14, height: 1.45, color: p.ink)),
        if (button != null) ...[const SizedBox(height: 12), Align(alignment: Alignment.centerLeft, child: button)],
        ?_turnHint(context, l),
        if (_askedCreate) ...[const SizedBox(height: 10), _Footnote(l.prCreateRequested)],
      ]),
    );
  }

  Widget _threads(BuildContext context, AppLocalizations l, SessionPullRequest pr) {
    final p = context.pal;
    final count = pr.threadsTruncated ? '${pr.unresolvedCount}+' : '${pr.unresolvedCount}';
    final autoFix = pr.threads.isEmpty ? null : _turnButton(context, l, l.prAutoFix, () => autoFixInstruction(pr));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader(l.prThreads, trailing: pr.unresolvedCount > 0 ? count : null),
      if (autoFix != null) ...[
        Align(alignment: Alignment.centerLeft, child: autoFix),
        ?_turnHint(context, l),
        const SizedBox(height: 8),
      ],
      if (pr.threads.isEmpty)
        AppCard(child: Text(l.prNoThreads, style: TextStyle(color: p.secondary)))
      else ...[
        for (final t in pr.threads)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: _ThreadCard(thread: t)),
        if (pr.threadsTruncated) _Footnote(l.prThreadsTruncated(pr.threads.length)),
      ],
    ]);
  }

  Widget _description(BuildContext context, AppLocalizations l, SessionPullRequest pr) {
    final p = context.pal;
    final body = pr.body.trim();
    if (body.isEmpty) return AppCard(child: Text(l.prNoDescription, style: TextStyle(color: p.secondary)));
    final long = body.length > 400;
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(body,
            maxLines: long && !_bodyOpen ? 8 : null,
            overflow: long && !_bodyOpen ? TextOverflow.fade : null,
            style: TextStyle(fontSize: 14, height: 1.45, color: p.ink)),
        if (long)
          TextButton(
            onPressed: () => setState(() => _bodyOpen = !_bodyOpen),
            child: Text(_bodyOpen ? l.prShowLess : l.prShowMore),
          ),
      ]),
    );
  }
}

/// "GitHub" for the DTO's `provider`, so the copy follows the host without an app release (decision 9).
String hostName(String provider) => switch (provider) {
      'gitlab' => 'GitLab',
      'gitea' => 'Gitea',
      'azure-devops' => 'Azure DevOps',
      _ => 'GitHub',
    };

String degradedText(AppLocalizations l, String? reason) => switch (reason) {
      'rate_limited' => l.prDegradedRateLimited,
      'denied' => l.prDegradedDenied,
      _ => l.prDegradedUnreachable,
    };

String reviewWord(AppLocalizations l, String state) => switch (state) {
      'approved' => l.prReviewApproved,
      'changes_requested' => l.prReviewChangesRequested,
      'dismissed' => l.prReviewDismissed,
      'pending' => l.prReviewPending,
      _ => l.prReviewCommented,
    };

/// The pill's word: Draft over Open, else the state; "State unknown" when degraded with nothing stored.
String prStateLabel(AppLocalizations l, SessionPullRequest pr) => switch (pr.state) {
      'open' => pr.isDraft == true ? l.prStateDraft : l.prStateOpen,
      'merged' => l.prStateMerged,
      'closed' => l.prStateClosed,
      _ => l.prStateUnknown,
    };

/// A path ellipsized from the left, keeping the file name and line (§3.2).
String leftEllipsis(String s, int max) => s.length <= max ? s : '…${s.substring(s.length - max + 1)}';

class _Identity extends StatelessWidget {
  const _Identity({required this.pr, required this.host, required this.loading, required this.onRefresh});
  final SessionPullRequest pr;
  final String host;
  final bool loading;
  final VoidCallback onRefresh;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final (fg, bg) = switch (pr.state) {
      'open' when pr.isDraft == true => (p.secondary, p.sunken),
      'open' => (p.online, p.onlineSoft),
      'merged' => (p.info, p.infoSoft),
      'closed' => (p.error, p.errorSoft),
      _ => (p.secondary, p.sunken),
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Pill(prStateLabel(l, pr), fg: fg, bg: bg),
        const SizedBox(width: 8),
        Text('#${pr.pullNumber}', style: mono(context, size: 13, color: p.ink, weight: FontWeight.w600)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(pr.repoFullName,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: mono(context, size: 12, color: p.secondary)),
        ),
        SizedBox(
          width: 44,
          height: 44,
          child: loading
              ? const Center(child: SizedBox(width: 16, height: 16, child: Spinner(strokeWidth: 2)))
              : IconButton(tooltip: l.prRefresh, onPressed: onRefresh, icon: Icon(AppIcons.refresh, size: 20)),
        ),
      ]),
      const SizedBox(height: 4),
      Text(pr.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      Row(children: [
        Expanded(
          child: Text('${pr.headRef} → ${pr.baseRef}',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: mono(context, size: 12, color: p.secondary)),
        ),
        if (pr.additions != null) Text('+${pr.additions}', style: mono(context, size: 12, color: p.online)),
        if (pr.deletions != null) ...[
          const SizedBox(width: 6),
          Text('−${pr.deletions}', style: mono(context, size: 12, color: p.error)),
        ],
      ]),
      if (pr.url.isNotEmpty)
        TextButton.icon(
          style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(44, 44)),
          onPressed: () => launchUrl(Uri.parse(pr.url), mode: LaunchMode.externalApplication),
          icon: Icon(AppIcons.openInNew, size: 16),
          label: Text(l.prViewOn(host)),
        ),
    ]);
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text, this.warn = false});
  final IconData icon;
  final String text;
  final bool warn;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: warn ? p.pausedSoft : p.sunken,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 16, color: warn ? p.paused : p.secondary),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: TextStyle(fontSize: 13, height: 1.4, color: p.ink))),
        ]),
      ),
    );
  }
}

class _Footnote extends StatelessWidget {
  const _Footnote(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(text, style: TextStyle(fontSize: 12, color: context.pal.tertiary)),
      );
}

class _Count extends StatelessWidget {
  const _Count({required this.icon, required this.color, required this.count});
  final IconData icon;
  final Color color;
  final int count;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 12),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 3),
          Text('$count', style: mono(context, size: 13, color: context.pal.ink, weight: FontWeight.w600)),
        ]),
      );
}

/// The icon and color of a check's state (never color alone: each state has its own glyph).
(IconData, Color) checkGlyph(Palette p, String state) => switch (state) {
      'success' => (AppIcons.checkCircleOutline, p.online),
      'failure' => (AppIcons.errorOutline, p.error),
      'pending' => (AppIcons.timerOutlined, p.paused),
      'skipped' => (AppIcons.block, p.tertiary),
      _ => (AppIcons.radioButtonUnchecked, p.tertiary),
    };

/// The console's `formatCheckDuration`: `45s`, `3m 05s`, `1h 02m`.
String formatDuration(Duration d) {
  final seconds = (d.inMilliseconds / 1000).round();
  if (seconds < 60) return '${seconds}s';
  final minutes = seconds ~/ 60;
  if (minutes < 60) return '${minutes}m ${(seconds % 60).toString().padLeft(2, '0')}s';
  return '${minutes ~/ 60}h ${(minutes % 60).toString().padLeft(2, '0')}m';
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({required this.check, required this.host, required this.dense});
  final PrCheck check;
  final String host;
  final bool dense;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final (icon, color) = checkGlyph(p, check.state);
    final d = check.duration;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(children: [
          Semantics(label: check.state, child: Icon(icon, size: 16, color: color)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(check.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
          ),
          if (d != null) Text(formatDuration(d), style: mono(context, size: 12, color: p.secondary)),
        ]),
      ),
    );
    final detail = check.detail;
    // The Mac hovers for GitHub's word; a phone taps for it (§3.2–§3.3).
    if (isMacOS) {
      return detail == null ? row : Tooltip(message: l.prCheckDetail(detail), child: row);
    }
    if (detail == null && check.url == null) return row;
    return InkWell(
      onTap: () => showAppSheet<void>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        builder: (c) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 8),
              Expanded(child: Text(check.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600))),
            ]),
            if (detail != null) ...[const SizedBox(height: 10), Text(l.prCheckDetail(detail))],
            if (d != null) ...[const SizedBox(height: 6), Text(formatDuration(d), style: mono(c, size: 13))],
            if (check.url != null)
              TextButton.icon(
                style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(44, 44)),
                onPressed: () => launchUrl(Uri.parse(check.url!), mode: LaunchMode.externalApplication),
                icon: Icon(AppIcons.openInNew, size: 16),
                label: Text(l.prOpenCheck(host)),
              ),
          ]),
        ),
      ),
      child: row,
    );
  }
}

class _DecisionPill extends StatelessWidget {
  const _DecisionPill({required this.decision});
  final String decision;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    return switch (decision) {
      'approved' => Pill(l.prDecisionApproved, fg: p.online, bg: p.onlineSoft),
      'changes_requested' => Pill(l.prDecisionChangesRequested, fg: p.error, bg: p.errorSoft),
      _ => Pill(l.prDecisionReviewRequired, fg: p.paused, bg: p.pausedSoft),
    };
  }
}

class _ReviewRow extends StatelessWidget {
  const _ReviewRow({required this.review});
  final PrReview review;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final (icon, color) = switch (review.state) {
      'approved' => (AppIcons.checkCircleOutline, p.online),
      'changes_requested' => (AppIcons.errorOutline, p.error),
      'pending' => (AppIcons.timerOutlined, p.tertiary),
      'dismissed' => (AppIcons.block, p.tertiary),
      _ => (AppIcons.chatBubbleOutline, p.tertiary),
    };
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 10),
          Flexible(child: Text(review.author, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14))),
          if (review.isBot) ...[const SizedBox(width: 6), Pill(l.prBot)],
          const Spacer(),
          Text(reviewWord(l, review.state), style: TextStyle(fontSize: 13, color: p.secondary)),
        ]),
      ),
    );
  }
}

class _ThreadCard extends StatelessWidget {
  const _ThreadCard({required this.thread});
  final PrThread thread;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    Widget head(BuildContext c) => Row(children: [
          Expanded(
            child: Text(thread.location.isEmpty ? l.prThreadAt : leftEllipsis(thread.location, 42),
                maxLines: 1, overflow: TextOverflow.clip, style: mono(c, size: 12, color: p.secondary)),
          ),
          if (thread.isOutdated) ...[
            const SizedBox(width: 6),
            Tooltip(message: l.prOutdatedHint, child: Pill(l.prOutdated)),
          ],
        ]);
    return AppCard(
      onTap: () => showAppSheet<void>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (c) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            head(c),
            const SizedBox(height: 10),
            // Review text is user content: plain text, selectable, never rendered as markup.
            SelectableText(thread.body, style: const TextStyle(fontSize: 15, height: 1.45)),
            const SizedBox(height: 10),
            Text(thread.author, style: TextStyle(fontSize: 13, color: p.secondary)),
          ]),
        ),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        head(context),
        const SizedBox(height: 6),
        Text(thread.body, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, height: 1.4)),
        const SizedBox(height: 6),
        Text(thread.author, style: TextStyle(fontSize: 12, color: p.secondary)),
      ]),
    );
  }
}
