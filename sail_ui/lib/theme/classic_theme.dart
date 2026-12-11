import 'package:flutter/material.dart';
import 'package:sail_ui/sail_ui.dart';

// Classic desktop palette: grey window, white fields, black text, blue highlight.
const Color _window = Color(0xffEFEFEF);
const Color _base = Color(0xffFFFFFF);
const Color _button = Color(0xffF5F5F5);
const Color _hover = Color(0xffE5F1FB);
const Color _mid = Color(0xffB8B8B8);
const Color _grid = Color(0xffD8D8D8);
const Color _text = Color(0xff000000);
const Color _textSecondary = Color(0xff404040);
const Color _textHint = Color(0xff808080);
const Color _highlight = Color(0xff308CC6);
const Color _highlightLight = Color(0xffCBE3EF);
const Color _negative = Color(0xffCC0000);

const List<Color> _classicChartPalette = [
  _highlight,
  Color(0xff008000),
  Color(0xff800080),
  Color(0xff808000),
  Color(0xff008080),
  Color(0xff800000),
];

/// Panel: white fill, 1px grey frame, square corners.
BoxDecoration classicPanel(SailColor colors) => BoxDecoration(
  color: colors.backgroundSecondary,
  border: Border.all(color: colors.border, width: 1.0),
);

BoxDecoration classicTitleBar(SailColor colors) => BoxDecoration(color: colors.background);

/// One light palette: the classic look has no dark mode.
SailColor classicTheme(Color accent) => SailColor(
  background: _window,
  backgroundSecondary: _base,
  backgroundActionModal: _window,
  popoverBackground: _base,
  formField: _base,
  border: _mid,
  divider: _grid,
  shadow: Colors.transparent,
  text: _text,
  textSecondary: _textSecondary,
  textTertiary: _textHint,
  textHint: _textHint,
  iconHighlighted: _highlight,
  icon: _textSecondary,
  primary: _highlight,
  error: _negative,
  success: SailColorScheme.green,
  info: _highlight,
  warning: SailColorScheme.orange,
  warningLight: SailColorScheme.orangeLight,
  chartPalette: _classicChartPalette,
  orange: SailColorScheme.orange,
  orangeLight: SailColorScheme.orangeLight,
  actionHeader: _window,
  chip: _window,
  disabledBackground: _window,
  primaryButtonBackground: _button,
  primaryButtonText: _text,
  primaryButtonHover: _hover,
  secondaryButtonBackground: _button,
  secondaryButtonText: _text,
  secondaryButtonHover: _hover,
  destructiveButtonBackground: _button,
  destructiveButtonText: _negative,
  destructiveButtonHover: _hover,
  outlineButtonText: _text,
  outlineButtonBorder: _mid,
  outlineButtonHover: _hover,
  ghostButtonText: _text,
  ghostButtonHover: _hover,
  linkButtonText: _highlight,
  activeNavText: _text,
  inactiveNavText: _textSecondary,
  inactiveSubNavText: _textHint,
  avatarBackground: _window,
);

const SailChrome classicChrome = SailChrome(
  radius: BorderRadius.zero,
  radiusSmall: BorderRadius.zero,
  radiusLarge: BorderRadius.zero,
  bevel: null,
  fontFamily: SailFonts.mono,
  tableFontFeatures: [FontFeature.tabularFigures()],
  buttonsRaised: false,
  fieldsSunken: false,
  panel: classicPanel,
  titleBar: classicTitleBar,
  tooltipBackground: Color(0xffFFFFDC),
  flatControls: true,
  borderedButtons: true,
  folderTabs: true,
  navIndicator: _highlight,
  navTabOutline: Color(0xffD0D0D0),
  tableSelection: _highlightLight,
  density: SailDensity.compact,
);
