import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/artifacts.dart';
import '../../core/api/models.dart';
import '../../core/artifacts/cache.dart';
import '../../core/artifacts/cellular.dart';
import '../../core/artifacts/files.dart';
import '../../core/artifacts/web_host_native.dart';
import '../../core/artifacts/zip.dart';
import '../../core/auth/account.dart';
import '../../core/auth/app_state.dart';
import '../../core/console_links.dart';
import '../../core/share_links.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/icons.dart';
import '../../ui/platform.dart';
import '../files/file_kind.dart';
import '../desktop/session_panel.dart';
import '../nav.dart';
import 'artifact_share_sheet.dart';
import 'artifact_viewer.dart';
import 'folder_share_link.dart';
import 'shared_artifact_viewer.dart';

/// Opens an artifact's viewer: a page of its own (full screen on a phone, a panel over the window on the Mac).
/// [revision] null opens the latest; [sessionId] is the session whose cards share what the viewer reads.
/// On the Mac beside a conversation it opens opposite the card (artifacts.md §11.2): a card in the conversation in
/// the side panel's Artifacts tab, one in the panel (a task's thread) in the conversation's column.
Future<void> openArtifact(BuildContext context, String artifactId,
    {int? revision, String? sessionId, String? title}) async {
  final panel = SessionPanelScope.maybeOf(context);
  if (panel != null && panel.artifactsEnabled) {
    final app = AppScope.read(context);
    if (!SessionPanelScope.isInPanel(context)) {
      return panel.showArtifact(artifactId: artifactId, revision: revision, title: title, app: app);
    }
    final beside = ArtifactViewer(artifactId: artifactId, revision: revision, sessionId: sessionId, title: title);
    if (panel.showBeside(beside, app)) return;
  }
  push<void>(context, ArtifactViewer(artifactId: artifactId, revision: revision, sessionId: sessionId, title: title));
}

/// The console host an account's links use: the console a QR sign-in recorded, else its server's callback host.
String? consoleHostOf(AppState app, Account a) {
  final origin = a.consoleOrigin == null ? null : Uri.tryParse(a.consoleOrigin!);
  if (origin != null && origin.host.isNotEmpty) return origin.host;
  return app.envOf(a)?.callbackHost;
}

/// Every console host an account here signs in through, for recognizing links.
Set<String> knownConsoleHosts(AppState app) => {
      for (final a in app.accounts) ?consoleHostOf(app, a),
    };

/// The account here that is the organization a link's [slug] names on the console [host]; null when none is
/// signed in. `-` names the open one.
Future<Account?> accountForSlug(AppState app, String host, String slug) async {
  final cur = app.current;
  if (cur == null) return null;
  bool onHost(Account a) => consoleHostOf(app, a)?.toLowerCase() == host.toLowerCase();
  if (slug == '-') return onHost(cur) ? cur : null;
  if (onHost(cur) && await currentOrgSlug(app) == slug) return cur;
  final Map<String, List<Org>?> orgs;
  try {
    orgs = await app.memberOrgs();
  } catch (_) {
    return null;
  }
  for (final a in app.accounts) {
    if (!onHost(a)) continue;
    final match = orgs[a.apiBase]?.any((o) => o.id == a.orgId && o.slug == slug) ?? false;
    if (match) return a;
  }
  return null;
}

/// A console artifact link: the viewer when its organization is signed in here (switching to it first, as a
/// notification does), else the browser.
Future<void> openArtifactLink(BuildContext context, ArtifactLink link) async {
  final app = AppScope.read(context);
  final host = link.uri?.host ?? app.currentEnv.callbackHost;
  final account = await accountForSlug(app, host, link.slug);
  if (!context.mounted) return;
  var target = context;
  if (account != null && account.id != app.current?.id) {
    // Pages of the other organization would stay under the new one: go back to the shell first.
    final nav = Navigator.of(context, rootNavigator: true)..popUntil((r) => r.isFirst);
    if (!await app.showOrg(account.orgId) || !nav.mounted) return;
    target = nav.context;
  }
  // A deployment without artifacts: the console says so better than the app can.
  if (account == null || !await ArtifactsAvailability.of(app.client)) {
    final u = link.uri;
    if (u != null) await launchUrl(u, mode: LaunchMode.externalApplication);
    return;
  }
  if (!target.mounted) return;
  await openArtifact(target, link.artifactId, revision: link.revision);
}

/// Routes [uri] when it is an artifact or share link of a console here; false for other links.
bool openIfArtifactLink(BuildContext context, Uri uri, {String? raw}) {
  final app = AppScope.read(context);
  if (openIfFolderShareLink(context, raw ?? uri.toString())) return true;
  if (app.current == null) return false;
  if (openIfShareLink(context, uri)) return true;
  final link = parseArtifactLink(uri.toString(), app.currentEnv, hosts: knownConsoleHosts(app));
  if (link == null || ArtifactsAvailability.known(app.client.apiBase) == false) return false;
  unawaited(openArtifactLink(context, link));
  return true;
}

/// The console page of the artifact in the open organization; null when the console isn't known.
Future<Uri?> artifactPage(AppState app, String artifactId, {int? revision}) async =>
    artifactConsoleLink(app, await currentOrgSlug(app), artifactId, revision: revision);

/// The Mac keeps the console's Office preview. Phones render DOCX locally.
ArtifactRender artifactPreviewRender(ArtifactRender render) =>
    isMacOS && render == ArtifactRender.docx ? ArtifactRender.web : render;

/// Opens the console page in the browser; [inApp] uses Safari View Controller on iOS (§4.9, pages where the web view
/// is off in this build).
Future<void> openArtifactInBrowser(BuildContext context, String artifactId, {int? revision, bool inApp = false}) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final link = await artifactPage(AppScope.read(context), artifactId, revision: revision);
  if (link == null) {
    messenger?.showSnackBar(SnackBar(content: Text(l.artifactNoConsole)));
    return;
  }
  await launchUrl(link, mode: inApp && isIOS ? LaunchMode.inAppBrowserView : LaunchMode.externalApplication);
}

/// Copies the console link of a revision.
Future<void> copyArtifactLink(BuildContext context, String artifactId, {int? revision}) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final link = await artifactPage(AppScope.read(context), artifactId, revision: revision);
  if (link == null) {
    messenger?.showSnackBar(SnackBar(content: Text(l.artifactNoConsole)));
    return;
  }
  await Clipboard.setData(ClipboardData(text: link.toString()));
  messenger?.showSnackBar(SnackBar(content: Text(l.copied)));
}

/// Downloads a revision to the share sheet. Mobile DOCX exports the entry file; other multi-file revisions
/// are zipped here, named after [title].
Future<void> downloadArtifact(BuildContext context, String artifactId, int revision, {String title = ''}) async {
  final app = AppScope.read(context);
  final l = AppLocalizations.of(context);
  final org = app.current?.orgId;
  if (org == null) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final box = context.findRenderObject() as RenderBox?;
  final origin = box == null || !box.hasSize ? null : box.localToGlobal(Offset.zero) & box.size;
  final ArtifactRevision rev;
  try {
    rev = await app.client.artifactRevision(org, artifactId, revision);
  } catch (_) {
    messenger?.showSnackBar(SnackBar(content: Text(l.artifactDownloadFailed)));
    return;
  }
  if (!context.mounted) return;
  final entry = rev.entryFile;
  if (rev.files.length <= 1 && entry == null) return;
  final files = ArtifactFiles(client: app.client, orgId: org, artifactId: artifactId, revision: revision)
    ..manifest(rev.files);
  try {
    if (entry != null && artifactPreviewRender(rev.render) == ArtifactRender.docx) {
      await downloadArtifactFile(context, files, entry, origin: origin);
    } else if (rev.files.length > 1) {
      await downloadArtifactZip(context, files, rev.files,
          title: title, origin: origin, inBrowser: () => openArtifactInBrowser(context, artifactId, revision: revision));
    } else {
      await downloadArtifactFile(context, files, entry!, origin: origin);
    }
  } finally {
    await files.dispose();
  }
}

/// Downloads one file of [files]' revision to a temporary file and hands it to the system share sheet; the caller
/// disposes [files], which deletes the copy.
Future<void> downloadArtifactFile(BuildContext context, ArtifactFiles files, ArtifactFile entry, {Rect? origin}) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (origin == null) {
    final box = context.findRenderObject() as RenderBox?;
    origin = box == null || !box.hasSize ? null : box.localToGlobal(Offset.zero) & box.size;
  }
  if (await CellularAsk.shouldAsk(entry.bytes)) {
    if (!context.mounted) return;
    final ok = await confirmDialog(
      context,
      title: l.artifactCellularDownloadTitle(formatBytes(entry.bytes)),
      body: l.artifactCellularDownloadBody,
      cancel: l.cancel,
      confirm: l.artifactDownload,
    );
    if (ok != true || !context.mounted) return;
  }
  if (!context.mounted) return;
  try {
    final file = await _withProgress(context, (cancel) => files.download(entry.path, cancel: cancel));
    if (file == null) return;
    await SharePlus.instance.share(ShareParams(
      files: [XFile(file.path, mimeType: bareMediaType(entry.mediaType), name: artifactFileName(entry.path))],
      sharePositionOrigin: origin,
    ));
    await files.discard(file);
  } on DownloadCancelled {
    // Stopped by the person.
  } catch (_) {
    messenger?.showSnackBar(SnackBar(content: Text(l.artifactDownloadFailed)));
  }
}

/// Downloads a multi-file revision as one zip built on the device (mobile-artifacts.md §4.8, phase 4): each file is
/// fetched, checked against the manifest's sha256 and zipped under its manifest path into a temporary file named
/// after [title], which goes to the system share sheet as a single file does and is deleted afterwards. A revision
/// past the limit is refused, offering [inBrowser].
Future<void> downloadArtifactZip(
  BuildContext context,
  ArtifactFiles files,
  List<ArtifactFile> manifest, {
  required String title,
  Rect? origin,
  Future<void> Function()? inBrowser,
}) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (origin == null) {
    final box = context.findRenderObject() as RenderBox?;
    origin = box == null || !box.hasSize ? null : box.localToGlobal(Offset.zero) & box.size;
  }
  final total = artifactManifestBytes(manifest);
  if (manifest.length > artifactMaxFiles || total > artifactMaxBytes) {
    final body = l.artifactZipTooLargeBody(manifest.length, formatBytes(total), artifactMaxFiles, formatBytes(artifactMaxBytes));
    if (inBrowser == null) {
      await noticeDialog(context, title: l.artifactZipTooLargeTitle, body: body, close: l.close);
      return;
    }
    final go = await confirmDialog(context,
        title: l.artifactZipTooLargeTitle, body: body, cancel: l.cancel, confirm: l.artifactDownloadInBrowser);
    if (go == true) await inBrowser();
    return;
  }
  if (await CellularAsk.shouldAsk(total)) {
    if (!context.mounted) return;
    final ok = await confirmDialog(
      context,
      title: l.artifactCellularDownloadTitle(formatBytes(total)),
      body: l.artifactCellularDownloadBody,
      cancel: l.cancel,
      confirm: l.artifactDownload,
    );
    if (ok != true) return;
  }
  if (!context.mounted) return;
  // Left to the garbage collector: the dialog may still listen while it animates out.
  final progress = ValueNotifier(ArtifactZipProgress(
      phase: ArtifactZipPhase.downloading, filesDone: 0, filesTotal: manifest.length, bytesDone: 0, bytesTotal: total));
  File? zip;
  try {
    zip = await _withProgress(
      context,
      (cancel) => zipArtifactRevision(files, manifest,
          title: title, cancel: cancel, onProgress: (p) => progress.value = p),
      content: (_) => ArtifactZipProgressView(progress: progress),
    );
    if (zip == null) return;
    await SharePlus.instance.share(ShareParams(
      files: [XFile(zip.path, mimeType: 'application/zip', name: artifactZipName(title))],
      sharePositionOrigin: origin,
    ));
  } on DownloadCancelled {
    // Stopped by the person.
  } on ArtifactFileMismatch {
    messenger?.showSnackBar(SnackBar(content: Text(l.artifactZipMismatch)));
  } catch (_) {
    messenger?.showSnackBar(SnackBar(content: Text(l.artifactDownloadFailed)));
  } finally {
    if (zip != null) await discardArtifactZip(zip);
  }
}

/// A zip download's progress: files done of the total and bytes fetched, then the zipping.
class ArtifactZipProgressView extends StatelessWidget {
  const ArtifactZipProgressView({super.key, required this.progress});
  final ValueListenable<ArtifactZipProgress> progress;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return ValueListenableBuilder<ArtifactZipProgress>(
      valueListenable: progress,
      builder: (context, p, _) {
        final zipping = p.phase == ArtifactZipPhase.zipping;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(zipping
                ? l.artifactZipZipping(p.filesDone, p.filesTotal)
                : l.artifactZipDownloading(p.filesDone, p.filesTotal)),
            const SizedBox(height: 16),
            LinearProgressIndicator(value: p.fraction),
            const SizedBox(height: 8),
            Text(
              l.artifactZipBytes(formatBytes(p.bytesDone), formatBytes(p.bytesTotal)),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        );
      },
    );
  }
}

/// Android (mobile-artifacts.md §4.6): hands a revision's entry to an app the person picks, after saying the file
/// leaves the app. The copy lives in the hand-off folder and goes when [files] is disposed (the viewer closes).
Future<void> openArtifactWithApp(BuildContext context, ArtifactFiles files, {ArtifactFile? known}) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final driver = ArtifactHostDriver.instance;
  final found = known ?? await _entryOf(context, files);
  if (found == null || !context.mounted) return;
  final ArtifactFile entry = found;
  final ok = await confirmDialog(
    context,
    title: l.artifactOpenWithTitle,
    body: l.artifactOpenWithBody,
    cancel: l.cancel,
    confirm: l.artifactOpenWithConfirm,
  );
  if (ok != true || !context.mounted) return;
  if (await CellularAsk.shouldAsk(entry.bytes)) {
    if (!context.mounted) return;
    final go = await confirmDialog(
      context,
      title: l.artifactCellularDownloadTitle(formatBytes(entry.bytes)),
      body: l.artifactCellularDownloadBody,
      cancel: l.cancel,
      confirm: l.artifactDownload,
    );
    if (go != true || !context.mounted) return;
  }
  final dir = await driver.handOffDir();
  if (dir == null || !context.mounted) return;
  try {
    final file = await _withProgress(context, (cancel) => files.download(entry.path, cancel: cancel, into: dir));
    if (file == null) return;
    if (!await driver.openWith(file, bareMediaType(entry.mediaType))) {
      await files.discard(file);
      messenger?.showSnackBar(SnackBar(content: Text(l.artifactOpenWithFailed)));
    }
  } on DownloadCancelled {
    // Stopped by the person.
  } catch (_) {
    messenger?.showSnackBar(SnackBar(content: Text(l.artifactDownloadFailed)));
  }
}

/// iOS and the Mac (mobile-artifacts.md §4.6): shows a revision's entry in QuickLook. The whole file is downloaded to a
/// temporary file (complete file protection on iOS) and deleted when the preview closes.
Future<void> openArtifactInSystemPreview(BuildContext context, ArtifactFiles files,
    {String? title, ArtifactFile? known}) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final found = known ?? await _entryOf(context, files);
  if (found == null || !context.mounted) return;
  final ArtifactFile entry = found;
  if (await CellularAsk.shouldAsk(entry.bytes)) {
    if (!context.mounted) return;
    final go = await confirmDialog(
      context,
      title: l.artifactCellularDownloadTitle(formatBytes(entry.bytes)),
      body: l.artifactCellularDownloadBody,
      cancel: l.cancel,
      confirm: l.artifactCellularLoad,
    );
    if (go != true) return;
  }
  if (!context.mounted) return;
  File? file;
  try {
    file = await _withProgress(context, (cancel) => files.download(entry.path, cancel: cancel));
    if (file == null) return;
    if (!await ArtifactHostDriver.instance.quickLook(file, title: title)) {
      messenger?.showSnackBar(SnackBar(content: Text(l.artifactPreviewFailed)));
    }
  } on DownloadCancelled {
    // Stopped by the person.
  } catch (_) {
    messenger?.showSnackBar(SnackBar(content: Text(l.artifactDownloadFailed)));
  } finally {
    if (file != null) await files.discard(file);
  }
}

/// The entry file of [files]' revision, read from the organization's routes; null (having said so) when it can't be.
Future<ArtifactFile?> _entryOf(BuildContext context, ArtifactFiles files) async {
  final app = AppScope.read(context);
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final org = files.orgId;
  try {
    if (org == null) throw StateError('no organization');
    return (await app.client.artifactRevision(org, files.artifactId, files.revision)).entryFile;
  } catch (_) {
    messenger?.showSnackBar(SnackBar(content: Text(l.artifactDownloadFailed)));
    return null;
  }
}

/// Runs a download under a small "Downloading…" dialog with Cancel, or [content] in place of its spinner; null when
/// cancelled.
Future<File?> _withProgress(BuildContext context, Future<File> Function(Future<void> cancel) run,
    {WidgetBuilder? content}) async {
  final l = AppLocalizations.of(context);
  final cancel = Completer<void>();
  final nav = Navigator.of(context, rootNavigator: true);
  var open = true;
  unawaited(showDialog<void>(
    context: context,
    barrierDismissible: false,
    useRootNavigator: true,
    builder: (c) => AlertDialog(
      content: content?.call(c) ??
          Row(children: [
            const SizedBox(width: 22, height: 22, child: Spinner(strokeWidth: 2)),
            const SizedBox(width: 16),
            Expanded(child: Text(l.artifactDownloading)),
          ]),
      actions: [
        TextButton(
          onPressed: () {
            if (!cancel.isCompleted) cancel.complete();
          },
          child: Text(l.cancel),
        ),
      ],
    ),
  ).whenComplete(() => open = false));
  try {
    return await run(cancel.future);
  } on DownloadCancelled {
    return null;
  } finally {
    if (open && nav.mounted) nav.pop();
  }
}

/// A card's long-press menu (a right-click on the Mac), with links and the permitted revision actions.
Future<void> showArtifactCardMenu(BuildContext context, ArtifactMarker marker,
    {required bool canDownload, Artifact? artifact}) async {
  final l = AppLocalizations.of(context);
  final canShare = canDownload && artifact != null && artifactShareOffered(AppScope.read(context), artifact);
  final summary = artifact?.revision(shownRevision(artifact, marker.revision).shown);
  final docx = summary != null && artifactPreviewRender(summary.render) == ArtifactRender.docx;
  Haptics.medium();
  final pick = await showActionMenu<String>(context, cancel: l.cancel, actions: [
    if (canShare) MenuAction('share', AppIcons.iosShare, l.artifactShare),
    if (canDownload) MenuAction('download', AppIcons.download, l.artifactDownload),
    MenuAction('copy', AppIcons.link, l.copyLink),
    if (!docx) MenuAction('browser', AppIcons.openInNew, l.artifactOpenInBrowser),
  ]);
  if (!context.mounted) return;
  switch (pick) {
    case 'share' when artifact != null:
      await showArtifactShareSheet(context,
          artifact: artifact, revision: marker.revision, newest: marker.revision >= artifact.latestRevision);
    case 'download':
      await downloadArtifact(context, marker.artifactId, marker.revision, title: artifact?.title ?? marker.title);
    case 'copy':
      await copyArtifactLink(context, marker.artifactId, revision: marker.revision);
    case 'browser':
      await openArtifactInBrowser(context, marker.artifactId, revision: marker.revision);
  }
}
