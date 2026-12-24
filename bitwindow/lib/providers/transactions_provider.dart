import 'package:sidechain_core/providers/network_scoped.dart';

import 'dart:async';

import 'package:collection/collection.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_app.dart';
import 'package:sidechain_core/settings/theme_settings.dart';
import 'package:sidechain_core/bitcoin.dart';
import 'package:sidechain_core/classes/rpc_connection.dart';
import 'package:sidechain_core/env.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;
import 'package:sidechain_core/providers/balance_provider.dart';
import 'package:sidechain_core/providers/wallet_reader_provider.dart';
import 'package:sidechain_core/rpcs/bitwindow_api.dart';
import 'package:sidechain_core/rpcs/orchestrator_rpc.dart';
import 'package:sidechain_core/rpcs/orchestrator_wallet_rpc.dart';

BmmBid _bmmBid(wmpb.BmmBid bid) => BmmBid(
  slot: bid.slot,
  criticalHash: bid.criticalHash,
  prevMainHash: bid.prevMainHash,
  lost: bid.lost,
);

/// The outputs a history row is about, the largest first. A send names what it
/// pays to others. A transfer inside the wallet names its own outputs.
@visibleForTesting
List<TransactionPayment> transactionPayments(List<wmpb.TransactionEntry> entries) {
  String output(wmpb.TransactionEntry e) => '${e.vout}:${e.address}';
  bool isSend(wmpb.TransactionEntry e) => e.category == 'send' || e.amountSats < Int64.ZERO;
  final sends = entries.where(isSend).toList();
  final credits = entries.whereNot(isSend).toList();
  final credited = credits.map(output).toSet();
  final toOthers = sends.where((e) => !credited.contains(output(e))).toList();
  final outputs = sends.isEmpty
      ? credits
      : toOthers.isEmpty
      ? sends
      : toOthers;
  return outputs
      .where((e) => e.address.isNotEmpty)
      .map((e) => TransactionPayment(address: e.address, amountSats: e.amountSats.abs()))
      .sorted((a, b) {
        final byAmount = b.amountSats.compareTo(a.amountSats);
        return byAmount != 0 ? byAmount : a.address.compareTo(b.address);
      });
}

/// The txids in [entries] whose OP_RETURN text the history shows. A BMM bid
/// and a deposit show their own status.
@visibleForTesting
List<String> opReturnTxids(List<wmpb.TransactionEntry> entries) {
  final own = entries.where((e) => e.hasBmmBid() || e.hasSidechainDeposit()).map((e) => e.txid).toSet();
  return entries.map((e) => e.txid).where((txid) => !own.contains(txid)).toSet().toList();
}

/// The transaction that took the place of each replaced txid in [entries].
@visibleForTesting
Map<String, String> replacementsFromEntries(List<wmpb.TransactionEntry> entries) => {
  for (final entry in entries) ...{
    for (final replaced in entry.replacedTxids) replaced: entry.txid,
    if (entry.replacementTxid.isNotEmpty) entry.txid: entry.replacementTxid,
  },
};

/// [notes], with the note of each replaced txid on the txs that took its place
/// and have no note of their own. The note of the newest replaced tx wins.
@visibleForTesting
Map<String, String> notesThroughReplacements(
  Map<String, String> notes,
  Map<String, String> replacements, {
  Map<String, Int64> times = const {},
}) {
  final out = {...notes};
  final oldestFirst = notes.entries.sortedBy<num>((e) => (times[e.key] ?? Int64.ZERO).toInt());
  for (final MapEntry(key: txid, value: note) in oldestFirst) {
    final seen = {txid};
    var next = replacements[txid];
    while (next != null && !notes.containsKey(next) && seen.add(next)) {
      out[next] = note;
      next = replacements[next];
    }
  }
  return out;
}

/// One row per txid, newest first. Core gives one entry per output, so the
/// entries of a txid add up to one transaction.
@visibleForTesting
List<WalletTransaction> walletTransactionsFromEntries(
  List<wmpb.TransactionEntry> entries,
  Map<String, String> notes, {
  Map<String, String> opReturnTexts = const {},
}) {
  final rowNotes = notesThroughReplacements(
    notes,
    replacementsFromEntries(entries),
    times: {for (final entry in entries) entry.txid: entry.time},
  );
  // A replaced or conflicted tx never confirms. Core gives a conflicted
  // tx a negative count, and the unsigned height field cannot hold it.
  final byTxid = groupBy(
    entries.where((tx) => tx.confirmations >= 0 && !tx.replacedByTxid),
    (tx) => tx.txid,
  );
  return byTxid.values
      .map(
        (group) => _walletTransaction(
          group,
          rowNotes[group.first.txid] ?? '',
          opReturnTexts[group.first.txid] ?? '',
        ),
      )
      .toList()
    ..sort(newestTransactionFirst);
}

WalletTransaction _walletTransaction(List<wmpb.TransactionEntry> entries, String note, String opReturnText) {
  final tx = entries.first;
  final payments = transactionPayments(entries);
  final address = payments.firstOrNull?.address ?? '';
  var received = Int64.ZERO;
  var sent = Int64.ZERO;
  var fee = Int64.ZERO;
  for (final entry in entries) {
    if (entry.amountSats > Int64.ZERO) {
      received += entry.amountSats;
    } else {
      sent -= entry.amountSats;
    }
    final entryFee = Int64((entry.fee.abs() * 100000000).round());
    fee = entryFee > fee ? entryFee : fee;
  }
  return WalletTransaction(
    txid: tx.txid,
    feeSats: fee,
    receivedSatoshi: received,
    sentSatoshi: sent,
    address: tx.hasSidechainDeposit() ? tx.sidechainDeposit.destination : address,
    addressLabel: entries.firstWhereOrNull((e) => e.address == address && e.label.isNotEmpty)?.label ?? '',
    payments: payments,
    note: note,
    opReturnText: opReturnText,
    warningMessage: entries.firstWhereOrNull((e) => e.warningMessage.isNotEmpty)?.warningMessage ?? '',
    immature: entries.any((e) => e.category == 'immature'),
    coinbase: entries.any((e) => const {'immature', 'generate', 'orphan'}.contains(e.category)),
    maturityConfirmations: entries.map((e) => e.maturityConfirmations).max,
    abandoned: entries.any((e) => e.abandoned),
    notInMempool: entries.any((e) => e.notInMempool),
    confirmations: tx.confirmations,
    confirmationTime: Confirmation(
      height: tx.blockHeight,
      // Unconfirmed txs have blockTime 0, which would sink them
      // to the bottom of the list (off-screen) until a block
      // lands. Fall back to the wallet tx time so pending txs
      // sort to the top and show immediately.
      timestamp: Timestamp(seconds: tx.blockTime != Int64.ZERO ? tx.blockTime : tx.time),
    ),
    bmmBid: tx.hasBmmBid() ? _bmmBid(tx.bmmBid) : null,
    depositRequest: tx.hasSidechainDeposit()
        ? DepositRequest(slot: tx.sidechainDeposit.slot, destination: tx.sidechainDeposit.destination)
        : null,
  );
}

/// Orders the history newest first. Blocks mined in one second share a time,
/// so the transaction with fewer confirmations comes first.
int newestTransactionFirst(WalletTransaction a, WalletTransaction b) {
  final byTime = b.confirmationTime.timestamp.seconds.compareTo(a.confirmationTime.timestamp.seconds);
  if (byTime != 0) {
    return byTime;
  }
  final byConfirmations = a.confirmations.compareTo(b.confirmations);
  if (byConfirmations != 0) {
    return byConfirmations;
  }
  return b.txid.compareTo(a.txid);
}

/// [current] with the rows of [fresh], all wallet entries of new txs. Returns
/// null when nothing changes.
@visibleForTesting
List<WalletTransaction>? mergeNewestTransactions(
  List<WalletTransaction> current,
  List<wmpb.TransactionEntry> fresh, {
  bool onlyMissing = false,
}) {
  if (fresh.isEmpty) {
    return null;
  }
  final notes = {for (final tx in current) tx.txid: tx.note};
  final texts = {for (final tx in current) tx.txid: tx.opReturnText};
  final rows = {for (final tx in walletTransactionsFromEntries(fresh, notes, opReturnTexts: texts)) tx.txid: tx};
  final byTxid = {for (final tx in current) tx.txid: tx};
  var changed = false;
  for (final txid in fresh.map((e) => e.txid).toSet()) {
    if (onlyMissing && byTxid.containsKey(txid)) {
      continue;
    }
    final row = rows[txid];
    if (row == null) {
      changed |= byTxid.remove(txid) != null;
    } else if (byTxid[txid] != row) {
      byTxid[txid] = row;
      changed = true;
    }
  }
  if (!changed) {
    return null;
  }
  return byTxid.values.toList()..sort(newestTransactionFirst);
}

/// The first failed read of a pair that ran in parallel, so the error names its cause.
@visibleForTesting
Object readFailure(Object error) {
  if (error is ParallelWaitError<Object?, (AsyncError?, AsyncError?)>) {
    return (error.errors.$1 ?? error.errors.$2)?.error ?? error;
  }
  return error;
}

// because the class extends ChangeNotifier, any subscribers
// to this class will be notified of changes to new transactions
class TransactionProvider extends ChangeNotifier implements NetworkScoped {
  @override
  Future<void> onNetworkChanged() async {
    clear();
  }

  final Logger _log = GetIt.I.get<Logger>();
  BitwindowRPC get bitwindowd => GetIt.I.get<BitwindowRPC>();
  OrchestratorWalletRPC get orchestratorWallet => GetIt.I.get<OrchestratorRPC>().wallet;

  // The orchestrator reads a count of 0 as 100 rows, and the history must show every row.
  static const _allTransactionRows = 0x7fffffff;

  BalanceProvider get balanceProvider => GetIt.I.get<BalanceProvider>();
  WalletReaderProvider get _walletReader => GetIt.I.get<WalletReaderProvider>();

  String address = '';
  String addressDerivationPath = '';

  /// Why the last receive address read failed, or null. A boot error before
  /// the first address shows nothing, so the loading hint stays.
  String? get addressError => _addressReadError;
  String? _addressReadError;

  /// Why the wallet issued no new address, or null. A read of the same address keeps it.
  String? get issueError => _issueError;
  String? _issueError;

  /// The kind the user picked, or UNSPECIFIED to take the wallet's own. A
  /// wallet on an explicit path derives one kind only, and asking for another
  /// makes the backend refuse every poll.
  wmpb.AddressType _pickedAddressType = wmpb.AddressType.ADDRESS_TYPE_UNSPECIFIED;

  wmpb.AddressType get addressType {
    if (_pickedAddressType != wmpb.AddressType.ADDRESS_TYPE_UNSPECIFIED) {
      return _pickedAddressType;
    }
    // Classic receives on a legacy "1..." address when the wallet derives one.
    const legacy = wmpb.AddressType.ADDRESS_TYPE_LEGACY;
    if (SailApp.activeStyle == SailThemeStyle.classic && addressTypes.contains(legacy)) {
      return legacy;
    }
    return _walletReader.activeWallet?.defaultAddressType ?? wmpb.AddressType.ADDRESS_TYPE_UNSPECIFIED;
  }

  /// The kinds the Receive tab offers, in Classic as Legacy, SegWit, Taproot. One entry means no choice to make.
  List<wmpb.AddressType> get addressTypes {
    final types = _walletReader.activeWallet?.receiveAddressTypes ?? const <wmpb.AddressType>[];
    if (SailApp.activeStyle != SailThemeStyle.classic) {
      return types;
    }
    return types.sortedBy<num>((t) => _classicTypeOrder.contains(t) ? _classicTypeOrder.indexOf(t) : 99);
  }

  static const _classicTypeOrder = [
    wmpb.AddressType.ADDRESS_TYPE_LEGACY,
    wmpb.AddressType.ADDRESS_TYPE_SEGWIT,
    wmpb.AddressType.ADDRESS_TYPE_TAPROOT,
  ];
  List<WalletTransaction> walletTransactions = [];

  /// The transaction that took the place of each replaced wallet txid.
  Map<String, String> replacements = {};
  List<UnspentOutput> utxos = [];
  List<ReceiveAddress> receiveAddresses = [];
  bool initialized = false;

  /// True once the history of the active wallet was read. The other lists can come later.
  bool historyRead = false;

  /// True once the coins of the active wallet were read. An empty [utxos] before it says nothing.
  bool coinsRead = false;

  /// Why the last read of the coins failed, or null. [utxos] is not current then.
  String? coinsError;
  String? error;

  /// The clear count of the newest read in flight, or null. A read of a cleared wallet does not hold back the next.
  int? _readingClears;

  /// Balance frames with new txs, so a full read can tell that one came during it.
  int _freshFrames = 0;
  bool _refetchQueued = false;

  /// Counts the clears, so a read that began before one is not stored after it.
  int _clears = 0;
  Timer? _fetchTimer;

  /// A failed read tries again on each tick.
  static const _retryInterval = Duration(seconds: 5);

  /// Ticks with no fetch before a wallet that read cleanly reads again. A new
  /// block, a balance change, a wallet switch and each app action fetch at once.
  static const _fallbackTicks = 12;
  int _idleTicks = 0;

  /// Counts the starts and the ends of each issue, so an older read cannot undo one.
  int _addressIssues = 0;

  bool _listsRead = false;
  bool _addressRead = false;

  // A recreated transport abandons in-flight requests without ever completing
  // their futures, which would latch _readingClears for the rest of the session.
  static const _fetchTimeout = Duration(seconds: 30);

  String? _lastWalletId;

  TransactionProvider() {
    balanceProvider.addListener(fetch);
    balanceProvider.newestTransactions.addListener(_onNewestTransactions);
    _walletReader.addListener(_onWalletChanged);
    _startFetchingTimer();
  }

  /// Shows the entries of a balance frame before the full read ends.
  void _onNewestTransactions() {
    final newest = balanceProvider.newestTransactions.value;
    if (newest == null || !initialized || error != null) {
      return;
    }
    _freshFrames++;
    final fresh = replacementsFromEntries(newest);
    final newReplacement = fresh.entries.any((e) => replacements[e.key] != e.value);
    replacements = {...replacements, ...fresh};
    final merged = mergeNewestTransactions(walletTransactions, newest);
    if (merged != null) {
      walletTransactions = merged;
    }
    if (merged != null || newReplacement) {
      notifyListeners();
    }
  }

  // Another wallet's addresses must never linger while the new ones load.
  void _onWalletChanged() {
    final walletId = _walletReader.activeWalletId;
    if (walletId != _lastWalletId) {
      _lastWalletId = walletId;
      clear();
    }
    fetch();
  }

  void _startFetchingTimer() {
    fetch();

    if (Environment.isInTest) {
      return;
    }

    _fetchTimer = Timer.periodic(_retryInterval, (_) => tick());
  }

  @visibleForTesting
  void tick() {
    if (_listsRead && _addressRead && ++_idleTicks < _fallbackTicks) {
      return;
    }
    unawaited(fetch());
  }

  Future<void> setAddressType(wmpb.AddressType type) async {
    if (addressType == type) {
      return;
    }
    _pickedAddressType = type;
    address = '';
    addressDerivationPath = '';
    _addressReadError = null;
    _issueError = null;
    notifyListeners();
    await fetch();
  }

  void clear() {
    _clears++;
    walletTransactions = [];
    replacements = {};
    utxos = [];
    receiveAddresses = [];
    address = '';
    addressDerivationPath = '';
    _addressReadError = null;
    _issueError = null;
    _pickedAddressType = wmpb.AddressType.ADDRESS_TYPE_UNSPECIFIED;
    initialized = false;
    historyRead = false;
    coinsRead = false;
    coinsError = null;
    error = null;
    _refetchQueued = false;
    _listsRead = false;
    _addressRead = false;
    notifyListeners();
  }

  // call this function from anywhere to refetch transaction list
  Future<void> fetch() async {
    // A read of the same wallet in flight queues one more. A read of a cleared wallet does not wait for it.
    if (_readingClears == _clears) {
      _refetchQueued = true;
      return;
    }
    final clears = _clears;
    _readingClears = clears;
    _idleTicks = 0;
    final framesAtStart = _freshFrames;
    // The wallet or the network changed during the read, so its results are not of the active one.
    bool stale() => clears != _clears;

    try {
      // Prefer the streamed activeWalletId, but self-heal against a slow/broken
      // WatchWalletData stream by asking the backend directly.
      String? activeId = _walletReader.activeWalletId;
      if (activeId == null) {
        final status = await orchestratorWallet.getWalletStatus();
        if (status.state == wmpb.WalletState.WALLET_STATE_NO_WALLET || status.activeWalletId.isEmpty) {
          throw Exception('No active wallet');
        }
        activeId = status.activeWalletId;
        _log.i('TransactionProvider: recovered activeWalletId=$activeId via getWalletStatus');
      }
      final String walletId = activeId;

      // The receive address is local derivation, so it must not wait on the
      // chain-data batch below, which stalls whenever the indexer is down.
      unawaited(_updateReceiveAddress(walletId));

      // Run all updates in parallel
      final results = await Future.wait([
        update<(List<WalletTransaction>, Map<String, String>)>(
          (walletTransactions, replacements),
          () async {
            final (fetchedTransactions, notes) = await (
              orchestratorWallet.listTransactions(walletId: walletId, count: _allTransactionRows),
              bitwindowd.bitwindowd.listTransactionNotes(walletId: walletId),
            ).wait;
            final entries = fetchedTransactions.transactions;
            final dataTxids = opReturnTxids(entries);
            final texts = dataTxids.isEmpty
                ? const <String, String>{}
                : await bitwindowd.misc.listOPReturnTexts(dataTxids);
            return (
              walletTransactionsFromEntries(entries, notes, opReturnTexts: texts),
              replacementsFromEntries(entries),
            );
          },
          (v) {
            final (rows, read) = v;
            // A read that started before a frame does not hold its tx.
            if (_freshFrames == framesAtStart) {
              walletTransactions = rows;
              replacements = read;
              return;
            }
            final newest = balanceProvider.newestTransactions.value ?? [];
            walletTransactions = mergeNewestTransactions(rows, newest, onlyMissing: true) ?? rows;
            replacements = {...read, ...replacementsFromEntries(newest)};
          },
          equals: (a, b) =>
              const DeepCollectionEquality().equals(a.$1, b.$1) &&
              const MapEquality<String, String>().equals(a.$2, b.$2),
          stale: stale,
        ).then((changed) {
          if (!historyRead && !stale()) {
            historyRead = true;
            notifyListeners();
            return changed;
          }
          // A new transaction must not wait for the UTXO and address reads.
          if (changed && initialized && error == null) {
            notifyListeners();
            return false;
          }
          return changed;
        }),
        update<List<UnspentOutput>>(
          utxos,
          () async {
            final (fetchedUtxos, bitwindowdUtxos) = await (
              orchestratorWallet.listUnspent(walletId),
              bitwindowd.wallet.listUnspent(walletId),
            ).wait;
            final denials = {
              for (final utxo in bitwindowdUtxos)
                if (utxo.hasDenialInfo()) utxo.output: utxo.denialInfo,
            };
            final utxos = fetchedUtxos.utxos
                .map(
                  (utxo) => UnspentOutput(
                    output: '${utxo.txid}:${utxo.vout}',
                    address: utxo.address,
                    label: utxo.label,
                    valueSats: utxo.amountSats,
                    isChange: utxo.isChange,
                    receivedAt: utxo.hasReceivedAt() ? utxo.receivedAt : null,
                    derivationPath: utxo.derivationPath,
                    splittable: utxo.hasSplittable() ? utxo.splittable : null,
                    inputWeightUnits: utxo.inputWeightUnits,
                    confirmations: utxo.confirmations,
                    safe: utxo.safe,
                    denialInfo: denials['${utxo.txid}:${utxo.vout}'],
                  ),
                )
                .toList();
            utxos.sort((a, b) {
              final aTime = a.receivedAt.seconds;
              final bTime = b.receivedAt.seconds;
              if (aTime == bTime) {
                return b.output.compareTo(a.output);
              }
              return bTime.compareTo(aTime);
            });
            return utxos;
          },
          (v) => utxos = v,
          equals: const DeepCollectionEquality().equals,
          stale: stale,
        ).then(
          (changed) {
            if ((!coinsRead || coinsError != null) && !stale()) {
              coinsRead = true;
              coinsError = null;
              notifyListeners();
            }
            return changed;
          },
          onError: (Object e, StackTrace st) {
            if (!stale()) {
              coinsError = extractConnectException(e);
            }
            Error.throwWithStackTrace(e, st);
          },
        ),
        update<List<ReceiveAddress>>(
          receiveAddresses,
          () async {
            final fetchedAddresses = await orchestratorWallet.listReceiveAddresses(walletId);
            final addresses = fetchedAddresses.addresses
                .map(
                  (address) => ReceiveAddress(
                    address: address.address,
                    label: address.label,
                    currentBalanceSat: address.amountSats,
                    isChange: address.isChange,
                    lastUsedAt: address.lastUsedAt,
                    derivationPath: address.derivationPath,
                  ),
                )
                .toList();
            addresses.sort((a, b) {
              return a.address.compareTo(b.address);
            });
            return addresses;
          },
          (v) => receiveAddresses = v,
          equals: const DeepCollectionEquality().equals,
          stale: stale,
        ),
        () async {
          if (balanceProvider.streams(bitwindowd)) {
            return false;
          }
          final balance = await orchestratorWallet.getBalance(walletId);
          if (stale()) {
            return false;
          }
          balanceProvider.setBalance(
            bitwindowd,
            satoshiToBTC(balance.confirmedSats.round()),
            satoshiToBTC(balance.unconfirmedSats.round()),
          );
          return false;
        }(),
      ]).timeout(_fetchTimeout);

      if (stale()) {
        return;
      }

      _listsRead = true;
      // An empty wallet changes no list, and its first read still counts.
      if (results.any((changed) => changed) || error != null || !initialized) {
        initialized = true;
        error = null;
        notifyListeners();
      }
    } catch (caught) {
      if (stale()) {
        return;
      }
      _listsRead = false;
      final e = readFailure(caught);
      final shown = extractConnectException(e);
      if (shown != error) {
        if (!isExpectedBootError(e)) {
          _log.w('TransactionProvider: fetch failed: $e');
        }
        error = shown;
        notifyListeners();
      }
    } finally {
      if (_readingClears == clears) {
        _readingClears = null;
        if (_refetchQueued || stale()) {
          _refetchQueued = false;
          unawaited(fetch());
        }
      }
    }
  }

  /// Moves the wallet to the next receive address, and reads the lists that show it.
  Future<void> issueAddress() async {
    final walletId = _walletReader.activeWalletId;
    if (walletId == null) {
      return;
    }
    final requestedType = addressType;
    bool stale() => _walletReader.activeWalletId != walletId || addressType != requestedType;
    _addressIssues++;
    try {
      final next = await orchestratorWallet.issueAddress(walletId, addressType: requestedType);
      if (stale()) {
        return;
      }
      address = next.address;
      addressDerivationPath = next.derivationPath;
      _addressReadError = null;
      _issueError = null;
    } catch (e) {
      if (stale()) {
        return;
      }
      _log.w('TransactionProvider: issue address failed: $e');
      _issueError = extractConnectException(e);
      notifyListeners();
      return;
    } finally {
      _addressIssues++;
    }
    notifyListeners();
    await fetch();
  }

  Future<void> _updateReceiveAddress(String walletId) async {
    final requestedType = addressType;
    final issuesAtStart = _addressIssues;
    try {
      final changed = await update<({String address, String path})>(
        (address: address, path: addressDerivationPath),
        () async {
          final next = await orchestratorWallet.getNewAddress(walletId, addressType: requestedType);
          return (address: next.address, path: next.derivationPath);
        },
        (v) {
          // A wallet swap, a type change or a new address while this was in
          // flight would show the wrong address.
          if (_walletReader.activeWalletId != walletId ||
              addressType != requestedType ||
              _addressIssues != issuesAtStart) {
            return;
          }
          address = v.address;
          addressDerivationPath = v.path;
          _issueError = null;
        },
      );
      _addressRead = true;
      if (changed || _addressReadError != null) {
        _addressReadError = null;
        notifyListeners();
      }
      // The list read of this fetch can miss an address the backend issues.
      if (changed && receiveAddresses.none((a) => a.address == address)) {
        unawaited(fetch());
      }
    } catch (e) {
      _addressRead = false;
      if (_walletReader.activeWalletId != walletId || addressType != requestedType) {
        return;
      }
      final shown = address.isEmpty && isExpectedBootError(e) ? null : extractConnectException(e);
      if (shown != _addressReadError) {
        if (shown != null) {
          _log.w('TransactionProvider: address fetch failed: $shown');
        }
        _addressReadError = shown;
        notifyListeners();
      }
    }
  }

  Future<bool> update<T>(
    T currentValue,
    Future<T> Function() fetch,
    void Function(T) setValue, {
    bool Function(T a, T b)? equals,
    bool Function()? stale,
  }) async {
    final newValue = await fetch();
    if (stale?.call() ?? false) {
      return false;
    }
    final isEqual = equals != null ? equals(currentValue, newValue) : currentValue == newValue;

    if (!isEqual) {
      setValue(newValue);
      return true;
    }
    return false;
  }

  /// The note of [txid] in the listed wallet, or an empty text.
  String noteOf(String txid) => walletTransactions.firstWhereOrNull((tx) => tx.txid == txid)?.note ?? '';

  /// Saves the note of [txid] in [walletId], or in the listed wallet.
  Future<void> saveNote(String txid, String note, {String? walletId}) async {
    await bitwindowd.bitwindowd.setTransactionNote(
      txid,
      note,
      walletId: walletId ?? _walletReader.activeWalletId ?? '',
    );
    await fetch();
  }

  @override
  void dispose() {
    balanceProvider.removeListener(fetch);
    balanceProvider.newestTransactions.removeListener(_onNewestTransactions);
    _walletReader.removeListener(_onWalletChanged);
    _fetchTimer?.cancel();
    super.dispose();
  }
}
