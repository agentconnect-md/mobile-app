import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/computers.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/computer/operator.dart';
import 'package:agentconnect/core/computer/viewer_protocol.dart';
import 'package:agentconnect/core/computer/viewer_session.dart';
import 'package:crypto/crypto.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

const _cid = '00000000-0000-4000-8000-000000000001';

Map<String, dynamic> _vector(String name) =>
    jsonDecode(File('test/vectors/computer-viewer/$name').readAsStringSync()) as Map<String, dynamic>;

ViewerGrant _grant({String token = 't1', List<String> relays = const ['https://r1.example.test'], int ms = 120000}) =>
    ViewerGrant(token: token, expiresInMs: ms, mode: 'view', relays: relays);

ViewerResponse _json(int status, Object body) => ViewerResponse(status, Uint8List.fromList(utf8.encode(jsonEncode(body))));

/// A scripted desktop behind relays: answers by path, and records each request's URL and token.
class _Desktop {
  final calls = <(Uri, String)>[];
  ViewerResponse? Function(Uri url, String token)? onCall;
  Map<String, dynamic> status = {'mode': 'view', 'inControl': false, 'status': 'online', 'paused': null, 'lease': null};
  Object? browser = {'available': true, 'running': true, 'pages': [], 'frontPageId': null, 'dialog': null};
  Uint8List frame = Uint8List.fromList(List.filled(1000, 7));

  Future<ViewerResponse> call(Uri url, String token) async {
    calls.add((url, token));
    final scripted = onCall?.call(url, token);
    if (scripted != null) return scripted;
    final path = url.path;
    if (path.endsWith('/status')) return _json(200, status);
    if (path.endsWith('/browser/frame')) return ViewerResponse(200, Uint8List.fromList([1, 2, 3]));
    if (path.endsWith('/browser')) return browser == null ? _json(404, {'error': 'not found'}) : _json(200, browser!);
    if (path.endsWith('/frame')) return ViewerResponse(200, frame);
    return _json(404, {'error': 'not found'});
  }

  int count(String suffix) => calls.where((c) => c.$1.path.endsWith(suffix)).length;
}

void main() {
  group('shared vectors', () {
    test('match the sha256 recorded in SOURCE.json', () {
      final source = _vector('SOURCE.json');
      final files = (source['files'] as Map).cast<String, String>();
      expect(files.keys, containsAll(['relay-base.json', 'renewal.json']));
      for (final e in files.entries) {
        final bytes = File('test/vectors/computer-viewer/${e.key}').readAsBytesSync();
        expect(sha256.convert(bytes).toString(), e.value, reason: e.key);
      }
    });

    test('relay-base.json', () {
      for (final c in (_vector('relay-base.json')['cases'] as List).cast<Map<String, dynamic>>()) {
        expect(computerViewerBase(c['relayUrl'] as String, c['computerId'] as String, c['desktop'] as String?), c['base'],
            reason: c['name'] as String);
      }
    });

    test('renewal.json', () {
      final v = _vector('renewal.json');
      expect(viewerRenewRetryMs, v['retryMs']);
      for (final d in (v['delays'] as List).cast<Map<String, dynamic>>()) {
        expect(viewerRenewalDelayMs(d['expiresInMs'] as num), d['delayMs'], reason: '$d');
      }
      for (final f in (v['failures'] as List).cast<Map<String, dynamic>>()) {
        expect(viewerRenewalFailure(f['status'] as int?).name, f['outcome'], reason: '$f');
      }
    });
  });

  group('models', () {
    test('an agent reads its computers and managed mode', () {
      final a = Agent.fromJson({
        'id': 'a1',
        'name': 'agent',
        'computerUse': {
          'enabled': true,
          'computers': ['c1', 'c2'],
          'managed': {'mode': 'per-agent'}
        }
      });
      expect(a.computers?.computerIds, ['c1', 'c2']);
      expect(a.computers?.managed, isTrue);
      expect(Agent.fromJson({'id': 'a2', 'name': 'b', 'computerUse': null}).computers, isNull);
      expect(Agent.fromJson({'id': 'a3', 'name': 'c', 'computerUse': {'computers': []}}).computers, isNull);
    });

    test('a Computer, its desktops and lease, and an agent’s pool computers', () {
      final c = Computer.fromJson({
        'id': 'c1',
        'name': 'ubuntu-desk',
        'status': 'busy',
        'kind': 'managed',
        'allocation': 'per-agent',
        'ownerAgentId': 'a1',
        'lease': {'sessionId': 's1', 'agentId': 'a1', 'agentName': 'Builder', 'acquiredAt': '2026-12-07T00:00:00Z'},
        'desktops': [
          {'id': 'd1', 'agentId': 'a2', 'status': 'online', 'lease': null, 'waiting': []}
        ],
        'stoppedAt': null,
      })!;
      expect(c.lease?.agentName, 'Builder');
      expect(c.desktopOf('a2')?.id, 'd1');
      expect(c.watchable, isTrue);
      final eph = Computer.fromJson(
          {'id': 'c2', 'name': 'e', 'status': 'online', 'allocation': 'ephemeral', 'ownerAgentId': 'a1', 'poolSessionId': 's9'})!;
      final other = Computer.fromJson({'id': 'c3', 'name': 'x', 'status': 'online', 'allocation': 'per-agent', 'ownerAgentId': 'a2'})!;
      expect(Computer.managedOf([c, eph, other], 'a1', 's9').map((c) => c.id), ['c1', 'c2']);
      expect(Computer.managedOf([c, eph, other], 'a1', 's1').map((c) => c.id), ['c1']);
    });

    test('a grant never prints its token', () {
      final g = ViewerGrant.fromJson({
        'token': 'secret-token',
        'expiresAt': '2026-12-07T00:02:00Z',
        'expiresInMs': 120000,
        'mode': 'view',
        'relays': ['https://r1.example.test'],
        'iceServers': [],
        'stunUrls': [],
        'directMedia': false
      });
      expect(g.directMedia, isFalse);
      expect('$g', isNot(contains('secret')));
    });
  });

  group('session', () {
    test('starts with a grant, polls status every 2 s and frames at its rate, and stops cleanly', () {
      fakeAsync((async) {
        final desk = _Desktop();
        final s = ComputerViewerSession(
            grant: () async => _grant(), computerId: _cid, transport: desk.call, frameInterval: const Duration(seconds: 5));
        s.start();
        async.elapse(Duration.zero);
        expect(s.state.value.phase, ViewerPhase.live);
        expect(s.state.value.frame?.length, 1000);
        expect(s.state.value.frameSurface, ViewerSurface.desktop);
        expect(desk.calls.first.$1.toString(), 'https://r1.example.test/cr/computers/$_cid/view/api/status');
        expect(desk.calls.every((c) => c.$2 == 't1'), isTrue);
        async.elapse(const Duration(seconds: 10));
        expect(desk.count('/status'), 6);
        expect(desk.count('/frame') - desk.count('/browser/frame'), 3);
        s.stop();
        final before = desk.calls.length;
        async.elapse(const Duration(seconds: 30));
        expect(desk.calls.length, before);
        expect(s.state.value.frame, isNull);
      });
    });

    test('watches an agent desktop under /d/<id>', () {
      fakeAsync((async) {
        final desk = _Desktop();
        ComputerViewerSession(grant: () async => _grant(), computerId: _cid, desktop: 'd1', transport: desk.call).start();
        async.elapse(Duration.zero);
        expect(desk.calls.first.$1.path, '/cr/computers/$_cid/view/api/d/d1/status');
      });
    });

    test('pauses frames off screen and resumes at once', () {
      fakeAsync((async) {
        final desk = _Desktop();
        final s = ComputerViewerSession(grant: () async => _grant(), computerId: _cid, transport: desk.call);
        s.start();
        async.elapse(Duration.zero);
        s.framesPaused = true;
        final frames = desk.count('/frame');
        async.elapse(const Duration(seconds: 20));
        expect(desk.count('/frame'), frames);
        s.framesPaused = false;
        async.elapse(Duration.zero);
        expect(desk.count('/frame'), frames + 1);
      });
    });

    test('shows the browser’s front tab, and pulls nothing without one', () {
      fakeAsync((async) {
        final desk = _Desktop();
        final s = ComputerViewerSession(
            grant: () async => _grant(), computerId: _cid, transport: desk.call, surface: ViewerSurface.browser);
        s.start();
        async.elapse(Duration.zero);
        async.elapse(const Duration(seconds: 6));
        expect(desk.count('/browser/frame'), 0);
        desk.browser = {
          'available': true,
          'running': true,
          'pages': [
            {'id': 'p1', 'title': 'Docs', 'url': 'https://docs.example.test/a'}
          ],
          'frontPageId': 'p1',
          'dialog': {'type': 'alert', 'message': 'Saved', 'defaultPrompt': ''}
        };
        async.elapse(const Duration(seconds: 6));
        expect(desk.count('/browser/frame'), greaterThan(0));
        final st = s.state.value;
        expect(st.frameSurface, ViewerSurface.browser);
        expect(st.browser?.front?.title, 'Docs');
        expect(st.browser?.dialogMessage, 'Saved');
      });
    });

    test('a desktop without the Browser view is remembered and not asked again', () {
      fakeAsync((async) {
        final desk = _Desktop()..browser = null;
        final s = ComputerViewerSession(grant: () async => _grant(), computerId: _cid, transport: desk.call);
        s.start();
        async.elapse(Duration.zero);
        async.elapse(const Duration(seconds: 10));
        expect(s.state.value.browserMissing, isTrue);
        expect(desk.count('/browser'), 1);
      });
    });

    test('moves to the next relay when the desktop is not attached to the first', () {
      fakeAsync((async) {
        final desk = _Desktop()
          ..onCall = (url, _) => url.host == 'r1.example.test'
              ? _json(503, {'error': 'computer_not_attached'})
              : null;
        final s = ComputerViewerSession(
            grant: () async => _grant(relays: ['https://r1.example.test', 'wss://r2.example.test/rd/ws']),
            computerId: _cid,
            transport: desk.call);
        s.start();
        async.elapse(Duration.zero);
        expect(s.state.value.phase, ViewerPhase.live);
        expect(desk.calls[1].$1.toString(), 'https://r2.example.test/cr/computers/$_cid/view/api/status');
        final n = desk.calls.where((c) => c.$1.host == 'r1.example.test').length;
        async.elapse(const Duration(seconds: 4));
        // Once a relay answers, it is asked first.
        expect(desk.calls.where((c) => c.$1.host == 'r1.example.test').length, n);
      });
    });

    test('renews at half the grant’s lifetime, and on a 401 renews once and retries with the new token', () {
      fakeAsync((async) {
        var minted = 0;
        final desk = _Desktop()..onCall = (url, token) => token == 't1' && minted > 1 ? _json(401, {'error': 'unauthorized'}) : null;
        final s = ComputerViewerSession(
            grant: () async => _grant(token: 't${++minted}', ms: 120000), computerId: _cid, transport: desk.call);
        s.start();
        async.elapse(Duration.zero);
        expect(minted, 1);
        async.elapse(const Duration(seconds: 59));
        expect(minted, 1);
        async.elapse(const Duration(seconds: 2));
        expect(minted, 2);
        expect(desk.calls.last.$2, 't2');
        expect(s.state.value.phase, ViewerPhase.live);
      });
    });

    test('ends when renewal is refused (removed, revoked, offline) or the device was signed out', () {
      for (final (status, kind) in [
        (403, ViewerErrorKind.notAllowed),
        (409, ViewerErrorKind.offline),
        (401, ViewerErrorKind.signedOut),
      ]) {
        fakeAsync((async) {
          var minted = 0;
          final desk = _Desktop();
          final s = ComputerViewerSession(
              grant: () async {
                if (++minted > 1) throw ApiException(status);
                return _grant();
              },
              computerId: _cid,
              transport: desk.call);
          s.start();
          async.elapse(Duration.zero);
          async.elapse(const Duration(seconds: 61));
          expect(s.state.value.phase, ViewerPhase.ended, reason: '$status');
          expect(s.state.value.error?.kind, kind, reason: '$status');
          expect(s.state.value.frame, isNull);
          final n = desk.calls.length;
          async.elapse(const Duration(seconds: 30));
          expect(desk.calls.length, n);
        });
      }
    });

    test('retries a renewal that failed for another reason after 10 s', () {
      fakeAsync((async) {
        var minted = 0;
        final s = ComputerViewerSession(
            grant: () async {
              minted++;
              if (minted == 2) throw ApiException(500);
              return _grant(token: 't$minted');
            },
            computerId: _cid,
            transport: _Desktop().call);
        s.start();
        async.elapse(const Duration(seconds: 61));
        expect(minted, 2);
        expect(s.state.value.phase, ViewerPhase.live);
        async.elapse(const Duration(seconds: 10));
        expect(minted, 3);
      });
    });

    test('a grant that lands after the session was disposed is dropped, refused or not', () {
      fakeAsync((async) {
        for (final refuse in [false, true]) {
          final pending = Completer<ViewerGrant>();
          final desk = _Desktop();
          final s = ComputerViewerSession(grant: () => pending.future, computerId: _cid, transport: desk.call);
          Object? failure;
          s.start().catchError((Object e) => failure = e);
          s.dispose();
          refuse ? pending.completeError(ApiException(403)) : pending.complete(_grant());
          async.elapse(const Duration(seconds: 10));
          expect(failure, isNull, reason: 'refuse=$refuse');
          expect(desk.calls, isEmpty, reason: 'refuse=$refuse');
        }
      });
    });

    test('a refused start says why', () {
      fakeAsync((async) {
        final s = ComputerViewerSession(
            grant: () async => throw ApiException(403), computerId: _cid, transport: _Desktop().call);
        s.start();
        async.elapse(Duration.zero);
        expect(s.state.value.phase, ViewerPhase.ended);
        expect(s.state.value.error?.kind, ViewerErrorKind.notAllowed);
      });
    });
  });

  group('operator', () {
    final agents = {'a1': 'Builder'};
    final members = {'u2': 'Dana'};
    ViewerStatus st(Map<String, dynamic> m) => ViewerStatus.fromJson(m);

    test('names the agent holding the lease, a member who took over, the local user, or nobody', () {
      expect(resolveOperator(status: st({'lease': {'holder': 'a1/s1'}}), agentNames: agents),
          const ComputerOperator(OperatorKind.agent, 'Builder'));
      expect(resolveOperator(status: st({'lease': {'holder': 'a9/s1'}})), const ComputerOperator(OperatorKind.agent));
      expect(
          resolveOperator(
              status: st({
                'paused': {'reason': 'remote takeover by console:u2', 'by': 'console:u2'}
              }),
              memberNames: members),
          const ComputerOperator(OperatorKind.member, 'Dana'));
      expect(resolveOperator(status: st({'paused': {'reason': 'paused locally'}})), const ComputerOperator(OperatorKind.local));
      expect(resolveOperator(status: st({})), const ComputerOperator(OperatorKind.idle));
    });

    test('the member’s own takeover on another device reads as theirs', () {
      expect(resolveOperator(status: st({'inControl': true})), const ComputerOperator(OperatorKind.youElsewhere));
      expect(resolveOperator(status: st({'paused': {'by': 'console:u1'}}), selfUserId: 'u1'),
          const ComputerOperator(OperatorKind.youElsewhere));
    });

    test('without a live status, reads the Computer row; a console Stop names who stopped it', () {
      final stopped = Computer.fromJson(
          {'id': 'c', 'name': 'n', 'status': 'paused', 'stoppedAt': '2026-12-07T00:00:00Z', 'stoppedByUserId': 'u2'});
      expect(resolveOperator(computer: stopped, memberNames: members), const ComputerOperator(OperatorKind.stopped, 'Dana'));
      final leased = Computer.fromJson({
        'id': 'c',
        'name': 'n',
        'status': 'busy',
        'lease': {'sessionId': 's', 'agentId': 'a2', 'agentName': 'Helper'},
        'desktops': [
          {'id': 'd1', 'agentId': 'a1', 'status': 'online', 'lease': {'sessionId': 's', 'agentId': 'a1'}}
        ]
      });
      expect(resolveOperator(computer: leased), const ComputerOperator(OperatorKind.agent, 'Helper'));
      expect(resolveOperator(computer: leased, desktop: 'd1', agentNames: agents),
          const ComputerOperator(OperatorKind.agent, 'Builder'));
      expect(resolveOperator(computer: Computer.fromJson({'id': 'c', 'name': 'n', 'status': 'human_in_control'})),
          const ComputerOperator(OperatorKind.member));
    });
  });
}
