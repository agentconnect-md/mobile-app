import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../core/api/meeting_schedules.dart';
import '../../core/api/meetings.dart';
import '../../core/api/models.dart';
import '../../core/meetings/agent_meetings.dart';
import '../../core/meetings/upcoming.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/icons.dart';
import '../../ui/platform.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'meeting_text.dart';

/// Sends [agent]'s notetaker to a Google Meet now or at a later time, or changes [schedule]: a sheet on a phone, a
/// dialog on the Mac. [onCloud]: the agent runs on the deployment's pool. [zone]: this device's time zone; without it,
/// or at a server without scheduled joins, there is no later.
Future<void> showJoinMeetingSheet(BuildContext context,
        {required Agent agent,
        required AgentMeetingsController meetings,
        required UpcomingMeetingsController upcoming,
        required bool onCloud,
        String? zone,
        MeetingSchedule? schedule}) =>
    showAppSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => JoinMeetingSheet(
          name: agent.label, meetings: meetings, upcoming: upcoming, onCloud: onCloud, zone: zone, schedule: schedule),
    );

class JoinMeetingSheet extends StatefulWidget {
  const JoinMeetingSheet({
    super.key,
    required this.name,
    required this.meetings,
    required this.upcoming,
    required this.onCloud,
    this.zone,
    this.schedule,
  });
  final String name;
  final AgentMeetingsController meetings;
  final UpcomingMeetingsController upcoming;
  final bool onCloud;
  final String? zone;
  final MeetingSchedule? schedule;

  @override
  State<JoinMeetingSheet> createState() => _JoinMeetingSheetState();
}

class _JoinMeetingSheetState extends State<JoinMeetingSheet> {
  final _link = TextEditingController();
  MeetingRecord _record = MeetingRecord.audio;
  bool _anonymous = false;
  bool _oursHosts = true;
  JoinRefusal? _refused;

  /// The scheduled join to change, as it was last read.
  late MeetingSchedule? _editing = widget.schedule;

  /// Null while the notetaker is to go now. A scheduled join keeps the zone it was made in.
  MeetingWhen? _when;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (_editing case final s?) _show(s);
  }

  void _show(MeetingSchedule s) {
    _link.text = meetUrl(s.join.code).toString();
    _record = s.join.record;
    _anonymous = s.join.anonymous;
    _oursHosts = s.join.oursHosts ?? true;
    _when = s.when;
  }

  /// Who hosts a scheduled meeting stays with it while the agent is away and can't say that it goes by it.
  bool get _asksHost => (widget.meetings.read?.hosted ?? false) || _editing?.join.oursHosts != null;

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  void _set(VoidCallback change) => setState(() {
        change();
        _refused = null;
      });

  Future<void> _join() async {
    final meetings = widget.meetings;
    if (meetings.joining || _saving) return;
    final code = parseMeetCode(_link.text);
    if (code == null) return setState(() => _refused = JoinRefusal.invalidLink);
    setState(() => _refused = null);
    final ask = MeetingJoin(code: code, record: _record, anonymous: _anonymous, oursHosts: _asksHost ? _oursHosts : null);
    final at = _when;
    if (at != null) return _save(ask, at);
    final refused = await meetings.join(ask, onCloud: widget.onCloud);
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) {
      // The sheet was closed meanwhile, or is on its way out: the card says it, and there is nothing left to pop.
      if (refused != null) meetings.untold = refused;
      return;
    }
    if (refused == null) return Navigator.pop(context);
    setState(() => _refused = refused);
  }

  /// Saves the scheduled join; one whose occurrence started meanwhile is shown as it is now.
  Future<void> _save(MeetingJoin ask, MeetingWhen when) async {
    setState(() => _saving = true);
    final refused = await widget.upcoming.save(ask, when, old: _editing);
    // Closed meanwhile: Upcoming shows what came of it.
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
    if (refused == null) return Navigator.pop(context);
    setState(() {
      _saving = false;
      _refused = refused.why;
      if (refused.now case final now?) _show(_editing = now);
    });
  }

  Future<void> _pickDate(MeetingWhen w) async {
    final l = AppLocalizations.of(context);
    final (at, today) = (w.shown, DateTime.now());
    final d = await pickDate(context,
        initial: DateTime(at.year, at.month, at.day), first: DateTime(today.year, today.month, today.day), done: l.meetingDone);
    if (d != null && mounted) _set(() => _when = w.copyWith(date: MeetingWhen.dateOf(d)));
  }

  Future<void> _pickTime(MeetingWhen w) async {
    final l = AppLocalizations.of(context);
    final t = await pickTime(context, initial: TimeOfDay(hour: w.shown.hour, minute: w.shown.minute), done: l.meetingDone);
    if (t != null && mounted) _set(() => _when = w.copyWith(time: MeetingWhen.timeOf(t.hour, t.minute)));
  }

  Future<void> _pickRepeat(MeetingWhen w) async {
    final l = AppLocalizations.of(context);
    final r = await showActionMenu<MeetingRepeat>(context, cancel: l.cancel, actions: [
      for (final r in MeetingRepeat.values)
        MenuAction(r, r == w.repeat ? AppIcons.check : AppIcons.event, repeatText(l, w.copyWith(repeat: r))),
    ]);
    if (r == null || !mounted) return;
    Haptics.selection();
    _set(() => _when = w.copyWith(repeat: r));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    return ListenableBuilder(
      listenable: Listenable.merge([widget.meetings, widget.upcoming]),
      builder: (context, _) {
        final read = widget.meetings.read;
        final when = _when;
        final sending = when == null ? widget.meetings.joining : _saving;
        final zone = widget.zone;
        final refused = _refused;
        final sent = refused?.sent ?? false;
        final locked = sending || sent;
        // A choice already made stays shown when it is no longer offered, so the refusal has something to point at.
        final records = [
          (MeetingRecord.audio, l.meetingKeepAudio, l.meetingKeepAudioBody),
          if ((read?.screens ?? false) || _record == MeetingRecord.screen)
            (MeetingRecord.screen, l.meetingKeepScreen, l.meetingKeepScreenBody),
          if ((read?.transcribeOnly ?? false) || _record == MeetingRecord.none)
            (MeetingRecord.none, l.meetingKeepNone, l.meetingKeepNoneBody),
        ];
        final asksHost = _asksHost;
        final hint = TextStyle(fontSize: 13, color: p.secondary, height: 1.4);
        Widget label(String text) => Padding(
              padding: const EdgeInsets.only(top: 16, bottom: 8),
              child: Semantics(
                  header: true, child: Text(text, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
            );
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + MediaQuery.viewInsetsOf(context).bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(_editing == null ? l.meetingJoinTitle : l.meetingEditTitle, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(when == null ? l.meetingJoinSubtitle(widget.name) : l.meetingLaterSubtitle(widget.name),
                style: TextStyle(fontSize: 14, color: p.secondary, height: 1.4)),
            const SizedBox(height: 16),
            TextField(
              controller: _link,
              autofocus: _editing == null,
              enabled: !locked,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.go,
              onChanged: (_) {
                if (_refused != null) setState(() => _refused = null);
              },
              onSubmitted: (_) => _join(),
              decoration: InputDecoration(
                labelText: l.meetingLink,
                hintText: 'https://meet.google.com/abc-defg-hij',
                errorText: refused == JoinRefusal.invalidLink ? l.meetingRefusedLink : null,
                errorMaxLines: 4,
              ),
            ),
            if (_editing == null && zone != null && widget.upcoming.read != null) ...[
              label(l.meetingWhen),
              Segmented<bool>(
                items: [(false, l.meetingWhenNow), (true, l.meetingWhenLater)],
                value: when != null,
                disabled: locked ? {when == null} : const {},
                onChanged: (later) {
                  // A second tap on Later keeps what was chosen.
                  if (later != (when != null)) _set(() => _when = later ? suggestedWhen(DateTime.now(), zone) : null);
                },
              ),
            ],
            if (when != null) ...[
              const SizedBox(height: 12),
              GroupCard(children: [
                _Field(l.meetingDate, DateFormat.yMMMEd().format(when.shown), locked ? null : () => _pickDate(when)),
                _Field(l.meetingTime, DateFormat.jm().format(when.shown), locked ? null : () => _pickTime(when)),
                _Field(l.meetingRepeat, repeatText(l, when), locked ? null : () => _pickRepeat(when)),
              ]),
              const SizedBox(height: 8),
              if (refused == JoinRefusal.past)
                Semantics(liveRegion: true, child: Text(l.meetingWhenPast, style: hint.copyWith(color: p.error)))
              else
                Text(whenSentence(l, when), style: hint),
            ],
            label(l.meetingKeep),
            GroupCard(children: [
              for (final (value, title, body) in records)
                _Choice(
                  title: title,
                  body: body,
                  selected: value == _record,
                  onTap: locked
                      ? null
                      : () {
                          if (value != _record) Haptics.selection();
                          _set(() => _record = value);
                        },
                ),
            ]),
            const SizedBox(height: 8),
            Text(l.meetingKeepHint, style: hint),
            label(l.meetingJoinAs),
            Segmented<bool>(
              items: [(false, l.meetingJoinAccount), (true, l.meetingJoinAnonymous)],
              value: _anonymous,
              disabled: locked ? {!_anonymous} : const {},
              onChanged: (v) => _set(() => _anonymous = v),
            ),
            if (_anonymous) ...[const SizedBox(height: 8), Text(l.meetingJoinAnonymousHint, style: hint)],
            if (asksHost) ...[
              label(l.meetingHostedBy),
              Segmented<bool>(
                items: [(true, l.meetingHostedOurs), (false, l.meetingHostedOther)],
                value: _oursHosts,
                disabled: locked ? {!_oursHosts} : const {},
                onChanged: (v) => _set(() => _oursHosts = v),
              ),
              const SizedBox(height: 8),
              Text(l.meetingHostedHint(widget.name), style: hint),
            ],
            const SizedBox(height: 16),
            Text(asksHost ? l.meetingLiveNotesHint : l.meetingNotesHint, style: hint),
            if (refused != null && refused != JoinRefusal.invalidLink && refused != JoinRefusal.past) ...[
              const SizedBox(height: 16),
              Semantics(
                liveRegion: true,
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(AppIcons.errorOutline, size: 18, color: p.error),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(joinRefusalText(l, refused, widget.name),
                        style: TextStyle(fontSize: 14, color: p.error, height: 1.4)),
                  ),
                ]),
              ),
            ],
            const SizedBox(height: 16),
            if (sent)
              FilledButton(onPressed: () => Navigator.pop(context), child: Text(l.meetingDone))
            else
              FilledButton(
                onPressed: sending || refused == JoinRefusal.gone ? null : _join,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (sending)
                    const SizedBox(width: 18, height: 18, child: Spinner(strokeWidth: 2))
                  else
                    Icon(_editing != null ? AppIcons.check : when != null ? AppIcons.event : AppIcons.videocamOutlined, size: 20),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(switch ((_editing != null, when != null)) {
                      (true, _) => sending ? l.meetingSaving : l.agentEditSave,
                      (_, true) => sending ? l.meetingScheduling : l.meetingSchedule,
                      _ => sending ? l.meetingJoining : l.meetingJoin,
                    }),
                  ),
                ]),
              ),
          ]),
        );
      },
    );
  }
}

/// One setting of the start, and what it is set to.
class _Field extends StatelessWidget {
  const _Field(this.name, this.value, this.onTap);
  final String name;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            // Large text puts the value under its name.
            child: Row(children: [
              Expanded(
                child: Wrap(alignment: WrapAlignment.spaceBetween, spacing: 12, runSpacing: 2, children: [
                  Text(name, style: const TextStyle(fontSize: 15)),
                  Text(value, style: TextStyle(fontSize: 15, color: p.secondary)),
                ]),
              ),
              const SizedBox(width: 6),
              Icon(AppIcons.chevronRight, size: 18, color: p.tertiary),
            ]),
          ),
        ),
      ),
    );
  }
}

/// One of several: its name and what picking it means.
class _Choice extends StatelessWidget {
  const _Choice({required this.title, required this.body, required this.selected, required this.onTap});
  final String title;
  final String body;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      enabled: onTap != null,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(selected ? AppIcons.radioButtonChecked : AppIcons.radioButtonUnchecked,
                size: 22, color: selected ? p.accent : p.tertiary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                const SizedBox(height: 2),
                Text(body, style: TextStyle(fontSize: 13, color: p.secondary, height: 1.35)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
