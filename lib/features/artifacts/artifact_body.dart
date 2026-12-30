import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_client.dart';
import '../../core/api/artifacts.dart';
import '../../core/artifacts/cache.dart';
import '../../core/artifacts/cellular.dart';
import '../../core/artifacts/delimited.dart';
import '../../core/artifacts/files.dart';
import '../../core/artifacts/web_host.dart';
import '../../core/artifacts/web_host_native.dart';
import '../../core/auth/app_state.dart';
import '../../core/console_links.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/icons.dart';
import '../../ui/markdown_syntax.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../files/code_view.dart';
import '../files/file_kind.dart';
import '../files/file_view_screen.dart' show MiniToggle, documentMarkdownStyle;
import 'artifact_card.dart';
import 'artifact_docx.dart';
import 'artifact_loading.dart';
import 'artifact_open.dart';
import 'artifact_table.dart';
import 'artifact_web_view.dart';

/// The body of one revision, by how its entry renders (artifacts.md §9, mobile-artifacts.md §4.5, §4.6): Markdown,
/// an image, SVG, text and code, CSV and TSV as a table, PDF and mobile DOCX natively; HTML pages and other Office files in the console's host
/// page (§4.2) where this app and the console have it, else in the browser; anything else shows its name and size
/// with Download. Nothing over [maxArtifactMemoryBytes] is read into memory: images stream to a temporary file,
/// PDFs load by range from the signed URL, text and tables read their first part only.
class ArtifactBody extends StatelessWidget {
  const ArtifactBody({
    super.key,
    required this.revision,
    required this.files,
    required this.onDownload,
    required this.onOpenInBrowser,
    this.title = '',
    this.onSystemPreview,
    this.onOpenPage,
    this.hostPlan,
    this.onRetry,
  });
  final ArtifactRevision revision;
  final ArtifactFiles files;
  final VoidCallback onDownload;
  final VoidCallback onOpenInBrowser;

  /// A saved copy shown offline: reads the artifact again online.
  final VoidCallback? onRetry;

  /// Reads where a web entry shows, again on a retry; default the open account's console ([webHostPlan]). A share link's console is the
  /// link's own.
  final Future<WebHostPlan> Function()? hostPlan;

  /// iOS and the Mac: QuickLook for an Office document or spreadsheet.
  final VoidCallback? onSystemPreview;

  /// A page where this build has no web view: the browser inside the app (Safari View Controller on iOS).
  final VoidCallback? onOpenPage;

  /// The artifact's title, which the host page shows as its document title.
  final String title;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final entry = revision.entryFile;
    final render = artifactPreviewRender(revision.render);
    final retry = files.offline ? onRetry : null;
    if (entry == null) return StateView(icon: AppIcons.errorOutline, title: l.artifactPreviewFailed);
    return switch (render) {
      ArtifactRender.markdown => _TextBody(files: files, revision: revision, entry: entry, onRetry: retry, markdown: true),
      ArtifactRender.text => _TextBody(files: files, revision: revision, entry: entry, onRetry: retry),
      ArtifactRender.csv => _TableBody(files: files, revision: revision, entry: entry, onRetry: retry),
      ArtifactRender.svg => _TextBody(files: files, revision: revision, entry: entry, onRetry: retry, svg: true),
      ArtifactRender.image => _CellularGate(entry: entry, child: () => _ImageBody(files: files, entry: entry, onRetry: retry)),
      ArtifactRender.pdf => _CellularGate(entry: entry, child: () => _PdfBody(files: files, entry: entry, onRetry: retry)),
      ArtifactRender.docx => _CellularGate(
          key: ObjectKey(files),
          entry: entry,
          needsConsent: !files.offline && entry.bytes <= maxArtifactMemoryBytes,
          child: () => ArtifactDocx(files: files, entry: entry, onDownload: onDownload, onRetry: retry),
        ),
      ArtifactRender.web => _CellularGate(
          entry: entry,
          child: () => _WebBody(
            revision: revision,
            files: files,
            title: title,
            entry: entry,
            onDownload: onDownload,
            onOpenInBrowser: onOpenInBrowser,
            onSystemPreview: onSystemPreview,
            onOpenPage: onOpenPage ?? onOpenInBrowser,
            // Pages and Office files stay online-only: the host page needs the console and the content domain.
            hostPlan: files.offline ? () async => (page: null, fallback: WebFallback.offline) : hostPlan,
            onRetry: onRetry,
          ),
        ),
      ArtifactRender.other => _Placeholder(
          icon: AppIcons.insertDriveFileOutlined,
          title: l.artifactNoPreview,
          entry: entry,
          primary: (l.artifactDownload, onDownload),
        ),
    };
  }
}

/// Why a page or Office file is not shown in the app.
enum WebFallback {
  /// This build has no artifact web view (iOS built with `AC_ARTIFACT_WEB_HOST = browser`).
  unsupported,

  /// The console advertises no host page this app speaks (an older or newer console).
  console,

  /// The open account's console isn't known.
  noConsole,

  /// iOS: the server is not one of this build's App-Bound Domains (a self-hosted one), where WebKit runs no service
  /// workers.
  notAppBound,

  /// A saved copy shown offline.
  offline;

  /// Pages go to the browser inside the app and Office files to the system preview first, as a build without the
  /// web view does.
  bool get outsideApp => this == unsupported || this == notAppBound;
}

/// Where a web entry shows: the host page, or the reason it can't.
typedef WebHostPlan = ({Uri? page, WebFallback? fallback});

/// The host page on the open account's console.
Future<WebHostPlan> webHostPlan(AppState app) => webHostPlanFor(consoleOrigin(app), app.client);

/// The host page on the console at [origin], as [client]'s server advertises it.
Future<WebHostPlan> webHostPlanFor(Uri? origin, ApiClient client) async {
  if (!await ArtifactHostDriver.instance.supported()) return (page: null, fallback: WebFallback.unsupported);
  if (origin == null) return (page: null, fallback: WebFallback.noConsole);
  final page = artifactHostPage(origin, await ArtifactsAvailability.mobileHost(client));
  if (page == null) {
    // A failed read says nothing about the console; it is tried again.
    final failure = ArtifactsAvailability.failure(client.apiBase);
    if (failure != null) throw failure;
    return (page: null, fallback: WebFallback.console);
  }
  final bound = await ArtifactHostDriver.instance.appBoundDomains();
  if (bound != null && !appBoundCovers(bound, page.host, await ArtifactsAvailability.contentDomain(client))) {
    return (page: null, fallback: WebFallback.notAppBound);
  }
  return (page: page, fallback: null);
}

/// A page, Office document or spreadsheet: the host page when the plan has one, else the browser with the reason.
class _WebBody extends StatefulWidget {
  const _WebBody({
    required this.revision,
    required this.files,
    required this.title,
    required this.entry,
    required this.onDownload,
    required this.onOpenInBrowser,
    required this.onSystemPreview,
    required this.onOpenPage,
    this.hostPlan,
    this.onRetry,
  });
  final ArtifactRevision revision;
  final ArtifactFiles files;
  final Future<WebHostPlan> Function()? hostPlan;
  final VoidCallback? onRetry;
  final String title;
  final ArtifactFile entry;
  final VoidCallback? onDownload;
  final VoidCallback onOpenInBrowser;
  final VoidCallback? onSystemPreview;
  final VoidCallback onOpenPage;
  @override
  State<_WebBody> createState() => _WebBodyState();
}

class _WebBodyState extends State<_WebBody> with LoadRetrying {
  WebHostPlan? _plan;

  @override
  void initState() {
    super.initState();
    read();
  }

  @override
  Future<void> read() async {
    try {
      final plan = await (widget.hostPlan?.call() ?? webHostPlan(AppScope.read(context)));
      loading.succeeded();
      if (mounted) setState(() => _plan = plan);
    } catch (e) {
      loading.failed(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final plan = _plan;
    if (plan == null) return LoadProblemView(loading);
    final page = plan.page;
    if (page != null) {
      return ArtifactWebHost(
        page: page,
        artifactId: widget.files.artifactId,
        title: widget.title,
        revision: widget.revision,
        files: widget.files,
        onOpenInBrowser: widget.onOpenInBrowser,
        onDownload: widget.onDownload,
        onSystemPreview: widget.onSystemPreview,
      );
    }
    final (title, body) = switch (plan.fallback!) {
      WebFallback.unsupported => (l.artifactInBrowserTitle, l.artifactInBrowserBody),
      WebFallback.notAppBound => (l.artifactInBrowserTitle, l.artifactNotAppBoundBody),
      WebFallback.console => (l.artifactHostConsoleTitle, l.artifactHostConsoleBody),
      WebFallback.noConsole => (l.artifactHostConsoleTitle, l.artifactNoConsole),
      WebFallback.offline => (l.artifactOfflineTitle, l.artifactOfflineWebBody),
    };
    // Where the web view can't be used, Office files go to the system preview first and pages to the browser inside
    // the app.
    final outside = plan.fallback!.outsideApp;
    final preview = outside ? widget.onSystemPreview : null;
    final download = widget.onDownload == null ? null : (l.artifactDownload, widget.onDownload!);
    final retry = widget.onRetry;
    if (plan.fallback == WebFallback.offline) {
      return _Placeholder(
        icon: artifactKindIcon(widget.revision.summary.kind),
        title: title,
        body: body,
        entry: widget.entry,
        primary: retry != null ? (l.tryAgain, retry) : (l.artifactOpenInBrowser, widget.onOpenInBrowser),
      );
    }
    return _Placeholder(
      icon: artifactKindIcon(widget.revision.summary.kind),
      title: title,
      body: body,
      entry: widget.entry,
      primary: preview != null
          ? (l.artifactSystemPreview, preview)
          : (l.artifactOpenInBrowser, outside ? widget.onOpenPage : widget.onOpenInBrowser),
      secondary: preview != null ? (l.artifactOpenInBrowser, widget.onOpenInBrowser) : download,
    );
  }
}

/// The file's name and size, what can't be shown here, and what to do instead.
class _Placeholder extends StatelessWidget {
  const _Placeholder({
    required this.icon,
    required this.title,
    required this.entry,
    required this.primary,
    this.body,
    this.secondary,
  });
  final IconData icon;
  final String title;
  final String? body;
  final ArtifactFile entry;
  final (String, VoidCallback) primary;
  final (String, VoidCallback)? secondary;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 40, color: p.tertiary),
          const SizedBox(height: 12),
          Text(artifactFileName(entry.path),
              textAlign: TextAlign.center, style: mono(context, size: 14, color: p.ink, weight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(formatBytes(entry.bytes), style: mono(context, size: 12)),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          if (body != null) ...[
            const SizedBox(height: 6),
            Text(body!, textAlign: TextAlign.center, style: TextStyle(color: p.secondary, fontSize: 14)),
          ],
          const SizedBox(height: 18),
          FilledButton(onPressed: primary.$2, child: Text(primary.$1)),
          if (secondary != null) ...[
            const SizedBox(height: 8),
            OutlinedButton(onPressed: secondary!.$2, child: Text(secondary!.$1)),
          ],
        ]),
      ),
    );
  }
}

/// Markdown (Preview / Code), SVG (Preview / Code) and text or code: the first [maxArtifactTextBytes] of the
/// entry, read with a Range request.
class _TextBody extends StatefulWidget {
  const _TextBody({
    required this.files,
    required this.revision,
    required this.entry,
    this.markdown = false,
    this.svg = false,
    this.loaded,
    this.viewSwitch,
    this.onRetry,
  });
  final ArtifactFiles files;
  final ArtifactRevision revision;
  final ArtifactFile entry;
  final bool markdown;
  final bool svg;

  /// The entry's first bytes, already read; nothing is fetched again.
  final ({Uint8List bytes, bool truncated})? loaded;

  /// A switch to another view of the same entry, at the end of the header.
  final Widget? viewSwitch;

  /// A saved copy shown offline: reads the artifact again online.
  final VoidCallback? onRetry;
  @override
  State<_TextBody> createState() => _TextBodyState();
}

class _TextBodyState extends State<_TextBody> with LoadRetrying {
  String? _text;

  /// The revision [_text] is of.
  int? _textOf;
  bool _truncated = false;
  List<List<Token>>? _lines;
  late bool _preview = widget.markdown || widget.svg;
  bool _svgFailed = false;
  bool _wrap = true;

  @override
  void initState() {
    super.initState();
    read();
  }

  @override
  void didUpdateWidget(_TextBody old) {
    super.didUpdateWidget(old);
    // Another revision in place: the text stays until the new one is read, or its read is in trouble.
    if (old.revision.summary.number == widget.revision.summary.number) return;
    loading.start();
    read();
  }

  @override
  Future<void> read() async {
    final revision = widget.revision;
    try {
      final r = widget.loaded ?? await widget.files.head(widget.entry.path, max: maxArtifactTextBytes);
      final text = utf8.decode(r.bytes, allowMalformed: true);
      final lines = await highlightLines(text, FileKind.of(widget.entry.path).language);
      if (!mounted || widget.revision != revision) return;
      loading.succeeded();
      setState(() {
        _text = text;
        _textOf = revision.summary.number;
        _truncated = r.truncated;
        _lines = lines;
        // A cut-off SVG can't draw.
        if (widget.svg && r.truncated) _preview = false;
      });
    } catch (e) {
      // A read that a newer revision took the place of says nothing about that one.
      if (!mounted || widget.revision != revision) return;
      loading.failed(e, automatic: widget.files.offline ? false : null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final text = _text;
    final lines = _lines;
    // Another revision's text may only fill a short wait: the viewer already names, and acts on, the one asked for.
    final trouble = _textOf != widget.revision.summary.number && (loading.problem ?? loading.waitingOn) != null;
    if (text == null || lines == null || trouble) return LoadProblemView(loading, onRetry: widget.onRetry);
    final kind = FileKind.of(widget.entry.path);
    final canPreview = (widget.markdown || widget.svg) && !(widget.svg && (_truncated || _svgFailed));
    final preview = _preview && canPreview;
    final note = _truncated ? _truncatedNote(context, l) : null;
    final header = Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
      decoration: BoxDecoration(color: p.surface, border: Border(bottom: BorderSide(color: p.hairline))),
      child: Row(children: [
        Icon(kind.icon, size: 16, color: p.tertiary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            [
              artifactFileName(widget.entry.path),
              if (!preview) l.fileLines(lines.length),
              formatBytes(widget.entry.bytes),
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: mono(context, size: 12),
          ),
        ),
        if (canPreview) ...[
          const SizedBox(width: 8),
          MiniToggle(
            items: [(true, l.filePreview), (false, l.fileSource)],
            value: _preview,
            onChanged: (v) => setState(() => _preview = v),
          ),
        ],
        if (!preview) ...[
          IconButton(
            tooltip: l.wrapLines,
            isSelected: _wrap,
            onPressed: () => setState(() => _wrap = !_wrap),
            icon: Icon(AppIcons.wrapText, size: 20, color: _wrap ? p.brandText : p.secondary),
          ),
          IconButton(
            tooltip: l.copyContents,
            onPressed: () {
              Clipboard.setData(ClipboardData(text: text));
              ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(l.copied)));
            },
            icon: Icon(AppIcons.copyRounded, size: 18, color: p.secondary),
          ),
        ],
        if (widget.viewSwitch != null) ...[const SizedBox(width: 4), widget.viewSwitch!],
      ]),
    );
    final Widget content;
    if (preview && widget.svg) {
      content = ColoredBox(
        color: p.sunken,
        child: InteractiveViewer(
          maxScale: 8,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SvgPicture.string(
                text,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) {
                  // Drawing failed: the source is the fallback.
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && !_svgFailed) setState(() => _svgFailed = true);
                  });
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );
    } else if (preview) {
      content = SelectionArea(
        child: ListView(
          padding: readablePadding(context, const EdgeInsets.fromLTRB(18, 16, 18, 32)),
          children: [
            MarkdownBody(
              data: text,
              extensionSet: appMarkdown,
              styleSheet: documentMarkdownStyle(context),
              onTapLink: (_, href, _) => _openLink(href),
              imageBuilder: (uri, _, alt) => _image(context, uri, alt),
            ),
            ?note,
          ],
        ),
      );
    } else if (lines.isEmpty) {
      content = StateView(icon: kind.icon, title: l.fileEmpty);
    } else {
      content = ColoredBox(color: p.surface, child: CodeLines(lines: lines, wrap: _wrap, footer: note));
    }
    return Column(children: [header, Expanded(child: content)]);
  }

  Widget _truncatedNote(BuildContext context, AppLocalizations l) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Text(l.artifactTextTruncated(formatBytes(maxArtifactTextBytes)),
            style: TextStyle(fontSize: 13, color: context.pal.secondary)),
      );

  /// Web links: an artifact link of a console here opens in the app, others in the browser. A relative link
  /// names another file of the revision, which this viewer does not open.
  Future<void> _openLink(String? href) async {
    final uri = href == null ? null : Uri.tryParse(href);
    if (uri == null || !const {'http', 'https', 'mailto'}.contains(uri.scheme)) return;
    if (openIfArtifactLink(context, uri, raw: href)) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  /// Images the document names by a path in the revision, signed on demand; external images are not loaded.
  Widget _image(BuildContext context, Uri uri, String? alt) {
    final fallback = Text(alt ?? '', style: TextStyle(color: context.pal.tertiary, fontStyle: FontStyle.italic));
    final path = resolveArtifactRef(widget.entry.path, uri.toString());
    final file = path == null ? null : widget.revision.file(path);
    if (file == null) return fallback;
    final render = artifactRender(file.mediaType, file.path);
    if (render != ArtifactRender.image && render != ArtifactRender.svg) return fallback;
    return _RevisionImage(files: widget.files, file: file, fallback: fallback, svg: render == ArtifactRender.svg);
  }
}

/// A CSV or TSV entry as a table (Table / Source), from its first [maxArtifactMemoryBytes] read with one Range request;
/// the source shows the first [maxArtifactTextBytes] of the same bytes.
class _TableBody extends StatefulWidget {
  const _TableBody({required this.files, required this.revision, required this.entry, this.onRetry});
  final ArtifactFiles files;
  final ArtifactRevision revision;
  final ArtifactFile entry;
  final VoidCallback? onRetry;
  @override
  State<_TableBody> createState() => _TableBodyState();
}

class _TableBodyState extends State<_TableBody> with LoadRetrying {
  ({Uint8List bytes, bool truncated})? _head;
  DelimitedTable? _table;
  bool _source = false;

  @override
  void initState() {
    super.initState();
    read();
  }

  @override
  Future<void> read() async {
    try {
      final r = await widget.files.head(widget.entry.path, max: maxArtifactMemoryBytes);
      final tsv = officeFormat(widget.entry.mediaType, widget.entry.path) == OfficeFormat.tsv;
      final table = await readDelimitedAsync(r.bytes, tsv: tsv, cut: r.truncated);
      if (!mounted) return;
      loading.succeeded();
      setState(() {
        _head = r;
        _table = table;
      });
    } catch (e) {
      loading.failed(e, automatic: widget.files.offline ? false : null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final head = _head;
    final table = _table;
    if (head == null || table == null) return LoadProblemView(loading, onRetry: widget.onRetry);
    final toggle = MiniToggle(
      items: [(false, l.artifactViewTable), (true, l.artifactViewSource)],
      value: _source,
      onChanged: (v) => setState(() => _source = v),
    );
    if (_source) {
      final shown = math.min(head.bytes.length, maxArtifactTextBytes);
      return _TextBody(
        files: widget.files,
        revision: widget.revision,
        entry: widget.entry,
        loaded: (
          bytes: Uint8List.sublistView(head.bytes, 0, shown),
          truncated: head.truncated || head.bytes.length > shown,
        ),
        viewSwitch: toggle,
      );
    }
    final kind = FileKind.of(widget.entry.path);
    final header = Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
      decoration: BoxDecoration(color: p.surface, border: Border(bottom: BorderSide(color: p.hairline))),
      child: Row(children: [
        Icon(kind.icon, size: 16, color: p.tertiary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            [artifactFileName(widget.entry.path), formatBytes(widget.entry.bytes)].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: mono(context, size: 12),
          ),
        ),
        const SizedBox(width: 8),
        toggle,
      ]),
    );
    return Column(children: [header, Expanded(child: ArtifactTable(table: table))]);
  }
}

/// An image of the revision inside a document.
class _RevisionImage extends StatefulWidget {
  const _RevisionImage({required this.files, required this.file, required this.fallback, this.svg = false});
  final ArtifactFiles files;
  final ArtifactFile file;
  final Widget fallback;
  final bool svg;
  @override
  State<_RevisionImage> createState() => _RevisionImageState();
}

class _RevisionImageState extends State<_RevisionImage> with LoadRetrying {
  File? _file;
  String? _svg;

  @override
  void initState() {
    super.initState();
    read();
  }

  @override
  Future<void> read() async {
    try {
      if (widget.svg) {
        final r = await widget.files.head(widget.file.path, max: maxArtifactTextBytes);
        if (r.truncated) throw const FormatException();
        final s = utf8.decode(r.bytes, allowMalformed: true);
        if (mounted) setState(() => _svg = s);
      } else {
        final f = await widget.files.local(widget.file.path);
        if (mounted) setState(() => _file = f);
      }
      loading.succeeded();
    } catch (e) {
      loading.failed(e, automatic: widget.files.offline ? false : null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading.problem != null) return widget.fallback;
    final svg = _svg;
    if (svg != null) return SvgPicture.string(svg, errorBuilder: (_, _, _) => widget.fallback);
    final f = _file;
    if (f == null) {
      return const SizedBox(
        height: 48,
        child: Center(child: SizedBox(width: 18, height: 18, child: Spinner(strokeWidth: 2))),
      );
    }
    return LayoutBuilder(
      builder: (context, box) => Image(
        image: downsampled(FileImage(f), context, box.maxWidth),
        errorBuilder: (_, _, _) => widget.fallback,
      ),
    );
  }
}

/// [image] decoded no larger than twice [width] (for zoom), so a 4000 × 3000 photo doesn't decode to 48 MB.
ImageProvider downsampled(ImageProvider image, BuildContext context, double width) {
  final dpr = MediaQuery.devicePixelRatioOf(context);
  final w = width.isFinite ? width : MediaQuery.sizeOf(context).width;
  final px = math.min(4096, (w * dpr * 2).round());
  return ResizeImage(image, width: px, height: px, policy: ResizeImagePolicy.fit, allowUpscaling: false);
}

/// An image entry: its saved copy, or streamed to disk, decoded downsampled, zoomable.
class _ImageBody extends StatefulWidget {
  const _ImageBody({required this.files, required this.entry, this.onRetry});
  final ArtifactFiles files;
  final ArtifactFile entry;
  final VoidCallback? onRetry;
  @override
  State<_ImageBody> createState() => _ImageBodyState();
}

class _ImageBodyState extends State<_ImageBody> with LoadRetrying {
  File? _file;

  @override
  void initState() {
    super.initState();
    read();
  }

  @override
  Future<void> read() async {
    try {
      final f = await widget.files.local(widget.entry.path);
      loading.succeeded();
      if (mounted) setState(() => _file = f);
    } catch (e) {
      loading.failed(e, automatic: widget.files.offline ? false : null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final f = _file;
    if (f == null) return LoadProblemView(loading, onRetry: widget.onRetry);
    return ColoredBox(
      color: p.sunken,
      child: LayoutBuilder(
        builder: (context, box) => InteractiveViewer(
          minScale: 1,
          maxScale: 8,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Image(
                image: downsampled(FileImage(f), context, box.maxWidth),
                fit: BoxFit.contain,
                gaplessPlayback: true,
                semanticLabel: artifactFileName(widget.entry.path),
                errorBuilder: (_, _, _) => StateView(icon: AppIcons.brokenImageOutlined, title: l.artifactPreviewFailed),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A PDF from its saved copy, saved whole first when a member opens one of up to [maxArtifactSavedOnOpenBytes], else read
/// by range from the signed URL (pdfrx). A range load that fails, as a 403 after the 30-minute signature expires does,
/// signs again and retries once; what still fails is tried again as every read is.
class _PdfBody extends StatefulWidget {
  const _PdfBody({required this.files, required this.entry, this.onRetry});
  final ArtifactFiles files;
  final ArtifactFile entry;
  final VoidCallback? onRetry;
  @override
  State<_PdfBody> createState() => _PdfBodyState();
}

class _PdfBodyState extends State<_PdfBody> with LoadRetrying {
  Uri? _url;
  File? _file;

  /// Signed again after the viewer failed on the first URL.
  bool _resigned = false;

  @override
  void initState() {
    super.initState();
    _sign();
  }

  @override
  void read() {
    _resigned = true;
    unawaited(_sign(fresh: true));
  }

  Future<void> _sign({bool fresh = false}) async {
    try {
      final path = widget.entry.path;
      final files = widget.files;
      final saved = await files.savedCopy(path) ??
          (files.offline || files.savesOnRead(path) ? await files.local(path) : null);
      if (saved != null) {
        if (mounted) setState(() => _file = saved);
        return;
      }
      final f = await files.sign(path, fresh: fresh);
      if (mounted) setState(() => _url = f.url);
    } catch (e) {
      loading.failed(e, automatic: widget.files.offline ? false : null);
    }
  }

  /// The viewer says only that it failed: once a URL signed again fails as well, a small read tells a connection or
  /// server that passes from a file it can't show.
  Future<void> _loadFailed() async {
    if (_file != null) {
      setState(() => _file = null);
      return loading.failed(const FormatException(), automatic: false);
    }
    if (_url == null) return;
    setState(() => _url = null);
    if (!_resigned) return read();
    loading.failed(await widget.files.probe(widget.entry.path) ?? const FormatException());
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final file = _file;
    final url = _url;
    if (file == null && url == null) {
      return LoadProblemView(loading,
          icon: AppIcons.pictureAsPdfOutlined, unknownTitle: l.artifactPreviewFailed, onRetry: widget.onRetry);
    }
    final params = PdfViewerParams(
      backgroundColor: p.sunken,
      margin: 12,
      pageDropShadow: BoxShadow(color: p.shadow, blurRadius: 6, offset: const Offset(0, 2)),
      onViewerReady: (_, _) => loading.succeeded(),
      errorBannerBuilder: (_, _, _, _) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _loadFailed();
        });
        return const Center(child: Spinner());
      },
    );
    if (file != null) return PdfViewer.file(file.path, key: ValueKey(file.path), params: params);
    return PdfViewer.uri(url!, key: ValueKey(url), preferRangeAccess: true, params: params);
  }
}

/// A large entry (20 MB or more) on a cellular network asks before it loads, unless turned off in Settings.
class _CellularGate extends StatefulWidget {
  const _CellularGate({super.key, required this.entry, required this.child, this.needsConsent = true});
  final ArtifactFile entry;
  final Widget Function() child;
  final bool needsConsent;
  @override
  State<_CellularGate> createState() => _CellularGateState();
}

class _CellularGateState extends State<_CellularGate> {
  bool? _ask;

  @override
  void initState() {
    super.initState();
    if (!widget.needsConsent) {
      _ask = false;
      return;
    }
    CellularAsk.shouldAsk(widget.entry.bytes).then((v) {
      if (mounted) setState(() => _ask = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final ask = _ask;
    if (ask == null) return const Center(child: Spinner());
    if (!ask) return widget.child();
    return StateView(
      icon: artifactKindIcon(artifactKind(widget.entry.mediaType, widget.entry.path)),
      title: l.artifactCellularTitle(formatBytes(widget.entry.bytes)),
      body: l.artifactCellularBody,
      actionLabel: l.artifactCellularLoad,
      onAction: () => setState(() => _ask = false),
    );
  }
}
