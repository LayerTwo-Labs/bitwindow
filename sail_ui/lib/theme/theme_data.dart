import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:sail_ui/sail_ui.dart';

class SailThemeData with Diagnosticable {
  final SailThemeValues type;
  final SailColor colors;
  final bool dense;
  final SailFontValues font;
  final SailThemeStyle style;
  final SailChrome chrome;

  /// The colour that tells this window apart from the other chains' windows. Null for the L1 window.
  final Color? windowColor;

  const SailThemeData({
    required this.type,
    required this.colors,
    required this.dense,
    required this.font,
    required this.style,
    required this.chrome,
    this.windowColor,
  });

  bool isLightMode() => type == SailThemeValues.light;

  /// True for Classic, whose layout choices Modern does not share.
  bool get isClassic => style == SailThemeStyle.classic;

  /// Classic takes [color] for its highlight and menu bar tint; other styles ignore it.
  SailThemeData withWindowColor(Color? color) {
    if (color == null || !isClassic) {
      return this;
    }
    return SailThemeData(
      type: type,
      colors: colors,
      dense: dense,
      font: font,
      style: style,
      chrome: classicChromeFor(color, dark: !isLightMode()),
      windowColor: color,
    );
  }

  factory SailThemeData.lightTheme(
    Color primary,
    bool dense,
    SailFontValues font, [
    SailThemeStyle style = SailThemeStyle.classic,
  ]) {
    final bundle = sailBundleFor(style);
    return SailThemeData(
      type: SailThemeValues.light,
      dense: dense,
      colors: bundle.palette(primary, isLight: true),
      font: font,
      style: style,
      chrome: bundle.chromeFor(isLight: true),
    );
  }

  factory SailThemeData.darkTheme(
    Color primary,
    bool dense,
    SailFontValues font, [
    SailThemeStyle style = SailThemeStyle.classic,
  ]) {
    final bundle = sailBundleFor(style);
    return SailThemeData(
      type: SailThemeValues.dark,
      dense: dense,
      colors: bundle.palette(primary, isLight: false),
      font: font,
      style: style,
      chrome: bundle.chromeFor(isLight: false),
    );
  }
}
