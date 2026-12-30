import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_client.dart';
import '../../core/api/meeting_schedules.dart';
import '../../core/api/meetings.dart';
import '../../core/api/models.dart';
import '../../core/artifacts/cache.dart';
import '../../core/auth/app_state.dart';
import '../../core/auth/native.dart';
import '../../core/meetings/agent_meetings.dart';
import '../../core/meetings/upcoming.dart';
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

/// Google Meeting on an agent's page: Join, now or later, where the notetaker is, what it is to join, and the agent's
/// recent meetings with their switches and End call. Nothing at all unless the deployment runs the notetaker and the agent has the integration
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
  UpcomingMeetingsController? _upcoming;
  String? _zone;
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
    _upcoming?.active = on;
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
        final meetings = _meetings = AgentMeetingsController(client: client, org: org, agentId: widget.agent.id);
        _upcoming =
            UpcomingMeetingsController(client: client, org: org, agentId: widget.agent.id, onStarted: meetings.refresh);
      });
      updateKeepAlive();
      // Needed only for a join at a later time, so the card doesn't wait for it.
      unawaited(Native.timeZone().then((zone) => _zone = zone));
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
    _upcoming?.dispose();
    super.dispose();
  }

  /// The agent runs on the deployment's pool: on a set that is none of the organization's own.
  bool _onCloud(AppState app) {
    final a = widget.agent;
    if (a.placementKind != 'set' && a.placementKind != 'pool') return false;
    final machines = app.orgData?.machines ?? const <Machine>[];
    return !(a.setId != null && machines.any((m) => m.memberSetId == a.setId));
  }

  void _join(AppState app, {MeetingSchedule? schedule}) => unawaited(showJoinMeetingSheet(context,
      agent: widget.agent,
      meetings: _meetings!,
      upcoming: _upcoming!,
      onCloud: _onCloud(app),
      zone: _zone,
      schedule: schedule));

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final meetings = _meetings;
    final upcoming = _upcoming;
    if (meetings == null || upcoming == null) return const SizedBox.shrink();
    final app = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([meetings, upcoming]),
      builder: (context, _) {
        if (!meetings.settled || meetings.missing) return const SizedBox.shrink();
        final l = AppLocalizations.of(context);
        final p = context.pal;
        final name = widget.agent.label;
        final read = meetings.read;
        final rows = _recent(read);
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
                          : () => _join(app),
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
            if (_Upcoming.any(upcoming))
              _Upcoming(
                  upcoming: upcoming,
                  name: name,
                  canWrite: app.canWrite,
                  onEdit: (s) => _join(app, schedule: s)),
            if (rows.isNotEmpty)
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _Heading(l.meetingsRecent),
                for (final row in rows)
                  if (row.meeting case final m?)
                    _MeetingRow(
                        key: ValueKey(m.meetingId), meeting: m, meetings: meetings, name: name, canWrite: app.canWrite)
                  else if (row.unsent case final u?)
                    _UnsentRow(key: ValueKey(u.id), run: u),
              ]),
          ]),
        );
      },
    );
  }
}

/// As many as the server lists; a meeting still going on shows whatever came after it.
const _recentMax = 5;

/// The recent meetings and the scheduled joins that were not sent, newest first.
List<({AgentMeeting? meeting, UnsentMeeting? unsent})> _recent(AgentMeetings? read) {
  if (read == null) return const [];
  if (read.unsent.isEmpty) return [for (final m in read.meetings) (meeting: m, unsent: null)];
  final rows = [
    for (final m in read.meetings) (m.createdAt, (meeting: m as AgentMeeting?, unsent: null as UnsentMeeting?)),
    for (final u in read.unsent) (u.startsAt, (meeting: null as AgentMeeting?, unsent: u as UnsentMeeting?)),
  ]..sort((a, b) => b.$1.compareTo(a.$1));
  var past = 0;
  return [
    for (final (_, r) in rows)
      if (!(r.meeting?.status.over ?? true) || past++ < _recentMax) r,
  ];
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
        child: Semantics(
          header: true,
          child: Text(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: context.pal.secondary)),
        ),
      );
}

/// The layout of a row without switches: an icon, what it is, what there is to say about it, when, and its menu.
class _Row extends StatelessWidget {
  const _Row({super.key, required this.icon, required this.title, required this.detail, required this.time, this.bad = false, this.onMenu});
  final Widget icon;
  final String title;
  final String detail;
  final String time;
  final bool bad;
  final VoidCallback? onMenu;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    void menu() {
      Haptics.medium();
      onMenu!();
    }

    return InkWell(
      onTap: onMenu,
      onLongPress: onMenu == null ? null : menu,
      onSecondaryTap: isMacOS && onMenu != null ? menu : null,
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, 8, onMenu == null ? 14 : 4, 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 20, height: 20, child: icon),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500, height: 1.3)),
              if (detail.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(detail, style: TextStyle(fontSize: 13, color: bad ? p.error : p.secondary, height: 1.35)),
              ],
              const SizedBox(height: 2),
              Text(time, style: mono(context, size: 12)),
            ]),
          ),
          if (onMenu != null)
            IconButton(
              tooltip: AppLocalizations.of(context).meetingActions,
              onPressed: onMenu,
              icon: Icon(AppIcons.moreVert, size: 20, color: p.secondary),
            ),
        ]),
      ),
    );
  }
}

/// An occurrence of a scheduled join on its way to the meeting service, or never sent and why.
class _UnsentRow extends StatelessWidget {
  const _UnsentRow({super.key, required this.run});
  final UnsentMeeting run;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final sending = run.state == 'sending';
    final code = parseMeetCode(run.code ?? '');
    final at = run.startsAt.toLocal();
    return _Row(
      icon: sending
          ? const Padding(padding: EdgeInsets.all(2), child: Spinner(strokeWidth: 2))
          : Icon(AppIcons.errorOutline, size: 18, color: context.pal.error),
      title: [l.meetingUnnamed, ?run.code].join(' '),
      detail: unsentText(l, run),
      bad: !sending,
      time: (at.year == DateTime.now().year ? DateFormat.MMMd() : DateFormat.yMMMd()).add_jm().format(at),
      onMenu: code == null
          ? null
          : () async {
              final open = await showActionMenu<bool>(context,
                  cancel: l.cancel, actions: [MenuAction(true, AppIcons.openInNew, l.meetingOpenInMeet)]);
              if (open == true) unawaited(launchUrl(meetUrl(code), mode: LaunchMode.externalApplication));
            },
    );
  }
}

enum _Change { edit, skip, delete }

/// What the notetaker is to join, by next start; nothing when there is nothing.
class _Upcoming extends StatelessWidget {
  const _Upcoming({required this.upcoming, required this.name, required this.canWrite, required this.onEdit});
  final UpcomingMeetingsController upcoming;

  /// The agent's.
  final String name;
  final bool canWrite;
  final void Function(MeetingSchedule) onEdit;

  static bool any(UpcomingMeetingsController c) {
    final r = c.read;
    return c.failure != null || (r != null && (r.schedules.isNotEmpty || r.invited.isNotEmpty || r.invitedUnread));
  }

  Future<void> _menu(BuildContext context, MeetingSchedule s) async {
    final l = AppLocalizations.of(context);
    final pick = await showActionMenu<_Change>(context, cancel: l.cancel, actions: [
      MenuAction(_Change.edit, AppIcons.driveFileRenameOutline, l.meetingScheduleEdit),
      if (s.when.repeat != MeetingRepeat.none)
        MenuAction(_Change.skip, AppIcons.skipNext, l.meetingScheduleSkip(DateFormat.MMMd().format(s.nextAt.toLocal()))),
      MenuAction(_Change.delete, AppIcons.deleteOutline, l.meetingScheduleDelete),
    ]);
    if (pick == null || !context.mounted) return;
    switch (pick) {
      case _Change.edit:
        onEdit(s);
      case _Change.skip:
        unawaited(upcoming.skip(s));
      case _Change.delete:
        final sure = await confirmDialog(context,
            title: l.meetingScheduleDeleteTitle,
            body: s.when.repeat == MeetingRepeat.none
                ? l.meetingScheduleDeleteOnce(name, s.join.code)
                : l.meetingScheduleDeleteAll(name, s.join.code),
            cancel: l.cancel,
            confirm: l.meetingScheduleDelete,
            destructive: true);
        if (sure != true) return;
        Haptics.medium();
        await upcoming.delete(s);
    }
  }

  static String _time(DateTime at) {
    final t = at.toLocal();
    return (t.year == DateTime.now().year ? DateFormat.MMMEd() : DateFormat.yMMMEd()).add_jm().format(t);
  }

  Widget _scheduled(BuildContext context, AppLocalizations l, MeetingSchedule s) {
    final w = s.when;
    final here = s.nextAt.toLocal();
    // "Every week on Tuesday" is said of the schedule's own clock, so one that reads otherwise than this device's is named.
    final same = MeetingWhen.dateOf(here) == w.date && MeetingWhen.timeOf(here.hour, here.minute) == w.time;
    return _Row(
      key: ValueKey(s.id),
      icon: Icon(AppIcons.accessTime, size: 18, color: context.pal.tertiary),
      title: '${l.meetingUnnamed} ${s.join.code}',
      detail: [
        if (w.repeat != MeetingRepeat.none) repeatText(l, w),
        if (!same) l.meetingZoned(DateFormat.jm().format(w.shown), zoneText(w.timezone)),
        if (s.scheduledBy case final by?) l.meetingScheduledBy(by),
      ].join(' · '),
      time: _time(s.nextAt),
      onMenu: canWrite && s.canEdit ? () => _menu(context, s) : null,
    );
  }

  Widget _invited(BuildContext context, AppLocalizations l, InvitedMeeting m) => _Row(
        key: ValueKey(m.id),
        icon: Icon(AppIcons.event, size: 18, color: context.pal.tertiary),
        title: m.title ?? l.meetingUnnamed,
        detail: [
          l.meetingFromInvite,
          if (m.repeats) l.meetingRepeats,
          if (m.invitedBy case final by?) l.meetingInvitedBy(by),
        ].join(' · '),
        time: _time(m.startsAt),
      );

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final read = upcoming.read ?? const UpcomingMeetings();
    final rows = [
      for (final s in read.schedules) (s.nextAt, _scheduled(context, l, s)),
      for (final m in read.invited) (m.startsAt, _invited(context, l, m)),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    Widget note(String text, Color color) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
        child: Text(text, style: TextStyle(fontSize: 13, color: color, height: 1.35)));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _Heading(l.meetingsUpcoming),
      for (final (_, row) in rows) row,
      if (read.invitedUnread) note(l.meetingInvitesOffline(name), p.secondary),
      if (upcoming.failure case final failure?)
        Semantics(
          liveRegion: true,
          child: note(failure == UpcomingFailure.started ? l.meetingScheduleStarted : l.meetingScheduleFailed, p.error),
        ),
    ]);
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
