import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sidechain_core/sidechain_core.dart';

class _Node extends ChangeNotifier implements SidechainRPC {
  _Node({required this.listsTransactions});

  @override
  final bool listsTransactions;
  bool historyFails = true;
  bool coinsFail = false;
  int reads = 0;

  /// Holds the coins until the test completes it.
  Completer<void>? hold;

  @override
  Sidechain get chain => Thunder();

  @override
  Future<List<CoreTransaction>> listTransactions() async => historyFails ? throw Exception('no index') : [];

  @override
  Future<List<SidechainUTXO>> listUTXOs() async {
    reads++;
    await hold?.future;
    return coinsFail ? throw Exception('no node') : [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sync extends ChangeNotifier implements SyncProvider {
  double height = 1;
  final blocks = <void Function(int)>{};

  @override
  SyncInfo? sidechainSyncInfo(Binary chain) =>
      SyncInfo(progressCurrent: height, progressGoal: height, lastBlockAt: null);

  @override
  void onNewBlock(void Function(int newHeight) cb) => blocks.add(cb);

  @override
  void offNewBlock(void Function(int newHeight) cb) => blocks.remove(cb);

  void changed() => notifyListeners();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Balance extends ChangeNotifier implements BalanceProvider {
  void changed() => notifyListeners();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Wallets extends WalletReaderProvider {
  _Wallets() : super(Directory.systemTemp);

  void open(String? id) {
    activeWalletId = id;
    notifyListeners();
  }
}

void main() {
  late _Wallets wallets;

  setUp(() {
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
    wallets = _Wallets()..activeWalletId = 'a';
    GetIt.I.registerSingleton<WalletReaderProvider>(wallets);
  });

  tearDown(GetIt.I.reset);

  test('the coins know their wallet when the transactions do not', () async {
    final node = _Node(listsTransactions: true);
    final provider = SidechainTransactionsProvider(rpc: node);
    await pumpEventQueue();
    expect(provider.ofActiveWallet, isFalse);
    expect(provider.historyError, contains('no index'));
    expect(provider.utxosOfActiveWallet, isTrue);
    expect(provider.utxosError, isNull);

    wallets.activeWalletId = 'b';
    node
      ..coinsFail = true
      ..historyFails = false;
    await provider.fetch();
    expect(provider.ofActiveWallet, isTrue);
    expect(provider.historyError, isNull);
    expect(provider.utxosOfActiveWallet, isFalse);
    expect(provider.utxosError, contains('no node'));
  });

  test('a chain that lists no transactions has no history error', () async {
    final provider = SidechainTransactionsProvider(rpc: _Node(listsTransactions: false));
    await pumpEventQueue();
    expect(provider.ofActiveWallet, isTrue);
    expect(provider.historyError, isNull);
  });

  test('a wallet that opens later gets its own read', () async {
    wallets.activeWalletId = null;
    final node = _Node(listsTransactions: true)..historyFails = false;
    final provider = SidechainTransactionsProvider(rpc: node);
    addTearDown(provider.dispose);
    await pumpEventQueue();
    var changes = 0;
    provider.addListener(() => changes++);

    wallets.open('a');
    expect(changes, 1);
    expect(provider.ofActiveWallet, isFalse);
    await pumpEventQueue();
    expect(provider.ofActiveWallet, isTrue);
    expect(provider.utxosOfActiveWallet, isTrue);
    expect(node.reads, 2);

    wallets.open('a');
    await pumpEventQueue();
    expect(node.reads, 2);
  });

  test('a wallet change during a read reads again', () async {
    final node = _Node(listsTransactions: true)
      ..historyFails = false
      ..hold = Completer();
    final provider = SidechainTransactionsProvider(rpc: node);
    addTearDown(provider.dispose);
    await pumpEventQueue();
    wallets.open('b');
    node.hold!.complete();
    await pumpEventQueue();
    expect(provider.ofActiveWallet, isTrue);
    expect(provider.utxosOfActiveWallet, isTrue);
    expect(node.reads, 2);
  });

  test('a read that ends after dispose changes nothing and throws nothing', () async {
    final node = _Node(listsTransactions: true)
      ..historyFails = false
      ..hold = Completer();
    final provider = SidechainTransactionsProvider(rpc: node);
    await pumpEventQueue();
    provider.dispose();
    node.hold!.complete();
    await pumpEventQueue();
    expect(provider.initialized, isFalse);
    expect(node.reads, 1);
  });

  test('the lists follow the blocks and the balance', () async {
    final node = _Node(listsTransactions: true)..historyFails = false;
    final provider = SidechainTransactionsProvider(rpc: node);
    addTearDown(provider.dispose);
    final sync = _Sync();
    final balance = _Balance();
    final stop = provider.follow(sync, balance);
    await pumpEventQueue();
    expect(node.reads, 1);

    sync.changed();
    await pumpEventQueue();
    expect(node.reads, 1);
    sync
      ..height = 2
      ..changed();
    await pumpEventQueue();
    expect(node.reads, 2);
    balance.changed();
    await pumpEventQueue();
    expect(node.reads, 3);
    sync.blocks.single(5);
    await pumpEventQueue();
    expect(node.reads, 4);

    stop();
    sync
      ..height = 3
      ..changed();
    balance.changed();
    await pumpEventQueue();
    expect(sync.blocks, isEmpty);
    expect(node.reads, 4);
  });
}
