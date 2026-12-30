import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_client.dart';
import '../../core/api/meetings.dart';
import '../../core/api/models.dart';
import '../../core/artifacts/cache.dart';
import '../../core/auth/app_state.dart';
import '../../core/meetings/agent_meetings.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/icons.dart';
import '../../ui/platform.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../artifacts/artifact_open.dart';
import '../nav.dart';
import 'join_meeting_sheet.dart';
import 'meeting_text.dart';

/// Google Meeting on an agent's page: Join, where the notetaker is, and the agent's recent meetings with their
/// switches and End call. Nothing at all unless the deployment runs the notetaker and the agent has the integration
/// (added and removed in the console). It is read only while on screen with the app in front.
class AgentMeetingsCard extends StatefulWidget {
  const AgentMeetingsCard({super.key, required this.agent});
  final Agent agent;

  @override
  State<AgentMeetingsCard> createState() => _AgentMeetingsCardState();
}

class _AgentMeetingsCardState extends State<AgentMeetingsCard>
    with WidgetsBindingObserver, AutomaticKeepAliveClientMixin {
  /// Scrolled out of the page's list, a join sent from here is not forgotten.
  @override
  bool get wantKeepAlive => _meetings != null;

  AgentMeetingsController? _meetings;
  bool _included = true;
  bool _asking = false;
  bool _asked = false;
  bool _onScreen = false;
  bool _inFront = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Off under a page pushed over this one, and in a tab of the Mac's sidebar that isn't shown.
    _onScreen = TickerMode.valuesOf(context).enabled && Visibility.of(context);
    _follow();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Inactive is still in sight: another window in front on the Mac, a system alert on iOS.
    _inFront = state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
    _follow();
  }

  void _follow() {
    final on = _onScreen && _inFront;
    _meetings?.active = on;
    if (on && !_asked) unawaited(_ask());
  }

  /// Whether the agent takes meetings; a failure is asked again when the page next comes back.
  Future<void> _ask() async {
    if (_asking) return;
    _asking = true;
    final app = AppScope.read(context);
    final org = app.current?.orgId;
    final client = app.client;
    try {
      if (org == null || !await ArtifactsAvailability.meetings(client)) return;
      final it = await client.meetingIntegration(org, widget.agent.id);
      _asked = true;
      if (!mounted || !it.added) return;
      setState(() {
        _included = it.included;
        _meetings = AgentMeetingsController(client: client, org: org, agentId: widget.agent.id);
      });
      updateKeepAlive();
      _follow();
    } on ApiException catch (e) {
      if (e.status == 404) _asked = true;
    } catch (_) {
    } finally {
      _asking = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _meetings?.dispose();
    super.dispose();
  }

  /// The agent runs on the deployment's pool: on a set that is none of the organization's own.
  bool _onCloud(AppState app) {
    final a = widget.agent;
    if (a.placementKind != 'set' && a.placementKind != 'pool') return false;
    final machines = app.orgData?.machines ?? const <Machine>[];
    return !(a.setId != null && machines.any((m) => m.memberSetId == a.setId));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final meetings = _meetings;
    if (meetings == null) return const SizedBox.shrink();
    final app = AppScope.of(context);
    return ListenableBuilder(
      listenable: meetings,
      builder: (context, _) {
        if (!meetings.settled || meetings.missing) return const SizedBox.shrink();
        final l = AppLocalizations.of(context);
        final p = context.pal;
        final name = widget.agent.label;
        final read = meetings.read;
        final broke = read?.outOfCredits ?? false;
        final sent = meetings.sent;
        final untold = meetings.untold;
        Widget note(String text, {Color? color, Widget? leading, Widget? trailing}) => Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (leading != null) ...[leading, const SizedBox(width: 10)],
                Expanded(child: Text(text, style: TextStyle(fontSize: 14, color: color ?? p.secondary, height: 1.4))),
                ?trailing,
              ]),
            );
        return Padding(
          padding: const EdgeInsets.only(top: 14),
          child: GroupCard(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 10, 6),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(children: [
                  Icon(AppIcons.videocamOutlined, size: 20, color: p.secondary),
                  const SizedBox(width: 12),
                  Expanded(
                      child: Text(l.googleMeeting, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500))),
                  if (_included && app.canWrite) ...[
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: broke || meetings.joining
                          ? null
                          : () => showJoinMeetingSheet(context,
                              agent: widget.agent, meetings: meetings, onCloud: _onCloud(app)),
                      child: Text(meetings.joining ? l.meetingJoining : l.meetingJoin),
                    ),
                  ],
                ]),
              ),
            ),
            if (!_included) note(l.meetingNotIncludedKept) else if (broke) note(l.meetingRefusedNoCredits),
            if (untold != null)
              Semantics(
                liveRegion: true,
                child: note(joinRefusalText(l, untold, name),
                    color: p.error, leading: Icon(AppIcons.errorOutline, size: 18, color: p.error)),
              ),
            if (sent != null)
              Semantics(
                liveRegion: true,
                child: InkWell(
                  onTap: meetings.sentOpen ? () => openSessionPage(context, sent.sessionId) : null,
                  child: note(
                    meetingStatusText(l, sent.status),
                    color: meetingPhase(sent.status) == MeetingPhase.failed ? p.error : null,
                    leading: _PhaseIcon(meetingPhase(sent.status)),
                    trailing: meetings.sentOpen ? Icon(AppIcons.chevronRight, color: p.tertiary) : null,
                  ),
                ),
              ),
            if (read != null && read.meetings.isNotEmpty)
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
                  child: Semantics(
                    header: true,
                    child: Text(l.meetingsRecent,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.secondary)),
                  ),
                ),
                for (final m in read.meetings)
                  _MeetingRow(
                      key: ValueKey(m.meetingId), meeting: m, meetings: meetings, name: name, canWrite: app.canWrite),
              ]),
          ]),
        );
      },
    );
  }
}

/// A spinner while it moves by itself, else a glyph; the words beside it say the same.
class _PhaseIcon extends StatelessWidget {
  const _PhaseIcon(this.phase, {this.busy = false});
  final MeetingPhase phase;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SizedBox(
      width: 20,
      height: 20,
      child: busy || phase.moving
          ? const Padding(padding: EdgeInsets.all(2), child: Spinner(strokeWidth: 2))
          : switch (phase) {
              MeetingPhase.inCall => Icon(AppIcons.checkCircleOutline, size: 18, color: p.online),
              MeetingPhase.failed => Icon(AppIcons.errorOutline, size: 18, color: p.error),
              _ => Icon(AppIcons.videocamOutlined, size: 18, color: p.tertiary),
            },
    );
  }
}

enum _Action { notes, conversation, meet, audio, screen, end }

/// One meeting: its notes' title or its code, where its notetaker is and what it records, when, and who sent it. A
/// tap opens its notes, or its conversation until there are any; the rest is in its menu.
class _MeetingRow extends StatelessWidget {
  const _MeetingRow({super.key, required this.meeting, required this.meetings, required this.name, required this.canWrite});
  final AgentMeeting meeting;
  final AgentMeetingsController meetings;

  /// The agent's.
  final String name;
  final bool canWrite;

  /// A server without the switch records audio as the join asked.
  bool _isOn(MeetingSwitch s) => meeting.switchOn(s) ?? (s == MeetingSwitch.audio && meeting.record != 'none');

  bool get _controls => canWrite && meeting.canLeave && !meetings.leaving(meeting);

  void _open(BuildContext context, _Action a) {
    switch (a) {
      case _Action.notes:
        openArtifact(context, meeting.notesArtifactId!, title: meeting.title);
      case _Action.conversation:
        openSessionPage(context, meeting.sessionId);
      case _Action.meet:
        unawaited(launchUrl(meetUrl(parseMeetCode(meeting.code!)!), mode: LaunchMode.externalApplication));
      case _Action.audio:
        unawaited(meetings.turn(meeting, MeetingSwitch.audio, !_isOn(MeetingSwitch.audio)));
      case _Action.screen:
        unawaited(meetings.turn(meeting, MeetingSwitch.screen, !_isOn(MeetingSwitch.screen)));
      case _Action.end:
        unawaited(_end(context));
    }
  }

  Future<void> _end(BuildContext context) async {
    final l = AppLocalizations.of(context);
    final sure = await confirmDialog(context,
        title: l.meetingEndTitle(name),
        body: l.meetingEndBody(name),
        cancel: l.cancel,
        confirm: l.meetingEndCall,
        destructive: true);
    if (sure != true) return;
    Haptics.medium();
    await meetings.leave(meeting);
  }

  Future<void> _menu(BuildContext context) async {
    final l = AppLocalizations.of(context);
    final inCall = meetingPhase(meeting.status) == MeetingPhase.inCall;
    final audio = _isOn(MeetingSwitch.audio), screen = _isOn(MeetingSwitch.screen);
    final switches = _controls && inCall && !meetings.turningAny;
    final pick = await showActionMenu<_Action>(context, cancel: l.cancel, actions: [
      if (meeting.notesArtifactId != null) MenuAction(_Action.notes, AppIcons.articleOutlined, l.meetingNotesTitle),
      if (!meeting.sessionPending)
        MenuAction(_Action.conversation, AppIcons.chatBubbleOutline, l.meetingOpenConversation),
      if (meeting.code != null && parseMeetCode(meeting.code!) != null)
        MenuAction(_Action.meet, AppIcons.openInNew, l.meetingOpenInMeet),
      if (switches && meeting.audioOn != null)
        MenuAction(_Action.audio, audio ? AppIcons.micOff : AppIcons.micOutlined,
            audio ? l.meetingAudioStop : l.meetingAudioStart),
      if (switches && meeting.screenOn != null)
        MenuAction(_Action.screen, screen ? AppIcons.stopCircleOutlined : AppIcons.monitor,
            screen ? l.meetingScreenStop : l.meetingScreenStart),
      if (_controls) MenuAction(_Action.end, AppIcons.callEnd, l.meetingEndCall),
    ]);
    if (pick != null && context.mounted) _open(context, pick);
  }

  /// What is recorded now, or the switch on its way; null out of the call.
  String? _recording(AppLocalizations l, bool inCall) {
    final turning = meetings.turning(meeting);
    if (turning != null) {
      return switch (turning.what) {
        MeetingSwitch.audio => turning.on ? l.meetingAudioStarting : l.meetingAudioStopping,
        MeetingSwitch.screen => turning.on ? l.meetingScreenStarting : l.meetingScreenStopping,
      };
    }
    if (!inCall) return null;
    return switch ((_isOn(MeetingSwitch.audio), _isOn(MeetingSwitch.screen))) {
      (true, true) => l.meetingRecordingBoth,
      (true, false) => l.meetingRecordingAudio,
      (false, true) => l.meetingRecordingScreen,
      (false, false) => l.meetingRecordingNone,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final m = meeting;
    final phase = meetingPhase(m.status);
    final leaving = meetings.leaving(m);
    final inCall = phase == MeetingPhase.inCall && !leaving;
    // Before the call, what it is to start with; after it, what came of it.
    final transcribeOnly = m.admittedAt != null
        ? m.status.over && !(m.audioKept ?? m.record != 'none') && !m.screensKept
        : !inCall && m.record == 'none';
    final parts = <(String, bool)>[
      (leaving ? l.meetingLeaving : meetingStatusText(l, m.status), phase == MeetingPhase.failed),
      if (_recording(l, inCall) case final recording?) (recording, false),
      if (m.transcriptIssue != null)
        (m.transcriptIssue == 'out_of_credits' ? l.meetingIssueCredits : l.meetingIssueFailed, true),
      if (transcribeOnly) (l.meetingKeepNone, false),
    ];
    final day = m.createdAt.year == DateTime.now().year ? DateFormat.MMMd() : DateFormat.yMMMd();
    final error = switch (meetings.unturned(m)) {
      SwitchFailure.refused when inCall => l.meetingSwitchRefused,
      SwitchFailure.unreachable when inCall => l.meetingUnreachable,
      _ => meetings.unleft(m) && !m.status.over ? l.meetingUnreachable : null,
    };
    void menu() {
      Haptics.medium();
      unawaited(_menu(context));
    }

    return InkWell(
      onTap: m.notesArtifactId != null
          ? () => _open(context, _Action.notes)
          : !m.sessionPending
              ? () => _open(context, _Action.conversation)
              : () => _menu(context),
      onLongPress: menu,
      onSecondaryTap: isMacOS ? menu : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _PhaseIcon(phase, busy: leaving),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(m.title ?? [l.meetingUnnamed, ?m.code].join(' '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500, height: 1.3)),
              const SizedBox(height: 2),
              Text.rich(
                TextSpan(children: [
                  for (final (i, (text, bad)) in parts.indexed) ...[
                    if (i > 0) const TextSpan(text: ' · '),
                    TextSpan(text: text, style: bad ? TextStyle(color: p.error) : null),
                  ],
                ]),
                style: TextStyle(fontSize: 13, color: p.secondary, height: 1.35),
              ),
              if (error != null)
                Semantics(
                    liveRegion: true, child: Text(error, style: TextStyle(fontSize: 13, color: p.error, height: 1.35))),
              if (meetings.conversationLate(m))
                Text(l.meetingConversationLate(name), style: TextStyle(fontSize: 13, color: p.secondary, height: 1.35)),
              const SizedBox(height: 2),
              Text(
                [day.add_jm().format(m.createdAt), if (m.invitedBy != null) l.meetingInvitedBy(m.invitedBy!)].join(' · '),
                style: mono(context, size: 12),
              ),
            ]),
          ),
          IconButton(
            tooltip: l.meetingActions,
            onPressed: () => _menu(context),
            icon: Icon(AppIcons.moreVert, size: 20, color: p.secondary),
          ),
        ]),
      ),
    );
  }
}
