# API_NOTES — M0 feasibility results

The REST/SSE/webchat results below were first measured with a personal API key (hosts anonymized; no credential is stored in the repo). The app now signs in only with OAuth (see "Sign-in: OAuth 2.1 + PKCE" at the end); re-running every row with an OAuth token is pending the test hosts (see "Still to verify live").

## Base URLs (differs from the task document)
- The "API Base URL" saved with the key was the web console address. It is not the API.
- The real API base is the console's API host plus `/v1` (example: `https://api.example.test/v1`, so `/v1/me`, `/v1/orgs`). Not `/api/v1`: that path 404s. OpenAPI 3.1 is at `{API_BASE}/openapi.json` (307 paths).
- The console page embeds the API host, relay host and auth host. A user who pastes the console URL cannot be told from an API URL, so the app should accept a base URL, check `GET {base}/me`, and show "That address doesn't look right." on non-JSON replies.
- Requests with no `User-Agent` header can get 403 from the edge. Send a normal one.

## Results
| Item | Result |
|---|---|
| `GET /me` | 200: `userId, email, name, picture, pictureCustom, pictureUploadEnabled`. No org in the reply. |
| `GET /orgs` | 200: the key's organizations: `id, name, slug, role, memberCount, daemonCount, iconUrl...`. The test user belongs to several orgs, so the key is not limited to one org here. The app must pick the org (see gaps). |
| `GET /orgs/{org}/agents` | 200: array with `id, name, displayName, status (active/inactive), ahpWebchat, placementReady, daemonId, runtime, model, chatActions...` |
| `GET /orgs/{org}/sessions` | 200: `{conversations[{key, platform, channel, thread, sessions[], memberSessionIds[]}], total, nextCursor, orgHasSessions, accessSyncDegraded, accessIssues[]}`. Session rows have `sessionId, sessionKey{platform,channel,thread}, agentId, agentName, title, status, lastActivityAt, threadUrl, activityState, visibility, triggeredBy...`. Platforms seen: hook, slack, webchat, dream. `threadUrl` gives the "open in original platform" link. |
| `view=flat&activityState=awaiting_permission&limit=200` | 200: `{sessions[], total, nextCursor, ...}`. Empty at test time (nothing pending). |
| `GET /sessions/{id}/messages?limit=` | 200: `{sessionId, messages[{seq, sender, ts, eventTimeUs, kind, ...}], nextCursor, liveCursor, liveMore}`. Unknown id gives 404. |
| `GET /agents/{id}/permission-requests` | 200 `{requests:[]}` (one agent returned 500 once — treat 5xx as "hide and retry later"). |
| `GET /sessions/{id}/permission-requests` | 200 `{requests:[]}`. Per OpenAPI: webchat conversations and the tasks they started; 409 `DAEMON_FEATURE_MISSING` when the agent's machine can't narrow by conversation. |
| Decision | `POST /agents/{id}/permission-requests/{requestId}/decision` and `POST /sessions/{sessionId}/permission-requests/{requestId}/decision` (method is POST, not PUT). NOT yet exercised: no pending request existed. Needs a live approval to verify the body and option ids. |
| SSE `GET /orgs/{org}/stream` | Connects, answers `: connected`. No events seen during the short window (no activity). |
| Webchat token | `POST /agents/{id}/webchat/token {"protocol":"legacy"}` → 200 `{protocol, token, relayUrl, conversationId, expiresAt}`. Token lives about 5 minutes. |
| Webchat WebSocket | `wss://{relay}/webchat?token=...&conversation_id=...` → 101. First server frame `ready{conversationId, agentId, features, participants}`. Send `{"text":"...","turnId":"<UUID>"}`. `turnId` must be a UUID; anything else gives `error: unrecognized frame`. Received: `ack` → `output` items (`index` increasing; `event.kind` notice / session_info / message / ...; `status` snapshots) → `post` (the full agent message) → `done{lastIndex, stopReason}`. A full round trip works. |

## Gaps and open points
1. **Org selection.** Superseded by OAuth: the org is chosen on the consent page. See "Which organization a sign-in is bound to" below.
2. **Approval decision body and option ids** are unverified until a real pending request appears. Need the test team to trigger one (an agent in a non-auto permission mode running a tool).
3. **"Only mine" filter**: use `triggeredBy` filter on `/sessions` if it accepts the user id; verify next.
4. **SSE events** (`session`, `session-activity`, `session-state`): each wraps its payload in a key of its own, `{daemonId, event | activity | state: {sessionId, agentId, …}}` (`http/routes/stream.ts`).
5. **No push channel** on the server, as the task expects. Background reminders are best-effort polling.

## Verified while building the app
- Message pages come back ascending by `seq`; `nextCursor` points to older messages. Sort by `seq`.
- `nextCursor: null` is the start of the conversation. `liveCursor` (a decimal revision; null on daemons that
  predate it) is passed back as `after=` to read forward: rows added since, and rows that changed in place (same
  `seq`, e.g. a tool call that finished), up to `limit` (max 200) per page with `liveMore` saying another page is
  ready. `after` and `cursor` are mutually exclusive. From the protocol sources; not exercised live from the app.
- Tool messages carry `toolCallId`, `toolStatus`, `toolKind`, `body` (JSON string; `bodyTruncated` flag). Full body: `GET /orgs/{org}/sessions/{id}/tool-body?toolCallId=&offset=` -> `{data,totalBytes,nextOffset}`.
- In-stream approvals: server event `permission{requestId,tool,detail}`; the reply op is `permission_choice{requestId,allow}` (relay-daemon protocol). Not exercised live.
- Steering: a turn's `output.status.steerable: true` means a message sent meanwhile can go into it. Send `{"text","turnId","steer":true}` (text only). Verdict: `ack{accepted:true, steered:true}` and that turn id's own `done{stopReason:"steered_into_turn"}` (the running turn goes on); `ack{accepted:true}` without `steered` when the turn had ended and the message runs as its own turn; `ack{accepted:false, reason:"busy"}` when it must wait (the client keeps it queued). An unanswered steer is re-sent under the same `turnId` after a reconnect. From the protocol sources; not exercised live.
- Resuming after a reconnect: on the new socket's `ready`, send `{"type":"resume","turnId","generation","afterIndex"}` for the running turn (`generation`: integer from 1, higher on every resume of that turn; `afterIndex`: the last output index applied in order, -1 for none; `agentId` optional, default the conversation's agent). The daemon replays the outputs after that index, and the `done` if the turn ended (it keeps a finished turn's stream 5 minutes; 256 events or 1 MB), then the relay answers `resumed{ack:{accepted, turnId?, agentId, reason?}}`. Refusals: `stream_not_found`, `stream_gap` (replay no longer reaches the cursor), `stream_stale` (a newer `generation` holds the stream), `stream_cursor_invalid`, `no_agent`; with one agent and no daemon link the relay sends `error` (`agent daemon offline`) instead. A turn sent again under its `turnId` while the daemon holds its stream is answered `ack{accepted:false, reason:"busy"}`; a `resume` then tells a lost ack (accepted) from a real refusal (`stream_not_found`). `{"type":"resync","agentIds"}` means the daemon relinked to the relay: resume again. From the protocol sources (`relay-browser-connection.ts`, `daemon/src/webchat/transport.ts`, the console's `LegacyPlaygroundProvider.tsx`); not exercised live.
- Finding a running turn: `{"type":"attach","agentId","thread"?}` is answered `attached{ack:{accepted, turnId?, generation?, agentId, reason?}}` and changes nothing. `generation` is the highest resume the daemon has taken for that stream from any device, so the next resume names one above it; a lower one is refused `stream_stale`. Refusals: `stream_not_found` (idle, or the turn is over), `stream_gap` with the `turnId` (it runs, but its first outputs are no longer kept), `unsupported` (older daemon), `no_agent`; a relay that predates it answers `error`. Mid-turn the transcript already holds the turn's reasoning and tool rows; reply text is saved when the turn ends, each segment under the `postId` the stream named as `segmentId`.
- Answering a question (`{"type":"elicitation_choice","requestId","value","agentId"}`): the daemon takes it only on the conversation the question was asked in and only while it waits. Any other answer (another conversation, a second one, an unknown `requestId`) is ignored, and the browser gets no frame about it. `elicitation_resolved` goes only to the connection that holds the turn's stream. What always tells is the transcript's `elicit` row: `body` is the card, with `outcome` (and `answerLabel`) once it settles, rewritten in place under the same `seq`, so a `liveCursor` read returns it again. A coordinator's task asks in the coordinator's conversation (`sessionKey.channel` of the task's session); a turn started through `POST /sessions/{taskSession}/webchat/token` asks in that token's `conversationId`, which is the same for one person and task every time. While a question waits the session detail reads `status: "prompting"`, `activityState: "idle"`. From the sources at 463da58c1 (`permissions/coordinator.ts`, `webchat-conversation.repo.ts`); not exercised live.
- New chat with an agent: webchat round trip verified in the app (notices, `message` chunks, `post`, `done`).
- Simulator Keychain needs an entitlement: build with `airbuild-xcode archive`, not an unsigned `flutter build`.

## Sign-in: OAuth 2.1 + PKCE (built; replaces API key and the earlier OIDC attempt)

Read from the server source (`packages/control-plane/src/http/oauth/*`, `registry/oauthService.ts`, `http/plugins/auth.ts`, `http/org-scope.ts`; read-only) and implemented in `lib/core/auth/`. Live run pending (see the end).

### Discovery
- `GET {api origin}/.well-known/oauth-protected-resource` (RFC 9728) → `{resource, authorization_servers[1], scopes_supported: [mcp:read, mcp:write], bearer_methods_supported: [header]}`. The same document is also served path-inserted at `/.well-known/oauth-protected-resource/v1/mcp`; the app tries the origin root first, then that one.
- When the deployment has a dedicated MCP origin, `authorization_servers[0]` and `resource` are **that origin**, not the API host (the AS and API are on different hosts). The app never assumes they match.
- `GET {issuer}/.well-known/oauth-authorization-server` (RFC 8414) → `issuer, authorization_endpoint (/oauth/authorize), token_endpoint (/oauth/token), registration_endpoint (/oauth/register), response_types_supported [code], grant_types_supported [authorization_code, refresh_token], code_challenge_methods_supported [S256], token_endpoint_auth_methods_supported [none], scopes_supported [mcp:read, mcp:write, ahp]`.
- Older servers declare **no `revocation_endpoint`** (see "Sign-out / revocation").
- `resource` from the PRM is sent as RFC 8707 `resource` on authorize and on the code exchange.

### Registration (RFC 7591)
- `POST /oauth/register` JSON `{client_name, redirect_uris, grant_types}` → **201** `{client_id, client_name, redirect_uris, grant_types, response_types:[code], token_endpoint_auth_method: none, client_id_issued_at}`.
- **Only `https` redirect URIs (or http loopback) can be registered.** A custom scheme is rejected (`invalid_request`). So the app registers only `https://<callback host>/mobile/oauth/callback`; the `agentconnect-test://oauth/callback` fallback is never sent to the server, it is only the target of the callback page's "Return to AgentConnect" button, and the app checks its `state` like the https callback.
- Registrations expire after 90 days. `client_id` is cached in the Keychain per (issuer, redirect URI) with `client_id_issued_at`.

### invalid_client: where it can show up
- `/oauth/authorize` answers an unknown or expired client with a **bare 400 JSON page in the browser** (it can't redirect to an unvalidated redirect URI). The app can't see that page, so it (1) renews the registration 3 days before the 90 days are up and (2) sends the same authorize URL once with redirects off **before** opening the sheet: 302 = fine; 400 `invalid_client` / `invalid_request` (e.g. redirect not registered) → register again silently and retry once. The authorize step stores nothing server-side, so this check has no side effects.
- `/oauth/token` (code exchange) → `invalid_client` → register again and run the sign-in again once (the code is tied to the old client).
- The refresh grant does not check the client at all; a refresh failure means the grant is gone and the user signs in again.

### Authorization and tokens
- Authorize query: `response_type=code, client_id, redirect_uri, scope=mcp:read mcp:write, state, code_challenge, code_challenge_method=S256, resource`. The server 302s to the console's `/oauth/consent` (org picker + Authorize/Deny). Deny → `?error=access_denied&state=` (shown as "cancelled", no error).
- Callback: `?code=&state=`. A callback whose `state` doesn't match the waiting attempt is discarded (also for errors).
- Code: 60 s lifetime, single use.
- Token response (code and refresh): `{access_token, token_type: Bearer, expires_in: 3600, refresh_token, scope}`, plus `org_id` and `org_name` from servers with agentconnect #4615 phase 1 (every grant type). No id_token. The access token is opaque (an org-bound key behind the scenes), not a JWT.
- `scope` is what the user approved: the consent page can drop `mcp:write`, leaving `mcp:read`. A read-only token gets **403 "this token is limited to read-only access"** on every non-GET under `/orgs/{org}` (decisions, webchat token). The app stores the granted scope, shows "View only…" in Settings and on a failed decision.
- Refresh: `grant_type=refresh_token` (+ `client_id`). Rotates every time; the previous refresh token stays valid for **one** more use (lost-response retry). Two refreshes racing with the same token → the loser gets `invalid_grant "refresh token superseded"` and the grant must be re-authorized, so the app keeps one in-flight refresh per account and writes the rotated token to the Keychain before using it. 30-day inactivity window, slid on each refresh.
- Errors: `invalid_grant` (unknown / revoked / expired / superseded) → "You were signed out" screen with "Sign in again". 5xx → treated as a network problem (old token used while valid).
- Scope `ahp` must not be mixed with MCP scopes (`invalid_scope`); an AHP-only token is refused on REST (403). The app never asks for it.

### Which organization a sign-in is bound to
- The grant is bound to the org picked on the consent page. Servers with the devices work (agentconnect design `mobile-devices-qr-login.md` §3.5) name it in the token response: `org_id`, `org_name`. The app takes the org from there and makes no further call (with `org_id` but no name it reads the name from `GET /orgs`). Not yet run live: the server side is being built.
- Older servers name none, and `GET /me` doesn't either. `GET /orgs` returns **every** org the user belongs to, and other orgs' subtrees answer **404 "organization not found"** for this token, so the app falls back to `GET /orgs`, then `GET /orgs/{id}/agents` for each until one answers 200 (one call per membership).

### Devices (agentconnect #4615 phase 1; from the design, not yet run live)
- **Installation id**: a UUID v4 per server (per API base), made at the first sign-in to it and kept in the Keychain / Keystore (`device.installation.v1.<base64url(apiBase)>`). A new client registration (expired or unknown client) makes a new one: the server binds a device to its client, so it is a new device. Push keeps its own per-account `installationId`.
- **Browser sign-in asks for a device sign-in**: `agentconnect_device=1` on `/oauth/authorize`; the `authorization_code` token request adds `installation_id`, `device_name` (Android: the phone's name from Settings, else the model; iOS and the Mac: the model name, e.g. "iPhone 15 Pro"), `device_platform` (`ios` / `android` / `macos`), `device_model`, `os_version`, `app_id`, `app_version`. Names and models are cut to 64 UTF-16 units, versions to 32. The server makes a device grant only when the consent page approved a device sign-in; today's `/oauth/token` ignores unknown parameters, so the app works against older servers.
- **Check-in**: `PUT {apiBase}/me/devices/current` `{appVersion, osVersion}` for each signed-in account at start and on resume at most every 4 hours, never waited on. 404 (older server; also a grant that is not a device's), 401, 403, 405 and network errors are ignored; a 401 does not show "You were signed out" unless the refresh it triggers is rejected.

### QR sign-in (agentconnect #4615 phase 2; from the design and the CP source, not yet run live)
- **Code**: `https://<console>/mobile/link#v=1&s=<API base without https://, URI-encoded>&c=<22-char base64url>`, or `agentconnect://link#…` with the same fragment (the console's fallback page). Only `v=1` is read; another version says "Update the app to use this code". `s` must be an https address whose host has a dot, with no user info or query (`normalizeApiBase`); the code URL itself must be https.
- **Trust**: the build's own server, its second built-in one and servers accounts here use go straight on; any other server first shows "Sign in to the server at <host>?" before any request.
- **Discovery and registration** as for browser sign-in (the AS may be on another origin than the API). AS metadata without `agentconnect_device_link_endpoint` → "This server does not support QR sign-in yet". The client id is shared with browser sign-ins to that server (same `ClientStore` key: issuer + the server's https redirect URI); a server first reached by QR registers with `https://<console host from the code>/mobile/oauth/callback`, which QR sign-in never uses.
- **Claim**: `POST {agentconnect_device_link_endpoint}` form `code, client_id, code_challenge, code_challenge_method=S256` plus the device fields of the browser sign-in (`installation_id` is required here) → 200 `{interval, expires_in, console_origin}`. `console_origin` must equal the code's origin, else "This code does not match its server" (an `agentconnect://link` names no console: the server's value is taken). Refusals: `expired_token`, `invalid_grant` (told apart only by its description: "the code was already used" → "This code was already used…"; "unknown code" or anything else → the neutral "This code isn't valid"), `invalid_client` (401: register again once, a new installation id, claim again), 429 `slow_down` (rate limit).
- **Poll**: `POST {token_endpoint}` `grant_type=urn:agentconnect:params:oauth:grant-type:device-link, code, client_id, code_verifier` every `interval` s; `authorization_pending` → keep polling, `slow_down` → interval + 2 s, `access_denied` → "Sign-in was cancelled on your computer", `expired_token` / `invalid_grant` as above (`invalid_grant` "no longer a member…" is told apart by its description). A few network failures in a row end it; polling gives up after 5 minutes (no code outlives 4). Success is a normal token response with `org_id`, `org_name`, `scope`.
- **Before the account opens** the app reads `GET /me` and shows the organization and the person ("Signed in to Acme as Pat"); Cancel revokes the new grant (RFC 7009) and forgets it. Open stores the account exactly as a browser sign-in does, plus `consoleOrigin` (console links use it), and adds a server first reached by QR to the sign-in page's server list.

### Organization switching (agentconnect #4615 phase 3; from the design and the CP source, not yet run live from the app)
- **List**: `GET {apiBase}/orgs` with any account's token on that server lists every membership, also with an organization-bound token.
- **Support**: the AS metadata's `grant_types_supported` lists `urn:ietf:params:oauth:grant-type:token-exchange`. Without it (older server, or the list missing) the app offers the browser sign-in and sends nothing.
- **Exchange**: `POST {token_endpoint}` form `grant_type=urn:ietf:params:oauth:grant-type:token-exchange, subject_token=<current refresh token>, subject_token_type=urn:ietf:params:oauth:token-type:refresh_token, client_id, audience=<orgId>` (no `scope`: the new grant keeps the source's, so view only stays view only) → 200 `{access_token, issued_token_type, token_type, expires_in, refresh_token, scope, org_id, org_name}`. The source refresh token is not rotated or consumed; the app waits for a refresh in flight before reading it (a previous generation is refused).
- **Refusals**: `invalid_target` "organization requires single sign-on" → "<Org> requires single sign-on. Please sign in with the browser" + Sign in with browser; other `invalid_target` (not a member) → "Couldn't open <Org>"; `invalid_grant` (not a device grant, e.g. signed in by an older build; old generation; dead) → the next account on that server is tried, then "Sign in to <Org> with the browser"; `unsupported_grant_type` / `invalid_client` → the browser offer; `invalid_request` (20 switches per source grant per hour) → "Too many organization switches"; 5xx → network.
- **After**: the account is stored as a sign-in (Keychain tokens, push registration when the system allows notifications, `PUT /me/devices/current` with the new token), with the source's `consoleOrigin`, and opened.

### Sign-out / revocation
- **One of several organizations on a server**: RFC 7009 `POST {revocation_endpoint}` form `token=<refresh token>`, `token_type_hint=refresh_token`, `client_id`. The endpoint comes from the AS metadata at sign-in; an account signed in before the server declared one looks it up again at sign-out. No endpoint (older server): local sign-out only; the grant stays until removed in the console or 30 days unused.
- **The last organization on a server**: `DELETE {apiBase}/me/devices/current` with that account's access token first (revokes every grant of the device server-side). When it fails (an older server's 404, a grant that is not a device's, no network) the app revokes the grant as above. Then the local tokens and that server's installation id are deleted; signing in again is a new device.
- Every remote step has a 5 s limit and never blocks the local sign-out.
- A 401 or `invalid_grant` for one account ends only that account: an account that is not open is marked ended quietly and shows "You were signed out" when opened; the open one is unaffected.

### Measured on the test environment (2026-11-04, curl, no user token)
Hosts below as roles: API host, MCP host (dedicated MCP origin, also the AS), console host (callback page).
- **The API host serves no OAuth metadata**: `GET {api}/.well-known/oauth-protected-resource` → 404, and the path-inserted `/v1/mcp` form → 404. Differs from the task document (step 1 "GET {API origin}/.well-known/oauth-protected-resource").
- Entry that works: `POST {api}/v1/mcp` without a token → **401** `WWW-Authenticate: Bearer resource_metadata="https://{mcp}/.well-known/oauth-protected-resource", scope="mcp:read mcp:write"` (RFC 9728 §5.1). The app tries the origin root, then path-inserted, then this challenge.
- `GET {mcp}/.well-known/oauth-protected-resource` → `{"resource":"https://{mcp}","authorization_servers":["https://{mcp}"],"scopes_supported":["mcp:read","mcp:write"],"bearer_methods_supported":["header"]}`.
- `GET {mcp}/.well-known/oauth-authorization-server` → `{"issuer":"https://{mcp}","authorization_endpoint":"https://{mcp}/oauth/authorize","token_endpoint":"https://{mcp}/oauth/token","registration_endpoint":"https://{mcp}/oauth/register","response_types_supported":["code"],"grant_types_supported":["authorization_code","refresh_token"],"code_challenge_methods_supported":["S256"],"token_endpoint_auth_methods_supported":["none"],"scopes_supported":["mcp:read","mcp:write","ahp"]}`. No `revocation_endpoint`.
- `POST /oauth/register` with `https://{console}/mobile/oauth/callback` → 201 with `client_id`. With `agentconnect-test://oauth/callback` → 400 `invalid_request` "redirect_uris must be https or http loopback, without a fragment".
- Authorize preflight: registered client → 302 to `https://{console}/oauth/consent?...` (all params, including `resource`, forwarded). Unknown client → 400 `{"error":"invalid_client","error_description":"unknown or expired client"}`.
- `https://{console}/mobile/oauth/callback` exists: it forwards `code, state, error, error_description` to `agentconnect-test://oauth/callback?...` via a "Return to AgentConnect" button, and clears the query from history.
- `https://{console}/.well-known/apple-app-site-association` → **404**: the https callback can't be intercepted yet (needs the app ID, see README); the fallback button is the path for now.
- Server ask (optional): serve the PRM at the API origin too, so the documented step 1 works without the MCP challenge.

### Still to verify live (needs a person to sign in on the consent page)
3. Authorization through the system sheet + consent page; the fallback button (`agentconnect-test://oauth/callback`) until the AASA file lists the app ID; the https callback after.
4. Code exchange, refresh, refresh after revoking in the console Profile page.
5. With the OAuth token: `/me`, `/orgs`, the bound-org probe, `/orgs/{org}/agents`, `/sessions`, awaiting sessions, both permission-request endpoints, SSE stream, webchat token + one WebSocket round trip.

### Product decision (2026-11-04)
- The server address is built in (xcconfig per package); the "Use your own server" entry from the task document was removed at the owner's request. Self-hosted servers need their own build configuration.
- **Amended 2026-11-20:** packages for testers (`AC_DEBUG_MENU = YES`) have a developer menu (shake, or Settings > Developer) that chooses the server of the next sign-in: the package's own, a second one named in the xcconfig, or a custom one. App Store packages set `NO` and keep the built-in server only. See README, "Developer menu".
- **https callback needs AASA (measured in the simulator):** with `ASWebAuthenticationSession(callback: .https(host:path:))` and no `apple-app-site-association` on the callback host, iOS opens the sheet and closes it ~60 ms later as "cancelled by user" (no error the app can tell apart). Build flag `AC_HTTPS_CALLBACK` (xcconfig): `NO` (now) completes the sheet on the `agentconnect-test://` URL the callback page's button opens; switch to `YES` once the AASA lists `46AQM38CPM.md.agentconnect.app` (the iOS app ID since 2026-12-04; it was `com.yulong.agentconnect` before). The registered redirect URI stays https either way.
- **Consent page loses its place after a console sign-in (web console, measured 2026-11-04):** when the sheet opens `/oauth/consent` without a console session, the page stores its URL in `sessionStorage['ac.returnTo']` and starts the console sign-in; after signing in, the user lands on the console **home page** instead of the consent page, so the app's sign-in never completes. The deployed code matches `packages/web/src/app/oauth/consent/page.tsx` and `auth/callback/page.tsx` (it does read `returnTo`), so the stored value is lost on the round trip to the sign-in host inside `ASWebAuthenticationSession`. Workaround for users: tap Sign in again — the console session is kept (non-ephemeral sheet), so the consent page shows directly. Web console ask: carry the return path through the sign-in itself (e.g. in the sign-in `state`, or always also in the `ac.returnTo` cookie that `flow-state.ts` already supports), not only in sessionStorage.

## Verified with an OAuth sign-in (test environment, 2026-11-04)
- Sign-in completed in the simulator (fallback scheme callback). With the OAuth access token the app read:
  `GET /me`, `GET /orgs` + bound-org probe, `GET /orgs/{org}/agents` (54), `GET /orgs/{org}/daemons` (cloud pool
  members + self-hosted), `GET /orgs/{org}/sessions` (grouped; `accessSyncDegraded: true` at the time, shown as the
  "Some conversations can't be shown" note), `GET /sessions/{id}/messages` (list previews). So REST accepts the
  OAuth token as a Bearer token. Not yet exercised with it: SSE events, webchat token + socket, a live approval.

## Gaps found while building the Lite design
1. **Approval cards**: the design shows a tool tag ("Bash", "Write") and a one-line human title ("Run a command on
   prod"). `permission-requests` items only have `command` (one masked line), `kind` (`join` or absent) and
   options. The app shows `command` in the code box and "Join" + "<name> asks to join this conversation" for joins.
   Server ask: `toolName` and a short `summary` per request.
2. **Decided approvals**: the queues return resolved items (`status` allowed/denied/expired, `resolvedAt`,
   `resolvedByName`) but they are read per agent / per conversation, and the app only reads queues of sessions
   that are awaiting now (`activityState=awaiting_permission`). So "Decided" shows what you answered in the app
   plus what those queues still hold. Server ask: an org-wide recent decisions list.
3. **Session list previews**: `/sessions` rows carry no last-message text (content stays on the org's
   machines). The app fetches `messages?limit=8` for visible rows, keeps the text in memory only, and shows
   nothing on 503. Costs one request per row. Server ask: an optional short `lastReply` preview (masked).
4. **Daemon OS**: the design shows "Ubuntu 24.04 · v1.9.4 · 3 running". `/daemons` has `host`, `agentVersion`,
   `activeSessions`, `load {cpu, mem, agents}` but no OS. The app shows host (when it differs from the name),
   version and running count. `load.cpu` arrives as 0–1 on some daemons; the app accepts 0–1 and 0–100.
5. **Cloud pool**: `/daemons` lists each pool member (`cloud: true`) separately; the app shows them as one
   "Cloud pool" row (N nodes, online if any member is, sessions summed, CPU averaged), like the console.
6. **Daemon status values** (from the server source): `ready`, `draining`, `connecting`, `pending`, `unreachable`,
   `offline` → online / paused (draining, connecting, pending) / offline.

## Chat redesign: tasks, run settings, workspace (2026-11-04)
All with existing endpoints / frames:
- **Tasks of a conversation**: `GET /orgs/{org}/agents/{agentId}/assistant/subsessions?parentSessionId=<session>`
  → `{subsessions[{sessionId, title, state open|done|failed, startedAt, summary, summaryUpdatedAt, threaded,
  replies, openedForMessageId, visible, canStop, kind}], nextCursor}`; 409 `DAEMON_FEATURE_MISSING` on old daemons
  (no task cards then). `openedForMessageId` matches a transcript message's `postId`, so the card goes under it.
  A task thread is the task's own session: its messages via `/sessions/{taskSessionId}/messages`, replies via
  that session's continuation token.
- **Published Web coordinator results** (agentconnect#4825, #4843, #4848) carry the same `taskReply` in an
  agent post and in a saved text row's JSON `body`. The required fields are `taskId` (internal task key),
  `messageId` (result identity within the session) and `inReplyTo` (request). Only the optional `sessionId`
  identifies a task session. Live posts need a known task in the current coordinator. Saved results can
  stand alone with their optional `title`. A `sessionMessage` report stays internal. A published `threadPost`
  belongs on the main timeline, with thread counts supplied by the daemon. Post `at` is epoch milliseconds,
  while history uses `eventTimeUs` in microseconds or the row's `ts`.
- **Agent posts reach every socket of the conversation**, whichever thread they name (`post.thread`; none is the
  root). The daemon saves the row before it sends the post, so a later read of that thread covers it even when the
  row is no longer on the newest page (agentconnect#4938).
- **Follow-ups and reminders in that list** (agentconnect#4588, #4590, #4622): a row with `kind: 'follow-up'`
  carries `followUp {id?, status waiting|checking|paused|done|stopped, nextCheck, once?: do|remind,
  gettingToKnow?, recentChecks[{at, …}], …}` and `parent {sessionId, …}`. One-off reminders (`once: 'remind'`)
  appear in the task list. The console and app count a follow-up as running while its status is `checking`.
  Waiting rows read "Reminder · Posts {time}", "Comes back {time}" or "Next check {time}" when a time is available.
  Stop is offered when the row is `open`, `canStop` is true, and the row has a stop target.
  With a child session, the app calls `subsessions/{sessionId}/stop`. Otherwise, it posts
  `{parentSessionId: parent.sessionId}` to `/orgs/{org}/agents/{agentId}/assistant/follow-ups/{followUp.id}/stop`.
  The server returns `{result: stopped|not_running}` and requires permission to continue the parent conversation.
  A follow-up outside that conversation returns 404. Rows without `kind` read as before.
- **Coordinator actions** (agentconnect#4843, #4848, #4850, #4851): in a Web coordinator session, a user root's
  `handedTo` names an existing thread. Its task summary supplies the handoff card. For creation, a trusted
  `sendMessage` tool row names its source via `delegateTask` and `messageId: "msg-<postId>"`; an accepted relay
  `ack.postId` matches the optimistically shown user message. The card shows a start during `in_progress` or
  `running`. A `completed` tool requires `rawOutput.ok: true` and a non-empty `taskId` (directly or in MCP
  result content). That key does not address a session. Existing readable thread or task metadata supplies the
  link. The legacy socket supplies call status, so the app reads bounded `/sessions/{id}/tool-body` slices for
  eligible calls. When the detail is unavailable, a confirmed task summary can still supply the card.
- **A step's saved body** (`body` of a tool row, `/tool-body` when truncated) is the ACP tool call: `rawInput`,
  `rawOutput` and `content[]` (`content` / `diff` / `terminal` blocks). Claude Code reports a command's output only in
  `content`, usually inside a code fence.
- **Run settings**: the web chat socket takes `{type:'set_model', model}`, `{type:'set_effort', effort}`,
  `{type:'set_permission_mode', permissionMode}` (also `set_fast`), as the console does; the daemon confirms with
  `output.status {model, effort, permissionMode, models[], efforts[], permissionModes[]}`. Earlier builds parsed
  `status` as a string and dropped it. Before any snapshot the app shows the session row's values; models fall back
  to `GET /daemons/{id}` `runtimeProfiles[].models` for the agent's runtime, named by its `modelCatalog.models[].name`
  (a session reports a concrete id such as `claude-sonnet-5-6` for the offered `sonnet`; `runtimeModelFor` matches them as
  the console's `catalogModelFor` does). Efforts, the default effort and fast mode then come from that catalog model
  (`efforts[]`, `defaultEffort`, `fastMode`), permission presets from `modelCatalog.permissionModes[]`; what neither
  says is not offered, except effort (next entry). A list the session reports counts even when empty; its efforts count
  for the model it reported them for. `Agent.chatActions` (`talk` / `approve` /
  `settings`) gates the settings commands as in the console; absent, the server decides. The relay stamps the caller's
  role; non-editors may be refused.
- **Effort levels** (`runtime_efforts.dart`, one rule for an agent and a chat, the console's): a model's reported
  `efforts` are what it offers, `[]` meaning none. A model without the field (Claude Code reports them for `default`
  only), or an older server without `modelCatalog`, gets the runtime's fixed list: `low` … `xhigh` for Codex, those and
  `max`, `ultracode` for the others, none for opencode. No model means `modelCatalog.defaultModel`. Shown: the stored
  level, else `default` where offered, else the model's `defaultEffort`, else none. Another model keeps the level if it
  offers it, else takes its `defaultEffort`, else the nearest offered (lower first), else none; another runtime starts
  over. An agent in a group or in Cloud has no `daemonId`: an online daemon of its set is read. As in the console, a
  chat offers levels only when there is one to show, and none for an agent whose models are picked by decision unless
  the session reports them; `set_effort` with `''` goes back to the model's own.
- **Starting over** (`/new`): `{type:'new_session'}` on the web chat socket, answered
  `{type:'new_session', ack:{accepted, reason}}` with `rotated` (a coordinator went on in a new session), `cleared` or
  `empty`, else `busy` or a refusal in words; no answer within 15 s counts as failed. Needs `webchat-new-session-v1`
  from the agent's daemon, and from the relay where `ready.features` lists any.
- **Workspace**: `GET /agents/{id}/workspace/files?sessionId=&path=`, `.../workspace/file?path=` (content/encoding/
  truncated), `.../workspace/gitstatus` (branch, tracking, files[path,index,workingDir,additions,deletions]),
  `POST .../workspace/gitstage {paths}` + `POST .../workspace/gitcommit {message}` (edit access; `ok:false` + reason
  is data; 409 when the agent is busy; 503 offline). The app passes `sessionId` first and falls back to the agent's
  checkout on 400/404. Base branch is taken from `tracking` (no separate base field).
- **File previews**: text pages with `.../workspace/file?offset=` (`nextOffset` while `truncated`; `type: dir` for a
  folder). Images and PDFs read `GET .../workspace/file/download?path=&sessionId=` — the original bytes (≤ 8 MiB,
  413 `WORKSPACE_FILE_TOO_LARGE` above, 409 on daemons without downloads). Folder listings page with `cursor`.
- **Files an agent shares** (agentconnect #3841, #4247, #4284; read from the server source): the marker's digest is the
  first 16 hex characters of the SHA-256, or all of it. `GET /orgs/{org}/sessions/{id}/shared-files/{digest}?name=` →
  `{name, bytes, url, expiresAt}`, the copy kept at the share, 404 when none was kept (or on an older server); then
  `.../workspace/file/download?sessionId=&root=&path=&sha256=` (`root` for `files:uploads/…` and `files:outputs/…`), 409
  `WORKSPACE_FILE_CHANGED` when the bytes differ. The app checks length and digest again, so a server without `sha256`
  can't pass a changed file off. Images carry `sharedImage` (a row) or `image` (a post, and the live `image` event):
  `original.kind` `inline` (the preview is it), `cache` (`POST .../sessions/{id}/shared-images/{attachmentId}/original` →
  `{original, download?: {url, expiresAt}}`) or `workspace` (the marker's file). The `image_update` frame is not read:
  the original's state is asked for on tap.
- **Computer** (watch only; agentconnect `docs/designs/mobile-computer-viewer.md`): the agent's `computerUse`
  (`computers[]` ids, `managed`) on `GET /agents`; `GET /computers/{id}` and `GET /computers` (an agent's pool computers:
  `ownerAgentId` + `allocation` `per-agent`, or `ephemeral` with `poolSessionId` = this session); `GET /members` for
  names. `POST /computers/{id}/viewer?mode=view[&desktop=]` mints a `view` token for a device sign-in (a device that
  leaves out `mode=view` gets 403; 403 not an allowed member, 409 revoked or offline, 429 quota, 402/503 Cloud or no
  relay). The token goes only to the relays it names, never the CP's OAuth token: `GET <relay>/cr/computers/{id}[/d/
  {desktop}]/view/api/{status,frame,browser,browser/frame}` with it as the bearer. Renew at half `expiresInMs` (at
  least 5 s); a renewal refused 403/404/409 (or 401) ends watching, anything else retries after 10 s; a 503
  `computer_not_attached` tries the next relay. The viewer base and renewal rules are checked against agentconnect's
  shared vectors in `test/vectors/computer-viewer` (`scripts/viewer-vectors.sh <commit>` refreshes them).
  Video: `POST …/view/api/rtc/offer {transport}` → `{id, sdp, candidates}`; answer with `rtc/answer {id, sdp}` (direct
  and TURN: after gathering, every candidate in the SDP; STUN: at once, then `rtc/candidate {id, candidate}` up and
  `rtc/candidates {id, after}` polled for the desktop's late ones). TURN uses the grant's `iceServers` with
  `iceTransportPolicy: relay`. Only `rtc/offer` may move to another relay after a request that never left. On the
  desktop's DataChannel: `ping` every 2 s (it closes a session silent for 10 s) and `{seq, type:'auth', token}` after
  each renewal. The ladder, its timeouts and the Browser frame reassembly are checked against `ladder.json` and
  `browser-frame-chunks.json`. `GET /runtime-config` `computerViewer.appVideo` false (or absent) keeps screenshots.
  The Browser view's own peer: `rtc/offer {transport, browser: {maxWidth, maxHeight}}` (64–2048); the desktop
  screencasts the front tab and sends each JPEG over the DataChannel as ≤16 KiB packets with a 12-byte header
  (`ACBF`, frame id u32, chunk index u16, chunk count u16, big-endian); there is no video track. The desktop answers
  each `ping` with `pong`.

## Schedules (2026-11-19; read from the server source, not yet run live)
From `packages/control-plane/src/http/routes/crons.ts` and the console's `lib/api.ts` / `lib/cron.ts`:
- `GET /orgs/{org}/crons` → array of `{id, orgId, agentId|null, name|null, schedule, timezone, targetPlatform,
  targetChannel|null, targetIntegrationId|null, trigger, enabled, until|null, lastRunAt|null, createdBy|null,
  createdAt, lastModifiedBy|null, lastModifiedAt, visibility (org / restricted), sharedWith[], canEdit,
  canManageSharing, failing|null}`.
  `trigger` is the prompt. `agentId` is null once the agent was deleted. No next-run field: the console works it
  out in the browser, the app on the phone.
- **`until`** (2026-12-09, agentconnect#4625; older servers send no key): an ISO time, or null for no end. The last
  run is the last one at or before it (a run exactly at `until` still happens). Past it the schedule is not
  deleted: it stays, stops firing, and the console calls it "Ended" (`cronEnded`: `until < now`) whatever
  `enabled` says, cuts "next run" off at it (`cronNext(expr, tz, until)`) and leaves it out of the enabled count.
  The app does the same, and does not offer to turn an ended schedule on: the server checks the end only when
  `schedule`, `timezone` or `until` changes, so turning it on succeeds and it still never fires. A `PUT` body
  without `until` keeps the stored end (`null` would clear it), so the app never sends it.
- `GET /orgs/{org}/crons/{id}/runs` → array, newest first: `{id, startedAt, status (running / success / failed /
  skipped), durationMs|null, sessionId|null, reason|null}`. `skipped` = due but deliberately not run; finished
  (the console labels it "Skipped", with "not run" in place of the session).
- Turning one on or off: there is no partial update. `PUT /orgs/{org}/crons/{id}` replaces the definition, so the
  app sends back `agentId, name?, schedule, timezone, targetPlatform, targetChannel?, targetIntegrationId?,
  trigger, enabled` exactly as read, with `enabled` changed (as the console's `cronUpdateInput`). 403 "viewers are
  read-only" / "cannot edit this cron", 409 while the agent is being moved, 400 "unknown agentId".
- Run now: `POST /orgs/{org}/crons/{id}/run` with `{}` → 202 and no body (the daemon accepted it; the run shows in
  `/runs` later). 403 "cannot run this cron", 409 agent move, 503 "daemon is offline" / "agent is not placed on a
  daemon", 400 with the daemon's reason.
- None of these routes is `interactiveOnly`, so an OAuth token should be accepted; writes need `mcp:write`.
- Channel names for "Post to" come from `GET /orgs/{org}/integrations` (`[{id, agentId, channels[{channelId,
  name}]}]`); the channel id is shown when that fails.
- Created / modified by are user ids. The app says "You" for its own; it has no member list to name anyone else.

## Renaming a session (agentconnect #4886; read from the server source, not yet run live)
- `PUT /orgs/{org}/sessions/{id}/title` `{ title }` → 200 `{ id, title|null, manual }`. The title is trimmed, at most
  200 characters (JavaScript string length; 400 over it). An empty one clears the rename, and `title` is then the
  automatic one. 403 "not allowed to rename this session", 404 when the session is gone or not visible.
- `canRename` on `GET /sessions/{id}`: the caller may send in the session. Absent on older servers, which have no
  route; the app then offers nothing. It is the member's right, not the token's: a sign-in without `mcp:write` still
  reads `true`, and its `PUT` gets the org guard's 403 "this token is limited to read-only access".
- The route is not `interactiveOnly`, so the app's OAuth token is accepted with `mcp:write`.
- Every read shows the rename in `title`; none says whether a title is a rename. No live event is sent for one.
- A conversation of several sessions is named by its representative: the webchat primary's session, else the member
  that started first. Only `GET /sessions?conversationKey=` says which (`representativeSessionId`). The grouped list
  sends `conversations[].title` for a webchat with a primary, and elsewhere only while that session is renamed.
- The key is a webchat's conversation id, else base64url of platform, tenant, channel and thread joined by NUL
  (`conversation-key.ts`). The session detail has all four; list rows leave out `tenantScope`.
- The chat thread on its platform, the agent and its task titles keep the automatic title.

## Session kinds, My chats and read state (agentconnect #4449, #4451, #4780 and #4781)
- `GET /orgs/{org}/sessions` and `/sessions/facets` take the same repeated keys, for example
  `kind=conversation&kind=task`. The server applies them to rows, totals and facets. Sessions starts with
  `kind=conversation`. Selecting all three types omits `kind`, as do the activity feed, flat and key lookups.
- Both Home scopes use `kind=conversation`. **My chats** adds `platform=webchat&mine=true` for web chats started
  by the member or shared with them by name. Organization visibility alone does not qualify. The current
  Control Plane gives `mine` precedence over the accompanying `triggeredBy=<userId>` from the account.
- Older servers ignore the new keys. They honor `triggeredBy` (own chats only) and `tasks=exclude` and
  `dreams=exclude` for each unselected type. They cannot exclude ordinary conversations, so selections without
  Conversations may include those rows in the list, total and facets. The client keeps server pagination intact.
- Badges and notifications still use the member's own web chats (`triggeredBy` without `mine`). That request
  still returns meetings, so the app drops conversations with a `meeting: true` session itself, as `mine=true`
  (agentconnect #5356) and `unreadMyChats` (agentconnect #5363) do. Older servers don't send `meeting`: nothing is dropped.
- **`unread`** on session rows (flat and grouped `GET /sessions`): `true` on a webchat session whose `lastActivityAt`
  is after the caller's watermark; absent otherwise. A coordinator also counts its tasks' activity
  (`taskParentSessionId`), though its own `lastActivityAt` does not move. A session the member never opened has
  no watermark and reads as read, and channel sessions (Slack, …) never count. Watermarks are per user, not per
  organization or device.
- **`PUT /orgs/{org}/sessions/read-state`** `{ sessionIds: string[] }` (1–50 ids, strict body) → **204**. Moves the
  caller's watermark to the Control Plane's clock for every listed session they may view; unknown and unviewable
  ids are skipped silently; it never moves back. Stores ids and a timestamp only. Not `interactiveOnly`, so an
  OAuth token should be accepted; as a non-GET it needs `mcp:write` (a read-only sign-in gets 403, which the app
  ignores: read state then stays as the web leaves it).
- Clock skew: `lastActivityAt` is the daemon's stamp, the watermark the Control Plane's, so activity within that
  skew of the mark can be misjudged; the app marks again when a list still says unread for what is on screen.

## Push notifications (Android client built 2026-12-03; checked against agentconnect #4610, not yet run live)
The decided design is agentconnect `docs/designs/mobile-push.md`; it replaces the sketch that stood here. The server
side is agentconnect #4610 (`packages/control-plane/src/push/fcm-transport.ts`, `http/routes/push-devices.ts`).
What the app relies on:
- **Register**: `PUT /orgs/{org}/me/push-devices/{installationId}` with `{ provider: 'fcm', platform: 'android',
  appId: <package>, token, appVersion, events: { replies, approvals, allApprovals, requests } }` (no `apnsEnvironment` on
  Android). `events` is the device's Settings → Notifications choice, the same for every account; a change re-PUTs
  each account answering `on`. The answer's `delivery: 'on'` means the server pushes; anything else, a 4xx other than 401, or a 404 /
  405 (a server without the route) means local notifications. `delivery: 'direct'` is also read as on (the
  task brief used the push mode's name; the design says `on`). A network error or 5xx keeps the last answer.
- **Remove**: `DELETE` the same path → 204; 404 counts as gone. Sent when the system no longer allows the app's
  notifications (the app has no switch of its own since 2026-12-04; the permission is read on launch and on coming
  to the front) and on sign-out. Not retried after sign-out (the grant revocation covers it on the server).
- **Badge**: `GET /orgs/{org}/me/attention` → `{ unreadMyChats, pendingApprovals, pendingConfirmations, badge }`,
  summed over the organizations while the app runs. Asked only of servers whose registration answered `on`: a
  server without push answers all zeros. A server answering 404 is not asked again until the next launch.
- **FCM data fields**, as #4610 sends them: an alert has `v`, `kind`, `orgId`, `target` (JSON string), `badge`; a
  clear has `v`, `orgId`, `clear` (JSON array string), `badge`. The app also accepts these alternatives: `orgId`;
  `target` as a JSON object string `{"kind":"conversation","id":"<sessionId>"}`, or `targetKind` + `targetId`, or
  `sessionId` alone; `kind`, `v`. A clear is a data-only message whose `clear` is a JSON array string of tags
  (`["conv:<id>"]`) or a comma-separated list; `badge` in it is not used (Android has no badge call). The alert's
  `android.notification` uses `title_loc_key` / `title_loc_args`, `body_loc_key` / `body_loc_args` (the subtitle;
  left out when the organization hides titles), `tag: conv:<sessionId>`, `channel_id: approvals | replies`,
  `notification_count`. `kind` is `reply`, `approval` or `confirm` (an MCP write confirmation: `PUSH_CONFIRM`,
  channel `approvals`, a conversation target) or `request` (a capability request: `PUSH_REQUEST` with the agent's name
  and no subtitle, `tag: req:<requestId>`, channel `requests`, target `{"kind":"capabilityRequest","id":"<requestId>"}`,
  which opens `CapabilityRequestScreen`); nothing in the app switches on it. If the server settles on other field names, `OpenTarget.fromPush` and `Push.kt` are the
  two places to change.
- Tags: `conv:<sessionId>`, and `req:<requestId>` for a capability request (removed only by a clear naming it, or
  when the app finds the request settled; nothing removes a tag just because it is not a conversation). Session ids are UUIDs, so the design's short `conv~…` form (for APNs's 64-byte collapse
  id) does not come up; the app computes it (`conversationTags`) only to drop a push for the conversation in front.

### iOS (APNs client built 2026-12-04; the Control Plane has no APNs transport yet, so not run live)
- **Register**: the same PUT with `{ provider: 'apns', platform: 'ios', appId: 'md.agentconnect.app',
  apnsEnvironment: 'sandbox' | 'production', token: <device token, lowercase hex>, appVersion }`. The environment
  comes from the app's embedded provisioning profile (`aps-environment` `development` → `sandbox`); an App Store
  or TestFlight build (no development profile) and anything unreadable say `production`; the simulator `sandbox`.
  A server without APNs answers `delivery: off` (or refuses `apns`): local notifications go on.
- **Alert** as design §5.1: `aps.alert.title-loc-key` / `title-loc-args`, `subtitle-loc-key` / `subtitle-loc-args`
  (`PUSH_*` in `ios/Runner/en.lproj/Localizable.strings`), `thread-id` and `apns-collapse-id` `conv:<sessionId>`,
  `aps.badge`, `interruption-level: time-sensitive` for approvals, and `ac` = `{ v, kind, orgId, target: { kind,
  id } }` as a JSON object (not a string as on FCM). A tap hands `{ push: ac }` to `OpenTarget.from`.
- **Clear**: `aps.content-available: 1` and `ac.clear` (an array of tags; a JSON array string or a comma list is
  read too), `ac.orgId`, `ac.badge` (a number or numeric string). Removed by request identifier (the collapse id)
  and by thread id.
- If the server settles on other field names, `OpenTarget.fromPush` and `ios/Runner/Push.swift` are the places
  to change.

## Background checks where push can't be used (Android, built 2026-12-04; not yet run on a device)
Owner decision 2026-12-04: FCM stays primary; an account it can't serve is checked periodically. Client side only:
no new server route.
- **Which accounts**: Android, notifications allowed by the system (there is no app switch since 2026-12-04), and the push client inert on this phone (no Google
  Play services, a build without Firebase: no token, so no registration) or the account's
  `PUT …/me/push-devices/…` not answering `delivery: on` (`off`, an older server, no answer yet). Accounts that
  answered `on` are not checked. Decided in the app (launch, resume, a registration answer, the switch, sign-in
  and sign-out) and again at the start of every check, from what is stored.
- **Requests per check and account** (all GETs): the member's own chats
  (`/orgs/{org}/sessions?platform=webchat&triggeredBy=<userId>&kind=conversation&tasks=exclude&dreams=exclude&limit=50`, the rows' `unread`), the
  pending approval requests as the Approvals screen reads them (`/sessions?view=flat&activityState=awaiting_permission`
  then each agent's or web chat's `permission-requests`), and `/orgs/{org}/me/attention` for the count. A server
  without push answers `/me/attention` with zeros, so the lists decide what is news and the badge is the larger
  of the two counts.
- **What is kept**: per account, the session ids of the My chats that were unread and the ids of the pending
  requests at the last reading, in preferences (`poll.ledger.v1.<accountId>`). No titles, names or text. The
  app's live lists update the same record, so neither announces what the other already did.
- **Tokens**: the stored grant, refreshed with the rotation rules above and written back before use. One isolate
  at a time: while the app's engine runs the check runs in it; otherwise the headless one does, and an app
  started meanwhile asks for `pollIdle` before reading its tokens: the headless check is told to stop
  (`pollStop`, it ends after the account in hand) and its engine is destroyed after 20 s at the latest, and only
  then does the app get its answer. A refresh cut off there leaves the previous refresh token, which the server
  accepts once more (lost-response retry).
- **401** after the refresh (revoked, expired, superseded): the account is marked stopped and nothing is shown;
  the app clears the mark on its next start and handles the ended sign-in itself. A 5xx or no network: nothing
  changes, the next check tries again.
- Whether an organization hides conversation titles from push is not exposed to the app, so a check's
  notification names the conversation exactly as the app's own local ones do.


## Artifact host page (Android client built 2026-12-04; from agentconnect #4634 and the CP source, not yet run live)
- `GET /runtime-config` → `artifacts.mobileHost: {path, version}` while artifacts are enabled (`/artifact-host`,
  version 1; it moved off `/mobile/` because hosted gateways route `/mobile/*` elsewhere, so the app never assumes
  a path). With older consoles or versions other than 1, pages and Office files that depend on the host use the
  preview fallback. Mobile DOCX uses the signed file directly and works independently of `artifacts.mobileHost`.
- The page is public, does no sign-in and calls no CP route; everything it shows comes from the app over the bridge
  (web `lib/artifact-content/mobile-host-protocol.ts`, `mobile-host-bridge.ts`). Its `sign` requests are answered from
  the revision's batch signature (below; the signed URL only), for the open revision's manifest paths only. The bucket's CORS admits the console origin, which is the page's.
- Android transport: the page posts JSON strings to `window.acArtifactHost`; replies go back through the listener's
  `JavaScriptReplyProxy` as JSON strings, matched by `id`. Events (`path`, `viewer`, `fallback`, `rendered`, `failed`)
  get no reply. The page waits 30 s for an answer.
- iOS transport: the same calls through a `WKScriptMessageHandlerWithReply`. The app also reads `artifacts.contentDomain`
  from runtime-config: on iOS the web view is limited to the build's `WKAppBoundDomains` (agentconnect #4633 phase 0:
  WKWebView runs service workers only there), so a console host not listed, or a content domain not listed nor under a
  listed domain, opens that artifact in the browser instead.

## Artifact share links (2026-12-04; from agentconnect `artifacts.ts`, `artifact-shares.ts` and `dto/index.ts`, not yet run live)
- Org routes (`mcp:write` for every write; a view-only grant gets 403 "read-only"): `GET /orgs/{org}/artifacts/{id}/shares`
  → `{shares: [...]}` (live and off links, then live legacy ones; `token`/`linkPath`/`link` only for a caller who can
  view the artifact, never for a legacy link). `POST …/shares` `{audience: public|org}` → the link plus
  `turnedOn` (201 when this request turned it on, 200 when it was live already with the audience it keeps).
  D45 (agentconnect#4783) makes this latest only. Sending `revision` returns 410 `ARTIFACT_REVISION_LINKS_REMOVED`.
  Old revision tokens return 410 `ARTIFACT_SHARE_REVOKED`. The optional file read revision still pins the manifest.
  `PATCH …/shares/{shareId}` `{audience}` (owner or organization owner), `POST …/shares/{shareId}/reset` (409
  `ARTIFACT_SHARE_LEGACY` for a legacy link), `DELETE …/shares/{shareId}` (204). Refusals: 403
  `ARTIFACT_SHARE_FORBIDDEN`, 404 when the caller can't view (or manage) the artifact, 409
  `ARTIFACT_REVISION_NOT_READY`.
- `getArtifact` and `listSessionArtifacts` carry no `permissions` until agentconnect S1 is deployed; the app then
  derives them as the console does (`viewerIsOwner`, or `role == owner` from `GET /orgs`).
- Reading a link: `POST /artifact-shares/read` `{token}` and `POST /artifact-shares/file` `{token, path, revision?}`,
  outside `/orgs/…`, `permission: read` (a view-only grant may open links). A `public` link never reads credentials
  (the app sends none); an `org` link answers 401 without a bearer, 404 `ARTIFACT_SHARE_MEMBERS_ONLY` for a bearer of
  another organization (an OAuth token is bound to one). 404 `ARTIFACT_SHARE_NOT_FOUND`, 410 `ARTIFACT_SHARE_REVOKED`
  (off, or an address a reset replaced), 409 `ARTIFACTS_NOT_ENABLED`, and for `/file` with `revision` 409
  `ARTIFACT_SHARE_REVISION_CHANGED` once a latest link moved on. Every answer carries `X-Robots-Tag: noindex` and
  `Cache-Control: no-store`. The read gives `title`, `kind`, `audience`, `organization.name` (for the banner),
  `sharedAt` and one revision with its manifest; no session, owner or conversation.
- Universal links / App Links: the app takes `/*/artifacts/*` and `/share/*` on both console hosts, beside
  `/*/sessions/*` and `/mobile/link`. The hosted consoles' `/.well-known/apple-app-site-association` (app ID
  `46AQM38CPM.md.agentconnect.app`) and `/.well-known/assetlinks.json` (package `md.agentconnect.app`, the signing
  certificate's SHA-256) must list those paths; they are served by the hosted deployment, outside this repository.

## Closed public links and the Viewer role (2026-12-30; from agentconnect #5298 and #5289, not yet run live)
- Anyone with the link (`PUT …/general-access`, or `POST …/shares` with `public`) answers 403 `ARTIFACT_PUBLIC_BLOCKED`
  when the operator blocked this artifact, and 403 `ARTIFACT_PUBLIC_DISABLED` when the deployment offers no public links.
  An open link then answers 410. Where links are off for the deployment, the stored tier stays `link`.
- Every artifact write answers an organization Viewer 403 `viewers are read-only`, without a code. That message also
  contains the "read-only" that tells a view-only sign-in apart, so ask `ApiException.organizationViewer` before
  `readOnlyGrant`. `edit.action` is `none` where a Viewer could only fork; for an artifact they may edit it stays `edit`,
  and only the role (`GET /orgs`, `role: viewer`) tells that an older revision has no Fork.

## Artifact uploads (2026-12-30; from agentconnect #5178, #5290 and #5294, not yet run live)
- `POST /orgs/{org}/artifacts/uploads` `{fileName, mediaType, bytes, sha256 (hex), folderId: null, idempotencyKey
  (8–128 chars)}` → 201 `{state: pending, artifactId, generalAccess: {tier, …}, upload: {url, headers, expiresAt}}`, or
  200 `{state: ready, artifactId, generalAccess}` once the key has finished. Then one PUT with exactly those headers,
  then `POST …/artifacts/uploads/{artifactId}/complete` `{}` → `getArtifact`'s body; repeating it answers the same.
- OAuth: both are ordinary writes of the organization's routes, so the app's sign-in needs `mcp:write`, as Fork does. An
  organization Viewer gets 403 `viewers are read-only`.
- Refusals: 400 `ARTIFACT_TOO_LARGE`; 409 `ARTIFACT_ORG_LIMIT`, `ARTIFACT_IDEMPOTENCY_CONFLICT` (take a new key),
  `ARTIFACT_UPLOAD_INCOMPLETE`; 429 `ARTIFACT_UPLOADS_PENDING` (too many unfinished), 429 `ARTIFACT_RATE_LIMITED` with
  `details.retryAfterSec`; 503 `ARTIFACT_UPLOAD_UNAVAILABLE`.
- Nothing advertises the route. The app sends `{}` once per server: 400 means it is there (the body is refused before
  the handler, so nothing is recorded), 404 that it isn't.
- An upload has no agent: `producedBy.agentId` is null and `producedBy.name` is the person, `edit.reason` is `no-agent`.

## Artifact places (2026-12-30; from agentconnect #4757, #4770 and #5296, not yet run live)
- `GET /orgs/{org}/artifacts` takes `place`: `shared` (what others shared with the caller), `mine`, and since #5296 `all`,
  which leaves out what is inside the caller's own folders. Without it the list holds everything the caller can view,
  also inside folders; the app keeps that as **All**. `scope=mine` still works and is what the app sends for Mine.
- A CP that doesn't know `place` ignores it. A row of one that does has the key `folder` (null outside a folder).

## Artifact Edit with agent and Fork (2026-12-04; from agentconnect `artifacts.ts` and `dto/index.ts`, not yet run live)
- `getArtifact`, `listArtifacts` and `listSessionArtifacts` carry `edit: {action: edit|fork|none, reason:
  agent-deleted|agent-unavailable|null, agentId, session: {id, conversationId}|null}` for the latest revision. An
  older revision shown is always Fork (the client decides that from `latestRevision`). `session` is only ever the
  caller's own web conversation with the producing agent; null means a new web chat.
- `POST /orgs/{org}/artifacts/{id}/forks` `{revision, agentId?, idempotencyKey (8–128 chars)}` (`mcp:write`) →
  201 (200 when the key repeats) with `getArtifact`'s body for the fork plus `linkPath` and `agentId`. Refusals: 400
  `ARTIFACT_FORK_AGENT_FIXED` (another agent than an available producer), `ARTIFACT_FORK_AGENT_INVALID`; 404 (not
  viewable, revision not ready or kept), 404 `ARTIFACT_FORK_SOURCE_GONE`; 409 `ARTIFACT_FORK_AGENT_REQUIRED` with
  `details.reason`, `ARTIFACT_ORG_LIMIT`, `ARTIFACT_IDEMPOTENCY_CONFLICT`, `ARTIFACTS_NOT_ENABLED`; 503
  `ARTIFACT_FORK_COPY_FAILED` (retry with the same key). Error bodies' `details` reach `ApiException.details`.
- Since the sharing model (agentconnect#4757, live on test from rc.97): `edit.action` is `edit` for the owner and
  editors and `fork` only for viewers, whatever the producing agent's state; `agentId` is null with `reason` when the
  person must pick (for Edit and Fork alike). Before it, a deleted or unavailable producer made an editor's verdict
  `fork` with that reason.

## Artifact batch signing (2026-12-07; agentconnect S2, #4703, live on test since rc.68)
- `POST /orgs/{org}/artifacts/{id}/revisions/{n}/files/sign` `{paths}` (1–200 distinct manifest paths; a read-only
  `mcp:read` token may call it) and `POST /artifact-shares/files` `{token, paths, revision?}` (`/artifact-shares/file`'s
  admission: 401 / 404 `ARTIFACT_SHARE_MEMBERS_ONLY`, 410, 409 `ARTIFACT_SHARE_REVISION_CHANGED`) → `{files: [{path,
  sha256, bytes, mediaType, url, expiresAt}]}` in request order. A path outside the manifest is 404 for the whole request.
- The app (`RevisionSigner` in `lib/core/artifacts/files.dart`, the console's `batchSignedFileUrl`) signs a revision's
  manifest in chunks of 200 on the first read of each chunk, reuses a URL until a minute before `expiresAt`, signs one
  path singly once it expired or the store answered 403 (one retry), and signs singly for good after a 404 or 405 (a CP
  without the route). The zip download, the native renderers and the web view bridge's `sign` all go through it.

## Session pull request (2026-12-07; from agentconnect `sessions.ts` and `docs/designs/mobile-pr-panel.md`)

- `GET /orgs/{org}/sessions/{id}/pull-request[?refresh=true]` — the console's `SessionPullRequestDto`: identity, GitHub's
  checks, current reviews and unresolved threads, the merge-when-ready overlay, `canArmAutoMerge` (the agent's access) and
  `canMerge` (the caller's, agentconnect #4630). A 404 means no pull request (no run link and no PR on the session's branch,
  no GitHub App, or a session the caller can't see). `refresh=true` skips the CP's 20 s cache; reads are not stored.
- GitHub trouble is data, not an error: `degraded` with `degradedReason` (`rate_limited` / `denied` / `unreachable`), the
  identity kept and the lists empty.
- Fields an older CP omits: `provider` (reads as GitHub), `headOid`, `canMerge` (the app offers no writes without it, decision
  12), `linkedBy` / `linkBranch` / `linkScope` / `linkAmbiguous`, `autoMergeSessionPlaced`.
- `POST …/pull-request/merge {expectedHeadOid}` and `POST …/pull-request/auto-merge {enabled}` need `mcp:write`; the merge
  answers 409 `PULL_REQUEST_HEAD_MOVED` when the head the caller saw is no longer the head (agentconnect #4702).
- Auto-fix and Create pull request are ordinary webchat turns (no PR route); the app sends them only while the chat is idle
  (`ChatController.sendStandalone`), never queued or steered. Create's base comes from
  `GET /orgs/{org}/agents/{id}/workspace/gitlog?sessionId=` `base` (the workspace's configured branch), not from `tracking`.
  Whether the caller may send at all is session detail's `canContinue`.

## Artifact sharing model (2026-12-08; agentconnect#4747 phases 1–2: #4752, #4756, #4757; live on test from rc.97)
- `getArtifact` and list rows carry `role` (`owner|editor|viewer`) and `sharing: {owner: person|null, generalAccess:
  {tier: restricted|conversation|organization|link, role: viewer|editor, listed, inherited?, sourceFolderId?, linkPath?}, editorsCanShare, conversation:
  {provider, scopeId, displayName?}|null, entries: [{key, role, principal}]}`; a principal is `identity` (`user:<id>` or
  `<platform>:<workspace>:<uid>`, with `person`), `organization`, `conversation {provider, scopeId}` or `agentEditors
  {agentId, agentName}`. `permissions` adds `share`, `transferOwnership`, `setEditorsCanShare`, `delete`,
  `moderateLinks`. Only a nonempty `conversation.displayName` authorizes showing a channel name.
- Only identities may be added. Existing agent editors can change role. The server rejects organization and
  conversation principals with `general-access-only`. Confirmed open-channel defaults are decided by the server
  (D55, Organization Viewer). Clients never infer a public link from a channel.
- 2026-12-09 (owner decision): "Editors can change permissions and share" is gone. Only the owner (and organization
  owners) change People with access and general access; an Editor's `permissions.share` is false. The CP keeps sending
  `editorsCanShare` (always false) so older builds don't break; the app reads neither it nor `setEditorsCanShare`, and
  no longer calls `PUT /editors-can-share`.
- 2026-12-09 (owner decision): "Listed on the Artifacts page" is gone too; whoever has access sees the artifact under
  Artifacts, with no "accessible but not listed" state. The CP keeps answering `generalAccess.listed` for released
  builds; the app doesn't read it. `PUT /general-access` still takes `listed`, defaults it to **false** when left out
  (`SetArtifactGeneralAccessBody`) and keeps it on `organization` only, so the app always sends `listed: true`.
- Writes under `/orgs/{org}/artifacts/{id}`: `PUT /access {principal, role}` (400 `ARTIFACT_ACCESS_PRINCIPAL_INVALID`
  with `details.reason`: owner, not-a-member, identity-shape, general-access-only, agent-editors-fixed), `DELETE
  /access?key=`, `PUT /general-access {tier, role, listed}` (link turns the public `latest` link on at its old address,
  leaving it turns it off; 409 `ARTIFACT_NO_CONVERSATION`), `POST /transfer
  {userId}` (409 `ARTIFACT_TRANSFER_TARGET_INVALID` or `ARTIFACT_CHANGED`; 403 `ARTIFACT_TRANSFER_FORBIDDEN`). Each
  answers `getArtifact`'s body, or 204 when the caller can no longer view it; 403 `ARTIFACT_SHARE_FORBIDDEN` to a
  viewer without the right, 404 to one who can't view.

## Artifact folders in the share panel (2026-12-09; agentconnect#4769, #4770, #4772, from the CP and console source, not yet run live)
- `getArtifact` and list rows carry `folder: {id, name}|null`: the nearest folder above the artifact, and only when the
  caller can view it (`visibleFoldersAbove(...)[0]`); absent from a CP before folders. `permissions.move` is new too;
  the app doesn't read it (no folder writes or moves in the app, `artifacts.md` §15).
- `GET /orgs/{org}/artifact-folders/{folderId}` → `{id, name, path: [{id, name}], owner, viewerIsOwner, role, sharing,
  createdAt, updatedAt, permissions}`; `sharing` is shaped as an artifact's, `path` the folders above it the caller can
  view, top first (stopping below the first one they can't). 404 when the caller has no role on it, 409
  `ARTIFACTS_NOT_ENABLED`.
- D53 (agentconnect 623c9bca) returns the effective tier and role. An explicit override can be Restricted.
  Only a server that omits `inherited` uses the old additive tier fallback. The app still reads visible folders for
  named grants, keeping the highest role per principal and counting each folder owner as Editor. A lower inherited
  role must be set on the granting folder.
- For `tier=link` and `inherited=true`, both sharing actions require the server's
  `/share/folders/<token>?artifact=<id>` on the trusted console origin. Standalone public links use the live
  public latest entry from `/shares`. All other tiers use the member page without a revision.
  New offline metadata omits `generalAccess.linkPath` because it carries a folder token.

## Session shared with members (2026-12-09; from agentconnect `sessions.ts` and the console's `SessionShareDialog.tsx` at c76736f, not yet run live)
- `GET /orgs/{org}/sessions/{id}` adds `sharedWith: string[]` (members beside the owner, never the owner; kept while
  the session is `org` and applied again once it is `private`), `ownerUserId: string|null`, and for a `schedule` row
  `scheduleAudience: everyone|selected|owners` (from the schedule's own setting; no schedule left → `owners`).
- `PUT …/sessions/{id}/visibility` `{visibility, sharedWith?}`: the list is intersected with current members and drops
  the owner; left out, the stored list is kept. The answer echoes `sharedWith`. The app never sends it, so it never
  clears a list (adding and removing people stays in the console).
- The share sheet: a private session with a list reads "only you and the members you shared it with" (owner) or "its
  owner and the members it's shared with" (anyone else), and names them under People with access from
  `GET /orgs/{org}/members` (people) and `GET /orgs/{org}/members/service-accounts` (service accounts, available to
  any member as of agentconnect `623c9bca`). Each lookup works independently. Unresolved rows are left out.
  "Make private" says the listed members keep access.
  A `schedule` session is a read-only line; `everyone` reads as Everyone, as the console's `shownSessionVisibility`.

## Google Meeting: notes and transcript (2026-12-30; from agentconnect `artifacts.ts` and `session-meeting.ts` at 463da58; read live on test 2026-12-30)
- `GET /runtime-config` → `meetingService: {enabled}`; absent on older servers, which reads as off.
- `GET /orgs/{org}/notes?kind=meeting&limit=&cursor=` → `{notes: [{artifactId, title, agentId, integrationId: null,
  conversationId, kind: 'meeting', meetingId, latestRevision, writtenAt}], nextCursor}`, most recently written first.
  Empty with meetings off, 409 `ARTIFACTS_NOT_ENABLED` without artifacts. Notes never appear in `GET /artifacts`.
- `GET /orgs/{org}/artifacts/{id}` adds `notes: bool` and `notesSource: {kind: 'meeting', agentId, integrationId: null,
  meetingId} | {kind: 'group'|'direct', …} | null`; a session's artifact rows and the organization's list leave both out.
- `GET /orgs/{org}/meetings/{meetingId}/transcript` → `{meetingId, startedAt, url, expiresAt}` once final, or
  `{…, live: {url, expiresAt}}` while it grows. 404 when the caller can't view the notes, 410 once deleted, 503 when the
  meeting service doesn't answer.
- `url` is a signed link to the meeting service, good for 15 minutes and for anyone who has it: no `Authorization`
  header is sent. It answers 403 once expired and 410 once deleted, else `{meetingId, version, segments: [{startMs,
  endMs, speaker?, text?, gap?, chat?}], participants}`; the times count from `startedAt`. A `gap` names its reason;
  `call_lost` means the notetaker did not come back.
- `live.url` is signed the same way. Asked with `after=<seq>` (0 at first) it answers `{startedAt, over, segments: [{seq,
  …}], next}`: at most 500 lines in the order they were written down, which is not always the order they were said in,
  and `next` for the following read. `over` once the notetaker has left. 403 once expired; 410 when the final transcript
  has taken the lines' place. Both: ask the transcript route again.
- `GET /orgs/{org}/meetings/{meetingId}/recording` → `{meetingId, title?, state, endedAt?, record, audioKept?, preparing?,
  partial, files: [{part, startMs?, endMs?, contentType, bytes, url, expiresAt, sound?: [{startMs, endMs}]}]}`. 404 when the
  caller can view neither the conversation nor the notes, 410 once deleted. The agent may still write the notes again up
  to 30 minutes after `endedAt`. `preparing`: no file is ready yet, ask again (the app does every 15 seconds). `partial`:
  something is lost. `audioKept: false` once it is over: only ever transcribed (`record: 'none'` says so on an older service).
- Each file is Ogg Opus behind a signed link of 15 minutes, as the transcript's. `startMs`/`endMs` place it on the
  transcript's clock; `sound` lists the stretches with audio on, and is left out when that was all of it. The file has
  silence where audio was off, so a moment in it is the meeting's time less `startMs`.
- `screens?: {partial, files: [{part, share, presenter?, startMs, endMs, contentType, bytes, url, expiresAt}]}` are the
  shared screens (agentconnect #5207): ten minutes of one share at most per file, `share` counting within its `part`,
  times on the same clock. WebM with the call's sound of that time; the video is VP9 or AV1, as Google Meet sent it, which
  only the file itself says (`V_AV1` in its first bytes). The 14 files looked at on test were all AV1. The console shows them
  at `/{slug}/meetings/{meetingId}/recording` and has no link to one of them.
- Session rows carry `meeting: true` on a conversation opened for a meeting. `mine=true` leaves those out (#5356), so
  Home's My chats has none.

## Google Meeting: joining and during the call (2026-12-30; from agentconnect origin/main, not yet run live)
- `GET /orgs/{org}/agents/{id}/meeting-integration` → `{integration: {addedAt, …} | null, included}`. `included: false`:
  the plan has no meetings; past ones stay listed. The app only reads it.
- `GET /orgs/{org}/agents/{id}/meetings` → `{meetings: [{meetingId, sessionId, state, attempt?, step?, reason?, tries?,
  code, title?, notesArtifactId?, invitedBy?, canLeave, sessionPending?, record, audioOn?, screenOn?, audioKept?,
  screensKept?, transcriptIssue?, createdAt, admittedAt?, endedAt?}], outOfCredits?, transcribeOnly?, screens?,
  hosted?}`, newest first. The last three say what a join may ask for; an older server leaves them out, and the app
  then doesn't offer it. Without `audioOn` / `screenOn` there is no such switch. 404 on a server without the route:
  the card stays hidden.
- `state`: `joining` (then `attempt` and `step` say how far), `in_call`, `rejoining`, `ended`, `failed` (then `reason`).
  Unknown values are shown in general words.
- `POST /orgs/{org}/agents/{id}/meetings` `{url, record: 'audio'|'screen'|'none', joinMode?: 'anonymous', hosted?:
  'ours'|'other'}` → `{meetingId, sessionId, state, record}`. `record` in the answer is what it really records. Not
  idempotent, so never repeated. Refusals by `code`: `MEETING_LINK_INVALID`, `MEETING_INTEGRATION_MISSING`,
  `MEETING_ALREADY_JOINED`, `MEETING_BUSY`, `MEETING_NO_ACCOUNT`, `AGENT_PAUSED`, `NO_DAEMON`, `DAEMON_FEATURE_MISSING`,
  `FEATURE_NOT_INCLUDED`, `MEETING_TRANSCRIBE_ONLY_UNAVAILABLE`, `MEETING_SCREENS_UNAVAILABLE`, `ORG_SUSPENDED`. A 5xx
  may still have sent the notetaker.
- The same list has `unsent: [{id, code, startsAt, state: 'sending'|'refused'|'missed', reason?}]`: the caller's own
  scheduled joins that the meeting service doesn't have; `reason` is a refusal's `code`, `OUT_OF_CREDITS` or
  `AGENT_NOT_ACCESSIBLE`. `lostAt` on a failed meeting is when the notetaker lost a call it could not come back to.
- `GET /orgs/{org}/agents/{id}/meeting-schedules` (agentconnect #5335, #5338) → `{schedules: [{id, code, record, joinMode,
  hosted?, timezone, date, time, repeat: 'none'|'daily'|'weekdays'|'weekly'|'biweekly', nextAt, scheduledBy?, canEdit?}],
  invited: [{id, startsAt, repeats, title?, invitedBy?}], invitedUnread?}`. `date` and `time` are the next occurrence by
  the clock of `timezone`, `nextAt` its instant. 404 at an older server.
- `POST …/meeting-schedules` takes the body of a join plus `{timezone, date, time, repeat}`; `PUT …/{scheduleId}` the same
  plus `nextAt`, the next occurrence as it was read, and replaces the schedule as a whole; `POST …/{scheduleId}/skip`
  `{nextAt}`; `DELETE …/{scheduleId}`. Refusals: 400 `MEETING_TIME_PAST`, 409 `MEETING_SCHEDULES_FULL` (50 an agent), 409
  `MEETING_OCCURRENCE_PASSED` when `nextAt` isn't the next one any more, and those of a join for the link, the
  integration and the plan.
- `GET /orgs/{org}/sessions/{id}/meeting` → `{meeting: {state, …} | null}`, for a join the list doesn't have yet.
- `POST /orgs/{org}/sessions/{id}/meetings/{meetingId}/leave` makes the notetaker leave; 409 once it is over.
- `POST …/audio` and `POST …/screen` `{on}` → `{on}`, how the switch then stands: unchanged when the call could not be
  told. 409 out of the call.

## Editing an agent (2026-12-30; from agentconnect `agents.ts`, `dto/index.ts` and `AgentDetailView.tsx` at 463da58c, not yet run live)
- `GET /orgs/{org}/agents/{id}` carries `canEdit` (never a Viewer, nor someone the agent is shared with to chat only)
  and `lastModifiedAt`. Settings, sharing, call policy, workspace and moves all advance `lastModifiedAt`.
- `PATCH /orgs/{org}/agents/{id}` takes OAuth sign-ins with `mcp:write`. The body is strict (an unknown field is 400)
  and the app sends only what changed. `displayName: null` shows the slug again; built-in agents refuse
  `displayName` (403).
- `expectedLastModifiedAt` (agentconnect#5217, first in v2.23.0) makes the edit conditional: 409 `AGENT_CHANGED` and
  nothing saved when the agent changed since. An older server answers 400 with the field named in
  `details.issues`; the app then reads the agent, compares `lastModifiedAt` itself and saves without the field.
- Two other 409s have no code: a move in progress, and a change under way in the same moment.
- An organization Viewer's 403 says "viewers are read-only", which also contains the words of a read-only sign-in.
- The console opens its Edit dialog on `/<org>/agents/<id>?edit=placement` and drops the parameter; closing the
  dialog leaves the agent's page. A console without it ignores the parameter and shows the page. `?tab=tools` is the
  Tools tab.
- `runtime`, `model`, `reasoningEffort`, `fastMode` and `permissionMode` are saved without checking that the daemon has
  them, so the app offers only what `GET /orgs/{org}/daemons/{id}` reports (`runtimeProfiles`; the fleet reads leave
  each model's efforts out), plus the fixed effort levels where it says nothing about them ("Effort levels" above). An agent's `execution` strategy can have its own model list
  (`runtimeProfiles[].strategies`).
- A new `runtime` without a `permissionMode` makes the server pick one: the runtime's automatic mode, else the one
  that never asks. The app sends the mode it shows.
- These changes restart the agent's idle runtime at once and a busy one after its turns (five minutes at most);
  conversations pick them up on their next turn. With the daemon offline they are kept and sent when it is back.
- `mcpServers` is a list of names and is saved whole. It also carries names this member can't see, which must be sent
  back unchanged; adding one the member can't see is 403. The app reads the agent, changes one name, saves with
  `expectedLastModifiedAt` and on `AGENT_CHANGED` does that once more. The names come from `GET /orgs/{org}/mcp-providers`
  (`kind`, `connectorStatus`, `oauth.status`) and the daemon's own `mcpServers`; the organization's servers reach the
  runtime over http, so its `mcpCapabilities` must have that.
- `GET …/mcp-providers/{id}/tools` is the list the server last gave (`fetchedAt` null: never asked), and
  `GET …/agents/{id}/mcp-tool-policies` the restrictions: a server without one has full access, and a tool in none of
  its lists is blocked. Saving a restriction takes a console sign-in, so the app only shows them.
- `PUT /orgs/{org}/agents/{id}/daemon` moves an agent: `{placementKind: daemon, daemonId}`, `{placementKind: set, setId}`
  or `{placementKind: pool}` (Cloud). An agent on Cloud reads as `placementKind: set` with a set that is not in
  `GET /member-sets`. There is no `expectedLastModifiedAt` here, so the app reads the agent just before. `force` (for a
  daemon that is gone) is never sent: if that daemon still ran, two copies would answer.
- A move is a hard cutover: active turns are cancelled and the workspace and history stay behind. Memory goes along only
  when `memory.home` is `control-plane`; with a `daemon` home a group or Cloud is refused (409). The old daemon has to be
  online too.
- The answer comes after the new daemon has started the agent (the server waits up to a minute for it), so this request
  may take three minutes. Without an answer, or with a gateway's 5xx, the app reads the agent and offers only to look
  again. A 503 of the server's own means it stopped: read the agent to learn whether it was put back. 402
  `ORG_SUSPENDED` and 503 `ORG_STANDING_UNAVAILABLE` are about Cloud and move nothing.
- The other 409s have no code, only a message; `agentMoveError` matches its words and has a general text for the rest.
