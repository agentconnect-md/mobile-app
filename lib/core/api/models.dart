import 'dart:convert';

import '../../ui/agent_glyphs.dart';
import '../webchat/attachments.dart';
import 'computers.dart';

Map<String, dynamic> asMap(dynamic v) =>
    v is Map ? v.cast<String, dynamic>() : <String, dynamic>{};
List<dynamic> asList(dynamic v) => v is List ? v : const [];
String? asStr(dynamic v) => v is String ? v : null;
DateTime? asDate(dynamic v) =>
    v is String ? DateTime.tryParse(v)?.toLocal() : null;

class Me {
  const Me({required this.userId, required this.name});
  final String userId;
  final String name;
  factory Me.fromJson(dynamic j) {
    final m = asMap(j);
    final id = asStr(m['userId']);
    if (id == null) throw const FormatException('me');
    return Me(userId: id, name: asStr(m['name']) ?? asStr(m['email']) ?? '');
  }
}

class Org {
  const Org({required this.id, required this.name, this.role, this.slug});
  final String id;
  final String name;
  final String? role;

  /// The org's segment in console URLs (`/{slug}/…`).
  final String? slug;
  factory Org.fromJson(dynamic j) {
    final m = asMap(j);
    return Org(
      id: asStr(m['id']) ?? '',
      name: asStr(m['name']) ?? asStr(m['slug']) ?? '',
      role: asStr(m['role']),
      slug: asStr(m['slug']),
    );
  }
}

final _iconColor = RegExp(r'^#[0-9a-fA-F]{6}$');

/// What an agent looks like: the glyph and color chosen for it (`icon`), drawn as the web console draws it, else the
/// address the server gives (an uploaded picture, or its own drawing), else null: the runtime's mark.
String? agentIconOf(Map<String, dynamic> m) {
  final icon = asMap(m['icon']);
  final glyph = asStr(icon['glyph']);
  if (icon['kind'] == 'glyph' && glyph != null) {
    // AgentConnect's own agents: the brand mark, which has no plate.
    if (glyph == 'agentconnect') return 'glyph:$glyph:';
    final color = asStr(icon['color']) ?? '';
    if (agentGlyphs.containsKey(glyph) && _iconColor.hasMatch(color)) return 'glyph:$glyph:$color';
  }
  return asStr(m['iconUrl']);
}

class Agent {
  const Agent({
    required this.id,
    required this.name,
    this.displayName,
    this.status,
    this.webchat = false,
    this.description,
    this.runtime,
    this.model,
    this.memoryProvider,
    this.daemonId,
    this.daemonName,
    this.iconUrl,
    this.builtin = false,
    this.paused = false,
    this.placementReady = true,
    this.workspace,
    this.assistant = false,
    this.coordinatorDisabled = false,
    this.placementKind,
    this.setId,
    this.computers,
    this.chatActions,
    this.canEdit = false,
    this.lastModifiedAt,
    this.effort,
    this.permissionMode,
    this.hasPermissionMode = false,
    this.fastMode = false,
    this.modelByDecision = false,
    this.savedCredentials = false,
    this.execution,
    this.mcpServers,
    this.memoryOnDaemon = false,
    this.memoryFollows = false,
  });

  /// It runs somewhere (an agent can be saved without a daemon).
  bool get placed => placementKind == 'set' || placementKind == 'pool' || daemonId != null;

  /// Its memory is kept on the daemon it runs on, and stays there when it moves.
  final bool memoryOnDaemon;

  /// Its memory is kept by the server, and goes along when it moves.
  final bool memoryFollows;

  /// The names of the MCP servers it uses, some of which this member may not see; null when the server does not say.
  final List<String>? mcpServers;

  /// The stored reasoning effort; null: the model's own.
  final String? effort;

  /// The stored permission mode; null: the runtime's own.
  final String? permissionMode;

  /// The server says which permission mode it has (an older one does not).
  final bool hasPermissionMode;
  final bool fastMode;

  /// A Decision picks the model ("By decision"); [model] is only its fallback.
  final bool modelByDecision;

  /// Runs on the organization's saved provider keys, which decide what models it can use.
  final bool savedCredentials;

  /// The strategy its sessions run in (`host`, `srt`, …), which can have models of its own.
  final String? execution;

  /// This member may change the agent (never an organization Viewer, nor someone it is shared with to chat only).
  /// An older server that does not say: no.
  final bool canEdit;

  /// When it was last changed, exactly as the server wrote it: an edit sends it back so a change made meanwhile by
  /// someone else is refused instead of overwritten.
  final String? lastModifiedAt;

  /// The Computers it may use; null when it has none.
  final AgentComputers? computers;

  /// The coordinator is turned off (no Auto): opening the agent starts a
  /// plain chat instead of the member's coordinator conversation.
  final bool coordinatorDisabled;

  /// `daemon`, `set` or `pool`: where the agent is placed (with [setId] for a
  /// member set), to find the daemon whose capabilities apply.
  final String? placementKind;
  final String? setId;

  /// What people may do in its chats (`talk`, `approve`, `settings`); null from an older server.
  final String? chatActions;

  /// Whether chat may change the model, effort and permission mode; an older server decides on each change.
  bool get chatSettings => chatActions == null || chatActions == 'settings';

  /// In assistant mode (`assistantMode.enabled`): it follows things up and
  /// may wait on a person for drafts and proposals.
  final bool assistant;

  /// Where the agent works; null on a scratch workspace or an older server.
  final AgentRepo? workspace;
  final String id;
  final String name;
  final String? displayName;
  final String? status;
  final bool webchat;
  final String? description;
  final String? runtime;
  final String? model;

  /// `native` when the runtime's own memory has no per-session controls.
  final String? memoryProvider;
  final String? daemonId;
  final String? daemonName;

  /// Its picture: an address, or `glyph:<name>:<#rrggbb>` for an icon the app draws itself ([agentIconOf]).
  final String? iconUrl;
  final bool builtin;
  final bool paused;
  final bool placementReady;
  String get label =>
      (displayName != null && displayName!.isNotEmpty) ? displayName! : name;
  bool get active => status == 'active';

  /// Online: active and placed on a machine that can take sessions.
  AgentHealth get health => paused
      ? AgentHealth.paused
      : !active
          ? AgentHealth.offline
          : placementReady
              ? AgentHealth.online
              : AgentHealth.offline;

  factory Agent.fromJson(dynamic j) {
    final m = asMap(j);
    // No binding is the managed default, and a binding without a home is from when the daemon was the only one.
    final memory = asMap(m['memory']);
    final managed = m.containsKey('memory') && (memory.isEmpty || memory['provider'] == 'managed');
    final serverHome = memory['home'] == 'control-plane';
    return Agent(
      id: asStr(m['id']) ?? '',
      name: asStr(m['name']) ?? '',
      displayName: asStr(m['displayName']),
      status: asStr(m['status']),
      webchat: m['ahpWebchat'] == true,
      description: asStr(m['description']),
      runtime: asStr(m['runtime']),
      model: asStr(m['model']),
      memoryProvider: asStr(m['memoryProvider']),
      daemonId: asStr(m['daemonId']),
      coordinatorDisabled: m['coordinatorDisabled'] == true,
      placementKind: asStr(m['placementKind']),
      setId: asStr(m['setId']),
      daemonName: asStr(m['daemonName']),
      iconUrl: agentIconOf(m),
      builtin: m['builtin'] == true,
      paused: m['pause'] == true,
      placementReady: m['placementReady'] != false,
      workspace: AgentRepo.fromJson(m['workspace']),
      chatActions: asStr(m['chatActions']),
      assistant: asMap(m['assistantMode'])['enabled'] == true,
      computers: AgentComputers.fromJson(m['computerUse']),
      canEdit: m['canEdit'] == true,
      lastModifiedAt: asStr(m['lastModifiedAt']),
      effort: asStr(m['reasoningEffort']),
      permissionMode: asStr(m['permissionMode']),
      hasPermissionMode: m.containsKey('permissionMode'),
      fastMode: m['fastMode'] == true,
      modelByDecision: m['modelSelection'] != null,
      savedCredentials: m['modelProvider'] != null,
      execution: asStr(m['execution']),
      memoryOnDaemon: managed && !serverHome,
      memoryFollows: managed && serverHome,
      mcpServers: m['mcpServers'] is List ? asList(m['mcpServers']).whereType<String>().toList() : null,
    );
  }
}

/// An agent's git workspace (`workspace.mode == 'git'`).
class AgentRepo {
  const AgentRepo({required this.gitRepo, this.branch, this.agentDir, this.worktrees = false, this.provider});
  final String gitRepo;

  /// The code host whose credential the checkout uses (`github`, `gitlab`); null for an anonymous clone.
  final String? provider;
  final String? branch;
  final String? agentDir;

  /// Each session gets its own worktree.
  final bool worktrees;

  /// `owner/repo` from an https or ssh address (as the console's `repoLabel`).
  String get label {
    var r = gitRepo.trim();
    if (r.endsWith('.git')) r = r.substring(0, r.length - 4);
    final ssh = RegExp(r'^[\w.-]+@[^:]+:(.+)$').firstMatch(r);
    if (ssh != null) return ssh.group(1)!;
    final uri = Uri.tryParse(r);
    if (uri != null && uri.hasScheme && uri.pathSegments.isNotEmpty) {
      return uri.pathSegments.where((s) => s.isNotEmpty).join('/');
    }
    return r;
  }

  static AgentRepo? fromJson(dynamic j) {
    final m = asMap(j);
    final repo = asStr(m['gitRepo']);
    if (m['mode'] != 'git' || repo == null || repo.isEmpty) return null;
    return AgentRepo(
      gitRepo: repo,
      branch: asStr(m['gitBranch']),
      agentDir: asStr(m['agentDir']),
      worktrees: m['worktree'] == true,
      provider: asStr(asMap(m['credential'])['provider']),
    );
  }
}

enum AgentHealth { online, paused, offline }

/// slack, telegram, discord, feishu, github or chat (webchat and anything else).
/// `chat` is web chat only; scheduled/background runs (dream, hooks without
/// a repo) are `other`.
String sourceOf(String platform) => switch (platform) {
      'slack' || 'telegram' || 'discord' || 'feishu' => platform,
      'hook' => 'github',
      'webchat' => 'chat',
      _ => 'other',
    };

/// A machine that runs agents (`GET /orgs/{org}/daemons`).
class Machine {
  const Machine({
    required this.id,
    required this.name,
    required this.status,
    required this.health,
    required this.cloud,
    this.host,
    this.version,
    this.activeSessions = 0,
    this.cpu,
    this.lastSeenAt,
    this.nodes = 1,
    this.features = const {},
    this.approval,
    this.canManageApproval = false,
    this.memberSetId,
  });

  /// The member set this daemon belongs to (null: none).
  final String? memberSetId;

  /// `capabilities.features` the daemon advertises.
  final Set<String> features;

  /// Owner approval of a self-hosted daemon; null from servers that predate it.
  final DaemonApproval? approval;

  /// The caller is an org owner who may approve or revoke this daemon (in the
  /// web console only: the approval route is interactive-only).
  final bool canManageApproval;

  /// Pending or revoked: the daemon gets no agents, data or credentials.
  bool get notApproved => approval != null && approval!.status != DaemonApprovalStatus.approved;

  /// Members behind this row (the cloud pool is shown as one row).
  final int nodes;
  final String id;
  final String name;
  final String status;
  final String health;
  final bool cloud;
  final String? host;
  final String? version;
  final int activeSessions;

  /// 0–100, or null when the machine reports no load.
  final double? cpu;
  final DateTime? lastSeenAt;

  /// `status` is ready / draining / connecting / pending / unreachable / offline.
  AgentHealth get state => switch (status) {
        'ready' => health == 'degraded' ? AgentHealth.paused : AgentHealth.online,
        'draining' || 'connecting' || 'pending' => AgentHealth.paused,
        _ => AgentHealth.offline,
      };

  /// The install-wide pool as one row: online when any member is, sessions
  /// summed, CPU averaged over members that report it.
  static Machine pool(List<Machine> members) {
    final online = members.where((m) => m.state == AgentHealth.online).toList();
    final cpus = online.map((m) => m.cpu).whereType<double>().toList();
    final versions = <String, int>{};
    for (final m in members) {
      if (m.version != null) versions[m.version!] = (versions[m.version!] ?? 0) + 1;
    }
    final version = versions.entries.isEmpty
        ? null
        : (versions.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
    return Machine(
      id: 'cloud-pool',
      name: '',
      status: online.isNotEmpty
          ? 'ready'
          : members.any((m) => m.state == AgentHealth.paused)
              ? 'connecting'
              : 'offline',
      health: '',
      cloud: true,
      version: version,
      activeSessions: members.fold(0, (s, m) => s + m.activeSessions),
      cpu: cpus.isEmpty ? null : cpus.reduce((a, b) => a + b) / cpus.length,
      nodes: members.length,
    );
  }

  /// This row with the features `GET /daemons/capabilities` reports (the
  /// liveness list carries none).
  Machine withFeatures(Set<String> f) => Machine(
        id: id,
        name: name,
        status: status,
        health: health,
        cloud: cloud,
        host: host,
        version: version,
        activeSessions: activeSessions,
        cpu: cpu,
        lastSeenAt: lastSeenAt,
        nodes: nodes,
        features: {...features, ...f},
        approval: approval,
        canManageApproval: canManageApproval,
        memberSetId: memberSetId,
      );

  factory Machine.fromJson(dynamic j) {
    final m = asMap(j);
    final load = asMap(m['load']);
    final cpu = load['cpu'];
    final active = m['activeSessions'];
    return Machine(
      id: asStr(m['daemonId']) ?? '',
      memberSetId: asStr(m['memberSetId']),
      name: asStr(m['name']) ?? asStr(m['host']) ?? asStr(m['daemonId']) ?? '',
      status: asStr(m['status']) ?? '',
      health: asStr(m['health']) ?? '',
      cloud: m['cloud'] == true,
      host: asStr(m['host']),
      version: asStr(m['agentVersion']),
      activeSessions: active is num ? active.toInt() : 0,
      // Some machines report 0–1, others 0–100.
      cpu: cpu is num ? (cpu <= 1 ? cpu * 100 : cpu).toDouble() : null,
      lastSeenAt: asDate(m['lastSeenAt']),
      features: asList(asMap(m['capabilities'])['features']).whereType<String>().toSet(),
      approval: DaemonApproval.fromJson(m['approval']),
      canManageApproval: m['canManageApproval'] == true,
    );
  }
}

enum DaemonApprovalStatus { pending, approved, revoked }

/// `DaemonViewDto.approval`: who let a daemon run the org's agents.
class DaemonApproval {
  const DaemonApproval({required this.status, this.source, this.changedAt, this.changedBy});
  final DaemonApprovalStatus status;

  /// `owner`, `system`, `legacy_migration`, or null while pending.
  final String? source;
  final DateTime? changedAt;

  /// User id of the owner who changed it, when an owner did.
  final String? changedBy;

  static DaemonApproval? fromJson(dynamic j) {
    if (j is! Map) return null;
    final m = asMap(j);
    final status = switch (asStr(m['status'])) {
      'pending' => DaemonApprovalStatus.pending,
      'approved' => DaemonApprovalStatus.approved,
      'revoked' => DaemonApprovalStatus.revoked,
      _ => null,
    };
    if (status == null) return null;
    return DaemonApproval(
      status: status,
      source: asStr(m['source']),
      changedAt: asDate(m['changedAt']),
      changedBy: asStr(m['changedBy']),
    );
  }
}

enum ActivityState { idle, working, awaiting }

int? _asInt(dynamic v) => v is num && v.isFinite ? v.round() : null;

/// A session's token accounting (`usage` on a session row and on the session
/// detail). Token counts are totals for the session; context and cost are the
/// latest snapshot. Every field is null when the runtime didn't report it.
class SessionUsage {
  const SessionUsage({
    this.totalTokens,
    this.inputTokens,
    this.outputTokens,
    this.thoughtTokens,
    this.cachedReadTokens,
    this.cachedWriteTokens,
    this.contextUsed,
    this.contextSize,
    this.costAmount,
    this.costCurrency,
  });
  final int? totalTokens;
  final int? inputTokens;
  final int? outputTokens;
  final int? thoughtTokens;
  final int? cachedReadTokens;
  final int? cachedWriteTokens;

  /// Tokens in the context window now, and the window's size.
  final int? contextUsed;
  final int? contextSize;
  final double? costAmount;

  /// ISO code of [costAmount] ("USD").
  final String? costCurrency;

  /// Null when the row carries no usage (`usage: null`).
  static SessionUsage? fromJson(dynamic j) {
    if (j is! Map) return null;
    final m = asMap(j);
    final cost = m['costAmount'];
    return SessionUsage(
      totalTokens: _asInt(m['totalTokens']),
      inputTokens: _asInt(m['inputTokens']),
      outputTokens: _asInt(m['outputTokens']),
      thoughtTokens: _asInt(m['thoughtTokens']),
      cachedReadTokens: _asInt(m['cachedReadTokens']),
      cachedWriteTokens: _asInt(m['cachedWriteTokens']),
      contextUsed: _asInt(m['contextUsed']),
      contextSize: _asInt(m['contextSize']),
      costAmount: cost is num && cost.isFinite ? cost.toDouble() : null,
      costCurrency: asStr(m['costCurrency']),
    );
  }
}

final _slackTimestamp = RegExp(r'^\d+\.\d+$');

/// Slack thread IDs are native message timestamps and must retain trailing zeros.
String? slackThreadId(String? value) => value != null && _slackTimestamp.hasMatch(value) ? value : null;

class SessionRow {
  const SessionRow({
    required this.sessionId,
    required this.agentId,
    required this.agentName,
    required this.platform,
    this.title,
    this.status,
    this.lastActivityAt,
    this.threadUrl,
    this.activityState,
    this.channelName,
    this.channelId,
    this.subsession = false,
    this.coordinator = false,
    this.model,
    this.runtime,
    this.effort,
    this.permissionMode,
    this.workspaceIsolation,
    this.contentPurged = false,
    this.usage,
    this.daemonId,
    this.executorDaemonId,
    this.stayedHomeReason,
    this.triggeredBy,
    this.tenantScope,
    this.canContinue = false,
    this.continuationAttachments = AttachPolicy.none,
    this.unread = false,
    this.pullRequestLinked,
    this.meeting = false,
  });

  /// A conversation opened for a Google Meeting (`meeting`); absent on older servers.
  final bool meeting;

  /// The server links a GitHub pull request to this session (a review run, or one it opened); null from a server
  /// that predates the hint. A pull request found only through the session's branch is not counted.
  final bool? pullRequestLinked;

  /// The server's read state for the signed-in member (`unread`): a web chat
  /// with activity, its own or a task's it owns, after they last had it open on
  /// any device. False when absent: read, never opened, or not a web chat.
  final bool unread;

  /// The user who started the session (their user id), when a person did;
  /// null for hooks, schedules and rows that don't say.
  final String? triggeredBy;

  /// Token accounting; null when the session reported none.
  final SessionUsage? usage;

  /// The machine that holds the session (stamped by the server).
  final String? daemonId;

  /// Session detail only: the group member running the session when that is
  /// not its holder, else why it stayed with the holder (`not_on_group`,
  /// `candidates_full`, …). At most one is set.
  final String? executorDaemonId;
  final String? stayedHomeReason;
  final String? tenantScope;
  final bool canContinue;
  final AttachPolicy continuationAttachments;

  /// `session`: the session works in its own worktree; `shared`: in the
  /// agent's checkout. Null on servers that predate the field.
  final String? workspaceIsolation;
  final bool contentPurged;
  bool get ownWorktree => workspaceIsolation == 'session' && !contentPurged;
  final String? effort;
  /// `sessionKey.channel`: for a webchat session, its conversation id.
  final String? channelId;
  /// A task (follow-up, delegated task): never its conversation's own session.
  final bool subsession;
  final bool coordinator;
  final String? permissionMode;
  final String? channelName;
  final String? model;
  final String? runtime;
  final String sessionId;
  final String agentId;
  final String agentName;
  final String platform;
  final String? title;
  final String? status;
  final DateTime? lastActivityAt;
  final String? threadUrl;
  final String? activityState;

  ActivityState get state {
    switch (activityState) {
      case 'awaiting_permission':
        return ActivityState.awaiting;
      case 'thinking':
      case 'tool_call':
        return ActivityState.working;
      default:
        return ActivityState.idle;
    }
  }

  bool get isWebchat => platform == 'webchat';

  /// The webchat conversation to resume when replying, as the web console
  /// does; null for other origins and tasks (they continue by session id).
  String? get webchatConversationId =>
      isWebchat && !subsession && channelId != null && channelId!.isNotEmpty ? channelId : null;

  /// This row under another title (a rename).
  SessionRow withTitle(String? title) => SessionRow(
        title: title,
        sessionId: sessionId,
        agentId: agentId,
        agentName: agentName,
        platform: platform,
        status: status,
        lastActivityAt: lastActivityAt,
        threadUrl: threadUrl,
        activityState: activityState,
        channelName: channelName,
        channelId: channelId,
        subsession: subsession,
        coordinator: coordinator,
        model: model,
        runtime: runtime,
        effort: effort,
        permissionMode: permissionMode,
        workspaceIsolation: workspaceIsolation,
        contentPurged: contentPurged,
        usage: usage,
        daemonId: daemonId,
        executorDaemonId: executorDaemonId,
        stayedHomeReason: stayedHomeReason,
        triggeredBy: triggeredBy,
        tenantScope: tenantScope,
        canContinue: canContinue,
        continuationAttachments: continuationAttachments,
        unread: unread,
        pullRequestLinked: pullRequestLinked,
        meeting: meeting,
      );

  factory SessionRow.fromJson(dynamic j) {
    final m = asMap(j);
    final key = asMap(m['sessionKey']);
    final coordinate = asStr(key['thread']) ?? asStr(m['thread']);
    return SessionRow(
      sessionId: asStr(m['sessionId']) ?? asStr(m['id']) ?? '',
      agentId: asStr(m['agentId']) ?? '',
      agentName: asStr(m['agentName']) ?? '',
      platform: asStr(key['platform']) ?? asStr(m['platform']) ?? '',
      title: asStr(m['title']),
      status: asStr(m['status']),
      lastActivityAt: asDate(m['lastActivityAt']),
      threadUrl: asStr(m['threadUrl']),
      activityState: asStr(m['activityState']),
      channelName: asStr(m['channelName']),
      channelId: asStr(key['channel']) ?? asStr(m['channelId']) ?? asStr(m['channel']),
      subsession: m['subsession'] == true || m['task'] == true,
      coordinator: switch (m['coordinator']) {
        final bool flag => flag,
        _ => coordinate?.startsWith('append:coordinator-') ?? false,
      },
      model: asStr(m['model']),
      runtime: asStr(m['runtime']),
      effort: asStr(m['effort']),
      permissionMode: asStr(m['permissionMode']),
      workspaceIsolation: asStr(m['workspaceIsolation']),
      contentPurged: asStr(m['contentPurgedAt']) != null,
      usage: SessionUsage.fromJson(m['usage']),
      daemonId: asStr(m['daemonId']),
      executorDaemonId: asStr(m['executorDaemonId']),
      stayedHomeReason: asStr(m['stayedHomeReason']),
      triggeredBy: asStr(m['triggeredBy']),
      tenantScope: asStr(m['tenantScope']),
      canContinue: m['canContinue'] == true,
      continuationAttachments: AttachPolicy.fromWire(m['continuationAttachments']),
      unread: m['unread'] == true,
      pullRequestLinked: m['pullRequestLinked'] is bool ? m['pullRequestLinked'] as bool : null,
      meeting: m['meeting'] == true,
    );
  }
}

class Conversation {
  const Conversation({
    required this.key,
    required this.platform,
    required this.sessions,
    this.serverTitle,
    this.memberCount,
    this.representativeId,
  });

  /// How many sessions the conversation has, those a filter left out of [sessions] included; null when not known
  /// (a page opened from one session).
  final int? memberCount;

  /// `representativeSessionId` (a lookup by key only): the member whose title a rename of the conversation changes,
  /// a webchat's primary, else the one that started first.
  final String? representativeId;
  final String key;
  final String platform;
  final List<SessionRow> sessions;

  /// `conversations[].title`: a multi-agent webchat conversation's one title, its primary participant's
  /// (agentconnect #4727), which the web list and push show too; elsewhere a person's rename of a conversation of
  /// several sessions (agentconnect #4886). Null when the server sent none (an older
  /// control plane, a conversation of one, or a primary with no title yet).
  final String? serverTitle;

  List<SessionRow> get _recent {
    final l = [...sessions];
    l.sort((a, b) => (b.lastActivityAt ?? DateTime(1970))
        .compareTo(a.lastActivityAt ?? DateTime(1970)));
    return l;
  }

  SessionRow get primary => _recent.first;

  /// The server's conversation title when it gives one, else the newest titled session's.
  String? get title {
    final own = serverTitle?.trim();
    if (own != null && own.isNotEmpty) return own;
    for (final s in _recent) {
      if (s.title != null && s.title!.trim().isNotEmpty) return s.title!.trim();
    }
    return null;
  }

  DateTime? get lastActivity => primary.lastActivityAt;

  /// [list] without the conversations opened for a meeting, for what the app counts and announces itself. The
  /// server's count and `mine=true` leave them out too; a chat that asked an agent to join one is an ordinary chat.
  static List<Conversation> withoutMeetings(List<Conversation> list) =>
      [for (final c in list) if (!c.sessions.any((s) => s.meeting)) c];

  ActivityState get state {
    var best = ActivityState.idle;
    for (final s in sessions) {
      if (s.state == ActivityState.awaiting) return ActivityState.awaiting;
      if (s.state == ActivityState.working) best = ActivityState.working;
    }
    return best;
  }

  String? get threadUrl {
    for (final s in _recent) {
      if (s.threadUrl != null && s.threadUrl!.isNotEmpty) return s.threadUrl;
    }
    return null;
  }

  /// Source id: slack, telegram, discord, feishu, github, chat.
  String get source => sourceOf(platform);

  /// Where it lives, as in the design: "#deploys", "acme/api#1284", "Chat" (null).
  String? get place {
    for (final s in _recent) {
      final c = s.channelName;
      if (c != null && c.isNotEmpty) return c;
    }
    return null;
  }

  factory Conversation.fromJson(dynamic j) {
    final m = asMap(j);
    final rows = asList(m['sessions']).map(SessionRow.fromJson).toList();
    final representative = asStr(m['representativeSessionId']);
    // A lookup by key sends no title: a webchat's is its representative's, as in the list.
    final named = rows.length > 1 && rows.first.isWebchat
        ? rows.where((s) => s.sessionId == representative).firstOrNull?.title
        : null;
    final members = asList(m['memberSessionIds']).length;
    return Conversation(
      key: asStr(m['key']) ?? (rows.isEmpty ? '' : rows.first.sessionId),
      platform:
          asStr(m['platform']) ?? (rows.isEmpty ? '' : rows.first.platform),
      sessions: rows,
      serverTitle: asStr(m['title']) ?? named,
      memberCount: members == 0 ? null : members,
      representativeId: representative,
    );
  }
}

class ConversationPage {
  const ConversationPage({
    required this.conversations,
    this.nextCursor,
    this.degraded = false,
    this.accessIssues = const [],
    this.total,
  });
  final List<Conversation> conversations;
  final String? nextCursor;

  /// Some conversations are hidden because their access could not be checked for
  /// this sign-in (the server fails closed); [accessIssues] say why, when known.
  final bool degraded;
  final List<SessionAccessIssue> accessIssues;

  /// Matching conversations across all pages; null when the server can't say.
  final int? total;

  /// This page with its rows changed in place (a rename).
  ConversationPage withConversations(List<Conversation> conversations) => ConversationPage(
        conversations: conversations,
        nextCursor: nextCursor,
        degraded: degraded,
        accessIssues: accessIssues,
        total: total,
      );

  factory ConversationPage.fromJson(dynamic j) {
    final m = asMap(j);
    final total = m['total'];
    return ConversationPage(
      conversations: asList(m['conversations'])
          .map(Conversation.fromJson)
          .where((c) => c.sessions.isNotEmpty)
          .toList(),
      nextCursor: asStr(m['nextCursor']),
      degraded: m['accessSyncDegraded'] == true,
      accessIssues: [for (final i in asList(m['accessIssues'])) ?SessionAccessIssue.fromJson(i)],
      total: total is num ? total.toInt() : null,
    );
  }
}

/// Why a provider could not check this sign-in's access to some conversations:
/// `authorization` (the viewer's own account link), `app_authorization` (the
/// app or bot's grant), `quota`, or `unavailable` (clears on its own).
class SessionAccessIssue {
  const SessionAccessIssue({required this.provider, required this.reason, this.region});
  final String provider;
  final String reason;

  /// Feishu only: `feishu` or `lark`.
  final String? region;

  static SessionAccessIssue? fromJson(dynamic j) {
    final m = asMap(j);
    final provider = asStr(m['provider']);
    final reason = asStr(m['reason']);
    if (provider == null || reason == null) return null;
    return SessionAccessIssue(provider: provider, reason: reason, region: asStr(m['region']));
  }
}

enum SessionKind { conversation, task, dream }

/// One value per facet, plus a non-empty selection of session kinds.
class SessionFilters {
  const SessionFilters({this.agent, this.integration, this.channel, this.trigger})
      : kinds = const {SessionKind.conversation}, mine = false;

  const SessionFilters._({this.agent, this.integration, this.channel, this.trigger,
      required this.kinds, this.mine = false});

  /// Unfiltered activity feeds include tasks and dreams as well.
  static const all = SessionFilters._(kinds: {SessionKind.conversation, SessionKind.task, SessionKind.dream});

  final String? agent;
  final String? integration;
  final String? channel;
  final String? trigger;
  final Set<SessionKind> kinds;
  final bool mine;

  /// Web chat conversations each have their own channel id; the console shows
  /// them as one channel and filters them by platform instead.
  static const webchatChannel = 'webchat';

  /// GitHub triggers are grouped per repository: `github-repo:<id>`.
  static const githubRepoPrefix = 'github-repo:';

  bool get active => this != const SessionFilters();

  /// Only chats the member started count toward the badge and notifications.
  factory SessionFilters.ownChats(String userId) => SessionFilters(channel: webchatChannel, trigger: userId);

  /// Home also includes web chats explicitly shared with the member. Older
  /// servers ignore mine, so keep triggeredBy to bound the result there.
  factory SessionFilters.myChats(String userId) => SessionFilters._(
        channel: webchatChannel,
        trigger: userId,
        mine: true,
        kinds: const {SessionKind.conversation},
      );

  SessionFilters with_(SessionFacet facet, String? value) => SessionFilters._(
        agent: facet == SessionFacet.agent ? value : agent,
        integration: facet == SessionFacet.integration ? value : integration,
        channel: facet == SessionFacet.channel ? value : channel,
        trigger: facet == SessionFacet.trigger ? value : trigger,
        kinds: kinds,
        mine: mine,
      );

  SessionFilters toggle(SessionKind kind) {
    final selected = {...kinds};
    if (!selected.add(kind)) selected.remove(kind);
    if (selected.isEmpty) return this;
    return SessionFilters._(
      agent: agent,
      integration: integration,
      channel: channel,
      trigger: trigger,
      mine: mine,
      kinds: Set.unmodifiable(selected),
    );
  }

  String? of(SessionFacet facet) => switch (facet) {
        SessionFacet.agent => agent,
        SessionFacet.integration => integration,
        SessionFacet.channel => channel,
        SessionFacet.trigger => trigger,
      };

  /// Query parameters for `/sessions` and `/sessions/facets`.
  Map<String, Object?> get query {
    final channel = this.channel, trigger = this.trigger;
    final repo = trigger != null && trigger.startsWith(githubRepoPrefix)
        ? trigger.substring(githubRepoPrefix.length)
        : null;
    return {
      if (kinds.length != SessionKind.values.length)
        'kind': [for (final kind in SessionKind.values) if (kinds.contains(kind)) kind.name],
      // Older servers can exclude tasks and dreams, but not conversations.
      if (!kinds.contains(SessionKind.task)) 'tasks': 'exclude',
      if (!kinds.contains(SessionKind.dream)) 'dreams': 'exclude',
      if (mine) 'mine': 'true',
      'agentId': ?agent,
      'integration': ?integration,
      if (channel == webchatChannel) 'platform': 'webchat' else 'channel': ?channel,
      if (repo != null && RegExp(r'^[1-9]\d*$').hasMatch(repo)) 'githubRepoId': repo else 'triggeredBy': ?trigger,
    };
  }

  @override
  bool operator ==(Object other) =>
      other is SessionFilters &&
      other.agent == agent &&
      other.integration == integration &&
      other.channel == channel &&
      other.trigger == trigger &&
      other.mine == mine &&
      other.kinds.length == kinds.length &&
      other.kinds.containsAll(kinds);

  @override
  int get hashCode => Object.hash(agent, integration, channel, trigger, mine, Object.hashAllUnordered(kinds));
}

enum SessionFacet { agent, integration, channel, trigger }

/// `GET /orgs/{org}/sessions/facets`: what else the list can be narrowed by,
/// each facet computed with the other active filters applied.
class SessionFacets {
  const SessionFacets({
    this.agents = const [],
    this.agentNames = const {},
    this.integrations = const [],
    this.channels = const [],
    this.triggers = const [],
  });
  final List<String> agents;
  final Map<String, String> agentNames;
  final List<String> integrations;
  final List<ChannelFacet> channels;
  final List<TriggerFacet> triggers;

  factory SessionFacets.fromJson(dynamic j) {
    final m = asMap(j);
    return SessionFacets(
      agents: asList(m['agents']).whereType<String>().toList(),
      agentNames: {
        for (final e in asMap(m['agentNames']).entries)
          if (e.value is String) e.key: e.value as String,
      },
      integrations: asList(m['integrations']).whereType<String>().toList(),
      channels: asList(m['channels'])
          .map(ChannelFacet.fromJson)
          .where((c) => c.value.isNotEmpty)
          .toList(),
      triggers: asList(m['triggers'])
          .map(TriggerFacet.fromJson)
          .where((t) => t.value.isNotEmpty)
          .toList(),
    );
  }
}

class ChannelFacet {
  const ChannelFacet({
    required this.value,
    required this.platform,
    required this.integration,
    this.name,
    this.triggeredByName,
  });
  final String value;
  final String platform;
  final String integration;
  final String? name;
  final String? triggeredByName;
  factory ChannelFacet.fromJson(dynamic j) {
    final m = asMap(j);
    final platform = asStr(m['platform']) ?? 'slack';
    return ChannelFacet(
      value: asStr(m['value']) ?? '',
      platform: platform,
      integration: asStr(m['integration']) ?? platform,
      name: asStr(m['name']),
      triggeredByName: asStr(m['triggeredByName']),
    );
  }
}

class TriggerFacet {
  const TriggerFacet({
    required this.value,
    required this.integration,
    this.name,
    this.hookKind,
    this.githubRepoId,
  });
  final String value;
  final String integration;
  final String? name;
  final String? hookKind;
  final String? githubRepoId;

  /// The value the filter sends: GitHub hooks collapse per repository.
  String get filterValue => hookKind == 'github' && githubRepoId != null
      ? '${SessionFilters.githubRepoPrefix}$githubRepoId'
      : value;

  factory TriggerFacet.fromJson(dynamic j) {
    final m = asMap(j);
    return TriggerFacet(
      value: asStr(m['value']) ?? '',
      integration: asStr(m['integration']) ?? '',
      name: asStr(m['name']),
      hookKind: asStr(m['hookKind']),
      githubRepoId: asStr(m['githubRepoId']),
    );
  }
}

class ApiMessage {
  const ApiMessage({
    required this.seq,
    required this.sender,
    required this.kind,
    required this.text,
    this.toolCallId,
    this.toolStatus,
    this.toolKind,
    this.body,
    this.bodyTruncated = false,
    this.postId,
    this.senderName,
    this.ts,
    this.platformTs,
    this.eventTimeUs,
    this.thread,
    this.handedTo,
    this.images = const [],
  });
  final String? senderName;
  final DateTime? ts;
  final String? platformTs;
  final int? eventTimeUs;

  /// `view=roots`: the root `postId` of the thread this row is a reply in.
  final String? thread;

  /// The root `postId` of the task thread this message was handed to.
  final String? handedTo;

  /// Inline images (`attachments`) and an agent-shared image's preview.
  final List<ImageAttachment> images;
  final int seq;
  final String sender;
  final String kind;
  final String text;
  final String? toolCallId;
  final String? toolStatus;
  final String? toolKind;
  final String? body;
  final bool bodyTruncated;
  final String? postId;
  factory ApiMessage.fromJson(dynamic j) {
    final m = asMap(j);
    final seq = m['seq'];
    return ApiMessage(
      seq: seq is num ? seq.toInt() : 0,
      sender: asStr(m['sender']) ?? '',
      kind: asStr(m['kind']) ?? 'text',
      text: asStr(m['text']) ?? '',
      toolCallId: asStr(m['toolCallId']),
      toolStatus: asStr(m['toolStatus']),
      toolKind: asStr(m['toolKind']),
      body: asStr(m['body']),
      bodyTruncated: m['bodyTruncated'] == true,
      postId: asStr(m['postId']),
      senderName: asStr(m['senderName']),
      ts: asDate(m['ts']),
      platformTs: asStr(m['ts']),
      eventTimeUs: _asInt(m['eventTimeUs']),
      thread: asStr(m['thread']),
      handedTo: asStr(m['handedTo']),
      images: [
        ...ImageAttachment.listFrom(m['attachments']),
        ?ImageAttachment.sharedFrom(m['sharedImage']),
      ],
    );
  }
}

class MessagePage {
  const MessagePage({
    required this.messages,
    this.nextCursor,
    this.liveCursor,
    this.liveMore = false,
    this.threads = const {},
    this.roots = false,
  });
  final List<ApiMessage> messages;
  final String? nextCursor;

  /// The watermark a later read passes as `after` to get what was added or
  /// changed since this page; null on daemons that don't give one.
  final String? liveCursor;

  /// Another page after [liveCursor] is ready now.
  final bool liveMore;

  /// Thread footers by root id (`view=roots` only).
  final Map<String, ThreadSummary> threads;

  /// Read with `view=roots`: thread replies are marked, footers are given.
  final bool roots;
  factory MessagePage.fromJson(dynamic j, {bool roots = false}) {
    final m = asMap(j);
    final list = asList(m['messages']).map(ApiMessage.fromJson).toList()
      ..sort((a, b) => a.seq.compareTo(b.seq));
    final threads = <String, ThreadSummary>{};
    for (final t in asList(m['threads'])) {
      final s = ThreadSummary.fromJson(t);
      if (s.rootId.isNotEmpty) threads[s.rootId] = s;
    }
    return MessagePage(
      messages: list,
      nextCursor: asStr(m['nextCursor']),
      liveCursor: asStr(m['liveCursor']),
      liveMore: m['liveMore'] == true,
      threads: threads,
      roots: roots,
    );
  }
}

/// Someone who wrote in a thread: an agent or a person.
class ThreadSender {
  const ThreadSender(this.sender, this.name);
  final String sender;
  final String? name;
  static ThreadSender fromJson(dynamic j) {
    final m = asMap(j);
    return ThreadSender(asStr(m['sender']) ?? '', asStr(m['senderName']));
  }
}

/// The task holding a thread, as its footer names it.
class ThreadTask {
  const ThreadTask({this.sessionId, this.title, required this.state, this.starting = false});
  final String? sessionId;
  final String? title;

  /// open / done / failed.
  final String state;
  final bool starting;
  bool get running => state == 'open';
}

/// A thread's footer under its root: replies, repliers, last reply and the
/// task holding it. Excerpts and the task title are absent when [readable] is
/// false (the caller can't view the task's session).
class ThreadSummary {
  const ThreadSummary({
    required this.rootId,
    this.rootExcerpt,
    this.replies = 0,
    this.lastReplyAt,
    this.lastReply,
    this.lastReplyExcerpt,
    this.participants = const [],
    this.task,
    this.running = false,
    this.readable = true,
  });
  final String rootId;
  final String? rootExcerpt;
  final int replies;
  final DateTime? lastReplyAt;
  final ThreadSender? lastReply;
  final String? lastReplyExcerpt;
  final List<ThreadSender> participants;
  final ThreadTask? task;
  final bool running;
  final bool readable;

  factory ThreadSummary.fromJson(dynamic j) {
    final m = asMap(j);
    final r = m['replies'];
    final last = m['lastReply'];
    final t = m['task'];
    final tm = asMap(t);
    return ThreadSummary(
      rootId: asStr(m['rootId']) ?? '',
      rootExcerpt: asStr(m['rootExcerpt']),
      replies: r is num ? r.toInt() : 0,
      lastReplyAt: asDate(m['lastReplyAt']),
      lastReply: last is Map ? ThreadSender.fromJson(last) : null,
      lastReplyExcerpt: asStr(asMap(last)['excerpt']),
      participants: asList(m['participants']).map(ThreadSender.fromJson).where((p) => p.sender.isNotEmpty).toList(),
      task: t is Map
          ? ThreadTask(
              sessionId: asStr(tm['sessionId']),
              title: asStr(tm['title']),
              state: asStr(tm['state']) ?? 'open',
              starting: tm['starting'] == true,
            )
          : null,
      running: m['running'] == true,
      readable: m['readable'] != false,
    );
  }
}

/// One page of a thread: its root first, then replies oldest first.
class ThreadPage {
  const ThreadPage({required this.messages, this.nextCursor, this.summary});
  final List<ApiMessage> messages;
  final String? nextCursor;
  final ThreadSummary? summary;
  factory ThreadPage.fromJson(dynamic j) {
    final m = asMap(j);
    final list = asList(m['messages']).map(ApiMessage.fromJson).toList()
      ..sort((a, b) => a.seq.compareTo(b.seq));
    final s = m['summary'];
    return ThreadPage(
      messages: list,
      nextCursor: asStr(m['nextCursor']),
      summary: s is Map ? ThreadSummary.fromJson(s) : null,
    );
  }
}

class ToolBodyChunk {
  const ToolBodyChunk(this.data, this.nextOffset, {this.sessionId, this.toolCallId});
  final String data;
  final int? nextOffset;
  final String? sessionId;
  final String? toolCallId;
  factory ToolBodyChunk.fromJson(dynamic j) {
    final m = asMap(j);
    final n = m['nextOffset'];
    return ToolBodyChunk(asStr(m['data']) ?? '', n is num ? n.toInt() : null,
        sessionId: asStr(m['sessionId']), toolCallId: asStr(m['toolCallId']));
  }
}

class WebchatGrant {
  const WebchatGrant({
    required this.credential,
    required this.relayUrl,
    required this.conversationId,
  });
  final String credential;
  final String relayUrl;
  final String conversationId;
  factory WebchatGrant.fromJson(dynamic j) {
    final m = asMap(j);
    final t = asStr(m['token']);
    final r = asStr(m['relayUrl']);
    final c = asStr(m['conversationId']);
    if (t == null || r == null || c == null) {
      throw const FormatException('grant');
    }
    return WebchatGrant(credential: t, relayUrl: r, conversationId: c);
  }

  /// wss URL for the live connection. Contains the credential: never log it.
  Uri socketUri() {
    final u = Uri.parse(relayUrl);
    final scheme = u.scheme == 'http' ? 'ws' : 'wss';
    final base =
        u.path.endsWith('/') ? u.path.substring(0, u.path.length - 1) : u.path;
    return u.replace(
      scheme: scheme,
      path: '$base/webchat',
      queryParameters: {'token': credential, 'conversation_id': conversationId},
    );
  }
}

/// One command an agent's runtime advertises (skills and built-ins).
class RuntimeCommand {
  const RuntimeCommand({required this.name, this.description = '', this.hint, this.skill});
  final String name;
  final String description;

  /// Argument hint, or null when it takes none.
  final String? hint;

  /// The daemon's own verdict; null from a daemon that predates it.
  final bool? skill;

  /// A skill (dispatchable as text), not a harness built-in like `/compact`:
  /// the daemon's bit, else the adapters' naming conventions.
  bool get isSkill {
    if (skill != null) return skill!;
    if (name.startsWith(r'$')) return true;
    if (name.startsWith('mcp:')) return false;
    if (name.contains(':')) return true;
    return RegExp(r'\((?:user|project)\)$').hasMatch(description.trimRight());
  }

  static RuntimeCommand? fromJson(dynamic j) {
    final m = asMap(j);
    final name = asStr(m['name']);
    if (name == null || name.isEmpty) return null;
    return RuntimeCommand(
      name: name,
      description: asStr(m['description']) ?? '',
      hint: asStr(m['hint']),
      skill: m['skill'] is bool ? m['skill'] as bool : null,
    );
  }
}

/// The deployment's file transfer (runtime config): the per-file cap, and
/// the largest single PUT when uploads may go in parts.
class FileTransferConfig {
  const FileTransferConfig({required this.maxBytes, this.partBytes});
  final int maxBytes;
  final int? partBytes;

  /// Largest file the app uploads (one PUT; it doesn't do multipart).
  int get singlePutMax => partBytes == null || partBytes! > maxBytes ? maxBytes : partBytes!;

  static FileTransferConfig? fromJson(dynamic j) {
    final m = asMap(j);
    final max = m['maxBytes'];
    final part = m['partBytes'];
    if (max is! num || max <= 0) return null;
    return FileTransferConfig(maxBytes: max.toInt(), partBytes: part is num && part > 0 ? part.toInt() : null);
  }
}

/// A reserved upload: one presigned PUT (multipart grants aren't used).
class UploadGrant {
  const UploadGrant({required this.uploadId, required this.url, required this.headers});
  final String uploadId;

  /// Presigned: holds a signature, never log it.
  final String url;
  final Map<String, String> headers;

  factory UploadGrant.fromJson(dynamic j) {
    final m = asMap(j);
    final id = asStr(m['uploadId']);
    final url = asStr(m['url']);
    if (id == null || url == null) throw const FormatException('upload');
    return UploadGrant(
      uploadId: id,
      url: url,
      headers: {for (final e in asMap(m['headers']).entries) if (e.value is String) e.key: e.value as String},
    );
  }
}

/// Who can see a session (`private`, `org`, `editors`, `external`, `schedule`),
/// from the session detail or the answer to a change.
class SessionAccess {
  const SessionAccess(
      {this.visibility,
      this.pending = false,
      this.canChange = false,
      this.externalProvider,
      this.settled = true,
      this.sharedWith,
      this.ownerUserId,
      this.scheduleAudience});

  /// Null on a server that predates session visibility (read as `org`).
  final String? visibility;

  /// A change waits for the agent's daemon to confirm it.
  final bool pending;

  /// The session's owner may switch it between private and everyone.
  final bool canChange;

  /// `slack`, `github`, `feishu`… when the platform decides who can see it.
  final String? externalProvider;

  /// The platform's members were checked (otherwise the session stays hidden).
  final bool settled;

  /// The members a private session is shared with beside its owner (never the owner); null from a server that
  /// predates sharing. The server keeps the list while the session is `org`, and it applies again once private.
  final List<String>? sharedWith;

  /// The member who owns the session, when its owner is a console member.
  final String? ownerUserId;

  /// Who a `schedule` session's schedule shows it to: `everyone`, `selected` or `owners`.
  final String? scheduleAudience;

  /// The audience that holds; a schedule set to everyone reads as `org`, as in the console.
  String get effective {
    if (visibility == 'schedule' && scheduleAudience == 'everyone') return 'org';
    return visibility ?? 'org';
  }

  /// Members beside the owner can see it while it is private.
  bool get sharedWithMembers => sharedWith?.isNotEmpty ?? false;

  factory SessionAccess.fromJson(dynamic j) {
    final m = asMap(j);
    final shared = m['sharedWith'];
    return SessionAccess(
      visibility: asStr(m['visibility']),
      pending: (asStr(m['visibilityState']) ?? asStr(m['state'])) == 'pending',
      canChange: m['canChangeVisibility'] == true,
      externalProvider: asStr(m['externalProvider']),
      settled: asStr(m['externalResolution']) == 'settled',
      sharedWith: shared is List ? [for (final id in shared) if (id is String && id.isNotEmpty) id] : null,
      ownerUserId: asStr(m['ownerUserId']),
      scheduleAudience: asStr(m['scheduleAudience']),
    );
  }

  SessionAccess changed(SessionAccess answer) => SessionAccess(
      visibility: answer.visibility ?? visibility,
      pending: answer.pending,
      canChange: canChange,
      externalProvider: externalProvider,
      settled: settled,
      sharedWith: answer.sharedWith ?? sharedWith,
      ownerUserId: ownerUserId,
      scheduleAudience: scheduleAudience);
}

/// What a session's detail adds to its list row: who can see it, and the
/// conversation it is a task of.
/// One agent of a multi-agent webchat conversation's live roster (`participants` on the session detail).
class RosterEntry {
  const RosterEntry(this.agentId, {this.name, this.primary = false});
  final String agentId;
  final String? name;
  final bool primary;
}

class SessionInfo {
  const SessionInfo(
      {required this.access,
      this.parentId,
      this.parentTitle,
      this.task = false,
      this.participants,
      this.ownsConversation = false,
      this.canContinue = false,
      this.canRename,
      this.title,
      this.conversationKey});
  final SessionAccess access;

  /// The caller may rename this session (`PUT /sessions/{id}/title`); null from a server that predates it.
  final bool? canRename;

  /// The title it is shown by: a person's rename, else the automatic one.
  final String? title;

  /// The key its conversation is looked up by; null when it stands alone (no channel or thread).
  final String? conversationKey;

  /// The caller may send in this session now (the server's continuation answer).
  final bool canContinue;

  /// A multi-agent webchat conversation's roster in pick order, primary first; null otherwise (or from a
  /// server that predates it).
  final List<RosterEntry>? participants;

  /// The caller owns this webchat conversation.
  final bool ownsConversation;

  /// The roster's primary agent, when the detail names one.
  String? get primaryAgentId {
    for (final p in participants ?? const <RosterEntry>[]) {
      if (p.primary) return p.agentId;
    }
    return null;
  }

  /// The session that started this one (a task's coordinator conversation).
  final String? parentId;
  final String? parentTitle;

  /// This session is a task (delegated task, follow-up or approved proposal).
  final bool task;

  factory SessionInfo.fromJson(dynamic j) {
    final m = asMap(j);
    final parent = asMap(m['parentSession']);
    return SessionInfo(
      access: SessionAccess.fromJson(m),
      parentId: asStr(parent['id']),
      parentTitle: asStr(parent['title']),
      task: m['task'] == true,
      participants: m['participants'] is List
          ? [
              for (final x in asList(m['participants']))
                if (asStr(asMap(x)['agentId']) case final id?)
                  RosterEntry(id, name: asStr(asMap(x)['name']), primary: asMap(x)['primary'] == true),
            ]
          : null,
      ownsConversation: m['ownsConversation'] == true,
      canContinue: m['canContinue'] == true,
      canRename: m['canRename'] is bool ? m['canRename'] as bool : null,
      title: asStr(m['title']),
      conversationKey: encodeConversationKey(
          platform: asStr(m['platform']),
          tenantScope: asStr(m['tenantScope']),
          channel: asStr(m['channel']),
          thread: asStr(m['thread'])),
    );
  }
}

final _uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$', caseSensitive: false);

/// A conversation's key as the server and the console encode it (`conversation-key.ts`): the bare id of an ordinary
/// webchat conversation, else base64url of platform, tenant, channel and thread joined by NUL.
String? encodeConversationKey({String? platform, String? tenantScope, String? channel, String? thread}) {
  if (channel == null || channel.isEmpty || thread == null || thread.isEmpty) return null;
  final p = platform == null || platform.isEmpty ? 'slack' : platform;
  if (p == 'webchat' && _uuid.hasMatch(channel) && thread == 'webchat:$channel') return channel;
  return base64Url.encode(utf8.encode([p, tenantScope ?? '', channel, thread].join('\u0000'))).replaceAll('=', '');
}

