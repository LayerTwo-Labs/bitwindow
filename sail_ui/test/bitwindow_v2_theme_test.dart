import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

import 'svg_finder.dart';

Widget _themed(SailThemeData data, Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: SailTheme(
    data: data,
    child: Center(child: child),
  ),
);

SailThemeData _v2({bool light = false}) => light
    ? SailThemeData.lightTheme(SailColorScheme.orange, false, SailFontValues.inter, SailThemeStyle.bitwindowV2)
    : SailThemeData.darkTheme(SailColorScheme.orange, false, SailFontValues.inter, SailThemeStyle.bitwindowV2);

BoxDecoration _track(WidgetTester tester) =>
    tester.widgetList<Container>(find.byType(Container)).first.decoration! as BoxDecoration;

void main() {
  group('registry', () {
    test('new installs and unknown ids get the Classic style', () {
      expect(defaultThemeStyleId, SailThemeStyle.classic.id);
      expect(sailBundleForId(defaultThemeStyleId).style, SailThemeStyle.classic);
      expect(sailBundleForId('removed-style').style, SailThemeStyle.classic);
      expect(sailBundleForId(null).style, SailThemeStyle.classic);
    });

    test('a saved style still loads', () {
      for (final style in SailThemeStyle.values) {
        expect(sailBundleForId(style.id).style, style);
      }
    });
  });

  group('palette', () {
    test('dark mode holds the BitWindow v2 dark tokens', () {
      final c = _v2().colors;
      expect(c.background, const Color(0xff111111));
      expect(c.backgroundSecondary, const Color(0xff1C1C1C));
      expect(c.popoverBackground, const Color(0xff262626));
      expect(c.border, const Color(0xff2A2A2A));
      expect(c.divider, const Color(0xff2A2A2A));
      expect(c.formField, const Color(0xff333333));
      expect(c.chip, const Color(0xff262626));
      expect(c.text, const Color(0xffFFFFFF));
      expect(c.textSecondary, const Color(0xffBBBBBB));
      expect(c.textTertiary, const Color(0xffBBBBBB));
      expect(c.icon, const Color(0xffBBBBBB));
      expect(c.primary, const Color(0xffF7931E));
      expect(c.warningLight, const Color(0xff311D06));
      expect(c.primaryButtonText, const Color(0xff000000));
      expect(c.secondaryButtonBackground, const Color(0xff333333));
      expect(c.destructiveButtonBackground, const Color(0xff333333));
      expect(c.destructiveButtonText, const Color(0xffFD7979));
      expect(c.activeNavText, const Color(0xffFFFFFF));
    });

    test('light mode holds the BitWindow v2 light tokens', () {
      final c = _v2(light: true).colors;
      expect(c.background, const Color(0xffF7F7F7));
      expect(c.backgroundSecondary, const Color(0xffFFFFFF));
      expect(c.formField, const Color(0xffEBEBF0));
      expect(c.border, const Color(0xffE2E2E7));
      expect(c.divider, const Color(0xffEBEBF0));
      expect(c.chip, const Color(0xffF4F5F6));
      expect(c.text, const Color(0xff1F1F1F));
      expect(c.textSecondary, const Color(0xff717173));
      expect(c.icon, const Color(0xff717173));
      expect(c.secondaryButtonBackground, const Color(0xffEBEBF0));
      expect(c.warningLight, const Color(0xffFFEFDD));
      expect(c.primaryButtonText, const Color(0xffFFFFFF));
      expect(c.destructiveButtonText, const Color(0xffFF0000));
    });

    test('light and dark neutrals hold no beige', () {
      for (final light in [true, false]) {
        final c = _v2(light: light).colors;
        for (final color in [c.background, c.backgroundSecondary, c.formField, c.border, c.divider, c.chip, c.icon]) {
          expect(color.b, greaterThanOrEqualTo(color.r), reason: '$color');
        }
      }
    });

    test('the accent does not change the palette', () {
      final orange = SailThemeData.darkTheme(
        SailColorScheme.orange,
        false,
        SailFontValues.inter,
        SailThemeStyle.bitwindowV2,
      );
      final blue = SailThemeData.darkTheme(
        SailColorScheme.blue,
        false,
        SailFontValues.inter,
        SailThemeStyle.bitwindowV2,
      );
      expect(blue.colors.primary, orange.colors.primary);
    });
  });

  group('chrome', () {
    test('radii are 4, 6 and 8 with no terminal style', () {
      final chrome = _v2().chrome;
      expect(chrome.radiusSmall, const BorderRadius.all(Radius.circular(4)));
      expect(chrome.radius, const BorderRadius.all(Radius.circular(6)));
      expect(chrome.radiusLarge, const BorderRadius.all(Radius.circular(8)));
      expect(chrome.terminalStyle, isFalse);
      expect(chrome.beveled, isFalse);
    });

    test('the panel is a square card with a 1 px border', () {
      final data = _v2();
      final panel = data.chrome.panel(data.colors);
      expect(panel.borderRadius, const BorderRadius.all(Radius.circular(8)));
      expect((panel.border! as Border).top.width, 1);
      expect(panel.color, data.colors.backgroundSecondary);
    });

    test('only the Modern and Classic styles take the v2 layouts', () {
      for (final style in SailThemeStyle.values) {
        final data = SailThemeData.darkTheme(SailColorScheme.orange, false, SailFontValues.inter, style);
        expect(data.isBitwindowV2, style == SailThemeStyle.bitwindowV2 || style == SailThemeStyle.classic);
      }
    });

    test('the other styles keep their radii', () {
      expect(sailBundleFor(SailThemeStyle.sail).chrome.radiusLarge, SailStyleValues.borderRadiusLarge);
      expect(sailBundleFor(SailThemeStyle.ecash).chrome.radius, const BorderRadius.all(Radius.circular(4)));
    });

    test('text uses Special Gothic and mono text keeps mono', () {
      final chrome = _v2().chrome;
      expect(chrome.textFamily(), SailFonts.specialGothic);
      expect(chrome.textFamily(monospace: true), SailFonts.mono);
      expect(chrome.sansName, 'Special Gothic');
    });

    test('the other styles keep their families', () {
      final sail = sailBundleFor(SailThemeStyle.sail).chrome;
      expect(sail.textFamily(), SailFonts.inter);
      expect(sail.sansName, 'Inter');
      expect(sail.tableFontFeatures, isNull);
      expect(sail.textFamily(monospace: true), SailFonts.mono);

      final ecash = sailBundleFor(SailThemeStyle.ecash).chrome;
      expect(ecash.textFamily(), SailFonts.mono);
      expect(ecash.textFamily(monospace: true), SailFonts.mono);
    });
  });

  group('widgets', () {
    testWidgets('SailText resolves Special Gothic, and mono text resolves mono', (tester) async {
      await tester.pumpWidget(
        _themed(
          _v2(),
          Column(children: [SailText.primary13('label'), SailText.primary13('hash', monospace: true)]),
        ),
      );

      expect(tester.widget<Text>(find.text('label')).style!.fontFamily, SailFonts.specialGothic);
      expect(tester.widget<Text>(find.text('hash')).style!.fontFamily, SailFonts.mono);
    });

    testWidgets('a BitWindow v2 switch is 30x18 with no border', (tester) async {
      await tester.pumpWidget(_themed(_v2(), SailSwitch(value: false, onChanged: (_) {})));

      expect(tester.getSize(find.byType(Container).first), const Size(30, 18));
      final track = _track(tester);
      expect(track.border, isNull);
      expect(track.color, _v2().colors.border);
    });

    testWidgets('a sail switch keeps its 36x20 bordered track', (tester) async {
      final sail = SailThemeData.darkTheme(SailColorScheme.orange, false, SailFontValues.inter);
      await tester.pumpWidget(_themed(sail, SailSwitch(value: false, onChanged: (_) {})));

      expect(tester.getSize(find.byType(Container).first), const Size(36, 20));
      expect(_track(tester).border, isNotNull);
    });
  });

  group('flat controls', () {
    SailThemeData sail() => SailThemeData.darkTheme(SailColorScheme.orange, false, SailFontValues.inter);

    BoxDecoration? outlineBorder(WidgetTester tester) => tester
        .widgetList<DecoratedBox>(find.byType(DecoratedBox))
        .map((b) => b.decoration)
        .whereType<BoxDecoration>()
        .where((d) => d.border != null)
        .firstOrNull;

    testWidgets('a BitWindow v2 button is one flat layer', (tester) async {
      await tester.pumpWidget(_themed(_v2(), SailButton(label: 'Send', onPressed: () async {})));

      expect(find.descendant(of: find.byType(SailButton), matching: find.byType(Stack)), findsNothing);
    });

    testWidgets('a sail button keeps its lower layer', (tester) async {
      await tester.pumpWidget(_themed(sail(), SailButton(label: 'Send', onPressed: () async {})));

      expect(find.descendant(of: find.byType(SailButton), matching: find.byType(Stack)), findsWidgets);
    });

    testWidgets('an outline button draws its border in each non-terminal style', (tester) async {
      for (final data in [_v2(), sail()]) {
        await tester.pumpWidget(
          _themed(data, SailButton(label: 'Edit', variant: ButtonVariant.outline, onPressed: () async {})),
        );
        await tester.pumpAndSettle();

        final border = outlineBorder(tester)?.border as Border?;
        expect(border?.top.color, data.colors.outlineButtonBorder);
      }
    });

    testWidgets('a checked BitWindow v2 checkbox fills with the accent', (tester) async {
      await tester.pumpWidget(_themed(_v2(), SailCheckbox(value: true, onChanged: (_) {})));

      final box = tester.widget<Container>(find.byType(Container).first).decoration! as BoxDecoration;
      expect(box.color, _v2().colors.primary);
      expect(box.boxShadow, isNull);
      expect(
        tester.widget<SvgPicture>(findSailSVG(SailSVGAsset.check)).colorFilter,
        tint(_v2().colors.primaryButtonText),
      );
    });

    testWidgets('a BitWindow v2 card and button take the square radii', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: _themed(
            _v2(),
            Column(
              children: [
                const SailCard(title: 'Send', child: SizedBox(height: 10)),
                SailButton(label: 'Go', onPressed: () async {}),
              ],
            ),
          ),
        ),
      );

      final cardRadii = tester
          .widgetList<DecoratedBox>(find.descendant(of: find.byType(SailCard), matching: find.byType(DecoratedBox)))
          .map((b) => (b.decoration as BoxDecoration).borderRadius);
      expect(cardRadii, contains(const BorderRadius.all(Radius.circular(8))));

      final buttonRadii = tester
          .widgetList<DecoratedBox>(find.descendant(of: find.byType(SailButton), matching: find.byType(DecoratedBox)))
          .map((b) => b.decoration)
          .whereType<BoxDecoration>()
          .map((d) => d.borderRadius);
      expect(buttonRadii, contains(const BorderRadius.all(Radius.circular(6))));
    });

    testWidgets('a BitWindow v2 card fills with the raised surface, a sail card with the page colour', (tester) async {
      for (final (data, fill) in [(_v2(), _v2().colors.backgroundSecondary), (sail(), sail().colors.background)]) {
        await tester.pumpWidget(
          MaterialApp(
            home: _themed(data, const SailCard(title: 'Send', child: SizedBox(height: 10))),
          ),
        );

        final fills = tester
            .widgetList<DecoratedBox>(find.descendant(of: find.byType(SailCard), matching: find.byType(DecoratedBox)))
            .map((b) => (b.decoration as BoxDecoration).color);
        expect(fills, contains(fill));
      }
    });
  });

  group('flat ghost and progress', () {
    TextDecoration? decoration(WidgetTester tester, String label) =>
        tester.widgetList<Text>(find.byType(Text)).firstWhere((t) => t.data == label).style?.decoration;

    testWidgets('a flat ghost button has no underline and a link keeps it', (tester) async {
      await tester.pumpWidget(
        _themed(
          _v2(),
          Column(
            children: [
              SailButton(label: 'View logs', variant: ButtonVariant.ghost, onPressed: () async {}),
              SailButton(label: 'Open', variant: ButtonVariant.link, onPressed: () async {}),
            ],
          ),
        ),
      );

      expect(decoration(tester, 'View logs'), isNull);
      expect(decoration(tester, 'Open'), TextDecoration.underline);
    });

    testWidgets('a flat progress bar draws a border track and a primary fill', (tester) async {
      await tester.pumpWidget(
        _themed(_v2(light: true), const SizedBox(width: 300, child: ProgressBar(current: 1, goal: 2))),
      );

      final colors = tester
          .widgetList<Container>(find.byType(Container))
          .map((c) => (c.decoration as BoxDecoration?)?.color)
          .whereType<Color>()
          .toList();
      expect(colors, containsAll([_v2(light: true).colors.border, _v2(light: true).colors.primary]));
    });

    testWidgets('an unknown goal shows the whole word', (tester) async {
      await tester.pumpWidget(
        _themed(_v2(), const SizedBox(width: 400, child: ProgressBar(current: 0, goal: 0))),
      );

      final label = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text('unknown'), matching: find.byType(RichText)),
      );
      expect(label.didExceedMaxLines, isFalse);
      expect(label.size.width, greaterThanOrEqualTo(label.getMaxIntrinsicWidth(double.infinity)));
    });
  });
}
