import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../api/artifacts.dart';
import 'revision_cache.dart';

/// A signed store GET answered with an error status (403 once the signature expires).
class SignedFetchException implements Exception {
  SignedFetchException(this.status);
  final int status;
  @override
  String toString() => 'SignedFetchException($status)';
}

/// A fetched file whose bytes are not the ones the manifest names (its sha256 or length differs).
class ArtifactFileMismatch implements Exception {
  const ArtifactFileMismatch(this.path);
  final String path;
  @override
  String toString() => 'ArtifactFileMismatch($path)';
}

/// Streams [file] through sha256 and compares it, and its length, with the manifest.
Future<void> verifyArtifactFile(File file, ArtifactFile entry) async {
  if (await file.length() != entry.bytes) throw ArtifactFileMismatch(entry.path);
  final digest = await sha256.bind(file.openRead()).first;
  if (digest.toString() != entry.sha256.toLowerCase()) throw ArtifactFileMismatch(entry.path);
}

/// The most of a text entry the viewer reads (with a Range request), so a huge file never lands in memory.
const maxArtifactTextBytes = 256 * 1024;

/// What is read into the Dart heap at most; anything larger streams to a temporary file.
const maxArtifactMemoryBytes = 8 * 1024 * 1024;

/// An image or PDF this large or smaller is saved whole when a member opens it; a larger PDF reads by range.
const maxArtifactSavedOnOpenBytes = 32 * 1024 * 1024;

/// Reads signed store URLs. They carry their own signature: no app credentials are sent, and neither the URL nor
/// the bytes are logged.
class SignedFetch {
  SignedFetch({HttpClient? client}) : _http = client ?? (HttpClient()..connectionTimeout = const Duration(seconds: 15));
  final HttpClient _http;

  Future<HttpClientResponse> _open(Uri url, {String? range}) async {
    try {
      final req = await _http.getUrl(url);
      req.followRedirects = true;
      if (range != null) req.headers.set(HttpHeaders.rangeHeader, range);
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (res.statusCode != 200 && res.statusCode != 206) {
        await res.drain<void>().catchError((_) {});
        throw SignedFetchException(res.statusCode);
      }
      return res;
    } on SocketException {
      throw NetworkException();
    } on TimeoutException {
      throw NetworkException();
    } on TlsException {
      throw NetworkException();
    } on HttpException {
      throw NetworkException();
    }
  }

  /// The first [max] bytes, and whether the file goes on past them. A store that ignores the Range header sends
  /// the whole body; reading stops at [max] all the same.
  Future<({Uint8List bytes, bool truncated})> head(Uri url, int max) async {
    final res = await _open(url, range: 'bytes=0-${max - 1}');
    final total = _totalOf(res);
    final out = BytesBuilder(copy: false);
    var more = false;
    try {
      await for (final chunk in res.timeout(const Duration(seconds: 60))) {
        final room = max - out.length;
        if (chunk.length > room) {
          out.add(chunk.sublist(0, room));
          more = true;
          break;
        }
        out.add(chunk);
      }
    } on TimeoutException {
      throw NetworkException();
    } on HttpException {
      throw NetworkException();
    }
    final bytes = out.takeBytes();
    return (bytes: bytes, truncated: more || (total != null && total > bytes.length));
  }

  /// Streams the body into [dest] and returns its length; [onProgress] gets the bytes so far and the total when
  /// known. Each chunk is written before the next is read, so a slow disk holds the network back rather than
  /// letting chunks pile up in memory. A [cancel] that completes stops the download and deletes the partial file.
  Future<int> toFile(Uri url, File dest, {void Function(int received, int? total)? onProgress, Future<void>? cancel}) async {
    final res = await _open(url);
    final total = res.contentLength >= 0 ? res.contentLength : null;
    var cancelled = false;
    cancel?.then((_) => cancelled = true);
    var received = 0;
    final out = await dest.open(mode: FileMode.write);
    try {
      await for (final chunk in res.timeout(const Duration(seconds: 60))) {
        if (cancelled) break;
        await out.writeFrom(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
    } on TimeoutException {
      throw NetworkException();
    } on SocketException {
      throw NetworkException();
    } on HttpException {
      throw NetworkException();
    } finally {
      await out.close();
    }
    if (cancelled) {
      await dest.delete().catchError((_) => dest);
      throw const DownloadCancelled();
    }
    return received;
  }

  void close() => _http.close(force: true);

  static int? _totalOf(HttpClientResponse res) {
    final range = res.headers.value(HttpHeaders.contentRangeHeader);
    final m = range == null ? null : RegExp(r'/(\d+)\s*$').firstMatch(range);
    if (m != null) return int.tryParse(m.group(1)!);
    return res.statusCode == 200 && res.contentLength >= 0 ? res.contentLength : null;
  }
}

class DownloadCancelled implements Exception {
  const DownloadCancelled();
}

/// The CP's batch signing limit (mobile-artifacts.md S2).
const artifactSignBatchMax = 200;

/// Signs one manifest path of a revision.
typedef ArtifactSigner = Future<ArtifactFileUrl> Function(String path);

/// Signs 1–[artifactSignBatchMax] distinct manifest paths of a revision in one request.
typedef ArtifactBatchSigner = Future<List<ArtifactFileUrl>> Function(List<String> paths);

/// One revision's signed URLs (the console's `batchSignedFileUrl`): once the manifest is known, the first read signs
/// its chunk of up to 200 paths in one request, each URL is reused until a minute before it expires, an expired or
/// [fresh] one signs singly, and a CP without the batch route (404 or 405) signs singly from then on.
class RevisionSigner {
  RevisionSigner(this._single, {this._batch, DateTime Function()? now}) : _now = now ?? DateTime.now;
  final ArtifactSigner _single;
  final ArtifactBatchSigner? _batch;
  final DateTime Function() _now;
  final Map<String, ArtifactFileUrl> _signed = {};
  final Map<int, Future<void>> _chunks = {};
  List<String> _paths = const [];
  Map<String, int> _chunkOf = const {};
  bool _batching = false;

  /// The revision's manifest paths; the first call with two or more turns batching on.
  void manifest(Iterable<String> paths) {
    if (_batch == null || _paths.isNotEmpty) return;
    final distinct = paths.toSet().toList();
    if (distinct.length < 2) return;
    _paths = distinct;
    _chunkOf = {for (var i = 0; i < distinct.length; i++) distinct[i]: i ~/ artifactSignBatchMax};
    _batching = true;
  }

  /// A signed URL for [path]; [fresh] signs it again singly.
  Future<ArtifactFileUrl> sign(String path, {bool fresh = false}) async {
    if (!fresh) {
      final index = _chunkOf[path];
      // Each chunk is batch-signed once; a URL that expires after that re-signs singly below.
      if (index != null) await (_batching ? _signChunk(index) : _chunks[index]);
      final have = _signed[path];
      if (have != null && !have.stale(_now())) return have;
    }
    final f = await _single(path);
    _remember(path, f);
    return f;
  }

  void _remember(String path, ArtifactFileUrl f) {
    if (f.expiresAt != null) _signed[path] = f;
  }

  Future<void> _signChunk(int index) => _chunks.putIfAbsent(index, () async {
    final from = index * artifactSignBatchMax;
    final chunk = _paths.sublist(from, (from + artifactSignBatchMax).clamp(0, _paths.length));
    try {
      final files = await _batch!(chunk);
      for (final f in files) {
        _remember(f.file.path, f);
      }
    } on ApiException catch (e) {
      // An older CP has no batch route, so every read signs singly from then on.
      if (e.status == 404 || e.status == 405) {
        _batching = false;
      } else {
        _chunks.remove(index);
      }
    } catch (_) {
      // The reads waiting on it sign singly; a later read asks for the chunk again.
      _chunks.remove(index);
    }
  });

  static final Map<String, RevisionSigner> _members = {};
  static const _kept = 16;

  /// A member's signer for one revision, shared by every reader of it (the viewer, a download) while it is among
  /// the few used last.
  static RevisionSigner member(ApiClient client, String orgId, String artifactId, int revision) {
    final key = '${identityHashCode(client)}|$orgId|$artifactId|$revision';
    final have = _members.remove(key);
    final signer = have ??
        RevisionSigner(
          (path) => client.artifactFileUrl(orgId, artifactId, revision, path),
          batch: (paths) => client.signArtifactFiles(orgId, artifactId, revision, paths),
        );
    _members[key] = signer;
    while (_members.length > _kept) {
      _members.remove(_members.keys.first);
    }
    return signer;
  }

  @visibleForTesting
  static void debugReset() => _members.clear();
}

/// The files of one revision, signed through a [RevisionSigner]. A read that meets a 403 signs again once and retries
/// (signed URLs last 30 minutes).
class ArtifactFiles {
  ArtifactFiles({
    required ApiClient client,
    required String this.orgId,
    required this.artifactId,
    required this.revision,
    SignedFetch? fetch,
    RevisionSigner? signer,
    this.saved,
    this.offline = false,
  }) : signer = signer ?? RevisionSigner.member(client, orgId, artifactId, revision),
       fetch = fetch ?? SignedFetch();

  /// A revision signed some other way: a share link's files go through `/artifact-shares/file(s)`.
  ArtifactFiles.signedBy(
    this.signer, {
    required this.artifactId,
    required this.revision,
    SignedFetch? fetch,
  }) : orgId = null,
       saved = null,
       offline = false,
       fetch = fetch ?? SignedFetch();

  /// The organization whose artifact routes sign these files; null for a share link's.
  final String? orgId;
  final String artifactId;
  final int revision;
  final SignedFetch fetch;
  final RevisionSigner signer;
  final List<Directory> _temps = [];

  /// Where a member's revision is saved for offline reading, and under whom; null for a share link's.
  ({ArtifactRevisionCache cache, String owner})? saved;

  /// Reading the saved copy only: anything not saved fails as a [NetworkException] would.
  bool offline;
  final Map<String, ArtifactFile> _manifest = {};

  /// The revision's manifest, once read: reads from then on are batch-signed, and saved where [saved] says.
  void manifest(Iterable<ArtifactFile> files) {
    for (final f in files) {
      _manifest.putIfAbsent(f.path, () => f);
    }
    signer.manifest(files.map((f) => f.path));
  }

  /// The checked saved copy of [path], or null.
  Future<File?> savedCopy(String path) async {
    final s = saved;
    final f = _manifest[path];
    if (s == null || f == null) return null;
    return s.cache.file(s.owner, artifactId, revision, f);
  }

  /// Whether reading [path] whole would save it: a member's file the cache takes, no larger than [max].
  bool savesOnRead(String path, {int max = maxArtifactSavedOnOpenBytes}) {
    final f = _manifest[path];
    final s = saved;
    return s != null && f != null && f.bytes <= max && s.cache.fits(f);
  }

  /// [path] whole on disk for a viewer: the saved copy, else fetched into the cache when [savesOnRead], else a
  /// temporary [download]. Offline, only the saved copy.
  Future<File> local(String path, {void Function(int received, int? total)? onProgress}) async {
    final have = await savedCopy(path);
    if (have != null) return have;
    if (offline) throw NetworkException();
    final s = saved;
    if (s != null && savesOnRead(path)) {
      final kept = await s.cache.put(s.owner, artifactId, revision, _manifest[path]!,
          (dest) => withUrl(path, (url) => fetch.toFile(url, dest, onProgress: onProgress)));
      if (kept != null) return kept;
    }
    return download(path, onProgress: onProgress);
  }

  /// A signed URL for [path] (a manifest path); [fresh] signs again.
  Future<ArtifactFileUrl> sign(String path, {bool fresh = false}) => signer.sign(path, fresh: fresh);

  /// Runs [use] with [path]'s URL, signing again and retrying once when the store answers 403.
  Future<T> withUrl<T>(String path, Future<T> Function(Uri url) use) async {
    final first = await sign(path);
    try {
      return await use(first.url);
    } on SignedFetchException catch (e) {
      if (e.status != 403) rethrow;
      return use((await sign(path, fresh: true)).url);
    }
  }

  /// The first [max] bytes of [path]: from the saved copy, or a member's file up to [maxArtifactMemoryBytes] saved
  /// whole first, else with a Range request.
  Future<({Uint8List bytes, bool truncated})> head(String path, {int max = maxArtifactTextBytes}) async {
    final have = await savedCopy(path);
    if (have != null) return _headOf(have, max);
    if (offline) throw NetworkException();
    if (savesOnRead(path, max: maxArtifactMemoryBytes)) return _headOf(await local(path), max);
    return withUrl(path, (url) => fetch.head(url, max));
  }

  /// Why [path] can't be read now, or null when its first byte arrives: what a viewer that only says it failed (the
  /// PDF viewer, the host page) ran into.
  Future<Object?> probe(String path) async {
    try {
      await withUrl(path, (url) => fetch.head(url, 1));
      return null;
    } catch (e) {
      return e;
    }
  }

  static Future<({Uint8List bytes, bool truncated})> _headOf(File file, int max) async {
    final raf = await file.open();
    try {
      final length = await raf.length();
      return (bytes: await raf.read(max), truncated: length > max);
    } finally {
      await raf.close();
    }
  }

  /// [path] streamed into a temporary file of its own name, in a folder (under [into], else the system's temporary
  /// folder) that [dispose] (or the caller) deletes.
  Future<File> download(
    String path, {
    void Function(int received, int? total)? onProgress,
    Future<void>? cancel,
    Directory? into,
  }) async {
    final dir = await (into ?? Directory.systemTemp).createTemp('artifact-');
    _temps.add(dir);
    final file = File('${dir.path}/${_safeName(artifactFileName(path))}');
    try {
      await withUrl(path, (url) => fetch.toFile(url, file, onProgress: onProgress, cancel: cancel));
    } catch (_) {
      await _remove(dir);
      rethrow;
    }
    return file;
  }

  /// Deletes the folder a [download] went into.
  Future<void> discard(File file) => _remove(file.parent);

  Future<void> _remove(Directory dir) async {
    _temps.remove(dir);
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  }

  /// Deletes every temporary file this revision downloaded.
  Future<void> dispose() async {
    for (final d in [..._temps]) {
      await _remove(d);
    }
    fetch.close();
  }

  static String _safeName(String name) {
    final s = name.replaceAll(RegExp(r'[\u0000-\u001f\u007f/\\:*?"<>|]+'), '-').trim();
    return s.isEmpty || s == '.' || s == '..' ? 'artifact' : s;
  }
}
