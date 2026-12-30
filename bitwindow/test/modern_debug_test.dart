import 'package:bitwindow/pages/debug_window.dart';
import 'package:bitwindow/widgets/modern_debug.dart';
import 'package:connectrpc/test.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/duration.pb.dart' as wkt;
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/bitcoin/bitcoind/v1alpha/bitcoin.connect.client.dart';
import 'package:sidechain_core/gen/bitcoin/bitcoind/v1alpha/bitcoin.connect.spec.dart';
import 'package:sidechain_core/gen/bitcoin/bitcoind/v1alpha/bitcoin.pb.dart';

import 'modern_harness.dart';
import 'test_utils.dart';

class _Orchestrator implements OrchestratorRPC {
  Object? failure;
  final List<Peer> peers = [
    Peer(
      id: 12,
      addr: '203.0.113.7:8333',
      subver: '/Satoshi:29.0.0/',
      version: 70016,
      pingTime: wkt.Duration(nanos: 42000000),
      bytesReceived: Int64(18874368),
      bytesSent: Int64(4194304),
      syncedBlocks: 902118,
      syncedHeaders: 902118,
    ),
    Peer(
      id: 13,
      addr: '198.51.100.4:8333',
      subver: '/Satoshi:28.1.0/',
      inbound: true,
      pingTime: wkt.Duration(nanos: 88000000),
    ),
  ];

  @override
  late final BitcoinServiceClient bitcoind = BitcoinServiceClient(
    FakeTransportBuilder()
        .unary(
          BitcoinService.getNetworkInfo,
          (_, _) => GetNetworkInfoResponse(
            version: 290000,
            subversion: '/Satoshi:29.0.0/',
            protocolVersion: 70016,
            networkActive: true,
          ),
        )
        .unary(BitcoinService.getPeerInfo, (_, _) => GetPeerInfoResponse(peers: peers))
        .build(),
  );

  @override
  Future<GetMainchainBlockchainInfoResponse> getMainchainBlockchainInfo() async {
    if (failure case final failure?) {
      throw failure;
    }
    return GetMainchainBlockchainInfoResponse(chain: 'main', blocks: 902118, headers: 902120, time: Int64(1766620800));
  }

  @override
  Future<GetCoreMempoolInfoResponse> getCoreMempoolInfo() async => GetCoreMempoolInfoResponse(size: Int64(4210));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Conf extends FakeConf {
  @override
  int get rpcPort => 18443;
}

class _Bitwindowd implements BitwindowAPI {
  @override
  Future<GetNetworkStatsResponse> getNetworkStats() async => GetNetworkStatsResponse(
    peerCount: 10,
    connectionsIn: 2,
    connectionsOut: 8,
    blockHeight: Int64(902118),
    avgBlockTime: 588,
    bitcoindBandwidth: ProcessBandwidth(pid: 58524, connectionCount: 14),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Bitwindow extends FakeBitwindow {
  @override
  final BitwindowAPI bitwindowd = _Bitwindowd();
}

class _Binaries extends ChangeNotifier implements BinaryProvider {
  @override
  List<Binary> binaries = [
    BitcoinCore().copyWith(
      downloadInfo: DownloadInfo(hash: 'ab' * 32, hashMatch: true),
    ),
    BitWindow(),
    Enforcer().copyWith(
      downloadInfo: DownloadInfo(hash: 'cd' * 32, hashMatch: false),
    ),
  ];

  @override
  bool isConnected(Binary binary) => binary is BitWindow;

  @override
  bool isInitializing(Binary binary) => binary is Enforcer;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Backend extends ChangeNotifier implements BackendStateProvider {
  @override
  bool orchestratorReachable = true;

  @override
  bool orchestratorAnswered = true;

  @override
  bool starting = false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Orchestrator orchestrator;

  setUpAll(loadBundledFonts);
  setUp(() {
    GetIt.I
      ..registerSingleton<OrchestratorRPC>(orchestrator = _Orchestrator())
      ..registerSingleton<BitcoinConfProvider>(_Conf())
      ..registerSingleton<BitwindowRPC>(_Bitwindow())
      ..registerSingleton<BinaryProvider>(_Binaries())
      ..registerSingleton<BackendStateProvider>(_Backend());
  });
  tearDown(() async => GetIt.I.reset());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> show(
    WidgetTester tester, {
    String tab = 'Information',
    Size size = const Size(1256, 900),
    bool dark = false,
  }) async {
    await pumpModern(tester, const DebugWindow(), size: size, phone: size.width < 500, dark: dark);
    await tester.ensureVisible(find.text(tab));
    await tester.tap(find.text(tab));
    await settle(tester);
  }

  testWidgets('Information shows the node, its chain and its mempool', (tester) async {
    await show(tester);
    for (final text in ['290000', '/Satoshi:29.0.0/', '70016', 'main', 'Enabled', '902118', '902120', '4210']) {
      expect(find.text(text, skipOffstage: false), findsOneWidget, reason: text);
    }
    await modernShot('debug-information');
  });

  testWidgets('a reason that ends a sentence gets no second full stop', (tester) async {
    orchestrator.failure = 'node is down.';
    await show(tester);
    expect(find.text('Could not read the node information. Node is down.'), findsOneWidget);
  });

  testWidgets('a failed read says why, and Refresh reads again', (tester) async {
    orchestrator.failure = 'node is down';
    await show(tester);
    expect(find.text('Could not read the node information. Node is down.'), findsOneWidget);
    await modernShot('debug-error');

    orchestrator.failure = null;
    await tester.tap(find.bySemanticsLabel('Refresh'));
    await settle(tester);
    expect(find.textContaining('Node is down'), findsNothing);
    expect(find.text('902118'), findsOneWidget);
  });

  testWidgets('Processes shows the state and the port of each process', (tester) async {
    await show(tester, tab: 'Processes');
    expect(find.textContaining('Port 18443'), findsOneWidget);
    expect(find.text('Connected'), findsOneWidget);
    expect(find.text('Initializing'), findsOneWidget);
    expect(find.text('Disconnected'), findsOneWidget);
    await modernShot('debug-processes');
  });

  testWidgets('Network shows the counts of the node', (tester) async {
    await show(tester, tab: 'Network');
    expect(find.text('Bitcoind Process (PID 58524)'), findsOneWidget);
    expect(find.text('9m48s'), findsOneWidget);
    await modernShot('debug-network');
  });

  testWidgets('a peer opens in a panel with every field', (tester) async {
    await show(tester, tab: 'Peers');
    expect(find.text('/Satoshi:28.1.0/ · Inbound'), findsOneWidget);
    await tester.tap(find.text('203.0.113.7:8333'));
    await settle(tester);

    final panel = find.byType(PeerPanel);
    Finder inPanel(String text) => find.descendant(of: panel, matching: find.text(text, skipOffstage: false));
    for (final text in ['Peer 12', '42 ms', '18.00 MB', '4.00 MB', 'Synced Blocks', 'Last Send', 'Min Ping']) {
      expect(inPanel(text), findsOneWidget, reason: text);
    }
    expect(inPanel('Version'), findsOneWidget);
    expect(inPanel('Subversion'), findsOneWidget);
    await modernShot('debug');
    await tester.tap(find.byKey(const ValueKey('modern_panel_close')));
    await settle(tester);
    expect(panel, findsNothing);
  });

  testWidgets('no peers says so', (tester) async {
    orchestrator.peers.clear();
    await show(tester, tab: 'Peers');
    expect(find.text('No peers connected'), findsOneWidget);
  });

  testWidgets('a binary shows the check of its hash, and copies it', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    await show(tester, tab: 'Binaries');
    expect(find.text('OK'), findsOneWidget);
    expect(find.text('Mismatch'), findsOneWidget);

    await tester.tap(find.text(BitcoinCore().name));
    await settle(tester);
    expect(find.text('ab' * 32), findsOneWidget);
    await modernShot('debug-binary');
    await tester.tap(find.text('Copy Hash'));
    await tester.pumpAndSettle(const Duration(seconds: 5));
    expect(copied, ['ab' * 32]);
  });

  for (final (name, size, dark) in [
    ('debug-wide', const Size(1920, 1080), false),
    ('debug-narrow-dark', const Size(760, 900), true),
    ('debug-phone', const Size(390, 844), false),
  ]) {
    testWidgets('fits: $name', (tester) async {
      await show(tester, tab: 'Peers', size: size, dark: dark);
      expect(tester.takeException(), isNull);
      await modernShot('$name-peers');
      await tester.tap(find.text('203.0.113.7:8333'));
      await settle(tester);
      expect(tester.takeException(), isNull);
      await modernShot(name);
    });
  }
}
