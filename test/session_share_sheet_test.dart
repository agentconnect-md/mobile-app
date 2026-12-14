import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/features/sessions/share_sheet.dart';
import 'package:agentconnect/l10n/app_localizations_en.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'artifact_fakes.dart';

// The session share sheet's audience against agentconnect's `sharedWith` / `ownerUserId` (#4743, #4746) and
// `scheduleAudience`, as the console's Share dialog shows them (issue #111).

final _l = AppLocalizationsEn();

/// The session routes the sheet reads and writes, answered from [detail]; the signed-in user is `me`.
class _SessionApi extends FakeArtifactApi {
  _SessionApi(this.detail, this.additionalMembers, this.serviceAccounts, this.membersError, this.accountsError);
  Map<String, Object?> detail;
  final List<Map<String, String>> additionalMembers;
  final List<Map<String, String>> serviceAccounts;
  final int? membersError;
  final int? accountsError;
  final writes = <Object?>[];
  int memberReads = 0;

  @override
  Future<dynamic> request(String method, String path, {Map<String, Object?>? query, Object? body}) async {
    if (path == '/orgs') {
      return [
        {'id': 'org', 'name': 'Org', 'slug': 'org', 'role': 'member'},
      ];
    }
    if (method == 'GET' && path == '/orgs/org/members/service-accounts') {
      memberReads++;
      if (accountsError != null) throw ApiException(accountsError!);
      return serviceAccounts;
    }
    if (method == 'GET' && path == '/orgs/org/members') {
      memberReads++;
      if (membersError != null) throw ApiException(membersError!);
      return [
        {'userId': 'me', 'name': 'Me', 'email': 'me@example.test'},
        {'userId': 'u-1', 'name': 'Dana', 'email': 'dana@example.test'},
        {'userId': 'u-2', 'name': 'Ben', 'email': 'ben@example.test'},
        ...additionalMembers,
      ];
    }
    if (path == '/orgs/org/sessions/s-1' && method == 'GET') return detail;
    if (path == '/orgs/org/sessions/s-1/visibility' && method == 'PUT') {
      writes.add(body);
      final next = (body as Map)['visibility'];
      detail = {...detail, 'visibility': next};
      return {'id': 's-1', 'visibility': next, 'sharedWith': detail['sharedWith'] ?? const [], 'state': 'applied'};
    }
    return super.request(method, path, query: query, body: body);
  }
}

Future<_SessionApi> _open(
  WidgetTester tester,
  Map<String, Object?> detail, {
  Size size = const Size(430, 1400),
  List<Map<String, String>> additionalMembers = const [],
  List<Map<String, String>> serviceAccounts = const [],
  int? membersError,
  int? accountsError,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = _SessionApi(detail, additionalMembers, serviceAccounts, membersError, accountsError);
  final app = FakeArtifactApp(api, consoleOrigin: 'https://console.example.test');
  final row = SessionRow.fromJson({'sessionId': 's-1', 'agentId': 'a-1', 'title': 'Plan'});
  await tester.pumpWidget(wrapArtifactApp(
    app,
    Scaffold(
      body: Builder(
        builder: (c) => TextButton(
          onPressed: () => showShareSession(c, session: row, title: 'Plan'),
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  // A pending change keeps its spinner running after the sheet opens.
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  return api;
}

void main() {
  test('session access reads the members it is shared with, its owner and a schedule audience', () {
    final a = SessionAccess.fromJson({
      'visibility': 'private',
      'canChangeVisibility': true,
      'sharedWith': ['u-1', 'u-2'],
      'ownerUserId': 'me',
    });
    expect(a.sharedWith, ['u-1', 'u-2']);
    expect(a.sharedWithMembers, isTrue);
    expect(a.ownerUserId, 'me');
    // The visibility write's answer carries the list; one without it keeps what the detail said.
    expect(a.changed(SessionAccess.fromJson({'visibility': 'org', 'sharedWith': ['u-1']})).sharedWith, ['u-1']);
    expect(a.changed(SessionAccess.fromJson({'visibility': 'org'})).sharedWith, ['u-1', 'u-2']);
    expect(a.changed(SessionAccess.fromJson({'visibility': 'org'})).ownerUserId, 'me');

    // An older server sends neither.
    final old = SessionAccess.fromJson({'visibility': 'private'});
    expect(old.sharedWith, isNull);
    expect(old.sharedWithMembers, isFalse);
    expect(old.ownerUserId, isNull);
    expect(SessionAccess.fromJson({'sharedWith': []}).sharedWithMembers, isFalse);

    // A scheduled run: a schedule set to everyone reads as `org`, as the console shows it.
    expect(SessionAccess.fromJson({'visibility': 'schedule', 'scheduleAudience': 'everyone'}).effective, 'org');
    final selected = SessionAccess.fromJson({'visibility': 'schedule', 'scheduleAudience': 'selected'});
    expect(selected.effective, 'schedule');
    expect(selected.scheduleAudience, 'selected');
    expect(SessionAccess.fromJson({'visibility': 'schedule'}).effective, 'schedule');
  });

  testWidgets('an older server: a private session reads "Only you", and making it private says so as before',
      (tester) async {
    final api = await _open(tester, {'visibility': 'org', 'canChangeVisibility': true});
    expect(find.text(_l.visibilityPrivateBody), findsOneWidget);
    expect(find.text(_l.sessionSharePeople), findsNothing);
    expect(api.memberReads, 0);

    await tester.tap(find.text(_l.visibilityPrivate));
    await tester.pumpAndSettle();
    expect(find.text(_l.makePrivateManagedMemory), findsOneWidget);
    await tester.tap(find.text(_l.makePrivate).last);
    await tester.pumpAndSettle();
    expect(api.writes, [
      {'visibility': 'private'},
    ]);
    expect(find.text(_l.visibilityPrivateBody), findsOneWidget);
  });

  testWidgets('the owner of a private session shared with members sees who has access', (tester) async {
    await _open(tester, {
      'visibility': 'private',
      'canChangeVisibility': true,
      'sharedWith': ['u-1', 'u-2'],
      'ownerUserId': 'me',
    });
    expect(find.text(_l.visibilityPrivateBody), findsNothing);
    expect(find.text(_l.visibilityPrivateSharedOwnerBody(2)), findsOneWidget);
    expect(find.text(_l.sessionSharePeople), findsOneWidget);
    expect(find.text(_l.sessionShareYou('Me')), findsOneWidget);
    expect(find.text(_l.sessionShareOwner), findsOneWidget);
    expect(find.text('Dana'), findsOneWidget);
    expect(find.text('Ben'), findsOneWidget);
  });

  testWidgets('a service account owner and listed members are named once, without exposing other accounts',
      (tester) async {
    final api = await _open(
      tester,
      {
        'visibility': 'private',
        'visibilityState': 'pending',
        'ownerUserId': 'bot',
        'sharedWith': ['me', 'job', 'job', 'bot', 'u-1', 'unknown', 'empty'],
      },
      additionalMembers: [
        {'userId': 'bot', 'name': 'Duplicate'},
      ],
      serviceAccounts: [
        {'userId': 'bot', 'name': 'Deploy', 'email': 'deploy@example.test'},
        {'userId': 'job', 'name': '  ', 'email': 'job@example.test'},
        {'userId': 'empty', 'name': '', 'email': ' '},
        {'userId': 'other', 'name': 'Unlisted'},
      ],
    );
    expect(api.memberReads, 2);
    expect(api.paths, isNot(contains('/orgs/org/service-accounts')));
    expect(find.text(_l.visibilityWaiting), findsOneWidget);
    expect(find.text('Deploy'), findsOneWidget);
    expect(find.text('deploy@example.test'), findsOneWidget);
    expect(find.text(_l.sessionShareOwner), findsOneWidget);
    expect(find.text(_l.sessionShareYou('Me')), findsOneWidget);
    expect(find.text('Dana'), findsOneWidget);
    expect(find.text('job@example.test'), findsOneWidget);
    expect(find.text(_l.sessionShareServiceAccount), findsNWidgets(2));
    for (final hidden in ['unknown', 'empty', 'Duplicate', 'Unlisted', 'Ben']) {
      expect(find.text(hidden), findsNothing);
    }
  });

  testWidgets('an older server without the service account route still names people and counts unknown members',
      (tester) async {
    await _open(tester, {
      'visibility': 'private',
      'ownerUserId': 'me',
      'sharedWith': ['u-1', 'bot'],
    }, accountsError: 404);
    expect(find.text(_l.visibilityPrivateSharedOwnerBody(2)), findsOneWidget);
    expect(find.text(_l.sessionShareYou('Me')), findsOneWidget);
    expect(find.text('Dana'), findsOneWidget);
    expect(find.text('bot'), findsNothing);
    expect(find.text(_l.sessionShareServiceAccount), findsNothing);
  });

  testWidgets('a service-only list still resolves when the people lookup fails', (tester) async {
    await _open(tester, {
      'visibility': 'private',
      'ownerUserId': 'bot',
      'sharedWith': ['job'],
    }, membersError: 503, serviceAccounts: [
      {'userId': 'bot', 'name': 'Deploy'},
      {'userId': 'job', 'name': 'Nightly'},
    ]);
    expect(find.text('Deploy'), findsOneWidget);
    expect(find.text('Nightly'), findsOneWidget);
    expect(find.text(_l.sessionShareServiceAccount), findsNWidgets(2));
    expect(find.text(_l.sessionShareOwner), findsOneWidget);
  });

  testWidgets('if both directories fail, the audience and link actions remain available', (tester) async {
    await _open(tester, {
      'visibility': 'private',
      'ownerUserId': 'me',
      'sharedWith': ['bot'],
    }, membersError: 503, accountsError: 404);
    expect(find.text(_l.visibilityPrivateSharedOwnerBody(1)), findsOneWidget);
    expect(find.text(_l.sessionSharePeople), findsNothing);
    expect(find.text(_l.copyLink).hitTestable(), findsOneWidget);
    expect(find.text(_l.shareVia).hitTestable(), findsOneWidget);
  });

  testWidgets('a service account owner fits at larger text sizes on a narrow phone', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.65;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const name = 'A service account with a long display name';
    await _open(tester, {
      'visibility': 'private',
      'ownerUserId': 'bot',
      'sharedWith': ['me'],
    }, size: const Size(375, 667), serviceAccounts: [
      {'userId': 'bot', 'name': name, 'email': 'long-service-account-name@example.test'},
    ]);
    expect(find.text(name), findsOneWidget);
    expect(find.text(_l.sessionShareOwner), findsOneWidget);
    expect(find.text(_l.sessionShareServiceAccount), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (platform, size) in [
    (TargetPlatform.iOS, const Size(375, 667)),
    (TargetPlatform.macOS, const Size(760, 520)),
    (TargetPlatform.macOS, const Size(1440, 900)),
  ]) {
    testWidgets('$platform $size: a long mixed list leaves sharing actions reachable by scrolling', (tester) async {
      final members = [
        for (var i = 1; i <= 20; i++)
          {'userId': 'member-$i', 'name': 'Member $i', 'email': 'member-$i@example.test'},
      ];
      debugDefaultTargetPlatformOverride = platform;
      try {
        await _open(
          tester,
          {
            'visibility': 'private',
            'canChangeVisibility': true,
            'sharedWith': [for (final member in members) member['userId']],
            'ownerUserId': 'me',
          },
          size: size,
          additionalMembers: members.take(10).toList(),
          serviceAccounts: members.skip(10).toList(),
        );

        final copy = find.text(_l.copyLink).hitTestable();
        final share = find.text(_l.shareVia).hitTestable();
        expect(tester.takeException(), isNull);
        expect(find.text('Member 1').hitTestable(), findsOneWidget);
        expect(copy, findsNothing);

        final scrollView = find.byType(SingleChildScrollView);
        for (var i = 0; i < 12 && share.evaluate().isEmpty; i++) {
          await tester.drag(scrollView, const Offset(0, -220));
          await tester.pumpAndSettle();
        }
        expect(find.text('Member 20').hitTestable(), findsOneWidget);
        expect(find.text(_l.sessionShareServiceAccount).hitTestable(), findsWidgets);
        expect(copy, findsOneWidget);
        expect(share, findsOneWidget);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  testWidgets('a listed member reads the private session as shared, not "Only you"', (tester) async {
    await _open(tester, {
      'visibility': 'private',
      'canChangeVisibility': false,
      'sharedWith': ['me', 'u-2'],
      'ownerUserId': 'u-1',
    });
    expect(find.text(_l.visibilityPrivateBody), findsNothing);
    expect(find.text(_l.visibilityPrivateSharedBody), findsOneWidget);
    // Only the audience that holds, read-only.
    expect(find.text(_l.visibilityEveryone), findsNothing);
    expect(find.text('Dana'), findsOneWidget);
    expect(find.text(_l.sessionShareOwner), findsOneWidget);
    expect(find.text(_l.sessionShareYou('Me')), findsOneWidget);
  });

  testWidgets('making a session private keeps its listed members, and the write sends no list', (tester) async {
    final api = await _open(tester, {
      'visibility': 'org',
      'canChangeVisibility': true,
      'sharedWith': ['u-1', 'bot'],
      'ownerUserId': 'me',
    }, serviceAccounts: [
      {'userId': 'bot', 'name': 'Deploy'},
    ]);
    // While everyone can see it, nobody is listed.
    expect(find.text(_l.sessionSharePeople), findsNothing);
    await tester.tap(find.text(_l.visibilityPrivate));
    await tester.pumpAndSettle();
    expect(find.text(_l.makePrivateManagedMemoryShared), findsOneWidget);
    expect(find.text(_l.makePrivateManagedMemory), findsNothing);
    await tester.tap(find.text(_l.makePrivate).last);
    await tester.pumpAndSettle();
    expect(api.writes, [
      {'visibility': 'private'},
    ]);
    expect(find.text(_l.visibilityPrivateSharedOwnerBody(2)), findsOneWidget);
    expect(find.text('Dana'), findsOneWidget);
    expect(find.text('Deploy'), findsOneWidget);
  });

  testWidgets('a scheduled run names its audience', (tester) async {
    await _open(tester, {'visibility': 'schedule', 'scheduleAudience': 'selected'});
    expect(find.text(_l.whoCanSee), findsOneWidget);
    expect(find.text(_l.visibilitySchedule), findsOneWidget);
    expect(find.text(_l.visibilityScheduleBody), findsOneWidget);
  });

  testWidgets('a scheduled run with no schedule left is organization owners\'', (tester) async {
    await _open(tester, {'visibility': 'schedule', 'scheduleAudience': 'owners'});
    expect(find.text(_l.visibilityOwners), findsOneWidget);
    expect(find.text(_l.visibilityOwnersBody), findsOneWidget);
  });

  testWidgets('a scheduled run its schedule shows to everyone reads as Everyone', (tester) async {
    await _open(tester, {'visibility': 'schedule', 'scheduleAudience': 'everyone'});
    expect(find.text(_l.visibilityEveryone), findsOneWidget);
    expect(find.text(_l.visibilityEveryoneBody), findsOneWidget);
  });
}
