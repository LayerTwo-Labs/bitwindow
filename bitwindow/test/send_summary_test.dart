import 'package:bitwindow/pages/wallet/wallet_send.dart';
import 'package:bitwindow/utils/coin_selection.dart';
import 'package:bitwindow/widgets/tx_flow_diagram.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sidechain_core/bitcoin.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' show PreviewSendOutput, PreviewSendResponse;
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' hide CoinSelectionStrategy;

void main() {
  group('summarySats', () {
    test('a known fee shows the sum', () {
      expect(summarySats(40_000_226, (sats) => '$sats sats'), '40000226 sats');
    });

    test('a failed fee preview shows a dash, not an older fee', () {
      expect(summarySats(null, (sats) => '$sats sats'), '–');
    });
  });

  group('knownSummarySats', () {
    test('a priced send shows its sum', () {
      expect(knownSummarySats(40_000_423, hasSend: true, feeFailed: false), 40_000_423);
    });

    test('a form with no address or amount shows no sum', () {
      expect(knownSummarySats(1122, hasSend: false, feeFailed: false), isNull);
    });

    test('a failed fee shows no sum', () {
      expect(knownSummarySats(40_000_423, hasSend: true, feeFailed: true), isNull);
    });
  });

  group('feeTargetLabel', () {
    test('names each menu target', () {
      expect(sendFeeTargets.map(feeTargetLabel), ['Next block', '3 blocks', '6 blocks']);
    });

    test('a typed fee reads Custom', () {
      expect(feeTargetLabel(null), 'Custom');
    });
  });

  group('payFromLabel', () {
    test('no coins picked shows the strategy', () {
      expect(
        payFromLabel(CoinSelectionStrategy.largestFirst, const [], BitcoinUnit.btc),
        CoinSelectionStrategy.largestFirst.displayName,
      );
    });

    test('coins picked by hand show the count and the total', () {
      final coins = [
        UnspentOutput(output: 'a:0', valueSats: Int64(100_000_000)),
        UnspentOutput(output: 'b:1', valueSats: Int64(25_000_000)),
      ];
      expect(
        payFromLabel(CoinSelectionStrategy.largestFirst, coins, BitcoinUnit.btc),
        startsWith('2 UTXOs · 1.2500,0000'),
      );
    });

    test('the total uses the selected unit', () {
      final coins = [
        UnspentOutput(output: 'a:0', valueSats: Int64(100_000_000)),
        UnspentOutput(output: 'b:1', valueSats: Int64(25_000_000)),
      ];
      expect(
        payFromLabel(CoinSelectionStrategy.largestFirst, coins, BitcoinUnit.sats),
        '2 UTXOs · ${formatSatoshis(125_000_000)}',
      );
    });
  });

  group('sendGraphCreates', () {
    PreviewSendOutput out(String address, int sats) => PreviewSendOutput(address: address, amountSats: Int64(sats));
    final change = PreviewSendOutput(amountSats: Int64(300), isChange: true);

    test('shows the outputs the backend built, in the order of the form', () {
      final lines = sendGraphCreates(
        PreviewSendResponse(feeSats: Int64(226), outputs: [change, out('b', 1000), out('a', 2000)]),
        addresses: ['a', 'b'],
      );

      expect(lines.map((l) => l.kind), [FlowKind.payment, FlowKind.payment, FlowKind.change, FlowKind.fee]);
      expect(lines.map((l) => l.sats), [2000, 1000, 300, 226]);
      expect(lines.map((l) => l.address), ['a', 'b', '', '']);
    });

    test('a send with no change shows none', () {
      final lines = sendGraphCreates(
        PreviewSendResponse(feeSats: Int64(1300), outputs: [out('a', 2000)]),
        addresses: ['a'],
      );

      expect(lines.map((l) => l.kind), [FlowKind.payment, FlowKind.fee]);
    });
  });
}
