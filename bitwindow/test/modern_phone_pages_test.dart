import 'package:bitwindow/dialogs/network_statistics_dialog.dart';
import 'package:bitwindow/models/bandwidth_data.dart';
import 'package:bitwindow/pages/explorer/m4_explorer_page.dart';
import 'package:bitwindow/pages/mining/pools_tab.dart';
import 'package:bitwindow/pages/mining/regtest_mining_tab.dart';
import 'package:bitwindow/pages/regtest_scripts_page.dart';
import 'package:bitwindow/pages/sidechain_activation_management_page.dart';
import 'package:bitwindow/providers/m4_provider.dart';
import 'package:bitwindow/providers/mining_pools_provider.dart';
import 'package:bitwindow/providers/network_provider.dart';
import 'package:bitwindow/providers/regtest_mining_provider.dart';
import 'package:bitwindow/providers/regtest_scripts_provider.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/widgets/modern_pools.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/drivechain/v1/drivechain.pb.dart' as drivechainpb;
import 'package:sidechain_core/gen/m4/v1/m4.pb.dart' as m4pb;
import 'package:sidechain_core/gen/stratum/v1/stratum.pb.dart';

import 'mocks/mining_pools_mock.dart';
import 'modern_harness.dart';
import 'test_utils.dart';

class _Stratum extends ChangeNotifier implements StratumProvider {
  @override
  GetStratumStatusResponse status = GetStratumStatusResponse();

  @override
  bool running = false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Scripts extends ChangeNotifier implements RegtestScriptsProvider {
  @override
  List<RegtestLogLine> log = const [];

  @override
  RegtestScript? running;

  @override
  bool busy = false;

  @override
  Map<RegtestScript, ScriptStatus> status = {for (final s in RegtestScript.values) s: ScriptStatus.idle};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sidechains extends ChangeNotifier implements SidechainProvider {
  @override
  List<SidechainOverview?> sidechains = [
    SidechainOverview(ListSidechainsResponse_Sidechain(slot: 0, title: 'Mystery'), [], []),
  ];

  @override
  List<SidechainProposal> sidechainProposals = [];

  @override
  bool loaded = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _M4 extends ChangeNotifier implements M4Provider {
  final _bundle = drivechainpb.WithdrawalBundle(m6id: 'ab' * 32, status: 'pending', age: 3, maxAge: 10, blocksLeft: 7);

  @override
  m4pb.VotePolicy votePolicy = m4pb.VotePolicy.VOTE_POLICY_UPVOTE_KNOWN;

  @override
  bool isLoading = false;

  @override
  String? modelError;

  @override
  List<m4pb.M4HistoryEntry> history = [m4pb.M4HistoryEntry(blockHeight: 12)];

  @override
  Map<int, String> get upvotes => {0: _bundle.m6id};

  @override
  Map<int, List<drivechainpb.WithdrawalBundle>> get withdrawalBundlesBySidechain => {
    0: [_bundle],
  };

  @override
  List<drivechainpb.WithdrawalBundle> getWithdrawalBundles(int slot) => [_bundle];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Network extends ChangeNotifier implements NetworkProvider {
  @override
  GetNetworkStatsResponse? stats = GetNetworkStatsResponse(
    subversion: '/eCash Satoshi:1.4.0(Bitcoin Core 32.1.0; BitWindow-0.2)/',
  );

  @override
  List<BandwidthDataPoint> bandwidthHistory = [];

  @override
  String? error;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Miner extends ChangeNotifier implements RegtestMiningProvider {
  @override
  int intervalSeconds = 60;

  @override
  int blocksFound = 0;

  @override
  bool mining = false;

  @override
  bool ready = true;

  @override
  bool autoMine = false;

  @override
  int autoMinePointed = 0;

  @override
  String? error;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() async {
    final fakes = await registerModernFakes();
    addTearDown(fakes.sync.dispose);
    void replace<T extends Object>(T value) {
      if (GetIt.I.isRegistered<T>()) {
        GetIt.I.unregister<T>();
      }
      GetIt.I.registerSingleton<T>(value);
    }

    replace<RegtestScriptsProvider>(_Scripts());
    replace<RegtestMiningProvider>(_Miner());
    replace<SidechainProvider>(_Sidechains());
    replace<M4Provider>(_M4());
    replace<NetworkProvider>(_Network());
    replace<StratumProvider>(_Stratum());
    replace<MiningPoolsProvider>(FakeMiningPools([poolShare('Unknown', '', 202)]));
  });

  Finder key(String name) => find.byKey(ValueKey(name));

  for (final (name, page) in <(String, Widget)>[
    ('mining', const RegtestMiningTab()),
    ('pools', const PoolsTab()),
    ('scripts', const RegtestScriptsPage()),
    ('activation', const SidechainActivationManagementPage()),
    ('votes', const M4ExplorerPage(initialSlot: 0)),
    ('statistics', const NetworkStatisticsPage(embedded: true)),
  ]) {
    for (final width in [390.0, 1440.0]) {
      testWidgets('the $name page fits ${width.toInt()}', (tester) async {
        await loadBundledFonts();
        await pumpModern(tester, page, size: Size(width, 800), phone: width == 390);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await modernShot('tool-$name-${width.toInt()}');
      });
    }
  }

  testWidgets('a pool fills the page of a phone', (tester) async {
    await loadBundledFonts();
    await pumpModern(tester, const PoolsTab(), size: const Size(390, 800), phone: true);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unknown').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(PoolDetails), findsOneWidget);
    await modernShot('tool-pool-390');
  });

  testWidgets('a page over the shell has a round back button', (tester) async {
    await pumpModern(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const SidechainActivationManagementPage()),
          ),
          child: const Text('open'),
        ),
      ),
      size: const Size(1440, 900),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.getSize(key('modern_page_back')), const Size(44, 44));
    await modernShot('tool-pushed-1440');
    await tester.tap(key('modern_page_back'));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
  });

  Widget stack() => ModernPanelStack(
    home: (context) => ModernPanel(
      title: 'First',
      close: () async {},
      footer: const ModernButton('Send', onPressed: null),
      children: [
        ModernRow(
          key: const ValueKey('next'),
          icon: SailSVGAsset.clock,
          title: 'Next',
          onTap: () async => ModernPanelStack.of(context).push(
            (context) => ModernPanel(title: 'Second', close: () async {}, children: const []),
          ),
        ),
      ],
    ),
  );

  testWidgets('the back button of the system leaves the panel on top first', (tester) async {
    await pumpModern(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => ModernPage.open(context, (_, _) => stack()),
          child: const Text('open'),
        ),
      ),
      size: const Size(390, 800),
      phone: true,
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(key('next'));
    await tester.pumpAndSettle();
    expect(find.text('Second'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('First'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    expect(find.text('First'), findsNothing);
  });

  testWidgets('a low screen scrolls the footer with the fields', (tester) async {
    await pumpModern(tester, stack(), size: const Size(812, 175), phone: true);
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(SingleChildScrollView).first).height, greaterThan(60));
    expect(
      find.descendant(of: find.byType(SingleChildScrollView), matching: find.byType(ModernButton)),
      findsOneWidget,
    );
  });

  testWidgets('large text keeps the title and the whole amount of a row, and the links of a heading', (tester) async {
    await loadBundledFonts();
    await pumpModern(
      tester,
      Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ModernSectionHead(
              'Coin News',
              actions: [
                ModernLink('Broadcast News', onTap: () async {}),
                ModernLink.seeAll(onTap: () async {}),
              ],
            ),
            ModernRow(
              icon: SailSVGAsset.coins,
              title: 'Deposit',
              subtitle: 'Today',
              trailing: const ModernAmount('1 000 000 000 sats', '10 ECX'),
              onTap: () async {},
            ),
          ],
        ),
      ),
      size: const Size(320, 700),
      phone: true,
      wrap: (app) => MediaQuery(
        data: MediaQueryData.fromView(tester.view).copyWith(textScaler: const TextScaler.linear(2)),
        child: app,
      ),
    );
    expect(tester.takeException(), isNull);
    await modernShot('large-text-rows');
    for (final text in ['Coin News', 'See All ›', 'Deposit', '1 000 000 000 sats']) {
      final rect = tester.getRect(find.text(text));
      expect(rect.width, greaterThan(40), reason: text);
      expect(rect.right, lessThanOrEqualTo(320), reason: text);
    }
  });

  testWidgets('an age counts on while its screen is open', (tester) async {
    var builds = 0;
    await tester.pumpWidget(EachMinute(builder: (_) => SizedBox(key: ValueKey(++builds))));
    await tester.pump(const Duration(minutes: 1));
    expect(builds, 2);
  });
}
