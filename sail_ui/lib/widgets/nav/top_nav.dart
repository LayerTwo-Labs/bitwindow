import 'dart:math';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:sail_ui/sail_ui.dart';

/// The gap between two top nav tabs.
const double topNavTabGap = 6;

class TopNav extends StatefulWidget implements PreferredSizeWidget {
  final List<TopNavRoute> routes;
  final bool leadingPadding;
  final Widget? leadingWidget;
  final Widget? endWidget;
  final bool showBell;

  /// Dims the bar and blocks its taps, while the user edits the homepage.
  final bool locked;

  const TopNav({
    super.key,
    required this.routes,
    this.leadingPadding = true,
    this.leadingWidget,
    this.endWidget,
    this.showBell = true,
    this.locked = false,
    this.height = 53,
  });

  final double height;

  @override
  Size get preferredSize => Size.fromHeight(height);

  @override
  State<TopNav> createState() => _TopNavState();
}

class _TopNavState extends State<TopNav> {
  @override
  Widget build(BuildContext context) {
    final theme = context.sailTheme;

    if (SailStyleValues.phoneLayout(context)) {
      return _PhoneTopNav(
        locked: widget.locked,
        leadingWidget: widget.leadingWidget,
        endWidget: widget.endWidget,
      );
    }

    return PreferredSize(
      preferredSize: Size.fromHeight(widget.height),
      child: Builder(
        builder: (context) {
          final tabsRouter = AutoTabsRouter.of(context);

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IgnorePointer(
                ignoring: widget.locked,
                child: Opacity(
                  opacity: widget.locked ? 0.4 : 1,
                  child: Padding(
                    padding: EdgeInsets.only(
                      left: widget.leadingPadding ? 16 : 0,
                      bottom: 4,
                    ),
                    child: SailRow(
                      spacing:
                          (SailStyleValues.compactBars(context)
                              ? min(16, theme.chrome.density.topNavSpacing)
                              : theme.chrome.density.topNavSpacing) /
                          theme.chrome.density.spacingScale,
                      mainAxisAlignment: MainAxisAlignment.start,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        if (widget.leadingWidget != null) widget.leadingWidget!,
                        // Shrinks the tabs, rather than overflow, when the bar runs out of room.
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: topNavTabGap,
                                children: [
                                  for (final entry in widget.routes.asMap().entries) ...[
                                    if (entry.value.separatorBefore)
                                      TopNavSeparator(height: theme.chrome.density.topNavFontSize + 10),
                                    QtTab(
                                      label: entry.value.label,
                                      icon: entry.value.icon,
                                      active: entry.value.activeAt(entry.key, tabsRouter.activeIndex),
                                      onTap: !entry.value.enabled
                                          ? null
                                          : () {
                                              if (entry.value.onTap != null) {
                                                entry.value.onTap!();
                                              } else {
                                                tabsRouter.setActiveIndex(entry.key);
                                              }
                                            },
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (widget.endWidget != null) widget.endWidget!,
                        if (widget.showBell) const NotificationBell(),
                      ],
                    ),
                  ),
                ),
              ),
              Divider(height: 1, thickness: 1, color: theme.colors.divider),
            ],
          );
        },
      ),
    );
  }
}

/// The phone top bar: the side nav button, the leading widget, the end widget and the bell.
class _PhoneTopNav extends StatelessWidget {
  final bool locked;
  final Widget? leadingWidget;
  final Widget? endWidget;

  const _PhoneTopNav({required this.locked, this.leadingWidget, this.endWidget});

  @override
  Widget build(BuildContext context) {
    final theme = context.sailTheme;
    return SafeArea(
      bottom: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IgnorePointer(
            ignoring: locked,
            child: Opacity(
              opacity: locked ? 0.4 : 1,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: SailRow(
                  spacing: 8,
                  children: [
                    SailButton(
                      variant: ButtonVariant.icon,
                      icon: SailSVGAsset.menu,
                      // The square icon box needs a thinner pad to keep the phone bar at 53 px.
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10.5),
                      onPressed: () async => Scaffold.of(context).openDrawer(),
                    ),
                    Expanded(
                      child: Align(alignment: Alignment.centerLeft, child: leadingWidget),
                    ),
                    ?endWidget,
                    const NotificationBell(),
                  ],
                ),
              ),
            ),
          ),
          Divider(height: 1, thickness: 1, color: theme.colors.divider),
        ],
      ),
    );
  }
}

/// The phone side nav: the top nav routes as a list, then one section per menu, with icon routes at the bottom.
class TopNavDrawer extends StatelessWidget {
  final List<TopNavRoute> routes;

  /// The menu bar menus. Each [PlatformMenu] shows as a section of its items.
  final List<PlatformMenuItem> menus;

  const TopNavDrawer({super.key, required this.routes, this.menus = const []});

  @override
  Widget build(BuildContext context) {
    final theme = context.sailTheme;
    final tabsRouter = AutoTabsRouter.of(context);
    final entries = routes.asMap().entries.toList();

    Widget item(MapEntry<int, TopNavRoute> entry) {
      final route = entry.value;
      final active = route.activeAt(entry.key, tabsRouter.activeIndex);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          Navigator.of(context).pop();
          if (route.onTap != null) {
            route.onTap!();
          } else {
            tabsRouter.setActiveIndex(entry.key);
          }
        },
        child: SizedBox(
          height: 48,
          child: Align(
            alignment: Alignment.centerLeft,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: active ? theme.chrome.navIndicator ?? Colors.orange : Colors.transparent,
                  ),
                ),
              ),
              child: SailText.primary16(
                route.label ?? route.drawerLabel ?? '',
                color: active ? theme.colors.activeNavText : theme.colors.inactiveNavText,
              ),
            ),
          ),
        ),
      );
    }

    return Drawer(
      width: 288,
      backgroundColor: theme.colors.backgroundSecondary,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(
          right: theme.chrome.radiusLarge.topRight,
        ),
        side: BorderSide(color: theme.colors.border),
      ),
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 40, 24, 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: max(0, constraints.maxHeight - 64)),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final entry in entries.where((e) => !e.value.inDrawerFooter)) item(entry),
                    for (final menu in menus.whereType<PlatformMenu>()) _DrawerMenuSection(menu: menu),
                    const Spacer(),
                    for (final entry in entries.where((e) => e.value.inDrawerFooter)) item(entry),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DrawerMenuSection extends StatelessWidget {
  final PlatformMenu menu;

  const _DrawerMenuSection({required this.menu});

  @override
  Widget build(BuildContext context) {
    final theme = context.sailTheme;
    final items = flatMenuItems(menu.menus).toList();
    if (items.isEmpty) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 4),
          child: SailText.primary10(menu.label.toUpperCase(), color: theme.colors.textSecondary),
        ),
        for (final item in items)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: item.onSelected == null
                ? null
                : () {
                    Navigator.of(context).pop();
                    item.onSelected!();
                  },
            child: SizedBox(
              height: 36,
              child: Align(
                alignment: Alignment.centerLeft,
                child: SailText.primary13(
                  item.label,
                  color: item.onSelected == null ? theme.colors.textTertiary : null,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class TopNavRoute {
  final String? label;
  final VoidCallback? onTap;
  final SailSVGAsset? icon;
  final int? optionalKey;

  /// The side nav name of a route that the top nav shows as an icon.
  final String? drawerLabel;

  /// Puts the route at the bottom of the side nav.
  final bool drawerFooter;

  /// More tab indexes that show this route as active.
  final List<int> alsoActiveFor;

  /// False dims the tab and ignores its taps.
  final bool enabled;

  /// Draws a divider before the tab.
  final bool separatorBefore;

  const TopNavRoute({
    this.label,
    this.onTap,
    this.icon,
    this.optionalKey,
    this.drawerLabel,
    this.drawerFooter = false,
    this.alsoActiveFor = const [],
    this.enabled = true,
    this.separatorBefore = false,
  }) : assert(label != null || icon != null, 'Set a label, an icon or both');

  bool get inDrawerFooter => drawerFooter || label == null;

  bool activeAt(int position, int activeIndex) =>
      activeIndex == (optionalKey ?? position) || alsoActiveFor.contains(activeIndex);
}

TextStyle _qtTabTextStyle(SailThemeData theme, Color color) => SailStyleValues.thirteen.copyWith(
  fontSize: theme.chrome.density.topNavFontSize,
  fontWeight: SailStyleValues.boldWeight,
  color: color,
  fontFamily: theme.chrome.textFamily(),
);

/// The height of a [QtTab] with a label, in the theme and text scale of [context].
double qtTabHeight(BuildContext context) {
  final theme = context.sailTheme;
  final text = TextPainter(
    text: TextSpan(text: 'Ag', style: _qtTabTextStyle(theme, theme.colors.text)),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final height = max(text.height, theme.chrome.density.topNavFontSize + 2) + 2 * 4 + 2;
  text.dispose();
  return height;
}

/// A top nav tab: an icon and a label in a faint rounded outline. The active tab's box is highlighted.
class QtTab extends StatefulWidget {
  final String? label;
  final SailSVGAsset? icon;
  final bool active;

  /// Null dims the tab and ignores taps.
  final VoidCallback? onTap;

  const QtTab({
    super.key,
    this.label,
    this.icon,
    required this.active,
    required this.onTap,
  }) : assert(label != null || icon != null, 'Set a label, an icon or both');

  @override
  State<QtTab> createState() => _QtTabState();
}

class _QtTabState extends State<QtTab> {
  bool isHovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = context.sailTheme;
    final enabled = widget.onTap != null;
    final color = widget.active || (isHovered && enabled) ? theme.colors.activeNavText : theme.colors.inactiveNavText;
    final fontSize = theme.chrome.density.topNavFontSize;
    final outline = theme.chrome.navTabOutline ?? theme.colors.border;

    final tab = SelectionContainer.disabled(
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => isHovered = true),
        onExit: (_) => setState(() => isHovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: widget.active ? theme.chrome.tableSelection ?? theme.colors.backgroundSecondary : null,
              border: Border.all(
                color: widget.active
                    ? theme.chrome.navIndicator ?? theme.colors.primary
                    : isHovered && enabled
                    ? Color.lerp(outline, theme.colors.text, 0.2)!
                    : outline,
              ),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                if (widget.icon != null) SailSVG.fromAsset(widget.icon!, color: color, width: fontSize + 2),
                if (widget.label != null)
                  Text(
                    widget.label!,
                    maxLines: 1,
                    style: _qtTabTextStyle(theme, color),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    return enabled ? tab : Opacity(opacity: 0.4, child: tab);
  }
}

/// The line between groups of top tabs; Classic draws it darker, with room on each side.
class TopNavSeparator extends StatelessWidget {
  final double height;

  const TopNavSeparator({super.key, required this.height});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    if (!theme.isClassic) {
      return SizedBox(
        height: height,
        child: VerticalDivider(width: 1, thickness: 1, color: theme.colors.border),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: SizedBox(
        height: height + 4,
        child: VerticalDivider(width: 1, thickness: 1, color: theme.colors.text.withValues(alpha: 0.45)),
      ),
    );
  }
}
