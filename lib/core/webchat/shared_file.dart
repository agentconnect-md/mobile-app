import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../api/api_client.dart';
import '../api/artifacts.dart';
import '../artifacts/files.dart';
import 'attachments.dart';

/// A file an agent shared, as the `[shared: …]` line at the end of its message names it.
class SharedFile {
  const SharedFile({
    required this.path,
    this.root,
    required this.name,
    required this.mimeType,
    required this.bytes,
    required this.sha256,
  });

  /// Where the file is in the session's workspace (or in [root]); null when the marker names a place no download
  /// reaches, so the card shows the file without an action.
  final String? path;

  /// The session files area (`uploads`, `outputs`) the path is in, instead of the checkout.
  final String? root;
  final String name;
  final String mimeType;
  final int bytes;

  /// The digest the share recorded: its first 16 hex characters or more.
  final String sha256;
}

final _markerRe =
    RegExp(r'(?:^|\n)\[shared: ([^\n]+) \(([^()\n]+), (\d{1,15}) bytes, sha256:([0-9a-f]{16,64})\)\]$');
final _areaRe = RegExp(r'^files:(uploads|outputs)/(.+)$');

/// The marker on a text's last line and the caption before it, or null when the text ends in none: the console's
/// `sharedFileMarker` (agentconnect `packages/web/src/lib/shared-file.ts`). Only an agent's message is read for it.
({String caption, SharedFile file})? sharedFileMarker(String text) {
  if (!text.contains('[shared: ')) return null;
  final m = _markerRe.firstMatch(text);
  if (m == null) return null;
  final raw = m.group(1)!;
  final area = _areaRe.firstMatch(raw);
  final path = area?.group(2) ?? raw;
  final name = path.split('/').where((s) => s.isNotEmpty).lastOrNull ?? path;
  return (
    caption: text.substring(0, m.start).trimRight(),
    file: SharedFile(
      path: _reachable(path),
      root: area?.group(1),
      name: name,
      mimeType: m.group(2)!,
      bytes: int.parse(m.group(3)!),
      sha256: m.group(4)!,
    ),
  );
}

/// [path] as a workspace read takes it; null for one outside the workspace.
String? _reachable(String path) {
  if (path.startsWith('/') || path.contains(r'\')) return null;
  final parts = path.split('/').where((s) => s.isNotEmpty && s != '.').toList();
  return parts.isEmpty || parts.contains('..') ? null : parts.join('/');
}

/// Why a shared file could not be fetched.
enum SharedFileRefusal { tooLarge, changed, gone, unsupported, expired, uploading, failed }

class SharedFileRefused implements Exception {
  const SharedFileRefused(this.reason);
  final SharedFileRefusal reason;
  @override
  String toString() => 'SharedFileRefused(${reason.name})';
}

/// Reads the bytes an agent shared, in the console's order. A picture comes from where its own descriptor says.
/// Anything else is the copy kept when it was shared, which outlives later changes of the file, then the session's
/// workspace. Every byte is checked against the shared length and digest, so a changed file is refused, never shown
/// as the shared one.
class SharedFileReader {
  SharedFileReader({
    required this.client,
    required this.orgId,
    required this.agentId,
    required this.sessionId,
    this.file,
    this.image,
    this.fetch,
  });
  final ApiClient client;
  final String orgId;
  final String agentId;
  final String sessionId;
  final SharedFile? file;
  final ImageAttachment? image;

  /// Reads the signed URLs; one of its own when null.
  final SignedFetch? fetch;

  /// Whether there is anything to ask for.
  static bool reachable(SharedFile? file, ImageAttachment? image) =>
      file?.path != null || image?.original?.kind == 'inline' || image?.original?.kind == 'cache';

  /// The file in a temporary folder of its own under [into] (else the system's), under its own name. The caller
  /// deletes it with [discard].
  Future<File> download({Future<void>? cancel, Directory? into}) async {
    var cancelled = false;
    unawaited(cancel?.then((_) => cancelled = true));
    final dir = await (into ?? Directory.systemTemp).createTemp('shared-');
    final out = File('${dir.path}/${_fileName(name)}');
    try {
      await _read(out, cancel);
      if (cancelled) throw const DownloadCancelled();
      return out;
    } catch (_) {
      await discard(out);
      rethrow;
    }
  }

  /// Deletes what [download] made.
  static Future<void> discard(File file) async {
    try {
      await file.parent.delete(recursive: true);
    } catch (_) {}
  }

  static String _fileName(String name) {
    final s = sanitizeFileName(name);
    return s == '.' || s == '..' ? 'file' : s;
  }

  String get name => image?.original?.name ?? file?.name ?? image?.name ?? 'file';

  Future<void> _read(File out, Future<void>? cancel) async {
    final original = image?.original;
    if (original?.kind == 'inline') {
      final bytes = image!.bytes;
      if (bytes == null) throw const SharedFileRefused(SharedFileRefusal.failed);
      await out.writeAsBytes(bytes);
      return;
    }
    if (original != null && original.kind == 'cache' && original.status != 'upload_failed') {
      return _original(original, out, cancel);
    }
    final f = file;
    if (f == null || f.path == null) throw const SharedFileRefused(SharedFileRefusal.failed);
    if (original == null && await _snapshot(f, out, cancel)) return;
    final Uint8List bytes;
    try {
      bytes = await client.fileBytes(orgId, agentId, f.path!, sessionId: sessionId, root: f.root, sha256: f.sha256);
    } on ApiException catch (e) {
      throw SharedFileRefused(switch (e.code) {
        'WORKSPACE_FILE_TOO_LARGE' => SharedFileRefusal.tooLarge,
        'WORKSPACE_FILE_CHANGED' => SharedFileRefusal.changed,
        'WORKSPACE_FILE_NOT_FOUND' => SharedFileRefusal.gone,
        'DAEMON_FEATURE_MISSING' || 'WORKSPACE_SANDBOX_OUTDATED' => SharedFileRefusal.unsupported,
        _ => SharedFileRefusal.failed,
      });
    }
    await out.writeAsBytes(bytes);
    // A server that doesn't know `sha256` answers whatever the file holds now.
    await _check(out, f.bytes, f.sha256);
  }

  /// The copy kept when the file was shared; false when there is none, or it can't be read now.
  Future<bool> _snapshot(SharedFile f, File out, Future<void>? cancel) async {
    try {
      final url = await client.sessionSharedFile(orgId, sessionId, f.sha256, f.name);
      if (url == null) return false;
      await _store(url, out, cancel);
      await _check(out, f.bytes, f.sha256);
      return true;
    } on DownloadCancelled {
      rethrow;
    } catch (_) {
      return false;
    }
  }

  Future<void> _original(SharedImageOriginal o, File out, Future<void>? cancel) async {
    final ({String? status, Uri? url}) got;
    try {
      got = await client.sharedImageOriginal(orgId, sessionId, o.attachmentId!);
    } on ApiException catch (e) {
      throw SharedFileRefused(
          e.code == 'DAEMON_FEATURE_MISSING' ? SharedFileRefusal.unsupported : SharedFileRefusal.failed);
    }
    final url = got.url;
    if (url == null) {
      throw SharedFileRefused(switch (got.status) {
        'pending' => SharedFileRefusal.uploading,
        'upload_failed' => SharedFileRefusal.failed,
        _ => SharedFileRefusal.expired,
      });
    }
    try {
      await _store(url, out, cancel);
    } on SignedFetchException catch (e) {
      throw SharedFileRefused(
          e.status == 403 || e.status == 404 ? SharedFileRefusal.expired : SharedFileRefusal.failed);
    }
    await _check(out, o.bytes!, o.sha256!);
  }

  Future<void> _store(Uri url, File out, Future<void>? cancel) async {
    final own = fetch == null ? SignedFetch() : null;
    try {
      await (fetch ?? own!).toFile(url, out, cancel: cancel);
    } finally {
      own?.close();
    }
  }

  static Future<void> _check(File file, int bytes, String digest) async {
    if (await file.length() != bytes) throw const SharedFileRefused(SharedFileRefusal.changed);
    final got = await sha256.bind(file.openRead()).first;
    if (!got.toString().startsWith(digest.toLowerCase())) throw const SharedFileRefused(SharedFileRefusal.changed);
  }
}

/// What "Copy text" and a list's preview take of an agent's message: without the line that stands for a file or an artifact.
String messageCopyText(String text) {
  final caption = parseArtifactMarker(text)?.caption.trimRight();
  if (caption != null) return caption.isEmpty ? text : caption;
  final shared = sharedFileMarker(text);
  if (shared == null) return text;
  return shared.caption.isEmpty ? shared.file.name : shared.caption;
}
