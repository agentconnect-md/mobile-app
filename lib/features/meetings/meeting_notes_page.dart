import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/api/artifacts.dart';
import '../../core/api/meetings.dart';
import '../../core/artifacts/cache.dart';
import '../../core/auth/app_state.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/errors.dart';
import '../../ui/format.dart';
import '../../ui/icons.dart';
import '../../ui/adaptive.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../artifacts/artifact_open.dart';
import '../desktop/desktop_nav.dart';
import '../nav.dart';

/// "Meeting notes" on the Artifacts page, whose own list never holds notes. Shown once the deployment runs the
/// notetaker and there are notes this person can view. A new [refresh] looks again while there were none.
class MeetingNotesLink extends StatefulWidget {
  const MeetingNotesLink({super.key, this.refresh = 0});
  final int refresh;

  @override
  State<MeetingNotesLink> createState() => _MeetingNotesLinkState();
}

class _MeetingNotesLinkState extends State<MeetingNotesLink> {
  bool _any = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_look()));
  }

  @override
  void didUpdateWidget(MeetingNotesLink old) {
    super.didUpdateWidget(old);
    if (!_any && old.refresh != widget.refresh) unawaited(_look());
  }

  Future<void> _look() async {
    if (!mounted) return;
    final app = AppScope.read(context);
    final org = app.current?.orgId;
    if (org == null || !await ArtifactsAvailability.meetings(app.client)) return;
    try {
      final page = await app.client.meetingNotes(org, limit: 1);
      if (mounted && page.notes.isNotEmpty) setState(() => _any = true);
    } catch (_) {
      // The page stays as it was; the next refresh looks again.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_any) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(14, 0, 10, 0),
        onTap: () => push<void>(context, const MeetingNotesListPage()),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(children: [
            Icon(AppIcons.videocamOutlined, size: 20, color: p.secondary),
            const SizedBox(width: 12),
            Expanded(child: Text(l.meetingNotesTitle, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500))),
            Icon(AppIcons.chevronRight, color: p.tertiary),
          ]),
        ),
      ),
    );
  }
}

/// The meeting notes this person can view, most recently written first. One opens in the artifact viewer: beside
/// the list on the Mac, pushed on a phone.
class MeetingNotesListPage extends StatefulWidget {
  const MeetingNotesListPage({super.key});

  @override
  State<MeetingNotesListPage> createState() => _MeetingNotesListPageState();
}

class _MeetingNotesListPageState extends State<MeetingNotesListPage> {
  final List<MeetingNotesEntry> _rows = [];
  String? _cursor;
  bool _loading = true;
  bool _loadingMore = false;
  Object? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_load()));
  }

  Future<void> _load({bool more = false}) async {
    final app = AppScope.read(context);
    final org = app.current?.orgId;
    if (org == null) return;
    final gen = more ? _generation : ++_generation;
    setState(() => more ? _loadingMore = true : _error = null);
    try {
      final page = await app.client.meetingNotes(org, cursor: more ? _cursor : null);
      if (!mounted || gen != _generation) return;
      setState(() {
        if (!more) _rows.clear();
        // Notes written again between two pages move up, and would show twice.
        final known = {for (final r in _rows) r.artifactId};
        _rows.addAll(page.notes.where((n) => known.add(n.artifactId)));
        _cursor = page.nextCursor;
      });
    } catch (e) {
      if (!mounted || gen != _generation) return;
      if (more || _rows.isNotEmpty) {
        // The rows stay; the button or another pull tries again.
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text(AppLocalizations.of(context).meetingNotesLoadFailed)));
      } else {
        setState(() => _error = e);
      }
    } finally {
      if (mounted && gen == _generation) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  void _open(MeetingNotesEntry n) {
    final desktop = desktopNav;
    if (desktop != null) {
      return desktop.showArtifact(Artifact(id: n.artifactId, title: n.title, latestRevision: n.latestRevision));
    }
    openArtifact(context, n.artifactId, title: n.title);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.meetingNotesTitle)),
      body: RefreshIndicator.adaptive(
        onRefresh: _load,
        child: ListView(
          padding: readablePadding(context, EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom)),
          children: _body(context, l),
        ),
      ),
    );
  }

  List<Widget> _body(BuildContext context, AppLocalizations l) {
    final e = _error;
    if (e != null) {
      return [
        StateView(
          icon: AppIcons.cloudOff,
          title: l.meetingNotesLoadFailed,
          body: e is NetworkException ? errorText(l, e) : null,
          actionLabel: l.tryAgain,
          onAction: _load,
        ),
      ];
    }
    if (_loading) return [const Padding(padding: EdgeInsets.all(32), child: Center(child: Spinner()))];
    if (_rows.isEmpty) {
      return [StateView(icon: AppIcons.videocamOutlined, title: l.meetingNotesEmpty, body: l.meetingNotesEmptyBody)];
    }
    final data = AppScope.of(context).orgData;
    return [
      ListenableBuilder(
        listenable: Listenable.merge([data, desktopNav]),
        builder: (context, _) => GroupCard(children: [
          for (final n in _rows)
            _NotesRow(
              notes: n,
              agent: n.agentId == null ? null : data?.agent(n.agentId!)?.label,
              selected: desktopNav?.artifactsDetail?.artifactId == n.artifactId,
              onTap: () => _open(n),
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

class _NotesRow extends StatelessWidget {
  const _NotesRow({required this.notes, required this.agent, required this.selected, required this.onTap});
  final MeetingNotesEntry notes;
  final String? agent;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final written = notes.writtenAt;
    final meta = [?agent, if (written != null) agoText(AppLocalizations.of(context), written)].join(' · ');
    return Semantics(
      selected: selected,
      child: Material(
        color: selected ? p.brandSoft : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(notes.title.isEmpty ? AppLocalizations.of(context).untitledMeeting : notes.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500, height: 1.3)),
                    if (meta.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: mono(context, size: 12)),
                    ],
                  ]),
                ),
                const SizedBox(width: 8),
                Icon(AppIcons.chevronRight, color: p.tertiary),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
