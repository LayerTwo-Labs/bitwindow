import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sidechain_core/mocks/mocks.dart';
import 'package:sidechain_core/sidechain_core.dart';

class _Store implements KeyValueStore {
  final values = <String, String>{};

  @override
  Future<String?> getString(String key) async => values[key];

  @override
  Future<void> setString(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);

  @override
  Future<void> update(String key, String Function(String? current) change) async => values[key] = change(values[key]);
}

class _Conf extends ChangeNotifier implements BitcoinConfProvider {
  @override
  BitcoinNetwork network = BitcoinNetwork.BITCOIN_NETWORK_REGTEST;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Rpc extends MockThunderRPC {
  /// The answers, by method and txid.
  final answers = <String, Object?>{};
  bool finds = true;

  @override
  bool get findsTransactions => finds;

  @override
  Future<dynamic> callRAW(String method, [dynamic params]) async {
    final answer = answers['$method ${(params as List).single}'];
    return answer is Exception ? throw answer : answer;
  }
}

const _transaction = {
  'outputs': [
    {
      'address': 'change',
      'content': {'Value': 1378000},
    },
    {
      'address': 'mine',
      'content': {
        'Withdrawal': {'value': 300000, 'main_fee': 10000, 'main_address': 'bcrt1qa'},
      },
    },
  ],
};

void main() {
  late _Rpc rpc;
  late _Store store;
  late _Conf conf;
  late SentWithdrawals sent;

  setUp(() {
    rpc = _Rpc();
    store = _Store();
    conf = _Conf();
    GetIt.I
      ..registerSingleton<ClientSettings>(
        ClientSettings(
          store: store,
          log: Logger(level: Level.off),
        ),
      )
      ..registerSingleton<BinaryProvider>(MockBinaryProvider())
      ..registerSingleton<BitcoinConfProvider>(conf);
    sent = SentWithdrawals(rpc, 'w1');
  });

  tearDown(GetIt.I.reset);

  test('a withdrawal waits until a block takes it', () async {
    await sent.add('aa');
    rpc.answers['get_transaction aa'] = {'tx': _transaction, 'block_hash': null};
    const waiting = [MyWithdrawal(outpoint: 'aa:1', mainAddress: 'bcrt1qa', valueSats: 300000, mainFeeSats: 10000)];
    expect(await sent.waiting(), waiting);
    expect(await SentWithdrawals(rpc, 'w1').waiting(), waiting, reason: 'the record is on the disk');

    rpc.answers['get_transaction aa'] = {'tx': _transaction, 'block_hash': 'b1'};
    expect(await sent.waiting(), isEmpty);
    expect(store.values.values.single, '{}');
  });

  test('a withdrawal that the node dropped goes away', () async {
    await sent.add('aa');
    expect(await sent.waiting(), isEmpty);
    expect(store.values.values.single, '{}');
  });

  test('a failed read keeps the record', () async {
    await sent.add('aa');
    rpc.answers['get_transaction aa'] = Exception('connection refused');
    await expectLater(sent.waiting(), throwsException);
    rpc.answers['get_transaction aa'] = {'tx': _transaction, 'block_hash': null};
    expect(await sent.waiting(), hasLength(1));
  });

  test('another wallet and another network have their own record', () async {
    await sent.add('aa');
    rpc.answers['get_transaction aa'] = {'tx': _transaction, 'block_hash': null};
    expect(await SentWithdrawals(rpc, 'w2').waiting(), isEmpty);
    conf.network = BitcoinNetwork.BITCOIN_NETWORK_SIGNET;
    expect(await sent.waiting(), isEmpty);
    conf.network = BitcoinNetwork.BITCOIN_NETWORK_REGTEST;
    expect(await sent.waiting(), hasLength(1));
  });

  test('BitAssets tells the block of a transaction in another call', () async {
    await sent.add('aa');
    rpc.answers['get_transaction aa'] = _transaction;
    rpc.answers['get_transaction_info aa'] = {'fee_sats': 10, 'confirmations': null};
    expect(await sent.waiting(), hasLength(1));
    rpc.answers['get_transaction_info aa'] = {'fee_sats': 10, 'confirmations': 1};
    expect(await sent.waiting(), isEmpty);
  });

  test('a node with no get_transaction gets no record', () async {
    rpc.finds = false;
    await sent.add('aa');
    expect(store.values, isEmpty);
  });

  test('a withdrawal that the node lists does not wait', () {
    const a = MyWithdrawal(outpoint: 'aa:0', mainAddress: 'x', valueSats: 1, mainFeeSats: 1);
    const b = MyWithdrawal(outpoint: 'bb:0', mainAddress: 'x', valueSats: 1, mainFeeSats: 1);
    expect(withoutListed(const [a, b], const [a]), const [b]);
  });
}
