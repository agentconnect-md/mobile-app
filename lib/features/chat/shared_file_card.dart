import 'package:flutter/material.dart';

import '../../core/api/models.dart';
import '../../core/auth/app_state.dart';
import '../../core/webchat/attachments.dart';
import '../../core/webchat/shared_file.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/icons.dart';
import '../../ui/theme.dart';
import '../files/file_kind.dart';
import '../files/file_view_screen.dart';
import '../files/shared_file_open.dart';
import '../files/workspace_files.dart';
import '../nav.dart';

/// A file an agent sent back (the console's `SharedFileChip`): its name and size. A tap shows it in the app's file
/// viewer, the button beside it downloads it to the system share sheet.
class SharedFileCard extends StatefulWidget {
  const SharedFileCard({
    super.key,
    this.file,
    this.image,
    this.agentId,
    this.agent,
    this.sessionId,
    this.conversationId,
  });
  final SharedFile? file;

  /// The picture the message shows, when the file is one: it says where the original is.
  final ImageAttachment? image;

  /// The agent that shared it.
  final String? agentId;
  final Agent? agent;

  /// The session it was shared in; null while a new chat (or another agent of the room) hasn't named its session,
  /// which [conversationId] then finds.
  final String? sessionId;
  final String? conversationId;

  @override
  State<SharedFileCard> createState() => _SharedFileCardState();
}

class _SharedFileCardState extends State<SharedFileCard> {
  bool _busy = false;
  Object? _error;

  String get _name => widget.image?.original?.name ?? widget.file?.name ?? widget.image?.name ?? '';
  int get _bytes => widget.image?.original?.bytes ?? widget.file?.bytes ?? widget.image?.byteLength ?? 0;
  String get _mime => widget.file?.mimeType ?? widget.image?.mimeType ?? 'application/octet-stream';

  bool get _reachable =>
      SharedFileReader.reachable(widget.file, widget.image) &&
      widget.agentId != null &&
      (widget.sessionId != null || widget.conversationId != null);

  Future<SharedFileReader?> _reader() async {
    final app = AppScope.read(context);
    final org = app.current?.orgId;
    final agentId = widget.agentId;
    if (org == null || agentId == null) return null;
    var session = widget.sessionId;
    final conversation = widget.conversationId;
    if (session == null && conversation != null) {
      final c = await app.client.conversationByKey(org, conversation);
      session = c?.sessions.where((s) => s.agentId == agentId).firstOrNull?.sessionId;
    }
    if (session == null) return null;
    return SharedFileReader(
        client: app.client, orgId: org, agentId: agentId, sessionId: session, file: widget.file, image: widget.image);
  }

  /// Runs [act] with the reader, showing progress on the card and, below it, why it didn't work.
  Future<void> _run(Future<void> Function(SharedFileReader reader) act) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final reader = await _reader();
      if (reader == null) throw const SharedFileRefused(SharedFileRefusal.failed);
      if (mounted) await act(reader);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open() => _run((reader) async {
        if (!await askSharedFileDownload(context, _bytes) || !mounted) return;
        openWorkspaceFile(
          context,
          FileViewScreen(
            ws: WorkspaceRef(
                agentId: reader.agentId,
                agentName: widget.agent?.label ?? '',
                sessionId: reader.sessionId,
                agent: widget.agent,
                root: widget.file?.root),
            path: widget.file?.path ?? _name,
            size: _bytes,
            shared: reader,
            sharedMimeType: _mime,
          ),
        );
      });

  Future<void> _save(BuildContext button) {
    // Read now: the progress wheel takes the button's place as soon as this starts.
    final origin = shareOrigin(button);
    return _run((reader) async {
      if (!await askSharedFileDownload(context, _bytes)) return;
      final file = await reader.download();
      try {
        if (mounted) await saveSharedFile(file, name: _name, mimeType: _mime, origin: origin);
      } finally {
        await SharedFileReader.discard(file);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final can = _reachable;
    final error = _error;
    final shape = BorderRadius.circular(10);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Material(
        color: p.surface,
        shape: RoundedRectangleBorder(borderRadius: shape, side: BorderSide(color: p.border)),
        clipBehavior: Clip.antiAlias,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(
            child: Semantics(
              button: can,
              label: l.sharedFileLabel(_name, formatBytes(_bytes)),
              excludeSemantics: true,
              onTap: can ? _open : null,
              child: InkWell(
                onTap: can ? _open : null,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 52),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(12, 8, can ? 4 : 12, 8),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(_mime.startsWith('image/') ? AppIcons.imageOutlined : FileKind.of(_name).icon,
                          size: 22, color: p.secondary),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: p.ink, height: 1.25)),
                            const SizedBox(height: 2),
                            Text(formatBytes(_bytes), style: mono(context, size: 12)),
                          ],
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
          if (can)
            SizedBox(
              width: 48,
              height: 48,
              child: _busy
                  ? const Center(child: SizedBox(width: 18, height: 18, child: Spinner(strokeWidth: 2)))
                  : Builder(
                      builder: (button) => IconButton(
                        tooltip: l.sharedFileDownload(_name),
                        onPressed: () => _save(button),
                        icon: Icon(AppIcons.download, size: 20, color: p.brandText),
                      ),
                    ),
            ),
        ]),
      ),
      if (error != null)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(sharedFileRefusal(l, error), style: TextStyle(fontSize: 13, color: p.error)),
        ),
    ]);
  }
}
