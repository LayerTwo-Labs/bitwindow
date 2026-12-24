import 'dart:async';
import 'dart:io';

import 'package:bitwindow/pages/sidechains/make_deposit_tab.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:flutter/services.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' show ListSidechainDepositsResponse_SidechainDeposit;
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;
import 'package:sidechain_core/mocks/mocks.dart';

import 'mocks/api_mock.dart';
import 'test_utils.dart';

class _RecordingWalletAPI extends MockWalletAPI {
  final deposits = <(String, int, String, double, double)>[];

  @override
  Future<String> createSidechainDeposit(
    String walletId,
    int slot,
    String destination,
    double amount,
    double fee,
  ) async {
    deposits.add((walletId, slot, destination, amount, fee));
    return 'f00dtxid';
  }
}

class _RecordingAPI extends MockAPI {
  final _RecordingWalletAPI _wallet = _RecordingWalletAPI();

  @override
  _RecordingWalletAPI get wallet => _wallet;

  _RecordingAPI() : super(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD);
}

class _Transactions extends ChangeNotifier implements TransactionProvider {
  @override
  Future<void> fetch() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SlowThunderRPC extends MockThunderRPC {
  final Completer<String> address = Completer<String>();
  Completer<String>? next;

  _SlowThunderRPC() {
    setConnected(true);
  }

  @override
  Future<String> getDepositAddress() => next?.future ?? address.future;
}

class _BalanceWallet implements OrchestratorWalletRPC {
  final Map<String, int> sats;

  _BalanceWallet(this.sats);

  @override
  Stream<wmpb.WatchBalanceResponse> watchBalance({String walletId = ''}) =>
      (StreamController<wmpb.WatchBalanceResponse>()..add(
            wmpb.WatchBalanceResponse(
              walletId: walletId,
              balance: wmpb.GetBalanceResponse(confirmedSats: sats[walletId]!.toDouble()),
            ),
          ))
          .stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOrchestrator implements OrchestratorRPC {
  @override
  final OrchestratorWalletRPC wallet;

  _FakeOrchestrator(this.wallet);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

WalletData _wallet(String id, {String name = 'Enforcer', bool watchOnly = false}) => WalletData(
  version: 1,
  master: MasterWallet(mnemonic: '', seedHex: '', masterKey: '', chainCode: ''),
  l1: L1Wallet(mnemonic: ''),
  sidechains: const [],
  id: id,
  name: name,
  gradient: WalletGradient.fromWalletId(id),
  createdAt: DateTime(2026),
  walletType: BinaryType.BINARY_TYPE_ENFORCER,
  isWatchOnly: watchOnly,
);

class _Sidechains extends ChangeNotifier implements SidechainProvider {
  @override
  List<SidechainOverview?> sidechains = List.filled(256, null);

  @override
  Future<void> fetch() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Finder _depositButton() => find.byWidgetPredicate((widget) => widget is SailButton && widget.label == 'Deposit');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late WalletReaderProvider walletReader;
  late Map<String, int> balanceSats;
  late _Sidechains sidechains;

  setUp(() async {
    await GetIt.I.reset();
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
    balanceSats = {'enforcer-1': 50000000};
    GetIt.I.registerSingleton<OrchestratorRPC>(_FakeOrchestrator(_BalanceWallet(balanceSats)));
    walletReader = WalletReaderProvider(Directory.systemTemp);
    walletReader.wallets = [_wallet('enforcer-1')];
    walletReader.activeWalletId = 'enforcer-1';
    GetIt.I.registerSingleton<WalletReaderProvider>(walletReader);
    // No sidechain binary, so the modal reaches no RPC and prefills nothing.
    // ignore: invalid_use_of_visible_for_testing_member
    GetIt.I.registerSingleton<BinaryProvider>(BinaryProvider.test(appDir: Directory.systemTemp, binaries: []));
    sidechains = _Sidechains();
    GetIt.I.registerSingleton<SidechainProvider>(sidechains);
  });

  tearDown(() async {
    await GetIt.I.reset();
  });

  Future<void> pumpModal(WidgetTester tester) async {
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await tester.pumpSailPage(const DepositModal(slot: 9, sidechainName: 'Thunder'));
    await tester.pump();
  }

  testWidgets('on a phone each deposit field takes its own line', (tester) async {
    await loadBundledFonts();
    SailStyleValues.phoneLayoutOverride = true;
    addTearDown(() => SailStyleValues.phoneLayoutOverride = null);
    await pumpModal(tester);
    await tester.usePhoneSize();
    await tester.pump();

    expect(tester.takeException(), isNull);
    final amount = tester.getRect(find.text('Deposit Amount'));
    final from = tester.getRect(find.text('From Wallet'));
    final fee = tester.getRect(find.text('Fee'));
    final target = tester.getRect(find.text('Fee target'));
    expect(from.top, greaterThan(amount.bottom));
    expect(from.left, amount.left);
    expect(target.top, greaterThan(fee.bottom));
    expect(target.left, fee.left);
  });

  testWidgets('the dialog lists the recent deposits to the slot under the Deposit button', (tester) async {
    sidechains.sidechains[9] = SidechainOverview(
      ListSidechainsResponse_Sidechain(title: 'Thunder', slot: 9),
      [
        ListSidechainDepositsResponse_SidechainDeposit(
          txid: 'abcdef0123456789',
          amount: Int64(100000),
          confirmations: 3,
        ),
      ],
      [],
    );
    await tester.binding.setSurfaceSize(const Size(1440, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpModal(tester);

    final title = find.text('Your Recent Deposits');
    expect(title, findsOneWidget);
    expect(tester.getRect(title).top, greaterThan(tester.getRect(_depositButton()).bottom));
    expect(find.text('abcdef0123..'), findsOneWidget);
    expect(
      find.text('We have no way of knowing when, or if, your deposit will show up on the sidechain.'),
      findsOneWidget,
    );
  });

  testWidgets('a stopped sidechain leaves the address field open for a paste', (tester) async {
    await pumpModal(tester);

    final field = tester.widget<SailTextField>(find.byType(SailTextField).first);
    expect(field.readOnly, isFalse);
    expect(field.controller.text, isEmpty);
    expect(tester.widget<SailButton>(_depositButton()).disabled, isTrue);
  });

  testWidgets('a stopped sidechain shows the message with no exception prefix', (tester) async {
    await pumpModal(tester);

    expect(find.text('Thunder is not running. Paste a deposit address.'), findsOneWidget);
    expect(find.textContaining('Exception'), findsNothing);
  });

  testWidgets('the deposit button shows in a 1200x600 window', (tester) async {
    await pumpModal(tester);
    await tester.binding.setSurfaceSize(const Size(1200, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pump();

    expect(tester.getRect(_depositButton()).bottom, lessThanOrEqualTo(600 - SailStyleValues.padding25));
  });

  testWidgets('a paste during the address read survives the answer', (tester) async {
    final rpc = _SlowThunderRPC();
    GetIt.I.registerSingleton<ThunderRPC>(rpc);
    await GetIt.I.unregister<BinaryProvider>();
    // ignore: invalid_use_of_visible_for_testing_member
    GetIt.I.registerSingleton<BinaryProvider>(BinaryProvider.test(appDir: Directory.systemTemp, binaries: [Thunder()]));

    await pumpModal(tester);
    await tester.enterText(find.byType(SailTextField).first, 's9_pastedaddress_abc123');
    rpc.address.complete('s9_fetchedaddress_def456');
    await tester.pump();

    final field = tester.widget<SailTextField>(find.byType(SailTextField).first);
    expect(field.controller.text, 's9_pastedaddress_abc123');
  });

  testWidgets('a paste during a manual address read survives the answer', (tester) async {
    final rpc = _SlowThunderRPC();
    GetIt.I.registerSingleton<ThunderRPC>(rpc);
    await GetIt.I.unregister<BinaryProvider>();
    // ignore: invalid_use_of_visible_for_testing_member
    GetIt.I.registerSingleton<BinaryProvider>(BinaryProvider.test(appDir: Directory.systemTemp, binaries: [Thunder()]));

    await pumpModal(tester);
    rpc.address.complete('s9_firstaddress_111111');
    await tester.pump();
    expect(tester.widget<SailTextField>(find.byType(SailTextField).first).controller.text, 's9_firstaddress_111111');

    rpc.next = Completer<String>();
    await tester.tap(find.byWidgetPredicate((w) => w is SailButton && w.icon == SailSVGAsset.iconRestart));
    await tester.pump();
    await tester.enterText(find.byType(SailTextField).first, 's9_pastedaddress_abc123');
    rpc.next!.complete('s9_secondaddress_222222');
    await tester.pump();

    final field = tester.widget<SailTextField>(find.byType(SailTextField).first);
    expect(field.controller.text, 's9_pastedaddress_abc123');
  });

  testWidgets('a pasted address with an amount arms the deposit button', (tester) async {
    await pumpModal(tester);

    await tester.enterText(find.byType(SailTextField).first, 's9_pastedaddress_abc123');
    await tester.enterText(find.widgetWithText(NumericField, 'Deposit Amount').first, '0.25');
    await tester.pump();

    expect(tester.widget<SailButton>(_depositButton()).disabled, isFalse);
  });

  testWidgets('a pasted error text never reaches the deposit call', (tester) async {
    await pumpModal(tester);

    await tester.enterText(
      find.byType(SailTextField).first,
      'Exception: Solana is not running. Paste a deposit address.',
    );
    await tester.enterText(find.widgetWithText(NumericField, 'Deposit Amount').first, '0.005');
    await tester.enterText(find.widgetWithText(NumericField, 'Fee').first, '0.0001');
    await tester.pump();
    await tester.ensureVisible(_depositButton());
    await tester.tap(_depositButton());
    await tester.pump();

    expect(find.byType(SailInlineError), findsOneWidget);
    expect(find.textContaining('Invalid deposit address'), findsOneWidget);
  });

  Finder maxButton() => find.byWidgetPredicate((widget) => widget is SailButton && widget.label == 'MAX');
  Finder amountField() => find.widgetWithText(NumericField, 'Deposit Amount').first;
  Finder feeField() => find.widgetWithText(NumericField, 'Fee').first;
  String amountText(WidgetTester tester) => tester.widget<NumericField>(amountField()).controller!.text;

  Future<void> useMax(WidgetTester tester) async {
    await tester.tap(maxButton());
    await tester.pump();
  }

  testWidgets('MAX fills the available balance minus the fee', (tester) async {
    await pumpModal(tester);

    expect(find.text('Available'), findsOneWidget);
    expect(find.text(GetIt.I<FormatterProvider>().formatSats(50000000)), findsOneWidget);

    await tester.enterText(feeField(), '0.0001');
    await useMax(tester);

    expect(amountText(tester), '0.49990000');
  });

  testWidgets('an amount above the balance turns off the deposit button and says why', (tester) async {
    await pumpModal(tester);
    final over = find.byKey(const ValueKey('deposit_over_balance'));

    await tester.enterText(find.byType(SailTextField).first, 's9_pastedaddress_abc123');
    await tester.enterText(feeField(), '0.0001');
    await tester.enterText(amountField(), '0.4999');
    await tester.pump();
    expect(over, findsNothing);
    expect(tester.widget<SailButton>(_depositButton()).disabled, isFalse);

    await tester.enterText(amountField(), '0.49991');
    await tester.pump();
    expect(over, findsOneWidget);
    expect(tester.widget<SailButton>(_depositButton()).disabled, isTrue);

    await useMax(tester);
    expect(over, findsNothing);
    expect(tester.widget<SailButton>(_depositButton()).disabled, isFalse);
  });

  testWidgets('MAX waits for a fee', (tester) async {
    await pumpModal(tester);

    await tester.enterText(feeField(), '');
    await tester.pump();

    expect(tester.widget<SailButton>(maxButton()).disabled, isTrue);
  });

  testWidgets('MAX is off when the fee takes the whole balance', (tester) async {
    balanceSats['enforcer-1'] = 10000;
    await pumpModal(tester);

    await tester.enterText(feeField(), '0.0001');
    await tester.pump();

    expect(tester.widget<SailButton>(maxButton()).disabled, isTrue);
  });

  testWidgets('a MAX amount follows a fee change', (tester) async {
    await pumpModal(tester);

    await tester.enterText(feeField(), '0.0001');
    await useMax(tester);
    await tester.enterText(feeField(), '0.0002');
    await tester.pump();

    expect(amountText(tester), '0.49980000');
  });

  testWidgets('a typed amount stops the MAX follow', (tester) async {
    await pumpModal(tester);

    await tester.enterText(feeField(), '0.0001');
    await useMax(tester);
    await tester.enterText(amountField(), '0.1');
    await tester.enterText(feeField(), '0.0002');
    await tester.pump();

    expect(amountText(tester), '0.1');
  });

  testWidgets('a MAX amount follows a switch of the active wallet', (tester) async {
    walletReader.wallets = [_wallet('enforcer-1'), _wallet('core-1', name: 'Savings')];
    balanceSats['core-1'] = 20000000;
    await pumpModal(tester);

    await tester.enterText(feeField(), '0.0001');
    await useMax(tester);
    walletReader.activeWalletId = 'core-1';
    // ignore: invalid_use_of_protected_member
    walletReader.notifyListeners();
    await tester.pump();

    expect(amountText(tester), '0.19990000');
  });

  testWidgets('a funding wallet other than the active one shows its own balance', (tester) async {
    walletReader.wallets = [_wallet('enforcer-1'), _wallet('core-1', name: 'Savings')];
    balanceSats['core-1'] = 20000000;
    await pumpModal(tester);

    await tester.tap(find.byType(SailDropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Savings').last);
    await tester.pumpAndSettle();

    final formatter = GetIt.I<FormatterProvider>();
    expect(find.text(formatter.formatSats(20000000)), findsOneWidget);
    expect(find.text(formatter.formatSats(50000000)), findsNothing);
  });

  group('the deposit form', () {
    late _RecordingAPI api;

    setUp(() {
      api = _RecordingAPI();
      GetIt.I.registerSingleton<BitwindowRPC>(api);
      GetIt.I.registerSingleton<TransactionProvider>(_Transactions());
    });

    Future<void> pumpForm(WidgetTester tester) async {
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      await tester.binding.setSurfaceSize(const Size(1200, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpSailPage(
        const SingleChildScrollView(child: DepositForm(slot: 9, name: 'Thunder')),
      );
      await tester.pump();
    }

    Finder address() => find.byType(SailTextField).first;
    String addressText(WidgetTester tester) => tester.widget<SailTextField>(address()).controller.text;

    Future<void> deposit(WidgetTester tester, {required String to, required String amount}) async {
      await tester.enterText(address(), to);
      await tester.enterText(find.widgetWithText(NumericField, 'Deposit Amount').first, amount);
      await tester.enterText(find.widgetWithText(NumericField, 'Fee').first, '0.0001');
      await tester.pump();
      await tester.tap(_depositButton());
      await tester.pump();
      await tester.pump();
    }

    testWidgets('the hint shows the deposit address form of the slot', (tester) async {
      await pumpForm(tester);

      expect(find.text('s9_xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx_xxxxxx'), findsOneWidget);
      expect(find.text('An address you own on the sidechain you are depositing to:'), findsOneWidget);
    });

    testWidgets('Paste fills the address from the clipboard and Clear empties it', (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') {
          return {'text': ' s9_pasted_abcdef '};
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await pumpForm(tester);

      await tester.tap(find.widgetWithText(SailButton, 'Paste'));
      await tester.pump();
      expect(addressText(tester), 's9_pasted_abcdef');

      await tester.tap(find.widgetWithText(SailButton, 'Clear'));
      await tester.pump();
      expect(addressText(tester), isEmpty);
    });

    testWidgets('an address of another slot is refused before the deposit call', (tester) async {
      await pumpForm(tester);
      await deposit(tester, to: formatDepositAddress('bc1qother', 2), amount: '0.25');

      expect(find.text('This address is for sidechain 2, not Thunder (slot 9)'), findsOneWidget);
      expect(api.wallet.deposits, isEmpty);
    });

    testWidgets('a mistyped checksum is refused', (tester) async {
      await pumpForm(tester);
      await deposit(tester, to: 's9_bc1qmine_000000', amount: '0.25');

      expect(find.text('Invalid sidechain deposit address'), findsOneWidget);
      expect(api.wallet.deposits, isEmpty);
    });

    testWidgets('a dust amount is refused', (tester) async {
      await pumpForm(tester);
      await deposit(tester, to: formatDepositAddress('bc1qmine', 9), amount: '0.00001');

      expect(find.text('Deposit must be more than 0.00001 BTC, and not dust after that sidechain fee'), findsOneWidget);
      expect(api.wallet.deposits, isEmpty);
    });

    testWidgets('a deposit pays the slot, clears the amount and keeps the address', (tester) async {
      await pumpForm(tester);
      final to = formatDepositAddress('bc1qmine', 9);
      await deposit(tester, to: to, amount: '0.25');
      await tester.pumpAndSettle(const Duration(seconds: 5));

      expect(api.wallet.deposits, [('enforcer-1', 9, to, 0.25, 0.0001)]);
      expect(find.byType(SailInlineError), findsNothing);
      expect(
        tester.widget<NumericField>(find.widgetWithText(NumericField, 'Deposit Amount').first).controller!.text,
        '',
      );
      expect(addressText(tester), to);
    });

    testWidgets('the recent deposits say when the sidechain can see them', (tester) async {
      sidechains.sidechains[9] = SidechainOverview(
        ListSidechainsResponse_Sidechain(title: 'Thunder', slot: 9),
        [
          ListSidechainDepositsResponse_SidechainDeposit(txid: 'aaaa000000', amount: Int64(1000), confirmations: 1),
          ListSidechainDepositsResponse_SidechainDeposit(txid: 'bbbb000000', amount: Int64(1000), confirmations: 2),
          ListSidechainDepositsResponse_SidechainDeposit(txid: 'cccc000000', amount: Int64(1000), dropped: true),
        ],
        [],
      );
      await pumpForm(tester);

      for (final header in ['Txid', 'Amount', 'Fee', 'Conf', 'Visible on sidechain?']) {
        expect(
          find.descendant(of: find.byKey(const ValueKey('recent_deposits')), matching: find.text(header)),
          findsOneWidget,
          reason: header,
        );
      }
      expect(find.text('Not yet. Waiting for confirmations.'), findsOneWidget);
      expect(find.text('Ready for sidechain processing'), findsOneWidget);
      expect(find.text('Dropped — deposit again'), findsOneWidget);
    });

    testWidgets('the ? next to the footer explains when a deposit shows up', (tester) async {
      await pumpForm(tester);
      await tester.tap(find.byKey(const ValueKey('deposit_help')));
      await tester.pumpAndSettle();

      expect(find.text('When does a deposit show up?'), findsOneWidget);
    });
  });

  group('depositFieldsError', () {
    final address = formatDepositAddress('bc1qmine', 9);
    String? check({String? to, String amount = '0.5', String fee = '0.0001'}) =>
        depositFieldsError(address: to ?? address, amount: amount, fee: fee, slot: 9, name: 'Thunder');

    test('passes good fields', () => expect(check(), isNull));

    test('asks for an address', () => expect(check(to: ''), 'Enter a deposit address'));

    test('refuses a character outside the address set', () {
      expect(check(to: 's9_bc1q-mine'), 'Invalid deposit address, use only letters, digits and _ (80 characters max)');
    });

    test('refuses a remainder that is dust after the sidechain fee', () {
      const dust = 'Deposit must be more than 0.00001 BTC, and not dust after that sidechain fee';
      expect(check(amount: '0.0000101'), dust);
      expect(check(amount: '0.00001545'), dust);
      expect(check(amount: '0.00001546'), isNull);
    });

    test('asks for a fee above zero', () {
      expect(check(fee: '0'), 'Fee must be greater than 0');
      expect(check(fee: ''), 'Fee must be greater than 0');
    });
  });
}
