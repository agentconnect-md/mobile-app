import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/webchat/attachments.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/theme.dart';
import '../files/file_kind.dart';
import '../../ui/icons.dart';

const attachmentCardSize = 104.0;

/// A message's attachments as same-size cards: image thumbnails (tap for the
/// full-screen viewer) and file cards (name and type; the app can't fetch an
/// uploaded file back, as the console can't either).
class AttachmentCards extends StatelessWidget {
  const AttachmentCards({super.key, required this.images, required this.files, this.alignEnd = false});
  final List<ImageAttachment> images;
  final List<MarkedFile> files;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    if (images.isEmpty && files.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        alignment: alignEnd ? WrapAlignment.end : WrapAlignment.start,
        spacing: 6,
        runSpacing: 6,
        children: [
          for (var i = 0; i < images.length; i++)
            ImageCard(
              bytes: images[i].bytes,
              svg: images[i].isSvg,
              label: images[i].name,
              onTap: () => openImageViewer(context, images, i),
            ),
          for (final f in files) FileCard(name: f.name, mimeType: f.mimeType),
        ],
      ),
    );
  }
}

class ImageCard extends StatelessWidget {
  const ImageCard({super.key, required this.bytes, required this.label, this.onTap, this.overlay, this.svg = false});
  final Uint8List? bytes;
  final bool svg;
  final String label;
  final VoidCallback? onTap;
  final Widget? overlay;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final b = bytes;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return Semantics(
      image: true,
      label: label,
      button: onTap != null,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: attachmentCardSize,
          height: attachmentCardSize,
          decoration: BoxDecoration(
            color: p.sunken,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: p.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(fit: StackFit.expand, children: [
            if (b != null && svg)
              SvgPicture.memory(b,
                  fit: BoxFit.cover, errorBuilder: (_, _, _) => Icon(AppIcons.brokenImageOutlined, color: p.tertiary))
            else if (b != null)
              Image.memory(b,
                  fit: BoxFit.cover,
                  cacheWidth: (attachmentCardSize * dpr).round(),
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => Icon(AppIcons.brokenImageOutlined, color: p.tertiary))
            else
              Icon(AppIcons.imageOutlined, color: p.tertiary),
            ?overlay,
          ]),
        ),
      ),
    );
  }
}

class FileCard extends StatelessWidget {
  const FileCard({super.key, required this.name, required this.mimeType, this.sizeText, this.overlay});
  final String name;
  final String mimeType;
  final String? sizeText;
  final Widget? overlay;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final kind = FileKind.of(name);
    final dot = name.lastIndexOf('.');
    final ext = dot > 0 && name.length - dot <= 8 ? name.substring(dot + 1).toUpperCase() : '';
    return Semantics(
      label: name,
      child: Container(
        width: attachmentCardSize,
        // Transcript files can grow to fit the name and type at large text
        // sizes. The composer's overlay lives in a fixed-height tray.
        height: overlay == null ? null : attachmentCardSize,
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: p.border),
        ),
        child: Stack(children: [
          Container(
            constraints: const BoxConstraints(minHeight: attachmentCardSize - 2),
            padding: const EdgeInsets.all(8),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(kind.icon, size: 22, color: p.secondary),
                Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: p.ink, height: 1.2)),
                  const SizedBox(height: 2),
                  Text(
                    [if (ext.isNotEmpty) ext else mimeType.split('/').last, ?sizeText].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: mono(context, size: 11),
                  ),
                ]),
              ],
            ),
          ),
          ?overlay,
        ]),
      ),
    );
  }
}

/// Full-screen, zoomable images; swipe between a message's images.
Future<void> openImageViewer(BuildContext context, List<ImageAttachment> images, int index) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => _ImageViewer(images: images, index: index),
    ));

class _ImageViewer extends StatefulWidget {
  const _ImageViewer({required this.images, required this.index});
  final List<ImageAttachment> images;
  final int index;
  @override
  State<_ImageViewer> createState() => _ImageViewerState();
}

class _ImageViewerState extends State<_ImageViewer> {
  late final _pages = PageController(initialPage: widget.index);
  late int _at = widget.index;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final imgs = widget.images;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(imgs[_at].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15)),
        leading: IconButton(
          tooltip: l.close,
          icon: Icon(AppIcons.close),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: PageView.builder(
        controller: _pages,
        itemCount: imgs.length,
        onPageChanged: (i) => setState(() => _at = i),
        itemBuilder: (_, i) {
          final b = imgs[i].bytes;
          return InteractiveViewer(
            maxScale: 6,
            child: Center(
              child: b == null
                  ? Icon(AppIcons.brokenImageOutlined, color: Colors.white54, size: 48)
                  : imgs[i].isSvg
                      ? SvgPicture.memory(b,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) =>
                              Icon(AppIcons.brokenImageOutlined, color: Colors.white54, size: 48))
                      : Image.memory(b,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) =>
                          Icon(AppIcons.brokenImageOutlined, color: Colors.white54, size: 48)),
            ),
          );
        },
      ),
    );
  }
}

/// Bytes of a picked file waiting to be sent: shown in the composer's tray.
String fileSizeText(int size) => formatBytes(size);
