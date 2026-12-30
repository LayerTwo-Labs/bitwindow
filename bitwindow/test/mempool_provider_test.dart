import 'package:bitwindow/providers/mempool_provider.dart';
import 'package:bitwindow/widgets/mempool_widget.dart';
import 'package:connectrpc/connect.dart' as connect;
import 'package:fixnum/fixnum.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sidechain_core/gen/bitcoin/bitcoind/v1alpha/bitcoin.connect.client.dart';
import 'package:sidechain_core/gen/bitcoin/bitcoind/v1alpha/bitcoin.pb.dart';
import 'package:sidechain_core/gen/mempool/v1/mempool.connect.client.dart';
import 'package:sidechain_core/gen/mempool/v1/mempool.pb.dart' as mempoolpb;
import 'package:sidechain_core/sidechain_core.dart';

import 'mocks/api_mock.dart';
import 'test_utils.dart';

/// Answers as drivechaind does: a plain getrawmempool holds txids only, and
/// GetStats sums the mempool in sats.
class _Transport implements connect.Transport {
  Map<String, (int vsize, int feeSats)> mempool = {};
  int mempoolCalls = 0;
  Object? statsError;
  Object? estimateError;

  /// The longest target that Core has data for. Core clamps each request to 2 at the least and to this at the most.
  int maxTarget = 1008;

  @override
  Future<connect.UnaryResponse<I, O>> unary<I extends Object, O extends Object>(
    connect.Spec<I, O> spec,
    I input, [
    connect.CallOptions? options,
  ]) async {
    final Object out;
    if (input is GetRawMempoolRequest) {
      mempoolCalls++;
      out = GetRawMempoolResponse(txids: mempool.keys);
    } else if (input is mempoolpb.GetStatsRequest) {
      mempoolCalls++;
      if (statsError case final error?) {
        throw error;
      }
      out = _stats(input.bucketEdges);
    } else if (input is EstimateSmartFeeRequest) {
      if (estimateError case final error?) {
        throw error;
      }
      final target = input.confTarget.toInt().clamp(2, maxTarget);
      out = target == 144
          ? EstimateSmartFeeResponse(errors: ['Insufficient data or no feerate found'])
          : EstimateSmartFeeResponse(feeRate: 0.00002 * 12 / target, blocks: Int64(target));
    } else {
      throw UnimplementedError('$input');
    }
    return connect.UnaryResponse(
      spec,
      connect.Headers(),
      out as O,
      connect.Headers(),
    );
  }

  mempoolpb.GetStatsResponse _stats(List<double> edges) {
    final res = mempoolpb.GetStatsResponse(
      buckets: [for (final e in edges) mempoolpb.FeeBucket(minFeeRate: e)],
    );
    final rates = <double>[];
    for (final (vsize, fee) in mempool.values) {
      final rate = fee / vsize;
      rates.add(rate);
      res.txCount += 1;
      res.vsize += vsize;
      res.feeSats += fee;
      final b = res.buckets.lastWhere((b) => b.minFeeRate <= rate);
      b.txCount += 1;
      b.vsize += vsize;
      b.feeSats += fee;
    }
    rates.sort();
    res.medianFeeRate = rates.isEmpty ? 0 : rates[rates.length ~/ 2];
    return res;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator implements OrchestratorRPC {
  _Orchestrator(this.transport);

  final _Transport transport;

  @override
  BitcoinServiceClient get bitcoind => BitcoinServiceClient(transport);

  @override
  MempoolServiceClient get mempool => MempoolServiceClient(transport);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

(int, int) _tx(int vsize, int feeSats) => (vsize, feeSats);

void main() {
  late _Transport transport;

  setUp(() async {
    await GetIt.I.reset();
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
    GetIt.I.registerSingleton<BitwindowRPC>(
      MockAPI(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD)..connected = true,
    );
    transport = _Transport();
    GetIt.I.registerSingleton<OrchestratorRPC>(_Orchestrator(transport));
  });

  tearDown(() => GetIt.I.reset());

  test('the mempool is not read before a widget listens', () async {
    final provider = MempoolProvider();
    await pumpEventQueue();
    expect(transport.mempoolCalls, 0);

    void listener() {}
    provider.addListener(listener);
    await pumpEventQueue();
    expect(transport.mempoolCalls, 1);
    provider.removeListener(listener);
  });

  test('another network drops the stats of the old one, also a late answer', () async {
    transport.mempool = {'a': _tx(100, 50)};
    final provider = MempoolProvider();
    await provider.fetch();
    expect(provider.stats?.txCount, 1);

    final late = provider.fetch();
    await provider.onNetworkChanged();
    await late;
    expect(provider.stats, isNull);

    await provider.fetch();
    expect(provider.stats?.txCount, 1);
  });

  test('the stats hold the buckets, the median and the estimates', () async {
    transport.mempool = {
      'a': _tx(100, 50),
      'b': _tx(100, 300),
      'c': _tx(200, 600),
      'd': _tx(100, 15000),
    };
    final provider = MempoolProvider();

    await provider.fetch();

    final stats = provider.stats!;
    expect(stats.txCount, 4);
    expect(stats.totalVsize, 500);
    expect(stats.totalFees, 15950);
    expect(stats.medianFeeRate, 3);
    expect(
      [
        for (final b in stats.feeBuckets) '${b.label}:${b.txCount}:${b.totalVsize}:${b.totalFees}',
      ],
      ['0-1:1:100:50.0', '2-5:2:300:900.0', '100+:1:100:15000.0'],
    );
    expect([for (final e in stats.feeEstimates) e.blocks], [2, 3, 6, 12, 24]);
    expect(stats.feeEstimates.first.feeRate, closeTo(12, 1e-9));
  });

  test('a fetch with the same mempool does not notify', () async {
    transport.mempool = {'a': _tx(100, 300)};
    final provider = MempoolProvider();
    await provider.fetch();
    var notified = 0;
    provider.addListener(() => notified++);
    await pumpEventQueue();

    await provider.fetch();
    expect(notified, 0);

    transport.mempool = {'a': _tx(100, 300), 'b': _tx(100, 900)};
    await provider.fetch();
    expect(notified, 1);
  });

  test('a stream frame shows at once and keeps the estimates', () async {
    transport.mempool = {'a': _tx(100, 300)};
    final provider = MempoolProvider();
    await provider.fetch();
    var notified = 0;
    provider.addListener(() => notified++);
    await pumpEventQueue();
    final calls = transport.mempoolCalls;

    transport.mempool = {'a': _tx(100, 300), 'b': _tx(100, 900)};
    provider.applyFrame(
      mempoolpb.WatchStatsResponse(
        stats: transport._stats([0, 1, 2, 5, 10, 20, 50, 100]),
      ),
    );
    expect(notified, 1);
    expect(provider.stats!.txCount, 2);
    expect(provider.stats!.feeEstimates, isNotEmpty);

    provider.applyFrame(mempoolpb.WatchStatsResponse(heartbeat: true));
    expect(notified, 1);
    expect(transport.mempoolCalls, calls, reason: 'a frame reads nothing');
  });

  const coreDown = 'Bitcoin Core does not answer. Make sure it runs, then try again.';

  test('a failed read shows its reason until a good read', () async {
    transport.mempool = {'a': _tx(100, 300)};
    final provider = MempoolProvider();
    await provider.fetch();
    var notified = 0;
    provider.addListener(() => notified++);
    await pumpEventQueue();

    transport.statsError = connect.ConnectException(
      connect.Code.unavailable,
      coreDown,
    );
    await provider.fetch();
    expect(provider.statsError, coreDown);
    expect(notified, 1);

    await provider.fetch();
    expect(notified, 1, reason: 'the same error notifies one time');

    transport.statsError = null;
    await provider.fetch();
    expect(provider.statsError, isNull);
    expect(notified, 2);
  });

  test('a failed fee estimate read is not a failed mempool read', () async {
    transport.mempool = {'a': _tx(100, 300)};
    transport.estimateError = connect.ConnectException(
      connect.Code.unavailable,
      coreDown,
    );
    final provider = MempoolProvider();

    await provider.fetch();

    expect(provider.estimatesError, coreDown);
    expect(provider.statsError, isNull);
    expect(provider.stats!.txCount, 1);
  });

  test('a failed fee estimate read drops the old estimates', () async {
    transport.mempool = {'a': _tx(100, 300)};
    final provider = MempoolProvider();
    await provider.fetch();
    expect(provider.stats!.feeEstimates, isNotEmpty);

    transport.estimateError = connect.ConnectException(connect.Code.unavailable, coreDown);
    transport.statsError = connect.ConnectException(connect.Code.unavailable, coreDown);
    await provider.fetch();

    expect(provider.stats!.feeEstimates, isEmpty);
    expect(provider.stats!.txCount, 1, reason: 'the mempool figures stay under the error');
  });

  test('the stats are null until the first good read', () async {
    transport.statsError = connect.ConnectException(connect.Code.unavailable, coreDown);
    final provider = MempoolProvider();

    await provider.fetch();

    expect(provider.stats, isNull);
    expect(provider.statsError, coreDown);
  });

  test('a stats frame keeps a failed fee estimate read', () async {
    transport.mempool = {'a': _tx(100, 300)};
    transport.estimateError = connect.ConnectException(
      connect.Code.unavailable,
      coreDown,
    );
    final provider = MempoolProvider();
    await provider.fetch();

    transport.mempool = {'a': _tx(100, 300), 'b': _tx(100, 900)};
    provider.applyFrame(
      mempoolpb.WatchStatsResponse(
        stats: transport._stats([0, 1, 2, 5, 10, 20, 50, 100]),
      ),
    );
    expect(provider.stats!.txCount, 2);
    expect(provider.estimatesError, coreDown);

    transport.estimateError = null;
    await provider.fetch();
    expect(provider.estimatesError, isNull);
  });

  testWidgets('the card shows a failed read', (tester) async {
    transport.mempool = {'a': _tx(100, 300)};
    transport.statsError = connect.ConnectException(
      connect.Code.unavailable,
      coreDown,
    );
    GetIt.I.registerSingleton<MempoolProvider>(MempoolProvider());

    await tester.pumpSailPage(
      const SingleChildScrollView(child: MempoolWidget()),
    );
    await tester.pump();

    expect(find.text('Could not read the mempool: $coreDown'), findsOneWidget);
    expect(find.text(unreadFigure), findsNWidgets(4), reason: 'a figure not read is no 0');
    expect(find.text('0'), findsNothing);
    expect(find.text('No mempool data'), findsNothing);
    expect(find.text('No estimates available'), findsNothing);
    expect(find.textContaining('Could not read the fee estimates'), findsNothing);
  });

  testWidgets('the card shows a failed fee estimate read in the estimates box only', (tester) async {
    transport.mempool = {'a': _tx(100, 300)};
    transport.estimateError = connect.ConnectException(connect.Code.unavailable, coreDown);
    GetIt.I.registerSingleton<MempoolProvider>(MempoolProvider());

    await tester.pumpSailPage(
      const SingleChildScrollView(child: MempoolWidget()),
    );
    await tester.pump();

    expect(find.text('Could not read the fee estimates: $coreDown'), findsOneWidget);
    expect(find.textContaining('Could not read the mempool'), findsNothing);
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('small fees and sizes show their exact values', (tester) async {
    final stats = MempoolStats(
      txCount: 1,
      totalVsize: 208,
      totalFees: 208,
      medianFeeRate: 1,
      feeBuckets: const [],
      feeEstimates: const [],
    );

    await tester.pumpSailPage(
      SizedBox(width: 800, child: MempoolStatsRow(stats: stats)),
    );

    expect(find.text('208 vB'), findsOneWidget);
    expect(
      find.text(GetIt.I.get<FormatterProvider>().formatSats(208)),
      findsOneWidget,
    );
  });

  test('each estimate holds the target that Core answered, one time', () async {
    transport.maxTarget = 14;
    final provider = MempoolProvider();

    await provider.fetch();

    expect(
      [for (final e in provider.stats!.feeEstimates) '${e.blocks}:${e.feeRate.toStringAsFixed(3)}'],
      ['2:12.000', '3:8.000', '6:4.000', '12:2.000', '14:1.714'],
    );
  });

  test('an estimate is named by its time at 10 minutes per block', () {
    String label(int blocks) => FeeEstimate(blocks: blocks, feeRate: 1).label;
    expect(label(2), '20 minutes');
    expect(label(3), '30 minutes');
    expect(label(6), '1 hour');
    expect(label(12), '2 hours');
    expect(label(14), '2 hours 20 minutes');
    expect(label(24), '4 hours');
    expect(label(144), '1 day');
    expect(label(1008), '7 days');
  });

  testWidgets('the card names each estimate by the target Core answered', (tester) async {
    transport.maxTarget = 14;
    GetIt.I.registerSingleton<MempoolProvider>(MempoolProvider());

    await tester.pumpSailPage(
      const SingleChildScrollView(child: MempoolWidget()),
    );
    await tester.pump();

    for (final label in ['20 minutes', '30 minutes', '1 hour', '2 hours', '2 hours 20 minutes']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('Next Block'), findsNothing);
    expect(find.text('Low priority'), findsNothing);
    expect(find.text('Economy'), findsNothing);
  });

  test('a virtual size shows in vB, kvB or MvB', () {
    expect(formatVsize(0), '0 vB');
    expect(formatVsize(999), '999 vB');
    expect(formatVsize(1121), '1.12 kvB');
    expect(formatVsize(999994), '999.99 kvB');
    expect(formatVsize(999995), '1.00 MvB');
    expect(formatVsize(1820000), '1.82 MvB');
  });
}
