import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/artifacts.dart';
import 'package:agentconnect/core/artifacts/cache.dart';
import 'package:agentconnect/features/artifacts/artifact_manage.dart';
import 'package:agentconnect/features/artifacts/artifact_share_panel.dart';
import 'package:agentconnect/features/artifacts/artifact_share_sheet.dart';
import 'package:agentconnect/features/artifacts/artifact_viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'artifact_fakes.dart';
import 'artifact_folders_test.dart' show folderJson;
import 'artifact_share_test.dart' show shareJson;
import 'artifact_sharing_test.dart' show memberEntry, sharedArtifactJson, sharingFields;
import 'artifacts_test.dart' show artifactJson, id;

// The share panel on the sharing model (agentconnect#4747 phase 4), against the console's dialog (#4756).

/// The artifact routes plus sharing: `getArtifact` from [artifact], the links, the members, and the four writes,
/// each answered from [answers] in turn (null: 204), else the artifact as it is.
class _PanelApi extends FakeArtifactApi {
  Map<String, Object?> current = sharedArtifactJson();
  List<Map<String, Object?>> shares = [];

  /// `getArtifactFolder` by id; a folder not here answers 404, as a CP without folders does.
  Map<String, Map<String, Object?>> folders = {};
  final answers = <Object?>[];
  final calls = <List<Object?>>[];

  List<List<Object?>> get writes => [
        for (final c in calls)
          if (c[0] != 'GET') c,
      ];

  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async {
    calls.add([method, path, query, body]);
    final base = '/orgs/org/artifacts/$id';
    if (path == '/orgs') {
      return [
        {'id': 'org', 'name': 'Org', 'slug': 'org', 'role': 'member'},
      ];
    }
    if (path == '/orgs/org/members') {
      return [
        {'userId': 'u-1', 'name': 'Dana', 'email': 'dana@example.test'},
        {'userId': 'u-2', 'name': 'Ben', 'email': 'ben@example.test'},
        {'userId': 'u-3', 'name': 'Chloe', 'email': 'chloe@example.test'},
      ];
    }
    if (path.startsWith('/orgs/org/artifact-folders/') && method == 'GET') {
      final folder = folders[path.split('/').last];
      if (folder == null) throw ApiException(404, 'NOT_FOUND');
      return folder;
    }
    if (path == '$base/shares' && method == 'GET') return {'shares': shares};
    if (path == base && method == 'GET') return current;
    if (method == 'DELETE' && path.startsWith('$base/shares/')) return null;
    if (method != 'GET' && const ['access', 'general-access', 'transfer'].any((r) => path == '$base/$r')) {
      if (answers.isNotEmpty) {
        final next = answers.removeAt(0);
        if (next is ApiException) throw next;
        if (next == null) return null;
        current = next as Map<String, Object?>;
      }
      return current;
    }
    return super.request(method, path, query: query, body: body);
  }
}

class _App extends FakeArtifactApp {
  _App(super.client, {this.writable = true}) : super(consoleOrigin: 'https://console.example.test');
  final bool writable;
  @override
  bool get canWrite => writable;
}

Map<String, Object?> _shared(Map<String, Object?> fields) => {...artifactJson(), ...fields};

void main() {
  late List<String> clipboard;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ArtifactCache.debugReset();
    ArtifactsAvailability.debugSet('https://example.test/v1', true);
    clipboard = [];
  });

  /// A button that opens the panel, so its result (lost access) can be read.
  Future<(_PanelApi, List<bool>)> panel(WidgetTester tester,
      {Map<String, Object?>? fields,
      List<Map<String, Object?>> shares = const [],
      Map<String, Map<String, Object?>> folders = const {},
      bool writable = true,
      int revision = 3}) async {
    tester.view.physicalSize = const Size(430, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') clipboard.add((call.arguments as Map)['text'] as String);
      return null;
    });
    final api = _PanelApi()
      ..current = _shared(fields ?? sharingFields())
      ..shares = shares
      ..folders = {...folders};
    final results = <bool>[];
    final a = Artifact.fromJson(api.current)!;
    await tester.pumpWidget(wrapArtifactApp(
      _App(api, writable: writable),
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                results.add(await showArtifactShareSheet(context, artifact: a, revision: revision, newest: revision == 3)),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return (api, results);
  }

  Future<void> scrollTo(WidgetTester tester, Finder f) async {
    await tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
  }

  testWidgets('the owner sees the list, general access and Copy link with the console address', (tester) async {
    await panel(tester, fields: sharingFields(entries: [memberEntry('u-2', 'Ben', role: 'editor')]));
    expect(find.byType(ArtifactSharePanel), findsOneWidget);
    expect(find.text('Share “Q4 sales dashboard”'), findsOneWidget);
    expect(find.text('Add people'), findsOneWidget);
    expect(find.text('Dana (you)'), findsOneWidget);
    expect(find.text('Owner'), findsOneWidget);
    expect(find.text('Ben'), findsOneWidget);
    expect(find.text('Editor'), findsOneWidget);
    expect(find.text('Restricted'), findsOneWidget);
    expect(find.text('Only people with access can open it.'), findsOneWidget);
    // No private / organization switch anywhere.
    expect(find.text('Org members'), findsNothing);
    await scrollTo(tester, find.text('Copy link'));
    await tester.tap(find.text('Copy link'));
    await tester.pumpAndSettle();
    expect(clipboard, ['https://console.example.test/org/artifacts/$id']);
  });

  testWidgets('without permissions.share it is read-only', (tester) async {
    final (api, _) = await panel(tester,
        fields: sharingFields(
            role: 'viewer', share: false, transfer: false, delete: false,
            tier: 'organization', tierRole: 'viewer', listed: true, entries: [memberEntry('u-2', 'Ben')]));
    expect(find.text('Only the owner can change who has access.'), findsOneWidget);
    expect(find.text('Add people'), findsNothing);
    expect(find.text('Dana'), findsOneWidget);
    expect(find.text('Everyone in Org'), findsOneWidget);
    expect(find.text('Viewer'), findsNWidgets(2));
    expect(find.byTooltip('Role for Ben'), findsNothing);
    await tester.tap(find.text('Everyone in Org'));
    await tester.pumpAndSettle();
    expect(find.text('Restricted'), findsNothing, reason: 'the tier menu does not open');
    expect(api.writes, isEmpty);
  });

  testWidgets('a view-only sign-in is read-only too, links included', (tester) async {
    await panel(tester, writable: false, revision: 2, shares: [shareJson('r1', kind: 'revision', revision: 1, audience: 'org')]);
    expect(find.text('Add people'), findsNothing);
    expect(find.textContaining('View only.'), findsOneWidget);
    expect(find.text('Revision 1 · Everyone in Org'), findsNothing);
    expect(find.text('Copy'), findsNothing);
    expect(find.text('Reset link'), findsNothing);
    expect(find.text('Turn off'), findsNothing);
    expect(find.text('Make public'), findsNothing);
    expect(find.text('Create link'), findsNothing);
  });

  testWidgets('adds a member as Editor from the search, leaving out who is listed', (tester) async {
    final (api, _) = await panel(tester, fields: sharingFields(conversation: true, entries: [memberEntry('u-3', 'Chloe')]));
    api.answers.add(_shared(sharingFields(entries: [memberEntry('u-3', 'Chloe'), memberEntry('u-2', 'Ben', role: 'editor')])));
    await tester.tap(find.text('Add people'));
    await tester.pumpAndSettle();
    // The owner and Chloe are on the list already: their only rows are the panel's, under the sheet.
    expect(find.text('ben@example.test'), findsOneWidget);
    expect(find.text('dana@example.test'), findsOneWidget);
    expect(find.text('chloe@example.test'), findsNothing);
    expect(find.text('Dana'), findsNothing);
    expect(find.text('Everyone in Org'), findsNothing);
    expect(find.text('Members of the Slack conversation'), findsNothing);
    await tester.enterText(find.byType(TextField), 'ben');
    await tester.pumpAndSettle();
    expect(find.text('Everyone in Org'), findsNothing);
    await tester.tap(find.text('Editor'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ben'));
    await tester.pumpAndSettle();
    expect(api.writes, [
      ['PUT', '/orgs/org/artifacts/$id/access', null, {'principal': {'kind': 'identity', 'identity': 'user:u-2'}, 'role': 'editor'}],
    ]);
    expect(find.text('Ben'), findsOneWidget);
    expect(find.text('Editor'), findsOneWidget);
  });

  testWidgets('a typed chat identity can be added before it is linked', (tester) async {
    final (api, _) = await panel(tester);
    await tester.tap(find.text('Add people'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'slack:T01:U99');
    await tester.pumpAndSettle();
    expect(find.text('Add slack:T01:U99'), findsOneWidget);
    expect(find.text('Takes effect once linked'), findsOneWidget);
    await tester.tap(find.text('Add slack:T01:U99'));
    await tester.pumpAndSettle();
    expect((api.writes.single[3] as Map)['principal'], {'kind': 'identity', 'identity': 'slack:T01:U99'});
    expect((api.writes.single[3] as Map)['role'], 'viewer');
  });

  testWidgets("a refused add says why, in the console's words", (tester) async {
    final (api, _) = await panel(tester);
    api.answers.add(ApiException(400, 'ARTIFACT_ACCESS_PRINCIPAL_INVALID', 'no', {'reason': 'not-a-member'}));
    await tester.tap(find.text('Add people'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ben'));
    await tester.pumpAndSettle();
    expect(find.text('Only members of Org can be added.'), findsOneWidget);
  });

  testWidgets("an entry's menu: role, transfer ownership (confirmed) and remove another person immediately", (tester) async {
    final (api, _) = await panel(tester, fields: sharingFields(entries: [memberEntry('u-2', 'Ben')]));
    await tester.tap(find.byTooltip('Role for Ben'));
    await tester.pumpAndSettle();
    expect(find.text('Transfer ownership'), findsOneWidget);
    expect(find.text('Remove'), findsOneWidget);
    await tester.tap(find.text('Editor').last);
    await tester.pumpAndSettle();
    expect(api.writes.last, ['PUT', '/orgs/org/artifacts/$id/access', null, {'principal': {'kind': 'identity', 'identity': 'user:u-2'}, 'role': 'editor'}]);

    await tester.tap(find.byTooltip('Role for Ben'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Transfer ownership'));
    await tester.pumpAndSettle();
    expect(find.text('Make Ben the owner?'), findsOneWidget);
    expect(find.text('You’ll stay on as an editor.'), findsOneWidget);
    await tester.tap(find.text('Transfer'));
    await tester.pumpAndSettle();
    expect(api.writes.last, ['POST', '/orgs/org/artifacts/$id/transfer', null, {'userId': 'u-2'}]);

    await tester.tap(find.byTooltip('Role for Ben'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Remove Ben?'), findsNothing);
    expect(api.writes.last, ['DELETE', '/orgs/org/artifacts/$id/access', {'key': 'identity:user:u-2'}, null]);
  });

  testWidgets('no Transfer without the right, nor for a group or a chat identity', (tester) async {
    await panel(tester, fields: sharingFields(role: 'editor', transfer: false, entries: [memberEntry('u-2', 'Ben')]));
    await tester.tap(find.byTooltip('Role for Ben'));
    await tester.pumpAndSettle();
    expect(find.text('Transfer ownership'), findsNothing);
  });

  testWidgets('narrowing general access applies immediately', (tester) async {
    final (api, _) = await panel(tester, fields: sharingFields(tier: 'organization', listed: true));
    await tester.tap(find.text('Everyone in Org'));
    await tester.pumpAndSettle();
    api.answers.add(_shared(sharingFields()));
    await tester.tap(find.text('Restricted'));
    await tester.pumpAndSettle();
    expect(find.text('Change general access?'), findsNothing);
    expect(api.writes.single, ['PUT', '/orgs/org/artifacts/$id/general-access', null, {'tier': 'restricted', 'role': 'viewer', 'listed': true}]);
    expect(find.text('Only people with access can open it.'), findsOneWidget);
  });

  testWidgets('Anyone with the link asks once, then Copy link copies the public address', (tester) async {
    final (api, _) = await panel(tester, fields: sharingFields(conversation: true));
    await tester.tap(find.text('Restricted'));
    await tester.pumpAndSettle();
    // The conversation tier is offered on an artifact made in one; the CP names only its platform.
    expect(find.text('Anyone in the Slack conversation'), findsOneWidget);
    await tester.tap(find.text('Anyone with the link'));
    await tester.pumpAndSettle();
    expect(find.text('Share with anyone who has the link?'), findsOneWidget);
    expect(find.text('They won’t need to sign in.'), findsOneWidget);
    expect(api.writes, isEmpty);
    api.answers.add(_shared(sharingFields(tier: 'link', conversation: true)));
    api.shares = [shareJson('lt', audience: 'public')];
    await tester.tap(find.text('Share with anyone'));
    await tester.pumpAndSettle();
    expect(api.writes.single[3], {'tier': 'link', 'role': 'viewer', 'listed': true});
    // The links are read again: the latest link is now on.
    expect(api.calls.where((c) => c[0] == 'GET' && c[1] == '/orgs/org/artifacts/$id/shares'), hasLength(2));
    await scrollTo(tester, find.text('Copy link'));
    await tester.tap(find.text('Copy link'));
    await tester.pumpAndSettle();
    expect(clipboard, ['https://console.example.test/share/tok-lt']);
  });

  for (final (code, text) in const [
    ('ARTIFACT_PUBLIC_BLOCKED', 'The site administrator has turned off public access to this item. '
        'You can still share it with people or your organization.'),
    ('ARTIFACT_PUBLIC_DISABLED', 'Public links are turned off on this site. '
        'You can still share with people or your organization.'),
  ]) {
    testWidgets('$code says who closed public links, and access stays as it was', (tester) async {
      final (api, _) = await panel(tester);
      await tester.tap(find.text('Restricted'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Anyone with the link'));
      await tester.pumpAndSettle();
      api.answers.add(ApiException(403, code, 'no'));
      await tester.tap(find.text('Share with anyone'));
      await tester.pumpAndSettle();
      expect(find.text(text), findsOneWidget);
      expect(find.text('Restricted'), findsOneWidget);
    });
  }

  testWidgets('a refusal scrolls into view in a short window', (tester) async {
    final (api, _) = await panel(tester);
    tester.view.physicalSize = Size(tester.view.physicalSize.width, 420 * tester.view.devicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpAndSettle();
    await scrollTo(tester, find.text('Restricted'));
    await tester.tap(find.text('Restricted'));
    await tester.pumpAndSettle();
    api.answers.add(ApiException(403, 'ARTIFACT_PUBLIC_BLOCKED', 'no'));
    await tester.tap(find.text('Anyone with the link'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share with anyone'));
    await tester.pumpAndSettle();
    expect(find.textContaining('has turned off public access').hitTestable(), findsOneWidget);
  });

  testWidgets('an organization Viewer refused is told of the role, not to sign in again', (tester) async {
    final (api, _) = await panel(tester);
    await tester.tap(find.text('Restricted'));
    await tester.pumpAndSettle();
    api.answers.add(ApiException(403, null, 'viewers are read-only'));
    await tester.tap(find.text('Everyone in Org'));
    await tester.pumpAndSettle();
    expect(find.text('You’re a Viewer in this organization, so you can’t change artifacts.'), findsOneWidget);
    expect(find.textContaining('Sign in again'), findsNothing);
  });

  testWidgets("general access's role menu, and the conversation tier's label", (tester) async {
    final (api, _) = await panel(tester, fields: sharingFields(tier: 'conversation', conversation: true));
    expect(find.text('Anyone in the Slack conversation'), findsOneWidget);
    await tester.tap(find.byTooltip('Role for general access'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Editor').last);
    await tester.pumpAndSettle();
    expect(api.writes.single[3], {'tier': 'conversation', 'role': 'editor', 'listed': true});
  });

  testWidgets('Everyone in the organization has no Listed switch, and its role write re-lists it', (tester) async {
    final (api, _) = await panel(tester, fields: sharingFields(tier: 'organization', listed: false));
    expect(find.text('Everyone in Org'), findsOneWidget);
    expect(find.text('Listed on the Artifacts page'), findsNothing);
    expect(find.byType(Switch), findsNothing);
    await tester.tap(find.byTooltip('Role for general access'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Editor').last);
    await tester.pumpAndSettle();
    expect(api.writes.single, ['PUT', '/orgs/org/artifacts/$id/general-access', null, {'tier': 'organization', 'role': 'editor', 'listed': true}]);
  });

  testWidgets('an editor sees it read-only, even where an older CP still says editors can share', (tester) async {
    final (api, _) = await panel(tester,
        fields: sharingFields(
            role: 'editor', share: false, transfer: false, delete: false, editorsCanShare: true,
            entries: [memberEntry('me', 'Me', role: 'editor'), memberEntry('u-2', 'Ben')]));
    expect(find.text('Only the owner can change who has access.'), findsOneWidget);
    expect(find.text('Add people'), findsNothing);
    expect(find.byTooltip('Role for Me (you)'), findsNothing);
    expect(find.byTooltip('Role for Ben'), findsNothing);
    expect(find.text('Editors can change permissions and share'), findsNothing);
    await tester.tap(find.text('Restricted'));
    await tester.pumpAndSettle();
    expect(find.text('Everyone in Org'), findsNothing, reason: 'the tier menu does not open');
    expect(api.writes, isEmpty);
  });

  testWidgets('the owner has no editors-can-share switch', (tester) async {
    await panel(tester);
    expect(find.text('Add people'), findsOneWidget);
    expect(find.text('Editors can change permissions and share'), findsNothing);
    expect(find.text('Only the owner can change this.'), findsNothing);
  });

  testWidgets('a write answered 204 closes the panel and says the person lost access', (tester) async {
    final (api, results) = await panel(tester, fields: sharingFields(role: 'editor', transfer: false, entries: [memberEntry('me', 'Me', role: 'editor')]));
    api.answers.add(null);
    await tester.tap(find.byTooltip('Role for Me (you)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('You will lose the access this entry gives you, and may no longer be able to open it.'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(find.byType(ArtifactSharePanel), findsNothing);
    expect(results, [true]);
  });

  testWidgets('history shares latest, with revocation only for already live revision links', (tester) async {
    final (api, _) = await panel(tester, revision: 2, shares: [
      shareJson('r2', kind: 'revision', revision: 2, live: false),
      shareJson('r1', kind: 'revision', revision: 1),
      shareJson('old', kind: 'revision', revision: 1, legacy: true),
    ]);
    expect(find.text('Always opens the newest revision (now r3).'), findsOneWidget);
    expect(find.text('Revision 1 · Everyone in Org'), findsNWidgets(2));
    for (final action in ['Create link', 'Reset link', 'Make public', 'Copy']) {
      expect(find.text(action), findsNothing);
    }
    await tester.tap(find.text('Copy link'));
    await tester.pumpAndSettle();
    expect(clipboard.single, 'https://console.example.test/org/artifacts/$id');
    await tester.tap(find.text('Turn off').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Turn off').last);
    await tester.pumpAndSettle();
    expect(api.writes.single.take(2), ['DELETE', '/orgs/org/artifacts/$id/shares/r1']);
    expect(find.text('Turn off'), findsOneWidget);
  });

  testWidgets('a named inherited channel is shown once and public confirmation names it', (tester) async {
    final (api, _) = await panel(tester, fields: sharingFields(
        tier: 'conversation', conversation: true, displayName: ' #launch ', inherited: true, sourceFolderId: 'hidden'));
    expect(find.text('Anyone in #launch'), findsOneWidget);
    expect(find.textContaining('scope-1'), findsNothing);
    await tester.tap(find.text('Anyone in #launch'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Anyone with the link'));
    await tester.pumpAndSettle();
    expect(find.text('Access will extend beyond #launch, without sign-in.'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(api.writes, isEmpty);
  });

  testWidgets('a blank display name falls back to platform only', (tester) async {
    await panel(tester, fields: sharingFields(tier: 'conversation', conversation: true, displayName: ' '));
    expect(find.text('Anyone in the Slack conversation'), findsOneWidget);
    expect(find.textContaining('scope-1'), findsNothing);
  });

  testWidgets('inherited link without a path disables both actions despite an old standalone token', (tester) async {
    await panel(tester, fields: sharingFields(tier: 'link', inherited: true), shares: [shareJson('old', audience: 'public')]);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Copy link')).onPressed, isNull);
    final systemShare = find.byWidgetPredicate((w) => w is IconButton && w.tooltip == 'Share…');
    expect(tester.widget<IconButton>(systemShare).onPressed, isNull);
  });

  testWidgets('without visible folders or shares the inherited path drives both actions until an override', (tester) async {
    const path = '/share/folders/F_1?artifact=$id';
    final sent = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/share'), (call) async {
        sent.add((call.arguments as Map)['uri'] as String);
        return 'shared';
      },
    );
    final (api, _) = await panel(tester, revision: 1,
        fields: sharingFields(tier: 'link', inherited: true, sourceFolderId: 'hidden', linkPath: path));
    expect(find.text('Inherited from a folder'), findsOneWidget);
    await tester.tap(find.text('Copy link'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Share…'));
    await tester.pumpAndSettle();
    expect(clipboard.single, 'https://console.example.test$path');
    expect(sent, clipboard);
    api.answers.add(_shared(sharingFields(inherited: false)));
    await tester.tap(find.text('Anyone with the link'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restricted'));
    await tester.pumpAndSettle();
    expect(api.writes.single[3], {'tier': 'restricted', 'role': 'viewer', 'listed': true});
    expect(find.text('Inherited from a folder'), findsNothing);
    await tester.tap(find.text('Copy link'));
    await tester.pumpAndSettle();
    expect(clipboard.last, 'https://console.example.test/org/artifacts/$id');
  });

  testWidgets('existing agent editors allow role changes and removal, old organization entries only removal', (tester) async {
    final (api, _) = await panel(tester, fields: sharingFields(entries: [
      {'principal': {'kind': 'agentEditors', 'agentId': 'a', 'agentName': 'Ada'}, 'role': 'viewer'},
      {'principal': {'kind': 'organization'}, 'role': 'viewer'},
    ]));
    await tester.tap(find.byTooltip('Role for Editors of Ada'));
    await tester.pumpAndSettle();
    expect(find.text('Remove'), findsOneWidget);
    await tester.tap(find.text('Editor').last);
    await tester.pumpAndSettle();
    expect(api.writes.single[3], {'principal': {'kind': 'agentEditors', 'agentId': 'a'}, 'role': 'editor'});
    await tester.tap(find.byTooltip('Role for Everyone in Org'));
    await tester.pumpAndSettle();
    expect(find.text('Editor'), findsNothing);
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(api.writes.last[2], {'key': 'organization'});
  });

  testWidgets('an artifact with no owner is managed by organization owners', (tester) async {
    final fields = sharingFields(role: 'viewer', share: false);
    (fields['sharing']! as Map)['owner'] = null;
    await panel(tester, fields: fields);
    expect(find.text('Organization owners'), findsOneWidget);
    expect(find.text('This artifact has no owner, so organization owners manage it.'), findsOneWidget);
  });

  group('in a folder (artifacts.md §6.4, rule 9)', () {
    // Launch, owned by Finn, gives Ben Viewer; Team above it gives Chloe Editor and everyone in Org Viewer.
    final folders = {
      'f-near': folderJson('f-near', 'Launch',
          ownerId: 'u-9', ownerName: 'Finn', entries: [memberEntry('u-2', 'Ben')], path: [('f-far', 'Team')]),
      'f-far': folderJson('f-far', 'Team', entries: [memberEntry('u-3', 'Chloe', role: 'editor')], tier: 'organization'),
    };
    Map<String, Object?> inFolder({String tier = 'restricted', List<Map<String, Object?>> entries = const [], String folder = 'f-near'}) =>
        {...sharingFields(tier: tier, entries: entries), 'folder': {'id': folder, 'name': 'Launch'}};

    testWidgets("shows what the folders give, greyed and marked with the folder, beside the artifact's own access", (tester) async {
      final (api, _) = await panel(tester, fields: inFolder(entries: [memberEntry('u-3', 'Chloe')]), folders: folders);
      expect(api.calls.where((c) => '${c[1]}'.startsWith('/orgs/org/artifact-folders/')).map((c) => c[1]),
          ['/orgs/org/artifact-folders/f-near', '/orgs/org/artifact-folders/f-far']);
      // General access: the artifact's own Restricted, and the organization through Team.
      expect(find.text('Restricted'), findsOneWidget);
      expect(find.text('Everyone in Org'), findsOneWidget);
      // People: Finn as Launch's owner (an Editor), Ben from Launch, and Chloe, whose own Viewer entry Team outranks.
      expect(find.text('Finn'), findsOneWidget);
      expect(find.text('Ben'), findsOneWidget);
      expect(find.text('Chloe'), findsOneWidget);
      expect(find.text('From Launch'), findsNWidgets(2));
      expect(find.text('From Team'), findsNWidgets(2));
      expect(find.byTooltip('Role for Chloe'), findsOneWidget);
      expect(find.descendant(of: find.byTooltip('Role for Chloe'), matching: find.text('Editor')), findsOneWidget);
      expect(find.byType(Opacity), findsWidgets);
    });

    testWidgets('a role a folder gives is raised here, and lowering it says to change it on the folder', (tester) async {
      final (api, _) = await panel(tester, fields: inFolder(), folders: folders);
      await tester.tap(find.byTooltip('Role for Chloe'));
      await tester.pumpAndSettle();
      // Neither Remove nor Transfer: the folder gives it.
      expect(find.text('Remove'), findsNothing);
      expect(find.text('Transfer ownership'), findsNothing);
      await tester.tap(find.text('Viewer').last);
      await tester.pumpAndSettle();
      expect(find.text('This access comes from Team. Change it on the folder.'), findsOneWidget);
      expect(find.textContaining('will lose'), findsNothing);
      expect(api.writes, isEmpty);

      api.answers.add(_shared(inFolder(entries: [memberEntry('u-2', 'Ben', role: 'editor')])));
      await tester.tap(find.byTooltip('Role for Ben'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Editor').last);
      await tester.pumpAndSettle();
      expect(api.writes.single,
          ['PUT', '/orgs/org/artifacts/$id/access', null, {'principal': {'kind': 'identity', 'identity': 'user:u-2'}, 'role': 'editor'}]);
      expect(find.text('This access comes from Team. Change it on the folder.'), findsNothing);
      // Ben's own Editor entry now gives more than Launch: an own row, which can be removed.
      expect(find.text('From Launch'), findsOneWidget);
      await tester.tap(find.byTooltip('Role for Ben'));
      await tester.pumpAndSettle();
      expect(find.text('Remove'), findsOneWidget);
    });

    testWidgets("narrowing general access a folder still gives warns no one; it says to change it on the folder", (tester) async {
      final (api, _) = await panel(tester, fields: inFolder(tier: 'organization'), folders: folders);
      expect(find.text('Everyone in Org'), findsNWidgets(2));
      await tester.tap(find.text('Everyone in Org').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restricted'));
      await tester.pumpAndSettle();
      expect(find.text('Change general access?'), findsNothing);
      expect(find.textContaining('will lose access'), findsNothing);
      expect(find.text('This access comes from Team. Change it on the folder.'), findsOneWidget);
      expect(api.writes, isEmpty);
    });

    testWidgets('narrowing what the artifact gives beyond its folder applies immediately', (tester) async {
      final (api, _) = await panel(tester, fields: inFolder(tier: 'link'), folders: folders);
      await tester.tap(find.text('Anyone with the link'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restricted'));
      await tester.pumpAndSettle();
      expect(api.writes.single[3], {'tier': 'restricted', 'role': 'viewer', 'listed': true});
    });

    testWidgets('a public ancestor cannot widen an explicit Restricted override or hide named grants', (tester) async {
      final fields = {...sharingFields(inherited: false), 'folder': {'id': 'f-near', 'name': 'Launch'}};
      await panel(tester, fields: fields, folders: {
        ...folders,
        'f-far': folderJson('f-far', 'Team', tier: 'link', entries: [memberEntry('u-3', 'Chloe', role: 'editor')]),
      });
      expect(find.text('Anyone with the link'), findsNothing);
      expect(find.text('Restricted'), findsOneWidget);
      expect(find.text('Finn'), findsOneWidget);
      expect(find.text('From Team'), findsOneWidget);
      await tester.tap(find.text('Add people'));
      await tester.pumpAndSettle();
      expect(find.text('ben@example.test'), findsNothing);
      expect(find.text('chloe@example.test'), findsNothing);
    });

    testWidgets('a visible public ancestor cannot block an inherited role or tier override', (tester) async {
      final fields = {...sharingFields(tier: 'link', tierRole: 'editor', inherited: true, sourceFolderId: 'f-near'),
        'folder': {'id': 'f-near', 'name': 'Launch'}};
      final (api, _) = await panel(tester, fields: fields, folders: {
        'f-near': folderJson('f-near', 'Launch', tier: 'link', tierRole: 'editor'),
      });
      expect(find.text('Anyone with the link'), findsOneWidget);
      await tester.tap(find.byTooltip('Role for general access'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Viewer').last);
      await tester.pumpAndSettle();
      expect(api.writes.single[3], {'tier': 'link', 'role': 'viewer', 'listed': true});
      await tester.tap(find.text('Anyone with the link'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restricted'));
      await tester.pumpAndSettle();
      expect(api.writes.last[3], {'tier': 'restricted', 'role': 'viewer', 'listed': true});
    });

    testWidgets('a folder that cannot be read, or a CP without folders, leaves the panel as it was', (tester) async {
      final (api, _) = await panel(tester, fields: inFolder(entries: [memberEntry('u-2', 'Ben')], folder: 'f-gone'), folders: folders);
      expect(api.calls.where((c) => '${c[1]}'.startsWith('/orgs/org/artifact-folders/')), hasLength(1));
      expect(find.textContaining('From '), findsNothing);
      expect(find.text('Restricted'), findsOneWidget);
      expect(find.text('Only people with access can open it.'), findsOneWidget);
      expect(find.text('Chloe'), findsNothing);
      expect(find.text('Ben'), findsOneWidget);
    });

    testWidgets('an artifact in no folder reads no folder', (tester) async {
      final (api, _) = await panel(tester, fields: sharingFields(entries: [memberEntry('u-2', 'Ben')]), folders: folders);
      expect(api.calls.where((c) => '${c[1]}'.startsWith('/orgs/org/artifact-folders/')), isEmpty);
      expect(find.textContaining('From '), findsNothing);
    });
  });

  group('beside the panel', () {
    test('the private / organization switch goes on the sharing model', () {
      final app = _App(_PanelApi());
      final old = Artifact.fromJson({
        ...artifactJson(),
        'viewerIsOwner': true,
        'permissions': {'rename': true, 'changeAudience': true, 'sharePublic': true, 'revokeShares': true},
      })!;
      final roles = Artifact.fromJson(sharedArtifactJson())!;
      expect(artifactRowActions(app, old).audience, isTrue);
      expect(artifactRowActions(app, roles).audience, isFalse);
      expect(artifactRowActions(app, roles).share, isTrue);
    });

    test('Share is offered to a viewer on the sharing model, not before it without write access', () {
      final readOnly = _App(_PanelApi(), writable: false);
      expect(artifactShareOffered(readOnly, Artifact.fromJson(sharedArtifactJson())!), isTrue);
      expect(artifactShareOffered(readOnly, Artifact.fromJson(artifactJson())!), isFalse);
    });

    testWidgets("the viewer's Share opens the panel, and closes when access is lost", (tester) async {
      final api = _PanelApi()..current = _shared(sharingFields(role: 'editor', transfer: false, entries: [memberEntry('me', 'Me', role: 'editor')]));
      await tester.pumpWidget(wrapArtifactApp(
        _App(api),
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const ArtifactViewer(artifactId: id, sessionId: 's-1'))),
              child: const Text('home'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('home'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Restricted'), findsOneWidget);
      expect(find.textContaining('Organization'), findsNothing);
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.text('Change who can see it'), findsNothing);
      await tester.tap(find.text('Share'));
      await tester.pumpAndSettle();
      expect(find.byType(ArtifactSharePanel), findsOneWidget);
      api.answers.add(null);
      await tester.tap(find.byTooltip('Role for Me (you)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Remove'));
      await tester.pumpAndSettle();
      expect(find.byType(ArtifactViewer), findsNothing);
      expect(find.text('home'), findsOneWidget);
    });
  });
}
