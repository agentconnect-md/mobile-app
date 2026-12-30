import 'package:flutter/material.dart';

import '../../core/api/models.dart';
import '../../core/auth/app_state.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/format.dart';
import '../../ui/icons.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

Color? sessionDot(Palette p, ActivityState s) => switch (s) {
      ActivityState.working => p.online,
      ActivityState.awaiting => p.paused,
      ActivityState.idle => null,
    };

/// "deploy-bot · #deploys" (agent · where).
String sessionMeta(AppLocalizations l, Conversation c) {
  final agents = <String>{for (final s in c.sessions) if (s.agentName.isNotEmpty) s.agentName};
  final where = c.place ?? sourceName(l, c.source);
  return [agents.join(', '), where].where((x) => x.isNotEmpty).join(' · ');
}

/// One conversation row: avatar with state dot, title, agent · place, time, and the last reply: on a line of its own
/// ([preview], in Sessions), or after the agent ([previewInline], on Home, where a row is two lines).
class SessionTile extends StatelessWidget {
  const SessionTile(
      {super.key,
      required this.conversation,
      this.preview = false,
      this.previewInline = false,
      this.onTap,
      this.selected = false,
      this.unread = false});
  final Conversation conversation;
  final bool preview;
  final bool previewInline;
  final VoidCallback? onTap;

  /// The member hasn't read its latest activity (on any device): a dot before
  /// the title, which is also set heavier, and "Unread" for VoiceOver.
  final bool unread;

  /// The Mac: this conversation is the one shown beside the list.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final app = AppScope.of(context);
    final c = conversation;
    final s = c.primary;
    final agent = app.orgData?.agent(s.agentId);
    final title = c.title ?? l.untitled;
    final previewText = preview || previewInline ? app.previews?.of(s) : null;
    // Larger text leaves no room beside the agent.
    final large = MediaQuery.textScalerOf(context).scale(12) > 16;
    final tile = InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
        child: Row(crossAxisAlignment: preview ? CrossAxisAlignment.start : CrossAxisAlignment.center, children: [
          AgentAvatar(
            iconUrl: agent?.iconUrl,
            runtime: agent?.runtime ?? s.runtime,
            name: s.agentName,
            size: 30,
            dot: sessionDot(p, c.state),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                if (unread) ...[
                  Semantics(
                    label: l.unread,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(color: p.accent, shape: BoxShape.circle),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15, fontWeight: unread ? FontWeight.w600 : FontWeight.w500)),
                ),
                const SizedBox(width: 8),
                // A linked pull request, from the list's own hint (no read per row).
                if (c.sessions.any((x) => x.pullRequestLinked == true)) ...[
                  Semantics(label: l.prLinked, child: Icon(AppIcons.mergeType, size: 13, color: p.tertiary)),
                  const SizedBox(width: 6),
                ],
                Text(listTime(c.lastActivity), style: mono(context, size: 12)),
              ]),
              const SizedBox(height: 2),
              Row(children: [
                if (preview) ...[SourceGlyph(c.source, size: 11), const SizedBox(width: 5)],
                Expanded(
                  child: Text.rich(
                      TextSpan(children: [
                        TextSpan(text: sessionMeta(l, c)),
                        if (preview && s.coordinator && !large) ...[
                          const TextSpan(text: ' · '),
                          TextSpan(
                              text: l.sessionCoordinator,
                              style: TextStyle(fontFamily: sansFamily, color: p.brandText)),
                        ],
                        if (preview && s.meeting && !large) ...[
                          const TextSpan(text: ' · '),
                          TextSpan(
                              text: l.sessionMeeting,
                              style: TextStyle(fontFamily: sansFamily, color: p.secondary)),
                        ],
                        if (previewInline && previewText != null)
                          TextSpan(
                              text: '  $previewText',
                              style: TextStyle(fontFamily: sansFamily, fontSize: 13, color: p.secondary)),
                      ]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: mono(context, size: 12)),
                ),
              ]),
              if (preview && s.coordinator && large)
                Text(l.sessionCoordinator, style: TextStyle(fontSize: 12, color: p.brandText)),
              if (preview && s.meeting && large)
                Text(l.sessionMeeting, style: TextStyle(fontSize: 12, color: p.secondary)),
              if (preview && previewText != null) ...[
                const SizedBox(height: 2),
                Text(previewText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: p.secondary)),
              ],
            ]),
          ),
        ]),
      ),
    );
    if (!selected) return tile;
    // Marked by a bar at the leading edge as well as the tint.
    return DecoratedBox(
      decoration: BoxDecoration(color: p.brandSoft, border: Border(left: BorderSide(color: p.accent, width: 3))),
      child: tile,
    );
  }
}
