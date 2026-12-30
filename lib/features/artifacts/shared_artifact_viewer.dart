import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_client.dart';
import '../../core/api/artifact_shares.dart';
import '../../core/api/artifacts.dart';
import '../../core/artifacts/files.dart';
import '../../core/artifacts/risky_download.dart';
import '../../core/artifacts/share_open.dart';
import '../../core/auth/account.dart';
import '../../core/auth/app_state.dart';
import '../../core/share_links.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/icons.dart';
import '../../ui/platform.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../nav.dart';
import 'artifact_body.dart';
import 'artifact_loading.dart';
import 'artifact_open.dart';

/// The API base of the console at [host]: an account's there, else a server the app knows; null for a console the
/// app has never heard of.
String? apiBaseForConsole(AppState app, String host) {
  final h = host.toLowerCase();
  for (final a in app.accounts) {
    if (consoleHostOf(app, a)?.toLowerCase() == h) return a.apiBase;
  }
  for (final e in app.environments) {
    if (e.callbackHost.toLowerCase() == h) return normalizeApiBase(e.apiBase) ?? e.apiBase;
  }
  return null;
}

/// Every console a share link may come from: those of accounts here and of the servers the app knows.
Set<String> shareLinkHosts(AppState app) => {...knownConsoleHosts(app), for (final e in app.environments) e.callbackHost};

/// Opens a share link in the app's share viewer, or in the browser when its console is not one the app knows.
Future<void> openShareLink(BuildContext context, ShareLink link) async {
  final app = AppScope.read(context);
  final base = apiBaseForConsole(app, link.uri.host);
  if (base == null) {
    await launchUrl(link.uri, mode: LaunchMode.externalApplication);
    return;
  }
  await push<void>(context, SharedArtifactViewer(link: link, apiBase: base));
}

/// Opens [uri] in the app when it is a share link of a console the app knows; false when it is not one.
bool openIfShareLink(BuildContext context, Uri uri) {
  final app = AppScope.read(context);
  final link = parseShareLink(uri.toString(), app.currentEnv, hosts: shareLinkHosts(app));
  if (link == null) return false;
  unawaited(openShareLink(context, link));
  return true;
}

/// What a share link shows (`artifacts.md` §8.3, `mobile-artifacts.md` §5.3): the artifact's title and one revision,
/// under a banner drawn by the app saying it is user-generated content and which organization shared it. There is
/// no session, owner, revision menu, Fork or Edit. Files are signed through `/artifact-shares/file`.
class SharedArtifactViewer extends StatefulWidget {
  const SharedArtifactViewer({super.key, required this.link, required this.apiBase, this.opener});
  final ShareLink link;

  /// The API of the link's console.
  final String apiBase;

  /// Tests: reads the link with these readers instead of the app's accounts on that server.
  final ShareOpener? opener;

  @override
  State<SharedArtifactViewer> createState() => _SharedArtifactViewerState();
}

class _SharedArtifactViewerState extends State<SharedArtifactViewer> with LoadRetrying {
  late final ApiClient _anonymous = ApiClient.anonymous(widget.apiBase);
  final List<ApiClient> _owned = [];
  ShareOpener? _opener;
  Future<ShareOpened>? _opened;
  ShareOpened? _result;
  ArtifactFiles? _files;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_opener != null) return;
    _opener = widget.opener ?? _openerOf(AppScope.read(context));
    _open();
  }

  /// The link's server's accounts, the open one first.
  ShareOpener _openerOf(AppState app) {
    final on = [for (final a in app.accounts) if (a.apiBase == widget.apiBase) a]
      ..sort((x, y) => (x.id == app.current?.id ? 0 : 1).compareTo(y.id == app.current?.id ? 0 : 1));
    final readers = <ShareReader>[];
    for (final a in on) {
      final c = app.clientFor(a);
      if (c == null) continue;
      if (c.owned) _owned.add(c.client);
      readers.add(ShareReader(c.client, accountId: a.id));
    }
    return ShareOpener(anonymous: _anonymous, accounts: readers);
  }

  void _open() {
    loading.start();
    read();
  }

  @override
  void read() {
    _files?.dispose();
    _files = null;
    _result = null;
    _opened = _opener!.open(widget.link.token).then((r) {
      if (!mounted) return r;
      final a = r.artifact;
      final reader = r.reader;
      if (r.problem == ShareProblem.failed) {
        loading.failed(r.error ?? const FormatException());
      } else {
        loading.succeeded();
      }
      setState(() {
        _result = r;
        if (a != null && reader != null) {
          final n = a.revision.summary.number;
          _files = ArtifactFiles.signedBy(
            RevisionSigner(
              (path) => _sign(reader, path, n),
              batch: (paths) => reader.client.signSharedArtifactFiles(widget.link.token, paths, revision: n),
            ),
            artifactId: a.artifactId,
            revision: n,
          )..manifest(a.revision.files);
        }
      });
      return r;
    });
  }

  /// A file of the revision read; a `latest` link that moved on since reads the link again rather than mix revisions.
  Future<ArtifactFileUrl> _sign(ShareReader reader, String path, int revision) async {
    try {
      return await reader.client.sharedArtifactFileUrl(widget.link.token, path, revision: revision);
    } on ApiException catch (e) {
      if (e.code == artifactShareRevisionChanged && mounted) scheduleMicrotask(() => mounted ? setState(_open) : null);
      rethrow;
    }
  }

  @override
  void dispose() {
    _files?.dispose();
    _anonymous.close();
    for (final c in _owned) {
      c.close();
    }
    super.dispose();
  }

  Future<void> _openInBrowser({bool inApp = false}) =>
      launchUrl(widget.link.uri, mode: inApp && isIOS ? LaunchMode.inAppBrowserView : LaunchMode.externalApplication);

  Future<void> _copy() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    await Clipboard.setData(ClipboardData(text: widget.link.uri.toString()));
    messenger?.showSnackBar(SnackBar(content: Text(l.copied)));
  }

  Future<void> _download(SharedArtifact a) async {
    final files = _files;
    final entry = a.revision.entryFile;
    final docx = artifactPreviewRender(a.revision.render) == ArtifactRender.docx;
    if (files != null) {
      // What is saved: a document alone, else every file of the revision.
      final risky = riskyFiles(docx ? [?entry?.path] : [for (final f in a.revision.files) f.path]);
      if (risky.isNotEmpty) {
        final go = await confirmRiskyDownload(context, risky, organization: a.organization);
        // A link that moved on meanwhile shows another revision, which has its own files to ask about.
        if (!go || !mounted || !identical(files, _files)) return;
      }
    }
    if (docx) {
      if (files != null && entry != null) await downloadArtifactFile(context, files, entry);
      return;
    }
    if (files == null) return _openInBrowser();
    if (a.revision.files.length > 1) {
      return downloadArtifactZip(context, files, a.revision.files, title: a.title, inBrowser: _openInBrowser);
    }
    if (entry == null) return _openInBrowser();
    await downloadArtifactFile(context, files, entry);
  }

  Future<void> _more() async {
    final l = AppLocalizations.of(context);
    final a = _result?.artifact;
    final multi = (a?.revision.files.length ?? 1) > 1;
    final docx = a != null && artifactPreviewRender(a.revision.render) == ArtifactRender.docx;
    final pick = await showActionMenu<String>(context, cancel: l.cancel, actions: [
      if (a != null) MenuAction('download', AppIcons.download, l.artifactDownload),
      if (a != null && multi && !docx) MenuAction('downloadInBrowser', AppIcons.openInNew, l.artifactDownloadInBrowser),
      if (!docx) MenuAction('browser', AppIcons.openInNew, l.artifactOpenInBrowser),
      MenuAction('copy', AppIcons.link, l.copyLink),
    ]);
    if (!mounted) return;
    switch (pick) {
      case 'download' when a != null:
        await _download(a);
      case 'downloadInBrowser' || 'browser':
        await _openInBrowser();
      case 'copy':
        await _copy();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final a = _result?.artifact;
    final n = a?.revision.summary.number;
    final title = a == null ? l.sharedArtifactTitle : (a.title.isEmpty ? l.untitled : a.title);
    final sub = a == null ? null : (a.isLatest ? l.sharedLatestRevision(n!) : l.artifactRevisionLong(n!));
    return Scaffold(
      appBar: AppBar(
        titleSpacing: navTitleSpacing(context),
        title: Column(crossAxisAlignment: navTitleAlign, children: [
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          if (sub != null) ...[
            const SizedBox(height: 2),
            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: mono(context, size: 12)),
          ],
        ]),
        actions: [
          IconButton(tooltip: l.moreActions, onPressed: _more, icon: Icon(AppIcons.moreVert)),
          const SizedBox(width: 4),
        ],
      ),
      body: FutureBuilder<ShareOpened>(
        future: _opened,
        builder: (context, snap) {
          final r = _result;
          if (r == null) return const Center(child: Spinner());
          final shared = r.artifact;
          final files = _files;
          if (shared == null || files == null) return _problem(l, r.problem ?? ShareProblem.failed);
          final entry = shared.revision.entryFile;
          final office = entry != null && officeFormat(entry.mediaType, entry.path) != null;
          return Column(children: [
            UgcBanner(organization: shared.organization),
            Expanded(
              child: ArtifactBody(
                key: ValueKey('${shared.artifactId}:${shared.revision.summary.number}'),
                revision: shared.revision,
                files: files,
                title: shared.title,
                hostPlan: () => webHostPlanFor(widget.link.origin, _anonymous),
                onDownload: () => _download(shared),
                onOpenInBrowser: _openInBrowser,
                onOpenPage: () => _openInBrowser(inApp: true),
                onSystemPreview: isApple && office && artifactPreviewRender(shared.revision.render) == ArtifactRender.web
                    ? () => openArtifactInSystemPreview(context, files, title: shared.title, known: entry)
                    : null,
              ),
            ),
          ]);
        },
      ),
    );
  }

  Widget _problem(AppLocalizations l, ShareProblem p) {
    if (p == ShareProblem.failed) return LoadProblemView(loading, unknownTitle: l.sharedFailedTitle);
    final (icon, title, body) = switch (p) {
      ShareProblem.notEnabled => (AppIcons.block, l.artifactNotEnabledTitle, l.sharedNotEnabledBody),
      ShareProblem.revoked => (AppIcons.linkOff, l.sharedRevokedTitle, l.sharedRevokedBody),
      ShareProblem.notFound => (AppIcons.linkOff, l.sharedNotFoundTitle, l.sharedNotFoundBody),
      ShareProblem.membersOnly => (AppIcons.lockOutline, l.sharedMembersOnlyTitle, l.sharedMembersOnlyBody),
      ShareProblem.signIn => (AppIcons.lockOutline, l.sharedMembersOnlyTitle, l.sharedSignInBody),
      ShareProblem.failed => (AppIcons.cloudOff, l.sharedFailedTitle, null),
    };
    final browser = p == ShareProblem.membersOnly || p == ShareProblem.signIn;
    return StateView(
      icon: icon,
      title: title,
      body: body,
      actionLabel: browser ? l.artifactOpenInBrowser : null,
      onAction: browser ? _openInBrowser : null,
    );
  }
}

const _riskyShown = 5;

/// Names the files of a share link that can run or unpack something, their type and who they come from, before they
/// are saved (artifacts.md §8.5, the console's `RiskyDownloadDialog`); true to save them anyway.
Future<bool> confirmRiskyDownload(BuildContext context, List<RiskyFile> files, {required String organization}) async {
  final l = AppLocalizations.of(context);
  final more = files.length - _riskyShown;
  final body = [
    l.sharedRiskyLead(files.length),
    [
      // Isolated, so a name written right to left can't reorder the type after it.
      for (final f in files.take(_riskyShown)) l.sharedRiskyFile('\u2068${f.name}\u2069', f.kind.name, f.extension),
      if (more > 0) l.sharedRiskyMore(more),
    ].join('\n'),
    organization.isEmpty ? l.sharedRiskyOriginUnknown : l.sharedRiskyOrigin(organization),
  ].join('\n\n');
  return await confirmDialog(context,
          title: l.sharedRiskyTitle, body: body, cancel: l.cancel, confirm: l.sharedRiskyConfirm) ??
      false;
}

/// The banner over a shared artifact (artifacts.md §5.5, `mobile-artifacts.md` §8): drawn by the app, never by the
/// page, so content in the web view can't hide or imitate it.
class UgcBanner extends StatelessWidget {
  const UgcBanner({super.key, required this.organization});
  final String organization;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final head = organization.isEmpty ? l.sharedUgc : '${l.sharedUgc} · $organization';
    return Semantics(
      container: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        decoration: BoxDecoration(color: p.pausedSoft, border: Border(bottom: BorderSide(color: p.hairline))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(AppIcons.warningAmberRounded, size: 16, color: p.paused),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(head,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.ink)),
              const SizedBox(height: 2),
              Text(l.sharedUgcBody, style: TextStyle(fontSize: 12, color: p.secondary, height: 1.35)),
            ]),
          ),
        ]),
      ),
    );
  }
}
