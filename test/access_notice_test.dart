import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/features/sessions/access_notice.dart';
import 'package:agentconnect/l10n/app_localizations_en.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final l = AppLocalizationsEn();
  List<String> lines(List<Map<String, String>> issues) => accessNoticeLines(
      l,
      ConversationPage.fromJson({'conversations': [], 'accessSyncDegraded': true, 'accessIssues': issues})
          .accessIssues);

  test('no cause given: hidden until access can be checked, which clears on its own', () {
    expect(lines([]), [l.degradedBanner]);
    expect(lines([{'provider': 'slack', 'reason': 'unavailable'}]), [l.degradedBanner]);
    expect(l.degradedBanner, isNot(contains('Try again')));
  });

  test("a member's unlinked account names the account to link, and nothing about waiting", () {
    expect(lines([{'provider': 'msteams', 'reason': 'authorization'}]),
        ['Some conversations are hidden until you link your Microsoft account in Profile on the web console.']);
    expect(lines([{'provider': 'telegram', 'reason': 'authorization'}]).single, contains('Telegram account'));
  });

  test('app grants, Feishu sign-in and quota say who fixes them', () {
    expect(lines([{'provider': 'slack', 'reason': 'app_authorization'}]), [l.accessSlackApp]);
    expect(lines([{'provider': 'googlechat', 'reason': 'app_authorization'}]).single, contains('Google Chat connection'));
    expect(lines([{'provider': 'feishu', 'region': 'lark', 'reason': 'authorization'}]).single,
        contains('refresh your Lark sign-in'));
    expect(lines([{'provider': 'feishu', 'region': 'feishu', 'reason': 'quota'}]).single, contains('Feishu API quota'));
  });

  test('one line per cause, plus the transient line when some cause is not one to fix', () {
    expect(
        lines([
          {'provider': 'msteams', 'reason': 'authorization'},
          {'provider': 'msteams', 'reason': 'authorization'},
          {'provider': 'msteams', 'reason': 'unavailable'},
        ]),
        [l.accessLinkAccount('Microsoft'), l.degradedBanner]);
  });

  test('malformed issues are dropped', () {
    final page = ConversationPage.fromJson({
      'conversations': [],
      'accessSyncDegraded': true,
      'accessIssues': [{'provider': 'slack'}, 'x', null],
    });
    expect(page.degraded, isTrue);
    expect(page.accessIssues, isEmpty);
  });
}
