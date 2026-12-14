import 'package:flutter/material.dart';

import '../../core/api/artifacts.dart';
import '../../core/artifacts/cache.dart';
import '../../core/auth/app_state.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/icons.dart';
import '../../ui/platform.dart';
import '../../ui/theme.dart';
import '../files/file_kind.dart';
import 'artifact_open.dart';

/// What a card says about its revision once the artifact has been read (artifacts.md §11.1, §11.6).
enum ArtifactCardState { loading, latest, newer, agedOut, unavailable, notEnabled, failed }

/// The card state for [marker] given what is known about its artifact and whether the deployment offers artifacts.
ArtifactCardState artifactCardState(ArtifactMarker marker, ArtifactLookup lookup, {bool? enabled}) {
  if (enabled == false || lookup.state == ArtifactLookupState.notEnabled) return ArtifactCardState.notEnabled;
  if (lookup.state == ArtifactLookupState.unavailable) return ArtifactCardState.unavailable;
  final a = lookup.artifact;
  if (a == null) {
    return lookup.state == ArtifactLookupState.failed ? ArtifactCardState.failed : ArtifactCardState.loading;
  }
  // A list read carries only its latest revision; the full list says whether this one is still kept.
  if (a.revisions != null && a.revision(marker.revision) == null) return ArtifactCardState.agedOut;
  return a.latestRevision > marker.revision ? ArtifactCardState.newer : ArtifactCardState.latest;
}

IconData artifactKindIcon(ArtifactKind? kind) => switch (kind) {
      ArtifactKind.page => AppIcons.webAsset,
      ArtifactKind.document => AppIcons.articleOutlined,
      ArtifactKind.slides => AppIcons.slideshowOutlined,
      ArtifactKind.spreadsheet => AppIcons.tableChartOutlined,
      ArtifactKind.image => AppIcons.imageOutlined,
      ArtifactKind.pdf => AppIcons.pictureAsPdfOutlined,
      ArtifactKind.code => AppIcons.code,
      _ => AppIcons.insertDriveFileOutlined,
    };

String artifactKindLabel(AppLocalizations l, ArtifactKind kind) => switch (kind) {
      ArtifactKind.page => l.artifactKindPage,
      ArtifactKind.document => l.artifactKindDocument,
      ArtifactKind.slides => l.artifactKindSlides,
      ArtifactKind.spreadsheet => l.artifactKindSpreadsheet,
      ArtifactKind.image => l.artifactKindImage,
      ArtifactKind.pdf => l.artifactKindPdf,
      ArtifactKind.code => l.artifactKindCode,
      ArtifactKind.other => l.artifactKindOther,
    };

/// The card a publication leaves in a conversation, pinned to its revision: type icon, title, `r<n>`, size and a
/// state line (latest / newer revision available / no longer kept / unavailable). Tap opens the viewer; a long
/// press (a right-click on the Mac) offers Download and the console link.
class ArtifactCard extends StatefulWidget {
  const ArtifactCard({super.key, required this.marker, this.sessionId, this.onOpen});
  final ArtifactMarker marker;

  /// The session whose cards share one read per artifact.
  final String? sessionId;

  /// Opens the viewer; default a page of its own.
  final VoidCallback? onOpen;

  @override
  State<ArtifactCard> createState() => _ArtifactCardState();
}

class _ArtifactCardState extends State<ArtifactCard> {
  ArtifactCache? _cache;
  bool? _enabled;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = AppScope.read(context);
    final org = app.current?.orgId;
    if (org == null) return;
    final cache = ArtifactCache.of(app.client, org, widget.sessionId);
    if (!identical(cache, _cache)) {
      _cache?.removeListener(_changed);
      _cache = cache..addListener(_changed);
    }
    _enabled = ArtifactsAvailability.known(app.client.apiBase);
    if (_enabled == null) {
      ArtifactsAvailability.of(app.client).then((v) {
        if (mounted) setState(() => _enabled = v);
      });
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _cache?.removeListener(_changed);
    super.dispose();
  }

  void _open() {
    final open = widget.onOpen;
    if (open != null) return open();
    openArtifact(context, widget.marker.artifactId,
        revision: widget.marker.revision, sessionId: widget.sessionId, title: widget.marker.title);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final m = widget.marker;
    // Nothing is read on a deployment without artifacts (or before that is known).
    final lookup = _enabled == true
        ? _cache?.lookup(m.artifactId, minRevision: m.revision) ?? const ArtifactLookup(ArtifactLookupState.loading)
        : const ArtifactLookup(ArtifactLookupState.loading);
    final state = artifactCardState(m, lookup, enabled: _enabled);
    final a = lookup.artifact;
    final rev = a?.revision(m.revision);
    final title = (a?.title.isNotEmpty ?? false) ? a!.title : m.title;
    final kind = rev?.kind;
    final usable = state != ArtifactCardState.unavailable && state != ArtifactCardState.notEnabled;
    final meta = [
      l.artifactRevisionShort(m.revision),
      if (rev != null) formatBytes(rev.totalBytes),
      if (rev != null && rev.fileCount > 1) l.artifactFileCount(rev.fileCount),
    ].join(' · ');
    final (String? line, IconData? lineIcon) = switch (state) {
      ArtifactCardState.latest => (l.artifactStateLatest, null),
      ArtifactCardState.newer => (l.artifactStateNewer(a!.latestRevision), AppIcons.arrowUpward),
      ArtifactCardState.agedOut => (l.artifactStateAgedOut, AppIcons.history),
      ArtifactCardState.unavailable => (l.artifactStateUnavailable, AppIcons.block),
      ArtifactCardState.notEnabled => (l.artifactStateNotEnabled, AppIcons.block),
      ArtifactCardState.failed => (l.artifactStateFailed, AppIcons.cloudOff),
      ArtifactCardState.loading => (null, null),
    };
    final emphasized = state == ArtifactCardState.newer || state == ArtifactCardState.agedOut;
    void menu() => showArtifactCardMenu(context, m,
        canDownload: state != ArtifactCardState.agedOut, artifact: state == ArtifactCardState.failed ? null : a);
    return Semantics(
      button: usable,
      label: l.artifactCardLabel(title),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Material(
          color: p.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: p.border)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: usable ? _open : null,
            onLongPress: usable ? menu : null,
            onSecondaryTap: usable && isMacOS ? menu : null,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Row(children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: p.sunken,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: p.hairline),
                  ),
                  child: Icon(
                    usable ? artifactKindIcon(kind) : AppIcons.visibilityOffOutlined,
                    size: 18,
                    color: p.secondary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    // A card embedded in a task result has less room. Let
                    // the revision move below the title before it overflows.
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(alignment: WrapAlignment.spaceBetween, spacing: 8, children: [
                        Text(title.isEmpty ? l.untitled : title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.ink)),
                        Text(meta, style: mono(context, size: 12)),
                      ]),
                    ),
                    const SizedBox(height: 2),
                    Row(children: [
                      if (lineIcon != null) ...[
                        Icon(lineIcon, size: 12, color: p.secondary),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          [if (kind != null && usable) artifactKindLabel(l, kind), ?line].join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: emphasized ? p.secondary : p.tertiary,
                            fontWeight: emphasized ? FontWeight.w500 : FontWeight.w400,
                          ),
                        ),
                      ),
                    ]),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
