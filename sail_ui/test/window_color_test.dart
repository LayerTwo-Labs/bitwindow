import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/title_bar_tint.dart';

const _red = Color(0xffB0432F);

SailThemeData _theme(SailThemeStyle style) =>
    SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter, style).withWindowColor(_red);

void main() {
  test('Classic takes the window colour for its tab and selection', () {
    final theme = _theme(SailThemeStyle.classic);

    expect(theme.windowColor, _red);
    expect(theme.chrome.navIndicator, _red);
    expect(theme.chrome.tableSelection, isNot(classicChrome.tableSelection));
  });

  test('Modern ignores the window colour', () {
    final theme = _theme(SailThemeStyle.bitwindowV2);

    expect(theme.windowColor, isNull);
    expect(theme.chrome, same(sailBundleFor(SailThemeStyle.bitwindowV2).chrome));
  });

  testWidgets('a Classic menu bar takes the window colour, and the L1 window blue', (tester) async {
    Future<Color?> menuBar(SailThemeData theme) async {
      await tester.pumpWidget(
        MaterialApp(
          home: SailTheme(
            data: theme,
            child: SailMenuBar(
              menus: const [PlatformMenu(label: 'File', menus: [])],
              child: const SizedBox(),
            ),
          ),
        ),
      );
      final bar = tester.widget<Container>(
        find.ancestor(of: find.text('File'), matching: find.byType(Container)).last,
      );
      return (bar.decoration! as BoxDecoration).color;
    }

    final l1 = SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter, SailThemeStyle.classic);
    expect(await menuBar(l1), classicMenuBar(classicHighlight));
    final modern = SailThemeData.lightTheme(
      SailColorScheme.orange,
      true,
      SailFontValues.inter,
      SailThemeStyle.bitwindowV2,
    );
    expect(await menuBar(modern), modern.colors.background);
    expect(await menuBar(_theme(SailThemeStyle.classic)), classicMenuBar(_red));
  });

  testWidgets('the title bar takes a stronger tint than the Classic menu bar, and Modern the system colour', (
    tester,
  ) async {
    final sent = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('bitwindow/titlebar'), (
      call,
    ) async {
      sent.add(call.arguments);
      return null;
    });
    final l1 = SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter, SailThemeStyle.classic);

    await tintTitleBar(_theme(SailThemeStyle.classic));
    await tintTitleBar(_theme(SailThemeStyle.classic));
    await tintTitleBar(l1);
    await tintTitleBar(_theme(SailThemeStyle.bitwindowV2));

    expect(sent, [classicTitleBar(_red).toARGB32(), classicTitleBar(classicHighlight).toARGB32(), null]);
  });

  test('a pale window, the BitNames sage cream, wears its colour as the menu bar, and a darker nav tab', () {
    const cream = Color(0xffE3E0C0);
    expect(BitNames().windowColor, cream);
    expect(classicMenuBar(cream), cream);
    expect(classicTitleBar(cream).computeLuminance(), lessThan(cream.computeLuminance()));
    final chrome = classicChromeFor(cream);
    expect(chrome.navIndicator!.computeLuminance(), lessThan(0.3), reason: 'the selected tab outline must show');
    expect(chrome.tableSelection, cream);
    expect(
      classicMenuBar(classicHighlight),
      Color.alphaBlend(classicHighlight.withValues(alpha: 0.1), const Color(0xffEFEFEF)),
    );
  });
}
