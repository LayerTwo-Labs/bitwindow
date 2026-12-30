import 'dart:async';
import 'dart:io';

import 'package:bitwindow/providers/address_book_provider.dart';
import 'package:bitwindow/providers/coin_selection_provider.dart';
import 'package:bitwindow/providers/fork_provider.dart';
import 'package:bitwindow/providers/hd_wallet_provider.dart';
import 'package:bitwindow/providers/psbt_draft_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/utils/coin_selection.dart';
import 'package:bitwindow/widgets/regtest_wallet_warning.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' hide CoinSelectionStrategy;
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'fake_drafts.dart';

const rentAddress = 'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq';
const ownAddress = 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4';
const paymentCode =
    'PM8TJTLJbPRGxSbc8EJi42Wrr6QbNSaSSVJ5Y3E4pbCYiTHUskHg13935Ubb7q8tx9GVbh2UuRnBc3WSyJHhUrw8KhprKnn9eDznYGieTzFcwQRya4GA';

class FakeWallets extends WalletReaderProvider {
  FakeWallets() : super(Directory.systemTemp) {
    open();
  }

  int locks = 0;

  @override
  Future<void> lockWallet() async => locks++;

  /// Adds a wallet beside the open one.
  void add(String id, String name) {
    wallets = [
      ...wallets,
      WalletData(
        version: 1,
        master: MasterWallet(mnemonic: '', seedHex: '', masterKey: '', chainCode: ''),
        l1: L1Wallet(mnemonic: ''),
        sidechains: [],
        id: id,
        name: name,
        gradient: WalletGradient.fromWalletId(id),
        createdAt: DateTime(2026),
        walletType: BinaryType.BINARY_TYPE_BITCOIND,
      ),
    ];
    notifyListeners();
  }

  /// Opens the wallet of the public regtest seed.
  void openRegtest() {
    wallets = [
      WalletData(
        version: 1,
        master: MasterWallet(mnemonic: regtestWalletMnemonic, seedHex: '', masterKey: '', chainCode: ''),
        l1: L1Wallet(mnemonic: ''),
        sidechains: [],
        id: 'w1',
        name: regtestWalletName,
        gradient: WalletGradient.fromWalletId('w1'),
        createdAt: DateTime(2026),
        walletType: BinaryType.BINARY_TYPE_BITCOIND,
        bip47PaymentCode: paymentCode,
      ),
    ];
    notifyListeners();
  }

  /// Opens one wallet: a key on this computer, or on [device], or shared with [multisig].
  void open({String device = '', wmpb.MultisigInfo? multisig}) {
    wallets = [
      WalletData(
        version: 1,
        master: MasterWallet(mnemonic: '', seedHex: '', masterKey: '', chainCode: ''),
        l1: L1Wallet(mnemonic: ''),
        sidechains: [],
        id: 'w1',
        name: 'wallet1',
        gradient: WalletGradient.fromWalletId('w1'),
        createdAt: DateTime(2026),
        walletType: BinaryType.BINARY_TYPE_BITCOIND,
        bip47PaymentCode: paymentCode,
        hardwareDeviceType: device,
        multisig: multisig,
      ),
    ];
    activeWalletId = 'w1';
    notifyListeners();
  }
}

Timestamp _time(DateTime time) => Timestamp(seconds: Int64(time.millisecondsSinceEpoch ~/ 1000));

class FakeWalletTransactions extends ChangeNotifier implements TransactionProvider {
  @override
  Map<String, String> replacements = {};

  @override
  String address = ownAddress;
  @override
  String? addressError;
  @override
  String? issueError;
  @override
  String? error;
  @override
  String? coinsError;
  @override
  bool coinsRead = true;
  @override
  String addressDerivationPath = "m/84'/0'/0'/0/3";
  @override
  wmpb.AddressType addressType = wmpb.AddressType.ADDRESS_TYPE_SEGWIT;
  @override
  List<wmpb.AddressType> addressTypes = [
    wmpb.AddressType.ADDRESS_TYPE_SEGWIT,
    wmpb.AddressType.ADDRESS_TYPE_TAPROOT,
    wmpb.AddressType.ADDRESS_TYPE_LEGACY,
  ];
  int issued = 0;

  @override
  List<UnspentOutput> utxos = [
    for (final (i, sats) in [100000000, 40000000, 10000000].indexed)
      UnspentOutput(
        output: '${'${i + 1}a' * 32}:0',
        address: ownAddress,
        label: i == 0 ? 'Salary' : '',
        valueSats: Int64(sats),
        safe: true,
        receivedAt: _time(DateTime(2026, 10, 24)),
      ),
  ];

  @override
  List<ReceiveAddress> receiveAddresses = [
    ReceiveAddress(
      address: rentAddress,
      label: 'Rent refund',
      derivationPath: "m/84'/0'/0'/0/1",
      currentBalanceSat: Int64(3000000),
      lastUsedAt: _time(DateTime.now()),
    ),
    ReceiveAddress(
      address: 'bc1qrp33g0q5c5txsp9arysrx4k6zdkfs4nce4xj0gdcccefvpysxf3qccfmv3',
      isChange: true,
      derivationPath: "m/84'/0'/0'/1/0",
      currentBalanceSat: Int64(100000000),
      lastUsedAt: _time(DateTime(2026, 10, 24)),
    ),
    ReceiveAddress(address: ownAddress, derivationPath: "m/84'/0'/0'/0/3"),
  ];

  @override
  Future<void> setAddressType(wmpb.AddressType type) async {
    addressType = type;
    notifyListeners();
  }

  @override
  Future<void> issueAddress() async {
    issued++;
    notifyListeners();
  }

  @override
  Future<void> fetch() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeAddressBook extends ChangeNotifier implements AddressBookProvider {
  String? saveError;
  @override
  String? error;

  /// Holds a read until the test completes it.
  Completer<void>? holdRead;
  final saved = <(String, String)>[];

  @override
  List<AddressBookEntry> sendEntries = [
    AddressBookEntry(id: Int64(1), label: 'Rent', address: rentAddress, direction: Direction.DIRECTION_SEND),
  ];
  @override
  List<AddressBookEntry> receiveEntries = [];
  @override
  String receiveLabel(String address) =>
      receiveEntries.where((entry) => entry.address == address).firstOrNull?.label ?? '';
  @override
  Future<void> fetch() async => await holdRead?.future;
  @override
  Future<void> createEntry(String label, String address, Direction direction) async {
    if (saveError case final error?) {
      throw Exception(error);
    }
    saved.add((label, address));
    receiveEntries = [
      for (final entry in receiveEntries)
        if (entry.address != address) entry,
      AddressBookEntry(label: label, address: address, direction: direction),
    ];
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeCoinSelection extends ChangeNotifier implements CoinSelectionProvider {
  @override
  Set<String> frozenOutpoints = {};
  @override
  CoinSelectionStrategy strategy = CoinSelectionStrategy.largestFirst;
  final labels = <String, String>{};
  @override
  String getLabel(String outpoint) => labels[outpoint] ?? '';
  @override
  Future<void> refresh() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeFork extends ChangeNotifier implements ForkProvider {
  @override
  bool get replayProtectionAvailable => false;
  @override
  Set<String> walletsWithClaims = {};
  @override
  Set<String> get claimOutpoints => {};
  @override
  bool get claimsLoaded => true;
  @override
  Set<String> get replayedTxids => {};
  @override
  void rememberUnprotectedSend(String txid) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeHdWallet extends ChangeNotifier implements HDWalletProvider {
  @override
  bool get isInitialized => true;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const unsignedPsbt = 'cHNidP8BAHECAAAAAfrxs4O1d0Fw5EbFFqHZ9aOjCXx5s2pPYl5wL9QcF2u6AAAAAAD9////AoCWmAAAAAAA';

class FakeWalletRpc implements OrchestratorWalletRPC {
  final sends = <Map<String, int>>[];
  final requiredInputs = <List<String>>[];
  bool? subtractFee;
  String? sendError;

  /// Holds a send until the test completes it.
  Completer<void>? holdSend;

  @override
  Future<double?> estimateFee(int confTarget, {String? walletId}) async {
    await holdFee?.future;
    return 16 / confTarget;
  }

  /// Holds each fee estimate until the test completes it.
  Completer<void>? holdFee;

  /// Holds each preview until the test completes it.
  Completer<void>? holdPreview;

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
    await holdPreview?.future;
    return wmpb.PreviewSendResponse(
      feeSats: Int64(fixedFeeSats ?? ((feeRateSatPerVbyte ?? 0) * 141).ceil()),
      vsizeVbytes: Int64(141),
    );
  }

  @override
  Future<wmpb.SendTransactionResponse> sendTransaction({
    required String walletId,
    required Map<String, int> destinations,
    double? feeRateSatPerVbyte,
    int? fixedFeeSats,
    bool subtractFeeFromAmount = false,
    String subtractFeeFromAddress = '',
    String? opReturnMessage,
    String? opReturnHex,
    List<UnspentOutput>? requiredInputs,
    UnspentOutput? notificationInput,
    bool allowReplay = false,
  }) async {
    await holdSend?.future;
    if (sendError case final error?) {
      throw Exception(error);
    }
    sends.add(destinations);
    this.requiredInputs.add([for (final coin in requiredInputs ?? <UnspentOutput>[]) coin.output]);
    subtractFee = subtractFeeFromAmount;
    return wmpb.SendTransactionResponse(txid: 'f' * 64);
  }

  final psbts = <Map<String, int>>[];
  final broadcasts = <String>[];
  wmpb.GetBalanceResponse? balance;
  final deletes = <String>[];

  @override
  Future<wmpb.GetBalanceResponse> getBalance(String walletId) async => balance ?? (throw Exception('no answer'));
  @override
  Future<wmpb.DeleteWalletResponse> deleteWallet(String walletId) async {
    deletes.add(walletId);
    return wmpb.DeleteWalletResponse();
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
    psbts.add(destinations);
    return unsignedPsbt;
  }

  @override
  Future<String> combinePsbt({required List<String> psbtsBase64}) async => psbtsBase64.join('+');
  @override
  Future<String> finalizePsbt({required String psbtBase64}) async => 'raw $psbtBase64';
  @override
  Future<String> broadcastTransaction({required String walletId, required String txHex}) async {
    broadcasts.add(txHex);
    return 'e' * 64;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeBmm implements OrchestratorBmmRPC {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeOrchestrator implements OrchestratorRPC {
  @override
  final OrchestratorBmmRPC bmm = _FakeBmm();
  @override
  final FakeWalletRpc wallet = FakeWalletRpc();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

typedef WalletFakes = ({
  FakeWallets wallets,
  FakeWalletTransactions transactions,
  FakeAddressBook book,
  FakeWalletRpc rpc,
});

/// Puts a wallet with coins, addresses and a send RPC over the fakes of registerModernFakes.
WalletFakes registerWalletFakes() {
  final wallets = FakeWallets();
  final transactions = FakeWalletTransactions();
  final book = FakeAddressBook();
  final orchestrator = FakeOrchestrator();
  GetIt.I
    ..unregister<WalletReaderProvider>()
    ..unregister<TransactionProvider>()
    ..registerSingleton<WalletReaderProvider>(wallets)
    ..registerSingleton<TransactionProvider>(transactions)
    ..registerSingleton<AddressBookProvider>(book)
    ..registerSingleton<CoinSelectionProvider>(FakeCoinSelection())
    ..registerSingleton<PsbtDraftProvider>(FakeDrafts())
    ..registerSingleton<ForkProvider>(FakeFork())
    ..registerSingleton<HDWalletProvider>(FakeHdWallet())
    ..registerSingleton<OrchestratorRPC>(orchestrator);
  return (wallets: wallets, transactions: transactions, book: book, rpc: orchestrator.wallet);
}
