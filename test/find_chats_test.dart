import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/features/chat/agent_picker.dart';
import 'package:agentconnect/features/home/home_screen.dart';
import 'package:agentconnect/features/sessions/access_notice.dart';
import 'package:agentconnect/features/sessions/session_filters.dart';
import 'package:agentconnect/features/sessions/session_tile.dart';
import 'package:agentconnect/features/sessions/sessions_screen.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/agent_glyphs.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:agentconnect/ui/widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'find_chats_fakes.dart';

// Finding an agent and a conversation: the picker, the agents' own icons, and how much Home and Sessions show.

const _phones = [TargetPlatform.iOS, TargetPlatform.android];

Future<void> _open(WidgetTester tester, FindApp app, Widget page, {Size size = const Size(402, 874)}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(app.host(page));
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _close(WidgetTester tester, FindApp app) async {
  await tester.pumpWidget(const SizedBox());
  app.dispose();
  await tester.pump(const Duration(minutes: 2));
}

/// The rows that lie fully on a screen [height] tall.
int _whole(WidgetTester tester, double height) => tester
    .widgetList(find.byType(SessionTile))
    .where((w) => tester.getRect(find.byWidget(w)).bottom <= height)
    .length;

void main() {
  // Real widths: the test font is far wider.
  setUpAll(() async {
    for (final (family, files) in [
      (sansFamily, ['Geist-Regular', 'Geist-Medium', 'Geist-SemiBold']),
      (monoFamily, ['GeistMono-Regular']),
    ]) {
      final font = FontLoader(family);
      for (final f in files) {
        font.addFont(rootBundle.load('assets/fonts/$f.ttf'));
      }
      await font.load();
    }
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the picker searches, and puts the agents talked to last first', (tester) async {
    for (final platform in [..._phones, TargetPlatform.macOS]) {
      debugDefaultTargetPlatformOverride = platform;
      final app = FindApp();
      Agent? picked;
      await _open(
          tester,
          app,
          Builder(
            builder: (context) => TextButton(
              onPressed: () async => picked = await pickAgent(context, selectedId: 'a5'),
              child: const Text('pick'),
            ),
          ));
      await tester.tap(find.text('pick'));
      await tester.pumpAndSettle();
      expect(find.text('Recent'), findsOneWidget);
      expect(find.text('All agents'), findsOneWidget);
      double y(String name) => tester.getTopLeft(find.text(name)).dy;
      // The newest chat is with Agent 3, the one before with Agent 1.
      expect(y('Agent 3'), lessThan(y('Agent 1')));
      expect(y('Agent 1'), lessThan(y('All agents')));
      expect(y('All agents'), lessThan(y('Agent 0')));

      await tester.enterText(find.byKey(const ValueKey('agent-search')), 'agent 17');
      await tester.pumpAndSettle();
      expect(find.text('Recent'), findsNothing);
      expect(find.byType(ListTile), findsOneWidget);
      await tester.tap(find.text('Agent 17'));
      await tester.pumpAndSettle();
      expect(picked?.id, 'a17');
      await _close(tester, app);
    }
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('the picker stands on the keyboard, not behind it', (tester) async {
    for (final platform in _phones) {
      debugDefaultTargetPlatformOverride = platform;
      final app = FindApp();
      await _open(
          tester,
          app,
          Builder(
            builder: (context) => TextButton(onPressed: () => pickAgent(context), child: const Text('pick')),
          ),
          size: const Size(375, 667));
      await tester.tap(find.text('pick'));
      await tester.pumpAndSettle();
      tester.view.viewPadding = const FakeViewPadding(top: 47, bottom: 34);
      tester.view.viewInsets = const FakeViewPadding(bottom: 336);
      await tester.pumpAndSettle();
      final list = tester.getRect(find.ancestor(of: find.text('Recent'), matching: find.byType(ListView)));
      expect(list.bottom, lessThanOrEqualTo(667 - 336));
      expect(list.height, greaterThan(100));
      expect(tester.getTopLeft(find.text('Choose an agent')).dy, greaterThan(47));
      await _close(tester, app);
    }
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('gathering eight long-named agents leaves the list its room', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    for (final (size, scale) in [(const Size(760, 520), 1.0), (const Size(760, 520), 2.0), (const Size(1280, 900), 1.0)]) {
      final app = FindApp();
      List<Agent>? picked;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _open(
          tester,
          app,
          Builder(
            builder: (context) =>
                TextButton(onPressed: () async => picked = await pickAgents(context), child: const Text('pick')),
          ),
          size: size);
      app.orgData!.agents = [
        for (var i = 0; i < 9; i++)
          Agent(
              id: 'a$i',
              name: 'n$i',
              status: 'active',
              webchat: true,
              daemonId: 'd',
              displayName: 'Agent $i with a name long enough for a row of its own $i'),
      ];
      await tester.tap(find.text('pick'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 8; i++) {
        await tester.enterText(find.byKey(const ValueKey('agent-search')), 'agent $i');
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byTooltip('Add an agent').first);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Add an agent').first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '${i + 1} chosen, $size, text $scale');
      }
      final list = find.ancestor(of: find.byType(ListTile).first, matching: find.byType(ListView)).first;
      expect(tester.getSize(list).height, greaterThan(scale == 1 ? 110 : 40), reason: '$size, text $scale');
      final start = find.widgetWithText(FilledButton, 'Start chat with 8 agents');
      expect(tester.getRect(start).bottom, lessThan(size.height));
      await tester.tap(start);
      await tester.pumpAndSettle();
      expect(picked, hasLength(8));
      await _close(tester, app);
    }
    debugDefaultTargetPlatformOverride = null;
  });

  test('recent agents: each once, only ones to choose from', () {
    const a = Agent(id: 'a', name: 'a'), b = Agent(id: 'b', name: 'b');
    Conversation chat(String agent, int day) => Conversation.fromJson({
          'key': '$agent$day',
          'platform': 'webchat',
          'sessions': [
            {'sessionId': '$agent$day', 'agentId': agent, 'lastActivityAt': '2026-12-0${day}T00:00:00Z'}
          ],
        });
    final chats = [chat('b', 1), chat('gone', 4), chat('a', 2), chat('a', 3)];
    expect(recentAgents([a, b], chats), [a, b]);
    expect(recentAgents([a, b], chats, max: 1), [a]);
    expect(recentAgents([a, b], null), isEmpty);
  });

  group("an agent's icon", () {
    test('is its glyph and color, else the address, else none', () {
      String? of(Object? icon, [String? url]) => agentIconOf({'icon': icon, 'iconUrl': url});
      expect(of({'kind': 'glyph', 'glyph': 'rocket', 'color': '#2a6fdb'}, 'https://x/i.png'), 'glyph:rocket:#2a6fdb');
      expect(of({'kind': 'glyph', 'glyph': 'agentconnect', 'color': '#000000'}), 'glyph:agentconnect:');
      expect(of({'kind': 'image'}, 'https://x/i.png'), 'https://x/i.png');
      // A glyph or color this version doesn't know, and an older server.
      expect(of({'kind': 'glyph', 'glyph': 'dragon', 'color': '#2a6fdb'}, 'https://x/i.png'), 'https://x/i.png');
      expect(of({'kind': 'glyph', 'glyph': 'rocket', 'color': 'red'}), isNull);
      expect(of(null), isNull);
    });

    testWidgets('every glyph draws; anything else falls back to the runtime', (tester) async {
      Widget avatar(String? icon) => MaterialApp(
          theme: buildTheme(Brightness.light), home: Center(child: AgentAvatar(iconUrl: icon, name: 'Zed')));
      for (final name in agentGlyphs.keys) {
        await tester.pumpWidget(avatar('glyph:$name:#c62a78'));
        await tester.pump();
        expect(find.byType(SvgPicture), findsOneWidget, reason: name);
        expect(tester.takeException(), isNull, reason: name);
      }
      await tester.pumpWidget(avatar('glyph:agentconnect:'));
      expect(find.byType(BrandMark), findsOneWidget);
      for (final odd in [null, 'glyph:dragon:#c62a78', 'glyph:rocket:', 'glyph:', 'http://x/i.png']) {
        await tester.pumpWidget(avatar(odd));
        expect(find.text('Z'), findsOneWidget, reason: '$odd');
      }
    });
  });

  testWidgets('Home shows six conversations with the start of the last reply', (tester) async {
    for (final platform in _phones) {
      debugDefaultTargetPlatformOverride = platform;
      final app = FindApp();
      await _open(tester, app, HomeScreen(onTab: (_) {}));
      expect(find.byType(SessionTile), findsNWidgets(6));
      expect(find.textContaining('Reply 2', findRichText: true), findsOneWidget);
      expect(tester.getSize(find.byType(SessionTile).first).height, inInclusiveRange(44, 60));
      await _close(tester, app);
    }
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Sessions leaves the screen to the list, with every filter and the notice', (tester) async {
    for (final platform in _phones) {
      for (final size in const [Size(375, 812), Size(402, 874)]) {
        debugDefaultTargetPlatformOverride = platform;
        final app = FindApp();
        await _open(tester, app, const SessionsScreen(), size: size);
        expect(tester.takeException(), isNull);
        final list = tester.getTopLeft(find.byType(SessionTile).first).dy;
        expect(list - tester.getTopLeft(find.byType(SessionFilterBar)).dy, lessThan(180), reason: '$platform $size');
        expect(_whole(tester, size.height - 83), greaterThanOrEqualTo(size.width < 400 ? 6 : 7), reason: '$platform $size');
        for (final label in ['Agent', 'Integration', 'Channel', 'Trigger', 'Conversations', 'Tasks', 'Dreams']) {
          final tap = find.ancestor(of: find.text(label), matching: find.byType(InkWell)).first;
          expect(tester.getSize(tap).shortestSide, greaterThanOrEqualTo(44), reason: label);
        }
        expect(find.text('214 sessions'), findsOneWidget);
        // The last filter can be brought into view.
        await tester.ensureVisible(find.text('Trigger'));
        await tester.pumpAndSettle();
        expect(tester.getRect(find.text('Trigger')).right, lessThan(size.width));
        await _close(tester, app);
      }
    }
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('a long notice folds to one line and opens; a short one is just there', (tester) async {
    Widget host(List<String> lines) => MaterialApp(
          theme: buildTheme(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: SizedBox(width: 343, child: Column(children: [AccessNotice(lines: lines)]))),
        );
    final long = ['Some conversations are hidden until you link your account in Profile.', 'And a second cause.'];
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(host(long));
    final folded = tester.getSize(find.byType(AccessNotice)).height;
    expect(folded, inInclusiveRange(44, 48));
    expect(find.text(long.last), findsNothing);
    expect(find.bySemanticsLabel(long.join(' ')), findsOneWidget);
    await tester.tap(find.byType(AccessNotice));
    await tester.pump();
    expect(find.text(long.last), findsOneWidget);
    expect(tester.getSize(find.byType(AccessNotice)).height, greaterThan(folded));
    await tester.pumpWidget(host(['Short.']));
    expect(find.byType(Icon), findsNothing);
    semantics.dispose();
  });
}
