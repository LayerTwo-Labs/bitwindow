import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:connectrpc/connect.dart' as connect;
import 'package:connectrpc/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/bitcoin/bitcoind/v1alpha/bitcoin.connect.client.dart';
import 'package:sidechain_core/gen/bitcoin/bitcoind/v1alpha/bitcoin.connect.spec.dart';
import 'package:sidechain_core/gen/bitcoin/bitcoind/v1alpha/bitcoin.pb.dart';

import 'test_utils.dart';

class _Blocks extends BlockchainProvider {
  @override
  Future<void> fetch() async {}

  void tip(List<Block> next) {
    blocks = next;
    notifyListeners();
  }
}

/// A node that gives each asked block with [confirmations].
class _Node {
  final requests = <GetBlockRequest>[];
  int confirmations = 10;
  bool down = false;

  late final BitcoinServiceClient client = BitcoinServiceClient(
    FakeTransportBuilder().unary(BitcoinService.getBlock, (req, _) {
      requests.add(req);
      if (down) {
        throw connect.ConnectException(connect.Code.unavailable, 'connection refused');
      }
      final hash = req.hash.isEmpty ? _hash('h${req.height}') : req.hash;
      return GetBlockResponse(height: req.height, hash: hash, confirmations: confirmations, txids: ['t' * 64]);
    }).build(),
  );
}

class _Orchestrator implements OrchestratorRPC {
  final node = _Node();

  @override
  BitcoinServiceClient get bitcoind => node.client;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

String _hash(String prefix) => prefix.padRight(64, '0');

Block _block(int height, {required int tip, String chain = 'h'}) => Block(
  height: height,
  hash: _hash('$chain$height'),
  previousBlockHash: _hash('$chain${height - 1}'),
  nextBlockHash: height == tip ? '' : _hash('$chain${height + 1}'),
  confirmations: tip - height + 1,
  bits: '207fffff',
);

List<Block> _chain(int tip, {String chain = 'h'}) => [
  for (var h = tip; h > tip - 3; h--) _block(h, tip: tip, chain: chain),
];

void main() {
  late _Orchestrator orchestrator;
  _Blocks provider() => GetIt.I.get<BlockchainProvider>() as _Blocks;

  setUp(() async {
    await GetIt.I.reset();
    orchestrator = _Orchestrator();
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
    GetIt.I.registerLazySingleton<BlockchainProvider>(() => _Blocks()..blocks = _chain(20));
  });

  tearDown(() => GetIt.I.reset());

  Finder inPanel(String text) => find.descendant(of: find.byType(SailSidePanel), matching: find.text(text));

  Future<void> settle(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
  }

  Future<void> search(WidgetTester tester, String query) async {
    await tester.enterText(find.byType(TextField), query);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
  }

  testWidgets('the panel of the tip shows the next hash and count after a new block', (tester) async {
    await tester.pumpSailPage(const SizedBox(height: 600, child: BlockExplorerDialog()));
    await settle(tester);
    await tester.tap(find.text('20'));
    await settle(tester);
    expect(inPanel('None'), findsOneWidget);

    provider().tip(_chain(21));
    await settle(tester);

    expect(inPanel(_hash('h21')), findsOneWidget);
    expect(inPanel('None'), findsNothing);
    expect(inPanel('2'), findsOneWidget);
  });

  testWidgets('a searched block outside the list reads the node again on a new tip', (tester) async {
    await tester.pumpSailPage(const SizedBox(height: 600, child: BlockExplorerDialog()));
    await settle(tester);
    await search(tester, '7');
    expect(inPanel('10'), findsOneWidget);
    expect(inPanel('t' * 64), findsOneWidget);

    orchestrator.node.confirmations = 11;
    provider().tip(_chain(21));
    await settle(tester);

    expect(orchestrator.node.requests.last.hash, _hash('h7'));
    expect(inPanel('11'), findsOneWidget);
    expect(inPanel('10'), findsNothing);
  });

  testWidgets('a block that a reorg removes shows what the node gives for it', (tester) async {
    await tester.pumpSailPage(const SizedBox(height: 600, child: BlockExplorerDialog()));
    await settle(tester);
    await tester.tap(find.text('20'));
    await settle(tester);

    orchestrator.node.confirmations = -1;
    provider().tip(_chain(21, chain: 'x'));
    await settle(tester);

    expect(inPanel('-1'), findsOneWidget);
  });

  testWidgets('a failed read closes the panel and shows the error', (tester) async {
    await tester.pumpSailPage(const SizedBox(height: 600, child: BlockExplorerDialog()));
    await settle(tester);
    await search(tester, '7');
    expect(find.byType(SailSidePanel), findsOneWidget);

    orchestrator.node.down = true;
    provider().tip(_chain(21));
    await settle(tester);

    expect(find.byType(SailSidePanel), findsNothing);
    expect(find.text('Could not load the block. Make sure the node runs, and try again.'), findsOneWidget);

    orchestrator.node.down = false;
    provider().tip(_chain(22));
    await settle(tester);

    expect(find.byType(SailSidePanel), findsNothing);
  });

  testWidgets('the details dialog of a narrow pane shows the count after a new block', (tester) async {
    await tester.pumpSailPage(const SizedBox(width: 600, height: 600, child: BlockExplorerDialog()));
    await settle(tester);
    await search(tester, '7');
    final dialog = find.byType(SailModal);
    expect(find.descendant(of: dialog, matching: find.text('10')), findsOneWidget);

    orchestrator.node.confirmations = 11;
    provider().tip(_chain(21));
    await settle(tester);

    expect(find.descendant(of: dialog, matching: find.text('11')), findsOneWidget);
  });
}
