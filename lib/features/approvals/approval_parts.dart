import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../ui/theme.dart';

/// What an approval asks to run, as the web console shows it: a runtime that sends its title and the same text again
/// ("x: x") has it said once.
String approvalCommandText(String command) {
  final half = (command.length - 2) ~/ 2;
  if (command.length.isEven && half > 0 && command.startsWith(': ', half)) {
    final head = command.substring(0, half);
    if (head == command.substring(half + 2)) return head;
  }
  return command;
}

/// The server sends this much of a request and drops the rest without a mark.
const approvalCommandLimit = 240;

/// Whether the server may have cut [command]: nothing in it says so, only its length.
bool approvalCommandCut(String command) => command.length == approvalCommandLimit;

/// For a [command] that may be cut: the title among [steps], the steps the conversation is running, that goes on
/// where it stops. Null when none or several do, or when the runtime shortened it. Nothing proves that it is the same
/// request, so it is shown beside the request, never instead of it.
String? approvalStep(String command, Iterable<String> steps) {
  if (!approvalCommandCut(command)) return null;
  String flat(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();
  final start = flat(command);
  final longer = {
    for (final s in steps)
      if (flat(s).length > start.length && flat(s).startsWith(start)) s.trim(),
  };
  if (longer.length != 1 || longer.first.endsWith('…') || longer.first.endsWith('...')) return null;
  return longer.first;
}

/// The titles of the steps a conversation is running, for the approval cards in it (see [approvalStep]).
class RunningSteps extends InheritedWidget {
  const RunningSteps({super.key, required this.titles, required super.child});
  final List<String> titles;

  static List<String> of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RunningSteps>()?.titles ?? const [];

  @override
  bool updateShouldNotify(RunningSteps old) => !listEquals(old.titles, titles);
}

/// The command of an approval request: its first [lines] lines, and all of it on request, so nobody has to approve
/// what they can't read. One the server cut short says so, with the running step it seems to be about.
class ApprovalCommand extends StatefulWidget {
  const ApprovalCommand(this.command, {super.key, this.lines = 6});
  final String command;

  /// Null: all of them.
  final int? lines;

  @override
  State<ApprovalCommand> createState() => _ApprovalCommandState();
}

class _ApprovalCommandState extends State<ApprovalCommand> {
  bool _all = false;

  @override
  void didUpdateWidget(ApprovalCommand old) {
    super.didUpdateWidget(old);
    if (old.command != widget.command) _all = false;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final text = approvalCommandText(widget.command);
    final cut = approvalCommandCut(widget.command);
    final step = cut ? approvalStep(widget.command, RunningSteps.of(context)) : null;
    final style = mono(context, size: 13, color: p.ink);
    return LayoutBuilder(builder: (context, box) {
      final measure = TextPainter(
        text: TextSpan(text: text, style: DefaultTextStyle.of(context).style.merge(style)),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: widget.lines,
      )..layout(maxWidth: (box.maxWidth - 20).clamp(0, double.infinity));
      final long = measure.didExceedMaxLines;
      measure.dispose();
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(color: p.sunken, borderRadius: BorderRadius.circular(6)),
          child: Text(text,
              maxLines: _all ? null : widget.lines,
              overflow: _all || widget.lines == null ? null : TextOverflow.ellipsis,
              style: style),
        ),
        if (long)
          TextButton(
            style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10)),
            onPressed: () => setState(() => _all = !_all),
            child: Text(_all
                ? l.showLessCommand
                : cut
                    ? l.showMoreCommand
                    : l.showWholeCommand),
          ),
        if (cut)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(step == null ? l.commandCut : l.commandCutStep, style: TextStyle(fontSize: 13, color: p.paused)),
          ),
        if (step != null) ...[
          const SizedBox(height: 6),
          // In full from the start: its end is why it is here.
          ApprovalCommand(step, lines: null),
        ],
      ]);
    });
  }
}

/// One answer to an approval request.
class ApprovalChoice {
  const ApprovalChoice(this.label, this.onPressed, {this.primary = false});
  final String label;
  final VoidCallback? onPressed;
  final bool primary;
}

/// The answers to an approval or a question, side by side while every label fits on one line; otherwise one under another, each label in full. A
/// label is never cut: "Yes, and don't ask again" must not read as "Yes".
class ApprovalChoices extends StatelessWidget {
  const ApprovalChoices(this.choices, {super.key});
  final List<ApprovalChoice> choices;

  static const _gap = 6.0;
  static const _pad = 8.0;

  @override
  Widget build(BuildContext context) {
    Widget button(ApprovalChoice c) {
      const padding = EdgeInsets.symmetric(horizontal: _pad, vertical: 8);
      final label = Text(c.label, textAlign: TextAlign.center);
      return c.primary
          ? FilledButton(style: FilledButton.styleFrom(padding: padding), onPressed: c.onPressed, child: label)
          : OutlinedButton(style: OutlinedButton.styleFrom(padding: padding), onPressed: c.onPressed, child: label);
    }

    return LayoutBuilder(builder: (context, box) {
      if (choices.length <= 3 && _fit(context, box.maxWidth)) {
        return Row(children: [
          for (final (i, c) in choices.indexed) ...[
            if (i > 0) const SizedBox(width: _gap),
            Expanded(child: button(c)),
          ],
        ]);
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (i, c) in choices.indexed) ...[
          if (i > 0) const SizedBox(height: 8),
          button(c),
        ],
      ]);
    });
  }

  bool _fit(BuildContext context, double width) {
    // 2: the outlined button's border, and rounding.
    final each = (width - _gap * (choices.length - 1)) / choices.length - _pad * 2 - 2;
    final style = DefaultTextStyle.of(context)
        .style
        .merge(Theme.of(context).filledButtonTheme.style?.textStyle?.resolve(const {}));
    for (final c in choices) {
      final t = TextPainter(
        text: TextSpan(text: c.label, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final fits = t.width <= each && !c.label.contains('\n');
      t.dispose();
      if (!fits) return false;
    }
    return true;
  }
}
