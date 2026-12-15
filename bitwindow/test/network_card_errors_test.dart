import 'package:bitwindow/providers/network_provider.dart';
import 'package:bitwindow/providers/peers_provider.dart';
import 'package:bitwindow/widgets/network_stats_widget.dart';
import 'package:bitwindow/widgets/peers_table_widget.dart';
import 'package:bitwindow/widgets/traffic_graph_widget.dart';
import 'package:connectrpc/connect.dart' as connect;
import 'package:fixnum/fixnum.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sidechain_core/gen/bitcoin/bitcoind/v1alpha/bitcoin.connect.client.dart';
import 'package:sidechain_core/gen/bitcoin/bitcoind/v1alpha/bitcoin.pb.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;
import 'package:sidechain_core/sidechain_core.dart';

import 'mocks/api_mock.dart';
import 'test_utils.dart';

const _down = 'Bitcoin Core does not answer';

class _Transport implements connect.Transport {
  List<Peer> peers = [];
  bool fail = false;

  @override
  Future<connect.UnaryResponse<I, O>> unary<I extends Object, O extends Object>(
    connect.Spec<I, O> spec,
    I input, [
    connect.CallOptions? options,
  ]) async {
    if (fail) {
      throw connect.ConnectException(connect.Code.unavailable, _down);
    }
    final Object out = switch (input) {
      GetPeerInfoRequest() => GetPeerInfoResponse(peers: peers),
      _ => throw UnimplementedError('$input'),
    };
    return connect.UnaryResponse(spec, connect.Headers(), out as O, connect.Headers());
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
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StatsAPI extends MockBitwindowdAPI {
  bool fail = false;

  @override
  Future<GetNetworkStatsResponse> getNetworkStats() async {
    if (fail) {
      throw BitwindowException('could not get network stats: $_down');
    }
    return GetNetworkStatsResponse(blockHeight: Int64(101), totalBytesReceived: Int64(2048));
  }
}

class _API extends MockAPI {
  _API() : super(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD);

  final _StatsAPI api = _StatsAPI();

  @override
  BitwindowAPI get bitwindowd => api;
}

class _NodeMode extends ChangeNotifier implements NodeModeProvider {
  @override
  wmpb.NodeMode mode = wmpb.NodeMode.NODE_MODE_FULL;

  @override
  bool get needsChoice => false;

  @override
  bool get isFull => mode == wmpb.NodeMode.NODE_MODE_FULL;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Transport transport;
  late _API rpc;
  late _NodeMode nodeMode;

  setUp(() async {
    await GetIt.I.reset();
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
    rpc = _API()..connected = true;
    GetIt.I.registerSingleton<BitwindowRPC>(rpc);
    transport = _Transport();
    GetIt.I.registerSingleton<OrchestratorRPC>(_Orchestrator(transport));
    nodeMode = _NodeMode();
    GetIt.I.registerSingleton<NodeModeProvider>(nodeMode);
  });

  tearDown(() => GetIt.I.reset());

  test('a failed stats read tells the listeners, and the next read clears the error', () async {
    final provider = NetworkProvider();
    var changes = 0;
    provider.addListener(() => changes++);
    await pumpEventQueue();
    expect(provider.stats?.blockHeight, Int64(101));
    expect(provider.error, isNull);

    rpc.api.fail = true;
    changes = 0;
    await provider.fetch();
    expect(changes, 1);
    expect(provider.error, 'Could not get network stats: $_down');
    expect(provider.stats?.blockHeight, Int64(101));

    rpc.api.fail = false;
    await provider.fetch();
    expect(provider.error, isNull);
  });

  test('a failed peer read keeps the error, and the next read clears it', () async {
    transport.peers = [Peer(id: 1, addr: '10.0.0.1:8333')];
    final provider = PeersProvider();
    await pumpEventQueue();
    expect(provider.error, isNull);

    transport.fail = true;
    var changes = 0;
    provider.addListener(() => changes++);
    await pumpEventQueue();
    expect(changes, 1);
    expect(provider.error, 'Could not read the peer list: $_down');
    expect(provider.peers.single.addr, '10.0.0.1:8333');

    transport.fail = false;
    await provider.fetch();
    expect(provider.error, isNull);
  });

  test('light mode gives the reason in place of the network reads', () async {
    nodeMode.mode = wmpb.NodeMode.NODE_MODE_LIGHT;
    final network = NetworkProvider();
    final peers = PeersProvider();
    network.addListener(() {});
    await pumpEventQueue();

    expect(network.error, NetworkProvider.lightModeError);
    expect(network.stats, isNull);
    expect(peers.error, PeersProvider.lightModeError);
  });

  testWidgets('the network cards show a failed read in place of a wait or an empty text', (tester) async {
    rpc.api.fail = true;
    transport.fail = true;
    GetIt.I.registerSingleton<NetworkProvider>(NetworkProvider());
    GetIt.I.registerSingleton<PeersProvider>(PeersProvider());

    await tester.pumpSailPage(
      const SingleChildScrollView(
        child: Column(children: [NetworkStatsWidget(), TrafficGraphWidget(), PeersTableWidget()]),
      ),
    );
    await tester.pump();

    expect(find.text('Could not get network stats: $_down'), findsNWidgets(2));
    expect(find.text('Could not read the peer list: $_down'), findsOneWidget);
    expect(find.text('Loading network stats...'), findsNothing);
    expect(find.text('Collecting network data...'), findsNothing);
    expect(find.text('No peers connected'), findsNothing);
  });

  testWidgets('the stats card marks its last numbers when a later read fails', (tester) async {
    final network = NetworkProvider();
    GetIt.I.registerSingleton<NetworkProvider>(network);
    GetIt.I.registerSingleton<PeersProvider>(PeersProvider());

    await tester.pumpSailPage(const NetworkStatsWidget());
    await tester.pump();
    expect(find.text('101'), findsOneWidget);
    expect(find.text('Connection summary'), findsOneWidget);

    rpc.api.fail = true;
    await tester.runAsync(network.fetch);
    await tester.pump();

    expect(find.text('101'), findsOneWidget);
    expect(find.text('Could not get network stats: $_down'), findsOneWidget);
    expect(find.text('Connection summary'), findsNothing);
  });
  testWidgets('the network cards open in light mode with the reason', (tester) async {
    nodeMode.mode = wmpb.NodeMode.NODE_MODE_LIGHT;
    GetIt.I.registerSingleton<NetworkProvider>(NetworkProvider());
    GetIt.I.registerSingleton<PeersProvider>(PeersProvider());

    await tester.pumpSailPage(
      const SingleChildScrollView(
        child: Column(children: [NetworkStatsWidget(), TrafficGraphWidget(), PeersTableWidget()]),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text(NetworkProvider.lightModeError), findsNWidgets(2));
    expect(find.text(PeersProvider.lightModeError), findsOneWidget);
    expect(find.text('Loading network stats...'), findsNothing);
  });
}
