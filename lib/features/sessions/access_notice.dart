import '../../core/api/models.dart';
import '../../l10n/app_localizations.dart';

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
