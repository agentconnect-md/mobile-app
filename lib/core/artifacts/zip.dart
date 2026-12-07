import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';

import '../api/artifacts.dart';
import 'files.dart';

/// A revision holds at most this many files (artifacts.md §10.2, the protocol's `ARTIFACT_MAX_FILES`).
const artifactMaxFiles = 200;

/// A revision holds at most this many bytes (artifacts.md §10.2, the protocol's `ARTIFACT_MAX_BYTES`).
const artifactMaxBytes = 200 * 1024 * 1024;

/// Files fetched at once, as the console's zip download does it with six.
const _fetchConcurrency = 4;

/// The bytes a revision's manifest adds up to.
int artifactManifestBytes(Iterable<ArtifactFile> files) => files.fold(0, (sum, f) => sum + f.bytes);

/// A zip's file name from the artifact title (the console's `artifactZipName`): characters file systems refuse
/// become `-`.
String artifactZipName(String title) {
  var base = title
      .replaceAll(RegExp(r'[\u0000-\u001f\u007f/\\:*?"<>|]+'), '-')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .replaceFirst(RegExp(r'^\.+'), '');
  if (base.length > 120) base = base.substring(0, 120);
  base = base.trim();
  return '${base.isEmpty ? 'artifact' : base}.zip';
}

/// A revision past [artifactMaxFiles] or [artifactMaxBytes], refused before anything is fetched.
class ArtifactZipTooLarge implements Exception {
  const ArtifactZipTooLarge({required this.files, required this.bytes});
  final int files;
  final int bytes;
  @override
  String toString() => 'ArtifactZipTooLarge($files files, $bytes bytes)';
}

/// A fetched file whose bytes are not the ones the manifest names (its sha256 or length differs).
class ArtifactFileMismatch implements Exception {
  const ArtifactFileMismatch(this.path);
  final String path;
  @override
  String toString() => 'ArtifactFileMismatch($path)';
}

enum ArtifactZipPhase { downloading, zipping }

/// How far a zip download is: files done of the total, and bytes fetched of the manifest's total.
class ArtifactZipProgress {
  const ArtifactZipProgress({
    required this.phase,
    required this.filesDone,
    required this.filesTotal,
    required this.bytesDone,
    required this.bytesTotal,
  });
  final ArtifactZipPhase phase;
  final int filesDone;
  final int filesTotal;
  final int bytesDone;
  final int bytesTotal;

  /// From 0 to 1 within the current phase.
  double get fraction => switch (phase) {
        ArtifactZipPhase.downloading => bytesTotal <= 0 ? 0 : (bytesDone / bytesTotal).clamp(0, 1).toDouble(),
        ArtifactZipPhase.zipping => filesTotal <= 0 ? 0 : (filesDone / filesTotal).clamp(0, 1).toDouble(),
      };
}

/// Media types that are compressed already, stored rather than deflated (the console's list).
final _compressedRe = RegExp(
    r'^(image/(png|jpeg|gif|webp|avif)|video/|audio/|application/(zip|gzip|pdf|x-7z-compressed|vnd\.openxmlformats))');

bool _alreadyCompressed(String mediaType) => _compressedRe.hasMatch(mediaType.toLowerCase());

/// A manifest path is a relative path of plain segments; anything else would unzip outside its folder.
bool _safeEntryPath(String path) {
  if (path.isEmpty || path.startsWith('/') || path.contains(r'\')) return false;
  return path.split('/').every((s) => s.isNotEmpty && s != '.' && s != '..');
}

/// Every file of a revision fetched (signed one by one through [files]), checked against the manifest's sha256 and
/// zipped under its manifest path into a temporary file named after [title]. Bytes go network → disk → zip and are
/// never held whole in memory; the zip is written in a background isolate. A [cancel] that completes stops it and
/// deletes everything it wrote. The caller deletes the returned file's folder ([discardArtifactZip]).
Future<File> zipArtifactRevision(
  ArtifactFiles files,
  List<ArtifactFile> manifest, {
  required String title,
  void Function(ArtifactZipProgress progress)? onProgress,
  Future<void>? cancel,
  Directory? into,
}) async {
  final total = artifactManifestBytes(manifest);
  if (manifest.length > artifactMaxFiles || total > artifactMaxBytes) {
    throw ArtifactZipTooLarge(files: manifest.length, bytes: total);
  }
  for (final f in manifest) {
    if (!_safeEntryPath(f.path)) throw ArtifactFileMismatch(f.path);
  }
  final stop = Completer<void>();
  var cancelled = false;
  cancel?.then((_) {
    cancelled = true;
    if (!stop.isCompleted) stop.complete();
  });
  final dir = await (into ?? Directory.systemTemp).createTemp('artifact-zip-');
  final stage = await Directory('${dir.path}/stage').create();
  final staged = List<File?>.filled(manifest.length, null);
  try {
    final received = List<int>.filled(manifest.length, 0);
    var done = 0;
    void report(ArtifactZipPhase phase, int filesDone) => onProgress?.call(ArtifactZipProgress(
          phase: phase,
          filesDone: filesDone,
          filesTotal: manifest.length,
          bytesDone: received.fold(0, (a, b) => a + b),
          bytesTotal: total,
        ));
    report(ArtifactZipPhase.downloading, 0);

    Object? failure;
    StackTrace? failureStack;
    var next = 0;
    Future<void> worker() async {
      while (next < manifest.length && failure == null && !stop.isCompleted) {
        final i = next++;
        final entry = manifest[i];
        try {
          final file = await files.download(entry.path,
              into: stage, cancel: stop.future, onProgress: (n, _) {
            received[i] = n;
            report(ArtifactZipPhase.downloading, done);
          });
          staged[i] = file;
          await _verify(file, entry);
          done++;
          report(ArtifactZipPhase.downloading, done);
        } catch (e, st) {
          // The first failure stops the others; a cancel they then report is not the cause.
          if (failure == null) {
            failure = e;
            failureStack = st;
          }
          if (!stop.isCompleted) stop.complete();
        }
      }
    }

    await Future.wait([for (var w = 0; w < _fetchConcurrency && w < manifest.length; w++) worker()]);
    if (cancelled) throw const DownloadCancelled();
    if (failure != null) Error.throwWithStackTrace(failure!, failureStack!);

    report(ArtifactZipPhase.zipping, 0);
    final zip = File('${dir.path}/${artifactZipName(title)}');
    await _zipInIsolate(
      zip.path,
      [
        for (var i = 0; i < manifest.length; i++)
          (staged[i]!.path, manifest[i].path, _alreadyCompressed(manifest[i].mediaType)),
      ],
      stop.future,
      (n) => report(ArtifactZipPhase.zipping, n),
    );
    if (cancelled) throw const DownloadCancelled();
    return zip;
  } catch (_) {
    await _deleteDir(dir);
    rethrow;
  } finally {
    for (final f in staged) {
      if (f != null) await files.discard(f);
    }
    await _deleteDir(stage);
  }
}

/// Deletes the folder [zipArtifactRevision] wrote [zip] into.
Future<void> discardArtifactZip(File zip) => _deleteDir(zip.parent);

Future<void> _deleteDir(Directory dir) async {
  try {
    await dir.delete(recursive: true);
  } catch (_) {}
}

/// Streams [file] through sha256 and compares it, and its length, with the manifest.
Future<void> _verify(File file, ArtifactFile entry) async {
  if (await file.length() != entry.bytes) throw ArtifactFileMismatch(entry.path);
  final digest = await sha256.bind(file.openRead()).first;
  if (digest.toString() != entry.sha256.toLowerCase()) throw ArtifactFileMismatch(entry.path);
}

/// Zips [entries] (staged file, zip path, stored) into [zipPath] in a background isolate, so deflating a large file
/// never stalls the UI; [onZipped] gets the count of entries written. A [stop] that completes kills the isolate.
Future<void> _zipInIsolate(
  String zipPath,
  List<(String, String, bool)> entries,
  Future<void> stop,
  void Function(int zipped) onZipped,
) async {
  final port = ReceivePort();
  final done = Completer<void>();
  // It may fail before it is awaited (a cancel while the isolate starts).
  done.future.ignore();
  Isolate? isolate;
  port.listen((m) {
    if (done.isCompleted) return;
    if (m is int) {
      onZipped(m);
    } else if (m == true) {
      done.complete();
    } else if (m is List) {
      done.completeError(StateError('zip failed: ${m.first}'));
    } else {
      done.completeError(StateError('zip stopped'));
    }
  });
  unawaited(stop.then((_) {
    isolate?.kill(priority: Isolate.immediate);
    if (!done.isCompleted) done.completeError(const DownloadCancelled());
  }));
  try {
    isolate = await Isolate.spawn(_zipWorker, (port.sendPort, zipPath, entries),
        onError: port.sendPort, onExit: port.sendPort, debugName: 'artifact-zip');
    if (done.isCompleted) isolate.kill(priority: Isolate.immediate);
    await done.future;
  } finally {
    port.close();
  }
}

void _zipWorker((SendPort, String, List<(String, String, bool)>) args) {
  final (port, zipPath, entries) = args;
  final zip = ZipFileEncoder()..create(zipPath, level: DeflateLevel.defaultCompression);
  var n = 0;
  for (final (source, name, stored) in entries) {
    final input = InputFileStream(source);
    try {
      final entry = ArchiveFile.stream(name, input)..lastModTime = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      if (stored) entry.compression = CompressionType.none;
      zip.addArchiveFile(entry);
    } finally {
      input.closeSync();
    }
    // Each staged copy goes once it is in the zip, so the disk holds little more than the zip.
    File(source).deleteSync();
    port.send(++n);
  }
  zip.closeSync();
  port.send(true);
}
