import 'dart:async';

import 'package:bitwindow/pages/wallet/wallet_send.dart';
import 'package:bitwindow/providers/address_book_provider.dart';
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/providers/coin_selection_provider.dart';
import 'package:bitwindow/providers/fork_provider.dart';
import 'package:bitwindow/providers/psbt_draft_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/signing/psbt_signer.dart';
import 'package:bitwindow/utils/coin_selection.dart';
import 'package:bitwindow/utils/fee_estimation.dart';
import 'package:bitwindow/widgets/grouped_address.dart';
import 'package:bitwindow/widgets/tx_flow_diagram.dart';
import 'package:connectrpc/connect.dart' show Code, ConnectException;
import 'package:fixnum/fixnum.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' as pb show CoinSelectionStrategy;
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' hide CoinSelectionStrategy;
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;
import 'package:sidechain_core/gen/walletpsbt/v1/walletpsbt.pb.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

import 'test_utils.dart';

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
  double balance = 0;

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
  List<UnspentOutput> utxos = [];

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
  Future<void> refresh() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Drafts extends ChangeNotifier implements PsbtDraftProvider {
  @override
  Set<String> lockedOutpoints = {};

  @override
  int generation = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Settings extends ChangeNotifier implements SettingsProvider {
  @override
  BitcoinUnit bitcoinUnit = BitcoinUnit.btc;

  @override
  BitwindowSettings bitwindowSettings = BitwindowSettings();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _AddressBook extends ChangeNotifier implements AddressBookProvider {
  @override
  Future<void> fetch() async {}

  @override
  List<AddressBookEntry> get sendEntries => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WalletReader extends ChangeNotifier implements WalletReaderProvider {
  @override
  String? activeWalletId = 'qa-wallet';

  @override
  WalletData? activeWallet;

  void select(String walletId) {
    activeWalletId = walletId;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Wallet implements OrchestratorWalletRPC {
  Map<String, int>? psbtDestinations;
  bool? psbtSubtractFee;
  String? psbtFeePayer;
  wmpb.CoinOrder? psbtCoinOrder;
  double? psbtFeeRate;
  double? estimate;
  int? psbtFixedFee;
  List<String> psbtInputs = const [];
  final previewRates = <double>[];
  final previewFixedFees = <int>[];

  /// The preview of a send with a typed fee. Null fails it.
  wmpb.PreviewSendResponse? Function(int fixedFeeSats) fixedFeePreview = (fixedFeeSats) =>
      wmpb.PreviewSendResponse(feeSats: Int64(fixedFeeSats));

  Object? estimateError = Exception('chain source down');
  Object? broadcastError;
  final broadcasts = <String>[];

  @override
  Future<String> combinePsbt({required List<String> psbtsBase64}) async => psbtsBase64.last;

  @override
  Future<String> finalizePsbt({required String psbtBase64}) async => 'raw-$psbtBase64';

  @override
  Future<String> broadcastTransaction({required String walletId, required String txHex}) async {
    if (broadcastError case final error?) {
      throw error;
    }
    broadcasts.add(txHex);
    return 'txid-1';
  }

  final estimateWallets = <String?>[];

  @override
  Future<double?> estimateFee(int confTarget, {String? walletId}) async {
    estimateWallets.add(walletId);
    if (estimateError case final error?) {
      throw error;
    }
    return estimate;
  }

  @override
  Future<String> createPsbt({
    required String walletId,
    required Map<String, int> destinations,
    double? feeRateSatPerVbyte,
    int? fixedFeeSats,
    bool subtractFeeFromAmount = false,
    String subtractFeeFromAddress = '',
    String? opReturnMessage,
    String? opReturnHex,
    List<UnspentOutput>? requiredInputs,
    bool allowReplay = false,
    wmpb.CoinOrder coinOrder = wmpb.CoinOrder.COIN_ORDER_UNSPECIFIED,
  }) async {
    psbtDestinations = destinations;
    psbtSubtractFee = subtractFeeFromAmount;
    psbtFeePayer = subtractFeeFromAddress;
    psbtCoinOrder = coinOrder;
    psbtFeeRate = feeRateSatPerVbyte;
    psbtFixedFee = fixedFeeSats;
    psbtInputs = [for (final u in requiredInputs ?? const <UnspentOutput>[]) u.output];
    return 'unsigned';
  }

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
    if (fixedFeeSats != null) {
      previewFixedFees.add(fixedFeeSats);
      return fixedFeePreview(fixedFeeSats) ?? (throw Exception('insufficient funds'));
    }
    if (estimate != null) {
      previewRates.add(feeRateSatPerVbyte!);
      return wmpb.PreviewSendResponse(feeSats: Int64((feeRateSatPerVbyte * 141).ceil()), vsizeVbytes: Int64(141));
    }
    expect(notificationOnly, isTrue);
    expect(feeRateSatPerVbyte, 0);
    return wmpb.PreviewSendResponse(notificationFeeSats: Int64(520));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Signer implements PsbtSigner {
  bool cancel = false;
  String? error;

  /// The PSBT of the last sign.
  String? unsigned;

  /// What the user does while the signer waits.
  VoidCallback? meanwhile;

  @override
  Future<String> signPsbt(String unsignedPsbtBase64, BuildContext context) async {
    unsigned = unsignedPsbtBase64;
    meanwhile?.call();
    if (cancel) {
      throw const PsbtSigningCancelled();
    }
    if (error case final error?) {
      throw Exception(error);
    }
    return 'signed';
  }
}

class _Fork extends ChangeNotifier implements ForkProvider {
  @override
  bool replayProtectionAvailable = false;

  @override
  Set<String> get claimOutpoints => const {};

  @override
  bool get claimsLoaded => true;

  @override
  Set<String> get replayedTxids => const {};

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

class _Blockchain extends ChangeNotifier implements BlockchainProvider {
  @override
  List<Block> blocks = [Block(hash: 'tip-1')];

  void mine(String hash) {
    blocks = [Block(hash: hash), ...blocks];
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator implements OrchestratorRPC {
  @override
  final _Wallet wallet = _Wallet();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StrategyWallet implements WalletAPI {
  Object? saveError;
  pb.CoinSelectionStrategy? saved;

  @override
  Future<void> setCoinSelectionStrategy(pb.CoinSelectionStrategy strategy) async {
    if (saveError case final error?) {
      throw error;
    }
    saved = strategy;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Bitwindow extends ChangeNotifier implements BitwindowRPC {
  @override
  final _StrategyWallet wallet = _StrategyWallet();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('SendPageViewModel', () {
    late _Balance balance;
    late _Transactions transactions;
    late _Coins coins;
    late _Drafts drafts;
    late SendPageViewModel model;
    late _Orchestrator orchestrator;
    late _Bitwindow bitwindow;
    late _Blockchain blockchain;

    UnspentOutput coin(String output, int sats, {bool safe = true}) =>
        UnspentOutput(output: output, valueSats: Int64(sats), safe: safe);

    setUp(() async {
      await GetIt.I.reset();
      balance = _Balance()..balance = 0.0015;
      transactions = _Transactions()..utxos = [coin('aa:0', 100000), coin('bb:0', 50000)];
      coins = _Coins();
      drafts = _Drafts();
      GetIt.I.registerSingleton<BalanceProvider>(balance);
      GetIt.I.registerSingleton<TransactionProvider>(transactions);
      GetIt.I.registerSingleton<CoinSelectionProvider>(coins);
      GetIt.I.registerSingleton<PsbtDraftProvider>(drafts);
      GetIt.I.registerSingleton<SettingsProvider>(_Settings());
      GetIt.I.registerSingleton<AddressBookProvider>(_AddressBook());
      GetIt.I.registerSingleton<WalletReaderProvider>(_WalletReader());
      orchestrator = _Orchestrator();
      GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
      bitwindow = _Bitwindow();
      GetIt.I.registerSingleton<BitwindowRPC>(bitwindow);
      blockchain = _Blockchain();
      GetIt.I.registerSingleton<BlockchainProvider>(blockchain);
      GetIt.I.registerSingleton<BitcoinConfProvider>(_Conf());
      model = _SendViewModel()..selectedConfTarget = null;
    });

    /// The PSBT that Sign externally gives the signer, or null when the build stops.
    Future<String?> buildForSigner(WidgetTester tester) async {
      if (!GetIt.I.isRegistered<ForkProvider>()) {
        GetIt.I.registerSingleton<ForkProvider>(_Fork());
      }
      final signer = _Signer()..cancel = true;
      await model.signExternally(tester.element(find.byType(SizedBox).first), signer);
      return signer.unsigned;
    }

    testWidgets('a payment request pasted in the address field pays its address and amount', (tester) async {
      const address = 'bcrt1qvx7nwqp6cpqgl33m40fmk55zhh29e849f3uv69';
      model.recipients.single.addressController.text = 'bitcoin:$address?amount=0.00054321&label=Rent';
      model.feeController.text = '0.00010000';
      await tester.pumpWidget(const SizedBox());

      expect(model.recipients.single.addressController.text, address);
      expect(model.recipients.single.amountController.text, '0.00054321');
      final psbt = await buildForSigner(tester);

      expect(psbt, 'unsigned');
      expect(orchestrator.wallet.psbtDestinations, {address: 54321});
    });

    testWidgets('a payment request of another network shows a field error and builds nothing', (tester) async {
      const request = 'bitcoin:tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx?amount=0.001';
      model.recipients.single.addressController.text = request;
      model.recipients.single.amountController.text = '0.001';
      await tester.pumpWidget(const SizedBox());

      expect(model.recipients.single.addressController.text, request);
      expect(
        model.recipients.single.requestError,
        'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx is not a Regtest address',
      );
      expect(model.hasSend, isFalse);
      expect(await buildForSigner(tester), isNull);
      expect(orchestrator.wallet.psbtDestinations, isNull);
    });

    for (final (name, typed, error) in [
      (
        'an address of another network',
        'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx',
        'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx is not a Regtest address',
      ),
      ('a text that is no address', 'hello', 'Invalid address'),
      ('a text with an underscore in the classic look', 'bad_address', 'Invalid address'),
    ]) {
      testWidgets('$name shows a field error, and prices and builds nothing', (tester) async {
        model.recipients.single.addressController.text = typed;
        model.recipients.single.amountController.text = '0.001';
        model.feeController.text = '0.00001000';
        await tester.pumpSailPage(
          ViewModelBuilder<SendPageViewModel>.nonReactive(
            viewModelBuilder: () => model,
            disposeViewModel: false,
            builder: (context, model, child) => const PayToCard(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(error), findsOneWidget);
        expect(model.hasSend, isFalse);
        expect(orchestrator.wallet.previewFixedFees, isEmpty);

        expect(await buildForSigner(tester), isNull);
        expect(model.sendError, error);
        expect(orchestrator.wallet.psbtDestinations, isNull);
      });
    }

    testWidgets('an address in the form shown is no field error', (tester) async {
      model.recipients.single.addressController.text = displayAddress('bcrt1qvx7nwqp6cpqgl33m40fmk55zhh29e849f3uv69');
      model.recipients.single.amountController.text = '0.001';
      model.feeController.text = '0.00001000';
      await tester.pumpWidget(const SizedBox());

      expect(model.addressErrorOf(model.recipients.single), isNull);
      expect(await buildForSigner(tester), 'unsigned');
      expect(orchestrator.wallet.psbtDestinations, {'bcrt1qvx7nwqp6cpqgl33m40fmk55zhh29e849f3uv69': 100000});
    });

    tearDown(() async {
      model.dispose();
      await GetIt.I.reset();
    });

    group('an external signer', () {
      const address = 'bcrt1qvx7nwqp6cpqgl33m40fmk55zhh29e849f3uv69';
      late _Signer signer;
      late _Notifications notifications;

      setUp(() {
        signer = _Signer();
        notifications = _Notifications();
        GetIt.I.registerSingleton<ForkProvider>(_Fork());
        GetIt.I.registerSingleton<NotificationProvider>(notifications);
        model.recipients.single.addressController.text = address;
        model.recipients.single.amountController.text = '0.3';
        model.feeController.text = '0.00001000';
      });

      testWidgets('clears the form after its broadcast, so a second press pays nothing', (tester) async {
        await tester.pumpWidget(const SizedBox());

        await model.signExternally(tester.element(find.byType(SizedBox)), signer);

        expect(orchestrator.wallet.broadcasts, ['raw-signed']);
        expect(notifications.titles, ['Transaction Broadcast']);
        expect(model.recipients.single.address, isEmpty);
        expect(model.recipients.single.amountController.text, isEmpty);
        expect(model.hasSend, isFalse);
        expect(model.sendError, isNull);
      });

      testWidgets('that fails after the user closed the page says so in a notification', (tester) async {
        await tester.pumpWidget(const SizedBox());
        signer
          ..error = 'the device refused'
          ..meanwhile = model.dispose;

        await model.signExternally(tester.element(find.byType(SizedBox)), signer);

        expect(notifications.titles, ['Failed to broadcast']);
        model = _SendViewModel()..selectedConfTarget = null;
      });

      testWidgets('the receipt shows what the signer signed, not a later edit', (tester) async {
        signer.meanwhile = () {
          model.recipients.single.addressController.text = 'later';
          model.recipients.single.amountController.text = '9';
        };
        await tester.pumpWidget(const SizedBox());

        await model.signExternally(tester.element(find.byType(SizedBox)), signer);

        expect((model.sent!.address, model.sent!.sats), (address, 30000000));
      });

      testWidgets('keeps the form and shows why when the broadcast fails', (tester) async {
        orchestrator.wallet.broadcastError = Exception('mempool full');
        await tester.pumpWidget(const SizedBox());

        await model.signExternally(tester.element(find.byType(SizedBox)), signer);

        expect(orchestrator.wallet.broadcasts, isEmpty);
        expect(model.recipients.single.address, address);
        expect(model.recipients.single.amountController.text, '0.3');
        expect(model.sendError, 'Failed to broadcast: Exception: mempool full');
      });

      testWidgets('keeps the form when the user closes the signer', (tester) async {
        signer.cancel = true;
        await tester.pumpWidget(const SizedBox());

        await model.signExternally(tester.element(find.byType(SizedBox)), signer);

        expect(orchestrator.wallet.broadcasts, isEmpty);
        expect(model.recipients.single.address, address);
        expect(model.sendError, isNull);
      });
    });

    testWidgets('PSBT creation accepts a recipient address with a newline', (tester) async {
      const address = 'bcrt1qvx7nwqp6cpqgl33m40fmk55zhh29e849f3uv69';
      model.recipients.single.addressController.text = '$address\n';
      model.recipients.single.amountController.text = '0.00013';
      model.addRecipient();
      model.recipients.last.addressController.text = address;
      model.recipients.last.amountController.text = '0.00002';
      model.feeController.text = '0.00010000';
      await tester.pumpWidget(const SizedBox());

      final psbt = await buildForSigner(tester);

      expect(psbt, 'unsigned');
      expect(orchestrator.wallet.psbtDestinations, {address: 15000});
    });

    testWidgets('PSBT creation selects the coins in the strategy order', (tester) async {
      coins.strategy = CoinSelectionStrategy.smallestFirst;
      model.recipients.single.addressController.text = 'bcrt1qvx7nwqp6cpqgl33m40fmk55zhh29e849f3uv69';
      model.recipients.single.amountController.text = '0.00013';
      model.feeController.text = '0.00010000';
      await tester.pumpWidget(const SizedBox());

      await buildForSigner(tester);

      expect(orchestrator.wallet.psbtCoinOrder, wmpb.CoinOrder.COIN_ORDER_SMALLEST_FIRST);
    });

    testWidgets('a fractional estimate prices and builds at its exact rate', (tester) async {
      orchestrator.wallet
        ..estimateError = null
        ..estimate = 2.501;
      model.recipients.single.addressController.text = 'bcrt1qvx7nwqp6cpqgl33m40fmk55zhh29e849f3uv69';
      model.recipients.single.amountController.text = '0.00013';
      await tester.pumpWidget(const SizedBox());

      await model.selectFeeTarget(1);
      await tester.pump();
      await buildForSigner(tester);

      expect(orchestrator.wallet.previewRates, [2.501]);
      expect(model.feeSats, 353);
      expect(orchestrator.wallet.psbtFeeRate, 2.501);
    });

    group('a fee target', () {
      const address = 'bcrt1qvx7nwqp6cpqgl33m40fmk55zhh29e849f3uv69';

      testWidgets('keeps the target and sends nothing after a failed estimate', (tester) async {
        await model.selectFeeTarget(1);
        model.recipients.single.addressController.text = address;
        model.recipients.single.amountController.text = '0.00013';
        await tester.pumpWidget(const SizedBox());
        model.recipients.single.amountController.text = '0.00014';
        await tester.pump();

        expect(model.selectedConfTarget, 1);
        expect(model.feeFailed, isTrue);
        expect(model.shownError, startsWith('Could not estimate the fee for next block: '));

        final psbt = await buildForSigner(tester);

        expect(psbt, isNull);
        expect(orchestrator.wallet.psbtDestinations, isNull);
        expect(orchestrator.wallet.previewFixedFees, isEmpty);
      });

      testWidgets('shows the reason of a failed estimate with no RPC code', (tester) async {
        orchestrator.wallet.estimateError = ConnectException(
          Code.unavailable,
          'Bitcoin Core does not answer. Make sure it runs, then try again.',
        );

        await model.selectFeeTarget(1);

        expect(
          model.shownError,
          'Could not estimate the fee for next block: Bitcoin Core does not answer. Make sure it runs, then try again.',
        );
      });

      testWidgets('asks the backend of the active wallet, and asks again after a wallet switch', (tester) async {
        final reader = GetIt.I<WalletReaderProvider>() as _WalletReader;
        orchestrator.wallet
          ..estimateError = null
          ..estimate = 3;
        await model.selectFeeTarget(1);

        expect(orchestrator.wallet.estimateWallets, ['qa-wallet']);
        expect(model.estimatedSatPerVByte, 3);

        orchestrator.wallet.estimate = 2.5;
        reader.select('core-wallet');
        await tester.pump();

        expect(orchestrator.wallet.estimateWallets, ['qa-wallet', 'core-wallet']);
        expect(model.selectedConfTarget, 1);
        expect(model.estimatedSatPerVByte, 2.5);
      });

      testWidgets('no estimate of the wallet backend keeps the target and sends nothing', (tester) async {
        orchestrator.wallet.estimateError = null;
        await model.selectFeeTarget(3);
        model.recipients.single.addressController.text = address;
        model.recipients.single.amountController.text = '0.00013';
        await tester.pumpWidget(const SizedBox());

        expect(model.selectedConfTarget, 3);
        expect(model.feeFailed, isTrue);
        expect(model.shownError, 'No fee estimate for 3 blocks yet. Select Custom to type the fee.');

        final psbt = await buildForSigner(tester);

        expect(psbt, isNull);
        expect(orchestrator.wallet.psbtDestinations, isNull);
        expect(orchestrator.wallet.previewFixedFees, isEmpty);
      });

      testWidgets('estimates again on a new block', (tester) async {
        await model.selectFeeTarget(3);
        model.recipients.single.addressController.text = address;
        model.recipients.single.amountController.text = '0.00013';
        await tester.pumpWidget(const SizedBox());

        orchestrator.wallet
          ..estimateError = null
          ..estimate = 2.5;
        blockchain.mine('tip-2');
        await tester.pump();

        expect(model.selectedConfTarget, 3);
        expect(model.estimatedSatPerVByte, 2.5);
        expect(model.feeFailed, isFalse);
        expect(model.shownError, isNull);

        orchestrator.wallet.estimate = 4;
        blockchain.mine('tip-3');
        await tester.pump();
        await buildForSigner(tester);

        expect(orchestrator.wallet.psbtFeeRate, 4);
      });

      testWidgets('a new block keeps the target that the user picks', (tester) async {
        orchestrator.wallet
          ..estimateError = null
          ..estimate = 2.5;
        model.selectedConfTarget = 1;
        final picked = model.selectFeeTarget(6);
        blockchain.mine('tip-2');
        await picked;
        await tester.pump();

        expect(model.selectedConfTarget, 6);
      });

      testWidgets('the first tip retries a failed estimate', (tester) async {
        blockchain.blocks = [];
        final opened = _SendViewModel();
        addTearDown(opened.dispose);
        await opened.selectFeeTarget(1);
        expect(opened.feeFailed, isTrue);

        orchestrator.wallet
          ..estimateError = null
          ..estimate = 2.5;
        blockchain.mine('tip-1');
        await tester.pump();

        expect(opened.feeFailed, isFalse);
        expect(opened.estimatedSatPerVByte, 2.5);
      });

      testWidgets('a typed fee ignores a new block', (tester) async {
        orchestrator.wallet
          ..estimateError = null
          ..estimate = 2.5;
        blockchain.mine('tip-2');
        await tester.pump();

        expect(model.customFee, isTrue);
        expect(model.estimatedSatPerVByte, isNull);
      });
    });

    group('a typed fee', () {
      const address = 'bcrt1qvx7nwqp6cpqgl33m40fmk55zhh29e849f3uv69';
      wmpb.UnspentOutput input() => wmpb.UnspentOutput(txid: 'aa', vout: 0, amountSats: Int64(100000));

      void fill(String amount) {
        model.recipients.single.addressController.text = address;
        model.recipients.single.amountController.text = amount;
        model.feeController.text = '0.00001000';
      }

      testWidgets('shows the fee with the change below dust', (tester) async {
        orchestrator.wallet.fixedFeePreview = (fee) => wmpb.PreviewSendResponse(
          feeSats: Int64(fee + 300),
          inputs: [input()],
          outputs: [wmpb.PreviewSendOutput(address: address, amountSats: Int64(98700))],
        );
        fill('0.00098700');
        await tester.pump();

        expect(model.paidFeeSats, 1300);
        expect(model.totalSats, 100000);
        expect(model.feeController.text, '0.00001000');
        expect(model.graphSpends.map((l) => l.sats), [100000]);
        expect(model.graphCreates.map((l) => (l.kind, l.sats)), [(FlowKind.payment, 98700), (FlowKind.fee, 1300)]);
      });

      testWidgets('builds with the coins of its preview', (tester) async {
        orchestrator.wallet.fixedFeePreview = (fee) => wmpb.PreviewSendResponse(
          feeSats: Int64(fee),
          inputs: [input()],
          outputs: [
            wmpb.PreviewSendOutput(address: address, amountSats: Int64(13000)),
            wmpb.PreviewSendOutput(amountSats: Int64(86000), isChange: true),
          ],
        );
        fill('0.00013000');
        await tester.pumpWidget(const SizedBox());
        await buildForSigner(tester);

        expect(orchestrator.wallet.psbtFixedFee, 1000);
        expect(orchestrator.wallet.psbtInputs, ['aa:0']);
      });

      testWidgets('shows no cost when its preview fails', (tester) async {
        orchestrator.wallet.fixedFeePreview = (_) => null;
        fill('9.00000000');
        await tester.pump(feePreviewErrorDelay * 2);

        expect(model.feeFailed, isTrue);
        expect(model.shownError, contains('insufficient funds'));
      });

      testWidgets('drops its failure when the coin it lacked confirms', (tester) async {
        transactions.utxos = [coin('cc:0', 100000000, safe: false)];
        orchestrator.wallet.fixedFeePreview = (fee) =>
            transactions.utxos.single.safe ? wmpb.PreviewSendResponse(feeSats: Int64(fee)) : null;
        fill('0.50000000');
        await tester.pump(feePreviewErrorDelay * 2);
        expect(model.shownError, contains('insufficient funds'));

        transactions
          ..utxos = [coin('cc:0', 100000000)]
          ..notifyListeners();
        await tester.pump();

        expect(model.feeFailed, isFalse);
        expect(model.shownError, isNull);
        expect(model.totalSats, 50001000);
      });

      testWidgets('prices the form again once a failed wallet read works again', (tester) async {
        const down = 'Bitcoin Core does not answer. Make sure it runs, then try again.';
        orchestrator.wallet.fixedFeePreview = (fee) =>
            transactions.coinsError == null ? wmpb.PreviewSendResponse(feeSats: Int64(fee)) : null;
        fill('0.00013000');
        await tester.pump();
        expect(model.totalSats, 14000);

        transactions
          ..coinsError = down
          ..notifyListeners();
        model.recipients.single.amountController.text = '0.00020000';
        await tester.pump(feePreviewErrorDelay * 2);
        expect(model.shownError, contains('insufficient funds'));

        transactions
          ..coinsError = null
          ..notifyListeners();
        await tester.pump();

        expect(model.feeFailed, isFalse);
        expect(model.shownError, isNull);
        expect(model.totalSats, 21000);
      });

      testWidgets('shows no balance after the send while the balance read fails', (tester) async {
        fill('0.00013000');
        await tester.pump();
        expect(balanceAfterSats(model.balanceSats, model.totalSats), 136000);

        balance
          ..error = 'Bitcoin Core does not answer. Make sure it runs, then try again.'
          ..notifyListeners();

        expect(model.balanceSats, isNull);
        expect(balanceAfterSats(model.balanceSats, model.totalSats), isNull);
      });

      testWidgets('shows no failure of another wallet', (tester) async {
        final reader = GetIt.I<WalletReaderProvider>() as _WalletReader;
        orchestrator.wallet.fixedFeePreview = (fee) =>
            reader.activeWalletId == 'qa-wallet' ? null : wmpb.PreviewSendResponse(feeSats: Int64(fee));
        fill('0.00013000');
        await tester.pump(feePreviewErrorDelay * 2);
        expect(model.shownError, contains('insufficient funds'));

        reader.select('core-wallet');
        await tester.pump();

        expect(model.feeFailed, isFalse);
        expect(model.shownError, isNull);
      });

      testWidgets('drops the error of a send in another wallet', (tester) async {
        final reader = GetIt.I<WalletReaderProvider>() as _WalletReader;
        model.setSendError('Could not create the transaction: wallet is locked');

        reader.select('core-wallet');
        await tester.pump();

        expect(model.shownError, isNull);
      });

      testWidgets('counts the BIP47 notification', (tester) async {
        orchestrator.wallet.fixedFeePreview = (fee) =>
            wmpb.PreviewSendResponse(feeSats: Int64(fee), notificationFeeSats: Int64(520), feeIsEstimate: true);
        fill('0.00013000');
        await tester.pump();

        expect(model.feeIsEstimate, isTrue);
        expect(model.notificationCostSats, 1066);
        expect(model.totalSats, 13000 + 1000 + 1066);

        final own = UnspentOutput(output: 'own:0', valueSats: Int64(100000));
        model.selectedUtxos = [own];
        orchestrator.wallet.fixedFeePreview = (fee) => wmpb.PreviewSendResponse(
          feeSats: Int64(fee),
          notificationInput: wmpb.UnspentOutput(txid: 'other', vout: 1, amountSats: Int64(2000)),
        );
        model.notifyListeners();
        await tester.pump();
        expect(model.addsCoins, isTrue, reason: 'the notification spends a coin that the user did not select');
      });

      testWidgets('a fee that changes during the replay question stops the send', (tester) async {
        GetIt.I.registerSingleton<ForkProvider>(_Fork()..replayProtectionAvailable = true);
        (GetIt.I<TransactionProvider>() as _Transactions).coinsRead = false;
        await tester.pumpSailPage(const SizedBox(key: ValueKey('page')));
        orchestrator.wallet.fixedFeePreview = (fee) => wmpb.PreviewSendResponse(feeSats: Int64(fee + 300));
        fill('0.00013000');
        final send = model.sendNow(tester.element(find.byKey(const ValueKey('page'))));
        await tester.pumpAndSettle();
        expect(model.paidFeeSats, 1300, reason: 'the preview came under the question');
        await tester.tap(find.text('Enable Replay Protection'));
        await tester.pumpAndSettle();
        await send;
        expect(model.sendError, startsWith('The fee changed.'));
        expect(model.sent, isNull);
      });

      testWidgets('a wallet that changes during the replay question builds no transaction', (tester) async {
        GetIt.I.registerSingleton<ForkProvider>(_Fork()..replayProtectionAvailable = true);
        (GetIt.I<TransactionProvider>() as _Transactions).coinsRead = false;
        await tester.pumpSailPage(const SizedBox(key: ValueKey('page')));
        fill('0.00013000');
        await tester.pumpAndSettle();
        final create = model.createTransaction(tester.element(find.byKey(const ValueKey('page'))));
        await tester.pumpAndSettle();
        (GetIt.I<WalletReaderProvider>() as _WalletReader).select('core-wallet');
        await tester.tap(find.text('Enable Replay Protection'));
        await tester.pumpAndSettle();
        await create;
        expect(orchestrator.wallet.psbtDestinations, isNull);
        expect(model.sendError, contains('wallet'));
      });

      testWidgets('a send with an unseen cost stops until the user sees it', (tester) async {
        fill('0.00013000');
        await tester.pump();
        orchestrator.wallet.fixedFeePreview = (fee) => wmpb.PreviewSendResponse(feeSats: Int64(fee + 300));
        await tester.pumpWidget(const SizedBox());
        model.recipients.single.amountController.text = '0.00014000';

        expect(await buildForSigner(tester), isNull);
        expect(model.sendError, startsWith('The fee changed.'));
        expect(await buildForSigner(tester), 'unsigned');
      });

      testWidgets('asks for a preview of each fee one time', (tester) async {
        fill('0.00013000');
        await tester.pump();
        final asked = orchestrator.wallet.previewFixedFees.length;
        model.notifyListeners();
        await tester.pump();
        expect(orchestrator.wallet.previewFixedFees, hasLength(asked));

        model.feeController.text = '0.00002000';
        await tester.pump();
        expect(orchestrator.wallet.previewFixedFees.last, 2000);
      });
    });

    test('a strategy save shows its failure', () async {
      bitwindow.wallet.saveError = Exception('bitwindowd is down');

      await model.setCoinSelectionStrategy(CoinSelectionStrategy.random);

      expect(model.sendError, contains('bitwindowd is down'));
    });

    test('a strategy save stores the strategy', () async {
      await model.setCoinSelectionStrategy(CoinSelectionStrategy.random);

      expect(bitwindow.wallet.saved, pb.CoinSelectionStrategy.COIN_SELECTION_STRATEGY_RANDOM);
      expect(model.sendError, isNull);
    });

    test('MAX keeps the BIP47 notification cost with a fixed fee', () async {
      model.recipients.single.addressController.text = 'PM8TJTLJbPRGxSbc8EJi42Wrr6QbNSaSSVJ5Y3E4pbCYiTHUskHg13935Ubb7q8tx9GVbh2UuRnBc3WSyJHhUrw8KhprKnn9eDznYGieTzFcwQRya4GA';
      model.feeController.text = '0.00001000';

      await model.onUseAvailableBalance(0);

      expect(model.recipients.single.amountController.text, '0.00148934');
      expect(model.recipients.single.subtractFee, isTrue);
    });

    test('MAX stays when the unit changes during its preview', () async {
      final settings = GetIt.I<SettingsProvider>() as _Settings;
      final recipient = model.recipients.single;
      recipient.addressController.text = 'PM8TJTLJbPRGxSbc8EJi42Wrr6QbNSaSSVJ5Y3E4pbCYiTHUskHg13935Ubb7q8tx9GVbh2UuRnBc3WSyJHhUrw8KhprKnn9eDznYGieTzFcwQRya4GA';
      recipient.amountController.text = '0.00010000';
      model.feeController.text = '0.00001000';
      final max = model.onUseAvailableBalance(0);
      settings
        ..bitcoinUnit = BitcoinUnit.sats
        ..notifyListeners();
      await max;

      expect(recipient.amountController.text, '148934');
      expect(recipient.subtractFee, isTrue);
    });

    test('MAX does not land on an address that came during its preview', () async {
      (GetIt.I<SettingsProvider>() as _Settings).bitwindowSettings = BitwindowSettings(
        themeStyle: SailThemeStyle.bitwindowV2.id,
      );
      final recipient = model.recipients.single;
      recipient.addressController.text = 'PM8TJTLJbPRGxSbc8EJi42Wrr6QbNSaSSVJ5Y3E4pbCYiTHUskHg13935Ubb7q8tx9GVbh2UuRnBc3WSyJHhUrw8KhprKnn9eDznYGieTzFcwQRya4GA';
      final max = model.onUseAvailableBalance(0);
      recipient.addressController.text = 'bcrt1qvx7nwqp6cpqgl33m40fmk55zhh29e849f3uv69';
      recipient.amountController.text = '0.00010000';
      await max;

      expect(recipient.amountController.text, '0.00010000');
      expect(recipient.subtractFee, isFalse);
    });

    testWidgets('MAX to one of many recipients takes the fee from that recipient', (tester) async {
      const first = 'bcrt1qvx7nwqp6cpqgl33m40fmk55zhh29e849f3uv69';
      const second = 'bcrt1qes7qr6phulr0tgmhjkjmvqyz0hqnfrj5pdwyxd';
      model.recipients.single.addressController.text = first;
      model.recipients.single.amountController.text = '0.00010009';
      model.addRecipient();
      final recipient = model.recipients.last;
      recipient.addressController.text = second;

      await model.onUseAvailableBalance(1);
      expect(recipient.amountController.text, '0.00139991');

      model.feeController.text = '0.00002211';
      expect(recipient.amountController.text, '0.00139991');
      expect(model.totalSats, 150000);

      await tester.pumpWidget(const SizedBox());
      final psbt = await buildForSigner(tester);
      expect(psbt, 'unsigned');
      expect(orchestrator.wallet.psbtDestinations, {first: 10009, second: 139991});
      expect(orchestrator.wallet.psbtSubtractFee, isTrue);
      expect(orchestrator.wallet.psbtFeePayer, second);
    });

    test('MAX to one of many counts an unconfirmed coin', () async {
      balance.balance = 0.001;
      model.recipients.single.addressController.text = 'bcrt1qvx7nwqp6cpqgl33m40fmk55zhh29e849f3uv69';
      model.recipients.single.amountController.text = '0.00010000';
      model.addRecipient();
      model.recipients.last.addressController.text = 'bcrt1qes7qr6phulr0tgmhjkjmvqyz0hqnfrj5pdwyxd';

      await model.onUseAvailableBalance(1);

      expect(model.recipients.last.amountController.text, '0.00140000');
    });

    test('MAX to one recipient counts an unconfirmed coin that the send can spend', () async {
      balance.balance = 0.001;

      await model.onUseAvailableBalance(0);

      expect(model.recipients.single.amountController.text, '0.00150000');
    });

    test('MAX leaves out a coin that the send cannot spend', () async {
      transactions.utxos = [...transactions.utxos, coin('cc:0', 30000, safe: false)];
      balance.balance = 0.0015;
      model.recipients.single.addressController.text = 'bcrt1qvx7nwqp6cpqgl33m40fmk55zhh29e849f3uv69';
      model.recipients.single.amountController.text = '0.00010000';
      model.addRecipient();
      model.recipients.last.addressController.text = 'bcrt1qes7qr6phulr0tgmhjkjmvqyz0hqnfrj5pdwyxd';

      await model.onUseAvailableBalance(1);

      expect(model.recipients.last.amountController.text, '0.00140000');
    });

    test('a unit change keeps the MAX fee payer', () async {
      model.recipients.single.addressController.text = 'bcrt1qvx7nwqp6cpqgl33m40fmk55zhh29e849f3uv69';
      model.recipients.single.amountController.text = '0.00010009';
      model.addRecipient();
      model.recipients.last.addressController.text = 'bcrt1qes7qr6phulr0tgmhjkjmvqyz0hqnfrj5pdwyxd';
      await model.onUseAvailableBalance(1);

      final settings = GetIt.I<SettingsProvider>() as _Settings;
      settings.bitcoinUnit = BitcoinUnit.sats;
      settings.notifyListeners();

      expect(model.recipients.last.amountController.text, '139991');
      expect(model.recipients.last.subtractFee, isTrue);
      expect(model.totalSats, 150000);
    });

    testWidgets('A manual amount edit puts the fee back on top', (tester) async {
      model.recipients.single.amountController.text = '0.00010009';
      model.addRecipient();
      model.recipients.last.addressController.text = 'bcrt1qes7qr6phulr0tgmhjkjmvqyz0hqnfrj5pdwyxd';
      await model.onUseAvailableBalance(1);

      model.recipients.last.amountController.text = '0.00030000';
      model.feeController.text = '0.00002211';

      expect(model.recipients.last.subtractFee, isFalse);
      expect(model.totalSats, 42220);
    });

    test('MAX excludes a frozen coin', () async {
      coins.frozenOutpoints = {'bb:0'};

      await model.onUseAvailableBalance(0);

      expect(model.recipients.single.amountController.text, '0.00100000');
      expect(model.recipients.single.subtractFee, isTrue);
    });

    test('MAX excludes a coin held by a draft', () async {
      drafts.lockedOutpoints = {'bb:0'};

      await model.onUseAvailableBalance(0);

      expect(model.recipients.single.amountController.text, '0.00100000');
    });

    test('MAX says why it fills nothing when saved transactions and frozen coins hold every coin', () async {
      coins.frozenOutpoints = {'aa:0'};
      drafts.lockedOutpoints = {'bb:0'};

      await model.onUseAvailableBalance(0);

      expect(model.recipients.single.amountController.text, isEmpty);
      expect(model.shownError, everyCoinHeldError);
    });

    test('MAX says why it fills nothing in a wallet with no coins', () async {
      transactions.utxos = [];

      await model.onUseAvailableBalance(0);

      expect(model.recipients.single.amountController.text, isEmpty);
      expect(model.shownError, noCoinsError);
    });

    test('MAX says why it fills nothing before the coins are read', () async {
      transactions
        ..utxos = []
        ..coinsRead = false;

      await model.onUseAvailableBalance(0);

      expect(model.recipients.single.amountController.text, isEmpty);
      expect(model.shownError, coinsNotReadError);
    });

    test('MAX fills nothing from old coins while the coin read fails', () async {
      const down = 'Bitcoin Core does not answer. Make sure it runs, then try again.';
      transactions.coinsError = down;

      await model.onUseAvailableBalance(0);

      expect(model.recipients.single.amountController.text, isEmpty);
      expect(model.shownError, down);

      transactions
        ..coinsError = null
        ..notifyListeners();

      expect(model.shownError, isNull);
    });

    test('MAX says why it fills nothing when only unconfirmed coins of other wallets are free', () async {
      transactions.utxos = [coin('cc:0', 100000000, safe: false)];

      await model.onUseAvailableBalance(0);

      expect(model.recipients.single.amountController.text, isEmpty);
      expect(model.shownError, unconfirmedCoinsError);
    });

    test('MAX drops its reason once the coins change', () async {
      transactions.utxos = [coin('cc:0', 100000000, safe: false)];
      await model.onUseAvailableBalance(0);
      expect(model.shownError, unconfirmedCoinsError);

      transactions
        ..utxos = [coin('cc:0', 100000000)]
        ..notifyListeners();

      expect(model.shownError, isNull);
    });

    test('MAX drops its reason once the recipient that took every coin goes', () async {
      model.recipients.single.addressController.text = 'bcrt1qvx7nwqp6cpqgl33m40fmk55zhh29e849f3uv69';
      model.recipients.single.amountController.text = '0.00150000';
      model.addRecipient();
      model.recipients.last.addressController.text = 'bcrt1qes7qr6phulr0tgmhjkjmvqyz0hqnfrj5pdwyxd';
      await model.onUseAvailableBalance(1);
      expect(model.shownError, othersTakeAllError);

      model.removeRecipient(0);

      expect(model.shownError, isNull);
    });

    test('MAX drops its reason once the coins are read', () async {
      transactions
        ..utxos = []
        ..coinsRead = false;
      await model.onUseAvailableBalance(0);
      expect(model.shownError, coinsNotReadError);

      transactions
        ..utxos = [coin('aa:0', 100000)]
        ..coinsRead = true
        ..notifyListeners();

      expect(model.shownError, isNull);
    });

    test('MAX says why it fills nothing when the other recipients take every coin', () async {
      model.recipients.single.addressController.text = 'bcrt1qvx7nwqp6cpqgl33m40fmk55zhh29e849f3uv69';
      model.recipients.single.amountController.text = '0.00150000';
      model.addRecipient();
      model.recipients.last.addressController.text = 'bcrt1qes7qr6phulr0tgmhjkjmvqyz0hqnfrj5pdwyxd';

      await model.onUseAvailableBalance(1);

      expect(model.recipients.last.amountController.text, isEmpty);
      expect(model.recipients.last.subtractFee, isFalse);
      expect(model.shownError, othersTakeAllError);
    });

    test('MAX counts a coin held by both records once', () async {
      coins.frozenOutpoints = {'bb:0'};
      drafts.lockedOutpoints = {'bb:0'};

      await model.onUseAvailableBalance(0);

      expect(model.recipients.single.amountController.text, '0.00100000');
    });

    test('MAX uses the selected coins', () async {
      coins.frozenOutpoints = {'bb:0'};
      model.selectedUtxos = [transactions.utxos.first];

      await model.onUseAvailableBalance(0);

      expect(model.recipients.single.amountController.text, '0.00100000');
    });

    test('MAX fills the amount when the coin list refreshes during the fee read', () async {
      model.recipients.single.addressController.text = 'PM8TJTLJbPRGxSbc8EJi42Wrr6QbNSaSSVJ5Y3E4pbCYiTHUskHg13935Ubb7q8tx9GVbh2UuRnBc3WSyJHhUrw8KhprKnn9eDznYGieTzFcwQRya4GA';
      model.feeController.text = '0.00001000';

      final done = model.onUseAvailableBalance(0);
      transactions.notifyListeners();
      await done;

      expect(model.recipients.single.amountController.text, isNotEmpty);
    });

    test('a new block keeps the picked coins', () {
      model.onSelectionChanged([transactions.utxos.first]);

      transactions.utxos = [coin('aa:0', 100000)..confirmations = 7, coin('bb:0', 50000)..confirmations = 7];
      transactions.notifyListeners();

      expect(model.selectedUtxos, [transactions.utxos.first]);
    });

    test('a spent coin leaves the picked coins', () {
      model.onSelectionChanged(transactions.utxos);

      transactions.utxos = [coin('bb:0', 50000)..confirmations = 1];
      transactions.notifyListeners();

      expect(model.selectedUtxos, transactions.utxos);
    });

    test('a pick from an older coin list selects the coin the wallet holds', () {
      final older = coin('aa:0', 100000);
      transactions.utxos = [coin('aa:0', 100000)..confirmations = 3, coin('bb:0', 50000)];

      model.onSelectionChanged([older]);

      expect(model.selectedUtxos, [transactions.utxos.first]);
    });
  });

  group('buildSignAndSave', () {
    late List<String> saved;
    late List<String> discarded;
    late bool canceled;

    setUp(() {
      saved = [];
      discarded = [];
      canceled = false;
    });

    Future<PsbtDraft> save(String psbt) async {
      saved.add(psbt);
      return PsbtDraft(id: 'draft-${saved.length}', psbtBase64: psbt);
    }

    Future<void> discard(String id) async => discarded.add(id);

    test('signs the PSBT before the save', () async {
      final draft = await buildSignAndSave(
        build: () async => 'unsigned',
        sign: (psbt) async => '$psbt+signed',
        save: save,
        discard: discard,
        canceled: () => canceled,
      );

      expect(draft?.psbtBase64, 'unsigned+signed');
      expect(saved, ['unsigned+signed']);
    });

    test('saves a multisig PSBT with no signature', () async {
      await buildSignAndSave(
        build: () async => 'unsigned',
        sign: null,
        save: save,
        discard: discard,
        canceled: () => canceled,
      );

      expect(saved, ['unsigned']);
    });

    test('a cancel during a slow build saves nothing', () async {
      final build = Completer<String?>();
      final result = buildSignAndSave(
        build: () => build.future,
        sign: (psbt) async => psbt,
        save: save,
        discard: discard,
        canceled: () => canceled,
      );

      canceled = true;
      build.complete('late');

      expect(await result, isNull);
      expect(saved, isEmpty);
    });

    test('a cancel during the save discards the draft again', () async {
      final draft = await buildSignAndSave(
        build: () async => 'unsigned',
        sign: null,
        save: (psbt) async {
          canceled = true;
          return save(psbt);
        },
        discard: discard,
        canceled: () => canceled,
      );

      expect(draft, isNull);
      expect(discarded, ['draft-1']);
    });
  });

  test('automatic selection skips a frozen coin and a locked coin', () {
    UnspentOutput coin(String output) => UnspentOutput(output: output, valueSats: Int64(1000));
    final free = coin('aa:0');

    expect(
      SendPageViewModel.spendableAmong([free, coin('bb:0'), coin('cc:1')], {'bb:0', 'cc:1'}),
      [free],
    );
  });

  test('MAX leaves out held coins and coins that the send cannot spend', () {
    UnspentOutput coin(String output, int sats, {bool safe = true}) =>
        UnspentOutput(output: output, valueSats: Int64(sats), safe: safe);

    expect(
      SendPageViewModel.freeSats(
        [coin('aa:0', 1000), coin('bb:0', 250), coin('cc:0', 40), coin('dd:0', 7, safe: false)],
        {'bb:0', 'cc:0'},
      ),
      1000,
    );
  });

  test('isPaymentCode names a BIP47 code and nothing else', () {
    const code =
        'PM8TJTLJbPRGxSbc8EJi42Wrr6QbNSaSSVJ5Y3E4pbCYiTHUskHg13935Ubb7q8tx9GVbh2UuRnBc3WSyJHhUrw8KhprKnn9eDznYGieTzFcwQRya4GA';
    expect(isPaymentCode(code), isTrue);
    expect(isPaymentCode('bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq'), isFalse);
    expect(isPaymentCode(''), isFalse);
  });

  group('addressGroups', () {
    test('keeps the eCash prefix in the first group', () {
      expect(addressGroups('ecash:qpm2qsznhks23z7629mms6s4cwef74vcwvy22gdx6a'), [
        'ecash:qpm2q',
        'sznhk',
        's23z7',
        '629mm',
        's6s4c',
        'wef74',
        'vcwvy',
        '22gdx',
        '6a',
      ]);
    });

    test('keeps the bech32 prefix in the first group', () {
      expect(addressGroups('bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq'), [
        'bc1qar0s',
        'rrr7x',
        'fkvy5',
        'l643l',
        'ydnw9',
        're59g',
        'tzzwf',
        '5mdq',
      ]);
      expect(addressGroups('tb1qpayment'), ['tb1qpaym', 'ent']);
    });

    test('splits an address with no prefix from its first character', () {
      expect(addressGroups('1BoatSLRHtKNngkdXEeobR76b53LETtpyT'), [
        '1Boat',
        'SLRHt',
        'KNngk',
        'dXEeo',
        'bR76b',
        '53LET',
        'tpyT',
      ]);
    });

    test('an empty address has no groups', () {
      expect(addressGroups(''), isEmpty);
    });
  });
}
