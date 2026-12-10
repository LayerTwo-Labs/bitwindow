import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

void main() {
  testWidgets('a section row shows its label, and a tap on it selects nothing', (tester) async {
    final taps = <String>[];
    const rows = ['Pending', 'a', 'Today', 'b', 'c'];
    await tester.pumpWidget(
      MaterialApp(
        home: SailTheme(
          data: SailThemeData.lightTheme(
            SailColorScheme.orange,
            true,
            SailFontValues.inter,
            SailThemeStyle.bitwindowV2,
          ),
          child: Scaffold(
            body: SizedBox(
              width: 600,
              height: 400,
              child: SailTable(
                getRowId: (index) => rows[index],
                cellHeight: 48,
                onRowTap: taps.add,
                headerBuilder: (context) => const [SailTableHeaderCell(name: 'Activity')],
                rowBuilder: (context, row, selected) => [SailTableCell(value: 'Row ${rows[row]}')],
                sectionLabel: (row) => rows[row].length > 1 ? rows[row] : null,
                rowCount: rows.length,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Row Pending'), findsNothing);
    expect(find.text('Row a'), findsOneWidget);
    expect(find.text('Row c'), findsOneWidget);
    expect(tester.getRect(find.text('Today')).top, greaterThan(tester.getRect(find.text('Row a')).bottom));

    await tester.tap(find.text('Today'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(taps, isEmpty);

    await tester.tap(find.text('Row b'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(taps, ['b']);
  });
}
