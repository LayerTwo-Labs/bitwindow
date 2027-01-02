import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bitwindow/models/move_model.dart';
import 'package:bitwindow/pages/sidechains/make_deposit_tab.dart';
import 'package:bitwindow/providers/coin_selection_provider.dart';
import 'package:bitwindow/providers/fast_withdrawal_provider.dart';
import 'package:bitwindow/providers/psbt_draft_provider.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:bitwindow/widgets/fast_withdrawal_tab.dart';
import 'package:bitwindow/widgets/modern_move.dart';
import 'package:bitwindow/widgets/modern_txid_row.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' show BmmBid, UnspentOutput, WalletTransaction;
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'fake_drafts.dart';
import 'mocks/api_mock.dart';
import 'modern_harness.dart';
import 'modern_wallet_fakes.dart';
import 'test_utils.dart';

const _l1Address = 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4';

class _Wallets extends FakeWallet {
  List<WalletData> paying = [testWalletData('w1', 'wallet1')];

  @override
  List<WalletData> fundingWallets() => paying;

  @override
  String? resolveFundingWalletId(String? id) => paying.any((w) => w.id == id) ? id : paying.firstOrNull?.id;
}

class _OrchestratorWallet implements OrchestratorWalletRPC {
  bool rates = true;

  /// Holds the first rate until the test completes it.
  Completer<double>? rate;
  final frames = StreamController<wmpb.WatchBalanceResponse>.broadcast();

  @override
  Stream<wmpb.WatchBalanceResponse> watchBalance({String? walletId}) async* {
    yield wmpb.WatchBalanceResponse(
      balance: wmpb.GetBalanceResponse(confirmedSats: walletId == 'w2' ? 20000000 : 150000000),
    );
    yield* frames.stream;
  }

  @override
  Future<double?> estimateFee(int confTarget, {String? walletId}) async =>
      rate == null ? (rates ? (confTarget == 1 ? 10 : 2) : null) : await rate!.future;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator implements OrchestratorRPC {
  bool valid = true;
  final checked = <String>[];

  @override
  final _OrchestratorWallet wallet = _OrchestratorWallet();

  /// Holds the answer of a check until the test completes it.
  Completer<void>? hold;

  @override
  Future<CoreRawCallResponse> coreRawCall(String method, {String? paramsJson, String? wallet}) async {
    checked.add('$method $paramsJson');
    await hold?.future;
    return CoreRawCallResponse(resultJson: jsonEncode({'isvalid': valid}));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Transactions extends FakeTransactions {
  @override
  Future<void> fetch() async {}
}

class _Balance extends FakeBalance {
  @override
  Future<void> fetch() async {}
}

class _Sidechains extends FakeSidechains {
  @override
  Future<void> fetch() async {}
}

class _BothRun extends FakeBinaries {
  final stopped = <BinaryType>{};
  final started = <String>[];

  @override
  bool isConnected(Binary binary) => !stopped.contains(binary.type);

  @override
  Future<void> start(Binary binary, {bool background = false}) async => started.add(binary.name);
}

/// A node that answers only when the test completes the answer.
class _SlowThunder extends FakeThunder {
  final fee = Completer<double>();
  final deposit = Completer<String>();
  @override
  Future<double> sideEstimateFee() => fee.future;
  @override
  Future<String> getDepositAddress() => deposit.future;
}

class _ZSide extends ChangeNotifier with FakeNode implements ZSideRPC {
  @override
  Sidechain get chain => ZSide();
  @override
  Future<ZSideBalanceBreakdown> getBalanceBreakdown() async => ZSideBalanceBreakdown(
    availableShieldedSats: 30000000,
    availableTransparentSats: 20000000,
    totalShieldedSats: 30000000,
    totalTransparentSats: 20000000,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RestartThunder extends FakeThunder {
  String wallet = 'A';

  void run(bool value) {
    connected = value;
    notifyListeners();
  }

  @override
  Future<String> getDepositAddress() async => formatDepositAddress('wallet$wallet', 9);
}

class _Deposits extends MockWalletAPI {
  final sent = <(String, int, String, double, double)>[];
  String? error;

  @override
  Future<String> createSidechainDeposit(
    String walletId,
    int slot,
    String destination,
    double amount,
    double fee,
  ) async {
    if (error case final error?) {
      throw Exception(error);
    }
    sent.add((walletId, slot, destination, amount, fee));
    return 'c' * 64;
  }
}

class _Api extends MockAPI {
  _Api() : super(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD);
  final deposits = _Deposits();
  @override
  WalletAPI get wallet => deposits;
}

void main() {
  late FakeThunder thunder;
  late _Orchestrator orchestrator;
  late FastWithdrawalProvider fast;
  late _Api api;
  late _Wallets wallets;
  late FakeCoinSelection coins;
  final thunderChain = moveChainOf(9, 'Thunder');

  setUpAll(loadBundledFonts);

  void replace<T extends Object>(T value) {
    if (GetIt.I.isRegistered<T>()) {
      GetIt.I.unregister<T>();
    }
    GetIt.I.registerSingleton<T>(value);
  }

  setUp(() async {
    final fakes = await registerModernFakes();
    addTearDown(fakes.sync.dispose);
    final sidechains = _Sidechains();
    for (final (slot, title) in [(9, 'Thunder'), (2, 'BitNames'), (77, 'Mystery')]) {
      sidechains.sidechains[slot] = SidechainOverview(
        ListSidechainsResponse_Sidechain(slot: slot, title: title),
        [],
        [],
      );
    }
    replace<SidechainProvider>(sidechains);
    replace<WalletReaderProvider>(wallets = _Wallets());
    replace<TransactionProvider>(_Transactions()..address = _l1Address);
    replace<BalanceProvider>(_Balance());
    replace<CoinSelectionProvider>(coins = FakeCoinSelection());
    replace<PsbtDraftProvider>(FakeDrafts());
    replace<BinaryProvider>(_BothRun());
    replace<BitwindowRPC>(api = _Api());
    replace<OrchestratorRPC>(orchestrator = _Orchestrator());
    replace<ThunderRPC>(thunder = FakeThunder());
    replace<BitnamesRPC>(FakeBitnames());
    replace<FastWithdrawalProvider>(fast = FastWithdrawalProvider());
  });

  tearDown(GetIt.I.reset);

  Finder key(String name) => find.byKey(ValueKey(name));
  Finder button(String label) => find.byWidgetPredicate((w) => w is ModernButton && w.label == label);
  bool enabled(WidgetTester tester, String label) => tester.widget<ModernButton>(button(label)).onPressed != null;

  Future<void> open(
    WidgetTester tester, {
    MoveChain? chain,
    bool deposit = false,
    bool startFast = false,
    Size size = const Size(1208, 900),
    bool phone = false,
    bool dark = false,
  }) async {
    await pumpModern(
      tester,
      Padding(
        padding: EdgeInsets.all(phone ? 0 : 24),
        child: ModernColumns(
          child: Align(
            alignment: Alignment.topLeft,
            child: Builder(
              builder: (context) => ModernLink(
                'open',
                onTap: () => showMove(context, chain: chain, deposit: deposit, fast: startFast),
              ),
            ),
          ),
        ),
      ),
      size: size,
      phone: phone,
      dark: dark,
    );
    await tester.tap(find.byType(ModernLink));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String amount) async {
    await tester.enterText(key('amount_field'), amount);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, String label) async {
    await tester.ensureVisible(button(label));
    await tester.tap(button(label));
    await tester.pumpAndSettle();
  }

  for (final dark in [false, true]) {
    for (final (width, height, phone) in [
      (390.0, 844.0, true),
      (320.0, 568.0, true),
      (768.0, 900.0, false),
      (1208.0, 900.0, false),
      (2328.0, 1300.0, false),
    ]) {
      testWidgets('Move fits $width px, ${dark ? 'dark' : 'light'}', (tester) async {
        final name = '${width.toInt()}${dark ? '-dark' : ''}';
        await open(tester, chain: thunderChain, size: Size(width, height), phone: phone, dark: dark);
        await type(tester, '0.15');
        expect(tester.takeException(), isNull);
        expect(tester.getSize(key('move_fast')).height, tester.getSize(key('move_slow')).height);
        await modernShot('move-slow-$name');

        await tester.ensureVisible(key('move_fast'));
        await tester.tap(key('move_fast'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await modernShot('move-fast-$name');

        await tester.ensureVisible(key('move_turn'));
        await tester.tap(key('move_turn'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await modernShot('move-deposit-$name');
      });
    }
  }

  testWidgets('a deposit button of a chain opens Move into that chain', (tester) async {
    await pumpModern(
      tester,
      ModernColumns(
        child: Builder(
          builder: (context) => ModernLink('open', onTap: () => showDepositModal(context, 9, 'Thunder')),
        ),
      ),
      size: const Size(1208, 900),
    );
    await tester.tap(find.byType(ModernLink));
    await tester.pumpAndSettle();
    final panel = tester.widget<MovePanel>(find.byType(MovePanel));
    expect(panel.deposit, isTrue);
    expect(panel.chain?.slot, 9);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a phone opens Move as a page, and the close button leaves it', (tester) async {
    await open(tester, chain: thunderChain, size: const Size(390, 844), phone: true);
    expect(find.byType(ModernPage), findsOneWidget);
    expect(tester.getSize(find.byType(ModernPanel)), const Size(390, 844));
    expect(tester.getBottomLeft(button('Peg')).dy, greaterThan(780), reason: 'the button is at the bottom');
    await tester.tap(key('modern_panel_close'));
    await tester.pumpAndSettle();
    expect(find.byType(ModernPanel), findsNothing);
  });

  group('a slow withdrawal', () {
    testWidgets('goes to the L1 address with both fees', (tester) async {
      await open(tester, chain: thunderChain);
      expect(find.text('In 6 to 12 weeks'), findsOneWidget);
      expect(find.text('Fee 0.0001,1000 ECX'), findsOneWidget);
      expect(find.text('You cannot cancel a slow withdrawal.'), findsOneWidget);
      expect(enabled(tester, 'Peg'), isFalse, reason: 'no amount yet');

      await type(tester, '0.15');
      await press(tester, 'Peg');
      expect(orchestrator.checked, ['validateaddress ["$_l1Address"]']);
      expect(thunder.withdrawals, [(_l1Address, 15000000, 1000, 10000)]);
      expect(find.text('0.1500,0000 ECX is on the way to eCash'), findsOneWidget);
      final sent = await GetIt.I.get<ClientSettings>().getValue(SentWithdrawalsSetting());
      expect(sent.value.values.single, ['e' * 64], reason: 'the withdrawal shows as pending from the send on');
      await modernShot('move-done');
    });

    testWidgets('a move that the user closed during the address check does not go out', (tester) async {
      orchestrator.hold = Completer<void>();
      await open(tester, chain: thunderChain);
      await type(tester, '0.15');
      await tester.tap(button('Peg'));
      await tester.pump();
      await tester.tap(key('modern_panel_close'));
      await tester.pumpAndSettle();
      orchestrator.hold!.complete();
      await tester.pumpAndSettle();
      expect(thunder.withdrawals, isEmpty);
      final said = GetIt.I.get<NotificationProvider>().history.first;
      expect(
        (said.title, said.content),
        (
          'Could not move the coins to eCash',
          'You closed the move before it went out.',
        ),
      );
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('Max leaves both fees, and more than Max does not go out', (tester) async {
      await open(tester, chain: thunderChain);
      await type(tester, '0.5');
      expect(enabled(tester, 'Peg'), isFalse);
      expect(find.text('You can move 0.4998,9000 ECX at most.'), findsOneWidget);
      await tester.tap(key('amount_max'));
      await tester.pumpAndSettle();
      await press(tester, 'Peg');
      expect(thunder.withdrawals.single.$2, 50000000 - 11000);
    });

    testWidgets('a withdrawal with no mainchain fee shows no Max', (tester) async {
      await open(tester, chain: thunderChain);
      expect(key('amount_max'), findsOneWidget);
      tester.widget<ModernFeeRow>(key('move_mainchain_fee')).controller.text = '';
      await tester.pumpAndSettle();
      expect(key('amount_max'), findsNothing);
    });

    testWidgets('ZSide withdraws only its transparent coins', (tester) async {
      replace<ZSideRPC>(_ZSide());
      GetIt.I.get<BinaryProvider>().binaries.add(ZSide());
      final model = MoveModel(chain: moveChainOf(ZSide().slot, 'ZSide'));
      await tester.pump(const Duration(seconds: 1));
      expect(model.maxSats, 20000000 - model.sidechainFeeSats! - model.mainchainFeeSats!);
      model.dispose();
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('an address of another network does not go out', (tester) async {
      orchestrator.valid = false;
      await open(tester, chain: thunderChain);
      await type(tester, '0.1');
      await press(tester, 'Peg');
      expect(thunder.withdrawals, isEmpty);
      expect(find.byType(ModernFormError), findsOneWidget);
      expect(enabled(tester, 'Peg'), isTrue);
    });

    testWidgets('its TXID copies, because the block explorer does not know a sidechain transaction', (tester) async {
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await open(tester, chain: thunderChain);
      await type(tester, '0.15');
      await press(tester, 'Peg');
      await tester.tap(find.widgetWithText(ModernTxidRow, 'TXID'));
      await tester.pump();
      expect(copied, ['e' * 64]);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('the user can type another address and another mainchain fee', (tester) async {
      await open(tester, chain: thunderChain);
      await type(tester, '0.1');
      await tester.tap(key('move_address'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: key('move_address_field'), matching: find.byType(TextField)),
        'bc1qother',
      );
      await tester.tap(find.text('0.0001,0000 ECX'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: key('move_mainchain_fee'), matching: find.byType(TextField)),
        '0.0002',
      );
      await tester.pumpAndSettle();
      await press(tester, 'Peg');
      expect(thunder.withdrawals, [('bc1qother', 10000000, 1000, 20000)]);
    });

    testWidgets('waits for the sidechain fee, and a stopped chain says what to do', (tester) async {
      final slow = _SlowThunder();
      replace<ThunderRPC>(slow);
      await open(tester, chain: thunderChain);
      await type(tester, '0.1');
      expect(enabled(tester, 'Peg'), isFalse);
      slow.fee.complete(0.00001);
      await tester.pumpAndSettle();
      expect(enabled(tester, 'Peg'), isTrue);

      slow.connected = false;
      final binaries = (GetIt.I.get<BinaryProvider>() as _BothRun)..stopped.add(Thunder().type);
      binaries.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('Thunder must run before you can move coins out of it.'), findsOneWidget);
      expect(button('Peg'), findsNothing);
      await modernShot('move-stopped');
      await press(tester, 'Start Thunder');
      expect(binaries.started, ['Thunder']);

      slow.notifyListeners();
      binaries.stopped.clear();
      slow
        ..connected = true
        ..notifyListeners();
      await tester.pumpAndSettle();
      expect(enabled(tester, 'Peg'), isTrue, reason: 'the node gave its fee again');
    });
  });

  void openWallet(String id) => wallets
    ..activeWalletId = id
    ..notifyListeners();

  group('while the address check runs', () {
    testWidgets('the form keeps its amount', (tester) async {
      orchestrator.hold = Completer();
      await open(tester, chain: thunderChain);
      await type(tester, '0.1');
      await tester.tap(button('Peg'));
      await tester.pump();
      await tester.tap(key('amount_max'), warnIfMissed: false);
      await tester.pump();
      orchestrator.hold!.complete();
      await tester.pumpAndSettle();
      expect(thunder.withdrawals, [(_l1Address, 10000000, 1000, 10000)]);
    });

    testWidgets('a wallet switch stops the move', (tester) async {
      orchestrator.hold = Completer();
      await open(tester, chain: thunderChain);
      await type(tester, '0.1');
      await tester.tap(button('Peg'));
      await tester.pump();
      openWallet('w2');
      orchestrator.hold!.complete();
      await tester.pumpAndSettle();
      expect(thunder.withdrawals, isEmpty);
      expect(find.text('The move changed. Look at it again.'), findsOneWidget);
    });
  });

  testWidgets('a fast withdrawal that opens during the address check stops the slow one', (tester) async {
    orchestrator.hold = Completer();
    await open(tester, chain: thunderChain);
    await type(tester, '0.1');
    await tester.tap(button('Peg'));
    await tester.pump();
    fast
      ..layer2Chain = 'BitNames'
      ..walletId = testWallet.id
      ..withdrawalHash = 'hash'
      ..l2Address = '3xServerAddress'
      ..l2Amount = '0.15200000'
      ..serverFeeSats = 200000
      ..stage = FastWithdrawalStage.awaitingPayment
      ..notifyListeners();
    orchestrator.hold!.complete();
    await tester.pumpAndSettle();
    expect(thunder.withdrawals, isEmpty);
  });

  testWidgets('another wallet gets its own L1 address in the form', (tester) async {
    await open(tester, chain: thunderChain);
    final transactions = GetIt.I.get<TransactionProvider>() as _Transactions;
    openWallet('w2');
    transactions
      ..address = 'bc1qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq'
      ..notifyListeners();
    await tester.pumpAndSettle();
    await type(tester, '0.1');
    await press(tester, 'Peg');
    expect(thunder.withdrawals.single.$1, transactions.address);
  });

  testWidgets('a wallet with no seed here moves no coins of another wallet', (tester) async {
    wallets.open(testWalletData('w5', 'Vault', watchOnly: true));
    await open(tester, chain: thunderChain);
    await type(tester, '0.1');
    expect(find.textContaining('Vault has no seed on this computer'), findsOneWidget);
    expect(enabled(tester, 'Peg'), isFalse);
    await tester.tap(key('move_turn'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Or paste a deposit address.'), findsOneWidget);
    expect(tester.widget<ModernFieldRow>(key('move_address_field')).controller.text, isEmpty);
  });

  group('a deposit', () {
    testWidgets('says when no rate is known', (tester) async {
      orchestrator.wallet.rates = false;
      await open(tester, chain: thunderChain, deposit: true);
      expect(find.textContaining('No fee estimate yet'), findsOneWidget);
      final model = MoveModel(chain: thunderChain, deposit: true);
      await tester.pump(const Duration(seconds: 1));
      expect(model.depositFeeError, isNotNull);
      model.depositFeeText.text = '0.001';
      expect(model.depositFeeError, isNull);
      model.dispose();
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('goes from the wallet to the address of the sidechain', (tester) async {
      await open(tester, chain: thunderChain, deposit: true);
      expect(key('move_fast'), findsNothing);
      expect(find.text('Your deposit is credited to Thunder after 2 blocks.'), findsOneWidget);
      expect(find.text('1.5000,0000 ECX'), findsOneWidget, reason: 'the balance of the paying wallet');
      await type(tester, '0.25');
      await press(tester, 'Peg');
      final (wallet, slot, address, amount, fee) = api.deposits.sent.single;
      expect((wallet, slot, amount), ('w1', 9, 0.25));
      expect(address, formatDepositAddress('3xWk7dEoLfqPbR9hTqUuYv8dJp2Nc', 9));
      expect(fee, greaterThan(0));
      expect(find.text('0.2500,0000 ECX is on the way to Thunder'), findsOneWidget);
    });

    testWidgets('its TXID opens in the block explorer', (tester) async {
      final opened = <String>[];
      openUrlProcessRunner = (executable, arguments) async {
        opened.addAll(arguments);
        return ProcessResult(0, 0, '', '');
      };
      addTearDown(() => openUrlProcessRunner = Process.run);
      await open(tester, chain: thunderChain, deposit: true);
      await type(tester, '0.25');
      await press(tester, 'Peg');
      final txid = tester.widget<ModernTxidRow>(find.byType(ModernTxidRow)).txid;
      await tester.tap(find.byType(ModernTxidRow));
      await tester.pump();
      expect(opened, contains('https://explorer.ecash.ninja/tx/$txid'));
    });

    testWidgets('another wallet pays, and the fee target changes the fee', (tester) async {
      wallets.paying = [testWalletData('w1', 'wallet1'), testWalletData('w2', 'Savings')];
      await open(tester, chain: thunderChain, deposit: true);
      await tester.tap(key('move_l1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Savings'));
      await tester.pumpAndSettle();
      expect(find.text('0.2000,0000 ECX'), findsOneWidget);
      final fee = tester.widget<ModernFeeRow>(key('move_mainchain_fee')).controller;
      final before = double.parse(fee.text);
      await tester.tap(key('move_fee_target'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('6 Blocks'));
      await tester.pumpAndSettle();
      expect(double.parse(fee.text), lessThan(before));
      await type(tester, '0.1');
      await press(tester, 'Peg');
      expect(api.deposits.sent.single.$1, 'w2');
    });

    testWidgets('Max leaves the frozen coins of the wallet', (tester) async {
      (GetIt.I.get<TransactionProvider>() as _Transactions).utxos = [
        UnspentOutput(output: 'a:0', valueSats: Int64(50000000), safe: true, confirmations: 1),
        UnspentOutput(output: 'b:0', valueSats: Int64(100000000), safe: true, confirmations: 1),
        UnspentOutput(output: 'c:0', valueSats: Int64(70000000), safe: true),
      ];
      coins.frozenOutpoints = {'a:0', 'c:0'};
      final model = MoveModel(chain: thunderChain, deposit: true);
      await tester.pump(const Duration(seconds: 1));
      expect(model.maxSats, 100000000 - model.mainchainFeeSats!);
      model.dispose();
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('Max leaves the change of an open BMM bid, and a frozen payment to the own wallet', (tester) async {
      (GetIt.I.get<TransactionProvider>() as _Transactions)
        ..utxos = [
          UnspentOutput(output: 'bid:1', valueSats: Int64(40000000), safe: true, isChange: true),
          UnspentOutput(output: 'own:0', valueSats: Int64(10000000), safe: true),
          UnspentOutput(output: 'free:1', valueSats: Int64(100000000), safe: true, isChange: true),
        ]
        ..walletTransactions = [
          WalletTransaction(txid: 'bid', feeSats: Int64(500), bmmBid: BmmBid(slot: 9)),
          WalletTransaction(txid: 'own', feeSats: Int64(500)),
          WalletTransaction(txid: 'free', feeSats: Int64(500)),
        ];
      coins.frozenOutpoints = {'own:0'};
      final model = MoveModel(chain: thunderChain, deposit: true);
      await tester.pump(const Duration(seconds: 1));
      expect(model.maxSats, 100000000 - model.mainchainFeeSats!);
      model.dispose();
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('takes the first sidechain when the list arrives after the form', (tester) async {
      final sidechains = GetIt.I.get<SidechainProvider>() as _Sidechains;
      final overview = sidechains.sidechains[9];
      sidechains.sidechains.fillRange(0, sidechains.sidechains.length, null);
      final model = MoveModel(deposit: true);
      expect(model.blocker, 'No sidechain is active.');
      sidechains.error = 'the node is busy';
      expect(model.blocker, 'the node is busy');
      sidechains.error = null;
      sidechains.sidechains[9] = overview;
      sidechains.notifyListeners();
      await tester.pump(const Duration(seconds: 1));
      expect(model.chain, thunderChain);
      expect(model.address.text, isNotEmpty);
      model.dispose();
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('Max keeps the typed amount until the balance is known', (tester) async {
      final model = MoveModel(chain: thunderChain, deposit: true)..amount.sats = 5000;
      expect(model.maxSats, isNull);
      await model.fillMax();
      expect(model.amount.sats, 5000);
      await tester.pump(const Duration(seconds: 1));
      model.dispose();
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('Max follows the fee, and a typed amount stays', (tester) async {
      final model = MoveModel(chain: thunderChain, deposit: true);
      await tester.pump(const Duration(seconds: 1));
      await model.fillMax();
      final before = model.amount.sats!;
      model.depositFeeText.text = '0.01';
      expect(model.amount.sats, lessThan(before));
      expect(model.amount.sats, model.maxSats);
      model.amount.sats = 5000;
      model.depositFeeText.text = '0.02';
      expect(model.amount.sats, 5000);
      model.dispose();
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('its receipt stays when another page asks for a fast withdrawal', (tester) async {
      await open(tester, chain: thunderChain, deposit: true);
      await type(tester, '0.25');
      await press(tester, 'Peg');
      fast
        ..withdrawalHash = 'hash'
        ..l2Amount = '0.15200000'
        ..serverFeeSats = 200000
        ..stage = FastWithdrawalStage.awaitingPayment
        ..notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('0.2500,0000 ECX is on the way to Thunder'), findsOneWidget);
      expect(find.text('After about 2 blocks'), findsOneWidget);
    });

    testWidgets('an empty address field has Paste and New', (tester) async {
      replace<ThunderRPC>(_SlowThunder());
      await open(tester, chain: thunderChain, deposit: true);
      final field = key('move_address_field');
      for (final label in ['Paste', 'New']) {
        expect(find.descendant(of: field, matching: find.text(label)), findsOneWidget);
      }
    });

    testWidgets('waits for the estimate of a new fee target', (tester) async {
      await open(tester, chain: thunderChain, deposit: true);
      await type(tester, '0.1');
      final rate = orchestrator.wallet.rate = Completer<double>();
      await tester.tap(key('move_fee_target'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('6 Blocks'));
      await tester.pumpAndSettle();
      expect(enabled(tester, 'Peg'), isFalse);
      rate.complete(2);
      await tester.pumpAndSettle();
      expect(enabled(tester, 'Peg'), isTrue);
    });

    testWidgets('an address of another sidechain does not go out, and a node error shows', (tester) async {
      await open(tester, chain: thunderChain, deposit: true);
      await type(tester, '0.1');
      await tester.tap(key('move_address'));
      await tester.pumpAndSettle();
      final field = find.descendant(of: key('move_address_field'), matching: find.byType(TextField));
      await tester.enterText(field, formatDepositAddress('4Ty7mJq3Ldw8XWZ1nVuFgxe5KpRcH2aB', 2));
      await tester.pumpAndSettle();
      await press(tester, 'Peg');
      expect(api.deposits.sent, isEmpty);
      expect(find.byType(ModernFormError), findsOneWidget);

      await tester.enterText(field, formatDepositAddress('4Ty7mJq3Ldw8XWZ1nVuFgxe5KpRcH2aB', 9));
      await tester.pumpAndSettle();
      expect(find.byType(ModernFormError), findsNothing, reason: 'the error was about the address before');

      api.deposits.error = 'not enough coins';
      await tester.enterText(field, formatDepositAddress('4Ty7mJq3Ldw8XWZ1nVuFgxe5KpRcH2aB', 9));
      await tester.pumpAndSettle();
      await press(tester, 'Peg');
      expect(find.textContaining('Not enough coins'), findsOneWidget);
    });

    testWidgets('the open chain selected again keeps the address of another person', (tester) async {
      final model = MoveModel(chain: thunderChain);
      await tester.pump(const Duration(seconds: 1));
      model.address.text = 'bc1qanotherperson';
      model.selectChain(moveChainOf(9, 'Thunder'));
      expect(model.address.text, 'bc1qanotherperson');
      model.selectChain(moveChainOf(2, 'BitNames'));
      await tester.pump(const Duration(seconds: 1));
      expect(model.address.text, isNot('bc1qanotherperson'));
      model.dispose();
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('to an unknown chain says that the coins can stay away', (tester) async {
      await open(tester, chain: moveChainOf(77, 'Mystery'), deposit: true);
      expect(find.textContaining('later, or never'), findsOneWidget);
      expect(find.textContaining('is credited to'), findsNothing);
      await modernShot('move-unknown-chain');
    });

    testWidgets('two wallets with one name show their picture and balance', (tester) async {
      wallets.paying = [testWalletData('w1', 'Savings'), testWalletData('w2', 'Savings')];
      await open(tester, chain: thunderChain, deposit: true);
      await tester.tap(key('move_l1'));
      await tester.pumpAndSettle();
      final items = find.byType(SailMenuItem);
      expect(find.descendant(of: items, matching: find.byType(WalletBlobAvatar)), findsNWidgets(2));
      final formatter = GetIt.I.get<FormatterProvider>();
      for (final sats in [150000000, 20000000]) {
        expect(find.descendant(of: items, matching: find.text(formatter.formatSats(sats))), findsOneWidget);
      }
      await modernShot('move-wallets');
    });

    testWidgets('an amount over the balance shows its limit in place of the error before', (tester) async {
      await open(tester, chain: thunderChain, deposit: true);
      await type(tester, '0.00000100');
      await press(tester, 'Peg');
      final before = tester.widget<ModernFormError>(find.byType(ModernFormError)).text;
      await tester.tap(key('amount_shown'));
      await tester.pumpAndSettle();
      await type(tester, '100');
      final after = tester.widget<ModernFormError>(find.byType(ModernFormError)).text;
      expect(after, contains('at most'));
      expect(after, isNot(before));
    });

    testWidgets('a node that comes back with another wallet gives a new address', (tester) async {
      final node = _RestartThunder();
      replace<ThunderRPC>(node);
      await open(tester, chain: thunderChain, deposit: true);
      await type(tester, '0.1');
      node.run(false);
      await tester.pumpAndSettle();
      expect(enabled(tester, 'Peg'), isFalse);
      node
        ..wallet = 'B'
        ..run(true);
      await tester.pumpAndSettle();
      await press(tester, 'Peg');
      expect(api.deposits.sent.single.$3, formatDepositAddress('walletB', 9));
    });

    testWidgets('a typed address stays when the node comes back', (tester) async {
      thunder.connected = false;
      await open(tester, chain: thunderChain, deposit: true);
      final field = find.descendant(of: key('move_address_field'), matching: find.byType(TextField));
      await tester.enterText(field, 'mine');
      thunder
        ..connected = true
        ..notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('mine'), findsOneWidget);
    });

    testWidgets('a fee typed while the estimate of another wallet runs stays', (tester) async {
      wallets.paying = [testWalletData('w1', 'wallet1'), testWalletData('w2', 'Savings')];
      await open(tester, chain: thunderChain, deposit: true);
      final rate = orchestrator.wallet.rate = Completer();
      await tester.tap(key('move_l1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Savings'));
      await tester.pumpAndSettle();
      final fee = tester.widget<ModernFeeRow>(key('move_mainchain_fee')).controller..text = '0.00000500';
      rate.complete(10);
      await tester.pumpAndSettle();
      expect(fee.text, '0.00000500');
    });

    testWidgets('a typed address stays in its field', (tester) async {
      thunder.connected = false;
      await open(tester, chain: thunderChain, deposit: true);
      final field = find.descendant(of: key('move_address_field'), matching: find.byType(TextField));
      await tester.enterText(field, 's');
      await tester.pumpAndSettle();
      expect(field, findsOneWidget);
    });

    testWidgets('names the wallet that pays when it is not the active one', (tester) async {
      wallets.paying = [testWalletData('w2', 'Savings')];
      await open(tester, chain: thunderChain, deposit: true);
      expect(find.text('eCash · Savings'), findsOneWidget);
    });

    testWidgets('a fee typed before the first estimate stays', (tester) async {
      final rate = orchestrator.wallet.rate = Completer();
      await open(tester, chain: thunderChain, deposit: true);
      final fee = tester.widget<ModernFeeRow>(key('move_mainchain_fee')).controller..text = '0.00000500';
      rate.complete(1);
      await tester.pumpAndSettle();
      expect(fee.text, '0.00000500');
    });

    testWidgets('a late address does not land on the form of another chain', (tester) async {
      final slow = _SlowThunder();
      replace<ThunderRPC>(slow);
      await open(tester, chain: thunderChain, deposit: true);
      await tester.tap(key('move_chain'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mystery · Slot 77'));
      await tester.pumpAndSettle();
      slow.deposit.complete('s9_late_a1b2c3');
      await tester.pumpAndSettle();
      expect(key('move_address'), findsNothing);
      expect(find.text('Mystery is not running. Paste a deposit address.'), findsOneWidget);
    });

    testWidgets('the chain menu has large rows with the chain icon and a check on the open chain', (tester) async {
      await open(tester, chain: thunderChain, deposit: true);
      await tester.tap(key('move_chain'));
      await tester.pumpAndSettle();
      final menu = find.byType(SailMenu);
      final row = find.ancestor(
        of: find.descendant(of: menu, matching: find.text('Thunder')),
        matching: find.byType(SailMenuItem),
      );
      expect(tester.getSize(row).height, 56);
      expect(find.descendant(of: row, matching: find.byType(ChainTile)), findsOneWidget);
      expect(find.descendant(of: row, matching: key('move_chain_check')), findsOneWidget);
      final other = find.ancestor(of: find.text('Mystery · Slot 77'), matching: find.byType(SailMenuItem));
      expect(find.descendant(of: other, matching: key('move_chain_check')), findsNothing);
    });

    testWidgets('an answer after the form closed does nothing', (tester) async {
      final slow = _SlowThunder();
      replace<ThunderRPC>(slow);
      await open(tester, chain: thunderChain, deposit: true);
      await tester.tap(key('modern_panel_close'));
      await tester.pumpAndSettle();
      slow.deposit.complete('s9_late_a1b2c3');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('a fast withdrawal', () {
    http.Response ok(Object body) => http.Response(jsonEncode({'status': 'success', ...body as Map}), 200);
    final quote = {
      'data': {
        'hash': 'ab' * 32,
        'server_fee_sats': 200000,
        'server_l2_address': {'info': '3xServerAddress'},
      },
    };

    testWidgets('asks the server, shows its fee, sends the coins and ends', (tester) async {
      final calls = <(String, Map<String, dynamic>)>[];
      await http.runWithClient(
        () async {
          await open(tester, chain: thunderChain, startFast: true);
          expect(find.text('fw1.drivechain.info'), findsOneWidget);
          await type(tester, '0.15');
          await press(tester, 'Peg');
          expect(find.text('0.0020,0000 ECX'), findsOneWidget);
          expect(find.text('Send 0.1520,0000 ECX'), findsOneWidget);
          expect(find.text('Thunder Fee'), findsOneWidget);
          await modernShot('move-fast-quote');
          await press(tester, 'Send 0.1520,0000 ECX');
        },
        () => MockClient((request) async {
          calls.add((request.url.path, jsonDecode(request.body) as Map<String, dynamic>));
          return request.url.path == '/withdraw'
              ? ok(quote)
              : ok({
                  'message': {'info': 'd' * 64},
                });
        }),
      );
      expect(calls.first.$2['layer_2_chain_name'], 'Thunder');
      expect(calls.first.$2['withdrawal_destination'], _l1Address);
      expect(thunder.sends, [('3xServerAddress', 0.152)]);
      expect(calls.last.$2, {'hash': 'ab' * 32, 'txid': 'f' * 64});
      expect(find.text('Your Coins Are on the Way to eCash'), findsOneWidget);
      await press(tester, 'Done');
      expect(fast.stage, FastWithdrawalStage.idle);
    });

    testWidgets('tells the payment to the server that it asked', (tester) async {
      final hosts = <String>[];
      await http.runWithClient(
        () async {
          final asked = fast.requestWithdrawal('0.15');
          fast
            ..setSelectedServer('https://fw2.drivechain.info')
            ..setLayer2Chain('BitNames');
          await asked;
          expect(fast.layer2Chain, 'Thunder');
          await fast.sendL2AndComplete(null);
        },
        () => MockClient((request) async {
          hosts.add(request.url.host);
          return request.url.path == '/withdraw'
              ? ok(quote)
              : ok({
                  'message': {'info': 'd' * 64},
                });
        }),
      );
      expect(hosts, ['fw1.drivechain.info', 'fw1.drivechain.info']);
    });

    testWidgets('keeps the amount that Max filled for a slow withdrawal', (tester) async {
      final amounts = <String>[];
      final model = MoveModel(chain: thunderChain);
      await tester.pump(const Duration(seconds: 1));
      await model.fillMax();
      final sats = model.amount.sats!;
      model
        ..moveError = 'Enter an address'
        ..fast = true;
      expect(model.moveError, isNull, reason: 'the address field is gone');
      await http.runWithClient(
        model.move,
        () => MockClient((request) async {
          amounts.add((jsonDecode(request.body) as Map<String, dynamic>)['withdrawal_amount'] as String);
          return ok(quote);
        }),
      );
      expect(btcToSatoshi(double.parse(amounts.single)), sats);
      expect(model.amount.sats, sats);
      model.dispose();
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a request that failed before a hash opens the form again', (tester) async {
      fast
        ..layer2Chain = 'Thunder'
        ..errorMessage = 'offline'
        ..stage = FastWithdrawalStage.error;
      await open(tester, chain: thunderChain, startFast: true);
      expect(find.text('offline'), findsNothing);
      expect(find.text('fw1.drivechain.info'), findsOneWidget);
    });

    testWidgets('a payment that the server did not take keeps its TXID, and no cancel', (tester) async {
      fast
        ..layer2Chain = 'Thunder'
        ..withdrawalHash = 'hash'
        ..l2Address = '3xServerAddress'
        ..l2Amount = '0.15200000'
        ..serverFeeSats = 200000
        ..l2Txid = 'f' * 64
        ..errorMessage = 'offline'
        ..stage = FastWithdrawalStage.error;
      await open(tester, chain: thunderChain);
      expect(find.text('L2 TXID'), findsOneWidget);
      expect(button('Cancel Withdrawal'), findsNothing);
      expect(button('Start a New Withdrawal'), findsOneWidget);
    });

    testWidgets('a payment by hand that the server refused does not go out again', (tester) async {
      fast
        ..layer2Chain = 'Thunder'
        ..withdrawalHash = 'hash'
        ..l2Address = '3xServerAddress'
        ..l2Amount = '0.15200000'
        ..serverFeeSats = 200000
        ..stage = FastWithdrawalStage.awaitingPayment;
      final paid = <String>[];
      Future<void> pay(String? txid) => http.runWithClient(
        () => fast.sendL2AndComplete(txid),
        () => MockClient((request) async {
          paid.add((jsonDecode(request.body) as Map<String, dynamic>)['txid'] as String);
          return http.Response(jsonEncode({'status': 'error', 'error': 'not seen yet'}), 200);
        }),
      );
      await pay('f' * 64);
      await open(tester, chain: thunderChain);
      await press(tester, 'Try Again');
      expect(find.text('Send 0.1520,0000 ECX'), findsNothing);
      expect(button('Finish Withdrawal'), findsNothing);
      expect(button('Start a New Withdrawal'), findsOneWidget);
      expect(tester.widget<EditableText>(find.byType(EditableText)).controller.text, 'f' * 64);
      await pay('e' * 64);
      expect(paid, ['f' * 64, 'e' * 64], reason: 'the user can correct the TXID');
      expect(fast.l2Txid, isNull);
      fast.reset();
      expect(fast.paidTxid, isNull);
    });

    testWidgets('coins that went out finish without their node and in another wallet', (tester) async {
      fast
        ..layer2Chain = 'Photon'
        ..walletId = 'another'
        ..withdrawalHash = 'hash'
        ..l2Address = 'server'
        ..l2Amount = '0.15200000'
        ..serverFeeSats = 200000
        ..l2Txid = 'f' * 64
        ..stage = FastWithdrawalStage.awaitingPayment;
      expect((fast.canAutoSend, fast.paysHere), (false, true));
      await open(tester, startFast: true);
      expect(enabled(tester, 'Finish Withdrawal'), isTrue);
      expect(find.textContaining('Select that wallet'), findsNothing);
      expect(button('I Sent the Coins'), findsNothing);
      expect(find.text('I Pay from Another Wallet'), findsNothing, reason: 'the coins went out');
      expect(find.text('L2 TXID'), findsOneWidget);
    });

    testWidgets('the homepage card does not send coins that the user sent', (tester) async {
      fast
        ..layer2Chain = 'Thunder'
        ..withdrawalHash = 'hash'
        ..l2Address = 'server'
        ..l2Amount = '0.15200000'
        ..serverFeeSats = 200000
        ..stage = FastWithdrawalStage.awaitingPayment;
      await pumpModern(tester, const SingleChildScrollView(child: FastWithdrawalTab()), size: const Size(900, 900));
      expect(find.text('Send & Complete Automatically'), findsOneWidget);
      fast
        ..reportedTxid = 'f' * 64
        ..retryPayment();
      await tester.pumpAndSettle();
      expect(find.text('Send & Complete Automatically'), findsNothing);
      expect(find.byWidgetPredicate((w) => w is SailButton && w.label == 'Complete Withdrawal'), findsOneWidget);
    });

    testWidgets('a pasted TXID comes back when the user opens Move again', (tester) async {
      fast
        ..layer2Chain = 'Thunder'
        ..withdrawalHash = 'hash'
        ..l2Address = '3xServerAddress'
        ..l2Amount = '0.15200000'
        ..serverFeeSats = 200000
        ..stage = FastWithdrawalStage.awaitingPayment;
      await open(tester, chain: thunderChain);
      await tester.tap(find.text('I Pay from Another Wallet'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'txid');
      await tester.pumpWidget(const SizedBox());
      await open(tester, chain: thunderChain);
      expect(tester.widget<EditableText>(find.byType(EditableText)).controller.text, 'txid');
      expect(enabled(tester, 'Send 0.1520,0000 ECX'), isFalse, reason: 'the user paid from another wallet');
      expect(enabled(tester, 'I Sent the Coins'), isTrue);
      await pumpModern(tester, const SingleChildScrollView(child: FastWithdrawalTab()), size: const Size(900, 900));
      final auto = find.byWidgetPredicate((w) => w is SailButton && w.label == 'Send & Complete Automatically');
      expect(tester.widget<SailButton>(auto).disabled, isTrue, reason: 'the homepage card shares the TXID');
      expect(find.text('txid'), findsOneWidget);
      fast.reset();
      expect(fast.userPaid, isFalse);
    });

    testWidgets('a TXID that the user types on another page stops the payment of the open panel', (tester) async {
      fast
        ..layer2Chain = 'Thunder'
        ..withdrawalHash = 'hash'
        ..l2Address = '3xServerAddress'
        ..l2Amount = '0.15200000'
        ..serverFeeSats = 200000
        ..stage = FastWithdrawalStage.awaitingPayment;
      await open(tester, chain: thunderChain);
      expect(enabled(tester, 'Send 0.1520,0000 ECX'), isTrue);
      fast.typedTxid.text = 'txid';
      await tester.pumpAndSettle();
      expect(enabled(tester, 'Send 0.1520,0000 ECX'), isFalse);
      expect(enabled(tester, 'I Sent the Coins'), isTrue);
    });

    testWidgets('an error of the homepage card stays out of the form', (tester) async {
      await fast.requestWithdrawal('');
      expect(fast.errorMessage, 'Amount must be greater than 0');
      await open(tester, chain: thunderChain, deposit: true);
      expect(find.text('Amount must be greater than 0'), findsNothing);
    });

    testWidgets('an open payment waits for its chain in the list of sidechains', (tester) async {
      fast
        ..layer2Chain = 'Thunder'
        ..withdrawalHash = 'hash'
        ..l2Amount = '0.15200000'
        ..serverFeeSats = 200000
        ..stage = FastWithdrawalStage.awaitingPayment;
      final sidechains = GetIt.I.get<SidechainProvider>() as _Sidechains;
      final overview = sidechains.sidechains[9];
      sidechains.sidechains[9] = null;
      final model = MoveModel();
      expect(model.chain, isNull, reason: 'another chain has another balance');
      expect((model.chainSats, model.fastBlocker), (null, null));
      sidechains.sidechains[9] = overview;
      sidechains.notifyListeners();
      expect(model.chain, thunderChain);
      await tester.pump(const Duration(seconds: 1));
      model.dispose();
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('an open payment comes back when the user opens Move again', (tester) async {
      fast
        ..layer2Chain = 'Thunder'
        ..withdrawalHash = 'hash'
        ..l2Address = '3xServerAddress'
        ..l2Amount = '0.15200000'
        ..serverFeeSats = 200000
        ..stage = FastWithdrawalStage.awaitingPayment;
      await open(tester, chain: thunderChain);
      expect(find.text('Send 0.1520,0000 ECX'), findsOneWidget);
      await press(tester, 'Cancel Withdrawal');
      expect(key('move_chain'), findsOneWidget);
      expect(find.descendant(of: key('move_chain'), matching: find.text('Thunder')), findsOneWidget);
      await tester.tap(key('move_fast'));
      await tester.pumpAndSettle();
      expect(key('move_server'), findsOneWidget);
    });

    testWidgets('a payment that another page asked for takes over the open form', (tester) async {
      await open(tester, chain: thunderChain, deposit: true);
      fast
        ..layer2Chain = 'BitNames'
        ..withdrawalHash = 'hash'
        ..l2Address = '3xServerAddress'
        ..l2Amount = '0.15200000'
        ..serverFeeSats = 200000
        ..stage = FastWithdrawalStage.awaitingPayment
        ..notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('Send 0.1520,0000 ECX'), findsOneWidget);
      expect(key('move_turn'), findsNothing);
      expect(fast.withdrawalHash, 'hash');
    });

    testWidgets('a chain that BitWindow cannot pay from takes the TXID of the payment', (tester) async {
      thunder.connected = false;
      fast
        ..withdrawalHash = 'hash'
        ..l2Address = '3xServerAddress'
        ..l2Amount = '0.15200000'
        ..serverFeeSats = 200000
        ..stage = FastWithdrawalStage.awaitingPayment;
      await open(tester, size: const Size(390, 844), phone: true);
      await modernShot('move-fast-manual');
      expect(
        find.descendant(of: find.widgetWithText(ModernSumRow, 'Amount'), matching: find.text('0.1520,0000 ECX')),
        findsOneWidget,
      );
      expect(enabled(tester, 'I Sent the Coins'), isFalse);
      await tester.enterText(find.byType(TextField), 'txid');
      await tester.pumpAndSettle();
      await http.runWithClient(
        () => press(tester, 'I Sent the Coins'),
        () => MockClient((_) async => http.Response(jsonEncode({'status': 'error', 'error': 'no such payment'}), 200)),
      );
      expect(find.textContaining('No such payment'), findsOneWidget);
      await modernShot('move-fast-error');
      await press(tester, 'Try Again');
      expect(fast.stage, FastWithdrawalStage.awaitingPayment, reason: 'the paid withdrawal stays');
      expect(thunder.sends, isEmpty);
    });

    testWidgets('the TXID field stays when the node comes back', (tester) async {
      thunder.connected = false;
      fast
        ..withdrawalHash = 'hash'
        ..l2Address = '3xServerAddress'
        ..l2Amount = '0.15200000'
        ..serverFeeSats = 200000
        ..stage = FastWithdrawalStage.awaitingPayment;
      await open(tester);
      thunder
        ..connected = true
        ..notifyListeners();
      fast.notifyListeners();
      await tester.pumpAndSettle();
      expect(button('I Sent the Coins'), findsOneWidget);
      expect(enabled(tester, 'Send 0.1520,0000 ECX'), isTrue);

      await tester.enterText(find.byType(TextField), 'txid');
      await tester.pumpAndSettle();
      expect(enabled(tester, 'I Sent the Coins'), isTrue);
      expect(enabled(tester, 'Send 0.1520,0000 ECX'), isFalse, reason: 'the coins went out from another wallet');
    });

    testWidgets('the close button of a finished withdrawal ends it', (tester) async {
      fast
        ..withdrawalHash = 'hash'
        ..l2Amount = '0.15200000'
        ..serverFeeSats = 200000
        ..stage = FastWithdrawalStage.done;
      await open(tester, chain: thunderChain, deposit: true);
      expect(find.text('Your Coins Are on the Way to eCash'), findsOneWidget);
      await tester.tap(key('modern_panel_close'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ModernLink));
      await tester.pumpAndSettle();
      expect(fast.stage, FastWithdrawalStage.idle);
      expect(button('Peg'), findsOneWidget);
    });

    testWidgets('the user can pay from another wallet, and sees whom the withdrawal pays', (tester) async {
      fast
        ..layer2Chain = 'Photon'
        ..walletId = testWallet.id
        ..withdrawalHash = 'hash'
        ..l2Address = '3xServerAddress'
        ..l2Amount = '0.15200000'
        ..serverFeeSats = 200000
        ..stage = FastWithdrawalStage.awaitingPayment;
      await open(tester);
      openWallet('w2');
      await tester.pumpAndSettle();
      expect(find.textContaining('This withdrawal pays ${testWallet.name}.'), findsOneWidget);

      openWallet('w1');
      fast
        ..layer2Chain = 'Thunder'
        ..notifyListeners();
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      await tester.tap(key('modern_panel_close'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ModernLink));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.text('I Pay from Another Wallet'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('a stopped chain still asks the server, for a payment from another wallet', (tester) async {
      await open(tester, chain: thunderChain);
      await tester.tap(key('move_fast'));
      await type(tester, '0.1');
      thunder.connected = false;
      final binaries = (GetIt.I.get<BinaryProvider>() as _BothRun)..stopped.add(Thunder().type);
      binaries.notifyListeners();
      await tester.pumpAndSettle();
      expect(enabled(tester, 'Peg'), isTrue);
      expect(button('Start Thunder'), findsOneWidget);
      await modernShot('move-fast-stopped');
    });

    testWidgets('does not send more than the balance, nor from another wallet', (tester) async {
      await http.runWithClient(() async {
        await open(tester, chain: thunderChain, startFast: true);
        await type(tester, '0.499');
        await press(tester, 'Peg');
      }, () => MockClient((_) async => ok(quote)));
      expect(fast.stage, FastWithdrawalStage.awaitingPayment);
      expect(
        find.text('Your balance does not pay the server fee too. You can move 0.4979,9000 ECX at most.'),
        findsOneWidget,
      );
      await modernShot('move-fast-over');

      openWallet('w2');
      await tester.pumpAndSettle();
      expect(
        find.text('This withdrawal pays ${testWallet.name}. Select that wallet to send the coins.'),
        findsOneWidget,
      );
      for (final send
          in tester.widgetList<ModernButton>(find.byType(ModernButton)).where((b) => b.label.startsWith('Send'))) {
        expect(send.onPressed, isNull);
      }
      expect(thunder.sends, isEmpty);
    });

    testWidgets('the homepage widget does not pay the withdrawal of another wallet', (tester) async {
      await http.runWithClient(
        () async {
          await fast.requestWithdrawal('0.1');
        },
        () => MockClient((_) async => ok(quote)),
      );
      await pumpModern(tester, const FastWithdrawalTab(), size: const Size(900, 900));
      expect(find.text('Send & Complete Automatically'), findsOneWidget);
      openWallet('w2');
      await tester.pump();
      expect(find.text('Send & Complete Automatically'), findsNothing);
      expect(find.textContaining('This withdrawal pays ${testWallet.name}'), findsOneWidget);
    });

    testWidgets('the homepage widget does not pay from the coins of another wallet', (tester) async {
      wallets.open(testWalletData('w5', 'Vault', device: 'trezor'));
      await http.runWithClient(
        () async {
          await fast.requestWithdrawal('0.1');
        },
        () => MockClient((_) async => ok(quote)),
      );
      await pumpModern(tester, const FastWithdrawalTab(), size: const Size(900, 900));
      expect(find.text('Send & Complete Automatically'), findsNothing);
      expect(find.textContaining('Vault has no seed on this computer'), findsOneWidget);
    });

    testWidgets('is not there for an unknown chain', (tester) async {
      await open(tester, chain: moveChainOf(77, 'Mystery'), startFast: true);
      expect(find.text('Not for Mystery'), findsOneWidget);
      expect(find.text('You cannot cancel a slow withdrawal.'), findsOneWidget);
    });
  });

  test('a chain the app does not know names its slot with a capital', () {
    expect(moveChainLabel(moveChainOf(77, 'Mystery')), 'Mystery · Slot 77');
    expect(moveChainLabel(moveChainOf(9, 'Thunder')), 'Thunder');
  });

  test('an unknown chain with the name of a known one is not fast', () {
    expect(MoveModel.servesFast(moveChainOf(9, 'Thunder')), isTrue);
    expect(MoveModel.servesFast(moveChainOf(77, 'Thunder')), isFalse);
  });

  test('an amount field takes the ways to write an amount, and nothing else', () {
    String typed(BitcoinUnit unit, String text) =>
        AmountInputFormatter(unit)
            .formatEditUpdate(const TextEditingValue(text: 'old'), TextEditingValue(text: text))
            .text;
    expect(typed(BitcoinUnit.btc, '0,01'), '0.01');
    expect(typed(BitcoinUnit.btc, ' 0.1500,0000 '), '0.15000000');
    expect(typed(BitcoinUnit.btc, 'bc1q'), 'old');
    expect(typed(BitcoinUnit.btc, '0.123456789'), 'old');
    expect(typed(BitcoinUnit.btc, '184467440738'), 'old');
    expect(typed(BitcoinUnit.sats, '15 000'), '15000');
    expect(typed(BitcoinUnit.sats, '1000.00'), 'old');
  });

  test('the amount keeps its value when the unit changes', () async {
    final amount = AmountController()..sats = 15000000;
    expect(amount.text.text, '0.15');
    await GetIt.I.get<SettingsProvider>().updateBitcoinUnit(BitcoinUnit.sats);
    expect((amount.sats, amount.text.text), (15000000, '15000000'));
    amount.dispose();
  });
}
