import 'dart:async';

import 'package:bitwindow/models/multisig_group.dart';
import 'package:bitwindow/models/multisig_transaction.dart';
import 'package:bitwindow/widgets/create_multisig_modal.dart';
import 'package:connectrpc/connect.dart' show Code, ConnectException;
import 'package:fixnum/fixnum.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart' as tspb;
import 'package:logger/logger.dart';
import 'package:sidechain_core/gen/multisig/v1/multisig.pb.dart' as multisigpb;
import 'package:sidechain_core/gen/multisiglounge/v1/multisiglounge.pb.dart' as mlpb;
import 'package:sail_ui/sail_ui.dart';

OrchestratorMultisigLoungeRPC get _multisigLounge => GetIt.I.get<OrchestratorRPC>().multisigLounge;

mlpb.MultisigGroup _groupToLoungeProto(MultisigGroup group) {
  return mlpb.MultisigGroup(
    m: group.m,
    n: group.n,
    keys: group.keys.map(
      (k) => mlpb.MultisigKey(
        xpub: k.xpub,
        derivationPath: k.derivationPath,
        fingerprint: k.fingerprint ?? '',
        originPath: k.originPath ?? '',
        isWallet: k.isWallet,
      ),
    ),
  );
}

/// Builds the full GroupData wire message (with per-key derivation paths) used
/// by sign/combine/publish RPCs.
mlpb.GroupData multisigGroupToProto(MultisigGroup group) {
  return mlpb.GroupData(
    id: group.id,
    name: group.name,
    n: group.n,
    m: group.m,
    keys: group.keys.map(
      (k) => mlpb.GroupKey(
        owner: k.owner,
        xpub: k.xpub,
        derivationPath: k.derivationPath,
        fingerprint: k.fingerprint ?? '',
        originPath: k.originPath ?? '',
        isWallet: k.isWallet,
      ),
    ),
    created: Int64(group.created),
    descriptorReceive: group.descriptorReceive ?? '',
    descriptorChange: group.descriptorChange ?? '',
    watchWalletName: group.watchWalletName ?? '',
    txid: group.txid ?? '',
  );
}

/// Retained for API compatibility. No-op now that storage is backend-owned.
class FileOperationLock {
  static Future<T> withLock<T>(
    String lockKey,
    Future<T> Function() operation,
  ) async {
    return await operation();
  }
}

// Shared helper now lives in sail_ui as `bitcoindRpcCall`.
Future<dynamic> _coreRaw(String method, [List<dynamic>? params]) => bitcoindRpcCall(method, params: params);

class TransactionStatusManager {
  static Future<void> updateTransactionStatus({
    required String transactionId,
    required TxStatus newStatus,
    String? txid,
    DateTime? broadcastTime,
    int? confirmations,
    String? combinedPSBT,
    String? finalHex,
    String? reason,
  }) async {
    final transaction = await TransactionStorage.getTransaction(transactionId);

    if (transaction == null) {
      throw Exception('Transaction not found: $transactionId');
    }

    if (!_isValidStatusTransition(transaction.status, newStatus)) {
      throw Exception(
        'Invalid status transition from ${transaction.status} to $newStatus',
      );
    }

    final updatedTransaction = transaction.copyWith(
      status: newStatus,
      txid: txid ?? transaction.txid,
      broadcastTime: broadcastTime ?? transaction.broadcastTime,
      confirmations: confirmations ?? transaction.confirmations,
      combinedPSBT: combinedPSBT ?? transaction.combinedPSBT,
      finalHex: finalHex ?? transaction.finalHex,
    );

    await TransactionStorage.saveTransaction(updatedTransaction);
  }

  static bool _isValidStatusTransition(TxStatus from, TxStatus to) {
    if (from == to) {
      return true;
    }

    const validTransitions = {
      TxStatus.needsSignatures: [
        TxStatus.awaitingSignedPSBTs,
        TxStatus.readyToCombine,
        TxStatus.voided,
      ],
      TxStatus.awaitingSignedPSBTs: [TxStatus.readyToCombine, TxStatus.voided],
      // Combine+finalize+broadcast is one atomic orchestrator call, so a
      // readyToCombine tx jumps straight to broadcasted. readyForBroadcast stays
      // reachable from the single-shot signing path (psbt coordinator).
      TxStatus.readyToCombine: [
        TxStatus.broadcasted,
        TxStatus.readyForBroadcast,
        TxStatus.voided,
      ],
      TxStatus.readyForBroadcast: [TxStatus.broadcasted, TxStatus.voided],
      TxStatus.broadcasted: [TxStatus.confirmed, TxStatus.voided],
      TxStatus.confirmed: [TxStatus.completed],
    };
    return validTransitions[from]?.contains(to) ?? false;
  }
}

class PSBTValidator {
  /// Checks for partial signatures. If a group is set, each input must use that group.
  static Future<bool> hasAnySignatures(
    String psbtBase64,
    int totalKeysInGroup, {
    MultisigGroup? group,
  }) async {
    final res = await _multisigLounge.validatePsbt(
      psbtBase64: psbtBase64,
      requiredSigs: totalKeysInGroup,
      group: group == null ? null : _groupToLoungeProto(group),
    );
    if (res.error.isNotEmpty) {
      throw Exception('invalid PSBT: ${res.error}');
    }
    return res.hasSignatures;
  }
}

class BalanceManager {
  static WalletReaderProvider get _walletReader => GetIt.I<WalletReaderProvider>();

  /// Syncs a group's watch-only wallet server-side (creating it from the
  /// Phase-1 descriptors if missing), persists the confirmed balance + utxo
  /// count, then restores any new transaction history. Returns the pending
  /// balance in BTC.
  static Future<double> updateGroupBalance(MultisigGroup group) async {
    final lockKey = 'balance_${group.id}';

    return await FileOperationLock.withLock(lockKey, () async {
      final walletId = _walletReader.activeWalletId;
      if (walletId == null) {
        return 0.0;
      }

      final resp = await _multisigLounge.syncGroup(
        group: multisigGroupToProto(group),
        walletId: walletId,
      );

      final balanceBtc = resp.confirmedSats.toInt() / 100000000.0;
      await MultisigStorage.updateGroupBalance(
        group.id,
        balanceBtc,
        resp.utxoCount,
      );
      await MultisigStorage.restoreTransactionHistory(group);
      return resp.pendingSats.toInt() / 100000000.0;
    });
  }

  /// Syncs each group. Returns the pending balance of each group id.
  static Future<Map<String, double>> updateAllGroupBalances(
    List<MultisigGroup> groups,
  ) async {
    final pending = await Future.wait(groups.map(updateGroupBalance));
    return {for (final (i, group) in groups.indexed) group.id: pending[i]};
  }
}

class MultisigStateManager extends ChangeNotifier {
  static final MultisigStateManager _instance = MultisigStateManager._internal();
  factory MultisigStateManager() => _instance;
  MultisigStateManager._internal();

  List<MultisigGroup> _groups = [];
  List<MultisigTransaction> _transactions = [];
  MultisigGroup? _selectedGroup;
  bool _isLoading = false;
  String? _errorMessage;

  List<MultisigGroup> get groups => List.unmodifiable(_groups);
  List<MultisigTransaction> get transactions => List.unmodifiable(_transactions);
  MultisigGroup? get selectedGroup => _selectedGroup;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  MultisigGroup? findGroupById(String groupId) {
    try {
      return _groups.firstWhere((g) => g.id == groupId);
    } catch (e) {
      return null;
    }
  }

  void setSelectedGroup(MultisigGroup? group) {
    _selectedGroup = group;
    notifyListeners();
  }

  int _refreshes = 0;

  /// Reads the groups and transactions. A read that a newer read overtakes shows nothing.
  Future<void> refreshData() async {
    final refresh = ++_refreshes;
    _setLoading(true);

    List<MultisigGroup>? groups;
    List<MultisigTransaction>? transactions;
    Object? error;
    try {
      final stored = await MultisigStorage.loadGroups();
      var pending = <String, double>{};
      try {
        pending = await BalanceManager.updateAllGroupBalances(stored);
      } catch (e) {
        error = e;
      }
      // Read after the sync, which saves new balances and tx states.
      groups = [
        for (final group in await MultisigStorage.loadGroups()) group.copyWith(pendingBalance: pending[group.id] ?? 0),
      ];
      transactions = await TransactionStorage.loadTransactions();
    } catch (e) {
      error = e;
    }

    if (refresh != _refreshes) {
      return;
    }
    if (groups != null && transactions != null) {
      _groups = groups;
      _transactions = transactions;
    }
    _errorMessage = error?.toString();
    _setLoading(false);
    notifyListeners();
  }

  Future<void> addGroup(MultisigGroup group) async {
    return await FileOperationLock.withLock('add_group', () async {
      _groups.add(group);
      await MultisigStorage.saveGroups(_groups);
      notifyListeners();
    });
  }

  Future<void> updateGroup(MultisigGroup updatedGroup) async {
    return await FileOperationLock.withLock('update_group', () async {
      final index = _groups.indexWhere((g) => g.id == updatedGroup.id);
      if (index != -1) {
        _groups[index] = updatedGroup;
        await MultisigStorage.saveGroups(_groups);
        notifyListeners();
      }
    });
  }

  Future<void> addTransaction(MultisigTransaction transaction) async {
    return await FileOperationLock.withLock('add_transaction', () async {
      _transactions.add(transaction);
      await TransactionStorage.saveTransactions(_transactions);
      notifyListeners();
    });
  }

  void selectGroup(MultisigGroup? group) {
    _selectedGroup = group;
    notifyListeners();
  }

  void _setLoading(bool loading) => _isLoading = loading;
}

class SigningCoordinator extends ChangeNotifier {
  static final SigningCoordinator _instance = SigningCoordinator._internal();
  factory SigningCoordinator() => _instance;
  SigningCoordinator._internal();

  String? _currentlySigningTxId;
  bool _isSigningInProgress = false;

  String? get currentlySigningTxId => _currentlySigningTxId;
  bool get isSigningInProgress => _isSigningInProgress;

  Future<void> signTransaction({
    required String transactionId,
    required MultisigGroup group,
    required Future<void> Function() signFunction,
  }) async {
    if (_isSigningInProgress) {
      throw Exception('Another signing operation is in progress');
    }

    return await FileOperationLock.withLock('signing_$transactionId', () async {
      _isSigningInProgress = true;
      _currentlySigningTxId = transactionId;
      notifyListeners();

      try {
        await signFunction();

        await MultisigStateManager().refreshData();
      } finally {
        _isSigningInProgress = false;
        _currentlySigningTxId = null;
        notifyListeners();
      }
    });
  }
}

class MultisigTransactionNotifier extends ChangeNotifier {
  static final MultisigTransactionNotifier _instance = MultisigTransactionNotifier._internal();

  factory MultisigTransactionNotifier() => _instance;

  MultisigTransactionNotifier._internal();

  void notifyTransactionChange() {
    notifyListeners();
  }
}

class MultisigLogger {
  static final Logger _logger = GetIt.I.get<Logger>();

  static void info(String message) {
    _logger.i('[MULTISIG] $message');
  }

  static void error(String message) {
    _logger.e('[MULTISIG] $message');
  }
}

class MultisigDescriptorBuilder {
  static Future<MultisigDescriptors> buildWatchOnlyDescriptors(
    MultisigGroup group,
  ) async {
    final resp = await _multisigLounge.buildDescriptors(
      _groupToLoungeProto(group),
    );
    return MultisigDescriptors(
      receive: resp.receiveDescriptor,
      change: resp.changeDescriptor,
    );
  }
}

class MultisigDescriptors {
  final String receive;
  final String change;

  const MultisigDescriptors({required this.receive, required this.change});
}

class SigningResult {
  final String signedPsbt;
  final bool isComplete;
  final int signaturesAdded;

  SigningResult({
    required this.signedPsbt,
    required this.isComplete,
    required this.signaturesAdded,
  });
}

class MultisigRPCSigner {
  WalletReaderProvider get _walletReader => GetIt.I<WalletReaderProvider>();

  /// Signs a multisig PSBT server-side: the orchestrator derives the wallet's
  /// keys from its seed, builds the signing descriptor, and runs
  /// descriptorprocesspsbt. No mnemonic leaves the daemon.
  Future<SigningResult> signPSBT({
    required String psbtBase64,
    required MultisigGroup group,
  }) async {
    try {
      final walletId = _walletReader.activeWalletId;
      if (walletId == null) {
        throw Exception('No active wallet');
      }

      final resp = await _multisigLounge.signTransaction(
        psbtBase64: psbtBase64,
        group: multisigGroupToProto(group),
        walletId: walletId,
      );

      return SigningResult(
        signedPsbt: resp.psbtBase64,
        isComplete: resp.isComplete,
        signaturesAdded: resp.addedSignatures,
      );
    } catch (e) {
      throw Exception('Multisig PSBT signing failed: $e');
    }
  }
}

class TransactionStorage {
  static final _notifier = MultisigTransactionNotifier();
  static MultisigAPI get _api => GetIt.I.get<BitwindowRPC>().multisig;

  static Future<List<MultisigTransaction>> loadTransactions() async {
    try {
      final pbTxns = await _api.listTransactions();
      return pbTxns.map(_protoToTransaction).toList();
    } catch (e) {
      throw Exception('Failed to load transactions: $e');
    }
  }

  static Future<void> saveTransactions(
    List<MultisigTransaction> transactions,
  ) async {
    for (final tx in transactions) {
      await saveTransaction(tx);
    }
    _notifier.notifyTransactionChange();
  }

  static Future<void> saveTransaction(MultisigTransaction transaction) async {
    await _api.saveTransaction(_transactionToProto(transaction));
    _notifier.notifyTransactionChange();
  }

  /// Saves each transaction, then notifies one time, so a batch starts one refresh.
  static Future<void> saveChangedTransactions(
    List<MultisigTransaction> transactions,
  ) async {
    if (transactions.isEmpty) {
      return;
    }
    for (final tx in transactions) {
      await _api.saveTransaction(_transactionToProto(tx));
    }
    _notifier.notifyTransactionChange();
  }

  static MultisigTransactionNotifier get notifier => _notifier;

  static Future<MultisigTransaction?> getTransaction(
    String transactionId,
  ) async {
    try {
      final pb = await _api.getTransaction(transactionId);
      return _protoToTransaction(pb);
    } on ConnectException catch (e) {
      if (e.code == Code.notFound) {
        return null;
      }
      rethrow;
    }
  }

  static Future<List<MultisigTransaction>> getTransactionsForGroup(
    String groupId,
  ) async {
    final pbTxns = await _api.listTransactions(groupId: groupId);
    return pbTxns.map(_protoToTransaction).toList();
  }

  static Future<MultisigTransaction?> getTransactionByTxid(String txid) async {
    try {
      final pb = await _api.getTransactionByTxid(txid);
      return _protoToTransaction(pb);
    } on ConnectException catch (e) {
      if (e.code == Code.notFound) {
        return null;
      }
      rethrow;
    }
  }

  static Future<void> updateKeyPSBT(
    String transactionId,
    String keyId,
    String signedPSBT, {
    int? signatureThreshold,
    bool? isOwnedKey,
  }) async {
    final transaction = await getTransaction(transactionId);
    if (transaction == null) {
      throw Exception('Transaction not found: $transactionId');
    }
    if (transaction.status == TxStatus.voided) {
      throw Exception('Transaction $transactionId is voided');
    }

    final groups = await MultisigStorage.loadGroups();
    final group = groups.firstWhere(
      (g) => g.id == transaction.groupId,
      orElse: () => throw Exception('Group not found: ${transaction.groupId}'),
    );

    final isActuallySigned = await PSBTValidator.hasAnySignatures(
      signedPSBT,
      group.n,
    );

    final updatedKeyPSBTs = transaction.keyPSBTs.map((keyPSBT) {
      if (keyPSBT.keyId == keyId) {
        return KeyPSBTStatus(
          keyId: keyId,
          psbt: signedPSBT,
          isSigned: isActuallySigned, // Use RPC validation result instead of hardcoded true
          signedAt: isActuallySigned ? DateTime.now() : null,
        );
      }
      return keyPSBT;
    }).toList();

    final signedCount = updatedKeyPSBTs.where((k) => k.isSigned).length;
    final threshold = signatureThreshold ?? transaction.requiredSignatures;

    TxStatus newStatus;
    if (signedCount >= threshold) {
      newStatus = TxStatus.readyToCombine;
    } else if (isOwnedKey == true && signedCount > 0) {
      newStatus = TxStatus.awaitingSignedPSBTs;
    } else {
      newStatus = TxStatus.needsSignatures;
    }

    final updatedTransaction = transaction.copyWith(
      keyPSBTs: updatedKeyPSBTs,
      status: newStatus,
    );

    await saveTransaction(updatedTransaction);

    if (isOwnedKey == true) {
      await _storePSBTInGroup(
        transactionId,
        keyId,
        transaction.initialPSBT,
        signedPSBT,
      );
    }
  }

  static Future<void> _storePSBTInGroup(
    String transactionId,
    String keyId,
    String initialPSBT,
    String signedPSBT,
  ) async {
    final groups = await MultisigStorage.loadGroups();
    bool groupUpdated = false;

    final updatedGroups = groups.map((group) {
      if (group.transactionIds.contains(transactionId)) {
        final updatedKeys = group.keys.map((key) {
          if (key.xpub == keyId && key.isWallet) {
            final currentActivePSBTs = Map<String, String>.from(
              key.activePSBTs ?? {},
            );
            final currentInitialPSBTs = Map<String, String>.from(
              key.initialPSBTs ?? {},
            );

            currentActivePSBTs[transactionId] = signedPSBT;
            currentInitialPSBTs[transactionId] = initialPSBT;

            groupUpdated = true;
            return key.copyWith(
              activePSBTs: currentActivePSBTs,
              initialPSBTs: currentInitialPSBTs,
            );
          }
          return key;
        }).toList();

        if (groupUpdated) {
          return group.copyWith(keys: updatedKeys);
        }
      }
      return group;
    }).toList();

    if (groupUpdated) {
      await MultisigStorage.saveGroups(updatedGroups);
    }
  }

  static Future<void> cleanupPSBTFromGroup(String transactionId) async {
    try {
      final groups = await MultisigStorage.loadGroups();
      bool groupUpdated = false;

      final updatedGroups = groups.map((group) {
        if (group.transactionIds.contains(transactionId)) {
          final updatedKeys = group.keys.map((key) {
            if (key.isWallet &&
                (key.activePSBTs?.containsKey(transactionId) == true ||
                    key.initialPSBTs?.containsKey(transactionId) == true)) {
              final currentActivePSBTs = Map<String, String>.from(
                key.activePSBTs ?? {},
              );
              final currentInitialPSBTs = Map<String, String>.from(
                key.initialPSBTs ?? {},
              );

              currentActivePSBTs.remove(transactionId);
              currentInitialPSBTs.remove(transactionId);

              groupUpdated = true;
              return key.copyWith(
                activePSBTs: currentActivePSBTs.isEmpty ? null : currentActivePSBTs,
                initialPSBTs: currentInitialPSBTs.isEmpty ? null : currentInitialPSBTs,
              );
            }
            return key;
          }).toList();

          if (groupUpdated) {
            return group.copyWith(keys: updatedKeys);
          }
        }
        return group;
      }).toList();

      if (groupUpdated) {
        await MultisigStorage.saveGroups(updatedGroups);
      }
    } catch (e) {
      GetIt.I.get<Logger>().w('Failed to cleanup PSBT data: $e');
    }
  }

  static Future<void> addOrUpdateKeyPSBT(
    String transactionId,
    String keyId,
    String psbt,
    bool isSigned,
  ) async {
    final transaction = await getTransaction(transactionId);
    if (transaction == null) {
      throw Exception('Transaction not found: $transactionId');
    }
    if (transaction.status == TxStatus.voided) {
      throw Exception('Transaction $transactionId is voided');
    }

    final groups = await MultisigStorage.loadGroups();
    final group = groups.firstWhere(
      (g) => g.id == transaction.groupId,
      orElse: () => throw Exception('Group not found: ${transaction.groupId}'),
    );

    // Only the owning group's keys may hold a PSBT slot on its transaction. An
    // existing slot proves nothing: a wallet corrupted before this check holds
    // foreign slots already, so drop them instead of trusting them.
    bool isMember(String xpub) => group.keys.any((k) => k.xpub == xpub);
    if (!isMember(keyId)) {
      throw Exception('Key is not a member of group ${group.id}: $keyId');
    }

    final keyPSBTs = List<KeyPSBTStatus>.from(transaction.keyPSBTs)..removeWhere((k) => !isMember(k.keyId));
    final existingIndex = keyPSBTs.indexWhere((k) => k.keyId == keyId);

    final actualSignedStatus = await PSBTValidator.hasAnySignatures(
      psbt,
      group.n,
    );

    final newKeyPSBT = KeyPSBTStatus(
      keyId: keyId,
      psbt: psbt,
      isSigned: actualSignedStatus, // Use validated status instead of claimed status
      signedAt: actualSignedStatus ? DateTime.now() : null,
    );

    if (existingIndex != -1) {
      keyPSBTs[existingIndex] = newKeyPSBT;
    } else {
      keyPSBTs.add(newKeyPSBT);
    }

    final signedCount = keyPSBTs.where((k) => k.isSigned).length;
    final newStatus = signedCount >= group.m ? TxStatus.readyToCombine : TxStatus.needsSignatures;

    final updatedTransaction = transaction.copyWith(
      keyPSBTs: keyPSBTs,
      status: newStatus,
    );

    await saveTransaction(updatedTransaction);
  }

  // ─── Proto ↔ Model converters ─────────────────────────────────────

  static MultisigTransaction _protoToTransaction(
    multisigpb.MultisigTransaction pb,
  ) {
    return MultisigTransaction(
      id: pb.id,
      groupId: pb.groupId,
      initialPSBT: pb.initialPsbt,
      keyPSBTs: pb.keyPsbts
          .map(
            (kp) => KeyPSBTStatus(
              keyId: kp.keyId,
              psbt: kp.psbt.isEmpty ? null : kp.psbt,
              isSigned: kp.isSigned,
              signedAt: kp.hasSignedAt() ? kp.signedAt.toDateTime() : null,
            ),
          )
          .toList(),
      combinedPSBT: pb.combinedPsbt.isEmpty ? null : pb.combinedPsbt,
      finalHex: pb.finalHex.isEmpty ? null : pb.finalHex,
      txid: pb.txid.isEmpty ? null : pb.txid,
      status: _protoStatusToTxStatus(pb.status),
      type: pb.type == multisigpb.TxType.TX_TYPE_WITHDRAWAL ? TxType.withdrawal : TxType.deposit,
      created: pb.hasCreated() ? pb.created.toDateTime() : DateTime.now(),
      broadcastTime: pb.hasBroadcastTime() ? pb.broadcastTime.toDateTime() : null,
      amount: pb.amount,
      destination: pb.destination,
      fee: pb.fee,
      inputs: pb.inputs
          .map(
            (inp) => UtxoInfo(
              txid: inp.txid,
              vout: inp.vout,
              address: inp.address,
              amount: inp.amount,
              confirmations: inp.confirmations,
            ),
          )
          .toList(),
      confirmations: pb.confirmations,
      requiredSignatures: pb.requiredSignatures,
    );
  }

  static multisigpb.MultisigTransaction _transactionToProto(
    MultisigTransaction tx,
  ) {
    return multisigpb.MultisigTransaction(
      id: tx.id,
      groupId: tx.groupId,
      initialPsbt: tx.initialPSBT,
      keyPsbts: tx.keyPSBTs
          .map(
            (kp) => multisigpb.KeyPSBTStatus(
              keyId: kp.keyId,
              psbt: kp.psbt ?? '',
              isSigned: kp.isSigned,
              signedAt: kp.signedAt != null ? tspb.Timestamp.fromDateTime(kp.signedAt!) : null,
            ),
          )
          .toList(),
      combinedPsbt: tx.combinedPSBT ?? '',
      finalHex: tx.finalHex ?? '',
      txid: tx.txid ?? '',
      status: _txStatusToProto(tx.status),
      type: tx.type == TxType.withdrawal ? multisigpb.TxType.TX_TYPE_WITHDRAWAL : multisigpb.TxType.TX_TYPE_DEPOSIT,
      created: tspb.Timestamp.fromDateTime(tx.created),
      broadcastTime: tx.broadcastTime != null ? tspb.Timestamp.fromDateTime(tx.broadcastTime!) : null,
      amount: tx.amount,
      destination: tx.destination,
      fee: tx.fee,
      inputs: tx.inputs
          .map(
            (inp) => multisigpb.UtxoDetail(
              txid: inp.txid,
              vout: inp.vout,
              address: inp.address,
              amount: inp.amount,
              confirmations: inp.confirmations,
            ),
          )
          .toList(),
      confirmations: tx.confirmations,
      requiredSignatures: tx.requiredSignatures,
    );
  }

  static TxStatus _protoStatusToTxStatus(multisigpb.TxStatus s) {
    switch (s) {
      case multisigpb.TxStatus.TX_STATUS_NEEDS_SIGNATURES:
        return TxStatus.needsSignatures;
      case multisigpb.TxStatus.TX_STATUS_AWAITING_SIGNED_PSBTS:
        return TxStatus.awaitingSignedPSBTs;
      case multisigpb.TxStatus.TX_STATUS_READY_TO_COMBINE:
        return TxStatus.readyToCombine;
      case multisigpb.TxStatus.TX_STATUS_READY_FOR_BROADCAST:
        return TxStatus.readyForBroadcast;
      case multisigpb.TxStatus.TX_STATUS_BROADCASTED:
        return TxStatus.broadcasted;
      case multisigpb.TxStatus.TX_STATUS_CONFIRMED:
        return TxStatus.confirmed;
      case multisigpb.TxStatus.TX_STATUS_COMPLETED:
        return TxStatus.completed;
      case multisigpb.TxStatus.TX_STATUS_VOIDED:
        return TxStatus.voided;
      default:
        return TxStatus.needsSignatures;
    }
  }

  static multisigpb.TxStatus _txStatusToProto(TxStatus s) {
    switch (s) {
      case TxStatus.needsSignatures:
        return multisigpb.TxStatus.TX_STATUS_NEEDS_SIGNATURES;
      case TxStatus.awaitingSignedPSBTs:
        return multisigpb.TxStatus.TX_STATUS_AWAITING_SIGNED_PSBTS;
      case TxStatus.readyToCombine:
        return multisigpb.TxStatus.TX_STATUS_READY_TO_COMBINE;
      case TxStatus.readyForBroadcast:
        return multisigpb.TxStatus.TX_STATUS_READY_FOR_BROADCAST;
      case TxStatus.broadcasted:
        return multisigpb.TxStatus.TX_STATUS_BROADCASTED;
      case TxStatus.confirmed:
        return multisigpb.TxStatus.TX_STATUS_CONFIRMED;
      case TxStatus.completed:
        return multisigpb.TxStatus.TX_STATUS_COMPLETED;
      case TxStatus.voided:
        return multisigpb.TxStatus.TX_STATUS_VOIDED;
    }
  }
}

// WalletRPCManager is residual bitcoind-wallet glue for the one multisig path not
// yet on MultisigLoungeService: reading a watch wallet's getwalletinfo and minting
// a receive address for display (wallet_multisig_lounge). It loads the watch
// wallet on demand and forwards wallet-scoped Core RPCs. New multisig chain work
// should go through MultisigLoungeService, not here.
class WalletRPCManager {
  static final WalletRPCManager _instance = WalletRPCManager._internal();
  factory WalletRPCManager() => _instance;
  WalletRPCManager._internal();

  Future<T> withWallet<T>(
    String walletName,
    Future<T> Function() operation,
  ) async {
    if (!await isWalletLoaded(walletName)) {
      try {
        await loadWallet(walletName);
      } catch (e) {
        throw Exception(
          'Wallet $walletName does not exist and could not be loaded: $e',
        );
      }
    }

    return await operation();
  }

  Future<void> loadWallet(String walletName) async {
    try {
      final loadedWallets = await _coreRaw('listwallets', []);
      if (loadedWallets is List && loadedWallets.contains(walletName)) {
        return;
      }

      await _coreRaw('loadwallet', [walletName]);
    } catch (e) {
      if (e.toString().contains('already loaded')) {
        return;
      }
      GetIt.I.get<Logger>().e('Failed to load wallet $walletName: $e');
      rethrow;
    }
  }

  Future<T> callWalletRPC<T>(
    String walletName,
    String method,
    List<dynamic> params,
  ) async {
    final result = await bitcoindRpcCall(
      method,
      params: params,
      wallet: walletName,
    );
    return result as T;
  }

  Future<Map<String, dynamic>> getWalletInfo(String walletName) async {
    return await withWallet<Map<String, dynamic>>(walletName, () async {
      return await callWalletRPC<Map<String, dynamic>>(
        walletName,
        'getwalletinfo',
        [],
      );
    });
  }

  Future<String> getNewAddress(
    String walletName, {
    String? label,
    String? addressType,
  }) async {
    return await withWallet<String>(walletName, () async {
      final params = <dynamic>[];
      if (label != null) {
        params.add(label);
      }
      if (addressType != null) {
        params.add(addressType);
      }

      return await callWalletRPC<String>(walletName, 'getnewaddress', params);
    });
  }

  Future<bool> isWalletLoaded(String walletName) async {
    try {
      final loadedWallets = await _coreRaw('listwallets', []);
      return loadedWallets is List && loadedWallets.contains(walletName);
    } catch (e) {
      return false;
    }
  }
}

class MultisigStorage {
  static MultisigAPI get _api => GetIt.I.get<BitwindowRPC>().multisig;
  static WalletReaderProvider get _walletReader => GetIt.I<WalletReaderProvider>();

  /// The groups, with [MultisigKey.isWallet] set for the keys of the active wallet.
  static Future<List<MultisigGroup>> loadGroups() async {
    final groups = await _storedGroups();
    final walletId = _walletReader.activeWalletId;
    if (walletId == null) {
      return [for (final group in groups) _withoutWalletKeys(group)];
    }
    return Future.wait(groups.map((group) => groupForWallet(group, walletId)));
  }

  /// The groups as saved. The key flags belong to the wallet that saved them last.
  static Future<List<MultisigGroup>> _storedGroups() async {
    try {
      final pbGroups = await _api.listGroups();
      return pbGroups.map(_protoToGroup).toList();
    } catch (e) {
      throw Exception('Failed to load groups: $e');
    }
  }

  static MultisigGroup _withoutWalletKeys(MultisigGroup group) => group.keys.any((key) => key.isWallet)
      ? group.copyWith(
          keys: [for (final key in group.keys) key.copyWith(isWallet: false)],
        )
      : group;

  static Future<MultisigGroup> groupForWallet(
    MultisigGroup group,
    String walletId,
  ) async {
    final result = await _multisigLounge.findWalletKeys(
      group: multisigGroupToProto(group),
      walletId: walletId,
    );
    final owned = result.walletKeyIndices.toSet();
    if (group.keys.indexed.every(
      (entry) => entry.$2.isWallet == owned.contains(entry.$1),
    )) {
      return group;
    }
    return group.copyWith(
      keys: [
        for (final (index, key) in group.keys.indexed) key.copyWith(isWallet: owned.contains(index)),
      ],
    );
  }

  static Future<void> saveGroups(List<MultisigGroup> groups) async {
    for (final group in groups) {
      await _api.saveGroup(_groupToProto(group));
    }
  }

  static Future<void> updateGroupBalance(
    String groupId,
    double balance,
    int utxoCount,
  ) async {
    final groups = await _storedGroups();
    final groupIndex = groups.indexWhere((g) => g.id == groupId);

    if (groupIndex != -1) {
      final group = groups[groupIndex];
      final updatedGroup = group.copyWith(balance: balance, utxos: utxoCount);
      await _api.saveGroup(_groupToProto(updatedGroup));
    }
  }

  static Future<List<Map<String, dynamic>>> loadSoloKeys() async {
    try {
      final pbKeys = await _api.listSoloKeys();
      return pbKeys
          .map(
            (k) => {
              'xpub': k.xpub,
              'path': k.derivationPath,
              'fingerprint': k.fingerprint,
              'origin_path': k.originPath,
              'owner': k.owner,
            },
          )
          .toList();
    } catch (e) {
      return [];
    }
  }

  static Future<void> addSoloKey(Map<String, dynamic> keyData) async {
    try {
      await _api.addSoloKey(
        multisigpb.SoloKey(
          xpub: keyData['xpub'] as String? ?? '',
          derivationPath: keyData['path'] as String? ?? '',
          fingerprint: keyData['fingerprint'] as String? ?? '',
          originPath: keyData['origin_path'] as String? ?? '',
          owner: keyData['owner'] as String? ?? '',
        ),
      );
    } catch (e) {
      throw Exception('Failed to add solo key: $e');
    }
  }

  static Future<void> restoreTransactionHistory(MultisigGroup group) async {
    final walletId = _walletReader.activeWalletId;
    if (walletId == null) {
      return;
    }

    try {
      final resp = await _multisigLounge.restoreHistory(
        group: multisigGroupToProto(group),
        walletId: walletId,
      );

      final rows = await TransactionStorage.getTransactionsForGroup(group.id);
      final byTxid = {
        for (final row in rows)
          if (row.txid?.isNotEmpty ?? false) row.txid!: row,
      };
      final drafts = rows
          .where(
            (r) => (r.txid?.isEmpty ?? true) && r.status != TxStatus.voided,
          )
          .toList();
      final changed = <MultisigTransaction>[];
      for (final tx in resp.transactions) {
        final existingTx = byTxid[tx.txid];
        final fee = tx.hasFeeSats() ? tx.feeSats.toInt() / 100000000.0 : null;
        if (existingTx == null) {
          final draft = _draftOf(drafts, tx);
          if (draft == null) {
            changed.add(_historyToTransaction(group, tx, fee: fee ?? 0));
            continue;
          }
          drafts.remove(draft);
          changed.add(_adoptHistory(group, draft, tx, fee: fee ?? draft.fee));
          continue;
        }
        final status = _historyStatus(tx);
        final restoredFee = fee ?? existingTx.fee;
        if (existingTx.status != status ||
            existingTx.confirmations != tx.confirmations ||
            existingTx.fee != restoredFee) {
          changed.add(
            existingTx.copyWith(
              status: status,
              confirmations: tx.confirmations,
              fee: restoredFee,
            ),
          );
        }
      }
      final spentCoins = {
        for (final tx in resp.transactions)
          if (tx.status != 'conflicted')
            for (final i in tx.inputs) _outpoint(i.txid, i.vout),
      };
      for (final draft in drafts) {
        if (draft.inputs.any(
          (i) => spentCoins.contains(_outpoint(i.txid, i.vout)),
        )) {
          changed.add(draft.copyWith(status: TxStatus.voided));
        }
      }
      await TransactionStorage.saveChangedTransactions(changed);
      for (final row in changed) {
        if (row.status == TxStatus.voided || row.txid != null) {
          await TransactionStorage.cleanupPSBTFromGroup(row.id);
        }
      }
    } catch (e) {
      throw Exception('Transaction history restoration failed: $e');
    }
  }

  static String _outpoint(String txid, int vout) => '$txid:$vout';

  /// The unsent draft that [tx] is: the same coins, payee and amount. A cosigner signed and sent it.
  static MultisigTransaction? _draftOf(
    List<MultisigTransaction> drafts,
    mlpb.MultisigHistoryTx tx,
  ) {
    if (tx.status == 'conflicted' || tx.isDeposit || tx.inputs.isEmpty) {
      return null;
    }
    final spent = {for (final i in tx.inputs) _outpoint(i.txid, i.vout)};
    return drafts
        .where(
          (d) =>
              d.destination == tx.destination &&
              (d.amount * 100000000).round() == tx.amountSats.toInt() &&
              setEquals(
                d.inputs.map((i) => _outpoint(i.txid, i.vout)).toSet(),
                spent,
              ),
        )
        .firstOrNull;
  }

  /// [draft] with the chain data of [tx], the transaction it became.
  static MultisigTransaction _adoptHistory(
    MultisigGroup group,
    MultisigTransaction draft,
    mlpb.MultisigHistoryTx tx, {
    required double fee,
  }) {
    final time = DateTime.fromMillisecondsSinceEpoch(tx.time.toInt() * 1000);
    return draft.copyWith(
      txid: tx.txid,
      status: _historyStatus(tx),
      confirmations: tx.confirmations,
      fee: fee,
      finalHex: tx.finalHex.isEmpty ? null : tx.finalHex,
      broadcastTime: time,
      keyPSBTs: [
        for (final k in draft.keyPSBTs)
          if (k.isSigned || tx.signatureCount < group.m)
            k
          else
            KeyPSBTStatus(
              keyId: k.keyId,
              psbt: null,
              isSigned: true,
              signedAt: time,
            ),
      ],
    );
  }

  static TxStatus _historyStatus(mlpb.MultisigHistoryTx tx) => switch (tx.status) {
    'confirmed' => TxStatus.confirmed,
    'conflicted' => TxStatus.voided,
    _ => TxStatus.broadcasted,
  };

  /// The row id of a restored tx. One tx can pay many groups, and each group keeps its own row.
  static String historyRowId(String groupId, String txid) => '$txid:$groupId';

  static MultisigTransaction _historyToTransaction(
    MultisigGroup group,
    mlpb.MultisigHistoryTx tx, {
    required double fee,
  }) {
    final amount = tx.amountSats.toInt() / 100000000.0;
    final isSigned = tx.signatureCount >= group.m;
    final signedAt = isSigned ? DateTime.fromMillisecondsSinceEpoch(tx.time.toInt() * 1000) : null;
    final time = DateTime.fromMillisecondsSinceEpoch(tx.time.toInt() * 1000);

    return MultisigTransaction(
      id: historyRowId(group.id, tx.txid),
      groupId: group.id,
      initialPSBT: '',
      keyPSBTs: group.keys
          .map(
            (key) => KeyPSBTStatus(
              keyId: key.xpub,
              psbt: null,
              isSigned: isSigned,
              signedAt: signedAt,
            ),
          )
          .toList(),
      inputs: tx.inputs
          .map(
            (i) => UtxoInfo(
              txid: i.txid,
              vout: i.vout,
              amount: 0.0,
              confirmations: tx.confirmations,
              address: '',
            ),
          )
          .toList(),
      destination: tx.destination,
      amount: amount,
      status: _historyStatus(tx),
      type: tx.isDeposit ? TxType.deposit : TxType.withdrawal,
      created: time,
      fee: fee,
      confirmations: tx.confirmations,
      broadcastTime: time,
      finalHex: tx.finalHex.isEmpty ? null : tx.finalHex,
      txid: tx.txid,
      requiredSignatures: group.m,
    );
  }

  // ─── Proto ↔ Model converters ─────────────────────────────────────

  static MultisigGroup _protoToGroup(multisigpb.MultisigGroup pb) {
    return MultisigGroup(
      id: pb.id,
      name: pb.name,
      n: pb.n,
      m: pb.m,
      keys: pb.keys
          .map(
            (k) => MultisigKey(
              owner: k.owner,
              xpub: k.xpub,
              derivationPath: k.derivationPath,
              fingerprint: k.fingerprint.isEmpty ? null : k.fingerprint,
              originPath: k.originPath.isEmpty ? null : k.originPath,
              isWallet: k.isWallet,
              activePSBTs: k.activePsbts.isNotEmpty ? Map<String, String>.from(k.activePsbts) : null,
              initialPSBTs: k.initialPsbts.isNotEmpty ? Map<String, String>.from(k.initialPsbts) : null,
            ),
          )
          .toList(),
      created: pb.created.toInt(),
      txid: pb.txid.isEmpty ? null : pb.txid,
      descriptor: pb.baseDescriptor.isEmpty ? null : pb.baseDescriptor,
      descriptorReceive: pb.descriptorReceive.isEmpty ? null : pb.descriptorReceive,
      descriptorChange: pb.descriptorChange.isEmpty ? null : pb.descriptorChange,
      watchWalletName: pb.watchWalletName.isEmpty ? null : pb.watchWalletName,
      addresses: {
        'receive': pb.receiveAddresses
            .map(
              (a) => AddressInfo(index: a.index, address: a.address, used: a.used),
            )
            .toList(),
        'change': pb.changeAddresses
            .map(
              (a) => AddressInfo(index: a.index, address: a.address, used: a.used),
            )
            .toList(),
      },
      utxoDetails: pb.utxoDetails
          .map(
            (u) => UtxoInfo(
              txid: u.txid,
              vout: u.vout,
              address: u.address,
              amount: u.amount,
              confirmations: u.confirmations,
              scriptPubKey: u.scriptPubKey.isEmpty ? null : u.scriptPubKey,
              spendable: u.spendable,
              solvable: u.solvable,
              safe: u.safe,
            ),
          )
          .toList(),
      balance: pb.balance,
      utxos: pb.utxos,
      nextReceiveIndex: pb.nextReceiveIndex,
      nextChangeIndex: pb.nextChangeIndex,
      transactionIds: pb.transactionIds.toList(),
    );
  }

  static multisigpb.MultisigGroup _groupToProto(MultisigGroup g) {
    return multisigpb.MultisigGroup(
      id: g.id,
      name: g.name,
      n: g.n,
      m: g.m,
      keys: g.keys
          .map(
            (k) => multisigpb.MultisigKey(
              owner: k.owner,
              xpub: k.xpub,
              derivationPath: k.derivationPath,
              fingerprint: k.fingerprint ?? '',
              originPath: k.originPath ?? '',
              isWallet: k.isWallet,
              activePsbts: k.activePSBTs?.entries,
              initialPsbts: k.initialPSBTs?.entries,
            ),
          )
          .toList(),
      created: Int64(g.created),
      txid: g.txid ?? '',
      baseDescriptor: g.descriptor ?? '',
      descriptorReceive: g.descriptorReceive ?? '',
      descriptorChange: g.descriptorChange ?? '',
      watchWalletName: g.watchWalletName ?? '',
      receiveAddresses: (g.addresses['receive'] ?? [])
          .map(
            (a) => multisigpb.AddressInfo(
              index: a.index,
              address: a.address,
              used: a.used,
            ),
          )
          .toList(),
      changeAddresses: (g.addresses['change'] ?? [])
          .map(
            (a) => multisigpb.AddressInfo(
              index: a.index,
              address: a.address,
              used: a.used,
            ),
          )
          .toList(),
      utxoDetails: g.utxoDetails
          .map(
            (u) => multisigpb.UtxoDetail(
              txid: u.txid,
              vout: u.vout,
              address: u.address,
              amount: u.amount,
              confirmations: u.confirmations,
              scriptPubKey: u.scriptPubKey ?? '',
              spendable: u.spendable,
              solvable: u.solvable,
              safe: u.safe,
            ),
          )
          .toList(),
      balance: g.balance,
      utxos: g.utxos,
      nextReceiveIndex: g.nextReceiveIndex,
      nextChangeIndex: g.nextChangeIndex,
      transactionIds: g.transactionIds,
    );
  }
}
