import 'package:bitwindow/models/multisig_group.dart';
import 'package:bitwindow/widgets/create_multisig_modal.dart';
import 'package:bitwindow/providers/multisig_provider.dart';
import 'package:connectrpc/connect.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/multisig/v1/multisig.pb.dart' as multisigpb;
import 'package:sidechain_core/gen/multisiglounge/v1/multisiglounge.pb.dart' as mlpb;
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart' as tspb;

import 'mocks/api_mock.dart';

const _sentTxid = 'aa00000000000000000000000000000000000000000000000000000000000000';
const _depositTxid = 'bb00000000000000000000000000000000000000000000000000000000000000';

/// Keeps rows by id, and refuses to move a row to another group, as the server does.
class _FakeMultisigAPI extends MockMultisigAPI {
  final rows = <String, multisigpb.MultisigTransaction>{};

  multisigpb.MultisigTransaction? row(String txid, {String groupId = 'g1'}) =>
      rows.values.where((t) => t.txid == txid && t.groupId == groupId).firstOrNull;

  @override
  Future<List<multisigpb.MultisigTransaction>> listTransactions({String? groupId}) async =>
      rows.values.where((t) => groupId == null || t.groupId == groupId).toList();

  @override
  Future<multisigpb.MultisigTransaction> getTransactionByTxid(String txid) async {
    final tx = rows.values.where((t) => t.txid == txid).firstOrNull;
    if (tx == null) {
      throw ConnectException(Code.notFound, 'transaction not found');
    }
    return tx;
  }

  @override
  Future<multisigpb.MultisigTransaction> saveTransaction(multisigpb.MultisigTransaction transaction) async {
    final old = rows[transaction.id];
    if (old != null && old.groupId != transaction.groupId) {
      throw ConnectException(
        Code.alreadyExists,
        'transaction ${transaction.id} already belongs to group ${old.groupId}',
      );
    }
    rows[transaction.id] = transaction;
    return transaction;
  }
}

class _FakeLounge implements OrchestratorMultisigLoungeRPC {
  List<mlpb.MultisigHistoryTx> history = [];

  @override
  Future<mlpb.RestoreHistoryResponse> restoreHistory({required mlpb.GroupData group, required String walletId}) async =>
      mlpb.RestoreHistoryResponse(transactions: history);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOrchestrator implements OrchestratorRPC {
  _FakeOrchestrator(this.multisigLounge);

  @override
  final OrchestratorMultisigLoungeRPC multisigLounge;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeBitwindow implements BitwindowRPC {
  _FakeBitwindow(this.multisig);

  @override
  final MultisigAPI multisig;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WalletReader extends ChangeNotifier implements WalletReaderProvider {
  @override
  String? get activeWalletId => 'w1';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MultisigGroup _makeGroup(String id) => MultisigGroup(
  id: id,
  name: 'group $id',
  n: 3,
  m: 2,
  keys: [
    for (final x in ['a', 'b', 'c'])
      MultisigKey(owner: x, xpub: 'xpub-$id-$x', derivationPath: "m/48'/1'/0'/2'", isWallet: false),
  ],
  created: 0,
);

final _group = _makeGroup('g1');

mlpb.MultisigHistoryTx _history(String txid, {required int confirmations, required String status}) =>
    mlpb.MultisigHistoryTx(
      txid: txid,
      confirmations: confirmations,
      status: status,
      amountSats: Int64(50000000),
      time: Int64(1700000000),
    );

void main() {
  late _FakeMultisigAPI api;
  late _FakeLounge lounge;

  setUp(() async {
    await GetIt.I.reset();
    api = _FakeMultisigAPI();
    lounge = _FakeLounge();
    GetIt.I.registerSingleton<BitwindowRPC>(_FakeBitwindow(api));
    GetIt.I.registerSingleton<OrchestratorRPC>(_FakeOrchestrator(lounge));
    GetIt.I.registerSingleton<WalletReaderProvider>(_WalletReader());
  });
  tearDown(() => GetIt.I.reset());

  test('a stored tx takes the status and confirmations of the node', () async {
    api.rows['local-id'] = multisigpb.MultisigTransaction(
      id: 'local-id',
      groupId: 'g1',
      txid: _sentTxid,
      status: multisigpb.TxStatus.TX_STATUS_BROADCASTED,
      type: multisigpb.TxType.TX_TYPE_WITHDRAWAL,
      requiredSignatures: 2,
    );
    lounge.history = [
      _history(_sentTxid, confirmations: 7, status: 'confirmed'),
      _history(_depositTxid, confirmations: 8, status: 'confirmed'),
    ];
    var notifications = 0;
    void count() => notifications++;
    multisigStoreChanges.addListener(count);
    addTearDown(() => multisigStoreChanges.removeListener(count));

    await MultisigStorage.restoreTransactionHistory(_group);
    expect(notifications, 1, reason: 'one restore starts one refresh');

    await MultisigStorage.restoreTransactionHistory(_group);
    expect(notifications, 1, reason: 'no change, no refresh');

    final tx = api.row(_sentTxid)!;
    expect(tx.status, multisigpb.TxStatus.TX_STATUS_CONFIRMED);
    expect(tx.confirmations, 7);
    expect(tx.id, 'local-id', reason: 'the local row stays the same row');
  });

  test('a group save tells the listeners to read the store again', () async {
    var notifications = 0;
    void count() => notifications++;
    multisigStoreChanges.addListener(count);
    addTearDown(() => multisigStoreChanges.removeListener(count));

    await MultisigStorage.saveGroups([_group]);

    expect(notifications, 1);
  });

  test('a new tx from the node needs m signatures, not n', () async {
    lounge.history = [_history(_depositTxid, confirmations: 1, status: 'broadcasted')];

    await MultisigStorage.restoreTransactionHistory(_group);

    final tx = api.row(_depositTxid)!;
    expect(tx.requiredSignatures, 2);
    expect(tx.confirmations, 1);
  });
  test('a new tx from the node marks only the keys that signed it', () async {
    lounge.history = [
      _history(_sentTxid, confirmations: 1, status: 'broadcasted')..signerKeyIndices.addAll([1, 2]),
      _history(_depositTxid, confirmations: 1, status: 'broadcasted')..isDeposit = true,
    ];

    await MultisigStorage.restoreTransactionHistory(_group);

    final sent = api.row(_sentTxid)!;
    expect(sent.keyPsbts.where((k) => k.isSigned).map((k) => k.keyId), ['xpub-g1-b', 'xpub-g1-c']);
    expect(sent.keyPsbts.firstWhere((k) => k.keyId == 'xpub-g1-a').hasSignedAt(), isFalse);
    expect(api.row(_depositTxid)!.keyPsbts.where((k) => k.isSigned), isEmpty);
  });

  test('restore saves the fee for a new withdrawal and repairs an old fee', () async {
    final history = _history(_sentTxid, confirmations: 7, status: 'confirmed')..feeSats = Int64(378);
    lounge.history = [history];

    await MultisigStorage.restoreTransactionHistory(_group);
    expect(api.row(_sentTxid)!.fee, closeTo(0.00000378, 1e-12));

    api.row(_sentTxid)!.fee = 0;
    await MultisigStorage.restoreTransactionHistory(_group);
    expect(api.row(_sentTxid)!.fee, closeTo(0.00000378, 1e-12));

    history.clearFeeSats();
    await MultisigStorage.restoreTransactionHistory(_group);
    expect(api.row(_sentTxid)!.fee, closeTo(0.00000378, 1e-12));
  });

  test('one tx that pays two groups shows in each group', () async {
    final other = _makeGroup('g2');
    lounge.history = [_history(_depositTxid, confirmations: 1, status: 'broadcasted')];

    await MultisigStorage.restoreTransactionHistory(_group);
    await MultisigStorage.restoreTransactionHistory(other);

    expect(api.row(_depositTxid, groupId: 'g1'), isNotNull);
    expect(api.row(_depositTxid, groupId: 'g2'), isNotNull);
    expect(await TransactionStorage.getTransactionsForGroup('g2'), hasLength(1));
  });

  test('a tx of another group does not change the row of this group', () async {
    api.rows['local-id'] = multisigpb.MultisigTransaction(
      id: 'local-id',
      groupId: 'g1',
      txid: _sentTxid,
      status: multisigpb.TxStatus.TX_STATUS_BROADCASTED,
      type: multisigpb.TxType.TX_TYPE_WITHDRAWAL,
      requiredSignatures: 2,
    );
    lounge.history = [_history(_sentTxid, confirmations: 1, status: 'broadcasted')..isDeposit = true];

    await MultisigStorage.restoreTransactionHistory(_makeGroup('g2'));

    expect(api.rows['local-id']!.groupId, 'g1');
    expect(api.row(_sentTxid, groupId: 'g2')!.type, multisigpb.TxType.TX_TYPE_DEPOSIT);
  });

  test('a replaced spend becomes voided', () async {
    api.rows['local-id'] = multisigpb.MultisigTransaction(
      id: 'local-id',
      groupId: 'g1',
      txid: _sentTxid,
      status: multisigpb.TxStatus.TX_STATUS_BROADCASTED,
      type: multisigpb.TxType.TX_TYPE_WITHDRAWAL,
      requiredSignatures: 2,
    );
    lounge.history = [_history(_sentTxid, confirmations: 0, status: 'conflicted')];

    await MultisigStorage.restoreTransactionHistory(_group);

    expect(api.rows['local-id']!.status, multisigpb.TxStatus.TX_STATUS_VOIDED);
  });

  group('drafts', () {
    const coin = 'cc00000000000000000000000000000000000000000000000000000000000000';
    multisigpb.MultisigTransaction draft(String id, {String destination = 'bcrt1qpayee'}) =>
        multisigpb.MultisigTransaction(
          id: id,
          groupId: 'g1',
          destination: destination,
          amount: 0.5,
          initialPsbt: 'unsigned-$id',
          status: multisigpb.TxStatus.TX_STATUS_NEEDS_SIGNATURES,
          type: multisigpb.TxType.TX_TYPE_WITHDRAWAL,
          requiredSignatures: 2,
          inputs: [multisigpb.UtxoDetail(txid: coin, vout: 1)],
          keyPsbts: [
            for (final x in ['a', 'b', 'c']) multisigpb.KeyPSBTStatus(keyId: 'xpub-g1-$x', psbt: 'unsigned-$id'),
          ],
        );
    mlpb.MultisigHistoryTx spend(String txid, {String status = 'broadcasted', int confirmations = 1}) =>
        _history(txid, confirmations: confirmations, status: status)
          ..signerKeyIndices.addAll([0, 2])
          ..destination = 'bcrt1qpayee'
          ..inputs.add(mlpb.MultisigHistoryInput(txid: coin, vout: 1));

    test('a draft that a cosigner sent becomes that tx, not a second row', () async {
      api.rows['D1'] = draft('D1');
      lounge.history = [spend(_sentTxid)];

      await MultisigStorage.restoreTransactionHistory(_group);

      expect(api.rows, hasLength(1));
      final tx = api.rows['D1']!;
      expect(tx.txid, _sentTxid);
      expect(tx.status, multisigpb.TxStatus.TX_STATUS_BROADCASTED);
      expect(tx.confirmations, 1);
      expect(tx.keyPsbts.where((k) => k.isSigned).map((k) => k.keyId), ['xpub-g1-a', 'xpub-g1-c']);
      expect(tx.keyPsbts.where((k) => k.psbt.isNotEmpty), isEmpty, reason: 'unsigned bytes are no signed export');
    });

    test('a draft on the same coins with another payee is not that tx', () async {
      api.rows['D1'] = draft('D1', destination: 'bcrt1qother');
      api.rows['D2'] = draft('D2');
      lounge.history = [spend(_sentTxid)];

      await MultisigStorage.restoreTransactionHistory(_group);

      expect(api.rows['D2']!.txid, _sentTxid);
      expect(api.rows['D1']!.status, multisigpb.TxStatus.TX_STATUS_VOIDED);
      expect(api.rows['D1']!.txid, isEmpty);
    });

    test('a draft whose coin another tx spent becomes voided', () async {
      api.rows['D1'] = draft('D1');
      api.rows['D2'] = draft('D2')..inputs.add(multisigpb.UtxoDetail(txid: coin, vout: 2));
      lounge.history = [spend(_sentTxid)];

      await MultisigStorage.restoreTransactionHistory(_group);

      expect(api.rows['D1']!.txid, _sentTxid);
      expect(api.rows['D2']!.status, multisigpb.TxStatus.TX_STATUS_VOIDED);
      expect(api.rows['D2']!.txid, isEmpty);
    });

    test('a replaced tx leaves the draft of its coin open', () async {
      api.rows['D1'] = draft('D1');
      lounge.history = [spend(_sentTxid, status: 'conflicted', confirmations: 0)];

      await MultisigStorage.restoreTransactionHistory(_group);

      expect(api.rows['D1']!.status, multisigpb.TxStatus.TX_STATUS_NEEDS_SIGNATURES);
      expect(api.row(_sentTxid), isNotNull, reason: 'the replaced tx shows as its own voided row');
    });
  });

  test('a spend to two addresses keeps each payee, and an old row gets them', () async {
    lounge.history = [
      _history(_sentTxid, confirmations: 1, status: 'broadcasted')
        ..destination = 'payee-a'
        ..payees.addAll([
          mlpb.MultisigHistoryPayee(address: 'payee-a', amountSats: Int64(10000000)),
          mlpb.MultisigHistoryPayee(address: 'payee-b', amountSats: Int64(40000000)),
        ]),
    ];

    await MultisigStorage.restoreTransactionHistory(_group);
    List<(String, int)> payees() => [for (final p in api.row(_sentTxid)!.payees) (p.address, p.amountSats.toInt())];
    expect(payees(), [('payee-a', 10000000), ('payee-b', 40000000)]);

    api.row(_sentTxid)!.payees.clear();
    await MultisigStorage.restoreTransactionHistory(_group);
    expect(payees(), [('payee-a', 10000000), ('payee-b', 40000000)]);

    final row = (await TransactionStorage.loadTransactions()).single;
    expect(row.payees.map((p) => p.amountSats).reduce((a, b) => a + b), (row.amount * 100000000).round());
  });

  test('a stored tx reads its times as local time', () async {
    final at = DateTime.utc(2026, 12, 14, 12, 18);
    api.rows['t1'] = multisigpb.MultisigTransaction(
      id: 't1',
      groupId: 'g1',
      created: tspb.Timestamp.fromDateTime(at),
      broadcastTime: tspb.Timestamp.fromDateTime(at),
      keyPsbts: [
        multisigpb.KeyPSBTStatus(keyId: 'xpub-g1-a', isSigned: true, signedAt: tspb.Timestamp.fromDateTime(at)),
      ],
    );

    final tx = (await TransactionStorage.loadTransactions()).single;

    for (final time in [tx.created, tx.broadcastTime!, tx.keyPSBTs.single.signedAt!]) {
      expect(time.isUtc, isFalse);
      expect(time, at.toLocal());
    }
  });
}
