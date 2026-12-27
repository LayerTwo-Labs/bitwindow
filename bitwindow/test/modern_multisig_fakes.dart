import 'dart:async';
import 'dart:convert';

import 'package:bitwindow/models/multisig_group.dart';
import 'package:bitwindow/models/multisig_transaction.dart';
import 'package:bitwindow/providers/hd_wallet_provider.dart';
import 'package:bitwindow/providers/multisig_provider.dart';
import 'package:bitwindow/widgets/create_multisig_modal.dart';
import 'package:connectrpc/connect.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/multisig/v1/multisig.pb.dart' as multisigpb;
import 'package:sidechain_core/gen/multisiglounge/v1/multisiglounge.pb.dart' as mlpb;
import 'package:sidechain_core/gen/orchestrator/v1/orchestrator.pb.dart' as orchestratorpb;

import 'fake_wallet_reader.dart';
import 'mocks/api_mock.dart';
import 'modern_wallet_fakes.dart';

const familyAddress = 'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq';

/// A tpub that passes the format check of a key.
const externalXpub =
    'tpubDCBWBScQPGv4Xk3JSbhw6wYYpayMjb2eAYyArpbSqQTbLDpphHGAetB6VQgVeftLML8vDSUEWcC2xDi3qJJ3YCDChJDvqVzpgoYSuT52MhJ';

class MultisigStore extends MockMultisigAPI {
  final groups = <String, multisigpb.MultisigGroup>{};
  final rows = <String, multisigpb.MultisigTransaction>{};
  final soloKeys = <multisigpb.SoloKey>[];
  String? failure;

  @override
  Future<List<multisigpb.MultisigGroup>> listGroups() async =>
      failure == null ? groups.values.toList() : throw Exception(failure);

  @override
  Future<multisigpb.MultisigGroup> saveGroup(multisigpb.MultisigGroup group) async => groups[group.id] = group;

  @override
  Future<List<multisigpb.MultisigTransaction>> listTransactions({String? groupId}) async =>
      rows.values.where((tx) => groupId == null || tx.groupId == groupId).toList();

  @override
  Future<multisigpb.MultisigTransaction> getTransaction(String transactionId) async =>
      rows[transactionId] ?? (throw ConnectException(Code.notFound, 'transaction not found'));

  @override
  Future<multisigpb.MultisigTransaction> saveTransaction(multisigpb.MultisigTransaction transaction) async =>
      rows[transaction.id] = transaction;

  @override
  Future<void> addSoloKey(multisigpb.SoloKey key) async => soloKeys.add(key);
}

class FakeLounge implements OrchestratorMultisigLoungeRPC {
  final signed = <String>[];
  final broadcasts = <List<String>>[];
  final spends = <mlpb.CreateSpendPsbtRequest>[];
  final published = <String>[];
  String? failure;

  /// Holds a signature until the test completes it.
  Completer<void>? holdSign;

  void _check() {
    if (failure case final failure?) {
      throw Exception(failure);
    }
  }

  @override
  Future<mlpb.FindWalletKeysResponse> findWalletKeys({
    required mlpb.GroupData group,
    required String walletId,
  }) async => markedWalletKeys(group);

  @override
  Future<mlpb.SyncGroupResponse> syncGroup({required mlpb.GroupData group, required String walletId}) async =>
      switch (group.id) {
        'fa31' => mlpb.SyncGroupResponse(
          confirmedSats: Int64(125000000),
          utxoCount: 4,
          utxos: [
            for (final (i, sats) in [100000000, 25000000].indexed)
              mlpb.MultisigUtxo(txid: '${i}a' * 32, vout: i, amountSats: Int64(sats), safe: true),
          ],
        ),
        'c0de' => mlpb.SyncGroupResponse(confirmedSats: Int64(40000000), pendingSats: Int64(5000000), utxoCount: 1),
        _ => mlpb.SyncGroupResponse(),
      };

  @override
  Future<mlpb.RestoreHistoryResponse> restoreHistory({
    required mlpb.GroupData group,
    required String walletId,
  }) async => mlpb.RestoreHistoryResponse();

  @override
  Future<mlpb.BuildDescriptorsResponse> buildDescriptors(mlpb.MultisigGroup group, {String scriptType = ''}) async =>
      mlpb.BuildDescriptorsResponse(receiveDescriptor: 'receive', changeDescriptor: 'change');

  @override
  Future<mlpb.PublishGroupResponse> publishGroup({required mlpb.GroupData group, required String walletId}) async {
    _check();
    published.add(group.name);
    return mlpb.PublishGroupResponse(txid: 'ab' * 32);
  }

  @override
  Future<mlpb.SignTransactionResponse> signTransaction({
    required String psbtBase64,
    required mlpb.GroupData group,
    required String walletId,
  }) async {
    await holdSign?.future;
    _check();
    signed.add(psbtBase64);
    return mlpb.SignTransactionResponse(psbtBase64: 'signed-by-anna', addedSignatures: 1, isComplete: true);
  }

  @override
  Future<mlpb.ValidatePsbtResponse> validatePsbt({
    required String psbtBase64,
    required int requiredSigs,
    mlpb.MultisigGroup? group,
  }) async => mlpb.ValidatePsbtResponse(signedXpubs: [if (psbtBase64 == 'signed-by-anna') 'xpub-anna']);

  @override
  Future<mlpb.CombineAndBroadcastResponse> combineAndBroadcast({
    required List<String> psbts,
    required mlpb.GroupData group,
  }) async {
    _check();
    broadcasts.add(psbts);
    return mlpb.CombineAndBroadcastResponse(txid: 'cd' * 32);
  }

  @override
  Future<mlpb.CreateSpendPsbtResponse> createSpendPsbt({
    required mlpb.GroupData group,
    required String walletId,
    required List<mlpb.SpendDestination> destinations,
    double feeRateSatVb = 0,
    bool subtractFeeFromOutputs = false,
    List<mlpb.MultisigHistoryInput> heldInputs = const [],
  }) async {
    _check();
    spends.add(
      mlpb.CreateSpendPsbtRequest(
        destinations: destinations,
        subtractFeeFromOutputs: subtractFeeFromOutputs,
        heldInputs: heldInputs,
      ),
    );
    return mlpb.CreateSpendPsbtResponse(psbtBase64: 'new-draft', feeSats: Int64(282));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class MultisigOrchestrator extends FakeOrchestrator {
  final FakeLounge lounge = FakeLounge();
  int addresses = 0;

  @override
  OrchestratorMultisigLoungeRPC get multisigLounge => lounge;

  @override
  Future<orchestratorpb.CoreRawCallResponse> coreRawCall(
    String method, {
    String paramsJson = '',
    String wallet = '',
  }) async => orchestratorpb.CoreRawCallResponse(
    resultJson: jsonEncode(switch (method) {
      'getnewaddress' => (addresses++, familyAddress).$2,
      'listdescriptors' => {'descriptors': []},
      _ => {},
    }),
  );
}

class MultisigBitwindow extends MockAPI {
  MultisigBitwindow() : super(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD);

  final MultisigStore store = MultisigStore();

  @override
  MultisigAPI get multisig => store;
}

class MultisigHdWallet extends ChangeNotifier implements HDWalletProvider {
  int generated = 0;

  @override
  bool get isInitialized => true;

  @override
  String? get error => null;

  @override
  String? get mnemonic => 'abandon';

  @override
  Future<int> getNextAccountIndex([Set<int>? additionalUsedIndices]) async => 8000 + generated;

  @override
  Future<Map<String, String>> generateWalletXpub(int accountIndex, [bool isMainnet = false]) async {
    generated++;
    return {
      'xpub': '${isMainnet ? 'xpub' : 'tpub'}${externalXpub.substring(4)}',
      'derivation_path': "m/84'/1'/$accountIndex'",
      'fingerprint': 'd34db33f',
      'origin_path': "84'/1'/$accountIndex'",
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MultisigGroup _group(String id, String name, int m, List<String> owners, {double balance = 0, int utxos = 0}) =>
    MultisigGroup(
      id: id,
      name: name,
      n: owners.length,
      m: m,
      keys: [
        for (final (i, owner) in owners.indexed)
          MultisigKey(
            owner: owner,
            xpub: 'xpub-${owner.toLowerCase()}',
            derivationPath: "m/84'/1'/${8000 + i}'",
            isWallet: i == 0,
          ),
      ],
      created: 0,
      txid: '9f3c${'0' * 56}21a0',
      balance: balance,
      utxos: utxos,
      descriptorReceive: 'receive',
      descriptorChange: 'change',
    );

final familyGroup = _group('fa31', 'Family', 2, ['Anna', 'Bjorn', 'Clara'], balance: 1.25, utxos: 4);
final companyGroup = _group('c0de', 'Company', 1, ['Anna', 'Dora'], balance: 0.4, utxos: 1);

MultisigTransaction _transaction(
  String id,
  MultisigGroup group,
  TxStatus status, {
  Set<String> signed = const {},
  required double amount,
  required DateTime created,
  String? txid,
}) => MultisigTransaction(
  id: id,
  groupId: group.id,
  initialPSBT: 'draft-$id',
  keyPSBTs: [
    for (final key in group.keys)
      KeyPSBTStatus(
        keyId: key.xpub,
        psbt: signed.contains(key.owner) ? 'signed-${key.owner}' : 'draft-$id',
        isSigned: signed.contains(key.owner),
      ),
  ],
  status: status,
  type: TxType.withdrawal,
  created: created,
  broadcastTime: txid == null ? null : created.add(const Duration(hours: 1)),
  txid: txid,
  confirmations: txid == null ? 0 : 12,
  amount: amount,
  destination: familyAddress,
  fee: 0.00000282,
  inputs: const [],
  requiredSignatures: group.m,
);

typedef MultisigFakes = ({
  MultisigStore store,
  FakeLounge lounge,
  MultisigOrchestrator orchestrator,
  MultisigHdWallet hdWallet,
});

/// Puts two groups and three transactions over the fakes of registerWalletFakes.
Future<MultisigFakes> registerMultisigFakes({bool empty = false}) async {
  final bitwindow = MultisigBitwindow();
  final orchestrator = MultisigOrchestrator();
  final hdWallet = MultisigHdWallet();
  GetIt.I
    ..unregister<BitwindowRPC>()
    ..unregister<OrchestratorRPC>()
    ..unregister<HDWalletProvider>()
    ..registerSingleton<BitwindowRPC>(bitwindow)
    ..registerSingleton<OrchestratorRPC>(orchestrator)
    ..registerSingleton<HDWalletProvider>(hdWallet);
  if (!empty) {
    await MultisigStorage.saveGroups([familyGroup, companyGroup]);
    final today = DateTime.now();
    final noon = DateTime(today.year, today.month, today.day, 9, 12);
    await TransactionStorage.saveTransactions([
      _transaction('A41F', familyGroup, TxStatus.needsSignatures, signed: {'Bjorn'}, amount: 0.2, created: noon),
      _transaction(
        'B52E',
        companyGroup,
        TxStatus.readyForBroadcast,
        signed: {'Anna'},
        amount: 0.05,
        created: noon.subtract(const Duration(days: 1)),
      ),
      _transaction(
        'C63D',
        familyGroup,
        TxStatus.confirmed,
        signed: {'Anna', 'Clara'},
        amount: 0.75,
        created: DateTime(2026, 12, 2, 14),
        txid: 'ef' * 32,
      ),
    ]);
  }
  // The state of the lounge outlives a test.
  await MultisigStateManager().refreshData();
  return (
    store: bitwindow.store,
    lounge: orchestrator.lounge,
    orchestrator: orchestrator,
    hdWallet: hdWallet,
  );
}
