import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/api/artifacts.dart';
import '../../core/api/capability_requests.dart';
import '../../core/api/models.dart';
import '../../core/auth/app_state.dart';
import '../../core/console_links.dart';
import '../../core/share_links.dart';
import '../../core/webchat/attachments.dart';
import '../../core/webchat/chat_controller.dart';
import '../../core/webchat/elicit.dart';
import '../../core/webchat/shared_file.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../../core/api/workspace.dart';
import '../artifacts/artifact_card.dart';
import '../sessions/task_results.dart';
import '../sessions/task_widgets.dart';
import '../sessions/coordinator_actions.dart';
import '../sessions/thread_widgets.dart';
import 'attachment_views.dart';
import 'capability_card.dart';
import 'elicit_card.dart';
import '../sessions/transcript.dart';
import '../approvals/approval_parts.dart';
import 'fill_card.dart';
import 'message_markdown.dart';
import 'new_divider.dart';
import 'saved_questions.dart';
import 'shared_file_card.dart';
import 'tool_body.dart';
import '../../ui/icons.dart';
import '../../ui/adaptive.dart';
import '../../ui/platform.dart';

/// One thing shown in a conversation, from the stored transcript or the live
/// stream. Consecutive tool calls are grouped into "Ran N commands".
sealed class Entry {
  const Entry({this.timeUs});

  /// Delivery time for positioning independent task results. Decorations
  /// without their own timestamp stay with the preceding message.
  final int? timeUs;
}

class UserEntry extends Entry {
  const UserEntry(this.text, this.name,
      {this.postId,
      super.timeUs,
      this.seq,
      this.images = const [],
      this.files = const [],
      this.onReplyInThread,
      this.steered,
      this.source});
  final String text;
  final String? name;

  /// The member session it was read from in a merged timeline: its link names that session.
  final String? source;
  final String? postId;

  /// Sent into the running turn: true once the daemon confirmed it, false
  /// while it hasn't. Null for an ordinary message.
  final bool? steered;
  final List<ImageAttachment> images;
  final List<MarkedFile> files;

  /// Transcript seq (null for live messages): what a message link names.
  final int? seq;

  /// Long press offers "Reply in thread" (a root of a threaded conversation).
  final VoidCallback? onReplyInThread;
}

class AgentEntry extends Entry {
  const AgentEntry(this.text,
      {this.postId,
      super.timeUs,
      this.result,
      this.seq,
      this.images = const [],
      this.files = const [],
      this.onReplyInThread,
      this.agentId,
      this.source});
  final String text;
  final TaskResult? result;

  /// The member session it was read from in a merged timeline: its link names that session.
  final String? source;

  /// The agent that wrote it (the transcript row's sender, the live stream's agent); null when unknown.
  final String? agentId;
  final String? postId;
  final int? seq;
  final List<ImageAttachment> images;
  final List<MarkedFile> files;
  final VoidCallback? onReplyInThread;
}

/// The footer under a thread's root: replies, repliers, last reply, task.
class ThreadFooterEntry extends Entry {
  const ThreadFooterEntry(this.summary, this.onOpen, {this.repliesOnly = false});
  final ThreadSummary summary;
  final VoidCallback onOpen;
  final bool repliesOnly;
}

/// "Replied to a thread: `<task title>`" under a message handed to a task.
class HandedEntry extends Entry {
  const HandedEntry(this.title, this.onOpen, {this.sourceRoot});
  final String? title;
  final VoidCallback onOpen;
  final String? sourceRoot;
}

/// "In thread: `<first words of the root>`" where the agent answered in a thread.
class InThreadEntry extends Entry {
  const InThreadEntry(this.excerpt, this.onOpen, {super.timeUs});
  final String? excerpt;
  final VoidCallback onOpen;
}

/// The seq a message link names, for entries that have one.
int? entrySeq(Entry e) => switch (e) {
      UserEntry(:final seq) => seq,
      AgentEntry(:final seq) => seq,
      _ => null,
    };

/// The member session a message was read from in a merged timeline; null otherwise.
String? entrySource(Entry e) => switch (e) {
      UserEntry(:final source) => source,
      AgentEntry(:final source) => source,
      _ => null,
    };

/// A task the agent started, under the message that started it.
class TaskEntry extends Entry {
  const TaskEntry(this.task, this.onOpen);
  final AgentTask task;
  final VoidCallback? onOpen;
}

class CoordinatorActionEntry extends Entry {
  const CoordinatorActionEntry(this.action);
  final CoordinatorAction action;
}

class ReasoningEntry extends Entry {
  const ReasoningEntry(this.text, {super.timeUs});
  final String text;
}

class ToolEntry extends Entry {
  const ToolEntry({required this.title, this.status, this.body, this.truncated = false,
      this.toolCallId, this.agentId, super.timeUs});
  final String title;

  /// The agent that ran it, when known: a group of commands never mixes two agents'.
  final String? agentId;
  final String? status;
  final String? body;
  final bool truncated;
  final String? toolCallId;
}

class NoticeEntry extends Entry {
  const NoticeEntry(this.text);
  final String text;
}

class UnsupportedEntry extends Entry {
  const UnsupportedEntry();
}

class TimeEntry extends Entry {
  const TimeEntry(this.text);
  final String text;
}

/// "New": above the first message that arrived since the conversation was
/// last read on this device.
class NewDividerEntry extends Entry {
  const NewDividerEntry({super.timeUs});
}

/// In-stream approval from the live chat (answered with a choice frame).
class LivePermissionEntry extends Entry {
  const LivePermissionEntry(this.item);
  final LiveItem item;
}

/// A Fill card from the live chat (answered with `fill_submit`).
class FillEntry extends Entry {
  const FillEntry(this.item);
  final LiveItem item;
}

/// A question card, from the live chat or a saved `elicit` row (answered with `elicitation_choice`).
class ElicitEntry extends Entry {
  const ElicitEntry(this.item, {this.source});
  final LiveItem item;

  /// The member session a saved row came from, in a merged transcript.
  final String? source;
}

/// A capability request card, from the live chat or a saved `capability` row.
class CapabilityEntry extends Entry {
  const CapabilityEntry(this.item);
  final LiveItem item;
}

/// The card a saved row of another kind stands for, if this app draws one.
Entry _savedCard(TranscriptItem i) {
  if (i.rawKind == 'capability') {
    final saved = CapabilityCard.fromBody(i.body);
    if (saved != null) {
      return CapabilityEntry(LiveItem(LiveKind.capability, saved.card.summary, requestId: saved.card.requestId)
        ..capability = saved.card
        ..capabilityStatus = saved.status
        ..capabilityText = saved.text);
    }
  }
  if (i.rawKind == 'elicit') {
    final saved = savedElicit(i.body, i.text);
    if (saved != null) {
      return ElicitEntry(
          LiveItem(LiveKind.elicit, saved.card.message, requestId: saved.card.requestId, agentId: i.sender)
            ..elicit = saved.card
            ..elicitOutcome = saved.outcome
            ..elicitLabel = saved.label,
          source: i.source);
    }
  }
  return const UnsupportedEntry();
}

String? _cardKey(Entry e) => switch (e) {
      CapabilityEntry(:final item) => 'capability:${item.requestId}',
      ElicitEntry(:final item) => 'elicit:${item.requestId}',
      _ => null,
    };

class _ToolGroupEntry extends Entry {
  const _ToolGroupEntry(this.tools);
  final List<ToolEntry> tools;
}

/// The titles of the steps still running, for an approval card whose request came cut short.
List<String> runningSteps(List<Entry> entries) => [
      for (final e in entries)
        for (final t in e is _ToolGroupEntry ? e.tools : [if (e is ToolEntry) e])
          if (t.status != 'completed' && t.status != 'failed') t.title,
    ];

List<Entry> entriesFromTranscript(List<TranscriptItem> items, {CoordinatorResults? results}) => [
      for (final i in items)
        if (results == null || i.taskReply?.internal != true)
          switch (i.kind) {
            ItemKind.user =>
              UserEntry(i.text, i.senderName,
                  postId: i.postId, seq: i.seq, images: i.images, files: i.files, source: i.source, timeUs: i.timeUs),
            ItemKind.agent =>
              AgentEntry(i.text,
                  result: i.taskReply == null ? null : results?.resolve(i.taskReply!, root: i.thread), timeUs: i.timeUs,
                  postId: i.postId, seq: i.seq, images: i.images, files: i.files, agentId: i.sender, source: i.source),
            ItemKind.reasoning => ReasoningEntry(i.text, timeUs: i.timeUs),
            ItemKind.tool => ToolEntry(
                timeUs: i.timeUs,
                title: i.text,
                status: i.toolStatus,
                body: i.body,
                truncated: i.truncated,
                toolCallId: i.toolCallId,
                agentId: i.sender),
            ItemKind.other => _savedCard(i),
          },
    ];

/// How often [header] holds a user entry with [text].
int userEntryCount(List<Entry> header, String text) {
  final t = text.trim();
  return header.where((e) => e is UserEntry && e.text.trim() == t).length;
}

/// The saved transcript [header] already holds the live chat's last turn: the
/// last message sent live appears more often than the [seenBefore] times it
/// did when it was sent (so an older identical message never counts), with an
/// agent reply after its last occurrence.
bool transcriptHasLiveTurn(List<Entry> header, List<LiveItem> live, {required int seenBefore}) {
  final sent = lastTurnMessage(live)?.text.trim();
  if (sent == null || userEntryCount(header, sent) <= seenBefore) return false;
  for (var k = header.length - 1; k >= 0; k--) {
    final e = header[k];
    if (e is UserEntry && e.text.trim() == sent) {
      return header.skip(k + 1).any((x) => x is AgentEntry && x.result == null);
    }
  }
  return false;
}

/// The message that started the live chat's last turn. One steered into a
/// turn started none: the agent may end that turn without another word.
LiveItem? lastTurnMessage(List<LiveItem> live) {
  for (final i in live.reversed) {
    if (i.kind == LiveKind.user && !i.steered) return i;
  }
  return null;
}

/// The live chat's rows. [byAgent] (a multi-agent room): after each message of the person's, every agent's rows
/// stay together, agents in the order they first wrote, so streams written side by side don't interleave.
List<Entry> entriesFromLive(List<LiveItem> items, String? myName, {bool byAgent = false}) => [
      for (final i in byAgent ? groupLiveByAgent(items) : items)
        switch (i.kind) {
          LiveKind.user => UserEntry(i.text, myName,
              images: i.images, files: i.files, steered: i.steer ? i.steered : null, timeUs: i.timeUs),
          LiveKind.agent => AgentEntry(i.text, images: i.images, files: i.files, agentId: i.agentId, timeUs: i.timeUs),
          LiveKind.thinking => ReasoningEntry(i.text, timeUs: i.timeUs),
          LiveKind.tool => ToolEntry(title: i.text, status: i.status, agentId: i.agentId, timeUs: i.timeUs),
          LiveKind.notice => NoticeEntry(i.text),
          LiveKind.permission => LivePermissionEntry(i),
          LiveKind.fill => FillEntry(i),
          LiveKind.elicit => ElicitEntry(i),
          LiveKind.capability => CapabilityEntry(i),
          LiveKind.unsupported => const UnsupportedEntry(),
        },
    ];

/// [items] with each run between the person's messages (or local notes) ordered by agent, in the order agents
/// first appear; other rows of no agent keep their place at the front of the run.
List<LiveItem> groupLiveByAgent(List<LiveItem> items) {
  final out = <LiveItem>[];
  var run = <LiveItem>[];
  void flush() {
    final order = <String?>[];
    for (final i in run) {
      if (!order.contains(i.agentId)) order.add(i.agentId);
    }
    for (final a in [if (order.contains(null)) null, ...order.whereType<String>()]) {
      out.addAll(run.where((i) => i.agentId == a));
    }
    run = [];
  }

  for (final i in items) {
    // The person's messages and this device's own notes (an agent added or removed) keep their place.
    if (i.kind == LiveKind.user || (i.kind == LiveKind.notice && i.agentId == null)) {
      flush();
      out.add(i);
    } else {
      run.add(i);
    }
  }
  flush();
  return out;
}

List<Entry> groupTools(List<Entry> input) {
  final out = <Entry>[];
  // A card shown twice (its saved row, then the live stream's copy) is drawn once: the later one.
  final lastCard = <String, Entry>{};
  for (final e in input) {
    final k = _cardKey(e);
    if (k != null) lastCard[k] = e;
  }
  for (final e in input) {
    if (_cardKey(e) case final k? when !identical(lastCard[k], e)) continue;
    if (e is ToolEntry) {
      final last = out.isEmpty ? null : out.last;
      if (last is _ToolGroupEntry && last.tools.last.agentId == e.agentId) {
        last.tools.add(e);
      } else {
        out.add(_ToolGroupEntry([e]));
      }
    } else if (e is UnsupportedEntry && out.isNotEmpty && out.last is UnsupportedEntry) {
      continue; // one line is enough
    } else {
      out.add(e);
    }
  }
  return out;
}

/// Project the selected timeline rows, then form the tool groups for display.
List<Entry> projectGroupedTimeline(List<Entry> grouped, List<Entry> Function(Iterable<Entry>) project) =>
    groupTools(project([
      for (final entry in grouped)
        if (entry is _ToolGroupEntry) ...entry.tools else entry,
    ]));

/// Renders one grouped entry.
class EntryView extends StatelessWidget {
  const EntryView(
      {super.key,
      required this.entry,
      required this.agent,
      this.sessionId,
      this.linkThread,
      this.platform,
      this.chat,
      this.questions,
      this.redactTool,
      this.highlight = false,
      this.agentOf,
      this.showAuthor = true,
      this.copyText});
  final Entry entry;
  final Agent? agent;
  final bool Function(ToolEntry)? redactTool;

  /// A multi-agent room: the agent of a message by its id, so each message shows who wrote it. Null keeps
  /// [agent] for every message.
  final Agent? Function(String agentId)? agentOf;

  /// Draw the author's avatar and name: false for a message that follows another of the same agent.
  final bool showAuthor;

  /// What the copy button under this message takes: all its author said in the turn it ends. Null: no button.
  final String? copyText;
  final String? sessionId;

  /// The thread these messages are in: their share links name its root.
  final String? linkThread;

  /// The conversation's platform (see [MessageMarkdown.platform]).
  final String? platform;
  final ChatController? chat;

  /// Answers the question cards, saved ones too.
  final SavedQuestions? questions;

  /// Briefly marks the message a link landed on.
  final bool highlight;

  Widget _message(BuildContext context, String text, VoidCallback? onReplyInThread, Widget child) {
    final p = context.pal;
    final seq = entrySeq(entry);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: () =>
          showMessageMenu(context,
              text: text, sessionId: _linkSession, seq: seq, thread: linkThread, onReplyInThread: onReplyInThread),
      // The Mac: a right-click opens what a long press opens.
      onSecondaryTap: isMacOS
          ? () => showMessageMenu(context,
              text: text, sessionId: _linkSession, seq: seq, thread: linkThread, onReplyInThread: onReplyInThread)
          : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 400),
        decoration: BoxDecoration(
          color: highlight ? p.accent.withValues(alpha: 0.12) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: child,
      ),
    );
  }

  /// The session a message's link names: the one it was read from in a merged timeline.
  String? get _linkSession => switch (entry) {
        UserEntry(:final source?) => source,
        AgentEntry(:final source?) => source,
        _ => sessionId,
      };

  /// The session [e]'s files are read from: the one it was read from, else this page's. The live words of another
  /// agent of the room name none; its session is then found by the conversation.
  String? _fileSession(AgentEntry e) =>
      e.source ?? (e.seq != null || e.agentId == null || agent == null || e.agentId == agent!.id ? sessionId : null);

  /// Who ran a group of commands, named only in a multi-agent room.
  String? _runner(String? id) =>
      agentOf == null || id == null ? null : (agentOf!(id)?.label ?? shortAgentId(id));

  /// Who wrote a message: by its agent id in a multi-agent room, else the chat's agent.
  Agent? _author(String? id) {
    final of = agentOf;
    if (of == null || id == null) return agent;
    return of(id);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final e = entry;
    return switch (e) {
      UserEntry() => _message(context, e.text, e.onReplyInThread,
          _UserBubble(
              text: e.text, name: e.name, platform: platform, images: e.images, files: e.files, steered: e.steered)),
      AgentEntry() => _message(context, messageCopyText(e.text), e.onReplyInThread,
          _AgentMessage(
              text: e.text,
              result: e.result,
              agent: _author(e.agentId),
              fallbackName: e.agentId == null || agentOf == null ? null : shortAgentId(e.agentId!),
              images: e.images,
              files: e.files,
              agentId: e.agentId ?? agent?.id,
              fileSession: _fileSession(e),
              conversationId: chat?.conversationId,
              sessionId: sessionId,
              platform: platform,
              showAuthor: showAuthor,
              copyText: copyText)),
      ThreadFooterEntry() => ThreadFooter(summary: e.summary, agent: agent, onOpen: e.onOpen, repliesOnly: e.repliesOnly),
      HandedEntry() => ThreadLink(icon: AppIcons.subdirectoryArrowRight, text: l.repliedToThread(e.title ?? l.untitled), onOpen: e.onOpen),
      InThreadEntry() => ThreadLink(icon: AppIcons.forumOutlined, text: l.inThread(e.excerpt ?? '…'), onOpen: e.onOpen),
      ReasoningEntry() => Padding(
          padding: const EdgeInsets.fromLTRB(42, 2, 16, 6),
          // Markdown, de-bolded, as the web console's THINK rows.
          child: Text.rich(
              reasoningSpan(e.text,
                  platform: platform,
                  code: mono(context, size: 12, color: p.secondary).copyWith(fontStyle: FontStyle.normal)),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: p.tertiary, fontStyle: FontStyle.italic, fontSize: 13)),
        ),
      _ToolGroupEntry() => ToolGroup(
          tools: e.tools, sessionId: sessionId, by: _runner(e.tools.first.agentId), redactTool: redactTool),
      NoticeEntry() => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Center(child: Text(e.text, textAlign: TextAlign.center, style: mono(context, size: 12))),
        ),
      UnsupportedEntry() => Padding(
          padding: const EdgeInsets.fromLTRB(42, 4, 16, 4),
          child: Text(l.unsupported, style: TextStyle(color: p.secondary, fontSize: 13)),
        ),
      TimeEntry() => Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Center(child: Text(e.text, style: mono(context, size: 12))),
        ),
      NewDividerEntry() => const NewDivider(),
      LivePermissionEntry() => _LivePermission(item: e.item, chat: chat, agent: agent),
      FillEntry() => FillCardView(key: ValueKey('fill:${e.item.requestId}'), item: e.item, chat: chat),
      ElicitEntry() => ElicitCardView(key: ValueKey('elicit:${e.item.requestId}'), item: e.item, chat: chat, questions: questions),
      CapabilityEntry() => CapabilityCardView(key: ValueKey('capability:${e.item.requestId}'), item: e.item),
      TaskEntry() => TaskCard(task: e.task, onOpen: e.onOpen),
      CoordinatorActionEntry() => CoordinatorActionCard(action: e.action, agent: agent),
      ToolEntry() => ToolGroup(tools: [e], sessionId: sessionId, by: _runner(e.agentId), redactTool: redactTool),
    };
  }
}

class _UserBubble extends StatelessWidget {
  const _UserBubble(
      {required this.text, this.name, this.platform, this.images = const [], this.files = const [], this.steered});
  final String text;
  final String? name;
  final String? platform;
  final bool? steered;
  final List<ImageAttachment> images;
  final List<MarkedFile> files;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
        if (name != null && name!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(right: 4, bottom: 4),
            child: Text(name!, style: TextStyle(fontSize: 12, color: p.tertiary)),
          ),
        if (text.isNotEmpty)
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: bubbleWidth(context, 0.8)),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: p.sunken,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.border),
              ),
              child: MessageMarkdown(text, platform: platform),
            ),
          ),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: bubbleWidth(context, 0.8)),
          child: AttachmentCards(images: images, files: files, alignEnd: true),
        ),
        if (steered != null) SteerTag(steered: steered!),
      ]),
    );
  }
}

/// Under a message sent into the running turn: "Steering…" until the daemon
/// confirms it went in, then "Steered".
class SteerTag extends StatelessWidget {
  const SteerTag({super.key, required this.steered});
  final bool steered;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.only(top: 4, right: 4),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (steered)
          Icon(AppIcons.subdirectoryArrowRight, size: 13, color: p.tertiary)
        else
          SizedBox(width: 11, height: 11, child: Spinner(strokeWidth: 1.5, color: p.tertiary)),
        const SizedBox(width: 4),
        Text(steered ? l.steered : l.steering, style: TextStyle(fontSize: 12, color: p.tertiary)),
      ]),
    );
  }
}

/// What "Copy text" takes of an agent's message: without the line that stands for a file or an artifact.
String messageCopyText(String text) {
  final caption = parseArtifactMarker(text)?.caption.trimRight();
  if (caption != null) return caption.isEmpty ? text : caption;
  final shared = sharedFileMarker(text);
  if (shared == null) return text;
  return shared.caption.isEmpty ? shared.file.name : shared.caption;
}

/// An agent id cut short, for an agent the organization's list doesn't name.
String shortAgentId(String id) => id.length > 8 ? id.substring(0, 8) : id;

class _AgentMessage extends StatelessWidget {
  const _AgentMessage(
      {required this.text,
      this.result,
      required this.agent,
      this.fallbackName,
      this.images = const [],
      this.files = const [],
      this.agentId,
      this.fileSession,
      this.conversationId,
      this.sessionId,
      this.platform,
      this.showAuthor = true,
      this.copyText});
  final String text;
  final String? copyText;
  final TaskResult? result;
  final Agent? agent;

  /// The name shown when [agent] is unknown.
  final String? fallbackName;
  final bool showAuthor;
  final List<ImageAttachment> images;
  final List<MarkedFile> files;

  /// The agent that wrote it, and the session (or, unknown, the conversation) its shared file is read from.
  final String? agentId;
  final String? fileSession;
  final String? conversationId;

  /// The session the message is in: its artifact cards share one read per artifact.
  final String? sessionId;
  final String? platform;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final a = agent;
    // A publication ends in an artifact marker: the text before it is the caption, the marker a card.
    final published = parseArtifactMarker(text);
    // So does a file it shared: the marker becomes the file's card.
    final shared = published == null ? sharedFileMarker(text) : null;
    final caption = published?.caption.trimRight() ?? shared?.caption ?? text;
    final picture = images.where((i) => i.original != null).firstOrNull;
    final attachmentCards = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      AttachmentCards(images: images, files: files),
      if (shared != null || picture != null)
        Padding(
          padding: EdgeInsets.only(top: caption.isEmpty && images.isEmpty && files.isEmpty ? 0 : 6),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: bubbleWidth(context, 0.78)),
            child: SharedFileCard(
              file: shared?.file,
              image: picture,
              agentId: agentId,
              agent: a,
              sessionId: fileSession,
              conversationId: conversationId,
            ),
          ),
        ),
    ]);
    final artifact = published == null ? null : ArtifactCard(
      key: ValueKey('artifact:${published.artifact.artifactId}:${published.artifact.revision}'),
      marker: published.artifact,
      sessionId: sessionId,
    );
    final name = a?.label ?? fallbackName ?? '';
    return Padding(
      padding: EdgeInsets.only(top: showAuthor ? 6 : 0, bottom: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (showAuthor)
          AgentAvatar(iconUrl: a?.iconUrl, runtime: a?.runtime, name: name, size: 26, showDot: false)
        else
          const SizedBox(width: 26),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (showAuthor) ...[
              Text(name, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.agentName)),
              const SizedBox(height: 4),
            ],
            if (result case final card?)
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: bubbleWidth(context, 0.78)),
                child: TaskResultCard(result: card, content: [
                  if (caption.isNotEmpty) MessageMarkdown(caption, platform: platform),
                  ?artifact,
                  attachmentCards,
                ]),
              )
            else ...[
              if (caption.isNotEmpty)
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: bubbleWidth(context, 0.78)),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: p.agentBubble,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.agentBubbleBorder),
                    ),
                    child: MessageMarkdown(caption, platform: platform),
                  ),
                ),
              if (artifact != null)
                Padding(
                  padding: EdgeInsets.only(top: caption.isEmpty ? 0 : 6),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: bubbleWidth(context, 0.78)),
                    child: artifact,
                  ),
                ),
              attachmentCards,
            ],
            if (copyText case final all?) _CopyTurnButton(text: all),
          ]),
        ),
      ]),
    );
  }
}

/// Copies a finished answer, under its last message as in the web console on a phone.
class _CopyTurnButton extends StatelessWidget {
  const _CopyTurnButton({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final size = isMacOS ? 26.0 : 44.0;
    return IconButton(
      tooltip: l.copyReply,
      onPressed: () => _copy(context, text),
      icon: Icon(AppIcons.copyRounded, size: isMacOS ? 14 : 16, color: context.pal.tertiary),
      // The glyph lines up with the bubble's edge; the rest of the target is beside it.
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.only(left: 4),
      constraints: BoxConstraints.tightFor(width: size, height: size),
      style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap, minimumSize: Size.square(size)),
    );
  }
}

Future<void> _copy(BuildContext context, String text) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context).copied)));
}

/// What the copy button under a message takes: the text of the answer it ends, all its author said since the person
/// (or another agent) last spoke. Task results answer for themselves. While the newest answer is still being written
/// ([streaming]) it has none.
Map<AgentEntry, String> answerCopies(Iterable<Entry> entries, {bool streaming = false}) {
  final out = Map<AgentEntry, String>.identity();
  AgentEntry? last;
  var said = <String>[];
  void end() {
    if (last case final e? when said.isNotEmpty) out[e] = said.join('\n\n');
    last = null;
    said = [];
  }

  for (final e in entries) {
    if (e is UserEntry) end();
    if (e is! AgentEntry || e.result != null) continue;
    if (last != null && last!.agentId != e.agentId) end();
    last = e;
    final text = messageCopyText(e.text);
    if (text.trim().isNotEmpty) said.add(text);
  }
  if (!streaming) end();
  return out;
}

/// "> Ran 2 commands": collapsed by default; each command shows its output
/// preview; a truncated body loads the rest on demand.
class ToolGroup extends StatefulWidget {
  const ToolGroup({super.key, required this.tools, this.sessionId, this.by, this.redactTool});
  final List<ToolEntry> tools;
  final String? sessionId;
  final bool Function(ToolEntry)? redactTool;

  /// The agent that ran them, named in a multi-agent room ("Agent B ran 2 commands").
  final String? by;
  @override
  State<ToolGroup> createState() => _ToolGroupState();
}

class _ToolGroupState extends State<ToolGroup> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final failed = widget.tools.any((t) => t.status == 'failed');
    return Padding(
      padding: const EdgeInsets.fromLTRB(36, 0, 0, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(
          button: true,
          expanded: _open,
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => setState(() => _open = !_open),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 36),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(_open ? AppIcons.expandMore : AppIcons.chevronRight, size: 18, color: p.tertiary),
                const SizedBox(width: 4),
                Text(widget.by == null ? l.ranCommands(widget.tools.length) : l.agentRanCommands(widget.by!, widget.tools.length),
                    style: TextStyle(fontSize: 14, color: failed ? p.error : p.secondary)),
              ]),
            ),
          ),
        ),
        if (_open)
          Container(
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: p.border),
            ),
            child: Column(children: [
              for (var i = 0; i < widget.tools.length; i++) ...[
                if (i > 0) Divider(height: 1, color: p.hairline),
                _ToolRow(
                  key: ValueKey((widget.sessionId, widget.tools[i].toolCallId, i)),
                  tool: widget.tools[i],
                  sessionId: widget.sessionId,
                  redacted: widget.redactTool?.call(widget.tools[i]) ?? false,
                ),
              ],
            ]),
          ),
      ]),
    );
  }
}

class _ToolRow extends StatefulWidget {
  const _ToolRow({super.key, required this.tool, this.sessionId, required this.redacted});
  final ToolEntry tool;
  final String? sessionId;
  final bool redacted;
  @override
  State<_ToolRow> createState() => _ToolRowState();
}

class _ToolRowState extends State<_ToolRow> {
  bool _loading = false;
  bool _failed = false;
  String? _full;

  /// A long body the app already has shows its start until asked.
  bool _whole = false;
  static const _preview = 1200;

  Future<void> _showFull() async {
    final id = widget.tool.toolCallId;
    final sid = widget.sessionId;
    if (id == null || sid == null) return;
    final app = AppScope.read(context);
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final buf = StringBuffer();
      int? off = 0;
      var guard = 0;
      while (off != null && guard++ < 50) {
        final c = await app.client.toolBody(app.current!.orgId, sid, id, offset: off);
        buf.write(c.data);
        off = c.nextOffset;
      }
      if (mounted) setState(() => _full = buf.toString());
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final t = widget.tool;
    final parts = widget.redacted ? const <(ToolPart, String)>[] : toolBodyParts(_full ?? t.body);
    final cut = !_whole && _full == null && parts.any((e) => e.$2.length > _preview);
    final canLoad = t.truncated && _full == null && t.toolCallId != null && widget.sessionId != null;
    final title = widget.redacted ? 'sendMessage' : t.title;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('>_', style: mono(context, size: 12, color: t.status == 'failed' ? p.error : p.tertiary)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(title.isEmpty ? '…' : title,
                maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: p.ink)),
          ),
        ]),
        for (final (part, text) in parts) ...[
          Padding(
            padding: const EdgeInsets.only(left: 24, top: 6, bottom: 4),
            child: Text(
                switch (part) {
                  ToolPart.input => l.toolInput,
                  ToolPart.output => l.toolOutput,
                  ToolPart.content => l.toolContent,
                  ToolPart.raw => l.toolDetails,
                },
                style: mono(context, size: 11, color: p.secondary)),
          ),
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(left: 24),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(color: p.sunken, borderRadius: BorderRadius.circular(6)),
            child: SelectableText(
              cut && text.length > _preview ? '${text.substring(0, _preview)}…' : text,
              style: mono(context, size: 12, color: p.ink),
            ),
          ),
        ],
        if (cut || (!widget.redacted && canLoad))
          Padding(
            padding: const EdgeInsets.only(left: 16),
            child: TextButton(
                onPressed: _loading ? null : () => canLoad ? _showFull() : setState(() => _whole = true),
                child: Text(_loading ? l.loadingShort : l.showFull)),
          ),
        if (_failed)
          Padding(
            padding: const EdgeInsets.only(left: 24, top: 4),
            child: Text(l.loadRestFailed, style: TextStyle(color: p.error, fontSize: 12)),
          ),
      ]),
    );
  }
}

/// Approval asked inside a live web chat (permission frame).
class _LivePermission extends StatelessWidget {
  const _LivePermission({required this.item, required this.chat, required this.agent});
  final LiveItem item;
  final ChatController? chat;
  final Agent? agent;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final a = agent;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: AppCard(
        leftBar: p.paused,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            AgentAvatar(iconUrl: a?.iconUrl, runtime: a?.runtime, name: a?.label ?? '', size: 18, showDot: false),
            const SizedBox(width: 8),
            Expanded(
              child: Text(a?.label ?? '', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            ),
            if (item.text.isNotEmpty) Pill(item.text),
          ]),
          if ((item.detail ?? '').isNotEmpty) ...[
            const SizedBox(height: 10),
            ApprovalCommand(item.detail!),
          ],
          const SizedBox(height: 10),
          if (item.answered)
            Row(children: [
              Icon(item.allowed == true ? AppIcons.checkCircleOutline : AppIcons.block,
                  size: 16, color: item.allowed == true ? p.online : p.secondary),
              const SizedBox(width: 6),
              Text(item.allowed == true ? l.allowedOnce : l.denied,
                  style: TextStyle(color: item.allowed == true ? p.online : p.secondary)),
            ])
          else
            ApprovalChoices([
              ApprovalChoice(l.deny, chat == null ? null : () => chat!.answerPermission(item, false)),
              ApprovalChoice(l.approve, chat == null ? null : () => chat!.answerPermission(item, true), primary: true),
            ]),
        ]),
      ),
    );
  }
}

/// The widest a message bubble gets: a share of the screen on a phone; on
/// the Mac a share of its column, up to a comfortable line length.
double bubbleWidth(BuildContext context, double share) {
  final w = MediaQuery.sizeOf(context).width * share;
  return isMacOS ? math.min(w, 640) : w;
}

/// Long press on a message: Reply in thread (on a thread root), Copy, and
/// Share (its console link, when it has a transcript seq and the console is
/// known). A message in a thread links as `?thread=<root>#msg=<seq>`.
Future<void> showMessageMenu(BuildContext context,
    {required String text, String? sessionId, int? seq, String? thread, VoidCallback? onReplyInThread}) async {
  final l = AppLocalizations.of(context);
  final app = AppScope.read(context);
  final canShare = sessionId != null && seq != null && consoleUri(app, '-', 'sessions') != null;
  Haptics.medium();
  final choice = await showActionMenu<String>(context, cancel: l.cancel, actions: [
    if (onReplyInThread != null) MenuAction('reply', AppIcons.forumOutlined, l.replyInThread),
    MenuAction('copy', AppIcons.copyOutlined, l.copyText),
    if (canShare) MenuAction('share', AppIcons.iosShare, l.shareMessage),
  ]);
  switch (choice) {
    case 'reply':
      onReplyInThread?.call();
    case 'copy':
      if (context.mounted) await _copy(context, text);
    case 'share':
      if (sessionId == null) return;
      final link = sessionLink(app, await currentOrgSlug(app), sessionId, seq: seq, thread: thread);
      if (link == null || !context.mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      await SharePlus.instance.share(ShareParams(
        uri: link,
        sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      ));
  }
}
