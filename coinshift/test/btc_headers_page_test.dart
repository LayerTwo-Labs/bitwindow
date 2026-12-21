import 'package:coinshift/pages/tabs/btc_headers_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/mocks/mocks.dart';

import 'btc_mock.dart';
import 'test_utils.dart';

void main() {
  setUp(() async {
    await GetIt.I.reset();
    GetIt.I.registerSingleton<CoinShiftRPC>(btcChainRPC(12));
  });

  testWidgets('shows the BTC headers newest first with six columns and a summary', (tester) async {
    await tester.pumpSailPage(const BtcHeadersPage());
    await tester.pump(const Duration(milliseconds: 50));

    for (final column in ['Height', 'Hash', 'Time', 'Bits', 'Work', 'L2 Block']) {
      expect(find.text(column), findsOneWidget);
    }
    expect(
      find.text('Tip 12  7b6e41ce${'0' * 56}  chainwork 0x1a  (13 headers shown)'),
      findsOneWidget,
    );
    final heights = tester
        .widgetList<SailTableCell>(find.byType(SailTableCell))
        .map((c) => c.value)
        .where((v) => RegExp(r'^\d+$').hasMatch(v))
        .toList();
    expect(heights.first, '12');
    expect(find.text('7b6e41ce…'), findsOneWidget);
    expect(find.text('0x2'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    expect(find.text('0x207fffff'), findsNWidgets(13));
  });

  testWidgets('a failed refresh shows its error over the cached headers', (tester) async {
    await tester.pumpSailPage(const BtcHeadersPage());
    await tester.pump(const Duration(milliseconds: 50));
    (GetIt.I.get<CoinShiftRPC>() as MockCoinShiftRPC).btcHeaders = [];
    await tester.pump(const Duration(seconds: 6));

    expect(find.textContaining('Could not read the BTC headers'), findsOneWidget);
    expect(find.textContaining('Tip 12'), findsOneWidget);
  });

  test('the view model lists 13 headers newest first', () async {
    final model = BtcHeadersViewModel(pollInterval: const Duration(hours: 1));
    await model.refresh();
    expect(model.headers, hasLength(13));
    expect(model.headers.first.height, 12);
    expect(model.headers.last.height, 0);
    model.dispose();
  });

  test('a header time is local yyyy-MM-dd HH:mm:ss', () {
    expect(formatHeaderTime(0), matches(RegExp(r'^19(69|70)-\d\d-\d\d \d\d:\d\d:\d\d$')));
  });

  testWidgets('says it shows test headers from the local guest', (tester) async {
    await tester.pumpSailPage(const BtcHeadersPage());
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Test headers: local regtest BTC guest (not real Bitcoin)'), findsOneWidget);
    expect(find.text('CoinShift tip 12 / source tip 12'), findsOneWidget);
  });

  testWidgets('says it shows real Bitcoin mainnet headers, and from where', (tester) async {
    (GetIt.I.get<CoinShiftRPC>() as MockCoinShiftRPC).btcChainInfo = const BtcChainInfo(
      mode: 'real',
      guestNetwork: 'bitcoin',
      anchorHeight: 979776,
      anchorHash: '00000000000000000000c067ef208d790c0c7412a13491415298d39117cb8324',
      tipHeight: 979790,
      sourceKind: 'esplora',
      sourceHost: 'mempool.space',
      sourceTip: 979800,
    );
    await tester.pumpSailPage(const BtcHeadersPage());
    await tester.pump(const Duration(milliseconds: 50));

    expect(
      find.text('Real Bitcoin mainnet headers from the Esplora API at mempool.space, checkpoint 979776'),
      findsOneWidget,
    );
    expect(find.text('CoinShift tip 979790 / source tip 979800 (syncing)'), findsOneWidget);
    expect(find.textContaining('Test headers'), findsNothing);
  });
}
