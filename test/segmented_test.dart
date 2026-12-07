import 'package:agentconnect/core/artifacts/cache.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/features/sessions/workspace_sheet.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:agentconnect/ui/widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'artifact_fakes.dart';

/// The segmented control keeps every label whole: equal segments while they fit, then each as wide as its label
/// (UIKit's `apportionsSegmentWidthsByContent`), then a row that scrolls.
void main() {
  setUpAll(() async {
    // The real faces, so labels measure as on a phone.
    final geist = FontLoader(sansFamily)
      ..addFont(rootBundle.load('assets/fonts/Geist-Medium.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Geist-SemiBold.ttf'));
    await geist.load();
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ArtifactsAvailability.debugSet('https://example.test/v1', true);
  });

  /// Every label drawn in the control, and whether any was cut short.
  List<({String text, bool cut})> labels(WidgetTester tester) => [
        for (final e in find
            .descendant(of: find.byWidgetPredicate((w) => w is Segmented), matching: find.byType(RichText))
            .evaluate())
          (
            text: (e.widget as RichText).text.toPlainText(),
            cut: (e.renderObject! as RenderParagraph).didExceedMaxLines,
          ),
      ];

  Future<void> control(WidgetTester tester, List<String> items, {double width = 343, double scale = 1}) async {
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            child: Segmented<int>(
                items: [for (final (i, t) in items.indexed) (i, t)], value: items.length - 1, onChanged: (_) {}),
          ),
        ),
      ),
    ));
  }

  testWidgets('two labels that fit: equal segments, as before', (tester) async {
    await control(tester, ['Pending', 'History']);
    final a = tester.getRect(find.ancestor(of: find.text('Pending'), matching: find.byType(AnimatedContainer)));
    final b = tester.getRect(find.ancestor(of: find.text('History'), matching: find.byType(AnimatedContainer)));
    expect(a.width, b.width);
  });

  testWidgets('labels of different lengths take widths by their content, none cut', (tester) async {
    await control(tester, ['Tasks · 2', 'Files', 'Git · 12', 'Artifacts', 'Computer']);
    expect(labels(tester).where((l) => l.cut), isEmpty);
    final files = tester.getRect(find.ancestor(of: find.text('Files'), matching: find.byType(AnimatedContainer)));
    final computer = tester.getRect(find.ancestor(of: find.text('Computer'), matching: find.byType(AnimatedContainer)));
    expect(computer.width, greaterThan(files.width));
    expect(tester.takeException(), isNull);
  });

  testWidgets('more than fit, or larger text: whole labels in a row that scrolls to the chosen one', (tester) async {
    await control(tester, ['Tasks · 2', 'Files', 'Git · 12', 'Pull request · 3', 'Artifacts', 'Computer'], scale: 1.6);
    await tester.pump();
    expect(labels(tester).where((l) => l.cut), isEmpty);
    expect(find.byType(SingleChildScrollView), findsOneWidget);
    final view = tester.getRect(find.byType(SingleChildScrollView));
    final chosen = tester.getRect(find.text('Computer'));
    expect(chosen.right, lessThanOrEqualTo(view.right + 0.5), reason: 'the chosen segment is in view');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the workspace sheet on a 375 pt iPhone: Tasks, Files, Git, Artifacts, Computer, none cut',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      tester.view.physicalSize = const Size(375, 812) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final agent = Agent.fromJson({
        'id': 'a-1',
        'name': 'builder',
        'displayName': 'Builder',
        'computerUse': {
          'enabled': true,
          'computers': ['c1'],
        },
      });
      await tester.pumpWidget(wrapArtifactApp(
          FakeArtifactApp(FakeArtifactApi()),
          Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => openWorkspace(
                  context,
                  WorkspaceRef(agentId: 'a-1', agentName: 'Builder', sessionId: 's-1', title: 'Sales', agent: agent),
                  tasks: const [],
                ),
                child: const Text('open'),
              ),
            ),
          )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final l = labels(tester);
      expect(l.map((x) => x.text), ['Tasks', 'Files', 'Git', 'Artifacts', 'Computer']);
      expect(l.where((x) => x.cut), isEmpty, reason: 'no label ellipsized');
      expect(find.descendant(of: find.byType(Segmented<int>), matching: find.byType(SingleChildScrollView)),
          findsNothing, reason: 'five segments fit a 375 pt phone without scrolling');
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
