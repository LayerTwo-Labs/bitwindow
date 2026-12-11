import 'package:flutter/widgets.dart';

/// Counts the menus open under a hover panel, so the panel stays open while the pointer is on a menu.
class HoverHold extends InheritedWidget {
  final ValueNotifier<int> openMenus;

  const HoverHold({super.key, required this.openMenus, required super.child});

  static ValueNotifier<int>? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<HoverHold>()?.openMenus;

  @override
  bool updateShouldNotify(HoverHold oldWidget) => openMenus != oldWidget.openMenus;
}
