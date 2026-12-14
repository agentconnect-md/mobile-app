import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/tab_bar.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Where the iOS tab bar puts its glyphs and labels, against UIKit's: a 49 pt
/// row above the home indicator inset, the 25 pt glyph 7 pt under the top edge,
/// the label's line ending 1 pt above the inset. The inset is applied once.
void main() {
  setUpAll(() async {
    // The real face, so the label's line is as tall as on a phone.
    final geist = FontLoader(sansFamily)..addFont(rootBundle.load('assets/fonts/Geist-Medium.ttf'));
    await geist.load();
  });

  /// Lays the bar out on a [size] screen with a [bottom] inset, as iOS does.
  Future<void> show(WidgetTester tester, Size size, double bottom) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = size * 3;
    tester.view.padding = FakeViewPadding(top: 47 * 3, bottom: bottom * 3);
    tester.view.viewPadding = FakeViewPadding(top: 47 * 3, bottom: bottom * 3);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: const SizedBox.expand(),
        bottomNavigationBar: AppTabBar(index: 3, onSelected: (_) {}, pendingApprovals: 2),
      ),
    ));
  }

  /// The bar, each tab's glyph and each label, in screen coordinates.
  ({Rect bar, List<Rect> icons, List<Rect> labels}) layout(WidgetTester tester) {
    final bar = find.byType(IosTabBar);
    return (
      bar: tester.getRect(bar),
      icons: tester.widgetList<Icon>(find.descendant(of: bar, matching: find.byType(Icon)))
          .map((i) => tester.getRect(find.byWidget(i)))
          .toList(),
      labels: [for (final t in ['Home', 'Agents', 'Sessions', 'Artifacts']) tester.getRect(find.text(t))],
    );
  }

  void ios(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await body(tester);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  ios('home indicator (34 pt): 49 + 34 pt, glyphs 7 pt under the top, labels just above the inset', (tester) async {
    await show(tester, const Size(393, 852), 34);
    final l = layout(tester);
    expect(l.bar, const Rect.fromLTRB(0, 769, 393, 852)); // 49 + 34, once
    expect(l.icons, hasLength(4));
    for (final icon in l.icons) {
      expect(icon.top - l.bar.top, 7);
      expect(icon.height, 25);
    }
    for (final label in l.labels) {
      expect(l.bar.top + 49 - label.bottom, 1); // ends 1 pt above the inset
      expect(label.top, greaterThanOrEqualTo(l.icons.first.bottom)); // under the glyph
    }
    // Centered in each quarter of the width.
    expect(l.icons.last.center.dx, closeTo(393 * 7 / 8, 0.5));
    expect(find.text('2'), findsOneWidget); // the approvals badge
  });

  ios('no home indicator (SE): 49 pt, the same places', (tester) async {
    await show(tester, const Size(375, 667), 0);
    final l = layout(tester);
    expect(l.bar, const Rect.fromLTRB(0, 618, 375, 667));
    for (final icon in l.icons) {
      expect(icon.top - l.bar.top, 7);
    }
    for (final label in l.labels) {
      expect(667 - label.bottom, 1);
    }
  });

  ios('larger text: the bar keeps its height and does not overflow', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await show(tester, const Size(375, 667), 34);
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.byType(IosTabBar)).height, 49 + 34);
  });

  ios('a tap selects that tab', (tester) async {
    int? picked;
    await show(tester, const Size(393, 852), 34);
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(bottomNavigationBar: AppTabBar(index: 0, onSelected: (i) => picked = i)),
    ));
    await tester.tap(find.text('Agents'));
    expect(picked, 1);
  });
}
