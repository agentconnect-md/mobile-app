import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/artifacts/cellular.dart';
import '../../core/artifacts/upload.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/icons.dart';
import '../../ui/platform.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../files/file_kind.dart';

/// Where picked files come from; tests put their own here.
class ArtifactUploadPicker {
  ArtifactUploadPicker._();

  /// Photos and videos. A quality is asked for so HEIC photos come as JPEG, which browsers can show.
  static Future<List<XFile>> Function() photos = _photos;
  static Future<List<XFile>> _photos() => ImagePicker().pickMultipleMedia(imageQuality: 95);

  static Future<List<XFile>> Function() files = _files;
  static Future<List<XFile>> _files() => openFiles();

  @visibleForTesting
  static void debugReset() {
    photos = _photos;
    files = _files;
  }
}

/// Upload on the Artifacts page: the photo library or Files on phones, the file dialog on the Mac. Large files ask
/// first on a cellular network, as loading them does.
Future<void> pickArtifactUploads(BuildContext context, ArtifactUploads uploads) async {
  final l = AppLocalizations.of(context);
  final source = isMacOS
      ? 'files'
      : await showActionMenu<String>(
          context,
          cancel: l.cancel,
          note: l.artifactUploadNote(formatBytes(uploads.limit)),
          actions: [
            MenuAction('photos', AppIcons.photoLibraryOutlined, l.artifactUploadPhotos),
            MenuAction('files', AppIcons.folderOutlined, l.artifactUploadFiles),
          ],
        );
  if (source == null) return;
  final List<XFile> chosen;
  try {
    chosen = await (source == 'photos' ? ArtifactUploadPicker.photos() : ArtifactUploadPicker.files());
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(l.attachPickFailed)));
    }
    return;
  }
  if (chosen.isEmpty) return;
  final copies = await _copyFolders();
  final now = DateTime.now();
  final picked = <PickedUpload>[];
  for (final x in chosen) {
    var bytes = -1;
    try {
      bytes = await x.length();
    } catch (_) {
      // Said in its row.
    }
    picked.add((
      path: x.path,
      name: source == 'photos' ? libraryFileName(x.name, now, picked.length, chosen.length) : x.name,
      bytes: bytes,
      temporary: copies.any(x.path.startsWith),
    ));
  }
  final sent = [for (final f in picked) if (uploads.refusal(f) == null) f.bytes].fold(0, (a, b) => a + b);
  if (!context.mounted || !await _askCellular(context, sent)) return picked.forEach(ArtifactUploads.discard);
  uploads.add(picked);
}

/// Whether to go on with [bytes]: asks where they are many and the network is cellular.
Future<bool> _askCellular(BuildContext context, int bytes) async {
  if (!await CellularAsk.shouldAsk(bytes)) return true;
  if (!context.mounted) return false;
  final l = AppLocalizations.of(context);
  return await confirmDialog(context,
          title: l.artifactUploadCellularTitle(formatBytes(bytes)),
          body: l.artifactCellularDownloadBody,
          cancel: l.cancel,
          confirm: l.artifactUpload) ??
      false;
}

/// The folders where the phones' pickers put their copies, which are deleted once uploaded. The Mac's dialog names
/// the person's own files, which never are.
Future<List<String>> _copyFolders() async {
  if (isMacOS) return const [];
  try {
    return ['${Directory.systemTemp.path}/', '${(await getTemporaryDirectory()).path}/'];
  } catch (_) {
    return const [];
  }
}

/// A photo's or video's name. The library's picker makes one up on iOS (`image_picker_…`), which would be the
/// artifact's title: those are named by the time instead. Android puts `scaled_` before a name it kept.
@visibleForTesting
String libraryFileName(String name, DateTime now, int index, int count) {
  final kept = name.startsWith('scaled_') ? name.substring(7) : name;
  if (!kept.startsWith('image_picker')) return kept;
  final dot = kept.lastIndexOf('.');
  final ext = dot < 0 ? '' : kept.substring(dot).toLowerCase();
  final video = const {'.mov', '.mp4', '.m4v', '.3gp', '.webm'}.contains(ext);
  String two(int n) => '$n'.padLeft(2, '0');
  final at = '${now.year}-${two(now.month)}-${two(now.day)} ${two(now.hour)}.${two(now.minute)}';
  return '${video ? 'Video' : 'Photo'} $at${count > 1 ? ' (${index + 1})' : ''}$ext';
}

/// Every file chosen since the app started that is still going, failed or just finished, over the list.
class ArtifactUploadsView extends StatelessWidget {
  const ArtifactUploadsView({super.key, required this.uploads, required this.onOpen});
  final ArtifactUploads uploads;
  final void Function(String artifactId, String title) onOpen;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: uploads,
        builder: (context, _) {
          if (uploads.items.isEmpty) return const SizedBox.shrink();
          final l = AppLocalizations.of(context);
          final going = uploads.items.any((i) => i.going);
          return Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SectionHeader(l.artifactUploads),
              GroupCard(children: [
                for (final i in uploads.items) _UploadRow(key: ObjectKey(i), uploads: uploads, item: i, onOpen: onOpen),
              ]),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                child: Text(
                  [l.artifactUploadsPlace, if (going && !isMacOS) l.artifactUploadsKeepOpen].join(' '),
                  style: TextStyle(fontSize: 12, height: 1.4, color: context.pal.secondary),
                ),
              ),
            ]),
          );
        },
      );
}

class _UploadRow extends StatelessWidget {
  const _UploadRow({super.key, required this.uploads, required this.item, required this.onOpen});
  final ArtifactUploads uploads;
  final ArtifactUploadItem item;
  final void Function(String artifactId, String title) onOpen;

  String _status(AppLocalizations l) => switch (item.stage) {
        UploadStage.waiting => l.artifactUploadWaiting,
        UploadStage.done => l.artifactUploadDone,
        UploadStage.finishing => l.artifactUploadFinishing,
        _ when item.sent == 0 => l.artifactUploadPreparing,
        _ => l.artifactUploadPercent(item.percent),
      };

  String _problem(AppLocalizations l, UploadProblem p) => switch (p) {
        UploadProblem.empty => l.artifactUploadErrEmpty,
        UploadProblem.tooLarge => l.artifactUploadErrTooLarge(formatBytes(item.file.bytes), formatBytes(uploads.limit)),
        UploadProblem.unreadable => l.artifactUploadErrUnreadable,
        UploadProblem.orgLimit => l.artifactUploadErrOrgLimit,
        UploadProblem.tooManyPending => l.artifactUploadErrPending,
        UploadProblem.tooFast => l.artifactUploadErrTooFast,
        UploadProblem.public => l.artifactUploadErrPublic,
        UploadProblem.unavailable => l.artifactUploadErrUnavailable,
        UploadProblem.notEnabled => l.artifactUploadErrNotEnabled,
        UploadProblem.readOnly => l.readOnlyGrant,
        UploadProblem.orgViewer => l.artifactOrgViewer,
        UploadProblem.network => l.artifactUploadErrNetwork,
        UploadProblem.failed => l.artifactUploadErrFailed,
      };

  Future<void> _retry(BuildContext context) async {
    if (await _askCellular(context, item.file.bytes)) uploads.retry(item);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final name = item.file.name;
    final failure = item.failure;
    final id = item.artifactId;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
        child: Row(children: [
          SizedBox(
            width: 20,
            height: 20,
            child: Center(
              child: switch (item.stage) {
                UploadStage.done => Icon(AppIcons.check, size: 20, color: p.success),
                UploadStage.failed => Icon(AppIcons.warningAmberRounded, size: 20, color: p.error),
                _ => const SizedBox(width: 16, height: 16, child: Spinner(strokeWidth: 2)),
              },
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              if (failure != null)
                Semantics(
                  liveRegion: true,
                  child: Text(_problem(l, failure.problem), style: TextStyle(fontSize: 12.5, height: 1.35, color: p.error)),
                )
              else
                Text(
                  [formatBytes(item.file.bytes), _status(l), if (item.stage == UploadStage.done && item.public) l.artifactUploadPublic]
                      .join(' · '),
                  style: TextStyle(fontSize: 12, color: p.secondary),
                ),
              if (item.stage == UploadStage.sending || item.stage == UploadStage.finishing) ...[
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  value: item.percent / 100,
                  backgroundColor: p.border,
                  semanticsLabel: l.artifactUploadProgress(name),
                ),
              ],
              if (failure != null && failure.retry)
                TextButton(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero, alignment: AlignmentDirectional.centerStart),
                  onPressed: () => _retry(context),
                  child: Text(failure.problem == UploadProblem.public ? l.artifactUploadAnyway : l.tryAgain),
                ),
            ]),
          ),
          if (item.stage == UploadStage.done && id != null)
            TextButton(onPressed: () => onOpen(id, name), child: Text(l.artifactOpen)),
          // Too late to cancel while it finishes; the space stays, so the row doesn't jump.
          Visibility(
            visible: item.stage != UploadStage.finishing,
            maintainState: true,
            maintainAnimation: true,
            maintainSize: true,
            child: IconButton(
              tooltip: item.going ? l.artifactUploadCancel(name) : l.artifactUploadDismiss(name),
              onPressed: () => uploads.dismiss(item),
              icon: Icon(AppIcons.close, size: 18, color: p.secondary),
            ),
          ),
        ]),
      ),
    );
  }
}
