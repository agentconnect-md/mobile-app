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

/// The command of an approval request: its first [lines] lines, and all of it on request, so nobody has to approve
/// what they can't read.
class ApprovalCommand extends StatefulWidget {
  const ApprovalCommand(this.command, {super.key, this.lines = 6});
  final String command;
  final int lines;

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
              overflow: _all ? null : TextOverflow.ellipsis,
              style: style),
        ),
        if (long)
          TextButton(
            style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10)),
            onPressed: () => setState(() => _all = !_all),
            child: Text(_all ? l.showLessCommand : l.showWholeCommand),
          ),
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

/// The answers side by side while every label fits on one line; otherwise one under another, each label in full. A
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
