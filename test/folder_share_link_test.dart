import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/share_links.dart';
import 'package:agentconnect/features/artifacts/folder_share_link.dart';
import 'package:agentconnect/features/artifacts/shared_artifact_viewer.dart';
import 'package:agentconnect/features/chat/message_markdown.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'artifact_fakes.dart';
import 'artifacts_test.dart' show env, id;

const _origin = 'https://console.example.test';
const _token = 'abcdefghijklmnopqrstuvwxyzABCDEF01234567_-x';
const _folder = '$_origin/share/folders/$_token';
const _child =
    '$_folder?artifact=$id&folder=$id&view=first%2Fsecond&view=third#detail';
const _native = MethodChannel('agentconnect/native');
const _launcher = MethodChannel('plugins.flutter.io/url_launcher');

class _StartingApp extends AppState {
  void finishStartup() {
    buildEnv = env;
    ready = true;
    notifyListeners();
  }
}

void main() {
  test('folder shares keep the URI and never parse as an individual artifact share', () {
    for (final raw in [_folder, _child, '$_folder?folder=$id']) {
      expect(
        parseFolderShareLink(raw, consoleOrigins: [_origin])?.toString(),
        raw,
      );
      expect(parseShareLink(raw, env), isNull);
    }
    expect(parseShareLink('$_origin/share/$_token', env)?.token, _token);
    expect(parseShareLink('$_origin/share/folders', env), isNull);
    expect(parseShareLink('$_origin/share/folders/../$_token', env), isNull);
  });

  test(
    'folder shares require a trusted HTTPS origin and a canonical token path',
    () {
      for (final raw in [
        'http://console.example.test/share/folders/$_token',
        'https://console.example.test.evil.test/share/folders/$_token',
        'https://console.example.test@evil.test/share/folders/$_token',
        'https://someone@console.example.test/share/folders/$_token',
        'https://console.example.test:8443/share/folders/$_token',
        'agentconnect://console.example.test/share/folders/$_token',
        'https:///share/folders/$_token',
        '$_origin/share//folders/$_token',
        '$_origin/share/folders/',
        '$_origin/share/folders/short',
        '$_origin/share/folders/%FF',
        '$_origin/share/folders/$_token%2Fchild',
        '$_origin/share/folders/./$_token',
        '$_folder/extra',
      ]) {
        expect(
          parseFolderShareLink(raw, consoleOrigins: [_origin]),
          isNull,
          reason: raw,
        );
      }

      const customOrigin = 'https://self-hosted.example.test:8443';
      const customLink = '$customOrigin/share/folders/$_token?artifact=$id';
      expect(
        parseFolderShareLink(
          customLink,
          consoleOrigins: [customOrigin],
        )?.toString(),
        customLink,
      );
    },
  );

  testWidgets('Android hands off cold and live links once while signed out', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final messenger = tester.binding.defaultBinaryMessenger;
    final opens = <String>[];
    messenger.setMockMethodCallHandler(_native, (call) async {
      if (call.method == 'initialLink') return _child;
      if (call.method == 'openInBrowser') opens.add(call.arguments as String);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_native, null));

    final app = _StartingApp();
    addTearDown(app.dispose);
    await tester.pumpWidget(
      wrapArtifactApp(app, const FolderShareLinkListener(child: SizedBox())),
    );
    await tester.pump();
    expect(opens, isEmpty);
    app.finishStartup();
    await tester.pumpAndSettle();
    expect(opens, [_child]);

    for (final raw in [
      _folder,
      '$_folder/extra',
      _folder.replaceFirst(_origin, 'https://evil.test'),
    ]) {
      await messenger.handlePlatformMessage(
        _native.name,
        _native.codec.encodeMethodCall(MethodCall('link', raw)),
        null,
      );
      await tester.pump();
    }
    expect(opens, [_child, _folder]);
    expect(find.byType(SharedArtifactViewer), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.macOS]) {
    testWidgets(
      '$platform opens the child from message Markdown in the browser',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final messenger = tester.binding.defaultBinaryMessenger;
        final calls = <MethodCall>[];
        messenger.setMockMethodCallHandler(_launcher, (call) async {
          calls.add(call);
          return true;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(_launcher, null));

        final app = FakeArtifactApp(FakeArtifactApi());
        addTearDown(app.dispose);
        await tester.pumpWidget(
          wrapArtifactApp(
            app,
            const Scaffold(body: MessageMarkdown('[Open child]($_child)')),
          ),
        );
        await tester.tap(find.text('Open child', findRichText: true));
        await tester.pumpAndSettle();

        expect(calls.single.method, 'launch');
        expect(calls.single.arguments['url'], _child);
        expect(calls.single.arguments['universalLinksOnly'], false);
        expect(calls.single.arguments['useSafariVC'], false);
        expect(find.byType(SharedArtifactViewer), findsNothing);
      debugDefaultTargetPlatformOverride = null;
      },
    );
  }
}
