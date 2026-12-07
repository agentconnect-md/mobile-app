import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../api/artifacts.dart';

/// Whether each deployment offers artifacts (`runtime-config`'s `artifacts.enabled`), asked once per server. Every
/// artifact entry point is gated on it; a server too old to say has none.
class ArtifactsAvailability {
  ArtifactsAvailability._();
  static final Map<String, bool> _known = {};
  static final Map<String, ArtifactMobileHost?> _hosts = {};
  static final Map<String, String?> _contentDomains = {};
  static final Map<String, Future<bool>> _asking = {};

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
        return config.artifactsEnabled;
      } catch (_) {
        // Not remembered: the next entry point asks again.
        return false;
      } finally {
        _asking.remove(base);
      }
    });
  }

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

  /// A refusal that says the deployment has no artifacts (409 `ARTIFACTS_NOT_ENABLED`) settles it for that server.
  static void sawNotEnabled(String apiBase) => _known[apiBase] = false;

  @visibleForTesting
  static void debugSet(String apiBase, bool? enabled, {ArtifactMobileHost? mobileHost, String? contentDomain}) {
    _hosts[apiBase] = mobileHost;
    _contentDomains[apiBase] = contentDomain;
    if (enabled == null) {
      _known.remove(apiBase);
    } else {
      _known[apiBase] = enabled;
    }
  }
}

/// A rename, an audience change ([artifact] as the CP answered it) or a delete ([artifact] null), made in the app.
typedef ArtifactChange = ({String artifactId, Artifact? artifact});

/// What a card knows about its artifact.
enum ArtifactLookupState { loading, ready, unavailable, notEnabled, failed }

class ArtifactLookup {
  const ArtifactLookup(this.state, [this.artifact, this.network = false]);
  final ArtifactLookupState state;
  final Artifact? artifact;

  /// A failed read that never reached the server (offline): a saved copy may stand in.
  final bool network;
}

/// The artifacts read for one session's cards, so the cards (and the viewer) of a session share one `getArtifact`
/// per artifact. A card for a newer revision than the one read reads it again, and every card of that artifact
/// then shows "newer revision available".
class ArtifactCache extends ChangeNotifier {
  ArtifactCache(this._load);
  final Future<Artifact> Function(String artifactId) _load;
  final Map<String, ArtifactLookup> _entries = {};
  final Map<String, Future<void>> _inFlight = {};

  /// The artifact as known now; reads it when it hasn't been, or when [minRevision] is newer than what was read.
  ArtifactLookup lookup(String artifactId, {int minRevision = 0}) {
    final have = _entries[artifactId];
    final stale = have?.state == ArtifactLookupState.ready && (have!.artifact!.latestRevision < minRevision);
    if (have == null || stale) unawaited(refresh(artifactId));
    return _entries[artifactId] ?? const ArtifactLookup(ArtifactLookupState.loading);
  }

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
          : ArtifactLookup(ArtifactLookupState.failed, _entries[artifactId]?.artifact);
    } catch (e) {
      next = ArtifactLookup(ArtifactLookupState.failed, _entries[artifactId]?.artifact, e is NetworkException);
    } finally {
      _inFlight.remove(artifactId);
    }
    if (_disposed) return;
    _entries[artifactId] = next;
    notifyListeners();
  });

  /// An artifact read elsewhere (the viewer, a list): the cards follow it.
  void put(Artifact a) {
    final have = _entries[a.id]?.artifact;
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
  static void changed(String artifactId, Artifact? a) {
    for (final c in [..._sessions.values]) {
      c.apply(artifactId, a);
    }
    _changes.add((artifactId: artifactId, artifact: a));
  }

  @visibleForTesting
  static void debugReset() => _sessions.clear();
}
