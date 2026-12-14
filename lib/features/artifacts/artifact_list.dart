import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/api/artifacts.dart';
import '../../core/artifacts/cache.dart';
import '../../core/auth/app_state.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/format.dart';
import '../../ui/icons.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../desktop/desktop_nav.dart';
import '../files/file_kind.dart';
import 'artifact_card.dart';
import 'artifact_open.dart';
import 'artifacts_page.dart';

/// The artifacts a session published or updated, most recently updated first (`listSessionArtifacts`), then All
/// artifacts: the workspace sheet's Artifacts segment, the Mac side panel's Artifacts tab.
class SessionArtifacts extends StatefulWidget {
  const SessionArtifacts({super.key, required this.sessionId, this.onOpen});
  final String sessionId;

  /// Opens one; default a viewer page of its own.
  final void Function(Artifact a)? onOpen;

  @override
  State<SessionArtifacts> createState() => _SessionArtifactsState();
}

class _SessionArtifactsState extends State<SessionArtifacts> {
  final List<Artifact> _rows = [];
  String? _cursor;
  bool _loading = true;
  bool _loadingMore = false;
  bool _notEnabled = false;
  Object? _error;
  int _generation = 0;
  late final StreamSubscription<ArtifactChange> _changes;

  @override
  void initState() {
    super.initState();
    _changes = ArtifactCache.changes.where((c) => c.revisionChanged).listen((_) => unawaited(_load()));
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _changes.cancel();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    if (!mounted) return;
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
      final page = await app.client.sessionArtifacts(org, widget.sessionId, cursor: more ? _cursor : null);
      if (!mounted || gen != _generation) return;
      final cache = ArtifactCache.of(app.client, org, widget.sessionId);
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

  void _open(Artifact a) {
    final open = widget.onOpen;
    if (open != null) return open(a);
    openArtifact(context, a.id, sessionId: widget.sessionId, title: a.title);
  }

  /// The Artifacts page: the Mac's sidebar destination, pushed on a phone.
  void _all() {
    final nav = desktopNav;
    if (nav != null) return nav.go(DesktopNav.artifacts);
    openArtifactsPage(context);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    if (_notEnabled) {
      return StateView(icon: AppIcons.block, title: l.artifactNotEnabledTitle, body: l.artifactNotEnabledBody);
    }
    if (_error != null) {
      return StateView(icon: AppIcons.cloudOff, title: l.artifactsLoadFailed, actionLabel: l.tryAgain, onAction: _load);
    }
    if (_loading) return const Center(child: Spinner());
    return RefreshIndicator.adaptive(
      onRefresh: _load,
      child: _rows.isEmpty
          ? StateView(icon: AppIcons.layersOutlined, title: l.artifactsEmptyTitle, body: l.artifactsEmptyBody)
          : ListView(
              padding: readablePadding(context, const EdgeInsets.fromLTRB(16, 12, 16, 24)),
              children: [
                GroupCard(children: [for (final a in _rows) ArtifactRow(artifact: a, onTap: () => _open(a))]),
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
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Center(child: TextButton(onPressed: _all, child: Text(l.allArtifacts))),
                ),
              ],
            ),
    );
  }
}

/// One artifact in a list: kind icon, title, latest revision, kind, size and when it was updated.
class ArtifactRow extends StatelessWidget {
  const ArtifactRow({super.key, required this.artifact, required this.onTap});
  final Artifact artifact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final a = artifact;
    final r = a.newest;
    final meta = [
      if (r != null) artifactKindLabel(l, r.kind),
      if (r != null) formatBytes(r.totalBytes),
      if (r?.agentName != null) r!.agentName!,
      if (a.updatedAt != null) relativeTime(a.updatedAt),
    ].join(' · ');
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Row(children: [
            Icon(artifactKindIcon(r?.kind), size: 20, color: p.secondary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(a.title.isEmpty ? l.untitled : a.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3)),
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.tertiary)),
                ],
              ]),
            ),
            const SizedBox(width: 8),
            Text(l.artifactRevisionShort(a.latestRevision), style: mono(context, size: 12)),
          ]),
        ),
      ),
    );
  }
}
