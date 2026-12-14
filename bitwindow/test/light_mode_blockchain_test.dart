import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/providers/peers_provider.dart';
import 'package:bitwindow/widgets/chain_activity.dart';
import 'package:flutter/widgets.dart';
import 'package:connectrpc/connect.dart' as connect;
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sidechain_core/gen/bitcoin/bitcoind/v1alpha/bitcoin.connect.client.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;
import 'package:sidechain_core/mocks/mocks.dart';
import 'package:sail_ui/sail_ui.dart';

import 'mocks/api_mock.dart';
import 'test_utils.dart';

class _CapturingOutput extends LogOutput {
  final List<String> lines = [];

  @override
  void output(OutputEvent event) => lines.addAll(event.lines);
}

class _CountingBitwindowdAPI extends MockBitwindowdAPI {
  int blockCalls = 0;

  Object? txError;
  Duration txDelay = Duration.zero;

  /// Holds the next block answer back, so the two failures land in the other
  /// order than the tick before.
  Duration blockDelay = Duration.zero;

  @override
  Future<List<RecentTransaction>> listRecentTransactions() async {
    if (txDelay > Duration.zero) {
      await Future<void>.delayed(txDelay);
    }
    if (txError case final err?) {
      throw err;
    }
    return [];
  }

  Object? blockError;
  int tip = 7;

  /// When set, answers in pages of [pageSize] from this tip down.
  int? pagedTip;

  /// Names the chain the paged blocks belong to.
  String chain = 'a';

  @override
  Future<(List<Block>, bool)> listBlocks({int startHeight = 0, int pageSize = 50}) async {
    blockCalls++;
    if (blockDelay > Duration.zero) {
      await Future<void>.delayed(blockDelay);
    }
    if (blockError case final err?) {
      throw err;
    }
    if (pagedTip case final top?) {
      final start = startHeight > 0 ? startHeight : top;
      final heights = [for (var h = start; h > start - pageSize && h >= 0; h--) h];
      return (
        [for (final h in heights) Block(height: h, hash: '$chain$h', previousBlockHash: '$chain${h - 1}')],
        heights.last > 0,
      );
    }
    return (<Block>[Block(height: tip)], false);
  }
}

class _CountingAPI extends MockAPI {
  _CountingAPI() : super(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD);

  final _CountingBitwindowdAPI api = _CountingBitwindowdAPI();

  @override
  BitwindowAPI get bitwindowd => api;
}

class _OfflineTransport implements connect.Transport {
  @override
  Future<connect.UnaryResponse<I, O>> unary<I extends Object, O extends Object>(
    connect.Spec<I, O> spec,
    I input, [
    connect.CallOptions? options,
  ]) => Future.error(connect.ConnectException(connect.Code.unavailable, 'offline'));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOrchestrator implements OrchestratorRPC {
  @override
  BitcoinServiceClient get bitcoind => BitcoinServiceClient(_OfflineTransport());

  ListHostedChainActivityResponse hosted = ListHostedChainActivityResponse();
  Object? hostedError;
  int hostedCalls = 0;

  @override
  Future<ListHostedChainActivityResponse> listHostedChainActivity() async {
    hostedCalls++;
    if (hostedError case final err?) {
      throw err;
    }
    return hosted;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _CountingAPI rpc;
  late _CapturingOutput output;
  late _FakeOrchestrator orchestrator;

  Future<BlockchainProvider> boot(wmpb.NodeMode mode) async {
    await GetIt.I.reset();
    output = _CapturingOutput();
    GetIt.I.registerSingleton<Logger>(Logger(output: output, level: Level.all, printer: SimplePrinter()));
    rpc = _CountingAPI()..connected = true;
    GetIt.I.registerSingleton<BitwindowRPC>(rpc);
    orchestrator = _FakeOrchestrator();
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
    GetIt.I.registerSingleton<BitcoindConnection>(MockBitcoindConnection());
    GetIt.I.registerSingleton<EnforcerRPC>(MockEnforcerRPC());
    GetIt.I.registerSingleton<SyncProvider>(SyncProvider(startTimer: false));
    GetIt.I.registerSingleton<NodeModeProvider>(NodeModeProvider()..mode = mode);
    GetIt.I.registerSingleton<PeersProvider>(PeersProvider());
    return BlockchainProvider(hostedInterval: Duration.zero);
  }

  tearDown(() async {
    await GetIt.I.reset();
  });

  test('only a mainchain sync change passes through', () async {
    final provider = await boot(wmpb.NodeMode.NODE_MODE_LIGHT);
    final sync = GetIt.I.get<SyncProvider>();
    var notifies = 0;
    provider.addListener(() => notifies++);

    sync.enforcerSyncInfo = SyncInfo(progressCurrent: 5, progressGoal: 9, lastBlockAt: null);
    sync.notifyListeners();
    expect(notifies, 0);

    sync.mainchainSyncInfo = SyncInfo(progressCurrent: 9, progressGoal: 9, lastBlockAt: null);
    sync.notifyListeners();
    sync.notifyListeners();
    expect(notifies, 1);
  });

  test('blocks do not poll bitwindowd in light mode', () async {
    final provider = await boot(wmpb.NodeMode.NODE_MODE_LIGHT);
    provider.blocksError = 'could not list blocks';

    await provider.fetch();

    expect(rpc.api.blockCalls, 0);
    expect(provider.blocksError, isNull);
  });

  test('light mode fills blocks and mempool transactions from the hosted index', () async {
    final provider = await boot(wmpb.NodeMode.NODE_MODE_LIGHT);
    await pumpEventQueue();
    orchestrator.hosted = ListHostedChainActivityResponse(
      blocks: [
        HostedBlock(height: 974512, hash: 'b2', prevHash: 'b1', blockTime: Int64(1765464720), txCount: 3),
        HostedBlock(height: 974511, hash: 'b1', prevHash: 'b0', blockTime: Int64(1765464100)),
      ],
      transactions: [HostedTransaction(txid: 't1', feeSats: Int64(226), vsize: 141)],
    );
    var recentChanges = 0;
    provider.recentChanged.addListener(() => recentChanges++);

    await provider.fetch();

    expect(provider.blocks.map((b) => (b.height, b.hash, b.confirmations)), [(974512, 'b2', 1), (974511, 'b1', 2)]);
    expect(provider.blocks.last.nextBlockHash, 'b2');
    expect(provider.blocks.first.txCount, 3);
    expect(provider.blocks.first.blockTime.seconds, Int64(1765464720));
    expect(provider.recentTransactions.map((t) => (t.txid, t.feeSats, t.virtualSize)), [('t1', Int64(226), 141)]);
    expect(provider.hasMoreBlocks, isFalse);
    expect(recentChanges, 1);
  });

  testWidgets('light mode shows the hosted rows in Latest Chain Activity', (tester) async {
    final provider = await tester.runAsync(() => boot(wmpb.NodeMode.NODE_MODE_LIGHT));
    orchestrator.hosted = ListHostedChainActivityResponse(
      blocks: [HostedBlock(height: 974512, hash: 'b2', blockTime: Int64(1765464720), txCount: 3)],
      transactions: [HostedTransaction(txid: 'mempooltx', feeSats: Int64(226), vsize: 141)],
    );
    GetIt.I.registerSingleton<BlockchainProvider>(provider!);
    await tester.runAsync(provider.fetch);

    await tester.pumpSailPage(const SizedBox(width: 1200, height: 600, child: ChainActivityCard()));
    await tester.pumpAndSettle();

    expect(find.text('Block 974512'), findsOneWidget);
    expect(find.text('Mempool tx'), findsOneWidget);
    expect(find.text('3 txs'), findsOneWidget);
    expect(find.text('1.6 sat/vB'), findsOneWidget);

    final rowLeft = tester.getTopLeft(find.byType(ChainActivityTable)).dx;
    final iconLeft = tester
        .getTopLeft(
          find
              .descendant(
                of: find.byType(ChainActivityTable),
                matching: find.byWidgetPredicate((w) => w.runtimeType.toString() == 'SvgPicture'),
              )
              .first,
        )
        .dx;
    expect(iconLeft - rowLeft, lessThanOrEqualTo(SailStyleValues.padding12));
  });

  test('the fee shows as a rate, or in sats when the size is unknown', () {
    expect(feeText(RecentTransaction(feeSats: Int64(226), virtualSize: 141)), '1.6 sat/vB');
    expect(feeText(RecentTransaction(feeSats: Int64(2820), virtualSize: 141)), '20 sat/vB');
    expect(feeText(RecentTransaction(feeSats: Int64(500))), '500 sats');
    expect(feeText(RecentTransaction(feeSats: Int64(1))), '1 sat');
  });

  test('a failed hosted read names the cause and keeps the rows', () async {
    final provider = await boot(wmpb.NodeMode.NODE_MODE_LIGHT);
    await pumpEventQueue();
    orchestrator.hosted = ListHostedChainActivityResponse(blocks: [HostedBlock(height: 5, hash: 'b5')]);
    await provider.fetch();

    orchestrator.hostedError = connect.ConnectException(connect.Code.internal, 'index down');
    await provider.fetch();

    expect(provider.blocksError, contains('Index down'));
    expect(provider.recentError, contains('Index down'));
    expect(provider.blocks.map((b) => b.height), [5]);

    orchestrator.hostedError = null;
    await provider.fetch();
    expect(provider.blocksError, isNull);
  });

  test('a hosted index that refuses the connection shows the error', () async {
    final provider = await boot(wmpb.NodeMode.NODE_MODE_LIGHT);
    await pumpEventQueue();
    orchestrator.hosted = ListHostedChainActivityResponse(blocks: [HostedBlock(height: 5, hash: 'b5')]);
    await provider.fetch();

    orchestrator.hostedError = connect.ConnectException(
      connect.Code.internal,
      'Get "http://127.0.0.1:3000/blocks": dial tcp 127.0.0.1:3000: connect: connection refused',
    );
    await provider.fetch();

    expect(provider.blocksError, contains('connection refused'));
    expect(provider.recentError, contains('connection refused'));
    expect(provider.blocks.map((b) => b.height), [5]);
  });

  test('an orchestrator that boots leaves no hosted error', () async {
    final provider = await boot(wmpb.NodeMode.NODE_MODE_LIGHT);
    await pumpEventQueue();

    orchestrator.hostedError = connect.ConnectException(connect.Code.unavailable, 'connection refused');
    await provider.fetch();

    expect(provider.blocksError, isNull);
    expect(provider.recentError, isNull);
  });

  test('the hosted index is read at most once in the interval', () async {
    await GetIt.I.reset();
    await boot(wmpb.NodeMode.NODE_MODE_LIGHT);
    final provider = BlockchainProvider(hostedInterval: const Duration(minutes: 1));
    await pumpEventQueue();
    final calls = orchestrator.hostedCalls;

    await provider.fetch();
    await provider.fetch();

    expect(orchestrator.hostedCalls, calls);
  });

  test('a mempool transaction keeps the time it first showed', () {
    final first = DateTime.utc(2026, 12, 11, 14, 52);
    final later = first.add(const Duration(minutes: 5));
    final hosted = [HostedTransaction(txid: 't1'), HostedTransaction(txid: 't2')];

    final before = hostedTransactions([hosted.first], const [], first);
    final after = hostedTransactions(hosted, before, later);

    expect(after.map((t) => (t.txid, t.time.toDateTime())), [('t1', first), ('t2', later)]);
  });

  test('a skipped poll drops the old blocks', () async {
    final provider = await boot(wmpb.NodeMode.NODE_MODE_FULL);
    await pumpEventQueue();
    expect(provider.blocks, isNotEmpty);

    GetIt.I.get<NodeModeProvider>().mode = wmpb.NodeMode.NODE_MODE_LIGHT;
    await provider.fetch();

    expect(provider.blocks, isEmpty);
  });

  test('a daemon that boots leaves no error behind', () async {
    final provider = await boot(wmpb.NodeMode.NODE_MODE_FULL);
    await pumpEventQueue();
    rpc.api.blockError = Exception('could not list blocks: -28: Loading block index');

    await provider.fetch();

    expect(provider.blocksError, isNull);
    expect(output.lines.where((l) => l.contains('Loading block index')), isEmpty);
  });

  test('a network swap prints the next failure again', () async {
    final provider = await boot(wmpb.NodeMode.NODE_MODE_FULL);
    await pumpEventQueue();
    rpc.api.blockError = Exception('could not list blocks: no such column');
    await provider.fetch();
    await provider.fetch();
    expect(output.lines.where((l) => l.contains('no such column')).length, 1);

    provider.clear();
    await provider.fetch();

    expect(output.lines.where((l) => l.contains('no such column')).length, 2);
  });

  test('two failures print one time, in any order', () async {
    final provider = await boot(wmpb.NodeMode.NODE_MODE_FULL);
    await pumpEventQueue();
    rpc.api.blockError = Exception('could not list blocks: no such column');
    rpc.api.txError = Exception('could not list transactions: no such table');

    // The block call lands last on the first tick, and first on the second.
    rpc.api.blockDelay = const Duration(milliseconds: 20);
    await provider.fetch();
    rpc.api.blockDelay = Duration.zero;
    rpc.api.txDelay = const Duration(milliseconds: 20);
    await provider.fetch();

    expect(output.lines.where((l) => l.contains('no such column')).length, 1);
  });

  test('a new block reaches the list', () async {
    final provider = await boot(wmpb.NodeMode.NODE_MODE_FULL);
    await pumpEventQueue();
    GetIt.I.get<SyncProvider>().onNewBlock((_) => provider.fetch());
    GetIt.I.get<SyncProvider>().maybeFireNewBlock(7);
    await pumpEventQueue();
    expect(provider.blocks.map((b) => b.height), [7]);

    rpc.api.tip = 8;
    GetIt.I.get<SyncProvider>().maybeFireNewBlock(8);
    await pumpEventQueue();

    expect(provider.blocks.map((b) => b.height), [8]);
  });

  test('a poll keeps the older blocks the scroll loaded', () async {
    final provider = await boot(wmpb.NodeMode.NODE_MODE_FULL);
    await pumpEventQueue();
    rpc.api.pagedTip = 101;
    provider.clear();
    await provider.fetch();
    expect(provider.blocks.length, 50);

    await provider.loadMoreBlocks();
    expect(provider.blocks.last.height, 2);

    rpc.api.pagedTip = 102;
    await provider.fetch();

    expect(provider.blocks.first.height, 102);
    expect(provider.blocks.last.height, 2);
    expect(provider.blocks.last.confirmations, 101);
    expect(provider.blocks.firstWhere((b) => b.height == 52).nextBlockHash, 'a53');
    expect(provider.blocks.map((b) => b.height).toSet().length, provider.blocks.length);
    expect(provider.hasMoreBlocks, isTrue);
  });

  test('pagination includes genesis when the last full page ends at height one', () async {
    final provider = await boot(wmpb.NodeMode.NODE_MODE_FULL);
    await pumpEventQueue();
    rpc.api.pagedTip = 100;
    provider.clear();
    await provider.fetch();

    await provider.loadMoreBlocks();
    await provider.loadMoreBlocks();

    expect(provider.blocks.map((b) => b.height), [for (var h = 100; h >= 0; h--) h]);
    expect(provider.hasMoreBlocks, isFalse);
    expect(provider.loadedBlockHeights.length, 101);
  });

  test('a failed page keeps its rows and shows the error until a good page', () async {
    final provider = await boot(wmpb.NodeMode.NODE_MODE_FULL);
    await pumpEventQueue();
    rpc.api.pagedTip = 100;
    provider.clear();
    await provider.fetch();
    final rows = [...provider.blocks];
    rpc.api.blockError = connect.ConnectException(connect.Code.unavailable, 'Core stopped');
    final states = <bool>[];
    provider.addListener(() => states.add(provider.isLoadingMoreBlocks));

    await provider.loadMoreBlocks();

    expect(provider.blocks, rows);
    expect(provider.blocksError, contains('Core stopped'));
    expect(states, [true, false]);
    expect(provider.hasMoreBlocks, isTrue);
    expect(provider.isLoadingMoreBlocks, isFalse);

    rpc.api.blockError = null;
    await provider.loadMoreBlocks();

    expect(provider.blocksError, isNull);
    expect(provider.blocks.length, greaterThan(rows.length));
  });

  test('a poll drops older blocks a long tip jump cuts off', () async {
    final provider = await boot(wmpb.NodeMode.NODE_MODE_FULL);
    await pumpEventQueue();
    rpc.api.pagedTip = 101;
    provider.clear();
    await provider.fetch();
    await provider.loadMoreBlocks();

    rpc.api.pagedTip = 202;
    await provider.fetch();

    expect(provider.blocks.map((b) => b.height), [for (var h = 202; h > 152; h--) h]);
    expect(provider.hasMoreBlocks, isTrue);
  });

  test('a poll drops older blocks a reorg replaced', () async {
    final provider = await boot(wmpb.NodeMode.NODE_MODE_FULL);
    await pumpEventQueue();
    rpc.api.pagedTip = 101;
    provider.clear();
    await provider.fetch();
    await provider.loadMoreBlocks();

    rpc.api
      ..chain = 'b'
      ..pagedTip = 102;
    await provider.fetch();

    expect(provider.blocks.map((b) => b.height), [for (var h = 102; h > 52; h--) h]);
    expect(provider.blocks.every((b) => b.hash.startsWith('b')), isTrue);
  });

  test('a poll at the same tip reads no blocks', () async {
    final provider = await boot(wmpb.NodeMode.NODE_MODE_FULL);
    await pumpEventQueue();
    final sync = GetIt.I.get<SyncProvider>();
    sync.mainchainSyncInfo = SyncInfo(progressCurrent: 7, progressGoal: 7, lastBlockAt: null);
    rpc.api.blockError = connect.ConnectException(connect.Code.internal, 'down');
    await provider.fetch();
    rpc.api.blockError = null;
    await provider.fetch();
    final calls = rpc.api.blockCalls;
    expect(provider.blocks.map((b) => b.height), [7], reason: 'a failed read is read again');

    await provider.fetch();
    await provider.fetch();
    expect(rpc.api.blockCalls, calls);

    rpc.api.tip = 8;
    sync.mainchainSyncInfo = SyncInfo(progressCurrent: 8, progressGoal: 8, lastBlockAt: null);
    await provider.fetch();
    expect(rpc.api.blockCalls, calls + 1);
    expect(provider.blocks.map((b) => b.height), [8]);
  });

  test('a new block at the same height and time replaces the tip row', () async {
    final provider = await boot(wmpb.NodeMode.NODE_MODE_FULL);
    await pumpEventQueue();
    final sync = GetIt.I.get<SyncProvider>();
    final time = Timestamp(seconds: Int64(1000));
    rpc.api.pagedTip = 102;
    sync.mainchainSyncInfo = SyncInfo(progressCurrent: 102, progressGoal: 102, lastBlockAt: time, tipHash: 'a102');
    provider.clear();
    await provider.fetch();
    expect(provider.blocks.first.hash, 'a102');

    rpc.api.chain = 'b';
    sync.mainchainSyncInfo = SyncInfo(progressCurrent: 102, progressGoal: 102, lastBlockAt: time, tipHash: 'b102');
    await provider.fetch();

    expect(provider.blocks.first.hash, 'b102');
  });

  test('blocks poll in full mode', () async {
    final provider = await boot(wmpb.NodeMode.NODE_MODE_FULL);

    await provider.fetch();

    expect(rpc.api.blockCalls, greaterThan(0));
  });

  test('blocks do not poll while bitwindowd waits for Core', () async {
    final provider = await boot(wmpb.NodeMode.NODE_MODE_FULL);
    await pumpEventQueue();
    final before = rpc.api.blockCalls;

    GetIt.I.get<SyncProvider>().bitwindowdSyncInfo = SyncInfo(
      progressCurrent: 0,
      progressGoal: 967362,
      lastBlockAt: null,
      waitsForCore: true,
    );
    await provider.fetch();

    expect(rpc.api.blockCalls, before);
    expect(provider.blocks, isEmpty);
  });

  test('a failed block read names the cause, keeps the rows and clears at the next good read', () async {
    final provider = await boot(wmpb.NodeMode.NODE_MODE_FULL);
    await pumpEventQueue();
    expect(provider.blocks.map((b) => b.height), [7]);
    var notifies = 0;
    provider.addListener(() => notifies++);

    rpc.api.blockError = Exception('could not list blocks: stat .cookie: no such file or directory');
    await provider.fetch();

    expect(provider.blocksError, contains('no such file or directory'));
    expect(provider.recentError, isNull, reason: 'the transactions read worked');
    expect(provider.blocks.map((b) => b.height), [7]);
    expect(notifies, 1);

    await provider.fetch();
    expect(notifies, 1, reason: 'the same error notifies one time');

    rpc.api.blockError = null;
    await provider.fetch();
    expect(provider.blocksError, isNull);
    expect(notifies, 2);
  });

  test('a failed transaction read names the cause on its own card', () async {
    final provider = await boot(wmpb.NodeMode.NODE_MODE_FULL);
    await pumpEventQueue();
    var notifies = 0;
    provider.addListener(() => notifies++);

    rpc.api.txError = Exception('could not list unconfirmed transactions: getrawmempool: no core credentials');
    await provider.fetch();

    expect(provider.recentError, contains('getrawmempool'));
    expect(provider.blocksError, isNull);
    expect(notifies, 1);

    rpc.api.txError = null;
    await provider.fetch();
    expect(provider.recentError, isNull);
  });
}
