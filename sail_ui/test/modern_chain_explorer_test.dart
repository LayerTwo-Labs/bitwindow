import 'dart:async';

import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/bmm/v1/bmm.pb.dart' as bmmpb;
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart' as pb;
import 'package:sidechain_core/mocks/mocks.dart';

import 'modern_harness.dart';

const _txid = '9a10c73e5b2d81f4a6c09e7d3b1f5a2c8e4d6b0a7f9c1e3d5b8a2c4e6f04471b';
const _deposit = 'fb4566127a3d9e0c1b2f4a6d8e0c2b4a6d8f0e2c4b6a8d0f2e4c6b8a9c0d1a77';
const _address = '3sCuYDsmUFE3BpEAqTZThq9YbGr2';

String _hash(int seed) => List.generate(64, (i) => ((seed * 7 + i * 5) % 16).toRadixString(16)).join();

int get _now => DateTime.now().millisecondsSinceEpoch ~/ 1000;

pb.Block _block(int height) => pb.Block(
  height: height,
  hash: _hash(height),
  prevHash: _hash(height - 1),
  merkleRoot: _hash(height + 3),
  mainchainHash: _hash(height + 5),
  mainchainHeight: 974512 - (1284 - height),
  txCount: height % 4 + 1,
  valueSats: Int64(24000000 + height),
  sizeBytes: Int64(1420),
  feesSats: Int64(188 * (height % 4 + 1)),
  feesKnown: true,
  depositCount: height == 1284 ? 1 : 0,
  depositValueSats: Int64(height == 1284 ? 100000000 : 0),
  blockTime: Int64(_now - 180 * (1285 - height)),
);

pb.Activity _activity({bool confirmed = true}) => pb.Activity(
  id: _txid,
  kind: pb.Kind.KIND_TRANSFER,
  valueSats: Int64(24000000),
  feeSats: Int64(2400),
  confirmed: confirmed,
  blockHeight: 1282,
);

pb.Activity _depositRow() => pb.Activity(
  id: _deposit,
  kind: pb.Kind.KIND_DEPOSIT,
  valueSats: Int64(100000000),
  confirmed: true,
  blockHeight: 1284,
  blockTime: Int64(_now - 185),
  address: _address,
);

class _Explorer extends Fake implements OrchestratorExplorerRPC {
  Object? error;
  bool empty = false;
  bool confirmed = false;
  Object? broadcastError;
  Completer<void>? broadcastWait;
  final sent = <String>[];
  int olderReads = 0;

  @override
  Future<pb.GetOverviewResponse> getOverview(String chain) async {
    if (error case final error?) {
      throw error;
    }
    if (empty) {
      return pb.GetOverviewResponse();
    }
    return pb.GetOverviewResponse(
      blocks: [for (var i = 0; i < 12; i++) _block(1284 - i)],
      recent: [
        _activity(confirmed: confirmed),
        _depositRow(),
      ],
      mempool: pb.Mempool(txCount: 3, feesSats: Int64(7200)),
      treasury: pb.Treasury(slot: 9, activationHeight: 971204, balanceSats: Int64(510000000), ctipTxid: _txid),
      pendingBundle: pb.WithdrawalBundle(
        present: true,
        totalValueSats: Int64(9000000),
        totalMainFeesSats: Int64(4000),
        totalWeight: 832,
        maxWeight: 50000,
        heightCreated: 974401,
        withdrawals: [pb.Withdrawal(valueSats: Int64(5000000), mainAddress: 'bc1qdestination', cumulativeWeight: 208)],
      ),
    );
  }

  @override
  Future<pb.Transaction> getTransaction(String chain, String txid) async => pb.Transaction(
    txid: txid,
    kind: pb.Kind.KIND_WITHDRAWAL,
    confirmed: confirmed,
    blockHeight: 1282,
    sizeBytes: Int64(226),
    feeSats: Int64(2400),
    inputs: [pb.Coin(address: _address, valueSats: Int64(24240000))],
    outputs: [
      pb.Coin(address: _address, valueSats: Int64(19000000)),
      pb.Coin(
        address: '4tDvZEtnVGF4CqFBrUAUir8ZcHs3',
        valueSats: Int64(5000000),
        mainAddress: 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4',
        mainFeeSats: Int64(4000),
      ),
    ],
  );

  @override
  Future<pb.GetBlockResponse> getBlock(String chain, {String? hash, int? height}) async {
    if (height == 99) {
      throw StateError('block 99 not found');
    }
    final block = _block(height ?? 1284)
      ..bid = pb.Bid(sats: Int64(1500), blockHeight: 974513, blockHash: _hash(2), txid: _hash(4));
    return pb.GetBlockResponse(block: block, activity: [_activity(), _depositRow()]);
  }

  @override
  Future<pb.GetAddressResponse> getAddress(String chain, String address) async => pb.GetAddressResponse(
    address: address,
    confirmedBalanceSats: Int64(19000000),
    confirmedCoinCount: 2,
    totalReceivedSats: Int64(119000000),
    txCount: 1,
    transactions: [await getTransaction(chain, _txid)],
  );

  @override
  Future<List<pb.Block>> listBlocks(String chain, {int? beforeHeight, int limit = 20}) async {
    olderReads++;
    return [];
  }

  @override
  Future<pb.RebroadcastTransactionResponse> rebroadcastTransaction(String chain, String txid) async =>
      pb.RebroadcastTransactionResponse(txid: txid, peerCount: 0);

  @override
  Future<pb.BroadcastTransactionResponse> broadcastTransaction(String chain, String signedTransaction) async {
    await broadcastWait?.future;
    if (broadcastError case final error?) {
      throw error;
    }
    sent.add(signedTransaction);
    return pb.BroadcastTransactionResponse(txid: _txid, peerCount: 4);
  }
}

class _Orchestrator extends Fake implements OrchestratorRPC {
  @override
  final OrchestratorExplorerRPC explorer;

  _Orchestrator(this.explorer);
}

class _Store implements KeyValueStore {
  final _values = <String, String>{};

  @override
  Future<String?> getString(String key) async => _values[key];

  @override
  Future<void> setString(String key, String value) async => _values[key] = value;

  @override
  Future<void> delete(String key) async => _values.remove(key);

  @override
  Future<void> update(String key, String Function(String? current) change) async =>
      setString(key, change(await getString(key)));
}

class _Conf extends ChangeNotifier implements BitcoinConfProvider {
  @override
  BitcoinNetwork get network => BitcoinNetwork.BITCOIN_NETWORK_SIGNET;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Bmm extends ChangeNotifier implements SidechainBMMProvider {
  @override
  final SidechainRPC sidechainRPC = MockBitnamesRPC();

  @override
  bmmpb.Round? current;

  @override
  List<bmmpb.Round> get history => [];

  @override
  double maxBidAmount = 0.0002;

  @override
  int get suggestedBidSats => 188;

  @override
  bool get boundsPushPending => false;

  @override
  List<bmmpb.Bid> get currentBids => [...?current?.ourBids]..sort((a, b) => b.bidSats.compareTo(a.bidSats));

  void show(bmmpb.Round round) {
    current = round;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

bmmpb.Round _round(List<(String, String, int)> bids) => bmmpb.Round(
  prevMainHash: _hash(1),
  prevMainHeight: 974512,
  ourBids: [
    for (final (id, state, sats) in bids)
      bmmpb.Bid(txid: '$id${'0' * 62}', state: state, bidSats: Int64(sats), isOurs: true, criticalHash: _hash(3)),
  ],
);

Finder _row(String key) => find.byKey(ValueKey(key));

void main() {
  late _Explorer explorer;
  late _Bmm bmm;
  late SyncProvider sync;

  setUpAll(loadModernFonts);

  setUp(() async {
    await GetIt.I.reset();
    final log = Logger(level: Level.off);
    GetIt.I.registerSingleton<Logger>(log);
    GetIt.I.registerSingleton<ClientSettings>(ClientSettings(store: _Store(), log: log));
    GetIt.I.registerSingleton<BitwindowClientSettings>(BitwindowClientSettings(store: _Store(), log: log));
    GetIt.I.registerSingleton<SettingsProvider>(await SettingsProvider.create());
    GetIt.I.registerSingleton<BinaryProvider>(MockBinaryProvider());
    GetIt.I.registerSingleton<SidechainRPC>(MockBitnamesRPC());
    GetIt.I.registerSingleton<BitcoinConfProvider>(_Conf());
    explorer = _Explorer();
    GetIt.I.registerSingleton<OrchestratorRPC>(_Orchestrator(explorer));
    sync = SyncProvider(startTimer: false);
    GetIt.I.registerSingleton<SyncProvider>(sync);
    bmm = _Bmm();
    GetIt.I.registerSingleton<SidechainBMMProvider>(bmm);
  });

  tearDown(() async {
    explorerTransaction.value = null;
    sync.dispose();
    await GetIt.I.reset();
  });

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1256, 900),
    bool phone = false,
    bool dark = false,
  }) async {
    await pumpModern(tester, const ChainExplorerTab(), size: size, phone: phone, dark: dark, shell: true);
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> search(WidgetTester tester, String text) async {
    await tap(tester, _row('tool_search'));
    await tester.enterText(find.byType(EditableText).first, text);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  Future<void> openBroadcast(WidgetTester tester) async {
    await tap(tester, _row('explorer_menu'));
    await tap(tester, find.text('Broadcast Transaction'));
  }

  for (final MapEntry(key: name, value: window) in modernWindows.entries) {
    testWidgets('the explorer fits \$name', (tester) async {
      bmm.current = _round([('aa', 'live', 1500)]);
      await pump(tester, size: window.size, phone: window.phone, dark: window.dark);
      expect(find.text('Treasury'), findsOneWidget);
      expect(find.text('Pending Withdrawals'), findsOneWidget);
      expect(find.text('1 withdrawal · bundle 832 / 50 000'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await modernShot('explorer_$name');

      await tap(tester, find.text('Recent Transactions'));
      expect(find.text('Latest 2 · 1 Unconfirmed'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await modernShot('explorer_transactions_$name');

      await tap(tester, _row('explorer_tx_$_txid'));
      expect(_row('explorer_transaction_panel'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await modernShot('explorer_transaction_$name');
    });

    testWidgets('a block fits \$name', (tester) async {
      await pump(tester, size: window.size, phone: window.phone, dark: window.dark);
      await tap(tester, _row('explorer_block_1284'));
      expect(_row('explorer_block_panel'), findsOneWidget);
      expect(find.text('Blind Merge Mine'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await modernShot('explorer_block_$name');
    });
  }

  testWidgets('heights and weights group their digits', (tester) async {
    await pump(tester);
    expect(find.text('Slot 9 · activated at mainchain 971 204'), findsOneWidget);
    expect(find.text('974 401'), findsOneWidget);
    await tap(tester, _row('explorer_block_1284'));
    final panel = _row('explorer_block_panel');
    expect(find.descendant(of: panel, matching: find.text('974 513 ›')), findsOneWidget);
    expect(find.descendant(of: panel, matching: find.text('974 512 ›')), findsOneWidget);
    expect(find.descendant(of: panel, matching: find.text('1 420')), findsOneWidget);
  });

  testWidgets('a deposit row groups the digits of its block', (tester) async {
    await pump(tester);
    await tap(tester, find.text('Recent Transactions'));
    expect(find.textContaining('Block 1 284'), findsOneWidget);
  });

  testWidgets('a link opens the next page, and back returns to the page before it', (tester) async {
    await pump(tester);
    await search(tester, '1284');
    expect(_row('explorer_block_panel'), findsOneWidget);

    await tap(
      tester,
      find.descendant(of: _row('explorer_block_panel'), matching: _row('explorer_tx_$_deposit')),
    );
    expect(_row('explorer_deposit_panel'), findsOneWidget);
    await modernShot('explorer_deposit');

    await tap(tester, find.text('Sidechain Address'));
    expect(_row('explorer_address_panel'), findsOneWidget);
    expect(find.text('Total Received'), findsOneWidget);
    await modernShot('explorer_address');

    await tap(tester, find.bySemanticsLabel('Back').last);
    expect(_row('explorer_deposit_panel'), findsOneWidget);
  });

  testWidgets('a search with no result names the error', (tester) async {
    await pump(tester);
    await search(tester, '99');
    expect(find.text('Not Found'), findsOneWidget);
    expect(find.textContaining('Block 99 not found'), findsOneWidget);
    await modernShot('explorer_not_found');
  });

  testWidgets('a read error shows above the list', (tester) async {
    explorer.error = StateError('the node is off');
    await pump(tester);
    expect(find.textContaining('The node is off'), findsOneWidget);
    expect(find.text('Reading the chain'), findsNothing);
    await modernShot('explorer_error');
  });

  testWidgets('an empty chain shows the next block and no treasury', (tester) async {
    explorer.empty = true;
    await pump(tester);
    expect(find.text('Next'), findsOneWidget);
    expect(find.text(noTreasury), findsOneWidget);
    expect(find.text('No bundle'), findsOneWidget);
    await tap(tester, find.text('Recent Transactions'));
    expect(find.text('No transactions yet'), findsOneWidget);
  });

  testWidgets('the transaction that another page asks for opens at once', (tester) async {
    explorerTransaction.value = (txid: _txid, sats: 5, address: '');
    await pump(tester);
    expect(_row('explorer_transaction_panel'), findsOneWidget);
    expect(explorerTransaction.value, isNull);
  });

  testWidgets('the next block follows the bids, and a tap opens them', (tester) async {
    await pump(tester);
    expect(find.text('Waits for a bid'), findsOneWidget);

    bmm.show(_round([('aa', 'replaced', 1000), ('bb', 'live', 1500)]));
    await tester.pump();
    expect(find.textContaining('2 attempts'), findsOneWidget);

    await tap(tester, _row('explorer_next'));
    expect(find.text('Bids on Next Block'), findsOneWidget);
    expect(find.text('Leading'), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    await modernShot('explorer_bids');
  });

  testWidgets('a pending transaction goes out again', (tester) async {
    await pump(tester);
    await search(tester, _txid);
    await tap(tester, find.text('Rebroadcast'));
    expect(find.text('The node accepted the transaction.'), findsOneWidget);
    expect(find.textContaining('No peers are connected.'), findsOneWidget);
    await modernShot('explorer_rebroadcast');
    await tap(tester, find.text('Rebroadcast'));
    expect(find.text('The node accepted the transaction.'), findsOneWidget);
  });

  testWidgets('a transaction in a block has no actions', (tester) async {
    explorer.confirmed = true;
    await pump(tester);
    await search(tester, _txid);
    expect(find.text('Rebroadcast'), findsNothing);
  });

  testWidgets('a chain that takes no broadcast has no menu', (tester) async {
    GetIt.I.unregister<SidechainRPC>();
    GetIt.I.registerSingleton<SidechainRPC>(MockThunderRPC());
    await pump(tester);
    expect(_row('explorer_menu'), findsNothing);
  });

  testWidgets('a broadcast holds the panel until the node answers, then opens the transaction', (tester) async {
    await pump(tester);
    await openBroadcast(tester);
    await modernShot('explorer_broadcast');
    await tester.enterText(find.byType(EditableText).last, '{"a": 1}');
    explorer.broadcastWait = Completer();
    await tester.tap(find.text('Broadcast'));
    await tester.pump();

    await tester.tap(find.bySemanticsLabel('Close').last);
    await tester.pump(const Duration(seconds: 1));
    expect(_row('broadcast_panel'), findsOneWidget);

    await tester.tap(_row('explorer_block_1283'));
    await tester.pump(const Duration(seconds: 1));
    expect(_row('explorer_block_panel'), findsNothing);
    expect(_row('broadcast_panel'), findsOneWidget);

    explorer.broadcastWait!.complete();
    await tester.pumpAndSettle();
    expect(explorer.sent, ['{"a": 1}']);
    await modernShot('explorer_broadcast_done');
    await tap(tester, find.text('Open Transaction'));
    expect(_row('explorer_transaction_panel'), findsOneWidget);
    expect(_row('broadcast_panel'), findsNothing);
  });

  testWidgets('a broadcast that the node refuses keeps the text and the error', (tester) async {
    explorer.broadcastError = StateError('bad signature');
    await pump(tester);
    await openBroadcast(tester);
    await tap(tester, find.text('Broadcast'));
    expect(explorer.sent, isEmpty);
    await tester.enterText(find.byType(EditableText).last, '{"a": 1}');
    await tap(tester, find.text('Broadcast'));
    expect(find.textContaining('Bad signature'), findsOneWidget);
    expect(find.text('{"a": 1}'), findsOneWidget);
    await modernShot('explorer_broadcast_error');
  });
}
