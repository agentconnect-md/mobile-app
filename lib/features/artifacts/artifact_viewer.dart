import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/api/artifacts.dart';
import '../../core/artifacts/cache.dart';
import '../../core/artifacts/files.dart';
import '../../core/artifacts/revision_cache.dart';
import '../../core/auth/app_state.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/errors.dart';
import '../../ui/format.dart';
import '../../ui/icons.dart';
import '../../ui/platform.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../desktop/desktop_nav.dart';
import 'artifact_body.dart';
import 'artifact_card.dart';
import 'artifact_edit.dart';
import 'artifact_manage.dart';
import 'artifact_open.dart';
import 'artifact_share_sheet.dart';

/// One artifact, one revision at a time (artifacts.md §11.3, §11.4): title and info line, a revision menu, More
/// (Share, Download, Open in browser, Copy link, Rename, Change who can see it, Delete) and the notices about newer or
/// aged-out revisions. The body renders Markdown, images, SVG, text, PDF and mobile DOCX natively.
class ArtifactViewer extends StatefulWidget {
  const ArtifactViewer({
    super.key,
    required this.artifactId,
    this.revision,
    this.sessionId,
    this.title,
    this.extraActions = const [],
  });
  final String artifactId;

  /// The revision asked for (a card's, a link's); null shows the latest.
  final int? revision;

  /// The session whose cards share what this viewer reads.
  final String? sessionId;

  /// Shown while the artifact loads (a card's title).
  final String? title;

  /// More menu entries a placement adds (the Mac's "Open in conversation column").
  final List<ArtifactViewerAction> extraActions;

  @override
  State<ArtifactViewer> createState() => _ArtifactViewerState();
}

/// An entry of the viewer's More menu that its placement adds.
class ArtifactViewerAction {
  const ArtifactViewerAction(this.icon, this.label, this.run);
  final IconData icon;
  final String label;
  final void Function(BuildContext context, int revision) run;
}

class _ArtifactViewerState extends State<ArtifactViewer> {
  ArtifactCache? _cache;
  bool? _enabled;

  /// The revision shown, once the artifact is read.
  int? _shown;

  /// The asked revision that is no longer kept.
  int? _missing;

  /// Showing the latest: a newer one replaces it with a notice. A deliberately chosen older revision stays.
  bool _follow = true;

  /// "Updated to rN." after following a new revision.
  int? _updatedTo;
  bool _noticeDismissed = false;

  Future<ArtifactRevision>? _revision;
  ArtifactRevision? _resolvedRevision;
  ArtifactFiles? _files;

  /// Where the open account's revisions are saved; null without a cache.
  ({ArtifactRevisionCache cache, String owner})? _saved;
  Future<void>? _savedReady;

  /// The saved copy shown because the artifact couldn't be read online.
  SavedArtifact? _offline;
  bool _lookingOffline = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_cache != null) return;
    final app = AppScope.read(context);
    final org = app.current?.orgId;
    if (org == null) return;
    _cache = ArtifactCache.of(app.client, org, widget.sessionId)..addListener(_changed);
    final account = app.current!;
    final owner = ArtifactRevisionCache.ownerOf(apiBase: account.apiBase, orgId: account.orgId, userId: account.userId);
    _savedReady = ArtifactRevisionCache.instance().then((c) {
      if (c != null) _saved = (cache: c, owner: owner);
    });
    _enabled = ArtifactsAvailability.known(app.client.apiBase);
    if (_enabled == true) {
      _cache!.refresh(widget.artifactId);
      _sync();
    } else if (_enabled == null) {
      ArtifactsAvailability.of(app.client).then((v) {
        if (!mounted) return;
        // A failed ask isn't remembered: the read below fails as well when offline, and a saved copy stands in.
        final unknown = !v && ArtifactsAvailability.known(app.client.apiBase) == null;
        setState(() => _enabled = v || unknown);
        if (v || unknown) _cache!.refresh(widget.artifactId);
      });
    }
  }

  @override
  void dispose() {
    _cache?.removeListener(_changed);
    _files?.dispose();
    super.dispose();
  }

  ArtifactLookup get _lookup =>
      _cache?.lookup(widget.artifactId) ?? const ArtifactLookup(ArtifactLookupState.loading);

  void _changed() {
    if (!mounted) return;
    final l = _lookup;
    if (_offline == null && l.artifact == null && l.state == ArtifactLookupState.failed && l.network) {
      unawaited(_openSaved());
    }
    _sync();
    setState(() {});
  }

  /// Shows the saved copy of [revision] (else the asked or shown one, else the newest saved) when there is one.
  Future<void> _openSaved([int? revision]) async {
    if (_lookingOffline) return;
    _lookingOffline = true;
    try {
      await _savedReady;
      final s = _saved;
      final found = s == null
          ? null
          : await s.cache.read(s.owner, widget.artifactId, revision: revision ?? _shown ?? widget.revision);
      if (!mounted || found == null) return;
      final app = AppScope.read(context);
      final n = found.revision.summary.number;
      setState(() {
        _offline = found;
        _shown = n;
        _missing = null;
        _updatedTo = null;
        _noticeDismissed = false;
        _files?.dispose();
        _files = ArtifactFiles(
          client: app.client,
          orgId: app.current!.orgId,
          artifactId: widget.artifactId,
          revision: n,
          saved: s,
          offline: true,
        )..manifest(found.revision.files);
        _revision = Future.value(found.revision);
        _resolvedRevision = found.revision;
      });
    } finally {
      _lookingOffline = false;
      if (mounted) setState(() {});
    }
  }

  /// Leaves the saved copy and reads the artifact again.
  void _retryOnline() {
    setState(() {
      _offline = null;
      _shown = null;
      _files?.dispose();
      _files = null;
      _revision = null;
      _resolvedRevision = null;
    });
    _cache?.refresh(widget.artifactId);
    _sync();
  }

  /// Picks the revision to show once the artifact is read, and follows a newer one while showing the latest.
  void _sync() {
    final a = _lookup.artifact;
    if (a == null) return;
    final newest = a.newest?.number ?? a.latestRevision;
    if (_shown == null) {
      final s = shownRevision(a, widget.revision);
      _missing = s.missing;
      _follow = s.shown == newest;
      _show(s.shown);
    } else if (_follow && newest > _shown!) {
      _updatedTo = newest;
      _noticeDismissed = false;
      _show(newest);
    }
  }

  void _show(int n) {
    final app = AppScope.read(context);
    final org = app.current!.orgId;
    _shown = n;
    _files?.dispose();
    _offline = null;
    _resolvedRevision = null;
    final files = _files = ArtifactFiles(client: app.client, orgId: org, artifactId: widget.artifactId, revision: n);
    _revision = _savedReady!.then((_) {
      files.saved = _saved;
      return app.client.artifactRevision(org, widget.artifactId, n);
    }).then((r) {
      files.manifest(r.files);
      if (identical(_files, files)) _resolvedRevision = r;
      _keep(r);
      return r;
    }, onError: (Object e, StackTrace st) async {
      // Offline: this revision's saved copy, when there is one.
      final s = _saved;
      final found = e is NetworkException && s != null ? await s.cache.read(s.owner, widget.artifactId, revision: n) : null;
      if (found == null || found.revision.summary.number != n) Error.throwWithStackTrace(e, st);
      files
        ..offline = true
        ..manifest(found.revision.files);
      if (mounted && identical(_files, files)) {
        setState(() {
          _offline = found;
          _resolvedRevision = found.revision;
        });
      }
      return found.revision;
    });
  }

  /// Saves what the artifact and revision reads answered, for reading this revision offline.
  void _keep(ArtifactRevision r) {
    final s = _saved;
    final a = _lookup.artifact?.json;
    final rev = r.json;
    if (s == null || a == null || rev == null) return;
    unawaited(s.cache.putMeta(s.owner, a, rev).catchError((_) {}));
  }

  void _pick(int n, Artifact a) {
    if (n == _shown) return;
    if (_offline != null) {
      unawaited(_openSaved(n));
      return;
    }
    setState(() {
      _follow = n == (a.newest?.number ?? a.latestRevision);
      _missing = null;
      _updatedTo = null;
      _show(n);
    });
  }

  Future<void> _revisionMenu(Artifact a) async {
    final l = AppLocalizations.of(context);
    final saved = _offline?.saved;
    // Offline, only the saved revisions open.
    final revs = (a.revisions ?? [?a.latest]).where((r) => saved == null || saved.contains(r.number)).toList();
    final pick = await showActionMenu<int>(context, cancel: l.cancel, actions: [
      for (final r in revs)
        MenuAction(
          r.number,
          r.number == _shown ? AppIcons.check : AppIcons.history,
          [
            l.artifactRevisionShort(r.number),
            ?r.agentName,
            if (r.createdAt != null) agoText(l, r.createdAt!),
          ].join(' · '),
        ),
    ]);
    if (pick != null && mounted) _pick(pick, a);
  }

  Future<void> _more(Artifact? a, ArtifactRevisionSummary? rev) async {
    final l = AppLocalizations.of(context);
    final n = _shown ?? widget.revision;
    final multi = (rev?.fileCount ?? 1) > 1;
    final docx = artifactPreviewRender(_resolvedRevision?.render ?? rev?.render ?? ArtifactRender.other) == ArtifactRender.docx;
    // Office documents and spreadsheets can also go to another app on Android (§4.6), after a warning.
    final office = !docx && rev != null && artifactPreviewRender(rev.render) == ArtifactRender.web &&
        officeFormat(rev.entryMediaType, rev.entry) != null;
    final app = AppScope.read(context);
    // Edit with agent or Fork comes first (mobile-artifacts.md §5.1); a view-only sign-in gets neither.
    final edit = a != null && rev != null && n != null ? artifactEditMenuAction<Object>(l, artifactEditButtonFor(app, a, n), 'edit') : null;
    final fixed = a != null && artifactRowActions(app, a).audienceFixed;
    final note = !app.canWrite ? l.readOnlyGrant : (fixed ? l.artifactAudienceFixed : null);
    final pick = await showActionMenu<Object>(context, cancel: l.cancel, note: note, actions: [
      ?edit,
      // Sharing writes: a view-only sign-in doesn't offer it, and the menu says why.
      if (a != null && rev != null && artifactShareOffered(app, a)) MenuAction('share', AppIcons.iosShare, l.artifactShare),
      if (n != null && rev != null) MenuAction('download', AppIcons.download, l.artifactDownload),
      // A multi-file revision zips here; the console's zip stays a second way (mobile-artifacts.md Q6).
      if (n != null && rev != null && multi && !docx) MenuAction('downloadInBrowser', AppIcons.openInNew, l.artifactDownloadInBrowser),
      if (office && isAndroid && _files != null) MenuAction('openWith', AppIcons.northEast, l.artifactOpenWith),
      if (office && isApple && _files != null) MenuAction('preview', AppIcons.visibilityOutlined, l.artifactSystemPreview),
      if (!docx) MenuAction('browser', AppIcons.openInNew, l.artifactOpenInBrowser),
      MenuAction('copy', AppIcons.link, l.copyLink),
      for (final x in widget.extraActions) MenuAction(x, x.icon, x.label),
      // The Artifacts page row's owner actions (mobile-artifacts.md §5.1), as its `permissions` allow.
      if (a != null) ...artifactManageMenuActions(l, app, a),
    ]);
    if (!mounted) return;
    switch (pick) {
      case 'edit' when a != null && n != null:
        await beginArtifactEdit(context, a, n);
      case 'share' when a != null && n != null:
        final lost =
            await showArtifactShareSheet(context, artifact: a, revision: n, newest: n == (a.newest?.number ?? a.latestRevision));
        // A change that took the person's own access away leaves the viewer (the CP answered 204).
        if (lost && mounted) _close();
      case 'download':
        await downloadArtifact(context, widget.artifactId, n!, title: a?.title ?? widget.title ?? '');
      case 'downloadInBrowser' || 'browser':
        await openArtifactInBrowser(context, widget.artifactId, revision: n);
      case 'copy':
        await copyArtifactLink(context, widget.artifactId, revision: n);
      case 'openWith':
        final files = _files;
        if (files != null) await openArtifactWithApp(context, files);
      case 'preview':
        final files = _files;
        if (files != null) await openArtifactInSystemPreview(context, files, title: a?.title);
      case ArtifactViewerAction x when n != null:
        x.run(context, n);
      case final String manage when a != null:
        final done = await runArtifactManageAction(context, manage, a);
        if (done && manage == 'delete' && mounted) _close();
    }
  }

  /// Leaves a deleted artifact: the Mac's Artifacts list alone again, otherwise back to where it was opened from.
  void _close() {
    final nav = desktopNav;
    if (nav?.artifactsDetail?.artifactId == widget.artifactId) return nav!.closeArtifact(widget.artifactId);
    Navigator.maybePop(context);
  }

  String _audience(AppLocalizations l, String v) => switch (v) {
        'org' => l.artifactAudienceOrg,
        'external' => l.artifactAudienceExternal,
        'editors' => l.artifactAudienceEditors,
        _ => l.artifactAudiencePrivate,
      };

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final lookup = _lookup;
    final a = lookup.artifact ?? _offline?.artifact;
    final rev = _shown == null ? null : a?.revision(_shown!);
    final title = a?.title ?? widget.title ?? '';
    final info = a == null
        ? null
        : [
            ?rev?.agentName,
            _audience(l, a.visibility),
            if (a.updatedAt != null) l.artifactUpdated(agoText(l, a.updatedAt!)),
          ].join(' · ');
    // A page or Office file on a phone in landscape gets the screen: the bar gives way to a slim rail with Close and
    // More, which covers neither the page nor its notices.
    final immersive = !isMacOS &&
        rev != null && artifactPreviewRender(rev.render) == ArtifactRender.web &&
        MediaQuery.orientationOf(context) == Orientation.landscape;
    if (immersive) {
      return Scaffold(
        body: Row(children: [
          Expanded(
            child: SafeArea(
              right: false,
              child: Column(children: [
                if (a != null) ?_notice(context, l, a),
                Expanded(child: _body(context, l, lookup)),
              ]),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(color: p.surface, border: Border(left: BorderSide(color: p.hairline))),
            child: SafeArea(
              left: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                child: Column(children: [
                  IconButton(tooltip: l.close, onPressed: () => Navigator.maybePop(context), icon: Icon(AppIcons.close)),
                  IconButton(tooltip: l.moreActions, onPressed: () => _more(a, rev), icon: Icon(AppIcons.moreVert)),
                ]),
              ),
            ),
          ),
        ]),
      );
    }
    final forkOf = a?.forkedFromId == null ? null : artifactForkOf(l, a!);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: navTitleSpacing(context),
        // A fork's "Fork of" line needs a little more height than the bar's.
        toolbarHeight: forkOf == null ? null : (AppBarTheme.of(context).toolbarHeight ?? kToolbarHeight) + 16,
        title: Column(crossAxisAlignment: navTitleAlign, children: [
          Text(title.isEmpty ? l.untitled : title,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          if (info != null) ...[
            const SizedBox(height: 2),
            Text(info, maxLines: 1, overflow: TextOverflow.ellipsis, style: mono(context, size: 12)),
          ],
          if (forkOf != null)
            Text(forkOf, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.tertiary)),
        ]),
        actions: [
          if (a != null && _shown != null)
            TextButton(
              onPressed: () => _revisionMenu(a),
              child: Semantics(
                label: l.artifactRevisionMenu(_shown!),
                excludeSemantics: true,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(l.artifactRevisionShort(_shown!), style: mono(context, size: 14, color: p.ink, weight: FontWeight.w600)),
                  Icon(AppIcons.keyboardArrowDown, size: 18, color: p.secondary),
                ]),
              ),
            ),
          IconButton(
            tooltip: l.moreActions,
            onPressed: () => _more(a, rev),
            icon: Icon(AppIcons.moreVert),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(children: [
        if (a != null) ?_notice(context, l, a),
        Expanded(child: _body(context, l, lookup)),
      ]),
    );
  }

  /// The notice bar: an aged-out asked revision, following a new one, or an older one with a newer available.
  Widget? _notice(BuildContext context, AppLocalizations l, Artifact a) {
    if (_offline != null) return ArtifactNotice(text: l.artifactOfflineNote, action: l.tryAgain, onAction: _retryOnline);
    if (_noticeDismissed || _shown == null) return null;
    final newest = a.newest?.number ?? a.latestRevision;
    final String text;
    String? action;
    VoidCallback? onAction;
    if (_missing != null) {
      text = l.artifactRevisionGone(_missing!, _shown!);
    } else if (_updatedTo != null) {
      text = l.artifactUpdatedTo(_updatedTo!);
    } else if (_shown! < newest) {
      text = l.artifactNewerAvailable(newest);
      action = l.artifactViewLatest;
      onAction = () => _pick(newest, a);
    } else {
      return null;
    }
    return ArtifactNotice(
      text: text,
      action: action,
      onAction: onAction,
      onDismiss: onAction == null ? () => setState(() => _noticeDismissed = true) : null,
    );
  }

  Widget _body(BuildContext context, AppLocalizations l, ArtifactLookup lookup) {
    final offline = _offline != null;
    if (!offline && (_enabled == false || lookup.state == ArtifactLookupState.notEnabled)) {
      return StateView(icon: AppIcons.block, title: l.artifactNotEnabledTitle, body: l.artifactNotEnabledBody);
    }
    if (!offline && lookup.state == ArtifactLookupState.unavailable) {
      return StateView(icon: AppIcons.visibilityOffOutlined, title: l.artifactUnavailableTitle, body: l.artifactUnavailableBody);
    }
    if (!offline && _lookingOffline) return const Center(child: Spinner());
    if (!offline && lookup.artifact == null && lookup.state == ArtifactLookupState.failed) {
      return StateView(
        icon: AppIcons.cloudOff,
        title: l.artifactLoadFailed,
        actionLabel: l.tryAgain,
        onAction: () => _cache?.refresh(widget.artifactId),
      );
    }
    final future = _revision;
    final files = _files;
    if (future == null || files == null) return const Center(child: Spinner());
    return FutureBuilder<ArtifactRevision>(
      key: ValueKey(_shown),
      future: future,
      builder: (context, snap) {
        final e = snap.error;
        if (e != null) {
          if (e is ApiException && e.status == 404) {
            return StateView(
                icon: AppIcons.visibilityOffOutlined, title: l.artifactUnavailableTitle, body: l.artifactUnavailableBody);
          }
          return StateView(
            icon: AppIcons.cloudOff,
            title: e is NetworkException ? errorText(l, e) : l.artifactLoadFailed,
            actionLabel: l.tryAgain,
            onAction: () => setState(() => _show(_shown!)),
          );
        }
        final rev = snap.data;
        if (rev == null) return const Center(child: Spinner());
        return ArtifactBody(
          key: ValueKey('${widget.artifactId}:${rev.summary.number}'),
          revision: rev,
          files: files,
          onDownload: () => downloadArtifact(context, widget.artifactId, rev.summary.number,
              title: _lookup.artifact?.title ?? widget.title ?? ''),
          onOpenInBrowser: () => openArtifactInBrowser(context, widget.artifactId, revision: rev.summary.number),
          onOpenPage: () => openArtifactInBrowser(context, widget.artifactId, revision: rev.summary.number, inApp: true),
          onSystemPreview: isApple && artifactPreviewRender(rev.render) == ArtifactRender.web &&
                  officeFormat(rev.entryFile?.mediaType ?? '', rev.entry) != null
              ? () => openArtifactInSystemPreview(context, files, title: _lookup.artifact?.title)
              : null,
          title: _lookup.artifact?.title ?? _offline?.artifact.title ?? widget.title ?? '',
          onRetry: _offline != null ? _retryOnline : null,
        );
      },
    );
  }
}

/// A notice under the viewer's header (artifacts.md §11.4), with a word to act on, never color alone.
class ArtifactNotice extends StatelessWidget {
  const ArtifactNotice({super.key, required this.text, this.action, this.onAction, this.onDismiss});
  final String text;
  final String? action;
  final VoidCallback? onAction;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
        decoration: BoxDecoration(color: p.infoSoft, border: Border(bottom: BorderSide(color: p.hairline))),
        child: Row(children: [
          Icon(AppIcons.infoOutline, size: 16, color: p.info),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: TextStyle(fontSize: 13, color: p.ink))),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
          if (onDismiss != null)
            IconButton(
              tooltip: l.artifactDismiss,
              onPressed: onDismiss,
              icon: Icon(AppIcons.close, size: 16, color: p.secondary),
            ),
        ]),
      ),
    );
  }
}

/// The icon of a revision's entry, for lists.
IconData revisionIcon(ArtifactRevisionSummary? r) => artifactKindIcon(r?.kind);
