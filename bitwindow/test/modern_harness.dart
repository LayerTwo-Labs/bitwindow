import 'dart:io';

import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' show UnspentOutput, WalletTransaction;
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;
import 'package:sidechain_core/providers/price_provider.dart';

import 'mocks/store_mock.dart';

export '../../sail_ui/test/modern_harness.dart' hide FakeChainNavigator, FakeEcashConf;

class FakeConnection extends ChangeNotifier implements RPCConnection {
  FakeConnection(this.binary);

  @override
  Binary binary;

  @override
  bool connected = true;

  @override
  bool initializingBinary = false;

  @override
  bool stoppingBinary = false;

  @override
  String? connectionError;

  @override
  String? startupError;

  @override
  Future<List<String>> binaryArgs() async => const [];

  void fail(String error) {
    connected = false;
    connectionError = error;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeCore extends FakeConnection implements BitcoindConnection {
  FakeCore() : super(BitcoinCore());
}

class FakeEnforcer extends FakeConnection implements EnforcerRPC {
  FakeEnforcer() : super(Enforcer());
}

class FakeBitwindow extends FakeConnection implements BitwindowRPC {
  FakeBitwindow() : super(BitWindow());
}

class FakeConf extends ChangeNotifier implements BitcoinConfProvider {
  @override
  BitcoinNetwork network = BitcoinNetwork.BITCOIN_NETWORK_ECASH;

  @override
  bool get networkSupportsSidechains => true;

  @override
  bool get drivechainFeaturesAvailable => true;

  @override
  String? get detectedDataDir => null;

  @override
  bool get usesMainnetParams => true;

  @override
  String get ecashExplorerHost => '';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final testWallet = WalletMetadata(
  id: 'w1',
  name: 'wallet1',
  gradient: WalletGradient.fromWalletId('w1'),
  createdAt: DateTime(2026),
  lastUsed: DateTime(2026),
);

WalletData testWalletData(
  String id,
  String name, {
  bool watchOnly = false,
  bool seedless = false,
  String device = '',
}) => WalletData(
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
  isSeedless: seedless || watchOnly || device.isNotEmpty,
  hardwareDeviceType: device,
);

class FakeWallet extends ChangeNotifier implements WalletReaderProvider {
  @override
  bool hasNoWallet = false;

  @override
  List<WalletData> wallets = [];

  @override
  List<WalletMetadata> get availableWallets => [testWallet];

  @override
  String? activeWalletId = testWallet.id;

  @override
  WalletData? activeWallet;

  void open(WalletData wallet) {
    activeWallet = wallet;
    activeWalletId = wallet.id;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeBalance extends ChangeNotifier implements BalanceProvider {
  @override
  String? error;

  @override
  double balance = 1.5;

  @override
  double pendingBalance = 0;

  @override
  double maturingBalance = 0;

  @override
  bool initialized = true;

  @override
  Future<void> fetch() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakePrice extends ChangeNotifier implements PriceProvider {
  @override
  double toUsd(double amount) => amount * 18.21;

  @override
  double? get usdPrice => 18.21;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeUpdate extends ChangeNotifier implements UpdateProvider {
  @override
  bool updateAvailable = false;

  @override
  String? latestVersion = '9.9.9';

  @override
  String? get errorMessage => null;

  @override
  bool get checking => false;

  @override
  bool get updating => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeTransactions extends ChangeNotifier implements TransactionProvider {
  @override
  String address = '';

  @override
  Map<String, String> replacements = {};

  @override
  List<UnspentOutput> utxos = [];

  @override
  bool coinsRead = true;

  @override
  List<WalletTransaction> walletTransactions = [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeBlockchain extends ChangeNotifier implements BlockchainProvider {
  @override
  int peerCount = 8;

  @override
  final ChangeNotifier recentChanged = ChangeNotifier();

  @override
  List<Block> blocks = [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeBinaries extends ChangeNotifier implements BinaryProvider {
  @override
  List<Binary> binaries = [
    for (final chain in [Thunder(), BitNames()])
      chain.copyWith(
        metadata: chain.metadata.copyWith(
          remoteTimestamp: null,
          downloadedTimestamp: DateTime(2026),
          binaryPath: File('/tmp/${chain.name}'),
          updateable: true,
        ),
      ),
  ];

  @override
  bool isConnected(Binary binary) => binary is Thunder;

  @override
  bool isInitializing(Binary binary) => false;

  @override
  bool isStopping(Binary binary) => false;

  @override
  bool isSidechainUp(Binary binary) => isConnected(binary);

  @override
  String? connectionError(Binary binary) => null;

  @override
  String? startupError(Binary binary) => null;

  @override
  String? orchestratorName(Binary binary) => binary.name.toLowerCase();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeSidechains extends ChangeNotifier implements SidechainProvider {
  @override
  List<SidechainOverview?> sidechains = List.filled(256, null);

  @override
  late String? depositsWalletId = GetIt.I.get<WalletReaderProvider>().activeWalletId;

  @override
  bool loaded = false;

  @override
  String? error;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

mixin FakeNode on ChangeNotifier {
  bool connected = true;
  bool get listsTransactions => true;
  int? get feeRateSatPerByte => null;
  double get feeRateReserve => 0;
  int addresses = 0;
  final sends = <(String, double)>[];
  final withdrawals = <(String, int, int, int)>[];
  String? sendError;

  Future<double> sideEstimateFee() async => 0.00001;
  final made = <String>[];
  Future<List<String>> getWalletAddresses() async => ['3xWk7dEoLfqPbR9h', '3xUnusedOwnAddress', ...made];
  Future<String> getSideAddress() async => '3xWk7dEoLfqPbR${++addresses}hTqUuYv8dJp2Nc';
  Future<String> getDepositAddress() async => formatDepositAddress('3xWk7dEoLfqPbR9hTqUuYv8dJp2Nc', 9);
  Future<List<SidechainUTXO>> listUTXOs() async => [
    if (!connected) throw Exception('node is stopped'),
    _utxo('${'3f9a' * 16}:0', 3000000, OutpointType.regular),
    _utxo('77d0${'0' * 56}a9e4:1', 30000000, OutpointType.deposit),
    _utxo('88a1${'0' * 56}b3c0:1', 17000000, OutpointType.regular),
  ];

  Future<List<CoreTransaction>> listTransactions() async => [
    if (!connected) throw Exception('node is stopped'),
    CoreTransaction(
      txid: '88a1${'0' * 56}b3c0',
      address: '',
      category: 'send',
      comment: '',
      label: '',
      raw: '',
      blockhash: '',
      bip125Replaceable: '',
      blockindex: 0,
      time: DateTime(2026),
      timereceived: DateTime(2026),
      vout: 0,
      abandoned: false,
      trusted: true,
      amount: -2000000,
      fee: 0.00001,
      confirmations: 4,
      blocktime: DateTime.now().subtract(const Duration(days: 1)).millisecondsSinceEpoch ~/ 1000,
    ),
  ];

  Future<String> sideSend(String address, double amount, bool subtractFeeFromAmount) async {
    if (sendError case final error?) {
      throw Exception(error);
    }
    sends.add((address, amount));
    return 'f' * 64;
  }

  bool get findsTransactions => true;

  Future<String> withdraw(String address, int amountSats, int sidechainFeeSats, int mainchainFeeSats) async {
    withdrawals.add((address, amountSats, sidechainFeeSats, mainchainFeeSats));
    return 'e' * 64;
  }
}

class FakeThunder extends ChangeNotifier with FakeNode implements ThunderRPC {
  @override
  Sidechain get chain => Thunder();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeBitnames extends ChangeNotifier with FakeNode implements BitnamesRPC {
  @override
  Sidechain get chain => BitNames();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SidechainUTXO _utxo(String id, int sats, OutpointType type, {bool confirmed = true}) =>
    SidechainUTXO(outpoint: id, address: '3xWk7dEoLfqPbR9h', valueSats: sats, type: type, confirmed: confirmed);

/// Registers a synced node with one wallet, for tests of the Modern look.
Future<({FakeCore core, FakeUpdate update, SyncProvider sync})> registerModernFakes() async {
  await GetIt.I.reset();
  final log = Logger(level: Level.off);
  final core = FakeCore();
  final update = FakeUpdate();
  final bitwindow = FakeBitwindow();
  GetIt.I
    ..registerSingleton<Logger>(log)
    ..registerSingleton<ClientSettings>(ClientSettings(store: MockStore(), log: log))
    ..registerSingleton<BitwindowClientSettings>(BitwindowClientSettings(store: MockStore(), log: log))
    ..registerSingleton<BinaryProvider>(FakeBinaries())
    ..registerSingleton<LogProvider>(LogProvider())
    ..registerSingleton<BitcoinConfProvider>(FakeConf())
    ..registerSingleton<SidechainProvider>(FakeSidechains())
    ..registerSingleton<NodeModeProvider>(NodeModeProvider()..mode = wmpb.NodeMode.NODE_MODE_FULL)
    ..registerSingleton<WalletReaderProvider>(FakeWallet())
    ..registerSingleton<BitcoindConnection>(core)
    ..registerSingleton<EnforcerRPC>(FakeEnforcer())
    ..registerSingleton<BitwindowRPC>(bitwindow)
    ..registerSingleton<BalanceProvider>(FakeBalance())
    ..registerSingleton<PriceProvider>(FakePrice())
    ..registerSingleton<UpdateProvider>(update)
    ..registerSingleton<TransactionProvider>(FakeTransactions())
    ..registerSingleton<NotificationProvider>(NotificationProvider())
    ..registerSingleton<BlockchainProvider>(FakeBlockchain())
    ..registerSingleton<AccountsProvider>(
      AccountsProvider.fixed(
        accounts: [
          const AccountInfo(key: bitcoinAccountKey, name: 'eCash', balanceSats: 150000000),
          AccountInfo(key: Thunder().registryKey, name: 'Thunder', slot: 9, balanceSats: 50000000),
        ],
      ),
    );
  GetIt.I.registerSingleton<SettingsProvider>(await SettingsProvider.create());
  GetIt.I.registerSingleton<FormatterProvider>(FormatterProvider(GetIt.I.get<SettingsProvider>()));
  final sync = SyncProvider(
    startTimer: false,
    additionalConnection: SyncConnection(rpc: bitwindow, name: 'BitWindow'),
  );
  final synced = SyncInfo(progressCurrent: 902118, progressGoal: 902118, lastBlockAt: null);
  sync
    ..mainchainSyncInfo = synced
    ..enforcerSyncInfo = synced
    ..bitwindowdSyncInfo = synced;
  GetIt.I.registerSingleton<SyncProvider>(sync);
  return (core: core, update: update, sync: sync);
}
