import 'dart:async';

import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:connectrpc/connect.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

class _OrchestratorWallet implements OrchestratorWalletRPC {
  Future<void>? balanceHold;
  int listCalls = 0;
  int statusCalls = 0;

  @override
  Future<wmpb.GetWalletStatusResponse> getWalletStatus() async {
    statusCalls++;
    return wmpb.GetWalletStatusResponse(
      state: wmpb.WalletState.WALLET_STATE_UNLOCKED,
      activeWalletId: 'wallet-1',
    );
  }

  int addressCalls = 0;
  int balanceCalls = 0;
  bool failList = false;
  Object? listFailure;
  Object? addressThrow;
  bool failAddress = false;
  String addressFailure = 'no chain source';
  List<wmpb.TransactionEntry> entries = [];
  Future<void>? unspentHold;
  Future<void>? listHold;

  Object? unspentFailure;

  @override
  Future<wmpb.ListUnspentResponse> listUnspent(String walletId) async {
    await unspentHold;
    if (unspentFailure case final failure?) {
      throw failure;
    }
    return wmpb.ListUnspentResponse();
  }

  @override
  Future<wmpb.ListTransactionsResponse> listTransactions({required String walletId, int count = 100}) async {
    listCalls++;
    final snapshot = entries;
    await listHold;
    if (listFailure case final failure?) {
      throw failure;
    }
    if (failList) {
      throw Exception('drivechaind is down');
    }
    return wmpb.ListTransactionsResponse(transactions: snapshot);
  }

  @override
  Future<wmpb.ListReceiveAddressesResponse> listReceiveAddresses(String walletId) async =>
      wmpb.ListReceiveAddressesResponse();

  @override
  Future<wmpb.GetBalanceResponse> getBalance(String walletId) async {
    balanceCalls++;
    await balanceHold;
    return wmpb.GetBalanceResponse();
  }

  @override
  Future<wmpb.GetNewAddressResponse> getNewAddress(String walletId, {wmpb.AddressType? addressType}) async {
    addressCalls++;
    if (addressThrow case final failure?) {
      throw failure;
    }
    if (failAddress) {
      throw Exception(addressFailure);
    }
    final held = heldAddress;
    final current = issued ?? 'wallet-address';
    if (held != null) {
      await held.future;
    }
    return wmpb.GetNewAddressResponse(address: current);
  }

  String? issued;
  String? issueFailure;
  Completer<void>? heldAddress;

  @override
  Future<wmpb.GetNewAddressResponse> issueAddress(String walletId, {wmpb.AddressType? addressType}) async {
    if (issueFailure case final failure?) {
      throw Exception(failure);
    }
    issued = 'issued-address';
    return wmpb.GetNewAddressResponse(address: 'issued-address', derivationPath: 'm/84h/1h/0h/0/7');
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

class _BitwindowdWallet implements WalletAPI {
  @override
  Future<List<UnspentOutput>> listUnspent(String walletId) async => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _BitwindowdAPI implements BitwindowAPI {
  @override
  Future<Map<String, String>> listTransactionNotes({String walletId = ''}) async => {};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _BitwindowdMisc implements MiscAPI {
  Map<String, String> texts = {};
  final asked = <List<String>>[];
  Object? failure;

  @override
  Future<Map<String, String>> listOPReturnTexts(List<String> txids) async {
    asked.add(txids);
    if (failure case final failure?) {
      throw failure;
    }
    return {for (final txid in txids) txid: ?texts[txid]};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Bitwindowd implements BitwindowRPC {
  @override
  final WalletAPI wallet = _BitwindowdWallet();

  @override
  final _BitwindowdMisc misc = _BitwindowdMisc();

  @override
  final BitwindowAPI bitwindowd = _BitwindowdAPI();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WalletReader extends ChangeNotifier implements WalletReaderProvider {
  @override
  String? activeWalletId = 'wallet-1';

  void select(String? id) {
    activeWalletId = id;
    notifyListeners();
  }

  @override
  WalletData? get activeWallet => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Balance extends ChangeNotifier implements BalanceProvider {
  @override
  final newestTransactions = ValueNotifier<List<wmpb.TransactionEntry>?>(null);

  @override
  void setBalance(RPCConnection rpc, double confirmed, double pending) => sets++;

  int sets = 0;

  bool streamed = false;

  @override
  bool streams(RPCConnection rpc) => streamed;

  void changed() => notifyListeners();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Blockchain extends ChangeNotifier implements BlockchainProvider {
  void changed() => notifyListeners();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _OrchestratorWallet wallet;
  late _Balance balance;
  late _Blockchain blockchain;
  late TransactionProvider provider;
  late _WalletReader reader;
  late _BitwindowdMisc misc;

  setUp(() async {
    await GetIt.I.reset();
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
    final orchestrator = _Orchestrator();
    wallet = orchestrator.wallet;
    balance = _Balance();
    blockchain = _Blockchain();
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
    final bitwindowd = _Bitwindowd();
    misc = bitwindowd.misc;
    GetIt.I.registerSingleton<BitwindowRPC>(bitwindowd);
    reader = _WalletReader();
    GetIt.I.registerSingleton<WalletReaderProvider>(reader);
    GetIt.I.registerSingleton<BalanceProvider>(balance);
    GetIt.I.registerSingleton<BlockchainProvider>(blockchain);
    provider = TransactionProvider();
    await pumpEventQueue();
    wallet.listCalls = 0;
    wallet.addressCalls = 0;
    wallet.balanceCalls = 0;
  });

  tearDown(() async {
    provider.dispose();
    await GetIt.I.reset();
  });

  Future<void> ticks(int n) async {
    for (var i = 0; i < n; i++) {
      provider.tick();
      await pumpEventQueue();
    }
  }

  group('OP_RETURN text', () {
    final news = 'c' * 64;
    final payment = 'b' * 64;
    setUp(() {
      wallet.entries = [
        wmpb.TransactionEntry(txid: news, category: 'send', fee: -0.00003591, confirmations: 1),
        wmpb.TransactionEntry(txid: payment, category: 'send', address: 'bcrt1qpaid', amountSats: Int64(-1000)),
      ];
      misc.texts = {news: 'QA headline'};
    });

    test('a row shows the text of its OP_RETURN', () async {
      await provider.fetch();

      expect(misc.asked, [
        [news, payment],
      ]);
      final rows = {for (final tx in provider.walletTransactions) tx.txid: tx};
      expect(rows[news]!.opReturnText, 'QA headline');
      expect(rows[payment]!.opReturnText, isEmpty);
      expect(provider.error, isNull);
    });

    test('a failed text read shows its error', () async {
      misc.failure = Exception('bitwindowd is down');
      await provider.fetch();

      expect(provider.error, contains('bitwindowd is down'));
    });
  });

  test('a wallet that read cleanly skips the ticks until the fallback read', () async {
    await ticks(11);
    expect(wallet.listCalls, 0);
    expect(wallet.addressCalls, 0);

    await ticks(1);
    expect(wallet.listCalls, 1);
    expect(wallet.addressCalls, 1);
  });

  test('a fetch starts the fallback count again', () async {
    await ticks(6);
    await provider.fetch();
    await ticks(11);
    expect(wallet.listCalls, 1);
  });

  test('a failed read tries again on the next tick', () async {
    wallet.failList = true;
    await provider.fetch();
    await ticks(2);
    expect(wallet.listCalls, 3);
  });

  test('a failed address read tries again on the next tick', () async {
    wallet.failAddress = true;
    await provider.fetch();
    await pumpEventQueue();
    await ticks(2);
    expect(wallet.addressCalls, 3);
  });

  test('a failed coin read shows its error until a coin read works', () async {
    wallet.unspentFailure = Exception('Bitcoin Core does not answer');
    await provider.fetch();
    expect(provider.coinsError, contains('Bitcoin Core does not answer'));

    wallet.unspentFailure = null;
    await provider.fetch();
    expect(provider.coinsError, isNull);
  });

  test('a failed read of another list is no coin read error', () async {
    wallet.failList = true;
    await provider.fetch();
    expect(provider.error, isNotNull);
    expect(provider.coinsError, isNull);
  });

  test('a failed address read shows its error until a read works', () async {
    wallet.failAddress = true;
    await provider.fetch();
    await pumpEventQueue();
    expect(provider.addressError, contains('no chain source'));

    wallet.failAddress = false;
    await provider.fetch();
    await pumpEventQueue();
    expect(provider.addressError, isNull);
    expect(provider.address, 'wallet-address');
  });

  test('a failed read shows the reason of the backend without its code', () async {
    const reason = 'Bitcoin Core does not answer. Make sure it runs, then try again.';
    wallet
      ..listFailure = ConnectException(Code.unavailable, reason)
      ..addressThrow = ConnectException(Code.unavailable, reason);
    await provider.fetch();
    await pumpEventQueue();

    expect(provider.error, reason);
    expect(provider.addressError, reason);
  });

  test('a boot error shows only after the first address', () async {
    provider.clear();
    wallet.failAddress = true;
    wallet.addressFailure = 'connection refused';
    await provider.fetch();
    await pumpEventQueue();
    expect(provider.addressError, isNull, reason: 'the loading hint covers a boot');

    wallet.failAddress = false;
    await provider.fetch();
    await pumpEventQueue();
    wallet.failAddress = true;
    await provider.fetch();
    await pumpEventQueue();
    expect(provider.addressError, contains('connection refused'), reason: 'a node that stops after a read');
    expect(provider.address, 'wallet-address');
  });

  test('a new address replaces the shown one and stays after a poll', () async {
    await provider.issueAddress();
    await pumpEventQueue();
    expect(provider.address, 'issued-address');
    expect(wallet.listCalls, greaterThan(0), reason: 'the list must show the new address');

    await provider.fetch();
    await pumpEventQueue();
    expect(provider.address, 'issued-address');
  });

  test('a read that started before a new address does not undo it', () async {
    wallet.heldAddress = Completer<void>();
    await provider.fetch();
    final held = wallet.heldAddress!;
    wallet.heldAddress = null;

    await provider.issueAddress();
    held.complete();
    await pumpEventQueue();
    expect(provider.address, 'issued-address');
  });

  test('a refused new address keeps its error over a read of the same address', () async {
    wallet.issueFailure = 'the last 20 addresses are unused';
    await provider.issueAddress();
    await provider.fetch();
    await pumpEventQueue();
    expect(provider.address, 'wallet-address');
    expect(provider.issueError, contains('the last 20 addresses are unused'));
    expect(provider.addressError, isNull, reason: 'the read of the shown address worked');

    wallet.issueFailure = null;
    await provider.issueAddress();
    expect(provider.issueError, isNull);
  });

  test('an address that the backend issues after the list read reads the lists again', () async {
    wallet.issued = 'paid-next-address';
    await provider.fetch();
    await pumpEventQueue();
    expect(provider.address, 'paid-next-address');
    expect(wallet.listCalls, 2);
  });

  test('a balance change fetches', () async {
    balance.changed();
    await pumpEventQueue();
    expect(wallet.listCalls, 1);
  });

  test('a streamed balance change reads no balance', () async {
    balance.streamed = true;
    balance.changed();
    await pumpEventQueue();
    expect(wallet.listCalls, 1);
    expect(wallet.balanceCalls, 0);

    balance.streamed = false;
    await provider.fetch();
    expect(wallet.balanceCalls, 1);
  });

  test('a new transaction does not wait for the UTXO read', () async {
    wallet.entries = [wmpb.TransactionEntry(txid: 'a', amountSats: Int64(5))];
    await provider.fetch();
    expect(provider.initialized, isTrue);
    var notifies = 0;
    provider.addListener(() => notifies++);

    final hold = Completer<void>();
    wallet.unspentHold = hold.future;
    wallet.entries = [...wallet.entries, wmpb.TransactionEntry(txid: 'b', amountSats: Int64(7))];
    final fetch = provider.fetch();
    await pumpEventQueue();
    expect(provider.walletTransactions.map((t) => t.txid), containsAll(['a', 'b']));
    expect(notifies, 1);

    hold.complete();
    await fetch;
    expect(notifies, 1, reason: 'the list showed, and the rest did not change');
  });

  test('a balance frame shows a new transaction before the full read', () async {
    wallet.entries = [wmpb.TransactionEntry(txid: 'a', amountSats: Int64(5), time: Int64(1))];
    await provider.fetch();
    final hold = Completer<void>();
    wallet.unspentHold = hold.future;

    balance.newestTransactions.value = [wmpb.TransactionEntry(txid: 'b', amountSats: Int64(7), time: Int64(2))];
    expect(provider.walletTransactions.map((t) => t.txid), ['b', 'a'], reason: 'no RPC between frame and row');
    hold.complete();
  });

  test('a full read that started before a frame keeps its tx', () async {
    wallet.entries = [wmpb.TransactionEntry(txid: 'a', amountSats: Int64(5), time: Int64(1))];
    await provider.fetch();
    final hold = Completer<void>();
    wallet.listHold = hold.future;
    wallet.entries = [
      wmpb.TransactionEntry(txid: 'a', amountSats: Int64(5), time: Int64(1), confirmations: 1),
    ];
    final fetch = provider.fetch();
    await pumpEventQueue();

    balance.newestTransactions.value = [wmpb.TransactionEntry(txid: 'b', amountSats: Int64(7), time: Int64(2))];
    hold.complete();
    await fetch;

    expect(provider.walletTransactions.map((t) => t.txid), ['b', 'a']);
    expect(provider.walletTransactions.last.confirmations, 1, reason: 'the read keeps its own rows');
  });

  test('a merge adds a new tx and changes nothing twice', () {
    final current = walletTransactionsFromEntries([
      wmpb.TransactionEntry(txid: 'a', amountSats: Int64(5), time: Int64(1)),
    ], {});
    final fresh = [
      wmpb.TransactionEntry(txid: 'b', amountSats: Int64(-7), time: Int64(2)),
      wmpb.TransactionEntry(txid: 'b', amountSats: Int64(6), time: Int64(2)),
    ];
    final merged = mergeNewestTransactions(current, fresh);
    expect(merged!.map((t) => t.txid), ['b', 'a']);
    expect(merged.first.sentSatoshi, Int64(7));
    expect(merged.first.receivedSatoshi, Int64(6));
    expect(mergeNewestTransactions(merged, fresh), isNull);
  });

  test('the first read of an empty wallet counts as read', () {
    expect(provider.walletTransactions, isEmpty);
    expect(provider.initialized, isTrue);
  });

  test('the history of the next wallet does not wait for its other lists', () async {
    final hold = Completer<void>();
    wallet.unspentHold = hold.future;
    wallet.entries = [wmpb.TransactionEntry(txid: 'next', amountSats: Int64(5))];
    reader.select('wallet-2');
    expect(provider.historyRead, isFalse);
    var notified = 0;
    provider.addListener(() => notified++);
    await pumpEventQueue();

    expect(provider.historyRead, isTrue);
    expect(provider.walletTransactions.map((t) => t.txid), ['next']);
    expect(provider.initialized, isFalse);
    expect(notified, greaterThan(0));
    hold.complete();
  });

  test('the coins of the next wallet count as read only after their read', () async {
    expect(provider.coinsRead, isTrue, reason: 'the empty wallet of the first read counts');
    final hold = Completer<void>();
    wallet.unspentHold = hold.future;
    reader.select('wallet-2');
    await pumpEventQueue();
    expect(provider.historyRead, isTrue);
    expect(provider.coinsRead, isFalse, reason: 'an empty list before the read is no wallet with no coins');

    var notified = 0;
    provider.addListener(() => notified++);
    hold.complete();
    await pumpEventQueue();
    expect(provider.coinsRead, isTrue);
    expect(notified, greaterThan(0));
  });

  test('the next wallet reads at once while a read of the last one hangs', () async {
    wallet.listHold = Completer<void>().future;
    unawaited(provider.fetch());
    await pumpEventQueue();
    expect(wallet.listCalls, 1);

    wallet.listHold = null;
    wallet.entries = [wmpb.TransactionEntry(txid: 'next', amountSats: Int64(5))];
    reader.select('wallet-2');
    await pumpEventQueue();

    expect(wallet.listCalls, greaterThan(1));
    expect(provider.walletTransactions.map((t) => t.txid), ['next']);
    expect(provider.coinsRead, isTrue);
    expect(provider.initialized, isTrue);
  });

  test('a read of a cleared wallet that ends with no newer read reads again', () async {
    final hold = Completer<void>();
    wallet.listHold = hold.future;
    unawaited(provider.fetch());
    await pumpEventQueue();
    wallet.listHold = null;
    provider.clear();
    final calls = wallet.listCalls;
    hold.complete();
    await pumpEventQueue();

    expect(wallet.listCalls, greaterThan(calls));
    expect(provider.coinsRead, isTrue);
  });

  test('a list read of the last wallet never shows in the next one', () async {
    final hold = Completer<void>();
    final unspent = Completer<void>();
    wallet.listHold = hold.future;
    wallet.unspentHold = unspent.future;
    wallet.entries = [wmpb.TransactionEntry(txid: 'old', amountSats: Int64(5))];
    final old = provider.fetch();
    await pumpEventQueue();

    wallet.listHold = Completer<void>().future;
    reader.select('wallet-2');
    hold.complete();
    await pumpEventQueue();
    expect(provider.walletTransactions, isEmpty, reason: 'the other reads of the last wallet still run');

    unspent.complete();
    await old;
    expect(provider.walletTransactions, isEmpty);
    expect(provider.initialized, isFalse);
  });

  test('a balance read of the last wallet is not stored for the next one', () async {
    final hold = Completer<void>();
    wallet.balanceHold = hold.future;
    final old = provider.fetch();
    await pumpEventQueue();
    wallet.balanceHold = Completer<void>().future;
    reader.select('wallet-2');
    final before = balance.sets;
    hold.complete();
    await old;

    expect(balance.sets, before);
  });

  test('a failed read of the last wallet is no error of the next one', () async {
    final hold = Completer<void>();
    wallet.listHold = hold.future;
    wallet.failList = true;
    final old = provider.fetch();
    await pumpEventQueue();
    reader.select('wallet-2');
    wallet.listHold = null;
    hold.complete();
    final errors = <String?>[];
    provider.addListener(() => errors.add(provider.error));
    await old;
    expect(errors.whereType<String>(), isEmpty);
  });

  test('a wallet that only the backend knows reads one time', () async {
    reader.select(null);
    await pumpEventQueue();
    expect(provider.initialized, isTrue);
    final calls = wallet.listCalls;
    await pumpEventQueue(times: 200);
    expect(wallet.listCalls, calls);
  });

  test('a block list or peer change does not fetch', () async {
    blockchain.changed();
    await pumpEventQueue();
    expect(wallet.listCalls, 0);
  });
}
