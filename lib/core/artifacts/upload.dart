import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';

import '../api/api_client.dart';
import '../api/artifacts.dart';
import '../webchat/attachments.dart' show mimeFromName;
import '../webchat/chat_controller.dart' show newTurnId;
import 'cache.dart';

// Uploading files a person picked as artifacts of their own (artifacts.md §5.3; the console's `lib/artifact-upload.ts`
// and `ArtifactUploads.tsx`): hash the file, PUT it straight to storage, then make it an artifact. The app has no
// folder browsing, so files go to the person's own top level, where they are Restricted.

/// The most one artifact file may hold (the protocol's `ARTIFACT_MAX_BYTES`).
const artifactUploadMaxBytes = 200 * 1024 * 1024;

enum UploadProblem {
  empty,
  tooLarge,
  unreadable,
  orgLimit,
  tooManyPending,
  tooFast,

  /// Anyone with the link could open it, which nobody confirmed.
  public,
  unavailable,
  notEnabled,
  readOnly,
  orgViewer,
  network,
  failed,
}

/// What a failed upload shows, whether trying the same file again can help, and whether that needs a fresh key.
class UploadFailure {
  const UploadFailure(this.problem, {this.retry = false, this.newKey = false});
  final UploadProblem problem;
  final bool retry;
  final bool newKey;
}

class _Unreadable implements Exception {
  const _Unreadable();
}

class _Public implements Exception {
  const _Public();
}

/// A failed step's failure; the key is kept while the record it names can still finish.
UploadFailure uploadFailureOf(Object error) {
  if (error is _Unreadable || error is FileSystemException) return const UploadFailure(UploadProblem.unreadable);
  if (error is _Public) return const UploadFailure(UploadProblem.public, retry: true);
  if (error is NetworkException) return const UploadFailure(UploadProblem.network, retry: true);
  if (error is! ApiException) return const UploadFailure(UploadProblem.failed, retry: true);
  if (error.organizationViewer) return const UploadFailure(UploadProblem.orgViewer);
  if (error.readOnlyGrant) return const UploadFailure(UploadProblem.readOnly);
  return switch (error.code) {
    'ARTIFACT_TOO_LARGE' => const UploadFailure(UploadProblem.tooLarge),
    'ARTIFACT_ORG_LIMIT' => const UploadFailure(UploadProblem.orgLimit, retry: true),
    'ARTIFACT_UPLOADS_PENDING' => const UploadFailure(UploadProblem.tooManyPending, retry: true),
    'ARTIFACT_RATE_LIMITED' => const UploadFailure(UploadProblem.tooFast, retry: true),
    'ARTIFACT_UPLOAD_UNAVAILABLE' => const UploadFailure(UploadProblem.unavailable, retry: true),
    artifactsNotEnabled => const UploadFailure(UploadProblem.notEnabled),
    'ARTIFACT_IDEMPOTENCY_CONFLICT' => const UploadFailure(UploadProblem.failed, retry: true, newKey: true),
    _ => UploadFailure(UploadProblem.failed, retry: true, newKey: error.status == 404),
  };
}

/// A file picked to upload; [bytes] is negative when it couldn't be read. [temporary]: a copy the picker made, deleted once it is no longer needed.
typedef PickedUpload = ({String path, String name, int bytes, bool temporary});

/// [finishing]: the file is stored and becomes an artifact, which a cancel can no longer stop.
enum UploadStage { waiting, sending, finishing, done, failed }

class ArtifactUploadItem {
  ArtifactUploadItem._(this.file) : _key = newTurnId();
  final PickedUpload file;

  /// One per picked file, reused by Try again, so a lost answer never makes two artifacts.
  String _key;
  UploadStage stage = UploadStage.waiting;

  /// Bytes stored so far.
  int sent = 0;
  UploadFailure? failure;
  String? artifactId;
  bool public = false;
  bool _publicConfirmed = false;
  Completer<void>? _cancel;

  int get percent => file.bytes == 0 ? 0 : math.min(100, sent * 100 ~/ file.bytes);
  bool get going => cancellable || stage == UploadStage.finishing;
  bool get cancellable => stage == UploadStage.waiting || stage == UploadStage.sending;
}

/// One account's uploads, sent one at a time. `AppState` keeps them, so leaving the page or switching organization
/// doesn't stop them; signing out does ([dispose]).
class ArtifactUploads extends ChangeNotifier with WidgetsBindingObserver {
  ArtifactUploads(this.client, this.orgId) {
    WidgetsBinding.instance.addObserver(this);
    _away = _isAway(WidgetsBinding.instance.lifecycleState);
  }

  /// Its own, not the open organization's, which closes on a switch.
  ApiClient client;
  final String orgId;
  bool _disposed = false;
  final List<ArtifactUploadItem> items = [];
  ArtifactUploadItem? _running;

  /// The app is in the background, where the system suspends it. (The Mac never gets there.)
  bool _away = false;

  /// The upload now running was under way when the app went to the background.
  bool _leftDuring = false;

  /// The largest file an upload takes here: an artifact's own limit, or the most one PUT carries on this deployment.
  int get limit =>
      math.min(artifactUploadMaxBytes, ArtifactsAvailability.transfer(client.apiBase)?.singlePutMax ?? artifactUploadMaxBytes);

  /// What is refused before anything is sent.
  UploadFailure? refusal(PickedUpload f) => f.bytes < 0
      ? const UploadFailure(UploadProblem.unreadable)
      : f.bytes == 0
      ? const UploadFailure(UploadProblem.empty)
      : f.bytes > limit
      ? const UploadFailure(UploadProblem.tooLarge)
      : null;

  void add(Iterable<PickedUpload> files) {
    // Signed out while the picker was open.
    if (_disposed) return files.forEach(discard);
    // Finished files clear when the next ones are chosen; failures stay until dismissed.
    items.removeWhere((i) => i.stage == UploadStage.done);
    for (final f in files) {
      final item = ArtifactUploadItem._(f);
      final failure = refusal(f);
      if (failure != null) {
        item
          ..stage = UploadStage.failed
          ..failure = failure;
        discard(f);
      }
      items.add(item);
    }
    notifyListeners();
    _pump();
  }

  void retry(ArtifactUploadItem item) {
    final f = item.failure;
    if (item.stage != UploadStage.failed || f == null || !f.retry) return;
    if (f.newKey) item._key = newTurnId();
    if (f.problem == UploadProblem.public) item._publicConfirmed = true;
    _wait(item);
    notifyListeners();
    _pump();
  }

  /// Goes on with [next] after the person signed in again.
  void reconnect(ApiClient next) {
    client.close();
    client = next;
  }

  /// Cancels an upload still going, or clears a finished or failed one. One that is finishing stays.
  void dismiss(ArtifactUploadItem item) {
    if (item.stage == UploadStage.finishing) return;
    items.remove(item);
    if (identical(_running, item)) {
      if (item._cancel?.isCompleted == false) item._cancel!.complete();
    } else {
      discard(item.file);
    }
    notifyListeners();
  }

  void _wait(ArtifactUploadItem item) => item
    ..stage = UploadStage.waiting
    ..failure = null
    ..sent = 0;

  void _pump() {
    if (_running != null || _away || _disposed) return;
    final next = items.where((i) => i.stage == UploadStage.waiting).firstOrNull;
    if (next == null) return;
    _running = next;
    _leftDuring = false;
    next
      ..stage = UploadStage.sending
      ..sent = 0
      .._cancel = Completer<void>();
    notifyListeners();
    unawaited(_run(next));
  }

  Future<void> _run(ArtifactUploadItem item) async {
    try {
      final artifact = await _send(item);
      item.stage = UploadStage.done;
      discard(item.file);
      if (artifact != null) ArtifactCache.changed(artifact.id, artifact, revisionChanged: true);
    } on UploadCancelled {
      discard(item.file);
    } catch (e) {
      final failure = uploadFailureOf(e);
      if (failure.problem == UploadProblem.network && (_leftDuring || _away)) {
        // The system cut it off in the background: it goes again once the app is back.
        _wait(item);
      } else {
        item
          ..stage = UploadStage.failed
          ..failure = failure;
      }
    }
    // Dismissed, or signed out, just as it failed: nobody can try it again.
    if (!items.contains(item)) discard(item.file);
    _running = null;
    notifyListeners();
    _pump();
  }

  Future<Artifact?> _send(ArtifactUploadItem item) async {
    final cancel = item._cancel!.future;
    void check() {
      if (item._cancel!.isCompleted) throw const UploadCancelled();
    }

    final path = item.file.path;
    final file = File(path);
    final String sha;
    try {
      if (await file.length() != item.file.bytes) throw const _Unreadable();
      sha = await hash(path);
    } on FileSystemException {
      throw const _Unreadable();
    }
    check();
    final grant = await _atAllowedRate(
        () => client.createArtifactUpload(orgId,
            fileName: item.file.name,
            mediaType: mimeFromName(item.file.name),
            bytes: item.file.bytes,
            sha256: sha,
            idempotencyKey: item._key),
        cancel);
    check();
    item
      ..artifactId = grant.artifactId
      ..public = grant.public;
    final url = grant.url;
    if (url != null) {
      if (grant.public && !item._publicConfirmed) throw const _Public();
      var shown = -1;
      await client.putFile(url, grant.headers, file, item.file.bytes, cancel: cancel, onProgress: (sent) {
        item.sent = sent;
        // A row changes only with its whole percent.
        if (item.percent == shown) return;
        shown = item.percent;
        notifyListeners();
      });
    }
    check();
    item
      ..sent = item.file.bytes
      ..stage = UploadStage.finishing;
    notifyListeners();
    try {
      final (artifact, public) = await _atAllowedRate(() => client.completeArtifactUpload(orgId, grant.artifactId), null);
      item.public = public;
      return artifact;
    } on ApiException catch (e) {
      // Finished before, and no longer this person's to see.
      if (url == null && e.status == 404) return null;
      rethrow;
    }
  }

  static const _rateLimitTries = 5;

  /// Runs one CP call, waiting as long as a rate limit says before the next try, so many small files go on by
  /// themselves. Both calls are idempotent, so one that lost its answer is made once more.
  static Future<T> _atAllowedRate<T>(Future<T> Function() call, Future<void>? cancel) async {
    for (var left = _rateLimitTries; ; left--) {
      try {
        return await retryingTransient(call);
      } on ApiException catch (e) {
        if (e.code != 'ARTIFACT_RATE_LIMITED' || left <= 1) rethrow;
        final asked = e.details?['retryAfterSec'];
        final wait = Completer<void>();
        final timer = Timer(Duration(seconds: asked is num ? math.max(1, asked.ceil()) : 5), wait.complete);
        var stopped = false;
        unawaited(cancel?.then((_) {
          stopped = true;
          if (!wait.isCompleted) wait.complete();
        }));
        await wait.future;
        timer.cancel();
        if (stopped) throw const UploadCancelled();
      }
    }
  }

  static bool _isAway(AppLifecycleState? s) => s == AppLifecycleState.paused || s == AppLifecycleState.detached;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _away = _isAway(state);
    if (_away) {
      _leftDuring = _running != null;
    } else {
      _pump();
    }
  }

  /// Deletes the copy a picker made of [f]; never a file of the person's own.
  static void discard(PickedUpload f) {
    if (f.temporary) unawaited(File(f.path).delete().then<void>((_) {}, onError: (_) {}));
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  /// Stops what is going and lets go of every file.
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final i in [...items]) {
      if (identical(i, _running)) {
        if (i._cancel?.isCompleted == false) i._cancel!.complete();
      } else {
        discard(i.file);
      }
    }
    items.clear();
    _disposed = true;
    client.close();
    super.dispose();
  }

  /// The hex SHA-256 of the file at a path, read in pieces off the UI isolate.
  static Future<String> Function(String path) hash = _hash;
  static Future<String> _hash(String path) =>
      Isolate.run(() async => (await sha256.bind(File(path).openRead()).first).toString());

  @visibleForTesting
  static void debugReset() => hash = _hash;
}
