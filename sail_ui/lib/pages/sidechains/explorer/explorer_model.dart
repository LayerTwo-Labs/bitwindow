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

/// WithdrawalsModel holds the two views of the Qt Withdrawal Explorer: one bundle the mainchain knows
/// (Bundle Explorer), and the withdrawals the chain collects for its next bundle (Next Bundle).
class WithdrawalsModel extends BaseViewModel {
  final SidechainRPC _sidechain = GetIt.I.get<SidechainRPC>();
  final OrchestratorRPC _orchestrator = GetIt.I.get<OrchestratorRPC>();
  late final bool _ownsHistory = !GetIt.I.isRegistered<WithdrawalHistoryProvider>();
  late final WithdrawalHistoryProvider history = _ownsHistory
      ? WithdrawalHistoryProvider(slot: () => _sidechain.chain.slot)
      : GetIt.I.get<WithdrawalHistoryProvider>();

  String get chain => _sidechain.chain.registryKey;

  /// The hash of the bundle a reader selected, or null to show the chain's own bundle.
  String? selected;

  /// The shown bundle in txid order: the selected one, else the chain's own, else null.
  String? get shownId {
    final picked = selected;
    if (picked == null) {
      return history.current;
    }
    final record = history.find(picked);
    return record != null ? otherOrder(record.m6id) : picked.trim().toLowerCase();
  }

  /// What the mainchain saw of the shown bundle, or null.
  BundleRecord? get shownRecord => shownId == null ? null : history.find(shownId!);

  final Map<String, pb.WithdrawalBundle> _contents = {};
  final Map<String, String> _contentsErrors = {};
  final Set<String> _contentsReading = {};

  /// The withdrawals of the bundle with [m6id] in txid order, or null until the node answers.
  pb.WithdrawalBundle? contentsOf(String m6id) {
    final own = history.own?.bundle;
    return own != null && own.present && sameM6id(own.m6id, m6id) ? own : _contents[m6id];
  }

  /// Why the node cannot give the withdrawals of the bundle with [m6id].
  String? contentsErrorOf(String m6id) => _contentsErrors[m6id];

  /// The withdrawals the chain collects for its next bundle.
  pb.GetWithdrawalsResponse? next;
  String? nextError;

  /// True shows only the withdrawals this wallet made, in Next Bundle.
  bool mineOnly = false;

  /// The keys of this wallet's withdrawals in the next bundle, from [withdrawalKey].
  List<String> mine = const [];
  String? mineError;

  Timer? _timer;
  bool _disposed = false;

  /// _reading holds one read at a time. A slow answer must not land on top of
  /// a newer one.
  bool _reading = false;

  WithdrawalsModel() {
    selected = history.takeRevealed();
    history.addListener(_historyChanged);
    unawaited(refresh());
    _timer = Timer.periodic(explorerRefreshInterval, (_) => refresh());
  }

  void _historyChanged() {
    selected = history.takeRevealed() ?? selected;
    _readContents();
    notifyListeners();
  }

  /// The bundles the chain built, from its own node, oldest first.
  Future<List<OwnBundleRecord>> readOwnHistory() async =>
      ownBundleHistory(await _sidechain.callRAW('list_withdrawal_bundles'));

  /// Shows the chain's own bundle.
  void showCurrent() {
    selected = null;
    _readContents();
    notifyListeners();
  }

  /// Shows the bundle with [m6id].
  void select(String m6id) {
    selected = m6id;
    _readContents();
    notifyListeners();
  }

  Future<void> setMineOnly(bool value) async {
    mineOnly = value;
    notifyListeners();
    if (value) {
      await _readMine();
      notifyListeners();
    }
  }

  /// Reads the withdrawals of the shown bundle from the chain's own node.
  void _readContents() {
    final id = shownId;
    if (id != null && contentsOf(id) == null) {
      _readBundle(id);
    }
  }

  void _readBundle(String m6id) {
    if (_contents.containsKey(m6id) || _contentsReading.contains(m6id)) {
      return;
    }
    _contentsReading.add(m6id);
    _orchestrator.explorer
        .getWithdrawals(chain, m6id: otherOrder(m6id))
        .then(
          (res) {
            _contents[m6id] = res.bundle;
            _contentsErrors.remove(m6id);
          },
          onError: (Object e) {
            _contentsErrors[m6id] = e.toString();
          },
        )
        .whenComplete(() {
          _contentsReading.remove(m6id);
          if (!_disposed) {
            notifyListeners();
          }
        });
  }

  Future<void> _readMine() async {
    try {
      final bundle = await _sidechain.callRAW('pending_withdrawal_bundle');
      mine = myBundleWithdrawals(bundle, {...await _sidechain.getWalletAddresses()});
      mineError = null;
    } catch (e) {
      mineError = e.toString();
    }
  }

  Future<void> refresh() async {
    if (_reading) {
      return;
    }
    _reading = true;
    try {
      _readContents();
      final before = (next?.writeToJson(), nextError, mine, mineError);
      try {
        next = await _orchestrator.explorer.getWithdrawals(chain);
        nextError = null;
      } catch (e) {
        nextError = e.toString();
      }
      if (mineOnly) {
        await _readMine();
      }
      final after = (next?.writeToJson(), nextError, mine, mineError);
      if (before.$1 != after.$1 ||
          before.$2 != after.$2 ||
          !const ListEquality<String>().equals(before.$3, after.$3) ||
          before.$4 != after.$4) {
        notifyListeners();
      }
    } finally {
      _reading = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    history.removeListener(_historyChanged);
    if (_ownsHistory) {
      history.dispose();
    }
    super.dispose();
  }
}
