import 'package:flutter/material.dart';
import 'package:sail_ui/sail_ui.dart';

/// A complete, declarative theme: palette (per brightness) + chrome tokens.
/// Brightness (light/dark/system via [SailThemeValues]) stays orthogonal;
/// bundles that don't support dark mode resolve to their single [light] palette.
class SailThemeBundle {
  final SailThemeStyle style;
  final String displayName;
  final SailColor Function(Color accent) light;
  final SailColor Function(Color accent) dark;
  final bool supportsDarkMode;
  final SailChrome chrome;

  /// The chrome in dark mode. Null keeps [chrome].
  final SailChrome? darkChrome;

  const SailThemeBundle({
    required this.style,
    required this.displayName,
    required this.light,
    required this.dark,
    required this.supportsDarkMode,
    required this.chrome,
    this.darkChrome,
  });

  String get id => style.id;

  SailColor palette(Color accent, {required bool isLight}) {
    if (!supportsDarkMode) {
      return light(accent);
    }
    return isLight ? light(accent) : dark(accent);
  }

  SailChrome chromeFor({required bool isLight}) => isLight || !supportsDarkMode ? chrome : darkChrome ?? chrome;
}

final SailThemeBundle _bitwindowV2Bundle = SailThemeBundle(
  style: SailThemeStyle.bitwindowV2,
  displayName: 'Modern',
  light: bitwindowV2LightTheme,
  dark: bitwindowV2DarkTheme,
  supportsDarkMode: true,
  chrome: bitwindowV2Chrome,
);

/// Classic — the old Qt desktop look: grey, white, black, blue; monospace and dense.
final SailThemeBundle _classicBundle = SailThemeBundle(
  style: SailThemeStyle.classic,
  displayName: 'Classic',
  light: classicTheme,
  dark: classicDarkTheme,
  supportsDarkMode: true,
  chrome: classicChrome,
  darkChrome: classicDarkChrome,
);

/// All registered theme bundles, keyed by style.
final Map<SailThemeStyle, SailThemeBundle> sailThemeBundles = {
  SailThemeStyle.bitwindowV2: _bitwindowV2Bundle,
  SailThemeStyle.classic: _classicBundle,
};

SailThemeBundle sailBundleFor(SailThemeStyle style) => sailThemeBundles[style] ?? _classicBundle;

SailThemeBundle sailBundleForId(String? id) =>
    sailThemeBundles.values.firstWhere((b) => b.id == id, orElse: () => _classicBundle);
