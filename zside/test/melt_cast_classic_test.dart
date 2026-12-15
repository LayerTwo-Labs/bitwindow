import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:zside/pages/tabs/zside/zside_bill_page.dart';
import 'package:zside/pages/tabs/zside/zside_melt_cast_classic.dart';
import 'package:zside/providers/cast_provider.dart';

import 'test_utils.dart';

UnshieldedUTXO coin(String id, double amount) =>
    UnshieldedUTXO(txid: '$id:0', address: 'addr_$id', amount: amount, confirmations: 3, generated: false, raw: id);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bills follow the Qt days: 1 sat Saturday, then a day earlier per doubling', () {
    expect(
      [for (var p = 1; p <= 8; p++) billDayName(p)],
      [
        'Saturday',
        'Friday',
        'Thursday',
        'Wednesday',
        'Tuesday',
        'Monday',
        'Sunday',
        'Saturday',
      ],
    );
    expect(billWeekday(42), DateTime.sunday);
  });

  test('a z-balance casts as up to 4 bills, largest first, each above the fee', () {
    expect(billsForAmount(75000000, 1000), [27, 23, 22, 21]);
    expect(billsForAmount(20000, 1000), [15, 11]);
    expect(billsForAmount(10000, 10000), isEmpty);
    expect(billsForAmount(1 << 45, 1000), [42, 42, 42, 42]);
  });

  test('a z-balance pays the deshield fee on top of each bill it casts', () {
    expect(billsForAmount(32768, 1000).first, 15, reason: 'a 32768 bill leaves nothing for its fee');
    expect(billsForAmount(32768 + 1000, 1000), [16]);
    for (final sats in [5000, 32768, 75000000, 123456789]) {
      final bills = billsForAmount(sats, 1000);
      final cost = bills.fold<int>(0, (sum, powerOf) => sum + (1 << (powerOf - 1)) + 1000);
      expect(cost, lessThanOrEqualTo(sats), reason: '$sats casts $bills');
    }
  });

  test('a bill amount is a power of two up to 2^41 sats', () {
    expect(isBillAmount(1), isTrue);
    expect(isBillAmount(1 << 41), isTrue);
    expect(isBillAmount(1 << 42), isFalse);
    expect(isBillAmount(50000000), isFalse);
    expect(isBillAmount(0), isFalse);
  });

  test('ETA and UTC labels read as in Qt', () {
    final now = DateTime.utc(2026, 12, 14, 9, 5, 3);
    expect(utcLabel(now), 'Mon Dec 14 09:05:03');
    expect(billEtaLabel(DateTime.utc(2026, 12, 14, 23), now), 'Today');
    expect(billEtaLabel(DateTime.utc(2026, 12, 15), now), 'Tomorrow');
    expect(billEtaLabel(DateTime.utc(2026, 12, 18), now), '4 Days');
  });

  testWidgets('each transparent coin has a Melt button; a bill amount shows green, any other on red', (tester) async {
    final melted = <String>[];
    await tester.pumpSailPage(
      SizedBox(
        height: 400,
        child: MeltCoinTable(
          coins: [coin('bill', 0.16777216), coin('odd', 0.5)],
          onMelt: (c) => melted.add(c.raw),
        ),
      ),
    );

    for (final header in ['Amount', 'Address', '# Conf']) {
      expect(find.text(header), findsOneWidget);
    }
    Color? colorOf(String text) => tester.widget<Text>(find.text(text)).style?.color;
    expect(colorOf('0.1677,7216'), billGreen);
    expect(find.byWidgetPredicate((w) => w is Container && w.color == nonBillRed), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('melt_odd')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(melted, ['odd']);
  });

  testWidgets('the cast table lists each bill with its day and ETA, and casts one', (tester) async {
    final cast = <int>[];
    await tester.pumpSailPage(
      SizedBox(
        height: 300,
        child: CastBillTable(bills: const [27, 23], etaOf: (p) => 'eta$p', onCast: cast.add),
      ),
    );

    for (final text in ['Bill Amount', 'Broadcast Day', 'ETA', '0.6710,8864', 'Monday', 'eta27', '0.0419,4304']) {
      expect(find.text(text), findsOneWidget);
    }
    await tester.tap(find.byKey(const ValueKey('cast_23')));
    await tester.pumpAndSettle();
    expect(cast, [23]);
  });

  testWidgets('the Qt bill table: 14 days down, 42 bills in three columns', (tester) async {
    await tester.pumpSailPage(const SingleChildScrollView(child: ClassicBillTable()));

    expect(find.text('Saturday'), findsNWidgets(2));
    expect(find.text('Sunday'), findsNWidgets(2));
    for (final bill in ['0.0000,0001', '0.0000,8192', '0.0001,6384', '1.3421,7728', '2.6843,5456', '21990.2325,5552']) {
      expect(find.text(bill), findsOneWidget);
    }
    expect(
      find.text('These bills are the fixed amounts that all Cast operations will choose from.'),
      findsOneWidget,
    );
  });

  testWidgets('a Melt or Cast frame melts or casts everything on a click', (tester) async {
    var taps = 0;
    await tester.pumpSailPage(
      MeltCastFrame(icon: SailSVGAsset.iconMelt, title: 'Melt', line: 'line', onTap: () => taps++),
    );
    await tester.tap(find.text('Melt'));
    expect(taps, 1);
  });
}
