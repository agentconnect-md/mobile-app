import 'package:flutter/material.dart';

import '../../core/api/models.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/icons.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

// Bot platforms: the account a member links in Profile, and the platform's own name.
const _accountNames = {
  'telegram': 'Telegram',
  'discord': 'Discord',
  'gitlab': 'GitLab',
  'googlechat': 'Google',
  'msteams': 'Microsoft',
  'mattermost': 'Mattermost',
};
const _platformNames = {
  'telegram': 'Telegram',
  'discord': 'Discord',
  'gitlab': 'GitLab',
  'googlechat': 'Google Chat',
  'msteams': 'Microsoft Teams',
  'mattermost': 'Mattermost',
};

/// What to tell someone whose list hides conversations it could not check
/// access to, one line per cause, as the web console words its notifications:
/// a cause they or an administrator must fix is named with where to fix it; any
/// other (an outage, a timeout, no cause given) gets the line that it clears on
/// its own.
List<String> accessNoticeLines(AppLocalizations l, List<SessionAccessIssue> issues) {
  final lines = <String>[];
  var generic = issues.isEmpty;
  for (final i in issues) {
    final account = _accountNames[i.provider];
    final region = i.region == 'lark' ? 'Lark' : i.region == 'feishu' ? 'Feishu' : null;
    final String? line = switch (i.reason) {
      'authorization' when account != null => l.accessLinkAccount(account),
      'app_authorization' when account != null => l.accessAppCheck(_platformNames[i.provider]!),
      'app_authorization' when i.provider == 'slack' => l.accessSlackApp,
      'authorization' when i.provider == 'feishu' && region != null => l.accessRefreshSignIn(region),
      'quota' when i.provider == 'feishu' && region != null => l.accessQuota(region),
      _ => null,
    };
    if (line == null) {
      generic = true;
    } else if (!lines.contains(line)) {
      lines.add(line);
    }
  }
  if (generic) lines.add(l.degradedBanner);
  return lines;
}

/// [accessNoticeLines] above a list. What doesn't fit on one line folds into it, so the list keeps the room; a tap
/// shows all of it.
class AccessNotice extends StatefulWidget {
  const AccessNotice({super.key, required this.lines});
  final List<String> lines;

  @override
  State<AccessNotice> createState() => _AccessNoticeState();
}

class _AccessNoticeState extends State<AccessNotice> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final style = TextStyle(fontSize: 14, color: p.paused, fontWeight: FontWeight.w500);
    return AppCard(
      leftBar: p.paused,
      padding: EdgeInsets.zero,
      child: LayoutBuilder(builder: (context, box) {
        final measure = TextPainter(
          text: TextSpan(text: widget.lines.first, style: DefaultTextStyle.of(context).style.merge(style)),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout(maxWidth: box.maxWidth - 24);
        final fits = widget.lines.length == 1 && !measure.didExceedMaxLines;
        measure.dispose();
        final text = _open || fits
            ? Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
                for (final line in widget.lines) Text(line, style: style),
              ])
            // Read out in full either way.
            : Text(widget.lines.first,
                semanticsLabel: widget.lines.join(' '), maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
        final row = ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: EdgeInsets.fromLTRB(12, _open ? 12 : 4, 12, _open ? 12 : 4),
            child: Row(children: [
              Expanded(child: text),
              if (!fits) ...[
                const SizedBox(width: 8),
                Icon(_open ? AppIcons.keyboardArrowUp : AppIcons.keyboardArrowDown, size: 18, color: p.paused),
              ],
            ]),
          ),
        );
        if (fits) return row;
        return Semantics(
          button: true,
          expanded: _open,
          child: InkWell(onTap: () => setState(() => _open = !_open), child: row),
        );
      }),
    );
  }
}
