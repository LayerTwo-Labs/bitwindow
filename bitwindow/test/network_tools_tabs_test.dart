import 'dart:io';

import 'package:bitwindow/models/bandwidth_data.dart';
import 'package:bitwindow/pages/learn_page.dart';
import 'package:bitwindow/pages/mining/mining_page.dart';
import 'package:bitwindow/pages/root_page.dart';
import 'package:bitwindow/providers/network_provider.dart';
import 'package:bitwindow/utils/navigation_registry.dart';
import 'package:bitwindow/widgets/hash_calculator_modal.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'test_utils.dart';

class _FakeConf extends ChangeNotifier implements BitcoinConfProvider {
  _FakeConf(this.network);

  @override
  BitcoinNetwork network;

  @override
  BitcoinConfig? currentConfig = BitcoinConfig()
    ..networkSettings['signet'] = {
      'addnode': 'node.signet.drivechain.info:38333',
      'signetchallenge': '001442016c7be29dcc0f977f93e70fb5acccbb90bd2c',
    };

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeNetwork extends ChangeNotifier implements NetworkProvider {
  @override
  GetNetworkStatsResponse? stats = GetNetworkStatsResponse(blockHeight: Int64(101));

  @override
  List<BandwidthDataPoint> bandwidthHistory = [];

  @override
  String? error;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

List<String> _subtabs(WidgetTester tester) => [
  for (final tab in tester.widget<InlineTabBar>(find.byType(InlineTabBar).first).tabs) tab.label,
];

void main() {
  tearDown(() async => GetIt.I.reset());

  test('the top tabs carry their labels and icons, in order', () {
    final navs = [for (final t in bitwindowNavTabs(drivechain: true)) t.nav];
    expect(
      [for (final n in navs) (n.label, n.icon)],
      [
        ('Overview', SailSVGAsset.house),
        ('Send/Receive', SailSVGAsset.wallet),
        ('Sidechains', SailSVGAsset.arrowRightLeft),
        ('Network', SailSVGAsset.iconGlobe),
        ('Tools', SailSVGAsset.iconTools),
        ('Console', SailSVGAsset.iconTerminal),
        ('Settings', SailSVGAsset.settings),
      ],
    );
    expect(navs.last.inDrawerFooter, isTrue);
    expect(
      [for (final t in bitwindowNavTabs(drivechain: true)) t.id],
      [
        TabIndices.overview,
        TabIndices.wallet,
        TabIndices.sidechains,
        TabIndices.network,
        TabIndices.tools,
        TabIndices.console,
        TabIndices.settings,
      ],
    );
  });

  test('regtest adds Regtest Scripts before Settings', () {
    List<String?> labels({required bool regtest}) => [
      for (final t in bitwindowNavTabs(drivechain: true, regtest: regtest)) t.nav.label,
    ];
    expect(labels(regtest: false), isNot(contains('Regtest Scripts')));
    expect(labels(regtest: true).sublist(labels(regtest: true).length - 2), ['Regtest Scripts', 'Settings']);
  });

  test('Classic orders the tabs in groups split by a line', () {
    final tabs = bitwindowNavTabs(drivechain: true, regtest: true, classic: true);
    final navs = withGroupSeparators([for (final t in tabs) (id: t.id, nav: t.nav)], classic: true);
    expect(
      [for (final n in navs) n.separatorBefore ? '| ${n.label}' : n.label],
      [
        'Overview',
        '| Send/Receive',
        'Network',
        'Tools',
        '| Sidechains',
        'Regtest Scripts',
        '| Console',
        'Settings',
      ],
    );
    final noSidechains = withGroupSeparators([
      for (final t in tabs)
        if (t.id != TabIndices.sidechains) (id: t.id, nav: t.nav),
    ], classic: true);
    expect(
      [
        for (final n in noSidechains)
          if (n.separatorBefore) n.label,
      ],
      ['Send/Receive', 'Regtest Scripts', 'Console'],
    );
    expect(
      withGroupSeparators([
        for (final t in bitwindowNavTabs(drivechain: true)) (id: t.id, nav: t.nav),
      ], classic: false).any((n) => n.separatorBefore),
      isFalse,
      reason: 'Modern keeps its tabs as they are',
    );
  });

  group('Network tab', () {
    Future<void> pumpNetwork(WidgetTester tester, BitcoinNetwork network) async {
      await GetIt.I.reset();
      GetIt.I.registerSingleton<BitcoinConfProvider>(_FakeConf(network));
      GetIt.I.registerSingleton<NetworkProvider>(_FakeNetwork());
      await tester.pumpSailPage(MiningPage(key: ValueKey(network)));
      await tester.pump();
    }

    testWidgets('eCash: Overview, Block Explorer, Mining, Pools, then Logs; Overview shows first', (tester) async {
      await pumpNetwork(tester, BitcoinNetwork.BITCOIN_NETWORK_ECASH);

      expect(_subtabs(tester), ['Overview', 'Block Explorer', 'Mining', 'Pools', 'Logs']);
      expect(find.text('Network Statistics'), findsOneWidget);
      expect(find.text('101'), findsOneWidget);
    });

    testWidgets('signet: the Mining subtab names the server that signs every block', (tester) async {
      await pumpNetwork(tester, BitcoinNetwork.BITCOIN_NETWORK_SIGNET);

      expect(_subtabs(tester), ['Overview', 'Block Explorer', 'Mining', 'Pools', 'Logs']);
      MiningPage.openSubtab(MiningPage.miningSubtabLabel);
      await tester.pump();
      expect(
        find.text(
          'On Signet, you cannot mine. Mining is done by a server located at node.signet.drivechain.info:38333, '
          'which signs blocks using key 42016c7b…bd2c.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('Logs shows the app log, with no back bar', (tester) async {
      final dir = Directory.systemTemp.createTempSync('network-logs');
      addTearDown(() => dir.deleteSync(recursive: true));
      final log = File('${dir.path}/bitwindow.log')..writeAsStringSync('');
      await pumpNetwork(tester, BitcoinNetwork.BITCOIN_NETWORK_SIGNET);
      GetIt.I.registerSingleton<WindowProvider>((await tester.runAsync(() => WindowProvider.newInstance(log, dir)))!);
      GetIt.I.registerSingleton<LogProvider>(LogProvider());

      MiningPage.openSubtab(MiningPage.logsSubtabLabel);
      await tester.pump();

      final page = tester.widget<LogPage>(find.byType(LogPage));
      expect(page.logPath, log.path);
      expect(page.title, 'Bitwindow Logs');
      expect(page.backBar, isFalse);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('Tools: Hash Calculator, Merkle Tree, Converter, HD Wallet Explorer, Decode Transaction, then Learn', (
    tester,
  ) async {
    await tester.pumpSailPage(const LearnPage());
    await tester.pump();

    expect(_subtabs(tester), [
      'Hash Calculator',
      'Merkle Tree',
      'Converter',
      'HD Wallet Explorer',
      'Decode Transaction',
      'Learn',
    ]);
    expect(find.byType(HashCalculator), findsOneWidget);
  });
}
