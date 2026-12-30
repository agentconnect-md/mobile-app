import 'dart:convert';
import 'dart:io';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/artifacts/files.dart';
import 'package:agentconnect/core/webchat/attachments.dart';
import 'package:agentconnect/core/webchat/chat_controller.dart';
import 'package:agentconnect/core/webchat/frames.dart';
import 'package:agentconnect/core/webchat/shared_file.dart';
import 'package:agentconnect/features/chat/bubbles.dart';
import 'package:agentconnect/features/chat/shared_file_card.dart';
import 'package:agentconnect/features/files/file_view_screen.dart';
import 'package:agentconnect/features/sessions/transcript.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'artifact_fakes.dart';

// Files an agent sends back: the `[shared: …]` line of its message, and reading what it names.

const _sha = '1a2b3c4d5e6f7a8b';
const _csv = 'day,count\nMon,3\nTue,5\n';
final _csvBytes = Uint8List.fromList(utf8.encode(_csv));
final _csvSha = sha256.convert(_csvBytes).toString();
String _marker(String path, {String mime = 'text/csv', int? bytes, String? digest}) =>
    '[shared: $path ($mime, ${bytes ?? _csvBytes.length} bytes, sha256:${digest ?? _csvSha.substring(0, 16)})]';

/// Records what is asked and answers from [snapshot] and [workspace].
class _Api extends FakeArtifactApi {
  bool snapshot = false;
  Object workspace = _csvBytes;
  Map<String, dynamic>? original;
  final asked = <String>[];

  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async {
    asked.add('$method $path');
    if (path.contains('/shared-files/') && snapshot) return {'name': 'x', 'bytes': 1, 'url': 'https://store.test/x'};
    if (path.contains('/shared-images/') && original != null) return original;
    throw ApiException(404);
  }

  /// Another agent's session in a live chat, found a while after it is asked for.
  @override
  Future<Conversation?> conversationByKey(String org, String key) async {
    await Future<void>.delayed(const Duration(milliseconds: 60));
    return const Conversation(key: 'c', platform: 'webchat', sessions: [
      SessionRow(sessionId: 's', agentId: 'ag', agentName: 'Agent', platform: 'webchat'),
    ]);
  }

  @override
  Future<Uint8List> requestBytes(String path, {ApiQuery? query}) async {
    asked.add('GET $path ${query!['sessionId']} ${query['root']} ${query['path']} ${query['sha256']}');
    final w = workspace;
    if (w is Uint8List) return w;
    throw w;
  }
}

class _Store extends SignedFetch {
  _Store(this.bytes, {this.status = 200});
  final List<int> bytes;
  final int status;
  @override
  Future<int> toFile(Uri url, File dest, {void Function(int, int?)? onProgress, Future<void>? cancel}) async {
    if (status != 200) throw SignedFetchException(status);
    await dest.writeAsBytes(bytes);
    return bytes.length;
  }
}

ImageAttachment _picture(SharedImageOriginal original) => ImageAttachment(
    name: 'p.png',
    mimeType: 'image/png',
    data: 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    original: original);

void main() {
  group('marker', () {
    test('splits the caption from the file', () {
      final m = sharedFileMarker('revenue by week\n[shared: out/chart.png (image/png, 48213 bytes, sha256:$_sha)]')!;
      expect(m.caption, 'revenue by week');
      expect((m.file.path, m.file.root, m.file.name, m.file.mimeType, m.file.bytes, m.file.sha256),
          ('out/chart.png', null, 'chart.png', 'image/png', 48213, _sha));
      expect(sharedFileMarker('[shared: chart.webp (image/webp, 12 bytes, sha256:$_sha)]')!.caption, '');
    });

    test('keeps a name with spaces and parentheses whole', () {
      final m = sharedFileMarker('[shared: out/plot (final) v2.png (image/png, 9 bytes, sha256:$_sha)]')!;
      expect(m.file.name, 'plot (final) v2.png');
    });

    test('names a session files area, and no place outside the workspace', () {
      SharedFile of(String raw) => sharedFileMarker('[shared: $raw (a/b, 1 bytes, sha256:$_sha)]')!.file;
      expect((of('files:outputs/q3/report.pdf').root, of('files:outputs/q3/report.pdf').path), ('outputs', 'q3/report.pdf'));
      expect((of('files:other/x.pdf').root, of('files:other/x.pdf').path), (null, 'files:other/x.pdf'));
      expect(of('./out//chart.png').path, 'out/chart.png');
      for (final raw in ['/tmp/chart.png', '../chart.png', r'out\chart.png', 'files:uploads/../x.pdf', 'a/../../b']) {
        expect(of(raw).path, isNull, reason: raw);
      }
    });

    test('reads only a well-formed marker at the end', () {
      for (final text in [
        'an ordinary reply',
        '[shared: a.png (image/png, 1 bytes, sha256:$_sha)]\nand then more',
        '[shared: a.png (image/png, 1 bytes, sha256:nothex)]',
        'see [shared: a.png (image/png, 1 bytes, sha256:$_sha)]',
        '[shared: a.png (image/png, -1 bytes, sha256:$_sha)]',
        '[shared: a.png (image/png, 1 bytes, sha256:$_sha)',
        '[shared: ',
      ]) {
        expect(sharedFileMarker(text), isNull, reason: text);
      }
    });

    test('copying a message leaves the marker out', () {
      expect(messageCopyText('Here it is\n${_marker('a.csv')}'), 'Here it is');
      expect(messageCopyText(_marker('out/a.csv')), 'a.csv');
      expect(messageCopyText('plain'), 'plain');
    });
  });

  group('reading', () {
    late _Api api;
    setUp(() => api = _Api());

    SharedFileReader reader({String path = 'files:outputs/a.csv', String? digest, ImageAttachment? image, SignedFetch? store}) =>
        SharedFileReader(
            client: api,
            orgId: 'o',
            agentId: 'ag',
            sessionId: 's',
            file: sharedFileMarker(_marker(path, digest: digest))!.file,
            image: image,
            fetch: store ?? _Store(_csvBytes));

    Future<String> read(SharedFileReader r) async {
      final f = await r.download();
      final text = await f.readAsString();
      await SharedFileReader.discard(f);
      expect(f.parent.existsSync(), isFalse);
      return text;
    }

    Matcher refused(SharedFileRefusal reason) =>
        throwsA(isA<SharedFileRefused>().having((e) => e.reason, 'reason', reason));

    test('takes the copy kept when it was shared', () async {
      api.snapshot = true;
      expect(await read(reader()), _csv);
      expect(api.asked, ['GET /orgs/o/sessions/s/shared-files/${_csvSha.substring(0, 16)}']);
    });

    test('else the session workspace, naming the area and the digest', () async {
      expect(await read(reader()), _csv);
      expect(api.asked.last,
          'GET /orgs/o/agents/ag/workspace/file/download s outputs a.csv ${_csvSha.substring(0, 16)}');
    });

    test('a kept copy that is gone or not the shared bytes falls back to the workspace', () async {
      api.snapshot = true;
      expect(await read(reader(store: _Store(const [], status: 403))), _csv);
      expect(await read(reader(store: _Store(utf8.encode('other')))), _csv);
    });

    test('changed bytes are refused, also by a server that does not check', () async {
      api.workspace = Uint8List.fromList(utf8.encode('day,count\nMon,3\nTue,6\n'));
      await expectLater(reader().download(), refused(SharedFileRefusal.changed));
      api.workspace = ApiException(409, 'WORKSPACE_FILE_CHANGED');
      await expectLater(reader().download(), refused(SharedFileRefusal.changed));
    });

    test('says why the workspace could not give it', () async {
      for (final (code, reason) in [
        ('WORKSPACE_FILE_TOO_LARGE', SharedFileRefusal.tooLarge),
        ('WORKSPACE_FILE_NOT_FOUND', SharedFileRefusal.gone),
        ('DAEMON_FEATURE_MISSING', SharedFileRefusal.unsupported),
        (null, SharedFileRefusal.failed),
      ]) {
        api.workspace = ApiException(409, code);
        await expectLater(reader().download(), refused(reason));
      }
    });

    test('a path outside the workspace is never asked for', () async {
      await expectLater(reader(path: '../a.csv').download(), refused(SharedFileRefusal.failed));
      expect(api.asked, isEmpty);
    });

    test('a picture comes from its own original', () async {
      final cached = _picture(SharedImageOriginal('cache',
          attachmentId: 'att', name: 'big.png', bytes: _csvBytes.length, sha256: _csvSha, status: 'ready'));
      api.original = {
        'original': {'kind': 'cache', 'status': 'ready'},
        'download': {'url': 'https://store.test/big', 'expiresAt': '2030-01-01T00:00:00Z'},
      };
      expect(await read(reader(image: cached)), _csv);
      expect(api.asked, ['POST /orgs/o/sessions/s/shared-images/att/original']);
      api.original = {'original': {'kind': 'cache', 'status': 'expired'}};
      await expectLater(reader(image: cached).download(), refused(SharedFileRefusal.expired));
      api.original = {'original': {'kind': 'cache', 'status': 'pending'}};
      await expectLater(reader(image: cached).download(), refused(SharedFileRefusal.uploading));
      final inline = await reader(image: _picture(const SharedImageOriginal('inline'))).download();
      expect(await inline.length(), 70);
      await SharedFileReader.discard(inline);
    });
  });

  test('a live picture event is a message with the picture, once', () {
    final raw = jsonEncode({
      'type': 'output',
      'output': {
        'turnId': 't',
        'index': 0,
        'event': {
          'kind': 'image',
          'postId': 'p1',
          'text': 'a chart\n${_marker('chart.png', mime: 'image/png')}',
          'attachment': {'name': 'chart.png', 'mimeType': 'image/png', 'data': 'AAAA'},
          'original': {'kind': 'workspace'},
          'revision': 0,
        },
      },
    });
    final frame = decodeFrame(raw) as OutputFrame;
    final event = frame.event as SharedImageEvent;
    expect((event.postId, event.image.original!.kind), ('p1', 'workspace'));

    // The same picture also comes as a post of the conversation.
    final chat = ChatController(client: _Api(), orgId: 'o', agentId: 'ag')..debugConnect((_) {});
    addTearDown(chat.dispose);
    final wire = jsonDecode(raw) as Map<String, dynamic>;
    final e = (wire['output'] as Map)['event'] as Map;
    chat.debugFrame(raw);
    chat.debugFrame(jsonEncode({
      'type': 'post',
      'post': {
        'postId': 'p1',
        'conversationId': 'c',
        'author': {'kind': 'agent', 'agentId': 'ag'},
        'text': e['text'],
        'image': {'attachment': e['attachment'], 'original': e['original'], 'revision': 0},
      },
    }));
    expect(chat.items.map((i) => i.kind), [LiveKind.agent]);
    expect(chat.items.single.images.single.original!.kind, 'workspace');
  });

  test('a stored picture keeps where its original is', () {
    final m = ApiMessage.fromJson({
      'seq': 1,
      'sender': 'ag',
      'kind': 'text',
      'text': 'x',
      'sharedImage': {
        'attachment': {'name': 'a.svg', 'mimeType': 'image/svg+xml', 'data': 'AAAA'},
        'original': {'kind': 'cache', 'attachmentId': 'i', 'bytes': 5, 'sha256': _sha, 'status': 'expired'},
      },
    });
    expect((m.images.single.isSvg, m.images.single.original!.status), (true, 'expired'));
  });

  group('in a conversation', () {
    late FakeArtifactApp app;
    late _Api api;

    void phones(String name, Future<void> Function(WidgetTester) body) {
      for (final platform in [TargetPlatform.iOS, TargetPlatform.android, TargetPlatform.macOS]) {
        testWidgets('$name (${platform.name})', (tester) async {
          debugDefaultTargetPlatformOverride = platform;
          tester.view.physicalSize = const Size(375, 812);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          api = _Api();
          app = FakeArtifactApp(api);
          try {
            await body(tester);
            expect(tester.takeException(), isNull);
          } finally {
            debugDefaultTargetPlatformOverride = null;
          }
        });
      }
    }

    Future<void> show(WidgetTester tester, List<Entry> entries) => tester.pumpWidget(wrapArtifactApp(
        app,
        Scaffold(
          body: ListView(children: [
            for (final e in entries) EntryView(entry: e, agent: null, sessionId: 's'),
          ]),
        )));

    final text = 'The table\n${_marker('files:outputs/a rather long file name for a narrow phone.csv')}';

    phones('stored and live show a card, not the marker', (tester) async {
      final stored = entriesFromTranscript(buildTranscript([
        ApiMessage.fromJson({'seq': 1, 'sender': 'ag', 'kind': 'text', 'text': text}),
      ], {'ag'}));
      final live = entriesFromLive([LiveItem(LiveKind.agent, text, agentId: 'ag')], 'Sam');
      for (final entries in [stored, live]) {
        await show(tester, entries);
        expect(find.byType(SharedFileCard), findsOneWidget);
        expect(find.text('${_csvBytes.length} B'), findsOneWidget);
        expect(find.textContaining('[shared:'), findsNothing);
        expect(find.byTooltip('Download a rather long file name for a narrow phone.csv'), findsOneWidget);
      }
    });

    phones('a person\'s marker and a broken one stay text', (tester) async {
      await show(tester, [
        UserEntry(_marker('a.csv'), 'Sam', seq: 1),
        AgentEntry('[shared: a.csv (text/csv, x bytes)]', seq: 2, agentId: 'ag'),
      ]);
      expect(find.byType(SharedFileCard), findsNothing);
      expect(find.textContaining('[shared:'), findsNWidgets(2));
    });

    phones('a place it cannot reach has no action', (tester) async {
      await show(tester, [AgentEntry(_marker('/etc/a.csv'), seq: 2, agentId: 'ag')]);
      expect(find.text('a.csv'), findsOneWidget);
      expect(find.byType(IconButton), findsNothing);
    });

    phones('a tap opens the shared copy in the file viewer', (tester) async {
      await show(tester, [AgentEntry(text, seq: 2, agentId: 'ag')]);
      await tester.runAsync(() async {
        await tester.tap(find.text('a rather long file name for a narrow phone.csv'));
        for (var i = 0; i < 30; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump(const Duration(milliseconds: 100));
        }
      });
      expect(find.byType(FileViewScreen), findsOneWidget);
      expect(find.textContaining('Mon,3', findRichText: true), findsWidgets);
      await tester.pumpWidget(const SizedBox());
    });

    phones('a live file whose session is still looked up is saved', (tester) async {
      const channel = MethodChannel('dev.fluttercommunity.plus/share');
      final shared = <Map<Object?, Object?>>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        shared.add(call.arguments as Map<Object?, Object?>);
        return 'done';
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(wrapArtifactApp(
          app,
          Scaffold(
            body: ListView(children: [
              SharedFileCard(file: sharedFileMarker(text)!.file, agentId: 'ag', conversationId: 'c'),
            ]),
          )));
      final button = tester.getRect(find.byType(IconButton));
      await tester.runAsync(() async {
        await tester.tap(find.byType(IconButton));
        for (var i = 0; i < 15; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      });
      expect(find.text('Could not download this file.'), findsNothing);
      expect(shared, hasLength(1));
      expect(shared.single['originX'], greaterThanOrEqualTo(button.left));
      expect(find.byType(IconButton), findsOneWidget);
    });

    phones('a refused download says why', (tester) async {
      api.workspace = ApiException(409, 'WORKSPACE_FILE_CHANGED');
      await show(tester, [AgentEntry(text, seq: 2, agentId: 'ag')]);
      await tester.runAsync(() async {
        await tester.tap(find.byType(IconButton));
        for (var i = 0; i < 10; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      });
      expect(find.text('This file has changed since it was shared'), findsOneWidget);
    });
  });
}
