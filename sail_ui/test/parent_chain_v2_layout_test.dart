import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:auto_route/auto_route.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:sail_ui/pages/router.gr.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/chain_navigator.dart';
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart' as pb;
import 'package:sidechain_core/mocks/mocks.dart';

import 'modern_harness.dart';

class _Rpc extends MockThunderRPC {
  int addressCount = 0;
  Object? depositFailure;
  List<MyWithdrawal> myRows = const [];
  int? feeRate;
  double fixedFee = 0.00001;

  @override
  int? get feeRateSatPerByte => feeRate;

  double reserve = 0;

  @override
  double get feeRateReserve => reserve;

  @override
  Future<double> sideEstimateFee() async => fixedFee;
  Object? bundleJson;
  final withdrawals = <(String, int, int, int)>[];
  Object? withdrawFault;

  @override
  Future<List<MyWithdrawal>> myWithdrawals() async => myRows;

  /// The answers of get_transaction, by txid.
  final transactions = <String, Map<String, dynamic>>{};

  @override
  Future<dynamic> callRAW(String method, [dynamic params]) async => switch (method) {
    'pending_withdrawal_bundle' => bundleJson,
    'get_transaction' => transactions[(params as List).single],
    _ => null,
  };

  @override
  Future<String> withdraw(String address, int amountSats, int sidechainFeeSats, int mainchainFeeSats) async {
    if (withdrawFault case final fault?) {
      throw fault;
    }
    withdrawals.add((address, amountSats, sidechainFeeSats, mainchainFeeSats));
    return 'withdrawal-txid';
  }

  @override
  Future<int> getBlockCount() async => 900;

  @override
  Future<String> getDepositAddress() async {
    if (depositFailure != null) {
      throw depositFailure!;
    }
    return 's9_address${++addressCount}_abcdef';
  }
}

class _Explorer extends Fake implements OrchestratorExplorerRPC {
  pb.GetWithdrawalsResponse response = pb.GetWithdrawalsResponse(
    bundle: pb.WithdrawalBundle(present: true, heightCreated: 812, totalValueSats: Int64(5000)),
  );

  Object? failure;

  @override
  Future<pb.GetWithdrawalsResponse> getWithdrawals(String chain, {String? m6id}) async {
    if (failure != null) {
      throw failure!;
    }
    return response;
  }
}

class _Orchestrator extends Fake implements OrchestratorRPC {
  @override
  final OrchestratorExplorerRPC explorer;

  /// The addresses validateaddress accepts.
  Set<String> validAddresses = {_validAddress};
  Object? validateFailure;

  _Orchestrator(this.explorer);

  @override
  Future<CoreRawCallResponse> coreRawCall(String method, {String paramsJson = '', String wallet = ''}) async {
    expect(method, 'validateaddress');
    if (validateFailure != null) {
      throw validateFailure!;
    }
    final address = (jsonDecode(paramsJson) as List).single as String;
    return CoreRawCallResponse(resultJson: jsonEncode({'isvalid': validAddresses.contains(address)}));
  }
}

class _Wallets extends ChangeNotifier implements WalletReaderProvider {
  @override
  String? activeWalletId = 'w1';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Navigator implements ChainNavigator {
  final tabs = <PageRouteInfo>[];

  @override
  Future<void> openTab(PageRouteInfo tab) async => tabs.add(tab);

  @override
  Future<void> push(PageRouteInfo route) async {}

  @override
  Future<void> pop() async {}
}

class _History extends WithdrawalHistoryProvider {
  _History() : super(slot: () => 9);

  List<BundleRecord> records = const [];

  @override
  List<BundleRecord> get bundles => records;

  @override
  Future<void> fetch() async {}
}

const _validAddress = 'bc1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wlh';

const _screenKey = ValueKey('parent-chain-screen');
const _screenDir = String.fromEnvironment('QA_SCREEN_DIR');

Future<void> _capture(WidgetTester tester, String name) async {
  if (_screenDir.isEmpty) {
    return;
  }
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_screenKey));
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      await Directory(_screenDir).create(recursive: true);
      await File('$_screenDir/$name.png').writeAsBytes(bytes.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

void main() {
  late AddressProvider addresses;
  late SidechainTransactionsProvider transactions;
  late SidechainBalanceProvider balance;
  late _Rpc rpc;
  late _Explorer explorer;
  late _Orchestrator orchestrator;
  late _History history;

  setUpAll(() async {
    final loader = FontLoader(SailFonts.specialGothic);
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      loader.addFont(rootBundle.load('packages/sail_ui/assets/fonts/SpecialGothic-$weight.ttf'));
    }
    await loader.load();
    if (_screenDir.isNotEmpty) {
      for (final (family, file) in [('Roboto', 'Inter'), (SailFonts.inter, 'Inter'), (SailFonts.mono, 'IBMPlexMono')]) {
        final loader = FontLoader(family);
        for (final weight in ['Light', 'Regular', 'Medium', 'Bold']) {
          loader.addFont(rootBundle.load('packages/sail_ui/assets/fonts/$file-$weight.ttf'));
        }
        await loader.load();
      }
    }
  });

  setUp(() async {
    await GetIt.I.reset();
    rpc = _Rpc();
    explorer = _Explorer();
    orchestrator = _Orchestrator(explorer);
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
    history = _History();
    GetIt.I.registerSingleton<WithdrawalHistoryProvider>(history);
    final log = Logger(level: Level.off);
    GetIt.I.registerSingleton<Logger>(log);
    GetIt.I.registerSingleton<ClientSettings>(ClientSettings(store: MemoryStore(), log: log));
    GetIt.I.registerSingleton<BitwindowClientSettings>(BitwindowClientSettings(store: MemoryStore(), log: log));
    GetIt.I.registerSingleton<SettingsProvider>(await SettingsProvider.create());
    GetIt.I.registerSingleton<BitcoinConfProvider>(FakeEcashConf());
    GetIt.I.registerSingleton<FormatterProvider>(FormatterProvider(GetIt.I.get<SettingsProvider>()));
    GetIt.I.registerSingleton<BinaryProvider>(MockBinaryProvider());
    GetIt.I.registerSingleton<SidechainRPC>(rpc);
    GetIt.I.registerSingleton<WalletReaderProvider>(_Wallets());
    addresses = AddressProvider(rpc: rpc);
    transactions = SidechainTransactionsProvider(rpc: rpc);
    balance = SidechainBalanceProvider(sidechain: rpc);
    GetIt.I.registerSingleton<AddressProvider>(addresses);
    GetIt.I.registerSingleton<SidechainTransactionsProvider>(transactions);
    GetIt.I.registerSingleton<SidechainBalanceProvider>(balance);
  });

  tearDown(() async {
    addresses.dispose();
    balance.dispose();
    await GetIt.I.reset();
  });

  Future<void> pump(WidgetTester tester, {bool phone = true}) async {
    SailStyleValues.phoneLayoutOverride = phone;
    addTearDown(() => SailStyleValues.phoneLayoutOverride = null);
    await tester.binding.setSurfaceSize(const Size(1416, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => SailTheme(
          data: SailThemeData.lightTheme(
            SailColorScheme.orange,
            true,
            SailFontValues.inter,
            SailThemeStyle.classic,
          ),
          child: child!,
        ),
        debugShowCheckedModeBanner: false,
        home: const RepaintBoundary(
          key: _screenKey,
          child: Scaffold(body: ParentChainPage()),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  }

  testWidgets('a Classic phone shows deposit and withdraw side by side', (tester) async {
    await pump(tester);

    final deposit = tester.getTopLeft(find.text('Deposit from Parent Chain'));
    final withdraw = tester.getTopLeft(find.text('Withdraw to Parent Chain'));
    expect(deposit.dy, withdraw.dy);
    expect(withdraw.dx, greaterThan(700));
    expect(find.text('Scan QR code or copy address below:'), findsNothing);
    await unmount(tester);
  });

  testWidgets('Classic nests Withdraw from Sidechain and Deposit to Sidechain as folder tabs', (tester) async {
    transferView.value = 0;
    addTearDown(() => transferView.value = 0);
    await pump(tester, phone: false);

    expect(find.byType(SailFolderTabs), findsOneWidget);
    expect(find.text('Withdraw to Parent Chain'), findsOneWidget);
    expect(find.text('Deposit from Parent Chain'), findsNothing);
    expect(find.text('Your Withdrawals'), findsOneWidget);

    await tester.tap(find.text('Deposit to Sidechain'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Deposit from Parent Chain'), findsOneWidget);
    expect(find.text('Withdraw to Parent Chain'), findsNothing);
    expect(transferView.value, 1);
    await unmount(tester);
  });

  testWidgets('Withdraw is the one full-width button, and Clear All moved into the "…" menu', (tester) async {
    await pump(tester);

    final send = find.byWidgetPredicate((w) => w is SailButton && w.label == 'Withdraw');
    expect(send, findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is SailButton && w.label == 'Clear All'), findsNothing);
    final fieldWidth = tester.getSize(find.byType(TextField).at(1)).width;
    expect(tester.getSize(send).width, greaterThanOrEqualTo(fieldWidth));

    await tester.enterText(find.byType(TextField).at(1), 'bc1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wlh');
    await tester.enterText(find.byType(TextField).last, 'rent');
    await tester.tap(find.byType(SailRowMenuButton));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Clear All'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('bc1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wlh'), findsNothing);
    expect(find.text('rent'), findsNothing);
    await unmount(tester);
  });

  testWidgets('the fee rows stay, with the total last', (tester) async {
    await pump(tester);

    for (final label in ['Withdrawal Amount', 'Sidechain Fee', 'Total Cost']) {
      expect(find.text(label), findsOneWidget);
    }
    // The Mainchain Fee field, its row in the fee rows, and the header of Your Withdrawals.
    expect(find.text('Mainchain Fee'), findsNWidgets(3));
    expect(
      tester.getTopLeft(find.text('Total Cost')).dy,
      greaterThan(tester.getTopLeft(find.text('Mainchain Fee').at(1)).dy),
    );
    await unmount(tester);
  });

  testWidgets('the strip shows the balance and the pending bundle', (tester) async {
    await pump(tester);

    balance.setBalance(rpc, 1.25, 0);
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Your Sidechain Balance'), findsOneWidget);
    expect(find.text(formatBitcoin(1.25)), findsOneWidget);
    expect(find.text('Next Withdrawal Bundle'), findsOneWidget);
    expect(find.text('Pending since height\u00A0812'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Your Sidechain Balance')).dy,
      lessThan(tester.getTopLeft(find.text('Deposit from Parent Chain')).dy),
    );
    await unmount(tester);
  });

  testWidgets('after a failed bundle the strip counts the blocks to the next one', (tester) async {
    explorer.response = pb.GetWithdrawalsResponse(bundle: pb.WithdrawalBundle(), lastFailedHeight: 898);
    await pump(tester);

    expect(find.text('In 3 blocks'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('with no bundle and no failure the strip waits for withdrawals', (tester) async {
    explorer.response = pb.GetWithdrawalsResponse();
    await pump(tester);

    expect(find.text('Waiting for withdrawals'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('the strip shows a read error, not a number', (tester) async {
    explorer.failure = StateError('the index is down');
    await pump(tester);

    expect(find.text('Cannot read'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is Tooltip && w.message!.contains('the index is down')), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('New gives a new deposit address with its QR code', (tester) async {
    await pump(tester);

    expect(find.text('Deposit to this address from the mainchain.'), findsOneWidget);
    expect(find.textContaining('collect a fee'), findsNothing);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 100));
    final first = addresses.depositAddress!;
    expect(find.byWidgetPredicate((w) => w is QrImageView), findsOneWidget);

    await tester.tap(find.byWidgetPredicate((w) => w is SailButton && w.label == 'New'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(addresses.depositAddress, isNot(first));
    expect(find.text(addresses.depositAddress!), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('a failed New shows the error in the deposit card', (tester) async {
    await pump(tester);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 100));

    rpc.setConnected(true);
    rpc.depositFailure = StateError('the node refused a new address');
    await tester.tap(find.byWidgetPredicate((w) => w is SailButton && w.label == 'New'));
    await tester.pump(const Duration(milliseconds: 100));
    await _capture(tester, 'deposit-new-error');

    expect(find.textContaining('the node refused a new address'), findsOneWidget);
    await unmount(tester);
  });

  Finder textField(int index) => find.byType(TextField).at(index);
  final withdrawButton = find.byWidgetPredicate((w) => w is SailButton && w.label == 'Withdraw');

  Future<void> fillWithdrawal(WidgetTester tester, {String address = _validAddress, String fee = '0.00002'}) async {
    balance.setBalance(rpc, 1.25, 0);
    await tester.pump();
    await tester.enterText(textField(1), address);
    await tester.enterText(textField(2), '0.1');
    await tester.enterText(textField(3), fee);
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('Mainchain Fee is a field, and the withdrawal pays the fee typed in it', (tester) async {
    await pump(tester);
    await fillWithdrawal(tester);

    await tester.ensureVisible(withdrawButton);
    await tester.tap(withdrawButton);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Confirm Withdrawal'), findsOneWidget);
    expect(find.text('Check the address before you withdraw. You cannot cancel a withdrawal.'), findsOneWidget);
    expect(find.text(_validAddress), findsNWidgets(2));
    expect(
      find.descendant(of: find.byType(Dialog), matching: find.text(formatBitcoin(0.1 + 0.00001 + 0.00002))),
      findsOneWidget,
    );
    expect(rpc.withdrawals, isEmpty);

    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(withdrawButton.last);
    await tester.pump(const Duration(milliseconds: 300));

    expect(rpc.withdrawals, [(_validAddress, 10000000, 1000, 2000)]);
    await unmount(tester);
  });

  testWidgets('a chain with a fee rate shows the rate and adds no sidechain fee', (tester) async {
    rpc
      ..feeRate = 1
      ..fixedFee = 0;
    await pump(tester);

    expect(find.text('Sidechain Fee'), findsNothing);
    expect(find.text('Network Fee'), findsOneWidget);
    expect(find.text('1 sat/byte'), findsOneWidget);

    await fillWithdrawal(tester);
    await tester.ensureVisible(withdrawButton);
    await tester.tap(withdrawButton);
    await tester.pump(const Duration(milliseconds: 300));

    final dialog = find.byType(Dialog);
    expect(find.descendant(of: dialog, matching: find.text('Sidechain Fee')), findsNothing);
    expect(find.descendant(of: dialog, matching: find.text('Network Fee')), findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.text('1 sat/byte')), findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.text(formatBitcoin(0.1 + 0.00002))), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(withdrawButton.last);
    await tester.pump(const Duration(milliseconds: 300));

    expect(rpc.withdrawals, [(_validAddress, 10000000, 0, 2000)]);
    await unmount(tester);
  });

  testWidgets('MAX keeps back the fee rate reserve', (tester) async {
    rpc
      ..feeRate = 1
      ..fixedFee = 0
      ..reserve = 0.00001;
    await pump(tester);
    balance.setBalance(rpc, 0.5, 0);
    await tester.enterText(textField(3), '0.00002');
    await tester.pump(const Duration(milliseconds: 400));

    final max = find.text('Max');
    await tester.ensureVisible(max);
    await tester.tap(max);
    await tester.pump(const Duration(milliseconds: 300));

    final amount = tester.widget<TextField>(textField(2)).controller!.text;
    expect(double.parse(amount), closeTo(0.5 - 0.00001 - 0.00002, 1e-9));
    await unmount(tester);
  });

  testWidgets('closing the confirm dialog sends nothing', (tester) async {
    await pump(tester);
    await fillWithdrawal(tester);

    await tester.ensureVisible(withdrawButton);
    await tester.tap(withdrawButton);
    await tester.pump(const Duration(milliseconds: 300));
    Navigator.of(tester.element(find.text('Confirm Withdrawal'))).pop();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Confirm Withdrawal'), findsNothing);
    expect(rpc.withdrawals, isEmpty);
    await unmount(tester);
  });

  testWidgets('an address the parent chain refuses shows an error and blocks Withdraw', (tester) async {
    await pump(tester);
    await fillWithdrawal(tester, address: 'bc1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wl');

    expect(find.text(notParentChainAddress), findsOneWidget);
    expect(tester.widget<SailButton>(withdrawButton).disabled, isTrue);

    await tester.enterText(textField(1), _validAddress);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text(notParentChainAddress), findsNothing);
    expect(tester.widget<SailButton>(withdrawButton).disabled, isFalse);
    await unmount(tester);
  });

  testWidgets('a failed address check shows why, and Withdraw checks again', (tester) async {
    orchestrator.validateFailure = StateError('bitcoind is down');
    await pump(tester);
    await fillWithdrawal(tester);

    expect(find.textContaining('Cannot check the address: Bad state: bitcoind is down'), findsOneWidget);
    expect(tester.widget<SailButton>(withdrawButton).disabled, isFalse);
    expect(rpc.withdrawals, isEmpty);

    orchestrator.validateFailure = null;
    await tester.ensureVisible(withdrawButton);
    await tester.tap(withdrawButton);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('Cannot check the address'), findsNothing);
    expect(find.text('Confirm Withdrawal'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('a zero mainchain fee does not open the confirm dialog', (tester) async {
    await pump(tester);
    await fillWithdrawal(tester, fee: '0');

    await tester.ensureVisible(withdrawButton);
    await tester.tap(withdrawButton);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Enter a mainchain fee'), findsOneWidget);
    expect(find.text('Confirm Withdrawal'), findsNothing);
    await unmount(tester);
  });

  testWidgets('Your withdrawals shows each withdrawal with its status', (tester) async {
    final proposed = 'ab' * 32;
    final paid = 'cd' * 32;
    final failed = 'ef' * 32;
    explorer.response = pb.GetWithdrawalsResponse(
      bundle: pb.WithdrawalBundle(present: true, m6id: proposed, heightCreated: 812),
    );
    rpc.myRows = [
      const MyWithdrawal(outpoint: 'a:0', mainAddress: 'bc1qwait', valueSats: 5000000, mainFeeSats: 1200),
      const MyWithdrawal(outpoint: 'b:0', mainAddress: 'bc1qbundle', valueSats: 2000000, mainFeeSats: 1200),
      MyWithdrawal(outpoint: 'c:0', mainAddress: 'bc1qpaid', valueSats: 1500000, mainFeeSats: 1200, paidIn: paid),
      MyWithdrawal(outpoint: 'd:0', mainAddress: 'bc1qfailed', valueSats: 1000000, mainFeeSats: 1200, paidIn: failed),
    ];
    history.records = [
      BundleRecord(m6id: txidOrder(paid), height: 800, status: BundleStatus.paidOut),
      BundleRecord(m6id: txidOrder(failed), height: 790, status: BundleStatus.failed),
    ];
    rpc.bundleJson = {
      'spend_utxos': [
        [
          {
            'Regular': {'txid': 'b', 'vout': 0},
          },
          {'address': 'mine', 'content': <String, dynamic>{}},
        ],
      ],
    };
    await pump(tester);
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Your Withdrawals'), findsOneWidget);
    expect(find.text('Waiting for a bundle'), findsOneWidget);
    expect(find.text('In bundle ${shortenId(proposed)}'), findsOneWidget);
    expect(find.text('Paid out in bundle ${shortenId(paid)}'), findsOneWidget);
    expect(find.text('Bundle ${shortenId(failed)} failed'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Your Withdrawals')).dy,
      greaterThan(tester.getTopLeft(find.text('Withdraw to Parent Chain')).dy),
    );
    await unmount(tester);
  });

  group('Modern', () {
    Future<void> open(WidgetTester tester, {String window = 'desktop'}) async {
      final w = modernWindows[window]!;
      await pumpModern(
        tester,
        const ParentChainPage(),
        size: w.size,
        phone: w.phone,
        dark: w.dark,
        shell: true,
        onBack: () async {},
      );
      await tester.pump(const Duration(milliseconds: 100));
    }

    Finder field(String key) => find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(EditableText));
    final button = find.widgetWithText(ModernButton, 'Withdraw');

    Future<void> fill(WidgetTester tester, {String address = _validAddress, String amount = '0.1'}) async {
      balance.setBalance(rpc, 1.25, 0);
      await tester.tap(find.byKey(const ValueKey('transfer_withdraw')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(
        find.descendant(of: find.byType(ModernAmountField), matching: find.byType(EditableText)),
        amount,
      );
      await tester.enterText(field('withdraw_to'), address);
      await tester.pump(const Duration(milliseconds: 400));
    }

    for (final window in modernWindows.keys) {
      testWidgets('the page shows the balance, the bundle and each withdrawal, $window', (tester) async {
        rpc.myRows = const [
          MyWithdrawal(outpoint: 'a:0', mainAddress: _validAddress, valueSats: 5000000, mainFeeSats: 1200),
        ];
        await open(tester, window: window);
        balance.setBalance(rpc, 1.25, 0);
        await tester.pump(const Duration(milliseconds: 100));
        await modernShot('transfer-$window');

        expect(tester.takeException(), isNull);
        expect(find.text('Pending since height\u00A0812'), findsOneWidget);
        final bundle = tester.renderObject<RenderParagraph>(
          find.descendant(of: find.text('Pending since height\u00A0812'), matching: find.byType(RichText)),
        );
        final lines = bundle.getBoxesForSelection(const TextSelection(baseOffset: 14, extentOffset: 24));
        expect(lines.first.top, lines.last.top, reason: 'the height stays with its number');
        expect(find.textContaining('Waiting for a bundle'), findsOneWidget);
        final row = find.byKey(const ValueKey('withdrawal_a:0'));
        expect(
          tester.widgetList<Opacity>(find.ancestor(of: find.text('0.0500,0000'), matching: find.byType(Opacity))),
          everyElement(isA<Opacity>().having((o) => o.opacity, 'opacity', 1)),
          reason: 'a pending row stays readable',
        );
        final subtitle = tester.renderObject<RenderParagraph>(
          find.descendant(of: row, matching: find.textContaining('Waiting for a bundle')).last,
        );
        expect(subtitle.didExceedMaxLines, isFalse, reason: 'the fee shows in full');

        await fill(tester);
        await modernShot('transfer-withdraw-$window');
        expect(tester.takeException(), isNull);
        await unmount(tester);
      });
    }

    testWidgets('a stopped chain shows no connection error', (tester) async {
      rpc.setConnected(false);
      explorer.failure = StateError('connection refused');
      await open(tester);
      await modernShot('transfer-stopped');
      expect(find.textContaining('connection refused'), findsNothing);
      expect(find.byKey(const ValueKey('transfer_withdraw')), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('a withdrawal goes out after its check, and ends with its TXID', (tester) async {
      await open(tester);
      await fill(tester);
      await tester.tap(button);
      await tester.pump(const Duration(milliseconds: 400));
      await modernShot('transfer-check');
      expect(find.byKey(const ValueKey('withdraw_check')), findsOneWidget);
      expect(rpc.withdrawals, isEmpty);

      await tester.tap(find.byKey(const ValueKey('withdraw_confirm')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      await modernShot('transfer-done');
      expect(rpc.withdrawals, [(_validAddress, 10000000, 1000, 10000)]);
      expect(find.byType(ModernDone), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('a sent withdrawal shows as unconfirmed until the node lists it', (tester) async {
      rpc.transactions['withdrawal-txid'] = {
        'tx': {
          'outputs': [
            {
              'content': {
                'Withdrawal': {'value': 10000000, 'main_fee': 10000, 'main_address': _validAddress},
              },
            },
          ],
        },
        'block_hash': null,
      };
      await open(tester);
      await fill(tester);
      await tester.tap(button);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const ValueKey('withdraw_confirm')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(explorerRefreshInterval);
      await tester.pump(const Duration(milliseconds: 400));
      await modernShot('transfer-unconfirmed');
      final row = find.byKey(const ValueKey('withdrawal_withdrawal-txid:0'));
      expect(find.descendant(of: row, matching: find.textContaining('Unconfirmed')), findsOneWidget);
      expect(
        (tester.widget<ModernRow>(row).accent, tester.widget<ModernRow>(row).icon),
        (
          true,
          SailSVGAsset.arrowRightLeft,
        ),
      );

      rpc
        ..transactions['withdrawal-txid']!['block_hash'] = 'b' * 64
        ..myRows = const [
          MyWithdrawal(
            outpoint: 'withdrawal-txid:0',
            mainAddress: _validAddress,
            valueSats: 10000000,
            mainFeeSats: 10000,
          ),
        ];
      await tester.pump(explorerRefreshInterval);
      await tester.pump(const Duration(milliseconds: 400));
      expect(row, findsOneWidget);
      expect(find.descendant(of: row, matching: find.textContaining('Waiting for a bundle')), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('a way back from the check sends nothing and keeps the form', (tester) async {
      await open(tester);
      await fill(tester);
      await tester.tap(button);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const ValueKey('modern_panel_back')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(rpc.withdrawals, isEmpty);
      expect(find.text(_validAddress), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('only a withdrawal in a bundle opens', (tester) async {
      rpc.myRows = const [
        MyWithdrawal(outpoint: 'a:0', mainAddress: _validAddress, valueSats: 5000000, mainFeeSats: 1200),
      ];
      await open(tester);
      final row = tester.widget<ModernRow>(find.byKey(const ValueKey('withdrawal_a:0')));
      expect(row.onTap, isNull);
      expect((row.trailing! as ModernAmount).chevron, isFalse);
      await unmount(tester);
    });

    testWidgets('a new check clears the error of the last withdrawal', (tester) async {
      rpc.withdrawFault = StateError('node refused');
      await open(tester);
      await fill(tester);
      await tester.tap(button);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const ValueKey('withdraw_confirm')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Node refused'), findsOneWidget);

      await tester.tap(button);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const ValueKey('modern_panel_back')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('node refused'), findsNothing);
      await unmount(tester);
    });

    testWidgets('an amount over the balance or a refused address blocks Withdraw', (tester) async {
      await open(tester);
      await fill(tester, amount: '2');
      expect(find.textContaining('at most.'), findsOneWidget);
      expect(tester.widget<ModernButton>(button).onPressed, isNull);

      await tester.tap(find.byKey(const ValueKey('amount_shown')));
      await tester.pump();
      await tester.enterText(
        find.descendant(of: find.byType(ModernAmountField), matching: find.byType(EditableText)),
        '1',
      );
      await tester.enterText(field('withdraw_to'), 'bc1qwrong');
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(notParentChainAddress), findsOneWidget);
      expect(tester.widget<ModernButton>(button).onPressed, isNull);
      await unmount(tester);
    });

    testWidgets('Deposit shows the address, and New address replaces it', (tester) async {
      await open(tester);
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.tap(find.byKey(const ValueKey('transfer_deposit')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      final first = addresses.depositAddress!;
      await modernShot('transfer-deposit');
      expect(tester.widget<ModernQr>(find.byType(ModernQr)).data, first);
      await tester.tap(find.text('New Address'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.widget<ModernQr>(find.byType(ModernQr)).data, isNot(first));
      await unmount(tester);
    });
  });

  testWidgets('a row opens its bundle, or Next Bundle when the mainchain does not have it yet', (tester) async {
    final proposed = 'ab' * 32;
    final paid = 'cd' * 32;
    final navigator = _Navigator();
    GetIt.I.registerSingleton<ChainNavigator>(navigator);
    history.records = [BundleRecord(m6id: txidOrder(paid), height: 800, status: BundleStatus.paidOut)];
    final model = YourWithdrawalsModel();
    final waiting = MyWithdrawal(outpoint: 'a:0', mainAddress: 'bc1q', valueSats: 1, mainFeeSats: 1);

    await model.open(YourWithdrawalRow(withdrawal: waiting, bundle: proposed, status: ''));
    expect(withdrawalExplorerView.value, 1);
    expect(history.takeRevealed(), isNull);

    await model.open(YourWithdrawalRow(withdrawal: waiting, bundle: paid, status: ''));
    expect(withdrawalExplorerView.value, 0);
    expect(history.takeRevealed(), txidOrder(paid));
    expect(navigator.tabs, [const WithdrawalExplorerRoute(), const WithdrawalExplorerRoute()]);
    model.dispose();
  });

  testWidgets('the withdrawals of one bundle keep one order, whatever order the node lists them in', (tester) async {
    final bundle = 'cd' * 32;
    history.records = [BundleRecord(m6id: txidOrder(bundle), height: 800, status: BundleStatus.paidOut)];
    MyWithdrawal row(String outpoint, {String? paidIn}) =>
        MyWithdrawal(outpoint: outpoint, mainAddress: 'bc1q', valueSats: 1, mainFeeSats: 1, paidIn: paidIn);
    final waiting = row('z:0');
    final paid = [
      for (final id in ['a', 'b', 'c']) row('$id:0', paidIn: bundle),
    ];
    for (final listed in [
      [...paid, waiting],
      [paid[2], waiting, paid[0], paid[1]],
    ]) {
      rpc.myRows = listed;
      final model = YourWithdrawalsModel();
      await model.refresh();
      await tester.pump();
      expect([for (final row in model.orderedRows) row.withdrawal.outpoint], ['z:0', 'a:0', 'b:0', 'c:0']);
      model.dispose();
    }
  });

  testWidgets('Your withdrawals says so when the wallet made none', (tester) async {
    await pump(tester);
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('No withdrawals yet.'), findsOneWidget);
    await unmount(tester);
  });

  group('withdrawalStatus', () {
    const waiting = MyWithdrawal(outpoint: 'a:0', mainAddress: 'bc1q', valueSats: 1, mainFeeSats: 1);
    final hash = 'ab' * 32;

    test('a withdrawal in no bundle waits', () {
      expect(withdrawalBundle(waiting, proposed: const {}, proposedM6id: hash), isNull);
      expect(
        withdrawalStatus(bundle: null, hash: null, status: null, votes: null, threshold: 0),
        'Waiting for a bundle',
      );
    });

    test('a withdrawal in the proposed bundle shows the bundle and its votes', () {
      expect(withdrawalBundle(waiting, proposed: const {'a:0'}, proposedM6id: hash), hash);
      expect(
        withdrawalStatus(bundle: hash, hash: hash, status: BundleStatus.pending, votes: 1506, threshold: 6048),
        'In bundle ${shortenId(hash)} · 1 506 of 6 048 votes',
      );
    });

    test('a spent withdrawal is paid only when its bundle paid out', () {
      final spent = MyWithdrawal(outpoint: 'a:0', mainAddress: 'bc1q', valueSats: 1, mainFeeSats: 1, paidIn: hash);
      expect(withdrawalBundle(spent, proposed: const {}, proposedM6id: null), hash);
      expect(
        withdrawalStatus(bundle: hash, hash: hash, status: BundleStatus.paidOut, votes: null, threshold: 0),
        'Paid out in bundle ${shortenId(hash)}',
      );
      expect(
        withdrawalStatus(bundle: hash, hash: hash, status: BundleStatus.failed, votes: null, threshold: 0),
        'Bundle ${shortenId(hash)} failed',
      );
      expect(
        withdrawalStatus(bundle: hash, hash: hash, status: null, votes: null, threshold: 0),
        'In bundle ${shortenId(hash)}',
      );
    });
  });
}
