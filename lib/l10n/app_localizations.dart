import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en')];

  /// No description provided for @appName.
  ///
  /// In en, this message translates to:
  /// **'AgentConnect'**
  String get appName;

  /// No description provided for @developer.
  ///
  /// In en, this message translates to:
  /// **'Developer'**
  String get developer;

  /// No description provided for @devServer.
  ///
  /// In en, this message translates to:
  /// **'Server'**
  String get devServer;

  /// No description provided for @devServerIntro.
  ///
  /// In en, this message translates to:
  /// **'The server the next sign-in uses. Organizations you are already signed in to stay on their own server.'**
  String get devServerIntro;

  /// No description provided for @devThisPackage.
  ///
  /// In en, this message translates to:
  /// **'This package'**
  String get devThisPackage;

  /// No description provided for @devCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get devCustom;

  /// No description provided for @devCustomAdd.
  ///
  /// In en, this message translates to:
  /// **'Custom server…'**
  String get devCustomAdd;

  /// No description provided for @devCustomEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get devCustomEdit;

  /// No description provided for @devApiAddress.
  ///
  /// In en, this message translates to:
  /// **'API address'**
  String get devApiAddress;

  /// No description provided for @devConsoleHost.
  ///
  /// In en, this message translates to:
  /// **'Console host'**
  String get devConsoleHost;

  /// No description provided for @devUrlScheme.
  ///
  /// In en, this message translates to:
  /// **'URL scheme'**
  String get devUrlScheme;

  /// No description provided for @devCustomNote.
  ///
  /// In en, this message translates to:
  /// **'The console has to serve the app\'s sign-in callback page, and that page\'s button has to open this URL scheme.'**
  String get devCustomNote;

  /// No description provided for @devErrApi.
  ///
  /// In en, this message translates to:
  /// **'Enter an https address, such as api.example.com.'**
  String get devErrApi;

  /// No description provided for @devErrHost.
  ///
  /// In en, this message translates to:
  /// **'Enter a host name, such as app.example.com.'**
  String get devErrHost;

  /// No description provided for @devErrScheme.
  ///
  /// In en, this message translates to:
  /// **'Start with a letter; letters, digits and hyphens only.'**
  String get devErrScheme;

  /// No description provided for @devUseServer.
  ///
  /// In en, this message translates to:
  /// **'Use this server'**
  String get devUseServer;

  /// No description provided for @devSignInServer.
  ///
  /// In en, this message translates to:
  /// **'Server: {name}'**
  String devSignInServer(String name);

  /// No description provided for @tabInbox.
  ///
  /// In en, this message translates to:
  /// **'Inbox'**
  String get tabInbox;

  /// No description provided for @tabConversations.
  ///
  /// In en, this message translates to:
  /// **'Conversations'**
  String get tabConversations;

  /// No description provided for @tabSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get tabSettings;

  /// No description provided for @signInTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in to AgentConnect'**
  String get signInTitle;

  /// No description provided for @errNetwork.
  ///
  /// In en, this message translates to:
  /// **'Can\'t reach AgentConnect. Check your connection and try again.'**
  String get errNetwork;

  /// No description provided for @signInAgain.
  ///
  /// In en, this message translates to:
  /// **'Sign in again'**
  String get signInAgain;

  /// No description provided for @signInExpiredTitle.
  ///
  /// In en, this message translates to:
  /// **'You were signed out'**
  String get signInExpiredTitle;

  /// No description provided for @errSignIn.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t sign in. Try again.'**
  String get errSignIn;

  /// No description provided for @inboxTitle.
  ///
  /// In en, this message translates to:
  /// **'Inbox'**
  String get inboxTitle;

  /// No description provided for @expiresIn.
  ///
  /// In en, this message translates to:
  /// **'Expires in {minutes} min'**
  String expiresIn(int minutes);

  /// No description provided for @expired.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get expired;

  /// No description provided for @alwaysAllowTitle.
  ///
  /// In en, this message translates to:
  /// **'Always allow this?'**
  String get alwaysAllowTitle;

  /// No description provided for @alwaysAllowBody.
  ///
  /// In en, this message translates to:
  /// **'{agent} won\'t ask again for this action.'**
  String alwaysAllowBody(String agent);

  /// No description provided for @alwaysAllow.
  ///
  /// In en, this message translates to:
  /// **'Always allow'**
  String get alwaysAllow;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @biometricReason.
  ///
  /// In en, this message translates to:
  /// **'Confirm to always allow this action.'**
  String get biometricReason;

  /// No description provided for @sent.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get sent;

  /// No description provided for @allowedOnce.
  ///
  /// In en, this message translates to:
  /// **'Allowed once'**
  String get allowedOnce;

  /// No description provided for @alwaysAllowed.
  ///
  /// In en, this message translates to:
  /// **'Always allowed'**
  String get alwaysAllowed;

  /// No description provided for @denied.
  ///
  /// In en, this message translates to:
  /// **'Denied'**
  String get denied;

  /// No description provided for @alreadyAnswered.
  ///
  /// In en, this message translates to:
  /// **'Someone already answered this. Showing the result.'**
  String get alreadyAnswered;

  /// No description provided for @agentOffline.
  ///
  /// In en, this message translates to:
  /// **'{agent} is offline. Try again in a moment.'**
  String agentOffline(String agent);

  /// No description provided for @approvalExpired.
  ///
  /// In en, this message translates to:
  /// **'This approval expired and the task was stopped.'**
  String get approvalExpired;

  /// No description provided for @inboxEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'All caught up'**
  String get inboxEmptyTitle;

  /// No description provided for @inboxEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'When an agent needs your approval, it shows up here.'**
  String get inboxEmptyBody;

  /// No description provided for @inboxErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load approvals'**
  String get inboxErrorTitle;

  /// No description provided for @pullToRetry.
  ///
  /// In en, this message translates to:
  /// **'Pull down to try again.'**
  String get pullToRetry;

  /// No description provided for @tryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get tryAgain;

  /// No description provided for @conversationsTitle.
  ///
  /// In en, this message translates to:
  /// **'Conversations'**
  String get conversationsTitle;

  /// No description provided for @filterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get filterAll;

  /// No description provided for @filterMine.
  ///
  /// In en, this message translates to:
  /// **'Mine'**
  String get filterMine;

  /// No description provided for @statusWorking.
  ///
  /// In en, this message translates to:
  /// **'Working'**
  String get statusWorking;

  /// No description provided for @statusWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for approval'**
  String get statusWaiting;

  /// No description provided for @statusIdle.
  ///
  /// In en, this message translates to:
  /// **'Idle'**
  String get statusIdle;

  /// No description provided for @sourceSlack.
  ///
  /// In en, this message translates to:
  /// **'Slack'**
  String get sourceSlack;

  /// No description provided for @sourceTelegram.
  ///
  /// In en, this message translates to:
  /// **'Telegram'**
  String get sourceTelegram;

  /// No description provided for @sourceDiscord.
  ///
  /// In en, this message translates to:
  /// **'Discord'**
  String get sourceDiscord;

  /// No description provided for @sourceFeishu.
  ///
  /// In en, this message translates to:
  /// **'Feishu'**
  String get sourceFeishu;

  /// No description provided for @sourceGitHub.
  ///
  /// In en, this message translates to:
  /// **'GitHub'**
  String get sourceGitHub;

  /// No description provided for @sourceChat.
  ///
  /// In en, this message translates to:
  /// **'Chat'**
  String get sourceChat;

  /// No description provided for @degradedBanner.
  ///
  /// In en, this message translates to:
  /// **'Some conversations are hidden until access to them can be checked. This usually clears on its own.'**
  String get degradedBanner;

  /// No description provided for @accessLinkAccount.
  ///
  /// In en, this message translates to:
  /// **'Some conversations are hidden until you link your {account} account in Profile on the web console.'**
  String accessLinkAccount(String account);

  /// No description provided for @accessAppCheck.
  ///
  /// In en, this message translates to:
  /// **'Some {platform} conversations are hidden because their access can\'t be checked. Ask an administrator to check the {platform} connection in Integrations.'**
  String accessAppCheck(String platform);

  /// No description provided for @accessSlackApp.
  ///
  /// In en, this message translates to:
  /// **'Some Slack conversations are hidden until an administrator refreshes the Slack app in Integrations.'**
  String get accessSlackApp;

  /// No description provided for @accessRefreshSignIn.
  ///
  /// In en, this message translates to:
  /// **'Some conversations are hidden until you refresh your {name} sign-in in Profile on the web console.'**
  String accessRefreshSignIn(String name);

  /// No description provided for @accessQuota.
  ///
  /// In en, this message translates to:
  /// **'Some {name} conversations are hidden until the {name} API quota resets or an administrator raises it.'**
  String accessQuota(String name);

  /// No description provided for @convEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No conversations yet'**
  String get convEmptyTitle;

  /// No description provided for @convEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Start one with an agent and it will show up here.'**
  String get convEmptyBody;

  /// No description provided for @newConversation.
  ///
  /// In en, this message translates to:
  /// **'New conversation'**
  String get newConversation;

  /// No description provided for @filteredEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing here'**
  String get filteredEmptyTitle;

  /// No description provided for @filteredEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'No conversations match your filter.'**
  String get filteredEmptyBody;

  /// No description provided for @showAll.
  ///
  /// In en, this message translates to:
  /// **'Show all'**
  String get showAll;

  /// No description provided for @convErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load conversations'**
  String get convErrorTitle;

  /// No description provided for @loadingMore.
  ///
  /// In en, this message translates to:
  /// **'Loading more…'**
  String get loadingMore;

  /// No description provided for @loadEarlier.
  ///
  /// In en, this message translates to:
  /// **'Load earlier messages'**
  String get loadEarlier;

  /// No description provided for @jumpToLatest.
  ///
  /// In en, this message translates to:
  /// **'Jump to latest'**
  String get jumpToLatest;

  /// No description provided for @newDivider.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get newDivider;

  /// No description provided for @newSinceLastRead.
  ///
  /// In en, this message translates to:
  /// **'New since you last read this'**
  String get newSinceLastRead;

  /// No description provided for @newMessagesCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 new message} other{{count} new messages}}'**
  String newMessagesCount(int count);

  /// No description provided for @untitled.
  ///
  /// In en, this message translates to:
  /// **'Untitled conversation'**
  String get untitled;

  /// No description provided for @usedTool.
  ///
  /// In en, this message translates to:
  /// **'Used {tool}'**
  String usedTool(String tool);

  /// No description provided for @usingTool.
  ///
  /// In en, this message translates to:
  /// **'Using {tool}…'**
  String usingTool(String tool);

  /// No description provided for @showFull.
  ///
  /// In en, this message translates to:
  /// **'Show full'**
  String get showFull;

  /// No description provided for @loadingShort.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get loadingShort;

  /// No description provided for @loadRestFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load the rest'**
  String get loadRestFailed;

  /// No description provided for @openIn.
  ///
  /// In en, this message translates to:
  /// **'Open in {source}'**
  String openIn(String source);

  /// No description provided for @offlineTitle.
  ///
  /// In en, this message translates to:
  /// **'{agent} is offline'**
  String offlineTitle(String agent);

  /// No description provided for @offlineBody.
  ///
  /// In en, this message translates to:
  /// **'We can\'t load this conversation until it\'s back.'**
  String get offlineBody;

  /// No description provided for @readOnlyFooter.
  ///
  /// In en, this message translates to:
  /// **'You can read this conversation, but not reply from here.'**
  String get readOnlyFooter;

  /// No description provided for @noMessages.
  ///
  /// In en, this message translates to:
  /// **'No messages yet'**
  String get noMessages;

  /// No description provided for @unsupported.
  ///
  /// In en, this message translates to:
  /// **'Open in the web console to view this'**
  String get unsupported;

  /// No description provided for @chooseAgent.
  ///
  /// In en, this message translates to:
  /// **'Choose an agent'**
  String get chooseAgent;

  /// No description provided for @noAgentsTitle.
  ///
  /// In en, this message translates to:
  /// **'No agents available'**
  String get noAgentsTitle;

  /// No description provided for @noAgentsBody.
  ///
  /// In en, this message translates to:
  /// **'Ask an admin to give you access to an agent.'**
  String get noAgentsBody;

  /// No description provided for @startErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t start the conversation'**
  String get startErrorTitle;

  /// No description provided for @startErrorBody.
  ///
  /// In en, this message translates to:
  /// **'Try again.'**
  String get startErrorBody;

  /// No description provided for @composerHint.
  ///
  /// In en, this message translates to:
  /// **'Message {agent}'**
  String composerHint(String agent);

  /// No description provided for @send.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get send;

  /// No description provided for @stop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get stop;

  /// No description provided for @queuedMessage.
  ///
  /// In en, this message translates to:
  /// **'Queued: goes out when the agent finishes'**
  String get queuedMessage;

  /// No description provided for @cancelQueued.
  ///
  /// In en, this message translates to:
  /// **'Cancel queued message'**
  String get cancelQueued;

  /// No description provided for @queuedAttachments.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 attachment} other{{count} attachments}}'**
  String queuedAttachments(int count);

  /// No description provided for @queueDroppedLost.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{A queued message was not sent because the connection was lost.} other{{count} queued messages were not sent because the connection was lost.}}'**
  String queueDroppedLost(int count);

  /// No description provided for @queueDroppedReadOnly.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{A queued message was not sent because you can\'t reply here.} other{{count} queued messages were not sent because you can\'t reply here.}}'**
  String queueDroppedReadOnly(int count);

  /// No description provided for @steerPaused.
  ///
  /// In en, this message translates to:
  /// **'{agent} is paused, so your message was not sent.'**
  String steerPaused(String agent);

  /// No description provided for @steerRefused.
  ///
  /// In en, this message translates to:
  /// **'{agent} could not take your message. It was not sent.'**
  String steerRefused(String agent);

  /// No description provided for @turnLost.
  ///
  /// In en, this message translates to:
  /// **'The reply could not be resumed after reconnecting. {agent} may still be working. Reopen this conversation later to see the rest.'**
  String turnLost(String agent);

  /// No description provided for @turnUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'Could not confirm that your last message reached {agent}. Check the conversation before sending it again.'**
  String turnUnconfirmed(String agent);

  /// No description provided for @notParticipant.
  ///
  /// In en, this message translates to:
  /// **'{agent} is no longer in this conversation, so it did not get your message.'**
  String notParticipant(String agent);

  /// No description provided for @turnBusy.
  ///
  /// In en, this message translates to:
  /// **'{agent} is busy, so your message was not sent.'**
  String turnBusy(String agent);

  /// No description provided for @steered.
  ///
  /// In en, this message translates to:
  /// **'Steered'**
  String get steered;

  /// No description provided for @steering.
  ///
  /// In en, this message translates to:
  /// **'Steering…'**
  String get steering;

  /// No description provided for @dismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get dismiss;

  /// No description provided for @laneWorking.
  ///
  /// In en, this message translates to:
  /// **'Working…'**
  String get laneWorking;

  /// No description provided for @mentionInConversation.
  ///
  /// In en, this message translates to:
  /// **'In conversation'**
  String get mentionInConversation;

  /// No description provided for @mentionAgent.
  ///
  /// In en, this message translates to:
  /// **'Mention an agent'**
  String get mentionAgent;

  /// No description provided for @mentionList.
  ///
  /// In en, this message translates to:
  /// **'Agents to mention'**
  String get mentionList;

  /// No description provided for @mentionAddToConversation.
  ///
  /// In en, this message translates to:
  /// **'Add to conversation'**
  String get mentionAddToConversation;

  /// No description provided for @addAgentsAtCreation.
  ///
  /// In en, this message translates to:
  /// **'Agents can only be added when creating a conversation'**
  String get addAgentsAtCreation;

  /// No description provided for @rosterWaitForReply.
  ///
  /// In en, this message translates to:
  /// **'Wait for the current reply to finish'**
  String get rosterWaitForReply;

  /// No description provided for @removeAgentTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove {agent}?'**
  String removeAgentTitle(String agent);

  /// No description provided for @removeAgentBody.
  ///
  /// In en, this message translates to:
  /// **'It gets no new messages in this conversation. What it already wrote stays.'**
  String get removeAgentBody;

  /// No description provided for @agentJoined.
  ///
  /// In en, this message translates to:
  /// **'Added {agent}; it sees this conversation from now on'**
  String agentJoined(String agent);

  /// No description provided for @agentLeft.
  ///
  /// In en, this message translates to:
  /// **'Removed {agent}. It gets no new messages here, though a reply it had already started may still show.'**
  String agentLeft(String agent);

  /// No description provided for @addAgentFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t add {agent}.'**
  String addAgentFailed(String agent);

  /// No description provided for @removeAgentFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t remove {agent}.'**
  String removeAgentFailed(String agent);

  /// No description provided for @routeEveryone.
  ///
  /// In en, this message translates to:
  /// **'→ Everyone'**
  String get routeEveryone;

  /// No description provided for @sendTo.
  ///
  /// In en, this message translates to:
  /// **'To {agent}'**
  String sendTo(String agent);

  /// No description provided for @routeTo.
  ///
  /// In en, this message translates to:
  /// **'→ {names}'**
  String routeTo(String names);

  /// No description provided for @agentsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 agent} other{{count} agents}}'**
  String agentsCount(int count);

  /// No description provided for @statusThinking.
  ///
  /// In en, this message translates to:
  /// **'Thinking…'**
  String get statusThinking;

  /// No description provided for @statusWaitingApproval.
  ///
  /// In en, this message translates to:
  /// **'Waiting for your approval'**
  String get statusWaitingApproval;

  /// No description provided for @statusConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting…'**
  String get statusConnecting;

  /// No description provided for @statusLost.
  ///
  /// In en, this message translates to:
  /// **'Connection lost. Reconnecting…'**
  String get statusLost;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @current.
  ///
  /// In en, this message translates to:
  /// **'Current'**
  String get current;

  /// No description provided for @remove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get remove;

  /// No description provided for @notifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get notifications;

  /// No description provided for @alertsFooter.
  ///
  /// In en, this message translates to:
  /// **'A notification when an agent replies in a web chat you started, a conversation starts waiting for you, an approval request arrives, or an agent goes offline. They come while AgentConnect is open or for a few minutes after you leave it; nothing arrives after that (there is no push yet). The app icon counts your unread chats and the approval requests waiting. A notification names the agent and the conversation, never message text.'**
  String get alertsFooter;

  /// Settings > Notifications footer on a phone that can receive server push (Android with Firebase).
  ///
  /// In en, this message translates to:
  /// **'A notification when an agent replies in a web chat you started, a conversation waits for your approval, or an agent goes offline. Where your organization\'s server sends notifications, they arrive even when AgentConnect is closed and go away once you read the chat anywhere; otherwise AgentConnect checks for them about every 15 minutes while it is closed. A notification names the agent and the conversation, never message text.'**
  String get alertsPushFooter;

  /// Settings > Notifications footer on an iPhone or iPad (server push through APNs; no background checks there).
  ///
  /// In en, this message translates to:
  /// **'A notification when an agent replies in a web chat you started, a conversation waits for your approval, or an agent goes offline. Where your organization\'s server sends notifications, they arrive even when AgentConnect is closed and go away once you read the chat anywhere; otherwise they come while AgentConnect is open or for a few minutes after you leave it. A notification names the agent and the conversation, never message text.'**
  String get alertsIosPushFooter;

  /// Settings > Notifications footer on an Android phone without server push (no Google Play services, or a build without Firebase): the app checks in the background instead.
  ///
  /// In en, this message translates to:
  /// **'A notification when an agent replies in a web chat you started, a conversation waits for your approval, or an agent goes offline. Real-time push isn\'t available on this phone, so while AgentConnect is closed it checks for replies and approval requests about every 15 minutes; a check can come later while the phone is idle or saving battery. A notification goes away on a later check once you read the chat anywhere, and names the agent and the conversation, never message text.'**
  String get alertsPollFooter;

  /// Settings > Notifications, under the footer on Android: organizations whose server does not send push, checked in the background instead.
  ///
  /// In en, this message translates to:
  /// **'Real-time push isn\'t available for {orgs}. AgentConnect checks there about every 15 minutes while it is closed; a check can come later while the phone is idle or saving battery.'**
  String alertsPollNote(String orgs);

  /// No description provided for @notificationsOn.
  ///
  /// In en, this message translates to:
  /// **'Notifications are on'**
  String get notificationsOn;

  /// No description provided for @notificationsOff.
  ///
  /// In en, this message translates to:
  /// **'Notifications are off in system settings'**
  String get notificationsOff;

  /// No description provided for @notificationsNotAllowedYet.
  ///
  /// In en, this message translates to:
  /// **'Notifications aren\'t allowed yet'**
  String get notificationsNotAllowedYet;

  /// No description provided for @notificationsOnHint.
  ///
  /// In en, this message translates to:
  /// **'To stop them, turn off notifications for AgentConnect in the system settings.'**
  String get notificationsOnHint;

  /// No description provided for @notificationsOffHint.
  ///
  /// In en, this message translates to:
  /// **'To get them, allow notifications for AgentConnect in the system settings.'**
  String get notificationsOffHint;

  /// No description provided for @notificationsAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow Notifications'**
  String get notificationsAllow;

  /// No description provided for @notificationsUnaskedHint.
  ///
  /// In en, this message translates to:
  /// **'Allow them to hear when an agent replies to you or needs your approval.'**
  String get notificationsUnaskedHint;

  /// Settings > Notifications: switch for a notification when an agent replies in one of the member's own chats (every organization on this device).
  ///
  /// In en, this message translates to:
  /// **'Replies'**
  String get notifyReplies;

  /// No description provided for @notifyRepliesHint.
  ///
  /// In en, this message translates to:
  /// **'When an agent replies in a chat you started.'**
  String get notifyRepliesHint;

  /// Settings > Notifications: switch for tool approvals and confirmations of changes an agent wants to make (every organization on this device).
  ///
  /// In en, this message translates to:
  /// **'Approvals and changes'**
  String get notifyApprovals;

  /// No description provided for @notifyApprovalsHint.
  ///
  /// In en, this message translates to:
  /// **'When an agent needs your approval or wants to make a change.'**
  String get notifyApprovalsHint;

  /// Settings > Notifications: switch to be notified of every approval the member may answer, not only those routed to them. Only available while Approvals and changes is on.
  ///
  /// In en, this message translates to:
  /// **'Every approval I can answer'**
  String get notifyAllApprovals;

  /// No description provided for @notifyAllApprovalsHint.
  ///
  /// In en, this message translates to:
  /// **'By default only the person an approval is routed to is notified.'**
  String get notifyAllApprovalsHint;

  /// Settings > Notifications: switch to be notified when an agent sends the member a capability (access) request.
  ///
  /// In en, this message translates to:
  /// **'Requests'**
  String get notifyRequests;

  /// No description provided for @notifyRequestsHint.
  ///
  /// In en, this message translates to:
  /// **'Access requests agents send you'**
  String get notifyRequestsHint;

  /// Title of the screen a capability request notification opens.
  ///
  /// In en, this message translates to:
  /// **'Access request'**
  String get capRequestTitle;

  /// No description provided for @capRequestGone.
  ///
  /// In en, this message translates to:
  /// **'This request is gone, or it isn\'t yours to see.'**
  String get capRequestGone;

  /// No description provided for @openSettings.
  ///
  /// In en, this message translates to:
  /// **'Open Settings'**
  String get openSettings;

  /// No description provided for @about.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get about;

  /// No description provided for @version.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get version;

  /// No description provided for @privacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy'**
  String get privacy;

  /// No description provided for @support.
  ///
  /// In en, this message translates to:
  /// **'Support'**
  String get support;

  /// No description provided for @genericError.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Try again.'**
  String get genericError;

  /// No description provided for @error403.
  ///
  /// In en, this message translates to:
  /// **'You don\'t have access to this.'**
  String get error403;

  /// No description provided for @error404.
  ///
  /// In en, this message translates to:
  /// **'This is no longer available.'**
  String get error404;

  /// No description provided for @you.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get you;

  /// No description provided for @thinkingLabel.
  ///
  /// In en, this message translates to:
  /// **'Thinking'**
  String get thinkingLabel;

  /// No description provided for @planLabel.
  ///
  /// In en, this message translates to:
  /// **'Plan'**
  String get planLabel;

  /// No description provided for @approve.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get approve;

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @signedInAs.
  ///
  /// In en, this message translates to:
  /// **'{name}'**
  String signedInAs(String name);

  /// No description provided for @approvalFrom.
  ///
  /// In en, this message translates to:
  /// **'{agent} · {title}'**
  String approvalFrom(String agent, String title);

  /// No description provided for @toolOutputLabel.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get toolOutputLabel;

  /// No description provided for @deny.
  ///
  /// In en, this message translates to:
  /// **'Deny'**
  String get deny;

  /// No description provided for @signInIntro.
  ///
  /// In en, this message translates to:
  /// **'Sign in with your AgentConnect account and choose an organization. You can add more organizations later.'**
  String get signInIntro;

  /// No description provided for @signIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get signIn;

  /// No description provided for @errNoOrg.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t find the organization you chose. Try signing in again.'**
  String get errNoOrg;

  /// No description provided for @signingIn.
  ///
  /// In en, this message translates to:
  /// **'Signing in…'**
  String get signingIn;

  /// No description provided for @signInExpiredBody.
  ///
  /// In en, this message translates to:
  /// **'Your sign-in to {org} expired or was removed in the web console. Sign in again to keep going.'**
  String signInExpiredBody(String org);

  /// No description provided for @readOnlyGrant.
  ///
  /// In en, this message translates to:
  /// **'View only. Answering requests and sending messages need write access. Sign in again and allow it.'**
  String get readOnlyGrant;

  /// No description provided for @addOrganization.
  ///
  /// In en, this message translates to:
  /// **'Add organization'**
  String get addOrganization;

  /// No description provided for @organizations.
  ///
  /// In en, this message translates to:
  /// **'Organizations'**
  String get organizations;

  /// No description provided for @signOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get signOut;

  /// No description provided for @signOutTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign out of {org}?'**
  String signOutTitle(String org);

  /// No description provided for @signOutBody.
  ///
  /// In en, this message translates to:
  /// **'You\'ll need to sign in again to use this organization on this device.'**
  String get signOutBody;

  /// No description provided for @tabHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get tabHome;

  /// No description provided for @tabAgents.
  ///
  /// In en, this message translates to:
  /// **'Agents'**
  String get tabAgents;

  /// No description provided for @tabSessions.
  ///
  /// In en, this message translates to:
  /// **'Sessions'**
  String get tabSessions;

  /// No description provided for @tabInfra.
  ///
  /// In en, this message translates to:
  /// **'Infra'**
  String get tabInfra;

  /// No description provided for @greetMorning.
  ///
  /// In en, this message translates to:
  /// **'Good morning, {name}'**
  String greetMorning(String name);

  /// No description provided for @greetAfternoon.
  ///
  /// In en, this message translates to:
  /// **'Good afternoon, {name}'**
  String greetAfternoon(String name);

  /// No description provided for @greetEvening.
  ///
  /// In en, this message translates to:
  /// **'Good evening, {name}'**
  String greetEvening(String name);

  /// No description provided for @greetMorningPlain.
  ///
  /// In en, this message translates to:
  /// **'Good morning'**
  String get greetMorningPlain;

  /// No description provided for @greetAfternoonPlain.
  ///
  /// In en, this message translates to:
  /// **'Good afternoon'**
  String get greetAfternoonPlain;

  /// No description provided for @greetEveningPlain.
  ///
  /// In en, this message translates to:
  /// **'Good evening'**
  String get greetEveningPlain;

  /// No description provided for @needsApproval.
  ///
  /// In en, this message translates to:
  /// **'Needs your approval'**
  String get needsApproval;

  /// No description provided for @moreWaiting.
  ///
  /// In en, this message translates to:
  /// **'+{count} more waiting in Approvals'**
  String moreWaiting(int count);

  /// No description provided for @all.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get all;

  /// No description provided for @askAgent.
  ///
  /// In en, this message translates to:
  /// **'Ask {agent} anything…'**
  String askAgent(String agent);

  /// No description provided for @askAgents.
  ///
  /// In en, this message translates to:
  /// **'Ask {count} agents anything…'**
  String askAgents(int count);

  /// No description provided for @addAgentToRoom.
  ///
  /// In en, this message translates to:
  /// **'Add an agent'**
  String get addAgentToRoom;

  /// No description provided for @removeAgentNamed.
  ///
  /// In en, this message translates to:
  /// **'Remove {agent}'**
  String removeAgentNamed(String agent);

  /// No description provided for @roomCapNote.
  ///
  /// In en, this message translates to:
  /// **'Up to {count} agents'**
  String roomCapNote(int count);

  /// No description provided for @inRoom.
  ///
  /// In en, this message translates to:
  /// **'In conversation'**
  String get inRoom;

  /// No description provided for @roomOfflineShort.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get roomOfflineShort;

  /// No description provided for @roomUnsupportedShort.
  ///
  /// In en, this message translates to:
  /// **'Its daemon doesn\'t support multi-agent conversations'**
  String get roomUnsupportedShort;

  /// No description provided for @roomOffline.
  ///
  /// In en, this message translates to:
  /// **'{agent} is offline, so it can\'t join a conversation with other agents.'**
  String roomOffline(String agent);

  /// No description provided for @roomUnsupported.
  ///
  /// In en, this message translates to:
  /// **'{agent}\'s daemon doesn\'t support conversations with several agents yet.'**
  String roomUnsupported(String agent);

  /// No description provided for @roomRefusedFallback.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t start a conversation with these agents. Nothing was sent.'**
  String get roomRefusedFallback;

  /// No description provided for @startRoom.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Start chat} other{Start chat with {count} agents}}'**
  String startRoom(int count);

  /// No description provided for @askAnyAgent.
  ///
  /// In en, this message translates to:
  /// **'Ask an agent anything…'**
  String get askAnyAgent;

  /// No description provided for @agentsOnline.
  ///
  /// In en, this message translates to:
  /// **'Agents online'**
  String get agentsOnline;

  /// No description provided for @runningNow.
  ///
  /// In en, this message translates to:
  /// **'Running now'**
  String get runningNow;

  /// No description provided for @daemonsUp.
  ///
  /// In en, this message translates to:
  /// **'Daemons up'**
  String get daemonsUp;

  /// No description provided for @recentSessions.
  ///
  /// In en, this message translates to:
  /// **'Recent sessions'**
  String get recentSessions;

  /// No description provided for @recentMine.
  ///
  /// In en, this message translates to:
  /// **'My chats'**
  String get recentMine;

  /// No description provided for @recentAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get recentAll;

  /// No description provided for @noMyChats.
  ///
  /// In en, this message translates to:
  /// **'No web chats you started yet'**
  String get noMyChats;

  /// No description provided for @unread.
  ///
  /// In en, this message translates to:
  /// **'Unread'**
  String get unread;

  /// No description provided for @infraSection.
  ///
  /// In en, this message translates to:
  /// **'Infra'**
  String get infraSection;

  /// No description provided for @details.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get details;

  /// No description provided for @moreActions.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get moreActions;

  /// No description provided for @detailDuration.
  ///
  /// In en, this message translates to:
  /// **'Duration'**
  String get detailDuration;

  /// No description provided for @detailTokens.
  ///
  /// In en, this message translates to:
  /// **'Tokens'**
  String get detailTokens;

  /// No description provided for @detailCost.
  ///
  /// In en, this message translates to:
  /// **'Cost'**
  String get detailCost;

  /// No description provided for @detailToolCalls.
  ///
  /// In en, this message translates to:
  /// **'Tool calls'**
  String get detailToolCalls;

  /// No description provided for @detailRunsOn.
  ///
  /// In en, this message translates to:
  /// **'Runs on'**
  String get detailRunsOn;

  /// No description provided for @detailDefaultModel.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get detailDefaultModel;

  /// No description provided for @detailTokenUsage.
  ///
  /// In en, this message translates to:
  /// **'Token usage'**
  String get detailTokenUsage;

  /// No description provided for @detailInput.
  ///
  /// In en, this message translates to:
  /// **'Input'**
  String get detailInput;

  /// No description provided for @detailOutput.
  ///
  /// In en, this message translates to:
  /// **'Output'**
  String get detailOutput;

  /// No description provided for @detailThought.
  ///
  /// In en, this message translates to:
  /// **'Thought'**
  String get detailThought;

  /// No description provided for @detailCacheRead.
  ///
  /// In en, this message translates to:
  /// **'Cache read'**
  String get detailCacheRead;

  /// No description provided for @detailCacheWrite.
  ///
  /// In en, this message translates to:
  /// **'Cache write'**
  String get detailCacheWrite;

  /// No description provided for @detailContext.
  ///
  /// In en, this message translates to:
  /// **'Context'**
  String get detailContext;

  /// No description provided for @detailNone.
  ///
  /// In en, this message translates to:
  /// **'This session hasn\'t reported any details yet.'**
  String get detailNone;

  /// No description provided for @stayedNotOnGroup.
  ///
  /// In en, this message translates to:
  /// **'not on a group'**
  String get stayedNotOnGroup;

  /// No description provided for @stayedGroupSwitchOff.
  ///
  /// In en, this message translates to:
  /// **'spreading off'**
  String get stayedGroupSwitchOff;

  /// No description provided for @stayedSharedSession.
  ///
  /// In en, this message translates to:
  /// **'shared workspace'**
  String get stayedSharedSession;

  /// No description provided for @stayedNoCandidate.
  ///
  /// In en, this message translates to:
  /// **'no member could run it'**
  String get stayedNoCandidate;

  /// No description provided for @stayedCandidatesFull.
  ///
  /// In en, this message translates to:
  /// **'every member full'**
  String get stayedCandidatesFull;

  /// No description provided for @stayedControlPlaneUnreachable.
  ///
  /// In en, this message translates to:
  /// **'control plane unreachable'**
  String get stayedControlPlaneUnreachable;

  /// No description provided for @stayedHolderLeastLoaded.
  ///
  /// In en, this message translates to:
  /// **'least loaded'**
  String get stayedHolderLeastLoaded;

  /// No description provided for @contextWindow.
  ///
  /// In en, this message translates to:
  /// **'Context window'**
  String get contextWindow;

  /// No description provided for @contextPercent.
  ///
  /// In en, this message translates to:
  /// **'{percent}% used ({left}% left)'**
  String contextPercent(int percent, int left);

  /// No description provided for @contextTokensOfSize.
  ///
  /// In en, this message translates to:
  /// **'{used} / {size} tokens used'**
  String contextTokensOfSize(String used, String size);

  /// No description provided for @contextUsageUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Usage unavailable'**
  String get contextUsageUnavailable;

  /// No description provided for @daemonsOffline.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 daemon offline} other{{count} daemons offline}}'**
  String daemonsOffline(int count);

  /// No description provided for @daemonsOfflineBody.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{names} — its agents can\'t take sessions} other{{names} — their agents can\'t take sessions}}'**
  String daemonsOfflineBody(int count, String names);

  /// No description provided for @switchAppearance.
  ///
  /// In en, this message translates to:
  /// **'Switch appearance'**
  String get switchAppearance;

  /// No description provided for @approvalsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Approvals'**
  String get approvalsTooltip;

  /// No description provided for @accountMenu.
  ///
  /// In en, this message translates to:
  /// **'Account and organizations'**
  String get accountMenu;

  /// No description provided for @approvalsTitle.
  ///
  /// In en, this message translates to:
  /// **'Approvals'**
  String get approvalsTitle;

  /// No description provided for @pendingCount.
  ///
  /// In en, this message translates to:
  /// **'Pending · {count}'**
  String pendingCount(int count);

  /// No description provided for @decidedTab.
  ///
  /// In en, this message translates to:
  /// **'Decided'**
  String get decidedTab;

  /// No description provided for @approvalsIntro.
  ///
  /// In en, this message translates to:
  /// **'Agents ask before a tool call their permission policy doesn\'t allow on its own. Only the agent\'s editors can answer.'**
  String get approvalsIntro;

  /// No description provided for @joinTitle.
  ///
  /// In en, this message translates to:
  /// **'{name} asks to join this conversation'**
  String joinTitle(String name);

  /// No description provided for @someone.
  ///
  /// In en, this message translates to:
  /// **'Someone'**
  String get someone;

  /// No description provided for @joinPill.
  ///
  /// In en, this message translates to:
  /// **'Join'**
  String get joinPill;

  /// No description provided for @ago.
  ///
  /// In en, this message translates to:
  /// **'{time} ago'**
  String ago(String time);

  /// No description provided for @justNow.
  ///
  /// In en, this message translates to:
  /// **'just now'**
  String get justNow;

  /// No description provided for @hide.
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get hide;

  /// No description provided for @allowed.
  ///
  /// In en, this message translates to:
  /// **'Allowed'**
  String get allowed;

  /// No description provided for @decidedBy.
  ///
  /// In en, this message translates to:
  /// **'{result} by {name}'**
  String decidedBy(String result, String name);

  /// No description provided for @openConversation.
  ///
  /// In en, this message translates to:
  /// **'Open conversation'**
  String get openConversation;

  /// No description provided for @pendingEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No approvals waiting'**
  String get pendingEmptyTitle;

  /// No description provided for @pendingEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'When an agent needs your OK, it shows up here.'**
  String get pendingEmptyBody;

  /// No description provided for @decidedEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing decided yet'**
  String get decidedEmptyTitle;

  /// No description provided for @decidedEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Requests you or others answered show up here.'**
  String get decidedEmptyBody;

  /// No description provided for @agentsTitle.
  ///
  /// In en, this message translates to:
  /// **'Agents'**
  String get agentsTitle;

  /// No description provided for @agentsFooter.
  ///
  /// In en, this message translates to:
  /// **'Create and configure agents in the desktop console.'**
  String get agentsFooter;

  /// No description provided for @chatWith.
  ///
  /// In en, this message translates to:
  /// **'Chat with {agent}'**
  String chatWith(String agent);

  /// No description provided for @newChatWith.
  ///
  /// In en, this message translates to:
  /// **'New chat with {agent}'**
  String newChatWith(String agent);

  /// No description provided for @fieldStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get fieldStatus;

  /// No description provided for @fieldModel.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get fieldModel;

  /// No description provided for @fieldRuntime.
  ///
  /// In en, this message translates to:
  /// **'Runtime'**
  String get fieldRuntime;

  /// No description provided for @fieldDaemon.
  ///
  /// In en, this message translates to:
  /// **'Daemon'**
  String get fieldDaemon;

  /// No description provided for @channels.
  ///
  /// In en, this message translates to:
  /// **'Channels'**
  String get channels;

  /// No description provided for @webChat.
  ///
  /// In en, this message translates to:
  /// **'Web chat'**
  String get webChat;

  /// No description provided for @always.
  ///
  /// In en, this message translates to:
  /// **'always'**
  String get always;

  /// No description provided for @online.
  ///
  /// In en, this message translates to:
  /// **'online'**
  String get online;

  /// No description provided for @paused.
  ///
  /// In en, this message translates to:
  /// **'paused'**
  String get paused;

  /// No description provided for @offline.
  ///
  /// In en, this message translates to:
  /// **'offline'**
  String get offline;

  /// No description provided for @builtIn.
  ///
  /// In en, this message translates to:
  /// **'Built-in'**
  String get builtIn;

  /// No description provided for @agentsErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load agents'**
  String get agentsErrorTitle;

  /// No description provided for @noRecentSessions.
  ///
  /// In en, this message translates to:
  /// **'No sessions yet'**
  String get noRecentSessions;

  /// No description provided for @sessionsTitle.
  ///
  /// In en, this message translates to:
  /// **'Sessions'**
  String get sessionsTitle;

  /// No description provided for @sessionCoordinator.
  ///
  /// In en, this message translates to:
  /// **'Coordinator'**
  String get sessionCoordinator;

  /// No description provided for @showSessionTasks.
  ///
  /// In en, this message translates to:
  /// **'Show tasks'**
  String get showSessionTasks;

  /// No description provided for @filterByAgent.
  ///
  /// In en, this message translates to:
  /// **'Filter by agent'**
  String get filterByAgent;

  /// No description provided for @filterByIntegration.
  ///
  /// In en, this message translates to:
  /// **'Filter by integration'**
  String get filterByIntegration;

  /// No description provided for @filterByChannel.
  ///
  /// In en, this message translates to:
  /// **'Filter by channel'**
  String get filterByChannel;

  /// No description provided for @filterByTrigger.
  ///
  /// In en, this message translates to:
  /// **'Filter by trigger'**
  String get filterByTrigger;

  /// No description provided for @allAgents.
  ///
  /// In en, this message translates to:
  /// **'All agents'**
  String get allAgents;

  /// No description provided for @allIntegrations.
  ///
  /// In en, this message translates to:
  /// **'All integrations'**
  String get allIntegrations;

  /// No description provided for @allChannels.
  ///
  /// In en, this message translates to:
  /// **'All channels'**
  String get allChannels;

  /// No description provided for @allTriggers.
  ///
  /// In en, this message translates to:
  /// **'All triggers'**
  String get allTriggers;

  /// No description provided for @searchAgents.
  ///
  /// In en, this message translates to:
  /// **'Filter agents…'**
  String get searchAgents;

  /// No description provided for @searchIntegrations.
  ///
  /// In en, this message translates to:
  /// **'Filter integrations…'**
  String get searchIntegrations;

  /// No description provided for @searchChannels.
  ///
  /// In en, this message translates to:
  /// **'Filter channels…'**
  String get searchChannels;

  /// No description provided for @searchTriggers.
  ///
  /// In en, this message translates to:
  /// **'Filter triggers…'**
  String get searchTriggers;

  /// No description provided for @filterGroupPeople.
  ///
  /// In en, this message translates to:
  /// **'People'**
  String get filterGroupPeople;

  /// No description provided for @filterGroupSchedules.
  ///
  /// In en, this message translates to:
  /// **'Schedules'**
  String get filterGroupSchedules;

  /// No description provided for @filterGroupEvents.
  ///
  /// In en, this message translates to:
  /// **'Events'**
  String get filterGroupEvents;

  /// No description provided for @filterMe.
  ///
  /// In en, this message translates to:
  /// **'{name} (me)'**
  String filterMe(String name);

  /// No description provided for @noMatches.
  ///
  /// In en, this message translates to:
  /// **'No matches'**
  String get noMatches;

  /// No description provided for @sortBy.
  ///
  /// In en, this message translates to:
  /// **'Sort by'**
  String get sortBy;

  /// No description provided for @sortLastSession.
  ///
  /// In en, this message translates to:
  /// **'Last session'**
  String get sortLastSession;

  /// No description provided for @sortName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get sortName;

  /// No description provided for @sortStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get sortStatus;

  /// No description provided for @workspaceTitle.
  ///
  /// In en, this message translates to:
  /// **'Workspace'**
  String get workspaceTitle;

  /// No description provided for @worktreeCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 worktree} other{{count} worktrees}}'**
  String worktreeCount(int count);

  /// No description provided for @worktreeCountMore.
  ///
  /// In en, this message translates to:
  /// **'{count}+ worktrees'**
  String worktreeCountMore(int count);

  /// No description provided for @workspaceCheckout.
  ///
  /// In en, this message translates to:
  /// **'Workspace checkout'**
  String get workspaceCheckout;

  /// No description provided for @checkoutWorkspace.
  ///
  /// In en, this message translates to:
  /// **'workspace'**
  String get checkoutWorkspace;

  /// No description provided for @checkoutWorktree.
  ///
  /// In en, this message translates to:
  /// **'worktree'**
  String get checkoutWorktree;

  /// No description provided for @agentWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Agent workspace'**
  String get agentWorkspace;

  /// No description provided for @checkoutWorktreeLabel.
  ///
  /// In en, this message translates to:
  /// **'Worktree'**
  String get checkoutWorktreeLabel;

  /// No description provided for @openSessionShort.
  ///
  /// In en, this message translates to:
  /// **'Session'**
  String get openSessionShort;

  /// No description provided for @noWorktrees.
  ///
  /// In en, this message translates to:
  /// **'No session worktrees yet.'**
  String get noWorktrees;

  /// No description provided for @workspaceReadOnly.
  ///
  /// In en, this message translates to:
  /// **'Read-only on mobile. Edit, add or delete files from the desktop console.'**
  String get workspaceReadOnly;

  /// No description provided for @worktreeAbsent.
  ///
  /// In en, this message translates to:
  /// **'No checkout for this session: it may have been cleaned up, or this session may not have one of its own.'**
  String get worktreeAbsent;

  /// No description provided for @worktreeAbsentOf.
  ///
  /// In en, this message translates to:
  /// **'No checkout of {repo} for this session: it may have been cleaned up, or this session may not have one for this repository.'**
  String worktreeAbsentOf(String repo);

  /// No description provided for @repoNotCheckedOut.
  ///
  /// In en, this message translates to:
  /// **'Not checked out yet. The repository is checked out on the agent\'s next session.'**
  String get repoNotCheckedOut;

  /// No description provided for @workspaceNotCreated.
  ///
  /// In en, this message translates to:
  /// **'The workspace has no files yet. The agent creates them as it works.'**
  String get workspaceNotCreated;

  /// No description provided for @filterAgent.
  ///
  /// In en, this message translates to:
  /// **'Agent'**
  String get filterAgent;

  /// No description provided for @filterIntegration.
  ///
  /// In en, this message translates to:
  /// **'Integration'**
  String get filterIntegration;

  /// No description provided for @filterChannel.
  ///
  /// In en, this message translates to:
  /// **'Channel'**
  String get filterChannel;

  /// No description provided for @filterTrigger.
  ///
  /// In en, this message translates to:
  /// **'Trigger'**
  String get filterTrigger;

  /// No description provided for @clearAll.
  ///
  /// In en, this message translates to:
  /// **'Clear all'**
  String get clearAll;

  /// No description provided for @sessionCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 session} other{{count} sessions}}'**
  String sessionCount(int count);

  /// No description provided for @filtersErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load filters'**
  String get filtersErrorTitle;

  /// No description provided for @filterSchedule.
  ///
  /// In en, this message translates to:
  /// **'Schedule'**
  String get filterSchedule;

  /// No description provided for @filterWebhook.
  ///
  /// In en, this message translates to:
  /// **'Webhook'**
  String get filterWebhook;

  /// No description provided for @filterMemory.
  ///
  /// In en, this message translates to:
  /// **'Memory'**
  String get filterMemory;

  /// No description provided for @filterMemoryDream.
  ///
  /// In en, this message translates to:
  /// **'Memory dream'**
  String get filterMemoryDream;

  /// No description provided for @filterDm.
  ///
  /// In en, this message translates to:
  /// **'DM'**
  String get filterDm;

  /// No description provided for @newChat.
  ///
  /// In en, this message translates to:
  /// **'New chat'**
  String get newChat;

  /// No description provided for @infraTitle.
  ///
  /// In en, this message translates to:
  /// **'Infra'**
  String get infraTitle;

  /// No description provided for @onlineOf.
  ///
  /// In en, this message translates to:
  /// **'{up} of {total} online'**
  String onlineOf(int up, int total);

  /// No description provided for @cloud.
  ///
  /// In en, this message translates to:
  /// **'Cloud'**
  String get cloud;

  /// No description provided for @managed.
  ///
  /// In en, this message translates to:
  /// **'managed'**
  String get managed;

  /// No description provided for @selfHosted.
  ///
  /// In en, this message translates to:
  /// **'Self-hosted'**
  String get selfHosted;

  /// No description provided for @daemonsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 daemon} other{{count} daemons}}'**
  String daemonsCount(int count);

  /// No description provided for @cloudPool.
  ///
  /// In en, this message translates to:
  /// **'Cloud pool'**
  String get cloudPool;

  /// No description provided for @runningCount.
  ///
  /// In en, this message translates to:
  /// **'{count} running'**
  String runningCount(int count);

  /// No description provided for @cpu.
  ///
  /// In en, this message translates to:
  /// **'CPU {value}%'**
  String cpu(int value);

  /// No description provided for @noSignal.
  ///
  /// In en, this message translates to:
  /// **'no signal'**
  String get noSignal;

  /// No description provided for @infraForbidden.
  ///
  /// In en, this message translates to:
  /// **'This sign-in can\'t view daemons.'**
  String get infraForbidden;

  /// No description provided for @infraErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load daemons'**
  String get infraErrorTitle;

  /// No description provided for @infraEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No daemons yet'**
  String get infraEmptyTitle;

  /// No description provided for @infraEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Add a daemon from the desktop console.'**
  String get infraEmptyBody;

  /// No description provided for @schedulesTitle.
  ///
  /// In en, this message translates to:
  /// **'Schedules'**
  String get schedulesTitle;

  /// No description provided for @schedulesEnabledCount.
  ///
  /// In en, this message translates to:
  /// **'{count} enabled'**
  String schedulesEnabledCount(int count);

  /// No description provided for @schedulesEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No schedules yet'**
  String get schedulesEmptyTitle;

  /// No description provided for @schedulesEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Add one from the desktop console to run an agent on a timer.'**
  String get schedulesEmptyBody;

  /// No description provided for @schedulesErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load schedules'**
  String get schedulesErrorTitle;

  /// No description provided for @schedulesForbidden.
  ///
  /// In en, this message translates to:
  /// **'This sign-in can\'t view schedules.'**
  String get schedulesForbidden;

  /// No description provided for @schedulesNoUpcoming.
  ///
  /// In en, this message translates to:
  /// **'No upcoming runs'**
  String get schedulesNoUpcoming;

  /// No description provided for @scheduleEnabled.
  ///
  /// In en, this message translates to:
  /// **'enabled'**
  String get scheduleEnabled;

  /// No description provided for @scheduleInvalid.
  ///
  /// In en, this message translates to:
  /// **'invalid'**
  String get scheduleInvalid;

  /// No description provided for @scheduleInvalidBody.
  ///
  /// In en, this message translates to:
  /// **'This cron expression can\'t be read, so the next run is unknown.'**
  String get scheduleInvalidBody;

  /// No description provided for @scheduleNoAgent.
  ///
  /// In en, this message translates to:
  /// **'No agent'**
  String get scheduleNoAgent;

  /// No description provided for @scheduleUnnamed.
  ///
  /// In en, this message translates to:
  /// **'Unnamed schedule'**
  String get scheduleUnnamed;

  /// No description provided for @scheduleRestricted.
  ///
  /// In en, this message translates to:
  /// **'Only selected members can see this schedule'**
  String get scheduleRestricted;

  /// No description provided for @scheduleEveryHour.
  ///
  /// In en, this message translates to:
  /// **'Every hour'**
  String get scheduleEveryHour;

  /// No description provided for @scheduleHourlyAt.
  ///
  /// In en, this message translates to:
  /// **'Every hour at :{minute}'**
  String scheduleHourlyAt(String minute);

  /// No description provided for @scheduleDailyAt.
  ///
  /// In en, this message translates to:
  /// **'Every day at {time}'**
  String scheduleDailyAt(String time);

  /// No description provided for @scheduleWeekdaysAt.
  ///
  /// In en, this message translates to:
  /// **'Weekdays at {time}'**
  String scheduleWeekdaysAt(String time);

  /// No description provided for @scheduleWeeklyAt.
  ///
  /// In en, this message translates to:
  /// **'Every {day} at {time}'**
  String scheduleWeeklyAt(String day, String time);

  /// No description provided for @scheduleNext.
  ///
  /// In en, this message translates to:
  /// **'Next run {when}'**
  String scheduleNext(String when);

  /// No description provided for @scheduleLastRan.
  ///
  /// In en, this message translates to:
  /// **'Last run {when}'**
  String scheduleLastRan(String when);

  /// No description provided for @scheduleNeverRan.
  ///
  /// In en, this message translates to:
  /// **'Never run'**
  String get scheduleNeverRan;

  /// No description provided for @scheduleWhenNow.
  ///
  /// In en, this message translates to:
  /// **'now'**
  String get scheduleWhenNow;

  /// No description provided for @scheduleWhenMinutes.
  ///
  /// In en, this message translates to:
  /// **'in {count} min'**
  String scheduleWhenMinutes(int count);

  /// No description provided for @scheduleWhenToday.
  ///
  /// In en, this message translates to:
  /// **'Today {time}'**
  String scheduleWhenToday(String time);

  /// No description provided for @scheduleWhenTomorrow.
  ///
  /// In en, this message translates to:
  /// **'Tomorrow {time}'**
  String scheduleWhenTomorrow(String time);

  /// No description provided for @scheduleSwitch.
  ///
  /// In en, this message translates to:
  /// **'Enabled'**
  String get scheduleSwitch;

  /// No description provided for @scheduleNextRun.
  ///
  /// In en, this message translates to:
  /// **'Next run'**
  String get scheduleNextRun;

  /// No description provided for @scheduleLastRun.
  ///
  /// In en, this message translates to:
  /// **'Last run'**
  String get scheduleLastRun;

  /// No description provided for @scheduleRunNow.
  ///
  /// In en, this message translates to:
  /// **'Run now'**
  String get scheduleRunNow;

  /// No description provided for @scheduleRunConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Run “{name}” now?'**
  String scheduleRunConfirmTitle(String name);

  /// No description provided for @scheduleRunConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'{agent} starts a run of this schedule right away.'**
  String scheduleRunConfirmBody(String agent);

  /// No description provided for @scheduleRunRequested.
  ///
  /// In en, this message translates to:
  /// **'Run requested. It shows under Recent runs once the daemon reports it.'**
  String get scheduleRunRequested;

  /// No description provided for @scheduleTask.
  ///
  /// In en, this message translates to:
  /// **'Task'**
  String get scheduleTask;

  /// No description provided for @scheduleConfiguration.
  ///
  /// In en, this message translates to:
  /// **'Configuration'**
  String get scheduleConfiguration;

  /// No description provided for @scheduleFieldAgent.
  ///
  /// In en, this message translates to:
  /// **'Agent'**
  String get scheduleFieldAgent;

  /// No description provided for @scheduleFieldCron.
  ///
  /// In en, this message translates to:
  /// **'Cron'**
  String get scheduleFieldCron;

  /// No description provided for @scheduleFieldZone.
  ///
  /// In en, this message translates to:
  /// **'Time zone'**
  String get scheduleFieldZone;

  /// No description provided for @scheduleFieldPostTo.
  ///
  /// In en, this message translates to:
  /// **'Post to'**
  String get scheduleFieldPostTo;

  /// No description provided for @scheduleFieldVisibility.
  ///
  /// In en, this message translates to:
  /// **'Visibility'**
  String get scheduleFieldVisibility;

  /// No description provided for @scheduleFieldCreated.
  ///
  /// In en, this message translates to:
  /// **'Created'**
  String get scheduleFieldCreated;

  /// No description provided for @scheduleFieldModified.
  ///
  /// In en, this message translates to:
  /// **'Modified'**
  String get scheduleFieldModified;

  /// No description provided for @schedulePostNowhere.
  ///
  /// In en, this message translates to:
  /// **'Nowhere (stays in its session)'**
  String get schedulePostNowhere;

  /// No description provided for @scheduleVisibilityEveryone.
  ///
  /// In en, this message translates to:
  /// **'Everyone'**
  String get scheduleVisibilityEveryone;

  /// No description provided for @scheduleVisibilitySelected.
  ///
  /// In en, this message translates to:
  /// **'Selected members'**
  String get scheduleVisibilitySelected;

  /// No description provided for @scheduleRecentRuns.
  ///
  /// In en, this message translates to:
  /// **'Recent runs'**
  String get scheduleRecentRuns;

  /// No description provided for @scheduleRunsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 run} other{{count} runs}}'**
  String scheduleRunsCount(int count);

  /// No description provided for @scheduleNoRuns.
  ///
  /// In en, this message translates to:
  /// **'No runs yet. They appear here after the schedule fires.'**
  String get scheduleNoRuns;

  /// No description provided for @scheduleRunsError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load recent runs.'**
  String get scheduleRunsError;

  /// No description provided for @scheduleRunRunning.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get scheduleRunRunning;

  /// No description provided for @scheduleRunSuccess.
  ///
  /// In en, this message translates to:
  /// **'Success'**
  String get scheduleRunSuccess;

  /// No description provided for @scheduleRunFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get scheduleRunFailed;

  /// No description provided for @scheduleOpenSession.
  ///
  /// In en, this message translates to:
  /// **'Open session'**
  String get scheduleOpenSession;

  /// No description provided for @scheduleNoSession.
  ///
  /// In en, this message translates to:
  /// **'No session'**
  String get scheduleNoSession;

  /// No description provided for @scheduleSessionGone.
  ///
  /// In en, this message translates to:
  /// **'That session is no longer available.'**
  String get scheduleSessionGone;

  /// No description provided for @scheduleConsoleNote.
  ///
  /// In en, this message translates to:
  /// **'Schedules are added, edited and deleted in the desktop console.'**
  String get scheduleConsoleNote;

  /// No description provided for @scheduleOrphanNote.
  ///
  /// In en, this message translates to:
  /// **'Its agent was deleted. Give it another agent in the desktop console before turning it on.'**
  String get scheduleOrphanNote;

  /// No description provided for @scheduleViewOnly.
  ///
  /// In en, this message translates to:
  /// **'You can view this schedule, but not change or run it.'**
  String get scheduleViewOnly;

  /// No description provided for @stateRunning.
  ///
  /// In en, this message translates to:
  /// **'running'**
  String get stateRunning;

  /// No description provided for @stateIdle.
  ///
  /// In en, this message translates to:
  /// **'idle'**
  String get stateIdle;

  /// No description provided for @stateWaiting.
  ///
  /// In en, this message translates to:
  /// **'waiting'**
  String get stateWaiting;

  /// No description provided for @agentRanCommands.
  ///
  /// In en, this message translates to:
  /// **'{agent} {count, plural, =1{ran 1 command} other{ran {count} commands}}'**
  String agentRanCommands(String agent, int count);

  /// No description provided for @ranCommands.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Ran 1 command} other{Ran {count} commands}}'**
  String ranCommands(int count);

  /// No description provided for @messageAgents.
  ///
  /// In en, this message translates to:
  /// **'Message {count} agents…'**
  String messageAgents(int count);

  /// No description provided for @messageAgent.
  ///
  /// In en, this message translates to:
  /// **'Message {agent}…'**
  String messageAgent(String agent);

  /// No description provided for @settingsAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsAppearance;

  /// No description provided for @nodesCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 node} other{{count} nodes}}'**
  String nodesCount(int count);

  /// No description provided for @repliesCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 reply} other{{count} replies}}'**
  String repliesCount(int count);

  /// No description provided for @taskRunning.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get taskRunning;

  /// No description provided for @taskIdle.
  ///
  /// In en, this message translates to:
  /// **'Idle'**
  String get taskIdle;

  /// No description provided for @taskFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get taskFailed;

  /// No description provided for @taskDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get taskDone;

  /// No description provided for @startedAgo.
  ///
  /// In en, this message translates to:
  /// **'started {time}'**
  String startedAgo(String time);

  /// No description provided for @summaryAgo.
  ///
  /// In en, this message translates to:
  /// **'summary {time}'**
  String summaryAgo(String time);

  /// No description provided for @replyInTask.
  ///
  /// In en, this message translates to:
  /// **'Reply in this task…'**
  String get replyInTask;

  /// No description provided for @replyInTaskNote.
  ///
  /// In en, this message translates to:
  /// **'Goes to this task only'**
  String get replyInTaskNote;

  /// No description provided for @workspaceTooltip.
  ///
  /// In en, this message translates to:
  /// **'Tasks, files and changes'**
  String get workspaceTooltip;

  /// No description provided for @showSidePanel.
  ///
  /// In en, this message translates to:
  /// **'Show side panel'**
  String get showSidePanel;

  /// No description provided for @hideSidePanel.
  ///
  /// In en, this message translates to:
  /// **'Hide side panel'**
  String get hideSidePanel;

  /// No description provided for @resizeSidePanel.
  ///
  /// In en, this message translates to:
  /// **'Resize side panel'**
  String get resizeSidePanel;

  /// No description provided for @openTaskPage.
  ///
  /// In en, this message translates to:
  /// **'Open the task\'s own page'**
  String get openTaskPage;

  /// No description provided for @openThreadWide.
  ///
  /// In en, this message translates to:
  /// **'Open beside the panel'**
  String get openThreadWide;

  /// No description provided for @threadsSection.
  ///
  /// In en, this message translates to:
  /// **'Threads'**
  String get threadsSection;

  /// No description provided for @threadReplies.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 reply} other{{count} replies}}'**
  String threadReplies(int count);

  /// No description provided for @filterFiles.
  ///
  /// In en, this message translates to:
  /// **'Find in opened folders'**
  String get filterFiles;

  /// No description provided for @refreshFiles.
  ///
  /// In en, this message translates to:
  /// **'Refresh files'**
  String get refreshFiles;

  /// No description provided for @sessionFiles.
  ///
  /// In en, this message translates to:
  /// **'Session files'**
  String get sessionFiles;

  /// No description provided for @sessionFilesTitle.
  ///
  /// In en, this message translates to:
  /// **'Files the agent made or that were sent to it in this session'**
  String get sessionFilesTitle;

  /// No description provided for @sessionFilesEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing here yet'**
  String get sessionFilesEmpty;

  /// No description provided for @sessionFilesUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Update this agent\'s machine to browse session files.'**
  String get sessionFilesUnsupported;

  /// No description provided for @sessionFilesOffline.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read session files. The agent\'s machine may be offline.'**
  String get sessionFilesOffline;

  /// No description provided for @workspaceFiles.
  ///
  /// In en, this message translates to:
  /// **'Workspace files'**
  String get workspaceFiles;

  /// No description provided for @workspaceFilesTitle.
  ///
  /// In en, this message translates to:
  /// **'The agent\'s workspace this session uses'**
  String get workspaceFilesTitle;

  /// No description provided for @filterMatches.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No match in the opened folders} =1{1 match in the opened folders} other{{count} matches in the opened folders}}'**
  String filterMatches(int count);

  /// No description provided for @tabTasks.
  ///
  /// In en, this message translates to:
  /// **'Tasks'**
  String get tabTasks;

  /// No description provided for @tabFiles.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get tabFiles;

  /// No description provided for @tabGit.
  ///
  /// In en, this message translates to:
  /// **'Git'**
  String get tabGit;

  /// No description provided for @tabArtifacts.
  ///
  /// In en, this message translates to:
  /// **'Artifacts'**
  String get tabArtifacts;

  /// No description provided for @artifactRevisionShort.
  ///
  /// In en, this message translates to:
  /// **'r{number}'**
  String artifactRevisionShort(int number);

  /// No description provided for @artifactRevisionLong.
  ///
  /// In en, this message translates to:
  /// **'Revision {number}'**
  String artifactRevisionLong(int number);

  /// No description provided for @artifactFileCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 file} other{{count} files}}'**
  String artifactFileCount(int count);

  /// No description provided for @artifactKindPage.
  ///
  /// In en, this message translates to:
  /// **'Page'**
  String get artifactKindPage;

  /// No description provided for @artifactKindDocument.
  ///
  /// In en, this message translates to:
  /// **'Document'**
  String get artifactKindDocument;

  /// No description provided for @artifactKindSlides.
  ///
  /// In en, this message translates to:
  /// **'Slides'**
  String get artifactKindSlides;

  /// No description provided for @artifactKindSpreadsheet.
  ///
  /// In en, this message translates to:
  /// **'Spreadsheet'**
  String get artifactKindSpreadsheet;

  /// No description provided for @artifactKindImage.
  ///
  /// In en, this message translates to:
  /// **'Image'**
  String get artifactKindImage;

  /// No description provided for @artifactKindPdf.
  ///
  /// In en, this message translates to:
  /// **'PDF'**
  String get artifactKindPdf;

  /// No description provided for @artifactKindCode.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get artifactKindCode;

  /// No description provided for @artifactKindOther.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get artifactKindOther;

  /// No description provided for @artifactStateLatest.
  ///
  /// In en, this message translates to:
  /// **'Latest revision'**
  String get artifactStateLatest;

  /// No description provided for @artifactStateNewer.
  ///
  /// In en, this message translates to:
  /// **'Newer revision available (r{number})'**
  String artifactStateNewer(int number);

  /// No description provided for @artifactStateAgedOut.
  ///
  /// In en, this message translates to:
  /// **'This revision is no longer kept'**
  String get artifactStateAgedOut;

  /// No description provided for @artifactStateUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable. It may have been deleted, or you don\'t have access.'**
  String get artifactStateUnavailable;

  /// No description provided for @artifactStateNotEnabled.
  ///
  /// In en, this message translates to:
  /// **'Artifacts are not enabled on this deployment.'**
  String get artifactStateNotEnabled;

  /// No description provided for @artifactStateFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t check this artifact. Tap to open it.'**
  String get artifactStateFailed;

  /// No description provided for @artifactCardLabel.
  ///
  /// In en, this message translates to:
  /// **'Artifact {title}'**
  String artifactCardLabel(String title);

  /// No description provided for @artifactOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get artifactOpen;

  /// No description provided for @artifactDownload.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get artifactDownload;

  /// No description provided for @artifactDownloadInBrowser.
  ///
  /// In en, this message translates to:
  /// **'Download in browser'**
  String get artifactDownloadInBrowser;

  /// No description provided for @artifactDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading…'**
  String get artifactDownloading;

  /// No description provided for @artifactDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Download failed. Try again.'**
  String get artifactDownloadFailed;

  /// No description provided for @artifactZipDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading {done} of {total} files'**
  String artifactZipDownloading(int done, int total);

  /// No description provided for @artifactZipZipping.
  ///
  /// In en, this message translates to:
  /// **'Zipping {done} of {total} files'**
  String artifactZipZipping(int done, int total);

  /// No description provided for @artifactZipBytes.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total}'**
  String artifactZipBytes(String done, String total);

  /// No description provided for @artifactZipTooLargeTitle.
  ///
  /// In en, this message translates to:
  /// **'Too large to download here'**
  String get artifactZipTooLargeTitle;

  /// No description provided for @artifactZipTooLargeBody.
  ///
  /// In en, this message translates to:
  /// **'This revision has {files} files and {size}. The app zips up to {maxFiles} files and {maxSize}. Download it in the browser instead.'**
  String artifactZipTooLargeBody(
    int files,
    String size,
    int maxFiles,
    String maxSize,
  );

  /// No description provided for @artifactZipMismatch.
  ///
  /// In en, this message translates to:
  /// **'A file didn\'t match this revision, so nothing was saved. Try again.'**
  String get artifactZipMismatch;

  /// No description provided for @artifactOpenInBrowser.
  ///
  /// In en, this message translates to:
  /// **'Open in browser'**
  String get artifactOpenInBrowser;

  /// No description provided for @artifactNoConsole.
  ///
  /// In en, this message translates to:
  /// **'This server\'s console isn\'t known, so the link can\'t be made.'**
  String get artifactNoConsole;

  /// No description provided for @artifactRevisions.
  ///
  /// In en, this message translates to:
  /// **'Revisions'**
  String get artifactRevisions;

  /// No description provided for @artifactRevisionMenu.
  ///
  /// In en, this message translates to:
  /// **'Revision {number}, choose another'**
  String artifactRevisionMenu(int number);

  /// No description provided for @artifactRevisionGone.
  ///
  /// In en, this message translates to:
  /// **'Revision {missing} is no longer kept, so the latest revision (r{number}) is shown.'**
  String artifactRevisionGone(int missing, int number);

  /// No description provided for @artifactNewerAvailable.
  ///
  /// In en, this message translates to:
  /// **'A newer revision (r{number}) is available.'**
  String artifactNewerAvailable(int number);

  /// No description provided for @artifactViewLatest.
  ///
  /// In en, this message translates to:
  /// **'View latest'**
  String get artifactViewLatest;

  /// No description provided for @artifactUpdatedTo.
  ///
  /// In en, this message translates to:
  /// **'Updated to r{number}.'**
  String artifactUpdatedTo(int number);

  /// No description provided for @artifactDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get artifactDismiss;

  /// No description provided for @artifactUpdated.
  ///
  /// In en, this message translates to:
  /// **'Updated {time}'**
  String artifactUpdated(String time);

  /// No description provided for @artifactAudiencePrivate.
  ///
  /// In en, this message translates to:
  /// **'Private'**
  String get artifactAudiencePrivate;

  /// No description provided for @artifactAudienceOrg.
  ///
  /// In en, this message translates to:
  /// **'Organization'**
  String get artifactAudienceOrg;

  /// No description provided for @artifactAudienceExternal.
  ///
  /// In en, this message translates to:
  /// **'External'**
  String get artifactAudienceExternal;

  /// No description provided for @artifactAudienceEditors.
  ///
  /// In en, this message translates to:
  /// **'Agent editors'**
  String get artifactAudienceEditors;

  /// No description provided for @artifactUnavailableTitle.
  ///
  /// In en, this message translates to:
  /// **'Artifact unavailable'**
  String get artifactUnavailableTitle;

  /// No description provided for @artifactUnavailableBody.
  ///
  /// In en, this message translates to:
  /// **'It may have been deleted, or you may not have access.'**
  String get artifactUnavailableBody;

  /// No description provided for @artifactNotEnabledTitle.
  ///
  /// In en, this message translates to:
  /// **'Artifacts are not enabled'**
  String get artifactNotEnabledTitle;

  /// No description provided for @artifactNotEnabledBody.
  ///
  /// In en, this message translates to:
  /// **'Artifacts are not enabled on this deployment, so this artifact can\'t be opened here.'**
  String get artifactNotEnabledBody;

  /// No description provided for @artifactLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'This artifact couldn\'t be loaded. Try again later.'**
  String get artifactLoadFailed;

  /// No description provided for @artifactPreviewFailed.
  ///
  /// In en, this message translates to:
  /// **'This file couldn\'t be previewed'**
  String get artifactPreviewFailed;

  /// No description provided for @artifactNoPreview.
  ///
  /// In en, this message translates to:
  /// **'No preview for this file type'**
  String get artifactNoPreview;

  /// No description provided for @artifactInBrowserTitle.
  ///
  /// In en, this message translates to:
  /// **'Opens outside the app'**
  String get artifactInBrowserTitle;

  /// No description provided for @artifactInBrowserBody.
  ///
  /// In en, this message translates to:
  /// **'This build of the app shows pages in the browser and documents, slides and spreadsheets in the system preview.'**
  String get artifactInBrowserBody;

  /// No description provided for @artifactNotAppBoundBody.
  ///
  /// In en, this message translates to:
  /// **'On iPhone and iPad, the app shows artifacts in place only from the servers it was built for. On this server, pages open in the browser and documents, slides and spreadsheets in the system preview.'**
  String get artifactNotAppBoundBody;

  /// No description provided for @artifactTextTruncated.
  ///
  /// In en, this message translates to:
  /// **'Showing the first {size}. Download the file to see all of it.'**
  String artifactTextTruncated(String size);

  /// No description provided for @artifactViewTable.
  ///
  /// In en, this message translates to:
  /// **'Table'**
  String get artifactViewTable;

  /// No description provided for @artifactViewSource.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get artifactViewSource;

  /// No description provided for @artifactTableRows.
  ///
  /// In en, this message translates to:
  /// **'Showing the first {shown} rows.'**
  String artifactTableRows(String shown);

  /// No description provided for @artifactTableColumns.
  ///
  /// In en, this message translates to:
  /// **'Showing the first {shown} of {total} columns.'**
  String artifactTableColumns(String shown, String total);

  /// No description provided for @artifactTableMore.
  ///
  /// In en, this message translates to:
  /// **'Download the file for the rest.'**
  String get artifactTableMore;

  /// No description provided for @artifactTableEmpty.
  ///
  /// In en, this message translates to:
  /// **'This sheet is empty.'**
  String get artifactTableEmpty;

  /// No description provided for @artifactsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No artifacts yet'**
  String get artifactsEmptyTitle;

  /// No description provided for @artifactsEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Pages, documents and files the agent publishes in this conversation show up here.'**
  String get artifactsEmptyBody;

  /// No description provided for @artifactsLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Artifacts couldn\'t be loaded. Try again later.'**
  String get artifactsLoadFailed;

  /// No description provided for @artifactsMore.
  ///
  /// In en, this message translates to:
  /// **'Show more'**
  String get artifactsMore;

  /// No description provided for @artifactOpenBeside.
  ///
  /// In en, this message translates to:
  /// **'Open in conversation column'**
  String get artifactOpenBeside;

  /// No description provided for @artifactCellularTitle.
  ///
  /// In en, this message translates to:
  /// **'This file is {size}'**
  String artifactCellularTitle(String size);

  /// No description provided for @artifactCellularBody.
  ///
  /// In en, this message translates to:
  /// **'You\'re on a cellular network. Load it now, or wait for Wi-Fi.'**
  String get artifactCellularBody;

  /// No description provided for @artifactCellularLoad.
  ///
  /// In en, this message translates to:
  /// **'Load'**
  String get artifactCellularLoad;

  /// No description provided for @artifactCellularDownloadTitle.
  ///
  /// In en, this message translates to:
  /// **'Download {size} over cellular?'**
  String artifactCellularDownloadTitle(String size);

  /// No description provided for @artifactCellularDownloadBody.
  ///
  /// In en, this message translates to:
  /// **'You\'re on a cellular network. You can turn this question off in Settings.'**
  String get artifactCellularDownloadBody;

  /// No description provided for @artifactHostConsoleTitle.
  ///
  /// In en, this message translates to:
  /// **'Opens in the browser'**
  String get artifactHostConsoleTitle;

  /// No description provided for @artifactHostConsoleBody.
  ///
  /// In en, this message translates to:
  /// **'This deployment\'s console can\'t show pages, documents and spreadsheets in the app yet. Open it in the browser.'**
  String get artifactHostConsoleBody;

  /// No description provided for @artifactHostEntryFailed.
  ///
  /// In en, this message translates to:
  /// **'This artifact couldn\'t be loaded here. Open it in the browser, or download it.'**
  String get artifactHostEntryFailed;

  /// No description provided for @artifactHostEntryOnly.
  ///
  /// In en, this message translates to:
  /// **'Only the first page of this site shows here: the web view on this device can\'t load the rest. Open it in the browser to see all of it.'**
  String get artifactHostEntryOnly;

  /// No description provided for @artifactHostTooLarge.
  ///
  /// In en, this message translates to:
  /// **'This file is too large to preview here.'**
  String get artifactHostTooLarge;

  /// No description provided for @artifactHostCrashedTitle.
  ///
  /// In en, this message translates to:
  /// **'This page stopped working'**
  String get artifactHostCrashedTitle;

  /// No description provided for @artifactHostCrashedBody.
  ///
  /// In en, this message translates to:
  /// **'It may have needed more memory than the app could give it. Reload it, or open it in the browser.'**
  String get artifactHostCrashedBody;

  /// No description provided for @artifactHostOutdatedTitle.
  ///
  /// In en, this message translates to:
  /// **'Update Android System WebView'**
  String get artifactHostOutdatedTitle;

  /// No description provided for @artifactHostOutdatedBody.
  ///
  /// In en, this message translates to:
  /// **'The web view on this device is too old to show artifacts safely in the app. Update Android System WebView from Google Play, or open it in the browser.'**
  String get artifactHostOutdatedBody;

  /// No description provided for @artifactHostFailedBody.
  ///
  /// In en, this message translates to:
  /// **'Check your connection and try again, or open it in the browser.'**
  String get artifactHostFailedBody;

  /// No description provided for @artifactSystemPreview.
  ///
  /// In en, this message translates to:
  /// **'Open in system preview'**
  String get artifactSystemPreview;

  /// No description provided for @artifactOpenWith.
  ///
  /// In en, this message translates to:
  /// **'Open with another app'**
  String get artifactOpenWith;

  /// No description provided for @artifactOpenWithTitle.
  ///
  /// In en, this message translates to:
  /// **'Open with another app?'**
  String get artifactOpenWithTitle;

  /// No description provided for @artifactOpenWithBody.
  ///
  /// In en, this message translates to:
  /// **'The app you pick gets a copy of this file. AgentConnect can\'t take it back or control what that app does with it.'**
  String get artifactOpenWithBody;

  /// No description provided for @artifactOpenWithConfirm.
  ///
  /// In en, this message translates to:
  /// **'Choose app'**
  String get artifactOpenWithConfirm;

  /// No description provided for @artifactOpenWithFailed.
  ///
  /// In en, this message translates to:
  /// **'No app on this device opened the file.'**
  String get artifactOpenWithFailed;

  /// No description provided for @settingsArtifacts.
  ///
  /// In en, this message translates to:
  /// **'Artifacts'**
  String get settingsArtifacts;

  /// No description provided for @settingsAskOnCellular.
  ///
  /// In en, this message translates to:
  /// **'Ask before large files on cellular'**
  String get settingsAskOnCellular;

  /// No description provided for @settingsAskOnCellularFooter.
  ///
  /// In en, this message translates to:
  /// **'Artifact files of 20 MB or more ask first before they load or download over a cellular network.'**
  String get settingsAskOnCellularFooter;

  /// No description provided for @settingsSavedArtifacts.
  ///
  /// In en, this message translates to:
  /// **'Saved artifacts'**
  String get settingsSavedArtifacts;

  /// No description provided for @settingsSavedArtifactsClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get settingsSavedArtifactsClear;

  /// No description provided for @settingsSavedArtifactsFooter.
  ///
  /// In en, this message translates to:
  /// **'Artifacts you open are kept on this device, up to {size}, so Markdown, images, code, tables and PDFs open without a connection. Signing out of an organization removes its copies.'**
  String settingsSavedArtifactsFooter(String size);

  /// No description provided for @artifactOfflineNote.
  ///
  /// In en, this message translates to:
  /// **'Offline — showing a saved copy.'**
  String get artifactOfflineNote;

  /// No description provided for @artifactOfflineTitle.
  ///
  /// In en, this message translates to:
  /// **'You\'re offline'**
  String get artifactOfflineTitle;

  /// No description provided for @artifactOfflineWebBody.
  ///
  /// In en, this message translates to:
  /// **'Pages, documents, slides and spreadsheets need a connection. Saved Markdown, images, code, tables and PDFs open offline.'**
  String get artifactOfflineWebBody;

  /// No description provided for @threadedTasks.
  ///
  /// In en, this message translates to:
  /// **'Threaded tasks'**
  String get threadedTasks;

  /// No description provided for @noTasksTitle.
  ///
  /// In en, this message translates to:
  /// **'No tasks yet'**
  String get noTasksTitle;

  /// No description provided for @noTasksBody.
  ///
  /// In en, this message translates to:
  /// **'Tasks this conversation starts show up here.'**
  String get noTasksBody;

  /// No description provided for @folderEmpty.
  ///
  /// In en, this message translates to:
  /// **'This folder is empty'**
  String get folderEmpty;

  /// No description provided for @fileMissing.
  ///
  /// In en, this message translates to:
  /// **'This file isn\'t there anymore.'**
  String get fileMissing;

  /// No description provided for @binaryFile.
  ///
  /// In en, this message translates to:
  /// **'This file can\'t be shown here.'**
  String get binaryFile;

  /// No description provided for @fileTruncated.
  ///
  /// In en, this message translates to:
  /// **'Showing the first part of this file.'**
  String get fileTruncated;

  /// No description provided for @workspaceOffline.
  ///
  /// In en, this message translates to:
  /// **'The agent\'s daemon is offline. Try again in a moment.'**
  String get workspaceOffline;

  /// No description provided for @workspaceUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This agent\'s workspace can\'t be read here.'**
  String get workspaceUnavailable;

  /// No description provided for @fieldBranch.
  ///
  /// In en, this message translates to:
  /// **'Branch'**
  String get fieldBranch;

  /// No description provided for @fieldBase.
  ///
  /// In en, this message translates to:
  /// **'Base'**
  String get fieldBase;

  /// No description provided for @changes.
  ///
  /// In en, this message translates to:
  /// **'Changes'**
  String get changes;

  /// No description provided for @noChanges.
  ///
  /// In en, this message translates to:
  /// **'No changes'**
  String get noChanges;

  /// No description provided for @notARepo.
  ///
  /// In en, this message translates to:
  /// **'This workspace is not a git repository.'**
  String get notARepo;

  /// No description provided for @commitMessage.
  ///
  /// In en, this message translates to:
  /// **'Commit message'**
  String get commitMessage;

  /// No description provided for @commitFiles.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Commit 1 file} other{Commit {count} files}}'**
  String commitFiles(int count);

  /// No description provided for @committed.
  ///
  /// In en, this message translates to:
  /// **'Committed {sha}'**
  String committed(String sha);

  /// No description provided for @commitFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t commit ({reason}).'**
  String commitFailed(String reason);

  /// No description provided for @agentBusy.
  ///
  /// In en, this message translates to:
  /// **'The agent is busy in its workspace. Try again when it is done.'**
  String get agentBusy;

  /// No description provided for @runSettings.
  ///
  /// In en, this message translates to:
  /// **'Run settings'**
  String get runSettings;

  /// No description provided for @effort.
  ///
  /// In en, this message translates to:
  /// **'Effort'**
  String get effort;

  /// No description provided for @permission.
  ///
  /// In en, this message translates to:
  /// **'Permission'**
  String get permission;

  /// No description provided for @runSettingsFooter.
  ///
  /// In en, this message translates to:
  /// **'Applies from the next turn of this session. Requests the mode still asks about land in Approvals.'**
  String get runSettingsFooter;

  /// No description provided for @runSettingsWaiting.
  ///
  /// In en, this message translates to:
  /// **'Options appear once this session reports them. Send a message or try again in a moment.'**
  String get runSettingsWaiting;

  /// No description provided for @permManual.
  ///
  /// In en, this message translates to:
  /// **'Manual'**
  String get permManual;

  /// No description provided for @permManualBody.
  ///
  /// In en, this message translates to:
  /// **'Asks before edits and commands.'**
  String get permManualBody;

  /// No description provided for @permAcceptEdits.
  ///
  /// In en, this message translates to:
  /// **'Accept edits'**
  String get permAcceptEdits;

  /// No description provided for @permAcceptEditsBody.
  ///
  /// In en, this message translates to:
  /// **'Edits files freely; asks before commands.'**
  String get permAcceptEditsBody;

  /// No description provided for @permPlan.
  ///
  /// In en, this message translates to:
  /// **'Plan'**
  String get permPlan;

  /// No description provided for @permPlanBody.
  ///
  /// In en, this message translates to:
  /// **'Reads and plans; changes nothing.'**
  String get permPlanBody;

  /// No description provided for @permAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get permAuto;

  /// No description provided for @permAutoBody.
  ///
  /// In en, this message translates to:
  /// **'Safe actions run; risky ones ask.'**
  String get permAutoBody;

  /// No description provided for @permBypass.
  ///
  /// In en, this message translates to:
  /// **'Bypass permissions'**
  String get permBypass;

  /// No description provided for @permBypassBody.
  ///
  /// In en, this message translates to:
  /// **'Runs everything without asking.'**
  String get permBypassBody;

  /// No description provided for @effortLow.
  ///
  /// In en, this message translates to:
  /// **'Low'**
  String get effortLow;

  /// No description provided for @effortMedium.
  ///
  /// In en, this message translates to:
  /// **'Medium'**
  String get effortMedium;

  /// No description provided for @effortHigh.
  ///
  /// In en, this message translates to:
  /// **'High'**
  String get effortHigh;

  /// No description provided for @runSettingsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Model, effort and permission'**
  String get runSettingsTooltip;

  /// No description provided for @workspaceRoot.
  ///
  /// In en, this message translates to:
  /// **'Workspace'**
  String get workspaceRoot;

  /// No description provided for @folderItems.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 item} other{{count} items}}'**
  String folderItems(int count);

  /// No description provided for @fileLines.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 line} other{{count} lines}}'**
  String fileLines(int count);

  /// No description provided for @fileFirstLines.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{first line} other{first {count} lines}}'**
  String fileFirstLines(int count);

  /// No description provided for @pdfPages.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 page} other{{count} pages}}'**
  String pdfPages(int count);

  /// No description provided for @filePreview.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get filePreview;

  /// No description provided for @fileSource.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get fileSource;

  /// No description provided for @fileEmpty.
  ///
  /// In en, this message translates to:
  /// **'This file is empty.'**
  String get fileEmpty;

  /// No description provided for @pathIsFolder.
  ///
  /// In en, this message translates to:
  /// **'This path is a folder.'**
  String get pathIsFolder;

  /// No description provided for @loadMore.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get loadMore;

  /// No description provided for @wrapLines.
  ///
  /// In en, this message translates to:
  /// **'Wrap lines'**
  String get wrapLines;

  /// No description provided for @copyContents.
  ///
  /// In en, this message translates to:
  /// **'Copy contents'**
  String get copyContents;

  /// No description provided for @copied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get copied;

  /// No description provided for @previewTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Too large to preview here ({size}).'**
  String previewTooLarge(String size);

  /// No description provided for @previewFailed.
  ///
  /// In en, this message translates to:
  /// **'This file couldn\'t be previewed.'**
  String get previewFailed;

  /// No description provided for @previewNeedsUpdate.
  ///
  /// In en, this message translates to:
  /// **'This agent\'s daemon is too old to send files for preview.'**
  String get previewNeedsUpdate;

  /// No description provided for @gitModified.
  ///
  /// In en, this message translates to:
  /// **'Modified'**
  String get gitModified;

  /// No description provided for @gitAdded.
  ///
  /// In en, this message translates to:
  /// **'Added'**
  String get gitAdded;

  /// No description provided for @gitDeleted.
  ///
  /// In en, this message translates to:
  /// **'Deleted'**
  String get gitDeleted;

  /// No description provided for @gitRenamed.
  ///
  /// In en, this message translates to:
  /// **'Renamed'**
  String get gitRenamed;

  /// No description provided for @folderHasChanges.
  ///
  /// In en, this message translates to:
  /// **'Has changes'**
  String get folderHasChanges;

  /// No description provided for @useSuggestion.
  ///
  /// In en, this message translates to:
  /// **'Use as draft'**
  String get useSuggestion;

  /// No description provided for @fastOn.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get fastOn;

  /// No description provided for @fastOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get fastOff;

  /// No description provided for @cmdStop.
  ///
  /// In en, this message translates to:
  /// **'Stop the running turn'**
  String get cmdStop;

  /// No description provided for @cmdModel.
  ///
  /// In en, this message translates to:
  /// **'Change the model'**
  String get cmdModel;

  /// No description provided for @cmdEffort.
  ///
  /// In en, this message translates to:
  /// **'Change the effort'**
  String get cmdEffort;

  /// No description provided for @cmdPermission.
  ///
  /// In en, this message translates to:
  /// **'Change the approval mode'**
  String get cmdPermission;

  /// No description provided for @cmdFast.
  ///
  /// In en, this message translates to:
  /// **'Turn fast mode on or off'**
  String get cmdFast;

  /// No description provided for @commandUnavailable.
  ///
  /// In en, this message translates to:
  /// **'/{command} isn\'t available here right now.'**
  String commandUnavailable(String command);

  /// No description provided for @fillCrumb.
  ///
  /// In en, this message translates to:
  /// **'FILL FORM · {computer}'**
  String fillCrumb(String computer);

  /// No description provided for @fillFrame.
  ///
  /// In en, this message translates to:
  /// **'Form in a frame from {origin}'**
  String fillFrame(String origin);

  /// No description provided for @fillRequired.
  ///
  /// In en, this message translates to:
  /// **'required'**
  String get fillRequired;

  /// No description provided for @fillAction.
  ///
  /// In en, this message translates to:
  /// **'Fill'**
  String get fillAction;

  /// No description provided for @fillShow.
  ///
  /// In en, this message translates to:
  /// **'Show'**
  String get fillShow;

  /// No description provided for @fillHide.
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get fillHide;

  /// No description provided for @fillPrivacyNote.
  ///
  /// In en, this message translates to:
  /// **'These values go to the website on the computer, never to the agent.'**
  String get fillPrivacyNote;

  /// No description provided for @fillUnmaskedNote.
  ///
  /// In en, this message translates to:
  /// **'These values go to the website on the computer, never to the agent. The website may show a field as you typed it, so later screenshots can include it.'**
  String get fillUnmaskedNote;

  /// No description provided for @fillNotAccepted.
  ///
  /// In en, this message translates to:
  /// **'This answer was not accepted.'**
  String get fillNotAccepted;

  /// No description provided for @fillNotConnected.
  ///
  /// In en, this message translates to:
  /// **'Not connected to this conversation. Your input is kept; try again.'**
  String get fillNotConnected;

  /// No description provided for @fillOutcomeSending.
  ///
  /// In en, this message translates to:
  /// **'Sent to the website…'**
  String get fillOutcomeSending;

  /// No description provided for @fillOutcomeFilled.
  ///
  /// In en, this message translates to:
  /// **'Filled.'**
  String get fillOutcomeFilled;

  /// No description provided for @fillOutcomePartial.
  ///
  /// In en, this message translates to:
  /// **'Partly filled.'**
  String get fillOutcomePartial;

  /// No description provided for @fillOutcomeFailed.
  ///
  /// In en, this message translates to:
  /// **'Not filled.'**
  String get fillOutcomeFailed;

  /// No description provided for @fillOutcomeUncertain.
  ///
  /// In en, this message translates to:
  /// **'It\'s unclear whether the form was filled.'**
  String get fillOutcomeUncertain;

  /// No description provided for @fillOutcomeTargetChanged.
  ///
  /// In en, this message translates to:
  /// **'The page changed before filling; nothing was written.'**
  String get fillOutcomeTargetChanged;

  /// No description provided for @fillOutcomeUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This computer couldn\'t fill the form.'**
  String get fillOutcomeUnsupported;

  /// No description provided for @fillOutcomeCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled; nothing was filled.'**
  String get fillOutcomeCancelled;

  /// No description provided for @fillOutcomeExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired; nothing was filled.'**
  String get fillOutcomeExpired;

  /// No description provided for @elicitCrumb.
  ///
  /// In en, this message translates to:
  /// **'QUESTION'**
  String get elicitCrumb;

  /// No description provided for @elicitProgress.
  ///
  /// In en, this message translates to:
  /// **'{answered}/{total} answered'**
  String elicitProgress(int answered, int total);

  /// No description provided for @elicitDeclineNoAnswer.
  ///
  /// In en, this message translates to:
  /// **'Decline without answering'**
  String get elicitDeclineNoAnswer;

  /// No description provided for @elicitDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get elicitDismiss;

  /// No description provided for @elicitDecline.
  ///
  /// In en, this message translates to:
  /// **'Decline'**
  String get elicitDecline;

  /// No description provided for @elicitSubmit.
  ///
  /// In en, this message translates to:
  /// **'Submit'**
  String get elicitSubmit;

  /// No description provided for @elicitSubmitAnswers.
  ///
  /// In en, this message translates to:
  /// **'Submit answers'**
  String get elicitSubmitAnswers;

  /// No description provided for @elicitConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get elicitConfirm;

  /// No description provided for @elicitOpenLink.
  ///
  /// In en, this message translates to:
  /// **'Open link'**
  String get elicitOpenLink;

  /// No description provided for @elicitRefuseNoOpen.
  ///
  /// In en, this message translates to:
  /// **'Refuse without opening'**
  String get elicitRefuseNoOpen;

  /// No description provided for @elicitOpensBrowser.
  ///
  /// In en, this message translates to:
  /// **'Opens in your browser'**
  String get elicitOpensBrowser;

  /// No description provided for @elicitOptionalNote.
  ///
  /// In en, this message translates to:
  /// **'Optional answers left blank are not sent'**
  String get elicitOptionalNote;

  /// No description provided for @elicitYourAnswer.
  ///
  /// In en, this message translates to:
  /// **'Your answer'**
  String get elicitYourAnswer;

  /// No description provided for @elicitOther.
  ///
  /// In en, this message translates to:
  /// **'Other…'**
  String get elicitOther;

  /// No description provided for @elicitRequired.
  ///
  /// In en, this message translates to:
  /// **'required'**
  String get elicitRequired;

  /// No description provided for @elicitOptional.
  ///
  /// In en, this message translates to:
  /// **'optional'**
  String get elicitOptional;

  /// No description provided for @elicitSent.
  ///
  /// In en, this message translates to:
  /// **'Sent. Waiting for the agent…'**
  String get elicitSent;

  /// No description provided for @elicitAnswerAgain.
  ///
  /// In en, this message translates to:
  /// **'Answer again'**
  String get elicitAnswerAgain;

  /// No description provided for @elicitNotConnected.
  ///
  /// In en, this message translates to:
  /// **'Not connected to this conversation; nothing was sent. Try again.'**
  String get elicitNotConnected;

  /// No description provided for @elicitUnanswerable.
  ///
  /// In en, this message translates to:
  /// **'This question can\'t be answered in this app. Answer it in the web console, or dismiss it.'**
  String get elicitUnanswerable;

  /// No description provided for @elicitAnswered.
  ///
  /// In en, this message translates to:
  /// **'Answered'**
  String get elicitAnswered;

  /// No description provided for @elicitDismissed.
  ///
  /// In en, this message translates to:
  /// **'Dismissed'**
  String get elicitDismissed;

  /// No description provided for @elicitCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get elicitCancelled;

  /// No description provided for @elicitCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get elicitCompleted;

  /// No description provided for @elicitUnrenderable.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t be answered here'**
  String get elicitUnrenderable;

  /// No description provided for @elicitUnanswered.
  ///
  /// In en, this message translates to:
  /// **'Not answered'**
  String get elicitUnanswered;

  /// No description provided for @elicitWarnHttp.
  ///
  /// In en, this message translates to:
  /// **'Not encrypted (http): anything you type on that page can be read in transit.'**
  String get elicitWarnHttp;

  /// No description provided for @elicitWarnUserinfo.
  ///
  /// In en, this message translates to:
  /// **'This link goes to {host}. The text before the @ is not the destination.'**
  String elicitWarnUserinfo(String host);

  /// No description provided for @elicitWarnLookalike.
  ///
  /// In en, this message translates to:
  /// **'This host is not plain ASCII, which can disguise a lookalike domain.'**
  String get elicitWarnLookalike;

  /// No description provided for @elicitNoteNumber.
  ///
  /// In en, this message translates to:
  /// **'Enter a number'**
  String get elicitNoteNumber;

  /// No description provided for @elicitNoteWhole.
  ///
  /// In en, this message translates to:
  /// **'Enter a whole number'**
  String get elicitNoteWhole;

  /// No description provided for @elicitNoteMin.
  ///
  /// In en, this message translates to:
  /// **'Enter {value} or more'**
  String elicitNoteMin(String value);

  /// No description provided for @elicitNoteMax.
  ///
  /// In en, this message translates to:
  /// **'Enter {value} or less'**
  String elicitNoteMax(String value);

  /// No description provided for @elicitNoteMinLength.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Enter at least 1 character} other{Enter at least {count} characters}}'**
  String elicitNoteMinLength(int count);

  /// No description provided for @elicitNoteMaxLength.
  ///
  /// In en, this message translates to:
  /// **'Enter at most {count} characters'**
  String elicitNoteMaxLength(int count);

  /// No description provided for @elicitNoteAnswer.
  ///
  /// In en, this message translates to:
  /// **'Enter an answer'**
  String get elicitNoteAnswer;

  /// No description provided for @elicitNoteEmail.
  ///
  /// In en, this message translates to:
  /// **'Enter an email address'**
  String get elicitNoteEmail;

  /// No description provided for @elicitNoteUri.
  ///
  /// In en, this message translates to:
  /// **'Enter a URL, including its scheme'**
  String get elicitNoteUri;

  /// No description provided for @elicitNoteDate.
  ///
  /// In en, this message translates to:
  /// **'Enter a date as YYYY-MM-DD'**
  String get elicitNoteDate;

  /// No description provided for @elicitNoteDateTime.
  ///
  /// In en, this message translates to:
  /// **'Enter a date and time, e.g. 2025-01-31T09:00:00Z'**
  String get elicitNoteDateTime;

  /// No description provided for @elicitNotePattern.
  ///
  /// In en, this message translates to:
  /// **'Match {pattern}'**
  String elicitNotePattern(String pattern);

  /// No description provided for @elicitNoteCannot.
  ///
  /// In en, this message translates to:
  /// **'This field cannot be answered here'**
  String get elicitNoteCannot;

  /// No description provided for @elicitNoteChooseOne.
  ///
  /// In en, this message translates to:
  /// **'Choose one'**
  String get elicitNoteChooseOne;

  /// No description provided for @elicitSelectExactly.
  ///
  /// In en, this message translates to:
  /// **'Select exactly {count}'**
  String elicitSelectExactly(int count);

  /// No description provided for @elicitSelectRange.
  ///
  /// In en, this message translates to:
  /// **'Select {min}–{max}'**
  String elicitSelectRange(int min, int max);

  /// No description provided for @elicitSelectAtLeast.
  ///
  /// In en, this message translates to:
  /// **'Select at least {count}'**
  String elicitSelectAtLeast(int count);

  /// No description provided for @elicitSelectUpTo.
  ///
  /// In en, this message translates to:
  /// **'Select up to {count}'**
  String elicitSelectUpTo(int count);

  /// No description provided for @elicitSelectAny.
  ///
  /// In en, this message translates to:
  /// **'Select any that apply'**
  String get elicitSelectAny;

  /// No description provided for @mcpApprovalRequired.
  ///
  /// In en, this message translates to:
  /// **'APPROVAL REQUIRED'**
  String get mcpApprovalRequired;

  /// No description provided for @mcpDescription.
  ///
  /// In en, this message translates to:
  /// **'The agent requested this change. Only your approval can execute it.'**
  String get mcpDescription;

  /// No description provided for @mcpApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve and run'**
  String get mcpApprove;

  /// No description provided for @mcpApproving.
  ///
  /// In en, this message translates to:
  /// **'Approving…'**
  String get mcpApproving;

  /// No description provided for @mcpDenying.
  ///
  /// In en, this message translates to:
  /// **'Denying…'**
  String get mcpDenying;

  /// No description provided for @mcpCheckStatus.
  ///
  /// In en, this message translates to:
  /// **'Check status'**
  String get mcpCheckStatus;

  /// No description provided for @mcpChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get mcpChecking;

  /// No description provided for @mcpDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get mcpDismiss;

  /// No description provided for @mcpOutcomeAwaiting.
  ///
  /// In en, this message translates to:
  /// **'Awaiting confirmation'**
  String get mcpOutcomeAwaiting;

  /// No description provided for @mcpOutcomeExecuting.
  ///
  /// In en, this message translates to:
  /// **'Executing…'**
  String get mcpOutcomeExecuting;

  /// No description provided for @mcpOutcomeCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get mcpOutcomeCompleted;

  /// No description provided for @mcpOutcomeFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get mcpOutcomeFailed;

  /// No description provided for @mcpOutcomeAmbiguous.
  ///
  /// In en, this message translates to:
  /// **'Outcome uncertain'**
  String get mcpOutcomeAmbiguous;

  /// No description provided for @mcpOutcomeStale.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get mcpOutcomeStale;

  /// No description provided for @mcpOutcomeUnknown.
  ///
  /// In en, this message translates to:
  /// **'Outcome unknown'**
  String get mcpOutcomeUnknown;

  /// No description provided for @mcpNoteLost.
  ///
  /// In en, this message translates to:
  /// **'The decision response was lost. Check the status to verify whether the operation ran.'**
  String get mcpNoteLost;

  /// No description provided for @mcpNoteAmbiguous.
  ///
  /// In en, this message translates to:
  /// **'The operation may or may not have run. Verify the result manually before retrying it.'**
  String get mcpNoteAmbiguous;

  /// No description provided for @mcpNoteExecuting.
  ///
  /// In en, this message translates to:
  /// **'The operation is still running. Check the status again for its final result.'**
  String get mcpNoteExecuting;

  /// No description provided for @mcpNoteStale.
  ///
  /// In en, this message translates to:
  /// **'The confirmation expired or was superseded before it could run.'**
  String get mcpNoteStale;

  /// No description provided for @mcpErrorNotApplied.
  ///
  /// In en, this message translates to:
  /// **'The decision was not applied. Try again.'**
  String get mcpErrorNotApplied;

  /// No description provided for @mcpErrorResponseLost.
  ///
  /// In en, this message translates to:
  /// **'The decision response was lost. Check the operation status to verify the outcome.'**
  String get mcpErrorResponseLost;

  /// No description provided for @mcpErrorCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not check the operation status.'**
  String get mcpErrorCheckFailed;

  /// No description provided for @capCrumb.
  ///
  /// In en, this message translates to:
  /// **'CAPABILITY REQUEST'**
  String get capCrumb;

  /// No description provided for @capWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for someone to act'**
  String get capWaiting;

  /// No description provided for @capExpires.
  ///
  /// In en, this message translates to:
  /// **'Expires {time}'**
  String capExpires(String time);

  /// No description provided for @capCompletedBy.
  ///
  /// In en, this message translates to:
  /// **'Completed by {name}'**
  String capCompletedBy(String name);

  /// No description provided for @capCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get capCompleted;

  /// No description provided for @capDeclinedBy.
  ///
  /// In en, this message translates to:
  /// **'Declined by {name}'**
  String capDeclinedBy(String name);

  /// No description provided for @capDeclined.
  ///
  /// In en, this message translates to:
  /// **'Declined'**
  String get capDeclined;

  /// No description provided for @capExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired: nobody acted on it in 7 days'**
  String get capExpired;

  /// No description provided for @capWithdrawn.
  ///
  /// In en, this message translates to:
  /// **'Withdrawn by the agent'**
  String get capWithdrawn;

  /// No description provided for @capOutcome.
  ///
  /// In en, this message translates to:
  /// **'What changed: {outcome}'**
  String capOutcome(String outcome);

  /// No description provided for @capNote.
  ///
  /// In en, this message translates to:
  /// **'Their note: {note}'**
  String capNote(String note);

  /// No description provided for @capYouCan.
  ///
  /// In en, this message translates to:
  /// **'You can make this change, or decline it, in the web console.'**
  String get capYouCan;

  /// No description provided for @capYouCanDecline.
  ///
  /// In en, this message translates to:
  /// **'You can decline it in the web console.'**
  String get capYouCanDecline;

  /// No description provided for @capWhoCan.
  ///
  /// In en, this message translates to:
  /// **'People who can: {names}'**
  String capWhoCan(String names);

  /// No description provided for @capNobodyCan.
  ///
  /// In en, this message translates to:
  /// **'Nobody in this organization can make it right now.'**
  String get capNobodyCan;

  /// No description provided for @capStatusUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load where this request stands.'**
  String get capStatusUnavailable;

  /// No description provided for @assistantWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for you'**
  String get assistantWaiting;

  /// No description provided for @assistantMore.
  ///
  /// In en, this message translates to:
  /// **'Only the most recent are shown.'**
  String get assistantMore;

  /// No description provided for @draftKind.
  ///
  /// In en, this message translates to:
  /// **'Draft'**
  String get draftKind;

  /// No description provided for @draftKindTask.
  ///
  /// In en, this message translates to:
  /// **'Suggested task'**
  String get draftKindTask;

  /// No description provided for @draftKindFollowUp.
  ///
  /// In en, this message translates to:
  /// **'Suggested follow-up'**
  String get draftKindFollowUp;

  /// No description provided for @draftExternal.
  ///
  /// In en, this message translates to:
  /// **'External'**
  String get draftExternal;

  /// No description provided for @draftTo.
  ///
  /// In en, this message translates to:
  /// **'Message to {target}'**
  String draftTo(String target);

  /// No description provided for @draftInThread.
  ///
  /// In en, this message translates to:
  /// **'in a thread'**
  String get draftInThread;

  /// No description provided for @draftDmWith.
  ///
  /// In en, this message translates to:
  /// **'DM with {name}'**
  String draftDmWith(String name);

  /// No description provided for @draftApproves.
  ///
  /// In en, this message translates to:
  /// **'{name} approves'**
  String draftApproves(String name);

  /// No description provided for @draftInConversationApproves.
  ///
  /// In en, this message translates to:
  /// **'Anyone who may continue the conversation approves'**
  String get draftInConversationApproves;

  /// No description provided for @draftNoApprover.
  ///
  /// In en, this message translates to:
  /// **'No one can approve it'**
  String get draftNoApprover;

  /// No description provided for @draftExpires.
  ///
  /// In en, this message translates to:
  /// **'Expires {time}'**
  String draftExpires(String time);

  /// No description provided for @draftDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get draftDiscard;

  /// No description provided for @draftDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get draftDismiss;

  /// No description provided for @draftApproveTitle.
  ///
  /// In en, this message translates to:
  /// **'Post this message?'**
  String get draftApproveTitle;

  /// No description provided for @draftApproveBody.
  ///
  /// In en, this message translates to:
  /// **'It goes to {target} now, exactly as written.'**
  String draftApproveBody(String target);

  /// No description provided for @draftDiscardTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard this draft?'**
  String get draftDiscardTitle;

  /// No description provided for @draftDiscardBody.
  ///
  /// In en, this message translates to:
  /// **'Nothing is posted.'**
  String get draftDiscardBody;

  /// No description provided for @proposalApproveTitle.
  ///
  /// In en, this message translates to:
  /// **'Run this now?'**
  String get proposalApproveTitle;

  /// No description provided for @proposalApproveBody.
  ///
  /// In en, this message translates to:
  /// **'It runs as a task and reports back in {place}.'**
  String proposalApproveBody(String place);

  /// No description provided for @proposalTakeTitle.
  ///
  /// In en, this message translates to:
  /// **'Take this follow-up?'**
  String get proposalTakeTitle;

  /// No description provided for @proposalTakeBody.
  ///
  /// In en, this message translates to:
  /// **'It is followed up for you in {place}, and nothing else runs.'**
  String proposalTakeBody(String place);

  /// No description provided for @proposalDenyTitle.
  ///
  /// In en, this message translates to:
  /// **'Deny this proposal?'**
  String get proposalDenyTitle;

  /// No description provided for @proposalDenyBody.
  ///
  /// In en, this message translates to:
  /// **'Nothing is run.'**
  String get proposalDenyBody;

  /// No description provided for @proposalWhy.
  ///
  /// In en, this message translates to:
  /// **'Why: {why}'**
  String proposalWhy(String why);

  /// No description provided for @proposalItem.
  ///
  /// In en, this message translates to:
  /// **'For {title}'**
  String proposalItem(String title);

  /// No description provided for @followUpTakes.
  ///
  /// In en, this message translates to:
  /// **'Takes this follow-up'**
  String get followUpTakes;

  /// No description provided for @followUpFirstCheck.
  ///
  /// In en, this message translates to:
  /// **'First check {time}'**
  String followUpFirstCheck(String time);

  /// No description provided for @followUpNoCheck.
  ///
  /// In en, this message translates to:
  /// **'No check until it is messaged'**
  String get followUpNoCheck;

  /// No description provided for @followUpWatches.
  ///
  /// In en, this message translates to:
  /// **'Watches {url}'**
  String followUpWatches(String url);

  /// No description provided for @draftOutSucceeded.
  ///
  /// In en, this message translates to:
  /// **'Posted.'**
  String get draftOutSucceeded;

  /// No description provided for @draftOutDenied.
  ///
  /// In en, this message translates to:
  /// **'Discarded. Nothing was posted.'**
  String get draftOutDenied;

  /// No description provided for @draftOutFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t post: {reason}. Nothing was sent.'**
  String draftOutFailed(String reason);

  /// No description provided for @draftOutUnknownReason.
  ///
  /// In en, this message translates to:
  /// **'unknown error'**
  String get draftOutUnknownReason;

  /// No description provided for @draftOutUnknown.
  ///
  /// In en, this message translates to:
  /// **'Not sure this went through. Check the conversation; it won\'t be posted again.'**
  String get draftOutUnknown;

  /// No description provided for @draftOutExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired. Nothing was posted.'**
  String get draftOutExpired;

  /// No description provided for @draftOutDecided.
  ///
  /// In en, this message translates to:
  /// **'Already decided.'**
  String get draftOutDecided;

  /// No description provided for @draftOutGone.
  ///
  /// In en, this message translates to:
  /// **'No longer waiting for approval.'**
  String get draftOutGone;

  /// No description provided for @draftOutUnconfirmedWaiting.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t confirm the decision. It is still waiting for approval.'**
  String get draftOutUnconfirmedWaiting;

  /// No description provided for @draftOutUnconfirmedGone.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t confirm the decision, and it is no longer waiting. Check the destination; it may have been posted.'**
  String get draftOutUnconfirmedGone;

  /// No description provided for @proposalOutExecuting.
  ///
  /// In en, this message translates to:
  /// **'Approved. It runs as a task and reports back in {place}.'**
  String proposalOutExecuting(String place);

  /// No description provided for @proposalOutSucceeded.
  ///
  /// In en, this message translates to:
  /// **'Approved. It ran and reported back in {place}.'**
  String proposalOutSucceeded(String place);

  /// No description provided for @proposalOutDenied.
  ///
  /// In en, this message translates to:
  /// **'Denied. Nothing was run.'**
  String get proposalOutDenied;

  /// No description provided for @proposalOutFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t run: {reason}. Nothing was run.'**
  String proposalOutFailed(String reason);

  /// No description provided for @proposalOutUnknown.
  ///
  /// In en, this message translates to:
  /// **'Not sure this went through. Check {place}; it won\'t be run again.'**
  String proposalOutUnknown(String place);

  /// No description provided for @proposalOutExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired. Nothing was run.'**
  String get proposalOutExpired;

  /// No description provided for @proposalOutUnconfirmedGone.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t confirm the decision, and it is no longer waiting. Check {place}; it may have started.'**
  String proposalOutUnconfirmedGone(String place);

  /// No description provided for @proposalOutTaken.
  ///
  /// In en, this message translates to:
  /// **'Approved. The follow-up was taken; it reports back in {place}.'**
  String proposalOutTaken(String place);

  /// No description provided for @proposalOutNotTaken.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t take the follow-up: {reason}.'**
  String proposalOutNotTaken(String reason);

  /// No description provided for @proposalOutDeniedFollowUp.
  ///
  /// In en, this message translates to:
  /// **'Denied. No follow-up was taken.'**
  String get proposalOutDeniedFollowUp;

  /// No description provided for @draftBusy.
  ///
  /// In en, this message translates to:
  /// **'The agent already runs as many tasks as it may. The proposal is still waiting.'**
  String get draftBusy;

  /// No description provided for @draftDecideFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t decide. Try again.'**
  String get draftDecideFailed;

  /// No description provided for @draftUpgradeDaemon.
  ///
  /// In en, this message translates to:
  /// **'Upgrade this agent\'s daemon to decide drafts here.'**
  String get draftUpgradeDaemon;

  /// No description provided for @attach.
  ///
  /// In en, this message translates to:
  /// **'Attach'**
  String get attach;

  /// No description provided for @attachPhotos.
  ///
  /// In en, this message translates to:
  /// **'Photo library'**
  String get attachPhotos;

  /// No description provided for @attachCamera.
  ///
  /// In en, this message translates to:
  /// **'Take photo'**
  String get attachCamera;

  /// No description provided for @attachFiles.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get attachFiles;

  /// No description provided for @attachOneImageNote.
  ///
  /// In en, this message translates to:
  /// **'This conversation takes one image per message. Files aren\'t supported here.'**
  String get attachOneImageNote;

  /// No description provided for @attachPickFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open that.'**
  String get attachPickFailed;

  /// No description provided for @attachLimit.
  ///
  /// In en, this message translates to:
  /// **'Up to {count, plural, =1{1 attachment} other{{count} attachments}} per message.'**
  String attachLimit(int count);

  /// No description provided for @attachTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Too large to send'**
  String get attachTooLarge;

  /// No description provided for @attachUploading.
  ///
  /// In en, this message translates to:
  /// **'Uploading…'**
  String get attachUploading;

  /// No description provided for @attachUnreadable.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read image'**
  String get attachUnreadable;

  /// No description provided for @attachUploadsUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Uploads unavailable'**
  String get attachUploadsUnavailable;

  /// No description provided for @attachDaemonTooOld.
  ///
  /// In en, this message translates to:
  /// **'Agent\'s daemon too old'**
  String get attachDaemonTooOld;

  /// No description provided for @attachNetwork.
  ///
  /// In en, this message translates to:
  /// **'No connection'**
  String get attachNetwork;

  /// No description provided for @attachFailed.
  ///
  /// In en, this message translates to:
  /// **'Upload failed'**
  String get attachFailed;

  /// No description provided for @attachNeedsRelay.
  ///
  /// In en, this message translates to:
  /// **'Files with previews need an updated chat relay. Remove the images or try later.'**
  String get attachNeedsRelay;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @approvalPending.
  ///
  /// In en, this message translates to:
  /// **'Pending approval'**
  String get approvalPending;

  /// No description provided for @approvalRevoked.
  ///
  /// In en, this message translates to:
  /// **'Revoked'**
  String get approvalRevoked;

  /// No description provided for @approvalApproved.
  ///
  /// In en, this message translates to:
  /// **'Approved'**
  String get approvalApproved;

  /// No description provided for @approvalLabel.
  ///
  /// In en, this message translates to:
  /// **'Approval'**
  String get approvalLabel;

  /// No description provided for @approvalSource.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get approvalSource;

  /// No description provided for @approvalSourceOwner.
  ///
  /// In en, this message translates to:
  /// **'An owner'**
  String get approvalSourceOwner;

  /// No description provided for @approvalSourceSystem.
  ///
  /// In en, this message translates to:
  /// **'System (managed daemon)'**
  String get approvalSourceSystem;

  /// No description provided for @approvalSourceLegacy.
  ///
  /// In en, this message translates to:
  /// **'Approved before approval was required'**
  String get approvalSourceLegacy;

  /// No description provided for @approvalChanged.
  ///
  /// In en, this message translates to:
  /// **'Changed'**
  String get approvalChanged;

  /// No description provided for @approvalChangedBy.
  ///
  /// In en, this message translates to:
  /// **'Changed by'**
  String get approvalChangedBy;

  /// No description provided for @approvalByYou.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get approvalByYou;

  /// No description provided for @approvalPendingBody.
  ///
  /// In en, this message translates to:
  /// **'This daemon won\'t run the organization\'s agents or get their data or credentials until an organization owner approves it.'**
  String get approvalPendingBody;

  /// No description provided for @approvalRevokedBody.
  ///
  /// In en, this message translates to:
  /// **'An owner revoked this daemon. It won\'t run the organization\'s agents or get their data or credentials until an owner approves it again.'**
  String get approvalRevokedBody;

  /// No description provided for @approvalOwnerHint.
  ///
  /// In en, this message translates to:
  /// **'As an owner, you can approve it in the web console.'**
  String get approvalOwnerHint;

  /// No description provided for @openInConsole.
  ///
  /// In en, this message translates to:
  /// **'Open in console'**
  String get openInConsole;

  /// No description provided for @daemonStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get daemonStatus;

  /// No description provided for @daemonHost.
  ///
  /// In en, this message translates to:
  /// **'Host'**
  String get daemonHost;

  /// No description provided for @daemonVersion.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get daemonVersion;

  /// No description provided for @copyText.
  ///
  /// In en, this message translates to:
  /// **'Copy text'**
  String get copyText;

  /// No description provided for @shareMessage.
  ///
  /// In en, this message translates to:
  /// **'Share link to message'**
  String get shareMessage;

  /// No description provided for @shareSession.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get shareSession;

  /// No description provided for @copyLink.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get copyLink;

  /// No description provided for @shareVia.
  ///
  /// In en, this message translates to:
  /// **'Share…'**
  String get shareVia;

  /// No description provided for @shareTitle.
  ///
  /// In en, this message translates to:
  /// **'Share “{title}”'**
  String shareTitle(String title);

  /// No description provided for @whoCanSee.
  ///
  /// In en, this message translates to:
  /// **'Who can see it'**
  String get whoCanSee;

  /// No description provided for @headerPeople.
  ///
  /// In en, this message translates to:
  /// **'People in this session'**
  String get headerPeople;

  /// No description provided for @headerAgents.
  ///
  /// In en, this message translates to:
  /// **'Agents'**
  String get headerAgents;

  /// No description provided for @conversationAgentsLabel.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Agent: {names}} other{Agents: {names}}}'**
  String conversationAgentsLabel(int count, String names);

  /// No description provided for @recordUnavailable.
  ///
  /// In en, this message translates to:
  /// **'{agent}\'s record can\'t be read right now.'**
  String recordUnavailable(String agent);

  /// No description provided for @focusedAgent.
  ///
  /// In en, this message translates to:
  /// **'Shown now'**
  String get focusedAgent;

  /// No description provided for @viewingRecordOf.
  ///
  /// In en, this message translates to:
  /// **'Viewing {agent}\'s record, with its tool steps'**
  String viewingRecordOf(String agent);

  /// No description provided for @headerPeopleSection.
  ///
  /// In en, this message translates to:
  /// **'People'**
  String get headerPeopleSection;

  /// No description provided for @openAgentNamed.
  ///
  /// In en, this message translates to:
  /// **'Open {agent}'**
  String openAgentNamed(String agent);

  /// No description provided for @requestsWaiting.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 request waiting for you} other{{count} requests waiting for you}}'**
  String requestsWaiting(int count);

  /// No description provided for @approvalRequests.
  ///
  /// In en, this message translates to:
  /// **'Approval requests'**
  String get approvalRequests;

  /// No description provided for @openPlaceIn.
  ///
  /// In en, this message translates to:
  /// **'Open {place} in {platform}'**
  String openPlaceIn(String place, String platform);

  /// No description provided for @coordinatorTip.
  ///
  /// In en, this message translates to:
  /// **'Coordinator: delegates work to threaded tasks'**
  String get coordinatorTip;

  /// No description provided for @taskOfOpen.
  ///
  /// In en, this message translates to:
  /// **'Open the conversation this task belongs to: {title}'**
  String taskOfOpen(String title);

  /// No description provided for @stopTask.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get stopTask;

  /// No description provided for @stopTaskTitle.
  ///
  /// In en, this message translates to:
  /// **'Stop this task?'**
  String get stopTaskTitle;

  /// No description provided for @stopTaskBody.
  ///
  /// In en, this message translates to:
  /// **'This interrupts what the task is doing now. It doesn\'t undo anything it already did.'**
  String get stopTaskBody;

  /// No description provided for @visibilityEveryone.
  ///
  /// In en, this message translates to:
  /// **'Everyone'**
  String get visibilityEveryone;

  /// No description provided for @visibilityEveryoneBody.
  ///
  /// In en, this message translates to:
  /// **'Everyone in your organization can see this session.'**
  String get visibilityEveryoneBody;

  /// No description provided for @visibilityPrivate.
  ///
  /// In en, this message translates to:
  /// **'Private'**
  String get visibilityPrivate;

  /// No description provided for @visibilityPrivateBody.
  ///
  /// In en, this message translates to:
  /// **'Only you can see this session.'**
  String get visibilityPrivateBody;

  /// No description provided for @visibilityEditors.
  ///
  /// In en, this message translates to:
  /// **'People who can edit this agent'**
  String get visibilityEditors;

  /// No description provided for @visibilityEditorsBody.
  ///
  /// In en, this message translates to:
  /// **'Only people who can edit this agent can see this session.'**
  String get visibilityEditorsBody;

  /// No description provided for @visibilityPrivateSharedOwnerBody.
  ///
  /// In en, this message translates to:
  /// **'Only you and {count, plural, =1{the member} other{the {count} members}} you shared it with can see this session.'**
  String visibilityPrivateSharedOwnerBody(int count);

  /// No description provided for @visibilityPrivateSharedBody.
  ///
  /// In en, this message translates to:
  /// **'Only its owner and the members it\'s shared with can see this session.'**
  String get visibilityPrivateSharedBody;

  /// No description provided for @visibilitySchedule.
  ///
  /// In en, this message translates to:
  /// **'People who can see this schedule'**
  String get visibilitySchedule;

  /// No description provided for @visibilityScheduleBody.
  ///
  /// In en, this message translates to:
  /// **'Only people who can see this schedule can see this session.'**
  String get visibilityScheduleBody;

  /// No description provided for @visibilityOwners.
  ///
  /// In en, this message translates to:
  /// **'Organization owners'**
  String get visibilityOwners;

  /// No description provided for @visibilityOwnersBody.
  ///
  /// In en, this message translates to:
  /// **'Only organization owners can see this session.'**
  String get visibilityOwnersBody;

  /// No description provided for @sessionSharePeople.
  ///
  /// In en, this message translates to:
  /// **'People with access'**
  String get sessionSharePeople;

  /// No description provided for @sessionShareOwner.
  ///
  /// In en, this message translates to:
  /// **'Owner'**
  String get sessionShareOwner;

  /// No description provided for @sessionShareYou.
  ///
  /// In en, this message translates to:
  /// **'{name} (you)'**
  String sessionShareYou(String name);

  /// No description provided for @visibilityExternal.
  ///
  /// In en, this message translates to:
  /// **'{provider} members'**
  String visibilityExternal(String provider);

  /// No description provided for @visibilityRepo.
  ///
  /// In en, this message translates to:
  /// **'Anyone who can access the repository can see this session.'**
  String get visibilityRepo;

  /// No description provided for @visibilityChannel.
  ///
  /// In en, this message translates to:
  /// **'Anyone who can access the channel can see this session.'**
  String get visibilityChannel;

  /// No description provided for @visibilityConversation.
  ///
  /// In en, this message translates to:
  /// **'Anyone who can access the conversation can see this session.'**
  String get visibilityConversation;

  /// No description provided for @visibilityUnverified.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t verify {provider} access, so this session stays hidden.'**
  String visibilityUnverified(String provider);

  /// No description provided for @visibilityWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the agent\'s machine to confirm the change'**
  String get visibilityWaiting;

  /// No description provided for @visibilityChangeFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t change who can see it. Try again.'**
  String get visibilityChangeFailed;

  /// No description provided for @makePrivateTitle.
  ///
  /// In en, this message translates to:
  /// **'Make this session private?'**
  String get makePrivateTitle;

  /// No description provided for @makePrivate.
  ///
  /// In en, this message translates to:
  /// **'Make private'**
  String get makePrivate;

  /// No description provided for @makePrivateNativeMemory.
  ///
  /// In en, this message translates to:
  /// **'Making this session private hides the transcript from other members right away. It doesn’t affect agent memory, since this runtime’s built-in memory has no per-session controls. Things the agent learns here may still appear in other sessions.'**
  String get makePrivateNativeMemory;

  /// No description provided for @makePrivateManagedMemory.
  ///
  /// In en, this message translates to:
  /// **'Making this session private hides the transcript immediately and stops it from updating shared agent memory once the agent\'s machine confirms. Anything the agent already learned while it was visible to everyone stays in memory.'**
  String get makePrivateManagedMemory;

  /// No description provided for @makePrivateNativeMemoryShared.
  ///
  /// In en, this message translates to:
  /// **'Making this session private hides the transcript right away from other members, except the people it\'s shared with, who keep access. It doesn’t affect agent memory, since this runtime’s built-in memory has no per-session controls. Things the agent learns here may still appear in other sessions.'**
  String get makePrivateNativeMemoryShared;

  /// No description provided for @makePrivateManagedMemoryShared.
  ///
  /// In en, this message translates to:
  /// **'Making this session private hides the transcript immediately from everyone except the people it\'s shared with, who keep access, and stops it from updating shared agent memory once the agent\'s machine confirms. Anything the agent already learned while it was visible to everyone stays in memory.'**
  String get makePrivateManagedMemoryShared;

  /// No description provided for @audiencePrivate.
  ///
  /// In en, this message translates to:
  /// **'Only you (and people you add) can open this link.'**
  String get audiencePrivate;

  /// No description provided for @audienceOrg.
  ///
  /// In en, this message translates to:
  /// **'Anyone in {org} can open this link.'**
  String audienceOrg(String org);

  /// No description provided for @audienceExternal.
  ///
  /// In en, this message translates to:
  /// **'People in this conversation\'s channel can open this link.'**
  String get audienceExternal;

  /// No description provided for @linkNotFoundTitle.
  ///
  /// In en, this message translates to:
  /// **'Can\'t open this link'**
  String get linkNotFoundTitle;

  /// No description provided for @linkNotFoundBody.
  ///
  /// In en, this message translates to:
  /// **'The conversation doesn\'t exist, or this sign-in can\'t see it.'**
  String get linkNotFoundBody;

  /// No description provided for @replyInThread.
  ///
  /// In en, this message translates to:
  /// **'Reply in thread'**
  String get replyInThread;

  /// No description provided for @replyInThreadHint.
  ///
  /// In en, this message translates to:
  /// **'Reply in thread…'**
  String get replyInThreadHint;

  /// No description provided for @replyInThreadNote.
  ///
  /// In en, this message translates to:
  /// **'Goes to the coordinator in this thread'**
  String get replyInThreadNote;

  /// No description provided for @slackCoordinatorReplyNote.
  ///
  /// In en, this message translates to:
  /// **'Posts to Slack and continues the coordinator'**
  String get slackCoordinatorReplyNote;

  /// No description provided for @threadTitle.
  ///
  /// In en, this message translates to:
  /// **'Thread'**
  String get threadTitle;

  /// No description provided for @taskThread.
  ///
  /// In en, this message translates to:
  /// **'Task'**
  String get taskThread;

  /// No description provided for @taskStarting.
  ///
  /// In en, this message translates to:
  /// **'Starting'**
  String get taskStarting;

  /// No description provided for @threadNotReadable.
  ///
  /// In en, this message translates to:
  /// **'Only people who can view this task can read its thread.'**
  String get threadNotReadable;

  /// No description provided for @threadMissing.
  ///
  /// In en, this message translates to:
  /// **'This thread isn\'t there anymore.'**
  String get threadMissing;

  /// No description provided for @repliedToThread.
  ///
  /// In en, this message translates to:
  /// **'Replied to a thread: {title}'**
  String repliedToThread(String title);

  /// No description provided for @inThread.
  ///
  /// In en, this message translates to:
  /// **'In thread: {excerpt}'**
  String inThread(String excerpt);

  /// No description provided for @lastReplyAgo.
  ///
  /// In en, this message translates to:
  /// **'last reply {time}'**
  String lastReplyAgo(String time);

  /// No description provided for @menuBarSignedOut.
  ///
  /// In en, this message translates to:
  /// **'Not signed in'**
  String get menuBarSignedOut;

  /// No description provided for @menuBarAllQuiet.
  ///
  /// In en, this message translates to:
  /// **'All quiet'**
  String get menuBarAllQuiet;

  /// No description provided for @menuBarNeedYou.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 needs you} other{{count} need you}}'**
  String menuBarNeedYou(int count);

  /// No description provided for @menuBarRunning.
  ///
  /// In en, this message translates to:
  /// **'{count} running'**
  String menuBarRunning(int count);

  /// No description provided for @menuBarNeedsTitle.
  ///
  /// In en, this message translates to:
  /// **'Needs you'**
  String get menuBarNeedsTitle;

  /// No description provided for @menuBarNeedsEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing needs you'**
  String get menuBarNeedsEmpty;

  /// No description provided for @menuBarNeedsMore.
  ///
  /// In en, this message translates to:
  /// **'{count} more in AgentConnect…'**
  String menuBarNeedsMore(int count);

  /// No description provided for @menuBarApprovalRow.
  ///
  /// In en, this message translates to:
  /// **'{agent} needs approval'**
  String menuBarApprovalRow(String agent);

  /// No description provided for @menuBarWaitingRow.
  ///
  /// In en, this message translates to:
  /// **'{agent} is waiting for you'**
  String menuBarWaitingRow(String agent);

  /// No description provided for @menuBarAgentsMore.
  ///
  /// In en, this message translates to:
  /// **'{count} more…'**
  String menuBarAgentsMore(int count);

  /// No description provided for @menuBarWorking.
  ///
  /// In en, this message translates to:
  /// **'working'**
  String get menuBarWorking;

  /// No description provided for @menuBarOpen.
  ///
  /// In en, this message translates to:
  /// **'Open AgentConnect'**
  String get menuBarOpen;

  /// No description provided for @menuBarQuit.
  ///
  /// In en, this message translates to:
  /// **'Quit AgentConnect'**
  String get menuBarQuit;

  /// No description provided for @noticeWaitingTitle.
  ///
  /// In en, this message translates to:
  /// **'{agent} is waiting for you'**
  String noticeWaitingTitle(String agent);

  /// No description provided for @noticeApprovalTitle.
  ///
  /// In en, this message translates to:
  /// **'{agent} needs your approval'**
  String noticeApprovalTitle(String agent);

  /// No description provided for @noticeFinishedTitle.
  ///
  /// In en, this message translates to:
  /// **'{agent} replied'**
  String noticeFinishedTitle(String agent);

  /// No description provided for @noticeOfflineTitle.
  ///
  /// In en, this message translates to:
  /// **'{agent} went offline'**
  String noticeOfflineTitle(String agent);

  /// No description provided for @noticeOfflineBody.
  ///
  /// In en, this message translates to:
  /// **'It can\'t take new work until its machine is back.'**
  String get noticeOfflineBody;

  /// No description provided for @desktopSelectAgent.
  ///
  /// In en, this message translates to:
  /// **'Select an agent'**
  String get desktopSelectAgent;

  /// No description provided for @desktopSelectAgentBody.
  ///
  /// In en, this message translates to:
  /// **'Choose an agent to see its status, channels and recent sessions.'**
  String get desktopSelectAgentBody;

  /// No description provided for @macAlertsFooter.
  ///
  /// In en, this message translates to:
  /// **'A notification when an agent replies in a web chat you started (it turns unread), a conversation starts waiting for you, an approval request arrives, or an agent goes offline. It names the agent and the conversation, never message text. AgentConnect keeps watching from the menu bar after you close the window.'**
  String get macAlertsFooter;

  /// No description provided for @macOpenSystemSettings.
  ///
  /// In en, this message translates to:
  /// **'Open System Settings'**
  String get macOpenSystemSettings;

  /// No description provided for @menuSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings…'**
  String get menuSettings;

  /// No description provided for @menuFile.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get menuFile;

  /// No description provided for @menuNewChat.
  ///
  /// In en, this message translates to:
  /// **'New Chat'**
  String get menuNewChat;

  /// No description provided for @menuCloseWindow.
  ///
  /// In en, this message translates to:
  /// **'Close Window'**
  String get menuCloseWindow;

  /// No description provided for @menuEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get menuEdit;

  /// No description provided for @menuUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get menuUndo;

  /// No description provided for @menuRedo.
  ///
  /// In en, this message translates to:
  /// **'Redo'**
  String get menuRedo;

  /// No description provided for @menuCut.
  ///
  /// In en, this message translates to:
  /// **'Cut'**
  String get menuCut;

  /// No description provided for @menuCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get menuCopy;

  /// No description provided for @menuPaste.
  ///
  /// In en, this message translates to:
  /// **'Paste'**
  String get menuPaste;

  /// No description provided for @menuSelectAll.
  ///
  /// In en, this message translates to:
  /// **'Select All'**
  String get menuSelectAll;

  /// No description provided for @menuView.
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get menuView;

  /// No description provided for @menuBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get menuBack;

  /// No description provided for @menuSwitchAppearance.
  ///
  /// In en, this message translates to:
  /// **'Switch Appearance'**
  String get menuSwitchAppearance;

  /// No description provided for @menuWindow.
  ///
  /// In en, this message translates to:
  /// **'Window'**
  String get menuWindow;

  /// No description provided for @macAlertsUnsignedTitle.
  ///
  /// In en, this message translates to:
  /// **'macOS didn\'t allow notifications'**
  String get macAlertsUnsignedTitle;

  /// No description provided for @macAlertsUnsignedBody.
  ///
  /// In en, this message translates to:
  /// **'It refused without asking you. Bring AgentConnect to the front and try again. If it keeps happening, this copy of the app may not be one macOS can identify (an unsigned build).'**
  String get macAlertsUnsignedBody;

  /// No description provided for @signInWithBrowser.
  ///
  /// In en, this message translates to:
  /// **'Sign in with browser'**
  String get signInWithBrowser;

  /// No description provided for @signInWithQr.
  ///
  /// In en, this message translates to:
  /// **'Sign in with QR code'**
  String get signInWithQr;

  /// No description provided for @qrScanTitle.
  ///
  /// In en, this message translates to:
  /// **'Scan sign-in code'**
  String get qrScanTitle;

  /// No description provided for @qrScanHint.
  ///
  /// In en, this message translates to:
  /// **'On your computer, open Profile → Devices → Add device and point the camera at the code.'**
  String get qrScanHint;

  /// No description provided for @qrTorchOn.
  ///
  /// In en, this message translates to:
  /// **'Turn on the flashlight'**
  String get qrTorchOn;

  /// No description provided for @qrTorchOff.
  ///
  /// In en, this message translates to:
  /// **'Turn off the flashlight'**
  String get qrTorchOff;

  /// No description provided for @qrCameraDenied.
  ///
  /// In en, this message translates to:
  /// **'Allow camera access in Settings, or sign in with the browser'**
  String get qrCameraDenied;

  /// No description provided for @qrCameraUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The camera can\'t be used right now. Sign in with the browser instead.'**
  String get qrCameraUnavailable;

  /// No description provided for @qrServerTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in to the server at {host}?'**
  String qrServerTitle(String host);

  /// No description provided for @qrServerBody.
  ///
  /// In en, this message translates to:
  /// **'Continue only if your organization runs AgentConnect there.'**
  String get qrServerBody;

  /// No description provided for @qrContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get qrContinue;

  /// No description provided for @qrConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting to {host}…'**
  String qrConnecting(String host);

  /// No description provided for @qrConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm on your computer'**
  String get qrConfirmTitle;

  /// No description provided for @qrConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Your computer asks whether {device} may sign in. Choose Sign in there.'**
  String qrConfirmBody(String device);

  /// No description provided for @qrConfirmMatch.
  ///
  /// In en, this message translates to:
  /// **'Your computer asks whether {device} may sign in. Pick this number there:'**
  String qrConfirmMatch(String device);

  /// No description provided for @qrMatchNumberLabel.
  ///
  /// In en, this message translates to:
  /// **'Number to pick on your computer: {number}'**
  String qrMatchNumberLabel(String number);

  /// No description provided for @qrThisDevice.
  ///
  /// In en, this message translates to:
  /// **'this phone'**
  String get qrThisDevice;

  /// No description provided for @qrReviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Signed in to {org}'**
  String qrReviewTitle(String org);

  /// No description provided for @qrReviewAs.
  ///
  /// In en, this message translates to:
  /// **'as {name}'**
  String qrReviewAs(String name);

  /// No description provided for @qrReviewServer.
  ///
  /// In en, this message translates to:
  /// **'on {host}'**
  String qrReviewServer(String host);

  /// No description provided for @qrReviewViewOnly.
  ///
  /// In en, this message translates to:
  /// **'View only: this sign-in can\'t make changes.'**
  String get qrReviewViewOnly;

  /// No description provided for @qrReviewHint.
  ///
  /// In en, this message translates to:
  /// **'If this isn\'t your account or organization, cancel and the sign-in is removed.'**
  String get qrReviewHint;

  /// No description provided for @qrOpenOrg.
  ///
  /// In en, this message translates to:
  /// **'Open {org}'**
  String qrOpenOrg(String org);

  /// No description provided for @qrScanAgain.
  ///
  /// In en, this message translates to:
  /// **'Scan again'**
  String get qrScanAgain;

  /// No description provided for @qrClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get qrClose;

  /// No description provided for @qrErrNotACode.
  ///
  /// In en, this message translates to:
  /// **'This is not a sign-in code'**
  String get qrErrNotACode;

  /// No description provided for @qrErrUpdateApp.
  ///
  /// In en, this message translates to:
  /// **'Update the app to use this code'**
  String get qrErrUpdateApp;

  /// No description provided for @qrErrNetwork.
  ///
  /// In en, this message translates to:
  /// **'Can\'t reach the server at {host}. Check your connection and try again.'**
  String qrErrNetwork(String host);

  /// No description provided for @qrErrUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This server does not support QR sign-in yet'**
  String get qrErrUnsupported;

  /// No description provided for @qrErrMismatch.
  ///
  /// In en, this message translates to:
  /// **'This code does not match its server'**
  String get qrErrMismatch;

  /// No description provided for @qrErrExpired.
  ///
  /// In en, this message translates to:
  /// **'This code has expired. Show a new code on your computer'**
  String get qrErrExpired;

  /// No description provided for @qrErrUsed.
  ///
  /// In en, this message translates to:
  /// **'This code was already used. If that wasn\'t you, check Devices in your profile'**
  String get qrErrUsed;

  /// No description provided for @qrErrInvalid.
  ///
  /// In en, this message translates to:
  /// **'This code isn\'t valid. Show a new code on your computer'**
  String get qrErrInvalid;

  /// No description provided for @qrErrDenied.
  ///
  /// In en, this message translates to:
  /// **'Sign-in was cancelled on your computer'**
  String get qrErrDenied;

  /// No description provided for @qrErrNotMember.
  ///
  /// In en, this message translates to:
  /// **'You are no longer a member of that organization'**
  String get qrErrNotMember;

  /// No description provided for @qrErrRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Too many sign-in attempts. Wait a minute and try again'**
  String get qrErrRateLimited;

  /// No description provided for @switchOrganization.
  ///
  /// In en, this message translates to:
  /// **'Switch organization'**
  String get switchOrganization;

  /// No description provided for @orgSignedIn.
  ///
  /// In en, this message translates to:
  /// **'Signed in'**
  String get orgSignedIn;

  /// No description provided for @orgSwitchSso.
  ///
  /// In en, this message translates to:
  /// **'{org} requires single sign-on. Please sign in with the browser'**
  String orgSwitchSso(String org);

  /// No description provided for @orgSwitchBrowser.
  ///
  /// In en, this message translates to:
  /// **'Sign in to {org} with the browser'**
  String orgSwitchBrowser(String org);

  /// No description provided for @orgSwitchFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open {org}. Try again.'**
  String orgSwitchFailed(String org);

  /// No description provided for @orgSwitchRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Too many organization switches. Try again later, or sign in with the browser.'**
  String get orgSwitchRateLimited;

  /// No description provided for @orgListFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your other organizations on {server}.'**
  String orgListFailed(String server);

  /// No description provided for @artifactShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get artifactShare;

  /// No description provided for @shareArtifactTitle.
  ///
  /// In en, this message translates to:
  /// **'Share “{title}”'**
  String shareArtifactTitle(String title);

  /// No description provided for @shareLatestHeading.
  ///
  /// In en, this message translates to:
  /// **'Latest revision link'**
  String get shareLatestHeading;

  /// No description provided for @shareLatestHint.
  ///
  /// In en, this message translates to:
  /// **'Always opens the newest revision (now r{number}).'**
  String shareLatestHint(int number);

  /// No description provided for @shareRevisionHeading.
  ///
  /// In en, this message translates to:
  /// **'Link to revision {number}'**
  String shareRevisionHeading(int number);

  /// No description provided for @shareRevisionHint.
  ///
  /// In en, this message translates to:
  /// **'Stays on revision {number}, even after newer revisions are published.'**
  String shareRevisionHint(int number);

  /// No description provided for @shareUseRevision.
  ///
  /// In en, this message translates to:
  /// **'Use r{number}\'s own link instead'**
  String shareUseRevision(int number);

  /// No description provided for @shareUseLatest.
  ///
  /// In en, this message translates to:
  /// **'Use the latest revision link instead'**
  String get shareUseLatest;

  /// No description provided for @shareAudienceLabel.
  ///
  /// In en, this message translates to:
  /// **'Who can open it'**
  String get shareAudienceLabel;

  /// No description provided for @shareSegmentOrg.
  ///
  /// In en, this message translates to:
  /// **'Org members'**
  String get shareSegmentOrg;

  /// No description provided for @shareSegmentPublic.
  ///
  /// In en, this message translates to:
  /// **'Anyone'**
  String get shareSegmentPublic;

  /// No description provided for @shareAudienceOrg.
  ///
  /// In en, this message translates to:
  /// **'Everyone in {org}'**
  String shareAudienceOrg(String org);

  /// No description provided for @shareAudienceOrgHint.
  ///
  /// In en, this message translates to:
  /// **'People signed in to {org} can open it.'**
  String shareAudienceOrgHint(String org);

  /// No description provided for @shareAudiencePublic.
  ///
  /// In en, this message translates to:
  /// **'Anyone with the link'**
  String get shareAudiencePublic;

  /// No description provided for @shareAudiencePublicHint.
  ///
  /// In en, this message translates to:
  /// **'No sign-in needed.'**
  String get shareAudiencePublicHint;

  /// No description provided for @shareYourOrg.
  ///
  /// In en, this message translates to:
  /// **'your organization'**
  String get shareYourOrg;

  /// No description provided for @sharePublicNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'Only the artifact\'s owner or an organization owner can share it with anyone.'**
  String get sharePublicNotAllowed;

  /// No description provided for @shareAudienceLocked.
  ///
  /// In en, this message translates to:
  /// **'Only the artifact\'s owner or an organization owner can change who can open it.'**
  String get shareAudienceLocked;

  /// No description provided for @shareRecallNotice.
  ///
  /// In en, this message translates to:
  /// **'Anyone with the link can open and download this revision. Copies already downloaded can\'t be recalled, even after you turn the link off.'**
  String get shareRecallNotice;

  /// No description provided for @shareRecallNoticeLatest.
  ///
  /// In en, this message translates to:
  /// **'Anyone with the link can open and download this artifact. Copies already downloaded can\'t be recalled, even after you turn the link off.'**
  String get shareRecallNoticeLatest;

  /// No description provided for @shareLatestNotice.
  ///
  /// In en, this message translates to:
  /// **'Anyone with this link will also see future revisions as soon as they\'re published.'**
  String get shareLatestNotice;

  /// No description provided for @shareShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get shareShare;

  /// No description provided for @shareSharePublic.
  ///
  /// In en, this message translates to:
  /// **'Share publicly'**
  String get shareSharePublic;

  /// No description provided for @shareSameAddress.
  ///
  /// In en, this message translates to:
  /// **'This link was shared before. Sharing it again brings back the same address.'**
  String get shareSameAddress;

  /// No description provided for @shareAlreadyOn.
  ///
  /// In en, this message translates to:
  /// **'This link was already on for {audience}.'**
  String shareAlreadyOn(String audience);

  /// No description provided for @shareCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get shareCopy;

  /// No description provided for @shareMakePublicTitle.
  ///
  /// In en, this message translates to:
  /// **'Make this link public?'**
  String get shareMakePublicTitle;

  /// No description provided for @shareMakePublic.
  ///
  /// In en, this message translates to:
  /// **'Make public'**
  String get shareMakePublic;

  /// No description provided for @shareTurnOff.
  ///
  /// In en, this message translates to:
  /// **'Turn off'**
  String get shareTurnOff;

  /// No description provided for @shareTurnOffTitle.
  ///
  /// In en, this message translates to:
  /// **'Turn off this link?'**
  String get shareTurnOffTitle;

  /// No description provided for @shareTurnOffBody.
  ///
  /// In en, this message translates to:
  /// **'It will stop working immediately for everyone who has it. Sharing it again brings back the same address.'**
  String get shareTurnOffBody;

  /// No description provided for @shareTurnOffLegacyBody.
  ///
  /// In en, this message translates to:
  /// **'It will stop working immediately for everyone who has it, and it can\'t be turned on again.'**
  String get shareTurnOffLegacyBody;

  /// No description provided for @shareReset.
  ///
  /// In en, this message translates to:
  /// **'Reset link'**
  String get shareReset;

  /// No description provided for @shareResetTitle.
  ///
  /// In en, this message translates to:
  /// **'Give this link a new address?'**
  String get shareResetTitle;

  /// No description provided for @shareResetBody.
  ///
  /// In en, this message translates to:
  /// **'The old address will stop working immediately, so anyone who has it will need the new one.'**
  String get shareResetBody;

  /// No description provided for @shareOtherLinks.
  ///
  /// In en, this message translates to:
  /// **'Other open links ({count})'**
  String shareOtherLinks(int count);

  /// No description provided for @shareOlderLinks.
  ///
  /// In en, this message translates to:
  /// **'Older links ({count})'**
  String shareOlderLinks(int count);

  /// No description provided for @shareOlderHint.
  ///
  /// In en, this message translates to:
  /// **'Created before links could be viewed again, so their addresses can\'t be copied. You can still turn them off.'**
  String get shareOlderHint;

  /// No description provided for @shareKindLatest.
  ///
  /// In en, this message translates to:
  /// **'Latest revision'**
  String get shareKindLatest;

  /// No description provided for @shareKindRevision.
  ///
  /// In en, this message translates to:
  /// **'Revision {number}'**
  String shareKindRevision(int number);

  /// No description provided for @shareEnabledBy.
  ///
  /// In en, this message translates to:
  /// **'Turned on by {who}'**
  String shareEnabledBy(String who);

  /// No description provided for @shareEnabledByAt.
  ///
  /// In en, this message translates to:
  /// **'Turned on by {who} · {time}'**
  String shareEnabledByAt(String who, String time);

  /// No description provided for @shareCreatedBy.
  ///
  /// In en, this message translates to:
  /// **'Created by {who}'**
  String shareCreatedBy(String who);

  /// No description provided for @shareCreatedByAt.
  ///
  /// In en, this message translates to:
  /// **'Created by {who} · {time}'**
  String shareCreatedByAt(String who, String time);

  /// No description provided for @shareYou.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get shareYou;

  /// No description provided for @shareUnknownPerson.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get shareUnknownPerson;

  /// No description provided for @shareListFailed.
  ///
  /// In en, this message translates to:
  /// **'Links couldn\'t be loaded. Try again later.'**
  String get shareListFailed;

  /// No description provided for @shareForbidden.
  ///
  /// In en, this message translates to:
  /// **'Only the artifact\'s owner or an organization owner can do this.'**
  String get shareForbidden;

  /// No description provided for @shareNotReady.
  ///
  /// In en, this message translates to:
  /// **'This revision is still uploading. Try again in a moment.'**
  String get shareNotReady;

  /// No description provided for @shareLegacyReset.
  ///
  /// In en, this message translates to:
  /// **'This link was created before links could be reset. Turn it off instead.'**
  String get shareLegacyReset;

  /// No description provided for @shareGone.
  ///
  /// In en, this message translates to:
  /// **'This link or revision is no longer available.'**
  String get shareGone;

  /// No description provided for @shareFailed.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Try again.'**
  String get shareFailed;

  /// No description provided for @sharePanelAdd.
  ///
  /// In en, this message translates to:
  /// **'Add people or groups'**
  String get sharePanelAdd;

  /// No description provided for @sharePanelAddSearch.
  ///
  /// In en, this message translates to:
  /// **'Name, email, or platform:workspace:user'**
  String get sharePanelAddSearch;

  /// No description provided for @sharePanelAddRole.
  ///
  /// In en, this message translates to:
  /// **'Role for people or groups you add'**
  String get sharePanelAddRole;

  /// No description provided for @sharePanelAddChat.
  ///
  /// In en, this message translates to:
  /// **'Add {identity}'**
  String sharePanelAddChat(String identity);

  /// No description provided for @sharePanelNotLinked.
  ///
  /// In en, this message translates to:
  /// **'Takes effect once linked'**
  String get sharePanelNotLinked;

  /// No description provided for @sharePanelGroup.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get sharePanelGroup;

  /// No description provided for @sharePanelNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No one matches. A chat user who hasn’t linked an account can be added as platform:workspace:user.'**
  String get sharePanelNoMatches;

  /// No description provided for @sharePanelMembersFailed.
  ///
  /// In en, this message translates to:
  /// **'Members couldn’t be loaded. You can still add a chat user as platform:workspace:user.'**
  String get sharePanelMembersFailed;

  /// No description provided for @sharePanelPeople.
  ///
  /// In en, this message translates to:
  /// **'People with access'**
  String get sharePanelPeople;

  /// No description provided for @sharePanelOwner.
  ///
  /// In en, this message translates to:
  /// **'Owner'**
  String get sharePanelOwner;

  /// No description provided for @sharePanelYouName.
  ///
  /// In en, this message translates to:
  /// **'{name} (you)'**
  String sharePanelYouName(String name);

  /// No description provided for @sharePanelOrgOwners.
  ///
  /// In en, this message translates to:
  /// **'Organization owners'**
  String get sharePanelOrgOwners;

  /// No description provided for @sharePanelOrgOwnersHint.
  ///
  /// In en, this message translates to:
  /// **'This artifact has no owner, so organization owners manage it.'**
  String get sharePanelOrgOwnersHint;

  /// No description provided for @sharePanelPlatformUser.
  ///
  /// In en, this message translates to:
  /// **'{platform} user'**
  String sharePanelPlatformUser(String platform);

  /// No description provided for @sharePanelOrganization.
  ///
  /// In en, this message translates to:
  /// **'Everyone in {org}'**
  String sharePanelOrganization(String org);

  /// No description provided for @sharePanelConversation.
  ///
  /// In en, this message translates to:
  /// **'Members of the {place} conversation'**
  String sharePanelConversation(String place);

  /// No description provided for @sharePanelConversationHint.
  ///
  /// In en, this message translates to:
  /// **'The conversation it was created in'**
  String get sharePanelConversationHint;

  /// No description provided for @sharePanelAgentEditors.
  ///
  /// In en, this message translates to:
  /// **'Editors of {agent}'**
  String sharePanelAgentEditors(String agent);

  /// No description provided for @sharePanelDeletedAgent.
  ///
  /// In en, this message translates to:
  /// **'a deleted agent'**
  String get sharePanelDeletedAgent;

  /// No description provided for @sharePanelAgentEditorsHint.
  ///
  /// In en, this message translates to:
  /// **'Everyone who can edit this agent'**
  String get sharePanelAgentEditorsHint;

  /// No description provided for @sharePanelViewer.
  ///
  /// In en, this message translates to:
  /// **'Viewer'**
  String get sharePanelViewer;

  /// No description provided for @sharePanelEditor.
  ///
  /// In en, this message translates to:
  /// **'Editor'**
  String get sharePanelEditor;

  /// No description provided for @sharePanelRoleOf.
  ///
  /// In en, this message translates to:
  /// **'Role for {name}'**
  String sharePanelRoleOf(String name);

  /// No description provided for @sharePanelTransfer.
  ///
  /// In en, this message translates to:
  /// **'Transfer ownership'**
  String get sharePanelTransfer;

  /// No description provided for @sharePanelRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get sharePanelRemove;

  /// No description provided for @sharePanelGeneral.
  ///
  /// In en, this message translates to:
  /// **'General access'**
  String get sharePanelGeneral;

  /// No description provided for @sharePanelTierRestricted.
  ///
  /// In en, this message translates to:
  /// **'Restricted'**
  String get sharePanelTierRestricted;

  /// No description provided for @sharePanelTierConversation.
  ///
  /// In en, this message translates to:
  /// **'Anyone in the {place} conversation'**
  String sharePanelTierConversation(String place);

  /// No description provided for @sharePanelTierOrganization.
  ///
  /// In en, this message translates to:
  /// **'Everyone in {org}'**
  String sharePanelTierOrganization(String org);

  /// No description provided for @sharePanelTierLink.
  ///
  /// In en, this message translates to:
  /// **'Anyone with the link'**
  String get sharePanelTierLink;

  /// No description provided for @sharePanelTierRestrictedHint.
  ///
  /// In en, this message translates to:
  /// **'Only people with access can open it.'**
  String get sharePanelTierRestrictedHint;

  /// No description provided for @sharePanelTierConversationHint.
  ///
  /// In en, this message translates to:
  /// **'Current members of the conversation it was created in can open it.'**
  String get sharePanelTierConversationHint;

  /// No description provided for @sharePanelTierOrganizationHint.
  ///
  /// In en, this message translates to:
  /// **'Any member of {org} can open it.'**
  String sharePanelTierOrganizationHint(String org);

  /// No description provided for @sharePanelTierLinkHint.
  ///
  /// In en, this message translates to:
  /// **'Anyone with the link can open it, without signing in.'**
  String get sharePanelTierLinkHint;

  /// No description provided for @sharePanelTierRole.
  ///
  /// In en, this message translates to:
  /// **'Role for general access'**
  String get sharePanelTierRole;

  /// No description provided for @sharePanelReadOnly.
  ///
  /// In en, this message translates to:
  /// **'Only the owner can change who has access.'**
  String get sharePanelReadOnly;

  /// No description provided for @sharePanelCopyLink.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get sharePanelCopyLink;

  /// No description provided for @sharePanelLinkUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The public link couldn’t be read. Try again in a moment.'**
  String get sharePanelLinkUnavailable;

  /// No description provided for @sharePanelRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}?'**
  String sharePanelRemoveTitle(String name);

  /// No description provided for @sharePanelRemoveBody.
  ///
  /// In en, this message translates to:
  /// **'{name} will lose the access this entry gives, unless general access still includes them.'**
  String sharePanelRemoveBody(String name);

  /// No description provided for @sharePanelRemoveSelfBody.
  ///
  /// In en, this message translates to:
  /// **'You will lose the access this entry gives you, and may no longer be able to open it.'**
  String get sharePanelRemoveSelfBody;

  /// No description provided for @sharePanelTransferTitle.
  ///
  /// In en, this message translates to:
  /// **'Make {name} the owner?'**
  String sharePanelTransferTitle(String name);

  /// No description provided for @sharePanelTransferBody.
  ///
  /// In en, this message translates to:
  /// **'This takes effect immediately, and you will stay on the list as an editor.'**
  String get sharePanelTransferBody;

  /// No description provided for @sharePanelTransferOtherBody.
  ///
  /// In en, this message translates to:
  /// **'This takes effect immediately.'**
  String get sharePanelTransferOtherBody;

  /// No description provided for @sharePanelTransferAction.
  ///
  /// In en, this message translates to:
  /// **'Transfer'**
  String get sharePanelTransferAction;

  /// No description provided for @sharePanelNarrowTitle.
  ///
  /// In en, this message translates to:
  /// **'Change general access?'**
  String get sharePanelNarrowTitle;

  /// No description provided for @sharePanelNarrowAction.
  ///
  /// In en, this message translates to:
  /// **'Change access'**
  String get sharePanelNarrowAction;

  /// No description provided for @sharePanelLoseConversationToRestricted.
  ///
  /// In en, this message translates to:
  /// **'Members of the {place} conversation who aren’t on the list will lose access.'**
  String sharePanelLoseConversationToRestricted(String place);

  /// No description provided for @sharePanelLoseOrganizationToRestricted.
  ///
  /// In en, this message translates to:
  /// **'Members of {org} who aren’t on the list will lose access.'**
  String sharePanelLoseOrganizationToRestricted(String org);

  /// No description provided for @sharePanelLoseOrganizationToConversation.
  ///
  /// In en, this message translates to:
  /// **'Members of {org} who aren’t in the {place} conversation or on the list will lose access.'**
  String sharePanelLoseOrganizationToConversation(String org, String place);

  /// No description provided for @sharePanelLoseLinkToRestricted.
  ///
  /// In en, this message translates to:
  /// **'Anyone with the link who isn’t on the list will lose access.'**
  String get sharePanelLoseLinkToRestricted;

  /// No description provided for @sharePanelLoseLinkToConversation.
  ///
  /// In en, this message translates to:
  /// **'Anyone with the link who isn’t in the {place} conversation or on the list will lose access.'**
  String sharePanelLoseLinkToConversation(String place);

  /// No description provided for @sharePanelLoseLinkToOrganization.
  ///
  /// In en, this message translates to:
  /// **'People outside {org} who have the link will lose access.'**
  String sharePanelLoseLinkToOrganization(String org);

  /// No description provided for @sharePanelLinkStops.
  ///
  /// In en, this message translates to:
  /// **'The public link stops working. Choosing Anyone with the link again brings back the same address.'**
  String get sharePanelLinkStops;

  /// No description provided for @sharePanelPublicTitle.
  ///
  /// In en, this message translates to:
  /// **'Share with anyone who has the link?'**
  String get sharePanelPublicTitle;

  /// No description provided for @sharePanelPublicRecall.
  ///
  /// In en, this message translates to:
  /// **'Anyone with the link can open and download this artifact. Copies already downloaded can’t be recalled, even after you change this.'**
  String get sharePanelPublicRecall;

  /// No description provided for @sharePanelPublicLatest.
  ///
  /// In en, this message translates to:
  /// **'Anyone with the link will also see future revisions as soon as they’re published.'**
  String get sharePanelPublicLatest;

  /// No description provided for @sharePanelPublicAction.
  ///
  /// In en, this message translates to:
  /// **'Share with anyone'**
  String get sharePanelPublicAction;

  /// No description provided for @sharePanelErrForbidden.
  ///
  /// In en, this message translates to:
  /// **'Your role on this artifact doesn’t allow this.'**
  String get sharePanelErrForbidden;

  /// No description provided for @sharePanelErrOwner.
  ///
  /// In en, this message translates to:
  /// **'This person is already the owner.'**
  String get sharePanelErrOwner;

  /// No description provided for @sharePanelErrNotMember.
  ///
  /// In en, this message translates to:
  /// **'Only members of {org} can be added.'**
  String sharePanelErrNotMember(String org);

  /// No description provided for @sharePanelErrIdentityShape.
  ///
  /// In en, this message translates to:
  /// **'Enter a chat user as platform:workspace:user.'**
  String get sharePanelErrIdentityShape;

  /// No description provided for @sharePanelErrUnknownConversation.
  ///
  /// In en, this message translates to:
  /// **'That conversation is no longer available.'**
  String get sharePanelErrUnknownConversation;

  /// No description provided for @sharePanelErrAgentEditorsFixed.
  ///
  /// In en, this message translates to:
  /// **'An agent’s editors can’t be added; you can only change their role or remove them.'**
  String get sharePanelErrAgentEditorsFixed;

  /// No description provided for @sharePanelErrTransferInvalid.
  ///
  /// In en, this message translates to:
  /// **'Ownership can only go to a member already on the list.'**
  String get sharePanelErrTransferInvalid;

  /// No description provided for @sharePanelErrChanged.
  ///
  /// In en, this message translates to:
  /// **'The owner changed in the meantime. Try again.'**
  String get sharePanelErrChanged;

  /// No description provided for @sharePanelErrNoConversation.
  ///
  /// In en, this message translates to:
  /// **'This artifact wasn’t created in a conversation.'**
  String get sharePanelErrNoConversation;

  /// No description provided for @sharePanelErrGone.
  ///
  /// In en, this message translates to:
  /// **'This artifact is no longer available.'**
  String get sharePanelErrGone;

  /// No description provided for @sharePanelFixedLinks.
  ///
  /// In en, this message translates to:
  /// **'Fixed-revision links ({count})'**
  String sharePanelFixedLinks(int count);

  /// No description provided for @sharePanelFixedHint.
  ///
  /// In en, this message translates to:
  /// **'Each link stays on its own revision, for example one sent for sign-off.'**
  String get sharePanelFixedHint;

  /// No description provided for @sharePanelCreateLink.
  ///
  /// In en, this message translates to:
  /// **'Create link'**
  String get sharePanelCreateLink;

  /// No description provided for @sharePanelMembersOnly.
  ///
  /// In en, this message translates to:
  /// **'Members only'**
  String get sharePanelMembersOnly;

  /// No description provided for @sharedArtifactTitle.
  ///
  /// In en, this message translates to:
  /// **'Shared artifact'**
  String get sharedArtifactTitle;

  /// No description provided for @sharedLatestRevision.
  ///
  /// In en, this message translates to:
  /// **'Latest revision (r{number})'**
  String sharedLatestRevision(int number);

  /// No description provided for @sharedUgc.
  ///
  /// In en, this message translates to:
  /// **'User-generated content'**
  String get sharedUgc;

  /// No description provided for @sharedUgcBody.
  ///
  /// In en, this message translates to:
  /// **'Created by this organization\'s users and agents, not by AgentConnect. Don\'t enter passwords or other sensitive information.'**
  String get sharedUgcBody;

  /// No description provided for @sharedNotEnabledBody.
  ///
  /// In en, this message translates to:
  /// **'Artifacts are not enabled on this deployment, so this link can\'t be opened here.'**
  String get sharedNotEnabledBody;

  /// No description provided for @sharedRevokedTitle.
  ///
  /// In en, this message translates to:
  /// **'This link has been turned off'**
  String get sharedRevokedTitle;

  /// No description provided for @sharedRevokedBody.
  ///
  /// In en, this message translates to:
  /// **'Whoever shared it has turned it off. Ask them for a new link.'**
  String get sharedRevokedBody;

  /// No description provided for @sharedNotFoundTitle.
  ///
  /// In en, this message translates to:
  /// **'This link doesn\'t work'**
  String get sharedNotFoundTitle;

  /// No description provided for @sharedNotFoundBody.
  ///
  /// In en, this message translates to:
  /// **'It may be mistyped, or what it shared is no longer available.'**
  String get sharedNotFoundBody;

  /// No description provided for @sharedMembersOnlyTitle.
  ///
  /// In en, this message translates to:
  /// **'Members of that organization only'**
  String get sharedMembersOnlyTitle;

  /// No description provided for @sharedMembersOnlyBody.
  ///
  /// In en, this message translates to:
  /// **'None of the organizations signed in here shared this link. If you\'re a member, add that organization in Settings, or open the link in the browser.'**
  String get sharedMembersOnlyBody;

  /// No description provided for @sharedSignInBody.
  ///
  /// In en, this message translates to:
  /// **'This link is open to members of the organization that shared it. Sign in to that organization here, or open the link in the browser.'**
  String get sharedSignInBody;

  /// No description provided for @sharedFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'This link couldn\'t be opened'**
  String get sharedFailedTitle;

  /// No description provided for @sharedFailedBody.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Check your connection and try again.'**
  String get sharedFailedBody;

  /// No description provided for @artifactsTitle.
  ///
  /// In en, this message translates to:
  /// **'Artifacts'**
  String get artifactsTitle;

  /// No description provided for @recentArtifacts.
  ///
  /// In en, this message translates to:
  /// **'Recent artifacts'**
  String get recentArtifacts;

  /// No description provided for @artifactsScopeOrg.
  ///
  /// In en, this message translates to:
  /// **'Organization'**
  String get artifactsScopeOrg;

  /// No description provided for @artifactsScopeMine.
  ///
  /// In en, this message translates to:
  /// **'Mine'**
  String get artifactsScopeMine;

  /// No description provided for @artifactsType.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get artifactsType;

  /// No description provided for @artifactsAllTypes.
  ///
  /// In en, this message translates to:
  /// **'All types'**
  String get artifactsAllTypes;

  /// No description provided for @artifactsPublicOnly.
  ///
  /// In en, this message translates to:
  /// **'Publicly shared'**
  String get artifactsPublicOnly;

  /// No description provided for @artifactsSharedPublic.
  ///
  /// In en, this message translates to:
  /// **'Public link'**
  String get artifactsSharedPublic;

  /// No description provided for @artifactsSharedOrg.
  ///
  /// In en, this message translates to:
  /// **'Shared with members'**
  String get artifactsSharedOrg;

  /// No description provided for @artifactsNoMatchesTitle.
  ///
  /// In en, this message translates to:
  /// **'No artifacts match these filters'**
  String get artifactsNoMatchesTitle;

  /// No description provided for @artifactsPageEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'When an agent publishes a page, document or file, it appears here.'**
  String get artifactsPageEmptyBody;

  /// No description provided for @artifactActionsFor.
  ///
  /// In en, this message translates to:
  /// **'Actions for “{title}”'**
  String artifactActionsFor(String title);

  /// No description provided for @artifactForkOf.
  ///
  /// In en, this message translates to:
  /// **'Fork of {title}'**
  String artifactForkOf(String title);

  /// No description provided for @artifactForkOfHidden.
  ///
  /// In en, this message translates to:
  /// **'Fork of an artifact'**
  String get artifactForkOfHidden;

  /// No description provided for @artifactRename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get artifactRename;

  /// No description provided for @artifactRenameTitle.
  ///
  /// In en, this message translates to:
  /// **'Rename artifact'**
  String get artifactRenameTitle;

  /// No description provided for @artifactRenameLabel.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get artifactRenameLabel;

  /// No description provided for @artifactChangeAudience.
  ///
  /// In en, this message translates to:
  /// **'Change who can see it'**
  String get artifactChangeAudience;

  /// No description provided for @artifactAudiencePrivateChoice.
  ///
  /// In en, this message translates to:
  /// **'Private (only the owner)'**
  String get artifactAudiencePrivateChoice;

  /// No description provided for @artifactAudienceSharesKept.
  ///
  /// In en, this message translates to:
  /// **'Existing share links stay on. Turn them off in Share.'**
  String get artifactAudienceSharesKept;

  /// No description provided for @artifactAudienceFixed.
  ///
  /// In en, this message translates to:
  /// **'Visibility is set by the session it was created in and can\'t be changed.'**
  String get artifactAudienceFixed;

  /// No description provided for @artifactChanged.
  ///
  /// In en, this message translates to:
  /// **'This artifact changed in the meantime. Try again.'**
  String get artifactChanged;

  /// No description provided for @artifactGone.
  ///
  /// In en, this message translates to:
  /// **'This artifact no longer exists.'**
  String get artifactGone;

  /// No description provided for @artifactDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get artifactDelete;

  /// No description provided for @artifactDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete “{title}”?'**
  String artifactDeleteTitle(String title);

  /// No description provided for @artifactDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'This deletes the artifact, all of its revisions and all of its share links at once. Links stop working for everyone who has them. This can\'t be undone.'**
  String get artifactDeleteBody;

  /// No description provided for @desktopSelectArtifact.
  ///
  /// In en, this message translates to:
  /// **'Select an artifact'**
  String get desktopSelectArtifact;

  /// No description provided for @desktopSelectArtifactBody.
  ///
  /// In en, this message translates to:
  /// **'Choose an artifact on the left to view it here.'**
  String get desktopSelectArtifactBody;

  /// No description provided for @artifactRenameSave.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get artifactRenameSave;

  /// No description provided for @allArtifacts.
  ///
  /// In en, this message translates to:
  /// **'All artifacts'**
  String get allArtifacts;

  /// No description provided for @artifactEditWithAgent.
  ///
  /// In en, this message translates to:
  /// **'Edit with agent'**
  String get artifactEditWithAgent;

  /// No description provided for @artifactFork.
  ///
  /// In en, this message translates to:
  /// **'Fork'**
  String get artifactFork;

  /// No description provided for @artifactEditPrompt.
  ///
  /// In en, this message translates to:
  /// **'Update artifact `{id}` (latest revision r{revision}): '**
  String artifactEditPrompt(String id, int revision);

  /// No description provided for @editPickTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit “{title}” with an agent'**
  String editPickTitle(String title);

  /// No description provided for @editPickAgentDeleted.
  ///
  /// In en, this message translates to:
  /// **'The agent that created this artifact was deleted. Choose another agent to edit it with.'**
  String get editPickAgentDeleted;

  /// No description provided for @editPickAgentUnavailable.
  ///
  /// In en, this message translates to:
  /// **'You can’t use the agent that created this artifact. Choose another agent to edit it with.'**
  String get editPickAgentUnavailable;

  /// No description provided for @editPick.
  ///
  /// In en, this message translates to:
  /// **'Choose an agent'**
  String get editPick;

  /// No description provided for @editPickNoAgents.
  ///
  /// In en, this message translates to:
  /// **'You don’t have any agents available to edit it with.'**
  String get editPickNoAgents;

  /// No description provided for @editPickOpen.
  ///
  /// In en, this message translates to:
  /// **'Open chat'**
  String get editPickOpen;

  /// No description provided for @forkTitle.
  ///
  /// In en, this message translates to:
  /// **'Fork “{title}”?'**
  String forkTitle(String title);

  /// No description provided for @forkOlder.
  ///
  /// In en, this message translates to:
  /// **'Older revisions can’t be edited. This will fork revision {number} into your own copy, visible only to you.'**
  String forkOlder(int number);

  /// No description provided for @forkAgentDeleted.
  ///
  /// In en, this message translates to:
  /// **'The agent that created this artifact was deleted, so it can’t be edited. This will fork revision {number} into your own copy, visible only to you.'**
  String forkAgentDeleted(int number);

  /// No description provided for @forkAgentUnavailable.
  ///
  /// In en, this message translates to:
  /// **'You can’t use the agent that created this artifact, so you can’t edit it. This will fork revision {number} into your own copy, visible only to you.'**
  String forkAgentUnavailable(int number);

  /// No description provided for @forkNoChange.
  ///
  /// In en, this message translates to:
  /// **'You can’t edit this artifact. This will fork revision {number} into your own copy, visible only to you.'**
  String forkNoChange(int number);

  /// No description provided for @forkOpensWith.
  ///
  /// In en, this message translates to:
  /// **'It will open alongside a new chat with {agent}.'**
  String forkOpensWith(String agent);

  /// No description provided for @forkOpensBeside.
  ///
  /// In en, this message translates to:
  /// **'It will open alongside a new chat with its agent.'**
  String get forkOpensBeside;

  /// No description provided for @forkPick.
  ///
  /// In en, this message translates to:
  /// **'Choose an agent to work on this fork'**
  String get forkPick;

  /// No description provided for @forkNoAgents.
  ///
  /// In en, this message translates to:
  /// **'You don’t have any agents available to work on this fork.'**
  String get forkNoAgents;

  /// No description provided for @forkForking.
  ///
  /// In en, this message translates to:
  /// **'Forking…'**
  String get forkForking;

  /// No description provided for @forkErrorAgentRequired.
  ///
  /// In en, this message translates to:
  /// **'This artifact’s agent isn’t available to you. Choose an agent to work on the fork.'**
  String get forkErrorAgentRequired;

  /// No description provided for @forkErrorAgentInvalid.
  ///
  /// In en, this message translates to:
  /// **'You can’t use that agent. Choose another one.'**
  String get forkErrorAgentInvalid;

  /// No description provided for @forkErrorChanged.
  ///
  /// In en, this message translates to:
  /// **'This artifact was updated. Close this dialog and try again.'**
  String get forkErrorChanged;

  /// No description provided for @forkErrorSourceGone.
  ///
  /// In en, this message translates to:
  /// **'This artifact or revision was deleted before the fork finished.'**
  String get forkErrorSourceGone;

  /// No description provided for @forkErrorNotFound.
  ///
  /// In en, this message translates to:
  /// **'This revision is no longer available to fork.'**
  String get forkErrorNotFound;

  /// No description provided for @forkErrorOrgLimit.
  ///
  /// In en, this message translates to:
  /// **'Your organization has used all of its artifact storage. Delete artifacts you no longer need, then try again.'**
  String get forkErrorOrgLimit;

  /// No description provided for @forkErrorNotEnabled.
  ///
  /// In en, this message translates to:
  /// **'Artifacts are not enabled on this deployment.'**
  String get forkErrorNotEnabled;

  /// No description provided for @forkErrorCopyFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t copy the artifact’s files. Try again.'**
  String get forkErrorCopyFailed;

  /// No description provided for @forkErrorFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t create the fork. Try again.'**
  String get forkErrorFailed;

  /// No description provided for @tabPullRequest.
  ///
  /// In en, this message translates to:
  /// **'PR'**
  String get tabPullRequest;

  /// No description provided for @prRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh pull request'**
  String get prRefresh;

  /// No description provided for @prUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t read this session’s pull request.'**
  String get prUnavailable;

  /// No description provided for @prRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get prRetry;

  /// No description provided for @prViewOn.
  ///
  /// In en, this message translates to:
  /// **'View on {host}'**
  String prViewOn(String host);

  /// No description provided for @prStateOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get prStateOpen;

  /// No description provided for @prStateDraft.
  ///
  /// In en, this message translates to:
  /// **'Draft'**
  String get prStateDraft;

  /// No description provided for @prStateMerged.
  ///
  /// In en, this message translates to:
  /// **'Merged'**
  String get prStateMerged;

  /// No description provided for @prStateClosed.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get prStateClosed;

  /// No description provided for @prStateUnknown.
  ///
  /// In en, this message translates to:
  /// **'State unknown'**
  String get prStateUnknown;

  /// No description provided for @prChecks.
  ///
  /// In en, this message translates to:
  /// **'Checks'**
  String get prChecks;

  /// No description provided for @prReviews.
  ///
  /// In en, this message translates to:
  /// **'Reviews'**
  String get prReviews;

  /// No description provided for @prThreads.
  ///
  /// In en, this message translates to:
  /// **'Unresolved threads'**
  String get prThreads;

  /// No description provided for @prDescription.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get prDescription;

  /// No description provided for @prShowMore.
  ///
  /// In en, this message translates to:
  /// **'Show more'**
  String get prShowMore;

  /// No description provided for @prShowLess.
  ///
  /// In en, this message translates to:
  /// **'Show less'**
  String get prShowLess;

  /// No description provided for @prShowAllChecks.
  ///
  /// In en, this message translates to:
  /// **'Show all {count}'**
  String prShowAllChecks(int count);

  /// No description provided for @prNoChecks.
  ///
  /// In en, this message translates to:
  /// **'No checks reported on this PR’s head commit.'**
  String get prNoChecks;

  /// No description provided for @prNoReviews.
  ///
  /// In en, this message translates to:
  /// **'No reviews yet.'**
  String get prNoReviews;

  /// No description provided for @prNoThreads.
  ///
  /// In en, this message translates to:
  /// **'No unresolved review threads.'**
  String get prNoThreads;

  /// No description provided for @prNoDescription.
  ///
  /// In en, this message translates to:
  /// **'No description.'**
  String get prNoDescription;

  /// No description provided for @prChecksTruncated.
  ///
  /// In en, this message translates to:
  /// **'More checks than one read carries — the first {count} are listed.'**
  String prChecksTruncated(int count);

  /// No description provided for @prThreadsTruncated.
  ///
  /// In en, this message translates to:
  /// **'Showing the first {count} unresolved threads.'**
  String prThreadsTruncated(int count);

  /// No description provided for @prReviewers.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 reviewer} other{{count} reviewers}}'**
  String prReviewers(int count);

  /// No description provided for @prDecisionApproved.
  ///
  /// In en, this message translates to:
  /// **'Approved'**
  String get prDecisionApproved;

  /// No description provided for @prDecisionChangesRequested.
  ///
  /// In en, this message translates to:
  /// **'Changes requested'**
  String get prDecisionChangesRequested;

  /// No description provided for @prDecisionReviewRequired.
  ///
  /// In en, this message translates to:
  /// **'Review required'**
  String get prDecisionReviewRequired;

  /// No description provided for @prReviewApproved.
  ///
  /// In en, this message translates to:
  /// **'approved'**
  String get prReviewApproved;

  /// No description provided for @prReviewChangesRequested.
  ///
  /// In en, this message translates to:
  /// **'changes requested'**
  String get prReviewChangesRequested;

  /// No description provided for @prReviewCommented.
  ///
  /// In en, this message translates to:
  /// **'commented'**
  String get prReviewCommented;

  /// No description provided for @prReviewDismissed.
  ///
  /// In en, this message translates to:
  /// **'dismissed'**
  String get prReviewDismissed;

  /// No description provided for @prReviewPending.
  ///
  /// In en, this message translates to:
  /// **'pending'**
  String get prReviewPending;

  /// No description provided for @prBot.
  ///
  /// In en, this message translates to:
  /// **'bot'**
  String get prBot;

  /// No description provided for @prOutdated.
  ///
  /// In en, this message translates to:
  /// **'outdated'**
  String get prOutdated;

  /// No description provided for @prOutdatedHint.
  ///
  /// In en, this message translates to:
  /// **'The commented lines have changed since this thread was opened.'**
  String get prOutdatedHint;

  /// No description provided for @prThreadAt.
  ///
  /// In en, this message translates to:
  /// **'Review thread'**
  String get prThreadAt;

  /// No description provided for @prDegradedRateLimited.
  ///
  /// In en, this message translates to:
  /// **'GitHub is rate limiting this deployment, so checks, reviews and threads are withheld for a moment. They come back on their own — or refresh shortly.'**
  String get prDegradedRateLimited;

  /// No description provided for @prDegradedDenied.
  ///
  /// In en, this message translates to:
  /// **'GitHub denied this read — the installation may be suspended or no longer cover the repository. What is shown above is what AgentConnect already knows.'**
  String get prDegradedDenied;

  /// No description provided for @prDegradedUnreachable.
  ///
  /// In en, this message translates to:
  /// **'GitHub couldn’t be reached, so checks, reviews and threads are unavailable. What is shown above is what AgentConnect already knows.'**
  String get prDegradedUnreachable;

  /// No description provided for @prRecordedReview.
  ///
  /// In en, this message translates to:
  /// **'This agent’s recorded review: {state}'**
  String prRecordedReview(String state);

  /// No description provided for @prSharedCheckout.
  ///
  /// In en, this message translates to:
  /// **'This pull request may include changes from other sessions sharing this agent’s workspace.'**
  String get prSharedCheckout;

  /// No description provided for @prAmbiguousBranch.
  ///
  /// In en, this message translates to:
  /// **'Branch {branch} has more than one open pull request. Showing the first one.'**
  String prAmbiguousBranch(String branch);

  /// No description provided for @prAmbiguousSession.
  ///
  /// In en, this message translates to:
  /// **'This session’s branch has more than one open pull request. Showing the first one.'**
  String get prAmbiguousSession;

  /// No description provided for @prCheckDetail.
  ///
  /// In en, this message translates to:
  /// **'GitHub says: {detail}'**
  String prCheckDetail(String detail);

  /// No description provided for @prOpenCheck.
  ///
  /// In en, this message translates to:
  /// **'Open on {host}'**
  String prOpenCheck(String host);

  /// No description provided for @prMerge.
  ///
  /// In en, this message translates to:
  /// **'Merge'**
  String get prMerge;

  /// No description provided for @prConfirmMerge.
  ///
  /// In en, this message translates to:
  /// **'Confirm merge'**
  String get prConfirmMerge;

  /// No description provided for @prMergeTitle.
  ///
  /// In en, this message translates to:
  /// **'Merge #{number}?'**
  String prMergeTitle(int number);

  /// No description provided for @prSquashAndMerge.
  ///
  /// In en, this message translates to:
  /// **'Squash and merge'**
  String get prSquashAndMerge;

  /// No description provided for @prMergeWhenReady.
  ///
  /// In en, this message translates to:
  /// **'Merge when ready'**
  String get prMergeWhenReady;

  /// No description provided for @prWatching.
  ///
  /// In en, this message translates to:
  /// **'Watching'**
  String get prWatching;

  /// No description provided for @prAutoMergeConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Merge when ready?'**
  String get prAutoMergeConfirmTitle;

  /// No description provided for @prAutoMergeConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Squash-merge this pull request automatically once checks pass, nobody has requested changes, and it has no conflicts.'**
  String get prAutoMergeConfirmBody;

  /// No description provided for @prAutoMergeTurnOn.
  ///
  /// In en, this message translates to:
  /// **'Turn on'**
  String get prAutoMergeTurnOn;

  /// No description provided for @prStatusSquash.
  ///
  /// In en, this message translates to:
  /// **'Squash and merge'**
  String get prStatusSquash;

  /// No description provided for @prStatusWaiting.
  ///
  /// In en, this message translates to:
  /// **'Squash · waiting on {what}'**
  String prStatusWaiting(String what);

  /// No description provided for @prStatusArmed.
  ///
  /// In en, this message translates to:
  /// **'Squash · once checks pass and nothing blocks it'**
  String get prStatusArmed;

  /// No description provided for @prStatusUnknown.
  ///
  /// In en, this message translates to:
  /// **'Squash · can’t read whether anything is watching'**
  String get prStatusUnknown;

  /// No description provided for @prLastCheck.
  ///
  /// In en, this message translates to:
  /// **'Last check: {error}'**
  String prLastCheck(String error);

  /// No description provided for @prWatchedSandbox.
  ///
  /// In en, this message translates to:
  /// **'Watched in the agent’s sandbox — reclaiming the sandbox stops it.'**
  String get prWatchedSandbox;

  /// No description provided for @prWatchedDaemon.
  ///
  /// In en, this message translates to:
  /// **'Watched by the agent’s daemon — restarting the daemon stops it.'**
  String get prWatchedDaemon;

  /// No description provided for @prHeadMoved.
  ///
  /// In en, this message translates to:
  /// **'New commits were pushed — review again.'**
  String get prHeadMoved;

  /// No description provided for @prMergeForbidden.
  ///
  /// In en, this message translates to:
  /// **'Only people who can send messages in this session can merge its pull request.'**
  String get prMergeForbidden;

  /// No description provided for @prViewOnlyMerge.
  ///
  /// In en, this message translates to:
  /// **'View only — to merge, sign in again in the browser and allow changes on the consent page.'**
  String get prViewOnlyMerge;

  /// No description provided for @prMergeNeedsNewerServer.
  ///
  /// In en, this message translates to:
  /// **'Merging from the app needs a newer AgentConnect server. You can merge from the browser.'**
  String get prMergeNeedsNewerServer;

  /// No description provided for @prMergeDraft.
  ///
  /// In en, this message translates to:
  /// **'A draft pull request can’t be merged.'**
  String get prMergeDraft;

  /// No description provided for @prAgentCantMerge.
  ///
  /// In en, this message translates to:
  /// **'This agent’s repository access can’t merge.'**
  String get prAgentCantMerge;

  /// No description provided for @prSandboxAsleep.
  ///
  /// In en, this message translates to:
  /// **'The agent’s sandbox is asleep — send a message in this session to wake it, then try again.'**
  String get prSandboxAsleep;

  /// No description provided for @prMergeableNow.
  ///
  /// In en, this message translates to:
  /// **'This pull request can be merged now.'**
  String get prMergeableNow;

  /// No description provided for @prChecksFailing.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 check failing} other{{count} checks failing}}'**
  String prChecksFailing(int count);

  /// No description provided for @prChecksRunning.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 check running} other{{count} checks running}}'**
  String prChecksRunning(int count);

  /// No description provided for @prChecksPassed.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 check passed} other{{count} checks passed}}'**
  String prChecksPassed(int count);

  /// No description provided for @prMergeFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t merge: {reason}'**
  String prMergeFailed(String reason);

  /// No description provided for @prAutoFix.
  ///
  /// In en, this message translates to:
  /// **'Auto-fix'**
  String get prAutoFix;

  /// No description provided for @prTurnRunning.
  ///
  /// In en, this message translates to:
  /// **'A turn is already running. Try again when it ends.'**
  String get prTurnRunning;

  /// No description provided for @prViewOnlyTurn.
  ///
  /// In en, this message translates to:
  /// **'View only — to ask the agent, sign in again in the browser and allow changes on the consent page.'**
  String get prViewOnlyTurn;

  /// No description provided for @prCreatePullRequest.
  ///
  /// In en, this message translates to:
  /// **'Create pull request'**
  String get prCreatePullRequest;

  /// No description provided for @prAskAgain.
  ///
  /// In en, this message translates to:
  /// **'Ask again'**
  String get prAskAgain;

  /// No description provided for @prBranchNoRemote.
  ///
  /// In en, this message translates to:
  /// **'Branch {branch} isn’t tracking a remote branch yet. The agent will publish it before opening the pull request.'**
  String prBranchNoRemote(String branch);

  /// No description provided for @prBranchNoPullRequest.
  ///
  /// In en, this message translates to:
  /// **'Branch {branch} tracks {tracking}, and no pull request is linked to this session yet.'**
  String prBranchNoPullRequest(String branch, String tracking);

  /// No description provided for @prSessionNoPullRequest.
  ///
  /// In en, this message translates to:
  /// **'No pull request is linked to this session yet.'**
  String get prSessionNoPullRequest;

  /// No description provided for @prCreateRequested.
  ///
  /// In en, this message translates to:
  /// **'A pull request was requested. It shows here once the branch is pushed and the pull request is created. Pull to refresh if it’s already up.'**
  String get prCreateRequested;

  /// No description provided for @prLinked.
  ///
  /// In en, this message translates to:
  /// **'Pull request'**
  String get prLinked;

  /// No description provided for @tabComputer.
  ///
  /// In en, this message translates to:
  /// **'Computer'**
  String get tabComputer;

  /// No description provided for @computerNone.
  ///
  /// In en, this message translates to:
  /// **'This agent has no computer you can see.'**
  String get computerNone;

  /// No description provided for @computerOnDemand.
  ///
  /// In en, this message translates to:
  /// **'The agent gets a computer when it needs one. It shows here once it starts.'**
  String get computerOnDemand;

  /// No description provided for @computerLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t read this agent’s computers.'**
  String get computerLoadFailed;

  /// No description provided for @computerPick.
  ///
  /// In en, this message translates to:
  /// **'Choose a computer'**
  String get computerPick;

  /// No description provided for @computerMainDesktop.
  ///
  /// In en, this message translates to:
  /// **'Main desktop'**
  String get computerMainDesktop;

  /// No description provided for @computerAgentDesktop.
  ///
  /// In en, this message translates to:
  /// **'{name}’s desktop'**
  String computerAgentDesktop(String name);

  /// No description provided for @computerStatusOnline.
  ///
  /// In en, this message translates to:
  /// **'Online'**
  String get computerStatusOnline;

  /// No description provided for @computerStatusBusy.
  ///
  /// In en, this message translates to:
  /// **'Busy'**
  String get computerStatusBusy;

  /// No description provided for @computerStatusPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get computerStatusPaused;

  /// No description provided for @computerStatusTakenOver.
  ///
  /// In en, this message translates to:
  /// **'Taken over'**
  String get computerStatusTakenOver;

  /// No description provided for @computerStatusLocked.
  ///
  /// In en, this message translates to:
  /// **'Locked'**
  String get computerStatusLocked;

  /// No description provided for @computerStatusOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get computerStatusOffline;

  /// No description provided for @computerStatusAsleep.
  ///
  /// In en, this message translates to:
  /// **'Asleep'**
  String get computerStatusAsleep;

  /// No description provided for @computerStatusRevoked.
  ///
  /// In en, this message translates to:
  /// **'Revoked'**
  String get computerStatusRevoked;

  /// No description provided for @computerOperatorAgent.
  ///
  /// In en, this message translates to:
  /// **'{name} is using it'**
  String computerOperatorAgent(String name);

  /// No description provided for @computerOperatorSomeAgent.
  ///
  /// In en, this message translates to:
  /// **'An agent is using it'**
  String get computerOperatorSomeAgent;

  /// No description provided for @computerOperatorMember.
  ///
  /// In en, this message translates to:
  /// **'{name} has taken over'**
  String computerOperatorMember(String name);

  /// No description provided for @computerOperatorSomeMember.
  ///
  /// In en, this message translates to:
  /// **'A member has taken over'**
  String get computerOperatorSomeMember;

  /// No description provided for @computerOperatorYouElsewhere.
  ///
  /// In en, this message translates to:
  /// **'You have taken over on another device. The agent stays paused while you watch here.'**
  String get computerOperatorYouElsewhere;

  /// No description provided for @computerOperatorLocal.
  ///
  /// In en, this message translates to:
  /// **'Paused on the computer itself'**
  String get computerOperatorLocal;

  /// No description provided for @computerOperatorStoppedBy.
  ///
  /// In en, this message translates to:
  /// **'Stopped by {name}'**
  String computerOperatorStoppedBy(String name);

  /// No description provided for @computerOperatorStopped.
  ///
  /// In en, this message translates to:
  /// **'Stopped'**
  String get computerOperatorStopped;

  /// No description provided for @computerOperatorIdle.
  ///
  /// In en, this message translates to:
  /// **'Idle'**
  String get computerOperatorIdle;

  /// No description provided for @computerWatch.
  ///
  /// In en, this message translates to:
  /// **'Watch'**
  String get computerWatch;

  /// No description provided for @computerStopWatching.
  ///
  /// In en, this message translates to:
  /// **'Stop watching'**
  String get computerStopWatching;

  /// No description provided for @computerFullScreen.
  ///
  /// In en, this message translates to:
  /// **'Full screen'**
  String get computerFullScreen;

  /// No description provided for @computerViewOnly.
  ///
  /// In en, this message translates to:
  /// **'You can watch but not take over.'**
  String get computerViewOnly;

  /// No description provided for @computerNotWatchable.
  ///
  /// In en, this message translates to:
  /// **'There is nothing to watch while it is {status}.'**
  String computerNotWatchable(String status);

  /// No description provided for @computerConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting…'**
  String get computerConnecting;

  /// No description provided for @computerReconnecting.
  ///
  /// In en, this message translates to:
  /// **'Reconnecting…'**
  String get computerReconnecting;

  /// No description provided for @computerRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get computerRetry;

  /// No description provided for @computerResume.
  ///
  /// In en, this message translates to:
  /// **'Paused · Tap to resume'**
  String get computerResume;

  /// No description provided for @computerRateLine.
  ///
  /// In en, this message translates to:
  /// **'Screenshots · every {seconds} s'**
  String computerRateLine(int seconds);

  /// No description provided for @computerFrameStats.
  ///
  /// In en, this message translates to:
  /// **'{size} per frame · {ms} ms'**
  String computerFrameStats(String size, int ms);

  /// No description provided for @computerDataSaver.
  ///
  /// In en, this message translates to:
  /// **'Data saver'**
  String get computerDataSaver;

  /// No description provided for @computerFaster.
  ///
  /// In en, this message translates to:
  /// **'Faster'**
  String get computerFaster;

  /// No description provided for @computerFasterTitle.
  ///
  /// In en, this message translates to:
  /// **'Use more mobile data?'**
  String get computerFasterTitle;

  /// No description provided for @computerFasterBody.
  ///
  /// In en, this message translates to:
  /// **'Watching at one screenshot a second over a mobile network can use 1–3 GB an hour.'**
  String get computerFasterBody;

  /// No description provided for @computerFasterConfirm.
  ///
  /// In en, this message translates to:
  /// **'Watch faster'**
  String get computerFasterConfirm;

  /// No description provided for @computerCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get computerCancel;

  /// No description provided for @computerErrorNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'You don’t have permission to watch this computer.'**
  String get computerErrorNotAllowed;

  /// No description provided for @computerErrorOffline.
  ///
  /// In en, this message translates to:
  /// **'This computer is offline or no longer available.'**
  String get computerErrorOffline;

  /// No description provided for @computerErrorQuota.
  ///
  /// In en, this message translates to:
  /// **'Too many people are watching this computer right now.'**
  String get computerErrorQuota;

  /// No description provided for @computerErrorUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Watching isn’t available right now.'**
  String get computerErrorUnavailable;

  /// No description provided for @computerErrorSignedOut.
  ///
  /// In en, this message translates to:
  /// **'This device was signed out.'**
  String get computerErrorSignedOut;

  /// No description provided for @computerErrorNetwork.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t reach the computer.'**
  String get computerErrorNetwork;

  /// No description provided for @computerErrorOther.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t start watching.'**
  String get computerErrorOther;

  /// No description provided for @computerSurfaceDesktop.
  ///
  /// In en, this message translates to:
  /// **'Desktop'**
  String get computerSurfaceDesktop;

  /// No description provided for @computerSurfaceBrowser.
  ///
  /// In en, this message translates to:
  /// **'Browser'**
  String get computerSurfaceBrowser;

  /// No description provided for @computerBrowserNotRunning.
  ///
  /// In en, this message translates to:
  /// **'The browser is not running.'**
  String get computerBrowserNotRunning;

  /// No description provided for @computerBrowserNoTabs.
  ///
  /// In en, this message translates to:
  /// **'No open tabs'**
  String get computerBrowserNoTabs;

  /// No description provided for @computerBrowserDialog.
  ///
  /// In en, this message translates to:
  /// **'The page opened a dialog: {message}'**
  String computerBrowserDialog(String message);

  /// No description provided for @computerBrowserRateLine.
  ///
  /// In en, this message translates to:
  /// **'Browser · every {seconds} s'**
  String computerBrowserRateLine(int seconds);

  /// No description provided for @computerBrowserTabs.
  ///
  /// In en, this message translates to:
  /// **'Open tabs'**
  String get computerBrowserTabs;

  /// No description provided for @computerBrowserAddress.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get computerBrowserAddress;

  /// No description provided for @computerTabViewOnly.
  ///
  /// In en, this message translates to:
  /// **'View only: tabs can’t be switched from here.'**
  String get computerTabViewOnly;

  /// No description provided for @computerVideo.
  ///
  /// In en, this message translates to:
  /// **'Video'**
  String get computerVideo;

  /// No description provided for @computerScreenshots.
  ///
  /// In en, this message translates to:
  /// **'Screenshots'**
  String get computerScreenshots;

  /// No description provided for @computerVideoTitle.
  ///
  /// In en, this message translates to:
  /// **'Play video over mobile data?'**
  String get computerVideoTitle;

  /// No description provided for @computerVideoBody.
  ///
  /// In en, this message translates to:
  /// **'Video uses about 1 GB an hour. Screenshots use much less.'**
  String get computerVideoBody;

  /// No description provided for @computerVideoConfirm.
  ///
  /// In en, this message translates to:
  /// **'Play video'**
  String get computerVideoConfirm;

  /// No description provided for @computerVideoLine.
  ///
  /// In en, this message translates to:
  /// **'Video · {path}'**
  String computerVideoLine(String path);

  /// No description provided for @computerPathDirect.
  ///
  /// In en, this message translates to:
  /// **'Direct'**
  String get computerPathDirect;

  /// No description provided for @computerPathP2p.
  ///
  /// In en, this message translates to:
  /// **'Peer to peer'**
  String get computerPathP2p;

  /// No description provided for @computerPathTurn.
  ///
  /// In en, this message translates to:
  /// **'TURN relay'**
  String get computerPathTurn;

  /// No description provided for @computerVideoFps.
  ///
  /// In en, this message translates to:
  /// **'{fps} fps'**
  String computerVideoFps(int fps);

  /// No description provided for @computerVideoMbps.
  ///
  /// In en, this message translates to:
  /// **'{mbps} Mbps'**
  String computerVideoMbps(String mbps);

  /// No description provided for @computerVideoRtt.
  ///
  /// In en, this message translates to:
  /// **'{ms} ms'**
  String computerVideoRtt(int ms);

  /// No description provided for @computerVideoConnecting.
  ///
  /// In en, this message translates to:
  /// **'Starting video…'**
  String get computerVideoConnecting;

  /// No description provided for @computerConnectionDetails.
  ///
  /// In en, this message translates to:
  /// **'Connection details'**
  String get computerConnectionDetails;

  /// No description provided for @computerClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get computerClose;

  /// No description provided for @computerBrowserLiveLine.
  ///
  /// In en, this message translates to:
  /// **'Browser · {path}'**
  String computerBrowserLiveLine(String path);

  /// No description provided for @computerLive.
  ///
  /// In en, this message translates to:
  /// **'Live'**
  String get computerLive;

  /// No description provided for @computerLiveTitle.
  ///
  /// In en, this message translates to:
  /// **'Stream over mobile data?'**
  String get computerLiveTitle;

  /// No description provided for @computerLiveBody.
  ///
  /// In en, this message translates to:
  /// **'Live frames of the browser use more data than screenshots, up to about 1 GB an hour.'**
  String get computerLiveBody;

  /// No description provided for @computerLiveConfirm.
  ///
  /// In en, this message translates to:
  /// **'Stream'**
  String get computerLiveConfirm;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
