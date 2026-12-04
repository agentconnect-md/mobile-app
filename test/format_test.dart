import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/format.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final l = lookupAppLocalizations(const Locale('en'));
  final now = DateTime(2026, 12, 4, 12);

  group('agoText', () {
    test('within the relative window: "… ago", or "just now" under a minute', () {
      expect(agoText(l, now.subtract(const Duration(seconds: 20)), now: now), 'just now');
      expect(agoText(l, now.subtract(const Duration(minutes: 10)), now: now), '10m ago');
      expect(agoText(l, now.subtract(const Duration(hours: 3)), now: now), '3h ago');
      expect(agoText(l, now.subtract(const Duration(days: 6)), now: now), '6d ago');
    });

    test('past the relative window: the date alone, never "… ago"', () {
      expect(agoText(l, DateTime(2026, 11, 27, 12), now: now), '2026-11-27');
      expect(agoText(l, DateTime(2025, 3, 1), now: now), '2025-03-01');
    });
  });

  test('relativeTime: short units within a week, the date after', () {
    expect(relativeTime(null), '');
    expect(relativeTime(now.subtract(const Duration(seconds: 5)), now: now), 'now');
    expect(relativeTime(now.subtract(const Duration(days: 2)), now: now), '2d');
    expect(relativeTime(DateTime(2026, 11, 27, 12), now: now), '2026-11-27');
  });

  test('the "started", "summary" and "last reply" lines take agoText whole', () {
    final old = DateTime(2026, 11, 1);
    expect(l.startedAgo(agoText(l, old, now: now)), 'started 2026-11-01');
    expect(l.lastReplyAgo(agoText(l, now.subtract(const Duration(minutes: 5)), now: now)), 'last reply 5m ago');
    expect(l.summaryAgo(agoText(l, now, now: now)), 'summary just now');
  });
}
