import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:docx_file_viewer/docx_file_viewer.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:xml/xml.dart';

import '../../core/api/artifacts.dart';
import '../../core/artifacts/files.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/icons.dart';
import '../../ui/widgets.dart';
import 'artifact_loading.dart';

class ArtifactDocx extends StatefulWidget {
  const ArtifactDocx({super.key, required this.files, required this.entry, required this.onDownload, this.onRetry});

  final ArtifactFiles files;
  final ArtifactFile entry;
  final VoidCallback onDownload;

  /// A saved copy shown offline: reads the artifact again online.
  final VoidCallback? onRetry;

  @override
  State<ArtifactDocx> createState() => _ArtifactDocxState();
}

class _ArtifactDocxState extends State<ArtifactDocx> with LoadRetrying {
  Uint8List? _document;
  bool _tooLarge = false;
  bool _rendered = false;

  @override
  void initState() {
    super.initState();
    if (widget.entry.bytes <= maxArtifactMemoryBytes) {
      read();
    } else {
      _tooLarge = true;
    }
  }

  @override
  Future<void> read() async {
    try {
      final bytes = await _load();
      if (!mounted) return;
      loading.succeeded();
      setState(() {
        _document = bytes;
        _rendered = false;
      });
    } on _DocxTooLarge {
      if (mounted) setState(() => _tooLarge = true);
    } catch (e) {
      loading.failed(e, automatic: widget.files.offline ? false : null);
    }
  }

  Future<Uint8List> _load() async {
    final entry = widget.entry;
    final file = await widget.files.local(
      entry.path,
      onProgress: (received, _) {
        if (received > maxArtifactMemoryBytes) throw const _DocxTooLarge();
      },
    );
    if (await file.length() > maxArtifactMemoryBytes) {
      throw const _DocxTooLarge();
    }
    if (entry.sha256.isNotEmpty) await verifyArtifactFile(file, entry);
    return compute(_preparePreview, await file.readAsBytes());
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    if (_tooLarge) {
      return StateView(
        icon: AppIcons.insertDriveFileOutlined,
        title: l.artifactHostTooLarge,
        actionLabel: widget.files.offline ? null : l.artifactDownload,
        onAction: widget.onDownload,
      );
    }
    final bytes = _document;
    if (bytes == null) {
      return LoadProblemView(loading, icon: AppIcons.errorOutline, unknownTitle: l.artifactPreviewFailed, onRetry: widget.onRetry);
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: !_rendered,
          child: DocxView(
            bytes: bytes,
            config: const DocxViewConfig(pageMode: DocxPageMode.continuous, enableSearch: false),
            onLoaded: () => setState(() => _rendered = true),
            onError: (_) {
              setState(() => _document = null);
              loading.failed(const FormatException());
            },
          ),
        ),
        if (!_rendered) const Center(child: Spinner()),
      ],
    );
  }
}

class _DocxTooLarge implements Exception {
  const _DocxTooLarge();
}

/// The reader expands a ZIP in-process. Check entry sizes before decoding and
/// keep remote references and document-supplied fonts out of the preview copy.
Uint8List _preparePreview(Uint8List bytes) {
  const maxExpandedBytes = 32 * 1024 * 1024;
  const maxParts = 4096;
  final directory = ZipDirectory();
  var expanded = 0;
  var parts = 0;
  for (final header in directory.headers(InputMemoryStream(bytes), verify: true)) {
    final size = header.file!.uncompressedSize;
    if (++parts > maxParts || size < 0 || size > maxExpandedBytes - expanded) {
      throw const _DocxTooLarge();
    }
    expanded += size;
  }
  final archive = ZipDecoder().decodeBytes(bytes, throwOnError: true);
  var changed = false;
  for (final part in archive.files.where((f) => f.isFile && f.name.endsWith('.rels')).toList()) {
    // docx_file_viewer registers these fonts with Flutter for the whole app.
    if (part.name == 'word/_rels/fontTable.xml.rels') {
      archive.removeFile(part);
      changed = true;
      continue;
    }
    final xml = XmlDocument.parse(utf8.decode(part.content));
    final links = xml.findAllElements('Relationship').where((rel) {
      final target = rel.getAttribute('Target')?.trim() ?? '';
      final uri = Uri.tryParse(target);
      return rel.getAttribute('TargetMode')?.toLowerCase() == 'external' ||
          rel.getAttribute('Type')?.endsWith('/hyperlink') == true ||
          uri?.hasScheme == true ||
          uri?.hasAuthority == true ||
          target.startsWith(r'\');
    }).toList();
    if (links.isEmpty) continue;
    for (final link in links) {
      link.parent!.children.remove(link);
    }
    final safe = utf8.encode(xml.toXmlString());
    archive.add(ArchiveFile.bytes(part.name, safe));
    changed = true;
  }
  return changed ? ZipEncoder().encodeBytes(archive) : bytes;
}
