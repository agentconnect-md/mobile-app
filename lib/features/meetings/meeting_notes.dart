import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/artifacts/cache.dart';
import '../../core/artifacts/files.dart';
import '../../core/auth/app_state.dart';
import '../../core/meetings/transcript.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/platform.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'meeting_transcript_view.dart';

enum _View { notes, transcript }

/// A meeting's notes with its transcript: one at a time with a switch, or beside each other in a wide column of the
/// Mac. Just [notes] for anything that isn't a meeting's, where the deployment runs no notetaker, and when the
/// transcript isn't this person's to read.
class MeetingNotes extends StatefulWidget {
  const MeetingNotes({super.key, required this.meetingId, required this.notes, this.fetch});
  final String? meetingId;
  final Widget notes;

  /// Fetches signed files; a test passes its own.
  final SignedFetch? fetch;

  @override
  State<MeetingNotes> createState() => _MeetingNotesState();
}

class _MeetingNotesState extends State<MeetingNotes> {
  /// A column this wide holds both.
  static const _besideFrom = 860.0;
  static const _transcriptWidth = 360.0;

  /// The notes keep their place (and what they loaded) as the layout around them changes.
  final _notesKey = GlobalKey();
  final _transcriptKey = GlobalKey();
  MeetingTranscript? _transcript;
  String? _asked;
  _View _view = _View.notes;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    unawaited(_open());
  }

  @override
  void didUpdateWidget(MeetingNotes old) {
    super.didUpdateWidget(old);
    unawaited(_open());
  }

  Future<void> _open() async {
    final id = widget.meetingId;
    if (id == _asked) return;
    _asked = id;
    _transcript?.dispose();
    _transcript = null;
    final app = AppScope.read(context);
    final org = app.current?.orgId;
    if (id == null || org == null) return;
    final client = app.client;
    if (!await ArtifactsAvailability.meetings(client) || !mounted || _asked != id) return;
    final t = MeetingTranscript(client: client, org: org, meetingId: id, fetch: widget.fetch);
    setState(() => _transcript = t);
    unawaited(t.load());
  }

  @override
  void dispose() {
    _transcript?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final notes = KeyedSubtree(key: _notesKey, child: widget.notes);
    final transcript = _transcript;
    if (transcript == null) return notes;
    return ListenableBuilder(
      listenable: transcript,
      builder: (context, _) {
        if (transcript.state == TranscriptState.hidden) return notes;
        final l = AppLocalizations.of(context);
        final p = context.pal;
        final pane = KeyedSubtree(key: _transcriptKey, child: MeetingTranscriptView(transcript: transcript));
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
          // Both stay, so each keeps where it was scrolled to.
          Expanded(child: IndexedStack(index: _view.index, sizing: StackFit.expand, children: [notes, pane])),
        ]);
      },
    );
  }
}
