import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/api/models.dart';
import '../../core/auth/app_state.dart';
import '../../core/session_titles.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../chat/agent_picker.dart';
import '../desktop/desktop_nav.dart';
import '../nav.dart';
import 'access_notice.dart';
import 'session_filters.dart';
import 'session_tile.dart';
import '../../ui/icons.dart';
import '../../ui/adaptive.dart';

/// Conversations, newest first, with paging and the design's filter: Agent /
/// Integration / Channel / Trigger dropdowns, the match count and "Clear all".
class SessionsScreen extends StatefulWidget {
  const SessionsScreen({super.key});
  @override
  State<SessionsScreen> createState() => _SessionsScreenState();
}

class _SessionsScreenState extends State<SessionsScreen> {
  SessionFilterController? _filter;
  List<Conversation> _items = [];
  String? _cursor;
  bool _degraded = false;
  List<SessionAccessIssue> _accessIssues = const [];
  bool _loading = true;
  bool _loadingMore = false;
  Object? _error;
  StreamSubscription<dynamic>? _sub;
  Timer? _debounce;
  bool _started = false;
  SessionTitles? _titles;
  int _gen = 0;

  /// [ReadState.tick] when the list was requested.
  int _asOf = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final app = AppScope.read(context);
    final acc = app.current;
    if (acc != null) _filter = SessionFilterController(app.client, acc.orgId)..addListener(_onFilter);
    _titles = app.orgData?.titles?..addListener(_renamed);
    _sub = app.live?.events.listen((_) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 700), () {
        if (mounted) {
          _load(silent: true);
          _filter?.loadFacets();
        }
      });
    });
    _load();
    _filter?.loadFacets();
  }

  @override
  void dispose() {
    _titles?.removeListener(_renamed);
    _sub?.cancel();
    _debounce?.cancel();
    _filter?.dispose();
    super.dispose();
  }

  /// A rename made here or in the open conversation: its row follows without a reload, which would drop later pages.
  void _renamed() {
    final titles = _titles!;
    if (mounted) setState(() => _items = titles.applyAll(_items, titles.tick - 1));
  }

  List<Conversation> _titled(List<Conversation> list, int asOf) => _titles?.applyAll(list, asOf) ?? list;

  SessionFilters _applied = const SessionFilters();
  SessionFilters get _filters => _filter?.filters ?? const SessionFilters();

  void _onFilter() {
    if (!mounted) return;
    if (_filters != _applied) {
      _load();
    } else {
      setState(() {});
    }
  }

  Future<void> _load({bool silent = false}) async {
    final app = AppScope.read(context);
    final acc = app.current;
    if (acc == null) return;
    final gen = ++_gen;
    final filters = _filters;
    final changed = filters != _applied;
    _applied = filters;
    setState(() {
      _loadingMore = false;
      if (!silent) _loading = true;
      if (changed) {
        _items = [];
        _cursor = null;
        _error = null;
        _degraded = false;
        _accessIssues = const [];
      }
    });
    final asOf = app.reads?.tick ?? 0;
    final titlesAsOf = _titles?.tick ?? 0;
    try {
      final page = await app.client.conversations(acc.orgId, filters: filters);
      if (!mounted || gen != _gen) return;
      _filter?.setTotal(page.total);
      setState(() {
        _asOf = asOf;
        _items = _titled(page.conversations, titlesAsOf);
        _cursor = page.nextCursor;
        _degraded = page.degraded;
        _accessIssues = page.accessIssues;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || gen != _gen) return;
      if (silent && _items.isNotEmpty) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _more() async {
    if (_loading || _loadingMore || _cursor == null) return;
    final app = AppScope.read(context);
    final gen = _gen;
    final titlesAsOf = _titles?.tick ?? 0;
    setState(() => _loadingMore = true);
    try {
      final page = await app.client
          .conversations(app.current!.orgId, cursor: _cursor, filters: _applied);
      if (!mounted || gen != _gen) return;
      final keys = _items.map((c) => c.key).toSet();
      setState(() {
        _items = [
          ..._items,
          ..._titled(page.conversations, titlesAsOf).where((c) => !keys.contains(c.key)),
        ];
        _cursor = page.nextCursor;
        _degraded = _degraded || page.degraded;
        _accessIssues = [..._accessIssues, ...page.accessIssues];
      });
    } catch (_) {
      // keep what we have
    } finally {
      if (mounted && gen == _gen) setState(() => _loadingMore = false);
    }
  }

  Future<void> _newChat() async {
    final agents = await pickAgents(context);
    if (agents != null && agents.isNotEmpty && mounted) openNewRoom(context, agents);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final app = AppScope.of(context);
    final previews = app.previews;
    final filters = _filters;
    final shown = _items;
    Widget list;
    if (_loading && _items.isEmpty) {
      list = const Padding(padding: EdgeInsets.all(40), child: Center(child: Spinner()));
    } else if (_error != null && _items.isEmpty) {
      list = StateView(
        icon: AppIcons.cloudOff,
        title: l.convErrorTitle,
        body: _error is NetworkException ? l.errNetwork : l.pullToRetry,
        actionLabel: l.tryAgain,
        onAction: _load,
      );
    } else if (shown.isEmpty) {
      list = !filters.active
          ? StateView(
              icon: AppIcons.chatBubbleOutline,
              title: l.convEmptyTitle,
              body: l.convEmptyBody,
              actionLabel: l.newChat,
              onAction: _newChat)
          : StateView(
              icon: AppIcons.filterListOff,
              title: l.filteredEmptyTitle,
              body: l.filteredEmptyBody);
    } else {
      // The Mac marks the conversation shown beside the list.
      final desktop = desktopNav;
      final reads = app.reads;
      list = ListenableBuilder(
        listenable: Listenable.merge([previews, desktop, reads]),
        builder: (context, _) => GroupCard(children: [
          for (final c in shown)
            SessionTile(
                conversation: c,
                preview: true,
                onTap: () => openConversation(context, c),
                selected: desktop?.showsConversation(c) ?? false,
                unread: reads?.conversationUnread(c, _asOf) ?? false),
        ]),
      );
    }
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        toolbarHeight: rootAppBarHeight,
        title: rootTitle(l.sessionsTitle),
        actions: [
          IconButton(tooltip: l.newChat, onPressed: _newChat, icon: Icon(AppIcons.editSquare)),
          const SizedBox(width: 4),
        ],
      ),
      body: RefreshIndicator.adaptive(
        onRefresh: () async {
          await Future.wait([_load(), if (_filter != null) _filter!.loadFacets()]);
        },
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (n.metrics.pixels > n.metrics.maxScrollExtent - 400) _more();
            return false;
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            // The Mac: a readable width when the list has the whole column.
            padding: readablePadding(context, const EdgeInsets.fromLTRB(16, 12, 16, 24)),
            children: [
              if (_filter != null) ...[
                SessionFilterBar(
                  ctl: _filter!,
                  who: FilterContext(
                    agents: app.orgData?.agents ?? const [],
                    userId: app.current?.userId,
                    userName: app.current?.userName,
                  ),
                ),
                const SizedBox(height: 4),
              ],
              if (_degraded)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: AppCard(
                    leftBar: p.paused,
                    padding: const EdgeInsets.all(12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
                      for (final line in accessNoticeLines(l, _accessIssues))
                        Text(line, style: TextStyle(color: p.paused, fontWeight: FontWeight.w500)),
                    ]),
                  ),
                ),
              list,
              if (_loadingMore)
                const Padding(padding: EdgeInsets.all(16), child: Center(child: Spinner())),
            ],
          ),
        ),
      ),
    );
  }
}
