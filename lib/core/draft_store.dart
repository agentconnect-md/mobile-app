import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'artifacts/revision_cache.dart';
import 'auth/account.dart';
import 'webchat/attach_tray.dart';

/// The unsent text of each message box on this device, by who is signed in ([ownerOf]: server, organization and
/// member) and the box it is in (`ChatView` names it). Sending clears a box's text, signing out all of an owner's.
///
/// Picked attachments stay with it only while the app runs ([stash]), as in the web console: their uploads expire, so
/// a file saved for later could no longer be sent.
class DraftStore {
  DraftStore._();
  static final instance = DraftStore._();

  /// Boxes remembered at most for one owner; the least recently written fall out first.
  static const maxDrafts = 100;
  static const maxTrays = 10;
  static const _key = 'composer.drafts';
  static const _saveAfter = Duration(milliseconds: 400);

  static String ownerOf(Account a) =>
      ArtifactRevisionCache.ownerOf(apiBase: a.apiBase, orgId: a.orgId, userId: a.userId);

  /// Owner → box → text, least recently written first.
  Map<String, Map<String, String>>? _map;
  Future<void>? _loading;
  Timer? _timer;
  Future<void>? _saving;
  final Map<(String, String), AttachTray> _trays = {};

  /// Reads the saved drafts, once. The app starts with it, so a page usually finds them ready.
  Future<void> load() => _map != null ? Future.value() : _loading ??= _load();

  Future<void> _load() async {
    final map = <String, Map<String, String>>{};
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      final saved = raw == null ? null : jsonDecode(raw);
      if (saved is Map) {
        for (final MapEntry(key: owner, value: boxes) in saved.entries) {
          if (owner is! String || boxes is! List) continue;
          map[owner] = {
            for (final e in boxes)
              if (e is List && e.length == 2 && e[0] is String && e[1] is String) e[0] as String: e[1] as String,
          };
        }
      }
    } catch (_) {
      // Unreadable: start over.
    }
    // What was typed while this read ran is newer.
    for (final MapEntry(key: owner, value: boxes) in (_map ?? const <String, Map<String, String>>{}).entries) {
      (map[owner] ??= {}).addAll(boxes);
    }
    _map = map;
  }

  bool get loaded => _map != null;

  /// The unsent text of [box]; null when there is none (or before [load] is done).
  String? read(String owner, String box) => _map?[owner]?[box];

  /// Something unsent waits in [box].
  bool has(String owner, String box) => read(owner, box) != null || _trays.containsKey((owner, box));

  /// Keeps [text] for [box], or forgets the box when the text is blank.
  void write(String owner, String box, String text) {
    final map = _map;
    if (map == null) {
      // Nothing may be saved before the saved ones are known.
      unawaited(load().then((_) => write(owner, box, text)));
      return;
    }
    final boxes = map[owner];
    if (text.trim().isEmpty) {
      if (boxes == null || boxes.remove(box) == null) return;
      if (boxes.isEmpty) map.remove(owner);
      unawaited(flush());
      return;
    }
    if (boxes?[box] == text) return;
    final into = map[owner] ??= {};
    into.remove(box);
    into[box] = text;
    while (into.length > maxDrafts) {
      into.remove(into.keys.first);
    }
    _timer?.cancel();
    _timer = Timer(_saveAfter, flush);
  }

  /// Saves what waits to be saved: a page closes, or the app leaves the front.
  void flushPending() {
    if (_timer != null) unawaited(flush());
  }

  /// Saves now.
  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    final map = _map;
    if (map == null) return Future.value();
    final raw = jsonEncode({
      for (final MapEntry(key: owner, value: boxes) in map.entries)
        owner: [for (final e in boxes.entries) [e.key, e.value]],
    });
    final empty = map.isEmpty;
    Future<void> save() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await (empty ? prefs.remove(_key) : prefs.setString(_key, raw));
      } catch (_) {
        // Not saved: the text still lives while the app runs.
      }
    }

    // One at a time, so an older save never lands last.
    final before = _saving;
    final saving = _saving = before == null ? save() : before.then((_) => save());
    return saving.whenComplete(() {
      if (identical(_saving, saving)) _saving = null;
    });
  }

  /// Keeps a closing box's attachments for when it opens again while the app runs.
  void stash(String owner, String box, AttachTray tray) {
    final key = (owner, box);
    _trays.remove(key)?.dispose();
    if (tray.isEmpty) return tray.dispose();
    _trays[key] = tray;
    while (_trays.length > maxTrays) {
      _trays.remove(_trays.keys.first)?.dispose();
    }
  }

  /// The attachments [stash] kept for [box], if any; the caller owns them.
  AttachTray? unstash(String owner, String box) => _trays.remove((owner, box));

  /// Forgets everything of [owner] (it signed out).
  Future<void> forget(String owner) async {
    for (final key in [..._trays.keys.where((k) => k.$1 == owner)]) {
      _trays.remove(key)?.dispose();
    }
    await load();
    _map!.remove(owner);
    await flush();
  }

  /// Tests: a new start of the app, which knows only what was saved.
  @visibleForTesting
  void debugRestart() {
    _timer?.cancel();
    _timer = null;
    _map = null;
    _loading = null;
    _saving = null;
    for (final t in _trays.values) {
      t.dispose();
    }
    _trays.clear();
  }
}
