import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api/api_client.dart';
import 'api/models.dart';
import 'api/runtime_models.dart';
import 'api/schedules.dart';
import 'coordinator.dart';
import 'read_state.dart';
import 'session_titles.dart';
import 'streaming/live_updates.dart';
import 'webchat/shared_file.dart' show messageCopyText;

/// Org-wide lists shared by Home, Agents and Infra: agents, machines and the
/// most recent conversations. Refreshed on every live event (debounced) and on
/// every (re)connect of the stream.
class OrgData extends ChangeNotifier {
  OrgData(this.client, this.orgId, this.live, {this.userId, this.reads, this._homeScope = RecentScope.mine}) {
    _sub = live?.events.listen((e) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 800), () => refresh(silent: true));
    });
    titles.addListener(_renamed);
  }
  final ApiClient client;
  final String orgId;
  final LiveUpdates? live;

  /// The signed-in member: whose web chats "My chats" are. None: no such list.
  final String? userId;

  /// The member's read state, to tell which rows read as unread.
  final ReadState? reads;

  /// Renames made in this app, for every list and page that shows a title.
  final SessionTitles titles = SessionTitles();
  StreamSubscription<LiveEvent>? _sub;
  Timer? _debounce;
  bool _disposed = false;

  List<Agent>? agents;
  List<Machine>? machines;

  /// All kinds, including tasks and dreams, for running state and the Mac menu.
  List<Conversation>? recent;

  /// Web chats the member started, without meetings. Only these count for alerts and badges.
  List<Conversation>? myChats;
  Object? myChatsError;

  /// [ReadState.tick] when [recent] and [myChats] were requested.
  int recentAsOf = 0;
  int myChatsAsOf = 0;

  /// Scheduled runs this sign-in can see; null until first read.
  List<Schedule>? schedules;
  Object? schedulesError;

  /// Newest session activity per agent id, from the newest 200 sessions (the
  /// agents API has no such field). Agents missing here had none recently.
  Map<String, DateTime> lastSessionAt = const {};
  Object? agentsError;
  Object? machinesError;

  /// Home has its own page and read watermark. Only fetch the chosen scope.
  RecentScope _homeScope;
  int _homeGen = 0;
  int _homeAsOf = 0;
  ConversationPage? homePage;
  Object? homeError;

  bool get homeMine => _homeScope == RecentScope.mine && (userId?.isNotEmpty ?? false);

  bool homeUnread(Conversation c) =>
      reads?.conversationUnread(c, _homeAsOf) ?? c.sessions.any((s) => s.unread);

  void setHomeScope(RecentScope scope) {
    if (_homeScope == scope) return;
    _homeScope = scope;
    homePage = null;
    homeError = null;
    _notify();
    _home();
  }

  /// Machines can't be read with this sign-in (403): Infra shows a note.
  bool machinesForbidden = false;

  Agent? agent(String id) {
    for (final a in agents ?? const <Agent>[]) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// [c] reads as unread for the member ([recent] or [myChats] data).
  bool unread(Conversation c) {
    final r = reads;
    if (r == null) return c.sessions.any((s) => s.unread);
    final asOf = identical(c, _mine[c.key]) ? myChatsAsOf : recentAsOf;
    return r.conversationUnread(c, asOf);
  }

  Map<String, Conversation> _mine = const {};

  /// My chats that read as unread: the Sessions badge, and part of the app icon's.
  int get unreadMyChats => (myChats ?? const <Conversation>[]).where(unread).length;

  int get agentsOnline => (agents ?? const []).where((a) => a.health == AgentHealth.online).length;
  /// What Infra lists: the cloud pool as one row, then self-hosted machines.
  List<Machine>? get fleet {
    final m = machines;
    if (m == null) return null;
    final cloud = m.where((x) => x.cloud).toList();
    return [if (cloud.isNotEmpty) Machine.pool(cloud), ...m.where((x) => !x.cloud)];
  }

  int get machinesUp => (fleet ?? const []).where((m) => m.state == AgentHealth.online).length;
  int get runningNow => (recent ?? const [])
      .where((c) => c.state != ActivityState.idle)
      .length;
  List<Machine> get offlineMachines =>
      (machines ?? const []).where((m) => !m.cloud && m.state == AgentHealth.offline).toList();

  Future<void> refresh({bool silent = false}) async {
    await Future.wait([_agents(), _machines(), _recent(), _myChats(), _home(), _lastSessions(), refreshSchedules()]);
  }

  final Map<(String, String?), RuntimeOffer> _offers = {};
  final Map<(String, String?), Future<void>> _modelReads = {};

  /// What [a]'s runtime offers on its daemon, once [loadModels] read it; nothing before.
  RuntimeOffer offerOf(Agent? a) => _offers[_offerKey(a)] ?? RuntimeOffer.none;

  /// Where [a] runs, and its runtime. A group's or Cloud's daemons offer the same, whichever is online.
  static (String, String?)? _offerKey(Agent? a) => switch (a) {
        null => null,
        Agent(placementKind: 'set' || 'pool') => ('set:${a.setId ?? ''}', a.runtime),
        Agent(daemonId: final id?) when id.isNotEmpty => (id, a.runtime),
        _ => null,
      };

  List<RuntimeModel> modelsOf(Agent? a) => offerOf(a).models;

  /// Reads what [offerOf] answers. Once it is read it stays; a read that fails is tried again on the next call.
  Future<void> loadModels(Agent? a) async {
    final key = _offerKey(a);
    if (key == null || (_offers[key]?.models.isNotEmpty ?? false)) return;
    await (_modelReads[key] ??= () async {
      try {
        final onSet = a!.placementKind == 'set' || a.placementKind == 'pool';
        if (onSet && machines == null) await _machines();
        final daemon = onSet ? capabilitySource(a, machines ?? const [])?.id : a.daemonId;
        if (daemon == null) return;
        _offers[key] = await client.runtimeOffer(orgId, daemon, a.runtime);
        _notify();
      } catch (_) {
        // Offline, gone or not readable: a model then shows by its id.
      } finally {
        _modelReads.remove(key);
      }
    }());
  }

  Schedule? schedule(String id) {
    for (final s in schedules ?? const <Schedule>[]) {
      if (s.id == id) return s;
    }
    return null;
  }

  Future<void> refreshSchedules() async {
    try {
      schedules = await client.schedules(orgId);
      schedulesError = null;
    } catch (e) {
      schedulesError = e;
    }
    _notify();
  }

  /// Puts a schedule the server just returned (after a change) in the list.
  void putSchedule(Schedule saved) {
    final list = schedules;
    if (list == null) return;
    schedules = [for (final s in list) s.id == saved.id ? saved : s];
    _notify();
  }

  /// Puts an agent the server just returned (read again, or saved) in the list.
  void putAgent(Agent a) {
    final list = agents;
    if (list == null) return;
    agents = [for (final x in list) x.id == a.id ? a : x]
      ..sort((x, y) => x.label.toLowerCase().compareTo(y.label.toLowerCase()));
    _notify();
  }

  Future<void> _lastSessions() async {
    try {
      final rows = await client.sessionRows(orgId, limit: 200);
      final last = <String, DateTime>{};
      for (final r in rows) {
        final t = r.lastActivityAt;
        if (t == null || r.agentId.isEmpty) continue;
        final seen = last[r.agentId];
        if (seen == null || t.isAfter(seen)) last[r.agentId] = t;
      }
      lastSessionAt = last;
    } catch (_) {
      // The list keeps its previous times; sorting falls back to names.
    }
    _notify();
  }

  Future<void> _agents() async {
    try {
      final a = await client.agents(orgId);
      a.sort((x, y) => x.label.toLowerCase().compareTo(y.label.toLowerCase()));
      agents = a;
      agentsError = null;
    } catch (e) {
      agentsError = e;
    }
    _notify();
  }

  Future<void> _machines() async {
    try {
      // Features come from the capabilities read; without it the rows still
      // show, with no features (as before).
      final (rows, features) = await (
        client.machines(orgId),
        client.daemonFeatures(orgId).then<Map<String, Set<String>>?>((f) => f, onError: (_) => null),
      ).wait;
      final m = [for (final r in rows) features?[r.id] == null ? r : r.withFeatures(features![r.id]!)];
      m.sort((x, y) {
        if (x.cloud != y.cloud) return x.cloud ? -1 : 1;
        return x.name.toLowerCase().compareTo(y.name.toLowerCase());
      });
      machines = m;
      machinesError = null;
      machinesForbidden = false;
    } on ApiException catch (e) {
      machinesForbidden = e.status == 403;
      machinesError = e;
    } catch (e) {
      machinesError = e;
    }
    _notify();
  }

  /// The lists held here show a rename at once.
  void _renamed() {
    List<Conversation> now(List<Conversation> list) => titles.applyAll(list, titles.tick - 1);
    if (recent case final list?) recent = now(list);
    if (myChats case final list?) _setMyChats(now(list));
    homePage = homePage?.withConversations(now(homePage!.conversations));
    _notify();
  }

  void _setMyChats(List<Conversation> list) {
    myChats = list;
    _mine = {for (final c in list) c.key: c};
  }

  Future<void> _home() async {
    final gen = ++_homeGen;
    final titlesAsOf = titles.tick;
    final asOf = reads?.tick ?? 0;
    final mine = homeMine;
    try {
      final page = await client.conversations(
        orgId,
        limit: mine ? 50 : 30,
        filters: mine ? SessionFilters.myChats(userId!) : const SessionFilters(),
      );
      if (_disposed || gen != _homeGen) return;
      homePage = page.withConversations(titles.applyAll(page.conversations, titlesAsOf));
      _homeAsOf = asOf;
      homeError = null;
      _listed(page.conversations, asOf);
    } catch (e) {
      if (_disposed || gen != _homeGen) return;
      homeError = e;
    }
    _notify();
  }

  Future<void> _recent() async {
    final titlesAsOf = titles.tick;
    final asOf = reads?.tick ?? 0;
    try {
      final page = await client.conversations(orgId, limit: 30, filters: SessionFilters.all);
      recent = titles.applyAll(page.conversations, titlesAsOf);
      recentAsOf = asOf;
      _listed(page.conversations, asOf);
    } catch (_) {
      // Keep the previous activity snapshot.
    }
    _notify();
  }

  /// The most recent 50 owned chats, less the meetings among them, as in background polling.
  Future<void> _myChats() async {
    final user = userId;
    if (user == null || user.isEmpty) return;
    final titlesAsOf = titles.tick;
    final asOf = reads?.tick ?? 0;
    try {
      final page = await client.conversations(orgId, limit: 50, filters: SessionFilters.ownChats(user));
      _setMyChats(titles.applyAll(Conversation.withoutMeetings(page.conversations), titlesAsOf));
      myChatsAsOf = asOf;
      myChatsError = null;
      _listed(page.conversations, asOf);
    } catch (e) {
      myChatsError = e;
    }
    _notify();
  }

  void _listed(List<Conversation> list, int asOf) {
    if (_disposed) return;
    reads?.listsChanged(rows: [for (final c in list) ...c.sessions], asOf: asOf);
  }

  /// The sessions of the web chat [conversationId] in the lists held here.
  Set<String> sessionsOfWebchat(String conversationId) => {
        for (final c in [...?myChats, ...?recent, ...?homePage?.conversations])
          for (final s in c.sessions)
            if (s.isWebchat && s.channelId == conversationId) s.sessionId,
      };

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    titles.dispose();
    _sub?.cancel();
    _debounce?.cancel();
    super.dispose();
  }
}

/// Last agent reply per session, for list previews. Memory only; fetched for
/// rows that are shown, at most once per session per activity time.
class PreviewCache extends ChangeNotifier {
  PreviewCache(this.client, this.orgId);
  final ApiClient client;
  final String orgId;
  final Map<String, String?> _text = {};
  final Map<String, DateTime?> _at = {};
  final Set<String> _inflight = {};
  bool _disposed = false;

  /// Null when unknown (not loaded yet, offline, or no reply).
  String? of(SessionRow s) {
    final have = _at.containsKey(s.sessionId);
    if (!have || _at[s.sessionId] != s.lastActivityAt) _load(s);
    return _text[s.sessionId];
  }

  Future<void> _load(SessionRow s) async {
    if (!_inflight.add(s.sessionId)) return;
    _at[s.sessionId] = s.lastActivityAt;
    try {
      final page = await client.messages(orgId, s.sessionId, limit: 8);
      String? last;
      for (final m in page.messages.reversed) {
        if (m.kind == 'text' && m.sender == s.agentId && m.text.trim().isNotEmpty) {
          last = messageCopyText(m.text.trim());
          break;
        }
      }
      last ??= page.messages.reversed
          .where((m) => m.kind == 'text' && m.text.trim().isNotEmpty)
          .map((m) => m.text.trim())
          .firstOrNull;
      _text[s.sessionId] = last?.replaceAll(RegExp(r'\s+'), ' ');
    } catch (_) {
      // 503 (machine offline) or no access: no preview.
    } finally {
      _inflight.remove(s.sessionId);
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
