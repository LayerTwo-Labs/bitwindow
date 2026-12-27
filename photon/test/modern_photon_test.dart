import 'package:auto_route/auto_route.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:photon/pages/tabs/block_explorer_page.dart';
import 'package:photon/pages/tabs/mempool_explorer_page.dart';
import 'package:photon/pages/tabs/transaction_builder_page.dart';
import 'package:photon/pages/tabs/withdrawals_page.dart';
import 'package:photon/widgets/miner_widget.dart';
import 'package:photon/widgets/parent_chain_info_widget.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart' as pb;

import '../../sail_ui/test/modern_harness.dart';
import 'test_utils.dart';

const _address = 'phAq7Wh4s925R6EopAGax9pkQ4BJzuaHQ8KL';

String _hash(int height) => '4c1e${height.toRadixString(16).padLeft(56, '0')}9f30';

class _Nav implements ChainNavigator {
  final tabs = <String>[];

  @override
  Future<void> openTab(PageRouteInfo tab) async => tabs.add(tab.routeName);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Explorer implements OrchestratorExplorerRPC {
  static const tip = 4310;
  Object? fault;

  pb.Block _block(int height) => pb.Block()
    ..mergeFromProto3Json({
      'height': height,
      'hash': _hash(height),
      'prevHash': height == 0 ? '' : _hash(height - 1),
      'merkleRoot': 'b81d${'1' * 56}0e6c',
      'mainchainHash': '0000${'2' * 56}9f3c',
      'blockTime': '${DateTime.now().millisecondsSinceEpoch ~/ 1000 - 360 - (tip - height) * 720}',
      'txCount': height == tip ? 12 : 4,
      'sizeBytes': '4198',
    });

  @override
  Future<pb.GetOverviewResponse> getOverview(String chain) async {
    if (fault case final fault?) {
      throw fault;
    }
    return pb.GetOverviewResponse(blocks: [for (var i = 0; i < 3; i++) _block(tip - i)]);
  }

  @override
  Future<List<pb.Block>> listBlocks(String chain, {int? beforeHeight, int limit = 20}) async => [
    for (var i = 0; i < 2; i++) _block(beforeHeight! - i),
  ];

  @override
  Future<pb.GetBlockResponse> getBlock(String chain, {String? hash, int? height}) async {
    if (fault case final fault?) {
      throw fault;
    }
    final at = height ?? int.parse(hash!.substring(4, 60), radix: 16);
    return pb.GetBlockResponse(block: _block(at));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator implements OrchestratorRPC {
  @override
  final _Explorer explorer = _Explorer();

  @override
  Future<GetMainchainBlockchainInfoResponse> getMainchainBlockchainInfo() async =>
      GetMainchainBlockchainInfoResponse(blocks: 902118);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Balance extends ChangeNotifier implements SidechainBalanceProvider {
  int reads = 0;

  @override
  Future<void> fetch() async => reads++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SidechainUTXO _coin(int n, int sats) =>
    SidechainUTXO(outpoint: '${_hash(n)}:$n', address: _address, valueSats: sats, type: OutpointType.regular);

class _Rpc implements PhotonRPC {
  List<SidechainUTXO> coins = [_coin(1, 150000000), _coin(2, 2500000)];
  PendingWithdrawalBundle? bundle;
  int? failedHeight;
  Object? fault;
  final sent = <(String, double)>[];
  int mines = 0;

  T _answer<T>(T value) {
    if (fault case final fault?) {
      throw fault;
    }
    return value;
  }

  @override
  Sidechain get chain => Photon();

  @override
  Future<List<SidechainUTXO>> listAllUTXOs() async => _answer(coins);

  @override
  Future<List<SidechainUTXO>> listUTXOs() async => _answer(coins);

  @override
  Future<PendingWithdrawalBundle?> getPendingWithdrawalBundle() async => _answer(bundle);

  @override
  Future<int?> getLatestFailedWithdrawalBundleHeight() async => failedHeight;

  @override
  Future<int> getBlockCount() async => _answer(_Explorer.tip);

  @override
  Future<String?> getBestSidechainBlockHash() async => _hash(_Explorer.tip);

  @override
  Future<String?> getBestMainchainBlockHash() async => _answer('0000${'2' * 56}9f3c');

  @override
  Future<double> getSidechainWealth() async => 12.5;

  @override
  Future<BmmResult> mine(int feeSats) async {
    mines++;
    return _answer(BmmResult.empty());
  }

  @override
  Future<Map<String, dynamic>?> getBlock(String hash) async => {
    'header': {'merkle_root': 'b81d${'1' * 56}0e6c', 'prev_main_hash': '0000${'2' * 56}9f3c'},
    'coinbase_value': 120000,
    'num_sigops': 24,
    'body_sigops_limit': 80000,
    'body_size_limit': 8 * 1024 * 1024,
  };

  @override
  Future<String> sideSend(String address, double amount, bool subtractFeeFromAmount) async {
    sent.add((address, amount));
    return _answer('9f3c${'7' * 56}0021');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PendingWithdrawalBundle _bundle() => PendingWithdrawalBundle.fromMap({
  'spend_utxos': [
    for (final n in [1, 2])
      [
        {
          'Regular': {'txid': _hash(n), 'vout': n},
        },
        {
          'address': _address,
          'content': {'Value': 5000000 * n},
          'memo': '',
        },
      ],
  ],
  'tx': {'txid': 'm6', 'hash': 'm6', 'version': 2, 'locktime': 0, 'inputs': [], 'outputs': []},
  'height_created': 4302,
});

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.pump(const Duration(milliseconds: 300));
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await _settle(tester);
}

Future<void> _pump(WidgetTester tester, Widget page, {String window = 'desktop'}) async {
  final w = modernWindows[window]!;
  await pumpModern(tester, page, size: w.size, phone: w.phone, dark: w.dark, shell: true, onBack: () async {});
  await _settle(tester);
  addTearDown(() => tester.pumpWidget(const SizedBox()));
}

void main() {
  late _Rpc rpc;
  late _Orchestrator orchestrator;
  late _Nav nav;
  final clipboard = <String>[];

  setUpAll(loadModernFonts);

  setUp(() async {
    clipboard.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (
        call,
      ) async {
        if (call.method == 'Clipboard.setData') {
          clipboard.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    GetIt.I.registerSingleton<BitcoinConfProvider>(FakeEcashConf());
    await registerTestDependencies();
    rpc = _Rpc();
    orchestrator = _Orchestrator();
    nav = _Nav();
    GetIt.I.registerSingleton<PhotonRPC>(rpc);
    GetIt.I.registerSingleton<SidechainRPC>(rpc);
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
    GetIt.I.registerSingleton<ChainNavigator>(nav);
    GetIt.I.registerSingleton<WalletReaderProvider>(FakeWalletReader());
    GetIt.I.registerSingleton<SidechainBalanceProvider>(_Balance());
  });

  tearDown(() => GetIt.I.reset());

  for (final window in modernWindows.keys) {
    testWidgets('the Photon pages, $window', (tester) async {
      rpc.bundle = _bundle();
      await _pump(tester, const BlockExplorerPage(), window: window);
      await modernShot('photon_blocks_$window');
      await _tap(tester, find.byKey(const ValueKey('block_4310')));
      await modernShot('photon_block_$window');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());

      await _pump(tester, const MempoolExplorerPage(), window: window);
      await modernShot('photon_utxos_$window');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());

      await _pump(tester, const WithdrawalsPage(), window: window);
      await modernShot('photon_withdrawals_$window');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());

      await _pump(tester, const TransactionBuilderPage(), window: window);
      await modernShot('photon_builder_$window');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a block opens beside the list, and leads to the blocks around it', (tester) async {
    await _pump(tester, const BlockExplorerPage());
    expect(find.text('6m ago'), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('block_4309')));
    expect(find.text('Block 4 309'), findsOneWidget);
    expect(find.text('4.10 KiB of 8.00 MiB'), findsOneWidget);
    expect(find.text('24 of 80 000'), findsOneWidget);
    expect(find.text('0.0012,0000 ECX'), findsOneWidget);

    await _tap(tester, find.widgetWithText(ModernButton, 'Previous Block'));
    expect(find.text('Block 4 308'), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('modern_panel_menu')));
    await _tap(tester, find.text('Next Block'));
    expect(find.text('Block 4 309'), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('modern_panel_menu')));
    await _tap(tester, find.text('Latest Block'));
    expect(find.text('Block 4 310'), findsOneWidget);
    expect(find.byKey(const ValueKey('modern_panel_menu')), findsNothing);

    await _tap(tester, find.text('Hash'));
    expect(clipboard.last, _hash(4310));
    await tester.pump(const Duration(seconds: 6));

    orchestrator.explorer.fault = Exception('index is down');
    await _tap(tester, find.widgetWithText(ModernButton, 'Previous Block'));
    expect(find.descendant(of: find.byType(ModernPanel), matching: find.text('Index is down')), findsOne);
    expect(find.text('Block 4 310'), findsOneWidget);
  });

  testWidgets('a row opens its block also after the panel went to another block', (tester) async {
    await _pump(tester, const BlockExplorerPage());
    await _tap(tester, find.byKey(const ValueKey('block_4309')));
    await _tap(tester, find.widgetWithText(ModernButton, 'Previous Block'));
    expect(find.text('Block 4 308'), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('block_4309')));
    expect(find.text('Block 4 309'), findsOneWidget);
  });

  testWidgets('a search opens a block by its height, and the list shows more', (tester) async {
    await _pump(tester, const BlockExplorerPage());
    await _tap(tester, find.text('Show More'));
    expect(find.byKey(const ValueKey('block_4307')), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('tool_search')));
    await tester.enterText(find.byType(EditableText), '9999');
    await _settle(tester);
    expect(find.text('No block at this height'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), '-1');
    await _settle(tester);
    expect(find.text('No block at this height'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), '12');
    await _settle(tester);
    await _tap(tester, find.byKey(const ValueKey('block_12')));
    expect(find.text('Block 12'), findsOneWidget);
  });

  testWidgets('a dead node shows its error, and the rows lead to the other pages', (tester) async {
    orchestrator.explorer.fault = Exception('no route');
    await _pump(tester, const BlockExplorerPage());
    expect(find.text('No route'), findsOneWidget);
    expect(find.text('2 on the chain'), findsOneWidget);
    expect(find.text('No pending bundle'), findsOneWidget);
    for (final title in ['UTXOs', 'Withdrawals', 'Transaction Builder']) {
      await _tap(tester, find.text(title));
    }
    expect(nav.tabs, ['MempoolExplorerRoute', 'WithdrawalsRoute', 'TransactionBuilderRoute']);
  });

  testWidgets('the coin list shows the totals and copies an outpoint', (tester) async {
    await _pump(tester, const MempoolExplorerPage());
    expect(find.text('1.5250,0000 ECX'), findsOneWidget);
    expect(find.text(mempoolNote), findsOneWidget);
    await _tap(tester, find.byKey(ValueKey('coin_${_hash(1)}:1')));
    await modernShot('photon_coin');
    await _tap(tester, find.text('Outpoint'));
    expect(clipboard.last, '${_hash(1)}:1');
    await tester.pump(const Duration(seconds: 6));

    rpc.fault = Exception('list failed');
    await _tap(tester, find.byType(ModernRoundButton).at(1));
    expect(find.text('List failed'), findsOneWidget);
  });

  testWidgets('a coin panel closes when the wallet changes', (tester) async {
    await _pump(tester, const MempoolExplorerPage());
    await _tap(tester, find.byKey(ValueKey('coin_${_hash(1)}:1')));
    expect(find.text('Outpoint'), findsOneWidget);
    (GetIt.I.get<WalletReaderProvider>() as FakeWalletReader).select('w2');
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Outpoint'), findsNothing);
  });

  testWidgets('no bundle, a failed bundle and a failed read show on Withdrawals', (tester) async {
    rpc.failedHeight = 1262;
    await _pump(tester, const WithdrawalsPage());
    expect(find.text('No pending withdrawal bundle'), findsOneWidget);
    expect(find.text('Last failed bundle at height: 1 262'), findsOneWidget);
    await modernShot('photon_withdrawals_empty');
    rpc.fault = Exception('no enforcer');
    await tester.pump(const Duration(seconds: 5));
    await _settle(tester);
    expect(find.text('No enforcer'), findsOneWidget);
    rpc
      ..fault = null
      ..bundle = _bundle();
    await tester.pump(const Duration(seconds: 5));
    await _settle(tester);
    expect(find.text('No enforcer'), findsNothing);
    expect(find.text('0.1500,0000 ECX'), findsOneWidget);
    await _tap(tester, find.byKey(ValueKey('spent_${_hash(1)}:1')));
    expect(clipboard.last, '${_hash(1)}:1');
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('the builder selects coins, sends, and clears', (tester) async {
    await _pump(tester, const TransactionBuilderPage());
    ModernButton send() => tester.widget(find.widgetWithText(ModernButton, 'Sign & Broadcast'));
    await _tap(tester, find.byKey(ValueKey('wallet_${_hash(2)}:2')));
    expect(find.text('0.0250,0000 ECX'), findsNWidgets(2));
    expect(send().onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('amount_field')), '0.2');
    await _settle(tester);
    expect(find.text('0.2000,1000 ECX'), findsOneWidget);
    await tester.enterText(find.byType(EditableText).last, 'phDest');
    await _settle(tester);

    rpc.fault = Exception('not enough funds');
    await _tap(tester, find.widgetWithText(ModernButton, 'Sign & Broadcast'));
    expect(find.text('Not enough funds'), findsOneWidget);
    rpc.fault = null;
    await _tap(tester, find.widgetWithText(ModernButton, 'Sign & Broadcast'));
    expect(rpc.sent, [('phDest', 0.2), ('phDest', 0.2)]);
    expect(find.text('Transaction Sent!'), findsOneWidget);
    await modernShot('photon_builder_sent');

    await _tap(tester, find.text('Clear'));
    expect(find.text('Transaction Sent!'), findsNothing);
    expect(send().onPressed, isNull);
    expect(find.text('0.0000,0000 ECX'), findsOneWidget);
  });

  testWidgets('the miner and parent chain cards show the tip, and mine', (tester) async {
    await _pump(
      tester,
      const Column(children: [MinerWidget(), SizedBox(height: 16), ParentChainInfoWidget()]),
    );
    expect(find.text('4 310'), findsOneWidget);
    expect(find.text('902 118'), findsOneWidget);
    expect(find.text('12.5000,0000 ECX'), findsOneWidget);
    await modernShot('photon_cards');
    await _tap(tester, find.text('Mine / Refresh Block'));
    expect(rpc.mines, 1);
    rpc.fault = Exception('no peers');
    await _tap(tester, find.text('Mine / Refresh Block'));
    await _tap(tester, find.byType(ModernRoundButton));
    expect(find.text('No peers'), findsNWidgets(2));
  });
}
