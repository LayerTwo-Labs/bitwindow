import 'dart:io';

import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/sidechains/hosted_chains.dart';
import 'package:bitwindow/sidechains/sidechain_window.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:thunder/thunder_module.dart';

import 'modern_harness.dart';
import 'modern_wallet_fakes.dart';

class _Thunder extends FakeThunder {
  Object? historyFailure;
  @override
  Future<List<CoreTransaction>> listTransactions() async =>
      historyFailure == null ? super.listTransactions() : throw historyFailure!;
  @override
  bool get listsTransactions => true;
  @override
  Future<List<MyWithdrawal>> myWithdrawals() async => const [
    MyWithdrawal(outpoint: 'w:0', mainAddress: ownAddress, valueSats: 5000, mainFeeSats: 100),
  ];
  @override
  Future<dynamic> callRAW(String method, [List<dynamic>? params]) async =>
      method == 'get_transaction' ? transaction : null;

  /// What get_transaction answers.
  Map<String, dynamic>? transaction;
}

class _Explorer implements OrchestratorExplorerRPC {
  @override
  Future<GetWithdrawalsResponse> getWithdrawals(String chain, {String? m6id}) async => GetWithdrawalsResponse();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator extends FakeOrchestrator {
  @override
  OrchestratorExplorerRPC get explorer => _Explorer();
}

class _Bundles extends ChangeNotifier implements WithdrawalHistoryProvider {
  @override
  int get voteThreshold => 5;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Session implements SidechainSession {
  @override
  final _Thunder rpc = _Thunder();
  @override
  late final SidechainTransactionsProvider transactions = SidechainTransactionsProvider(rpc: rpc);
  @override
  final SidechainBalanceProvider balance;
  @override
  final WithdrawalHistoryProvider withdrawals = _Bundles();

  _Session(this.balance);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ChainBalance extends ChangeNotifier implements SidechainBalanceProvider {
  @override
  double balance = 0.5;
  @override
  bool initialized = true;
  @override
  String? error;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Hosted extends ChangeNotifier implements HostedChains {
  _Session? thunder = _Session(_ChainBalance());

  void stop() {
    thunder = null;
    notifyListeners();
  }

  @override
  SidechainSession? session(SidechainModule module) => module is ThunderModule ? thunder : null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Transactions extends FakeTransactions {
  @override
  bool get historyRead => true;
  @override
  String? get error => null;
}

class _Binaries extends FakeBinaries {
  bool up = true;
  @override
  bool isConnected(Binary binary) => up && super.isConnected(binary);
}

class _ThunderNode extends FakeThunder {
  @override
  Binary get binary => Thunder();
}

/// Reads the balance of Thunder, as the poll of the app does.
class _Balances extends FakeBalance {
  final _node = _ThunderNode();
  @override
  List<RPCConnection> get connections => [_node];
  bool read = false;
  @override
  (double, double) balanceFor(RPCConnection rpc) => read ? (0.25, 0) : (0, 0);
  @override
  bool reportedFor(RPCConnection rpc) => read;
  @override
  String? errorFor(RPCConnection rpc) => null;
}

class _Windows extends ChangeNotifier implements WindowProvider {
  @override
  Directory get appDir => Directory.systemTemp;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Backend extends ChangeNotifier implements BackendStateProvider {
  @override
  void startWatching() {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(GetIt.I.reset);

  test('a failed first read of a chain shows its error, and no deposit waits for the chain', () async {
    final fakes = await registerModernFakes();
    addTearDown(fakes.sync.dispose);
    registerWalletFakes();
    final hosted = _Hosted();
    hosted.thunder!.rpc.historyFailure = Exception('HTTP 503');
    GetIt.I
      ..allowReassignment = true
      ..registerSingleton<OrchestratorRPC>(_Orchestrator())
      ..registerSingleton<TransactionProvider>(
        _Transactions()
          ..walletTransactions = [
            WalletTransaction(
              txid: 'd' * 64,
              sentSatoshi: Int64(5000),
              confirmations: 9,
              depositRequest: DepositRequest(slot: 9),
            ),
          ],
      )
      ..registerSingleton<BinaryProvider>(_Binaries())
      ..registerSingleton<HostedChains>(hosted);
    await hosted.thunder!.transactions.fetch();
    final accounts = AccountsProvider();
    addTearDown(accounts.dispose);
    await pumpEventQueue();
    final deposit = accounts.activity.singleWhere((move) => move.kind == ActivityKind.deposit);
    expect((deposit.status, deposit.pending), ('Confirmed', false));
    expect(accounts.readError, contains('HTTP 503'));
  });

  test('the history keeps the withdrawals of a chain after its session ends', () async {
    final fakes = await registerModernFakes();
    addTearDown(fakes.sync.dispose);
    registerWalletFakes();
    final (binaries, hosted) = (_Binaries(), _Hosted());
    GetIt.I
      ..allowReassignment = true
      ..registerSingleton<OrchestratorRPC>(_Orchestrator())
      ..registerSingleton<TransactionProvider>(_Transactions())
      ..registerSingleton<BinaryProvider>(binaries)
      ..registerSingleton<HostedChains>(hosted);
    await hosted.thunder!.transactions.fetch();
    final accounts = AccountsProvider();
    addTearDown(accounts.dispose);
    await pumpEventQueue();
    expect(accounts.history.map((move) => move.id), ['withdrawal:thunder:w:0']);

    binaries.up = false;
    hosted.stop();
    await pumpEventQueue();
    expect(accounts.activity, isEmpty);
    expect(accounts.stoppedTransactions.keys, [9]);
    expect(accounts.history.map((move) => move.id), ['withdrawal:thunder:w:0']);
  });

  test('a chain that stops keeps its history out of the next network', () async {
    final fakes = await registerModernFakes();
    addTearDown(fakes.sync.dispose);
    registerWalletFakes();
    final (binaries, hosted) = (_Binaries(), _Hosted());
    GetIt.I
      ..allowReassignment = true
      ..registerSingleton<OrchestratorRPC>(_Orchestrator())
      ..registerSingleton<TransactionProvider>(_Transactions())
      ..registerSingleton<BinaryProvider>(binaries)
      ..registerSingleton<HostedChains>(hosted);
    final conf = GetIt.I.get<BitcoinConfProvider>() as FakeConf;
    await hosted.thunder!.transactions.fetch();
    final accounts = AccountsProvider();
    addTearDown(accounts.dispose);
    await pumpEventQueue();
    expect(accounts.history.map((move) => move.id), ['withdrawal:thunder:w:0']);

    binaries.up = false;
    binaries.notifyListeners();
    conf
      ..network = BitcoinNetwork.BITCOIN_NETWORK_SIGNET
      ..notifyListeners();
    await pumpEventQueue();
    expect(accounts.history, isEmpty);

    conf
      ..network = BitcoinNetwork.BITCOIN_NETWORK_ECASH
      ..notifyListeners();
    await pumpEventQueue();
    expect(accounts.history.map((move) => move.id), ['withdrawal:thunder:w:0']);
  });

  test('a sent withdrawal is pending in the Modern history, and Classic does not show it', () async {
    final fakes = await registerModernFakes();
    addTearDown(fakes.sync.dispose);
    registerWalletFakes();
    final hosted = _Hosted();
    final rpc = hosted.thunder!.rpc
      ..transaction = {
        'tx': {
          'outputs': [
            {
              'content': {
                'Withdrawal': {'value': 300000, 'main_fee': 10000, 'main_address': ownAddress},
              },
            },
          ],
        },
        'block_hash': null,
      };
    GetIt.I
      ..allowReassignment = true
      ..registerSingleton<OrchestratorRPC>(_Orchestrator())
      ..registerSingleton<TransactionProvider>(_Transactions())
      ..registerSingleton<BinaryProvider>(_Binaries())
      ..registerSingleton<HostedChains>(hosted);
    await hosted.thunder!.transactions.fetch();
    final accounts = AccountsProvider();
    addTearDown(accounts.dispose);
    await pumpEventQueue();
    expect(accounts.history, hasLength(1));

    await SentWithdrawals(rpc, GetIt.I.get<WalletReaderProvider>().activeWalletId!).add('sent');
    await accounts.readWithdrawals('thunder');
    await pumpEventQueue();
    final move = accounts.history.singleWhere((move) => move.txid == 'sent');
    expect((move.status, move.pending, move.amountSats, move.slot), ('Unconfirmed', true, 300000, 9));
    expect(accounts.activity.map((move) => move.txid), ['w']);

    rpc.transaction!['block_hash'] = 'b' * 64;
    await accounts.readWithdrawals('thunder');
    await pumpEventQueue();
    expect(accounts.history.map((move) => move.txid), ['w']);
  });

  test('the window of one chain knows the balance of each running chain', () async {
    final fakes = await registerModernFakes();
    addTearDown(fakes.sync.dispose);
    registerWalletFakes();
    final balances = _Balances();
    GetIt.I
      ..allowReassignment = true
      ..registerSingleton<OrchestratorRPC>(_Orchestrator())
      ..registerSingleton<TransactionProvider>(_Transactions())
      ..registerSingleton<BinaryProvider>(_Binaries())
      ..registerSingleton<BalanceProvider>(balances)
      ..registerSingleton<WindowProvider>(_Windows())
      ..registerSingleton<BackendStateProvider>(_Backend());
    if (GetIt.I.isRegistered<AccountsProvider>()) {
      await GetIt.I.unregister<AccountsProvider>();
    }
    prepareSidechainWindow();
    final accounts = GetIt.I.get<AccountsProvider>();
    addTearDown(accounts.dispose);
    await pumpEventQueue();
    expect(accounts.allChains.totalSats, isNull);

    balances
      ..read = true
      ..notifyListeners();
    await pumpEventQueue();
    expect(accounts.account('thunder')!.balanceSats, 25000000);
    expect(accounts.allChains.totalSats, 175000000);
  });
}
