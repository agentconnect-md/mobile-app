import 'package:flutter/cupertino.dart' show CupertinoLocalizations;
import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'icons.dart';
import 'platform.dart';
import 'theme.dart';

/// Home · Agents · Sessions · Artifacts. iOS: the system-style tab bar ([IosTabBar]:
/// 49 pt above the home indicator, a filled glyph and the brand color for the
/// selected tab, 10 pt labels). Elsewhere: the Material navigation bar.
class AppTabBar extends StatelessWidget {
  const AppTabBar(
      {super.key, required this.index, required this.onSelected, this.pendingApprovals = 0, this.unreadChats = 0});
  final int index;
  final ValueChanged<int> onSelected;

  /// Badge on Home: approval requests waiting.
  final int pendingApprovals;

  /// Badge on Sessions: the member's own web chats with unread activity.
  final int unreadChats;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final n = pendingApprovals;
    Widget home(IconData icon) => Badge(isLabelVisible: n > 0, label: Text('$n'), child: Icon(icon));
    final u = unreadChats;
    Widget sessions(IconData icon) => Badge(isLabelVisible: u > 0, label: Text('$u'), child: Icon(icon));
    if (isIOS) {
      final p = context.pal;
      return IosTabBar(
        currentIndex: index,
        onTap: onSelected,
        backgroundColor: p.surface,
        activeColor: p.accent,
        inactiveColor: p.secondary,
        borderColor: p.hairline,
        items: [
          (icon: home(AppIcons.homeOutlined), activeIcon: home(AppIcons.homeSelected), label: l.tabHome),
          (icon: Icon(AppIcons.smartToyOutlined), activeIcon: Icon(AppIcons.smartToyOutlined), label: l.tabAgents),
          (icon: sessions(AppIcons.forumOutlined), activeIcon: sessions(AppIcons.forumSelected), label: l.tabSessions),
          (icon: Icon(AppIcons.layersOutlined), activeIcon: Icon(AppIcons.layersSelected), label: l.tabArtifacts),
        ],
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(border: Border(top: BorderSide(color: Theme.of(context).dividerColor))),
      child: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: onSelected,
        destinations: [
          NavigationDestination(
            icon: home(AppIcons.homeOutlined),
            selectedIcon: home(AppIcons.homeOutlined),
            label: l.tabHome,
          ),
          NavigationDestination(icon: Icon(AppIcons.smartToyOutlined), label: l.tabAgents),
          NavigationDestination(icon: sessions(AppIcons.forumOutlined), label: l.tabSessions),
          NavigationDestination(icon: Icon(AppIcons.layersOutlined), label: l.tabArtifacts),
        ],
      ),
    );
  }
}

/// One tab of [IosTabBar].
typedef IosTab = ({Widget icon, Widget activeIcon, String label});

/// The iOS tab bar, laid out as UIKit's: a 49 pt row above the home indicator
/// inset, each tab a 25 pt glyph 7 pt under the top edge and a 10 pt label under
/// it whose line ends 1 pt above the inset.
///
/// `CupertinoTabBar` centers the glyph in what the label leaves and keeps the
/// label 4 pt off the bottom, so the glyph sat 3.5 pt under the hairline and the
/// whole tab about 3 pt higher than a native one, the extra gap ending up in the
/// band over the home indicator.
///
/// Larger text does not grow the bar, as UITabBar's labels do not: at the
/// accessibility sizes a long press shows the tab in the large content viewer
/// (a glyph and label in the middle of the screen), and lifting the finger
/// selects the tab under it.
class IosTabBar extends StatefulWidget {
  const IosTabBar({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onTap,
    required this.backgroundColor,
    required this.activeColor,
    required this.inactiveColor,
    required this.borderColor,
  });

  final List<IosTab> items;
  final int currentIndex;
  final ValueChanged<int> onTap;
  final Color backgroundColor, activeColor, inactiveColor, borderColor;

  /// The row above the home indicator inset, as UITabBar's.
  static const double height = 49;

  /// From the top edge to the top of the glyph.
  static const double iconTop = 7;
  static const double iconSize = 25;

  /// From the end of the label's line to the inset (or the screen's bottom).
  static const double labelBottom = 1;

  /// Body text at the first accessibility size (AX1) is 28 pt against 17 pt at the default size: from there on
  /// the system offers the large content viewer.
  static bool largeContent(BuildContext context) => MediaQuery.textScalerOf(context).scale(17) >= 28;

  static const _label =
      TextStyle(fontFamily: sansFamily, fontSize: 10, fontWeight: FontWeight.w500, letterSpacing: -0.1);

  @override
  State<IosTabBar> createState() => _IosTabBarState();
}

class _IosTabBarState extends State<IosTabBar> {
  /// The tab the large content viewer shows, while a finger is held on the bar.
  final _viewing = ValueNotifier<int?>(null);
  OverlayEntry? _viewer;

  @override
  void dispose() {
    _hideViewer();
    _viewing.dispose();
    super.dispose();
  }

  int _indexAt(Offset local, double width) =>
      (local.dx / (width / widget.items.length)).floor().clamp(0, widget.items.length - 1);

  void _showViewer(int index) {
    _viewing.value = index;
    if (_viewer != null) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    _viewer = OverlayEntry(
      builder: (_) => ValueListenableBuilder<int?>(
        valueListenable: _viewing,
        builder: (context, i, _) => i == null
            ? const SizedBox.shrink()
            : _LargeContentViewer(tab: widget.items[i], active: i == widget.currentIndex, bar: widget),
      ),
    );
    overlay.insert(_viewer!);
  }

  void _hideViewer() {
    _viewer?.remove();
    _viewer = null;
    _viewing.value = null;
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewPaddingOf(context).bottom;
    final words = CupertinoLocalizations.of(context);
    final large = IosTabBar.largeContent(context);
    final items = widget.items;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: widget.backgroundColor,
        border: Border(top: BorderSide(color: widget.borderColor, width: 0.5)),
      ),
      child: Padding(
        padding: EdgeInsets.only(bottom: inset),
        child: SizedBox(
          height: IosTabBar.height,
          // UITabBar's labels and badges keep their size at every text size.
          child: MediaQuery.withNoTextScaling(
            child: LayoutBuilder(
              builder: (context, box) => GestureDetector(
                onLongPressStart: large ? (d) => _showViewer(_indexAt(d.localPosition, box.maxWidth)) : null,
                onLongPressMoveUpdate: large ? (d) => _viewing.value = _indexAt(d.localPosition, box.maxWidth) : null,
                onLongPressEnd: large
                    ? (d) {
                        final i = _viewing.value;
                        _hideViewer();
                        if (i != null) widget.onTap(i);
                      }
                    : null,
                onLongPressCancel: large ? _hideViewer : null,
                child: Row(children: [
                  for (final (i, tab) in items.indexed)
                    Expanded(
                      // Part of a text field's tap region, so changing tabs does not
                      // close the keyboard first.
                      child: TextFieldTapRegion(
                        child: Semantics(
                          container: true,
                          button: true,
                          selected: i == widget.currentIndex,
                          hint: words.tabSemanticsLabel(tabIndex: i + 1, tabCount: items.length),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => widget.onTap(i),
                            child: _tab(tab, i == widget.currentIndex),
                          ),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _tab(IosTab tab, bool active) {
    final color = active ? widget.activeColor : widget.inactiveColor;
    return IconTheme.merge(
      data: IconThemeData(color: color, size: IosTabBar.iconSize),
      child: Padding(
        padding: const EdgeInsets.only(bottom: IosTabBar.labelBottom),
        child: Column(children: [
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.only(top: IosTabBar.iconTop),
                child: active ? tab.activeIcon : tab.icon,
              ),
            ),
          ),
          Text(tab.label,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: IosTabBar._label.copyWith(color: color)),
        ]),
      ),
    );
  }
}

/// UIKit's large content viewer for one tab: its glyph and label, large, on a rounded panel in the middle of the
/// screen. It only shows; the bar under the finger takes the touches.
class _LargeContentViewer extends StatelessWidget {
  const _LargeContentViewer({required this.tab, required this.active, required this.bar});
  final IosTab tab;
  final bool active;
  final IosTabBar bar;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final color = active ? bar.activeColor : p.ink;
    return IgnorePointer(
      child: Center(
        child: Container(
          key: const ValueKey('large-content-viewer'),
          constraints: const BoxConstraints(minWidth: 180, maxWidth: 280, minHeight: 180),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: p.border),
            boxShadow: [BoxShadow(color: p.shadow, blurRadius: 24, offset: const Offset(0, 8))],
          ),
          // Above the routes, where no Material gives text its style.
          child: Material(
            type: MaterialType.transparency,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              IconTheme.merge(
                data: IconThemeData(color: color, size: 80),
                child: active ? tab.activeIcon : tab.icon,
              ),
              const SizedBox(height: 12),
              Text(tab.label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(fontFamily: sansFamily, fontSize: 28, fontWeight: FontWeight.w500, color: color)),
            ]),
          ),
        ),
      ),
    );
  }
}
