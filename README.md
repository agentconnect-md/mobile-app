# AgentConnect

A Flutter app (iOS, Android and macOS) to follow your agents: answer approval requests, browse sessions, chat with an agent,
and see the daemons that run them. The UI follows the design "AgentConnect Mobile Lite" (claude.ai design
project "AgentConnect App Design"): gray/white surfaces, magenta brand, Geist / Geist Mono, light and plum dark.

## Screens (from the design)
- **Home**: org header (the organization's name opens the organization switcher; approvals badge, light/dark toggle, avatar → Settings), greeting, "Needs your approval"
  (first waiting request, "+N more waiting in Approvals"), "Ask <agent> anything…" box with agent picker
  (opens a new chat with the message), Agents online / Running now / Daemons up, Recent sessions,
  offline daemons card. On phones, **Infra → Details** opens Infra and Back returns to Home. Recent sessions has
  a **My chats | All** switch, as the console's Home: My chats (the
  default) are the chats the signed-in member started (`GET /sessions` with `platform=webchat` and
  `mine=true`) plus those shared with them by name, up to the newest 50 across both.
  All shows the newest 30 visible conversations. Both leave out tasks and memory dreams. The
  choice is kept on the device (`shared_preferences`). Either way unread conversations come first within what was
  loaded, with a dot (see **Read and unread**). Six show, each with the start of its last reply. Phones also show **Recent artifacts** (the three last updated, and
  All for the Artifacts page) where the deployment offers artifacts and there are any; the Mac has Artifacts in its
  sidebar instead.
- **Approvals** (shield in the header, "All" on Home): Pending · N / Decided. Cards show agent, age, a "Join"
  tag for join requests, the server's secret-masked request in a code box, the conversation link and the
  server's options as given (reject, always, once), side by side only while every label fits on one line, otherwise
  one under another: a label is never cut. A request longer than six lines opens in full with **Show whole command**.
  The server sends the first 240 characters of a request: the card then says that the end is missing and, in the
  conversation, shows the running step that starts the same way under it. "Always allow" asks for Face ID / passcode first.
  **Waiting for you** (Pending tab, while the screen is open): what the org's assistant-mode agents wait on a
  person for, read per agent (`GET /agents/{id}/assistant/drafts`, agents this account may edit; refreshed every
  45 s and on pull). A message draft shows where it would post, the exact text, who approves and when it lapses,
  with **Approve** / **Discard**; a suggested task or follow-up shows its sentence, why, the task or the follow-up
  it would take, with **Approve** / **Deny**. Each asks for confirmation, then posts
  `…/drafts/{draftId}/decision`; the card then says what the decision did (posted, runs as a task, taken, denied,
  failed with its reason, expired, already decided, not confirmed) until **Dismiss**.
- **Agents**: list (status dot, model · daemon, new-chat button) → detail (description, Chat with, Status / Model /
  Runtime / Daemon, Channels, Recent sessions). Members who may edit the agent (the server's `canEdit`, and a sign-in
  with write access) can change its display name, description, runtime, model, effort, Fast mode and permission mode
  there; everyone else sees the page as before. Runtimes, models and modes are only those the agent's daemon reports
  (for a group or Cloud, one online member's); effort levels it says nothing about are the console's list for the
  runtime; choosing another runtime or model moves the choices under it as the
  console does. A permission mode that never asks is confirmed first. With a By decision model or saved provider keys
  only the permission mode can be changed. **MCP servers** lists what the agent can use, with a switch that saves at
  once for new conversations; a server's row says if it needs signing in and opens its tools and their restrictions,
  which are changed in the console. **Daemon** names where the agent runs (its daemon, its group or Cloud) and moves
  it to another daemon, a group or (when its daemons are visible) Cloud; a target that can't take it says why, and the
  confirmation names both places and what is lost. The app never sends a move twice: without an answer it reads where
  the agent is. If someone else changed the agent meanwhile, nothing is overwritten: the edits stay in the sheet, the
  other person's text shows under the field, and
  Save tries again. **More settings in the console** at the bottom opens the agent's Edit dialog in the web console
  for the rest (sharing, secrets, tool permissions, integrations and so on): a Custom Tab on Android, Safari on
  iPhone, the default browser on the Mac. The page reads the agent again when the app comes back to the front. Agents
  are created and deleted in the console.
- **Sessions**: filter by agent, integration, channel, trigger and type. Type starts with Conversations.
  Choose any combination of Conversations, Tasks and Dreams. Clear all restores the default. The filters keep to one
  line (it scrolls sideways on a narrow phone or with large text), and the notice about hidden conversations folds to one
  line that a tap opens (`AccessNotice`), so the list gets the screen.
  A conversation held in the console or the app is named **Chat** (platform `webchat` on the wire), as in the console.
  The list shows the last reply and offers a new chat action. Unread conversations carry a dot and
  keep their place. The Sessions tab counts unread chats the member started, without meetings.
- **Read and unread** (synced with the web console; `lib/core/read_state.dart`): session rows carry the
  Control Plane's `unread` for the signed-in member, a chat with activity (its own, or for a coordinator a task
  it owns) after they last had it open on any device. The app marks a conversation read with
  `PUT /sessions/read-state` (its sessions and the task sessions shown in it, up to 50 ids per call) when it comes
  on screen, when new activity arrives while it is on screen with the app in front (a live event for one of its
  sessions, or a list that still says unread; at most once per 2 s), and once more when it leaves the screen or the
  app leaves the front, as the console does. A chat started here is marked through its session once the lists
  hold it. Every call is best effort: until the server answers, the rows it covers read as read here, and a list
  read after the answer is the server's word again. On the Mac the conversation counts as on screen while the
  window is in front and shows it beside the list. The "New" divider stays device-local (below): the server keeps
  a time, not a transcript position, and an absent `unread` also means "never opened", so it can't place it.
- **Infra**: Cloud pool (members shown as one row) and self-hosted daemons with status, version,
  running sessions and CPU. Read-only. A daemon an owner hasn't approved shows Pending approval / Revoked instead
  of its health; tapping a self-hosted daemon shows its approval (source, when, by whom) and, for owners, an
  "Open in console" link (approving is interactive-only on the server, so the app never offers it).
- **Schedules** ("All" in Home's Schedules section, which lists the next three runs): the org's scheduled runs
  (the console's crons) with name, agent, when they run ("Weekdays at 09:00" for the hourly / daily / weekdays /
  weekly shapes, otherwise the cron expression; the zone is named when it isn't the phone's), next run, and
  enabled / paused / ended / invalid. A schedule past its end (`until`) reads "ended", has no next run and is not
  counted as enabled; a next run after the end is never shown. A schedule's page shows its prompt, cron, time
  zone, next and last run, when it ends or ended, where it posts, who can see it, who made and changed it, and
  recent runs (Running / Success / Failed / Skipped, start, duration, reason; a run with a session opens it).
  With write access and edit rights on the schedule: a switch to turn it on or off (an ended schedule can be
  turned off but not on; its end is changed in the console) and **Run now** (asks first; the server's reason is shown when it refuses). Adding, editing and
  deleting stay in the desktop console. The next run is worked out on the phone (`lib/core/cron.dart`, same rules
  as the daemon's cron library, zones from the `timezone` package); the daemon decides when it really fires.
- **Conversation**: header (agent · place · running/idle, link to the original platform, workspace button with
  the running-task count), transcript with "Ran N commands" groups (an opened
  step shows its input, output and content; a person's own message is Markdown like a reply), task cards under the message that started
  them ("N replies" opens the task's own thread, whose box replies to that task only), approvals waiting in it,
  and the message box with run chips (model · effort, permission). The live chat opens on the first send
  (continuing via the session's webchat token; 403/409 → read-only note).
- **Rename a session** (`lib/features/sessions/session_rename.dart`): for whoever may send in it (the detail's
  `canRename`), **Rename** in the conversation's More menu on a phone, a pencil beside the title on the Mac. The dialog
  takes up to 200 characters after trimming. An empty title clears the rename: the box then reads "Automatic title"
  and the line under it says the automatic title comes back. The dialog stays open with the reason and the text
  when saving fails. The new title shows at once in the open conversation, Sessions (the Mac's side panel too), Home,
  the agent's recent sessions and approval cards (`lib/core/session_titles.dart`). A conversation of several agents
  has one name, so its page renames the session the server names it by (a chat's primary agent's, else the one that
  started first), whichever agent is in focus. Not offered with an older server or a sign-in without write access.
- **Message text**: agent messages render Markdown like the console's transcript (`flutter_markdown_plus`, GitHub
  flavored: headings, lists, quotes, tables, code in `GeistMono` that scrolls sideways; a single newline breaks the
  line). Only http, https and mailto links open, in the external browser; any other link shows as its label. Over
  100,000 characters, or if the parser fails, the message shows as plain text. Your own messages are formatted the same way.
  Only `~~text~~` strikes, here and in thinking, artifacts and workspace files: a single tilde is how a range is
  written (`200~300`) and stays as typed. As in the console, chat rows also strike Slack's own `~text~` when spaces or
  punctuation surround it (never in code or a URL), except Mattermost's, which are standard Markdown; Google Chat's
  strike single tildes as Chat does (`lib/ui/markdown_syntax.dart`).
- **Transcript navigation**: a conversation opens on its latest message. "Load earlier messages" pages back with the
  messages cursor until the start; older pages sit above a fixed anchor (`lib/features/chat/transcript_scroll.dart`),
  so adding one leaves the rows on screen where they are, and a refresh keeps the pages already loaded
  (`lib/features/sessions/transcript_pager.dart`). A finished turn joins the stored transcript without reopening:
  the transcript is read forward from the last page's `liveCursor` (`after=`; the newest page again on daemons
  without one) and merged by seq, and the stored rows take the live copy's place (`lib/features/chat/live_turn.dart`).
  Once the chat is quiet for 3 seconds the live copy goes even if its own row is older than the newest page, as in a
  long thread; what arrives for other threads of the conversation doesn't count as activity here.
  The list follows new rows only while the person is at the latest one; scrolled up, a round "Jump to latest" button
  floats over the list's bottom right corner with a count of the messages that arrived meanwhile. Sending goes to
  the latest row. A "New" divider marks the first row that arrived since the conversation was last read on this
  device (taken when it opens and when the app comes back to the front); when it is above the screen the
  conversation opens on it instead of the latest row. The conversation counts as read while its latest row is on
  screen with the app in front. `lib/core/last_read_store.dart` keeps only session id and seq (`shared_preferences`,
  the 300 most recently read sessions, cleared when the last account signs out); never message content.
- **Threads** (coordinator chats on daemons with `webchat-threads-v1`): the timeline is read with `view=roots`, so
  thread replies stay off it. The coordinator shows **Start a task** or **Started a new task** under the message
  that started the task. **Sent to task** confirms a handoff to a known task, with its title, state and thread
  link when readable. The user's prompt stays in the user message. Ordinary replies keep their existing footer
  and thread link, and rows the agent wrote in a thread become one "In thread: …" line.
  A footer, or long press → Reply in thread, opens the thread full screen (older pages on demand,
  refreshed on live activity). A task-held thread writes through the task's continuation with `thread` (run settings
  and the task's approvals there too); an unowned thread writes to the coordinator on the conversation's chat. Older
  daemons (409 `DAEMON_FEATURE_MISSING`) keep the flat view and task cards. On a relay with
  `webchat-thread-scope-v1`, Stop and the open probe name where they act (`cancel` / `attach` with `thread`: `null`
  at the conversation's root, the root id in a thread), so Stop at the root leaves a task's turn in a thread running
  and the reverse; a task's own continuation stays unscoped. A `prompt_suggestion` that names a thread shows only in
  that thread's composer, never at the root. Without the feature both frames go out bare, as before.
- **Share links**: long press on a message → Copy text / Share link to message (`/<org>/sessions/<id>#msg=<seq>`,
  stored messages only); the conversation header's Share shows the session link, who can open it (`visibility`)
  and Copy link. Console session links opened on iOS (universal links on the Test and Production console hosts, warm or cold start)
  open the session, page back until `#msg=<seq>` is loaded, scroll to it and highlight it; a link this sign-in
  can't read (or another org's) shows a not-found state.
- **Composer helpers**: the runtime's predicted next prompt (`prompt_suggestion`) shows as a chip above an empty box;
  tapping it fills an editable draft (never sent by itself), and sending or an empty prediction clears it. A leading
  `/` or `!` opens a list: console commands first (`stop` while a turn runs; `new`; `model`, `effort`, `permission`,
  `fast`; aliases `cancel`, `clear`/`reset`, `models`, `permissions`/`perm`), then the agent's skills
  (`GET /agents/{id}/commands`, `/` only). Commands run as console actions; their text never reaches the agent.
  The settings are offered from the first moment: until the session reports its own, the choices are what the agent's
  runtime offers on its daemon. An agent whose `chatActions` keeps settings out of chat has none of them. `/new` starts
  a one-agent web chat over with a fresh context (a coordinator's goes on in a new session, on a fresh page) and says
  what it did; it is offered once the chat has begun and only where the daemon and the relay take it.
- **Unsent text** stays in the box it was typed in (`lib/core/draft_store.dart`): saved on the device by server,
  organization, member and conversation (a thread has its own, a new chat one per set of agents; one opened with
  a message or text of its own leaves that alone), put back when the conversation opens again, forgotten when it is
  sent or cleared, and all of an account's when it signs out. Changing a new chat's agents takes the text along, or,
  when the new set has its own waiting, brings that up; text being written stays when agents are only added. Picked
  images and files stay only while the app runs, as in the web console while its tab is open: their uploads expire.
- **Copying**: a button under each finished answer copies all the agent said in that turn, as Markdown. Selected text
  keeps its line breaks, list items and table cells (`lib/features/chat/copy_selection.dart`).
- **Sending while the agent runs**: a message sent mid-turn is queued and goes out when the turn ends, one per
  turn, in order. Queued messages show above the box (attachments wait with them), each with "Cancel queued
  message"; they live in memory only and are dropped, with a note above the box, if the connection is lost or the
  conversation turns read-only. When the turn's status says `steerable`, a text-only message goes into the running
  turn instead (`steer: true`; one agent, root conversation, nothing already queued) and is tagged "Steering…",
  then "Steered" once the daemon confirms; a `busy` refusal puts it back in the queue where it was sent. With an
  empty box the send button is Stop while a turn runs. Console commands are never queued.
- **Several agents in one conversation**: a message names the agents it addresses as `@Name` (the console's
  matching: the longest roster name at each `@`, not glued to a word on either side), else every agent of the
  roster `ready` sends (`mentions`, as the console's standing mention). In the box, `@` at a word start (or the
  "@" button) opens a list of the conversation's agents above it, filtered as typed (not while an input method is
  composing); picking one writes `@Name `, ↑↓ / Return / Tab / Esc work from a keyboard, recognized names are
  colored, and a line above the box says who the message goes to. The `/` list holds every member's skills, each
  with its owner's avatar; picking one also addresses its owner while it still leads the message. Each addressed
  agent answers in a lane of its own, keyed by turn and agent: its own output
  order, wait notice and `done`. The turn ends when every lane has ended; a target that refuses (`not_participant`
  says it left the conversation, with a note above the box) ends only its own lane. Question, Fill and approval
  answers go to the agent whose card it is. A turn an agent starts itself streams in its own lane and never ends
  the person's.
- **One timeline for several agents**: a webchat conversation of several agents reads every member's current
  session (`GET /sessions/:id/messages` each) and merges them on the device: a message copied into several
  transcripts shows once (same `postId`, the author's own copy), each agent's commands and reasoning stay with it
  ("Agent B ran 2 commands"), and rows sort on event time. Each member pages on its own; "Load earlier" pages the
  members whose loaded rows end latest, so nothing is skipped. A member hidden from the person is left out; one
  whose machine is offline is named. Read marks are kept per member session. The focus (participants sheet) only
  picks whose workspace, tasks and details show; a link or push about one agent opens the whole conversation
  focused on it. A chat thread several agents answered in (Slack and other chat apps) still reads
  one member at a time; a "To <agent> ▾" chip above the box says which member's session a message continues and
  picks another (not while a turn runs).
- **Choosing an agent** (Home's ask box, New chat, Add an agent): a search field, then the four agents of the person's
  latest chats, then the rest by name. An agent looks as in the console: the glyph and color picked for it (`Agent.icon`,
  drawn from `lib/ui/agent_glyphs.dart`), its uploaded picture, or its runtime's mark.
- **Starting a conversation with several agents**: Home's ask box has a "+" beside the agent choice, and the New
  chat picker (Sessions, the Mac's ⌘N) a "+" on each row: the agents gather as chips (the first is the primary,
  unmarked; a chip is removed by tapping it; up to 8). Agents that can't join are dimmed with the reason (offline,
  or a daemon without `webchat_multi_agent_v1`), and Home's send waits while a chip has one. Two or more agents
  mint `POST /webchat/conversations/token {agentIds, protocol: 'legacy'}`, never the coordinator; a 409 shows the
  server's reason (agent ids written as names) above the box, nothing is sent, the text and attachments go back into the box and
  the next send asks again. One agent opens as before.
- **Adding and removing agents**: only on the new-chat page the conversation was created on, and never in a
  coordinator conversation (the console's playground rule); a conversation reopened from the list, a push or a link
  keeps its agents, and its owner's participants sheet says so. There the header's faces open the participants
  sheet: "Add an agent" opens the picker (search, members checked, agents that can't join dimmed with the reason,
  up to 8), and a non-primary agent is removed by swiping its row (a button on the Mac), after a confirmation. The
  @ list also offers agents outside the conversation, marked "Add to conversation" (also in a single-agent new
  chat, where `@` and the "@" button exist for this). Before the first send a change only edits the roster the
  conversation will be created with. After it, `POST` / `DELETE /webchat/conversations/:id/agents` runs (sending
  waits meanwhile), the roster it answers with shows at once, the chat rebuilds its socket so the relay verifies
  the new roster, and the transcript notes the change; a refusal shows the server's reason above the box and takes
  back the `@Name ` the pick wrote unless it was edited. Nothing changes while a reply is written or messages wait.
- **Reconnecting mid-turn**: when the chat's connection drops while a turn runs, the new connection picks the turn
  up again with the console's `resume` op (turn id, a `generation` that rises with each resume, and `afterIndex`,
  the last output applied): the daemon replays what was missed and the turn ends on its `done`. A turn nobody had
  answered yet is sent again under the same turn id instead (within four minutes of the first send, while the
  daemon still answers a second copy `busy` rather than running it). The relay's `resync` (the agent's machine
  relinked) asks for the same replay. If the turn can't be picked up it ends and the transcript reloads: without
  a word when the daemon no longer holds the turn (it is over), with a note above the box when the agent may
  still be working (its machine is offline) or when an unanswered message may never have arrived. A resume refused
  because another device's was numbered higher (`stream_stale`), or because too much was missed (`stream_gap`), ends
  nothing: `attach` tells the number to go above, or that the turn can only be waited for; then the chat stays busy,
  Stop works, and the daemon is asked every 5 s (as the console does) until the turn is over and the transcript has
  the reply. A turn given up with the note is asked about the same way: the note goes when the turn goes on here,
  turns out to be over, or its reply is read. With several agents each lane resumes on its own (`resume` names its `agentId`, with that lane's
  generation and last index), a `resync` resumes only the agents it names, and a lane that can't be picked up ends
  alone, its note naming the agent. A message no agent answered yet is sent again as a whole (it names every agent).
- **Opening a conversation mid-reply**: a webchat conversation that the list shows as working, or whose last saved
  row is a message or a step with no answer after it, connects on open and
  asks each agent's daemon for a reply still being written (`attach`); one that answers with a turn is resumed from
  its start, so the reply streams in. Every sign that the conversation moved asks again while nothing runs here (at
  most once a second), so an old list row, or a reply started on another device, is caught up with too. What the
  replay repeats of the saved rows is left out, known by `toolCallId` and `postId` and never by its words
  (`withoutSaved` in `live_turn.dart`): each step shows once and the newest message stays last. An idle agent, an
  older daemon or a relay without `attach` changes nothing. When this look itself can't connect, nothing is
  said: "Connection lost" is for a connection that was there, or that something waits for.
- **Fill card** (live chat and task threads): an agent with computer use asks the person to fill a website form.
  Shows the computer, the website origin and title (and a frame's origin), the agent's reason as plain text, and
  one control per field; every secret is masked (with a show toggle). Fill sends `fill_submit` with only what was
  entered and clears it at once; Cancel declines; `fill_resolved` settles the card; an expired or settled card is
  read-only. Values live only in the card's widget state: never logged, saved as a draft or kept in a transcript.
- **Question card** (live chat and task threads): the agent asks in the conversation (`elicitation`). One choice
  answers on the tap; a multi-select holds its picks until Confirm; a typed answer (text or number) and a form of
  up to ten questions are checked against the card's own constraints before Submit; a question's "Other…" box is
  part of that question. A link card shows the URL as written with the host emphasized, warns about `http`, text
  before an `@` and non-ASCII hosts, and opens the browser only on **Open link**. Every answer is one
  `elicitation_choice` (`null` dismisses or declines); the daemon settles the card with `elicitation_resolved`
  (answered with the chosen label, dismissed, cancelled, completed), so a refused answer leaves it open, and a card
  still open when its turn ends reads Cancelled. What is picked and typed lives only in the card's widget state.
  A saved `elicit` row is the same card. While it has no outcome and its session is running (or the app can't tell),
  it takes an answer too: the answer goes over the conversation's connection, opened for it if needed. A task's
  question is answered on its coordinator's conversation, then, if it stays open, on the task's own continuation,
  where a turn started by a reply in the thread asks. The daemon ignores an answer sent to the wrong conversation
  without a word, so after sending the app reads the transcript again: an outcome there settles the card, also when
  the answer came from the console or another device, and a question still open after a few seconds is offered again
  with a note that the agent hasn't taken the answer. A card that takes no answer (settled other than by an answer,
  its session no longer running, asked in Slack or another chat app, or no write access) keeps its questions and
  options to read, with its state in words.
- **MCP write approval** (chats the person owns): a change an agent asks AgentConnect's own MCP tools to make
  waits for the conversation's owner. The chat lists what is pending
  (`GET /agents/{id}/webchat/{conversationId}/mcp-operations`, asked again every 3 s and when a turn ends) with
  the tool and its arguments; **Approve and run** / **Deny** post `…/{operationId}/decision`. The settled card
  reads Completed (with the result), Failed, Denied, Expired, Outcome uncertain, or Executing… / Outcome unknown
  with **Check status**; a known outcome is told to the agent as an `[approval] …` turn (after the running turn,
  if one is). Where tasks write under the conversation's grant, each chat shows only the operations its own rows
  name. A task-held thread doesn't show them yet.
- **Capability request card** (live `capability_request` events and saved `capability` rows): the agent asks for
  something it lacks (a setting, an MCP server, a repository, a secret, a scheduled task). Shows the summary and
  the agent's reason as plain text, then reads the request (`GET /capability-requests/{id}`; again when the app
  comes back to the front) for where it stands: waiting with its expiry, who can act (you, or the people the
  server names and why you can't), or how it ended (completed / declined by whom, with the note or what changed;
  expired; withdrawn). **Open in console** goes to the request's page. Making the change and declining are not
  offered here: the server takes both only from an interactive console sign-in and answers this app's OAuth token
  403. A `request` push opens the same card on a screen of its own (`CapabilityRequestScreen`, by its id, in the
  push's organization), with the agent's name in the title; a request found settled there removes its notification
  (`req:<requestId>`).
- **Attachments** (the box's + button; new chat, session and task thread): photo library, camera or files. Where
  the deployment has file transfer and the agent's daemon fetches uploads (`file-transfer-v2`,
  `webchat-upload-previews-v1`), up to 10 images and files per message, each uploaded first (one presigned PUT;
  images get a 16 KiB preview) with progress, retry and remove; Send waits for them. Otherwise one image, shrunk
  to 160 KiB and sent inline. A continued session follows `continuationAttachments` (images only for a mirrored
  Slack thread, none when null). Messages draw images and files as same-size cards; images open full screen. Files
  a person sent can't be downloaded back (no endpoint), as in the console.
- **Files an agent sends back**: a message ending in `[shared: <path> (<type>, <n> bytes, sha256:<digest>)]` (parsed as
  the console's `sharedFileMarker`, in an agent's message only) shows its caption and a card with the file's name and
  size, live and in the saved transcript. A tap opens it in the workspace file viewer, or says it can't be shown and
  offers the system's preview (iOS, Mac) or another app (Android); the download button hands it to the share sheet.
  The bytes are the copy kept when the file was shared, else the session's workspace file while it still matches the
  digest; a picture's come from its own original. A changed, deleted, expired or too large file says so. A path
  outside the workspace gets a card without actions. `lib/core/webchat/shared_file.dart`,
  `lib/features/chat/shared_file_card.dart`.
- **Run settings** (the chips): model, effort and permission preset for the session's next turn, from the
  session's own status snapshot (models and effort levels fall back to the daemon's runtime catalog, by the same rule as the
  agent's own). The model shown is the
  conversation's own (its last report, else its session's, else the agent's), by the name its runtime gives it. Sent over the live chat.
- **Workspace** (header button): Tasks (threads of the conversation, latest reply first; threaded tasks with
  state, age and summary; a task's thread opens its own page from its header), Files (workspace folder,
  branch and change count; rows with a kind icon, size · age and the git M / A tag; folders open with a breadcrumb
  back), Git (branch, base, changes with +/−, tap to view, commit message → stage + commit; needs edit access).
  A fourth segment, **Artifacts**, lists what the session published
  (`GET /sessions/{id}/artifacts`, newest update first, "Show more" pages on) when the deployment offers artifacts.
  A **Computer** segment (the Mac panel's Computer tab) appears when the agent has Computers; see below.
- **Computer** (agentconnect design `docs/designs/mobile-computer-viewer.md`, phase 1, watch only). The focused agent's
  Computers (granted ones, plus its pool computers for this session), a picker when there are several, and a
  segmented choice of the main desktop or an agent's own desktop (the focused agent's by default). A status word
  and an operator line: "<Agent> is using it", "<member> has taken over", "Paused on the computer itself",
  "Stopped by <member>", "Idle", or, when this member took over elsewhere, "You have taken over on another device.
  The agent stays paused while you watch here." **Watch** mints a `view` token and pulls screenshots: every 2 s on
  Wi-Fi, every 5 s on a mobile network ("Data saver"), 1 s with **Faster** (confirmed on a mobile network). The status
  line shows the rate, bytes and time per frame, or why it cannot watch. Tapping the picture opens it full screen
  (pinch to zoom, double-tap to reset, the bar hides after 3 s). Frames stop while the tab is not on screen; watching
  stops when the app goes to the background (inactive covers the picture first, and stops after 5 s) and after 10
  minutes without a touch, offering "Paused · Tap to resume". Frames are decoded off the image cache and never stored.
  **Browser view** (read only, §6.4): while the desktop's Chrome runs, a Desktop / Browser switch defaults to Browser
  and shows the front tab (`browser/frame`, JPEG) every second on Wi-Fi or every 3 s on a mobile network, with the tabs
  as a strip (tapping one only says it can't be switched), the address (lock + host + path; long-press copies) and a
  banner for a page dialog. "No open tabs" without a front page; "The browser is not running." keeps the desktop. A
  desktop that predates the Browser view (404) shows no switch.
  **Video** (phase 2, `flutter_webrtc`): where `GET /runtime-config` says `computerViewer.appVideo` (read at each
  Watch), the desktop plays as WebRTC video down web's ladder: hole punching through the relays' STUN or direct (6 s,
  8 s), then TURN (12 s), else screenshots. On Wi-Fi it starts by itself; on a mobile network it starts on screenshots
  and **Video** asks once per app run ("Video uses about 1 GB an hour"). **Screenshots** switches back. The status line
  reads "Video · Direct|Peer to peer|TURN relay · fps · Mbps · ms"; why a step failed is under "Connection details". A
  dropped peer falls back to screenshots and tries again; a renewed token reaches the desktop over the DataChannel
  (`{type:'auth'}`), with a ping every 2 s. Receive only: no camera or microphone is asked for (iOS carries a microphone
  purpose string only because the video component links capture; the Mac's sandbox gains `network.server` for ICE).
  The **Browser view** uses the same switch (**Live** / **Screenshots**): live, its frames are pushed over the
  DataChannel (an `rtc/offer` with `browser: {maxWidth, maxHeight}` sized to the phone's screen in device pixels,
  `ACBF` chunks reassembled into JPEGs, a frame only when the page changes), and its status line reads "Browser ·
  Direct · KB per frame · ms" (ms is the DataChannel's ping round trip). A live peer whose desktop stops answering
  pings for 10 s counts as dropped: screenshots resume and the ladder is walked again.
- **Artifacts** (agentconnect design `docs/designs/mobile-artifacts.md`, phase 1 "view"; shown only where
  `GET /runtime-config` says `artifacts.enabled`). An agent message ending in `[artifact: <id> r<n> "<title>"]` (parsed
  exactly as the console's `parseArtifactMarker`; the title is a JSON string) shows the text before it and a card: type
  icon, title, `r<n>`, size and a state in words (latest revision / newer revision available / no longer kept /
  unavailable / not enabled). Cards read `GET /artifacts/{id}` lazily, once per artifact for a session
  (`lib/core/artifacts/cache.dart`); a card for a newer revision reads it again. Tap opens the viewer, a long press (a
  right-click on the Mac) offers Download, Copy link and Open in browser. The **viewer** (a full-screen page on a
  phone; on the Mac opposite the card, see the macOS app) has the title, the producing agent · audience · update time, a revision menu, More
  (Download, Open in browser = the console's `/<org>/artifacts/<id>?revision=n`, Copy link, and the Artifacts page
  row's Rename, Change who can see it and Delete as its `permissions` allow; Delete closes the viewer), "Fork of
  <title>" under the header for a fork ("Fork of an artifact" when the source can't be viewed) and the console's notices
  ("A newer revision (rN) is available." with View latest; "Updated to rN." when it follows a new revision; an aged-out
  revision opens the latest). Bodies render natively: Markdown (Preview / Code; images the document names by a
  revision path are signed and shown, external images are not loaded), images (decoded downsampled), SVG
  (`flutter_svg`, source as the fallback), code, text and JSON (highlighted; the first 256 KiB by a Range request),
  CSV and TSV as a read-only table (Table / Source; split by the console's rules, the separator sniffed from the first
  line; sticky column letters and row numbers, built lazily both ways by `two_dimensional_scrollables`; the first
  8 MiB by a Range request, at most 5,000 rows and 200 columns, with the console's line when the file holds more), PDF (`pdfrx` by range from the signed URL, signed again on failure: signatures last 30 minutes). HTML
  pages (single and multi-file) and Office files show in the **artifact web view** (see below). On iOS and Android,
  DOCX opens inline with `docx_file_viewer` from the signed file or a saved copy. Preview accepts up to 8 MiB on disk
  and 32 MiB expanded. External relationships and embedded fonts are omitted from the preview. Download saves the
  original DOCX, including for revisions with multiple files.
  Other files show their name and size. Download streams the file to a temporary file, hands it to the system
  share sheet and deletes it. Other multi-file revisions download as a zip. Nothing over 8 MiB of an entry is read into
  memory. On a cellular network an entry file of 20 MB or more asks before it loads or downloads
  (`connectivity_plus`); Settings → Artifacts → "Ask before large files on cellular" turns that off. Console artifact links (tapped in a message or Markdown, or opened as a link) open the viewer when that
  organization is signed in here, switching to it as a notification does; otherwise the browser. Code:
  `lib/core/api/artifacts.dart`, `lib/core/artifacts/`, `lib/features/artifacts/`.
- **Saved revisions and offline** (`mobile-artifacts.md` phase 4; `lib/core/artifacts/revision_cache.dart`): a revision
  a member opens keeps its `GET /artifacts/{id}` and revision reads, and the files read whole (text, Markdown, SVG
  and CSV up to 8 MiB, mobile DOCX up to 8 MiB, and images and PDFs up to 32 MiB), in
  `<cache directory>/artifacts`, keyed by account, artifact, revision and path, checked against the manifest's sha256
  before use. Share-link views are never saved. Least recently used revisions go past 200 MB; Settings → Artifacts →
  Saved artifacts shows the size with Clear. The folder is out of backups (iOS: file protection
  `completeUnlessOpen`); signing out of an organization deletes its revisions, the last sign-out all of them. When a
  read fails for want of a connection, the viewer shows the saved revision (the asked one, else the newest saved)
  under "Offline — showing a saved copy." with Try again. Markdown, images, SVG, code, CSV, PDF and mobile DOCX
  open from saved files. Pages and Office files that use the artifact web view need a connection.
- **Share panel** (artifacts.md §6.4, D42–45, D50, D53–55). When the server sends `sharing`, the viewer and panel
  show the effective General access. The owner can override a folder's setting, even with Restricted. Named grants
  and folder owners still apply. The conversation label uses a channel name only when the server supplies one.
  Add people accepts organization members and chat identities (`platform:workspace:user`). Existing agent editors
  can change roles or be removed. Organization and conversation are General access choices. Going public,
  transferring ownership and removing yourself ask for confirmation. Other changes apply immediately.
  Editing requires write access and `permissions.share`. Losing access closes the panel and viewer. Where whoever runs
  the deployment closed public links, for this artifact or for all, the panel says so and that the other choices work.
  An organization **Viewer** is read-only on artifacts, their own included (artifacts.md D57): the CP's `permissions`
  say so, the panel gives the role as the reason, and no Fork is offered, also on an older revision. Open session stays,
  since an agent may still revise in the conversation. The role comes from `GET /orgs` (`AppState.orgViewer`).
- **Sharing artifacts**. Copy link and the system share sheet always open the latest revision, even from history.
  Anyone with the link uses the current public link or the granting folder's link to this item. Other tiers use
  the signed-in console page. An unavailable public address disables both actions. Older servers without
  `sharing` keep their latest-link sheet and audience controls. Previously issued fixed links can still be
  turned off on servers that list them. See `lib/features/artifacts/artifact_share_panel.dart` and
  `lib/features/artifacts/artifact_share_sheet.dart`.
- **Share links** (`https://<console>/share/<token>`, tapped in a message or Markdown or opened as a universal link /
  App Link) open the **share viewer** when the link's console is one the app knows (an account's, or a server the
  app offers at sign-in); otherwise the browser. It reads the link with no credentials first, which a `public` link
  answers; an `org` link refuses that, and each account signed in on that server tries in turn (the open one first),
  moving on at `ARTIFACT_SHARE_MEMBERS_ONLY`; none: "Members of that organization only" with Open in browser.
  Which reader worked is kept per token until the app quits. The viewer shows the title, "Latest revision (rN)" or
  "Revision N", More (Download, Open in browser, Copy link) and a banner the app draws above the body, never inside
  the web view: "User-generated content · <organization>". It has no revision menu, Share, Fork or Edit. Files are
  signed through `/artifact-shares/file` (pinned to the revision read; a latest link that moved on reads the link
  again). Pages and Office files that use the web view share its bridge, whose `sign` answers only that revision's
  manifest paths. Before Download saves a program, installer, script, disk image, shortcut, Office file with macros or
  archive, the viewer names each file (five at most) and its type, says which organization it comes from, and asks,
  as the console's share page does (`lib/core/artifacts/risky_download.dart`, by file name alone; the scripts of a
  multi-file page are not named). A member's own viewer, card and list don't ask, as in the console. Code:
  `lib/core/artifacts/share_open.dart`, `lib/features/artifacts/shared_artifact_viewer.dart`.
  Public folder links (`/share/folders/<token>`) from a known HTTPS console open in the browser, including links to
  a child artifact (`?artifact=<id>`) or a nested folder (`?folder=<id>`).
- **Artifacts page** (`mobile-artifacts.md` §5.1, §5.2; artifacts.md §11.5; `GET /artifacts`): every artifact the
  account can view, most recently updated first. On phones, open it from the Artifacts tab, Home's Recent artifacts
  or a session's All artifacts. On the Mac, open it from the sidebar (the list on the left, the viewer on the right).
  Places: All (every artifact the account can view, wherever it is kept, their own private ones included), Mine and
  Shared with me (`place=shared`), which shows once a list row carries `folder`, since an older CP would ignore the
  parameter and answer with everything. The console's own first list, `place=all`, is not used: it leaves out what is
  inside the person's folders, and the app has no folder browsing. Filters: a type
  (All types, Page, Document, …) and Publicly shared. Each is read from the CP. A row shows the title, type, agent,
  update time, size, "Fork of <title>" for a fork and, in words, whether it has a public link or is shared with
  members. A rename, audience change or delete made in a viewer reaches the rows (`ArtifactCache.changed`). Its actions (the ⋯
  button, a long press, a right-click on the Mac) are Edit with agent or Fork (see below), Open, Share, Rename, Change who can see it (Private or
  everyone in the organization; existing links stay on) and Delete (confirmed), as the row's `permissions` allow
  and only with write access. A view-only sign-in gets Open alone and the view-only notice. An audience copied
  from a channel or an editors session can't change, and the menu says so. Code: `lib/features/artifacts/artifacts_page.dart`.
- **Upload** (artifacts.md §5.3; agentconnect #5178, #5290, #5294): the button at the top right of the Artifacts page.
  Phones offer the photo library (photos and videos; a HEIC photo comes as JPEG) and Files, the Mac opens the file
  dialog; several files at once, any type. The app has no folder browsing, so files go to the person's own top
  level, where only they can open them, and the menu and the list of uploads say so. Files go one at a time: hashed
  off the UI isolate, streamed from disk to a signed URL with their progress, then made an artifact, which shows in
  the lists by itself. Each row has Cancel until the file is stored and becomes an artifact, and after a failure the
  reason and, where it can help, Try again with the same idempotency key. Empty files and files over the limit (200
  MB, or the deployment's one-PUT limit) are refused before anything is sent. A rate limit is waited out as long as
  the server asks. 20 MB or more on a cellular network asks first (the Settings switch). Leaving the page or
  switching organization doesn't stop uploads; signing out of the organization or quitting the app does. On a phone
  the system suspends the app soon after it goes to the background: an upload cut off there starts again, with its
  key, once the app is back, and the next file waits for that too. If the server's `generalAccess` says anyone with
  the link could open the file, it is not sent until the person says so. The button is absent without artifacts, for
  an organization Viewer, for a view-only sign-in and on a server without the route. Code:
  `lib/core/artifacts/upload.dart`, `lib/features/artifacts/artifact_upload.dart`.
- **Meeting notes** (agentconnect `docs/designs/google-meeting-service.md` §8.4; shown only where `GET /runtime-config`
  says `meetingService.enabled`, which is read together with the artifacts switch; otherwise no notes or transcript
  show or are asked for). **Meeting notes** at the top of the Artifacts page opens the notes this account can view
  (`GET /notes?kind=meeting`), once there are any. They are artifacts and open in the artifact viewer, which adds the
  meeting's **Transcript**: a Notes | Transcript switch, or both beside each other in a Mac column of 860 pt or more.
  The transcript names each speaker and the time of day, marks chat messages and stretches that were not
  transcribed, and says where the notetaker lost the call or that it was deleted; someone who may not read it gets the
  notes alone. During the call the page says **Meeting in progress**, the transcript grows (read every 2 seconds; every
  15 once the notetaker has left, until the final one takes its place; up to 30 apart while reads fail) and stays at the
  newest line unless the reader went up. The notes are read again every 10 seconds until half an hour after the call and
  change in place, keeping how far they were read. All of that only while the page is on screen with the app in front.
  The transcript comes from the meeting service through signed links, fetched without the app's sign-in and never logged
  or kept; an expired link is asked for again. After the call the **recording** plays at the bottom of the page: play and
  pause, a time bar that marks where audio was off, the speed (0.5× to 2×) and, where the notetaker came back into the
  call, the part. In the transcript a line's play button plays just that line; one said while audio was off is marked
  **No audio**. A part is downloaded whole when it is first wanted, into a temporary folder that goes with the page (what
  an ended app left behind goes at the next start). On iOS and the Mac it is put from Ogg into a CAF file first, without
  coding it anew (`ogg_caf.dart`), because Apple's player finds the wrong places in a long Ogg file. It goes on with the
  phone locked or another app in front, stops for a call, and shows in the system's playback controls (`Playback.swift`,
  `Playback.kt`). Where nothing was kept the bar says why. What was **shared on screen** is marked on the time bar, and a
  line above it says whose screen is on and how large its file is, or when the next one is; **Show** opens the picture
  (going to the next one if none is on), and nothing of it is fetched before. It plays without sound in the system's web
  view, in a page the app supplies (`screen_page.dart`), and follows the app's player: over to the next file, at any
  speed, resting while out of sight. Of several at once the newest shows and another can be chosen. **Enlarge** fills the
  screen; a tap there puts the bars away. The web view is asked first whether it can play the file's format: iPhones
  before the 15 Pro and Macs before the M3 can't play AV1, which is what Google Meet mostly sends. The sound and the
  transcript stay, and the bar says why there is no picture; **Watch in browser** opens the recording's page in the console
  (not offered there on an iPhone, whose browsers have the same limit). Meeting notes are read-only here: no Edit,
  Fork, Share, Rename, Delete or Restore, whatever the CP's `permissions` say; More has **Open the conversation** where the account can
  view it. In Sessions, a conversation opened for a meeting is marked **Meeting**, also once
  the deployment's notetaker is turned off, as in the console. Code: `lib/core/meetings/`,
  `lib/core/api/meetings.dart`, `lib/features/meetings/`.
- **Google Meeting on an agent's page** (same design, §7 and §8.1; shown only where the deployment runs the notetaker
  and the agent has the Google Meeting integration, which is added and removed in the console). **Join** asks for a
  Google Meet link or code and sends the agent's notetaker; its sheet offers what the server says a join can do: what
  to record (audio, audio and shared screens, or the transcript alone), to join as a guest, and who hosts the meeting.
  A refusal says why in the sheet. Without an answer the app says that the notetaker may be on its way and never sends
  it again by itself. Below Join are the agent's recent meetings: where the notetaker is (waiting to be let in, in the
  call, ended and why, …), what is recorded now, when, and who sent it. A tap opens the notes, or the conversation
  until there are any. The ⋯ button (a long press, a right-click on the Mac) also has Open in Google Meet and, for
  someone who may, the audio and shared-screen recording switches during the call and **End call** (confirmed). The
  list is read every 2 seconds while something is on its way, every 10 during a call and every 30 otherwise, and only
  while the page is on screen with the app in front. **Later** in the same sheet
  schedules a join with a date, a start and a repetition (every day, weekday, week or 2 weeks); the notetaker goes a
  minute before the start. **Upcoming** lists these by next start, with the time by the schedule's own time zone where it
  differs from this device's, and the meetings the agent was invited to by calendar, which only the calendar changes. Its
  menu, for whoever may change one: Edit, Skip the next occurrence, Delete. A scheduled join that could not be sent is
  among the recent meetings with the reason. The server works out every start; a server without scheduled joins shows
  neither. A view-only sign-in sees the meetings without Join, switches or
  End call. Approvals are not mentioned. Code: `lib/core/meetings/agent_meetings.dart`, `upcoming.dart`,
  `lib/features/meetings/agent_meetings_card.dart`, `join_meeting_sheet.dart`.
- **Opening an artifact tries again by itself** (artifacts.md §11.8; the console's `useLoadRetry`): a read that failed
  for want of an answer, on 408, 425, 429 or 5xx, or on a signature the store refused is made again after 1, 2, 4, 8,
  15, 30 and 30 seconds (±20%), at most two minutes after the first failure. It covers the artifact, its revision, the
  body's files (text, table, image, PDF, DOCX), the host page and a share link's read. From the third failure the
  spinner says what it is waiting for; then the viewer says whether the connection or the server is the problem, with
  Try again. A failure that will not pass (deleted, no access, refused) is said at once. Nothing is asked while the
  app is in the background; coming back, or the network returning, starts over. Offline, a saved copy still shows at
  once and nothing is tried until Try again. Cards and downloads don't try again by themselves. Code:
  `lib/core/artifacts/load_retry.dart`, `lib/features/artifacts/artifact_loading.dart`.
- **Edit with agent / Fork** (`mobile-artifacts.md` §3, §5.1, phase 3; artifacts.md §11.7): the first entry of the
  viewer's More and of an Artifacts page row's menu, chosen by the CP's `edit` alone, and Fork whenever an older
  revision shows (the console's `artifactEditButton`). Never in the share viewer, and not with a view-only sign-in.
  Edit reopens the person's own web conversation when `edit.session` names one; otherwise a new chat with the
  producing agent opens with the console's draft in the box, not sent ("Update artifact <id> (latest revision rN): ",
  the id in backticks), built from the id and revision number only, never the title. Fork asks first, with the console's wording; one
  idempotency key per confirmation, reused by every retry (a failed copy, a lost answer) and replaced only on
  `ARTIFACT_IDEMPOTENCY_CONFLICT`. When the producing agent was deleted or isn't the person's to use (the verdict,
  or the CP's `ARTIFACT_FORK_AGENT_REQUIRED`), the person picks an agent. Once made, the fork opens as a new chat
  with the returned agent and the fork's draft. On the sharing model (agentconnect#4757) Edit stays Edit for the
  owner and editors when the CP names no agent (`edit.agentId` null, with `reason` agent-deleted or
  agent-unavailable) or the named one isn't in the person's list: a sheet says why and lists the agents to pick from,
  and Open chat starts the new chat with the draft; Fork there is only a viewer's ("You can't edit this
  artifact"). App builds before this turned such an Edit into Fork. Code: `lib/core/artifacts/edit.dart`,
  `lib/features/artifacts/artifact_edit.dart`.
- **Artifact web view** (`mobile-artifacts.md` §4.2, §4.3; Android, iOS, the Mac): a `webview_flutter` view whose only top level is
  the console's host page (`runtime-config` `artifacts.mobileHost`: its path and bridge version; nothing loads when
  the console advertises none, or a version other than 1, or the account's console isn't known: the browser
  instead). The page renders the console's own viewers; native feeds it over the bridge: `hello` → `open` (the
  artifact, the revision's number and manifest as the CP sent it, `formFactor` `phone`, the app's theme and
  language, the site page it last reported), `sign` → a signed URL for a manifest path of that revision only (signed
  fresh each time; anything else is refused), and the page's events (`path`, `viewer`, `fallback`, `rendered`,
  `failed`). The bridge is `window.acArtifactHost`, injected by `WebViewCompat.addWebMessageListener` for the
  console origin, so only that origin's frames have it; native also checks main frame and origin on every message
  (`ArtifactHost.kt`). On iOS and the Mac it is `window.webkit.messageHandlers.acArtifactHost`, a
  `WKScriptMessageHandlerWithReply` in the page world (`ArtifactHost.swift`): WebKit shows it to every frame, so a
  message is answered only when `frameInfo.isMainFrame` and its `securityOrigin` is the console's, and refused
  otherwise. The Mac passes `formFactor: desktop`. Never `addJavascriptInterface` or webview_flutter's JavaScript channels (they reach the
  artifact's frames). No token, cookie or header of the app enters the web view. Main-frame navigations off the host
  page, popups, downloads, file and geolocation access and every permission request are refused; certificate errors
  are never overridden; remote debugging is on only in debug builds. A renderer that dies is reported (the plugin's
  WebViewClient is wrapped to return true from `onRenderProcessGone`) and the viewer offers Reload. A fallback the
  page reports (a site shown as its entry page only, a file too large or without a preview, a failed load) is
  explained above it with Open in browser and Download (and Open in system preview for Office files on iOS and the
  Mac). Every touch goes to the page (`EagerGestureRecognizer`); a
  phone in landscape gets the screen with a slim Close / More rail instead of the bar. Office files using the web
  view also offer **Open with another app** in Android's More menu: after a warning, the file is written to
  `cache/artifact-open` and handed over through a `FileProvider` read grant; it is deleted when the viewer closes.
  On iOS and the Mac they offer **Open in system preview** instead: QuickLook on a temporary copy (complete file
  protection on iOS), deleted when the preview closes. iOS takes its path from one build setting,
  `AC_ARTIFACT_WEB_HOST` in `ios/Flutter/Environment.xcconfig` (Info.plist `ACArtifactWebHost`): `webview` (the
  default) uses the host page, falling back at run time on the page's own `fallback` (`no-service-worker`,
  `registration-failed`) with Open in browser; `browser` loads no web view, opens pages in Safari View Controller and
  Office files in QuickLook first. WKWebView on iOS runs service workers only in a web view created with
  `limitsNavigationsToAppBoundDomains` whose console and content domain are in Info.plist `WKAppBoundDomains`
  (agentconnect #4633 phase 0, iOS 27.2: without the key only the page's single-page `srcdoc` fallback works; a listed
  content domain covers its `a<id>r<n>.` subdomains, a listed subdomain alone does not; once the key exists, an
  unlimited web view loses service workers and script messaging). So the artifact web view is created limited, and the
  build phase `ios/scripts/app-bound-domains.sh` writes `WKAppBoundDomains` from `AC_CALLBACK_HOST`,
  `AC_CONTENT_DOMAIN`, `AC_ALT_CALLBACK_HOST` and `AC_ALT_CONTENT_DOMAIN` (empty values skipped, at most 10). Before
  loading, the app checks that the account's console host is listed and runtime-config's `artifacts.contentDomain` is
  listed or under a listed domain; another server (self-hosted) takes the `browser` path for that artifact. The Mac's
  WKWebView passes everything without App-Bound Domains and is not limited. iOS media plays inline; host-page pinch
  zoom is off so pinches reach the page; remote inspection (`isInspectable`) only in debug builds.
  Signing out of the last account deletes everything artifact pages stored (web storage, service workers, cookies,
  cache). Code: `lib/core/artifacts/web_host.dart` (the protocol), `web_host_native.dart` (the channel),
  `lib/features/artifacts/artifact_web_view.dart`.
- **File view** (read-only, in memory only), like the console's viewer: code with line numbers and highlight.js
  colors (`re_highlight`, the console's token palette; wrap toggle, copy), Markdown rendered with a Preview / Code
  switch (relative links and images open from the workspace), images (zoomable, size shown) and PDFs (`pdfrx`) from
  the raw download route (≤ 8 MiB), "Load more" for text over the 64 KiB slice, binary files named with their size.
- **Settings** (avatar): organizations (every organization of the member, grouped by server: switch, sign in to
  another without the browser, Add organization with QR code or browser, Sign out), notifications, about.
- **Notifications** (every platform; on by default, owner decision 2026-12-04: there is no switch in the app, they
  follow the system's permission alone, and a person who doesn't want them turns them off in the system settings).
  The system's own prompt (iOS and the Mac: `UNUserNotificationCenter`; Android 13 and later: `POST_NOTIFICATIONS`)
  comes once, right after the first sign-in, or on launch for someone signed in who was never asked (on the Mac only
  with the window in front, since macOS refuses unasked otherwise); never again after an answer. The permission is
  read again on launch and whenever the app comes to the front: allowed, notices are posted, push is registered and
  (Android) background checks run; denied or taken back, nothing is posted and the push registrations are deleted.
  Settings → Notifications is a status line ("Notifications are on" / "off in system settings") with a button to
  the system's notification settings for the app ("Allow Notifications" while the system was never asked), and the
  push / background-check explanation. Under the status line, switches for this device (every organization on it,
  `push.events.v1` in shared preferences): **Replies** (on), **Approvals and changes** (on: approvals and waiting
  conversations, and the MCP write confirmations the server pushes as `confirm`), and, where server push is
  supported (not the Mac), **Every approval I can answer** (off; greyed out while approvals are off) and
  **Requests** (on: capability requests agents send you, which only the server pushes). They are sent
  as `events` with each push registration and gate the app's own notices and Android's background checks the same
  way; an agent going offline and the badge are not affected. The `approvalAlerts` preference of earlier builds is removed on launch. One set of
  rules (`AttentionWatcher`, `lib/core/desktop/attention.dart`, tested in `test/attention_test.dart`): one of the
  member's own chats **turns unread** while it is not open in front (the agent replied or finished;
  "<agent> replied"), a conversation starts waiting for the member, an approval request arrives, an agent goes
  offline. Nothing for what was already there when watching started, nothing twice for one event, nothing for the
  conversation open in front. One notification per conversation, a later one replaces it; when the conversation
  turns read anywhere (opened here, or read on the web so a later list says `unread: false`) its notification is
  removed. Tapping one opens that conversation. They carry the agent's name and the conversation's title, never
  message text or what an agent asked to run. The app icon's badge is the member's unread chats (of the 50
  newest, without meetings, which are not announced as replied either) plus the approval requests waiting (iOS and
  the Mac set it directly; Android launchers that show a count
  take it from the latest notification). Code: `lib/core/desktop/presence.dart` (`Presence`), with the native side
  in `ios/Runner/AppDelegate.swift` (`Notifier`), `MainActivity.kt` and `macos/Runner/Notifier.swift`. On a phone
  they come only while the app runs: with notifications allowed, the live stream is kept for 3 minutes after the app
  leaves the front (iOS usually suspends it sooner), then stops as before. On Android the server can also push
  them (next item), and where it can't, the app checks about every 15 minutes (background checks, below); on iOS
  the server pushes through APNs (next item).
- **Server push** (Android: Firebase Cloud Messaging; iOS: APNs; agentconnect design `docs/designs/mobile-push.md`).
  With notifications allowed, the app registers this install with every signed-in organization's server
  (`PUT /orgs/:orgId/me/push-devices/:installationId`: provider `fcm`, platform `android`, the package name and the
  FCM token; or provider `apns`, platform `ios`, the bundle id, the device token in hex and `apnsEnvironment`) on
  launch, when the system starts allowing notifications, after a sign-in and when FCM or APNs issues a new token; it
  `DELETE`s them when the system no longer allows them (seen on launch or on coming to the front; a failed DELETE is
  tried again on the next launch) and before signing out of an organization. Each organization on each install has its own `installationId` (a UUID kept with
  the tokens in Android's Keystore-backed secure storage, `push.device.v1.<account>`). The server answers
  `delivery: on` or `off`: for an organization that is `on`, "replied", "waiting" and "needs your approval" come
  from the server only (the app stops posting them locally, so there are no doubles) while the live lists still
  clear notifications and count the badge; for `off` (push not configured on that server, an older server without
  the routes, an unsupported package) everything stays local as before. Alerts are FCM notification messages whose
  text is rendered on the phone from `PUSH_*` keys in `android/app/src/main/res/values/strings.xml`, tagged
  `conv:<sessionId>` like the local ones (so a push replaces a local notice and one removal clears both), on the
  channels "Approvals" and "Replies". A data message with `clear` removes them when the chat is read anywhere. A
  push for the conversation open in front is dropped. Tapping one switches to its organization if needed and opens
  the conversation. A capability request (`kind: request`) is tagged `req:<requestId>` on the channel "Access
  requests", opens that request, and is removed by the server's clear when the request leaves `open`. While the app runs the badge is the sum of `GET /orgs/:orgId/me/attention` over the
  organizations (the server counts all of the member's chats, not only the newest 50). Code: `lib/core/push/push.dart`
  (`PushClient`, tested in `test/push_test.dart`), `AppState` (when to register), `Push.kt` (`PushService`) and
  `ios/Runner/Push.swift`. No token is created until notifications are allowed (iOS registers for remote
  notifications only then). A build without Firebase config, or a phone without
  Google Play services (many phones sold in mainland China), has no push and keeps the local notifications plus
  the background checks (next item); no vendor push services are used.
  **On iOS** an alert is an ordinary APNs alert whose text iOS renders from the same `PUSH_*` keys in
  `ios/Runner/en.lproj/Localizable.strings`; its collapse id and thread id are `conv:<sessionId>`, so it replaces a
  local notice about the same conversation and one removal clears both. Approvals arrive as time-sensitive (the
  server sets `interruption-level`; the app has the entitlement), so they break through a Focus where the person
  allows it. A clear is a background push (`content-available`) with `ac.clear` and that organization's
  `ac.badge`: the app removes those notifications (by identifier and by thread) and, while notifications are allowed
  and that organization is registered here, sets the badge to the sum of the registered organizations' last counts (the running app hands each organization's `/me/attention` count to the native
  side). iOS throttles background pushes and gives none to an app the person swiped away, so a read conversation's
  notice can stay until the next alert or the app's next start (design §5.4). In front, a push for the
  conversation open there, for an organization signed out here or with notifications not allowed is dropped in
  `willPresent`. `apnsEnvironment` is read from the app's provisioning profile: `sandbox` for builds run from
  Xcode (and the simulator), `production` for TestFlight and the App Store.
- **Background checks** (Android only; the fallback where FCM can't be used, owner decision 2026-12-04). With
  notifications allowed, an account is checked about every 15 minutes while the app is closed when this
  phone has no push client (no Google Play services, or a build without Firebase) or its registration did not
  answer `delivery: on` (a server without FCM, e.g. self-hosted). Accounts answered `on` rely on FCM and are not
  checked; with nothing to check the work is cancelled. WorkManager runs it (`BackgroundPoll.kt`: periodic,
  15 minutes, network required, one unique work, kept across reboots), and the check itself is Dart
  (`lib/core/push/fallback.dart`, tested in `test/fallback_poll_test.dart`): for each such account it reads My
  chats (without meetings), the pending approval requests and `/me/attention`, compares them with what it
  last saw (session and
  approval ids only, in preferences: `poll.ledger.v1.<account>`) and posts, replaces or clears the same local
  notifications as the app (same rules, tag `conv:<sessionId>`, agent name and conversation title only; tapping
  one switches to its organization). The first check of an account only remembers what is there, nothing is
  announced twice (the app's own notifications and the checks share that record), and a chat read anywhere loses
  its notification on a later check. The badge is the count those notifications carry. A check that meets a 401
  stops checking that account and shows nothing; the app deals with the sign-out when it is next opened. Tokens
  are the app's (Keystore), refreshed and rotated the same way; a check never runs beside the app's own Dart:
  while the app runs, the check runs inside it (the open organization is skipped while the app is in front),
  otherwise in a headless engine (`backgroundPoll` in `lib/main.dart`); an app opened meanwhile stops it and
  reads its tokens only once that engine is gone (20 s at the latest). Settings → Notifications says when real-time push isn't available and
  that the app checks about every 15 minutes (later while the phone is idle).

Design decisions that replace the original task document: phone tabs are Home / Agents / Sessions / Artifacts (no Inbox
or Settings tab; approvals live on Home and their own screen); Infra and the word "daemon" are shown as in the
design. The Sessions list's "Only mine" filter is gone. Home's My chats | All follows the console.

## Platform look
One codebase, two looks. iOS follows Apple's Human Interface Guidelines where they differ from Material; Android
keeps the Material look. Every iOS branch is behind `isIOS` (`lib/ui/platform.dart`):
- `lib/ui/icons.dart` (`AppIcons`): each icon is its Material glyph on Android and the matching SF-style glyph
  (`CupertinoIcons`) on iOS. Use `AppIcons.x`, not `Icons.x`, in app code.
- `lib/ui/tab_bar.dart`: system-style tab bar on iOS (49 pt, filled selected glyph), `NavigationBar` on Android.
- `lib/ui/adaptive.dart`: `confirmDialog` (system alert / Material dialog), `showActionMenu` (action sheet / bottom
  sheet), `Spinner` (activity indicator / Material ring).
- `lib/ui/theme.dart`: on iOS no ink ripple, a 44 pt navigation bar with a centered 17 pt title (`rootTitle` gives
  the tab screens a large left title), floating notices. Pull-to-refresh and switches use `.adaptive`.
- The workspace sheet switches Tasks / Files / Git (/ Artifacts) with a segmented control on iOS (underlined tabs on Android).
- `Haptics` (iOS only): tab and segment changes, send, long-press menu, approval decisions.
- Brand colors and the Geist typeface are the same on both. `test/platform_ui_test.dart` checks the split.

## Build
Builds run on a remote macOS builder with `runbuild <project-id>` using `.airbuild/airbuild.yaml`:
`flutter pub get`, `flutter gen-l10n`, `flutter build ios --config-only`, then `airbuild-xcode archive`
(Runner.xcarchive; the app inside is ad-hoc signed by Xcode, which the iOS Keychain needs on the simulator).
Tests: `runtest <project-id> --script unit` (`flutter analyze` + `flutter test`).
Locally with Flutter: `flutter pub get && flutter gen-l10n && flutter run` (iOS simulator 17.4+).
Android is not a target: the sign-in bridge is iOS-only.

## macOS app
The same code builds a Mac app (`macos/`, bundle id `md.agentconnect.app` as on iOS, macOS 12 or later) with a desktop
shell of its own. Every Mac-only choice is behind `isMacOS` (`lib/ui/platform.dart`); iOS and Android are unchanged.
Build and run: `flutter build macos --debug`, then open `build/macos/Build/Products/Debug/AgentConnect.app`
(or `flutter run -d macos`).

- **Window**: a sidebar (Home with the count of approval requests waiting, Agents, Sessions with the count of
  unread chats of yours, Artifacts where the deployment offers them, Infra; at the bottom
  appearance, Settings) in place of the tab bar. Agents is a list with the chosen agent
  beside it. Sessions is laid out as the web console's session page: the whole list until a conversation is
  chosen, then the conversation on the left and a **side panel** on the right (`lib/features/desktop/session_panel.dart`)
  with tabs Sessions (the same list, its filters and scroll kept) · Files · Git · Tasks · Artifacts (where the
  deployment offers artifacts: the session's artifacts, and a viewer over the list with "Open in conversation
  column" in its More menu) (Tasks: a coordinator too, unlike
  the console: it runs commands in its own workspace, and an expanded thread of it is that session's). Files is a tree as in the console (filter over the folders opened, branch and folder, folders open in
  place, M / A / D tags, the open file marked); Tasks lists the conversation's tasks and its threads. A thread or a
  task opens in the panel's Tasks tab; a task's thread has an "open its own page" button that shows the task's
  session (with its own files and git) in place of the conversation, as the console's expand does, and a thread no
  task holds moves into the conversation's column. A file from the panel opens in the conversation's column. The header's sidebar button shows or hides the panel; its left edge drags (or arrow keys) between 300 and
  560 pt, double-click for 380; under 680 pt for the conversation and panel together the panel lies over the
  conversation. Choosing Sessions in the sidebar again, or ⌘[ with nothing left to pop, goes back to the whole
  list. A new chat, a conversation opened from Home, a link, the menu bar or a notification all land there. What a screen pushes (a thread, a file) stays in its own column. Under 1000 pt wide
  the sidebar shows icons only and the lists narrow; the smallest window is 760 × 520. The title bar is the
  system's own (dragging, double-click to zoom, full screen and the traffic lights are AppKit's), tinted to the
  app's theme; laying the Flutter view under a transparent title bar was tried first and dropped, because it left
  those behaviors to the app. Sheets are dialogs in the window (a page opened from one, such as a workspace file,
  is a panel over it), Settings is a panel, and content keeps a readable width in a wide pane. Code:
  `lib/features/desktop/`.
- **Artifacts on the Mac** (artifacts.md D52, §11.2): opening a card in the conversation shows it in the panel's
  Artifacts tab. Opening one in a thread in the panel shows it in the conversation's column. Links and other
  places open a panel over the window. New cards leave the current tab and focus in place. An open viewer follows
  new revisions while showing the latest and keeps any older revision the person selects.
- **Menu bar and shortcuts** (`PlatformMenuBar`, `lib/features/desktop/desktop_menus.dart`): Settings… ⌘, · New
  Chat ⌘N · Close Window ⌘W · Edit (undo, cut, copy, paste, select all) · Home / Agents / Sessions / Infra ⌘1–⌘4 ·
  Back ⌘[ · Switch Appearance · full screen · Window (minimize, zoom, AgentConnect ⌘0). In a message box Return
  sends and Shift-Return is a new line; while an input method is composing (Pinyin candidates showing), Return is
  left to it (`lib/ui/desktop_keys.dart`).
- **Pointer**: rows show hover, there is no ripple and no haptics, a right-click on a message opens what a long
  press opens on a phone, and action menus open at the pointer.
- **Menu bar item** (`macos/Runner/StatusItemController.swift`): a template icon that shows state by shape, not
  color: an outlined diamond when idle, half filled while something runs, solid with "!" and a count when
  something needs you. Its menu shows the organization and a summary, **Needs you** (approval requests, then
  conversations waiting for something else), **Agents** (working first; online / paused / offline in words and a
  different glyph each), Open AgentConnect and Quit. Choosing a row brings the window forward on that conversation
  or agent. Dart pushes a small snapshot whenever the shared lists change (`lib/core/desktop/presence.dart`); the
  menu makes no requests of its own. Home's My chats | All and the unread dots are the phone's (the side panel's
  Sessions tab is the same list). Six rows per section, then "N more…"; agents in use come first. macOS puts a
  new item at the far left of the status area, which on a MacBook with a notch and a full menu bar is behind the
  notch (seen on the development Mac: the item existed but could not be seen), so on first launch the app asks
  for a place among the visible items (`NSStatusItem Preferred Position`, the key AppKit itself writes when an
  item is ⌘-dragged); after that the person's own placement is kept.
- **Closing the window does not quit**: the app stays in the menu bar with the live stream connected (it is not
  stopped by the window going away, and App Nap is held off while signed in). The Dock icon, the menu bar item
  or ⌘0 show the window again; Quit ends it. `open -a AgentConnect --args -acStartHidden YES` starts it in the
  menu bar with no window (for a login item). Measured 2026-11-20, release build, Apple silicon, signed in to an
  organization with 64 agents, after the first minute: no window, 0.09 s of CPU in 120 s and a 150 MB memory
  footprint; window open and idle, 0.07 s of CPU in 90 s and 175 MB. The first minute after launch is busier
  (about 12 s of CPU while the lists load).
- **Notifications** (`UNUserNotificationCenter`, `macos/Runner/Notifier.swift`): the rules of every platform (see
  "Notifications" under Screens), following System Settings > Notifications > AgentConnect (no switch in the app);
  they go on while the window is closed. Asked while the app was not in front, macOS refused without a prompt, so
  the app asks only with its window in front; Settings' "Allow Notifications" says so if macOS refuses anyway. A waiting conversation and its approval request are one notification ("waiting" is held 3 s for the request
  to show up). The Dock icon carries the badge. No Approve / Deny buttons yet.
  History: until 2026-12 "your conversation finished" was the app's own guess (a running conversation of yours
  went idle); observed 2026-11-20 on the Test organization, announcing every finished conversation gave 16
  notifications in half an hour, and a turn shorter than the list's refresh (about 3 s) was never seen as
  running. It now follows the server's `unread` for the member's own chats, which also catches short turns
  and coordinator tasks; that rule is unit tested and has not been watched against live events yet.
- **Sign-in**: the same OAuth flow through `ASWebAuthenticationSession` (the default browser), completing on the
  URL scheme (`agentconnect-test://oauth/callback`). The https callback and console links that open the app need
  Associated Domains, which a Mac app only gets with a provisioning profile; this package has none.
- **Native bridge**: `macos/Runner/NativeBridge.swift` answers the same method channel as the iOS one (`env`,
  `initialLink`, `debugTab`, `debugOpen`, `authenticate`, `cancel`; `link`, `staleCallback`) from the same `AC*`
  Info.plist keys, plus `statusItem`, `notify…`, `showWindow`, `closeWindow` and, to Dart, `open` and `windowFront`.
  Server hosts are not copied: `macos/Flutter/Flutter-*.xcconfig` include `ios/Flutter/Environment.xcconfig`.
- **Sandbox**: on (App Sandbox with outgoing network and read access to files the person chooses; debug builds add
  what the Dart VM needs). Developer ID distribution does not require it, but the app renders remote Markdown,
  images and PDFs, and nothing it does needs to leave the sandbox, so it stays in; it also keeps the Mac App Store
  open. The hardened runtime, which notarization requires, is applied by `scripts/dmg.sh` when it signs with a
  Developer ID: with it on, macOS refuses to load frameworks that are not signed by the same team, so an ad hoc
  signed build that has it crashes at launch (seen 2026-11-20), and the Xcode project leaves it off. Tokens are in the login
  keychain (`MacOsOptions(useDataProtectionKeyChain: false)`): the data protection keychain needs a
  keychain-access-groups entitlement, which needs a provisioning profile. The login keychain ties an item to the
  signature of the app that wrote it. Seen 2026-11-20 with ad hoc signed builds: a relaunch, or a rebuild that
  changed only Dart code, reads the tokens back at once; a rebuild that changed native code (a new signature)
  makes macOS ask "AgentConnect wants to use your confidential information…" with the login password, and the
  app waits on its loading indicator until that is answered (the plugin reads the keychain on the main thread).
  So every update of an **unsigned** DMG asks each person for their password again. Builds signed with one
  Developer ID keep the same identity across updates and should not ask; that has not been tried yet.
- **Bundle id** (2026-12-04): `md.agentconnect.app`, the iOS app's, so both can share one App Store record (owner
  decision; Mac App Store distribution itself is not set up). Builds before were `com.yulong.agentconnect`: to macOS
  that is another app, so the new one starts without the old one's sign-in (keychain items belong to the old
  app) and preferences (its sandbox container), and the person signs in again. The old app can be deleted.
- **Plugins on the Mac**: `flutter_secure_storage` (login keychain, as above), `shared_preferences`, `url_launcher`,
  `file_selector`, `pdfrx`, `share_plus`, `connectivity_plus` and `local_auth` (Touch ID or the account password before "always allow")
  have macOS implementations. Reduced: `image_picker` has no camera on the Mac (the attach menu leaves it out) and
  "Photos" is a file dialog that does not resize or convert what is chosen; shaking for the developer menu does
  not exist (Settings > Developer and the sign-in page's "Server: …" line open it).
- **Debug builds**, for screenshots without a pointer: `open "agentconnect-test://debug?tab=2&open=1"` (also
  `agent=N`, `theme=dark|light`, `size=760x520`, `settings=1`, `close=1`, `menu=1` to show the menu bar item's menu
  for 4 s, `status=running|waiting|live` to draw the item from sample data, `notify=1`, `thread=<rootId>` with `open=N` to open that conversation on one of its threads).
- **Still phone-shaped on the Mac**: Home, Infra, Approvals, Schedules, an agent's page and the workspace are the
  phone layouts in a wider column; filter chips, cards and text sizes are the phone's. Also missing: restoring the
  window's place in the app after a relaunch, dragging files into the message box, more than one window.

## DMG (macOS, outside the App Store)
`scripts/dmg.sh` builds the release app and wraps it in `build/macos/dmg/AgentConnect-<version>[-test][-unsigned].dmg`
(with a `.sha256` beside it), for the environment in `ios/Flutter/Environment.xcconfig`.
- `scripts/dmg.sh` alone: an **unsigned** DMG (the app keeps Flutter's ad hoc signature).
- `--identity "Developer ID Application: Name (TEAMID)"` (or `AC_MAC_IDENTITY`): re-signs every framework and the app
  with that certificate, the hardened runtime and a secure timestamp, keeps the app's entitlements, and checks the
  result. Only a "Developer ID Application" certificate is accepted (an "Apple Development" or "Apple Distribution"
  one does not pass Gatekeeper). The Account Holder of the Apple Developer team creates it (Certificates > + >
  Developer ID Application); no provisioning profile is needed.
- `--notary-profile <name>` (or `AC_NOTARY_PROFILE`), with an identity: submits the DMG to Apple's notary service,
  waits, staples the ticket and asks Gatekeeper. The profile is made once with
  `xcrun notarytool store-credentials <name> --apple-id <id> --team-id <TEAMID>` (it asks for an app-specific
  password from appleid.apple.com and keeps it in the keychain; the script reads no password).
- Without the identity or the profile those steps are skipped with a line saying so. Nothing is uploaded or
  published by the script; notarizing is the only step that sends anything (the DMG, to Apple).

What the person who gets the DMG sees:
- **Signed and notarized**: opens it, drags AgentConnect to Applications, and on first launch gets the usual
  "downloaded from the internet… Open?" question. Nothing else.
- **Unsigned (or signed but not notarized)**: macOS refuses to open it ("Apple could not verify…" with only
  Move to Trash / Done). They have to open System Settings > Privacy & Security, scroll to "AgentConnect was
  blocked", click Open Anyway and confirm with their password; since macOS 15 the right-click > Open shortcut no
  longer works. On a managed Mac this may be blocked outright. Fine for a few people who know the steps; not for
  handing out widely.

Updates outside the App Store: there is no updater in the app. Today an update is a new DMG: the person replaces
the app in Applications. Preferences belong to the bundle id and survive. The sign-in is in the keychain, tied to
the app's signature: it carries over between builds signed by the same Developer ID team, while an unsigned
update makes macOS ask for the login password before the app can read it (see "Sandbox" above). The usual way to automate it is Sparkle (an appcast file and the
DMG on any https host, EdDSA-signed updates, works in the sandbox with its XPC services); that needs somewhere to
host the files and a signing key kept outside the repository, so it is a next step, not part of this build. Every
update has to be signed with the same Developer ID team and notarized, or Gatekeeper blocks it again.

## TestFlight (from a Mac)
`scripts/testflight.sh` builds, signs and checks an App Store IPA (`build/ios/ipa/`); `scripts/testflight.sh --upload`
also sends it to App Store Connect. `--build-name` defaults to the version in `pubspec.yaml`, `--build-number` to the
hour as `yyMMddHH` (it must be higher than the last upload of that version).
- Needs: Xcode, Flutter on PATH, and either the team's "Apple Distribution" certificate in the keychain with that
  team's Apple account signed in to Xcode (Settings > Accounts), or an App Store Connect API key with the Admin role
  (`AC_ASC_KEY_PATH` to the `.p8`, `AC_ASC_KEY_ID`, `AC_ASC_ISSUER_ID`): Xcode then signs with a cloud-managed
  distribution certificate and uploads with the key. The script reads no password and never prints the key.
- The team is `AC_IOS_TEAM_ID`, or `DEVELOPMENT_TEAM` (`46AQM38CPM` in `ios/Flutter/Signing.xcconfig`, which the
  git-ignored `ios/Flutter/Environment.local.xcconfig` may override).
- **From GitHub**: the workflow **TestFlight** (`.github/workflows/testflight.yml`) runs the script with `--upload`
  on the team's Mac for every published release tagged `vX.Y.Z` (version `X.Y.Z`; a suffix such as `-rc1` is
  dropped, as App Store versions are numbers only) and by hand ("Run workflow"; untick "upload" to build and check
  only). Signing is automatic through an App Store Connect API key, so no certificate or profile is exported by
  hand: Xcode creates the App Store profile and uses a cloud-managed distribution certificate. The job fails with a
  message naming the secrets while any is missing. Repository secrets (Settings > Secrets and variables > Actions):
  - `APP_STORE_CONNECT_API_KEY_BASE64`: the key's `.p8` file, base64-encoded (`base64 -i AuthKey_<KEYID>.p8`).
  - `APP_STORE_CONNECT_KEY_ID`: the key's Key ID (10 characters, shown beside the key).
  - `APP_STORE_CONNECT_ISSUER_ID`: the Issuer ID (a UUID, at the top of the keys page).

  The key is a **Team key** made in App Store Connect > Users and Access > Integrations > App Store Connect API
  with the **Admin** role (cloud-managed distribution certificates need Admin; App Manager cannot create them).
  The team id is not a secret: `ios/Flutter/Signing.xcconfig`. The key file is written to the runner's temp
  directory and removed at the end of the job; nothing prints it. The build number is the hour (`yyMMddHH`), so
  a second upload of one version needs the next hour.
- It builds whatever is checked out, for the environment in `ios/Flutter/Environment.xcconfig` (Test), and prints the
  commit, version, team and environment before it starts.
- Before uploading it checks the IPA (bundle id, version, distribution signature, every entitlement of
  `Runner.entitlements` present, `aps-environment` production) and stops if anything is off. Without `--upload` nothing leaves the Mac.
- The archive is built unsigned and given the app's entitlements with an ad-hoc signature before Xcode's export signs
  it: automatic signing cannot archive for a team with no registered devices, and an unsigned archive would lose
  Associated Domains. The script's header has the details.
- After an upload: Apple processes the build; then add testers in App Store Connect > TestFlight.
- Export compliance: `Info.plist` sets `ITSAppUsesNonExemptEncryption` to false, so App Store Connect does not ask
  the encryption question for each build. The app has no encryption of its own design; it uses standard algorithms
  only (TLS from the Flutter engine for HTTPS and WebSocket, PDFium for protected PDFs, the iOS Keychain for
  tokens), which need no documents in App Store Connect unless the app is on the App Store in France. Before
  distributing there, or adding other encryption, file the French encryption declaration in App Store Connect and
  set the key to true with the `ITSEncryptionExportComplianceCode` Apple then gives.

## CI and releases (GitHub Actions)
- Jobs run on **self-hosted runners**, not GitHub-hosted ones: analysis, tests, the Android builds and the Android
  release on the organization's Linux runners (labels `self-hosted, Linux, X64`); the iOS simulator build on the
  team's Mac (`self-hosted, macOS, ARM64`), the only job that needs Xcode. The workflows install Flutter (pinned),
  JDK 17 and the Android SDK tools themselves; Xcode and CocoaPods come from the Mac. While the Mac is offline only
  the iOS job waits.
- `.github/workflows/ci.yml` (push to `main`, pull requests, manual): `flutter analyze` + `flutter test`, then an
  Android debug APK (kept 1 day as a workflow artifact) and an iOS simulator build without signing.
- `.github/workflows/release.yml`: **publishing a GitHub release tagged `vX.Y.Z`** builds the Android release with
  version name `X.Y.Z` (build number = run number) and attaches `agentconnect-X.Y.Z.apk`, `.aab` and `SHA256SUMS`
  to the release. "Run workflow" (manual) builds the same files as an artifact only (kept 3 days); a release run
  does not also store them as an artifact, since the account's artifact storage quota is small and a full quota
  failed both jobs of v0.3.0 after its files were attached.
- The same workflow has a **macOS job** on the team's Mac: it runs `scripts/dmg.sh` with that version and attaches
  `AgentConnect-X.Y.Z[-test][-unsigned].dmg` and its `.dmg.sha256` to the release (manual runs: an artifact only).
  It is independent of the Android job; while the Mac is offline it waits and the release has the Android files
  only. Signing is opt-in through two repository **variables** that hold names, not secrets:
  `MAC_DEVELOPER_ID_IDENTITY` (the certificate's full name, "Developer ID Application: … (TEAMID)") and
  `MAC_NOTARY_PROFILE` (the `notarytool` keychain profile). The certificate and the profile themselves live in the
  runner Mac's keychain, which must let `codesign` use the key without asking (a runner cannot answer a keychain
  prompt). With neither set the DMG is unsigned and the run says so in a warning; with the profile set, every
  release sends the DMG to Apple for notarization. First run: v0.3.0 (2026-11-22), unsigned.
- Release signing uses repository secrets `ANDROID_KEYSTORE_BASE64` (base64 of the `.jks`), `ANDROID_KEYSTORE_PASSWORD`,
  `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` (read by `android/app/build.gradle.kts` as `AC_ANDROID_*`). Without them
  the files are signed with a debug key and named `…-debugsigned` (installable for testing, not for Play).
  The decoded keystore is deleted at the end of every release job, since the runner outlives it.
  The repository variable `ANDROID_SIGNING_LABEL` marks a non-production key in the file names (`test` →
  `agentconnect-X.Y.Z-test.apk`); remove it when the secrets hold the production upload key.
- The secrets currently hold a **test-environment key** (alias `test`, SHA-256 `45:71:60:A8:…:25:98`), so test
  builds update each other in place. Keep the `.jks` and its password outside the repository.
- **Signing fingerprint** (manual workflow `Signing fingerprint`): prints only the signing certificate's SHA-256,
  the value each console's `assetlinks.json` lists for `md.agentconnect.app` so `https://<console>/mobile/link`
  and the other App Link paths open the app. Run it again whenever the secrets change keys. If the app later goes
  through Google Play App Signing, Play re-signs it with Play's own key: add Play's app-signing fingerprint (Play
  Console → App integrity) next to this one, or App Links stop verifying for installs from Play.
- Server push: the Android debug build and the release take `google-services.json` from the secret
  `ANDROID_GOOGLE_SERVICES_BASE64` (see "Push setup"); a run without it builds without push and says so in a notice.
- Test and production Android builds are one package (`md.agentconnect.app`), so they must be signed with the same
  key to install over each other (see "Push setup").
- Flutter is pinned to 3.47.9 in both workflows.

## Environment and sign-in setup
The server is built in: there is no address field in the app. Addresses live only in
`ios/Flutter/Environment.xcconfig` (and, through its variables, in `ios/Runner/Runner.entitlements`). This package
is the Test environment; the README shows example values:

```
AC_API_HOST = api.example.test              // API base = https://$(AC_API_HOST)$(AC_API_PATH), path /v1
AC_CALLBACK_HOST = console.example.test      // web console: /mobile/oauth/callback and the AASA file
```

A production package gets its own xcconfig with the production hosts and `AC_URL_SCHEME = agentconnect`.
`Environment.local.xcconfig` (git-ignored, optional) can override the values for a local build.

- iOS app: bundle id `md.agentconnect.app` (tests `md.agentconnect.app.RunnerTests`), team `46AQM38CPM`
  (`DEVELOPMENT_TEAM` in `ios/Flutter/Signing.xcconfig`, iOS only; `Environment.local.xcconfig` may override it).
  App Store Connect app "AgentConnect.md", SKU `agentconnect-ios`. One app for the Test and Production servers, as
  on Android. Builds before this change were `com.yulong.agentconnect`: they do not update in place.
- Associated Domains: `applinks:` and `webcredentials:` for `$(AC_CALLBACK_HOST)` and `$(AC_ALT_CALLBACK_HOST)`
  (both consoles). Each console's `apple-app-site-association` must list `46AQM38CPM.md.agentconnect.app`; until
  it does, iOS won't hand the https callback or console links to the app and the callback page's "Return to
  AgentConnect" button is used instead. The paths the app takes are `/mobile/oauth/callback`, `/mobile/link`,
  `/*/sessions/*`, `/*/artifacts/*` and `/share/*` (Android's App Link filters take the same ones, so each
  console's `assetlinks.json` must name `md.agentconnect.app`). Those files are served by the hosted deployment,
  not this repository. The Mac app has no Associated Domains: console links reach it only from inside the app.
- Entitlements (`ios/Runner/Runner.entitlements`): `aps-environment` (`development`; `scripts/testflight.sh` sets
  `production` for TestFlight and checks the IPA has it), Time Sensitive Notifications, Associated Domains. Info.plist
  has the background mode `remote-notification` (for the clear pushes).
- `AC_HTTPS_CALLBACK = NO` until the AASA file is live (iOS closes an `.https` sheet at once without it); the sheet
  then completes on the fallback scheme below. Set `YES` afterwards.
- Fallback URL scheme: `agentconnect-test` (Test package; a production package would use `agentconnect`).
  `agentconnect-test://oauth/callback?code=&state=` is handed to the waiting sign-in, with the same `state` check.
- Deployment target iOS 17.4 (`ASWebAuthenticationSession` https callbacks).

### Choosing the server (every package) and the developer menu (packages for testers)
The "Server: …" line under the Sign in button opens a "Server" sheet in **every** package (one Android app serves
the Test and Production servers). With `AC_DEBUG_MENU = YES` in the xcconfig (as in this Test package), the same
sheet is titled "Developer" and also opens from a shake (iOS) and Settings > Developer > Server; a package with
`AC_DEBUG_MENU = NO` has neither of those. The package's own server stays the default.
- It chooses the server the **next sign-in** uses: the package's own, the second server the xcconfig names
  (`AC_ALT_ENV_NAME`, `AC_ALT_API_HOST`, `AC_ALT_API_PATH`, `AC_ALT_CALLBACK_HOST`, `AC_ALT_URL_SCHEME`; Production
  here), or a custom one (API address, console host, URL scheme). The choice is kept across launches
  (`shared_preferences`: addresses only).
- Organizations already signed in stay on the server they were signed in to; each account records its API base, and
  console links are built from that server's console host. Signing in on another server adds an organization beside
  them.
- A server other than the package's own always completes sign-in on its URL scheme: the https callback is used for
  `AC_CALLBACK_HOST` only (universal links work for both consoles in Associated Domains). The scheme
  is handed to `ASWebAuthenticationSession` and need not be registered in `Info.plist`. The server's console has to
  serve `/mobile/oauth/callback`, and that page's button has to open the scheme.
- QR sign-in links: every build takes `agentconnect://link#…` (the one scheme of design decision 10.5) beside its
  own callback scheme, on iOS, Android and the Mac. The Test package keeps `agentconnect-test` for its OAuth
  callback, because the test console's callback page opens that scheme; moving it to `agentconnect` waits for that
  page. `https://<console>/mobile/link` opens the app as a universal link / App Link once the console's
  `apple-app-site-association` lists that path and its `assetlinks.json` names the package (Android: an
  `autoVerify` filter for both consoles' `/mobile/link`).
- Android registers both servers' schemes (`AC_URL_SCHEME`, `AC_ALT_URL_SCHEME`) and console hosts in the manifest
  (`build.gradle.kts` reads them from the same xcconfig), so a Production sign-in completes there too. A custom
  server on Android must use one of those two schemes: Android hands the app only schemes it registered.
- Measured 2026-11-20: `api.agentconnect.md` answers the API, but `app.agentconnect.md/mobile/oauth/callback` is
  "Not found", so a Production sign-in cannot finish until the console there serves the callback page.
- The shake is seen in `UIWindow.motionEnded` (`ios/Runner/AppDelegate.swift`); it does not reach the app delegate.
  In the simulator: Device > Shake.

## Sign-in (OAuth 2.1 + PKCE, public client)
1. Sign in uses the server built into the package (no address to type; self-hosted servers need their own build).
   Packages for testers can choose another server in the developer menu above.
2. Discovery: `{api origin}/.well-known/oauth-protected-resource` → `authorization_servers[0]` →
   `/.well-known/oauth-authorization-server` (may be another host). The test API host has no metadata, so the app
   also follows the `WWW-Authenticate: resource_metadata` challenge of `POST {api}/v1/mcp`.
3. Dynamic registration (`AgentConnect for iOS`, https redirect only), `client_id` cached per server in the Keychain,
   renewed before its 90 days run out and re-registered silently on `invalid_client`.
4. `ASWebAuthenticationSession` (not ephemeral, so the Safari console sign-in is reused) → consent page (choose
   org, Authorize) → code + `state` check → token exchange (`code_verifier`, `resource`). It is a **device
   sign-in** (agentconnect design `docs/designs/mobile-devices-qr-login.md`, phase 1): the authorize URL carries
   `agentconnect_device=1` and the token request this install's per-server `installationId` and device fields
   (name, platform, model, OS and app version, app id), so the console lists the phone under Profile → Devices.
   An older server ignores them. The bound organization comes from the token response's `org_id` / `org_name`;
   without them (older server) the app probes `/orgs` as before.
5. Access token ~1 h, refreshed 60 s before expiry or after a 401, one refresh at a time; rotated refresh tokens are
   saved before use. A rejected refresh (revoked in the console Profile page, 30 days unused) shows
   "You were signed out" with "Sign in again".
6. One sign-in = one organization. Settings → Add organization runs it again; accounts are keyed by server + org.
7. Sign out of one organization revokes its grant (RFC 7009, when the server declares `revocation_endpoint`);
   signing out of the last organization on a server first calls `DELETE /me/devices/current` (every grant of the
   device), then forgets that server's `installationId`. Remote steps are best effort; the local sign-out always
   completes. At start (and on resume, at most every 4 hours) the app reports its app and OS version with
   `PUT /me/devices/current`; an older server's 404 is ignored.

8. **Sign in with QR code** (iOS and Android; agentconnect design `mobile-devices-qr-login.md` phase 2): below
   Sign in with browser on the sign-in page and under Settings → Add organization. The camera (`mobile_scanner`,
   ML Kit bundled on Android so no Google Play services are needed) reads the code the console shows under
   Profile → Devices → Add device; the code names its server, so the "Server: …" line applies to browser sign-in
   only. An unknown server is confirmed by name first; then the phone claims the code with a PKCE challenge, shows
   "Confirm on your computer" while it polls, and names the organization and person before the account opens.
   Opening a code's link (`https://<console>/mobile/link#…` from the system camera, `agentconnect://link#…` from
   the console's fallback page) lands on the same screen, signed in or not; the Mac takes these links but has no
   scanner. Each account remembers the console it came from (`consoleOrigin`), and a server first reached this way
   joins the sign-in page's server list. Code: `lib/core/auth/qr_link.dart` (reading and trusting a code),
   `device_link.dart` (claim and polling), `lib/features/auth/qr_sign_in.dart` (scanner and screens).

9. **Organization switcher** (agentconnect design `mobile-devices-qr-login.md` phase 3): the organization name at
   the top of Home (the sidebar on the Mac) opens a sheet of every organization the member belongs to on each
   server with an account here (`GET /orgs`), grouped by server when there are several; Settings → Organizations
   shows the same list. Signed-in organizations carry a check mark and open as before. Picking another exchanges
   the sign-in of an account on that server (the open one first) for a grant of that organization (RFC 8693
   token exchange; the source refresh token is not rotated) and stores the new account exactly as a sign-in
   (tokens, push registration, a device check-in, the source's `consoleOrigin`); a view-only sign-in stays view
   only. An organization that requires single sign-on, a sign-in that is not a device's (an older build's), or a
   server without the exchange offers the browser sign-in for that server instead. Code:
   `lib/core/auth/org_switch.dart`, `AppState.switchToOrg`, `lib/features/settings/org_switcher.dart`.

Tokens, `client_id` and the per-server `installationId` (`device.installation.v1.<server>`, separate from push's
per-account one) are in the Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`); PKCE verifier and
`state` only in memory. Code: `lib/core/auth/` (`oauth.dart` protocol, `sign_in_flow.dart`, `oauth_session.dart`
token provider, `device.dart` installation ids, check-in and device sign-out, `native.dart` + `ios/Runner/AppDelegate.swift` sheet/callback bridge). Everything else gets tokens
only through `TokenProvider`. Personal API key sign-in was removed (out of scope).

## Push setup (Android and iOS)
- **One app.** Every Android build is the package `md.agentconnect.app`, whatever server it was built for: the Test
  and Production servers are chosen on the sign-in page (see "Choosing the server"), so one installed app serves
  both. The Kotlin namespace stays `com.yulong.agentconnect`. Builds before this change were
  `com.yulong.agentconnect`: they do not update in place, so testers install the new app once (and sign in again).
  App Links (`assetlinks.json` on each console) must name `md.agentconnect.app`. The iOS app is
  `md.agentconnect.app` too (see "Environment and sign-in setup").
- **One signing key.** Because test and production builds are the same package, Android installs one over the
  other only when both are signed with the same key. The release secrets (`ANDROID_KEYSTORE_*`, see "CI and
  releases") currently hold a test key: when they move to the production upload key, every build from then on must
  use it, and phones with a test-key build must uninstall it once.
- **Firebase.** One Firebase project (`agentconnect-prod`) with the Android app `md.agentconnect.app`. Its
  `google-services.json` is **never committed** (the repository is public). CI and releases take it from the
  repository secret `ANDROID_GOOGLE_SERVICES_BASE64` (the file base64-encoded, `base64 -w0 google-services.json`):
  `scripts/android-firebase.sh` writes it to the runner's temp directory, points `AC_GOOGLE_SERVICES_JSON` at it,
  and the job removes it at the end. For a local build, put the file at `android/app/google-services.json`
  (git-ignored) or set `AC_GOOGLE_SERVICES_JSON`. `android/app/build.gradle.kts` reads the file itself (no
  google-services Gradle plugin) and uses only the client for `md.agentconnect.app`; without a file, or with one
  for another package, the build works and has no push (Gradle prints a warning).
- **Servers.** Each Control Plane that should push needs push `direct` with that Firebase project's service
  account and `md.agentconnect.app` listed (design §7). Each account registers with the server it signed in to;
  a server that is not configured answers `delivery: off` and that organization stays on local notifications.
- **APNs (iOS).** The App ID `md.agentconnect.app` (team `46AQM38CPM`) needs the capabilities Push Notifications,
  Time Sensitive Notifications and Associated Domains. One APNs authentication key (`.p8`, Keys > + > Apple Push
  Notifications service) serves both APNs environments and every bundle id of the team; it goes to each Control
  Plane's push configuration (design §7.1: team id, key id, topic `md.agentconnect.app`), never into this
  repository. Debug builds from Xcode register `sandbox` tokens, TestFlight and App Store builds `production`;
  the server picks the APNs host per device. Until a server sends through APNs it answers `delivery: off` and the
  iPhone keeps its local notifications.

## Architecture
- `lib/core/api`: thin hand-written REST client (`dart:io`; not generated from OpenAPI), models, approvals. Never logs URLs, headers or bodies.
- `lib/core/auth`: OAuth sign-in and token refresh, accounts (server + org), app state, Face ID/passcode (before "always allow" only).
- `lib/core/streaming`: hand-written SSE parser and org event stream (reconnect with backoff and every 5 min, stopped when the app is paused, full refresh on every connect).
- `lib/core/webchat`: live chat frames, ordering by index, WebSocket controller. Transcripts are in memory only.
- `lib/core/org_data.dart` (agents, daemons, recent sessions; refreshed on live events), `lib/core/approvals_controller.dart`.
- `lib/features/{home,approvals,agents,sessions,infra,chat,settings,signin}`, `lib/ui` (design tokens in `theme.dart`, shared widgets), `lib/l10n/app_en.arb` (all UI strings).
- Debug builds only, for screenshots: `xcrun simctl launch <device> md.agentconnect.app -acDebugTab 2` starts on a
  tab, `-acDebugOpen 1` opens the first recent conversation (Android: `adb shell am start -e acDebugTab 2 ...`).
- Android: the same sign-in bridge in `MainActivity.kt` (Custom Tabs + `agentconnect-test://oauth/callback`); hosts are
  read from the same `ios/Flutter/Environment.xcconfig` by `android/app/build.gradle.kts`. Server push: `Push.kt`.
- `lib/core/push`: device registration with each organization's server and the badge from `/me/attention`;
  `fallback.dart`: Android's background checks where push can't be used (with `BackgroundPoll.kt`, `Notices.kt`).
- `test/`: JSON decoding with anonymized fixtures, SSE parser, chat frames, approval dedupe, OAuth (discovery, registration, PKCE, state, invalid_client retry, refresh single-flight, revoked grant, sign-out).

## Dependencies
Geist and Geist Mono fonts (`assets/fonts`, SIL Open Font License, `OFL-Geist.txt`): the design's typefaces.
mobile_scanner (QR sign-in camera; on Android the bundled ML Kit barcode model), flutter_secure_storage (Keychain), local_auth (Face ID), shared_preferences (non-secret prefs: current account, read positions, Home's My chats | All),
crypto (SHA-256 for PKCE), flutter_svg (artifact SVGs; draws no script), connectivity_plus (is this device on
cellular, for the large-artifact question), webview_flutter with webview_flutter_android and
webview_flutter_wkwebview (the artifact web view; the bridge itself is the app's own native code), just_audio and
audio_session (a meeting's recording: the platforms' own players, AVPlayer and Media3 ExoPlayer, and pausing for a call), and Android's
`androidx.webkit` (the main-frame-only bridge) and `androidx.core` (`FileProvider`). Android: `com.google.firebase:firebase-messaging` (native, no Flutter plugin) for server
push; inert without a `google-services.json`, no Analytics. `androidx.work:work-runtime-ktx` (native, no Flutter
plugin) for the background checks: a Kotlin worker starts the Dart check itself, so it shares the app's
channel, tokens and rules. Notifications use the system APIs through the app's own native bridge
(`UNUserNotificationCenter` on iOS and the Mac, `NotificationManagerCompat` on Android), not a plugin: the Mac already
had its own, and one bridge keeps the rules in one place. The sign-in sheet is a small native bridge in AppDelegate.swift (no plugin: it must also
finish the waiting sheet when the fallback scheme arrives), url_launcher (open a conversation in Slack/GitHub), flutter_localizations + intl (ARB strings).
No analytics or crash SDKs.

## Privacy
Message content and tool arguments are never logged, written to disk or put in notifications. Notifications (every
platform) and the Mac's menu bar item show an agent's name and a conversation's title only. A server push carries
the same two in plaintext through Google or Apple (an organization can hide titles), plus opaque ids; the FCM or
APNs token and the installation id are sent only to the organization's own server and never logged.
Android's background checks keep only session and approval ids of what they last saw (preferences), never a
title, a name or message text.
A meeting's recording is downloaded only to play it, to a temporary folder deleted with the page. While it plays, the
system's playback controls (the lock screen too) show the meeting's title.
A shared screen's video goes straight from its signed link to the web view, whose page gets that link and nothing else:
no sign-in, no cookie of the console and no referrer. The app itself reads only its first 64 KB, for the format.
How far a conversation was read is kept on the device as a session id and a transcript seq, nothing else; what
the app sends the server about reading is session ids (`PUT /sessions/read-state`), which the Control Plane keeps
as ids and a timestamp.

## Known limitations
- Artifacts: Edit with agent and Fork are a later phase, and the Artifacts page has no per-agent filter and no
  owners' public-links review (both on the web console). Universal links and App
  Links for `/<org>/artifacts/<id>` and `/share/<token>` reach the app only once each console's
  `apple-app-site-association` and `assetlinks.json` list those paths. Viewing and sharing have been tested against
  fake servers only, not on a device.
- A meeting's recording: the lock screen, a call coming in, and headphones pulled out have not been tried on a phone.
  A line is found by the transcript's times, which can be a few hundredths of a second off late in a long recording.
  A shared screen's picture has been tried with made-up files only; on iOS and the Mac the whole file (up to ten minutes)
  is downloaded, and a jump ahead waits for the download to get there.
- Artifact web view on iOS and the Mac: it uses WebKit's default website data store (webview_flutter can't hand it
  a separate one), cleared when the last account signs out. On iOS, artifacts of a server other than the build's two
  (console and content domain in `WKAppBoundDomains`) open in the browser or QuickLook, since WKWebView runs no
  service workers there. A WebKit renderer that ends shows Reload.
- Artifact web view: the "Desktop layout" toggle (§4.7) is not offered: the host page lays the artifact
  out at the view's width and has no scaled desktop layout yet. Android 7 (API 24–25) has no `onRenderProcessGone`,
  so a renderer crash there can still end the app (its renderer runs in the app's process). A WebView without
  `WEB_MESSAGE_LISTENER` (an outdated Android System WebView) gets no bridge and falls back to the browser.
- iOS server push (APNs) has not been run on a device, and the Control Plane does not send through APNs yet (its
  push worker has FCM only), so registrations answer `delivery: off` and notifications on iOS stay local until it
  does: posted only while the app runs (and up to 3 minutes after it leaves the front, while the system lets it).
  The Mac posts them while it runs, also with the window closed. No background refresh (iOS would wake the app at
  times of its own choosing, minutes to hours apart, which is no help for replies). While the app is in the back a
  push for an organization whose DELETE did not get through is shown by iOS (the grant revocation removes that
  device on the server). The badge from an alert is that organization's count until the app or a clear sums them.
- Android background checks (where FCM can't be used) come about every 15 minutes at best: WorkManager's
  shortest period. In Doze, App Standby buckets and battery saver, Android defers them (an hour or more for a
  phone left idle, less often for an app rarely opened), and some vendors' battery managers (Xiaomi, Huawei,
  OPPO, vivo, …) delay or skip them unless the app is allowed to run in the background. A force-stopped app
  (Settings → Force stop, or some vendors' "clean up" swipes) gets no checks at all until it is opened again.
  Nothing has run on a device yet: the decision logic, diffing and the headless run are unit tested against a
  fake server; the WorkManager worker, the headless engine and the notifications it posts have not been run.
- Android server push has not been run on a device: the Firebase projects do not exist yet and the server side was
  built at the same time. A new FCM token issued while the app is not running is registered on the next launch. A
  push shown by the system while the app is in the back cannot be held back for an organization signed out here
  whose DELETE did not get through (the server's grant revocation removes that device); with the app in front it
  is. The badge on Android is only the count a launcher takes from the latest notification.
- Read state: unread rows float only within what was loaded (My chats: 50, All: 30), as the console's Home; the
  badge counts the newest 50 of the member's chats. A conversation being read is marked again when its
  activity shows, so between the activity and the mark (a second or two) a list on another device can show it
  unread. iOS and Android notification delivery, the permission prompts, the badge and tapping a notification
  were built against the platform APIs and have not been run on a device or simulator yet.
- Sign-in has not yet been run against the test environment (hosts and Team ID pending); see API_NOTES "Still to verify live".
- The in-chat approval reply (`permission_choice`) is derived from the protocol sources and was not exercised live.
- Approval decisions and the 409/503 paths were not exercised against live data (no pending request existed).
- Queueing and steering mid-turn follow the protocol sources and unit tests; neither was exercised against a live daemon.
- Resuming a turn after a reconnect follows the protocol sources and unit tests; not exercised against a live daemon.
  A turn that goes quiet on an open connection is not probed (the console's stall watch).
- A live turn is shown from the chat stream until its reply is in the stored transcript (or, failing that, 3 s
  after the chat goes quiet); until then the turn's stored rows are hidden as a whole, not merged row by row.
- Only English strings. Settings → Privacy opens agentconnect.md/privacy, Support opens the docs (no support page yet).
- Earlier messages load one page per tap ("Load earlier messages"), not on scroll; tool bodies use the tool-body
  endpoint.
