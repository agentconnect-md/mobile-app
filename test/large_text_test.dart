import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/auth/account.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/org_data.dart';
import 'package:agentconnect/features/home/home_screen.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/tab_bar.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The accessibility text sizes (AX1 is about 1.65× the default, AX5 about 3.1×): the tab bar keeps UIKit's fixed
/// labels and offers the large content viewer, and Home's stat card never breaks a word.

class _Tokens implements TokenProvider {
  @override
  bool get canWrite => true;
  @override
  Future<String> accessToken() async => 'test';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
}

class _Api extends ApiClient {
  _Api() : super('https://api.example.test/v1', _Tokens());
  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async {
    if (method == 'GET' && path.endsWith('/agents')) return [];
    return null;
  }
}

class _App extends AppState {
  _App(this.client) {
    current = const Account(
      id: 'account',
      apiBase: 'https://api.example.test/v1',
      orgId: 'org',
      orgName: 'Org',
      userId: 'me',
      userName: 'Me',
      auth: AuthInfo(issuer: 'test', tokenEndpoint: 'test', clientId: 'test'),
    );
    orgData = OrgData(client, 'org', null, userId: 'me')
      ..agents = [
        Agent.fromJson({'id': 'a1', 'name': 'alpha', 'status': 'active', 'ahpWebchat': true, 'daemonId': 'd1'}),
      ]
      ..machines = [Machine(id: 'd1', name: 'd1', status: 'ready', health: 'ok', cloud: false, features: const {})]
      ..recent = const []
      ..myChats = const []
      ..homePage = const ConversationPage(conversations: []);
  }

  @override
  final _Api client;
}

void main() {
  setUpAll(() async {
    final geist = FontLoader(sansFamily)..addFont(rootBundle.load('assets/fonts/Geist-Medium.ttf'));
    await geist.load();
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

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

  void textScale(WidgetTester tester, double factor) {
    tester.platformDispatcher.textScaleFactorTestValue = factor;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  Future<void> showBar(WidgetTester tester, {ValueChanged<int>? onSelected}) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(375, 667) * 3;
    tester.view.viewPadding = const FakeViewPadding(bottom: 34 * 3);
    tester.view.padding = const FakeViewPadding(bottom: 34 * 3);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: const SizedBox.expand(),
        bottomNavigationBar: AppTabBar(index: 0, onSelected: onSelected ?? (_) {}, pendingApprovals: 2),
      ),
    ));
  }

  group('tab bar', () {
    for (final factor in [1.65, 2.35, 3.12]) {
      ios('at ${factor}x the labels keep their size and stay under their glyphs', (tester) async {
        textScale(tester, factor);
        await showBar(tester);
        expect(tester.takeException(), isNull);
        final bar = find.byType(IosTabBar);
        expect(tester.getRect(bar).height, 49 + 34);
        final icons = [
          for (final i in tester.widgetList<Icon>(find.descendant(of: bar, matching: find.byType(Icon))))
            tester.getRect(find.byWidget(i)),
        ];
        expect(icons, hasLength(4));
        for (final (i, t) in ['Home', 'Agents', 'Sessions', 'Artifacts'].indexed) {
          final label = tester.getRect(find.text(t));
          expect(label.height, lessThan(15), reason: '$t keeps the 10 pt label');
          expect(label.top, greaterThanOrEqualTo(icons[i].bottom), reason: '$t does not run into its glyph');
          expect(icons[i].height, 25);
        }
      });
    }

    ios('at an accessibility size a long press shows the tab large, and lifting the finger selects it',
        (tester) async {
      textScale(tester, 2.35);
      int? picked;
      await showBar(tester, onSelected: (i) => picked = i);
      final gesture = await tester.startGesture(tester.getCenter(find.text('Agents')));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      final viewer = find.byKey(const ValueKey('large-content-viewer'));
      expect(viewer, findsOneWidget);
      expect(find.descendant(of: viewer, matching: find.text('Agents')), findsOneWidget);
      // Sliding along the bar shows the tab under the finger.
      await gesture.moveTo(tester.getCenter(find.text('Artifacts')));
      await tester.pump();
      expect(find.descendant(of: viewer, matching: find.text('Artifacts')), findsOneWidget);
      await gesture.up();
      await tester.pump();
      expect(viewer, findsNothing);
      expect(picked, 3);
    });

    ios('at the default sizes a long press shows nothing', (tester) async {
      textScale(tester, 1.35); // xxxL, the largest size short of the accessibility sizes
      await showBar(tester);
      await tester.longPress(find.text('Agents'));
      await tester.pump();
      expect(find.byKey(const ValueKey('large-content-viewer')), findsNothing);
    });
  });

  group('Home stat card', () {
    Future<void> showHome(WidgetTester tester, double factor) async {
      textScale(tester, factor);
      tester.view.physicalSize = const Size(375, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(AppScope(
        state: _App(_Api()),
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: HomeScreen(onTab: (_) {}),
        ),
      ));
      await tester.pump();
    }

    /// The lines [text] is laid out on, by word: each word must sit on one line.
    void wordsWhole(WidgetTester tester, String text) {
      final p = tester.renderObject<RenderParagraph>(find.text(text));
      var start = 0;
      for (final word in text.split(' ')) {
        final boxes = p.getBoxesForSelection(TextSelection(baseOffset: start, extentOffset: start + word.length));
        expect(boxes.map((b) => b.top).toSet(), hasLength(1), reason: '"$word" of "$text" is broken across lines');
        start += word.length + 1;
      }
    }

    testWidgets('at the default size the three figures sit side by side', (tester) async {
      await showHome(tester, 1);
      expect(tester.takeException(), isNull);
      final a = tester.getRect(find.text('Agents online'));
      final d = tester.getRect(find.text('Daemons up'));
      expect(d.top, a.top);
      expect(d.left, greaterThan(a.right));
    });

    for (final factor in [1.65, 2.35, 3.12]) {
      testWidgets('at ${factor}x no word is broken${factor > 2 ? ', the figures stack' : ''}', (tester) async {
        await showHome(tester, factor);
        expect(tester.takeException(), isNull);
        for (final t in ['Agents online', 'Running now', 'Daemons up']) {
          wordsWhole(tester, t);
        }
        if (factor < 2) return; // AX1: every word still fits a third of the card
        final a = tester.getRect(find.text('Agents online'));
        final d = tester.getRect(find.text('Daemons up'));
        expect(d.top, greaterThan(a.bottom), reason: 'one figure per row');
      });
    }
  });
}
