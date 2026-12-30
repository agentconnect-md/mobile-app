import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/api/artifacts.dart';
import '../../core/api/models.dart' show asMap;
import '../../core/artifacts/cache.dart';
import '../../core/artifacts/files.dart';
import '../../core/artifacts/load_retry.dart';
import '../../core/artifacts/revision_cache.dart';
import '../../core/auth/app_state.dart';
import '../../core/webchat/chat_controller.dart' show newTurnId;
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/errors.dart';
import '../../ui/format.dart';
import '../../ui/icons.dart';
import '../../ui/platform.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../desktop/desktop_nav.dart';
import '../meetings/meeting_notes.dart';
import '../nav.dart';
import 'artifact_access_label.dart';
import 'artifact_body.dart';
import 'artifact_card.dart';
import 'artifact_edit.dart';
import 'artifact_loading.dart';
import 'artifact_manage.dart';
import 'artifact_open.dart';
import 'artifact_share_sheet.dart';

typedef _RestoreAttempt = ({int revision, int baseRevision, String key});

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
  int? _onlineRevision;

  _RestoreAttempt? _restoreAttempt;
  ({_RestoreAttempt attempt, Object error})? _restoreFailure;
  bool _restoring = false;
  int? _restoredTo;

  /// Where the open account's revisions are saved; null without a cache.
  ({ArtifactRevisionCache cache, String owner})? _saved;
  Future<void>? _savedReady;

  /// The saved copy shown because the artifact couldn't be read online.
  SavedArtifact? _offline;
  bool _lookingOffline = false;

  /// The artifact's read and the shown revision's, each tried again by itself (artifacts.md §11.8). A saved copy that
  /// stands in ends the trying: its notice reads online again.
  late final LoadRetry _artifactRead = LoadRetry(() => _cache?.refresh(widget.artifactId))..addListener(_retryChanged);
  late final LoadRetry _revisionRead = LoadRetry(() => setState(() => _read(_shown!)))..addListener(_retryChanged);

  /// The failed read already acted on; the cache tells of every artifact it holds.
  ArtifactLookup? _failedLookup;

  void _retryChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_cache != null) return;
    final app = AppScope.read(context);
    final org = app.current?.orgId;
    if (org == null) return;
    unawaited(app.refreshOrgRole());
    _cache = ArtifactCache.of(app.client, org, widget.sessionId)..addListener(_changed);
    // What a card's read left behind is not this one's failure.
    _failedLookup = _cache!.known(widget.artifactId);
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
    _artifactRead.dispose();
    _revisionRead.dispose();
    super.dispose();
  }

  ArtifactLookup get _lookup =>
      _cache?.lookup(widget.artifactId) ?? const ArtifactLookup(ArtifactLookupState.loading);

  void _changed() {
    if (!mounted) return;
    final l = _lookup;
    if (l.state == ArtifactLookupState.ready) {
      _artifactRead.succeeded();
    } else if (l.state == ArtifactLookupState.failed && !identical(l, _failedLookup)) {
      _failedLookup = l;
      if (_offline == null && l.artifact == null) unawaited(_artifactFailed(l.error!));
    }
    _sync();
    setState(() {});
  }

  /// Offline, a saved copy stands in at once; without one the read is tried again.
  Future<void> _artifactFailed(Object error) async {
    if (error is NetworkException) {
      await _openSaved();
      if (!mounted || _offline != null) return;
    }
    _artifactRead.failed(error);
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
    _artifactRead.start();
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
      // An agent rewrites a meeting's notes all through the call: that isn't news each time.
      _updatedTo = a.meetingId == null ? newest : null;
      _restoredTo = null;
      _noticeDismissed = false;
      _show(newest);
    }
  }

  void _show(int n) {
    _revisionRead.start();
    _read(n);
  }

  void _read(int n) {
    final app = AppScope.read(context);
    final org = app.current!.orgId;
    _shown = n;
    _onlineRevision = null;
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
      if (mounted && identical(_files, files)) {
        _revisionRead.succeeded();
        setState(() => _onlineRevision = n);
      }
      return r;
    }, onError: (Object e, StackTrace st) async {
      // Offline: this revision's saved copy, when there is one.
      final s = _saved;
      final found = e is NetworkException && s != null ? await s.cache.read(s.owner, widget.artifactId, revision: n) : null;
      if (found == null || found.revision.summary.number != n) {
        if (mounted && identical(_files, files)) _revisionRead.failed(e);
        Error.throwWithStackTrace(e, st);
      }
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
    // A fast failure can arrive before FutureBuilder subscribes on the next frame.
    _revision!.ignore();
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
    if (n == _shown || _restoring) return;
    if (_offline != null) {
      unawaited(_openSaved(n));
      return;
    }
    setState(() {
      _follow = n == (a.newest?.number ?? a.latestRevision);
      _missing = null;
      _updatedTo = null;
      _restoredTo = null;
      _show(n);
    });
  }

  bool _canRestore(AppState app, Artifact a) {
    final n = _shown;
    if (!app.canWrite || a.meetingId != null || _offline != null || _lookingOffline || _missing != null ||
        n == null || n != _onlineRevision || n >= a.latestRevision || a.revision(n) == null ||
        a.permissions?.restore != true || _lookup.state != ArtifactLookupState.ready ||
        _cache!.isRefreshing(a.id)) {
      return false;
    }
    final failure = _restoreFailure;
    return switch (failure?.error) {
      ApiException(status: 401 || 403) || ApiException(code: artifactsNotEnabled) => false,
      ApiException(status: 404 || 405) => n != failure!.attempt.revision,
      ApiException(code: 'ARTIFACT_STALE_BASE' || 'ARTIFACT_RESTORE_LATEST') => !_needsRestoreRefresh(a),
      _ => true,
    };
  }

  bool _needsRestoreRefresh(Artifact? artifact) => switch (_restoreFailure) {
    (attempt: final attempt, error: ApiException(code: 'ARTIFACT_STALE_BASE' || 'ARTIFACT_RESTORE_LATEST')) =>
      artifact != null && artifact.latestRevision <= attempt.baseRevision,
    _ => false,
  };

  Future<void> _restore(int revision, int visibleBase) async {
    final app = AppScope.read(context);
    final a = _lookup.artifact;
    final cache = _cache;
    final org = app.current?.orgId;
    if (_restoring || _shown != revision || a == null || cache == null || org == null || !_canRestore(app, a)) return;
    final previous = _restoreAttempt;
    // A lost response or failed copy may have already reserved or published a revision using this exact base.
    final attempt = previous?.revision == revision
        ? previous!
        : (revision: revision, baseRevision: visibleBase, key: newTurnId());
    setState(() {
      _restoring = true;
      _restoreAttempt = attempt;
      _restoreFailure = null;
    });
    final client = app.client;
    try {
      final ArtifactRestore result;
      try {
        result = await client.restoreArtifactRevision(org, a.id, revision,
            baseRevision: attempt.baseRevision, idempotencyKey: attempt.key);
      } catch (e) {
        if (e is ApiException && (e.status == 401 || e.status == 403 || e.status == 404 ||
            e.code == 'ARTIFACT_STALE_BASE' || e.code == 'ARTIFACT_RESTORE_LATEST' ||
            e.code == 'ARTIFACT_IDEMPOTENCY_CONFLICT')) {
          _restoreAttempt = null;
        }
        if (mounted) setState(() => _restoreFailure = (attempt: attempt, error: e));
        if (e is ApiException && (e.status == 403 || e.status == 404 ||
            e.code == 'ARTIFACT_STALE_BASE' || e.code == 'ARTIFACT_RESTORE_LATEST')) {
          await _refreshRestore(cache, a.id);
        }
        return;
      }
      ArtifactCache.changed(a.id, result.artifact, revisionChanged: true, source: cache);
      if (!mounted) return;
      _restoreAttempt = null;
      final current = _lookup.artifact;
      if (current == null) return;
      final restored = result.restoredRevision;
      final shown = shownRevision(current, restored).shown;
      _follow = shown == current.latestRevision;
      _missing = null;
      _updatedTo = null;
      _restoredTo = restored;
      _noticeDismissed = false;
      _show(shown);
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  Future<void> _refreshRestore(ArtifactCache cache, String id) async {
    // A read already underway could have started before the conflicting publish.
    if (cache.isRefreshing(id)) await cache.refresh(id);
    await cache.refresh(id);
    final result = cache.lookup(id);
    if (result.state == ArtifactLookupState.ready || result.state == ArtifactLookupState.unavailable) {
      ArtifactCache.changed(id, result.artifact, revisionChanged: true, source: cache);
    }
  }

  String _restoreErrorText(AppLocalizations l, Object error) => switch (error) {
    ApiException(organizationViewer: true) => l.artifactOrgViewer,
    ApiException(readOnlyGrant: true) => l.readOnlyGrant,
    ApiException(status: 401 || 403) => l.artifactRestoreForbidden,
    ApiException(status: 404 || 405) => l.artifactRestoreUnavailable,
    ApiException(code: 'ARTIFACT_STALE_BASE', :final details) => switch (asMap(details?['latest'])['revision']) {
      final int n when n > 0 => l.artifactRestoreStale(n),
      _ => l.artifactRestoreChanged,
    },
    ApiException(code: 'ARTIFACT_RESTORE_LATEST') => l.artifactRestoreAlreadyLatest,
    ApiException(code: 'ARTIFACT_ORG_LIMIT') => l.forkErrorOrgLimit,
    ApiException(code: 'ARTIFACT_IDEMPOTENCY_CONFLICT') => l.artifactRestoreConflict,
    ApiException(code: 'ARTIFACT_RESTORE_COPY_FAILED') => l.forkErrorCopyFailed,
    ApiException(code: artifactsNotEnabled) => l.artifactNotEnabledTitle,
    NetworkException() => errorText(l, error),
    _ => l.artifactRestoreFailed,
  };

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
    // Open session or Fork comes first (mobile-artifacts.md §5.1); a view-only sign-in gets neither.
    final edit = a != null && rev != null && n != null ? artifactEditMenuAction<Object>(l, artifactEditButtonFor(app, a, n), 'edit') : null;
    final fixed = a != null && artifactRowActions(app, a).audienceFixed;
    final note = a?.meetingId != null ? null : !app.canWrite ? l.readOnlyGrant : (fixed ? l.artifactAudienceFixed : null);
    final pick = await showActionMenu<Object>(context, cancel: l.cancel, note: note, actions: [
      ?edit,
      if (a != null && a.meetingId != null && a.originSessionVisible)
        MenuAction('conversation', AppIcons.chatBubbleOutline, l.meetingOpenConversation),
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
      case 'conversation' when a != null:
        await openSessionPage(context, a.originSessionId!, reuseOpen: true);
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
            if (rev != null && rev.uploaded) l.artifactUploadedBy(rev.agentName!) else ?rev?.agentName,
            if (a.sharing case final sharing?)
              artifactAccessLabel(l, sharing.generalAccess.tier, sharing.conversation, AppScope.read(context).current?.orgName)
            else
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
                ..._notices(l, a),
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
              onPressed: _restoring ? null : () => _revisionMenu(a),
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
        ..._notices(l, a),
        Expanded(child: _withMeeting(a, _body(context, l, lookup))),
      ]),
    );
  }

  /// A meeting's notes show with its transcript.
  Widget _withMeeting(Artifact? a, Widget notes) =>
      MeetingNotes(meetingId: a?.meetingId, title: a?.title ?? '', notes: notes, onReadNotes: _readAgain);

  void _readAgain() {
    if (_offline == null && !_lookingOffline) unawaited(_cache?.refresh(widget.artifactId));
  }

  Iterable<Widget> _notices(AppLocalizations l, Artifact? a) sync* {
    if (a != null) {
      final notice = _notice(l, a);
      if (notice != null) yield notice;
    }
    final failure = _restoreFailure;
    if (_offline == null && failure != null && (_shown == failure.attempt.revision || a == null)) {
      final cache = _cache!;
      final readAgain = _lookup.state == ArtifactLookupState.failed || _needsRestoreRefresh(a);
      yield ArtifactNotice(
        text: _restoreErrorText(l, failure.error),
        action: readAgain ? l.tryAgain : null,
        onAction: readAgain && !_restoring ? () => _refreshRestore(cache, widget.artifactId) : null,
      );
    }
  }

  /// The notice bar: an aged-out asked revision, following a new one, or an older one with a newer available.
  Widget? _notice(AppLocalizations l, Artifact a) {
    if (_offline != null) return ArtifactNotice(text: l.artifactOfflineNote, action: l.tryAgain, onAction: _retryOnline);
    final shown = _shown;
    if (_noticeDismissed || shown == null) return null;
    final newest = a.newest?.number ?? a.latestRevision;
    final String text;
    String? action;
    VoidCallback? onAction;
    if (_restoredTo != null) {
      text = l.artifactRestoredTo(_restoredTo!);
    } else if (_missing != null) {
      text = l.artifactRevisionGone(_missing!, shown);
    } else if (_updatedTo != null) {
      text = l.artifactUpdatedTo(_updatedTo!);
    } else if (shown < newest) {
      text = l.artifactNewerAvailable(newest);
      action = l.artifactViewLatest;
      onAction = _restoring ? null : () => _pick(newest, a);
    } else {
      return null;
    }
    return ArtifactNotice(
      text: text,
      action: action,
      onAction: onAction,
      extraAction: action != null && (_restoring || _canRestore(AppScope.of(context), a))
          ? TextButton(
              onPressed: _restoring ? null : () => _restore(shown, newest),
              child: Text(_restoring ? l.artifactRestoring : l.artifactRestoreRevision),
            )
          : null,
      onDismiss: action == null ? () => setState(() {
        _restoredTo = null;
        _noticeDismissed = _shown == newest;
      }) : null,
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
    if (!offline && (_lookingOffline || (lookup.artifact == null && lookup.state == ArtifactLookupState.failed))) {
      return LoadProblemView(_artifactRead);
    }
    final future = _revision;
    final files = _files;
    if (future == null || files == null) return const Center(child: Spinner());
    // A meeting's notes stay in place, as far as they were read, while a newer revision loads.
    final inPlace = lookup.artifact?.meetingId != null && !offline;
    return FutureBuilder<ArtifactRevision>(
      key: ValueKey(inPlace ? null : _shown),
      future: future,
      builder: (context, snap) {
        if (snap.hasError) return LoadProblemView(_revisionRead);
        final rev = snap.data;
        if (rev == null) return const Center(child: Spinner());
        return ArtifactBody(
          key: ValueKey(inPlace ? widget.artifactId : '${widget.artifactId}:${rev.summary.number}'),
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
  const ArtifactNotice({super.key, required this.text, this.action, this.onAction, this.extraAction, this.onDismiss});
  final String text;
  final String? action;
  final VoidCallback? onAction;
  final Widget? extraAction;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final message = [
      Icon(AppIcons.infoOutline, size: 16, color: p.info),
      const SizedBox(width: 8),
      Expanded(child: Text(text, style: TextStyle(fontSize: 13, color: p.ink))),
    ];
    final button = action == null ? null : TextButton(onPressed: onAction, child: Text(action!));
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
        decoration: BoxDecoration(color: p.infoSoft, border: Border(bottom: BorderSide(color: p.hairline))),
        child: extraAction != null ? Column(children: [
          Row(children: message),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Wrap(alignment: WrapAlignment.end, spacing: 8, children: [?button, extraAction!]),
          ),
        ]) : Row(children: [
          ...message,
          ?button,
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
