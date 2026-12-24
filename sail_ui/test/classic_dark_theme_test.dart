import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

void main() {
  test('Classic dark reverses lightness and keeps the hue', () {
    expect(classicDark(Colors.white).toARGB32(), 0xff000000);
    expect(classicDark(Colors.black).toARGB32(), 0xffffffff);
    expect(classicDark(const Color(0xffEFEFEF)).toARGB32(), 0xff101010);
    expect(classicDark(Colors.transparent).a, 0);

    final light = HSLColor.fromColor(const Color(0xffCBE3EF));
    final dark = HSLColor.fromColor(classicDark(const Color(0xffCBE3EF)));
    expect(dark.hue, closeTo(light.hue, 1));
    expect(dark.saturation, closeTo(light.saturation, 0.01));
    expect(dark.lightness, closeTo(1 - light.lightness, 0.01));
  });

  test('Classic light keeps its palette, and Classic dark is its reverse', () {
    final light = SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter);
    final dark = SailThemeData.darkTheme(SailColorScheme.orange, true, SailFontValues.inter);

    expect(light.colors.backgroundSecondary.toARGB32(), 0xffffffff);
    expect(light.colors.text.toARGB32(), 0xff000000);
    expect(dark.colors.backgroundSecondary.toARGB32(), 0xff000000);
    expect(dark.colors.text.toARGB32(), 0xffffffff);
    expect(dark.colors.background, classicDark(light.colors.background));
    expect(dark.chrome.tooltipBackground, classicDark(light.chrome.tooltipBackground!));
    expect(dark.withWindowColor(classicHighlight).chrome.navTabOutline, classicDark(light.chrome.navTabOutline!));
    expect(classicMenuBar(classicHighlight, dark: true), classicDark(classicMenuBar(classicHighlight)));
  });
}
