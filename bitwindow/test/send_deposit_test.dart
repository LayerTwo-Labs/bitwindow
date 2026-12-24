import 'dart:async';

import 'package:bitwindow/pages/wallet/wallet_send.dart';
import 'package:bitwindow/providers/address_book_provider.dart';
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/providers/coin_selection_provider.dart';
import 'package:bitwindow/providers/psbt_draft_provider.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/utils/coin_selection.dart';
import 'package:bitwindow/utils/deposit_address.dart';
import 'package:bitwindow/utils/deposit_fee.dart';
import 'package:bitwindow/utils/fee_estimation.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' hide CoinSelectionStrategy;
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'test_utils.dart';

final _thunder = Thunder();
final _address = formatDepositAddress('4Ty7mJq3Ldw8XWZ1nVuFgxe5KpRcH2aB', _thunder.slot);

class _SendViewModel extends SendPageViewModel {
  @override
  Future<void> init() async {}
}

class _Conf extends ChangeNotifier implements BitcoinConfProvider {
  @override
  BitcoinNetwork network = BitcoinNetwork.BITCOIN_NETWORK_REGTEST;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Balance extends ChangeNotifier implements BalanceProvider {
  @override
  double balance = 1.5;

  @override
  String? error;

  @override
  Future<void> fetch() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Transactions extends ChangeNotifier implements TransactionProvider {
  @override
  String? coinsError;

  @override
  List<UnspentOutput> utxos = [UnspentOutput(output: 'aa:0', valueSats: Int64(150000000), safe: true)];

  @override
  bool coinsRead = true;

  @override
  Future<void> fetch() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Coins extends ChangeNotifier implements CoinSelectionProvider {
  @override
  Set<String> frozenOutpoints = {};

  @override
  CoinSelectionStrategy strategy = CoinSelectionStrategy.largestFirst;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Drafts extends ChangeNotifier implements PsbtDraftProvider {
  @override
  Set<String> lockedOutpoints = {};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Settings extends ChangeNotifier implements SettingsProvider {
  @override
  BitcoinUnit bitcoinUnit = BitcoinUnit.btc;

  @override
  BitwindowSettings bitwindowSettings = BitwindowSettings(themeStyle: SailThemeStyle.bitwindowV2.id);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _AddressBook extends ChangeNotifier implements AddressBookProvider {
  @override
  Future<void> fetch() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WalletReader extends ChangeNotifier implements WalletReaderProvider {
  @override
  String? activeWalletId = 'qa-wallet';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Blockchain extends ChangeNotifier implements BlockchainProvider {
  @override
  List<Block> blocks = [Block(hash: 'tip-1')];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _OrchestratorWallet implements OrchestratorWalletRPC {
  int previews = 0;
  Future<double?> Function(int confTarget) estimate = (_) async => null;

  @override
  Future<double?> estimateFee(int confTarget, {String? walletId}) => estimate(confTarget);

  @override
  Future<wmpb.PreviewSendResponse> previewSend({
    required String walletId,
    required Map<String, int> destinations,
    double? feeRateSatPerVbyte,
    int? fixedFeeSats,
    bool subtractFeeFromAmount = false,
    String subtractFeeFromAddress = '',
    bool notificationOnly = false,
    List<UnspentOutput>? requiredInputs,
    wmpb.CoinOrder coinOrder = wmpb.CoinOrder.COIN_ORDER_UNSPECIFIED,
  }) async {
    previews++;
    return wmpb.PreviewSendResponse(feeSats: Int64(fixedFeeSats ?? 0));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator implements OrchestratorRPC {
  @override
  final _OrchestratorWallet wallet = _OrchestratorWallet();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DepositWallet implements WalletAPI {
  final deposits = <({String walletId, int slot, String destination, double amount, double fee})>[];
  Object? refusal;

  @override
  Future<String> createSidechainDeposit(
    String walletId,
    int slot,
    String destination,
    double amount,
    double fee,
  ) async {
    if (refusal case final error?) {
      throw error;
    }
    deposits.add((walletId: walletId, slot: slot, destination: destination, amount: amount, fee: fee));
    return 'txid-1';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Bitwindow extends ChangeNotifier implements BitwindowRPC {
  @override
  final _DepositWallet wallet = _DepositWallet();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sidechains extends ChangeNotifier implements SidechainProvider {
  int fetches = 0;

  @override
  Future<void> fetch() async => fetches++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Notifications extends ChangeNotifier implements NotificationProvider {
  final titles = <String>[];

  @override
  void add({
    required String title,
    required String content,
    required DialogType dialogType,
    List<NotificationLink> links = const [],
    Future<void> Function()? onPressed,
    NotificationStyle style = NotificationStyle.toast,
    String action = '',
    Map<String, String> data = const {},
    String? id,
  }) => titles.add(title);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('SendDeposit', () {
    test('reads the slot and the chain of a deposit address', () {
      final deposit = SendDeposit.parse(_address);

      expect(deposit.slot, _thunder.slot);
      expect(deposit.chainName, _thunder.name);
    });

    test('refuses a deposit address with a wrong checksum', () {
      final broken = '${_address.substring(0, _address.length - 1)}${_address.endsWith('0') ? '1' : '0'}';

      expect(() => SendDeposit.parse(broken), throwsA(isA<FormatException>()));
    });

    test('names a slot with no known chain by its number', () {
      expect(SendDeposit.parse(formatDepositAddress('abc', 200)).chainName, 'sidechain 200');
    });

    test('an L1 address is no deposit address', () {
      expect(SendDeposit.matches('bcrt1qvx7nwqp6cpqgl33m40fmk55zhh29e849f3uv69'), isFalse);
      expect(SendDeposit.matches(_address), isTrue);
    });
  });

  group('depositSats', () {
    test('puts the fee on top of the amount', () {
      expect(
        depositSats(amountSats: 25000000, feeSats: 226, subtractFee: false),
        (deposited: 25000000, chainGets: 25000000 - sidechainDepositFeeSats, total: 25000226),
      );
    });

    test('takes the fee out of the amount', () {
      expect(
        depositSats(amountSats: 25000000, feeSats: 226, subtractFee: true),
        (deposited: 24999774, chainGets: 24999774 - sidechainDepositFeeSats, total: 25000000),
      );
    });
  });

  group('send to a deposit address', () {
    late SendPageViewModel model;
    late _Orchestrator orchestrator;
    late _Bitwindow bitwindow;
    late _Sidechains sidechains;
    late _Notifications notifications;
    late _Settings settings;

    setUp(() async {
      await GetIt.I.reset();
      GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
      GetIt.I.registerSingleton<BalanceProvider>(_Balance());
      GetIt.I.registerSingleton<TransactionProvider>(_Transactions());
      GetIt.I.registerSingleton<CoinSelectionProvider>(_Coins());
      GetIt.I.registerSingleton<PsbtDraftProvider>(_Drafts());
      settings = _Settings();
      GetIt.I.registerSingleton<SettingsProvider>(settings);
      GetIt.I.registerSingleton<AddressBookProvider>(_AddressBook());
      GetIt.I.registerSingleton<WalletReaderProvider>(_WalletReader());
      orchestrator = _Orchestrator();
      GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
      bitwindow = _Bitwindow();
      GetIt.I.registerSingleton<BitwindowRPC>(bitwindow);
      GetIt.I.registerSingleton<BlockchainProvider>(_Blockchain());
      GetIt.I.registerSingleton<BitcoinConfProvider>(_Conf());
      sidechains = _Sidechains();
      GetIt.I.registerSingleton<SidechainProvider>(sidechains);
      notifications = _Notifications();
      GetIt.I.registerSingleton<NotificationProvider>(notifications);
      model = _SendViewModel()..selectedConfTarget = null;
      model.feeController.text = '0.00000226';
    });

    tearDown(() async {
      model.dispose();
      await GetIt.I.reset();
    });

    test('deposits the amount to the slot of the address, with the fee on top', () async {
      final warmPreviews = orchestrator.wallet.previews;
      model.recipients.single.addressController.text = _address;
      model.recipients.single.amountController.text = '0.25';

      expect(model.deposit?.slot, _thunder.slot);
      expect(model.depositAmounts?.total, 25000226);

      await model.depositNow();

      expect(bitwindow.wallet.deposits, [
        (walletId: 'qa-wallet', slot: _thunder.slot, destination: _address, amount: 0.25, fee: 0.00000226),
      ]);
      expect(orchestrator.wallet.previews, warmPreviews);
      expect(notifications.titles, ['Deposit sent to ${_thunder.name}']);
      expect(sidechains.fetches, 1);
      expect(model.recipients.single.address, isEmpty);
      expect(model.sendError, isNull);
    });

    test('takes the fee out of the amount when the box is clear', () async {
      model.recipients.single.addressController.text = _address;
      model.recipients.single.amountController.text = '0.25';
      model.recipients.single.subtractFee = true;

      await model.depositNow();

      expect(bitwindow.wallet.deposits.single.amount, 0.24999774);
    });

    test('waits for the estimate of a new fee target before it deposits', () async {
      final rate = Completer<double?>();
      orchestrator.wallet.estimate = (_) => rate.future;
      model.recipients.single.addressController.text = _address;
      model.recipients.single.amountController.text = '0.25';
      unawaited(model.selectFeeTarget(3));

      final deposit = model.depositNow();
      rate.complete(10);
      await deposit;

      expect(
        bitwindow.wallet.deposits.single.fee,
        satoshiToBTC(feeSatsForRate(satPerVByte: 10, txVBytes: depositTxVBytes)),
      );
    });

    test('MAX with every coin frozen shows why under the deposit button', () async {
      (GetIt.I<CoinSelectionProvider>() as _Coins).frozenOutpoints = {'aa:0'};
      model.recipients.single.addressController.text = _address;

      await model.onUseAvailableBalance(0);

      expect(model.depositShownError, isNotNull);
      expect(model.recipients.single.amountController.text, isEmpty);
    });

    test('a second press while the fee estimate runs deposits nothing more', () async {
      final rate = Completer<double?>();
      orchestrator.wallet.estimate = (_) => rate.future;
      model.recipients.single.addressController.text = _address;
      model.recipients.single.amountController.text = '0.25';
      unawaited(model.selectFeeTarget(3));

      final first = model.depositNow();
      final second = model.depositNow();
      rate.complete(10);
      await Future.wait([first, second]);

      expect(bitwindow.wallet.deposits, hasLength(1));
    });

    test('a wrong checksum shows an error and deposits nothing', () async {
      final broken = '${_address.substring(0, _address.length - 1)}${_address.endsWith('0') ? '1' : '0'}';
      model.recipients.single.addressController.text = broken;
      model.recipients.single.amountController.text = '0.25';

      expect(model.deposits, isTrue);
      expect(model.deposit, isNull);
      expect(model.depositError, 'Invalid sidechain deposit address');

      await model.depositNow();

      expect(model.sendError, 'Invalid sidechain deposit address');
      expect(bitwindow.wallet.deposits, isEmpty);
    });

    test('a deposit with another recipient deposits nothing', () async {
      model.recipients.single.addressController.text = _address;
      model.recipients.single.amountController.text = '0.25';
      model.addRecipient();

      await model.depositNow();

      expect(model.sendError, 'A deposit pays one sidechain. Remove the other recipients.');
      expect(bitwindow.wallet.deposits, isEmpty);
    });

    test('the classic look keeps a deposit address as an L1 recipient', () async {
      settings.bitwindowSettings = BitwindowSettings(themeStyle: SailThemeStyle.classic.id);
      model.recipients.single.addressController.text = _address;

      expect(model.deposits, isFalse);
      expect(model.deposit, isNull);
      expect(model.depositError, isNull);
    });

    test('a refused deposit shows the reason of the server, with no class name', () async {
      bitwindow.wallet.refusal = WalletException('slot 9 holds no active sidechain');
      model.recipients.single.addressController.text = _address;
      model.recipients.single.amountController.text = '0.25';

      await model.depositNow();

      expect(model.depositShownError, 'Could not create deposit: slot 9 holds no active sidechain');
    });

    test('a deposit above the balance deposits nothing', () async {
      model.recipients.single.addressController.text = _address;
      model.recipients.single.amountController.text = '1.5';

      await model.depositNow();

      expect(model.sendError, 'The amount and the fee are more than the available balance');
      expect(bitwindow.wallet.deposits, isEmpty);
    });

    test('a deposit while the balance read fails shows the failure and deposits nothing', () async {
      const down = 'Bitcoin Core does not answer. Make sure it runs, then try again.';
      (GetIt.I<BalanceProvider>() as _Balance)
        ..balance = 100
        ..error = down;
      model.recipients.single.addressController.text = _address;
      model.recipients.single.amountController.text = '1.5';

      await model.depositNow();

      expect(model.sendError, down);
      expect(bitwindow.wallet.deposits, isEmpty);
    });
  });

  group('deposit wording', () {
    testWidgets('the title names the chain in the chain colour', (tester) async {
      await tester.pumpSailPage(DepositTitle(deposit: SendDeposit.parse(_address)));

      expect(find.text('Deposit to'), findsOneWidget);
      final name = tester.widget<Text>(find.text(_thunder.name));
      expect(name.style?.color, chainColor(_thunder.type));
    });

    testWidgets('the summary says deposit', (tester) async {
      await tester.pumpSailPage(
        SizedBox(
          width: 380,
          child: SendSummaryPanel(
            total: '0.2500,0226 BTC',
            totalOtherUnit: '25 000 226 sats',
            details: const [],
            creating: false,
            sendsNow: true,
            deposits: true,
            onCreate: () async {},
            onCancel: () {},
            onClear: () async {},
            onAirgap: null,
            deviceType: null,
            onDevice: () async {},
            showGraph: false,
            onToggleGraph: () {},
          ),
        ),
      );

      expect(find.text('You deposit'), findsOneWidget);
      expect(find.byWidgetPredicate((w) => w is SailButton && w.label == 'Deposit'), findsOneWidget);
    });

    testWidgets('a running deposit offers no Cancel', (tester) async {
      await tester.pumpSailPage(
        SizedBox(
          width: 380,
          child: SendSummaryPanel(
            total: '0.2500,0226 BTC',
            totalOtherUnit: '25 000 226 sats',
            details: const [],
            creating: true,
            sendsNow: true,
            deposits: true,
            onCreate: () async {},
            onCancel: () {},
            onClear: () async {},
            onAirgap: null,
            deviceType: null,
            onDevice: () async {},
            showGraph: false,
            onToggleGraph: () {},
          ),
        ),
      );

      expect(find.byWidgetPredicate((w) => w is SailButton && w.label == 'Cancel'), findsNothing);
    });
  });
}
