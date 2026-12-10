import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/wrappers.pb.dart';
import 'package:sidechain_core/gen/cusf/common/v1/common.pb.dart';
import 'package:sidechain_core/gen/cusf/mainchain/v1/validator.connect.client.dart';
import 'package:sidechain_core/gen/cusf/mainchain/v1/validator.pb.dart';
import 'package:sidechain_core/rpcs/enforcer_rpc.dart';
import 'package:sidechain_core/rpcs/rpc_sidechain.dart';
import 'package:sidechain_core/rpcs/thunder_utxo.dart';

/// The number of sidechain blocks after a failed bundle before the chain builds a new one.
const withdrawalBundleFailureGap = 4;

/// The mainchain weight of one withdrawal output in a bundle.
const withdrawalOutputWeight = 136;

enum BundleStatus { pending, paidOut, failed }

/// One withdrawal bundle as the mainchain saw it.
class BundleRecord {
  final String m6id;

  /// The mainchain height of the last submit, or of the block that decided the bundle.
  final int height;
  final BundleStatus status;
  final int? sequenceNumber;

  /// The M6 transaction. Only a paid-out bundle has one.
  final String transactionHex;

  /// The time of the mainchain block at [height], or null when the enforcer did not send it.
  final DateTime? time;

  const BundleRecord({
    required this.m6id,
    required this.height,
    required this.status,
    this.sequenceNumber,
    this.transactionHex = '',
    this.time,
  });

  /// The payouts of the M6 transaction, or null when the mainchain did not pay the bundle.
  BundlePayout? get payout => transactionHex.isEmpty ? null : bundlePayout(transactionHex);

  @override
  bool operator ==(Object other) =>
      other is BundleRecord &&
      other.m6id == m6id &&
      other.height == height &&
      other.status == status &&
      other.sequenceNumber == sequenceNumber &&
      other.transactionHex == transactionHex &&
      other.time == time;

  @override
  int get hashCode => Object.hash(m6id, height, status, sequenceNumber, transactionHex, time);
}

/// The withdrawals an M6 transaction paid out.
class BundlePayout {
  final int count;
  final int totalSats;

  const BundlePayout({required this.count, required this.totalSats});
}

/// The bundle history up to one mainchain block.
class WithdrawalHistoryCache {
  final List<BundleRecord> bundles;
  final String lastBlockHash;
  final int lastBlockHeight;
  final int activationHeight;

  /// The mainchain votes of each bundle that still waits for votes, by M6ID.
  final Map<String, int> votes;

  /// The votes a bundle needs to pay out, or 0 when the enforcer does not say.
  final int voteThreshold;

  const WithdrawalHistoryCache({
    required this.bundles,
    required this.lastBlockHash,
    required this.lastBlockHeight,
    required this.activationHeight,
    this.votes = const {},
    this.voteThreshold = 0,
  });
}

/// bundleEvents reads every withdrawal bundle event in [blocks], oldest first.
List<BundleRecord> bundleEvents(Iterable<GetTwoWayPegDataResponse_ResponseItem> blocks) {
  final out = <BundleRecord>[];
  for (final block in blocks) {
    if (!block.hasBlockInfo() || !block.hasBlockHeaderInfo()) {
      continue;
    }
    for (final event in block.blockInfo.events) {
      if (!event.hasWithdrawalBundle()) {
        continue;
      }
      final bundle = event.withdrawalBundle;
      final m6id = bundle.m6id.hex.value;
      final height = block.blockHeaderInfo.height;
      final time = block.blockHeaderInfo.hasTimestamp()
          ? DateTime.fromMillisecondsSinceEpoch(block.blockHeaderInfo.timestamp.toInt() * 1000)
          : null;
      switch (bundle.event.whichEvent()) {
        case WithdrawalBundleEvent_Event_Event.succeeded:
          final succeeded = bundle.event.succeeded;
          out.add(
            BundleRecord(
              m6id: m6id,
              height: height,
              status: BundleStatus.paidOut,
              sequenceNumber: succeeded.hasSequenceNumber() ? succeeded.sequenceNumber.value.toInt() : null,
              transactionHex: succeeded.hasTransaction() ? succeeded.transaction.hex.value : '',
              time: time,
            ),
          );
        case WithdrawalBundleEvent_Event_Event.failed:
          out.add(BundleRecord(m6id: m6id, height: height, status: BundleStatus.failed, time: time));
        case WithdrawalBundleEvent_Event_Event.submitted:
        case WithdrawalBundleEvent_Event_Event.notSet:
          out.add(BundleRecord(m6id: m6id, height: height, status: BundleStatus.pending, time: time));
      }
    }
  }
  return out;
}

/// mergeBundles applies [fresh] events on top of [existing], and sorts the result by height, then hash.
List<BundleRecord> mergeBundles(List<BundleRecord> existing, List<BundleRecord> fresh) {
  final byId = {for (final bundle in existing) bundle.m6id: bundle};
  for (final bundle in fresh) {
    final known = byId[bundle.m6id];
    if (known == null) {
      byId[bundle.m6id] = bundle;
      continue;
    }
    byId[bundle.m6id] = switch (bundle.status) {
      BundleStatus.paidOut || BundleStatus.failed => BundleRecord(
        m6id: known.m6id,
        height: known.height,
        status: bundle.status,
        sequenceNumber: bundle.sequenceNumber,
        transactionHex: bundle.transactionHex,
        time: known.time,
      ),
      // A bundle can be proposed again after it expires, at a new height.
      BundleStatus.pending => bundle,
    };
  }
  final out = byId.values.toList()
    ..sort((a, b) {
      final byHeight = a.height.compareTo(b.height);
      return byHeight != 0 ? byHeight : a.m6id.compareTo(b.m6id);
    });
  return out;
}

/// cacheOnChain is true when the last block of [cache] is in [headers], the ancestors of the tip.
bool cacheOnChain(WithdrawalHistoryCache cache, Iterable<BlockHeaderInfo> headers) {
  return headers.any(
    (h) => h.height == cache.lastBlockHeight && h.hasBlockHash() && h.blockHash.hex.value == cache.lastBlockHash,
  );
}

/// readWithdrawalHistory reads the bundle history of sidechain [slot] up to the mainchain tip.
/// It reads only the blocks after [cache] when the cached block is still on the active chain.
Future<WithdrawalHistoryCache> readWithdrawalHistory(
  ValidatorServiceClient validator,
  int slot,
  WithdrawalHistoryCache? cache,
) async {
  final tip = (await validator.getChainTip(GetChainTipRequest())).blockHeaderInfo;
  final tipHash = tip.blockHash.hex.value;
  if (cache != null && cache.lastBlockHash == tipHash) {
    return cache;
  }

  final sidechains = await validator.getSidechains(GetSidechainsRequest());
  final info = sidechains.sidechains
      .where((s) => s.hasSidechainNumber() && s.sidechainNumber.value == slot && s.hasActivationHeight())
      .firstOrNull;
  if (info == null) {
    throw StateError('sidechain $slot is not active on the mainchain');
  }
  final activation = info.activationHeight.value;
  if (tip.height < activation) {
    throw StateError('activation height $activation is above the mainchain tip ${tip.height}');
  }

  var reuse = false;
  if (cache != null &&
      cache.activationHeight == activation &&
      cache.lastBlockHeight > 0 &&
      cache.lastBlockHeight <= tip.height) {
    final headers = await validator.getBlockHeaderInfo(
      GetBlockHeaderInfoRequest(blockHash: tip.blockHash, maxAncestors: tip.height - cache.lastBlockHeight),
    );
    reuse = cacheOnChain(cache, headers.headerInfos);
  }

  final String start;
  final List<BundleRecord> existing;
  if (reuse) {
    start = cache!.lastBlockHash;
    existing = cache.bundles;
  } else {
    final headers = await validator.getBlockHeaderInfo(
      GetBlockHeaderInfoRequest(blockHash: tip.blockHash, maxAncestors: tip.height - activation),
    );
    final activationBlock = headers.headerInfos.where((h) => h.height == activation && h.hasBlockHash()).firstOrNull;
    if (activationBlock == null) {
      throw StateError('no block at activation height $activation');
    }
    start = activationBlock.blockHash.hex.value;
    existing = const [];
  }

  final pegData = await validator.getTwoWayPegData(
    GetTwoWayPegDataRequest(
      sidechainId: UInt32Value(value: slot),
      startBlockHash: ReverseHex(hex: StringValue(value: start)),
      endBlockHash: ReverseHex(hex: StringValue(value: tipHash)),
    ),
  );

  final (proposals, chainInfo) = await (
    validator.getWithdrawalBundleProposals(GetWithdrawalBundleProposalsRequest(sidechainId: UInt32Value(value: slot))),
    validator.getChainInfo(GetChainInfoRequest()),
  ).wait;

  return WithdrawalHistoryCache(
    bundles: mergeBundles(existing, bundleEvents(pegData.blocks)),
    lastBlockHash: tipHash,
    lastBlockHeight: tip.height,
    activationHeight: activation,
    votes: {
      for (final p in proposals.proposals)
        if (p.hasM6id() && p.hasVoteCount()) p.m6id.hex.value: p.voteCount.value,
    },
    voteThreshold: chainInfo.hasBip300Constants() ? chainInfo.bip300Constants.withdrawalBundleInclusionThreshold : 0,
  );
}

/// bundlePayout reads the payouts of an M6 transaction: every output after the treasury output
/// at index 0, except OP_RETURN outputs. Throws a [FormatException] on a malformed transaction.
BundlePayout bundlePayout(String transactionHex) {
  final reader = _TxReader(transactionHex);
  reader.skip(4);
  if (reader.peek() == 0) {
    reader.skip(2);
  }
  final inputs = reader.varInt();
  for (var i = 0; i < inputs; i++) {
    reader.skip(36);
    reader.skip(reader.varInt());
    reader.skip(4);
  }
  final outputs = reader.varInt();
  var count = 0;
  var total = 0;
  for (var i = 0; i < outputs; i++) {
    final value = reader.uint64();
    final scriptLength = reader.varInt();
    final firstByte = scriptLength > 0 ? reader.peek() : null;
    reader.skip(scriptLength);
    if (i == 0 || firstByte == 0x6a) {
      continue;
    }
    count++;
    total += value;
  }
  return BundlePayout(count: count, totalSats: total);
}

class _TxReader {
  final List<int> _bytes;
  int _at = 0;

  _TxReader(String hex) : _bytes = _decode(hex);

  static List<int> _decode(String hex) {
    final clean = hex.trim();
    if (clean.isEmpty || clean.length.isOdd) {
      throw const FormatException('transaction hex has an odd or zero length');
    }
    return [for (var i = 0; i < clean.length; i += 2) int.parse(clean.substring(i, i + 2), radix: 16)];
  }

  void _need(int n) {
    if (_at + n > _bytes.length) {
      throw const FormatException('transaction hex ends too early');
    }
  }

  int peek() {
    _need(1);
    return _bytes[_at];
  }

  void skip(int n) {
    _need(n);
    _at += n;
  }

  int _littleEndian(int n) {
    _need(n);
    var value = 0;
    for (var i = n - 1; i >= 0; i--) {
      value = (value << 8) | _bytes[_at + i];
    }
    _at += n;
    return value;
  }

  int uint64() => _littleEndian(8);

  int varInt() {
    final first = _littleEndian(1);
    return switch (first) {
      0xfd => _littleEndian(2),
      0xfe => _littleEndian(4),
      0xff => _littleEndian(8),
      _ => first,
    };
  }
}

/// bundleVotes shows the votes of a bundle against the votes it needs. [votes] is null for a decided bundle.
String bundleVotes(int? votes, int threshold) {
  if (votes == null) {
    return '—';
  }
  return threshold > 0 ? '$votes / $threshold' : '$votes';
}

/// awaitingVotes returns the newest bundle the mainchain holds and still votes on, or null.
BundleRecord? awaitingVotes(List<BundleRecord> bundles) {
  for (final bundle in bundles.reversed) {
    if (bundle.status == BundleStatus.pending) {
      return bundle;
    }
  }
  return null;
}

/// txidOrder reverses an M6ID from the consensus byte order the enforcer sends to the txid order a
/// sidechain node and its CLI read.
String txidOrder(String consensusHex) {
  final clean = consensusHex.trim();
  if (clean.length != 64 || !RegExp(r'^[0-9a-fA-F]+$').hasMatch(clean)) {
    throw FormatException('an M6ID has 64 hex characters', consensusHex);
  }
  return [for (var i = clean.length - 2; i >= 0; i -= 2) clean.substring(i, i + 2)].join().toLowerCase();
}

/// knownBundle reads the bundle out of a get_withdrawal_bundle answer. It returns null when the node
/// did not build the bundle, so it holds no withdrawals for it.
Map<String, dynamic>? knownBundle(Object? record) {
  if (record is! Map<String, dynamic>) {
    return null;
  }
  final info = record['info'];
  if (info is! Map<String, dynamic>) {
    return null;
  }
  final known = info['Known'];
  return known is Map<String, dynamic> ? known : null;
}

/// nextWithdrawalBundle describes when the chain builds its next bundle.
/// [blockCount] is the height of the next sidechain block; [lastFailedHeight] is 0 when no bundle failed.
String nextWithdrawalBundle({
  required bool pending,
  required int heightCreated,
  required int lastFailedHeight,
  required int blockCount,
}) {
  if (pending) {
    return heightCreated > 0 ? 'Pending since height $heightCreated' : 'Pending';
  }
  if (lastFailedHeight > 0) {
    final earliest = lastFailedHeight + withdrawalBundleFailureGap;
    if (earliest > blockCount) {
      final blocks = earliest - blockCount + 1;
      return 'In $blocks blocks';
    }
  }
  return 'Waiting for withdrawals';
}

/// withdrawalKey identifies one withdrawal by what it pays out.
String withdrawalKey(String mainAddress, int valueSats, int mainFeeSats) => '$mainAddress:$valueSats:$mainFeeSats';

/// myBundleWithdrawals returns the key of each withdrawal in a node's pending bundle JSON
/// whose sidechain output belongs to one of [walletAddresses]. A key shows once per withdrawal.
List<String> myBundleWithdrawals(Object? bundleJson, Set<String> walletAddresses) {
  if (bundleJson is! Map<String, dynamic>) {
    return const [];
  }
  final spent = bundleJson['spend_utxos'];
  if (spent is! List) {
    throw const FormatException('the bundle has no spend_utxos list');
  }
  final out = <String>[];
  for (final (_, output) in _spendPairs(spent)) {
    if (!walletAddresses.contains(output['address'])) {
      continue;
    }
    final payout = _payoutOf(output);
    if (payout == null) {
      continue;
    }
    out.add(withdrawalKey(payout.mainAddress, payout.valueSats, payout.mainFeeSats));
  }
  return out;
}

/// bundleOutpoints returns the outpoint of each output in a node's pending bundle JSON.
Set<String> bundleOutpoints(Object? bundleJson) {
  if (bundleJson is! Map<String, dynamic>) {
    return const {};
  }
  final spent = bundleJson['spend_utxos'];
  if (spent is! List) {
    throw const FormatException('the bundle has no spend_utxos list');
  }
  return {for (final (outpoint, _) in _spendPairs(spent)) Outpoint.fromJson(outpoint).id};
}

Iterable<(Map<String, dynamic>, Map<String, dynamic>)> _spendPairs(List<dynamic> spent) sync* {
  for (final pair in spent) {
    if (pair is! List || pair.length != 2 || pair[0] is! Map<String, dynamic> || pair[1] is! Map<String, dynamic>) {
      throw const FormatException('a spend_utxos entry is not an [outpoint, output] pair');
    }
    yield (pair[0] as Map<String, dynamic>, pair[1] as Map<String, dynamic>);
  }
}

/// One withdrawal of this wallet.
class MyWithdrawal {
  final String outpoint;
  final String mainAddress;
  final int valueSats;
  final int mainFeeSats;

  /// The M6ID of the bundle that paid it out, or null while the chain still holds it.
  final String? paidIn;

  const MyWithdrawal({
    required this.outpoint,
    required this.mainAddress,
    required this.valueSats,
    required this.mainFeeSats,
    this.paidIn,
  });

  @override
  bool operator ==(Object other) =>
      other is MyWithdrawal &&
      other.outpoint == outpoint &&
      other.mainAddress == mainAddress &&
      other.valueSats == valueSats &&
      other.mainFeeSats == mainFeeSats &&
      other.paidIn == paidIn;

  @override
  int get hashCode => Object.hash(outpoint, mainAddress, valueSats, mainFeeSats, paidIn);
}

typedef _Payout = ({String mainAddress, int valueSats, int mainFeeSats});

/// The payout of a withdrawal output, or null for any other output.
_Payout? _payoutOf(Map<String, dynamic> output) {
  final content = output['content'];
  if (content is! Map<String, dynamic>) {
    return null;
  }
  final payout = content['Withdrawal'] ?? content['BitcoinWithdrawal'];
  if (payout is! Map<String, dynamic>) {
    return null;
  }
  return (
    mainAddress: payout['main_address'] as String,
    valueSats: (payout['value_sats'] ?? payout['value']) as int,
    mainFeeSats: (payout['main_fee_sats'] ?? payout['main_fee']) as int,
  );
}

Map<String, dynamic> _pointed(Object? item) {
  if (item is! Map<String, dynamic> ||
      item['outpoint'] is! Map<String, dynamic> ||
      item['output'] is! Map<String, dynamic>) {
    throw const FormatException('an entry is not an {outpoint, output} pair');
  }
  return item;
}

/// unpaidWithdrawals returns the withdrawals in a node's get_wallet_utxos JSON.
List<MyWithdrawal> unpaidWithdrawals(Object? utxosJson) {
  if (utxosJson is! List) {
    throw const FormatException('the wallet UTXOs are not a list');
  }
  final out = <MyWithdrawal>[];
  for (final item in utxosJson) {
    final pointed = _pointed(item);
    final payout = _payoutOf(pointed['output'] as Map<String, dynamic>);
    if (payout == null) {
      continue;
    }
    out.add(
      MyWithdrawal(
        outpoint: Outpoint.fromJson(pointed['outpoint'] as Map<String, dynamic>).id,
        mainAddress: payout.mainAddress,
        valueSats: payout.valueSats,
        mainFeeSats: payout.mainFeeSats,
      ),
    );
  }
  return out;
}

/// paidWithdrawals returns the withdrawals a bundle paid out, from a node's get_stxos JSON.
List<MyWithdrawal> paidWithdrawals(Object? stxosJson) {
  if (stxosJson is! List) {
    throw const FormatException('the spent outputs are not a list');
  }
  final out = <MyWithdrawal>[];
  for (final item in stxosJson) {
    final pointed = _pointed(item);
    final spent = pointed['output'] as Map<String, dynamic>;
    final output = spent['output'];
    if (output is! Map<String, dynamic>) {
      throw const FormatException('a spent output has no output');
    }
    final payout = _payoutOf(output);
    final inpoint = spent['inpoint'];
    final bundle = inpoint is Map<String, dynamic> ? inpoint['Withdrawal'] : null;
    if (payout == null || bundle is! Map<String, dynamic>) {
      continue;
    }
    out.add(
      MyWithdrawal(
        outpoint: Outpoint.fromJson(pointed['outpoint'] as Map<String, dynamic>).id,
        mainAddress: payout.mainAddress,
        valueSats: payout.valueSats,
        mainFeeSats: payout.mainFeeSats,
        paidIn: bundle['m6id'] as String,
      ),
    );
  }
  return out;
}

/// WithdrawalHistoryProvider keeps the bundle history of this sidechain. It reads while a listener is attached.
class WithdrawalHistoryProvider extends ChangeNotifier {
  static const interval = Duration(seconds: 5);

  final ValidatorServiceClient Function() _validator;
  final int Function() _slot;

  WithdrawalHistoryCache? _cache;
  String? error;
  Timer? _timer;
  bool _reading = false;
  bool _disposed = false;

  WithdrawalHistoryProvider({ValidatorServiceClient Function()? validator, int Function()? slot})
    : _validator = validator ?? (() => GetIt.I.get<EnforcerRPC>().validator),
      _slot = slot ?? (() => GetIt.I.get<SidechainRPC>().chain.slot);

  /// True after the first read succeeded.
  bool get loaded => _cache != null;

  /// Every bundle, oldest first.
  List<BundleRecord> get bundles => _cache?.bundles ?? const [];

  /// The votes of the bundle with [m6id], or null when the mainchain no longer votes on it.
  int? votesOf(String m6id) => _cache?.votes[m6id];

  /// The votes a bundle needs to pay out, or 0 when the enforcer does not say.
  int get voteThreshold => _cache?.voteThreshold ?? 0;

  /// The pending bundle with the most votes, the newest on a tie, or null while no bundle has a vote.
  BundleRecord? get leading {
    BundleRecord? best;
    var bestVotes = 0;
    for (final bundle in bundles) {
      final votes = votesOf(bundle.m6id) ?? 0;
      if (bundle.status == BundleStatus.pending && votes > 0 && votes >= bestVotes) {
        best = bundle;
        bestVotes = votes;
      }
    }
    return best;
  }

  /// The hash a reader asked Withdrawal Explorer to show, until the explorer takes it.
  String? _revealed;

  /// Asks Withdrawal Explorer to show the bundle with [m6id].
  void reveal(String m6id) {
    _revealed = m6id;
    notifyListeners();
  }

  /// Returns the hash from [reveal] one time, or null.
  String? takeRevealed() {
    final out = _revealed;
    _revealed = null;
    return out;
  }

  /// find returns the bundle with hash [m6id], in either byte order, or null.
  BundleRecord? find(String m6id) {
    final wanted = m6id.trim().toLowerCase();
    return bundles.where((b) {
      final id = b.m6id.toLowerCase();
      return id == wanted || (id.length == 64 && txidOrder(id) == wanted);
    }).firstOrNull;
  }

  @override
  void addListener(VoidCallback listener) {
    final first = !hasListeners;
    super.addListener(listener);
    if (first) {
      unawaited(fetch());
      _timer = Timer.periodic(interval, (_) => fetch());
    }
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) {
      _timer?.cancel();
      _timer = null;
    }
  }

  Future<void> fetch() async {
    if (_reading) {
      return;
    }
    _reading = true;
    try {
      final next = await readWithdrawalHistory(_validator(), _slot(), _cache);
      if (_disposed) {
        return;
      }
      final changed = !identical(next, _cache) || error != null;
      _cache = next;
      error = null;
      if (changed) {
        notifyListeners();
      }
    } catch (e) {
      if (_disposed) {
        return;
      }
      error = e.toString();
      notifyListeners();
    } finally {
      _reading = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
