import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/api/api_client.dart';
import '../../core/api/artifact_shares.dart';
import '../../core/api/artifacts.dart';
import '../../core/auth/app_state.dart';
import '../../core/console_links.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/format.dart';
import '../../ui/icons.dart';
import '../../ui/platform.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'artifact_share_panel.dart';

/// The rights the open account has on [a]: the CP's `permissions` when it sent them, else the artifact's owner or
/// an organization owner (the role is read only then).
Future<ArtifactRights> artifactRightsOf(AppState app, Artifact a) async {
  final userId = app.current?.userId;
  if (a.permissions != null || a.viewerIsOwner) return ArtifactRights.of(a, userId: userId);
  return ArtifactRights.of(a, role: await currentOrgRole(app), userId: userId);
}

/// Share: the share panel on the sharing model (the CP sends `sharing`, `artifact_share_panel.dart`), else this
/// sheet; true once the person can no longer view the artifact (the panel's write answered 204).
Future<bool> showArtifactShareSheet(
  BuildContext context, {
  required Artifact artifact,
  required int revision,
  required bool newest,
}) async {
  if (artifact.sharing != null) {
    return showArtifactSharePanel(context, artifact: artifact, revision: revision, newest: newest);
  }
  final app = AppScope.read(context);
  await showAppSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (_) => AppScope(
      state: app,
      child: ArtifactShareSheet(artifact: artifact, revision: revision, newest: newest),
    ),
  );
  return false;
}

/// Whether Share is offered on [a]: on the sharing model to anyone who can view it (read-only without the right to
/// share, as the console does); before it, only with write access.
bool artifactShareOffered(AppState app, Artifact a) => app.canWrite || a.sharing != null;

/// The Share sheet before the sharing model (artifacts.md §6.3, §8.3; `mobile-artifacts.md` §5.1): the link it gives
/// (the artifact's `latest` link, or the shown revision's own), who can open it, copy and the system share sheet,
/// turning it off and resetting it, then the artifact's other open links and older links. Needs write access.
class ArtifactShareSheet extends StatefulWidget {
  const ArtifactShareSheet({super.key, required this.artifact, required this.revision, required this.newest});
  final Artifact artifact;

  /// The revision the viewer shows, and whether it is the newest one.
  final int revision;
  final bool newest;

  @override
  State<ArtifactShareSheet> createState() => _ArtifactShareSheetState();
}

class _ArtifactShareSheetState extends State<ArtifactShareSheet> {
  late ShareTarget _target = defaultShareTarget(widget.revision, newest: widget.newest);
  List<ArtifactShare>? _shares;
  bool _listFailed = false;
  ArtifactRights? _rights;

  /// A 403 on going `public` settles it even when the rights read beforehand said otherwise.
  bool _publicRefused = false;
  String _audience = 'org';
  bool _creating = false;
  String? _alreadyOn;
  String? _error;
  String? _busyShare;
  ({String shareId, String message})? _rowError;
  String? _copied;
  Timer? _copiedTimer;

  String get _org => AppScope.read(context).current!.orgId;
  ApiClient get _client => AppScope.read(context).client;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final app = AppScope.read(context);
    final rights = artifactRightsOf(app, widget.artifact);
    try {
      final shares = await _client.artifactShares(_org, widget.artifact.id);
      if (mounted) setState(() => _shares = shares);
    } catch (_) {
      if (mounted) setState(() => _listFailed = true);
    }
    try {
      final r = await rights;
      if (mounted) setState(() => _rights = r);
    } catch (_) {
      // The rights stay unknown: only an `org` link is offered, and the server still decides.
    }
  }

  bool get _publicAllowed => (_rights?.sharePublic ?? false) && !_publicRefused;

  String _refusal(AppLocalizations l, Object e) {
    if (e is NetworkException) return l.errNetwork;
    if (e is ApiException) {
      if (e.readOnlyGrant) return l.readOnlyGrant;
      if (e.code == artifactShareForbidden) return l.shareForbidden;
      if (e.code == artifactRevisionNotReady) return l.shareNotReady;
      if (e.code == artifactShareLegacy) return l.shareLegacyReset;
      if (e.status == 404) return l.shareGone;
    }
    return l.shareFailed;
  }

  /// A link that changed under the sheet (turned off elsewhere, its revision aged out) is read again.
  void _settle(Object e) {
    if (e is ApiException && e.status == 404) unawaited(_load());
  }

  void _switchTarget(ShareTarget next) => setState(() {
        _target = next;
        _alreadyOn = null;
        _error = null;
      });

  Future<void> _share() async {
    if (_creating) return;
    final l = AppLocalizations.of(context);
    setState(() {
      _creating = true;
      _error = null;
      _alreadyOn = null;
    });
    try {
      final t = _target;
      final created = await _client.createArtifactShare(_org, widget.artifact.id,
          revision: t is RevisionTarget ? t.revision : null, audience: _audience);
      if (!mounted) return;
      Haptics.medium();
      setState(() {
        if (!created.turnedOn) _alreadyOn = created.share.audience;
        _shares = upsertShare(_shares ?? const [], created.share);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (e is ApiException && e.code == artifactShareForbidden && _audience == 'public') {
          _publicRefused = true;
          _audience = 'org';
        }
        _error = _refusal(l, e);
      });
      _settle(e);
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Future<void> _run(ArtifactShare s, Future<void> Function() body) async {
    final l = AppLocalizations.of(context);
    setState(() {
      _busyShare = s.id;
      _rowError = null;
    });
    try {
      await body();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (e is ApiException && e.code == artifactShareForbidden) _publicRefused = true;
        _rowError = (shareId: s.id, message: _refusal(l, e));
      });
      _settle(e);
    } finally {
      if (mounted) setState(() => _busyShare = null);
    }
  }

  Future<void> _changeAudience(ArtifactShare s, String audience) async {
    if (s.audience == audience) return;
    if (audience == 'public') {
      final l = AppLocalizations.of(context);
      final ok = await confirmDialog(
        context,
        title: l.shareMakePublicTitle,
        body: _publicWarnings(l, s.isLatest),
        cancel: l.cancel,
        confirm: l.shareMakePublic,
      );
      if (ok != true || !mounted) return;
    }
    await _run(s, () async {
      final updated = await _client.updateArtifactShare(_org, widget.artifact.id, s.id, audience);
      if (mounted) {
        setState(() {
          _alreadyOn = null;
          _shares = upsertShare(_shares ?? const [], updated);
        });
      }
    });
  }

  Future<void> _turnOff(ArtifactShare s) async {
    final l = AppLocalizations.of(context);
    final ok = await confirmDialog(
      context,
      title: l.shareTurnOffTitle,
      body: s.legacy ? l.shareTurnOffLegacyBody : l.shareTurnOffBody,
      cancel: l.cancel,
      confirm: l.shareTurnOff,
      destructive: true,
    );
    if (ok != true || !mounted) return;
    await _run(s, () async {
      await _client.revokeArtifactShare(_org, widget.artifact.id, s.id);
      if (mounted) {
        setState(() {
          _alreadyOn = null;
          _shares = turnedOffShare(_shares ?? const [], s, DateTime.now());
        });
      }
    });
  }

  Future<void> _reset(ArtifactShare s) async {
    final l = AppLocalizations.of(context);
    final ok = await confirmDialog(
      context,
      title: l.shareResetTitle,
      body: l.shareResetBody,
      cancel: l.cancel,
      confirm: l.shareReset,
      destructive: true,
    );
    if (ok != true || !mounted) return;
    await _run(s, () async {
      final updated = await _client.resetArtifactShare(_org, widget.artifact.id, s.id);
      if (mounted) setState(() => _shares = upsertShare(_shares ?? const [], updated));
    });
  }

  Future<void> _copy(ArtifactShare s, Uri link) async {
    await Clipboard.setData(ClipboardData(text: link.toString()));
    if (!mounted) return;
    _copiedTimer?.cancel();
    setState(() => _copied = s.id);
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = null);
    });
  }

  void _systemShare(BuildContext button, Uri link) {
    // iPad and the Mac anchor the share sheet on the button.
    final box = button.findRenderObject() as RenderBox?;
    final origin = box != null && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : null;
    unawaited(SharePlus.instance.share(ShareParams(uri: link, sharePositionOrigin: origin)));
  }

  /// §8.3: before a link goes `public`, copies can't be recalled; a `latest` link also shows every later revision.
  String _publicWarnings(AppLocalizations l, bool latest) =>
      latest ? '${l.shareRecallNoticeLatest}\n\n${l.shareLatestNotice}' : l.shareRecallNotice;

  String _audienceLabel(AppLocalizations l, String audience) =>
      audience == 'public' ? l.shareAudiencePublic : l.shareAudienceOrg(_orgName);

  String get _orgName {
    final a = AppScope.read(context).current;
    return (a?.orgName.isNotEmpty ?? false) ? a!.orgName : AppLocalizations.of(context).shareYourOrg;
  }

  String _person(AppLocalizations l, ArtifactSharePerson by) {
    final me = AppScope.read(context).current?.userId;
    if (by.userId != null && by.userId == me) return l.shareYou;
    final name = (by.displayName?.isNotEmpty ?? false) ? by.displayName : by.email;
    if (name != null && name.isNotEmpty) return name;
    if (by.platform != null && by.platform!.isNotEmpty) return sourceName(l, by.platform!);
    return l.shareUnknownPerson;
  }

  String _kindLabel(AppLocalizations l, ArtifactShare s) =>
      s.isLatest ? l.shareKindLatest : l.shareKindRevision(s.revision ?? 0);

  String _meta(AppLocalizations l, ArtifactSharePerson by, DateTime? at) {
    final who = _person(l, by);
    return at == null ? l.shareEnabledBy(who) : l.shareEnabledByAt(who, agoText(l, at));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final shares = _shares;
    final groups = groupShares(shares ?? const [], _target);
    final current = groups.target?.live ?? false ? groups.target : null;
    final t = _target;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l.shareArtifactTitle(widget.artifact.title.isEmpty ? l.untitled : widget.artifact.title),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 16),
          Text(
            t is RevisionTarget ? l.shareRevisionHeading(t.revision) : l.shareLatestHeading,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 2),
          Text(
            t is RevisionTarget ? l.shareRevisionHint(t.revision) : l.shareLatestHint(widget.revision),
            style: TextStyle(fontSize: 12.5, color: p.secondary, height: 1.35),
          ),
          if (widget.newest)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                onPressed: () => _switchTarget(t is LatestTarget ? RevisionTarget(widget.revision) : const LatestTarget()),
                child: Text(t is LatestTarget ? l.shareUseRevision(widget.revision) : l.shareUseLatest),
              ),
            ),
          const SizedBox(height: 8),
          if (shares == null && !_listFailed)
            const Padding(padding: EdgeInsets.all(16), child: Center(child: Spinner()))
          else if (current != null)
            _live(context, l, current)
          else if (shares != null)
            _off(context, l, groups.target),
          if (_listFailed) _errorText(context, l.shareListFailed),
          if (groups.others.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(l.shareOtherLinks(groups.others.length), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            GroupCard(children: [for (final s in groups.others) _row(context, l, s)]),
          ],
          if (groups.legacy.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(l.shareOlderLinks(groups.legacy.length), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(l.shareOlderHint, style: TextStyle(fontSize: 12.5, color: p.secondary, height: 1.35)),
            const SizedBox(height: 8),
            GroupCard(children: [for (final s in groups.legacy) _row(context, l, s)]),
          ],
        ],
      ),
    );
  }

  Widget _errorText(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Semantics(liveRegion: true, child: Text(text, style: TextStyle(fontSize: 12.5, color: context.pal.error))),
      );

  /// The live link: its address, who can open it, the system share sheet, turning it off and resetting it.
  Widget _live(BuildContext context, AppLocalizations l, ArtifactShare s) {
    final p = context.pal;
    final link = shareAddress(s, consoleOrigin(AppScope.read(context)));
    final busy = _busyShare == s.id;
    final rights = _rights;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (link != null)
        Row(children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              decoration: BoxDecoration(color: p.sunken, borderRadius: BorderRadius.circular(8)),
              child: Text(link.toString(),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: mono(context, size: 12, color: p.ink)),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: () => _copy(s, link),
            icon: Icon(_copied == s.id ? AppIcons.check : AppIcons.copyOutlined, size: 16),
            label: Text(_copied == s.id ? l.copied : l.shareCopy),
          ),
        ]),
      if (_alreadyOn != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(l.shareAlreadyOn(_audienceLabel(l, _alreadyOn!)), style: TextStyle(fontSize: 12.5, color: p.secondary)),
        ),
      const SizedBox(height: 14),
      Text(l.shareAudienceLabel, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.secondary)),
      const SizedBox(height: 6),
      Segmented<String>(
        items: [('org', l.shareSegmentOrg), ('public', l.shareSegmentPublic)],
        value: s.audience,
        disabled: busy || !_publicAllowed ? const {'org', 'public'} : const {},
        onChanged: (v) => _changeAudience(s, v),
      ),
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(
          !_publicAllowed ? l.shareAudienceLocked : (s.isPublic ? l.shareAudiencePublicHint : l.shareAudienceOrgHint(_orgName)),
          style: TextStyle(fontSize: 12, color: p.tertiary, height: 1.35),
        ),
      ),
      if (_rowError?.shareId == s.id) _errorText(context, _rowError!.message),
      const SizedBox(height: 10),
      Text(_meta(l, s.enabledBy, s.updatedAt), style: TextStyle(fontSize: 12, color: p.tertiary)),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (link != null)
          Builder(
            builder: (button) => OutlinedButton.icon(
              onPressed: () => _systemShare(button, link),
              icon: Icon(AppIcons.iosShare, size: 16),
              label: Text(l.shareVia),
            ),
          ),
        if (rights?.canReset(s) ?? false)
          TextButton(onPressed: busy ? null : () => _reset(s), child: Text(l.shareReset)),
        if (rights?.canTurnOff(s) ?? false)
          TextButton(
            onPressed: busy ? null : () => _turnOff(s),
            child: Text(l.shareTurnOff, style: TextStyle(color: busy ? null : p.error)),
          ),
        if (busy) const SizedBox.square(dimension: 16, child: Spinner(strokeWidth: 2)),
      ]),
    ]);
  }

  /// No live link yet, or an off one: choose who can open it, then Share turns it on.
  Widget _off(BuildContext context, AppLocalizations l, ArtifactShare? before) {
    final p = context.pal;
    final latest = _target is LatestTarget;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _AudienceChoice(
        icon: AppIcons.groupOutlined,
        label: _audienceLabel(l, 'org'),
        body: l.shareAudienceOrgHint(_orgName),
        selected: _audience == 'org',
        onTap: _creating ? null : () => setState(() {
              _audience = 'org';
              _error = null;
            }),
      ),
      const SizedBox(height: 6),
      _AudienceChoice(
        icon: AppIcons.public,
        label: _audienceLabel(l, 'public'),
        body: _rights == null || _publicAllowed ? l.shareAudiencePublicHint : l.sharePublicNotAllowed,
        selected: _audience == 'public',
        onTap: _creating || !_publicAllowed
            ? null
            : () => setState(() {
                  _audience = 'public';
                  _error = null;
                }),
      ),
      if (_audience == 'public') ...[
        const SizedBox(height: 10),
        _Warning(text: _publicWarnings(l, latest)),
      ],
      if (before != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(l.shareSameAddress, style: TextStyle(fontSize: 12.5, color: p.secondary)),
        ),
      if (_error != null) _errorText(context, _error!),
      const SizedBox(height: 14),
      FilledButton.icon(
        onPressed: _creating || _shares == null ? null : _share,
        icon: _creating
            ? const SizedBox.square(dimension: 16, child: Spinner(strokeWidth: 2, onAccent: true))
            : Icon(AppIcons.link, size: 18),
        label: Text(_audience == 'public' ? l.shareSharePublic : l.shareShare),
      ),
    ]);
  }

  /// One of the other live links, or an older one: what it is, copy, reset and turn off.
  Widget _row(BuildContext context, AppLocalizations l, ArtifactShare s) {
    final p = context.pal;
    final link = shareAddress(s, consoleOrigin(AppScope.read(context)));
    final busy = _busyShare == s.id;
    final rights = _rights;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(s.isPublic ? AppIcons.public : AppIcons.groupOutlined, size: 18, color: p.secondary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${_kindLabel(l, s)} · ${_audienceLabel(l, s.audience)}',
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(
                [if (s.displayTail.isNotEmpty) s.displayTail, s.legacy ? _createdMeta(l, s) : _meta(l, s.enabledBy, s.updatedAt)]
                    .join(' · '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: p.tertiary),
              ),
            ]),
          ),
        ]),
        Wrap(alignment: WrapAlignment.end, spacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (busy) const SizedBox.square(dimension: 16, child: Spinner(strokeWidth: 2)),
          if (link != null)
            TextButton(onPressed: () => _copy(s, link), child: Text(_copied == s.id ? l.copied : l.shareCopy)),
          if (rights?.canReset(s) ?? false)
            TextButton(onPressed: busy ? null : () => _reset(s), child: Text(l.shareReset)),
          if (rights?.canTurnOff(s) ?? false)
            TextButton(
              onPressed: busy ? null : () => _turnOff(s),
              child: Text(l.shareTurnOff, style: TextStyle(color: busy ? null : p.error)),
            ),
        ]),
        if (_rowError?.shareId == s.id) _errorText(context, _rowError!.message),
      ]),
    );
  }

  String _createdMeta(AppLocalizations l, ArtifactShare s) {
    final who = _person(l, s.createdBy);
    return s.createdAt == null ? l.shareCreatedBy(who) : l.shareCreatedByAt(who, agoText(l, s.createdAt!));
  }
}

/// One audience for a link being turned on: icon, name, what it means; the chosen one has a check (not color alone).
class _AudienceChoice extends StatelessWidget {
  const _AudienceChoice({required this.icon, required this.label, required this.body, required this.selected, this.onTap});
  final IconData icon;
  final String label;
  final String body;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final enabled = onTap != null || selected;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      button: true,
      enabled: onTap != null,
      child: Opacity(
        opacity: enabled ? 1 : 0.6,
        child: Material(
          color: selected ? p.brandSoft : p.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: selected ? p.brandText : p.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap == null
                ? null
                : () {
                    if (!selected) Haptics.selection();
                    onTap!();
                  },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Row(children: [
                  Icon(icon, size: 18, color: selected ? p.brandText : p.secondary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(body, style: TextStyle(fontSize: 12.5, color: p.secondary, height: 1.35)),
                    ]),
                  ),
                  if (selected) ...[const SizedBox(width: 8), Icon(AppIcons.check, size: 16, color: p.brandText)],
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The notices shown before a link goes `public` (§8.3), with a warning icon, never color alone.
class _Warning extends StatelessWidget {
  const _Warning({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: p.pausedSoft,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: p.hairline),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 1), child: Icon(AppIcons.warningAmberRounded, size: 16, color: p.paused)),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: TextStyle(fontSize: 12.5, color: p.ink, height: 1.4))),
      ]),
    );
  }
}
