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
const Color _highlight = classicHighlight;

/// The L1 window's highlight blue.
const Color classicHighlight = Color(0xff308CC6);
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

/// Classic dark: [color] with its lightness reversed, hue and saturation kept.
Color classicDark(Color color) {
  final hsl = HSLColor.fromColor(color);
  return hsl.withLightness(1 - hsl.lightness).toColor();
}

Color _same(Color color) => color;

/// The light palette: grey window, white fields, black text.
SailColor classicTheme(Color accent) => _classicPalette(_same);

/// The light palette with each colour's lightness reversed.
SailColor classicDarkTheme(Color accent) => _classicPalette(classicDark);

SailColor _classicPalette(Color Function(Color) tone) => SailColor(
  background: tone(_window),
  backgroundSecondary: tone(_base),
  backgroundActionModal: tone(_window),
  popoverBackground: tone(_base),
  formField: tone(_base),
  border: tone(_mid),
  divider: tone(_grid),
  shadow: tone(Colors.transparent),
  text: tone(_text),
  textSecondary: tone(_textSecondary),
  textTertiary: tone(_textHint),
  textHint: tone(_textHint),
  iconHighlighted: tone(_highlight),
  icon: tone(_textSecondary),
  primary: tone(_highlight),
  error: tone(_negative),
  success: tone(SailColorScheme.green),
  info: tone(_highlight),
  warning: tone(SailColorScheme.orange),
  warningLight: tone(SailColorScheme.orangeLight),
  chartPalette: [for (final color in _classicChartPalette) tone(color)],
  orange: tone(SailColorScheme.orange),
  orangeLight: tone(SailColorScheme.orangeLight),
  actionHeader: tone(_window),
  chip: tone(_window),
  disabledBackground: tone(_window),
  primaryButtonBackground: tone(_button),
  primaryButtonText: tone(_text),
  primaryButtonHover: tone(_hover),
  secondaryButtonBackground: tone(_button),
  secondaryButtonText: tone(_text),
  secondaryButtonHover: tone(_hover),
  destructiveButtonBackground: tone(_button),
  destructiveButtonText: tone(_negative),
  destructiveButtonHover: tone(_hover),
  outlineButtonText: tone(_text),
  outlineButtonBorder: tone(_mid),
  outlineButtonHover: tone(_hover),
  ghostButtonText: tone(_text),
  ghostButtonHover: tone(_hover),
  linkButtonText: tone(_highlight),
  activeNavText: tone(_text),
  inactiveNavText: tone(_textSecondary),
  inactiveSubNavText: tone(_textHint),
  avatarBackground: tone(_window),
);

const SailChrome classicChrome = SailChrome(
  radius: BorderRadius.zero,
  radiusSmall: BorderRadius.zero,
  radiusLarge: BorderRadius.zero,
  fontFamily: SailFonts.mono,
  tableFontFeatures: [FontFeature.tabularFigures()],
  panel: classicPanel,
  tooltipBackground: Color(0xffFFFFDC),
  borderedButtons: true,
  folderTabs: true,
  navIndicator: _highlight,
  navTabOutline: Color(0xffD0D0D0),
  tableSelection: _highlightLight,
  density: SailDensity.compact,
);

/// Classic chrome with [window] as the highlight, for a sidechain window. [dark] reverses its lightness.
SailChrome classicChromeFor(Color window, {bool dark = false}) {
  final tone = dark ? classicDark : _same;
  return SailChrome(
    radius: classicChrome.radius,
    radiusSmall: classicChrome.radiusSmall,
    radiusLarge: classicChrome.radiusLarge,
    fontFamily: classicChrome.fontFamily,
    tableFontFeatures: classicChrome.tableFontFeatures,
    panel: classicPanel,
    tooltipBackground: tone(classicChrome.tooltipBackground!),
    borderedButtons: true,
    folderTabs: true,
    navIndicator: tone(window),
    navTabOutline: tone(classicChrome.navTabOutline!),
    tableSelection: tone(Color.alphaBlend(window.withValues(alpha: 0.2), _base)),
    density: classicChrome.density,
  );
}

/// Dark Classic chrome of the L1 window.
final SailChrome classicDarkChrome = classicChromeFor(classicHighlight, dark: true);

/// The menu bar of a window: [window] as a faint tint over the window grey.
Color classicMenuBar(Color window, {bool dark = false}) {
  final bar = Color.alphaBlend(window.withValues(alpha: 0.1), _window);
  return dark ? classicDark(bar) : bar;
}

/// The title bar of a window: a touch stronger than [classicMenuBar].
Color classicTitleBar(Color window, {bool dark = false}) {
  final bar = Color.alphaBlend(window.withValues(alpha: 0.2), _window);
  return dark ? classicDark(bar) : bar;
}
