import 'package:flutter/material.dart';
import 'package:sail_ui/sail_ui.dart';

class SailAppBar {
  static PreferredSizeWidget build(
    BuildContext context, {
    title,
    Widget? leading,
    bool automaticallyImplyLeading = true,
  }) {
    final theme = SailTheme.of(context);
    final colors = theme.colors;
    final canPop = automaticallyImplyLeading && Navigator.canPop(context);
    if (!theme.isClassic && leading == null && canPop) {
      return _modern(context, title: title);
    }

    return AppBar(
      elevation: 0,
      backgroundColor: colors.background,
      // The v2 icon grey is too faint for the back button, the only control in the bar.
      foregroundColor: colors.text,
      centerTitle: false,
      title: title,
      leading:
          leading ??
          (canPop
              ? SailButton(
                  variant: ButtonVariant.icon,
                  icon: SailSVGAsset.chevronLeft,
                  onPressed: () async => Navigator.pop(context),
                  iconHeight: 14,
                  iconWidth: 14,
                  small: true,
                )
              : null),
      toolbarHeight: 25,
    );
  }

  /// The bar of a page that opens over the shell: a round back button beside the title.
  static PreferredSizeWidget _modern(BuildContext context, {Widget? title}) {
    const button = 44.0;
    final colors = SailTheme.of(context).colors;
    final margin = SailStyleValues.phoneLayout(context) ? 16.0 : 24.0;
    return AppBar(
      elevation: 0,
      scrolledUnderElevation: 0,
      backgroundColor: colors.background,
      foregroundColor: colors.text,
      centerTitle: false,
      title: title,
      titleSpacing: 12,
      leadingWidth: margin + button,
      leading: Align(
        alignment: Alignment.centerRight,
        child: Semantics(
          button: true,
          label: 'Back',
          child: SailTappable(
            key: const ValueKey('page_back'),
            onTap: () async => Navigator.pop(context),
            borderRadius: BorderRadius.circular(button / 2),
            child: Container(
              width: button,
              height: button,
              alignment: Alignment.center,
              decoration: BoxDecoration(shape: BoxShape.circle, color: colors.backgroundSecondary),
              child: SailSVG.fromAsset(SailSVGAsset.arrowLeft, width: 18, height: 18, color: colors.text),
            ),
          ),
        ),
      ),
      toolbarHeight: 76,
    );
  }
}
