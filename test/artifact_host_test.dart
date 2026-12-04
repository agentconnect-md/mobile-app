import 'dart:convert';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/artifacts.dart';
import 'package:agentconnect/core/artifacts/web_host.dart';
import 'package:flutter_test/flutter_test.dart';

import 'artifacts_test.dart' show id, revisionJson;

const _sha = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

ArtifactRevision _revision() => ArtifactRevision.fromJson({
      ...revisionJson(4, entry: 'index.html', type: 'text/html'),
      'manifest': {
        'entry': 'index.html',
        'files': [
          {'path': 'index.html', 'bytes': 120, 'mediaType': 'text/html', 'sha256': _sha},
          {'path': 'assets/app.js', 'bytes': 300, 'mediaType': 'text/javascript', 'sha256': _sha, 'extra': 1},
        ],
      },
    })!;

void main() {
  group('App-Bound Domains coverage (iOS)', () {
    const built = ['console.example.test', 'content.example.test', 'app.example.test', 'example.net'];

    test('a listed console host with its listed content domain is covered', () {
      expect(appBoundCovers(built, 'console.example.test', 'content.example.test'), isTrue);
      expect(appBoundCovers(built, 'Console.Example.Test', 'content.example.test.'), isTrue);
    });

    test('a content domain under a listed domain is covered', () {
      expect(appBoundCovers(built, 'app.example.test', 'example.net'), isTrue);
      expect(appBoundCovers(built, 'app.example.test', 'test.example.net'), isTrue);
      expect(appBoundCovers(built, 'console.example.test', 'a1r2.content.example.test'), isTrue);
    });

    test('a console host must be listed exactly', () {
      expect(appBoundCovers(built, 'eu.console.example.test', 'content.example.test'), isFalse);
      expect(appBoundCovers(built, 'example.test', 'content.example.test'), isFalse);
    });

    test('a custom server is not covered', () {
      expect(appBoundCovers(built, 'ac.self-hosted.example.org', 'content.self-hosted.example.org'), isFalse);
      expect(appBoundCovers(built, 'console.example.test', 'content.self-hosted.example.org'), isFalse);
      expect(appBoundCovers(built, 'console.example.test', 'notexample.net'), isFalse);
    });

    test('empty values cover nothing', () {
      expect(appBoundCovers(const [], 'console.example.test', 'content.example.test'), isFalse);
      expect(appBoundCovers(const ['', ' '], '', ''), isFalse);
      expect(appBoundCovers(const ['', 'console.example.test'], 'console.example.test', null), isFalse);
      expect(appBoundCovers(const ['', 'console.example.test'], 'console.example.test', ''), isFalse);
      expect(appBoundCovers(const ['', 'console.example.test'], 'console.example.test', 'x.console.example.test'),
          isTrue);
    });
  });

  group('the frame the bridge answers (mirrors native)', () {
    const console = 'https://console.example.test';
    bool accepts(bool main, String scheme, String host, int port, [String origin = console]) =>
        acceptsHostFrame(isMainFrame: main, scheme: scheme, host: host, port: port, origin: origin);

    test('the main frame on the console origin', () {
      expect(accepts(true, 'https', 'console.example.test', 0), isTrue);
      expect(accepts(true, 'HTTPS', 'Console.Example.Test', 443), isTrue);
      expect(accepts(true, 'https', 'console.example.test', 8443, 'https://console.example.test:8443'), isTrue);
    });

    test('not a main frame on another origin, e.g. an app-bound content domain', () {
      expect(accepts(true, 'https', 'a1r2.content.example.test', 0), isFalse);
      expect(accepts(true, 'https', 'content.example.test', 0), isFalse);
      // Another app-bound console (the build lists test and production) is not the open account's console.
      expect(accepts(true, 'https', 'other-console.example.test', 0), isFalse);
      expect(accepts(true, 'http', 'console.example.test', 0), isFalse);
      expect(accepts(true, 'https', 'console.example.test', 8443), isFalse);
      expect(accepts(true, 'https', '', 0), isFalse);
    });

    test('never a subframe, even on the console origin', () {
      expect(accepts(false, 'https', 'console.example.test', 0), isFalse);
      expect(accepts(false, 'https', 'a1r2.content.example.test', 0), isFalse);
    });
  });

  group('the host page address', () {
    final origin = Uri.parse('https://console.example.test');
    const v1 = ArtifactMobileHost(path: '/artifact-host', version: 1);

    test('is the advertised path on the console origin', () {
      expect(artifactHostPage(origin, v1).toString(), 'https://console.example.test/artifact-host');
      expect(artifactHostPage(Uri.parse('https://console.example.test:8443'), v1).toString(),
          'https://console.example.test:8443/artifact-host');
    });

    test('is none for a console without a host page, another version, or no https console', () {
      expect(artifactHostPage(origin, null), isNull);
      expect(artifactHostPage(origin, const ArtifactMobileHost(path: '/artifact-host', version: 2)), isNull);
      expect(artifactHostPage(null, v1), isNull);
      expect(artifactHostPage(Uri.parse('http://console.example.test'), v1), isNull);
    });

    test('refuses a path that leaves the console page', () {
      for (final p in ['mobile', '//evil.example.test/x', '/a/../b', '/a?x=1', '/a#f', r'/a\b']) {
        expect(artifactHostPage(origin, ArtifactMobileHost(path: p, version: 1)), isNull, reason: p);
      }
    });

    test('runtime-config carries it only when the console advertises one', () {
      final c = RuntimeConfig.fromJson({
        'artifacts': {
          'enabled': true,
          'contentDomain': 'content.example.test',
          'mobileHost': {'path': '/artifact-host', 'version': 1},
        },
      });
      expect(c.artifactsMobileHost?.path, '/artifact-host');
      expect(c.artifactsMobileHost?.version, 1);
      expect(RuntimeConfig.fromJson({'artifacts': {'enabled': true}}).artifactsMobileHost, isNull);
      expect(RuntimeConfig.fromJson({'artifacts': {'enabled': true, 'mobileHost': {'path': '/x'}}}).artifactsMobileHost,
          isNull);
    });

    test('the bridge origin and the top-level rule', () {
      final page = Uri.parse('https://console.example.test/artifact-host');
      expect(hostOrigin(page), 'https://console.example.test');
      expect(hostOrigin(Uri.parse('https://console.example.test:8443/x')), 'https://console.example.test:8443');
      expect(isHostPageUrl(page, Uri.parse('https://console.example.test/artifact-host')), isTrue);
      expect(isHostPageUrl(page, Uri.parse('https://console.example.test/artifact-host?x#y')), isTrue);
      expect(isHostPageUrl(page, Uri.parse('https://console.example.test/org/sessions')), isFalse);
      expect(isHostPageUrl(page, Uri.parse('https://evil.example.test/artifact-host')), isFalse);
      expect(isHostPageUrl(page, Uri.parse('http://console.example.test/artifact-host')), isFalse);
    });
  });

  group('the bridge', () {
    late List<HostEvent> events;
    late List<String> signed;
    late Object? signError;
    late ArtifactHostBridge bridge;
    var dark = false;

    setUp(() {
      events = [];
      signed = [];
      signError = null;
      dark = false;
      bridge = ArtifactHostBridge(
        open: () => HostOpen(
          artifactId: id,
          title: 'Q4 sales dashboard',
          revision: _revision(),
          formFactor: 'phone',
          lang: 'zh-Hans-CN',
          dark: dark,
          path: '/about.html',
        ),
        sign: (path) async {
          signed.add(path);
          if (signError != null) throw signError!;
          return 'https://bucket.example.test/${signed.length}/$path?sig=x';
        },
        onEvent: events.add,
      );
    });

    Future<Map<String, Object?>?> ask(Map<String, Object?> m) async {
      final r = await bridge.handle(jsonEncode(m));
      return r == null ? null : jsonDecode(r) as Map<String, Object?>;
    }

    test('hello is answered with the open revision, its manifest as the CP sent it', () async {
      final r = await ask({'v': 1, 'id': 'h1', 't': 'hello'});
      expect(r, {
        'v': 1,
        'id': 'h1',
        't': 'open',
        'artifactId': id,
        'title': 'Q4 sales dashboard',
        'revision': {
          'number': 4,
          'manifest': {
            'entry': 'index.html',
            'files': [
              {'path': 'index.html', 'bytes': 120, 'mediaType': 'text/html', 'sha256': _sha},
              {'path': 'assets/app.js', 'bytes': 300, 'mediaType': 'text/javascript', 'sha256': _sha, 'extra': 1},
            ],
          },
        },
        'formFactor': 'phone',
        'lang': 'zh-Hans-CN',
        'theme': 'light',
        'path': '/about.html',
      });
      expect(bridge.helloSeen, isTrue);
      dark = true;
      expect((await ask({'v': 1, 'id': 'h2', 't': 'hello'}))!['theme'], 'dark');
    });

    test('sign answers a manifest path, signed fresh every time', () async {
      expect(await ask({'v': 1, 'id': 's1', 't': 'sign', 'path': 'assets/app.js'}),
          {'v': 1, 'id': 's1', 't': 'signed', 'url': 'https://bucket.example.test/1/assets/app.js?sig=x'});
      expect((await ask({'v': 1, 'id': 's2', 't': 'sign', 'path': 'assets/app.js'}))!['url'],
          'https://bucket.example.test/2/assets/app.js?sig=x');
      expect(signed, ['assets/app.js', 'assets/app.js']);
    });

    test('sign refuses any path outside the open revision, without asking the CP', () async {
      for (final p in ['other.html', '../index.html', '/index.html', 'assets', 'ASSETS/app.js', 42, null]) {
        expect(await ask({'v': 1, 'id': 's1', 't': 'sign', 'path': p}),
            {'v': 1, 'id': 's1', 't': 'error', 'code': 'not-in-revision'},
            reason: '$p');
      }
      expect(signed, isEmpty);
    });

    test('a failed signature passes the CP code on, else a code of its own', () async {
      signError = ApiException(404, 'ARTIFACT_NOT_FOUND');
      expect((await ask({'v': 1, 'id': 's1', 't': 'sign', 'path': 'index.html'}))!['code'], 'ARTIFACT_NOT_FOUND');
      signError = ApiException(500, 'bad code with spaces');
      expect((await ask({'v': 1, 'id': 's2', 't': 'sign', 'path': 'index.html'}))!['code'], 'sign-failed');
      signError = StateError('offline');
      expect((await ask({'v': 1, 'id': 's3', 't': 'sign', 'path': 'index.html'}))!['code'], 'sign-failed');
    });

    test('another contract version is told so; malformed messages get nothing', () async {
      expect(await ask({'v': 2, 'id': 'h1', 't': 'hello'}), {'v': 1, 'id': 'h1', 't': 'error', 'code': 'unsupported-version'});
      expect(await ask({'v': 2, 't': 'hello'}), isNull);
      expect(await bridge.handle('not json'), isNull);
      expect(await bridge.handle('[1,2]'), isNull);
      expect(await ask({'v': 1, 't': 'hello'}), isNull);
      expect(await ask({'v': 1, 'id': 'x' * 65, 't': 'hello'}), isNull);
      expect(await bridge.handle('"${'x' * (maxHostMessage + 1)}"'), isNull);
      expect(bridge.helloSeen, isFalse);
    });

    test('unknown requests and fields are ignored within v1', () async {
      expect(await ask({'v': 1, 'id': 'q1', 't': 'something-new'}), isNull);
      expect((await ask({'v': 1, 'id': 'h1', 't': 'hello', 'more': true}))!['t'], 'open');
      expect(events, isEmpty);
    });

    test('events reach the viewer and get no answer', () async {
      expect(await ask({'v': 1, 't': 'path', 'path': '/pricing.html?x=1'}), isNull);
      await ask({'v': 1, 't': 'path', 'path': null});
      await ask({'v': 1, 't': 'viewer', 'state': 'ready'});
      await ask({'v': 1, 't': 'fallback', 'reason': 'no-service-worker'});
      await ask({'v': 1, 't': 'rendered'});
      await ask({'v': 1, 't': 'failed', 'message': 'entry missing'});
      expect(events.map((e) => e.runtimeType), [
        HostPathEvent,
        HostPathEvent,
        HostViewerEvent,
        HostFallbackEvent,
        HostRenderedEvent,
        HostFailedEvent,
      ]);
      expect((events[0] as HostPathEvent).path, '/pricing.html?x=1');
      expect((events[1] as HostPathEvent).path, isNull);
      expect((events[2] as HostViewerEvent).ready, isTrue);
      expect((events[3] as HostFallbackEvent).reason, HostFallbackReason.noServiceWorker);
    });

    test('malformed events and reasons added later are dropped', () async {
      await ask({'v': 1, 't': 'path', 'path': '//evil.example.test/'});
      await ask({'v': 1, 't': 'path', 'path': '/__ac/shim'});
      await ask({'v': 1, 't': 'path', 'path': 'relative'});
      await ask({'v': 1, 't': 'viewer', 'state': 'maybe'});
      await ask({'v': 1, 't': 'fallback', 'reason': 'a-reason-from-later'});
      await ask({'v': 1, 't': 'fallback'});
      expect(events, isEmpty);
    });

    test('a path the page could not take back is not sent', () {
      final o = HostOpen(
          artifactId: id, title: '', revision: _revision(), formFactor: 'desktop', lang: 'bad tag', dark: false, path: 'x');
      final m = o.toMessage('h1');
      expect(m['path'], isNull);
      expect(m['lang'], 'en');
      // An empty title is not one the page takes: the entry's name stands in.
      expect(m['title'], 'index.html');
      expect(m['formFactor'], 'desktop');
    });
  });

  test('which fallbacks leave only the entry page', () {
    expect(HostFallbackReason.of('no-service-worker').entryOnly, isTrue);
    expect(HostFallbackReason.of('registration-failed').entryOnly, isTrue);
    expect(HostFallbackReason.of('timeout').entryOnly, isTrue);
    expect(HostFallbackReason.of('no-content-domain').entryOnly, isTrue);
    expect(HostFallbackReason.of('too-large').entryOnly, isFalse);
    expect(HostFallbackReason.of('no-preview').entryOnly, isFalse);
    expect(HostFallbackReason.of('preview-failed').entryOnly, isFalse);
    expect(HostFallbackReason.of('whatever'), HostFallbackReason.unknown);
  });

  test('the last site page is kept per revision', () {
    HostPaths.clear();
    HostPaths.set(id, 4, '/a.html');
    expect(HostPaths.of(id, 4), '/a.html');
    expect(HostPaths.of(id, 3), isNull);
    HostPaths.clear();
    expect(HostPaths.of(id, 4), isNull);
  });
}
