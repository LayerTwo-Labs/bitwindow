import 'dart:async';

import 'package:collection/collection.dart';
import 'package:get_it/get_it.dart';
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart' as pb;
import 'package:sail_ui/sail_ui.dart';

/// How often the overview refreshes. A sidechain block arrives with a
/// mainchain block, so this only has to beat a reader's patience.
const explorerRefreshInterval = Duration(seconds: 3);

/// How often a quiet chain still redraws. Every page reads relative times, and
/// those follow the clock rather than the chain.
const explorerAgeInterval = Duration(minutes: 1);

/// ageRefreshDue is true when the page must redraw to keep its relative times
/// true, whatever the chain did.
bool ageRefreshDue(DateTime last, DateTime now) => now.difference(last) >= explorerAgeInterval;

/// ExplorerModel reads the chain through the orchestrator. A light client
/// answers from a hosted index, a full node from its own chain.
class ExplorerModel extends BaseViewModel {
  final SidechainRPC _sidechain = GetIt.I.get<SidechainRPC>();
  final OrchestratorRPC _orchestrator = GetIt.I.get<OrchestratorRPC>();

  /// chain is the key the orchestrator files this chain under.
  String get chain => _sidechain.chain.registryKey;

  pb.GetOverviewResponse? overview;
  String? readError;

  /// olderBlocks holds the pages a reader scrolled back to. The overview keeps
  /// the newest blocks, and these continue below them.
  final List<pb.Block> olderBlocks = [];

  Timer? _timer;

  /// _reading holds one read at a time. A slow answer must not land on top of
  /// a newer one.
  bool _reading = false;
  bool _readingOlder = false;
  bool _reachedGenesis = false;

  DateTime _lastDraw = DateTime.now();

  /// blocks are the newest blocks, then every page a reader scrolled back to.
  List<pb.Block> get blocks => [...?overview?.blocks, ...olderBlocks];

  /// reachedGenesis is true when no block sits below the last page.
  bool get reachedGenesis => _reachedGenesis;

  /// _trimOlderBlocks drops every cached page that no longer continues the
  /// newest blocks. A new block, or a reorg, breaks that boundary, and the
  /// pages below it read again.
  void _trimOlderBlocks(List<pb.Block> head) {
    if (head.isEmpty) {
      return;
    }
    var next = head.last.height - 1;
    final keep = <pb.Block>[];
    for (final block in olderBlocks) {
      if (block.height != next) {
        break;
      }
      keep.add(block);
      next--;
    }
    olderBlocks
      ..clear()
      ..addAll(keep);
    final last = keep.isNotEmpty ? keep.last : head.last;
    _reachedGenesis = last.height == 0;
  }

  /// loadOlderBlocks reads the page below the last block a reader can see.
  Future<void> loadOlderBlocks() async {
    if (_readingOlder || _reachedGenesis) {
      return;
    }
    final seen = blocks;
    if (seen.isEmpty || seen.last.height == 0) {
      _reachedGenesis = true;
      return;
    }
    _readingOlder = true;
    try {
      final page = await _orchestrator.explorer.listBlocks(
        chain,
        beforeHeight: seen.last.height - 1,
      );
      if (page.isEmpty) {
        _reachedGenesis = true;
      } else {
        olderBlocks.addAll(page);
        _reachedGenesis = page.last.height == 0;
      }
      notifyListeners();
    } catch (e) {
      readError = e.toString();
      notifyListeners();
    } finally {
      _readingOlder = false;
    }
  }

  ExplorerModel() {
    setShown(true);
  }

  /// Stops the refresh while the page is hidden. A page that shows again reads at once.
  void setShown(bool shown) {
    if (shown == (_timer != null)) {
      return;
    }
    if (!shown) {
      _timer!.cancel();
      _timer = null;
      return;
    }
    unawaited(refresh());
    _timer = Timer.periodic(explorerRefreshInterval, (_) => refresh());
  }

  Future<void> refresh() async {
    if (_reading) {
      return;
    }
    _reading = true;
    try {
      final next = await _orchestrator.explorer.getOverview(chain);
      if (overview?.writeToJson() != next.writeToJson()) {
        overview = next;
        _trimOlderBlocks(next.blocks);
        readError = null;
        _draw();
      } else if (readError != null) {
        readError = null;
        _draw();
      } else if (ageRefreshDue(_lastDraw, DateTime.now())) {
        _draw();
      }
    } catch (e) {
      readError = e.toString();
      notifyListeners();
    } finally {
      _reading = false;
    }
  }

  void _draw() {
    _lastDraw = DateTime.now();
    notifyListeners();
  }

  Future<pb.GetBlockResponse> block({String? hash, int? height}) {
    return _orchestrator.explorer.getBlock(chain, hash: hash, height: height);
  }

  Future<pb.Transaction> transaction(String txid) {
    return _orchestrator.explorer.getTransaction(chain, txid);
  }

  Future<String> signedTransaction(String txid) {
    return _orchestrator.explorer.getSignedTransaction(chain, txid);
  }

  Future<pb.RebroadcastTransactionResponse> rebroadcastTransaction(String txid) {
    return _orchestrator.explorer.rebroadcastTransaction(chain, txid);
  }

  Future<pb.BroadcastTransactionResponse> broadcastTransaction(String signedTransaction) {
    return _orchestrator.explorer.broadcastTransaction(chain, signedTransaction);
  }

  Future<pb.GetAddressResponse> address(String address) {
    return _orchestrator.explorer.getAddress(chain, address);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

/// WithdrawalsModel reads the bundle the chain proposes to the mainchain, and the bundle history.
class WithdrawalsModel extends BaseViewModel {
  final SidechainRPC _sidechain = GetIt.I.get<SidechainRPC>();
  final OrchestratorRPC _orchestrator = GetIt.I.get<OrchestratorRPC>();
  late final bool _ownsHistory = !GetIt.I.isRegistered<WithdrawalHistoryProvider>();
  late final WithdrawalHistoryProvider history = _ownsHistory
      ? WithdrawalHistoryProvider(slot: () => _sidechain.chain.slot)
      : GetIt.I.get<WithdrawalHistoryProvider>();

  String get chain => _sidechain.chain.registryKey;

  pb.GetWithdrawalsResponse? state;
  String? readError;

  /// The bundle the mainchain votes on while the chain proposes none. [state] then holds its withdrawals.
  BundleRecord? voting;

  /// Why the withdrawals of [voting] cannot be read.
  String? votingError;

  /// True shows only the withdrawals this wallet made.
  bool mineOnly = false;

  /// False holds [state] and [mine] as they were when the update stopped.
  bool following = true;

  /// The keys of this wallet's withdrawals in the current bundle, from [withdrawalKey].
  List<String> mine = const [];
  String? mineError;

  Timer? _timer;

  /// _reading holds one read at a time. A slow answer must not land on top of
  /// a newer one.
  bool _reading = false;

  WithdrawalsModel() {
    history.addListener(notifyListeners);
    unawaited(refresh());
    _timer = Timer.periodic(explorerRefreshInterval, (_) => refresh());
  }

  Future<void> setMineOnly(bool value) async {
    mineOnly = value;
    notifyListeners();
    if (value && following) {
      await _readMine();
      notifyListeners();
    }
  }

  /// Starts or stops the automatic update. A stop reads the wallet's withdrawals once, for the held bundle.
  Future<void> setFollowing(bool value) async {
    following = value;
    notifyListeners();
    if (value) {
      await refresh();
      return;
    }
    await _readMine();
    notifyListeners();
  }

  Future<void> _readMine() async {
    try {
      final voting = this.voting;
      final bundle = voting == null
          ? await _sidechain.callRAW('pending_withdrawal_bundle')
          : knownBundle(await _sidechain.callRAW('get_withdrawal_bundle', [txidOrder(voting.m6id)]));
      mine = myBundleWithdrawals(bundle, {...await _sidechain.getWalletAddresses()});
      mineError = null;
    } catch (e) {
      mineError = e.toString();
    }
  }

  /// The withdrawals of the bundle with [m6id], in the byte order the enforcer uses.
  Future<pb.WithdrawalBundle> readBundle(String m6id) async {
    final res = await _orchestrator.explorer.getWithdrawals(chain, m6id: m6id);
    return res.bundle;
  }

  Future<void> refresh() async {
    if (_reading || !following) {
      return;
    }
    _reading = true;
    try {
      var next = await _orchestrator.explorer.getWithdrawals(chain);
      final nextVoting = next.bundle.present ? null : awaitingVotes(history.bundles);
      String? nextVotingError;
      if (nextVoting != null) {
        try {
          next = await _orchestrator.explorer.getWithdrawals(chain, m6id: nextVoting.m6id);
        } catch (e) {
          nextVotingError = e.toString();
        }
      }
      final votingChanged = voting != nextVoting || votingError != nextVotingError;
      voting = nextVoting;
      votingError = nextVotingError;
      final (mineBefore, mineErrorBefore) = (mine, mineError);
      if (mineOnly) {
        await _readMine();
      }
      final mineChanged = !const ListEquality<String>().equals(mineBefore, mine) || mineErrorBefore != mineError;
      if (state?.writeToJson() != next.writeToJson() || mineChanged || votingChanged) {
        state = next;
        readError = null;
        notifyListeners();
      } else if (readError != null) {
        readError = null;
        notifyListeners();
      }
    } catch (e) {
      readError = e.toString();
      notifyListeners();
    } finally {
      _reading = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    history.removeListener(notifyListeners);
    if (_ownsHistory) {
      history.dispose();
    }
    super.dispose();
  }
}
