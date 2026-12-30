import 'package:coinshift/pages/tabs/btc_headers_page.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/mocks/mocks.dart';

import 'btc_mock.dart';
import 'test_utils.dart';

/// Taps the sub-tab [label] and lets its view model load.
Future<void> openTab(WidgetTester tester, String label) async {
  await tester.tap(find.text(label).first);
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  setUp(() async {
    await GetIt.I.reset();
    GetIt.I.registerSingleton<CoinShiftRPC>(btcChainRPC(12));
  });

  testWidgets('shows the BTC headers newest first with six columns and a summary', (tester) async {
    await tester.pumpSailPage(const BtcHeadersPage());
    await tester.pump(const Duration(milliseconds: 50));
    await openTab(tester, 'BTC');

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
    expect(find.text('7b6e41...000000'), findsOneWidget);
    expect(find.text('0x2'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    expect(find.text('0x207fffff'), findsNWidgets(13));
  });

  testWidgets('a failed refresh shows its error over the cached headers', (tester) async {
    await tester.pumpSailPage(const BtcHeadersPage());
    await tester.pump(const Duration(milliseconds: 50));
    await openTab(tester, 'BTC');
    (GetIt.I.get<CoinShiftRPC>() as MockCoinShiftRPC).btcHeaders = [];
    await tester.pump(const Duration(seconds: 6));

    expect(find.textContaining('Could not read the BTC headers'), findsOneWidget);
    expect(find.textContaining('Tip 12'), findsOneWidget);
  });

  test('the view model lists 13 headers newest first', () async {
    final model = GuestHeadersViewModel(pollInterval: const Duration(hours: 1));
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
    await openTab(tester, 'BTC');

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
    await openTab(tester, 'BTC');

    expect(
      find.text('Real Bitcoin mainnet headers from the Esplora API at mempool.space, checkpoint 979776'),
      findsOneWidget,
    );
    expect(find.text('CoinShift tip 979790 / source tip 979800 (syncing)'), findsOneWidget);
    expect(find.textContaining('Test headers'), findsNothing);

    // the BTC sub-tab relays too, like LTC and XMR
    await tester.tap(find.text('Relay BTC headers'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));

    expect((GetIt.I.get<CoinShiftRPC>() as MockCoinShiftRPC).relayCalls, 1);
    expect(find.text('No new BTC headers to relay'), findsOneWidget);
  });

  group('LTC', () {
    MockCoinShiftRPC rpc() => GetIt.I.get<CoinShiftRPC>() as MockCoinShiftRPC;

    setUp(() {
      withLtcHeaders(rpc(), 0, 4);
      withBchHeaders(rpc(), 0, 6);
      withXmrHeaders(rpc(), 3832543, 3832545);
    });

    Future<void> openLtc(WidgetTester tester) async {
      await tester.pumpSailPage(const BtcHeadersPage());
      await tester.pump(const Duration(milliseconds: 50));
      await openTab(tester, 'LTC');
    }

    testWidgets('the Headers tab opens on an Overview of every chain, then BTC, LTC, BCH and XMR', (tester) async {
      await tester.pumpSailPage(const BtcHeadersPage());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));

      for (final column in ['Chain', 'Mode', 'Headers', 'Size', 'Tip', 'Tip Time', 'Source Tip', 'Status']) {
        expect(find.text(column), findsOneWidget);
      }
      // BTC: heights 0..12 from a guest at 12; LTC: 0..4, forged
      expect(find.text('13'), findsOneWidget);
      expect(find.text('1.0 KB'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
      expect(find.text('400 B'), findsOneWidget);
      // BCH: 0..6, forged
      expect(find.text('7'), findsOneWidget);
      expect(find.text('560 B'), findsOneWidget);
      expect(find.text('Test headers, forged on relay'), findsNWidgets(2));
      final tabs = ['Overview', 'BTC', 'LTC', 'BCH', 'XMR'];
      final xs = [for (final tab in tabs) tester.getTopLeft(find.text(tab).first).dx];
      expect(xs, orderedEquals([...xs]..sort()));
      // XMR: the checkpoint 3832543 and 2 more, 76 bytes each, in sync with its monerod
      expect(find.text('XMR'), findsNWidgets(2));
      expect(find.text('3'), findsOneWidget);
      expect(find.text('228 B'), findsOneWidget);
      expect(find.text('3832545'), findsNWidgets(2));
      expect(find.text('Up to date'), findsNWidgets(2));
      expect(find.byKey(const ValueKey('ltc_relay')), findsNothing);
    });

    test('the overview counts from the checkpoint and says how far behind a chain is', () {
      final now = DateTime.fromMillisecondsSinceEpoch(1797830016 * 1000 + 90 * 60 * 1000);
      final summary = GuestChainSummary(
        GuestChain.ltc,
        tipHeight: 3233680,
        tipTime: 1797830016,
        info: const BtcChainInfo(
          chain: 'ltc',
          mode: 'real',
          guestNetwork: 'litecoin',
          anchorHeight: 3233664,
          anchorHash: '',
          tipHeight: 3233680,
          sourceKind: 'esplora',
          sourceTip: 3233700,
        ),
        now: now,
      );
      expect(summary.status, '20 blocks behind');
      expect(summary.count, 17);
      expect(summary.age, '90 min ago');
      expect(formatBytes(3233680 * 80), '246.7 MB');
      expect(formatBytes(17 * 80), '1.3 KB');
    });

    testWidgets('Modern keeps the single BTC page', (tester) async {
      await tester.pumpSailPage(
        SailTheme(
          data: SailThemeData.lightTheme(
            SailColorScheme.orange,
            true,
            SailFontValues.inter,
            SailThemeStyle.bitwindowV2,
          ),
          child: const BtcHeadersPage(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('LTC'), findsNothing);
      expect(find.textContaining('Tip 12'), findsOneWidget);
    });

    testWidgets('the LTC sub-tab shows forged test headers and forges more', (tester) async {
      await openLtc(tester);

      expect(
        find.text('Test headers: forged by CoinShift under Litecoin regtest rules (not real Litecoin)'),
        findsOneWidget,
      );
      expect(find.text('CoinShift tip 4; new test headers are forged when you relay'), findsOneWidget);
      expect(find.textContaining('Tip 4  c0ffee00'), findsOneWidget);
      expect(find.textContaining('Tip 12'), findsNothing);
      expect(find.text('0x207fffff'), findsNWidgets(5));

      rpc().ltcRelayResult = RelayBtcHeadersResult(
        txid: 'ab' * 32,
        count: 6,
        firstHeight: 5,
        lastHeight: 10,
        sourceTipHeight: 10,
        sourceTipHash: '',
      );
      await tester.tap(find.text('Forge 6 LTC headers'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));

      expect(rpc().ltcRelayCalls, [6]);
      expect(find.text('Forged LTC headers 5..10 in ${'ab' * 32}; the next ECX block adds them'), findsOneWidget);
    });

    testWidgets('the LTC sub-tab says it shows real Litecoin headers, and from where', (tester) async {
      withLtcHeaders(rpc(), 3233664, 3233680);
      rpc().ltcChainInfo = const BtcChainInfo(
        chain: 'ltc',
        mode: 'real',
        guestNetwork: 'litecoin',
        anchorHeight: 3233664,
        anchorHash: '53479967696e78e6a4dfb0945746c12bf918399cd2e7f6b894f5912dc0ee3256',
        tipHeight: 3233680,
        sourceKind: 'esplora',
        sourceHost: 'litecoinspace.org',
        sourceTip: 3233700,
      );
      await openLtc(tester);

      expect(
        find.text('Real Litecoin mainnet headers from the Esplora API at litecoinspace.org, checkpoint 3233664'),
        findsOneWidget,
      );
      expect(find.text('CoinShift tip 3233680 / source tip 3233700 (syncing)'), findsOneWidget);

      await tester.tap(find.text('Relay LTC headers'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));

      expect(rpc().ltcRelayCalls, [null]);
      expect(find.text('No new LTC headers to relay'), findsOneWidget);
    });

    test('the LTC view model lists the LTC headers newest first', () async {
      final model = GuestHeadersViewModel(chain: GuestChain.ltc, pollInterval: const Duration(hours: 1));
      await model.refresh();
      expect(model.headers.map((h) => h.height), [4, 3, 2, 1, 0]);
      expect(model.chainInfo?.isLtc, isTrue);
      model.dispose();
    });
  });

  group('BCH', () {
    MockCoinShiftRPC rpc() => GetIt.I.get<CoinShiftRPC>() as MockCoinShiftRPC;

    setUp(() => withBchHeaders(rpc(), 0, 4));

    Future<void> openBch(WidgetTester tester) async {
      await tester.pumpSailPage(const BtcHeadersPage());
      await tester.pump(const Duration(milliseconds: 50));
      await openTab(tester, 'BCH');
    }

    testWidgets('the BCH sub-tab shows forged test headers and forges more', (tester) async {
      await openBch(tester);

      expect(
        find.text('Test headers: forged by CoinShift under Bitcoin Cash regtest rules (not real Bitcoin Cash)'),
        findsOneWidget,
      );
      expect(find.text('CoinShift tip 4; new test headers are forged when you relay'), findsOneWidget);
      expect(find.textContaining('Tip 4  bcbcbc00'), findsOneWidget);
      expect(find.textContaining('Tip 12'), findsNothing);

      rpc().bchRelayResult = RelayBtcHeadersResult(
        txid: 'ef' * 32,
        count: 6,
        firstHeight: 5,
        lastHeight: 10,
        sourceTipHeight: 10,
        sourceTipHash: '',
      );
      await tester.tap(find.text('Forge 6 BCH headers'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));

      expect(rpc().bchRelayCalls, [6]);
      expect(rpc().ltcRelayCalls, isEmpty);
      expect(find.text('Forged BCH headers 5..10 in ${'ef' * 32}; the next ECX block adds them'), findsOneWidget);
    });

    testWidgets('the BCH sub-tab says it shows real Bitcoin Cash headers from an Electrum server', (tester) async {
      withBchHeaders(rpc(), 983808, 983820);
      rpc().bchChainInfo = const BtcChainInfo(
        chain: 'bch',
        mode: 'real',
        guestNetwork: 'bitcoincash',
        anchorHeight: 983808,
        anchorHash: '0000000000000000010d38a51c334207a3855b8a526a7da748da46864681a6c3',
        tipHeight: 983820,
        sourceKind: 'electrum',
        sourceHost: 'bch.imaginary.cash:50002',
        sourceTip: 983850,
      );
      await openBch(tester);

      expect(
        find.text(
          'Real Bitcoin Cash mainnet headers from the Electrum server at bch.imaginary.cash:50002, checkpoint 983808',
        ),
        findsOneWidget,
      );
      expect(find.text('CoinShift tip 983820 / source tip 983850 (syncing)'), findsOneWidget);

      await tester.tap(find.text('Relay BCH headers'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));

      expect(rpc().bchRelayCalls, [null]);
      expect(find.text('No new BCH headers to relay'), findsOneWidget);
    });

    test('a real BCH chain read from your own node names Bitcoin Cash Node', () {
      const info = BtcChainInfo(
        chain: 'bch',
        mode: 'real',
        guestNetwork: 'bitcoincash',
        anchorHeight: 983808,
        anchorHash: '',
        tipHeight: 983808,
        sourceKind: 'core',
        sourceHost: '127.0.0.1:8332',
      );
      expect(
        info.modeLine,
        'Real Bitcoin Cash mainnet headers from the Bitcoin Cash Node at 127.0.0.1:8332, checkpoint 983808',
      );
      expect(info.symbol, 'BCH');
    });

    test('the BCH view model lists the BCH headers newest first', () async {
      final model = GuestHeadersViewModel(chain: GuestChain.bch, pollInterval: const Duration(hours: 1));
      await model.refresh();
      expect(model.headers.map((h) => h.height), [4, 3, 2, 1, 0]);
      expect(model.chainInfo?.isBch, isTrue);
      model.dispose();
    });
  });

  group('XMR', () {
    MockCoinShiftRPC rpc() => GetIt.I.get<CoinShiftRPC>() as MockCoinShiftRPC;

    setUp(() => withXmrHeaders(rpc(), 3832543, 3832553));

    testWidgets('the XMR sub-tab shows real Monero headers and relays more', (tester) async {
      rpc().xmrChainInfo = const BtcChainInfo(
        chain: 'xmr',
        mode: 'real',
        guestNetwork: 'monero',
        anchorHeight: 3832543,
        anchorHash: '43ad72b5d2a30574e58b72c1d39d677bdecfde8aa2231ab615998dd29d7ebe2d',
        tipHeight: 3832553,
        sourceKind: 'monerod',
        sourceHost: 'xmr-node.cakewallet.com:18081',
        sourceTip: 3832600,
      );
      await tester.pumpSailPage(const BtcHeadersPage());
      await tester.pump(const Duration(milliseconds: 50));
      await openTab(tester, 'XMR');

      expect(
        find.text('Real Monero mainnet headers from the monerod at xmr-node.cakewallet.com:18081, checkpoint 3832543'),
        findsOneWidget,
      );
      expect(find.text('CoinShift tip 3832553 / source tip 3832600 (syncing)'), findsOneWidget);
      expect(find.textContaining('Tip 3832553  e229401c'), findsOneWidget);
      expect(find.textContaining('cumulative difficulty 745,555,820,111,611,716'), findsOneWidget);
      for (final column in ['Height', 'Id', 'Time', 'Difficulty', 'Txs', 'L2 Block']) {
        expect(find.text(column), findsOneWidget);
      }
      expect(find.text('e22940...be01aa'), findsOneWidget);
      expect(find.text('781,799,018,475'), findsNWidgets(10));

      rpc().xmrRelayResult = RelayBtcHeadersResult(
        txid: 'cd' * 32,
        count: 47,
        firstHeight: 3832554,
        lastHeight: 3832600,
        sourceTipHeight: 3832600,
        sourceTipHash: '',
      );
      await tester.tap(find.text('Relay XMR headers'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));

      expect(rpc().xmrRelayCalls, [null]);
      expect(
        find.text('Relayed XMR headers 3832554..3832600 in ${'cd' * 32}; the next ECX block adds them'),
        findsOneWidget,
      );
    });

    test('the XMR view model lists the XMR headers newest first', () async {
      final model = XmrHeadersViewModel(pollInterval: const Duration(hours: 1));
      await model.refresh();
      expect(model.headers.first.height, 3832553);
      expect(model.headers.last.height, 3832543);
      expect(model.headers.last.difficultyDisplay, '—');
      expect(model.chainInfo?.isXmr, isTrue);
      model.dispose();
    });

    test('a relay result names the XMR source tip by its id', () {
      final r = RelayBtcHeadersResult.fromJson({'count': 0, 'source_tip_height': 7, 'source_tip_id': 'ab' * 32});
      expect(r.sourceTipHash, 'ab' * 32);
      expect(groupDigits('1234567'), '1,234,567');
      expect(groupDigits('999'), '999');
    });
  });
}
