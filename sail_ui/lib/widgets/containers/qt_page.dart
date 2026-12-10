import 'package:flutter/material.dart';
import 'package:sail_ui/sail_ui.dart';

class QtPage extends StatelessWidget {
  final Widget child;

  const QtPage({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return SelectionArea(
      child: Container(
        color: context.sailTheme.colors.background,
        child: Padding(
          padding: EdgeInsets.all(context.sailTheme.chrome.density.pagePadding),
          child: child,
        ),
      ),
    );
  }
}
