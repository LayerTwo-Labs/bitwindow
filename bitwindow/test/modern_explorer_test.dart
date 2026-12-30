import 'package:bitwindow/widgets/modern_transaction.dart';
import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/pages/explorer/load_transaction_dialog.dart';
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/widgets/modern_explorer.dart';
import 'package:connectrpc/connect.dart' as connect;
import 'package:connectrpc/test.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/bitcoin/bitcoind/v1alpha/bitcoin.connect.client.dart';
import 'package:sidechain_core/gen/bitcoin/bitcoind/v1alpha/bitcoin.connect.spec.dart';
import 'package:sidechain_core/gen/bitcoin/bitcoind/v1alpha/bitcoin.pb.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'modern_harness.dart';
import 'test_utils.dart';

String _hash(int height) => '0000${height.toRadixString(16).padLeft(56, 'a')}9f3c';
String _txid(int i) => '77d0${i.toRadixString(16).padLeft(56, '0')}a9e4';

/// A SegWit transaction with one input and one output.
const _hex =
    '0200000000010111111111111111111111111111111111111111111111111111111111111111110000000000ffffffff0140'
    '420f000000000016001489abcdefabbaabbaabbaabbaabbaabbaabbaabba0104deadbeef00000000';

DecodedTransaction _decoded(String txid, {wmpb.DecodedForm form = wmpb.DecodedForm.DECODED_FORM_TXID}) =>
    DecodedTransaction(
      form: form,
      isPsbt: form == wmpb.DecodedForm.DECODED_FORM_PSBT,
      signedInputs: 1,
      hasFee: true,
      hasTotalInput: true,
      details: GetTransactionDetailsResponse(
        txid: txid,
        confirmations: 3,
        version: 2,
        sizeBytes: 222,
        vsizeVbytes: 141,
        weightWu: 561,
        feeSats: Int64(1410),
        feeRateSatVb: 10,
        totalInputSats: Int64(25001410),
        totalOutputSats: Int64(25000000),
        hex: _hex,
        inputs: [
          for (var i = 0; i < 3; i++)
            TransactionInput(
              index: i,
              prevTxid: _txid(90 + i),
              prevVout: i,
              address: 'bc1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wlh',
              valueSats: Int64(8333803),
              sequence: Int64(4294967293),
            ),
        ],
        outputs: [
          TransactionOutput(
            index: 0,
            address: 'bc1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wlh',
            valueSats: Int64(24000000),
            scriptType: 'witness_v0_keyhash',
            isMine: true,
          ),
          TransactionOutput(index: 1, scriptType: 'nulldata', scriptPubkeyHex: '6a0568656c6c6f'),
        ],
      ),
    );

class _WalletRPC implements OrchestratorWalletRPC {
  final List<(String, String)> decoded = [];
  Object? failure;

  @override
  Future<DecodedTransaction> decodeTransaction({
    required String input,
    String walletId = '',
    String blockHash = '',
    bool checkOwnership = false,
  }) async {
    decoded.add((input, blockHash));
    if (failure case final failure?) {
      throw failure;
    }
    return _decoded(
      input,
      form: input == 'cHNi' ? wmpb.DecodedForm.DECODED_FORM_PSBT : wmpb.DecodedForm.DECODED_FORM_TXID,
    );
  }

  @override
  Future<DecodedTransaction> getTransactionDetails({required String walletId, required String txid}) async {
    if (failure case final failure?) {
      throw failure;
    }
    return _decoded(txid);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator implements OrchestratorRPC {
  @override
  final _WalletRPC wallet = _WalletRPC();

  @override
  final BitcoinServiceClient bitcoind = BitcoinServiceClient(
    FakeTransportBuilder()
        .unary(
          BitcoinService.getBlock,
          (req, _) => req.height == 7
              ? GetBlockResponse(height: 7, hash: 'ab' * 32, txids: [_txid(1)])
              : throw connect.ConnectException(connect.Code.unknown, 'Block height out of range'),
        )
        .build(),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Blocks extends FakeBlockchain {
  int more = 0;

  String? failure;

  @override
  String? get blocksError => failure;

  @override
  bool get isLoadingMoreBlocks => false;

  @override
  Future<void> fetch() async {}

  @override
  Future<void> loadMoreBlocks() async => more++;
}

void main() {
  late _Orchestrator node;
  late _Blocks chain;

  setUpAll(loadBundledFonts);

  setUp(() async {
    final modern = await registerModernFakes();
    addTearDown(modern.sync.dispose);
    node = _Orchestrator();
    final now = DateTime.now();
    chain = _Blocks()
      ..blocks = [
        for (var i = 0; i < 40; i++)
          Block(
            height: 902118 - i,
            hash: _hash(902118 - i),
            previousBlockHash: _hash(902117 - i),
            nextBlockHash: i == 0 ? '' : _hash(902119 - i),
            merkleRoot: 'f5b1${'0' * 56}9857',
            blockTime: Timestamp.fromDateTime(now.subtract(Duration(minutes: 4 + i * 9))),
            confirmations: i + 1,
            difficulty: 148.2e12,
            bits: '1702c070',
            nonce: 2918004113,
            version: 0x20000000,
            txids: [for (var t = 0; t < 30; t++) _txid(t)],
            txCount: 2318 - i * 31,
          ),
      ];
    if (GetIt.I.isRegistered<OrchestratorRPC>()) {
      GetIt.I.unregister<OrchestratorRPC>();
    }
    GetIt.I
      ..registerSingleton<OrchestratorRPC>(node)
      ..unregister<BlockchainProvider>()
      ..registerSingleton<BlockchainProvider>(chain);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> show(
    WidgetTester tester, {
    Widget view = const ExplorerView(),
    Size size = const Size(1256, 900),
    bool phone = false,
    bool dark = false,
  }) async {
    await pumpModern(
      tester,
      QtPageInsets(
        insets: phone ? modernPhoneInsets : const EdgeInsets.all(modernPageMargin),
        child: ModernBack(
          onBack: () async {},
          child: QtPage(child: view),
        ),
      ),
      size: size,
      phone: phone,
      dark: dark,
    );
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    if (finder.hitTestable().evaluate().isEmpty) {
      await tester.ensureVisible(finder);
      await tester.pump();
    }
    await tester.tap(finder);
    await settle(tester);
  }

  Finder key(String value) => find.byKey(ValueKey(value));

  Future<void> search(WidgetTester tester, String text) async {
    if (key('tool_query').evaluate().isEmpty) {
      await tap(tester, key('tool_search'));
    }
    await tester.enterText(find.descendant(of: key('tool_query'), matching: find.byType(TextField)), text);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
  }

  testWidgets('a block opens beside the list, and Next block goes on', (tester) async {
    await show(tester);
    await tap(tester, key('block_902117'));

    expect(find.text('Block 902 117'), findsOneWidget);
    expect(find.text('3 inputs · 2 outputs'), findsNWidgets(BlockPanel.shownTransactions));
    expect(node.wallet.decoded.first, (_txid(0), _hash(902117)));
    await modernShot('explorer');

    await tap(tester, find.text('Next Block').last);
    expect(find.text('Block 902 118'), findsOneWidget);
    expect(find.text('None'), findsOneWidget);
  });

  testWidgets('Next block shows no error of an earlier search', (tester) async {
    await show(tester);
    await search(tester, '99');
    expect(find.text('No block at height 99.'), findsWidgets);
    await tap(tester, key('block_902117'));
    final before = find.text('No block at height 99.').evaluate().length;
    await tap(tester, find.text('Next Block').last);
    expect(find.text('Block 902 118'), findsOneWidget);
    expect(find.text('No block at height 99.').evaluate().length, lessThanOrEqualTo(before), reason: 'no new toast');
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('See all lists each transaction, sorted by position or txid', (tester) async {
    await show(tester);
    await tap(tester, key('block_902117'));
    await tap(tester, find.text('See All ›'));

    expect(find.text('Transactions'), findsOneWidget);
    expect(node.wallet.decoded, hasLength(BlockPanel.shownTransactions));
    await tap(tester, key('modern_panel_menu'));
    await tap(tester, find.text('Sort by Position ↑'));
    expect(find.text('29'), findsOneWidget);
    await modernShot('explorer-transactions');
  });

  testWidgets('a transaction opens over its block with each of its parts', (tester) async {
    await show(tester);
    await tap(tester, key('block_902117'));
    await tap(tester, key('tx_${_txid(0)}'));

    expect(find.text('Total Output'), findsOneWidget);
    expect(find.text('10.00 ${activeTicker.feeRate}'), findsOneWidget);
    await modernShot('explorer-transaction');

    await tap(tester, key('tx_inputs'));
    expect(find.text('Sequence'), findsNothing);
    await tap(
      tester,
      find.textContaining('bc1qxy2k…').first,
    );
    expect(find.text('4294967293'), findsOneWidget);
    await tap(tester, key('modern_panel_back').last);
    await tap(tester, key('modern_panel_back').last);

    await tap(tester, key('tx_outputs'));
    expect(find.text('OP_RETURN: hello'), findsOneWidget);
    expect(find.text('Your address · witness_v0_keyhash'), findsOneWidget);
    await modernShot('explorer-outputs');
    await tap(tester, key('modern_panel_back').last);

    await tap(tester, key('tx_diagram'));
    await modernShot('explorer-diagram');
    await tap(tester, key('modern_panel_back').last);

    await tap(tester, key('tx_bytes'));
    expect(find.textContaining('SegWit · 1 in · 1 out'), findsOneWidget);
    expect(find.text('Byte 6 · 1 byte'), findsOneWidget);
    await modernShot('explorer-bytes');
    await tap(tester, key('modern_panel_back').last);
    await tap(tester, key('modern_panel_back').last);
    expect(find.text('Block 902 117'), findsOneWidget);
  });

  testWidgets('the search opens a block, and a missing block shows an error', (tester) async {
    await show(tester);
    await search(tester, '7');
    expect(find.text('Block 7'), findsOneWidget);

    await search(tester, '99999999');
    expect(find.text('No block at height 99999999.'), findsOneWidget);
    await modernShot('explorer-error');
  });

  testWidgets('an initial block opens at once, and a scroll loads more blocks', (tester) async {
    await show(tester, view: ExplorerView(initialBlockHash: _hash(902110)));
    expect(find.text('Block 902 110'), findsOneWidget);

    await tester.drag(key('block_902115'), const Offset(0, -2500));
    await settle(tester);
    expect(chain.more, greaterThan(0));
  });

  testWidgets('the page shows a read error and no blocks', (tester) async {
    chain
      ..blocks = []
      ..failure = 'no node';
    await show(tester);
    expect(find.text('Could not read the blocks: no node'), findsOneWidget);
    expect(find.text('No blocks'), findsNothing);
  });

  testWidgets('Load transaction decodes a PSBT in a panel', (tester) async {
    await show(tester);
    await tap(tester, key('tool_filter'));
    await tap(tester, find.text('Load Transaction'));
    await tester.enterText(find.descendant(of: key('decode_panel'), matching: find.byType(TextField)), 'cHNi');
    await tap(tester, find.text('Decode'));

    expect(find.text('1/3 inputs signed'), findsOneWidget);
    await modernShot('explorer-load');
  });

  testWidgets('a wallet transaction opens in a panel, and Retry reads it again', (tester) async {
    node.wallet.failure = Exception('not found');
    await show(
      tester,
      view: ModernColumns(
        child: Builder(
          builder: (context) => Center(
            child: GestureDetector(onTap: () => showTransactionDetails(context, _txid(1)), child: const Text('open')),
          ),
        ),
      ),
    );
    await tap(tester, find.text('open'));
    expect(find.textContaining('This transaction was not found in the active wallet.'), findsOneWidget);
    expect(find.byType(TransactionDetailsDialog), findsNothing);

    node.wallet.failure = null;
    await tap(tester, find.text('Retry'));
    expect(find.text('Total Output · 3 confirmations'), findsOneWidget);
  });

  testWidgets('the Decode page shows the facts, the inputs, the outputs and the bytes', (tester) async {
    await show(tester, view: const LoadTransactionDialog(), size: const Size(1256, 1900));
    node.wallet.failure = Exception('not a valid thing');
    await tester.enterText(find.byType(TextField), 'nonsense');
    await tap(tester, find.text('Decode'));
    expect(find.text('Not a valid txid, transaction hex, or PSBT.'), findsOneWidget);

    node.wallet.failure = null;
    await tester.enterText(find.byType(TextField), 'cHNi');
    await tap(tester, find.text('Decode'));
    expect(find.text('PSBT'), findsOneWidget);
    expect(find.text('Inputs (3)'), findsOneWidget);
    expect(find.text('Outputs (2)'), findsOneWidget);
    expect(find.text('Copy Hex'), findsOneWidget);
    await modernShot('decode');
  });

  testWidgets('the input of a second decoded transaction opens its own panel', (tester) async {
    await show(tester, view: const LoadTransactionDialog(), size: const Size(1256, 1900));
    for (final txid in ['a' * 64, 'b' * 64]) {
      await tester.enterText(find.byType(TextField), txid);
      await tap(tester, find.text('Decode'));
      await tap(tester, find.byType(TransactionInputRow).first);
      expect(find.text('Input 0'), findsOneWidget, reason: txid);
    }
  });

  for (final (name, size, phone, dark) in [
    ('wide', const Size(1920, 1080), false, false),
    ('narrow-dark', const Size(760, 900), false, true),
    ('phone', const Size(390, 844), true, false),
  ]) {
    testWidgets('the explorer fits: $name', (tester) async {
      await show(tester, size: size, phone: phone, dark: dark);
      await modernShot('explorer-list-$name');
      await tap(tester, key('block_902117'));
      await modernShot('explorer-$name');
      expect(tester.takeException(), isNull);
    });

    testWidgets('the Decode page fits: $name', (tester) async {
      await show(tester, view: const LoadTransactionDialog(), size: size, phone: phone, dark: dark);
      await tester.enterText(find.byType(TextField), 'cHNi');
      await tap(tester, find.text('Decode'));
      await modernShot('decode-$name');
      expect(tester.takeException(), isNull);
    });
  }
}
