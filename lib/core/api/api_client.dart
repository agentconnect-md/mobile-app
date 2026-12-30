import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../auth/http_fetch.dart';
import '../auth/oauth_session.dart';

export '../auth/http_fetch.dart' show NetworkException;
import '../push/push.dart';
import '../webchat/attachments.dart';
import 'agent_mcp.dart';
import 'agent_move.dart';
import 'approvals.dart';
import 'artifact_folders.dart';
import 'artifact_shares.dart';
import 'artifact_sharing.dart';
import 'artifacts.dart';
import 'assistant_drafts.dart';
import 'capability_requests.dart';
import 'computers.dart';
import 'mcp_operations.dart';
import 'models.dart';
import 'pull_request.dart';
import 'runtime_catalog.dart';
import 'runtime_models.dart';
import 'schedules.dart';
import 'workspace.dart';

class ApiException implements Exception {
  ApiException(this.status, [this.code, this.message, this.details]);
  final int status;
  final String? code;

  /// The refusal's `details` object, when it sent one (a fork's `reason`).
  final Map<String, dynamic>? details;

  /// Server message (never shown verbatim; used to tell a read-only grant apart).
  final String? message;

  /// 403 because the sign-in was granted without write access.
  bool get readOnlyGrant =>
      status == 403 && (message?.contains('read-only') ?? false);

  /// 403 because the person is a Viewer in the organization, who is read-only whatever the sign-in allows
  /// (agentconnect #5289). Its message also reads as [readOnlyGrant], so ask this first.
  bool get organizationViewer => status == 403 && (message?.contains('viewers are read-only') ?? false);
  @override
  String toString() => 'ApiException($status)';
}

class _NoTokens implements TokenProvider {
  const _NoTokens();
  @override
  Future<String> accessToken() async => throw SignInEnded();
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
  @override
  bool get canWrite => false;
}

/// An upload the person stopped.
class UploadCancelled implements Exception {
  const UploadCancelled();
}

/// The server answered, but not with JSON (typically a web page).
class BadResponseException implements Exception {}

/// A failure that says nothing about the request itself: the connection dropped before an answer (a kept-alive
/// connection the server or a proxy had closed), or a gateway could not reach the API (502, 503, 504).
bool isTransientFailure(Object e) =>
    e is NetworkException || (e is ApiException && (e.status == 502 || e.status == 503 || e.status == 504));

/// Runs [call], and once more after [delay] when it fails transiently ([isTransientFailure]). Only for requests the
/// server treats as idempotent: the first one may have reached it.
Future<T> retryingTransient<T>(Future<T> Function() call,
    {Duration delay = const Duration(milliseconds: 400), void Function()? onRetry}) async {
  try {
    return await call();
  } catch (e) {
    if (!isTransientFailure(e)) rethrow;
    onRetry?.call();
    await Future<void>.delayed(delay);
    return call();
  }
}

/// A string, a repeated key (`Iterable<String>`), or null per parameter.
typedef ApiQuery = Map<String, Object?>;

/// Thin HTTP client. It never logs URLs, headers or bodies.
class ApiClient {
  ApiClient(this.apiBase, this.tokens, {this.onUnauthorized}) : anonymous = false {
    _http
      ..connectionTimeout = const Duration(seconds: 15)
      ..userAgent = 'AgentConnect-iOS/1.0';
  }

  /// A client that sends no credentials, for public reads (a `public` share link, the runtime config).
  ApiClient.anonymous(this.apiBase) : tokens = const _NoTokens(), onUnauthorized = null, anonymous = true {
    _http
      ..connectionTimeout = const Duration(seconds: 15)
      ..userAgent = 'AgentConnect-iOS/1.0';
  }

  /// Sends no Authorization header.
  final bool anonymous;

  final String apiBase;

  /// The only source of credentials (see `core/auth`).
  final TokenProvider tokens;
  final void Function()? onUnauthorized;
  final HttpClient _http = HttpClient();

  Uri uri(String path, [ApiQuery? query]) {
    final base = Uri.parse(apiBase);
    final q = <String, Object>{};
    query?.forEach((k, v) {
      if (v == null || v == '') return;
      if (v is String) {
        q[k] = v;
      } else if (v is Iterable<String>) {
        final values = v.where((s) => s.isNotEmpty).toList();
        if (values.isNotEmpty) q[k] = values;
      } else {
        throw ArgumentError('Expected a string or strings for query parameter $k');
      }
    });
    final basePath = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    return base.replace(
      path: '$basePath$path',
      queryParameters: q.isEmpty ? null : q,
    );
  }

  /// Sets the Bearer header and returns the token used, so a 401 can be
  /// matched to it. Throws [SignInEnded] when the sign-in is gone.
  Future<String> authorize(HttpClientRequest req) async {
    final String cred;
    try {
      cred = await tokens.accessToken();
    } on SignInEnded {
      onUnauthorized?.call();
      throw ApiException(401);
    }
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $cred');
    req.headers.set(HttpHeaders.userAgentHeader, 'AgentConnect-iOS/1.0');
    return cred;
  }

  /// After a 401: true when a refreshed token is ready for one retry.
  Future<bool> recoverFromUnauthorized(String used) =>
      tokens.refreshAfter401(used);

  Future<dynamic> request(
    String method,
    String path, {
    ApiQuery? query,
    Object? body,
  }) async {
    final bytes = await _send(method, path, query: query, body: body);
    if (bytes.isEmpty) return null;
    try {
      return jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw BadResponseException();
    }
  }

  /// [request] for work the server finishes before it answers.
  Future<dynamic> requestSlow(String method, String path, {Object? body}) async {
    final bytes = await _send(method, path, body: body, answerWithin: const Duration(minutes: 3));
    try {
      return jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw BadResponseException();
    }
  }

  /// A raw response body (file downloads); errors as [request].
  Future<Uint8List> requestBytes(String path, {ApiQuery? query}) =>
      _send('GET', path, query: query, accept: '*/*', timeout: const Duration(seconds: 90));

  Future<Uint8List> _send(
    String method,
    String path, {
    ApiQuery? query,
    Object? body,
    String accept = 'application/json',
    Duration timeout = const Duration(seconds: 30),
    Duration answerWithin = const Duration(seconds: 30),
  }) async {
    var retried = false;
    while (true) {
      try {
        final req = await _http.openUrl(method, uri(path, query));
        final used = anonymous ? '' : await authorize(req);
        if (anonymous) req.headers.set(HttpHeaders.userAgentHeader, 'AgentConnect-iOS/1.0');
        req.headers.set(HttpHeaders.acceptHeader, accept);
        if (body != null) {
          req.headers.contentType = ContentType.json;
          req.add(utf8.encode(jsonEncode(body)));
        }
        final res = await req.close().timeout(answerWithin);
        final builder = BytesBuilder(copy: false);
        await res.forEach(builder.add).timeout(timeout);
        final bytes = builder.takeBytes();
        final status = res.statusCode;
        if (status == 401) {
          if (anonymous) throw ApiException(401);
          if (!retried && await recoverFromUnauthorized(used)) {
            retried = true;
            continue;
          }
          onUnauthorized?.call();
          throw ApiException(401);
        }
        if (status >= 400) {
          String? code;
          String? message;
          Map<String, dynamic>? details;
          try {
            final m = asMap(jsonDecode(utf8.decode(bytes)));
            code = asStr(m['code']);
            message = asStr(m['message']);
            if (m['details'] is Map) details = asMap(m['details']);
          } catch (_) {}
          throw ApiException(status, code, message, details);
        }
        return bytes;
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
  }

  Future<Me> me() async => Me.fromJson(await request('GET', '/me'));

  Future<List<Org>> orgs() async =>
      asList(await request('GET', '/orgs')).map(Org.fromJson).toList();

  /// Status of `GET /orgs/{org}/agents` without throwing: used to find the one
  /// organization a sign-in is bound to (other orgs answer 404).
  Future<int> probeOrg(String org) async {
    try {
      await request('GET', '/orgs/$org/agents');
      return 200;
    } on ApiException catch (e) {
      return e.status;
    }
  }

  Future<List<Machine>> machines(String org) async =>
      asList(await request('GET', '/orgs/$org/daemons'))
          .map(Machine.fromJson)
          .where((m) => m.id.isNotEmpty)
          .toList();

  /// What each daemon can run (`GET /daemons/capabilities`): its features by
  /// daemon id. `GET /daemons` is liveness only and carries none.
  Future<Map<String, Set<String>>> daemonFeatures(String org) async {
    final out = <String, Set<String>>{};
    for (final row in asList(await request('GET', '/orgs/$org/daemons/capabilities'))) {
      final m = asMap(row);
      final id = asStr(m['daemonId']);
      if (id != null) out[id] = asList(asMap(m['capabilities'])['features']).whereType<String>().toSet();
    }
    return out;
  }

  Future<List<Agent>> agents(String org) async =>
      asList(await request('GET', '/orgs/$org/agents'))
          .map(Agent.fromJson)
          .toList();

  /// One agent (`GET /agents/{id}`); 404 when it is gone or hidden.
  Future<Agent> agent(String org, String id) async {
    final a = Agent.fromJson(await request('GET', '/orgs/$org/agents/$id'));
    if (a.id.isEmpty) throw BadResponseException();
    return a;
  }

  /// Saves [changes] (only the fields that changed) on an agent and returns it as saved. [base] is the
  /// `lastModifiedAt` the edit started from: when the agent changed since, nothing is saved and this throws 409
  /// [agentChanged]. A server older than that check (agentconnect #5217) refuses the unknown field; the agent is
  /// then read and compared here, just before saving without it.
  Future<Agent> updateAgent(String org, String id, Map<String, Object?> changes, {String? base}) async {
    final path = '/orgs/$org/agents/$id';
    if (base != null) {
      try {
        return Agent.fromJson(await request('PATCH', path, body: {...changes, _baseField: base}));
      } on ApiException catch (e) {
        if (e.status != 400 || !jsonEncode(e.details).contains(_baseField)) rethrow;
      }
      if ((await agent(org, id)).lastModifiedAt != base) throw ApiException(409, agentChanged);
    }
    return Agent.fromJson(await request('PATCH', path, body: changes));
  }

  static const _baseField = 'expectedLastModifiedAt';

  /// The code of a 409 that means someone else changed the agent after it was read.
  static const agentChanged = 'AGENT_CHANGED';

  /// One Computer this member can see; 404 when it is gone or hidden.
  Future<Computer> computer(String org, String id) async {
    final c = Computer.fromJson(await request('GET', '/orgs/$org/computers/$id'));
    if (c == null) throw BadResponseException();
    return c;
  }

  /// Every Computer this member can see, for an agent's managed ones.
  Future<List<Computer>> computers(String org) async =>
      asList(await request('GET', '/orgs/$org/computers')).map(Computer.fromJson).whereType<Computer>().toList();

  /// A watch-only viewer token (mobile-computer-viewer.md §2.2). 403 when not allowed to watch, 409 revoked or offline,
  /// 429 at a viewer quota, 402 or 503 when Cloud compute or a relay is unavailable.
  Future<ViewerGrant> computerViewer(String org, String id, {String? desktop}) async => ViewerGrant.fromJson(
      await request('POST', '/orgs/$org/computers/$id/viewer',
          query: {'mode': 'view', 'desktop': desktop}, body: const <String, Object>{}));

  /// The organization's members, to name a person who took over a Computer.
  Future<List<Member>> members(String org) async =>
      asList(await request('GET', '/orgs/$org/members')).map(Member.fromJson).whereType<Member>().toList();

  /// Any member can read these for a shared audience. Managing service accounts is owner-only.
  Future<List<Member>> serviceAccountMembers(String org) async =>
      asList(await request('GET', '/orgs/$org/members/service-accounts'))
          .map(Member.fromJson)
          .whereType<Member>()
          .toList();

  /// The org's scheduled runs this sign-in can see (`GET /crons`).
  Future<List<Schedule>> schedules(String org) async =>
      Schedule.listFromJson(await request('GET', '/orgs/$org/crons'));

  /// Runs a daemon reported for a schedule, newest first. 404 when the
  /// schedule is gone or not visible.
  Future<List<ScheduleRun>> scheduleRuns(String org, String id) async =>
      ScheduleRun.listFromJson(await request('GET', '/orgs/$org/crons/$id/runs'));

  /// Turns a schedule on or off. The server has no partial update: the whole
  /// definition goes back with `enabled` changed. 403 without edit rights,
  /// 409 while its agent is being moved.
  Future<Schedule> setScheduleEnabled(String org, Schedule s, bool enabled) async {
    final body = s.updateBody(enabled: enabled);
    if (body == null) throw ApiException(409);
    final saved = Schedule.fromJson(await request('PUT', '/orgs/$org/crons/${s.id}', body: body));
    if (saved == null) throw BadResponseException();
    return saved;
  }

  /// Asks the schedule's daemon to run it now. 202 only means the daemon took
  /// the request; the run shows up in [scheduleRuns] later. 403 without edit
  /// rights, 409 while the agent is being moved, 503 when its daemon is offline.
  Future<void> runSchedule(String org, String id) async {
    await request('POST', '/orgs/$org/crons/$id/run', body: const <String, Object>{});
  }

  /// The channel's name on its platform, from the org's integrations; null
  /// when none of them lists it.
  Future<String?> scheduleChannelName(String org, Schedule s) async {
    final channel = s.targetChannel;
    if (channel == null) return null;
    return integrationChannelName(await request('GET', '/orgs/$org/integrations'), channel,
        integrationId: s.targetIntegrationId, agentId: s.agentId);
  }

  Future<ConversationPage> conversations(
    String org, {
    String? cursor,
    SessionFilters filters = const SessionFilters(),
    int limit = 30,
  }) async {
    final j = await request(
      'GET',
      '/orgs/$org/sessions',
      query: {
        'limit': '$limit',
        'cursor': cursor,
        ...filters.query,
      },
    );
    return ConversationPage.fromJson(j);
  }

  /// The conversation [key] names (a webchat conversation id, or an encoded key), with every member session;
  /// null when it has none this sign-in can see.
  Future<Conversation?> conversationByKey(String org, String key) async {
    final j = await request('GET', '/orgs/$org/sessions', query: {'conversationKey': key, 'limit': '50'});
    return ConversationPage.fromJson(j).conversations.firstOrNull;
  }

  /// Most session ids one `read-state` call takes.
  static const readStateBatch = 50;

  /// `PUT /orgs/{org}/sessions/read-state`: the signed-in member has these
  /// sessions open now, so their activity up to this moment is read on every
  /// device. Ids the member can't view are skipped by the server; more than
  /// [readStateBatch] go in several calls. Stores ids and a timestamp only.
  Future<void> markSessionsRead(String org, Iterable<String> sessionIds) async {
    final ids = sessionIds.where((id) => id.isNotEmpty).toSet().toList();
    for (var i = 0; i < ids.length; i += readStateBatch) {
      final end = i + readStateBatch < ids.length ? i + readStateBatch : ids.length;
      await request('PUT', '/orgs/$org/sessions/read-state', body: {'sessionIds': ids.sublist(i, end)});
    }
  }

  /// `PUT /orgs/{org}/me/push-devices/{installationId}`: this install's push
  /// token for the signed-in member (design `mobile-push.md` §4). Answers
  /// `{ installationId, delivery: on | off, reason?, events }`.
  Future<Object?> registerPushDevice(String org, String installationId, Map<String, Object?> body) =>
      request('PUT', '/orgs/$org/me/push-devices/${Uri.encodeComponent(installationId)}', body: body);

  /// `DELETE /orgs/{org}/me/push-devices/{installationId}` → 204.
  Future<void> unregisterPushDevice(String org, String installationId) async {
    await request('DELETE', '/orgs/$org/me/push-devices/${Uri.encodeComponent(installationId)}');
  }

  /// `PUT /me/devices/current`: the device this sign-in belongs to reports its
  /// app and OS version (design `mobile-devices-qr-login.md` §5.4). 404 on a
  /// server without devices or for a grant that is not a device's.
  Future<void> updateCurrentDevice(Map<String, Object?> body) async {
    await request('PUT', '/me/devices/current', body: body);
  }

  /// `DELETE /me/devices/current` → 204: signs this device out of every
  /// organization on the server (revokes all of its grants).
  Future<void> signOutCurrentDevice() async {
    await request('DELETE', '/me/devices/current');
  }

  /// `GET /orgs/{org}/me/attention`: the member's badge over all their sessions.
  Future<Attention> attention(String org) async =>
      Attention.fromJson(await request('GET', '/orgs/$org/me/attention'));

  Future<SessionFacets> sessionFacets(String org, SessionFilters filters) async =>
      SessionFacets.fromJson(
          await request('GET', '/orgs/$org/sessions/facets', query: filters.query));

  /// Session rows newest first (`view=flat`), optionally for one agent.
  Future<List<SessionRow>> sessionRows(String org, {String? agentId, int limit = 50}) async =>
      (await sessionRowsPage(org, agentId: agentId, limit: limit)).rows;

  /// One page of [sessionRows]; `cursor` is null on the last page.
  Future<({List<SessionRow> rows, String? cursor})> sessionRowsPage(String org,
      {String? agentId, String? cursor, int limit = 50}) async {
    final j = asMap(await request(
      'GET',
      '/orgs/$org/sessions',
      query: {'view': 'flat', 'limit': '$limit', 'agentId': agentId, 'cursor': cursor},
    ));
    return (rows: asList(j['sessions']).map(SessionRow.fromJson).toList(), cursor: asStr(j['nextCursor']));
  }

  Future<List<SessionRow>> awaitingSessions(String org) async {
    final j = await request(
      'GET',
      '/orgs/$org/sessions',
      query: {
        'view': 'flat',
        'activityState': 'awaiting_permission',
        'limit': '200',
      },
    );
    return asList(asMap(j)['sessions']).map(SessionRow.fromJson).toList();
  }

  /// A page of a session's messages. With [roots], a coordinator page's main
  /// timeline: thread replies marked with `thread`, plus thread footers; 409
  /// `DAEMON_FEATURE_MISSING` on daemons without threads. [cursor] pages back
  /// to older messages; [after] (a page's `liveCursor`, never with [cursor])
  /// reads forward: the rows added or changed since that page.
  Future<MessagePage> messages(
    String org,
    String sessionId, {
    String? cursor,
    String? after,
    int limit = 50,
    bool roots = false,
  }) async {
    final j = await request(
      'GET',
      '/orgs/$org/sessions/$sessionId/messages',
      query: {'limit': '$limit', 'cursor': cursor, 'after': after, 'view': roots ? 'roots' : null},
    );
    return MessagePage.fromJson(j, roots: roots);
  }

  /// One thread of a session: the root, then its messages oldest first.
  /// 404 when the root is unknown or names a reply; 409 / 503 as [messages].
  Future<ThreadPage> threadMessages(
    String org,
    String sessionId,
    String rootId, {
    String? cursor,
    int limit = 50,
  }) async {
    final j = await request(
      'GET',
      '/orgs/$org/sessions/$sessionId/threads/$rootId/messages',
      query: {'limit': '$limit', 'cursor': cursor},
    );
    return ThreadPage.fromJson(j);
  }

  Future<ToolBodyChunk> toolBody(
    String org,
    String sessionId,
    String toolCallId, {
    int offset = 0,
  }) async {
    final j = await request(
      'GET',
      '/orgs/$org/sessions/$sessionId/tool-body',
      query: {'toolCallId': toolCallId, 'offset': '$offset'},
    );
    return ToolBodyChunk.fromJson(j);
  }

  Future<List<Approval>> agentApprovals(String org, String agentId) async {
    final j = await request(
      'GET',
      '/orgs/$org/agents/$agentId/permission-requests',
    );
    return asList(asMap(j)['requests']).map(Approval.fromJson).toList();
  }

  Future<List<Approval>> sessionApprovals(String org, String sessionId) async {
    final j = await request(
      'GET',
      '/orgs/$org/sessions/$sessionId/permission-requests',
    );
    return asList(asMap(j)['requests'])
        .map((e) => Approval.fromJson(e)..viaSession = true)
        .toList();
  }

  Future<void> decide(String org, Approval a, ApprovalOption o) async {
    final base = a.viaSession
        ? '/orgs/$org/sessions/${a.sessionId}'
        : '/orgs/$org/agents/${a.agentId}';
    await request(
      'POST',
      '$base/permission-requests/${a.id}/decision',
      body: {
        'decision': o.isAllow ? 'allow' : 'deny',
        if (o.id.isNotEmpty) 'optionId': o.id,
      },
    );
  }

  /// The messages and proposals an agent waits on a person for, soonest to
  /// lapse first (at most 50). Editors of the agent only (403 otherwise);
  /// 409 when it isn't in assistant mode or its daemon is too old; 503 offline.
  Future<({List<AssistantDraft> drafts, bool truncated})> assistantDrafts(String org, String agentId) async {
    final m = asMap(await request('GET', '/orgs/$org/agents/$agentId/assistant/drafts'));
    return (
      drafts: asList(m['drafts']).map(AssistantDraft.fromJson).whereType<AssistantDraft>().toList(),
      truncated: m['truncated'] == true,
    );
  }

  /// Approves a draft (posts it unchanged, once; starts a proposal's task or
  /// takes its follow-up) or discards it. 409 with a `code` when it expired
  /// (`DRAFT_EXPIRED`), was already decided (`DRAFT_ALREADY_DECIDED`) or the
  /// agent runs as many tasks as it may (`SUBSESSION_LIMIT`); 503
  /// `DECISION_UNCONFIRMED` when it was sent but not confirmed.
  Future<DraftOutcome> decideAssistantDraft(String org, String agentId, String draftId,
      {required bool approve}) async {
    final o = DraftOutcome.fromJson(await request(
      'POST',
      '/orgs/$org/agents/$agentId/assistant/drafts/${Uri.encodeComponent(draftId)}/decision',
      body: {'decision': approve ? 'approve' : 'discard'},
    ));
    if (o == null) throw BadResponseException();
    return o;
  }

  /// One capability request: where it stands and what the viewer may do.
  /// 404 when it is gone or its agent isn't theirs to see. (Declining,
  /// reopening and forwarding take an interactive console sign-in: the
  /// server refuses them to this app's OAuth token.)
  Future<CapabilityRequest> capabilityRequest(String org, String requestId) async {
    final r = CapabilityRequest.fromJson(await request('GET', '/orgs/$org/capability-requests/$requestId'));
    if (r == null) throw BadResponseException();
    return r;
  }

  String _mcpOperations(String org, String agentId, String conversationId) =>
      '/orgs/$org/agents/$agentId/webchat/$conversationId/mcp-operations';

  /// The MCP operations waiting for this conversation owner's approval
  /// (pending and not expired only). 404 for anyone but the owner.
  Future<List<McpOperation>> mcpOperations(String org, String agentId, String conversationId) async =>
      asList(await request('GET', _mcpOperations(org, agentId, conversationId)))
          .map(McpOperation.fromJson)
          .whereType<McpOperation>()
          .toList();

  /// One operation as it stands now, settled or not.
  Future<McpOperation> mcpOperation(String org, String agentId, String conversationId, String operationId) async {
    final o = McpOperation.fromJson(
        await request('GET', '${_mcpOperations(org, agentId, conversationId)}/$operationId'));
    if (o == null) throw BadResponseException();
    return o;
  }

  /// Approves (and runs) or denies an operation; answers how it stands after.
  /// 409 when it is no longer pending.
  Future<McpOperation> decideMcpOperation(String org, String agentId, String conversationId, String operationId,
      {required bool approve}) async {
    final o = McpOperation.fromJson(await request(
      'POST',
      '${_mcpOperations(org, agentId, conversationId)}/$operationId/decision',
      body: {'decision': approve ? 'approve' : 'deny'},
    ));
    if (o == null) throw BadResponseException();
    return o;
  }

  /// The member's private coordinator conversation with an agent, created on
  /// first use, with its current session once it has one
  /// (auto-session-mode.md §10; the web console's openCoordinatorConversation).
  Future<({String conversationId, String? sessionId})> coordinatorConversation(String org, String agentId) async {
    final m = asMap(await request(
      'POST',
      '/orgs/$org/agents/$agentId/webchat/token',
      body: {'coordinator': true, 'protocol': 'legacy'},
    ));
    final id = asStr(m['conversationId']);
    if (id == null || id.isEmpty) throw BadResponseException();
    final session = asStr(m['sessionId']);
    return (conversationId: id, sessionId: session == null || session.isEmpty ? null : session);
  }

  Future<WebchatGrant> newChatGrant(String org, String agentId) async {
    final j = await request(
      'POST',
      '/orgs/$org/agents/$agentId/webchat/token',
      body: {'protocol': 'legacy'},
    );
    return WebchatGrant.fromJson(j);
  }

  /// Creates a multi-agent webchat conversation, primary first; 409 when an agent's daemon can't take part.
  Future<WebchatGrant> newRoomGrant(String org, List<String> agentIds) async {
    final j = await request(
      'POST',
      '/orgs/$org/webchat/conversations/token',
      body: {'agentIds': agentIds, 'protocol': 'legacy'},
    );
    return WebchatGrant.fromJson(j);
  }

  /// Adds [agentId] to a conversation the caller owns (idempotent); the roster it answers with, primary first.
  Future<List<RosterEntry>> addConversationAgent(String org, String conversationId, String agentId) async =>
      _roster(await request('POST', '/orgs/$org/webchat/conversations/$conversationId/agents',
          body: {'agentId': agentId}));

  /// Removes a non-primary [agentId] from a conversation the caller owns (idempotent); the roster left.
  Future<List<RosterEntry>> removeConversationAgent(String org, String conversationId, String agentId) async =>
      _roster(await request('DELETE', '/orgs/$org/webchat/conversations/$conversationId/agents/$agentId'));

  List<RosterEntry> _roster(dynamic j) => [
        for (final x in asList(asMap(j)['participants']))
          if (asStr(asMap(x)['agentId']) case final id?) RosterEntry(id, primary: asMap(x)['primary'] == true),
      ];

  /// Resumes a webchat conversation, as the web console does: the
  /// conversation-scoped mint first (it accepts any participant agent), the
  /// per-agent mint on 404 (a server that predates the conversation route).
  Future<WebchatGrant> resumeChatGrant(String org, String agentId, String conversationId) async {
    try {
      return WebchatGrant.fromJson(await request(
        'POST',
        '/orgs/$org/webchat/conversations/token',
        body: {'conversationId': conversationId, 'protocol': 'legacy'},
      ));
    } on ApiException catch (e) {
      if (e.status != 404) rethrow;
    }
    return WebchatGrant.fromJson(await request(
      'POST',
      '/orgs/$org/agents/$agentId/webchat/token',
      body: {'conversationId': conversationId, 'protocol': 'legacy'},
    ));
  }

  /// Continues a session of another origin (hook, Slack…) or a delegated task.
  Future<WebchatGrant> continueChatGrant(String org, String sessionId) async {
    final j = await request(
      'POST',
      '/orgs/$org/sessions/$sessionId/webchat/token',
      body: {'protocol': 'legacy'},
    );
    return WebchatGrant.fromJson(j);
  }

  /// Tasks a conversation started (newest first). 409 when the daemon is too old.
  Future<List<AgentTask>> tasks(String org, String agentId, String parentSessionId) async {
    final j = await request('GET', '/orgs/$org/agents/$agentId/assistant/subsessions',
        query: {'parentSessionId': parentSessionId, 'limit': '50'});
    return asList(asMap(j)['subsessions']).map(AgentTask.fromJson).toList();
  }

  /// A folder of the workspace, or with [root] (`outputs`, `uploads`) of the
  /// session's own files directory: what the agent made and what was sent to it.
  Future<DirPage> files(String org, String agentId,
          {String? sessionId, String path = '', String? cursor, String? root}) async =>
      DirPage.fromJson(await request('GET', '/orgs/$org/agents/$agentId/workspace/files', query: {
        'sessionId': sessionId,
        'path': path.isEmpty ? null : path,
        'limit': '200',
        'cursor': cursor,
        'root': root,
      }));

  /// One slice of a text file (64 KiB from [offset]).
  Future<FileSlice> file(String org, String agentId, String path,
          {String? sessionId, int offset = 0, String? root}) async =>
      FileSlice.fromJson(await request('GET', '/orgs/$org/agents/$agentId/workspace/file',
          query: {'sessionId': sessionId, 'path': path, 'offset': offset > 0 ? '$offset' : null, 'root': root}));

  /// A file's original bytes (images, PDFs; up to 8 MiB, 413 above). With [sha256], a shared file's digest, the
  /// server refuses bytes that no longer match it (409 `WORKSPACE_FILE_CHANGED`).
  Future<Uint8List> fileBytes(String org, String agentId, String path,
          {String? sessionId, String? root, String? sha256}) =>
      requestBytes('/orgs/$org/agents/$agentId/workspace/file/download',
          query: {'sessionId': sessionId, 'path': path, 'root': root, 'sha256': sha256});

  /// The copy of a file kept when an agent shared it in [sessionId], by the digest its `[shared: …]` line records: a
  /// short-lived signed URL, or null when none was kept or the server is older.
  Future<Uri?> sessionSharedFile(String org, String sessionId, String sha256, String name) async {
    try {
      final j = asMap(await request('GET', '/orgs/$org/sessions/$sessionId/shared-files/$sha256', query: {'name': name}));
      return Uri.tryParse(asStr(j['url']) ?? '')?.takeIfHttp;
    } on ApiException catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }

  /// Where the original of an image an agent shared stands, with a short-lived signed URL when it can be read.
  Future<({String? status, Uri? url})> sharedImageOriginal(String org, String sessionId, String attachmentId) async {
    final j = asMap(await request('POST', '/orgs/$org/sessions/$sessionId/shared-images/$attachmentId/original',
        body: const <String, Object?>{}));
    return (
      status: asStr(asMap(j['original'])['status']),
      url: Uri.tryParse(asStr(asMap(j['download'])['url']) ?? '')?.takeIfHttp,
    );
  }

  Future<GitStatus> gitStatus(String org, String agentId, {String? sessionId}) async =>
      GitStatus.fromJson(await request('GET', '/orgs/$org/agents/$agentId/workspace/gitstatus',
          query: {'sessionId': sessionId}));

  /// Stages [paths], then commits them. Needs edit access to the agent.
  Future<CommitResult> commit(String org, String agentId, List<String> paths, String message,
      {String? sessionId}) async {
    await request('POST', '/orgs/$org/agents/$agentId/workspace/gitstage',
        query: {'sessionId': sessionId}, body: {'paths': paths});
    return CommitResult.fromJson(await request('POST', '/orgs/$org/agents/$agentId/workspace/gitcommit',
        query: {'sessionId': sessionId}, body: {'message': message}));
  }

  /// What a daemon reports: its runtimes with each model's efforts (only the read of one daemon carries those), and
  /// its own MCP servers.
  Future<DaemonReport> daemonReport(String org, String daemonId) async =>
      DaemonReport.fromJson(await request('GET', '/orgs/$org/daemons/$daemonId'));

  /// Every daemon this member sees, with what decides whether an agent can move there.
  Future<List<DaemonFacts>> daemonFacts(String org) async {
    final (rows, features) = await (
      request('GET', '/orgs/$org/daemons'),
      daemonFeatures(org).then<Map<String, Set<String>>?>((f) => f, onError: (_) => null),
    ).wait;
    return DaemonFacts.listFromJson(rows, features);
  }

  /// The organization's groups of daemons; none from a server that has no groups.
  Future<List<DaemonGroup>> daemonGroups(String org) async =>
      await _unless404(() async => DaemonGroup.listFromJson(await request('GET', '/orgs/$org/member-sets'))) ?? const [];

  /// Moves an agent; the answer comes once the new daemon runs it, which can take minutes. No answer
  /// ([NetworkException]) does not mean it stayed: read the agent, and never send the move again for that.
  Future<Agent> moveAgent(String org, String id, MoveTarget to) async =>
      Agent.fromJson(await requestSlow('PUT', '/orgs/$org/agents/$id/daemon', body: to.body));

  /// The organization's MCP servers this member can see.
  Future<List<McpProvider>> mcpProviders(String org) async =>
      McpProvider.listFromJson(await request('GET', '/orgs/$org/mcp-providers'));

  /// The tools an MCP server listed when it was last asked; null from a server that keeps no such list.
  Future<McpToolCatalog?> mcpTools(String org, String providerId) =>
      _unless404(() async => McpToolCatalog.fromJson(await request('GET', '/orgs/$org/mcp-providers/$providerId/tools')));

  /// The agent's restrictions by MCP server id; a server without one has full access. Null from a server without
  /// restrictions. Saving one takes a console sign-in, so the app only reads them.
  Future<Map<String, McpToolPolicy>?> mcpToolPolicies(String org, String agentId) => _unless404(() async => {
        for (final p in asList(asMap(await request('GET', '/orgs/$org/agents/$agentId/mcp-tool-policies'))['policies'])
            .map(McpToolPolicy.fromJson))
          p.providerId: p,
      });

  Future<T?> _unless404<T>(Future<T> Function() read) async {
    try {
      return await read();
    } on ApiException catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }

  /// What a runtime on a daemon offers (from the daemon's runtime profiles).
  Future<RuntimeOffer> runtimeOffer(String org, String daemonId, String? runtime) async {
    final j = asMap(await request('GET', '/orgs/$org/daemons/$daemonId'));
    for (final p in asList(j['runtimeProfiles'])) {
      final m = asMap(p);
      if (runtime == null || asStr(m['runtime']) == runtime || asStr(m['aliasOf']) == runtime) {
        return RuntimeOffer.fromProfile(m);
      }
    }
    return RuntimeOffer.none;
  }

  /// One session (`GET /orgs/{org}/sessions/{id}`) and who can see it
  /// (`visibility`: private / org / external). 404 when it's gone or not
  /// visible to this sign-in.
  /// Who can see a session, and whether this caller may change it (the share dialog).
  Future<SessionAccess> sessionAccess(String org, String sessionId) async =>
      SessionAccess.fromJson(await request('GET', '/orgs/$org/sessions/$sessionId'));

  /// A session's detail beyond its list row: access, and the conversation it is a task of.
  Future<SessionInfo> sessionInfo(String org, String sessionId) async =>
      SessionInfo.fromJson(await request('GET', '/orgs/$org/sessions/$sessionId'));

  /// The session's pull request with GitHub's live state; null when there is none (404). [refresh] skips the
  /// server's short cache.
  Future<SessionPullRequest?> pullRequest(String org, String sessionId, {bool refresh = false}) async {
    try {
      return SessionPullRequest.fromJson(await request('GET', '/orgs/$org/sessions/$sessionId/pull-request',
          query: {'refresh': refresh ? 'true' : null}));
    } on ApiException catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }

  /// The workspace's configured base branch for a session's checkout (`gitlog`'s `base`), or null.
  Future<String?> gitBase(String org, String agentId, String sessionId) async {
    final m = asMap(await request('GET', '/orgs/$org/agents/$agentId/workspace/gitlog',
        query: {'sessionId': sessionId, 'limit': '1'}));
    return asStr(m['base']);
  }

  /// Squash-merges the session's pull request, pinned to [expectedHeadOid] (the head the person was shown).
  Future<bool> mergePullRequest(String org, String sessionId, {required String expectedHeadOid}) async {
    final r = asMap(await request('POST', '/orgs/$org/sessions/$sessionId/pull-request/merge',
        body: {'expectedHeadOid': expectedHeadOid}));
    return r['merged'] == true;
  }

  /// Arms or disarms merge-when-ready on the session's pull request.
  Future<AutoMergeState> setPullRequestAutoMerge(String org, String sessionId, bool enabled) async =>
      AutoMergeState.fromJson(await request('POST', '/orgs/$org/sessions/$sessionId/pull-request/auto-merge',
          body: {'enabled': enabled}));

  /// Interrupts a task's current turn (or ends a follow-up). False when nothing was running.
  Future<bool> stopTask(String org, String agentId, String sessionId) async {
    final m = asMap(await request('POST', '/orgs/$org/agents/$agentId/assistant/subsessions/$sessionId/stop', body: {}));
    return asStr(m['result']) == 'stopped';
  }

  /// Ends a follow-up by its id under the conversation its row is listed in,
  /// which works before its first check (no session yet) and for a reminder.
  /// False when it had already ended.
  Future<bool> stopFollowUp(String org, String agentId, String followUpId, String parentSessionId) async {
    final m = asMap(await request('POST',
        '/orgs/$org/agents/$agentId/assistant/follow-ups/${Uri.encodeComponent(followUpId)}/stop',
        body: {'parentSessionId': parentSessionId}));
    return asStr(m['result']) == 'stopped';
  }

  /// Stops a task row the way the console does: by its session when it has
  /// one, else a follow-up by its own id.
  Future<bool> stopTaskRow(String org, String agentId, AgentTask task) => task.endsByFollowUpId
      ? stopFollowUp(org, agentId, task.followUp!.id!, task.parentSessionId!)
      : stopTask(org, agentId, task.sessionId!);

  /// Makes a session private or visible to everyone in the organization (its
  /// owner only). Tightening is `pending` until the agent's daemon confirms it.
  Future<SessionAccess> setSessionVisibility(String org, String sessionId, String visibility) async =>
      SessionAccess.fromJson(
          await request('PUT', '/orgs/$org/sessions/$sessionId/visibility', body: {'visibility': visibility}));

  /// Renames a session (at most 200 characters after trimming); an empty [title] clears the rename. Answers the title
  /// shown now and whether it is a person's. 403 for who may not send in it, 404 when it is gone or not visible.
  Future<({String? title, bool manual})> setSessionTitle(String org, String sessionId, String title) async {
    final m = asMap(await request('PUT', '/orgs/$org/sessions/${Uri.encodeComponent(sessionId)}/title',
        body: {'title': title}));
    return (title: asStr(m['title']), manual: m['manual'] == true);
  }

  Future<(SessionRow, String?)> session(String org, String sessionId) async {
    final m = asMap(await request('GET', '/orgs/$org/sessions/$sessionId'));
    return (SessionRow.fromJson(m), asStr(m['visibility']));
  }

  /// The commands the agent's runtime advertises (`GET /agents/{id}/commands`);
  /// empty when it reports none.
  Future<List<RuntimeCommand>> runtimeCommands(String org, String agentId) async {
    final m = asMap(await request('GET', '/orgs/$org/agents/$agentId/commands'));
    if (m['reported'] == false) return const [];
    return asList(m['commands']).map(RuntimeCommand.fromJson).whereType<RuntimeCommand>().toList();
  }

  /// The deployment's file transfer (`GET /runtime-config`): null when it
  /// has none, and uploads aren't offered.
  Future<FileTransferConfig?> fileTransfer() async =>
      FileTransferConfig.fromJson(asMap(await request('GET', '/runtime-config'))['fileTransfer']);

  /// The deployment's public configuration (`GET /runtime-config`): file transfer and whether artifacts are offered.
  Future<RuntimeConfig> runtimeConfig() async => RuntimeConfig.fromJson(await request('GET', '/runtime-config'));

  /// A session's artifacts, most recently updated first (`listSessionArtifacts`). 404 when the session is not
  /// visible; 409 `ARTIFACTS_NOT_ENABLED` on a deployment without artifacts.
  Future<ArtifactPage> sessionArtifacts(String org, String sessionId, {String? cursor, int limit = 25}) async =>
      ArtifactPage.fromJson(await request('GET', '/orgs/$org/sessions/${Uri.encodeComponent(sessionId)}/artifacts',
          query: {'limit': '$limit', 'cursor': cursor}));

  /// One artifact with its kept revisions, newest first. 404 alike for a deleted artifact and one outside the
  /// caller's audience.
  Future<Artifact> artifact(String org, String artifactId) async {
    final a = Artifact.fromJson(await request('GET', '/orgs/$org/artifacts/${Uri.encodeComponent(artifactId)}'));
    if (a == null) throw BadResponseException();
    return a;
  }

  /// One ready revision and its manifest.
  Future<ArtifactRevision> artifactRevision(String org, String artifactId, int revision) async {
    final r = ArtifactRevision.fromJson(
        await request('GET', '/orgs/$org/artifacts/${Uri.encodeComponent(artifactId)}/revisions/$revision'));
    if (r == null) throw BadResponseException();
    return r;
  }

  /// Publishes a kept older revision as the new latest. A retry sends the same base and key.
  Future<ArtifactRestore> restoreArtifactRevision(String org, String artifactId, int revision,
      {required int baseRevision, required String idempotencyKey}) async {
    final restored = ArtifactRestore.fromJson(await request(
      'POST', '${_artifact(org, artifactId)}/revisions/$revision/restore',
      body: {'baseRevision': baseRevision, 'idempotencyKey': idempotencyKey},
    ));
    if (restored == null || restored.artifact.id != artifactId) throw BadResponseException();
    return restored;
  }

  /// A short-lived signed GET for one manifest path of a revision. The URL is a credential of its own: it is never
  /// logged or shown.
  Future<ArtifactFileUrl> artifactFileUrl(String org, String artifactId, int revision, String path) async {
    final f = ArtifactFileUrl.fromJson(await request(
        'GET', '/orgs/$org/artifacts/${Uri.encodeComponent(artifactId)}/revisions/$revision/file',
        query: {'path': path}));
    if (f == null) throw BadResponseException();
    return f;
  }

  /// Signed GETs for 1–200 distinct manifest paths of a revision in one request (S2), in request order; read-only
  /// tokens may call it. 404 or 405 from a CP without the route.
  Future<List<ArtifactFileUrl>> signArtifactFiles(String org, String artifactId, int revision, List<String> paths) async =>
      _signedFiles(await request('POST', '/orgs/$org/artifacts/${Uri.encodeComponent(artifactId)}/revisions/$revision/files/sign',
          body: {'paths': paths}), paths.length);

  /// The organization's artifacts the caller can view, most recently updated first (`listArtifacts`), each with its
  /// kind, whether it is shared and what the caller may do. A `type` filter may return a short page, even an empty
  /// one, that still names a [ArtifactPage.nextCursor].
  Future<ArtifactPage> artifacts(String org, {ArtifactFilters filters = const ArtifactFilters(), String? cursor, int limit = 25}) async =>
      ArtifactPage.fromJson(await request('GET', '/orgs/$org/artifacts',
          query: {'limit': '$limit', 'cursor': cursor, ...filters.query}));

  /// Renames an artifact or moves its audience between `private` and `org`; answers the artifact. 403
  /// `ARTIFACT_UPDATE_FORBIDDEN`, 409 `ARTIFACT_AUDIENCE_FIXED` or `ARTIFACT_CHANGED`.
  Future<Artifact> updateArtifact(String org, String artifactId, {String? title, String? audience}) async {
    final a = Artifact.fromJson(await request('PATCH', '/orgs/$org/artifacts/${Uri.encodeComponent(artifactId)}',
        body: {'title': ?title, 'audience': ?audience}));
    if (a == null) throw BadResponseException();
    return a;
  }

  /// Copies one ready revision into a new artifact of the caller's (`createArtifactFork`); repeating
  /// [idempotencyKey] answers the same fork. [agentId] only when the producing agent can't be used.
  Future<ArtifactFork> forkArtifact(String org, String artifactId,
      {required int revision, String? agentId, required String idempotencyKey}) async {
    final f = ArtifactFork.fromJson(await request('POST', '/orgs/$org/artifacts/${Uri.encodeComponent(artifactId)}/forks',
        body: {'revision': revision, 'agentId': ?agentId, 'idempotencyKey': idempotencyKey}));
    if (f == null) throw BadResponseException();
    return f;
  }

  /// Starts uploading a file as a new artifact at the caller's top level (`createArtifactUpload`); repeating
  /// [idempotencyKey] signs the same upload again. [sha256] is hex.
  Future<ArtifactUploadGrant> createArtifactUpload(String org,
      {required String fileName,
      required String mediaType,
      required int bytes,
      required String sha256,
      required String idempotencyKey}) async {
    final g = ArtifactUploadGrant.fromJson(await request('POST', '/orgs/$org/artifacts/uploads', body: {
      'fileName': fileName,
      'mediaType': mediaType,
      'bytes': bytes,
      'sha256': sha256,
      'folderId': null,
      'idempotencyKey': idempotencyKey,
    }));
    if (g == null) throw BadResponseException();
    return g;
  }

  /// Makes an uploaded file an artifact (`completeArtifactUpload`), with whether anyone with the link can open it;
  /// repeating it answers the same.
  Future<(Artifact, bool public)> completeArtifactUpload(String org, String artifactId) async {
    final j = await request('POST', '/orgs/$org/artifacts/uploads/${Uri.encodeComponent(artifactId)}/complete',
        body: const <String, Object>{});
    final a = Artifact.fromJson(j);
    if (a == null) throw BadResponseException();
    return (a, artifactOpenToAnyone(asMap(asMap(j)['sharing'])['generalAccess']));
  }

  /// Whether this server takes uploads: a body that names no file is refused as invalid (400) before anything is
  /// recorded, where a server without the route answers 404. Null when neither is known.
  Future<bool?> takesArtifactUploads(String org) async {
    try {
      await request('POST', '/orgs/$org/artifacts/uploads', body: const <String, Object>{});
    } on ApiException catch (e) {
      if (e.status == 400) return true;
      if (e.status == 404 || e.status == 405) return false;
    } catch (_) {}
    return null;
  }

  /// Deletes an artifact, every revision and every link, for good. 403 `ARTIFACT_DELETE_FORBIDDEN`.
  Future<void> deleteArtifact(String org, String artifactId) =>
      request('DELETE', '/orgs/$org/artifacts/${Uri.encodeComponent(artifactId)}');

  String _artifact(String org, String artifactId) => '/orgs/$org/artifacts/${Uri.encodeComponent(artifactId)}';

  /// A sharing write's answer: `getArtifact`'s body, or null on 204 when the caller can no longer view the artifact.
  Artifact? _sharingAnswer(dynamic body) {
    if (body == null) return null;
    final a = Artifact.fromJson(body);
    if (a == null) throw BadResponseException();
    return a;
  }

  /// Adds an identity or changes an identity or existing agent editors entry to [role] (`setArtifactAccess`). 400
  /// `ARTIFACT_ACCESS_PRINCIPAL_INVALID` with `details.reason`, 403 `ARTIFACT_SHARE_FORBIDDEN`.
  Future<Artifact?> setArtifactAccess(String org, String artifactId, ArtifactPrincipal principal, ArtifactGrantRole role) async =>
      _sharingAnswer(await request('PUT', '${_artifact(org, artifactId)}/access',
          body: {'principal': principal.toJson(), 'role': role.name}));

  /// Removes the entry named [key] (`removeArtifactAccess`); one already gone succeeds.
  Future<Artifact?> removeArtifactAccess(String org, String artifactId, String key) async =>
      _sharingAnswer(await request('DELETE', '${_artifact(org, artifactId)}/access', query: {'key': key}));

  /// Sets general access (`setArtifactGeneralAccess`): Anyone with the link turns the `latest` public link on at its
  /// previous address, leaving it turns that link off. 409 `ARTIFACT_NO_CONVERSATION`.
  Future<Artifact?> setArtifactGeneralAccess(String org, String artifactId, GeneralAccess access) async =>
      _sharingAnswer(await request('PUT', '${_artifact(org, artifactId)}/general-access', body: access.toJson()));


  /// Makes [userId], a member already on the list, the owner (`transferArtifactOwnership`). 403
  /// `ARTIFACT_TRANSFER_FORBIDDEN`, 409 `ARTIFACT_TRANSFER_TARGET_INVALID` or `ARTIFACT_CHANGED`.
  Future<Artifact?> transferArtifactOwnership(String org, String artifactId, String userId) async =>
      _sharingAnswer(await request('POST', '${_artifact(org, artifactId)}/transfer', body: {'userId': userId}));

  /// A folder's sharing and the folders above it the caller can view (`getArtifactFolder`), which the share panel
  /// reads for what a folder gives an artifact. 404 when the caller can't view it; 404 or 409 from a CP without folders.
  Future<ArtifactFolder> artifactFolder(String org, String folderId) async {
    final f = ArtifactFolder.fromJson(await request('GET', '/orgs/$org/artifact-folders/${Uri.encodeComponent(folderId)}'));
    if (f == null) throw BadResponseException();
    return f;
  }

  String _shares(String org, String artifactId) => '/orgs/$org/artifacts/${Uri.encodeComponent(artifactId)}/shares';

  /// The latest link and any older links the server still lists. 404 when the caller can neither view nor
  /// manage the artifact.
  Future<List<ArtifactShare>> artifactShares(String org, String artifactId) async =>
      asList(asMap(await request('GET', _shares(org, artifactId)))['shares'])
          .map(ArtifactShare.fromJson)
          .whereType<ArtifactShare>()
          .toList();

  /// Turns on, or gets, the latest link. A live link keeps its audience.
  /// 403 `ARTIFACT_SHARE_FORBIDDEN`, 409 `ARTIFACT_REVISION_NOT_READY`.
  ///
  /// The server gives the same link every time, so a request lost on the way (a dropped connection, a gateway's
  /// 502/503/504) is sent once more. A link that answer finds on with the audience asked for counts as turned on
  /// here: the lost request may well have been the one that did it.
  Future<CreatedArtifactShare> createArtifactShare(String org, String artifactId,
      {required String audience}) async {
    var resent = false;
    final m = asMap(await retryingTransient(
        () => request('POST', _shares(org, artifactId), body: {'audience': audience}),
        onRetry: () => resent = true));
    final s = ArtifactShare.fromJson(m);
    if (s == null) throw BadResponseException();
    return CreatedArtifactShare(s, turnedOn: m['turnedOn'] == true || (resent && s.audience == audience));
  }

  /// Switches a live link between `public` and `org`; its address stays. Sent once more after a transient failure,
  /// as [createArtifactShare].
  Future<ArtifactShare> updateArtifactShare(String org, String artifactId, String shareId, String audience) async {
    final s = ArtifactShare.fromJson(await retryingTransient(() => request(
        'PATCH', '${_shares(org, artifactId)}/${Uri.encodeComponent(shareId)}',
        body: {'audience': audience})));
    if (s == null) throw BadResponseException();
    return s;
  }

  /// Gives a link a new address; the old one answers 410. 409 `ARTIFACT_SHARE_LEGACY` for a legacy link.
  Future<ArtifactShare> resetArtifactShare(String org, String artifactId, String shareId) async {
    final s = ArtifactShare.fromJson(
        await request('POST', '${_shares(org, artifactId)}/${Uri.encodeComponent(shareId)}/reset'));
    if (s == null) throw BadResponseException();
    return s;
  }

  /// Turns a link off; sharing it again brings back the same address (not for a legacy link).
  Future<void> revokeArtifactShare(String org, String artifactId, String shareId) =>
      request('DELETE', '${_shares(org, artifactId)}/${Uri.encodeComponent(shareId)}');

  /// What a share link shows. The token travels in the body. A `public` link needs no credentials (an [anonymous]
  /// client); an `org` link a member of its organization: 401 without sign-in, 404 `ARTIFACT_SHARE_MEMBERS_ONLY`.
  Future<SharedArtifact> readSharedArtifact(String token) async {
    final a = SharedArtifact.fromJson(await request('POST', '/artifact-shares/read', body: {'token': token}));
    if (a == null) throw BadResponseException();
    return a;
  }

  /// A signed GET for one manifest path of the revision a share link shows; with [revision], 409
  /// `ARTIFACT_SHARE_REVISION_CHANGED` once a `latest` link has moved on.
  Future<ArtifactFileUrl> sharedArtifactFileUrl(String token, String path, {int? revision}) async {
    final f = ArtifactFileUrl.fromJson(await request('POST', '/artifact-shares/file',
        body: {'token': token, 'path': path, 'revision': ?revision}));
    if (f == null) throw BadResponseException();
    return f;
  }

  /// [sharedArtifactFileUrl] for 1–200 distinct paths in one request (S2), with the same admission.
  Future<List<ArtifactFileUrl>> signSharedArtifactFiles(String token, List<String> paths, {int? revision}) async =>
      _signedFiles(await request('POST', '/artifact-shares/files',
          body: {'token': token, 'paths': paths, 'revision': ?revision}), paths.length);

  static List<ArtifactFileUrl> _signedFiles(dynamic answer, int count) {
    final files = asList(asMap(answer)['files']).map(ArtifactFileUrl.fromJson).toList();
    if (files.length != count || files.contains(null)) throw BadResponseException();
    return files.cast<ArtifactFileUrl>();
  }

  /// What a continuation of this session may attach (`continuationAttachments`).
  Future<AttachPolicy> continuationAttachments(String org, String sessionId) async =>
      AttachPolicy.fromWire(asMap(await request('GET', '/orgs/$org/sessions/$sessionId'))['continuationAttachments']);

  /// Reserves one single-PUT upload of a file for a chat turn with [agentId].
  Future<UploadGrant> reserveUpload(String org, String agentId,
          {required String name, required String mimeType, required int size, required String sha256}) async =>
      UploadGrant.fromJson(await request('POST', '/orgs/$org/agents/$agentId/uploads',
          body: {'name': name, 'mimeType': mimeType, 'size': size, 'sha256': sha256}));

  /// PUTs [bytes] to a presigned upload URL with exactly the signed headers.
  /// The URL carries its own signature: no credentials are sent.
  Future<void> putUpload(UploadGrant g, Uint8List bytes) =>
      _putSigned(g.url, g.headers, bytes.length, (req) async => req.add(bytes));

  /// [putUpload] for a file of [length] bytes, read as it is sent so it never sits in memory; [onProgress] gets the
  /// bytes handed on so far. A [cancel] that completes stops it with [UploadCancelled]; a minute without progress
  /// counts as a lost connection.
  Future<void> putFile(String url, Map<String, String> headers, File file, int length,
      {Future<void>? cancel, void Function(int sent)? onProgress}) async {
    final stop = Completer<Never>();
    void halt(Object e) {
      if (!stop.isCompleted) stop.completeError(e);
    }

    Timer? stall;
    void alive() {
      stall?.cancel();
      stall = Timer(const Duration(seconds: 60), () => halt(NetworkException()));
    }

    stop.future.ignore();
    unawaited(cancel?.then((_) => halt(const UploadCancelled())));
    try {
      await _putSigned(url, headers, length, (req) async {
        var sent = 0;
        alive();
        await req.addStream(file.openRead().map((chunk) {
          alive();
          // What is asked for the next piece has left the ones before it.
          onProgress?.call(sent);
          sent += chunk.length;
          return chunk;
        }));
        await req.flush();
        stall?.cancel();
        onProgress?.call(sent);
      }, stop: stop.future);
    } finally {
      stall?.cancel();
    }
  }

  /// [stop] fails to end the request early with its error.
  Future<void> _putSigned(
      String url, Map<String, String> headers, int length, Future<void> Function(HttpClientRequest req) write,
      {Future<Never>? stop}) async {
    Future<T> unlessStopped<T>(Future<T> f) => stop == null ? f : Future.any([f, stop]);
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await unlessStopped(c.putUrl(Uri.parse(url)));
      headers.forEach((k, v) {
        if (k.toLowerCase() != 'content-length') req.headers.set(k, v, preserveHeaderCase: true);
      });
      req.contentLength = length;
      await unlessStopped(write(req));
      final res = await unlessStopped(req.close().timeout(const Duration(minutes: 5)));
      await res.drain<void>();
      if (res.statusCode < 200 || res.statusCode >= 300) throw ApiException(res.statusCode, 'UPLOAD_FAILED');
    } on SocketException {
      throw NetworkException();
    } on TimeoutException {
      throw NetworkException();
    } on TlsException {
      throw NetworkException();
    } on HttpException {
      throw NetworkException();
    } finally {
      c.close(force: true);
    }
  }

  void close() => _http.close(force: true);
}

extension on Uri {
  /// This address when it is one to fetch over HTTP(S), else null.
  Uri? get takeIfHttp => (scheme == 'https' || scheme == 'http') && host.isNotEmpty ? this : null;
}
