import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/sidechain_home_page.dart';
import 'package:sail_ui/shell/sidechain_module.dart';

typedef _Page = ({String label, SailSVGAsset icon, int index});

/// The modern layout of a sidechain app: the side nav, or the tab bar of a narrow window, and a bar over the page.
class ModernSidechainShell extends StatelessWidget {
  final SidechainModule module;
  final int activeIndex;
  final void Function(int index) onSelect;

  /// The node and network controls, at the right of the bar.
  final List<Widget> status;
  final VoidCallback onSearch;

  /// Dims the nav and hides the bars, while the user edits the home page.
  final bool locked;
  final Widget child;

  const ModernSidechainShell({
    super.key,
    required this.module,
    required this.activeIndex,
    required this.onSelect,
    required this.status,
    required this.onSearch,
    this.locked = false,
    required this.child,
  });

  /// The pages in on-screen order, in groups with a line between them.
  List<List<_Page>> get _groups {
    final index = ShellTabIndex.of(module);
    return [
      [
        (label: module.homeTabLabel, icon: SailSVGAsset.house, index: index.homepage),
        (label: 'Explorer', icon: SailSVGAsset.search, index: index.explorer),
        for (final (n, tab) in module.tabs.indexed)
          (
            label: tab.label,
            icon: tab.icon ?? tab.modernIcon ?? _actionIcon(n) ?? SailSVGAsset.layers,
            index: index.chainTab(n),
          ),
      ],
      [
        (label: 'Parent Chain', icon: SailSVGAsset.arrowRightLeft, index: index.parentChain),
      ],
      [
        (label: 'Console', icon: SailSVGAsset.iconTerminal, index: index.console),
        (label: 'Settings', icon: SailSVGAsset.settings, index: index.settings),
      ],
    ];
  }

  SailSVGAsset? _actionIcon(int tab) => module.homeActions.where((action) => action.chainTab == tab).firstOrNull?.icon;

  bool _selected(int page) {
    final parents = ShellTabIndex.of(module).parentChainTabs;
    return page == activeIndex || (parents.contains(page) && parents.contains(activeIndex));
  }

  @override
  Widget build(BuildContext context) {
    final phone = SailStyleValues.phoneLayout(context);
    final page = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!locked)
          Padding(
            padding: phone
                ? const EdgeInsets.fromLTRB(modernGap, 8, modernGap, 8)
                : const EdgeInsets.fromLTRB(modernPageMargin, modernGap, modernPageMargin, modernGap),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: modernGap,
              runSpacing: 8,
              children: [
                const BottomNavBalance(),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ...status,
                    ModernRoundButton(
                      icon: SailSVGAsset.search,
                      tooltip: 'Search',
                      onTap: () async => onSearch(),
                    ),
                    const ModernBell(),
                  ],
                ),
              ],
            ),
          ),
        Expanded(
          child: QtPageInsets(insets: phone ? modernPhoneInsets : modernDesktopInsets, child: child),
        ),
      ],
    );
    if (phone) {
      return ModernTabPage(bar: locked ? null : _tabs(context), child: page);
    }
    return ModernSideNav(
      locked: locked,
      items: [
        for (final (n, group) in _groups.indexed) ...[
          if (n > 0) const ModernNavDivider(),
          for (final page in group)
            ModernNavPage(
              label: page.label,
              icon: page.icon,
              selected: _selected(page.index),
              onTap: () => onSelect(page.index),
            ),
        ],
      ],
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: ModernColumns.maxContentWidth),
          child: page,
        ),
      ),
    );
  }

  Widget _tabs(BuildContext context) {
    final [[home, explorer, ...tools], [parent], node] = _groups;
    final more = [...tools, ...node];
    return ModernTabRow(
      tabs: [
        for (final page in [home, explorer, parent])
          ModernTab(
            label: page.label,
            icon: page.icon,
            selected: _selected(page.index),
            onTap: () => onSelect(page.index),
          ),
        ModernTab(
          label: 'More',
          icon: SailSVGAsset.ellipsis,
          selected: more.any((page) => _selected(page.index)),
          onTap: () => unawaited(
            showSailSidePanel(
              context,
              (context, close) => ModernPanel(
                title: 'More',
                close: close,
                children: [
                  for (final page in more)
                    ModernRow(
                      icon: page.icon,
                      title: page.label,
                      onTap: () async {
                        await close();
                        onSelect(page.index);
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
