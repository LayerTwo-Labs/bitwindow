import 'package:bitwindow/pages/overview_page.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';

import 'test_utils.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() => SailStyleValues.phoneLayoutOverride = null);

  final time = DateTime.utc(2026, 11, 1, 9, 42, 13);
  final timeText = formatTime(time);

  RecentTransaction tx({int fee = 141, int? height = 1022811}) => RecentTransaction(
    txid: 'a1b2c3d4e5f6a1b2c3d4e5f6a1b2c3d4e5f6a1b2c3d4e5f6a1b2c3d4e5f6${fee.toRadixString(16).padLeft(4, '0')}',
    feeSats: Int64(fee),
    virtualSize: 222,
    time: Timestamp.fromDateTime(time),
    confirmedInBlock: height,
  );

  double cellWidth(WidgetTester tester, String value) =>
      tester.getSize(find.ancestor(of: find.text(value), matching: find.byType(SailTableCell))).width;

  Future<void> pumpTable(WidgetTester tester, double width, [List<RecentTransaction>? entries]) async {
    await loadBundledFonts();
    await tester.pumpSailPage(
      SizedBox(
        width: width,
        height: 300,
        child: LatestTransactionTable(entries: entries ?? [tx()]),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('on a phone the latest transactions fit the full time next to a narrow fee and height', (tester) async {
    SailStyleValues.phoneLayoutOverride = true;
    await pumpTable(tester, 390);

    expect(cellWidth(tester, '141'), lessThanOrEqualTo(56));
    expect(cellWidth(tester, '1022811'), lessThanOrEqualTo(83));
    final timeLine = tester.getSize(find.text(timeText));
    expect(timeLine.height, tester.getSize(find.text('141')).height);
    expect(timeLine.width, lessThanOrEqualTo(cellWidth(tester, timeText) - 24));
    expect(tester.takeException(), isNull);
  });

  testWidgets('on a phone each fee and height shows on one line', (tester) async {
    SailStyleValues.phoneLayoutOverride = true;
    await pumpTable(tester, 390, [tx(fee: 8601), tx(fee: 123456, height: null)]);

    void expectOneLine(String value) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(value).first, matching: find.byType(RichText)),
      );
      expect(
        paragraph.size.width,
        greaterThanOrEqualTo(paragraph.getMaxIntrinsicWidth(double.infinity) - 0.5),
        reason: '$value wraps',
      );
    }

    for (final value in ['8601', '1.23e5', '1022811', timeText]) {
      expectOneLine(value);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('on the desktop the fee column hugs its compact value, and the height stretches', (tester) async {
    SailStyleValues.phoneLayoutOverride = false;
    await pumpTable(tester, 1200);

    expect(cellWidth(tester, '141'), lessThanOrEqualTo(56));
    expect(cellWidth(tester, '1022811'), greaterThan(76));
  });

  final graffitiTime = DateTime(2026, 5, 22, 8, 8);

  OPReturn graffiti() => OPReturn(
    id: Int64(1),
    message: 'Chancellor on brink of second bailout for banks',
    txid: 'f0e1d2c3b4a5f0e1d2c3b4a5f0e1d2c3b4a5f0e1d2c3b4a5f0e1d2c3b4a5f0e1',
    height: 1022745,
    createTime: Timestamp.fromDateTime(graffitiTime),
  );

  Future<void> pumpGraffiti(WidgetTester tester, double width) async {
    await loadBundledFonts();
    await tester.pumpSailPage(
      SizedBox(
        width: width,
        height: 300,
        child: GraffitiTable(entries: [graffiti()], sortColumn: 'time', sortAscending: false, onSort: (_) {}),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('on a phone the graffiti table shows time, height and a message that fills the rest', (tester) async {
    SailStyleValues.phoneLayoutOverride = true;
    await pumpGraffiti(tester, 390);

    final shortTime = formatTime(graffitiTime);
    expect(cellWidth(tester, shortTime), closeTo(140, 1));
    expect(cellWidth(tester, '1022745'), closeTo(76, 1));
    expect(find.text('TXID'), findsNothing);
    final message = cellWidth(tester, 'Chancellor on brink of second bailout for banks');
    expect(message, closeTo(390 - 140 - 76, 2));
    expect(tester.getSize(find.text(shortTime)).height, tester.getSize(find.text('1022745')).height);
    expect(tester.takeException(), isNull);
  });

  testWidgets('on the desktop the graffiti table keeps every column and the long time', (tester) async {
    SailStyleValues.phoneLayoutOverride = false;
    await pumpGraffiti(tester, 1200);

    expect(find.text('TXID'), findsOneWidget);
    expect(find.text(formatTime(graffitiTime)), findsOneWidget);
  });
}
