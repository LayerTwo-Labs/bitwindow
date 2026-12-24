import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/utils/compact_number.dart';
import 'package:bitwindow/widgets/fee_coinnews.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';

import 'test_utils.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a fee of up to four digits shows whole, a longer one in scientific notation', () {
    expect(compactSats(6), '6');
    expect(compactSats(12), '12');
    expect(compactSats(1011), '1011');
    expect(compactSats(9999), '9999');
    expect(compactSats(10000), '1.00e4');
    expect(compactSats(10987), '1.10e4');
    expect(compactSats(54321), '5.43e4');
    expect(compactSats(99999), '1.00e5');
    expect(compactSats(6785939), '6.79e6');
  });

  test('a height takes a comma between each three digits', () {
    expect(withCommas(0), '0');
    expect(withCommas(999), '999');
    expect(withCommas(1000), '1,000');
    expect(withCommas(987499), '987,499');
    expect(withCommas(1022814), '1,022,814');
  });

  group('Classic', () {
    final classic = SailThemeData.lightTheme(
      SailColorScheme.orange,
      false,
      SailFontValues.inter,
      SailThemeStyle.classic,
    );
    final time = Timestamp.fromDateTime(DateTime(2026, 12, 10, 16, 56, 13));

    Future<void> pump(WidgetTester tester, Widget table) async {
      SailStyleValues.phoneLayoutOverride = false;
      addTearDown(() => SailStyleValues.phoneLayoutOverride = null);
      await tester.pumpSailPage(
        SailTheme(
          data: classic,
          child: SizedBox(width: 700, height: 400, child: table),
        ),
      );
      await tester.pumpAndSettle();
    }

    void expectOwnColumn(WidgetTester tester, String header, String value) {
      final cell = find.text(value);
      expect(cell, findsOneWidget, reason: '$value must be a cell of its own');
      expect(
        tester.getTopLeft(cell).dx,
        closeTo(tester.getTopLeft(find.text(header)).dx, 2),
        reason: '$value must start under $header',
      );
    }

    testWidgets('Coin News shows Fee, Time and News columns, with the fee in sats', (tester) async {
      await pump(
        tester,
        FeeCoinNewsTable(
          emptyText: 'No stories yet.',
          loading: false,
          entries: [
            CoinNews(topic: 'a1a1a1a1', headline: 'Blocks are full', feeSats: Int64(54321), createTime: time),
          ],
        ),
      );

      expectOwnColumn(tester, 'Fee', '5.43e4');
      expectOwnColumn(tester, 'Time', 'Dec 10 16:56');
      expectOwnColumn(tester, 'News', 'Blocks are full');
      expect(
        tester.getTopLeft(find.text('Fee')).dx,
        lessThan(tester.getTopLeft(find.text('Time')).dx),
      );
      expect(
        tester.getTopLeft(find.text('Time')).dx,
        lessThan(tester.getTopLeft(find.text('News')).dx),
      );
    });

    testWidgets('latest transactions show the fee in compact sats', (tester) async {
      const txid = '8c1f0a3e9b7d4e52a6f1c0d93b2e7a845f6c1d0e2b3a4c5d6e7f8091a2b3c4d5';
      await pump(
        tester,
        LatestTransactionTable(
          entries: [
            RecentTransaction(
              txid: txid,
              feeSats: Int64(6785939),
              virtualSize: 141,
              time: time,
              confirmedInBlock: 1022814,
            ),
          ],
        ),
      );

      expectOwnColumn(tester, 'sats', '6.79e6');
      expect(find.text('Fee'), findsNothing);
    });

    testWidgets('latest blocks show the height with commas', (tester) async {
      await pump(
        tester,
        LatestBlocksTable(
          blocks: [
            Block(height: 987499, hash: 'ab' * 32, blockTime: time, txids: ['coinbase'], txCount: 1),
          ],
        ),
      );

      expectOwnColumn(tester, 'Height', '987,499');
    });
  });
}
