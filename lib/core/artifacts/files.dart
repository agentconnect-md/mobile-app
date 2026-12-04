import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../api/api_client.dart';
import '../api/artifacts.dart';

/// A signed store GET answered with an error status (403 once the signature expires).
class SignedFetchException implements Exception {
  SignedFetchException(this.status);
  final int status;
  @override
  String toString() => 'SignedFetchException($status)';
}

/// The most of a text entry the viewer reads (with a Range request), so a huge file never lands in memory.
const maxArtifactTextBytes = 256 * 1024;

/// What is read into the Dart heap at most; anything larger streams to a temporary file.
const maxArtifactMemoryBytes = 8 * 1024 * 1024;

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

/// The files of one revision, signed on demand. A signature is reused until it is about to expire, and a read
/// that meets a 403 signs again once and retries (signed URLs last 30 minutes).
class ArtifactFiles {
  ArtifactFiles({
    required ApiClient client,
    required String this.orgId,
    required this.artifactId,
    required this.revision,
    SignedFetch? fetch,
    DateTime Function()? now,
  }) : _signer = ((path) => client.artifactFileUrl(orgId, artifactId, revision, path)),
       fetch = fetch ?? SignedFetch(),
       _now = now ?? DateTime.now;

  /// A revision signed some other way: a share link's files go through `/artifact-shares/file`.
  ArtifactFiles.signedBy(
    Future<ArtifactFileUrl> Function(String path) signer, {
    required this.artifactId,
    required this.revision,
    SignedFetch? fetch,
    DateTime Function()? now,
  }) : orgId = null,
       _signer = signer,
       fetch = fetch ?? SignedFetch(),
       _now = now ?? DateTime.now;

  /// The organization whose artifact routes sign these files; null for a share link's.
  final String? orgId;
  final String artifactId;
  final int revision;
  final SignedFetch fetch;
  final Future<ArtifactFileUrl> Function(String path) _signer;
  final DateTime Function() _now;
  final Map<String, ArtifactFileUrl> _signed = {};
  final List<Directory> _temps = [];

  /// A signed URL for [path] (a manifest path); [fresh] signs again.
  Future<ArtifactFileUrl> sign(String path, {bool fresh = false}) async {
    final have = _signed[path];
    if (!fresh && have != null && !have.stale(_now())) return have;
    final f = await _signer(path);
    _signed[path] = f;
    return f;
  }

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

  /// The first [max] bytes of [path].
  Future<({Uint8List bytes, bool truncated})> head(String path, {int max = maxArtifactTextBytes}) =>
      withUrl(path, (url) => fetch.head(url, max));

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
