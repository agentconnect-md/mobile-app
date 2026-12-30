import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/artifacts/cache.dart';
import '../../core/artifacts/files.dart';
import '../../core/auth/app_state.dart';
import '../../core/meetings/notes_follow.dart';
import '../../core/meetings/player.dart';
import '../../core/meetings/screen_player.dart';
import '../../core/meetings/transcript.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/icons.dart';
import '../../ui/platform.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'meeting_transcript_view.dart';
import 'recording_bar.dart';
import 'screen_page.dart';

enum _View { notes, transcript }

/// A meeting's notes with its transcript: one at a time with a switch, or beside each other in a wide column of the
/// Mac. Just [notes] for anything that isn't a meeting's, where the deployment runs no notetaker, and when the
/// transcript isn't this person's to read. During the call the transcript grows and the notes are read again, while
/// this is on screen and the app in front.
class MeetingNotes extends StatefulWidget {
  const MeetingNotes({
    super.key,
    required this.meetingId,
    required this.notes,
    this.onReadNotes,
    this.title = '',
    this.fetch,
    this.newPlayer,
    this.newPage,
  });
  final String? meetingId;
  final Widget notes;

  /// Reads the notes again: the agent may have written a newer revision.
  final VoidCallback? onReadNotes;

  /// The meeting's name, for the system's playback controls.
  final String title;

  /// Fetches signed files, and plays the recording; a test passes its own.
  final SignedFetch? fetch;
  final MeetingPlayer Function(ApiClient client, String org, String meetingId)? newPlayer;
  final NewScreenPage? newPage;

  @override
  State<MeetingNotes> createState() => _MeetingNotesState();
}

class _MeetingNotesState extends State<MeetingNotes> with WidgetsBindingObserver {
  /// A column this wide holds both.
  static const _besideFrom = 860.0;
  static const _transcriptWidth = 360.0;

  /// The notes keep their place (and what they loaded) as the layout around them changes.
  final _notesKey = GlobalKey();
  final _transcriptKey = GlobalKey();
  MeetingTranscript? _transcript;
  MeetingPlayer? _player;
  ScreenPlayer? _screens;
  String? _asked;

  /// The transcript has been read: while it grows there is no recording yet.
  bool _settled = false;
  _View _view = _View.notes;
  late final _follow = NotesFollow(() => widget.onReadNotes?.call());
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
    _setActive();
    unawaited(_open());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Inactive is still in sight: another window in front on the Mac, a system alert on iOS.
    _inFront = state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
    _setActive();
  }

  void _setActive() {
    final on = _onScreen && _inFront;
    _transcript?.active = on;
    _player?.active = on;
    _screens?.active = on;
    _follow.active = on;
  }

  @override
  void didUpdateWidget(MeetingNotes old) {
    super.didUpdateWidget(old);
    _player?.title = widget.title;
    unawaited(_open());
  }

  Future<void> _open() async {
    final id = widget.meetingId;
    if (id == _asked) return;
    _asked = id;
    _transcript?.dispose();
    _transcript = null;
    _screens?.dispose();
    _player?.dispose();
    _screens = null;
    _player = null;
    _settled = false;
    _follow.meeting(live: false);
    final app = AppScope.read(context);
    final org = app.current?.orgId;
    if (id == null || org == null) return;
    final client = app.client;
    if (!await ArtifactsAvailability.meetings(client) || !mounted || _asked != id) return;
    final t = MeetingTranscript(client: client, org: org, meetingId: id, fetch: widget.fetch);
    t.addListener(() => _transcriptChanged(t));
    setState(() {
      _transcript = t;
      final player = _player = (widget.newPlayer?.call(client, org, id) ??
          MeetingPlayer(client: client, org: org, meetingId: id, fetch: widget.fetch))
        ..title = widget.title;
      _screens = ScreenPlayer(player: player, newPage: widget.newPage ?? WebScreenPage.new, fetch: widget.fetch);
    });
    _setActive();
    unawaited(t.load());
  }

  /// Follows the notes while the transcript grows, and for a while after the call.
  void _transcriptChanged(MeetingTranscript t) {
    if (t.state == TranscriptState.loading) return;
    final live = t.state == TranscriptState.live || t.state == TranscriptState.growing;
    if (live) {
      _follow.meeting(live: true);
    } else if (!_settled) {
      unawaited(_askEnd(t));
    }
    if (_settled == !live) return;
    setState(() => _settled = !live);
  }

  Future<void> _askEnd(MeetingTranscript t) async {
    // A call that ended before these eyes did so just now, or the service says when.
    final now = t.wasLive ? DateTime.now() : null;
    final player = _player!;
    await player.load();
    if (mounted && identical(t, _transcript)) {
      _follow.meeting(live: false, endedAt: player.recording?.endedAt ?? now);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _follow.dispose();
    _transcript?.dispose();
    _screens?.dispose();
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final notes = KeyedSubtree(key: _notesKey, child: widget.notes);
    final transcript = _transcript;
    final player = _player;
    if (transcript == null || player == null) return notes;
    return Column(children: [
      Expanded(child: _withTranscript(notes, transcript, player)),
      if (_settled) RecordingBar(player: player, screens: _screens!),
    ]);
  }

  Widget _withTranscript(Widget notes, MeetingTranscript transcript, MeetingPlayer player) {
    return ListenableBuilder(
      listenable: transcript,
      builder: (context, _) {
        if (transcript.state == TranscriptState.hidden) return notes;
        final l = AppLocalizations.of(context);
        final p = context.pal;
        final pane = KeyedSubtree(key: _transcriptKey, child: MeetingTranscriptView(transcript: transcript, player: player));
        final size = MediaQuery.sizeOf(context);
        if (isMacOS && size.width >= _besideFrom) {
          // Each side is measured against its own width, as a screen is against its column.
          Widget sized(double width, Widget child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(size: Size(width, size.height)), child: child);
          return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: sized(size.width - _transcriptWidth - 1, notes)),
            VerticalDivider(width: 1, thickness: 1, color: p.hairline),
            SizedBox(
              width: _transcriptWidth,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(
                  constraints: const BoxConstraints(minHeight: 44),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(color: p.surface, border: Border(bottom: BorderSide(color: p.hairline))),
                  child: Semantics(
                    header: true,
                    child: Text(l.meetingTranscript, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  ),
                ),
                if (transcript.inCall) const _InCall(),
                Expanded(child: sized(_transcriptWidth, pane)),
              ]),
            ),
          ]);
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Segmented<_View>(
              items: [(_View.notes, l.meetingNotesTab), (_View.transcript, l.meetingTranscript)],
              value: _view,
              onChanged: (v) => setState(() => _view = v),
            ),
          ),
          if (transcript.inCall) const _InCall(),
          // Both stay, so each keeps where it was scrolled to.
          Expanded(child: IndexedStack(index: _view.index, sizing: StackFit.expand, children: [notes, pane])),
        ]);
      },
    );
  }
}

/// Says that the meeting is still going on.
class _InCall extends StatelessWidget {
  const _InCall();

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(AppIcons.videocamOutlined, size: 16, color: p.online),
        const SizedBox(width: 6),
        Flexible(
          child: Text(AppLocalizations.of(context).meetingInProgress,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: p.online)),
        ),
      ]),
    );
  }
}
