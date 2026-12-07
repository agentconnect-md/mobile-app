import 'package:flutter/material.dart';

import '../../core/api/models.dart';
import '../../core/webchat/addressing.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/icons.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

/// The message box's text: in a multi-agent room the `@Name`s that address someone are colored (design §5.4).
class MentionTextController extends TextEditingController {
  MentionTextController({super.text});

  /// The room's members, set by the view on each build; empty or one: nothing is colored.
  List<RosterName> roster = const [];

  /// The recognized mentions' color; null: none.
  Color? highlight;

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final color = highlight;
    // While an input method composes, its own underline is drawn instead.
    final composing = withComposing && value.isComposingRangeValid && !value.composing.isCollapsed;
    final ranges = color == null || composing ? const <(int, int)>[] : mentionRanges(roster, text);
    if (ranges.isEmpty) return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    final parts = <TextSpan>[];
    var at = 0;
    for (final (start, end) in ranges) {
      if (start > at) parts.add(TextSpan(text: text.substring(at, start)));
      parts.add(TextSpan(text: text.substring(start, end), style: TextStyle(color: color)));
      at = end;
    }
    if (at < text.length) parts.add(TextSpan(text: text.substring(at)));
    return TextSpan(style: style, children: parts);
  }
}

/// An agent the @ list offers: a member, or on a new chat's page one that picking adds (design §5.4).
class MentionCandidate {
  const MentionCandidate(this.agentId, this.name, this.agent, {this.adds = false, this.blocked});
  final String agentId;
  final String name;
  final Agent? agent;

  /// Not in the conversation: picking it adds it.
  final bool adds;

  /// Why it can't be added (the row is dimmed and skipped); null: it can.
  final String? blocked;

  bool get pickable => blocked == null;
}

/// Height of one @ list row.
const mentionRowHeight = 44.0;

/// The @ list above the box: the room's members matching what follows the `@`, five rows at most in view.
class MentionList extends StatefulWidget {
  const MentionList({super.key, required this.candidates, required this.active, required this.onPick});
  final List<MentionCandidate> candidates;

  /// The row the keyboard's ↑↓ are on.
  final int active;
  final void Function(MentionCandidate) onPick;

  @override
  State<MentionList> createState() => _MentionListState();
}

class _MentionListState extends State<MentionList> {
  final _scroll = ScrollController();

  @override
  void didUpdateWidget(MentionList old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
  }

  /// Scrolls the keyboard's row into view.
  void _reveal() {
    if (!mounted || !_scroll.hasClients) return;
    final top = widget.active * mentionRowHeight;
    final view = _scroll.position.viewportDimension;
    if (top < _scroll.offset) {
      _scroll.jumpTo(top);
    } else if (top + mentionRowHeight > _scroll.offset + view) {
      _scroll.jumpTo(top + mentionRowHeight - view);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    // Taps here count as inside the message box: it keeps focus and the keyboard stays up.
    return TextFieldTapRegion(
      child: Semantics(
        label: l.mentionList,
        container: true,
        child: Material(
          type: MaterialType.transparency,
          child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: mentionRowHeight * 5),
          child: ListView.builder(
            controller: _scroll,
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            itemExtent: mentionRowHeight,
            itemCount: widget.candidates.length,
            itemBuilder: (context, i) {
              final c = widget.candidates[i];
              final note = c.blocked ?? (c.adds ? l.mentionAddToConversation : l.mentionInConversation);
              return Semantics(
                button: true,
                enabled: c.pickable,
                selected: i == widget.active,
                child: InkWell(
                  onTap: c.pickable ? () => widget.onPick(c) : null,
                  child: Ink(
                    color: i == widget.active && c.pickable ? p.sunken : null,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Opacity(
                      opacity: c.pickable ? 1 : 0.5,
                      child: Row(children: [
                        AgentAvatar(
                            iconUrl: c.agent?.iconUrl, runtime: c.agent?.runtime, name: c.name, size: 24, showDot: false),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(c.name,
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: p.ink)),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(note,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: c.adds && c.pickable ? p.link : p.tertiary)),
                        ),
                      ]),
                    ),
                  ),
                ),
              );
            },
          ),
          ),
        ),
      ),
    );
  }
}

/// Who the draft goes to in a multi-agent room: everyone, or the agents it narrows to (design §5.4).
class RoutingHint extends StatelessWidget {
  const RoutingHint({super.key, required this.names});

  /// The agents named; empty: everyone.
  final List<String> names;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: Text(names.isEmpty ? l.routeEveryone : l.routeTo(names.join(', ')),
          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.secondary)),
    );
  }
}

/// "To Agent B ▾" above the box: the member of a chat thread a message continues (design §5.6).
class RecipientChip extends StatelessWidget {
  const RecipientChip({super.key, required this.name, this.onTap});
  final String name;

  /// Picks another member; null while a turn runs.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 4),
        child: TextButton.icon(
          onPressed: onTap,
          icon: Icon(AppIcons.expandMore, size: 16),
          iconAlignment: IconAlignment.end,
          label: Text(l.sendTo(name),
              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: onTap == null ? p.tertiary : p.ink)),
        ),
      ),
    );
  }
}
