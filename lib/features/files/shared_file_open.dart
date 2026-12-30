import 'dart:io';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/api/artifacts.dart' show bareMediaType;
import '../../core/artifacts/cellular.dart';
import '../../core/artifacts/web_host_native.dart';
import '../../core/webchat/shared_file.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/platform.dart';
import 'file_kind.dart';

/// What a person reads when a shared file can't be fetched (the console's wording).
String sharedFileRefusal(AppLocalizations l, Object error) => switch (error) {
      SharedFileRefused(reason: SharedFileRefusal.tooLarge) => l.sharedFileTooLarge,
      SharedFileRefused(reason: SharedFileRefusal.changed) => l.sharedFileChanged,
      SharedFileRefused(reason: SharedFileRefusal.gone) => l.sharedFileGone,
      SharedFileRefused(reason: SharedFileRefusal.unsupported) => l.sharedFileUnsupported,
      SharedFileRefused(reason: SharedFileRefusal.expired) => l.sharedFileExpired,
      SharedFileRefused(reason: SharedFileRefusal.uploading) => l.sharedFileUploading,
      _ => l.sharedFileFailed,
    };

/// Where a share sheet points on the Mac and an iPad: the control it came from.
Rect? shareOrigin(BuildContext context) {
  final box = context.findRenderObject() as RenderBox?;
  return box == null || !box.hasSize ? null : box.localToGlobal(Offset.zero) & box.size;
}

/// Asks before a large download over a cellular network; false when the person says no.
Future<bool> askSharedFileDownload(BuildContext context, int bytes) async {
  if (!await CellularAsk.shouldAsk(bytes)) return true;
  if (!context.mounted) return false;
  final l = AppLocalizations.of(context);
  final ok = await confirmDialog(
    context,
    title: l.artifactCellularDownloadTitle(formatBytes(bytes)),
    body: l.artifactCellularDownloadBody,
    cancel: l.cancel,
    confirm: l.artifactDownload,
  );
  return ok == true;
}

/// Hands a fetched file to the system share sheet, which saves it to Files (or Downloads) or sends it on.
Future<void> saveSharedFile(File file, {required String name, required String mimeType, Rect? origin}) =>
    SharePlus.instance.share(ShareParams(
      files: [XFile(file.path, mimeType: bareMediaType(mimeType), name: name)],
      sharePositionOrigin: origin,
    ));

/// Opens a fetched file the app has no preview for: QuickLook on iOS and the Mac, an app the person picks on Android.
Future<void> openSharedFileElsewhere(BuildContext context, File file,
    {required String name, required String mimeType}) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final driver = ArtifactHostDriver.instance;
  if (isApple) {
    if (!await driver.quickLook(file, title: name)) {
      messenger?.showSnackBar(SnackBar(content: Text(l.artifactPreviewFailed)));
    }
    return;
  }
  final ok = await confirmDialog(context,
      title: l.artifactOpenWithTitle, body: l.artifactOpenWithBody, cancel: l.cancel, confirm: l.artifactOpenWithConfirm);
  if (ok != true) return;
  // Only this folder is readable by the app the person picks; the app empties it when it starts.
  final dir = await driver.handOffDir();
  final own = dir == null ? null : await dir.createTemp('shared-');
  final copy = own == null ? null : await file.copy('${own.path}/${file.uri.pathSegments.last}');
  if (copy == null || !await driver.openWith(copy, bareMediaType(mimeType))) {
    await own?.delete(recursive: true);
    messenger?.showSnackBar(SnackBar(content: Text(l.artifactOpenWithFailed)));
  }
}
