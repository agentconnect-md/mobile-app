import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../api/artifacts.dart';
import '../api/models.dart' show FileTransferConfig;

/// Whether each deployment offers artifacts (`runtime-config`'s `artifacts.enabled`), asked once per server. Every
/// artifact entry point is gated on it; a server too old to say has none.
class ArtifactsAvailability {
  ArtifactsAvailability._();
  static final Map<String, bool> _known = {};
  static final Map<String, ArtifactMobileHost?> _hosts = {};
  static final Map<String, String?> _contentDomains = {};
  static final Map<String, bool> _meetings = {};
  static final Map<String, Future<bool>> _asking = {};
  static final Map<String, Object> _failures = {};

  /// What is known about [apiBase] without asking; null until asked.
  static bool? known(String apiBase) => _known[apiBase];

  static Future<bool> of(ApiClient client) {
    final base = client.apiBase;
    final k = _known[base];
    if (k != null) return SynchronousFuture(k);
    return _asking.putIfAbsent(base, () async {
      try {
        final config = await client.runtimeConfig();
        _known[base] = config.artifactsEnabled;
        _hosts[base] = config.artifactsMobileHost;
        _contentDomains[base] = config.artifactsContentDomain;
        _transfers[base] = config.fileTransfer;
        _meetings[base] = config.meetingsEnabled;
        _failures.remove(base);
        return config.artifactsEnabled;
      } catch (e) {
        // Not remembered: the next entry point asks again.
        _failures[base] = e;
        return false;
      } finally {
        _asking.remove(base);
      }
    });
  }

  static final Set<String> _places = {};
  static final Map<String, FileTransferConfig?> _transfers = {};
  static final Map<String, bool> _uploads = {};

  /// The deployment's limits on one signed PUT, as the same read reported them.
  static FileTransferConfig? transfer(String apiBase) => _transfers[apiBase];

  /// Whether the server takes uploads, asked once per server; false while that isn't known.
  static Future<bool> takesUploads(ApiClient client, String org) async {
    final have = _uploads[client.apiBase];
    if (have != null) return have;
    final v = await client.takesArtifactUploads(org);
    if (v != null) _uploads[client.apiBase] = v;
    return v ?? false;
  }

  /// Whether [apiBase] is known to list what was shared with a person (`place=shared`). An older server ignores the
  /// parameter and would answer with everything, so it counts only once a list row says which folder it is in.
  static bool listsShared(String apiBase) => _places.contains(apiBase);

  static void sawRows(String apiBase, Iterable<Artifact> rows) {
    if (rows.any((a) => a.json?.containsKey('folder') ?? false)) _places.add(apiBase);
  }

  /// Why the last ask of [apiBase] failed; null once it answered.
  static Object? failure(String apiBase) => _known.containsKey(apiBase) ? null : _failures[apiBase];

  /// The console's artifact host page, as the same read reported it; null when it has none.
  static Future<ArtifactMobileHost?> mobileHost(ApiClient client) async {
    if (!await of(client)) return null;
    return _hosts[client.apiBase];
  }

  /// The deployment's artifact content domain, as the same read reported it; null when it has none.
  static Future<String?> contentDomain(ApiClient client) async {
    if (!await of(client)) return null;
    return _contentDomains[client.apiBase];
  }

  /// Whether the deployment runs the meeting notetaker, as the same read reported it. Nothing about meetings shows,
  /// and nothing is asked about them, unless it does.
  static Future<bool> meetings(ApiClient client) async {
    await of(client);
    return _meetings[client.apiBase] ?? false;
  }

  /// A refusal that says the deployment has no artifacts (409 `ARTIFACTS_NOT_ENABLED`) settles it for that server.
  static void sawNotEnabled(String apiBase) => _known[apiBase] = false;

  @visibleForTesting
  static void debugSet(String apiBase, bool? enabled,
      {ArtifactMobileHost? mobileHost, String? contentDomain, bool meetings = false}) {
    _meetings[apiBase] = meetings;
    _hosts[apiBase] = mobileHost;
    _contentDomains[apiBase] = contentDomain;
    _places.remove(apiBase);
    _transfers.remove(apiBase);
    _uploads.remove(apiBase);
    _failures.remove(apiBase);
    if (enabled == null) {
      _known.remove(apiBase);
    } else {
      _known[apiBase] = enabled;
    }
  }
}

/// A change made in the app. A new revision can also change an item's sort order and kind filter.
typedef ArtifactChange = ({String artifactId, Artifact? artifact, bool revisionChanged});

/// What a card knows about its artifact.
enum ArtifactLookupState { loading, ready, unavailable, notEnabled, failed }

class ArtifactLookup {
  const ArtifactLookup(this.state, [this.artifact, this.error]);
  final ArtifactLookupState state;
  final Artifact? artifact;

  /// Why the last read failed; each failure is an [ArtifactLookup] of its own.
  final Object? error;

  /// A failed read that never reached the server (offline): a saved copy may stand in.
  bool get network => error is NetworkException;
}

/// The artifacts read for one session's cards, so the cards (and the viewer) of a session share one `getArtifact`
/// per artifact. A card for a newer revision than the one read reads it again, and every card of that artifact
/// then shows "newer revision available".
class ArtifactCache extends ChangeNotifier {
  ArtifactCache(this._load);
  final Future<Artifact> Function(String artifactId) _load;
  final Map<String, ArtifactLookup> _entries = {};
  final Map<String, Future<void>> _inFlight = {};
  final Set<String> _changedDuringRead = {};

  /// The artifact as known now; reads it when it hasn't been, or when [minRevision] is newer than what was read.
  ArtifactLookup lookup(String artifactId, {int minRevision = 0}) {
    final have = _entries[artifactId];
    final stale = have?.state == ArtifactLookupState.ready && (have!.artifact!.latestRevision < minRevision);
    if (have == null || stale) unawaited(refresh(artifactId));
    return _entries[artifactId] ?? const ArtifactLookup(ArtifactLookupState.loading);
  }

  /// What was read or failed before, without reading.
  ArtifactLookup? known(String artifactId) => _entries[artifactId];

  /// Reads the artifact again; what was known stays shown meanwhile.
  Future<void> refresh(String artifactId) => _inFlight.putIfAbsent(artifactId, () async {
    _entries.putIfAbsent(artifactId, () => const ArtifactLookup(ArtifactLookupState.loading));
    ArtifactLookup next;
    try {
      next = ArtifactLookup(ArtifactLookupState.ready, await _load(artifactId));
    } on ApiException catch (e) {
      next = e.code == artifactsNotEnabled
          ? const ArtifactLookup(ArtifactLookupState.notEnabled)
          : e.status == 404
          ? const ArtifactLookup(ArtifactLookupState.unavailable)
          : ArtifactLookup(ArtifactLookupState.failed, _entries[artifactId]?.artifact, e);
    } catch (e) {
      next = ArtifactLookup(ArtifactLookupState.failed, _entries[artifactId]?.artifact, e);
    } finally {
      _inFlight.remove(artifactId);
    }
    final changed = _changedDuringRead.remove(artifactId);
    if (_disposed) return;
    // A read begun before an app write may finish after it. Keep the write unless the read found a newer revision.
    final known = _entries[artifactId]?.artifact;
    final read = next.artifact;
    final older = known != null && read != null && read.latestRevision < known.latestRevision;
    if (!older && (!changed || (known != null && read != null && read.latestRevision > known.latestRevision))) {
      _entries[artifactId] = next;
    }
    notifyListeners();
  });

  bool isRefreshing(String artifactId) => _inFlight.containsKey(artifactId);

  /// An artifact read elsewhere (the viewer, a list): the cards follow it.
  void put(Artifact a) {
    final have = _entries[a.id]?.artifact;
    if (have != null && have.latestRevision > a.latestRevision) return;
    // A list row carries only its latest revision: keep the full list read before when it is as new.
    if (a.revisions == null && have?.revisions != null && have!.latestRevision >= a.latestRevision) return;
    _entries[a.id] = ArtifactLookup(ArtifactLookupState.ready, a);
    notifyListeners();
  }

  /// Follows a change made here ([a] null: deleted), for an artifact this cache has read.
  void apply(String artifactId, Artifact? a) {
    final have = _entries[artifactId];
    if (have == null || _disposed) return;
    final old = have.artifact;
    if (a != null && old != null && a.latestRevision < old.latestRevision) return;
    if (isRefreshing(artifactId)) _changedDuringRead.add(artifactId);
    _entries[artifactId] = a == null
        ? const ArtifactLookup(ArtifactLookupState.unavailable)
        : ArtifactLookup(ArtifactLookupState.ready, old == null ? a : a.keeping(old));
    notifyListeners();
  }

  bool _disposed = false;
  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  static final Map<String, ArtifactCache> _sessions = {};
  static const _kept = 8;

  /// The cache of one session's cards ([sessionId] null: links and lists outside a session), kept for the few
  /// sessions opened last.
  static ArtifactCache of(ApiClient client, String orgId, String? sessionId) {
    final key = '${identityHashCode(client)}|$orgId|${sessionId ?? ''}';
    final have = _sessions.remove(key);
    final cache = have ?? ArtifactCache((id) => client.artifact(orgId, id));
    _sessions[key] = cache;
    while (_sessions.length > _kept) {
      // Dropped, not disposed: a card on screen may still listen to it.
      _sessions.remove(_sessions.keys.first);
    }
    return cache;
  }

  static final _changes = StreamController<ArtifactChange>.broadcast(sync: true);

  /// Changes made in the app (rename, audience, delete, a new fork), for lists that hold their own rows.
  static Stream<ArtifactChange> get changes => _changes.stream;

  /// A change made here ([a] null: deleted): every kept cache that read the artifact follows it, and [changes] says so.
  static void changed(String artifactId, Artifact? a, {bool revisionChanged = false, ArtifactCache? source}) {
    for (final c in {..._sessions.values, ?source}) {
      c.apply(artifactId, a);
    }
    _changes.add((artifactId: artifactId, artifact: a, revisionChanged: revisionChanged));
  }

  @visibleForTesting
  static void debugReset() => _sessions.clear();
}
