import 'package:flutter/material.dart';

import '../../ui/adaptive.dart';
import '../../ui/icons.dart';
import '../../ui/platform.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

/// One thing to choose, with what it is and, when it can't be chosen, why.
class Choice<T> {
  const Choice(this.value, this.title, {this.detail, this.note, this.enabled = true, this.warn = false});
  final T value;
  final String title;
  final String? detail;

  /// A caution (login required), or why it is not [enabled].
  final String? note;
  final bool enabled;

  /// Drawn as something to think about (a mode that never asks).
  final bool warn;
}

/// A list to choose one from; the choice, or null when closed.
Future<T?> showChoiceSheet<T>(BuildContext context,
        {required String title, required List<Choice<T>> choices, T? current, bool monoTitle = false}) =>
    showAppSheet<T>(
      context: context,
      ownClose: true,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SheetTitle(title),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.fromLTRB(16, 8, 16, 16 + MediaQuery.paddingOf(context).bottom),
              children: [
                GroupCard(children: [
                  for (final c in choices)
                    ChoiceRow(choice: c, selected: c.value == current, monoTitle: monoTitle, onTap: () => Navigator.pop(context, c.value)),
                ]),
              ],
            ),
          ),
        ]),
      ),
    );

/// A sheet's title with its close button.
class SheetTitle extends StatelessWidget {
  const SheetTitle(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
        child: Row(children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            ),
          ),
          IconButton(
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            onPressed: () => Navigator.pop(context),
            icon: Icon(AppIcons.close),
          ),
        ]),
      );
}

class ChoiceRow extends StatelessWidget {
  const ChoiceRow({super.key, required this.choice, required this.selected, required this.onTap, this.monoTitle = false});
  final Choice<Object?> choice;
  final bool selected;
  final VoidCallback? onTap;
  final bool monoTitle;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final c = choice;
    final color = !c.enabled
        ? p.tertiary
        : c.warn
            ? p.paused
            : p.ink;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      enabled: c.enabled,
      child: InkWell(
        onTap: !c.enabled || onTap == null
            ? null
            : () {
                if (!selected) Haptics.selection();
                onTap!();
              },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(children: [
              Icon(selected ? AppIcons.radioButtonChecked : AppIcons.radioButtonOff,
                  size: 22, color: selected ? p.accent : p.borderStrong),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(c.title,
                      style: monoTitle
                          ? mono(context, size: 14, color: color, weight: FontWeight.w500)
                          : TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: color)),
                  if (c.detail != null && c.detail!.isNotEmpty)
                    Text(c.detail!, style: TextStyle(fontSize: 13, color: p.secondary, height: 1.35)),
                  if (c.note != null)
                    Text(c.note!, style: TextStyle(fontSize: 13, color: c.enabled ? p.paused : p.secondary, height: 1.35)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A setting in a sheet: its name, what it is set to, and a chevron when it opens a choice.
class SettingRow extends StatelessWidget {
  const SettingRow(this.label, this.value, {super.key, this.onTap, this.note});
  final String label;
  final String value;
  final VoidCallback? onTap;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Semantics(
      button: onTap != null,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text(label, style: const TextStyle(fontSize: 15)),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(value,
                      textAlign: TextAlign.right,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, color: p.secondary)),
                ),
                if (onTap != null) ...[
                  const SizedBox(width: 4),
                  Icon(AppIcons.chevronRight, size: 18, color: p.tertiary),
                ],
              ]),
              if (note != null) Text(note!, style: TextStyle(fontSize: 13, color: p.paused)),
            ]),
          ),
        ),
      ),
    );
  }
}
