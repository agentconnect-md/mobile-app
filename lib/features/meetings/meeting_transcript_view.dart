import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../core/meetings/player.dart';
import '../../core/meetings/transcript.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/icons.dart';
import '../../ui/adaptive.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

/// A meeting's transcript from its start: who said what and when, chat messages, and the stretches that were not
/// transcribed.
class MeetingTranscriptView extends StatelessWidget {
  const MeetingTranscriptView({super.key, required this.transcript, this.player});
  final MeetingTranscript transcript;

  /// Plays a line, where the recording has it.
  final MeetingPlayer? player;

  @override
  Widget build(BuildContext context) =>
      player == null ? _view(context) : ListenableBuilder(listenable: player!, builder: (context, _) => _view(context));

  Widget _view(BuildContext context) {
    final l = AppLocalizations.of(context);
    final items = transcript.items;
    return switch (transcript.state) {
      TranscriptState.loading => const Center(child: Spinner()),
      TranscriptState.deleted =>
        StateView(icon: AppIcons.deleteOutline, title: l.meetingTranscriptDeleted, body: l.meetingTranscriptDeletedBody),
      TranscriptState.growing => StateView(
          icon: AppIcons.accessTime,
          title: l.meetingTranscriptNotReady,
          body: l.meetingTranscriptNotReadyBody,
          actionLabel: l.meetingTranscriptCheck,
          onAction: transcript.load,
        ),
      TranscriptState.failed => StateView(
          icon: AppIcons.cloudOff, title: l.meetingTranscriptUnavailable, actionLabel: l.tryAgain, onAction: transcript.load),
      TranscriptState.live => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (transcript.stalled)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Text(l.meetingTranscriptStalled,
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: context.pal.paused)),
              ),
            ),
          Expanded(
            child: items.isEmpty
                ? StateView(icon: AppIcons.notesOutlined, title: l.meetingTranscriptEmptyLive)
                : _list(context, l),
          ),
        ]),
      TranscriptState.hidden || TranscriptState.ready when items.isEmpty =>
        StateView(icon: AppIcons.notesOutlined, title: l.meetingTranscriptEmpty),
      // In the same place as the live list, so the final transcript opens where the reader was.
      TranscriptState.hidden || TranscriptState.ready =>
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: _list(context, l))]),
    };
  }

  Widget _list(BuildContext context, AppLocalizations l) => _Lines(
        key: const ValueKey('lines'),
        growing: transcript.state == TranscriptState.live,
        count: transcript.items.length,
        builder: (context, i) => _item(context, l, transcript.items[i]),
      );

  Widget _item(BuildContext context, AppLocalizations l, TranscriptItem item) {
    final p = context.pal;
    final time = DateFormat.jm();
    switch (item) {
      case TranscriptDay(:final at):
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Semantics(
            header: true,
            child: Text(DateFormat.yMMMEd().format(at),
                textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: p.secondary)),
          ),
        );
      case TranscriptGap(:final at, lost: true):
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(l.meetingCallLost(time.format(at)),
              textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: p.error)),
        );
      case TranscriptGap(:final at, :final until):
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: p.sunken, borderRadius: BorderRadius.circular(12)),
              child: Text(l.meetingNotTranscribed('${time.format(at)} – ${time.format(until)}'),
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: p.secondary)),
            ),
          ),
        );
      case TranscriptLine(:final at, :final speaker, :final text, :final chat):
        final player = transcript.state == TranscriptState.ready ? this.player : null;
        final plays = player?.spanOf(item) != null;
        final on = plays && identical(player!.line, item);
        final sounds = on && (player.playing || player.loading);
        final words = Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(speaker ?? l.meetingUnknownSpeaker,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      fontStyle: speaker == null ? FontStyle.italic : null,
                      color: speaker == null ? p.secondary : p.ink)),
              Text(time.format(at), style: mono(context, size: 12)),
              if (chat)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(AppIcons.chatBubbleOutline, size: 12, color: p.secondary),
                  const SizedBox(width: 4),
                  Flexible(child: Text(l.meetingChatMessage, style: TextStyle(fontSize: 12, color: p.secondary))),
                ]),
              if (player?.saidWhileOff(item) ?? false)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(AppIcons.volumeOff, size: 12, color: p.secondary),
                  const SizedBox(width: 4),
                  Flexible(child: Text(l.transcriptNoAudio, style: TextStyle(fontSize: 12, color: p.secondary))),
                ]),
            ]),
            const SizedBox(height: 2),
            Text(text, style: const TextStyle(fontSize: 15, height: 1.45)),
          ]),
        );
        if (!plays) return words;
        return DecoratedBox(
          // A little wider than the line, whose words stay where the others' are.
          decoration: BoxDecoration(
            color: on ? p.brandSoft : null,
            border: on ? Border.all(color: p.brandSoft, width: 6, strokeAlign: BorderSide.strokeAlignOutside) : null,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: words),
            IconButton(
              tooltip: sounds
                  ? l.recordingPause
                  : l.transcriptPlay(speaker ?? l.meetingUnknownSpeaker, time.format(at)),
              onPressed: () => player!.toggleLine(item),
              icon: Icon(sounds ? AppIcons.pause : AppIcons.playArrow, size: 20, color: on ? p.accent : p.secondary),
            ),
          ]),
        );
    }
  }
}

/// The transcript's lines. A growing one opens at its newest line and stays with it, until the reader goes up to an
/// earlier one; a finished one opens at its start.
class _Lines extends StatefulWidget {
  const _Lines({super.key, required this.growing, required this.count, required this.builder});
  final bool growing;
  final int count;
  final IndexedWidgetBuilder builder;

  @override
  State<_Lines> createState() => _LinesState();
}

class _LinesState extends State<_Lines> {
  /// Within this of the end, the reader follows the newest line.
  static const _atEnd = 48.0;

  final _scroll = ScrollController();
  late bool _following = widget.growing;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool _scrolled(ScrollUpdateNotification n) {
    if (n.depth == 0) _following = n.metrics.extentAfter < _atEnd;
    return false;
  }

  /// New lines, or a pane of another size. The end is an estimate until the last lines are laid out, which says so here
  /// again.
  bool _resized(ScrollMetricsNotification n) {
    if (n.depth == 0 && widget.growing && _following && n.metrics.extentAfter > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_following || !_scroll.hasClients || _scroll.position.isScrollingNotifier.value) return;
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => SelectionArea(
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: _scrolled,
          child: NotificationListener<ScrollMetricsNotification>(
            onNotification: _resized,
            child: ListView.builder(
              controller: _scroll,
              padding:
                  readablePadding(context, EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom)),
              itemCount: widget.count,
              itemBuilder: widget.builder,
            ),
          ),
        ),
      );
}
