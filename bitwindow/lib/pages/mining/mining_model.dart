import 'package:bitwindow/pages/mining/mining_page.dart';
import 'package:bitwindow/pages/mining/pools_tab.dart';
import 'package:bitwindow/providers/mining_pools_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/stratum/v1/stratum.pb.dart';

const soloTargetKey = 'solo';
const customTargetKey = 'custom';
const _poolKeyPrefix = 'pool:';
const _registryKeyPrefix = 'registry:';

const _soloDescription = 'Your node builds each block. A block that you find pays the full reward to you.';
const _poolDescription = 'The pool splits each block among its miners. You get smaller payouts more often.';
const _customDescription = 'Send the work to a Stratum pool that you type in.';

/// The time ranges of the hashrate chart, with the label of each.
const hashrateRanges = [
  (HashrateRange.HASHRATE_RANGE_HOUR, '1 h'),
  (HashrateRange.HASHRATE_RANGE_DAY, '24 h'),
  (HashrateRange.HASHRATE_RANGE_WEEK, '7 d'),
];

/// The dropdown key of a target the backend holds.
String targetKey(Target target) {
  return switch (target.kind) {
    TargetKind.TARGET_KIND_POOL => '$_poolKeyPrefix${target.poolId}',
    TargetKind.TARGET_KIND_CUSTOM => customTargetKey,
    _ => soloTargetKey,
  };
}

/// The status of a found block: immature until it has 100 confirmations.
String blockStatus(int confirmations) {
  if (confirmations < 0) {
    return 'Orphaned';
  }
  if (confirmations >= 100) {
    return 'Mature';
  }
  return 'Immature · $confirmations of 100';
}

/// chartLabels writes the time under the plot, oldest first.
List<String> chartLabels(List<HashratePoint> points, HashrateRange range) {
  if (points.isEmpty) {
    return const [];
  }
  String two(int n) => n.toString().padLeft(2, '0');
  String label(HashratePoint point) {
    final at = point.time.toDateTime().toLocal();
    if (range == HashrateRange.HASHRATE_RANGE_WEEK) {
      return '${two(at.day)}.${two(at.month)}';
    }
    return '${two(at.hour)}:${two(at.minute)}';
  }

  final steps = [0, points.length ~/ 4, points.length ~/ 2, points.length * 3 ~/ 4, points.length - 1];
  return [for (final i in steps) label(points[i])];
}

/// The label of a work mode, or a dash for a miner that has none.
String workModeLabel(WorkMode mode) {
  return switch (mode) {
    WorkMode.WORK_MODE_LOW => 'Low',
    WorkMode.WORK_MODE_MID => 'Mid',
    WorkMode.WORK_MODE_HIGH => 'High',
    _ => '—',
  };
}

/// The state of the Mining tab: the target of the work, its form and the errors.
class MiningModel extends ChangeNotifier {
  final StratumProvider stratum = GetIt.I.get<StratumProvider>();
  final MiningPoolsProvider shares = GetIt.I.get<MiningPoolsProvider>();

  final poolUrl = TextEditingController();
  final worker = TextEditingController();
  final password = TextEditingController(text: 'x');

  /// The target that the user picked, while the server still has another one.
  String? choice;

  /// Another page asked for a custom pool, so the form of a custom pool must open.
  bool customRequested = false;
  String? serverError;
  String? chartError;
  String? minerError;
  bool _savedCustomShown = false;
  bool _listening = false;
  bool _disposed = false;

  MiningModel() {
    MiningPage.requestedPoolUrl.addListener(_takeRequestedPool);
    _showSavedCustom();
    _takeRequestedPool();
  }

  GetStratumStatusResponse get status => stratum.status;

  /// Why the server does not work.
  String? get error => serverError ?? stratum.error ?? (status.error.isEmpty ? null : status.error);

  /// The server runs, and the work goes to the target that the page shows.
  bool get connected =>
      status.running && !(currentKey == customTargetKey && status.target.kind != TargetKind.TARGET_KIND_CUSTOM);

  /// A hidden tab drops its listeners, so the providers stop their full polls.
  void listen(bool shown) {
    if (shown == _listening) {
      return;
    }
    _listening = shown;
    if (shown) {
      stratum.addListener(_onChange);
      shares.addListener(_onChange);
      _showSavedCustom();
      return;
    }
    stratum.removeListener(_onChange);
    shares.removeListener(_onChange);
  }

  @override
  void notifyListeners() {
    if (!_disposed) {
      super.notifyListeners();
    }
  }

  @override
  void dispose() {
    listen(false);
    _disposed = true;
    MiningPage.requestedPoolUrl.removeListener(_takeRequestedPool);
    poolUrl.dispose();
    worker.dispose();
    password.dispose();
    super.dispose();
  }

  /// Shows the target of the server again, with its saved pool in the form.
  void dropDraft() {
    if (_disposed) {
      return;
    }
    if (stratum.status.target.kind == TargetKind.TARGET_KIND_CUSTOM) {
      _fillCustomFields();
    }
    clearChoice();
  }

  /// Shows the target of the server again.
  void clearChoice() {
    choice = null;
    notifyListeners();
  }

  Future<void> stop() async => _run('Could not stop the stratum server', (e) => serverError = e, stratum.stop);

  Future<void> setRange(HashrateRange range) async =>
      _run('Could not read the hashrate chart', (e) => chartError = e, () => stratum.setRange(range));

  Future<void> setWorkMode(ConnectedMiner miner, WorkMode mode) async =>
      _run('Could not set the work mode', (e) => minerError = e, () => stratum.setWorkMode(miner.address, mode));

  void _onChange() {
    _showSavedCustom();
    notifyListeners();
  }

  void _showSavedCustom() {
    if (_savedCustomShown || stratum.status.target.kind != TargetKind.TARGET_KIND_CUSTOM) {
      return;
    }
    _savedCustomShown = true;
    _fillCustomFields();
  }

  void _takeRequestedPool() {
    final url = MiningPage.requestedPoolUrl.value;
    if (url == null) {
      return;
    }
    MiningPage.requestedPoolUrl.value = null;
    _fillPool(url);
  }

  void _fillPool(String url) {
    _fillCustomFields();
    poolUrl.text = url;
    choice = customTargetKey;
    customRequested = true;
    notifyListeners();
  }

  String get currentKey => choice ?? targetKey(stratum.status.target);

  Target _customTarget() {
    return Target(
      kind: TargetKind.TARGET_KIND_CUSTOM,
      url: poolUrl.text.trim(),
      worker: worker.text.trim(),
      password: password.text,
    );
  }

  void _fillCustomFields() {
    final saved = stratum.status.target;
    if (saved.kind == TargetKind.TARGET_KIND_CUSTOM) {
      poolUrl.text = saved.url;
      worker.text = saved.worker;
      password.text = saved.password;
      return;
    }
    if (worker.text.isEmpty && GetIt.I.isRegistered<TransactionProvider>()) {
      worker.text = '${GetIt.I.get<TransactionProvider>().address}.';
    }
  }

  Future<void> choose(String key) async {
    if (key.startsWith(_registryKeyPrefix)) {
      _fillPool(key.substring(_registryKeyPrefix.length));
      return;
    }
    choice = key;
    notifyListeners();
    if (key == customTargetKey) {
      _fillCustomFields();
      return;
    }
    final target = key == soloTargetKey
        ? Target(kind: TargetKind.TARGET_KIND_SOLO)
        : Target(kind: TargetKind.TARGET_KIND_POOL, poolId: key.substring(_poolKeyPrefix.length));
    await _run('Could not change where the work goes', (e) => serverError = e, () => stratum.setTarget(target));
    clearChoice();
  }

  Future<bool> switchToCustom() async {
    final done = await _run(
      'Could not change where the work goes',
      (e) => serverError = e,
      () => stratum.setTarget(_customTarget()),
    );
    if (done) {
      clearChoice();
    }
    return done;
  }

  Future<void> start() async {
    await _run('Could not start the stratum server', (e) => serverError = e, () async {
      if (currentKey == customTargetKey) {
        await stratum.setTarget(_customTarget());
      }
      await stratum.start(stratum.status.settings.port);
    });
  }

  Future<bool> _run(String failure, void Function(String? error) setError, Future<void> Function() action) async {
    setError(null);
    notifyListeners();
    try {
      await action();
      return true;
    } catch (e) {
      if (!_disposed) {
        setError('$failure: ${extractConnectException(e)}');
        notifyListeners();
      }
      return false;
    }
  }

  List<SailComboboxItem<String>> targetItems() {
    final window = miningPoolWindowLabel(shares.window);
    String shareLabel(MiningPoolShare share) => '${(share.share * 100).toStringAsFixed(0)}% of blocks · $window';

    final pools = <({SailComboboxItem<String> item, int blocks})>[];
    for (final pool in stratum.pools) {
      final share = shares.shareFor(pool.url);
      final reach = share == null ? (pool.hasHashrate() ? formatHashrate(pool.hashrate) : '—') : shareLabel(share);
      pools.add((
        blocks: share?.blockCount ?? -1,
        item: SailComboboxItem(
          value: '$_poolKeyPrefix${pool.id}',
          label: pool.name,
          subtitle: _poolDescription,
          section: 'Pools',
          searchValue: '${pool.name} ${pool.url}',
          trailing: [reach, if (pool.fee.isNotEmpty) '${pool.fee} fee'],
        ),
      ));
    }
    for (final share in shares.pools) {
      final url = share.pool.stratumUrl;
      if (url.isEmpty || stratum.pools.any((pool) => samePoolUrl(pool.url, url))) {
        continue;
      }
      pools.add((
        blocks: share.blockCount,
        item: SailComboboxItem(
          value: '$_registryKeyPrefix$url',
          label: share.pool.name,
          subtitle: _poolDescription,
          section: 'Pools',
          searchValue: '${share.pool.name} $url',
          trailing: [shareLabel(share), '${formatPoolFee(share.pool.feeBps)} fee'],
        ),
      ));
    }
    pools.sort((a, b) => b.blocks.compareTo(a.blocks));

    return [
      const SailComboboxItem(
        value: soloTargetKey,
        label: 'Solo, Your Node',
        subtitle: _soloDescription,
        section: 'Your Node',
        trailing: ['No Fee'],
      ),
      for (final pool in pools) pool.item,
      const SailComboboxItem(
        value: customTargetKey,
        label: 'Custom Pool',
        subtitle: _customDescription,
        section: 'Other',
      ),
    ];
  }

  String targetDescription(String key) {
    if (key == soloTargetKey) {
      return _soloDescription;
    }
    if (key == customTargetKey) {
      return _customDescription;
    }
    return _poolDescription;
  }
}
