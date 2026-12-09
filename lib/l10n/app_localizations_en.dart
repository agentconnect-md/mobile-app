// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appName => 'AgentConnect';

  @override
  String get developer => 'Developer';

  @override
  String get devServer => 'Server';

  @override
  String get devServerIntro =>
      'The server the next sign-in uses. Organizations you are already signed in to stay on their own server.';

  @override
  String get devThisPackage => 'This package';

  @override
  String get devCustom => 'Custom';

  @override
  String get devCustomAdd => 'Custom server…';

  @override
  String get devCustomEdit => 'Edit';

  @override
  String get devApiAddress => 'API address';

  @override
  String get devConsoleHost => 'Console host';

  @override
  String get devUrlScheme => 'URL scheme';

  @override
  String get devCustomNote =>
      'The console has to serve the app\'s sign-in callback page, and that page\'s button has to open this URL scheme.';

  @override
  String get devErrApi => 'Enter an https address, such as api.example.com.';

  @override
  String get devErrHost => 'Enter a host name, such as app.example.com.';

  @override
  String get devErrScheme =>
      'Start with a letter; letters, digits and hyphens only.';

  @override
  String get devUseServer => 'Use this server';

  @override
  String devSignInServer(String name) {
    return 'Server: $name';
  }

  @override
  String get tabInbox => 'Inbox';

  @override
  String get tabConversations => 'Conversations';

  @override
  String get tabSettings => 'Settings';

  @override
  String get signInTitle => 'Sign in to AgentConnect';

  @override
  String get errNetwork =>
      'Can\'t reach AgentConnect. Check your connection and try again.';

  @override
  String get signInAgain => 'Sign in again';

  @override
  String get signInExpiredTitle => 'You were signed out';

  @override
  String get errSignIn => 'Couldn\'t sign in. Try again.';

  @override
  String get inboxTitle => 'Inbox';

  @override
  String expiresIn(int minutes) {
    return 'Expires in $minutes min';
  }

  @override
  String get expired => 'Expired';

  @override
  String get alwaysAllowTitle => 'Always allow this?';

  @override
  String alwaysAllowBody(String agent) {
    return '$agent won\'t ask again for this action.';
  }

  @override
  String get alwaysAllow => 'Always allow';

  @override
  String get cancel => 'Cancel';

  @override
  String get biometricReason => 'Confirm to always allow this action.';

  @override
  String get sent => 'Sent';

  @override
  String get allowedOnce => 'Allowed once';

  @override
  String get alwaysAllowed => 'Always allowed';

  @override
  String get denied => 'Denied';

  @override
  String get alreadyAnswered =>
      'Someone already answered this. Showing the result.';

  @override
  String agentOffline(String agent) {
    return '$agent is offline. Try again in a moment.';
  }

  @override
  String get approvalExpired =>
      'This approval expired and the task was stopped.';

  @override
  String get inboxEmptyTitle => 'All caught up';

  @override
  String get inboxEmptyBody =>
      'When an agent needs your approval, it shows up here.';

  @override
  String get inboxErrorTitle => 'Couldn\'t load approvals';

  @override
  String get pullToRetry => 'Pull down to try again.';

  @override
  String get tryAgain => 'Try again';

  @override
  String get conversationsTitle => 'Conversations';

  @override
  String get filterAll => 'All';

  @override
  String get filterMine => 'Mine';

  @override
  String get statusWorking => 'Working';

  @override
  String get statusWaiting => 'Waiting for approval';

  @override
  String get statusIdle => 'Idle';

  @override
  String get sourceSlack => 'Slack';

  @override
  String get sourceTelegram => 'Telegram';

  @override
  String get sourceDiscord => 'Discord';

  @override
  String get sourceFeishu => 'Feishu';

  @override
  String get sourceGitHub => 'GitHub';

  @override
  String get sourceChat => 'Chat';

  @override
  String get degradedBanner =>
      'Some conversations are hidden until access to them can be checked. This usually clears on its own.';

  @override
  String accessLinkAccount(String account) {
    return 'Some conversations are hidden until you link your $account account in Profile on the web console.';
  }

  @override
  String accessAppCheck(String platform) {
    return 'Some $platform conversations are hidden because their access can\'t be checked. Ask an administrator to check the $platform connection in Integrations.';
  }

  @override
  String get accessSlackApp =>
      'Some Slack conversations are hidden until an administrator refreshes the Slack app in Integrations.';

  @override
  String accessRefreshSignIn(String name) {
    return 'Some conversations are hidden until you refresh your $name sign-in in Profile on the web console.';
  }

  @override
  String accessQuota(String name) {
    return 'Some $name conversations are hidden until the $name API quota resets or an administrator raises it.';
  }

  @override
  String get convEmptyTitle => 'No conversations yet';

  @override
  String get convEmptyBody =>
      'Start one with an agent and it will show up here.';

  @override
  String get newConversation => 'New conversation';

  @override
  String get filteredEmptyTitle => 'Nothing here';

  @override
  String get filteredEmptyBody => 'No conversations match your filter.';

  @override
  String get showAll => 'Show all';

  @override
  String get convErrorTitle => 'Couldn\'t load conversations';

  @override
  String get loadingMore => 'Loading more…';

  @override
  String get loadEarlier => 'Load earlier messages';

  @override
  String get jumpToLatest => 'Jump to latest';

  @override
  String get newDivider => 'New';

  @override
  String get newSinceLastRead => 'New since you last read this';

  @override
  String newMessagesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new messages',
      one: '1 new message',
    );
    return '$_temp0';
  }

  @override
  String get untitled => 'Untitled conversation';

  @override
  String usedTool(String tool) {
    return 'Used $tool';
  }

  @override
  String usingTool(String tool) {
    return 'Using $tool…';
  }

  @override
  String get showFull => 'Show full';

  @override
  String get loadingShort => 'Loading…';

  @override
  String get loadRestFailed => 'Couldn\'t load the rest';

  @override
  String openIn(String source) {
    return 'Open in $source';
  }

  @override
  String offlineTitle(String agent) {
    return '$agent is offline';
  }

  @override
  String get offlineBody =>
      'We can\'t load this conversation until it\'s back.';

  @override
  String get readOnlyFooter =>
      'You can read this conversation, but not reply from here.';

  @override
  String get noMessages => 'No messages yet';

  @override
  String get unsupported => 'Open in the web console to view this';

  @override
  String get chooseAgent => 'Choose an agent';

  @override
  String get noAgentsTitle => 'No agents available';

  @override
  String get noAgentsBody => 'Ask an admin to give you access to an agent.';

  @override
  String get startErrorTitle => 'Couldn\'t start the conversation';

  @override
  String get startErrorBody => 'Try again.';

  @override
  String composerHint(String agent) {
    return 'Message $agent';
  }

  @override
  String get send => 'Send';

  @override
  String get stop => 'Stop';

  @override
  String get queuedMessage => 'Queued: goes out when the agent finishes';

  @override
  String get cancelQueued => 'Cancel queued message';

  @override
  String queuedAttachments(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count attachments',
      one: '1 attachment',
    );
    return '$_temp0';
  }

  @override
  String queueDroppedLost(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count queued messages were not sent because the connection was lost.',
      one: 'A queued message was not sent because the connection was lost.',
    );
    return '$_temp0';
  }

  @override
  String queueDroppedReadOnly(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count queued messages were not sent because you can\'t reply here.',
      one: 'A queued message was not sent because you can\'t reply here.',
    );
    return '$_temp0';
  }

  @override
  String steerPaused(String agent) {
    return '$agent is paused, so your message was not sent.';
  }

  @override
  String steerRefused(String agent) {
    return '$agent could not take your message. It was not sent.';
  }

  @override
  String turnLost(String agent) {
    return 'The reply could not be resumed after reconnecting. $agent may still be working. Reopen this conversation later to see the rest.';
  }

  @override
  String turnUnconfirmed(String agent) {
    return 'Could not confirm that your last message reached $agent. Check the conversation before sending it again.';
  }

  @override
  String notParticipant(String agent) {
    return '$agent is no longer in this conversation, so it did not get your message.';
  }

  @override
  String turnBusy(String agent) {
    return '$agent is busy, so your message was not sent.';
  }

  @override
  String get steered => 'Steered';

  @override
  String get steering => 'Steering…';

  @override
  String get dismiss => 'Dismiss';

  @override
  String get laneWorking => 'Working…';

  @override
  String get mentionInConversation => 'In conversation';

  @override
  String get mentionAgent => 'Mention an agent';

  @override
  String get mentionList => 'Agents to mention';

  @override
  String get mentionAddToConversation => 'Add to conversation';

  @override
  String get addAgentsAtCreation =>
      'Agents can only be added when creating a conversation';

  @override
  String get rosterWaitForReply => 'Wait for the current reply to finish';

  @override
  String removeAgentTitle(String agent) {
    return 'Remove $agent?';
  }

  @override
  String get removeAgentBody =>
      'It gets no new messages in this conversation. What it already wrote stays.';

  @override
  String agentJoined(String agent) {
    return 'Added $agent; it sees this conversation from now on';
  }

  @override
  String agentLeft(String agent) {
    return 'Removed $agent. It gets no new messages here, though a reply it had already started may still show.';
  }

  @override
  String addAgentFailed(String agent) {
    return 'Couldn\'t add $agent.';
  }

  @override
  String removeAgentFailed(String agent) {
    return 'Couldn\'t remove $agent.';
  }

  @override
  String get routeEveryone => '→ Everyone';

  @override
  String sendTo(String agent) {
    return 'To $agent';
  }

  @override
  String routeTo(String names) {
    return '→ $names';
  }

  @override
  String agentsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count agents',
      one: '1 agent',
    );
    return '$_temp0';
  }

  @override
  String get statusThinking => 'Thinking…';

  @override
  String get statusWaitingApproval => 'Waiting for your approval';

  @override
  String get statusConnecting => 'Connecting…';

  @override
  String get statusLost => 'Connection lost. Reconnecting…';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get current => 'Current';

  @override
  String get remove => 'Remove';

  @override
  String get notifications => 'Notifications';

  @override
  String get alertsFooter =>
      'A notification when an agent replies in a web chat you started, a conversation starts waiting for you, an approval request arrives, or an agent goes offline. They come while AgentConnect is open or for a few minutes after you leave it; nothing arrives after that (there is no push yet). The app icon counts your unread chats and the approval requests waiting. A notification names the agent and the conversation, never message text.';

  @override
  String get alertsPushFooter =>
      'A notification when an agent replies in a web chat you started, a conversation waits for your approval, or an agent goes offline. Where your organization\'s server sends notifications, they arrive even when AgentConnect is closed and go away once you read the chat anywhere; otherwise AgentConnect checks for them about every 15 minutes while it is closed. A notification names the agent and the conversation, never message text.';

  @override
  String get alertsIosPushFooter =>
      'A notification when an agent replies in a web chat you started, a conversation waits for your approval, or an agent goes offline. Where your organization\'s server sends notifications, they arrive even when AgentConnect is closed and go away once you read the chat anywhere; otherwise they come while AgentConnect is open or for a few minutes after you leave it. A notification names the agent and the conversation, never message text.';

  @override
  String get alertsPollFooter =>
      'A notification when an agent replies in a web chat you started, a conversation waits for your approval, or an agent goes offline. Real-time push isn\'t available on this phone, so while AgentConnect is closed it checks for replies and approval requests about every 15 minutes; a check can come later while the phone is idle or saving battery. A notification goes away on a later check once you read the chat anywhere, and names the agent and the conversation, never message text.';

  @override
  String alertsPollNote(String orgs) {
    return 'Real-time push isn\'t available for $orgs. AgentConnect checks there about every 15 minutes while it is closed; a check can come later while the phone is idle or saving battery.';
  }

  @override
  String get notificationsOn => 'Notifications are on';

  @override
  String get notificationsOff => 'Notifications are off in system settings';

  @override
  String get notificationsNotAllowedYet => 'Notifications aren\'t allowed yet';

  @override
  String get notificationsOnHint =>
      'To stop them, turn off notifications for AgentConnect in the system settings.';

  @override
  String get notificationsOffHint =>
      'To get them, allow notifications for AgentConnect in the system settings.';

  @override
  String get notificationsAllow => 'Allow Notifications';

  @override
  String get notificationsUnaskedHint =>
      'Allow them to hear when an agent replies to you or needs your approval.';

  @override
  String get notifyReplies => 'Replies';

  @override
  String get notifyRepliesHint =>
      'When an agent replies in a chat you started.';

  @override
  String get notifyApprovals => 'Approvals and changes';

  @override
  String get notifyApprovalsHint =>
      'When an agent needs your approval or wants to make a change.';

  @override
  String get notifyAllApprovals => 'Every approval I can answer';

  @override
  String get notifyAllApprovalsHint =>
      'By default only the person an approval is routed to is notified.';

  @override
  String get notifyRequests => 'Requests';

  @override
  String get notifyRequestsHint => 'Access requests agents send you';

  @override
  String get capRequestTitle => 'Access request';

  @override
  String get capRequestGone =>
      'This request is gone, or it isn\'t yours to see.';

  @override
  String get openSettings => 'Open Settings';

  @override
  String get about => 'About';

  @override
  String get version => 'Version';

  @override
  String get privacy => 'Privacy';

  @override
  String get support => 'Support';

  @override
  String get genericError => 'Something went wrong. Try again.';

  @override
  String get error403 => 'You don\'t have access to this.';

  @override
  String get error404 => 'This is no longer available.';

  @override
  String get you => 'You';

  @override
  String get thinkingLabel => 'Thinking';

  @override
  String get planLabel => 'Plan';

  @override
  String get approve => 'Approve';

  @override
  String get close => 'Close';

  @override
  String signedInAs(String name) {
    return '$name';
  }

  @override
  String approvalFrom(String agent, String title) {
    return '$agent · $title';
  }

  @override
  String get toolOutputLabel => 'Details';

  @override
  String get deny => 'Deny';

  @override
  String get signInIntro =>
      'Sign in with your AgentConnect account and choose an organization. You can add more organizations later.';

  @override
  String get signIn => 'Sign in';

  @override
  String get errNoOrg =>
      'Couldn\'t find the organization you chose. Try signing in again.';

  @override
  String get signingIn => 'Signing in…';

  @override
  String signInExpiredBody(String org) {
    return 'Your sign-in to $org expired or was removed in the web console. Sign in again to keep going.';
  }

  @override
  String get readOnlyGrant =>
      'View only. Answering requests and sending messages need write access. Sign in again and allow it.';

  @override
  String get addOrganization => 'Add organization';

  @override
  String get organizations => 'Organizations';

  @override
  String get signOut => 'Sign out';

  @override
  String signOutTitle(String org) {
    return 'Sign out of $org?';
  }

  @override
  String get signOutBody =>
      'You\'ll need to sign in again to use this organization on this device.';

  @override
  String get tabHome => 'Home';

  @override
  String get tabAgents => 'Agents';

  @override
  String get tabSessions => 'Sessions';

  @override
  String get tabInfra => 'Infra';

  @override
  String greetMorning(String name) {
    return 'Good morning, $name';
  }

  @override
  String greetAfternoon(String name) {
    return 'Good afternoon, $name';
  }

  @override
  String greetEvening(String name) {
    return 'Good evening, $name';
  }

  @override
  String get greetMorningPlain => 'Good morning';

  @override
  String get greetAfternoonPlain => 'Good afternoon';

  @override
  String get greetEveningPlain => 'Good evening';

  @override
  String get needsApproval => 'Needs your approval';

  @override
  String moreWaiting(int count) {
    return '+$count more waiting in Approvals';
  }

  @override
  String get all => 'All';

  @override
  String askAgent(String agent) {
    return 'Ask $agent anything…';
  }

  @override
  String askAgents(int count) {
    return 'Ask $count agents anything…';
  }

  @override
  String get addAgentToRoom => 'Add an agent';

  @override
  String removeAgentNamed(String agent) {
    return 'Remove $agent';
  }

  @override
  String roomCapNote(int count) {
    return 'Up to $count agents';
  }

  @override
  String get inRoom => 'In conversation';

  @override
  String get roomOfflineShort => 'Offline';

  @override
  String get roomUnsupportedShort =>
      'Its daemon doesn\'t support multi-agent conversations';

  @override
  String roomOffline(String agent) {
    return '$agent is offline, so it can\'t join a conversation with other agents.';
  }

  @override
  String roomUnsupported(String agent) {
    return '$agent\'s daemon doesn\'t support conversations with several agents yet.';
  }

  @override
  String get roomRefusedFallback =>
      'Couldn\'t start a conversation with these agents. Nothing was sent.';

  @override
  String startRoom(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Start chat with $count agents',
      one: 'Start chat',
    );
    return '$_temp0';
  }

  @override
  String get askAnyAgent => 'Ask an agent anything…';

  @override
  String get agentsOnline => 'Agents online';

  @override
  String get runningNow => 'Running now';

  @override
  String get daemonsUp => 'Daemons up';

  @override
  String get recentSessions => 'Recent sessions';

  @override
  String get recentMine => 'My chats';

  @override
  String get recentAll => 'All';

  @override
  String get noMyChats => 'No web chats you started yet';

  @override
  String get unread => 'Unread';

  @override
  String get infraSection => 'Infra';

  @override
  String get details => 'Details';

  @override
  String get moreActions => 'More';

  @override
  String get detailDuration => 'Duration';

  @override
  String get detailTokens => 'Tokens';

  @override
  String get detailCost => 'Cost';

  @override
  String get detailToolCalls => 'Tool calls';

  @override
  String get detailRunsOn => 'Runs on';

  @override
  String get detailDefaultModel => 'Default';

  @override
  String get detailTokenUsage => 'Token usage';

  @override
  String get detailInput => 'Input';

  @override
  String get detailOutput => 'Output';

  @override
  String get detailThought => 'Thought';

  @override
  String get detailCacheRead => 'Cache read';

  @override
  String get detailCacheWrite => 'Cache write';

  @override
  String get detailContext => 'Context';

  @override
  String get detailNone => 'This session hasn\'t reported any details yet.';

  @override
  String get stayedNotOnGroup => 'not on a group';

  @override
  String get stayedGroupSwitchOff => 'spreading off';

  @override
  String get stayedSharedSession => 'shared workspace';

  @override
  String get stayedNoCandidate => 'no member could run it';

  @override
  String get stayedCandidatesFull => 'every member full';

  @override
  String get stayedControlPlaneUnreachable => 'control plane unreachable';

  @override
  String get stayedHolderLeastLoaded => 'least loaded';

  @override
  String get contextWindow => 'Context window';

  @override
  String contextPercent(int percent, int left) {
    return '$percent% used ($left% left)';
  }

  @override
  String contextTokensOfSize(String used, String size) {
    return '$used / $size tokens used';
  }

  @override
  String get contextUsageUnavailable => 'Usage unavailable';

  @override
  String daemonsOffline(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count daemons offline',
      one: '1 daemon offline',
    );
    return '$_temp0';
  }

  @override
  String daemonsOfflineBody(int count, String names) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$names — their agents can\'t take sessions',
      one: '$names — its agents can\'t take sessions',
    );
    return '$_temp0';
  }

  @override
  String get switchAppearance => 'Switch appearance';

  @override
  String get approvalsTooltip => 'Approvals';

  @override
  String get accountMenu => 'Account and organizations';

  @override
  String get approvalsTitle => 'Approvals';

  @override
  String pendingCount(int count) {
    return 'Pending · $count';
  }

  @override
  String get decidedTab => 'Decided';

  @override
  String get approvalsIntro =>
      'Agents ask before a tool call their permission policy doesn\'t allow on its own. Only the agent\'s editors can answer.';

  @override
  String joinTitle(String name) {
    return '$name asks to join this conversation';
  }

  @override
  String get someone => 'Someone';

  @override
  String get joinPill => 'Join';

  @override
  String ago(String time) {
    return '$time ago';
  }

  @override
  String get justNow => 'just now';

  @override
  String get hide => 'Hide';

  @override
  String get allowed => 'Allowed';

  @override
  String decidedBy(String result, String name) {
    return '$result by $name';
  }

  @override
  String get openConversation => 'Open conversation';

  @override
  String get pendingEmptyTitle => 'No approvals waiting';

  @override
  String get pendingEmptyBody =>
      'When an agent needs your OK, it shows up here.';

  @override
  String get decidedEmptyTitle => 'Nothing decided yet';

  @override
  String get decidedEmptyBody =>
      'Requests you or others answered show up here.';

  @override
  String get agentsTitle => 'Agents';

  @override
  String get agentsFooter =>
      'Create and configure agents in the desktop console.';

  @override
  String chatWith(String agent) {
    return 'Chat with $agent';
  }

  @override
  String newChatWith(String agent) {
    return 'New chat with $agent';
  }

  @override
  String get fieldStatus => 'Status';

  @override
  String get fieldModel => 'Model';

  @override
  String get fieldRuntime => 'Runtime';

  @override
  String get fieldDaemon => 'Daemon';

  @override
  String get channels => 'Channels';

  @override
  String get webChat => 'Web chat';

  @override
  String get always => 'always';

  @override
  String get online => 'online';

  @override
  String get paused => 'paused';

  @override
  String get offline => 'offline';

  @override
  String get builtIn => 'Built-in';

  @override
  String get agentsErrorTitle => 'Couldn\'t load agents';

  @override
  String get noRecentSessions => 'No sessions yet';

  @override
  String get sessionsTitle => 'Sessions';

  @override
  String get sessionCoordinator => 'Coordinator';

  @override
  String get showSessionTasks => 'Show tasks';

  @override
  String get filterByAgent => 'Filter by agent';

  @override
  String get filterByIntegration => 'Filter by integration';

  @override
  String get filterByChannel => 'Filter by channel';

  @override
  String get filterByTrigger => 'Filter by trigger';

  @override
  String get allAgents => 'All agents';

  @override
  String get allIntegrations => 'All integrations';

  @override
  String get allChannels => 'All channels';

  @override
  String get allTriggers => 'All triggers';

  @override
  String get searchAgents => 'Filter agents…';

  @override
  String get searchIntegrations => 'Filter integrations…';

  @override
  String get searchChannels => 'Filter channels…';

  @override
  String get searchTriggers => 'Filter triggers…';

  @override
  String get filterGroupPeople => 'People';

  @override
  String get filterGroupSchedules => 'Schedules';

  @override
  String get filterGroupEvents => 'Events';

  @override
  String filterMe(String name) {
    return '$name (me)';
  }

  @override
  String get noMatches => 'No matches';

  @override
  String get sortBy => 'Sort by';

  @override
  String get sortLastSession => 'Last session';

  @override
  String get sortName => 'Name';

  @override
  String get sortStatus => 'Status';

  @override
  String get workspaceTitle => 'Workspace';

  @override
  String worktreeCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count worktrees',
      one: '1 worktree',
    );
    return '$_temp0';
  }

  @override
  String worktreeCountMore(int count) {
    return '$count+ worktrees';
  }

  @override
  String get workspaceCheckout => 'Workspace checkout';

  @override
  String get checkoutWorkspace => 'workspace';

  @override
  String get checkoutWorktree => 'worktree';

  @override
  String get agentWorkspace => 'Agent workspace';

  @override
  String get checkoutWorktreeLabel => 'Worktree';

  @override
  String get openSessionShort => 'Session';

  @override
  String get noWorktrees => 'No session worktrees yet.';

  @override
  String get workspaceReadOnly =>
      'Read-only on mobile. Edit, add or delete files from the desktop console.';

  @override
  String get worktreeAbsent =>
      'No checkout for this session: it may have been cleaned up, or this session may not have one of its own.';

  @override
  String worktreeAbsentOf(String repo) {
    return 'No checkout of $repo for this session: it may have been cleaned up, or this session may not have one for this repository.';
  }

  @override
  String get repoNotCheckedOut =>
      'Not checked out yet. The repository is checked out on the agent\'s next session.';

  @override
  String get workspaceNotCreated =>
      'The workspace has no files yet. The agent creates them as it works.';

  @override
  String get filterAgent => 'Agent';

  @override
  String get filterIntegration => 'Integration';

  @override
  String get filterChannel => 'Channel';

  @override
  String get filterTrigger => 'Trigger';

  @override
  String get clearAll => 'Clear all';

  @override
  String sessionCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sessions',
      one: '1 session',
    );
    return '$_temp0';
  }

  @override
  String get filtersErrorTitle => 'Couldn\'t load filters';

  @override
  String get filterSchedule => 'Schedule';

  @override
  String get filterWebhook => 'Webhook';

  @override
  String get filterMemory => 'Memory';

  @override
  String get filterMemoryDream => 'Memory dream';

  @override
  String get filterDm => 'DM';

  @override
  String get newChat => 'New chat';

  @override
  String get infraTitle => 'Infra';

  @override
  String onlineOf(int up, int total) {
    return '$up of $total online';
  }

  @override
  String get cloud => 'Cloud';

  @override
  String get managed => 'managed';

  @override
  String get selfHosted => 'Self-hosted';

  @override
  String daemonsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count daemons',
      one: '1 daemon',
    );
    return '$_temp0';
  }

  @override
  String get cloudPool => 'Cloud pool';

  @override
  String runningCount(int count) {
    return '$count running';
  }

  @override
  String cpu(int value) {
    return 'CPU $value%';
  }

  @override
  String get noSignal => 'no signal';

  @override
  String get infraForbidden => 'This sign-in can\'t view daemons.';

  @override
  String get infraErrorTitle => 'Couldn\'t load daemons';

  @override
  String get infraEmptyTitle => 'No daemons yet';

  @override
  String get infraEmptyBody => 'Add a daemon from the desktop console.';

  @override
  String get schedulesTitle => 'Schedules';

  @override
  String schedulesEnabledCount(int count) {
    return '$count enabled';
  }

  @override
  String get schedulesEmptyTitle => 'No schedules yet';

  @override
  String get schedulesEmptyBody =>
      'Add one from the desktop console to run an agent on a timer.';

  @override
  String get schedulesErrorTitle => 'Couldn\'t load schedules';

  @override
  String get schedulesForbidden => 'This sign-in can\'t view schedules.';

  @override
  String get schedulesNoUpcoming => 'No upcoming runs';

  @override
  String get scheduleEnabled => 'enabled';

  @override
  String get scheduleInvalid => 'invalid';

  @override
  String get scheduleInvalidBody =>
      'This cron expression can\'t be read, so the next run is unknown.';

  @override
  String get scheduleNoAgent => 'No agent';

  @override
  String get scheduleUnnamed => 'Unnamed schedule';

  @override
  String get scheduleRestricted =>
      'Only selected members can see this schedule';

  @override
  String get scheduleEveryHour => 'Every hour';

  @override
  String scheduleHourlyAt(String minute) {
    return 'Every hour at :$minute';
  }

  @override
  String scheduleDailyAt(String time) {
    return 'Every day at $time';
  }

  @override
  String scheduleWeekdaysAt(String time) {
    return 'Weekdays at $time';
  }

  @override
  String scheduleWeeklyAt(String day, String time) {
    return 'Every $day at $time';
  }

  @override
  String scheduleNext(String when) {
    return 'Next run $when';
  }

  @override
  String scheduleLastRan(String when) {
    return 'Last run $when';
  }

  @override
  String get scheduleNeverRan => 'Never run';

  @override
  String get scheduleWhenNow => 'now';

  @override
  String scheduleWhenMinutes(int count) {
    return 'in $count min';
  }

  @override
  String scheduleWhenToday(String time) {
    return 'Today $time';
  }

  @override
  String scheduleWhenTomorrow(String time) {
    return 'Tomorrow $time';
  }

  @override
  String get scheduleSwitch => 'Enabled';

  @override
  String get scheduleNextRun => 'Next run';

  @override
  String get scheduleLastRun => 'Last run';

  @override
  String get scheduleRunNow => 'Run now';

  @override
  String scheduleRunConfirmTitle(String name) {
    return 'Run “$name” now?';
  }

  @override
  String scheduleRunConfirmBody(String agent) {
    return '$agent starts a run of this schedule right away.';
  }

  @override
  String get scheduleRunRequested =>
      'Run requested. It shows under Recent runs once the daemon reports it.';

  @override
  String get scheduleTask => 'Task';

  @override
  String get scheduleConfiguration => 'Configuration';

  @override
  String get scheduleFieldAgent => 'Agent';

  @override
  String get scheduleFieldCron => 'Cron';

  @override
  String get scheduleFieldZone => 'Time zone';

  @override
  String get scheduleFieldPostTo => 'Post to';

  @override
  String get scheduleFieldVisibility => 'Visibility';

  @override
  String get scheduleFieldCreated => 'Created';

  @override
  String get scheduleFieldModified => 'Modified';

  @override
  String get schedulePostNowhere => 'Nowhere (stays in its session)';

  @override
  String get scheduleVisibilityEveryone => 'Everyone';

  @override
  String get scheduleVisibilitySelected => 'Selected members';

  @override
  String get scheduleRecentRuns => 'Recent runs';

  @override
  String scheduleRunsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count runs',
      one: '1 run',
    );
    return '$_temp0';
  }

  @override
  String get scheduleNoRuns =>
      'No runs yet. They appear here after the schedule fires.';

  @override
  String get scheduleRunsError => 'Couldn\'t load recent runs.';

  @override
  String get scheduleRunRunning => 'Running';

  @override
  String get scheduleRunSuccess => 'Success';

  @override
  String get scheduleRunFailed => 'Failed';

  @override
  String get scheduleOpenSession => 'Open session';

  @override
  String get scheduleNoSession => 'No session';

  @override
  String get scheduleSessionGone => 'That session is no longer available.';

  @override
  String get scheduleConsoleNote =>
      'Schedules are added, edited and deleted in the desktop console.';

  @override
  String get scheduleOrphanNote =>
      'Its agent was deleted. Give it another agent in the desktop console before turning it on.';

  @override
  String get scheduleViewOnly =>
      'You can view this schedule, but not change or run it.';

  @override
  String get stateRunning => 'running';

  @override
  String get stateIdle => 'idle';

  @override
  String get stateWaiting => 'waiting';

  @override
  String agentRanCommands(String agent, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'ran $count commands',
      one: 'ran 1 command',
    );
    return '$agent $_temp0';
  }

  @override
  String ranCommands(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ran $count commands',
      one: 'Ran 1 command',
    );
    return '$_temp0';
  }

  @override
  String messageAgents(int count) {
    return 'Message $count agents…';
  }

  @override
  String messageAgent(String agent) {
    return 'Message $agent…';
  }

  @override
  String get settingsAppearance => 'Appearance';

  @override
  String nodesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count nodes',
      one: '1 node',
    );
    return '$_temp0';
  }

  @override
  String repliesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count replies',
      one: '1 reply',
    );
    return '$_temp0';
  }

  @override
  String get taskRunning => 'Running';

  @override
  String get taskIdle => 'Idle';

  @override
  String get taskFailed => 'Failed';

  @override
  String get taskDone => 'Done';

  @override
  String startedAgo(String time) {
    return 'started $time';
  }

  @override
  String summaryAgo(String time) {
    return 'summary $time';
  }

  @override
  String get replyInTask => 'Reply in this task…';

  @override
  String get replyInTaskNote => 'Goes to this task only';

  @override
  String get workspaceTooltip => 'Tasks, files and changes';

  @override
  String get showSidePanel => 'Show side panel';

  @override
  String get hideSidePanel => 'Hide side panel';

  @override
  String get resizeSidePanel => 'Resize side panel';

  @override
  String get openTaskPage => 'Open the task\'s own page';

  @override
  String get openThreadWide => 'Open beside the panel';

  @override
  String get threadsSection => 'Threads';

  @override
  String threadReplies(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count replies',
      one: '1 reply',
    );
    return '$_temp0';
  }

  @override
  String get filterFiles => 'Find in opened folders';

  @override
  String get refreshFiles => 'Refresh files';

  @override
  String get sessionFiles => 'Session files';

  @override
  String get sessionFilesTitle =>
      'Files the agent made or that were sent to it in this session';

  @override
  String get sessionFilesEmpty => 'Nothing here yet';

  @override
  String get sessionFilesUnsupported =>
      'Update this agent\'s machine to browse session files.';

  @override
  String get sessionFilesOffline =>
      'Couldn\'t read session files. The agent\'s machine may be offline.';

  @override
  String get workspaceFiles => 'Workspace files';

  @override
  String get workspaceFilesTitle => 'The agent\'s workspace this session uses';

  @override
  String filterMatches(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count matches in the opened folders',
      one: '1 match in the opened folders',
      zero: 'No match in the opened folders',
    );
    return '$_temp0';
  }

  @override
  String get tabTasks => 'Tasks';

  @override
  String get tabFiles => 'Files';

  @override
  String get tabGit => 'Git';

  @override
  String get tabArtifacts => 'Artifacts';

  @override
  String artifactRevisionShort(int number) {
    return 'r$number';
  }

  @override
  String artifactRevisionLong(int number) {
    return 'Revision $number';
  }

  @override
  String artifactFileCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files',
      one: '1 file',
    );
    return '$_temp0';
  }

  @override
  String get artifactKindPage => 'Page';

  @override
  String get artifactKindDocument => 'Document';

  @override
  String get artifactKindSlides => 'Slides';

  @override
  String get artifactKindSpreadsheet => 'Spreadsheet';

  @override
  String get artifactKindImage => 'Image';

  @override
  String get artifactKindPdf => 'PDF';

  @override
  String get artifactKindCode => 'Code';

  @override
  String get artifactKindOther => 'File';

  @override
  String get artifactStateLatest => 'Latest revision';

  @override
  String artifactStateNewer(int number) {
    return 'Newer revision available (r$number)';
  }

  @override
  String get artifactStateAgedOut => 'This revision is no longer kept';

  @override
  String get artifactStateUnavailable =>
      'Unavailable. It may have been deleted, or you don\'t have access.';

  @override
  String get artifactStateNotEnabled =>
      'Artifacts are not enabled on this deployment.';

  @override
  String get artifactStateFailed =>
      'Couldn\'t check this artifact. Tap to open it.';

  @override
  String artifactCardLabel(String title) {
    return 'Artifact $title';
  }

  @override
  String get artifactOpen => 'Open';

  @override
  String get artifactDownload => 'Download';

  @override
  String get artifactDownloadInBrowser => 'Download in browser';

  @override
  String get artifactDownloading => 'Downloading…';

  @override
  String get artifactDownloadFailed => 'Download failed. Try again.';

  @override
  String artifactZipDownloading(int done, int total) {
    return 'Downloading $done of $total files';
  }

  @override
  String artifactZipZipping(int done, int total) {
    return 'Zipping $done of $total files';
  }

  @override
  String artifactZipBytes(String done, String total) {
    return '$done of $total';
  }

  @override
  String get artifactZipTooLargeTitle => 'Too large to download here';

  @override
  String artifactZipTooLargeBody(
    int files,
    String size,
    int maxFiles,
    String maxSize,
  ) {
    return 'This revision has $files files and $size. The app zips up to $maxFiles files and $maxSize. Download it in the browser instead.';
  }

  @override
  String get artifactZipMismatch =>
      'A file didn\'t match this revision, so nothing was saved. Try again.';

  @override
  String get artifactOpenInBrowser => 'Open in browser';

  @override
  String get artifactNoConsole =>
      'This server\'s console isn\'t known, so the link can\'t be made.';

  @override
  String get artifactRevisions => 'Revisions';

  @override
  String artifactRevisionMenu(int number) {
    return 'Revision $number, choose another';
  }

  @override
  String artifactRevisionGone(int missing, int number) {
    return 'Revision $missing is no longer kept, so the latest revision (r$number) is shown.';
  }

  @override
  String artifactNewerAvailable(int number) {
    return 'A newer revision (r$number) is available.';
  }

  @override
  String get artifactViewLatest => 'View latest';

  @override
  String artifactUpdatedTo(int number) {
    return 'Updated to r$number.';
  }

  @override
  String get artifactDismiss => 'Dismiss';

  @override
  String artifactUpdated(String time) {
    return 'Updated $time';
  }

  @override
  String get artifactAudiencePrivate => 'Private';

  @override
  String get artifactAudienceOrg => 'Organization';

  @override
  String get artifactAudienceExternal => 'External';

  @override
  String get artifactAudienceEditors => 'Agent editors';

  @override
  String get artifactUnavailableTitle => 'Artifact unavailable';

  @override
  String get artifactUnavailableBody =>
      'It may have been deleted, or you may not have access.';

  @override
  String get artifactNotEnabledTitle => 'Artifacts are not enabled';

  @override
  String get artifactNotEnabledBody =>
      'Artifacts are not enabled on this deployment, so this artifact can\'t be opened here.';

  @override
  String get artifactLoadFailed =>
      'This artifact couldn\'t be loaded. Try again later.';

  @override
  String get artifactPreviewFailed => 'This file couldn\'t be previewed';

  @override
  String get artifactNoPreview => 'No preview for this file type';

  @override
  String get artifactInBrowserTitle => 'Opens outside the app';

  @override
  String get artifactInBrowserBody =>
      'This build of the app shows pages in the browser and documents, slides and spreadsheets in the system preview.';

  @override
  String get artifactNotAppBoundBody =>
      'On iPhone and iPad, the app shows artifacts in place only from the servers it was built for. On this server, pages open in the browser and documents, slides and spreadsheets in the system preview.';

  @override
  String artifactTextTruncated(String size) {
    return 'Showing the first $size. Download the file to see all of it.';
  }

  @override
  String get artifactViewTable => 'Table';

  @override
  String get artifactViewSource => 'Source';

  @override
  String artifactTableRows(String shown) {
    return 'Showing the first $shown rows.';
  }

  @override
  String artifactTableColumns(String shown, String total) {
    return 'Showing the first $shown of $total columns.';
  }

  @override
  String get artifactTableMore => 'Download the file for the rest.';

  @override
  String get artifactTableEmpty => 'This sheet is empty.';

  @override
  String get artifactsEmptyTitle => 'No artifacts yet';

  @override
  String get artifactsEmptyBody =>
      'Pages, documents and files the agent publishes in this conversation show up here.';

  @override
  String get artifactsLoadFailed =>
      'Artifacts couldn\'t be loaded. Try again later.';

  @override
  String get artifactsMore => 'Show more';

  @override
  String get artifactOpenBeside => 'Open in conversation column';

  @override
  String artifactCellularTitle(String size) {
    return 'This file is $size';
  }

  @override
  String get artifactCellularBody =>
      'You\'re on a cellular network. Load it now, or wait for Wi-Fi.';

  @override
  String get artifactCellularLoad => 'Load';

  @override
  String artifactCellularDownloadTitle(String size) {
    return 'Download $size over cellular?';
  }

  @override
  String get artifactCellularDownloadBody =>
      'You\'re on a cellular network. You can turn this question off in Settings.';

  @override
  String get artifactHostConsoleTitle => 'Opens in the browser';

  @override
  String get artifactHostConsoleBody =>
      'This deployment\'s console can\'t show pages, documents and spreadsheets in the app yet. Open it in the browser.';

  @override
  String get artifactHostEntryFailed =>
      'This artifact couldn\'t be loaded here. Open it in the browser, or download it.';

  @override
  String get artifactHostEntryOnly =>
      'Only the first page of this site shows here: the web view on this device can\'t load the rest. Open it in the browser to see all of it.';

  @override
  String get artifactHostTooLarge => 'This file is too large to preview here.';

  @override
  String get artifactHostCrashedTitle => 'This page stopped working';

  @override
  String get artifactHostCrashedBody =>
      'It may have needed more memory than the app could give it. Reload it, or open it in the browser.';

  @override
  String get artifactHostOutdatedTitle => 'Update Android System WebView';

  @override
  String get artifactHostOutdatedBody =>
      'The web view on this device is too old to show artifacts safely in the app. Update Android System WebView from Google Play, or open it in the browser.';

  @override
  String get artifactHostFailedBody =>
      'Check your connection and try again, or open it in the browser.';

  @override
  String get artifactSystemPreview => 'Open in system preview';

  @override
  String get artifactOpenWith => 'Open with another app';

  @override
  String get artifactOpenWithTitle => 'Open with another app?';

  @override
  String get artifactOpenWithBody =>
      'The app you pick gets a copy of this file. AgentConnect can\'t take it back or control what that app does with it.';

  @override
  String get artifactOpenWithConfirm => 'Choose app';

  @override
  String get artifactOpenWithFailed => 'No app on this device opened the file.';

  @override
  String get settingsArtifacts => 'Artifacts';

  @override
  String get settingsAskOnCellular => 'Ask before large files on cellular';

  @override
  String get settingsAskOnCellularFooter =>
      'Artifact files of 20 MB or more ask first before they load or download over a cellular network.';

  @override
  String get settingsSavedArtifacts => 'Saved artifacts';

  @override
  String get settingsSavedArtifactsClear => 'Clear';

  @override
  String settingsSavedArtifactsFooter(String size) {
    return 'Artifacts you open are kept on this device, up to $size, so Markdown, images, code, tables and PDFs open without a connection. Signing out of an organization removes its copies.';
  }

  @override
  String get artifactOfflineNote => 'Offline — showing a saved copy.';

  @override
  String get artifactOfflineTitle => 'You\'re offline';

  @override
  String get artifactOfflineWebBody =>
      'Pages, documents, slides and spreadsheets need a connection. Saved Markdown, images, code, tables and PDFs open offline.';

  @override
  String get threadedTasks => 'Threaded tasks';

  @override
  String get noTasksTitle => 'No tasks yet';

  @override
  String get noTasksBody => 'Tasks this conversation starts show up here.';

  @override
  String get folderEmpty => 'This folder is empty';

  @override
  String get fileMissing => 'This file isn\'t there anymore.';

  @override
  String get binaryFile => 'This file can\'t be shown here.';

  @override
  String get fileTruncated => 'Showing the first part of this file.';

  @override
  String get workspaceOffline =>
      'The agent\'s daemon is offline. Try again in a moment.';

  @override
  String get workspaceUnavailable =>
      'This agent\'s workspace can\'t be read here.';

  @override
  String get fieldBranch => 'Branch';

  @override
  String get fieldBase => 'Base';

  @override
  String get changes => 'Changes';

  @override
  String get noChanges => 'No changes';

  @override
  String get notARepo => 'This workspace is not a git repository.';

  @override
  String get commitMessage => 'Commit message';

  @override
  String commitFiles(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Commit $count files',
      one: 'Commit 1 file',
    );
    return '$_temp0';
  }

  @override
  String committed(String sha) {
    return 'Committed $sha';
  }

  @override
  String commitFailed(String reason) {
    return 'Couldn\'t commit ($reason).';
  }

  @override
  String get agentBusy =>
      'The agent is busy in its workspace. Try again when it is done.';

  @override
  String get runSettings => 'Run settings';

  @override
  String get effort => 'Effort';

  @override
  String get permission => 'Permission';

  @override
  String get runSettingsFooter =>
      'Applies from the next turn of this session. Requests the mode still asks about land in Approvals.';

  @override
  String get runSettingsWaiting =>
      'Options appear once this session reports them. Send a message or try again in a moment.';

  @override
  String get permManual => 'Manual';

  @override
  String get permManualBody => 'Asks before edits and commands.';

  @override
  String get permAcceptEdits => 'Accept edits';

  @override
  String get permAcceptEditsBody => 'Edits files freely; asks before commands.';

  @override
  String get permPlan => 'Plan';

  @override
  String get permPlanBody => 'Reads and plans; changes nothing.';

  @override
  String get permAuto => 'Auto';

  @override
  String get permAutoBody => 'Safe actions run; risky ones ask.';

  @override
  String get permBypass => 'Bypass permissions';

  @override
  String get permBypassBody => 'Runs everything without asking.';

  @override
  String get effortLow => 'Low';

  @override
  String get effortMedium => 'Medium';

  @override
  String get effortHigh => 'High';

  @override
  String get runSettingsTooltip => 'Model, effort and permission';

  @override
  String get workspaceRoot => 'Workspace';

  @override
  String folderItems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items',
      one: '1 item',
    );
    return '$_temp0';
  }

  @override
  String fileLines(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count lines',
      one: '1 line',
    );
    return '$_temp0';
  }

  @override
  String fileFirstLines(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'first $count lines',
      one: 'first line',
    );
    return '$_temp0';
  }

  @override
  String pdfPages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pages',
      one: '1 page',
    );
    return '$_temp0';
  }

  @override
  String get filePreview => 'Preview';

  @override
  String get fileSource => 'Code';

  @override
  String get fileEmpty => 'This file is empty.';

  @override
  String get pathIsFolder => 'This path is a folder.';

  @override
  String get loadMore => 'Load more';

  @override
  String get wrapLines => 'Wrap lines';

  @override
  String get copyContents => 'Copy contents';

  @override
  String get copied => 'Copied';

  @override
  String previewTooLarge(String size) {
    return 'Too large to preview here ($size).';
  }

  @override
  String get previewFailed => 'This file couldn\'t be previewed.';

  @override
  String get previewNeedsUpdate =>
      'This agent\'s daemon is too old to send files for preview.';

  @override
  String get gitModified => 'Modified';

  @override
  String get gitAdded => 'Added';

  @override
  String get gitDeleted => 'Deleted';

  @override
  String get gitRenamed => 'Renamed';

  @override
  String get folderHasChanges => 'Has changes';

  @override
  String get useSuggestion => 'Use as draft';

  @override
  String get fastOn => 'On';

  @override
  String get fastOff => 'Off';

  @override
  String get cmdStop => 'Stop the running turn';

  @override
  String get cmdModel => 'Change the model';

  @override
  String get cmdEffort => 'Change the effort';

  @override
  String get cmdPermission => 'Change the approval mode';

  @override
  String get cmdFast => 'Turn fast mode on or off';

  @override
  String commandUnavailable(String command) {
    return '/$command isn\'t available here right now.';
  }

  @override
  String fillCrumb(String computer) {
    return 'FILL FORM · $computer';
  }

  @override
  String fillFrame(String origin) {
    return 'Form in a frame from $origin';
  }

  @override
  String get fillRequired => 'required';

  @override
  String get fillAction => 'Fill';

  @override
  String get fillShow => 'Show';

  @override
  String get fillHide => 'Hide';

  @override
  String get fillPrivacyNote =>
      'These values go to the website on the computer, never to the agent.';

  @override
  String get fillUnmaskedNote =>
      'These values go to the website on the computer, never to the agent. The website may show a field as you typed it, so later screenshots can include it.';

  @override
  String get fillNotAccepted => 'This answer was not accepted.';

  @override
  String get fillNotConnected =>
      'Not connected to this conversation. Your input is kept; try again.';

  @override
  String get fillOutcomeSending => 'Sent to the website…';

  @override
  String get fillOutcomeFilled => 'Filled.';

  @override
  String get fillOutcomePartial => 'Partly filled.';

  @override
  String get fillOutcomeFailed => 'Not filled.';

  @override
  String get fillOutcomeUncertain =>
      'It\'s unclear whether the form was filled.';

  @override
  String get fillOutcomeTargetChanged =>
      'The page changed before filling; nothing was written.';

  @override
  String get fillOutcomeUnsupported => 'This computer couldn\'t fill the form.';

  @override
  String get fillOutcomeCancelled => 'Cancelled; nothing was filled.';

  @override
  String get fillOutcomeExpired => 'Expired; nothing was filled.';

  @override
  String get elicitCrumb => 'QUESTION';

  @override
  String elicitProgress(int answered, int total) {
    return '$answered/$total answered';
  }

  @override
  String get elicitDeclineNoAnswer => 'Decline without answering';

  @override
  String get elicitDismiss => 'Dismiss';

  @override
  String get elicitDecline => 'Decline';

  @override
  String get elicitSubmit => 'Submit';

  @override
  String get elicitSubmitAnswers => 'Submit answers';

  @override
  String get elicitConfirm => 'Confirm';

  @override
  String get elicitOpenLink => 'Open link';

  @override
  String get elicitRefuseNoOpen => 'Refuse without opening';

  @override
  String get elicitOpensBrowser => 'Opens in your browser';

  @override
  String get elicitOptionalNote => 'Optional answers left blank are not sent';

  @override
  String get elicitYourAnswer => 'Your answer';

  @override
  String get elicitOther => 'Other…';

  @override
  String get elicitRequired => 'required';

  @override
  String get elicitOptional => 'optional';

  @override
  String get elicitSent => 'Sent. Waiting for the agent…';

  @override
  String get elicitAnswerAgain => 'Answer again';

  @override
  String get elicitNotConnected =>
      'Not connected to this conversation; nothing was sent. Try again.';

  @override
  String get elicitUnanswerable =>
      'This question can\'t be answered in this app. Answer it in the web console, or dismiss it.';

  @override
  String get elicitAnswered => 'Answered';

  @override
  String get elicitDismissed => 'Dismissed';

  @override
  String get elicitCancelled => 'Cancelled';

  @override
  String get elicitCompleted => 'Completed';

  @override
  String get elicitUnrenderable => 'Couldn\'t be answered here';

  @override
  String get elicitUnanswered => 'Not answered';

  @override
  String get elicitWarnHttp =>
      'Not encrypted (http): anything you type on that page can be read in transit.';

  @override
  String elicitWarnUserinfo(String host) {
    return 'This link goes to $host. The text before the @ is not the destination.';
  }

  @override
  String get elicitWarnLookalike =>
      'This host is not plain ASCII, which can disguise a lookalike domain.';

  @override
  String get elicitNoteNumber => 'Enter a number';

  @override
  String get elicitNoteWhole => 'Enter a whole number';

  @override
  String elicitNoteMin(String value) {
    return 'Enter $value or more';
  }

  @override
  String elicitNoteMax(String value) {
    return 'Enter $value or less';
  }

  @override
  String elicitNoteMinLength(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Enter at least $count characters',
      one: 'Enter at least 1 character',
    );
    return '$_temp0';
  }

  @override
  String elicitNoteMaxLength(int count) {
    return 'Enter at most $count characters';
  }

  @override
  String get elicitNoteAnswer => 'Enter an answer';

  @override
  String get elicitNoteEmail => 'Enter an email address';

  @override
  String get elicitNoteUri => 'Enter a URL, including its scheme';

  @override
  String get elicitNoteDate => 'Enter a date as YYYY-MM-DD';

  @override
  String get elicitNoteDateTime =>
      'Enter a date and time, e.g. 2025-01-31T09:00:00Z';

  @override
  String elicitNotePattern(String pattern) {
    return 'Match $pattern';
  }

  @override
  String get elicitNoteCannot => 'This field cannot be answered here';

  @override
  String get elicitNoteChooseOne => 'Choose one';

  @override
  String elicitSelectExactly(int count) {
    return 'Select exactly $count';
  }

  @override
  String elicitSelectRange(int min, int max) {
    return 'Select $min–$max';
  }

  @override
  String elicitSelectAtLeast(int count) {
    return 'Select at least $count';
  }

  @override
  String elicitSelectUpTo(int count) {
    return 'Select up to $count';
  }

  @override
  String get elicitSelectAny => 'Select any that apply';

  @override
  String get mcpApprovalRequired => 'APPROVAL REQUIRED';

  @override
  String get mcpDescription =>
      'The agent requested this change. Only your approval can execute it.';

  @override
  String get mcpApprove => 'Approve and run';

  @override
  String get mcpApproving => 'Approving…';

  @override
  String get mcpDenying => 'Denying…';

  @override
  String get mcpCheckStatus => 'Check status';

  @override
  String get mcpChecking => 'Checking…';

  @override
  String get mcpDismiss => 'Dismiss';

  @override
  String get mcpOutcomeAwaiting => 'Awaiting confirmation';

  @override
  String get mcpOutcomeExecuting => 'Executing…';

  @override
  String get mcpOutcomeCompleted => 'Completed';

  @override
  String get mcpOutcomeFailed => 'Failed';

  @override
  String get mcpOutcomeAmbiguous => 'Outcome uncertain';

  @override
  String get mcpOutcomeStale => 'Expired';

  @override
  String get mcpOutcomeUnknown => 'Outcome unknown';

  @override
  String get mcpNoteLost =>
      'The decision response was lost. Check the status to verify whether the operation ran.';

  @override
  String get mcpNoteAmbiguous =>
      'The operation may or may not have run. Verify the result manually before retrying it.';

  @override
  String get mcpNoteExecuting =>
      'The operation is still running. Check the status again for its final result.';

  @override
  String get mcpNoteStale =>
      'The confirmation expired or was superseded before it could run.';

  @override
  String get mcpErrorNotApplied => 'The decision was not applied. Try again.';

  @override
  String get mcpErrorResponseLost =>
      'The decision response was lost. Check the operation status to verify the outcome.';

  @override
  String get mcpErrorCheckFailed => 'Could not check the operation status.';

  @override
  String get capCrumb => 'CAPABILITY REQUEST';

  @override
  String get capWaiting => 'Waiting for someone to act';

  @override
  String capExpires(String time) {
    return 'Expires $time';
  }

  @override
  String capCompletedBy(String name) {
    return 'Completed by $name';
  }

  @override
  String get capCompleted => 'Completed';

  @override
  String capDeclinedBy(String name) {
    return 'Declined by $name';
  }

  @override
  String get capDeclined => 'Declined';

  @override
  String get capExpired => 'Expired: nobody acted on it in 7 days';

  @override
  String get capWithdrawn => 'Withdrawn by the agent';

  @override
  String capOutcome(String outcome) {
    return 'What changed: $outcome';
  }

  @override
  String capNote(String note) {
    return 'Their note: $note';
  }

  @override
  String get capYouCan =>
      'You can make this change, or decline it, in the web console.';

  @override
  String get capYouCanDecline => 'You can decline it in the web console.';

  @override
  String capWhoCan(String names) {
    return 'People who can: $names';
  }

  @override
  String get capNobodyCan =>
      'Nobody in this organization can make it right now.';

  @override
  String get capStatusUnavailable =>
      'Couldn\'t load where this request stands.';

  @override
  String get assistantWaiting => 'Waiting for you';

  @override
  String get assistantMore => 'Only the most recent are shown.';

  @override
  String get draftKind => 'Draft';

  @override
  String get draftKindTask => 'Suggested task';

  @override
  String get draftKindFollowUp => 'Suggested follow-up';

  @override
  String get draftExternal => 'External';

  @override
  String draftTo(String target) {
    return 'Message to $target';
  }

  @override
  String get draftInThread => 'in a thread';

  @override
  String draftDmWith(String name) {
    return 'DM with $name';
  }

  @override
  String draftApproves(String name) {
    return '$name approves';
  }

  @override
  String get draftInConversationApproves =>
      'Anyone who may continue the conversation approves';

  @override
  String get draftNoApprover => 'No one can approve it';

  @override
  String draftExpires(String time) {
    return 'Expires $time';
  }

  @override
  String get draftDiscard => 'Discard';

  @override
  String get draftDismiss => 'Dismiss';

  @override
  String get draftApproveTitle => 'Post this message?';

  @override
  String draftApproveBody(String target) {
    return 'It goes to $target now, exactly as written.';
  }

  @override
  String get draftDiscardTitle => 'Discard this draft?';

  @override
  String get draftDiscardBody => 'Nothing is posted.';

  @override
  String get proposalApproveTitle => 'Run this now?';

  @override
  String proposalApproveBody(String place) {
    return 'It runs as a task and reports back in $place.';
  }

  @override
  String get proposalTakeTitle => 'Take this follow-up?';

  @override
  String proposalTakeBody(String place) {
    return 'It is followed up for you in $place, and nothing else runs.';
  }

  @override
  String get proposalDenyTitle => 'Deny this proposal?';

  @override
  String get proposalDenyBody => 'Nothing is run.';

  @override
  String proposalWhy(String why) {
    return 'Why: $why';
  }

  @override
  String proposalItem(String title) {
    return 'For $title';
  }

  @override
  String get followUpTakes => 'Takes this follow-up';

  @override
  String followUpFirstCheck(String time) {
    return 'First check $time';
  }

  @override
  String get followUpNoCheck => 'No check until it is messaged';

  @override
  String followUpWatches(String url) {
    return 'Watches $url';
  }

  @override
  String get draftOutSucceeded => 'Posted.';

  @override
  String get draftOutDenied => 'Discarded. Nothing was posted.';

  @override
  String draftOutFailed(String reason) {
    return 'Couldn\'t post: $reason. Nothing was sent.';
  }

  @override
  String get draftOutUnknownReason => 'unknown error';

  @override
  String get draftOutUnknown =>
      'Not sure this went through. Check the conversation; it won\'t be posted again.';

  @override
  String get draftOutExpired => 'Expired. Nothing was posted.';

  @override
  String get draftOutDecided => 'Already decided.';

  @override
  String get draftOutGone => 'No longer waiting for approval.';

  @override
  String get draftOutUnconfirmedWaiting =>
      'Couldn\'t confirm the decision. It is still waiting for approval.';

  @override
  String get draftOutUnconfirmedGone =>
      'Couldn\'t confirm the decision, and it is no longer waiting. Check the destination; it may have been posted.';

  @override
  String proposalOutExecuting(String place) {
    return 'Approved. It runs as a task and reports back in $place.';
  }

  @override
  String proposalOutSucceeded(String place) {
    return 'Approved. It ran and reported back in $place.';
  }

  @override
  String get proposalOutDenied => 'Denied. Nothing was run.';

  @override
  String proposalOutFailed(String reason) {
    return 'Couldn\'t run: $reason. Nothing was run.';
  }

  @override
  String proposalOutUnknown(String place) {
    return 'Not sure this went through. Check $place; it won\'t be run again.';
  }

  @override
  String get proposalOutExpired => 'Expired. Nothing was run.';

  @override
  String proposalOutUnconfirmedGone(String place) {
    return 'Couldn\'t confirm the decision, and it is no longer waiting. Check $place; it may have started.';
  }

  @override
  String proposalOutTaken(String place) {
    return 'Approved. The follow-up was taken; it reports back in $place.';
  }

  @override
  String proposalOutNotTaken(String reason) {
    return 'Couldn\'t take the follow-up: $reason.';
  }

  @override
  String get proposalOutDeniedFollowUp => 'Denied. No follow-up was taken.';

  @override
  String get draftBusy =>
      'The agent already runs as many tasks as it may. The proposal is still waiting.';

  @override
  String get draftDecideFailed => 'Couldn\'t decide. Try again.';

  @override
  String get draftUpgradeDaemon =>
      'Upgrade this agent\'s daemon to decide drafts here.';

  @override
  String get attach => 'Attach';

  @override
  String get attachPhotos => 'Photo library';

  @override
  String get attachCamera => 'Take photo';

  @override
  String get attachFiles => 'Files';

  @override
  String get attachOneImageNote =>
      'This conversation takes one image per message. Files aren\'t supported here.';

  @override
  String get attachPickFailed => 'Couldn\'t open that.';

  @override
  String attachLimit(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count attachments',
      one: '1 attachment',
    );
    return 'Up to $_temp0 per message.';
  }

  @override
  String get attachTooLarge => 'Too large to send';

  @override
  String get attachUploading => 'Uploading…';

  @override
  String get attachUnreadable => 'Couldn\'t read image';

  @override
  String get attachUploadsUnavailable => 'Uploads unavailable';

  @override
  String get attachDaemonTooOld => 'Agent\'s daemon too old';

  @override
  String get attachNetwork => 'No connection';

  @override
  String get attachFailed => 'Upload failed';

  @override
  String get attachNeedsRelay =>
      'Files with previews need an updated chat relay. Remove the images or try later.';

  @override
  String get retry => 'Retry';

  @override
  String get approvalPending => 'Pending approval';

  @override
  String get approvalRevoked => 'Revoked';

  @override
  String get approvalApproved => 'Approved';

  @override
  String get approvalLabel => 'Approval';

  @override
  String get approvalSource => 'Source';

  @override
  String get approvalSourceOwner => 'An owner';

  @override
  String get approvalSourceSystem => 'System (managed daemon)';

  @override
  String get approvalSourceLegacy => 'Approved before approval was required';

  @override
  String get approvalChanged => 'Changed';

  @override
  String get approvalChangedBy => 'Changed by';

  @override
  String get approvalByYou => 'You';

  @override
  String get approvalPendingBody =>
      'This daemon won\'t run the organization\'s agents or get their data or credentials until an organization owner approves it.';

  @override
  String get approvalRevokedBody =>
      'An owner revoked this daemon. It won\'t run the organization\'s agents or get their data or credentials until an owner approves it again.';

  @override
  String get approvalOwnerHint =>
      'As an owner, you can approve it in the web console.';

  @override
  String get openInConsole => 'Open in console';

  @override
  String get daemonStatus => 'Status';

  @override
  String get daemonHost => 'Host';

  @override
  String get daemonVersion => 'Version';

  @override
  String get copyText => 'Copy text';

  @override
  String get shareMessage => 'Share link to message';

  @override
  String get shareSession => 'Share';

  @override
  String get copyLink => 'Copy link';

  @override
  String get shareVia => 'Share…';

  @override
  String shareTitle(String title) {
    return 'Share “$title”';
  }

  @override
  String get whoCanSee => 'Who can see it';

  @override
  String get headerPeople => 'People in this session';

  @override
  String get headerAgents => 'Agents';

  @override
  String conversationAgentsLabel(int count, String names) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Agents: $names',
      one: 'Agent: $names',
    );
    return '$_temp0';
  }

  @override
  String recordUnavailable(String agent) {
    return '$agent\'s record can\'t be read right now.';
  }

  @override
  String get focusedAgent => 'Shown now';

  @override
  String viewingRecordOf(String agent) {
    return 'Viewing $agent\'s record, with its tool steps';
  }

  @override
  String get headerPeopleSection => 'People';

  @override
  String openAgentNamed(String agent) {
    return 'Open $agent';
  }

  @override
  String requestsWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count requests waiting for you',
      one: '1 request waiting for you',
    );
    return '$_temp0';
  }

  @override
  String get approvalRequests => 'Approval requests';

  @override
  String openPlaceIn(String place, String platform) {
    return 'Open $place in $platform';
  }

  @override
  String get coordinatorTip => 'Coordinator: delegates work to threaded tasks';

  @override
  String taskOfOpen(String title) {
    return 'Open the conversation this task belongs to: $title';
  }

  @override
  String get stopTask => 'Stop';

  @override
  String get stopTaskTitle => 'Stop this task?';

  @override
  String get stopTaskBody =>
      'This interrupts what the task is doing now. It doesn\'t undo anything it already did.';

  @override
  String get visibilityEveryone => 'Everyone';

  @override
  String get visibilityEveryoneBody =>
      'Everyone in your organization can see this session.';

  @override
  String get visibilityPrivate => 'Private';

  @override
  String get visibilityPrivateBody => 'Only you can see this session.';

  @override
  String get visibilityEditors => 'People who can edit this agent';

  @override
  String get visibilityEditorsBody =>
      'Only people who can edit this agent can see this session.';

  @override
  String visibilityPrivateSharedOwnerBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'the $count members',
      one: 'the member',
    );
    return 'Only you and $_temp0 you shared it with can see this session.';
  }

  @override
  String get visibilityPrivateSharedBody =>
      'Only its owner and the members it\'s shared with can see this session.';

  @override
  String get visibilitySchedule => 'People who can see this schedule';

  @override
  String get visibilityScheduleBody =>
      'Only people who can see this schedule can see this session.';

  @override
  String get visibilityOwners => 'Organization owners';

  @override
  String get visibilityOwnersBody =>
      'Only organization owners can see this session.';

  @override
  String get sessionSharePeople => 'People with access';

  @override
  String get sessionShareOwner => 'Owner';

  @override
  String sessionShareYou(String name) {
    return '$name (you)';
  }

  @override
  String visibilityExternal(String provider) {
    return '$provider members';
  }

  @override
  String get visibilityRepo =>
      'Anyone who can access the repository can see this session.';

  @override
  String get visibilityChannel =>
      'Anyone who can access the channel can see this session.';

  @override
  String get visibilityConversation =>
      'Anyone who can access the conversation can see this session.';

  @override
  String visibilityUnverified(String provider) {
    return 'Couldn’t verify $provider access, so this session stays hidden.';
  }

  @override
  String get visibilityWaiting =>
      'Waiting for the agent\'s machine to confirm the change';

  @override
  String get visibilityChangeFailed =>
      'Couldn\'t change who can see it. Try again.';

  @override
  String get makePrivateTitle => 'Make this session private?';

  @override
  String get makePrivate => 'Make private';

  @override
  String get makePrivateNativeMemory =>
      'Making this session private hides the transcript from other members right away. It doesn’t affect agent memory, since this runtime’s built-in memory has no per-session controls. Things the agent learns here may still appear in other sessions.';

  @override
  String get makePrivateManagedMemory =>
      'Making this session private hides the transcript immediately and stops it from updating shared agent memory once the agent\'s machine confirms. Anything the agent already learned while it was visible to everyone stays in memory.';

  @override
  String get makePrivateNativeMemoryShared =>
      'Making this session private hides the transcript right away from other members, except the people it\'s shared with, who keep access. It doesn’t affect agent memory, since this runtime’s built-in memory has no per-session controls. Things the agent learns here may still appear in other sessions.';

  @override
  String get makePrivateManagedMemoryShared =>
      'Making this session private hides the transcript immediately from everyone except the people it\'s shared with, who keep access, and stops it from updating shared agent memory once the agent\'s machine confirms. Anything the agent already learned while it was visible to everyone stays in memory.';

  @override
  String get audiencePrivate =>
      'Only you (and people you add) can open this link.';

  @override
  String audienceOrg(String org) {
    return 'Anyone in $org can open this link.';
  }

  @override
  String get audienceExternal =>
      'People in this conversation\'s channel can open this link.';

  @override
  String get linkNotFoundTitle => 'Can\'t open this link';

  @override
  String get linkNotFoundBody =>
      'The conversation doesn\'t exist, or this sign-in can\'t see it.';

  @override
  String get replyInThread => 'Reply in thread';

  @override
  String get replyInThreadHint => 'Reply in thread…';

  @override
  String get replyInThreadNote => 'Goes to the coordinator in this thread';

  @override
  String get slackCoordinatorReplyNote =>
      'Posts to Slack and continues the coordinator';

  @override
  String get threadTitle => 'Thread';

  @override
  String get taskThread => 'Task';

  @override
  String get taskStarting => 'Starting';

  @override
  String get threadNotReadable =>
      'Only people who can view this task can read its thread.';

  @override
  String get threadMissing => 'This thread isn\'t there anymore.';

  @override
  String repliedToThread(String title) {
    return 'Replied to a thread: $title';
  }

  @override
  String inThread(String excerpt) {
    return 'In thread: $excerpt';
  }

  @override
  String lastReplyAgo(String time) {
    return 'last reply $time';
  }

  @override
  String get menuBarSignedOut => 'Not signed in';

  @override
  String get menuBarAllQuiet => 'All quiet';

  @override
  String menuBarNeedYou(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count need you',
      one: '1 needs you',
    );
    return '$_temp0';
  }

  @override
  String menuBarRunning(int count) {
    return '$count running';
  }

  @override
  String get menuBarNeedsTitle => 'Needs you';

  @override
  String get menuBarNeedsEmpty => 'Nothing needs you';

  @override
  String menuBarNeedsMore(int count) {
    return '$count more in AgentConnect…';
  }

  @override
  String menuBarApprovalRow(String agent) {
    return '$agent needs approval';
  }

  @override
  String menuBarWaitingRow(String agent) {
    return '$agent is waiting for you';
  }

  @override
  String menuBarAgentsMore(int count) {
    return '$count more…';
  }

  @override
  String get menuBarWorking => 'working';

  @override
  String get menuBarOpen => 'Open AgentConnect';

  @override
  String get menuBarQuit => 'Quit AgentConnect';

  @override
  String noticeWaitingTitle(String agent) {
    return '$agent is waiting for you';
  }

  @override
  String noticeApprovalTitle(String agent) {
    return '$agent needs your approval';
  }

  @override
  String noticeFinishedTitle(String agent) {
    return '$agent replied';
  }

  @override
  String noticeOfflineTitle(String agent) {
    return '$agent went offline';
  }

  @override
  String get noticeOfflineBody =>
      'It can\'t take new work until its machine is back.';

  @override
  String get desktopSelectAgent => 'Select an agent';

  @override
  String get desktopSelectAgentBody =>
      'Choose an agent to see its status, channels and recent sessions.';

  @override
  String get macAlertsFooter =>
      'A notification when an agent replies in a web chat you started (it turns unread), a conversation starts waiting for you, an approval request arrives, or an agent goes offline. It names the agent and the conversation, never message text. AgentConnect keeps watching from the menu bar after you close the window.';

  @override
  String get macOpenSystemSettings => 'Open System Settings';

  @override
  String get menuSettings => 'Settings…';

  @override
  String get menuFile => 'File';

  @override
  String get menuNewChat => 'New Chat';

  @override
  String get menuCloseWindow => 'Close Window';

  @override
  String get menuEdit => 'Edit';

  @override
  String get menuUndo => 'Undo';

  @override
  String get menuRedo => 'Redo';

  @override
  String get menuCut => 'Cut';

  @override
  String get menuCopy => 'Copy';

  @override
  String get menuPaste => 'Paste';

  @override
  String get menuSelectAll => 'Select All';

  @override
  String get menuView => 'View';

  @override
  String get menuBack => 'Back';

  @override
  String get menuSwitchAppearance => 'Switch Appearance';

  @override
  String get menuWindow => 'Window';

  @override
  String get macAlertsUnsignedTitle => 'macOS didn\'t allow notifications';

  @override
  String get macAlertsUnsignedBody =>
      'It refused without asking you. Bring AgentConnect to the front and try again. If it keeps happening, this copy of the app may not be one macOS can identify (an unsigned build).';

  @override
  String get signInWithBrowser => 'Sign in with browser';

  @override
  String get signInWithQr => 'Sign in with QR code';

  @override
  String get qrScanTitle => 'Scan sign-in code';

  @override
  String get qrScanHint =>
      'On your computer, open Profile → Devices → Add device and point the camera at the code.';

  @override
  String get qrTorchOn => 'Turn on the flashlight';

  @override
  String get qrTorchOff => 'Turn off the flashlight';

  @override
  String get qrCameraDenied =>
      'Allow camera access in Settings, or sign in with the browser';

  @override
  String get qrCameraUnavailable =>
      'The camera can\'t be used right now. Sign in with the browser instead.';

  @override
  String qrServerTitle(String host) {
    return 'Sign in to the server at $host?';
  }

  @override
  String get qrServerBody =>
      'Continue only if your organization runs AgentConnect there.';

  @override
  String get qrContinue => 'Continue';

  @override
  String qrConnecting(String host) {
    return 'Connecting to $host…';
  }

  @override
  String get qrConfirmTitle => 'Confirm on your computer';

  @override
  String qrConfirmBody(String device) {
    return 'Your computer asks whether $device may sign in. Choose Sign in there.';
  }

  @override
  String qrConfirmMatch(String device) {
    return 'Your computer asks whether $device may sign in. Pick this number there:';
  }

  @override
  String qrMatchNumberLabel(String number) {
    return 'Number to pick on your computer: $number';
  }

  @override
  String get qrThisDevice => 'this phone';

  @override
  String qrReviewTitle(String org) {
    return 'Signed in to $org';
  }

  @override
  String qrReviewAs(String name) {
    return 'as $name';
  }

  @override
  String qrReviewServer(String host) {
    return 'on $host';
  }

  @override
  String get qrReviewViewOnly => 'View only: this sign-in can\'t make changes.';

  @override
  String get qrReviewHint =>
      'If this isn\'t your account or organization, cancel and the sign-in is removed.';

  @override
  String qrOpenOrg(String org) {
    return 'Open $org';
  }

  @override
  String get qrScanAgain => 'Scan again';

  @override
  String get qrClose => 'Close';

  @override
  String get qrErrNotACode => 'This is not a sign-in code';

  @override
  String get qrErrUpdateApp => 'Update the app to use this code';

  @override
  String qrErrNetwork(String host) {
    return 'Can\'t reach the server at $host. Check your connection and try again.';
  }

  @override
  String get qrErrUnsupported => 'This server does not support QR sign-in yet';

  @override
  String get qrErrMismatch => 'This code does not match its server';

  @override
  String get qrErrExpired =>
      'This code has expired. Show a new code on your computer';

  @override
  String get qrErrUsed =>
      'This code was already used. If that wasn\'t you, check Devices in your profile';

  @override
  String get qrErrInvalid =>
      'This code isn\'t valid. Show a new code on your computer';

  @override
  String get qrErrDenied => 'Sign-in was cancelled on your computer';

  @override
  String get qrErrNotMember =>
      'You are no longer a member of that organization';

  @override
  String get qrErrRateLimited =>
      'Too many sign-in attempts. Wait a minute and try again';

  @override
  String get switchOrganization => 'Switch organization';

  @override
  String get orgSignedIn => 'Signed in';

  @override
  String orgSwitchSso(String org) {
    return '$org requires single sign-on. Please sign in with the browser';
  }

  @override
  String orgSwitchBrowser(String org) {
    return 'Sign in to $org with the browser';
  }

  @override
  String orgSwitchFailed(String org) {
    return 'Couldn\'t open $org. Try again.';
  }

  @override
  String get orgSwitchRateLimited =>
      'Too many organization switches. Try again later, or sign in with the browser.';

  @override
  String orgListFailed(String server) {
    return 'Couldn\'t load your other organizations on $server.';
  }

  @override
  String get artifactShare => 'Share';

  @override
  String shareArtifactTitle(String title) {
    return 'Share “$title”';
  }

  @override
  String get shareLatestHeading => 'Latest revision link';

  @override
  String shareLatestHint(int number) {
    return 'Always opens the newest revision (now r$number).';
  }

  @override
  String shareRevisionHeading(int number) {
    return 'Link to revision $number';
  }

  @override
  String shareRevisionHint(int number) {
    return 'Stays on revision $number, even after newer revisions are published.';
  }

  @override
  String shareUseRevision(int number) {
    return 'Use r$number\'s own link instead';
  }

  @override
  String get shareUseLatest => 'Use the latest revision link instead';

  @override
  String get shareAudienceLabel => 'Who can open it';

  @override
  String get shareSegmentOrg => 'Org members';

  @override
  String get shareSegmentPublic => 'Anyone';

  @override
  String shareAudienceOrg(String org) {
    return 'Everyone in $org';
  }

  @override
  String shareAudienceOrgHint(String org) {
    return 'People signed in to $org can open it.';
  }

  @override
  String get shareAudiencePublic => 'Anyone with the link';

  @override
  String get shareAudiencePublicHint => 'No sign-in needed.';

  @override
  String get shareYourOrg => 'your organization';

  @override
  String get sharePublicNotAllowed =>
      'Only the artifact\'s owner or an organization owner can share it with anyone.';

  @override
  String get shareAudienceLocked =>
      'Only the artifact\'s owner or an organization owner can change who can open it.';

  @override
  String get shareRecallNotice =>
      'Anyone with the link can open and download this revision. Copies already downloaded can\'t be recalled, even after you turn the link off.';

  @override
  String get shareRecallNoticeLatest =>
      'Anyone with the link can open and download this artifact. Copies already downloaded can\'t be recalled, even after you turn the link off.';

  @override
  String get shareLatestNotice =>
      'Anyone with this link will also see future revisions as soon as they\'re published.';

  @override
  String get shareShare => 'Share';

  @override
  String get shareSharePublic => 'Share publicly';

  @override
  String get shareSameAddress =>
      'This link was shared before. Sharing it again brings back the same address.';

  @override
  String shareAlreadyOn(String audience) {
    return 'This link was already on for $audience.';
  }

  @override
  String get shareCopy => 'Copy';

  @override
  String get shareMakePublicTitle => 'Make this link public?';

  @override
  String get shareMakePublic => 'Make public';

  @override
  String get shareTurnOff => 'Turn off';

  @override
  String get shareTurnOffTitle => 'Turn off this link?';

  @override
  String get shareTurnOffBody =>
      'It will stop working immediately for everyone who has it. Sharing it again brings back the same address.';

  @override
  String get shareTurnOffLegacyBody =>
      'It will stop working immediately for everyone who has it, and it can\'t be turned on again.';

  @override
  String get shareReset => 'Reset link';

  @override
  String get shareResetTitle => 'Give this link a new address?';

  @override
  String get shareResetBody =>
      'The old address will stop working immediately, so anyone who has it will need the new one.';

  @override
  String shareOtherLinks(int count) {
    return 'Other open links ($count)';
  }

  @override
  String shareOlderLinks(int count) {
    return 'Older links ($count)';
  }

  @override
  String get shareOlderHint =>
      'Created before links could be viewed again, so their addresses can\'t be copied. You can still turn them off.';

  @override
  String get shareKindLatest => 'Latest revision';

  @override
  String shareKindRevision(int number) {
    return 'Revision $number';
  }

  @override
  String shareEnabledBy(String who) {
    return 'Turned on by $who';
  }

  @override
  String shareEnabledByAt(String who, String time) {
    return 'Turned on by $who · $time';
  }

  @override
  String shareCreatedBy(String who) {
    return 'Created by $who';
  }

  @override
  String shareCreatedByAt(String who, String time) {
    return 'Created by $who · $time';
  }

  @override
  String get shareYou => 'You';

  @override
  String get shareUnknownPerson => 'Unknown';

  @override
  String get shareListFailed => 'Links couldn\'t be loaded. Try again later.';

  @override
  String get shareForbidden =>
      'Only the artifact\'s owner or an organization owner can do this.';

  @override
  String get shareNotReady =>
      'This revision is still uploading. Try again in a moment.';

  @override
  String get shareLegacyReset =>
      'This link was created before links could be reset. Turn it off instead.';

  @override
  String get shareGone => 'This link or revision is no longer available.';

  @override
  String get shareFailed => 'Something went wrong. Try again.';

  @override
  String get sharePanelAdd => 'Add people or groups';

  @override
  String get sharePanelAddSearch => 'Name, email, or platform:workspace:user';

  @override
  String get sharePanelAddRole => 'Role for people or groups you add';

  @override
  String sharePanelAddChat(String identity) {
    return 'Add $identity';
  }

  @override
  String get sharePanelNotLinked => 'Takes effect once linked';

  @override
  String get sharePanelGroup => 'Group';

  @override
  String get sharePanelNoMatches =>
      'No one matches. A chat user who hasn’t linked an account can be added as platform:workspace:user.';

  @override
  String get sharePanelMembersFailed =>
      'Members couldn’t be loaded. You can still add a chat user as platform:workspace:user.';

  @override
  String get sharePanelPeople => 'People with access';

  @override
  String get sharePanelOwner => 'Owner';

  @override
  String sharePanelYouName(String name) {
    return '$name (you)';
  }

  @override
  String get sharePanelOrgOwners => 'Organization owners';

  @override
  String get sharePanelOrgOwnersHint =>
      'This artifact has no owner, so organization owners manage it.';

  @override
  String sharePanelPlatformUser(String platform) {
    return '$platform user';
  }

  @override
  String sharePanelOrganization(String org) {
    return 'Everyone in $org';
  }

  @override
  String sharePanelConversation(String place) {
    return 'Members of the $place conversation';
  }

  @override
  String get sharePanelConversationHint => 'The conversation it was created in';

  @override
  String sharePanelAgentEditors(String agent) {
    return 'Editors of $agent';
  }

  @override
  String get sharePanelDeletedAgent => 'a deleted agent';

  @override
  String get sharePanelAgentEditorsHint => 'Everyone who can edit this agent';

  @override
  String get sharePanelViewer => 'Viewer';

  @override
  String get sharePanelEditor => 'Editor';

  @override
  String sharePanelRoleOf(String name) {
    return 'Role for $name';
  }

  @override
  String get sharePanelTransfer => 'Transfer ownership';

  @override
  String get sharePanelRemove => 'Remove';

  @override
  String get sharePanelGeneral => 'General access';

  @override
  String get sharePanelTierRestricted => 'Restricted';

  @override
  String sharePanelTierConversation(String place) {
    return 'Anyone in the $place conversation';
  }

  @override
  String sharePanelTierOrganization(String org) {
    return 'Everyone in $org';
  }

  @override
  String get sharePanelTierLink => 'Anyone with the link';

  @override
  String get sharePanelTierRestrictedHint =>
      'Only people with access can open it.';

  @override
  String get sharePanelTierConversationHint =>
      'Current members of the conversation it was created in can open it.';

  @override
  String sharePanelTierOrganizationHint(String org) {
    return 'Any member of $org can open it.';
  }

  @override
  String get sharePanelTierLinkHint =>
      'Anyone with the link can open it, without signing in.';

  @override
  String get sharePanelTierRole => 'Role for general access';

  @override
  String get sharePanelReadOnly => 'Only the owner can change who has access.';

  @override
  String get sharePanelCopyLink => 'Copy link';

  @override
  String get sharePanelLinkUnavailable =>
      'The public link couldn’t be read. Try again in a moment.';

  @override
  String sharePanelRemoveTitle(String name) {
    return 'Remove $name?';
  }

  @override
  String sharePanelRemoveBody(String name) {
    return '$name will lose the access this entry gives, unless general access still includes them.';
  }

  @override
  String get sharePanelRemoveSelfBody =>
      'You will lose the access this entry gives you, and may no longer be able to open it.';

  @override
  String sharePanelTransferTitle(String name) {
    return 'Make $name the owner?';
  }

  @override
  String get sharePanelTransferBody =>
      'This takes effect immediately, and you will stay on the list as an editor.';

  @override
  String get sharePanelTransferOtherBody => 'This takes effect immediately.';

  @override
  String get sharePanelTransferAction => 'Transfer';

  @override
  String get sharePanelNarrowTitle => 'Change general access?';

  @override
  String get sharePanelNarrowAction => 'Change access';

  @override
  String sharePanelLoseConversationToRestricted(String place) {
    return 'Members of the $place conversation who aren’t on the list will lose access.';
  }

  @override
  String sharePanelLoseOrganizationToRestricted(String org) {
    return 'Members of $org who aren’t on the list will lose access.';
  }

  @override
  String sharePanelLoseOrganizationToConversation(String org, String place) {
    return 'Members of $org who aren’t in the $place conversation or on the list will lose access.';
  }

  @override
  String get sharePanelLoseLinkToRestricted =>
      'Anyone with the link who isn’t on the list will lose access.';

  @override
  String sharePanelLoseLinkToConversation(String place) {
    return 'Anyone with the link who isn’t in the $place conversation or on the list will lose access.';
  }

  @override
  String sharePanelLoseLinkToOrganization(String org) {
    return 'People outside $org who have the link will lose access.';
  }

  @override
  String get sharePanelLinkStops =>
      'The public link stops working. Choosing Anyone with the link again brings back the same address.';

  @override
  String get sharePanelPublicTitle => 'Share with anyone who has the link?';

  @override
  String get sharePanelPublicRecall =>
      'Anyone with the link can open and download this artifact. Copies already downloaded can’t be recalled, even after you change this.';

  @override
  String get sharePanelPublicLatest =>
      'Anyone with the link will also see future revisions as soon as they’re published.';

  @override
  String get sharePanelPublicAction => 'Share with anyone';

  @override
  String get sharePanelErrForbidden =>
      'Your role on this artifact doesn’t allow this.';

  @override
  String get sharePanelErrOwner => 'This person is already the owner.';

  @override
  String sharePanelErrNotMember(String org) {
    return 'Only members of $org can be added.';
  }

  @override
  String get sharePanelErrIdentityShape =>
      'Enter a chat user as platform:workspace:user.';

  @override
  String get sharePanelErrUnknownConversation =>
      'That conversation is no longer available.';

  @override
  String get sharePanelErrAgentEditorsFixed =>
      'An agent’s editors can’t be added; you can only change their role or remove them.';

  @override
  String get sharePanelErrTransferInvalid =>
      'Ownership can only go to a member already on the list.';

  @override
  String get sharePanelErrChanged =>
      'The owner changed in the meantime. Try again.';

  @override
  String get sharePanelErrNoConversation =>
      'This artifact wasn’t created in a conversation.';

  @override
  String get sharePanelErrGone => 'This artifact is no longer available.';

  @override
  String sharePanelFixedLinks(int count) {
    return 'Fixed-revision links ($count)';
  }

  @override
  String get sharePanelFixedHint =>
      'Each link stays on its own revision, for example one sent for sign-off.';

  @override
  String get sharePanelCreateLink => 'Create link';

  @override
  String get sharePanelMembersOnly => 'Members only';

  @override
  String get sharedArtifactTitle => 'Shared artifact';

  @override
  String sharedLatestRevision(int number) {
    return 'Latest revision (r$number)';
  }

  @override
  String get sharedUgc => 'User-generated content';

  @override
  String get sharedUgcBody =>
      'Created by this organization\'s users and agents, not by AgentConnect. Don\'t enter passwords or other sensitive information.';

  @override
  String get sharedNotEnabledBody =>
      'Artifacts are not enabled on this deployment, so this link can\'t be opened here.';

  @override
  String get sharedRevokedTitle => 'This link has been turned off';

  @override
  String get sharedRevokedBody =>
      'Whoever shared it has turned it off. Ask them for a new link.';

  @override
  String get sharedNotFoundTitle => 'This link doesn\'t work';

  @override
  String get sharedNotFoundBody =>
      'It may be mistyped, or what it shared is no longer available.';

  @override
  String get sharedMembersOnlyTitle => 'Members of that organization only';

  @override
  String get sharedMembersOnlyBody =>
      'None of the organizations signed in here shared this link. If you\'re a member, add that organization in Settings, or open the link in the browser.';

  @override
  String get sharedSignInBody =>
      'This link is open to members of the organization that shared it. Sign in to that organization here, or open the link in the browser.';

  @override
  String get sharedFailedTitle => 'This link couldn\'t be opened';

  @override
  String get sharedFailedBody =>
      'Something went wrong. Check your connection and try again.';

  @override
  String get artifactsTitle => 'Artifacts';

  @override
  String get recentArtifacts => 'Recent artifacts';

  @override
  String get artifactsScopeOrg => 'Organization';

  @override
  String get artifactsScopeMine => 'Mine';

  @override
  String get artifactsType => 'Type';

  @override
  String get artifactsAllTypes => 'All types';

  @override
  String get artifactsPublicOnly => 'Publicly shared';

  @override
  String get artifactsSharedPublic => 'Public link';

  @override
  String get artifactsSharedOrg => 'Shared with members';

  @override
  String get artifactsNoMatchesTitle => 'No artifacts match these filters';

  @override
  String get artifactsPageEmptyBody =>
      'When an agent publishes a page, document or file, it appears here.';

  @override
  String artifactActionsFor(String title) {
    return 'Actions for “$title”';
  }

  @override
  String artifactForkOf(String title) {
    return 'Fork of $title';
  }

  @override
  String get artifactForkOfHidden => 'Fork of an artifact';

  @override
  String get artifactRename => 'Rename';

  @override
  String get artifactRenameTitle => 'Rename artifact';

  @override
  String get artifactRenameLabel => 'Title';

  @override
  String get artifactChangeAudience => 'Change who can see it';

  @override
  String get artifactAudiencePrivateChoice => 'Private (only the owner)';

  @override
  String get artifactAudienceSharesKept =>
      'Existing share links stay on. Turn them off in Share.';

  @override
  String get artifactAudienceFixed =>
      'Visibility is set by the session it was created in and can\'t be changed.';

  @override
  String get artifactChanged =>
      'This artifact changed in the meantime. Try again.';

  @override
  String get artifactGone => 'This artifact no longer exists.';

  @override
  String get artifactDelete => 'Delete';

  @override
  String artifactDeleteTitle(String title) {
    return 'Delete “$title”?';
  }

  @override
  String get artifactDeleteBody =>
      'This deletes the artifact, all of its revisions and all of its share links at once. Links stop working for everyone who has them. This can\'t be undone.';

  @override
  String get desktopSelectArtifact => 'Select an artifact';

  @override
  String get desktopSelectArtifactBody =>
      'Choose an artifact on the left to view it here.';

  @override
  String get artifactRenameSave => 'Rename';

  @override
  String get allArtifacts => 'All artifacts';

  @override
  String get artifactEditWithAgent => 'Edit with agent';

  @override
  String get artifactFork => 'Fork';

  @override
  String artifactEditPrompt(String id, int revision) {
    return 'Update artifact `$id` (latest revision r$revision): ';
  }

  @override
  String editPickTitle(String title) {
    return 'Edit “$title” with an agent';
  }

  @override
  String get editPickAgentDeleted =>
      'The agent that created this artifact was deleted. Choose another agent to edit it with.';

  @override
  String get editPickAgentUnavailable =>
      'You can’t use the agent that created this artifact. Choose another agent to edit it with.';

  @override
  String get editPick => 'Choose an agent';

  @override
  String get editPickNoAgents =>
      'You don’t have any agents available to edit it with.';

  @override
  String get editPickOpen => 'Open chat';

  @override
  String forkTitle(String title) {
    return 'Fork “$title”?';
  }

  @override
  String forkOlder(int number) {
    return 'Older revisions can’t be edited. This will fork revision $number into your own copy, visible only to you.';
  }

  @override
  String forkAgentDeleted(int number) {
    return 'The agent that created this artifact was deleted, so it can’t be edited. This will fork revision $number into your own copy, visible only to you.';
  }

  @override
  String forkAgentUnavailable(int number) {
    return 'You can’t use the agent that created this artifact, so you can’t edit it. This will fork revision $number into your own copy, visible only to you.';
  }

  @override
  String forkNoChange(int number) {
    return 'You can’t edit this artifact. This will fork revision $number into your own copy, visible only to you.';
  }

  @override
  String forkOpensWith(String agent) {
    return 'It will open alongside a new chat with $agent.';
  }

  @override
  String get forkOpensBeside =>
      'It will open alongside a new chat with its agent.';

  @override
  String get forkPick => 'Choose an agent to work on this fork';

  @override
  String get forkNoAgents =>
      'You don’t have any agents available to work on this fork.';

  @override
  String get forkForking => 'Forking…';

  @override
  String get forkErrorAgentRequired =>
      'This artifact’s agent isn’t available to you. Choose an agent to work on the fork.';

  @override
  String get forkErrorAgentInvalid =>
      'You can’t use that agent. Choose another one.';

  @override
  String get forkErrorChanged =>
      'This artifact was updated. Close this dialog and try again.';

  @override
  String get forkErrorSourceGone =>
      'This artifact or revision was deleted before the fork finished.';

  @override
  String get forkErrorNotFound =>
      'This revision is no longer available to fork.';

  @override
  String get forkErrorOrgLimit =>
      'Your organization has used all of its artifact storage. Delete artifacts you no longer need, then try again.';

  @override
  String get forkErrorNotEnabled =>
      'Artifacts are not enabled on this deployment.';

  @override
  String get forkErrorCopyFailed =>
      'Couldn’t copy the artifact’s files. Try again.';

  @override
  String get forkErrorFailed => 'Couldn’t create the fork. Try again.';

  @override
  String get tabPullRequest => 'PR';

  @override
  String get prRefresh => 'Refresh pull request';

  @override
  String get prUnavailable => 'Couldn’t read this session’s pull request.';

  @override
  String get prRetry => 'Try again';

  @override
  String prViewOn(String host) {
    return 'View on $host';
  }

  @override
  String get prStateOpen => 'Open';

  @override
  String get prStateDraft => 'Draft';

  @override
  String get prStateMerged => 'Merged';

  @override
  String get prStateClosed => 'Closed';

  @override
  String get prStateUnknown => 'State unknown';

  @override
  String get prChecks => 'Checks';

  @override
  String get prReviews => 'Reviews';

  @override
  String get prThreads => 'Unresolved threads';

  @override
  String get prDescription => 'Description';

  @override
  String get prShowMore => 'Show more';

  @override
  String get prShowLess => 'Show less';

  @override
  String prShowAllChecks(int count) {
    return 'Show all $count';
  }

  @override
  String get prNoChecks => 'No checks reported on this PR’s head commit.';

  @override
  String get prNoReviews => 'No reviews yet.';

  @override
  String get prNoThreads => 'No unresolved review threads.';

  @override
  String get prNoDescription => 'No description.';

  @override
  String prChecksTruncated(int count) {
    return 'More checks than one read carries — the first $count are listed.';
  }

  @override
  String prThreadsTruncated(int count) {
    return 'Showing the first $count unresolved threads.';
  }

  @override
  String prReviewers(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count reviewers',
      one: '1 reviewer',
    );
    return '$_temp0';
  }

  @override
  String get prDecisionApproved => 'Approved';

  @override
  String get prDecisionChangesRequested => 'Changes requested';

  @override
  String get prDecisionReviewRequired => 'Review required';

  @override
  String get prReviewApproved => 'approved';

  @override
  String get prReviewChangesRequested => 'changes requested';

  @override
  String get prReviewCommented => 'commented';

  @override
  String get prReviewDismissed => 'dismissed';

  @override
  String get prReviewPending => 'pending';

  @override
  String get prBot => 'bot';

  @override
  String get prOutdated => 'outdated';

  @override
  String get prOutdatedHint =>
      'The commented lines have changed since this thread was opened.';

  @override
  String get prThreadAt => 'Review thread';

  @override
  String get prDegradedRateLimited =>
      'GitHub is rate limiting this deployment, so checks, reviews and threads are withheld for a moment. They come back on their own — or refresh shortly.';

  @override
  String get prDegradedDenied =>
      'GitHub denied this read — the installation may be suspended or no longer cover the repository. What is shown above is what AgentConnect already knows.';

  @override
  String get prDegradedUnreachable =>
      'GitHub couldn’t be reached, so checks, reviews and threads are unavailable. What is shown above is what AgentConnect already knows.';

  @override
  String prRecordedReview(String state) {
    return 'This agent’s recorded review: $state';
  }

  @override
  String get prSharedCheckout =>
      'This pull request may include changes from other sessions sharing this agent’s workspace.';

  @override
  String prAmbiguousBranch(String branch) {
    return 'Branch $branch has more than one open pull request. Showing the first one.';
  }

  @override
  String get prAmbiguousSession =>
      'This session’s branch has more than one open pull request. Showing the first one.';

  @override
  String prCheckDetail(String detail) {
    return 'GitHub says: $detail';
  }

  @override
  String prOpenCheck(String host) {
    return 'Open on $host';
  }

  @override
  String get prMerge => 'Merge';

  @override
  String get prConfirmMerge => 'Confirm merge';

  @override
  String prMergeTitle(int number) {
    return 'Merge #$number?';
  }

  @override
  String get prSquashAndMerge => 'Squash and merge';

  @override
  String get prMergeWhenReady => 'Merge when ready';

  @override
  String get prWatching => 'Watching';

  @override
  String get prAutoMergeConfirmTitle => 'Merge when ready?';

  @override
  String get prAutoMergeConfirmBody =>
      'Squash-merge this pull request automatically once checks pass, nobody has requested changes, and it has no conflicts.';

  @override
  String get prAutoMergeTurnOn => 'Turn on';

  @override
  String get prStatusSquash => 'Squash and merge';

  @override
  String prStatusWaiting(String what) {
    return 'Squash · waiting on $what';
  }

  @override
  String get prStatusArmed => 'Squash · once checks pass and nothing blocks it';

  @override
  String get prStatusUnknown =>
      'Squash · can’t read whether anything is watching';

  @override
  String prLastCheck(String error) {
    return 'Last check: $error';
  }

  @override
  String get prWatchedSandbox =>
      'Watched in the agent’s sandbox — reclaiming the sandbox stops it.';

  @override
  String get prWatchedDaemon =>
      'Watched by the agent’s daemon — restarting the daemon stops it.';

  @override
  String get prHeadMoved => 'New commits were pushed — review again.';

  @override
  String get prMergeForbidden =>
      'Only people who can send messages in this session can merge its pull request.';

  @override
  String get prViewOnlyMerge =>
      'View only — to merge, sign in again in the browser and allow changes on the consent page.';

  @override
  String get prMergeNeedsNewerServer =>
      'Merging from the app needs a newer AgentConnect server. You can merge from the browser.';

  @override
  String get prMergeDraft => 'A draft pull request can’t be merged.';

  @override
  String get prAgentCantMerge => 'This agent’s repository access can’t merge.';

  @override
  String get prSandboxAsleep =>
      'The agent’s sandbox is asleep — send a message in this session to wake it, then try again.';

  @override
  String get prMergeableNow => 'This pull request can be merged now.';

  @override
  String prChecksFailing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count checks failing',
      one: '1 check failing',
    );
    return '$_temp0';
  }

  @override
  String prChecksRunning(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count checks running',
      one: '1 check running',
    );
    return '$_temp0';
  }

  @override
  String prChecksPassed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count checks passed',
      one: '1 check passed',
    );
    return '$_temp0';
  }

  @override
  String prMergeFailed(String reason) {
    return 'Couldn’t merge: $reason';
  }

  @override
  String get prAutoFix => 'Auto-fix';

  @override
  String get prTurnRunning =>
      'A turn is already running. Try again when it ends.';

  @override
  String get prViewOnlyTurn =>
      'View only — to ask the agent, sign in again in the browser and allow changes on the consent page.';

  @override
  String get prCreatePullRequest => 'Create pull request';

  @override
  String get prAskAgain => 'Ask again';

  @override
  String prBranchNoRemote(String branch) {
    return 'Branch $branch isn’t tracking a remote branch yet. The agent will publish it before opening the pull request.';
  }

  @override
  String prBranchNoPullRequest(String branch, String tracking) {
    return 'Branch $branch tracks $tracking, and no pull request is linked to this session yet.';
  }

  @override
  String get prSessionNoPullRequest =>
      'No pull request is linked to this session yet.';

  @override
  String get prCreateRequested =>
      'A pull request was requested. It shows here once the branch is pushed and the pull request is created. Pull to refresh if it’s already up.';

  @override
  String get prLinked => 'Pull request';

  @override
  String get tabComputer => 'Computer';

  @override
  String get computerNone => 'This agent has no computer you can see.';

  @override
  String get computerOnDemand =>
      'The agent gets a computer when it needs one. It shows here once it starts.';

  @override
  String get computerLoadFailed => 'Couldn’t read this agent’s computers.';

  @override
  String get computerPick => 'Choose a computer';

  @override
  String get computerMainDesktop => 'Main desktop';

  @override
  String computerAgentDesktop(String name) {
    return '$name’s desktop';
  }

  @override
  String get computerStatusOnline => 'Online';

  @override
  String get computerStatusBusy => 'Busy';

  @override
  String get computerStatusPaused => 'Paused';

  @override
  String get computerStatusTakenOver => 'Taken over';

  @override
  String get computerStatusLocked => 'Locked';

  @override
  String get computerStatusOffline => 'Offline';

  @override
  String get computerStatusAsleep => 'Asleep';

  @override
  String get computerStatusRevoked => 'Revoked';

  @override
  String computerOperatorAgent(String name) {
    return '$name is using it';
  }

  @override
  String get computerOperatorSomeAgent => 'An agent is using it';

  @override
  String computerOperatorMember(String name) {
    return '$name has taken over';
  }

  @override
  String get computerOperatorSomeMember => 'A member has taken over';

  @override
  String get computerOperatorYouElsewhere =>
      'You have taken over on another device. The agent stays paused while you watch here.';

  @override
  String get computerOperatorLocal => 'Paused on the computer itself';

  @override
  String computerOperatorStoppedBy(String name) {
    return 'Stopped by $name';
  }

  @override
  String get computerOperatorStopped => 'Stopped';

  @override
  String get computerOperatorIdle => 'Idle';

  @override
  String get computerWatch => 'Watch';

  @override
  String get computerStopWatching => 'Stop watching';

  @override
  String get computerFullScreen => 'Full screen';

  @override
  String get computerViewOnly => 'You can watch but not take over.';

  @override
  String computerNotWatchable(String status) {
    return 'There is nothing to watch while it is $status.';
  }

  @override
  String get computerConnecting => 'Connecting…';

  @override
  String get computerReconnecting => 'Reconnecting…';

  @override
  String get computerRetry => 'Try again';

  @override
  String get computerResume => 'Paused · Tap to resume';

  @override
  String computerRateLine(int seconds) {
    return 'Screenshots · every $seconds s';
  }

  @override
  String computerFrameStats(String size, int ms) {
    return '$size per frame · $ms ms';
  }

  @override
  String get computerDataSaver => 'Data saver';

  @override
  String get computerFaster => 'Faster';

  @override
  String get computerFasterTitle => 'Use more mobile data?';

  @override
  String get computerFasterBody =>
      'Watching at one screenshot a second over a mobile network can use 1–3 GB an hour.';

  @override
  String get computerFasterConfirm => 'Watch faster';

  @override
  String get computerCancel => 'Cancel';

  @override
  String get computerErrorNotAllowed =>
      'You don’t have permission to watch this computer.';

  @override
  String get computerErrorOffline =>
      'This computer is offline or no longer available.';

  @override
  String get computerErrorQuota =>
      'Too many people are watching this computer right now.';

  @override
  String get computerErrorUnavailable => 'Watching isn’t available right now.';

  @override
  String get computerErrorSignedOut => 'This device was signed out.';

  @override
  String get computerErrorNetwork => 'Couldn’t reach the computer.';

  @override
  String get computerErrorOther => 'Couldn’t start watching.';

  @override
  String get computerSurfaceDesktop => 'Desktop';

  @override
  String get computerSurfaceBrowser => 'Browser';

  @override
  String get computerBrowserNotRunning => 'The browser is not running.';

  @override
  String get computerBrowserNoTabs => 'No open tabs';

  @override
  String computerBrowserDialog(String message) {
    return 'The page opened a dialog: $message';
  }

  @override
  String computerBrowserRateLine(int seconds) {
    return 'Browser · every $seconds s';
  }

  @override
  String get computerBrowserTabs => 'Open tabs';

  @override
  String get computerBrowserAddress => 'Address';

  @override
  String get computerTabViewOnly =>
      'View only: tabs can’t be switched from here.';

  @override
  String get computerVideo => 'Video';

  @override
  String get computerScreenshots => 'Screenshots';

  @override
  String get computerVideoTitle => 'Play video over mobile data?';

  @override
  String get computerVideoBody =>
      'Video uses about 1 GB an hour. Screenshots use much less.';

  @override
  String get computerVideoConfirm => 'Play video';

  @override
  String computerVideoLine(String path) {
    return 'Video · $path';
  }

  @override
  String get computerPathDirect => 'Direct';

  @override
  String get computerPathP2p => 'Peer to peer';

  @override
  String get computerPathTurn => 'TURN relay';

  @override
  String computerVideoFps(int fps) {
    return '$fps fps';
  }

  @override
  String computerVideoMbps(String mbps) {
    return '$mbps Mbps';
  }

  @override
  String computerVideoRtt(int ms) {
    return '$ms ms';
  }

  @override
  String get computerVideoConnecting => 'Starting video…';

  @override
  String get computerConnectionDetails => 'Connection details';

  @override
  String get computerClose => 'Close';

  @override
  String computerBrowserLiveLine(String path) {
    return 'Browser · $path';
  }

  @override
  String get computerLive => 'Live';

  @override
  String get computerLiveTitle => 'Stream over mobile data?';

  @override
  String get computerLiveBody =>
      'Live frames of the browser use more data than screenshots, up to about 1 GB an hour.';

  @override
  String get computerLiveConfirm => 'Stream';
}
