import 'package:flutter/cupertino.dart' show CupertinoLocalizations;
import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'icons.dart';
import 'platform.dart';
import 'theme.dart';

/// Home · Agents · Sessions · Infra. iOS: the system-style tab bar ([IosTabBar]:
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
          (icon: Icon(AppIcons.dnsOutlined), activeIcon: Icon(AppIcons.dnsSelected), label: l.tabInfra),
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
          NavigationDestination(icon: Icon(AppIcons.dnsOutlined), label: l.tabInfra),
        ],
      ),
    );
  }
}

/// One tab of [IosTabBar].
typedef IosTab = ({Widget icon, Widget activeIcon, String label});

/// The iOS tab bar, laid out as UIKit's: a 49 pt row above the home indicator
/// inset, each tab a 25 pt glyph 7 pt below the top edge and a 10 pt label under
/// it whose line ends 1 pt above the inset.
///
/// `CupertinoTabBar` centers the glyph in what the label leaves and keeps the
/// label 4 pt off the bottom, so the glyph sat 3.5 pt under the hairline and the
/// whole tab about 3 pt higher than a native one, the extra gap ending up in the
/// band over the home indicator.
class IosTabBar extends StatelessWidget {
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

  static const _label =
      TextStyle(fontFamily: sansFamily, fontSize: 10, fontWeight: FontWeight.w500, letterSpacing: -0.1);

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewPaddingOf(context).bottom;
    final words = CupertinoLocalizations.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: backgroundColor,
        border: Border(top: BorderSide(color: borderColor, width: 0.5)),
      ),
      child: Padding(
        padding: EdgeInsets.only(bottom: inset),
        child: SizedBox(
          height: height,
          child: Row(children: [
            for (final (i, tab) in items.indexed)
              Expanded(
                // Part of a text field's tap region, so changing tabs does not
                // close the keyboard first.
                child: TextFieldTapRegion(
                  child: Semantics(
                    container: true,
                    button: true,
                    selected: i == currentIndex,
                    hint: words.tabSemanticsLabel(tabIndex: i + 1, tabCount: items.length),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onTap(i),
                      child: _tab(tab, i == currentIndex),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _tab(IosTab tab, bool active) {
    final color = active ? activeColor : inactiveColor;
    return IconTheme.merge(
      data: IconThemeData(color: color, size: iconSize),
      child: Padding(
        padding: const EdgeInsets.only(bottom: labelBottom),
        child: Column(children: [
          // The glyph keeps its place under the top edge; larger text takes
          // its room from this space rather than running off the bar.
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.only(top: iconTop),
                child: active ? tab.activeIcon : tab.icon,
              ),
            ),
          ),
          Text(tab.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _label.copyWith(color: color)),
        ]),
      ),
    );
  }
}
