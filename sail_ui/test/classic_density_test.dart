import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

SailThemeData _theme(SailThemeStyle style) =>
    SailThemeData.lightTheme(SailColorScheme.orange, false, SailFontValues.inter, style);

Future<void> _pump(WidgetTester tester, SailThemeStyle style, Widget child) => tester.pumpWidget(
  SailTheme(
    data: _theme(style),
    child: MaterialApp(home: Scaffold(body: child)),
  ),
);

void main() {
  test('Classic is dense and the other styles keep the roomy defaults', () {
    final classic = sailBundleFor(SailThemeStyle.classic).chrome.density;
    expect(classic.spacingScale, lessThan(1));
    expect(classic.tableRowHeight, lessThan(const SailDensity().tableRowHeight));
    for (final style in SailThemeStyle.values.where((s) => s != SailThemeStyle.classic)) {
      final d = sailBundleFor(style).chrome.density;
      expect(d.spacingScale, 1, reason: style.name);
      expect(d.tableRowHeight, 40, reason: style.name);
      expect(d.cardPadding, 16, reason: style.name);
    }
  });

  testWidgets('a SailColumn gap scales with the density', (tester) async {
    Future<double> gap(SailThemeStyle style) async {
      await _pump(
        tester,
        style,
        const SailColumn(
          spacing: 8,
          children: [
            SizedBox(key: Key('a'), height: 10),
            SizedBox(key: Key('b'), height: 10),
          ],
        ),
      );
      return tester.getTopLeft(find.byKey(const Key('b'))).dy - tester.getBottomLeft(find.byKey(const Key('a'))).dy;
    }

    expect(await gap(SailThemeStyle.bitwindowV2), 8);
    expect(await gap(SailThemeStyle.classic), 4);
  });

  testWidgets('Classic draws no card shadow and pads cards by its density', (tester) async {
    await _pump(
      tester,
      SailThemeStyle.classic,
      const SailCard(child: SizedBox(key: Key('content'), height: 10)),
    );
    expect(find.descendant(of: find.byType(SailShadow), matching: find.byType(Stack)), findsNothing);
    final card = tester.getRect(find.byType(SailCard));
    final content = tester.getRect(find.byKey(const Key('content')));
    expect(content.left - card.left, closeTo(1 + SailDensity.compact.cardPadding, 1));
  });

  testWidgets('Classic puts the unit of a table cell beside the value', (tester) async {
    await _pump(
      tester,
      SailThemeStyle.classic,
      SizedBox(
        height: 200,
        width: 500,
        child: SailTable(
          getRowId: (i) => '$i',
          headerBuilder: (_) => const [SailTableHeaderCell(name: 'Amount')],
          rowBuilder: (_, _, _) => const [SailTableCell(value: '1.00', secondaryValue: 'BTC')],
          rowCount: 1,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final value = tester.getRect(find.text('1.00'));
    final unit = tester.getRect(find.text('BTC'));
    expect(unit.left, greaterThanOrEqualTo(value.right));
    expect(unit.center.dy, closeTo(value.center.dy, 3));
  });
}
