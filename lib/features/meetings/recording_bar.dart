import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/meetings/player.dart';
import '../../core/meetings/recording.dart';
import '../../core/meetings/screen_player.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/icons.dart';
import '../../ui/platform.dart';
import '../../ui/theme.dart';
import 'shared_screen.dart';

/// `4:05`, or `1:04:05` from an hour on.
String playTime(Duration d) {
  final s = math.max(0, d.inSeconds);
  String two(int n) => n.toString().padLeft(2, '0');
  final (h, m) = (s ~/ 3600, s ~/ 60 % 60);
  return h > 0 ? '$h:${two(m)}:${two(s % 60)}' : '$m:${two(s % 60)}';
}

/// A meeting's recording at the bottom of its page: play and pause, where it is, which part and how fast; or why there
/// is nothing to play. Nothing at all where it isn't this person's to hear. What was shared on screen shows above it.
class RecordingBar extends StatelessWidget {
  const RecordingBar({super.key, required this.player, required this.screens});
  final MeetingPlayer player;
  final ScreenPlayer screens;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([player, screens]),
        builder: (context, _) {
          final body = _body(context);
          if (body == null) return const SizedBox.shrink();
          final p = context.pal;
          return DecoratedBox(
            decoration: BoxDecoration(color: p.surface, border: Border(top: BorderSide(color: p.hairline))),
            child: SafeArea(
              top: false,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                // As wide as the page, whatever is in it.
                const SizedBox(width: double.infinity),
                SharedScreenPicture(screens: screens),
                ConstrainedBox(
                  // At the largest text sizes it scrolls instead of taking the page.
                  constraints: BoxConstraints(maxWidth: 760, maxHeight: MediaQuery.sizeOf(context).height * 0.4),
                  child: SingleChildScrollView(primary: false, child: body),
                ),
              ]),
            ),
          );
        },
      );

  Widget? _body(BuildContext context) {
    final l = AppLocalizations.of(context);
    final r = player.recording;
    switch (player.state) {
      case RecordingState.loading || RecordingState.hidden:
        return null;
      case RecordingState.deleted:
        return _Line(l.recordingNone);
      case RecordingState.failed:
        return _Problem(l.recordingLoadError, player.load);
      case RecordingState.ready when r == null:
        return null;
      case RecordingState.ready:
    }
    if (r!.transcribedOnly) return _Line(l.recordingTranscribedOnly);
    if (r.parts.isEmpty) {
      if (r.preparing || r.screens.isEmpty) return _Line(r.preparing ? l.recordingPreparing : l.recordingNone);
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        _Line(l.screenNoSound),
        WatchInBrowser(meetingId: player.meetingId),
      ]);
    }
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SharedScreenLine(screens: screens),
      RecordingControls(player: player, screens: screens),
      // Below, so that a long text doesn't push Play out of sight.
      SharedScreenProblem(screens: screens),
      if (r.silent) _Line(l.recordingNoAudio),
      if (r.partial) _Line(l.recordingPartial),
      if (r.screensPartial) _Line(l.screenPartial),
    ]);
  }
}

class _Line extends StatelessWidget {
  const _Line(this.text) : side = 16;

  /// Within the controls' own margin.
  const _Line.inBar(this.text) : side = 8;
  final String text;
  final double side;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.symmetric(horizontal: side, vertical: 8),
        child: SizedBox(
          width: double.infinity,
          child: Text(text, style: TextStyle(fontSize: 12, color: context.pal.secondary)),
        ),
      );
}

class _Problem extends StatelessWidget {
  const _Problem(this.text, this.onRetry);
  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(text, style: TextStyle(fontSize: 13, color: context.pal.error)),
              TextButton(onPressed: onRetry, child: Text(AppLocalizations.of(context).tryAgain)),
            ],
          ),
        ),
      );
}

/// The time bar with play and pause, the part and the speed.
class RecordingControls extends StatefulWidget {
  const RecordingControls({super.key, required this.player, required this.screens});
  final MeetingPlayer player;

  /// Marked on the time bar.
  final ScreenPlayer screens;

  @override
  State<RecordingControls> createState() => _RecordingControlsState();
}

class _RecordingControlsState extends State<RecordingControls> {
  Timer? _tick;

  /// Where the thumb is while a finger holds it.
  double? _dragged;

  MeetingPlayer get _player => widget.player;

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  /// The player tells of changes, not of time going by.
  void _follow() {
    final on = _player.playing && TickerMode.valuesOf(context).enabled;
    if (on == (_tick != null)) return;
    _tick?.cancel();
    _tick = on ? Timer.periodic(const Duration(milliseconds: 200), (_) => setState(() {})) : null;
  }

  Future<void> _parts() async {
    final l = AppLocalizations.of(context);
    final parts = _player.recording!.parts;
    final pick = await showActionMenu<RecordingPart>(context, cancel: l.cancel, actions: [
      for (final p in parts)
        MenuAction(
          p,
          p.part == _player.part?.part ? AppIcons.check : AppIcons.playArrow,
          [l.recordingPart(p.part), if (p.length != null) playTime(p.length!)].join(' · '),
        ),
    ]);
    if (pick == null || !mounted) return;
    Haptics.selection();
    _player.show(pick);
  }

  Future<void> _speeds() async {
    final l = AppLocalizations.of(context);
    final pick = await showActionMenu<double>(context, cancel: l.cancel, actions: [
      for (final s in MeetingPlayer.speeds)
        MenuAction(s, s == _player.speed ? AppIcons.check : AppIcons.accessTime, _times(l, s)),
    ]);
    if (pick == null || !mounted) return;
    Haptics.selection();
    _player.setSpeed(pick);
  }

  static String _times(AppLocalizations l, double s) =>
      l.recordingTimes(s == s.roundToDouble() ? '${s.round()}' : '$s');

  @override
  Widget build(BuildContext context) {
    _follow();
    final l = AppLocalizations.of(context);
    final p = context.pal;
    if (_player.problem) return _Problem(l.recordingPlayFailed, _player.toggle);
    final part = _player.part!;
    final length = _player.length ?? Duration.zero;
    final total = math.max(1, length.inMilliseconds).toDouble();
    final at = (_dragged ?? _player.position.inMilliseconds.toDouble()).clamp(0.0, total);
    final now = Duration(milliseconds: at.round());
    final sounds = _player.playing || _player.loading;
    double place(int ms) => ((ms - part.from) / total).clamp(0.0, 1.0);
    final silences = [
      for (final s in part.silences())
        (place(s.startMs), place(s.endMs)),
    ];
    final shared = [for (final s in widget.screens.shares) (place(s.startMs), place(s.endMs))];
    Widget small(String text, String label, VoidCallback onPressed, {bool more = false}) => TextButton(
          onPressed: onPressed,
          style: TextButton.styleFrom(minimumSize: const Size(44, 44), padding: const EdgeInsets.symmetric(horizontal: 8)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(text, semanticsLabel: label, style: const TextStyle(fontSize: 14)),
            if (more) Icon(AppIcons.expandMore, size: 16),
          ]),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          height: 32,
          child: CustomPaint(
            painter: _Stretches(shared, p.border, height: 12),
            foregroundPainter: _Stretches(silences, p.tertiary, height: 2, down: 7),
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                padding: const EdgeInsets.symmetric(horizontal: _Stretches.inset),
                activeTrackColor: p.accent,
                inactiveTrackColor: p.border,
                thumbColor: p.accent,
                overlayShape: SliderComponentShape.noOverlay,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              ),
              child: Semantics(
                label: l.recordingPosition,
                child: Slider(
                  value: at,
                  max: total,
                  semanticFormatterCallback: (v) => playTime(Duration(milliseconds: v.round())),
                  onChanged: (v) => setState(() => _dragged = v),
                  onChangeEnd: (v) {
                    _player.seek(Duration(milliseconds: v.round()));
                    setState(() => _dragged = null);
                  },
                ),
              ),
            ),
          ),
        ),
        // Large text puts the choices on a line of their own.
        SizedBox(
          width: double.infinity,
          child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                tooltip: sounds ? l.recordingPause : l.recordingPlay,
                onPressed: _player.toggle,
                style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
                icon: Icon(sounds ? AppIcons.pause : AppIcons.playArrow, size: 26, color: p.accent),
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  _player.loading ? l.recordingLoading : '${playTime(now)} / ${playTime(length)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: mono(context, size: 13),
                ),
              ),
            ]),
            Wrap(children: [
              if (_player.recording!.parts.length > 1)
                small(l.recordingPart(part.part), l.recordingPart(part.part), _parts, more: true),
              small(_times(l, _player.speed), '${l.recordingSpeed} ${_times(l, _player.speed)}', _speeds),
            ]),
          ]),
        ),
        if (silences.isNotEmpty && silences.any((s) => at / total >= s.$1 && at / total < s.$2))
          _Line.inBar(l.recordingAudioOff(() {
            final s = part.silences().firstWhere((s) => at >= s.startMs - part.from && at < s.endMs - part.from);
            String t(int ms) => playTime(Duration(milliseconds: ms - part.from));
            return '${t(s.startMs)} – ${t(s.endMs)}';
          }())),
      ]),
    );
  }
}

/// Marks on the time bar: a thick band where a screen was shared, a line below it where no audio was recorded.
class _Stretches extends CustomPainter {
  _Stretches(this.at, this.color, {required this.height, this.down = 0});
  final List<(double, double)> at;
  final Color color;
  final double height;
  final double down;

  /// Room at either end for the thumb.
  static const inset = 8.0;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width - 2 * inset;
    final top = size.height / 2 + down - height / 2;
    for (final (from, to) in at) {
      canvas.drawRRect(
        RRect.fromLTRBR(inset + from * w, top, inset + math.max(to * w, from * w + 3), top + height, const Radius.circular(3)),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_Stretches old) => old.at != at || old.color != color;
}
