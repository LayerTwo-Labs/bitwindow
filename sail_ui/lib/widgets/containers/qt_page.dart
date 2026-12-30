import 'package:flutter/material.dart';
import 'package:sail_ui/sail_ui.dart';

/// Gives the space around each [QtPage] below it, in place of the density of the theme.
class QtPageInsets extends InheritedWidget {
  final EdgeInsets insets;

  const QtPageInsets({super.key, required this.insets, required super.child});

  static EdgeInsets of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<QtPageInsets>()?.insets ??
      EdgeInsets.all(context.sailTheme.chrome.density.pagePadding);

  @override
  bool updateShouldNotify(QtPageInsets oldWidget) => insets != oldWidget.insets;
}

class QtPage extends StatelessWidget {
  final Widget child;

  const QtPage({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    // A folder tab pane already fills and pads its content.
    if (SailFolderTabs.inPane(context)) {
      return SelectionArea(child: child);
    }
    return SelectionArea(
      child: Container(
        color: context.sailTheme.colors.background,
        child: Padding(
          padding: QtPageInsets.of(context),
          child: child,
        ),
      ),
    );
  }
}
