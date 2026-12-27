import 'package:bitwindow/pages/wallet/widgets/transaction_graph_card.dart';
import 'package:bitwindow/widgets/tx_flow_diagram.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sidechain_core/sidechain_core.dart';

import 'test_utils.dart';

void main() {
  group('graphLabelTops', () {
    test('a row sits at its band center', () {
      expect(graphLabelTops([50, 150], 20, 200), [40, 140]);
    });

    test('rows of thin bands do not overlap', () {
      expect(graphLabelTops([100, 104, 108], 20, 300), [90, 110, 130]);
    });

    test('rows that run past the bottom move up', () {
      expect(graphLabelTops([190, 196, 199], 20, 200), [140, 160, 180]);
    });
  });

  testWidgets('the card labels every coin, output and the fee', (tester) async {
    await tester.pumpSailPage(
      const SizedBox(
        width: 1000,
        child: TransactionGraphCard(
          walletName: 'wallet1',
          hasSend: true,
          unit: BitcoinUnit.btc,
          spends: [GraphLine(sats: 100_000_000, address: 'ecash:qzx8abcdefghm4n7', kind: FlowKind.input)],
          creates: [
            GraphLine(sats: 25_000_000, address: 'ecash:qp3wabcdefghypyy', kind: FlowKind.payment),
            GraphLine(sats: 74_999_774, address: '', kind: FlowKind.change),
            GraphLine(sats: 226, address: '', kind: FlowKind.fee),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Transaction Graph'), findsOneWidget);
    expect(find.textContaining('Spends · 1 coin'), findsOneWidget);
    expect(find.textContaining('Creates · 2 outputs +\u00A0fee'), findsOneWidget);
    expect(find.text('Payment'), findsOneWidget);
    expect(find.text('Change'), findsOneWidget);
    expect(find.text('back to wallet1'), findsOneWidget);
    expect(find.text('fee, paid to the miner'), findsOneWidget);
    expect(find.byType(TxFlowPlot), findsOneWidget);
  });

  testWidgets('each address shows in the form the Send fields show', (tester) async {
    await tester.pumpSailPage(
      const SizedBox(
        width: 1000,
        child: TransactionGraphCard(
          walletName: 'wallet1',
          hasSend: true,
          unit: BitcoinUnit.btc,
          spends: [
            GraphLine(
              sats: 100_000_000,
              address: 'bcrt1p0j3gn3m5pmlyc7egywq5nl0lf0ee2jntatka38577zfk95k6h76qg0g4zf',
              kind: FlowKind.input,
            ),
          ],
          creates: [
            GraphLine(
              sats: 10_000_000,
              address: 'bcrt1qm8kvsshl756yx06hcq3njcmyns2eke2c9606kz',
              kind: FlowKind.payment,
            ),
            GraphLine(sats: 20_000_000, address: 'mnoF2LocwSRnACKHjcBkQQJadSSW3xuXfB', kind: FlowKind.payment),
            GraphLine(sats: 30_000_000, address: '2NGUU9qx32ksrNoyaFpjtipBP9M4k77Ndty', kind: FlowKind.payment),
            GraphLine(sats: 39_999_000, address: '', kind: FlowKind.change),
            GraphLine(sats: 1000, address: '', kind: FlowKind.fee),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('bc1p0j3gn…5udu'), findsOneWidget);
    expect(find.text('bc1qm8kvs…dy6c'), findsOneWidget);
    expect(find.text('18HHjHie8…FCkB'), findsOneWidget);
    expect(find.text('3QvG6721R…PzwC'), findsOneWidget);
    expect(find.textContaining('bcrt1'), findsNothing);
    expect(find.textContaining('mnoF2'), findsNothing);
    expect(find.textContaining('2NGUU'), findsNothing);
  });

  testWidgets('an empty send asks for an address and an amount', (tester) async {
    await tester.pumpSailPage(
      const SizedBox(
        width: 1000,
        child: TransactionGraphCard(
          walletName: 'wallet1',
          hasSend: false,
          unit: BitcoinUnit.btc,
          spends: [],
          creates: [],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Enter an address and an amount to see the graph.'), findsOneWidget);
    expect(find.byType(TxFlowPlot), findsNothing);
  });

  testWidgets('a send with no known fee says the graph waits for the fee', (tester) async {
    await tester.pumpSailPage(
      const SizedBox(
        width: 1000,
        child: TransactionGraphCard(
          walletName: 'wallet1',
          hasSend: true,
          unit: BitcoinUnit.btc,
          spends: [],
          creates: [],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('The graph shows when the fee is known.'), findsOneWidget);
    expect(find.text('Enter an address and an amount to see the graph.'), findsNothing);
    expect(find.byType(TxFlowPlot), findsNothing);
  });

  testWidgets('a first BIP47 payment says why the graph shows no coins', (tester) async {
    await tester.pumpSailPage(
      const SizedBox(
        width: 1000,
        child: TransactionGraphCard(
          walletName: 'wallet1',
          hasSend: true,
          coinsAtSend: true,
          unit: BitcoinUnit.btc,
          spends: [],
          creates: [],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('A first BIP47 payment selects its coins when it sends. The graph cannot show them before the send.'),
      findsOneWidget,
    );
    expect(find.text('Enter an address and an amount to see the graph.'), findsNothing);
  });

  testWidgets('the card shows each amount in the selected unit', (tester) async {
    await tester.pumpSailPage(
      const SizedBox(
        width: 1000,
        child: TransactionGraphCard(
          walletName: 'wallet1',
          hasSend: true,
          unit: BitcoinUnit.sats,
          spends: [GraphLine(sats: 100_000_000, address: 'bcrt1qcoin', kind: FlowKind.input)],
          creates: [
            GraphLine(sats: 25_000_000, address: 'bcrt1qpay', kind: FlowKind.payment),
            GraphLine(sats: 74_999_774, address: '', kind: FlowKind.change),
            GraphLine(sats: 226, address: '', kind: FlowKind.fee),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Spends · 1 coin · ${formatSatoshis(100_000_000)}'), findsOneWidget);
    for (final sats in [100_000_000, 25_000_000, 74_999_774, 226]) {
      expect(find.text(formatSatoshis(sats)), findsOneWidget);
    }
    expect(find.textContaining(activeTicker.symbol), findsNothing);
  });
}
