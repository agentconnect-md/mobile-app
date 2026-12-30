import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../core/meetings/transcript.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/icons.dart';
import '../../ui/adaptive.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

/// A meeting's transcript from its start: who said what and when, chat messages, and the stretches that were not
/// transcribed.
class MeetingTranscriptView extends StatelessWidget {
  const MeetingTranscriptView({super.key, required this.transcript});
  final MeetingTranscript transcript;

  @override
  Widget build(BuildContext context) {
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
      TranscriptState.hidden || TranscriptState.ready when items.isEmpty =>
        StateView(icon: AppIcons.notesOutlined, title: l.meetingTranscriptEmpty),
      TranscriptState.hidden || TranscriptState.ready => SelectionArea(
          child: ListView.builder(
            padding: readablePadding(
                context, EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom)),
            itemCount: items.length,
            itemBuilder: (context, i) => _item(context, l, items[i]),
          ),
        ),
    };
  }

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
        return Padding(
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
            ]),
            const SizedBox(height: 2),
            Text(text, style: const TextStyle(fontSize: 15, height: 1.45)),
          ]),
        );
    }
  }
}
