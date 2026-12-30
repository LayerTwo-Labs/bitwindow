import 'dart:async';

import 'package:bitwindow/utils/error_text.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/env.dart';
import 'package:sidechain_core/gen/bitcoin/bitcoind/v1alpha/bitcoin.pb.dart';
import 'package:sidechain_core/gen/mempool/v1/mempool.pb.dart';
import 'package:sidechain_core/rpcs/stream_supervisor.dart';

/// Statistics about a fee bucket
class FeeBucket {
  final double minFeeRate; // ${activeTicker.feeRate}
  final double maxFeeRate; // ${activeTicker.feeRate}
  final int txCount;
  final int totalVsize;
  final double totalFees; // in satoshis

  FeeBucket({
    required this.minFeeRate,
    required this.maxFeeRate,
    required this.txCount,
    required this.totalVsize,
    required this.totalFees,
  });

  @override
  bool operator ==(Object other) =>
      other is FeeBucket &&
      other.minFeeRate == minFeeRate &&
      other.maxFeeRate == maxFeeRate &&
      other.txCount == txCount &&
      other.totalVsize == totalVsize &&
      other.totalFees == totalFees;

  @override
  int get hashCode => Object.hash(minFeeRate, maxFeeRate, txCount, totalVsize, totalFees);

  String get label {
    if (maxFeeRate == double.infinity) {
      return '${minFeeRate.toInt()}+';
    }
    return '${minFeeRate.toInt()}-${maxFeeRate.toInt()}';
  }
}

/// Fee estimate for the confirmation target that Core answered.
class FeeEstimate {
  final int blocks; // Confirmation target in blocks, as Core answered it
  final double feeRate; // ${activeTicker.feeRate}

  FeeEstimate({required this.blocks, required this.feeRate});

  @override
  bool operator ==(Object other) => other is FeeEstimate && other.blocks == blocks && other.feeRate == feeRate;

  @override
  int get hashCode => Object.hash(blocks, feeRate);

  /// The expected time to confirm, at 10 minutes per block.
  String get label {
    final minutes = blocks * 10;
    if (minutes < 60) {
      return '$minutes minutes';
    }
    if (minutes % 1440 == 0) {
      return _count(minutes ~/ 1440, 'day');
    }
    final hours = _count(minutes ~/ 60, 'hour');
    final rest = minutes % 60;
    return rest == 0 ? hours : '$hours ${_count(rest, 'minute')}';
  }

  static String _count(int n, String unit) => '$n $unit${n == 1 ? '' : 's'}';
}

/// Overall mempool statistics
class MempoolStats {
  final int txCount;
  final int totalVsize;
  final double totalFees; // in satoshis
  final double medianFeeRate; // ${activeTicker.feeRate}
  final List<FeeBucket> feeBuckets;
  final List<FeeEstimate> feeEstimates;

  MempoolStats({
    required this.txCount,
    required this.totalVsize,
    required this.totalFees,
    required this.medianFeeRate,
    required this.feeBuckets,
    required this.feeEstimates,
  });

  @override
  bool operator ==(Object other) =>
      other is MempoolStats &&
      other.txCount == txCount &&
      other.totalVsize == totalVsize &&
      other.totalFees == totalFees &&
      other.medianFeeRate == medianFeeRate &&
      listEquals(other.feeBuckets, feeBuckets) &&
      listEquals(other.feeEstimates, feeEstimates);

  @override
  int get hashCode => Object.hash(
    txCount,
    totalVsize,
    totalFees,
    medianFeeRate,
    Object.hashAll(feeBuckets),
    Object.hashAll(feeEstimates),
  );
}

class MempoolProvider extends ChangeNotifier implements NetworkScoped {
  @override
  Future<void> onNetworkChanged() async {
    _generation++;
    stats = null;
    statsError = null;
    estimatesError = null;
    _streamed = null;
    _estimates = [];
    _shownErrors = (null, null);
    notifyListeners();
  }

  /// Counts the networks, so the answer of an old one does not land.
  int _generation = 0;

  Logger get log => GetIt.I.get<Logger>();
  BitwindowRPC get api => GetIt.I.get<BitwindowRPC>();
  OrchestratorRPC get _orchestrator => GetIt.I.get<OrchestratorRPC>();

  /// The last mempool read, or null before the first good read.
  MempoolStats? stats;

  /// The reason of the last failed mempool read, or null after a good read.
  String? statsError;

  /// The reason of the last failed fee estimate read, or null after a good read.
  String? estimatesError;
  (String?, String?) _shownErrors = (null, null);
  bool isFetching = false;

  Timer? _fetchTimer;
  StreamSupervisor<WatchStatsResponse>? _watch;

  /// The newest streamed stats, or null until the stream sends one.
  GetStatsResponse? _streamed;
  List<FeeEstimate> _estimates = [];

  bool get _streams => (_watch?.isHealthy ?? false) && _streamed != null;

  static const _bucketRanges = [
    (0.0, 1.0),
    (1.0, 2.0),
    (2.0, 5.0),
    (5.0, 10.0),
    (10.0, 20.0),
    (20.0, 50.0),
    (50.0, 100.0),
    (100.0, double.infinity),
  ];
  // Core estimates 2 blocks at the least.
  static const _confTargets = [2, 3, 6, 12, 24, 144];

  /// Polls only while a widget listens.
  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    if (_fetchTimer != null) {
      return;
    }
    fetch();
    if (Environment.isInTest) {
      return;
    }
    _fetchTimer = Timer.periodic(const Duration(seconds: 10), (_) => fetch());
    _watch = StreamSupervisor<WatchStatsResponse>(
      subscribe: () => _orchestrator.mempoolStream.watchStats(_statsRequest),
      onEvent: applyFrame,
      onTransportDeath: _orchestrator.recreateConnection,
      logger: log,
      tag: 'MempoolProvider',
    )..start();
  }

  static GetStatsRequest get _statsRequest => GetStatsRequest(
    bucketEdges: [for (final (minFee, _) in _bucketRanges) minFee],
  );

  /// Applies one WatchStats frame.
  @visibleForTesting
  void applyFrame(WatchStatsResponse frame) {
    if (frame.heartbeat) {
      return;
    }
    _streamed = frame.stats;
    _show(frame.stats);
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) {
      _fetchTimer?.cancel();
      _fetchTimer = null;
      unawaited(_watch?.dispose());
      _watch = null;
      _streamed = null;
    }
  }

  Future<void> fetch() async {
    if (!api.connected || isFetching) {
      return;
    }
    isFetching = true;
    final generation = _generation;

    try {
      try {
        final estimates = _distinctTargets(await Future.wait(_confTargets.map(_estimate)));
        if (generation != _generation) {
          return;
        }
        _estimates = estimates;
        estimatesError = null;
      } catch (e) {
        if (generation != _generation) {
          return;
        }
        log.e('Error fetching fee estimates: $e');
        estimatesError = errorText(e);
        _dropEstimates();
      }
      final streamed = _streams ? _streamed : null;
      final res = streamed ?? await _orchestrator.mempool.getStats(_statsRequest);
      if (generation != _generation) {
        return;
      }
      // A frame that came during the read is newer.
      _show(_streams ? _streamed! : res);
    } catch (e) {
      if (generation != _generation) {
        return;
      }
      log.e('Error fetching mempool: $e');
      statsError = errorText(e);
      _notifyError();
    } finally {
      isFetching = false;
    }
  }

  void _show(GetStatsResponse res) {
    final feeBuckets = [
      for (var i = 0; i < _bucketRanges.length && i < res.buckets.length; i++)
        if (res.buckets[i].txCount > 0)
          FeeBucket(
            minFeeRate: _bucketRanges[i].$1,
            maxFeeRate: _bucketRanges[i].$2,
            txCount: res.buckets[i].txCount.toInt(),
            totalVsize: res.buckets[i].vsize.toInt(),
            totalFees: res.buckets[i].feeSats.toDouble(),
          ),
    ];

    final next = MempoolStats(
      txCount: res.txCount.toInt(),
      totalVsize: res.vsize.toInt(),
      totalFees: res.feeSats.toDouble(),
      medianFeeRate: res.medianFeeRate,
      feeBuckets: feeBuckets,
      feeEstimates: _estimates,
    );
    statsError = null;
    if (next != stats) {
      stats = next;
      _shownErrors = (statsError, estimatesError);
      notifyListeners();
      return;
    }
    _notifyError();
  }

  /// Old estimates would show as new next to the error.
  void _dropEstimates() {
    _estimates = [];
    final shown = stats;
    if (shown == null || shown.feeEstimates.isEmpty) {
      return;
    }
    stats = MempoolStats(
      txCount: shown.txCount,
      totalVsize: shown.totalVsize,
      totalFees: shown.totalFees,
      medianFeeRate: shown.medianFeeRate,
      feeBuckets: shown.feeBuckets,
      feeEstimates: const [],
    );
    _shownErrors = (statsError, estimatesError);
    notifyListeners();
  }

  void _notifyError() {
    final errors = (statsError, estimatesError);
    if (errors != _shownErrors) {
      _shownErrors = errors;
      notifyListeners();
    }
  }

  /// The fee estimate for [target], or null when the node has none. Core
  /// can answer a shorter or longer target than [target].
  Future<FeeEstimate?> _estimate(int target) async {
    final estimate = await _orchestrator.bitcoind.estimateSmartFee(
      EstimateSmartFeeRequest()..confTarget = Int64(target),
    );
    if (estimate.feeRate <= 0 || estimate.blocks <= 0) {
      return null;
    }
    // Convert BTC/kB to ${activeTicker.feeRate}
    return FeeEstimate(
      blocks: estimate.blocks.toInt(),
      feeRate: (estimate.feeRate * 100000000 / 1000).toDouble(),
    );
  }

  static List<FeeEstimate> _distinctTargets(List<FeeEstimate?> estimates) {
    final byTarget = <int, FeeEstimate>{};
    for (final estimate in estimates.nonNulls) {
      byTarget.putIfAbsent(estimate.blocks, () => estimate);
    }
    return byTarget.values.toList()..sort((a, b) => a.blocks.compareTo(b.blocks));
  }

  @override
  void dispose() {
    _fetchTimer?.cancel();
    _fetchTimer = null;
    unawaited(_watch?.dispose());
    _watch = null;
    super.dispose();
  }
}
