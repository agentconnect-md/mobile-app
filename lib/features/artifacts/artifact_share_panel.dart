import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/api/api_client.dart';
import '../../core/api/artifact_folders.dart';
import '../../core/api/artifact_shares.dart';
import '../../core/api/artifact_sharing.dart';
import '../../core/api/artifacts.dart';
import '../../core/api/computers.dart' show Member;
import '../../core/artifacts/cache.dart';
import '../../core/auth/app_state.dart';
import '../../core/console_links.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/format.dart';
import '../../ui/icons.dart';
import '../../ui/platform.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'artifact_access_label.dart';
import 'artifact_open.dart' show artifactPage;

// D44–55: one effective General access, plus named grants from visible ancestors.
// A write returning 204 closes the panel because the caller lost access.

/// The share panel for [artifact], which carries `sharing`; true once the person can no longer view it.
Future<bool> showArtifactSharePanel(
  BuildContext context, {
  required Artifact artifact,
  required bool newest,
}) async {
  final app = AppScope.read(context);
  final lost = await showAppSheet<bool>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (_) => AppScope(
      state: app,
      child: ArtifactSharePanel(artifact: artifact, newest: newest),
    ),
  );
  return lost ?? false;
}

class ArtifactSharePanel extends StatefulWidget {
  const ArtifactSharePanel({super.key, required this.artifact, required this.newest});
  final Artifact artifact;

  final bool newest;

  @override
  State<ArtifactSharePanel> createState() => _ArtifactSharePanelState();
}

enum _Where { people, access }

class _ArtifactSharePanelState extends State<ArtifactSharePanel> {
  late Artifact _a = widget.artifact;
  List<ArtifactShare>? _shares;
  bool _listFailed = false;
  List<Member>? _members;
  bool _membersFailed = false;
  Uri? _consoleAddress;
  String? _busy;
  ({_Where where, String message})? _error;
  final _errorKey = GlobalKey();
  bool _copied = false;
  Timer? _copiedTimer;

  // What the folders above give the artifact, read for [_chainFor]; and a lowering only the folder can make.
  Inherited _inherited = Inherited.nothing;
  String? _chainFor;
  ({_Where where, String folder})? _held;

  int _shareRead = 0;
  String? _busyShare;
  ({String shareId, String message})? _rowError;

  AppState get _app => AppScope.read(context);
  String get _org => _app.current!.orgId;
  ApiClient get _client => _app.client;
  ArtifactSharing get _sharing => _a.sharing!;
  bool get _writing => _busy != null || _busyShare != null;
  bool get _canShare => _app.canWrite && (_a.permissions?.share ?? false);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_loadShares());
      unawaited(_loadMembers());
      unawaited(_loadAddress());
      unawaited(_loadChain());
    });
  }

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadShares() async {
    final read = ++_shareRead;
    try {
      final shares = await _client.artifactShares(_org, _a.id);
      if (mounted && read == _shareRead) {
        setState(() {
          _shares = shares;
          _listFailed = false;
        });
      }
    } catch (_) {
      if (mounted && read == _shareRead) setState(() => _listFailed = true);
    }
  }

  /// The organization's members, to add one and to name the people on the list; the CP decides when they can't be read.
  Future<void> _loadMembers() async {
    try {
      final members = await _client.members(_org);
      if (mounted) setState(() => _members = members);
    } catch (_) {
      if (mounted) setState(() => _membersFailed = true);
    }
  }

  /// The folders above the artifact, nearest first (the console's `useFolderChain`): its folder, then that folder's
  /// path, which stops below the first folder the person can't view. A failed read leaves nothing inherited.
  Future<void> _loadChain() async {
    final folderId = _a.folder?.id;
    _chainFor = folderId;
    if (folderId == null) {
      if (_inherited.entries.isNotEmpty || _inherited.generalAccess != null) setState(() => _inherited = Inherited.nothing);
      return;
    }
    try {
      final nearest = await _client.artifactFolder(_org, folderId);
      final above = await Future.wait(nearest.path.reversed.map((ref) => _client.artifactFolder(_org, ref.id)));
      if (mounted && _chainFor == folderId) {
        setState(() => _inherited = inheritedFrom([nearest, ...above],
            legacyGeneralAccess: _sharing.generalAccess.inherited == null));
      }
    } catch (_) {
      if (mounted && _chainFor == folderId) setState(() => _inherited = Inherited.nothing);
    }
  }

  Future<void> _loadAddress() async {
    final address = await artifactPage(_app, _a.id);
    if (mounted) setState(() => _consoleAddress = address);
  }

  String get _orgName {
    final a = _app.current;
    return (a?.orgName.isNotEmpty ?? false) ? a!.orgName : AppLocalizations.of(context).shareYourOrg;
  }

  String _refusal(AppLocalizations l, Object e) {
    if (e is NetworkException) return l.errNetwork;
    if (e is! ApiException) return l.shareFailed;
    if (e.organizationViewer) return l.artifactOrgViewer;
    if (e.readOnlyGrant) return l.readOnlyGrant;
    switch (e.code) {
      case artifactShareForbidden || artifactTransferForbidden:
        return l.sharePanelErrForbidden;
      case artifactAccessPrincipalInvalid:
        return switch (e.details?['reason']) {
          'owner' => l.sharePanelErrOwner,
          'not-a-member' => l.sharePanelErrNotMember(_orgName),
          'identity-shape' => l.sharePanelErrIdentityShape,
          'unknown-conversation' => l.sharePanelErrUnknownConversation,
          'general-access-only' => l.sharePanelGeneralOnly,
          'agent-editors-fixed' => l.sharePanelErrAgentEditorsFixed,
          _ => l.shareFailed,
        };
      case artifactTransferTargetInvalid:
        return l.sharePanelErrTransferInvalid;
      case artifactChanged:
        return l.sharePanelErrChanged;
      case artifactNoConversation:
        return l.sharePanelErrNoConversation;
      case artifactPublicBlocked:
        return l.sharePanelErrPublicBlocked;
      case artifactPublicDisabled:
        return l.sharePanelErrPublicDisabled;
    }
    return e.status == 404 ? l.sharePanelErrGone : l.shareFailed;
  }

  /// One sharing write: its answer replaces the panel's artifact and every view of it; none means the person lost
  /// their view, and the panel closes.
  Future<void> _run(_Where where, String key, Future<Artifact?> Function() call) async {
    if (!_canShare || _writing) return;
    final l = AppLocalizations.of(context);
    setState(() {
      _busy = key;
      _error = null;
      _held = null;
    });
    try {
      final next = await call();
      if (!mounted) return;
      if (next == null) {
        ArtifactCache.changed(_a.id, null);
        Navigator.of(context).pop(true);
        return;
      }
      final updated = next.keeping(_a);
      final linksChange = where == _Where.access || updated.sharing?.generalAccess != _sharing.generalAccess;
      setState(() {
        _a = updated;
        if (linksChange) {
          _copied = false;
          _shares = null;
          _listFailed = false;
        }
      });
      ArtifactCache.changed(_a.id, _a);
      if (linksChange) unawaited(_loadShares());
      if (_a.folder?.id != _chainFor) unawaited(_loadChain());
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = (where: where, message: _refusal(l, e)));
      // In a short window the message can be below what shows.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final at = _errorKey.currentContext;
        if (at == null || !at.mounted) return;
        Scrollable.ensureVisible(at,
            duration: const Duration(milliseconds: 200), alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
      });
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  // ── People with access ──

  String _personName(AppLocalizations l, ArtifactSharePerson person) {
    final member = person.userId == null ? null : _members?.where((m) => m.userId == person.userId).firstOrNull;
    final name = member?.label ?? ((person.displayName?.isNotEmpty ?? false) ? person.displayName : person.email);
    if (name != null && name.isNotEmpty) return name;
    if (person.platform?.isNotEmpty ?? false) return l.sharePanelPlatformUser(sourceName(l, person.platform!));
    return l.shareUnknownPerson;
  }

  bool _isMe(ArtifactSharePerson? person) {
    final me = _app.current?.userId;
    return person?.userId != null && me != null && person!.userId == me;
  }

  ({String name, String? detail, IconData icon, bool self}) _describe(AppLocalizations l, ArtifactAccessEntry e) {
    switch (e.principal) {
      case IdentityPrincipal(:final identity, :final person, :final isMember):
        if (!isMember) return (name: identity, detail: l.sharePanelNotLinked, icon: AppIcons.chatBubbleOutline, self: false);
        final p = person ?? ArtifactSharePerson(userId: (e.principal as IdentityPrincipal).userId);
        final self = _isMe(p) || identity == 'user:${_app.current?.userId}';
        final name = _personName(l, p);
        return (name: self ? l.sharePanelYouName(name) : name, detail: p.email, icon: AppIcons.personOutline, self: self);
      case OrganizationPrincipal():
        return (name: l.sharePanelOrganization(_orgName), detail: l.sharePanelGroup, icon: AppIcons.businessOutlined, self: false);
      case ConversationPrincipal(:final provider, :final scopeId):
        return (
          name: l.sharePanelConversation(sourceName(l, provider)),
          detail: _sharing.conversation?.scopeId == scopeId ? l.sharePanelConversationHint : l.sharePanelGroup,
          icon: AppIcons.forumOutlined,
          self: false,
        );
      case AgentEditorsPrincipal(:final agentName):
        return (
          name: l.sharePanelAgentEditors(agentName ?? l.sharePanelDeletedAgent),
          detail: l.sharePanelAgentEditorsHint,
          icon: AppIcons.smartToyOutlined,
          self: false,
        );
    }
  }

  String _roleLabel(AppLocalizations l, ArtifactGrantRole r) =>
      r == ArtifactGrantRole.editor ? l.sharePanelEditor : l.sharePanelViewer;

  Future<void> _entryMenu(ArtifactAccessEntry e) async {
    final l = AppLocalizations.of(context);
    final d = _describe(l, e);
    final canEdit = e.principal is IdentityPrincipal || e.principal is AgentEditorsPrincipal;
    final target = (_a.permissions?.transferOwnership ?? false) ? transferTargetOf(e, _members?.map((m) => m.userId).toSet()) : null;
    Haptics.medium();
    final pick = await showActionMenu<String>(context, cancel: l.cancel, actions: [
      if (canEdit) MenuAction('viewer', e.role == ArtifactGrantRole.viewer ? AppIcons.check : AppIcons.visibilityOutlined, l.sharePanelViewer),
      if (canEdit) MenuAction('editor', e.role == ArtifactGrantRole.editor ? AppIcons.check : AppIcons.editSquare, l.sharePanelEditor),
      if (target != null) MenuAction('transfer', AppIcons.swapVert, l.sharePanelTransfer),
      MenuAction('remove', AppIcons.deleteOutline, l.sharePanelRemove),
    ]);
    if (!mounted || pick == null) return;
    switch (pick) {
      case 'viewer' || 'editor':
        final role = pick == 'editor' ? ArtifactGrantRole.editor : ArtifactGrantRole.viewer;
        if (role == e.role) return;
        Haptics.selection();
        await _run(_Where.people, e.key, () => _client.setArtifactAccess(_org, _a.id, e.principal, role));
      case 'transfer' when target != null:
        final ok = await confirmDialog(
          context,
          title: l.sharePanelTransferTitle(d.name),
          body: _a.viewerIsOwner || _a.role == 'owner' ? l.sharePanelTransferBody : l.sharePanelTransferOtherBody,
          cancel: l.cancel,
          confirm: l.sharePanelTransferAction,
          destructive: true,
        );
        if (ok != true || !mounted) return;
        Haptics.medium();
        await _run(_Where.people, e.key, () => _client.transferArtifactOwnership(_org, _a.id, target));
      case 'remove':
        if (d.self) {
          final ok = await confirmDialog(
            context,
            title: l.sharePanelRemoveSelfTitle,
            body: l.sharePanelRemoveSelfBody,
            cancel: l.cancel,
            confirm: l.sharePanelRemove,
            destructive: true,
          );
          if (ok != true || !mounted) return;
        }
        await _run(_Where.people, e.key, () => _client.removeArtifactAccess(_org, _a.id, e.key));
    }
  }

  /// A role picked on a row a folder gives: higher goes on the artifact's own list, lower only on the folder (rule 9).
  Future<void> _inheritedMenu(InheritedEntry from) async {
    final l = AppLocalizations.of(context);
    Haptics.medium();
    final pick = await showActionMenu<ArtifactGrantRole>(context, cancel: l.cancel, actions: [
      MenuAction(ArtifactGrantRole.viewer, from.role == ArtifactGrantRole.viewer ? AppIcons.check : AppIcons.visibilityOutlined, l.sharePanelViewer),
      MenuAction(ArtifactGrantRole.editor, from.role == ArtifactGrantRole.editor ? AppIcons.check : AppIcons.editSquare, l.sharePanelEditor),
    ]);
    if (!mounted || pick == null) return;
    setState(() {
      _held = null;
      _error = null;
    });
    if (pick == from.role) return;
    if (lowersInherited(pick, from)) {
      setState(() => _held = (where: _Where.people, folder: from.folder.name));
      return;
    }
    Haptics.selection();
    await _run(_Where.people, from.key, () => _client.setArtifactAccess(_org, _a.id, from.principal, pick));
  }

  Future<void> _add() async {
    final listed = {..._sharing.listedKeys, ..._inherited.entries.keys};
    final options = <_AddOption>[
      for (final m in _members ?? const <Member>[])
        if (!listed.contains(IdentityPrincipal.member(m.userId).key))
          _AddOption(IdentityPrincipal.member(m.userId), m.label ?? m.userId, m.email ?? '', AppIcons.personOutline),
    ];
    final picked = await showAppSheet<({ArtifactPrincipal principal, ArtifactGrantRole role})>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => _AddPeopleSheet(options: options, listed: listed, membersFailed: _membersFailed),
    );
    if (picked == null || !mounted) return;
    Haptics.medium();
    await _run(_Where.people, 'add', () => _client.setArtifactAccess(_org, _a.id, picked.principal, picked.role));
  }

  // ── General access ──

  String _tierLabel(AppLocalizations l, GeneralAccessTier tier) =>
      artifactAccessLabel(l, tier, _sharing.conversation, _orgName);

  String _tierHint(AppLocalizations l, GeneralAccessTier t) => switch (t) {
        GeneralAccessTier.restricted => l.sharePanelTierRestrictedHint,
        GeneralAccessTier.conversation => l.sharePanelTierConversationHint,
        GeneralAccessTier.organization => l.sharePanelTierOrganizationHint(_orgName),
        GeneralAccessTier.link => l.sharePanelTierLinkHint,
      };

  IconData _tierIcon(GeneralAccessTier t) => switch (t) {
        GeneralAccessTier.restricted => AppIcons.lockOutline,
        GeneralAccessTier.conversation => AppIcons.forumOutlined,
        GeneralAccessTier.organization => AppIcons.businessOutlined,
        GeneralAccessTier.link => AppIcons.public,
      };

  Future<void> _tierMenu() async {
    final l = AppLocalizations.of(context);
    final current = _sharing.generalAccess;
    Haptics.medium();
    final pick = await showActionMenu<GeneralAccessTier>(context, cancel: l.cancel, actions: [
      for (final t in _sharing.tiers) MenuAction(t, t == current.tier ? AppIcons.check : _tierIcon(t), _tierLabel(l, t)),
    ]);
    if (pick == null || pick == current.tier || !mounted) return;
    final next = nextGeneralAccess(current, pick);
    if (_heldByFolder(next)) return;
    if (pick == GeneralAccessTier.link) {
      final name = current.tier == GeneralAccessTier.conversation ? artifactConversationName(_sharing.conversation) : null;
      final ok = await confirmDialog(
        context,
        title: l.sharePanelPublicTitle,
        body: name == null ? l.sharePanelPublicBody : l.sharePanelPublicFromConversation(name),
        cancel: l.cancel,
        confirm: l.sharePanelPublicAction,
        destructive: true,
      );
      if (ok != true || !mounted) return;
    } else {
      Haptics.selection();
    }
    await _run(_Where.access, 'general', () => _client.setArtifactGeneralAccess(_org, _a.id, next));
  }

  Future<void> _tierRoleMenu() async {
    final l = AppLocalizations.of(context);
    final current = _sharing.generalAccess;
    Haptics.medium();
    final pick = await showActionMenu<ArtifactGrantRole>(context, cancel: l.cancel, actions: [
      MenuAction(ArtifactGrantRole.viewer, current.role == ArtifactGrantRole.viewer ? AppIcons.check : AppIcons.visibilityOutlined, l.sharePanelViewer),
      MenuAction(ArtifactGrantRole.editor, current.role == ArtifactGrantRole.editor ? AppIcons.check : AppIcons.editSquare, l.sharePanelEditor),
    ]);
    if (pick == null || pick == current.role || !mounted) return;
    if (_heldByFolder(current.copyWith(role: pick))) return;
    Haptics.selection();
    await _run(_Where.access, 'general', () => _client.setArtifactGeneralAccess(_org, _a.id, current.copyWith(role: pick)));
  }

  /// Lowering general access to [next] changes nothing while a folder above gives the current access, so the panel
  /// says where to change it instead of warning that someone loses access (rule 9).
  bool _heldByFolder(GeneralAccess next) {
    final from = _inherited.generalAccess;
    final held = generalAccessHeldByFolder(_sharing.generalAccess, next, from);
    setState(() {
      _error = null;
      _held = held ? (where: _Where.access, folder: from!.folder.name) : null;
    });
    return held;
  }

  // ── Copy link ──

  Uri? get _address => _busy == 'general'
      ? null
      : copyLinkAddress(_sharing.generalAccess, _shares, _consoleAddress, consoleOrigin(_app), artifactId: _a.id);

  Future<void> _copy(Uri link) async {
    await Clipboard.setData(ClipboardData(text: link.toString()));
    if (!mounted) return;
    _copiedTimer?.cancel();
    setState(() => _copied = true);
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  void _systemShare(BuildContext button, Uri link) {
    // iPad and the Mac anchor the share sheet on the button.
    final box = button.findRenderObject() as RenderBox?;
    final origin = box != null && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : null;
    unawaited(SharePlus.instance.share(ShareParams(uri: link, sharePositionOrigin: origin)));
  }

  // Old servers may still list live links that can be revoked.
  Future<void> _turnOffLink(ArtifactShare s) async {
    final l = AppLocalizations.of(context);
    final ok = await confirmDialog(context,
        title: l.shareTurnOffTitle,
        body: s.legacy || !s.isLatest ? l.shareTurnOffLegacyBody : l.shareTurnOffBody,
        cancel: l.cancel,
        confirm: l.shareTurnOff,
        destructive: true);
    if (ok != true || !mounted || !_canShare || _writing) return;
    setState(() {
      _busyShare = s.id;
      _rowError = null;
    });
    try {
      await _client.revokeArtifactShare(_org, _a.id, s.id);
      if (mounted) setState(() => _shares = turnedOffShare(_shares ?? const [], s, DateTime.now()));
    } catch (e) {
      if (!mounted) return;
      setState(() => _rowError = (shareId: s.id, message: _refusal(l, e)));
      if (e is ApiException && e.status == 404) unawaited(_loadShares());
    } finally {
      if (mounted) setState(() => _busyShare = null);
    }
  }

  String _linkPerson(AppLocalizations l, ArtifactSharePerson by) => _isMe(by) ? l.shareYou : _personName(l, by);

  String _linkMeta(AppLocalizations l, ArtifactShare s) {
    final legacy = s.legacy;
    final who = _linkPerson(l, legacy ? s.createdBy : s.enabledBy);
    final at = legacy ? s.createdAt : s.updatedAt;
    final meta = legacy
        ? (at == null ? l.shareCreatedBy(who) : l.shareCreatedByAt(who, agoText(l, at)))
        : (at == null ? l.shareEnabledBy(who) : l.shareEnabledByAt(who, agoText(l, at)));
    return [if (s.displayTail.isNotEmpty) s.displayTail, meta].join(' · ');
  }

  // ── Layout ──

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final canShare = _canShare;
    final address = _address;
    // Copy link, the panel's main action, stays in thumb reach below the scrolling content, clear of the home indicator.
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Flexible(child: _content(l, canShare, address)),
      Divider(height: 1, thickness: 1, color: p.hairline),
      Padding(
        padding: EdgeInsets.fromLTRB(16, 10, 16, 10 + MediaQuery.viewPaddingOf(context).bottom),
        child: Row(children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: address == null ? null : () => _copy(address),
              icon: Icon(_copied ? AppIcons.check : AppIcons.link, size: 18),
              label: Text(_copied ? l.copied : l.sharePanelCopyLink),
            ),
          ),
          const SizedBox(width: 8),
          Builder(
            builder: (button) => IconButton.outlined(
              tooltip: l.shareVia,
              onPressed: address == null ? null : () => _systemShare(button, address),
              icon: Icon(AppIcons.iosShare, size: 18),
            ),
          ),
        ]),
      ),
    ]);
  }

  Widget _content(AppLocalizations l, bool canShare, Uri? address) {
    final p = context.pal;
    final s = _sharing;
    final general = s.generalAccess;
    final oldLinks = _shares == null ? const <ArtifactShare>[] : linksApart(_shares!);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l.shareArtifactTitle(_a.title.isEmpty ? l.untitled : _a.title),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 16),
          if (!widget.newest) ...[
            Text(l.shareLatestHint(_a.latestRevision), style: TextStyle(fontSize: 13, color: p.secondary)),
            const SizedBox(height: 16),
          ],
          if (canShare)
            GroupCard(children: [
              _Row(
                icon: AppIcons.personAddAlt1Outlined,
                title: l.sharePanelAdd,
                onTap: _writing || (_members == null && !_membersFailed) ? null : _add,
                trailing: _busy == 'add'
                    ? const SizedBox.square(dimension: 16, child: Spinner(strokeWidth: 2))
                    : Icon(AppIcons.chevronRight, size: 18, color: p.tertiary),
              ),
            ])
          else
            Text(!_app.canWrite ? l.readOnlyGrant : (_app.orgViewer ? l.artifactOrgViewer : l.sharePanelReadOnly),
                style: TextStyle(fontSize: 13, color: p.secondary, height: 1.4)),
          const SizedBox(height: 24),
          _heading(l.sharePanelPeople),
          GroupCard(children: [
            _ownerRow(l),
            for (final row in shareRows(s.entries, _inherited, _ownerKey))
              switch (row) {
                OwnShareRow(:final entry) => _entryRow(l, entry, canShare),
                InheritedShareRow(:final inherited) => _inheritedRow(l, inherited, canShare),
              },
          ]),
          if (_held?.where == _Where.people) _heldText(l, _held!.folder),
          if (_error?.where == _Where.people) _errorText(_error!.message, key: _errorKey),
          const SizedBox(height: 24),
          _heading(l.sharePanelGeneral),
          GroupCard(children: [
            _Row(
              icon: _tierIcon(general.tier),
              title: _tierLabel(l, general.tier),
              subtitle: _tierHint(l, general.tier),
              onTap: canShare && !_writing ? _tierMenu : null,
              chevron: canShare,
              trailing: _busy == 'general'
                  ? const SizedBox.square(dimension: 16, child: Spinner(strokeWidth: 2))
                  : general.tier == GeneralAccessTier.restricted
                      ? null
                      : _RoleButton(
                          label: _roleLabel(l, general.role),
                          tooltip: l.sharePanelTierRole,
                          onPressed: canShare && !_writing ? _tierRoleMenu : null,
                        ),
            ),
            if (_inherited.generalAccess case final from? when general.inherited == null)
              _Row(
                icon: _tierIcon(from.access.tier),
                title: artifactAccessLabel(l, from.access.tier, from.conversation, _orgName),
                subtitle: l.sharePanelInherited(from.folder.name),
                dimmed: true,
                trailing: from.access.tier == GeneralAccessTier.restricted
                    ? null
                    : Text(_roleLabel(l, from.access.role), style: TextStyle(fontSize: 13, color: p.tertiary)),
              ),
          ]),
          if (general.inherited == true && general.sourceFolderId != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(l.sharePanelInheritedGeneral, style: TextStyle(fontSize: 13, color: p.secondary)),
            ),
          if (_held?.where == _Where.access) _heldText(l, _held!.folder),
          if (_error?.where == _Where.access) _errorText(_error!.message, key: _errorKey),
          if (oldLinks.isNotEmpty && canShare) ...[
            const SizedBox(height: 24),
            _heading(l.shareOlderLinks(oldLinks.length)),
            GroupCard(children: [for (final link in oldLinks) _linkRow(l, link)]),
          ],
          if (_listFailed && general.inherited != true) _errorText(l.shareListFailed),
          if (general.tier == GeneralAccessTier.link && address == null && _busy != 'general' &&
              (general.inherited == true || _shares != null || _listFailed))
            _errorText(l.sharePanelLinkUnavailable),
        ],
      ),
    );
  }

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Semantics(header: true, child: Text(text, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
      );

  Widget _errorText(String text, {Key? key}) => Padding(
        key: key,
        padding: const EdgeInsets.only(top: 6),
        child: Semantics(liveRegion: true, child: Text(text, style: TextStyle(fontSize: 12.5, color: context.pal.error))),
      );

  /// Where to change a role a folder gives; not an error, so not in the error color.
  Widget _heldText(AppLocalizations l, String folder) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Semantics(
          liveRegion: true,
          child: Text(l.sharePanelChangeOnFolder(folder), style: TextStyle(fontSize: 12.5, color: context.pal.secondary, height: 1.35)),
        ),
      );

  String? get _ownerKey => switch (_sharing.owner?.userId) {
        final id? when id.isNotEmpty => IdentityPrincipal.member(id).key,
        _ => null,
      };

  Widget _ownerRow(AppLocalizations l) {
    final owner = _sharing.owner;
    final p = context.pal;
    final ownerText = Text(l.sharePanelOwner, style: TextStyle(fontSize: 13, color: p.tertiary));
    if (owner == null) {
      return _Row(icon: AppIcons.shieldOutlined, title: l.sharePanelOrgOwners, subtitle: l.sharePanelOrgOwnersHint, trailing: ownerText);
    }
    final name = _personName(l, owner);
    return _Row(
      icon: owner.userId == null ? AppIcons.chatBubbleOutline : AppIcons.personOutline,
      title: _isMe(owner) || _a.viewerIsOwner ? l.sharePanelYouName(name) : name,
      subtitle: owner.userId == null ? l.sharePanelNotLinked : owner.email,
      trailing: ownerText,
    );
  }

  Widget _entryRow(AppLocalizations l, ArtifactAccessEntry e, bool canShare) {
    final d = _describe(l, e);
    final busy = _busy == e.key;
    return _Row(
      icon: d.icon,
      title: d.name,
      subtitle: d.detail,
      trailing: busy
          ? const SizedBox.square(dimension: 16, child: Spinner(strokeWidth: 2))
          : canShare
              ? _RoleButton(
                  label: _roleLabel(l, e.role),
                  tooltip: l.sharePanelRoleOf(d.name),
                  onPressed: !_writing ? () => _entryMenu(e) : null,
                )
              : Text(_roleLabel(l, e.role), style: TextStyle(fontSize: 13, color: context.pal.tertiary)),
    );
  }

  /// A row a folder gives, greyed and marked with the folder; its role can be raised here but not lowered (§6.4).
  Widget _inheritedRow(AppLocalizations l, InheritedEntry from, bool canShare) {
    final d = _describe(l, from.entry);
    return _Row(
      icon: d.icon,
      title: d.name,
      subtitle: l.sharePanelInherited(from.folder.name),
      dimmed: true,
      trailing: _busy == from.key
          ? const SizedBox.square(dimension: 16, child: Spinner(strokeWidth: 2))
          : canShare && (from.principal is IdentityPrincipal ||
                  (from.principal is AgentEditorsPrincipal && _sharing.listedKeys.contains(from.key)))
              ? _RoleButton(
                  label: _roleLabel(l, from.role),
                  tooltip: l.sharePanelRoleOf(d.name),
                  onPressed: !_writing ? () => _inheritedMenu(from) : null,
                )
              : Text(_roleLabel(l, from.role), style: TextStyle(fontSize: 13, color: context.pal.tertiary)),
    );
  }

  Widget _linkRow(AppLocalizations l, ArtifactShare s) {
    final p = context.pal;
    final busy = _busyShare == s.id;
    final kind = s.isLatest ? l.shareKindLatest : l.shareKindRevision(s.revision ?? 0);
    final audience = s.isPublic ? l.shareAudiencePublic : l.shareAudienceOrg(_orgName);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(s.isPublic ? AppIcons.public : AppIcons.groupOutlined, size: 18, color: p.secondary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('$kind · $audience',
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(_linkMeta(l, s), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.tertiary)),
            ]),
          ),
        ]),
        Wrap(alignment: WrapAlignment.end, spacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (busy) const SizedBox.square(dimension: 16, child: Spinner(strokeWidth: 2)),
          if (ArtifactRights.of(_a, userId: _app.current?.userId).canTurnOff(s))
            TextButton(
              onPressed: _writing ? null : () => _turnOffLink(s),
              child: Text(l.shareTurnOff, style: TextStyle(color: busy ? null : p.error)),
            ),
        ]),
        if (_rowError?.shareId == s.id) _errorText(_rowError!.message),
      ]),
    );
  }
}

/// A row of the panel: icon, title and a line under it, and what sits at the end; at least 44 pt tall.
class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.chevron = false,
    this.dimmed = false,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool chevron;

  /// Greyed, as a row a folder gives is: its icon and words, not what sits at the end.
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    Widget dim(Widget child) => dimmed ? Opacity(opacity: 0.6, child: child) : child;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          child: Row(children: [
            dim(Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(color: p.sunken, shape: BoxShape.circle),
              child: Icon(icon, size: 17, color: p.secondary),
            )),
            const SizedBox(width: 12),
            Expanded(
              child: dim(Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(
                    child: Text(title,
                        maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                  ),
                  // A row that opens a menu of choices says so beside its value.
                  if (chevron) ...[const SizedBox(width: 2), Icon(AppIcons.unfoldMore, size: 16, color: p.tertiary)],
                ]),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Text(subtitle!, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: p.tertiary)),
              ])),
            ),
            if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          ]),
        ),
      ),
    );
  }
}

/// "Editor ▾": a role that opens its menu.
class _RoleButton extends StatelessWidget {
  const _RoleButton({required this.label, required this.tooltip, this.onPressed});
  final String label;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Tooltip(
      message: tooltip,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(minimumSize: const Size(44, 44), padding: const EdgeInsets.symmetric(horizontal: 8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(label, style: TextStyle(fontSize: 13.5, color: onPressed == null ? p.tertiary : p.ink)),
          if (onPressed != null) Icon(AppIcons.keyboardArrowDown, size: 18, color: p.secondary),
        ]),
      ),
    );
  }
}

/// One thing that can be put on the list.
class _AddOption {
  const _AddOption(this.principal, this.label, this.detail, this.icon);
  final ArtifactPrincipal principal;
  final String label;
  final String detail;
  final IconData icon;
}

/// Search members not on the list yet or type a chat identity, then choose the
/// role they get; the pick, or null.
class _AddPeopleSheet extends StatefulWidget {
  const _AddPeopleSheet({required this.options, required this.listed, required this.membersFailed});
  final List<_AddOption> options;
  final Set<String> listed;
  final bool membersFailed;

  @override
  State<_AddPeopleSheet> createState() => _AddPeopleSheetState();
}

class _AddPeopleSheetState extends State<_AddPeopleSheet> {
  final _query = TextEditingController();
  ArtifactGrantRole _role = ArtifactGrantRole.viewer;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _pick(ArtifactPrincipal principal) => Navigator.pop(context, (principal: principal, role: _role));

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final q = _query.text.trim().toLowerCase();
    final matched = [
      for (final o in widget.options)
        if (q.isEmpty || o.label.toLowerCase().contains(q) || o.detail.toLowerCase().contains(q)) o,
    ];
    final chat = chatIdentityOf(_query.text);
    final chatOption = chat != null && !widget.listed.contains(IdentityPrincipal(chat).key)
        ? _AddOption(IdentityPrincipal(chat), l.sharePanelAddChat(chat), l.sharePanelNotLinked, AppIcons.chatBubbleOutline)
        : null;
    final shown = [?chatOption, ...matched];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(l.sharePanelAdd, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            const SizedBox(height: 12),
            TextField(
              controller: _query,
              autofocus: true,
              autocorrect: false,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                prefixIcon: Icon(AppIcons.search, size: 18),
                hintText: l.sharePanelAddSearch,
                isDense: true,
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) {
                if (shown.isNotEmpty) _pick(shown.first.principal);
              },
            ),
            const SizedBox(height: 12),
            Text(l.sharePanelAddRole, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.secondary)),
            const SizedBox(height: 6),
            Segmented<ArtifactGrantRole>(
              items: [(ArtifactGrantRole.viewer, l.sharePanelViewer), (ArtifactGrantRole.editor, l.sharePanelEditor)],
              value: _role,
              onChanged: (r) {
                Haptics.selection();
                setState(() => _role = r);
              },
            ),
            if (widget.membersFailed)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(l.sharePanelMembersFailed, style: TextStyle(fontSize: 12.5, color: p.error)),
              ),
            const SizedBox(height: 12),
            Expanded(
              child: shown.isEmpty
                  ? Text(l.sharePanelNoMatches, style: TextStyle(fontSize: 13, color: p.tertiary, height: 1.4))
                  : ListView(children: [
                      GroupCard(children: [
                        for (final o in shown)
                          _Row(
                            icon: o.icon,
                            title: o.label,
                            subtitle: o.detail,
                            onTap: () => _pick(o.principal),
                          ),
                      ]),
                    ]),
            ),
          ]),
        ),
      ),
    );
  }
}
