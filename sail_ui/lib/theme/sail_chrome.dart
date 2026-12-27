import 'package:flutter/material.dart';
import 'package:sail_ui/sail_ui.dart';

/// Spacing and sizes of the shared widgets. The defaults are the roomy look.
class SailDensity {
  /// Scales the gaps of SailRow, SailColumn and SailSpacing.
  final double spacingScale;
  final double pagePadding;
  final double cardPadding;
  final bool cardShadow;

  /// Small bold card titles instead of large ones.
  final bool smallTitles;
  final double tableRowHeight;
  final double tableCellPadding;

  /// Vertical padding of a table header. null keeps the style default.
  final double? tableHeaderPadding;

  /// Padding of a text button. null keeps the default.
  final EdgeInsets? buttonPadding;

  /// Gap between homepage widgets. null keeps the style default.
  final double? homepageGap;
  final double menuBarHeight;
  final EdgeInsets menuButtonPadding;
  final double topNavHeight;
  final double topNavSpacing;
  final double topNavFontSize;
  final double statusBarHeight;

  const SailDensity({
    this.spacingScale = 1,
    this.pagePadding = 12,
    this.cardPadding = 16,
    this.cardShadow = true,
    this.smallTitles = false,
    this.tableRowHeight = 40,
    this.tableCellPadding = 12,
    this.tableHeaderPadding,
    this.buttonPadding,
    this.homepageGap,
    this.menuBarHeight = 40,
    this.menuButtonPadding = const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    this.topNavHeight = 53,
    this.topNavSpacing = 30,
    this.topNavFontSize = 14,
    this.statusBarHeight = 36,
  });

  /// Dense, like a classic desktop app.
  static const compact = SailDensity(
    spacingScale: 0.5,
    pagePadding: 4,
    cardPadding: 6,
    cardShadow: false,
    smallTitles: true,
    tableRowHeight: 22,
    tableCellPadding: 4,
    tableHeaderPadding: 2,
    buttonPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    homepageGap: 4,
    menuBarHeight: 26,
    menuButtonPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    topNavHeight: 46,
    topNavSpacing: 18,
    topNavFontSize: 16,
    statusBarHeight: 22,
  );
}

/// Per-theme visual chrome consumed by sail_ui components alongside [SailColor].
class SailChrome {
  final BorderRadius radius;
  final BorderRadius radiusSmall;
  final BorderRadius radiusLarge;

  /// The corners of a text button. null is [radius].
  final BorderRadius? buttonRadius;

  /// Cards draw a 1px border.
  final bool cardBorder;

  /// null = defer to the active [SailFontValues] font; non-null forces a family
  /// regardless of the user's font setting.
  final String? fontFamily;

  /// The family of text that is not mono, when [fontFamily] forces none.
  final String sansFamily;

  /// The name of [sansFamily] in the font setting.
  final String sansName;

  /// The features of text in a table.
  final List<FontFeature>? tableFontFeatures;

  /// Surface decoration for cards/panels.
  final BoxDecoration Function(SailColor colors) panel;

  /// null = theme default tooltip surface; non-null forces it.
  final Color? tooltipBackground;

  /// A 1px border on filled buttons.
  final bool borderedButtons;

  /// Tab strips draw folder tabs joined to a framed pane.
  final bool folderTabs;

  /// The colour that marks the active top nav tab.
  final Color? navIndicator;

  /// The faint outline of an inactive top nav tab. null is the border colour.
  final Color? navTabOutline;

  final SailDensity density;

  /// The fill of a selected table row. null is the form field colour.
  final Color? tableSelection;

  const SailChrome({
    required this.radius,
    required this.radiusSmall,
    required this.radiusLarge,
    this.buttonRadius,
    this.cardBorder = true,
    required this.fontFamily,
    required this.panel,
    this.tooltipBackground,
    this.borderedButtons = false,
    this.folderTabs = false,
    this.navIndicator,
    this.navTabOutline,
    this.density = const SailDensity(),
    this.tableSelection,
    this.sansFamily = SailFonts.inter,
    this.sansName = 'Inter',
    this.tableFontFeatures,
  });

  /// The family for a run of text: the forced [fontFamily], else mono or [sansFamily].
  String textFamily({bool monospace = false}) => fontFamily ?? (monospace ? SailFonts.mono : sansFamily);
}
