import 'package:bitwindow/pages/mining/mining_page.dart';
import 'package:bitwindow/pages/mining/mining_tab.dart';
import 'package:bitwindow/pages/mining/pools_tab.dart';
import 'package:bitwindow/pages/mining/regtest_mining_tab.dart';
import 'package:bitwindow/pages/mining/signet_mining_tab.dart';
import 'package:bitwindow/providers/mining_pools_provider.dart';
import 'package:bitwindow/providers/regtest_mining_provider.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart' as wkt;
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/stratum/v1/stratum.pb.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;
import 'package:sidechain_core/mocks/mocks.dart';
import 'package:sidechain_core/rpcs/orchestrator_stratum_rpc.dart';

import 'mocks/mining_pools_mock.dart';
import 'modern_harness.dart';
import 'test_utils.dart';

wkt.Timestamp _ago(Duration age) => wkt.Timestamp.fromDateTime(DateTime.now().subtract(age));

final _running = GetStratumStatusResponse(
  running: true,
  port: 3333,
  poolUrl: '192.168.1.4:3333',
  hashrate: 112e12,
  bestShare: 4.1e9,
  networkDifficulty: 148.2e12,
  networkHashrate: 1e21,
  acceptedShares: Int64(8204),
  rejectedShares: Int64(3),
  payoutAddress: 'bc1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wlh',
  target: Target(kind: TargetKind.TARGET_KIND_SOLO),
  settings: MiningSettings(port: 3333, cpuThreads: 4, minDifficulty: 8192),
  miners: [
    ConnectedMiner(
      worker: 'rig-1',
      address: '192.168.1.40',
      hashrate: 98e12,
      bestShare: 4.1e9,
      acceptedShares: Int64(7000),
      rejectedShares: Int64(3),
      lastShareTime: _ago(const Duration(seconds: 40)),
      temperatureCelsius: 64,
      fanPercent: 72,
      powerWatts: 1520,
      workMode: WorkMode.WORK_MODE_HIGH,
    ),
    ConnectedMiner(worker: 'rig-2', address: '192.168.1.41', hashrate: 14e12),
  ],
  recentShares: [
    for (var i = 0; i < 4; i++)
      AcceptedShare(
        time: _ago(Duration(seconds: 5 + i * 20)),
        worker: 'rig-1',
        target: 8192,
        actual: 12000.0 + i * 900,
        hash: 'c$i' * 32,
        block: i == 2,
      ),
  ],
  blocksFound: [
    FoundBlock(
      height: 958400,
      hash: '0000${'ab' * 30}',
      rewardSats: Int64(312500000),
      worker: 'rig-1',
      foundTime: _ago(const Duration(minutes: 5)),
      confirmations: 3,
    ),
  ],
);

class _Stratum implements OrchestratorStratumRPC {
  GetStratumStatusResponse next = _running.deepCopy();
  List<CatalogPool> pools = [
    CatalogPool(id: 'bip300', name: 'bip300.xyz', url: 'stratum+tcp://bip300.xyz:3334', fee: '1%'),
  ];
  final List<Target> targets = [];
  SetMiningSettingsRequest? saved;
  WorkMode? mode;
  int? started;
  bool stopped = false;
  Object? failure;

  @override
  Future<GetStratumStatusResponse> status() async => next;

  @override
  Future<void> start({int port = 0}) async => started = port;

  @override
  Future<void> stop() async => stopped = true;

  @override
  Future<void> setTarget(Target target) async {
    if (failure case final failure?) {
      throw failure;
    }
    targets.add(target);
    next.target = target;
  }

  @override
  Future<void> setWorkMode(String address, WorkMode mode) async => this.mode = mode;

  @override
  Future<List<CatalogPool>> listPools() async => pools;

  @override
  Future<GetHashrateHistoryResponse> hashrateHistory(HashrateRange range) async => GetHashrateHistoryResponse(
    peak: 130e12,
    current: 112e12,
    points: [
      for (var i = 0; i < 60; i++)
        HashratePoint(
          time: _ago(Duration(minutes: 60 - i)),
          hashrate: 40e12 + i * 1.2e12 + (i % 7) * 3e12,
        ),
    ],
  );

  @override
  Future<ListPoolBlocksResponse> listPoolBlocks({int limit = 0}) async => ListPoolBlocksResponse(
    blocks: [
      PoolBlock(
        height: 958390,
        hash: '0000${'cd' * 30}',
        rewardSats: Int64(312500000),
        finder: 'rig-1',
        mine: true,
        myPayoutSats: Int64(1200),
        confirmations: 120,
      ),
    ],
  );

  @override
  Future<void> setMiningSettings({
    int? port,
    bool? cpuMining,
    int? cpuThreads,
    bool? keepMiningOnClose,
    double? minDifficulty,
  }) async => saved = SetMiningSettingsRequest(
    port: port,
    cpuMining: cpuMining,
    cpuThreads: cpuThreads,
    keepMiningOnClose: keepMiningOnClose,
    minDifficulty: minDifficulty,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator implements OrchestratorRPC {
  @override
  final _Stratum stratum = _Stratum();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SignetConf extends FakeConf {
  @override
  BitcoinConfig? get currentConfig => null;
}

void main() {
  late _Stratum rpc;
  late FakeMiningPools pools;

  setUpAll(loadBundledFonts);

  setUp(() async {
    final modern = await registerModernFakes();
    addTearDown(modern.sync.dispose);
    MiningPage.requestedPoolUrl.value = null;
    final node = _Orchestrator();
    rpc = node.stratum;
    pools = FakeMiningPools([
      poolShare('Foundry', 'stratum+tcp://stratum.foundry.com:3333', 61),
      poolShare('bip300.xyz', 'stratum+tcp://bip300.xyz:3334', 44),
      poolShare('ViaBTC', '', 39),
    ]);
    if (GetIt.I.isRegistered<OrchestratorRPC>()) {
      GetIt.I.unregister<OrchestratorRPC>();
    }
    GetIt.I
      ..registerSingleton<OrchestratorRPC>(node)
      ..registerSingleton<MiningPoolsProvider>(pools);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> show(
    WidgetTester tester,
    Widget view, {
    Size size = const Size(1256, 900),
    bool phone = false,
    bool dark = false,
  }) async {
    // The provider chains its reads in the zone of the test.
    if (!GetIt.I.isRegistered<StratumProvider>()) {
      GetIt.I.registerSingleton<StratumProvider>(StratumProvider());
    }
    await GetIt.I.get<StratumProvider>().refresh();
    await pumpModern(
      tester,
      QtPageInsets(
        insets: phone ? modernPhoneInsets : const EdgeInsets.all(modernPageMargin),
        child: ModernBack(
          onBack: () async {},
          child: QtPage(child: view),
        ),
      ),
      size: size,
      phone: phone,
      dark: dark,
    );
    await GetIt.I.get<StratumProvider>().refresh();
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    if (finder.hitTestable().evaluate().isEmpty) {
      await tester.ensureVisible(finder);
      await tester.pump();
    }
    await tester.tap(finder);
    await settle(tester);
  }

  Finder key(String value) => find.byKey(ValueKey(value));
  Finder field(String label) => find.descendant(
    of: find.byWidgetPredicate((w) => w is ModernField && w.label == label),
    matching: find.byType(TextField),
  );

  testWidgets('the page shows the hashrate, the session, the miners and the server', (tester) async {
    await show(tester, const MiningTab());

    expect(find.text('112 TH/s'), findsOneWidget);
    expect(find.text('2 miners · peak 130 TH/s'), findsOneWidget);
    expect(find.text('4.10G of 148.20T'), findsOneWidget);
    expect(find.text('8 204'), findsOneWidget);
    expect(find.text('rig-2'), findsOneWidget);
    expect(find.text('192.168.1.4:3333'), findsOneWidget);
    await modernShot('mining');

    await tap(tester, find.text('Stop'));
    expect(rpc.stopped, isTrue);
  });

  testWidgets('a value explains itself in a panel', (tester) async {
    await show(tester, const MiningTab());
    await tap(tester, find.text('Expected Time to a Block'));
    expect(find.text(expectedTimeInfo), findsOneWidget);
    await tap(tester, key('modern_panel_close'));
    await tap(tester, key('hashrate_info'));
    expect(find.textContaining('The whole network makes'), findsOneWidget);
  });

  testWidgets('a miner shows its numbers and takes another work mode', (tester) async {
    await show(tester, const MiningTab());
    await tap(tester, key('miner_192.168.1.40/rig-1'));
    for (final text in ['64 °C', '72%', '1 520 W', '7 000 / 3']) {
      expect(find.text(text), findsOneWidget);
    }
    await modernShot('mining-miner');
    await tap(tester, key('mode_Low'));
    expect(rpc.mode, WorkMode.WORK_MODE_LOW);
  });

  testWidgets('the shares and the blocks open their details', (tester) async {
    await show(tester, const MiningTab(), size: const Size(1256, 1500));
    await modernShot('mining-tall');
    await tap(tester, find.text('of 8.19K').first);
    expect(find.text('Share Hash'), findsOneWidget);
    await tap(tester, key('modern_panel_close'));
    await tap(tester, find.text('958 400'));
    expect(find.text('Block 958 400'), findsOneWidget);
    expect(find.text('Immature · 3 of 100'), findsOneWidget);
  });

  testWidgets('a pool of the catalog takes the work', (tester) async {
    await show(tester, const MiningTab(), size: const Size(1256, 1500));
    await tap(tester, key('target_pools'));
    await tester.enterText(find.byType(TextField), 'bip');
    await settle(tester);
    expect(key('pool:bip300'), findsOneWidget);
    expect(find.text('Foundry'), findsNothing);
    await modernShot('mining-pools');
    await tap(tester, key('pool:bip300'));

    expect(rpc.targets.single.poolId, 'bip300');
    expect(find.text('Blocks the Pool Found'), findsOneWidget);
    expect(find.text('Disconnected'), findsOneWidget);
  });

  testWidgets('a pool that the catalog lacks opens the custom form', (tester) async {
    await show(tester, const MiningTab());
    await tap(tester, key('target_pools'));
    await tap(tester, find.text('Foundry'));
    expect(key('custom_pool_panel'), findsOneWidget);
    expect(
      tester.widget<TextField>(field('Pool Address')).controller!.text,
      'stratum+tcp://stratum.foundry.com:3333',
    );
    await tester.enterText(field('Worker'), 'me.rig');
    await modernShot('mining-custom');

    rpc.failure = Exception('no route');
    await tap(tester, find.text('Mine to This Pool'));
    expect(find.textContaining('Could not change where the work goes'), findsWidgets);
    rpc.failure = null;
    await tap(tester, find.text('Mine to This Pool'));
    expect(rpc.targets.single.worker, 'me.rig');
    expect(key('custom_pool_panel'), findsNothing);
    expect(find.text('Pool Worker'), findsOneWidget);
  });

  testWidgets('another page can ask for a custom pool', (tester) async {
    MiningPage.requestedPoolUrl.value = 'stratum+tcp://asked:1';
    await show(tester, const MiningTab());
    expect(key('custom_pool_panel'), findsOneWidget);
    expect(tester.widget<TextField>(field('Pool Address')).controller!.text, 'stratum+tcp://asked:1');

    await tap(tester, key('modern_panel_close'));
    expect(find.text('No fee'), findsOneWidget);
    expect(find.text('Payout Address'), findsOneWidget);
  });

  testWidgets('a closed draft of a custom pool does not replace the saved pool', (tester) async {
    await show(tester, const MiningTab());
    await tap(tester, key('target_custom'));
    await tester.enterText(field('Pool Address'), 'stratum+tcp://saved:1');
    await tap(tester, find.text('Mine to This Pool'));

    await tap(tester, key('target_custom'));
    await tester.enterText(field('Pool Address'), 'stratum+tcp://draft:1');
    await tap(tester, key('modern_panel_close'));
    rpc.next.running = false;
    await tap(tester, find.text('Stop'));
    await tap(tester, find.text('Start'));

    expect(rpc.targets.map((target) => target.url).toSet(), {'stratum+tcp://saved:1'});
  });

  testWidgets('the settings check the fields and save', (tester) async {
    await show(tester, const MiningTab());
    await tap(tester, key('stratum_menu'));
    await tap(tester, find.text('Mining Settings'));
    await tester.enterText(field('Port'), '0');
    await tap(tester, find.text('Save'));
    expect(find.text('The port must be a number from 1 to 65535'), findsOneWidget);
    final keep = tester.renderObject<RenderParagraph>(
      find.descendant(of: find.text('Keep Mining When BitWindow Closes'), matching: find.byType(RichText)),
    );
    expect(keep.didExceedMaxLines, isFalse);
    await modernShot('mining-settings');

    await tester.enterText(field('Port'), '4444');
    await tap(tester, key('settings_cpu'));
    await tap(tester, find.text('Save'));
    expect(rpc.saved?.port, 4444);
    expect(rpc.saved?.cpuMining, isTrue);
    expect(key('mining_settings_panel'), findsNothing);
  });

  testWidgets('a stopped server shows Start and why it stopped', (tester) async {
    rpc.next = GetStratumStatusResponse(
      target: Target(kind: TargetKind.TARGET_KIND_SOLO),
      settings: MiningSettings(port: 3333),
      error: 'port in use',
    );
    await show(tester, const MiningTab());
    expect(find.text('Port in use'), findsOneWidget);
    expect(find.text('No miner connected'), findsOneWidget);
    await modernShot('mining-stopped');
    await tap(tester, find.text('Start'));
    expect(rpc.started, 3333);
  });

  testWidgets('the pools show their shares, and Mine here sends the work', (tester) async {
    await show(tester, const PoolsTab());
    expect(find.text('42.4%'), findsOneWidget);
    await tap(tester, key('pool_row_bip300.xyz'));
    await modernShot('pools');
    await tap(tester, find.text('Mine Here'));
    expect(rpc.targets.single.poolId, 'bip300');
    expect(find.text('Mining here'), findsOneWidget);

    await tap(tester, key('pool_row_foundry'));
    await tap(tester, find.text('Mine Here'));
    expect(MiningPage.requestedPoolUrl.value, 'stratum+tcp://stratum.foundry.com:3333');
    expect(find.text('of the last 144 blocks'), findsNothing);
  });

  testWidgets('light mode and an empty window have their texts', (tester) async {
    pools
      ..pools = []
      ..blockCount = 0
      ..registryAvailable = false;
    await show(tester, const PoolsTab());
    expect(find.text('No blocks recorded in this window'), findsOneWidget);
    expect(find.textContaining('This network publishes no pool registry'), findsOneWidget);
    GetIt.I.get<NodeModeProvider>().mode = wmpb.NodeMode.NODE_MODE_LIGHT;
    await show(tester, const PoolsTab(key: ValueKey('light')));
    expect(find.text('Pools needs a full node.'), findsOneWidget);
  });

  group('regtest', () {
    late RegtestMiningProvider miner;
    late List<int> mined;

    setUp(() {
      mined = [];
      (GetIt.I.get<BitcoinConfProvider>() as FakeConf).network = BitcoinNetwork.BITCOIN_NETWORK_REGTEST;
      GetIt.I
        ..unregister<EnforcerRPC>()
        ..registerSingleton<EnforcerRPC>(MockEnforcerRPC()..setConnected(true));
      miner = RegtestMiningProvider(mine: (_, blocks) async => mined.add(blocks), address: () async => 'bcrt1qme');
      GetIt.I.registerSingleton<RegtestMiningProvider>(miner);
    });

    testWidgets('the user finds a block, and sets the automatic blocks', (tester) async {
      await show(tester, const RegtestMiningTab());
      await tap(tester, find.text('Find Next Block'));
      expect(mined, [1]);

      await tap(tester, key('auto_mine'));
      await tester.enterText(find.byType(TextField), '120');
      await tester.pump(const Duration(seconds: 1));
      expect(miner.intervalSeconds, 120);
      await tap(tester, key('auto_mine_switch'));
      expect(miner.autoMine, isTrue);
      expect(find.text('On'), findsOneWidget);
      await modernShot('regtest');
      miner.setAutoMine(false);
    });

    testWidgets('a closed panel keeps the interval that the user typed', (tester) async {
      await show(tester, const RegtestMiningTab());
      await tap(tester, key('auto_mine'));
      await tester.enterText(find.byType(TextField), '90');
      await tester.tap(key('modern_panel_close'));
      await tester.pump();
      expect(miner.intervalSeconds, 90);
      await settle(tester);
    });

    testWidgets('a script that points at the automatic blocks opens their panel one time', (tester) async {
      await show(tester, const RegtestMiningTab());
      miner.pointAtAutoMine(20);
      await settle(tester);
      expect(key('auto_mine_panel'), findsOneWidget);
      expect(find.text('20'), findsOneWidget);
    });

    testWidgets('an open panel shows the interval of a script, and the switch keeps it', (tester) async {
      await show(tester, const RegtestMiningTab());
      await tap(tester, key('auto_mine'));
      miner.pointAtAutoMine(20);
      await settle(tester);
      await tap(tester, key('auto_mine_switch'));
      expect(miner.intervalSeconds, 20);
      miner.setAutoMine(false);
    });
  });

  testWidgets('the signet page says who mines', (tester) async {
    GetIt.I
      ..unregister<BitcoinConfProvider>()
      ..registerSingleton<BitcoinConfProvider>(_SignetConf());
    await show(tester, const SignetMiningTab());
    expect(find.textContaining('On Signet, you cannot mine.'), findsOneWidget);
    await modernShot('signet');
  });

  for (final (name, size, phone, dark) in [
    ('wide', const Size(1920, 1080), false, false),
    ('narrow-dark', const Size(760, 900), false, true),
    ('phone', const Size(390, 844), true, false),
  ]) {
    testWidgets('the mining page fits: $name', (tester) async {
      await show(tester, const MiningTab(), size: size, phone: phone, dark: dark);
      await modernShot('mining-$name');
      if (phone || dark) {
        await tap(tester, key('stratum_open'));
        await modernShot('mining-stratum-$name');
        await tap(tester, key('target_custom'));
        expect(key('custom_pool_panel'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('the pools fit: $name', (tester) async {
      await show(tester, const PoolsTab(), size: size, phone: phone, dark: dark);
      await modernShot('pools-list-$name');
      await tap(tester, key('pool_row_foundry'));
      await modernShot('pools-$name');
      expect(tester.takeException(), isNull);
    });
  }
}
