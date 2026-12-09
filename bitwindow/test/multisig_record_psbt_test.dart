import 'package:bitwindow/models/multisig_group.dart';
import 'package:bitwindow/models/multisig_transaction.dart';
import 'package:bitwindow/providers/multisig_provider.dart';
import 'package:bitwindow/widgets/create_multisig_modal.dart';
import 'package:connectrpc/connect.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/multisig/v1/multisig.pb.dart' as multisigpb;
import 'package:sidechain_core/gen/multisiglounge/v1/multisiglounge.pb.dart' as mlpb;

import 'fake_wallet_reader.dart';
import 'mocks/api_mock.dart';

class _FakeMultisigAPI extends MockMultisigAPI {
  final groups = <String, multisigpb.MultisigGroup>{};
  final rows = <String, multisigpb.MultisigTransaction>{};

  @override
  Future<List<multisigpb.MultisigGroup>> listGroups() async => groups.values.toList();

  @override
  Future<multisigpb.MultisigGroup> saveGroup(multisigpb.MultisigGroup group) async => groups[group.id] = group;

  @override
  Future<multisigpb.MultisigTransaction> getTransaction(String transactionId) async {
    final tx = rows[transactionId];
    if (tx == null) {
      throw ConnectException(Code.notFound, 'transaction not found');
    }
    return tx;
  }

  @override
  Future<multisigpb.MultisigTransaction> saveTransaction(multisigpb.MultisigTransaction transaction) async =>
      rows[transaction.id] = transaction;
}

/// Signs as the node would read the PSBT: each PSBT names the keys it holds a signature of.
class _FakeLounge implements OrchestratorMultisigLoungeRPC {
  final signers = <String, List<String>>{};

  @override
  Future<mlpb.FindWalletKeysResponse> findWalletKeys({required mlpb.GroupData group, required String walletId}) async =>
      markedWalletKeys(group);

  @override
  Future<mlpb.ValidatePsbtResponse> validatePsbt({
    required String psbtBase64,
    required int requiredSigs,
    mlpb.MultisigGroup? group,
  }) async {
    final keys = signers[psbtBase64] ?? const [];
    return mlpb.ValidatePsbtResponse(
      hasSignatures: keys.isNotEmpty,
      signatureCount: keys.length,
      signedXpubs: group == null ? const [] : keys,
    );
  }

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

final _group = MultisigGroup(
  id: 'g1',
  name: 'Shared',
  n: 3,
  m: 2,
  keys: [
    for (final x in ['a', 'b', 'c'])
      MultisigKey(owner: 'Key', xpub: 'xpub-$x', derivationPath: "m/84'/1'/0'", isWallet: x == 'a'),
  ],
  created: 0,
);

MultisigTransaction _draft(TxStatus status, {Set<String> signed = const {}, String? txid}) => MultisigTransaction(
  id: 'd1',
  groupId: _group.id,
  initialPSBT: 'initial',
  keyPSBTs: [
    for (final x in ['a', 'b', 'c'])
      KeyPSBTStatus(keyId: 'xpub-$x', psbt: 'initial', isSigned: signed.contains('xpub-$x')),
  ],
  type: TxType.withdrawal,
  created: DateTime(2026, 12, 9),
  amount: 0.2,
  destination: 'bcrt1qdest',
  fee: 0.00000019,
  inputs: const [],
  txid: txid,
  status: status,
  requiredSignatures: 2,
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
    GetIt.I.registerSingleton<WalletReaderProvider>(FakeWalletReader());
    await MultisigStorage.saveGroups([_group]);
  });

  tearDown(() => GetIt.I.reset());

  Future<MultisigTransaction> stored() async => (await TransactionStorage.getTransaction('d1'))!;
  Set<String> signedSlots(MultisigTransaction tx) => {
    for (final slot in tx.keyPSBTs)
      if (slot.isSigned) slot.keyId,
  };

  test('an unsigned PSBT keeps a draft that the wallet signed waiting for the other keys', () async {
    await TransactionStorage.saveTransaction(_draft(TxStatus.awaitingSignedPSBTs, signed: {'xpub-a'}));

    expect(await TransactionStorage.recordPSBT('d1', 'initial'), isEmpty);

    final tx = await stored();
    expect(tx.status, TxStatus.awaitingSignedPSBTs);
    expect(signedSlots(tx), {'xpub-a'});
  });

  test('a signature goes to the key that made it, not to a label', () async {
    await TransactionStorage.saveTransaction(_draft(TxStatus.needsSignatures));
    lounge.signers['signed-by-b'] = ['xpub-b'];

    expect(await TransactionStorage.recordPSBT('d1', 'signed-by-b'), {'xpub-b'});

    final tx = await stored();
    expect(signedSlots(tx), {'xpub-b'});
    expect(tx.status, TxStatus.needsSignatures, reason: 'the wallet key a still signs');
    expect(tx.keyPSBTs.firstWhere((k) => k.keyId == 'xpub-a').psbt, 'initial');
  });

  test('the wallet signature and one cosigner signature make the draft ready to combine', () async {
    await TransactionStorage.saveTransaction(_draft(TxStatus.needsSignatures));
    lounge.signers['signed-by-a'] = ['xpub-a'];
    lounge.signers['signed-by-c'] = ['xpub-c'];

    await TransactionStorage.recordPSBT('d1', 'signed-by-a');
    expect((await stored()).status, TxStatus.awaitingSignedPSBTs);

    await TransactionStorage.recordPSBT('d1', 'signed-by-c');
    final tx = await stored();
    expect(tx.status, TxStatus.readyToCombine);
    expect(signedSlots(tx), {'xpub-a', 'xpub-c'});
    expect(tx.signedPSBTs, unorderedEquals(['signed-by-a', 'signed-by-c']));
  });

  test('a PSBT for a broadcast transaction changes nothing', () async {
    await TransactionStorage.saveTransaction(_draft(TxStatus.broadcasted, signed: {'xpub-a', 'xpub-b'}, txid: 'aa'));
    lounge.signers['signed-by-c'] = ['xpub-c'];

    await expectLater(
      TransactionStorage.recordPSBT('d1', 'signed-by-c'),
      throwsA(isA<Exception>().having((e) => '$e', 'message', contains('broadcasted'))),
    );
    final tx = await stored();
    expect(tx.status, TxStatus.broadcasted);
    expect(signedSlots(tx), {'xpub-a', 'xpub-b'});
  });

  test('a draft keeps Ready to Broadcast when it has the signatures', () {
    final tx = _draft(TxStatus.readyForBroadcast, signed: {'xpub-a', 'xpub-b'});
    expect(tx.draftStatus(_group), TxStatus.readyForBroadcast);
    expect(_draft(TxStatus.needsSignatures, signed: {'xpub-b'}).draftStatus(_group), TxStatus.needsSignatures);
  });
}
