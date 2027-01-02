import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/widgets/modern_bmm_bid.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/bmm/v1/bmm.pb.dart' as bmmpb;

import 'modern_harness.dart';
import 'modern_panel_host.dart';
import 'test_utils.dart';

const _tip = 'tt';
const _parent = 'pp';
const _mined = 'mm';

final _blocks = [
  Block(hash: _tip * 32, height: 901, previousBlockHash: _mined * 32),
  Block(hash: _mined * 32, height: 900, previousBlockHash: _parent * 32),
];

RecentTransaction _tx(String txid, {String block = '', int height = 0}) => RecentTransaction(
  txid: txid * 32,
  blockHash: block,
  confirmedInBlock: height,
  feeSats: Int64(1410),
  virtualSize: 141,
  time: Timestamp.fromDateTime(DateTime.now().subtract(const Duration(minutes: 5))),
);

final _txs = [_tx('a1'), _tx('b2', block: _mined * 32, height: 900), _tx('c3'), _tx('d4')];

Map<String, List<bmmpb.Bid>> _seen() => {
  _tip * 32: [
    bmmpb.Bid(txid: 'a1' * 32, criticalHash: 'h1' * 32, bidSats: Int64(1410)),
    bmmpb.Bid(txid: 'e5' * 32, criticalHash: 'h2' * 32, bidSats: Int64(900)),
  ],
  _parent * 32: [
    bmmpb.Bid(txid: 'b2' * 32, criticalHash: 'h3' * 32, bidSats: Int64(1410)),
    bmmpb.Bid(txid: 'c3' * 32, criticalHash: 'h4' * 32, bidSats: Int64(700)),
  ],
};

final _won = {
  _mined * 32: [bmmpb.BlockBid(slot: 9, txid: 'b2' * 32, criticalHash: 'h3' * 32, bidSats: Int64(1410))],
};

class _Bmm implements OrchestratorBmmRPC {
  final calls = <(BinaryType, String)>[];

  @override
  Future<List<bmmpb.Bid>> listBids({required BinaryType sidechain, String prevMainHash = ''}) async {
    calls.add((sidechain, prevMainHash));
    return _seen()[prevMainHash] ?? [];
  }

  @override
  Future<List<bmmpb.BlockBid>> listBlockBids(String blockHash) async => _won[blockHash] ?? [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator implements OrchestratorRPC {
  @override
  final OrchestratorBmmRPC bmm = _Bmm();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Blockchain extends ChangeNotifier implements BlockchainProvider {
  @override
  final ChangeNotifier recentChanged = ChangeNotifier();

  @override
  List<Block> blocks = _blocks;

  @override
  List<RecentTransaction> recentTransactions = _txs;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<BlockBids> _read() => readBlockBids(
  txs: _txs,
  blocks: _blocks,
  chains: const [(9, BinaryType.BINARY_TYPE_THUNDER)],
  listBids: (chain, prevHash) async => _seen()[prevHash] ?? [],
  listBlockBids: (hash) async => _won[hash] ?? [],
);

void main() {
  setUpAll(loadBundledFonts);

  test('a bid in a block won, a bid for the next block waits, and a rival of the winner lost', () async {
    final bids = await _read();
    expect(bids.byTxid.keys, unorderedEquals(['a1' * 32, 'b2' * 32, 'c3' * 32]));
    expect(bids.byTxid['a1' * 32]!.status, BidStatus.waiting);
    expect(bids.byTxid['a1' * 32]!.targetHeight, 902);
    expect(bids.byTxid['b2' * 32]!.status, BidStatus.won);
    expect(bids.byTxid['c3' * 32]!.status, BidStatus.lost);
    expect(bids.byTxid['c3' * 32]!.targetHeight, 900);
    expect(bidFeeRate(bids.byTxid['a1' * 32]!), '10 ${activeTicker.feeRate}');
    expect(bids.blockOf(bids.byTxid['a1' * 32]!).map((b) => b.txid), ['a1' * 32, 'e5' * 32]);
  });

  test('the entries put the winner first, then the opened bid, then the rest', () async {
    final bids = await _read();
    final lost = bids.byTxid['c3' * 32]!;
    final entries = bidEntries(bids.blockOf(lost), lost);
    expect(
      [for (final e in entries) (e.label, e.status, e.faded)],
      [
        ('Winning bid', 'In block', false),
        ('This bid', 'Did not win', false),
      ],
    );
    expect(bidRowStatus(lost), 'Lost block 900');
    expect(bidExplainer(lost, 'Thunder', bids.byTxid['b2' * 32]), contains('another won with'));
    expect(bidExplainer(lost, 'Thunder', null), isNull);
  });

  test('a bid with no size shows its fee as an amount', () {
    const bid = ShownBid(
      txid: 'a',
      slot: 9,
      criticalHash: 'h',
      feeSats: 1,
      vsize: 0,
      firstSeen: null,
      status: BidStatus.waiting,
      targetHeight: 1,
    );
    expect(bidFeeRate(bid), '1 ${activeTicker.subunitSingular}');
    expect(timeAgo(DateTime(2026), DateTime(2026, 1, 1, 0, 0, 30)), 'just now');
    expect(timeAgo(DateTime(2026), DateTime(2026, 1, 1, 2)), '2 hours ago');
  });

  testWidgets('a bid in the latest transactions opens its bid panel, with a way back', (tester) async {
    final fakes = await registerModernFakes();
    addTearDown(fakes.sync.dispose);
    addTearDown(GetIt.I.reset);
    final sidechains = GetIt.I.get<SidechainProvider>();
    sidechains.sidechains[9] = SidechainOverview(ListSidechainsResponse_Sidechain(title: 'Thunder', slot: 9), [], []);
    GetIt.I
      ..unregister<BlockchainProvider>()
      ..registerSingleton<BlockchainProvider>(_Blockchain())
      ..registerSingleton<OrchestratorRPC>(_Orchestrator());

    await pumpModernPanel(
      tester,
      (context) => ModernColumns.show(
        context,
        (context, close) => ModernPanelStack(
          home: (_) => ModernPanel(
            title: 'Mempool',
            close: close,
            children: [LatestTransactions(transactions: _txs, error: null)],
          ),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await settleModern(tester);

    expect(find.byKey(ValueKey('bid_row_${'a1' * 32}')), findsOneWidget);
    expect(find.text('For next block'), findsOneWidget);
    expect(find.text('Lost block 900'), findsOneWidget);
    expect(find.text('Block 900'), findsOneWidget);
    expect(find.text('Waits'), findsOneWidget);

    await tapModern(tester, find.byKey(ValueKey('bid_row_${'a1' * 32}')));
    expect(find.text('Block bid'), findsOneWidget);
    expect(find.textContaining('· Waiting'), findsOneWidget);
    expect(find.text('Bid for block 902'), findsOneWidget);
    expect(find.text('How sidechain bids work'), findsOneWidget);
    expect(find.text('This bid'), findsOneWidget);
    expect(find.text('Other bid'), findsOneWidget);

    await tapModern(tester, find.text('Other bid'));
    expect(find.text('This bid'), findsOneWidget);
    expect(find.text('Other bid'), findsOneWidget);
    expect(find.text('Fee rate'), findsOneWidget);

    await tapModern(tester, find.byKey(const ValueKey('modern_panel_back')));
    expect(find.text('Mempool'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
