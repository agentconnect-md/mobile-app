import 'package:flutter/material.dart';

import '../../core/api/meetings.dart';
import '../../core/api/models.dart';
import '../../core/meetings/agent_meetings.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/icons.dart';
import '../../ui/platform.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'meeting_text.dart';

/// Sends [agent]'s notetaker to a Google Meet: a sheet on a phone, a dialog on the Mac. [onCloud]: the agent runs on
/// the deployment's pool.
Future<void> showJoinMeetingSheet(BuildContext context,
        {required Agent agent, required AgentMeetingsController meetings, required bool onCloud}) =>
    showAppSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => JoinMeetingSheet(name: agent.label, meetings: meetings, onCloud: onCloud),
    );

class JoinMeetingSheet extends StatefulWidget {
  const JoinMeetingSheet({super.key, required this.name, required this.meetings, required this.onCloud});
  final String name;
  final AgentMeetingsController meetings;
  final bool onCloud;

  @override
  State<JoinMeetingSheet> createState() => _JoinMeetingSheetState();
}

class _JoinMeetingSheetState extends State<JoinMeetingSheet> {
  final _link = TextEditingController();
  MeetingRecord _record = MeetingRecord.audio;
  bool _anonymous = false;
  bool _oursHosts = true;
  JoinRefusal? _refused;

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
    if (meetings.joining) return;
    final code = parseMeetCode(_link.text);
    if (code == null) return setState(() => _refused = JoinRefusal.invalidLink);
    setState(() => _refused = null);
    final asksHost = meetings.read?.hosted ?? false;
    final refused = await meetings.join(
        MeetingJoin(code: code, record: _record, anonymous: _anonymous, oursHosts: asksHost ? _oursHosts : null),
        onCloud: widget.onCloud);
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) {
      // The sheet was closed meanwhile, or is on its way out: the card says it, and there is nothing left to pop.
      if (refused != null) meetings.untold = refused;
      return;
    }
    if (refused == null) return Navigator.pop(context);
    setState(() => _refused = refused);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    return ListenableBuilder(
      listenable: widget.meetings,
      builder: (context, _) {
        final read = widget.meetings.read;
        final sending = widget.meetings.joining;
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
        final asksHost = read?.hosted ?? false;
        final hint = TextStyle(fontSize: 13, color: p.secondary, height: 1.4);
        Widget label(String text) => Padding(
              padding: const EdgeInsets.only(top: 16, bottom: 8),
              child: Semantics(
                  header: true, child: Text(text, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
            );
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + MediaQuery.viewInsetsOf(context).bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(l.meetingJoinTitle, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(l.meetingJoinSubtitle(widget.name), style: TextStyle(fontSize: 14, color: p.secondary, height: 1.4)),
            const SizedBox(height: 16),
            TextField(
              controller: _link,
              autofocus: true,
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
            if (refused != null && refused != JoinRefusal.invalidLink) ...[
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
                onPressed: sending ? null : _join,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (sending)
                    const SizedBox(width: 18, height: 18, child: Spinner(strokeWidth: 2))
                  else
                    Icon(AppIcons.videocamOutlined, size: 20),
                  const SizedBox(width: 8),
                  Flexible(child: Text(sending ? l.meetingJoining : l.meetingJoin)),
                ]),
              ),
          ]),
        );
      },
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
