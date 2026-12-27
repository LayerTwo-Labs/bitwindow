import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

Widget _table({
  void Function(int column, bool ascending)? onSort,
  Map<int, double> minColumnWidths = const {},
  List<SailMenuEntity> Function(String rowId)? contextMenuItems,
}) {
  return MaterialApp(
    home: SailTheme(
      data: SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter),
      child: Scaffold(
        body: SizedBox(
          width: 800,
          height: 400,
          child: SailTable(
            getRowId: (index) => 'row$index',
            phoneColumns: const [0, 4, 5],
            minColumnWidths: minColumnWidths,
            headerBuilder: (context) => const [
              SailTableHeaderCell(name: 'Date'),
              SailTableHeaderCell(name: 'TXID'),
              SailTableHeaderCell(name: 'Address'),
              SailTableHeaderCell(name: 'Note'),
              SailTableHeaderCell(name: 'Status'),
              SailTableHeaderCell(name: 'Amount'),
            ],
            rowBuilder: (context, index, selected) => const [
              SailTableCell(value: '2026-10-31 18:42'),
              SailTableCell(value: '7c1e…9f03'),
              SailTableCell(value: 'ecash:qp3w…k8v2'),
              SailTableCell(value: 'Rent'),
              SailTableCell(value: 'Unconfirmed'),
              SailTableCell(value: '-0.2500,0000'),
            ],
            rowCount: 1,
            onSort: onSort,
            contextMenuItems: contextMenuItems,
          ),
        ),
      ),
    ),
  );
}

Widget _latestTransactions({
  double width = 400,
  int sortColumn = 4,
  bool plainHeaders = false,
}) {
  const names = ['Time', 'Fee', 'TxID', 'Size', 'Height'];
  return MaterialApp(
    home: SailTheme(
      data: SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter),
      child: Scaffold(
        body: SizedBox(
          width: width,
          height: 300,
          child: SailTable(
            getRowId: (index) => 'row$index',
            phoneColumns: const [0, 1, 4],
            headerBuilder: (context) => [
              for (final name in names) plainHeaders ? Text(name) : SailTableHeaderCell(name: name),
            ],
            rowBuilder: (context, index, selected) => const [
              SailTableCell(value: '2026-12-09 21:15:56.000'),
              SailTableCell(value: '141', hugContent: true),
              SailTableCell(value: '819fc157a35d140538f92a01de185e90828ae1dd2f3eae4dbb1511b7bcb3da07'),
              SailTableCell(value: '141'),
              SailTableCell(value: '-', hugContent: true),
            ],
            rowCount: 1,
            sortColumnIndex: sortColumn,
            onSort: (column, ascending) => _sorts.add(column),
          ),
        ),
      ),
    ),
  );
}

final _sorts = <int>[];

bool _headerIsCut(WidgetTester tester, String name) {
  final paragraph = tester.renderObject<RenderParagraph>(find.text(name));
  return paragraph.didExceedMaxLines || paragraph.size.width < paragraph.getMaxIntrinsicWidth(double.infinity) - 0.5;
}

double _headerWidth(WidgetTester tester, String name) =>
    tester.getSize(find.ancestor(of: find.text(name), matching: find.byType(SailTableHeaderCell))).width;

void main() {
  tearDown(() => SailStyleValues.phoneLayoutOverride = null);

  testWidgets('the phone layout shows only the phone columns', (tester) async {
    SailStyleValues.phoneLayoutOverride = true;
    await tester.pumpWidget(_table());
    await tester.pumpAndSettle();

    for (final shown in ['Date', 'Status', 'Amount', '2026-10-31 18:42', 'Unconfirmed', '-0.2500,0000']) {
      expect(find.text(shown), findsOneWidget, reason: shown);
    }
    for (final hidden in ['TXID', 'Address', 'Note', 'Rent']) {
      expect(find.text(hidden), findsNothing, reason: hidden);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('the desktop layout shows every column', (tester) async {
    SailStyleValues.phoneLayoutOverride = false;
    await tester.pumpWidget(_table());
    await tester.pumpAndSettle();

    for (final shown in ['Date', 'TXID', 'Address', 'Note', 'Status', 'Amount']) {
      expect(find.text(shown), findsOneWidget, reason: shown);
    }
  });

  testWidgets('a sort on a phone column reports the caller column index', (tester) async {
    SailStyleValues.phoneLayoutOverride = true;
    final sorts = <int>[];
    await tester.pumpWidget(_table(onSort: (column, _) => sorts.add(column)));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Amount'));
    await tester.pumpAndSettle();

    expect(sorts, [5]);
  });

  testWidgets('a phone table sorted by a moved column shows its full header next to the arrow', (tester) async {
    SailStyleValues.phoneLayoutOverride = true;
    await tester.pumpWidget(_latestTransactions());
    await tester.pumpAndSettle();

    expect(_headerIsCut(tester, 'Height'), isFalse);
  });

  testWidgets('a tap on a plain phone header reports the caller column index', (tester) async {
    SailStyleValues.phoneLayoutOverride = true;
    _sorts.clear();
    await tester.pumpWidget(_latestTransactions(width: 800, sortColumn: 0, plainHeaders: true));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Height'));
    await tester.pumpAndSettle();

    expect(_sorts, [4]);
  });

  testWidgets('a drag keeps the minimum width of the caller column on a phone', (tester) async {
    SailStyleValues.phoneLayoutOverride = true;
    await tester.pumpWidget(_table(minColumnWidths: const {4: 200}));
    await tester.pumpAndSettle();
    expect(_headerWidth(tester, 'Status'), greaterThanOrEqualTo(200));

    final handle = find.byWidgetPredicate((w) => w.runtimeType.toString() == '_ResizeHandle').at(1);
    await tester.drag(handle, const Offset(-150, 0));
    await tester.pumpAndSettle();

    expect(_headerWidth(tester, 'Status'), greaterThanOrEqualTo(200));
  });

  testWidgets('a long press on a phone row opens the row menu', (tester) async {
    SailStyleValues.phoneLayoutOverride = true;
    await tester.pumpWidget(
      _table(
        contextMenuItems: (rowId) => [
          SailMenuItem(onSelected: () {}, child: SailText.primary12('Bump fee')),
        ],
      ),
    );
    await tester.pumpAndSettle();

    await tester.longPress(find.text('Unconfirmed'));
    await tester.pumpAndSettle();

    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Bump fee'), findsOneWidget);
  });

  testWidgets('a long press on a desktop row opens no menu', (tester) async {
    SailStyleValues.phoneLayoutOverride = false;
    await tester.pumpWidget(_table());
    await tester.pumpAndSettle();

    await tester.longPress(find.text('Unconfirmed'));
    await tester.pumpAndSettle();

    expect(find.text('Copy'), findsNothing);
  });

  for (final phone in [false, true]) {
    testWidgets('Copy closes the row menu on a ${phone ? 'phone' : 'desktop'}', (tester) async {
      SailStyleValues.phoneLayoutOverride = phone;
      await tester.pumpWidget(_table());
      await tester.pumpAndSettle();

      if (phone) {
        await tester.longPress(find.text('Unconfirmed'));
      } else {
        await tester.tap(find.text('Unconfirmed'), buttons: kSecondaryButton);
      }
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();

      expect(find.text('Copy'), findsNothing);
    });
  }

  testWidgets('a scope sets the phone layout of a table', (tester) async {
    await tester.pumpWidget(PhoneLayoutScope(phone: true, child: _table()));
    await tester.pumpAndSettle();
    expect(find.text('Status'), findsOneWidget);
    expect(find.text('Note'), findsNothing);
  });

  testWidgets('the same table shows all its columns when the phone layout ends', (tester) async {
    final table = _table();
    for (final phone in [true, false, true]) {
      await tester.pumpWidget(PhoneLayoutScope(phone: phone, child: table));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Note'), phone ? findsNothing : findsOneWidget);
    }
  });
}
