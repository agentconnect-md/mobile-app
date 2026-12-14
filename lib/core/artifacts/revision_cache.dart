import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../api/artifacts.dart';
import '../api/models.dart';
import 'files.dart';

/// The most the saved revisions take on disk (mobile-artifacts.md phase 4).
const artifactCacheCapBytes = 200 * 1024 * 1024;

/// A revision saved for offline reading: what `getArtifact` and the revision read said when it was opened, and the
/// revisions of that artifact saved beside it.
class SavedArtifact {
  const SavedArtifact({required this.artifact, required this.revision, required this.saved});
  final Artifact artifact;
  final ArtifactRevision revision;

  /// Every saved revision number of the artifact, newest first.
  final List<int> saved;
}

class _SavedFile {
  _SavedFile(this.sha256, this.bytes);
  final String sha256;
  final int bytes;
}

class _Entry {
  _Entry(this.owner, this.artifactId, this.revision, this.used, {this.metaBytes = 0, Map<String, _SavedFile>? files})
    : files = files ?? {};
  final String owner;
  final String artifactId;
  final int revision;
  int used;
  int metaBytes;

  /// Manifest path → its saved copy.
  final Map<String, _SavedFile> files;

  int get bytes => files.values.fold(metaBytes, (sum, f) => sum + f.bytes);
  String get key => _hash('$owner\n$artifactId\n$revision');

  Map<String, Object?> toJson() => {
    'owner': owner,
    'artifactId': artifactId,
    'revision': revision,
    'used': used,
    'metaBytes': metaBytes,
    'files': {
      for (final e in files.entries) e.key: {'sha256': e.value.sha256, 'bytes': e.value.bytes},
    },
  };

  static _Entry? fromJson(dynamic j) {
    if (j is! Map) return null;
    final owner = j['owner'], id = j['artifactId'], rev = j['revision'], used = j['used'];
    if (owner is! String || id is! String || rev is! int || used is! int) return null;
    final files = <String, _SavedFile>{};
    final f = j['files'];
    if (f is Map) {
      for (final e in f.entries) {
        final v = e.value;
        if (e.key is String && v is Map && v['sha256'] is String && v['bytes'] is int) {
          files[e.key as String] = _SavedFile(v['sha256'] as String, v['bytes'] as int);
        }
      }
    }
    final meta = j['metaBytes'];
    return _Entry(owner, id, rev, used, metaBytes: meta is int ? meta : 0, files: files);
  }
}

String _hash(String s) => sha256.convert(utf8.encode(s)).toString().substring(0, 32);

final _sha256Re = RegExp(r'^[0-9a-fA-F]{64}$');

/// Recently opened revisions of member views, saved in the app's cache directory (out of backups, iOS file protection)
/// so native types open offline (mobile-artifacts.md phase 4). Files are keyed by owner, artifact, revision and path
/// and checked against the manifest's sha256 before use; the revision's `getArtifact` and manifest read are kept beside
/// them. Least recently used revisions go once the whole passes [capBytes]. Share-link views are never saved.
class ArtifactRevisionCache {
  ArtifactRevisionCache(this.root, {this.capBytes = artifactCacheCapBytes, DateTime Function()? now})
    : _now = now ?? DateTime.now;
  final Directory root;
  final int capBytes;
  final DateTime Function() _now;

  Map<String, _Entry>? _entries;

  /// Counts clears, so a save that began before one isn't kept.
  int _generation = 0;
  Future<void> _lock = Future.value();
  final Set<String> _verified = {};
  final Map<String, Future<File?>> _saving = {};

  /// Who a saved revision belongs to: one account (server, organization and user), never stored in clear.
  static String ownerOf({required String apiBase, required String orgId, required String userId}) =>
      _hash('$apiBase\n$orgId\n$userId');

  /// Whether [f] can be saved: the manifest names its sha256 and it fits.
  bool fits(ArtifactFile f) => _sha256Re.hasMatch(f.sha256) && f.bytes <= capBytes;

  /// Runs [body] after every earlier call, so the index changes one at a time.
  Future<T> _serial<T>(Future<T> Function() body) {
    final run = _lock.then((_) => body());
    _lock = run.then((_) {}, onError: (_) {});
    return run;
  }

  File get _index => File('${root.path}/index.json');
  Directory _dir(_Entry e) => Directory('${root.path}/${e.key}');
  File _fileOf(_Entry e, String path) => File('${_dir(e).path}/${_hash(path)}');
  File _metaOf(_Entry e) => File('${_dir(e).path}/meta.json');

  /// Reads the index once; drops entries whose folder is gone and folders the index does not name.
  Future<Map<String, _Entry>> _load() async {
    final have = _entries;
    if (have != null) return have;
    final entries = <String, _Entry>{};
    try {
      final list = jsonDecode(await _index.readAsString());
      if (list is List) {
        for (final j in list) {
          final e = _Entry.fromJson(j);
          if (e != null) entries[e.key] = e;
        }
      }
    } catch (_) {}
    await root.create(recursive: true);
    final dirs = <String>{};
    await for (final d in root.list()) {
      final name = d.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (d is Directory && entries.containsKey(name)) {
        dirs.add(name);
      } else if (d.path != _index.path) {
        await _delete(d);
      }
    }
    entries.removeWhere((k, _) => !dirs.contains(k));
    return _entries = entries;
  }

  Future<void> _save() async {
    final entries = _entries;
    if (entries == null) return;
    final tmp = File('${_index.path}.tmp');
    await tmp.writeAsString(jsonEncode([for (final e in entries.values) e.toJson()]), flush: true);
    await tmp.rename(_index.path);
  }

  static Future<void> _delete(FileSystemEntity e) async {
    try {
      await e.delete(recursive: true);
    } catch (_) {}
  }

  _Entry _entry(Map<String, _Entry> entries, String owner, String artifactId, int revision) {
    final e = _Entry(owner, artifactId, revision, _now().millisecondsSinceEpoch);
    return entries.putIfAbsent(e.key, () => e)..used = _now().millisecondsSinceEpoch;
  }

  /// Least recently used revisions go, never [keep], until the whole fits.
  Future<void> _evict(Map<String, _Entry> entries, {String? keep}) async {
    var total = entries.values.fold(0, (sum, e) => sum + e.bytes);
    final order = entries.values.where((e) => e.key != keep).toList()..sort((a, b) => a.used.compareTo(b.used));
    for (final e in order) {
      if (total <= capBytes) break;
      total -= e.bytes;
      entries.remove(e.key);
      await _delete(_dir(e));
    }
  }

  /// Keeps what `getArtifact` ([artifact]) and the revision read ([revision]) answered, as their bodies.
  Future<void> putMeta(String owner, Map<String, dynamic> artifact, Map<String, dynamic> revision) => _serial(() async {
    final number = revision['number'];
    final id = artifact['id'];
    if (number is! int || id is! String) return;
    final entries = await _load();
    final e = _entry(entries, owner, id, number);
    await _dir(e).create(recursive: true);
    // An inherited linkPath contains a folder's bearer token. Offline labels only need the tier and scope.
    final sharing = asMap(artifact['sharing']);
    final general = asMap(sharing['generalAccess']);
    final saved = general['linkPath'] == null
        ? artifact
        : {
            ...artifact,
            'sharing': {
              ...sharing,
              'generalAccess': {...general}..remove('linkPath'),
            },
          };
    final bytes = utf8.encode(jsonEncode({'artifact': saved, 'revision': revision}));
    await _metaOf(e).writeAsBytes(bytes, flush: true);
    e.metaBytes = bytes.length;
    await _evict(entries, keep: e.key);
    await _save();
  });

  /// The saved copy of [artifactId] at [revision], or when that one isn't saved the newest saved revision; null when
  /// none is.
  Future<SavedArtifact?> read(String owner, String artifactId, {int? revision}) => _serial(() async {
    final entries = await _load();
    final mine = entries.values.where((e) => e.owner == owner && e.artifactId == artifactId && e.metaBytes > 0).toList()
      ..sort((a, b) => b.revision.compareTo(a.revision));
    if (mine.isEmpty) return null;
    final e = mine.where((x) => x.revision == revision).firstOrNull ?? mine.first;
    try {
      final m = asMap(jsonDecode(await _metaOf(e).readAsString()));
      final a = Artifact.fromJson(m['artifact']);
      final r = ArtifactRevision.fromJson(m['revision']);
      if (a == null || r == null) throw const FormatException();
      e.used = _now().millisecondsSinceEpoch;
      await _save();
      return SavedArtifact(artifact: a, revision: r, saved: [for (final x in mine) x.revision]);
    } catch (_) {
      entries.remove(e.key);
      await _delete(_dir(e));
      await _save();
      return null;
    }
  });

  /// The saved copy of [f], checked against its manifest sha256 once per run; a copy that differs is discarded.
  Future<File?> file(String owner, String artifactId, int revision, ArtifactFile f) => _serial(() async {
    final entries = await _load();
    final e = entries[_Entry(owner, artifactId, revision, 0).key];
    final saved = e?.files[f.path];
    if (e == null || saved == null) return null;
    final file = _fileOf(e, f.path);
    final id = '${e.key}/${f.path}';
    var ok = saved.sha256 == f.sha256.toLowerCase() && saved.bytes == f.bytes;
    if (ok && !_verified.contains(id)) {
      try {
        await verifyArtifactFile(file, f);
        _verified.add(id);
      } catch (_) {
        ok = false;
      }
    }
    if (!ok) {
      e.files.remove(f.path);
      _verified.remove(id);
      await _delete(file);
      await _save();
      return null;
    }
    e.used = _now().millisecondsSinceEpoch;
    return file;
  });

  /// Saves [f]: [fetch] streams it into a file, which is checked against the manifest before it is kept; throws
  /// [ArtifactFileMismatch] when it differs. Null when [f] can't be saved.
  Future<File?> put(String owner, String artifactId, int revision, ArtifactFile f, Future<void> Function(File dest) fetch) {
    if (!fits(f)) return Future.value();
    final id = '${_Entry(owner, artifactId, revision, 0).key}/${f.path}';
    return _saving.putIfAbsent(id, () async {
      // A clear while the file is fetched means it isn't kept.
      final generation = _generation;
      try {
        final part = await _serial(() async {
          final entries = await _load();
          final e = _entry(entries, owner, artifactId, revision);
          // A revision is kept whole or not at all past the cap.
          if (e.bytes + f.bytes > capBytes) return null;
          // Outside the revision's folder, which another save may evict meanwhile; leftovers go at the next start.
          final parts = await Directory('${root.path}/parts').create(recursive: true);
          return File('${parts.path}/${e.key}-${_hash(f.path)}.part');
        });
        if (part == null) return null;
        try {
          await fetch(part);
          await verifyArtifactFile(part, f);
        } catch (_) {
          await _delete(part);
          rethrow;
        }
        return await _serial(() async {
          final entries = await _load();
          final key = _Entry(owner, artifactId, revision, 0).key;
          // Checked again here: other files of the revision may have been saved meanwhile.
          final now = entries[key]?.bytes ?? 0;
          if (generation != _generation || now + f.bytes > capBytes) {
            await _delete(part);
            return null;
          }
          final e = _entry(entries, owner, artifactId, revision);
          await _dir(e).create(recursive: true);
          final file = await part.rename(_fileOf(e, f.path).path);
          e.files[f.path] = _SavedFile(f.sha256.toLowerCase(), f.bytes);
          _verified.add(id);
          await _evict(entries, keep: e.key);
          await _save();
          return file;
        });
      } finally {
        _saving.remove(id);
      }
    });
  }

  /// The bytes saved, metadata included.
  Future<int> size() => _serial(() async => (await _load()).values.fold<int>(0, (sum, e) => sum + e.bytes));

  /// Deletes [owner]'s saved revisions, or every one without [owner].
  Future<void> clear({String? owner}) => _serial(() async {
    _generation++;
    final entries = await _load();
    for (final e in [...entries.values]) {
      if (owner != null && e.owner != owner) continue;
      entries.remove(e.key);
      await _delete(_dir(e));
    }
    _verified.clear();
    await _save();
  });

  static const _ch = MethodChannel('agentconnect/artifact-host');
  static Future<ArtifactRevisionCache?>? _opening;
  static bool _overridden = false;
  static ArtifactRevisionCache? _override;

  /// The app's cache, in `<cache directory>/artifacts`; null where there is none (tests, a platform without one).
  static Future<ArtifactRevisionCache?> instance() {
    if (_overridden) return Future.value(_override);
    // Tests have no cache unless they give one ([debugUse]).
    if (Platform.environment.containsKey('FLUTTER_TEST')) return Future.value();
    return _opening ??= () async {
      try {
        final base = await getApplicationCacheDirectory();
        final dir = await Directory('${base.path}/artifacts').create(recursive: true);
        try {
          // iOS: out of backups and protected while locked; the Mac: out of backups. Android's cache is never backed up.
          await _ch.invokeMethod<bool>('protectCache', {'path': dir.path});
        } catch (_) {}
        return ArtifactRevisionCache(dir);
      } catch (_) {
        return null;
      }
    }();
  }

  /// A sign-out: that account's saved revisions go, and everything once [last] account is gone.
  static Future<void> forget({required String owner, required bool last}) async {
    try {
      final c = await instance();
      await c?.clear(owner: last ? null : owner);
    } catch (_) {}
  }

  @visibleForTesting
  static void debugUse(ArtifactRevisionCache? cache) {
    _overridden = true;
    _override = cache;
  }

  @visibleForTesting
  static void debugReset() {
    _overridden = false;
    _override = null;
    _opening = null;
  }
}
