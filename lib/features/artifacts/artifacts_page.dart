import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/api/artifact_shares.dart';
import '../../core/api/artifacts.dart';
import '../../core/artifacts/cache.dart';
import '../../core/auth/app_state.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/format.dart';
import '../../ui/icons.dart';
import '../../ui/platform.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../desktop/desktop_nav.dart';
import '../files/file_kind.dart';
import '../nav.dart';
import 'artifact_card.dart';
import 'artifact_edit.dart';
import 'artifact_list.dart';
import 'artifact_open.dart';
import 'artifact_share_sheet.dart';

/// Builds [builder] once the open account's deployment says it offers artifacts; nothing before or otherwise.
class ArtifactsEnabled extends StatefulWidget {
  const ArtifactsEnabled({super.key, required this.builder});
  final WidgetBuilder builder;
  @override
  State<ArtifactsEnabled> createState() => _ArtifactsEnabledState();
}

class _ArtifactsEnabledState extends State<ArtifactsEnabled> {
  bool? _enabled;
  String? _base;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = AppScope.of(context);
    if (app.current == null) return;
    final base = app.client.apiBase;
    if (base == _base) return;
    _base = base;
    _enabled = ArtifactsAvailability.known(base);
    if (_enabled == null) {
      ArtifactsAvailability.of(app.client).then((v) {
        if (mounted && _base == base) setState(() => _enabled = v);
      });
    }
  }

  @override
  Widget build(BuildContext context) => _enabled == true ? widget.builder(context) : const SizedBox.shrink();
}

/// What a row may offer the open account: the CP's `permissions` on the row, and write access for any change.
({bool share, bool rename, bool audience, bool audienceFixed, bool delete}) artifactRowActions(AppState app, Artifact a) {
  final r = ArtifactRights.of(a, userId: app.current?.userId);
  final w = app.canWrite;
  final fixed = a.visibility == 'external' || a.visibility == 'editors';
  return (
    share: w,
    rename: w && r.rename,
    audience: w && r.changeAudience,
    // The rename right is the audience right minus the audience's kind, so a renamer of a fixed artifact is told why.
    audienceFixed: w && !r.changeAudience && r.rename && fixed,
    delete: w && r.delete,
  );
}

/// The Artifacts page (artifacts.md §11.5, `mobile-artifacts.md` §5.1, §5.2): every artifact the account can view,
/// most recently updated first, filtered by mine / the organization's, type and publicly shared. A row shows its
/// title, type, agent, update time, size and whether it is shared; its actions are Open, Share, Rename, Change who
/// can see it and Delete, as the CP's `permissions` allow and with write access. A phone opens it from Home's
/// Recent artifacts; the Mac from its sidebar, with the viewer beside the list ([onOpen]), its row marked.
class ArtifactsPage extends StatefulWidget {
  const ArtifactsPage({super.key, this.onOpen, this.onDeleted, this.root = false});

  /// Opens one; default a viewer page of its own.
  final void Function(Artifact a)? onOpen;
  final void Function(String artifactId)? onDeleted;

  /// A destination's first screen (the Mac's sidebar), not a pushed page.
  final bool root;

  @override
  State<ArtifactsPage> createState() => _ArtifactsPageState();
}

class _ArtifactsPageState extends State<ArtifactsPage> {
  ArtifactFilters _filters = const ArtifactFilters();
  final List<Artifact> _rows = [];
  String? _cursor;
  bool _loading = true;
  bool _loadingMore = false;
  bool _notEnabled = false;
  Object? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load({bool more = false}) async {
    final app = AppScope.read(context);
    final org = app.current?.orgId;
    if (org == null) return;
    final gen = more ? _generation : ++_generation;
    setState(() {
      if (more) {
        _loadingMore = true;
      } else {
        _error = null;
      }
    });
    try {
      final page = await app.client.artifacts(org, filters: _filters, cursor: more ? _cursor : null);
      if (!mounted || gen != _generation) return;
      final cache = ArtifactCache.of(app.client, org, null);
      for (final a in page.artifacts) {
        cache.put(a);
      }
      setState(() {
        if (!more) _rows.clear();
        _rows.addAll(page.artifacts);
        _cursor = page.nextCursor;
      });
    } on ApiException catch (e) {
      if (!mounted || gen != _generation) return;
      if (e.code == artifactsNotEnabled) ArtifactsAvailability.sawNotEnabled(app.client.apiBase);
      setState(() => e.code == artifactsNotEnabled ? _notEnabled = true : _error = more ? null : e);
    } catch (e) {
      if (mounted && gen == _generation && !more) setState(() => _error = e);
    } finally {
      if (mounted && gen == _generation) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  void _setFilters(ArtifactFilters f) {
    if (f == _filters) return;
    setState(() {
      _filters = f;
      _loading = true;
      _rows.clear();
      _cursor = null;
    });
    unawaited(_load());
  }

  Future<void> _pickType() async {
    final l = AppLocalizations.of(context);
    final pick = await showActionMenu<String>(context, cancel: l.cancel, actions: [
      MenuAction('', _filters.kind == null ? AppIcons.check : AppIcons.layersOutlined, l.artifactsAllTypes),
      for (final k in ArtifactKind.values)
        MenuAction(k.name, _filters.kind == k ? AppIcons.check : artifactKindIcon(k), artifactKindLabel(l, k)),
    ]);
    if (pick == null || !mounted) return;
    final kind = ArtifactKind.values.where((k) => k.name == pick).firstOrNull;
    _setFilters(_filters.copyWith(kind: () => kind));
  }

  void _open(Artifact a) {
    final open = widget.onOpen;
    if (open != null) return open(a);
    openArtifact(context, a.id, title: a.title);
  }

  void _replace(Artifact a) {
    final i = _rows.indexWhere((r) => r.id == a.id);
    if (i < 0) return;
    final old = _rows[i];
    // `updateArtifact` answers `getArtifact`'s body: the row keeps what only the list says.
    setState(() => _rows[i] = Artifact(
          id: a.id,
          title: a.title,
          latestRevision: a.latestRevision,
          visibility: a.visibility,
          ownerName: a.ownerName,
          viewerIsOwner: a.viewerIsOwner,
          originSessionId: a.originSessionId,
          forkedFromId: a.forkedFromId,
          createdAt: a.createdAt,
          updatedAt: a.updatedAt,
          edit: a.edit,
          permissions: a.permissions ?? old.permissions,
          latest: old.latest,
          listedKind: old.listedKind,
          sharedAny: old.sharedAny,
          sharedPublic: old.sharedPublic,
        ));
  }

  String _refusal(AppLocalizations l, Object e) {
    if (e is ApiException) {
      if (e.readOnlyGrant) return l.readOnlyGrant;
      if (e.code == 'ARTIFACT_AUDIENCE_FIXED') return l.artifactAudienceFixed;
      if (e.code == 'ARTIFACT_CHANGED') return l.artifactChanged;
      if (e.status == 403) return l.shareForbidden;
      if (e.status == 404) return l.artifactGone;
    }
    return l.shareFailed;
  }

  void _say(String text) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));

  Future<void> _menu(Artifact a) async {
    final l = AppLocalizations.of(context);
    final app = AppScope.read(context);
    final can = artifactRowActions(app, a);
    Haptics.medium();
    final pick = await showActionMenu<String>(
      context,
      cancel: l.cancel,
      note: !app.canWrite ? l.readOnlyGrant : (can.audienceFixed ? l.artifactAudienceFixed : null),
      actions: [
        ?artifactEditMenuAction(l, artifactEditButtonFor(app, a, a.latestRevision), 'edit'),
        MenuAction('open', AppIcons.openInNew, l.artifactOpen),
        if (can.share) MenuAction('share', AppIcons.iosShare, l.artifactShare),
        if (can.rename) MenuAction('rename', AppIcons.driveFileRenameOutline, l.artifactRename),
        if (can.audience) MenuAction('audience', AppIcons.groupOutlined, l.artifactChangeAudience),
        if (can.delete) MenuAction('delete', AppIcons.deleteOutline, l.artifactDelete),
      ],
    );
    if (!mounted) return;
    switch (pick) {
      case 'edit':
        if (await beginArtifactEdit(context, a, a.latestRevision) && mounted) unawaited(_load());
      case 'open':
        _open(a);
      case 'share':
        await showArtifactShareSheet(context, artifact: a, revision: a.latestRevision, newest: true);
        if (mounted) unawaited(_load());
      case 'rename':
        await _rename(a);
      case 'audience':
        await _audience(a);
      case 'delete':
        await _delete(a);
    }
  }

  Future<void> _rename(Artifact a) async {
    final l = AppLocalizations.of(context);
    final app = AppScope.read(context);
    final title = await textPromptDialog(
      context,
      title: l.artifactRenameTitle,
      initial: a.title,
      label: l.artifactRenameLabel,
      cancel: l.cancel,
      confirm: l.artifactRenameSave,
    );
    if (title == null || !mounted) return;
    try {
      _replace(await app.client.updateArtifact(app.current!.orgId, a.id, title: title));
    } catch (e) {
      if (mounted) _say(_refusal(l, e));
    }
  }

  Future<void> _audience(Artifact a) async {
    final l = AppLocalizations.of(context);
    final app = AppScope.read(context);
    final org = app.current!.orgName;
    final current = a.visibility == 'org' ? 'org' : 'private';
    final pick = await showActionMenu<String>(
      context,
      cancel: l.cancel,
      note: l.artifactAudienceSharesKept,
      actions: [
        MenuAction('private', current == 'private' ? AppIcons.check : AppIcons.lockOutline, l.artifactAudiencePrivateChoice),
        MenuAction('org', current == 'org' ? AppIcons.check : AppIcons.groupOutlined, l.shareAudienceOrg(org)),
      ],
    );
    if (pick == null || pick == current || !mounted) return;
    try {
      _replace(await app.client.updateArtifact(app.current!.orgId, a.id, audience: pick));
    } catch (e) {
      if (mounted) _say(_refusal(l, e));
    }
  }

  Future<void> _delete(Artifact a) async {
    final l = AppLocalizations.of(context);
    final app = AppScope.read(context);
    final ok = await confirmDialog(
      context,
      title: l.artifactDeleteTitle(a.title.isEmpty ? l.untitled : a.title),
      body: l.artifactDeleteBody,
      cancel: l.cancel,
      confirm: l.artifactDelete,
      destructive: true,
    );
    if (ok != true || !mounted) return;
    try {
      await app.client.deleteArtifact(app.current!.orgId, a.id);
    } on ApiException catch (e) {
      // Already gone: it leaves the list all the same.
      if (e.status != 404) {
        if (mounted) _say(_refusal(l, e));
        return;
      }
    } catch (e) {
      if (mounted) _say(_refusal(l, e));
      return;
    }
    if (!mounted) return;
    Haptics.medium();
    setState(() => _rows.removeWhere((r) => r.id == a.id));
    widget.onDeleted?.call(a.id);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final app = AppScope.of(context);
    return Scaffold(
      appBar: widget.root
          ? AppBar(centerTitle: false, toolbarHeight: rootAppBarHeight, title: rootTitle(l.artifactsTitle))
          : AppBar(title: Text(l.artifactsTitle)),
      body: RefreshIndicator.adaptive(
        onRefresh: _load,
        child: ListView(
          padding: readablePadding(context, const EdgeInsets.fromLTRB(16, 8, 16, 24)),
          children: [
            if (!app.canWrite)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppCard(leftBar: context.pal.error, child: Text(l.readOnlyGrant)),
              ),
            _filtersBar(context, l),
            ..._body(context, l),
          ],
        ),
      ),
    );
  }

  Widget _filtersBar(BuildContext context, AppLocalizations l) {
    final p = context.pal;
    final kind = _filters.kind;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Segmented<bool>(
        items: [(false, l.artifactsScopeOrg), (true, l.artifactsScopeMine)],
        value: _filters.mine,
        onChanged: (v) => _setFilters(_filters.copyWith(mine: v)),
      ),
      const SizedBox(height: 8),
      Row(children: [
        Semantics(
          button: true,
          label: kind == null ? l.artifactsType : '${l.artifactsType}: ${artifactKindLabel(l, kind)}',
          excludeSemantics: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: _pickType,
            child: Container(
              constraints: const BoxConstraints(minHeight: 36),
              padding: const EdgeInsets.only(left: 12, right: 8),
              decoration: BoxDecoration(
                color: kind != null ? p.brandSoft : p.surface,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: kind != null ? p.accent : p.border),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(kind == null ? l.artifactsAllTypes : artifactKindLabel(l, kind),
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: kind != null ? p.brandText : p.ink)),
                Icon(AppIcons.keyboardArrowDown, size: 16, color: kind != null ? p.brandText : p.secondary),
              ]),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: SwitchListTile.adaptive(
            contentPadding: const EdgeInsets.only(left: 8),
            dense: true,
            title: Text(l.artifactsPublicOnly, maxLines: 2, style: const TextStyle(fontSize: 13.5)),
            value: _filters.publiclyShared,
            onChanged: (v) => _setFilters(_filters.copyWith(publiclyShared: v)),
          ),
        ),
      ]),
      const SizedBox(height: 8),
    ]);
  }

  List<Widget> _body(BuildContext context, AppLocalizations l) {
    if (_notEnabled) {
      return [StateView(icon: AppIcons.block, title: l.artifactNotEnabledTitle, body: l.artifactNotEnabledBody)];
    }
    if (_error != null) {
      return [StateView(icon: AppIcons.cloudOff, title: l.artifactsLoadFailed, actionLabel: l.tryAgain, onAction: _load)];
    }
    if (_loading) return [const Padding(padding: EdgeInsets.all(32), child: Center(child: Spinner()))];
    return [
      if (_rows.isEmpty)
        _filters.any
            ? StateView(
                icon: AppIcons.filterListOff,
                title: l.artifactsNoMatchesTitle,
                actionLabel: l.clearAll,
                onAction: () => _setFilters(const ArtifactFilters()))
            : StateView(icon: AppIcons.layersOutlined, title: l.artifactsEmptyTitle, body: l.artifactsPageEmptyBody)
      else
        // The Mac marks the artifact shown beside the list.
        ListenableBuilder(
          listenable: desktopNav ?? const AlwaysStoppedAnimation(0),
          builder: (context, _) => GroupCard(children: [
            for (final a in _rows)
              ArtifactPageRow(
                artifact: a,
                selected: desktopNav?.artifactsDetail?.artifactId == a.id,
                onTap: () => _open(a),
                onMenu: () => _menu(a),
              ),
          ]),
        ),
      if (_cursor != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Center(
            child: _loadingMore
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(width: 18, height: 18, child: Spinner(strokeWidth: 2)),
                  )
                : TextButton(onPressed: () => _load(more: true), child: Text(l.artifactsMore)),
          ),
        ),
    ];
  }
}

/// One row of the Artifacts page: kind icon, title, type · agent · updated · size, whether it is shared (in words,
/// not color alone) and a button for its actions (also a long press, and a right-click on the Mac).
class ArtifactPageRow extends StatelessWidget {
  const ArtifactPageRow({super.key, required this.artifact, required this.onTap, required this.onMenu, this.selected = false});
  final Artifact artifact;
  final VoidCallback onTap;
  final VoidCallback onMenu;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final a = artifact;
    final r = a.newest;
    final kind = a.kind;
    final meta = [
      if (kind != null) artifactKindLabel(l, kind),
      ?r?.agentName,
      if (a.updatedAt != null) relativeTime(a.updatedAt),
      if (r != null) formatBytes(r.totalBytes),
    ].join(' · ');
    final title = a.title.isEmpty ? l.untitled : a.title;
    return Material(
      color: selected ? p.brandSoft : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onMenu,
        onSecondaryTap: isMacOS ? onMenu : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
            child: Row(children: [
              Icon(artifactKindIcon(kind), size: 20, color: p.secondary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3)),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.tertiary)),
                  ],
                  if (a.sharedAny) ...[
                    const SizedBox(height: 4),
                    Row(children: [
                      Icon(a.sharedPublic ? AppIcons.public : AppIcons.groupOutlined, size: 12, color: p.secondary),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(a.sharedPublic ? l.artifactsSharedPublic : l.artifactsSharedOrg,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: p.secondary)),
                      ),
                    ]),
                  ],
                ]),
              ),
              IconButton(
                tooltip: l.artifactActionsFor(title),
                onPressed: onMenu,
                icon: Icon(AppIcons.moreVert, size: 20, color: p.secondary),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Home's Recent artifacts (phones; Q5): the three last updated, and All for the Artifacts page. Hidden on a
/// deployment without artifacts, and while there are none.
class RecentArtifacts extends StatefulWidget {
  const RecentArtifacts({super.key, this.refresh});

  /// Home's pull to refresh, which reads the section again.
  final ArtifactsRefresh? refresh;

  @override
  State<RecentArtifacts> createState() => _RecentArtifactsState();
}

class _RecentArtifactsState extends State<RecentArtifacts> {
  List<Artifact>? _rows;

  @override
  void initState() {
    super.initState();
    widget.refresh?._loaders.add(_load);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    widget.refresh?._loaders.remove(_load);
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final app = AppScope.read(context);
    final org = app.current?.orgId;
    if (org == null) return;
    try {
      final page = await app.client.artifacts(org, limit: 3);
      if (mounted) setState(() => _rows = page.artifacts.take(3).toList());
    } catch (_) {
      // Home stays as it was; the Artifacts page says what went wrong.
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final rows = _rows;
    if (rows == null || rows.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader(l.recentArtifacts, action: l.all, onAction: () => openArtifactsPage(context)),
      GroupCard(children: [
        for (final a in rows) ArtifactRow(artifact: a, onTap: () => openArtifact(context, a.id, title: a.title)),
      ]),
    ]);
  }
}

/// Reads Home's Recent artifacts again (pull to refresh); a no-op while the section isn't shown.
class ArtifactsRefresh {
  final Set<Future<void> Function()> _loaders = {};
  Future<void> run() => Future.wait([for (final l in [..._loaders]) l()]);
  void dispose() => _loaders.clear();
}

/// The Artifacts page pushed over the screen (a phone's Home).
Future<void> openArtifactsPage(BuildContext context) => push(context, const ArtifactsPage());
