import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/api/artifacts.dart';
import 'package:agentconnect/core/api/workspace.dart';
import 'package:agentconnect/core/auth/account.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/native.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/auth/token_store.dart';
import 'package:agentconnect/core/share_links.dart' show ConsoleLink;
import 'package:agentconnect/core/artifacts/cache.dart' show ArtifactsAvailability;
import 'package:agentconnect/features/desktop/desktop_nav.dart';
import 'package:agentconnect/features/meetings/meeting_notes.dart';
import 'package:agentconnect/features/artifacts/artifact_open.dart';
import 'package:agentconnect/features/desktop/desktop_shell.dart';
import 'package:agentconnect/features/desktop/session_panel.dart';
import 'package:agentconnect/features/sessions/participants_sheet.dart';
import 'package:agentconnect/features/sessions/session_header_bar.dart';
import 'package:agentconnect/features/sessions/session_tile.dart';
import 'package:agentconnect/features/sessions/workspace_sheet.dart';
import 'package:agentconnect/core/api/pull_request.dart';
import 'package:agentconnect/features/pull_request/pull_request_pane.dart';
import 'package:agentconnect/features/pull_request/pull_request_probe.dart';
import 'package:agentconnect/features/settings/settings_screen.dart';
import 'package:agentconnect/features/signin/signin_screen.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/adaptive.dart';
import 'package:agentconnect/ui/desktop_keys.dart';
import 'package:agentconnect/ui/icons.dart';
import 'package:agentconnect/ui/tab_bar.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'artifact_fakes.dart';
import 'meeting_fakes.dart';

/// iOS follows the Human Interface Guidelines; Android keeps the Material look.
void main() {
  Widget app(Widget Function(BuildContext) body, {int tab = 0, ValueChanged<int>? onTab}) => MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          appBar: AppBar(title: const Text('Title')),
          body: Builder(builder: (c) => Center(child: body(c))),
          bottomNavigationBar: AppTabBar(index: tab, onSelected: onTab ?? (_) {}, pendingApprovals: 2),
        ),
      );

  /// Runs [body] as [platform]; the override is cleared before the test ends.
  void on(String name, TargetPlatform platform, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        await body(tester);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  for (final (platform, render) in [
    (TargetPlatform.iOS, ArtifactRender.docx),
    (TargetPlatform.android, ArtifactRender.docx),
    (TargetPlatform.macOS, ArtifactRender.web),
  ]) {
    on('${platform.name}: Artifacts DOCX uses the $render preview', platform, (_) async {
      expect(artifactPreviewRender(ArtifactRender.docx), render);
    });
  }

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android, TargetPlatform.macOS]) {
    final wheels = platform == TargetPlatform.iOS;
    on('${platform.name}: a day and a time are picked with ${wheels ? 'wheels' : 'the Material dialogs'}', platform, (tester) async {
      DateTime? day;
      TimeOfDay? time;
      await tester.pumpWidget(app((c) => Column(mainAxisSize: MainAxisSize.min, children: [
            TextButton(
                onPressed: () async => day =
                    await pickDate(c, initial: DateTime(2027, 1, 5), first: DateTime(2027, 1, 20), done: 'Take it'),
                child: const Text('day')),
            TextButton(
                onPressed: () async =>
                    time = await pickTime(c, initial: const TimeOfDay(hour: 10, minute: 30), done: 'Take it'),
                child: const Text('time')),
          ])));
      for (final what in ['day', 'time']) {
        await tester.tap(find.text(what));
        await tester.pumpAndSettle();
        expect(find.byType(CupertinoDatePicker), wheels ? findsOneWidget : findsNothing);
        await tester.tap(find.text(wheels ? 'Take it' : 'OK'));
        await tester.pumpAndSettle();
      }
      expect((day, time), (DateTime(2027, 1, 5), const TimeOfDay(hour: 10, minute: 30)));
    });
  }

  // The transcript itself is tested in meeting_notes_test.dart.
  for (final (platform, beside) in [
    (TargetPlatform.iOS, false),
    (TargetPlatform.android, false),
    (TargetPlatform.macOS, true),
  ]) {
    on('${platform.name}: in a wide column a meeting\'s transcript is ${beside ? 'beside' : 'a switch away from'} its notes', platform,
        (tester) async {
      tester.view.physicalSize = const Size(1000, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(() => ArtifactsAvailability.debugSet('https://example.test/v1', null));
      await tester.pumpWidget(wrapArtifactApp(
          FakeArtifactApp(FakeMeetingApi()),
          Scaffold(body: MeetingNotes(meetingId: meetingId, notes: const Text('notes'), fetch: FakeSignedFetch.transcript()))));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Dana').hitTestable(), beside ? findsOneWidget : findsNothing);
      expect(find.text('Notes'), beside ? findsNothing : findsOneWidget);
    });
  }

  on('iOS: system tab bar, filled selected glyph, no ripple, centered 17 pt title', TargetPlatform.iOS, (tester) async {
    int? picked;
    await tester.pumpWidget(app((_) => const Spinner(), onTab: (i) => picked = i));
    expect(find.byType(IosTabBar), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byIcon(CupertinoIcons.house_fill), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.byType(CupertinoActivityIndicator), findsOneWidget);
    final theme = Theme.of(tester.element(find.byType(Scaffold)));
    expect(theme.splashFactory, NoSplash.splashFactory);
    expect(theme.appBarTheme.centerTitle, isTrue);
    expect(theme.appBarTheme.titleTextStyle?.fontSize, 17);
    await tester.tap(find.text('Sessions'));
    expect(picked, 2);
    await tester.pumpWidget(app((_) => const Spinner(), tab: 3));
    expect(find.byIcon(CupertinoIcons.layers_fill), findsOneWidget);
  });

  on('Android: Material navigation bar, ripple, left 20 pt title', TargetPlatform.android, (tester) async {
    await tester.pumpWidget(app((_) => const Spinner()));
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(IosTabBar), findsNothing);
    expect(find.byIcon(Icons.home_outlined), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    final theme = Theme.of(tester.element(find.byType(Scaffold)));
    expect(theme.splashFactory, InkSparkle.splashFactory);
    expect(theme.appBarTheme.centerTitle, isFalse);
    expect(theme.appBarTheme.titleTextStyle?.fontSize, 20);
    expect(AppIcons.iosShare, Icons.ios_share);
    expect(find.byIcon(Icons.layers_outlined), findsOneWidget);
  });

  Future<bool?> confirm(BuildContext c) =>
      confirmDialog(c, title: 'Sign out?', body: 'Body', cancel: 'Cancel', confirm: 'Sign out', destructive: true);

  on('iOS: confirmation is a system alert', TargetPlatform.iOS, (tester) async {
    bool? result;
    await tester.pumpWidget(
        app((c) => TextButton(onPressed: () async => result = await confirm(c), child: const Text('go'))));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoAlertDialog), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });

  on('Android: confirmation is a Material dialog', TargetPlatform.android, (tester) async {
    bool? result;
    await tester.pumpWidget(
        app((c) => TextButton(onPressed: () async => result = await confirm(c), child: const Text('go'))));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.byType(CupertinoAlertDialog), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
  });

  Future<void> notice(BuildContext c) => noticeDialog(c, title: 'Edit with agent', body: 'Body', close: 'Close');

  for (final (platform, alert, other) in [
    (TargetPlatform.iOS, CupertinoAlertDialog, AlertDialog),
    (TargetPlatform.android, AlertDialog, CupertinoAlertDialog),
  ]) {
    on('${platform.name}: a notice is a ${alert == AlertDialog ? 'Material dialog' : 'system alert'} with one button',
        platform, (tester) async {
      await tester.pumpWidget(app((c) => TextButton(onPressed: () => notice(c), child: const Text('go'))));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      expect(find.byType(alert), findsOneWidget);
      expect(find.byType(other), findsNothing);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(alert), findsNothing);
    });
  }

  Future<String?> rename(BuildContext c) =>
      textPromptDialog(c, title: 'Rename artifact', initial: 'Old', cancel: 'Cancel', confirm: 'Rename');

  on('iOS: a text prompt is a system alert with a text field', TargetPlatform.iOS, (tester) async {
    String? result;
    await tester.pumpWidget(
        app((c) => TextButton(onPressed: () async => result = await rename(c), child: const Text('go'))));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoAlertDialog), findsOneWidget);
    expect(find.byType(CupertinoTextField), findsOneWidget);
    await tester.enterText(find.byType(CupertinoTextField), ' New ');
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    expect(result, 'New');
  });

  on('Android: a text prompt is a Material dialog; unchanged text answers null', TargetPlatform.android, (tester) async {
    String? result = 'unset';
    await tester.pumpWidget(
        app((c) => TextButton(onPressed: () async => result = await rename(c), child: const Text('go'))));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });

  Future<String?> menu(BuildContext c) => showActionMenu<String>(c, cancel: 'Cancel', note: 'One image', actions: [
        MenuAction('copy', AppIcons.copyOutlined, 'Copy text'),
        MenuAction('share', AppIcons.iosShare, 'Share'),
      ]);

  on('iOS: action menu is an action sheet with Cancel', TargetPlatform.iOS, (tester) async {
    String? result = 'unset';
    await tester.pumpWidget(
        app((c) => TextButton(onPressed: () async => result = await menu(c), child: const Text('go'))));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoActionSheet), findsOneWidget);
    expect(find.text('One image'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy text'));
    await tester.pumpAndSettle();
    expect(result, 'copy');
  });

  on('Android: action menu is a bottom sheet of rows with icons', TargetPlatform.android, (tester) async {
    String? result;
    await tester.pumpWidget(
        app((c) => TextButton(onPressed: () async => result = await menu(c), child: const Text('go'))));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoActionSheet), findsNothing);
    expect(find.byType(ListTile), findsNWidgets(2));
    expect(find.byIcon(Icons.copy_outlined), findsOneWidget);
    expect(find.text('Cancel'), findsNothing);
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    expect(result, 'share');
  });

  // --- The Mac: a desktop shell of its own; phones are untouched by it.

  on('macOS: pointer theme (no ripple, hover, 52 pt toolbar, left 15 pt title), SF glyphs, system spinner',
      TargetPlatform.macOS, (tester) async {
    await tester.pumpWidget(app((_) => const Spinner()));
    expect(find.byType(CupertinoActivityIndicator), findsOneWidget);
    final theme = Theme.of(tester.element(find.byType(Scaffold)));
    expect(theme.splashFactory, NoSplash.splashFactory);
    expect(theme.hoverColor, isNot(Colors.transparent));
    expect(theme.appBarTheme.centerTitle, isFalse);
    expect(theme.appBarTheme.toolbarHeight, desktopToolbarHeight);
    expect(theme.appBarTheme.titleTextStyle?.fontSize, 15);
    expect(AppIcons.homeOutlined, CupertinoIcons.house);
    expect(AppIcons.settingsOutlined, CupertinoIcons.gear);
  });

  on('Android: hover, transitions and tooltips are the Material defaults', TargetPlatform.android, (tester) async {
    await tester.pumpWidget(app((_) => const Spinner()));
    final theme = Theme.of(tester.element(find.byType(Scaffold)));
    final plain = ThemeData(useMaterial3: true);
    expect(theme.hoverColor, plain.hoverColor);
    expect(theme.pageTransitionsTheme, plain.pageTransitionsTheme);
    expect(theme.appBarTheme.toolbarHeight, isNull);
    expect(AppIcons.settingsOutlined, Icons.settings_outlined);
  });

  on('macOS: action menu is a menu at the pointer', TargetPlatform.macOS, (tester) async {
    String? result = 'unset';
    await tester.pumpWidget(PointerTracker(
        child: app((c) => TextButton(onPressed: () async => result = await menu(c), child: const Text('go')))));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoActionSheet), findsNothing);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(ListTile), findsNothing);
    expect(find.text('Cancel'), findsNothing);
    expect(find.text('One image'), findsOneWidget);
    // It opens where the pointer went down (the button), not at a screen edge.
    final at = tester.getCenter(find.text('go'));
    final item = tester.getTopLeft(find.text('Copy text'));
    expect((item.dx - at.dx).abs(), lessThan(60));
    expect((item.dy - at.dy).abs(), lessThan(60));
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    expect(result, 'share');
  });

  Future<String?> sheet(BuildContext c) => showAppSheet<String>(
        context: c,
        showDragHandle: true,
        useSafeArea: true,
        builder: (ctx) => TextButton(onPressed: () => Navigator.pop(ctx, 'picked'), child: const Text('In the sheet')),
      );

  on('macOS: a sheet is a dialog in the window, closed by its button', TargetPlatform.macOS, (tester) async {
    String? result = 'unset';
    await tester.pumpWidget(
        app((c) => TextButton(onPressed: () async => result = await sheet(c), child: const Text('go'))));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    await tester.tap(find.byIcon(CupertinoIcons.xmark));
    await tester.pumpAndSettle();
    expect(result, isNull);
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('In the sheet'));
    await tester.pumpAndSettle();
    expect(result, 'picked');
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    on('${platform.name}: a sheet is a bottom sheet with a drag handle', platform, (tester) async {
      String? result;
      await tester.pumpWidget(
          app((c) => TextButton(onPressed: () async => result = await sheet(c), child: const Text('go'))));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      await tester.tap(find.text('In the sheet'));
      await tester.pumpAndSettle();
      expect(result, 'picked');
    });
  }

  /// A message box as the chat and Home build it, with what it sent.
  Future<(TextEditingController, List<String>)> messageBox(WidgetTester tester) async {
    final text = TextEditingController();
    addTearDown(text.dispose);
    final sent = <String>[];
    await tester.pumpWidget(app((_) => sendOnReturn(
          text: text,
          onSend: () {
            sent.add(text.text);
            text.clear();
          },
          child: TextField(controller: text, autofocus: true, maxLines: 5),
        )));
    await tester.pump();
    return (text, sent);
  }

  on('macOS: Return sends, Shift-Return does not, and Return while an input method composes is left to it',
      TargetPlatform.macOS, (tester) async {
    final (text, sent) = await messageBox(tester);
    expect(find.byType(Focus), findsWidgets);
    text.text = 'hello';
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(sent, ['hello']);

    text.text = 'two lines';
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(sent, ['hello']);

    // Pinyin with "nihao" still marked: Return confirms the letters, it does not send.
    text.value = const TextEditingValue(
        text: 'nihao', selection: TextSelection.collapsed(offset: 5), composing: TextRange(start: 0, end: 5));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(sent, ['hello']);
    // Once the input method has committed the text, Return sends it.
    text.value = const TextEditingValue(text: '你好', selection: TextSelection.collapsed(offset: 2));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(sent, ['hello', '你好']);
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    on('${platform.name}: the message box is unwrapped and Return never sends', platform, (tester) async {
      final field = TextField(controller: TextEditingController());
      expect(identical(sendOnReturn(text: field.controller!, onSend: () {}, child: field), field), isTrue);
      final (text, sent) = await messageBox(tester);
      text.text = 'hello';
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(sent, isEmpty);
    });
  }

  Future<DesktopNav> sidebar(WidgetTester tester, {required bool compact}) async {
    final nav = DesktopNav();
    addTearDown(nav.dispose);
    final state = AppState(secrets: MemoryStore(), build: const BuildConfig(env: AppEnv.placeholder));
    addTearDown(state.dispose);
    await tester.pumpWidget(AppScope(
      state: state,
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Material(
          child: ListenableBuilder(
            listenable: nav,
            builder: (context, _) => Row(children: [DesktopSidebar(nav: nav, compact: compact)]),
          ),
        ),
      ),
    ));
    return nav;
  }

  on('macOS: a sidebar with the four destinations in place of the tab bar', TargetPlatform.macOS, (tester) async {
    final nav = await sidebar(tester, compact: false);
    expect(find.byType(IosTabBar), findsNothing);
    expect(find.byType(NavigationBar), findsNothing);
    for (final label in ['Home', 'Agents', 'Sessions', 'Infra', 'Settings']) {
      expect(find.text(label), findsOneWidget);
    }
    // The selected destination has the filled glyph, not only a tint.
    expect(find.byIcon(CupertinoIcons.house_fill), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.bubble_left_bubble_right), findsOneWidget);
    await tester.tap(find.text('Sessions'));
    await tester.pump();
    expect(nav.tab, DesktopNav.sessions);
    expect(find.byIcon(CupertinoIcons.bubble_left_bubble_right_fill), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.house), findsOneWidget);
    // No notifications switch: they follow the system's permission.
    expect(find.byIcon(CupertinoIcons.bell_slash), findsNothing);
    expect(find.byIcon(CupertinoIcons.bell), findsNothing);
  });

  on('macOS: a narrow window keeps the sidebar as icons with tooltips', TargetPlatform.macOS, (tester) async {
    await sidebar(tester, compact: true);
    expect(find.text('Sessions'), findsNothing);
    expect(find.byTooltip('Sessions'), findsOneWidget);
    expect(tester.getSize(find.byType(DesktopSidebar)).width, lessThan(80));
  });

  on('macOS: the approvals count shows on a sidebar item as a number', TargetPlatform.macOS, (tester) async {
    await tester.pumpWidget(app((_) => SizedBox(
          width: 200,
          child: SidebarItem(icon: AppIcons.homeOutlined, label: 'Home', badge: 3, compact: false, onTap: () {}),
        )));
    expect(find.text('3'), findsOneWidget);
  });

  test('macOS shell: opening an agent or a conversation shows it beside its list', () {
    final nav = DesktopNav();
    final agent = Agent.fromJson({'id': 'a1', 'name': 'deploy-bot', 'status': 'active'});
    final conversation = Conversation(key: 'k', platform: 'webchat', sessions: [
      SessionRow.fromJson({'sessionId': 's1', 'agentId': 'a1', 'agentName': 'deploy-bot', 'platform': 'webchat'}),
    ]);
    expect(nav.tab, DesktopNav.home);
    expect(nav.reading, isEmpty);
    nav.showAgent(agent);
    expect(nav.tab, DesktopNav.agents);
    expect(nav.showsAgent(agent), isTrue);
    expect(nav.reading, isEmpty);
    nav.showConversation(conversation);
    expect(nav.tab, DesktopNav.sessions);
    expect(nav.showsConversation(conversation), isTrue);
    // What notifications leave out: the conversation on screen, only while Sessions shows.
    expect(nav.reading, {'s1'});
    nav.go(DesktopNav.infra);
    expect(nav.reading, isEmpty);
    nav.reset();
    expect(nav.sessionsDetail, isNull);
    expect(nav.agentsDetail, isNull);
    nav.dispose();
  });

  test('macOS shell: a conversation takes the Sessions list\'s place; Sessions again goes back to the list', () {
    final nav = DesktopNav();
    final conversation = Conversation(key: 'k', platform: 'webchat', sessions: [
      SessionRow.fromJson({'sessionId': 's1', 'agentId': 'a1', 'agentName': 'deploy-bot', 'platform': 'webchat'}),
    ]);
    nav.showConversation(conversation);
    expect(nav.panel.main, same(nav.sessionsDetail!.navKey));
    expect(nav.panel.tab, PanelTab.sessions);
    nav.panel.publish(const PanelWorkspace(ref: WorkspaceRef(agentId: 'a1', agentName: 'deploy-bot'), tasks: []));
    // Artifacts only where the deployment offers them, for a session.
    expect(nav.panel.tabs, [PanelTab.sessions, PanelTab.files, PanelTab.git, PanelTab.tasks]);
    nav.panel.select(PanelTab.git);
    // A coordinator opens on its tasks, unless the person already picked a tab.
    nav.showConversation(conversation);
    nav.panel.publish(const PanelWorkspace(
        ref: WorkspaceRef(agentId: 'a1', agentName: 'deploy-bot'), tasks: [], opensOn: PanelTab.tasks));
    expect(nav.panel.tab, PanelTab.tasks);
    nav.panel.select(PanelTab.files);
    nav.panel.publish(const PanelWorkspace(
        ref: WorkspaceRef(agentId: 'a1', agentName: 'deploy-bot'), tasks: [], opensOn: PanelTab.tasks));
    expect(nav.panel.tab, PanelTab.files);
    nav.panel.reportGit(3);
    expect(nav.panel.gitChanges, 3);
    // Another conversation starts the panel over on its list.
    nav.showConversation(conversation);
    expect(nav.panel.gitChanges, 0);
    expect(nav.panel.tab, PanelTab.sessions);
    expect(nav.panel.workspace, isNull);
    // Choosing Sessions in the sidebar again: the whole list, nothing beside it.
    nav.go(DesktopNav.sessions);
    expect(nav.sessionsDetail, isNull);
    expect(nav.panel.main, isNull);
    nav.showConversation(conversation);
    nav.back();
    expect(nav.sessionsDetail, isNull);
    nav.dispose();
  });

  on('macOS: Open session returns to the mounted composer from Artifacts', TargetPlatform.macOS, (tester) async {
    final nav = DesktopNav();
    addTearDown(nav.dispose);
    const link = ConsoleLink(slug: '-', sessionId: 's1');
    nav.showLink(link);
    final mountedDetail = nav.sessionsDetail;
    nav.go(DesktopNav.artifacts);
    nav.showLink(link, reuseOpen: true);
    expect(nav.tab, DesktopNav.sessions);
    expect(nav.sessionsDetail, same(mountedDetail));
  });

  on('macOS: the side panel has Sessions, Files, Git and Tasks, with running tasks counted',
      TargetPlatform.macOS, (tester) async {
    final panel = SessionPanel();
    addTearDown(panel.dispose);
    final state = AppState(secrets: MemoryStore(), build: const BuildConfig(env: AppEnv.placeholder));
    addTearDown(state.dispose);
    await tester.pumpWidget(AppScope(
      state: state,
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ListenableBuilder(
          listenable: panel,
          builder: (_, _) => SessionSidePanel(panel: panel, sessions: const Text('the list')),
        ),
      ),
    ));
    // A new chat: the list alone, no strip.
    expect(find.text('the list'), findsOneWidget);
    expect(find.text('Files'), findsNothing);
    const ws = WorkspaceRef(agentId: 'a1', agentName: 'deploy-bot', sessionId: 's1');
    final running = AgentTask.fromJson({'title': 'Build', 'state': 'open', 'sessionId': 't1'});
    final now = DateTime.now();
    final nextCheck = DateTime(now.year, now.month, now.day, 15).toUtc().toIso8601String();
    // A waiting reminder and follow-up are both open.
    final reminder = AgentTask.fromJson({
      'title': 'Post the notes',
      'state': 'open',
      'kind': 'follow-up',
      'followUp': {'id': 'f1', 'status': 'waiting', 'once': 'remind', 'nextCheck': nextCheck},
    });
    final followUp = AgentTask.fromJson({
      'title': 'Check the build',
      'state': 'open',
      'kind': 'follow-up',
      'followUp': {'id': 'f2', 'status': 'waiting', 'once': 'do', 'nextCheck': nextCheck},
    });
    panel.publish(PanelWorkspace(ref: ws, tasks: [running, reminder, followUp]));
    await tester.pump();
    await tester.pump();
    for (final label in ['Sessions', 'Files', 'Git', 'Tasks']) {
      expect(find.text(label), findsOneWidget);
    }
    // Running tasks are counted on their tab.
    expect(find.bySemanticsLabel('Tasks, 1'), findsOneWidget);
    // A running thread counts too.
    panel.publish(PanelWorkspace(ref: ws, tasks: [running, reminder, followUp], threads: [
      ThreadSummary.fromJson({'rootId': 'r1', 'replies': 2, 'running': true}),
    ]));
    await tester.pump();
    await tester.pump();
    expect(find.bySemanticsLabel('Tasks, 2'), findsOneWidget);
    await tester.tap(find.text('Tasks'));
    await tester.pumpAndSettle();
    expect(find.text('Reminder · Posts 3:00\u202fPM'), findsOneWidget);
    expect(find.text('Comes back 3:00\u202fPM'), findsOneWidget);
  });

  testWidgets('the Tasks list also lists the conversation\'s threads, which open by their root', (tester) async {
    final state = AppState(secrets: MemoryStore(), build: const BuildConfig(env: AppEnv.placeholder));
    addTearDown(state.dispose);
    String? opened;
    final thread = ThreadSummary.fromJson({'rootId': 'r1', 'rootExcerpt': 'Install it on the Deck', 'replies': 8});
    Future<void> show({void Function(String)? onOpen}) => tester.pumpWidget(AppScope(
          state: state,
          child: MaterialApp(
            theme: buildTheme(Brightness.light),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: WorkspaceTasks(
                ws: const WorkspaceRef(agentId: 'a1', agentName: 'coordinator'),
                tasks: const [],
                threads: [thread],
                onOpenThread: onOpen,
              ),
            ),
          ),
        ));
    await show(onOpen: (r) => opened = r);
    expect(find.text('Threads 1'), findsOneWidget);
    expect(find.text('8 replies'), findsOneWidget);
    await tester.tap(find.text('Install it on the Deck'));
    expect(opened, 'r1');
    // Nothing to open them with: no threads, the empty state.
    await show();
    expect(find.text('No tasks yet'), findsOneWidget);
  });

  on('macOS: the conversation header is one row: state, title, place, people, details, share', TargetPlatform.macOS,
      (tester) async {
    final state = AppState(secrets: MemoryStore(), build: const BuildConfig(env: AppEnv.placeholder));
    addTearDown(state.dispose);
    final row = SessionRow.fromJson(
        {'sessionId': 's1', 'agentId': 'a1', 'agentName': 'deploy-bot', 'platform': 'slack', 'title': 'Weixin package'});
    var shared = 0;
    await tester.pumpWidget(AppScope(
      state: state,
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          appBar: SessionHeaderBar(
            title: 'Weixin package',
            state: ActivityState.idle,
            source: 'slack',
            place: '#ai-playground',
            agents: [HeaderAgent(session: row, focused: true)],
            people: const [('u1', 'Chen')],
            onDetails: () {},
            onShare: () => shared++,
          ),
        ),
      ),
    ));
    expect(tester.getSize(find.byType(SessionHeaderBar)).height, SessionHeaderBar.height + 1);
    expect(find.text('Weixin package'), findsOneWidget);
    expect(find.text('#ai-playground'), findsOneWidget);
    expect(find.text('C'), findsOneWidget);
    expect(find.byTooltip('Details'), findsOneWidget);
    // No requests waiting: no pill.
    expect(find.byIcon(CupertinoIcons.exclamationmark_shield), findsNothing);
    await tester.tap(find.byTooltip('Share'));
    expect(shared, 1);
    // A thread pushed over it: the same row, with back and its facts in the place chip's spot.
    Navigator.of(tester.element(find.byType(SessionHeaderBar))).push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(
            appBar: SessionHeaderBar(title: 'A thread', state: ActivityState.working, source: '', meta: '8 replies'))));
    await tester.pumpAndSettle();
    expect(find.text('8 replies'), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.byTooltip('Details'), findsNothing);
  });

  test('the shell is routed through only on the Mac', () {
    final nav = DesktopNav();
    DesktopNav.current = nav;
    try {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(desktopNav, isNull);
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(desktopNav, isNull);
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      expect(desktopNav, same(nav));
    } finally {
      debugDefaultTargetPlatformOverride = null;
      DesktopNav.current = null;
      nav.dispose();
    }
  });

  Future<void> tile(WidgetTester tester, {required bool selected}) async {
    final state = AppState(secrets: MemoryStore(), build: const BuildConfig(env: AppEnv.placeholder));
    addTearDown(state.dispose);
    final conversation = Conversation(key: 'k', platform: 'webchat', sessions: [
      SessionRow.fromJson(
          {'sessionId': 's1', 'agentId': 'a1', 'agentName': 'deploy-bot', 'platform': 'webchat', 'title': 'Deploy'}),
    ]);
    await tester.pumpWidget(AppScope(
      state: state,
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Material(child: SessionTile(conversation: conversation, selected: selected)),
      ),
    ));
  }

  on('macOS: the conversation shown beside the list is marked with a bar and a tint', TargetPlatform.macOS,
      (tester) async {
    await tile(tester, selected: true);
    final box = tester.widget<DecoratedBox>(
        find.ancestor(of: find.text('Deploy'), matching: find.byType(DecoratedBox)).first);
    final decoration = box.decoration as BoxDecoration;
    expect(decoration.color, Palette.light.brandSoft);
    expect((decoration.border as Border).left.width, 3);
  });

  on('Android: a conversation row has no selection mark', TargetPlatform.android, (tester) async {
    await tile(tester, selected: false);
    expect(find.ancestor(of: find.text('Deploy'), matching: find.byType(DecoratedBox)), findsNothing);
  });

  // --- QR sign-in: phones scan; the Mac has no scanner (it still takes `agentconnect://link` links).

  Future<void> signIn(WidgetTester tester) async {
    final state = AppState(secrets: MemoryStore(), build: const BuildConfig(env: AppEnv.placeholder));
    await tester.pumpWidget(AppScope(
      state: state,
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const SignInScreen(),
      ),
    ));
  }

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    on('${platform.name}: Sign in with QR code below Sign in with browser', platform, (tester) async {
      await signIn(tester);
      expect(find.text('Sign in with browser'), findsOneWidget);
      expect(find.text('Sign in with QR code'), findsOneWidget);
      expect(tester.getTopLeft(find.text('Sign in with QR code')).dy,
          greaterThan(tester.getTopLeft(find.text('Sign in with browser')).dy));
      expect(find.byIcon(AppIcons.qrCodeScanner), findsOneWidget);
    });
  }

  on('macOS: no QR code button', TargetPlatform.macOS, (tester) async {
    await signIn(tester);
    expect(find.text('Sign in with browser'), findsOneWidget);
    expect(find.text('Sign in with QR code'), findsNothing);
  });

  // Settings > Notifications: Android checks in the background where server
  // push can't be used, and says so; iOS has no such checks.
  Future<void> settings(WidgetTester tester,
      {required bool push, List<String> polled = const [], String permission = 'granted'}) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Account account(String id, String org) => Account(
          id: id,
          apiBase: 'https://api.example.test/v1',
          auth: const AuthInfo(issuer: 'https://auth.example.test', tokenEndpoint: 'https://auth.example.test/t', clientId: 'c'),
          orgId: org,
          orgName: org,
          userId: 'u1',
          userName: 'Ana',
        );
    final state = AppState(secrets: MemoryStore(), build: const BuildConfig(env: AppEnv.placeholder))
      ..pushSupported = push
      ..notificationStatus = permission
      ..accounts = [account('a', 'Acme'), account('b', 'Self-hosted')]
      ..polledAccounts = polled;
    addTearDown(state.dispose);
    await tester.pumpWidget(AppScope(
      state: state,
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const SettingsScreen(),
      ),
    ));
  }

  final en = lookupAppLocalizations(const Locale('en'));

  on('Android without a push client: Settings says the app checks about every 15 minutes', TargetPlatform.android,
      (tester) async {
    await settings(tester, push: false, polled: ['a', 'b']);
    expect(find.text(en.alertsPollFooter), findsOneWidget);
    expect(find.text(en.alertsFooter), findsNothing);
  });

  on('Android with push: Settings names the organizations checked instead', TargetPlatform.android, (tester) async {
    await settings(tester, push: true, polled: ['b']);
    expect(find.text(en.alertsPushFooter), findsOneWidget);
    expect(find.text(en.alertsPollNote('Self-hosted')), findsOneWidget);
  });

  on('iOS: Settings describes no background checks', TargetPlatform.iOS, (tester) async {
    await settings(tester, push: false);
    expect(find.text(en.alertsFooter), findsOneWidget);
    expect(find.text(en.alertsPollFooter), findsNothing);
  });

  on('iOS with push: Settings describes push without background checks', TargetPlatform.iOS, (tester) async {
    await settings(tester, push: true);
    expect(find.text(en.alertsIosPushFooter), findsOneWidget);
    expect(find.text(en.alertsPushFooter), findsNothing);
  });

  // Settings > Notifications: no switch of the app's own; a status line and
  // the way to the system's settings (the Mac names System Settings).
  on('iOS: notifications are a status line and Open Settings, no switch', TargetPlatform.iOS, (tester) async {
    await settings(tester, push: true);
    expect(find.text(en.notificationsOn), findsOneWidget);
    expect(find.text(en.openSettings), findsOneWidget);
    expect(find.descendant(of: find.byType(NotificationStatus), matching: find.byType(Switch)), findsNothing);
    expect(find.text('Notify me when agents need me'), findsNothing);
  });

  on('iOS: a wrapped status line fits its card at any width', TargetPlatform.iOS, (tester) async {
    await settings(tester, push: true, permission: 'denied');
    for (var w = 300.0; w <= 800; w += 7) {
      await tester.binding.setSurfaceSize(Size(w, 1600));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'width $w');
    }
    expect(find.text(en.notificationsOff), findsOneWidget);
  });

  on('Android: blocked in the system settings says so', TargetPlatform.android, (tester) async {
    await settings(tester, push: true, permission: 'denied');
    expect(find.text(en.notificationsOff), findsOneWidget);
    expect(find.text(en.notificationsOffHint), findsOneWidget);
    expect(find.text(en.openSettings), findsOneWidget);
    expect(find.descendant(of: find.byType(NotificationStatus), matching: find.byType(Switch)), findsNothing);
    expect(find.text('Notify me when agents need me'), findsNothing);
  });

  on('macOS: Open System Settings; never asked offers to allow', TargetPlatform.macOS, (tester) async {
    await settings(tester, push: false);
    expect(find.text(en.notificationsOn), findsOneWidget);
    expect(find.text(en.macOpenSystemSettings), findsOneWidget);
    expect(find.text(en.openSettings), findsNothing);
    await settings(tester, push: false, permission: 'undetermined');
    expect(find.text(en.notificationsNotAllowedYet), findsOneWidget);
    expect(find.text(en.notificationsAllow), findsOneWidget);
    expect(find.text(en.macOpenSystemSettings), findsNothing);
  });

  testWidgets("a check's GitHub word is a tooltip on the Mac and a tap on phones", (tester) async {
    Future<PullRequestProbe> pane({required bool dense}) async {
      final probe = PullRequestProbe(({bool refresh = false}) async => SessionPullRequest.fromJson({
            'repoFullName': 'example-org/example-repo',
            'pullNumber': 7,
            'state': 'open',
            'checks': [
              {'name': 'build', 'state': 'failure', 'detail': 'FAILURE'},
            ],
          }))
        ..start();
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: PullRequestPane(probe: probe, dense: dense)),
      ));
      await tester.pump();
      return probe;
    }

    try {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final mac = await pane(dense: false);
      expect(find.byTooltip('GitHub says: FAILURE'), findsOneWidget);
      mac.dispose();
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final phone = await pane(dense: true);
      expect(find.byTooltip('GitHub says: FAILURE'), findsNothing);
      await tester.tap(find.text('build'));
      await tester.pumpAndSettle();
      expect(find.text('GitHub says: FAILURE'), findsOneWidget);
      phone.dispose();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  // Removing an agent from a new chat's participants: a swipe on phones, a button on the Mac.
  Future<void> participants(WidgetTester tester) async {
    await tester.pumpWidget(app((c) => TextButton(
          onPressed: () => showParticipants(c,
              agents: const [
                RoomMember(agent: Agent(id: 'a1', name: 'alpha'), primary: true),
                RoomMember(agent: Agent(id: 'a2', name: 'beta')),
              ],
              people: const [],
              edit: RosterActions(onAdd: () {}, onRemove: (_) {})),
          child: const Text('open'),
        )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  on('iOS: an agent is removed by swiping its row', TargetPlatform.iOS, (tester) async {
    await participants(tester);
    expect(find.byType(Dismissible), findsOneWidget);
    expect(find.byTooltip('Remove beta'), findsNothing);
  });

  on('Mac: an agent is removed with its row\'s button', TargetPlatform.macOS, (tester) async {
    await participants(tester);
    expect(find.byType(Dismissible), findsNothing);
    expect(find.byTooltip('Remove beta'), findsOneWidget);
  });
}
