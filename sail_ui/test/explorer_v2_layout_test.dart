import 'dart:io';
import 'dart:ui' as ui;

import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/pages/sidechains/explorer/transaction_broadcast.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/bmm/v1/bmm.pb.dart' as bmmpb;
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart' as pb;
import 'package:sidechain_core/mocks/mocks.dart';

const _txid = '9a10c73e5b2d81f4a6c09e7d3b1f5a2c8e4d6b0a7f9c1e3d5b8a2c4e6f04471b';
const _deposit = 'fb4566127a3d9e0c1b2f4a6d8e0c2b4a6d8f0e2c4b6a8d0f2e4c6b8a9c0d1a77';

const _depositAddress = '3sCuYDsmUFE3BpEAqTZThq9YbGr2';

pb.Activity _confirmedDeposit() => pb.Activity(
  id: _deposit,
  kind: pb.Kind.KIND_DEPOSIT,
  valueSats: Int64(100000000),
  confirmed: true,
  blockHeight: 1284,
  blockTime: Int64(DateTime.now().millisecondsSinceEpoch ~/ 1000 - 185),
  address: _depositAddress,
);

class _Conf extends ChangeNotifier implements BitcoinConfProvider {
  @override
  BitcoinNetwork network = BitcoinNetwork.BITCOIN_NETWORK_SIGNET;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Explorer extends Fake implements OrchestratorExplorerRPC {
  bool missing = false;
  bool depositConfirmed = false;

  @override
  Future<pb.GetOverviewResponse> getOverview(String chain) async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return pb.GetOverviewResponse(
      blocks: [
        for (var i = 0; i < 4; i++)
          pb.Block(
            height: 1284 - i,
            hash: 'hash${1284 - i}',
            mainchainHeight: 974512 - i,
            txCount: i,
            feesSats: Int64(188 * i),
            feesKnown: true,
            blockTime: Int64(now - 180 * (i + 1)),
          ),
      ],
      recent: [
        pb.Activity(
          id: _txid,
          kind: pb.Kind.KIND_TRANSFER,
          valueSats: Int64(24000000),
          feeSats: Int64(2400),
          confirmed: true,
          blockHeight: 1282,
        ),
        if (depositConfirmed)
          _confirmedDeposit()
        else
          pb.Activity(id: _deposit, kind: pb.Kind.KIND_DEPOSIT, valueSats: Int64(100000000), confirmed: false),
      ],
      treasury: pb.Treasury(slot: 9, activationHeight: 971204, balanceSats: Int64(510000000), ctipTxid: _txid),
      pendingBundle: pb.WithdrawalBundle(
        present: true,
        totalValueSats: Int64(9000000),
        totalWeight: 832,
        maxWeight: 50000,
        heightCreated: 974401,
        withdrawals: [pb.Withdrawal(valueSats: Int64(5000000), mainAddress: 'bc1qdestination', cumulativeWeight: 208)],
      ),
    );
  }

  @override
  Future<pb.Transaction> getTransaction(String chain, String txid) async {
    if (missing) {
      throw StateError('block $txid not found');
    }
    return pb.Transaction(
      txid: txid,
      kind: pb.Kind.KIND_TRANSFER,
      confirmed: true,
      blockHeight: 1282,
      sizeBytes: Int64(226),
      feeSats: Int64(2400),
      inputs: [pb.Coin(address: 'inputaddress', valueSats: Int64(24240000))],
      outputs: [pb.Coin(address: 'outputaddress', valueSats: Int64(24000000))],
    );
  }

  @override
  Future<pb.GetBlockResponse> getBlock(String chain, {String? hash, int? height}) async {
    if (height == 1284) {
      return pb.GetBlockResponse(
        block: pb.Block(height: 1284, hash: 'hash1284', depositCount: 1),
        activity: [_confirmedDeposit()],
      );
    }
    throw StateError('block $hash not found');
  }

  @override
  Future<pb.GetAddressResponse> getAddress(String chain, String address) async {
    if (address == _depositAddress) {
      return pb.GetAddressResponse(address: address);
    }
    throw StateError('address $address not found');
  }

  @override
  Future<List<pb.Block>> listBlocks(String chain, {int? beforeHeight, int limit = 20}) async => [];

  @override
  Future<pb.GetWithdrawalsResponse> getWithdrawals(String chain, {String? m6id}) async {
    return pb.GetWithdrawalsResponse(bundle: (await getOverview(chain)).pendingBundle);
  }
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
  Future<void> update(String key, String Function(String? current) change) async {
    await setString(key, change(await getString(key)));
  }
}

class _Bmm extends ChangeNotifier implements SidechainBMMProvider {
  @override
  bmmpb.Round? get current => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator extends Fake implements OrchestratorRPC {
  @override
  final OrchestratorExplorerRPC explorer;

  _Orchestrator(this.explorer);
}

const _screen = ValueKey('explorer-screen');

Future<void> _pump(
  WidgetTester tester, {
  bool dark = false,
  Widget page = const QtPage(child: ChainExplorerTab()),
}) async {
  await tester.binding.setSurfaceSize(const Size(1416, 860));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final theme = dark
      ? SailThemeData.darkTheme(SailColorScheme.orange, true, SailFontValues.inter, SailThemeStyle.classic)
      : SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter, SailThemeStyle.classic);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => SailTheme(data: theme, child: child!),
      home: Scaffold(
        body: RepaintBoundary(key: _screen, child: page),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _capture(WidgetTester tester, String name) async {
  const directory = String.fromEnvironment('EXPLORER_SCREEN_DIR');
  if (directory.isEmpty) {
    return;
  }
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_screen));
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      await Directory(directory).create(recursive: true);
      await File('$directory/$name.png').writeAsBytes(bytes.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

double _left(WidgetTester tester, String text) => tester.getTopLeft(find.text(text).first).dx;
double _top(WidgetTester tester, String text) => tester.getTopLeft(find.text(text).first).dy;

void main() {
  late _Explorer explorer;

  setUpAll(() async {
    final loader = FontLoader(SailFonts.specialGothic);
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      loader.addFont(rootBundle.load('packages/sail_ui/assets/fonts/SpecialGothic-$weight.ttf'));
    }
    await loader.load();
  });

  setUp(() async {
    await GetIt.I.reset();
    final log = Logger(level: Level.off);
    GetIt.I.registerSingleton<Logger>(log);
    GetIt.I.registerSingleton<ClientSettings>(ClientSettings(store: _Store(), log: log));
    GetIt.I.registerSingleton<BitwindowClientSettings>(BitwindowClientSettings(store: _Store(), log: log));
    GetIt.I.registerSingleton<SettingsProvider>(await SettingsProvider.create());
    GetIt.I.registerSingleton<BinaryProvider>(MockBinaryProvider());
    GetIt.I.registerSingleton<SidechainRPC>(MockThunderRPC());
    GetIt.I.registerSingleton<BitcoinConfProvider>(_Conf());
    GetIt.I.registerSingleton<SidechainBMMProvider>(_Bmm());
    explorer = _Explorer();
    GetIt.I.registerSingleton<OrchestratorRPC>(_Orchestrator(explorer));
  });

  tearDown(() => GetIt.I.reset());

  testWidgets('the bar holds the search, no segments and no broadcast menu on thunder', (tester) async {
    await _pump(tester);

    expect(find.text('Withdrawals'), findsNothing);
    expect(find.text('Treasury'), findsOneWidget);
    expect(
      _top(tester, 'Search a block height, a block hash, a transaction or an address'),
      lessThan(_top(tester, 'Recent Transactions')),
    );
    expect(find.byType(ExplorerBroadcastButton), findsNothing);
    await _capture(tester, 'chain');
  });

  testWidgets('treasury and pending withdrawals sit in a 380 px column at the right', (tester) async {
    await _pump(tester);

    expect(find.text('Treasury'), findsOneWidget);
    expect(find.text('Pending Withdrawals'), findsOneWidget);
    expect(_left(tester, 'Treasury'), greaterThan(_left(tester, 'Recent Transactions') + 900));
    expect(_top(tester, 'Treasury'), lessThan(_top(tester, 'Pending Withdrawals')));
    expect(find.text('Deposits'), findsNothing);
  });

  testWidgets('the recent transactions table names the kind as text and the status with a dot', (tester) async {
    await _pump(tester);

    expect(find.text('Latest 2 · 1 unconfirmed'), findsOneWidget);
    expect(find.text('Transfer'), findsOneWidget);
    expect(find.text('Deposit'), findsOneWidget);
    expect(find.byType(SailBadge), findsNothing);
    expect(find.byType(SailStatusDot), findsAtLeastNWidgets(2));
    expect(find.text('Waits for a bid'), findsOneWidget);
  });

  testWidgets('a row click opens the transaction panel in place of the escrow column, and × closes it', (tester) async {
    await _pump(tester);

    await tester.tap(find.text('9a10c73e…6f04471b'));
    await tester.pumpAndSettle();

    expect(find.byType(SailSidePanel), findsOneWidget);
    expect(find.text('Transaction'), findsWidgets);
    expect(find.text('Total Value'), findsWidgets);
    expect(find.text('Inputs and Outputs'), findsOneWidget);
    expect(find.text('Treasury'), findsNothing);
    await _capture(tester, 'transaction');

    await tester.tap(find.byWidgetPredicate((w) => w is SailIconBoxButton && w.tooltip == 'Close'));
    await tester.pumpAndSettle();
    expect(find.byType(SailSidePanel), findsNothing);
    expect(find.text('Treasury'), findsOneWidget);
  });

  Future<void> openDeposit(WidgetTester tester, {bool dark = false}) async {
    await _pump(tester, dark: dark);
    await tester.tap(find.text('fb456612…9c0d1a77'));
    await tester.pumpAndSettle();
  }

  Finder inPanel(Finder finder) => find.descendant(of: find.byType(SailSidePanel), matching: finder);

  for (final dark in [false, true]) {
    testWidgets('a deposit row opens the deposit panel in the ${dark ? 'dark' : 'light'} theme', (tester) async {
      explorer.depositConfirmed = true;
      await openDeposit(tester, dark: dark);

      for (final text in [
        'Deposit',
        'Amount',
        _deposit,
        'Block 1284',
        'Sidechain Address',
        '3sCuYDsm…hq9YbGr2',
        '1284',
      ]) {
        expect(inPanel(find.text(text)), findsOneWidget, reason: text);
      }
      expect(inPanel(find.textContaining(RegExp(r'^3m\d\ds ago$'))), findsOneWidget);
      expect(inPanel(find.byType(SailButton)), findsOneWidget);
      expect(find.text('Treasury'), findsNothing);
      expect(tester.widgetList<SailTable>(find.byType(SailTable)).single.selectedRowId, _deposit);
      expect(tester.takeException(), isNull);
      await _capture(tester, 'deposit-${dark ? 'dark' : 'light'}');
    });
  }

  testWidgets('an unconfirmed deposit names no block, address or age', (tester) async {
    await openDeposit(tester);

    expect(inPanel(find.text('Unconfirmed')), findsOneWidget);
    expect(inPanel(find.text('Details')), findsNothing);
    expect(inPanel(find.text('Block')), findsNothing);
  });

  testWidgets('the deposit panel opens the mainchain transaction in the browser', (tester) async {
    final opened = <String>[];
    openUrlProcessRunner = (executable, arguments) async {
      opened.add(arguments.last);
      return ProcessResult(1, 0, '', '');
    };
    addTearDown(() => openUrlProcessRunner = Process.run);
    await openDeposit(tester);
    expect(opened, isEmpty);

    await tester.tap(inPanel(find.text('View on mempool.space')));
    await tester.pumpAndSettle();
    expect(opened.single, endsWith('/tx/$_deposit'));
  });

  testWidgets('the deposit panel leads to its address', (tester) async {
    explorer.depositConfirmed = true;
    await openDeposit(tester);

    await tester.tap(inPanel(find.text('3sCuYDsm…hq9YbGr2')));
    await tester.pumpAndSettle();
    expect(inPanel(find.text('Address')), findsOneWidget);
  });

  testWidgets('the deposit panel leads to its block, and the block leads back to the deposit', (tester) async {
    explorer.depositConfirmed = true;
    await openDeposit(tester);

    await tester.tap(inPanel(find.text('1284')));
    await tester.pumpAndSettle();
    expect(inPanel(find.text('Block 1284')), findsOneWidget);
    expect(inPanel(find.text('1 in this block')), findsOneWidget);

    await tester.tap(inPanel(find.text('fb456612…9c0d1a77')));
    await tester.pumpAndSettle();
    expect(inPanel(find.text('View on mempool.space')), findsOneWidget);
  });

  testWidgets('a deposit opens over a panel that found nothing', (tester) async {
    explorer.missing = true;
    await _pump(tester);
    await tester.tap(find.text('9a10c73e…6f04471b'));
    await tester.pumpAndSettle();
    expect(inPanel(find.text('Not Found')), findsWidgets);

    await tester.tap(find.text('fb456612…9c0d1a77'));
    await tester.pumpAndSettle();
    expect(inPanel(find.text('Not Found')), findsNothing);
    expect(inPanel(find.text('View on mempool.space')), findsOneWidget);
  });

  testWidgets('a search that finds nothing shows the Not found panel', (tester) async {
    explorer.missing = true;
    await _pump(tester);

    await tester.enterText(find.byType(TextField), '9f2c41e0');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(find.byType(SailSidePanel), findsOneWidget);
    expect(find.text('Not Found'), findsOneWidget);
    expect(find.text('Not found'), findsOneWidget);
    expect(find.textContaining('9f2c41e0 not found'), findsOneWidget);
    await _capture(tester, 'not-found');
  });

  testWidgets('the withdrawal explorer shows the bundle figures and table', (tester) async {
    await _pump(tester, page: const WithdrawalExplorerPage());

    expect(find.text('Bundle Explorer'), findsOneWidget);
    expect(find.text('Withdrawals Bundled'), findsOneWidget);
    expect(find.text('Total Withdrawal Amount'), findsOneWidget);
    expect(find.text('Recent Transactions'), findsNothing);
    await _capture(tester, 'withdrawals');
  });

  testWidgets('a block amount stays on one line with its ticker', (tester) async {
    await _pump(tester);

    final amounts = find.descendant(of: find.byType(FittedBox), matching: find.byType(RichText));
    expect(amounts, findsWidgets);
    for (final amount in amounts.evaluate()) {
      final paragraph = amount.renderObject! as RenderParagraph;
      expect(
        paragraph.size.height,
        lessThan(paragraph.text.style!.fontSize! * 2),
        reason: paragraph.text.toPlainText(),
      );
    }
  });

  testWidgets('dark mode lays out with no errors', (tester) async {
    await _pump(tester, dark: true);

    expect(tester.takeException(), isNull);
    await _capture(tester, 'chain-dark');
  });
}
