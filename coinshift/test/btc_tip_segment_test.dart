import 'dart:async';

import 'package:coinshift/widgets/btc_tip_segment.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/mocks/mocks.dart';

import 'btc_mock.dart';
import 'test_utils.dart';

/// A node whose tip answers once [gate] completes.
class _SlowRPC extends MockCoinShiftRPC {
  final Completer<void> gate = Completer();
  final MockCoinShiftRPC headers = btcChainRPC(12);

  @override
  Future<BtcHeaderInfo> getBtcHeaderTip() async {
    await gate.future;
    return headers.getBtcHeaderTip();
  }
}

void main() {
  setUp(() async => GetIt.I.reset());

  testWidgets('shows a dash until the first read, then the tip; a tap opens BTC Headers', (tester) async {
    // Made in the test zone, so pump completes its future.
    final rpc = _SlowRPC();
    GetIt.I.registerSingleton<CoinShiftRPC>(rpc);
    var taps = 0;
    await tester.pumpSailPage(Center(child: BtcTipSegment(onTap: () => taps++)));
    expect(find.text('BTC: —'), findsOneWidget);

    rpc.gate.complete();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(find.text('BTC: 12 (7b6e41ce…)'), findsOneWidget);
    final tooltip = tester.widget<Tooltip>(find.byType(Tooltip));
    expect(tooltip.message, contains('Height 12'));
    expect(tooltip.message, contains('Chainwork 0x1a'));
    expect(tooltip.message, contains('Arrived in L2 block 12'));

    await tester.tap(find.text('BTC: 12 (7b6e41ce…)'));
    expect(taps, 1);
  });
}
