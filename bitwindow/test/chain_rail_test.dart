import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

class _Binaries extends ChangeNotifier implements BinaryProvider {
  final Set<BinaryType> up = {};
  final Set<BinaryType> starting = {};
  final Map<BinaryType, String> failed = {};
  final Map<BinaryType, String> crashed = {};

  @override
  List<Binary> binaries = [];

  @override
  bool isConnected(Binary binary) => up.contains(binary.type);

  @override
  bool isInitializing(Binary binary) => starting.contains(binary.type);

  @override
  bool isStopping(Binary binary) => false;

  @override
  bool isSidechainUp(Binary binary) => isConnected(binary);

  @override
  String? connectionError(Binary binary) => crashed[binary.type];

  @override
  String? startupError(Binary binary) => failed[binary.type];

  @override
  String? orchestratorName(Binary binary) => binary.name.toLowerCase();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Binary _installed(Binary base) => base.copyWith(
  metadata: base.metadata.copyWith(
    remoteTimestamp: null,
    downloadedTimestamp: DateTime(2026),
    binaryPath: File('/tmp/${base.name}'),
    updateable: true,
  ),
);

SailThemeData _theme(SailThemeStyle style) =>
    SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter, style);

class _Backend extends ChangeNotifier implements BackendStateProvider {
  @override
  Map<String, BinaryStatusMsg> binaries = {};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Conf extends ChangeNotifier implements BitcoinConfProvider {
  @override
  BitcoinNetwork network = BitcoinNetwork.BITCOIN_NETWORK_SIGNET;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sidechains extends ChangeNotifier implements SidechainProvider {
  @override
  List<SidechainOverview?> sidechains = List.filled(256, null);

  @override
  List<SidechainProposal> sidechainProposals = [];

  @override
  bool loaded = false;

  void activate(int slot) => sidechains[slot] = SidechainOverview(ListSidechainsResponse_Sidechain(slot: slot), [], []);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Binaries binaries;
  late ChainRail rail;
  late _Conf conf;
  late _Sidechains activation;

  setUp(() async {
    await GetIt.I.reset();
    binaries = _Binaries()..binaries = [_installed(Thunder()), _installed(BitNames())];
    binaries.up.add(BinaryType.BINARY_TYPE_THUNDER);
    binaries.failed[BinaryType.BINARY_TYPE_BITNAMES] = 'port in use';
    GetIt.I.registerSingleton<BinaryProvider>(binaries);
    conf = _Conf();
    GetIt.I.registerSingleton<BitcoinConfProvider>(conf);
    activation = _Sidechains();
    GetIt.I.registerSingleton<SidechainProvider>(activation);
    rail = ChainRail();
  });

  tearDown(() => GetIt.I.reset());

  Future<void> pumpRail(WidgetTester tester, {bool sidechains = true}) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: SailTheme(
          data: _theme(SailThemeStyle.bitwindowV2),
          child: Scaffold(
            body: ChainRailLayout(
              rail: rail,
              sidechains: sidechains,
              child: const Center(child: Text('page')),
            ),
          ),
        ),
      ),
    );
  }

  Finder item(String key) => find.byKey(ValueKey('chain_rail_$key'));
  Finder tile(String key) => find.descendant(of: item(key), matching: find.byKey(const ValueKey('chain_rail_tile')));
  Finder label(String key, String text) => find.descendant(of: item(key), matching: find.text(text));

  testWidgets('the rail has a fixed width, and the page fills the rest', (tester) async {
    await pumpRail(tester);

    final railSize = tester.getSize(find.byKey(const ValueKey('chain_rail')));
    expect(railSize.width, chainRailWidth);
    expect(tester.getCenter(find.text('page')).dx, closeTo(chainRailWidth + (1200 - chainRailWidth) / 2, 1));
  });

  testWidgets('each chain shows its name under a 40 px tile, centered', (tester) async {
    await pumpRail(tester);
    final thunder = Thunder().registryKey;

    expect(tester.getSize(tile(thunder)), const Size(40, 40));
    final tileRect = tester.getRect(tile(thunder));
    final labelRect = tester.getRect(label(thunder, 'Thunder'));
    expect(labelRect.top, greaterThanOrEqualTo(tileRect.bottom));
    expect(labelRect.center.dx, closeTo(tileRect.center.dx, 1));
    expect(tester.widget<Text>(label(thunder, 'Thunder')).style!.fontSize, 11);
  });

  testWidgets('L1 is named after the coin of the network', (tester) async {
    await pumpRail(tester);
    expect(label('l1', 'eCash'), findsOneWidget);

    conf.network = BitcoinNetwork.BITCOIN_NETWORK_MAINNET;
    conf.notifyListeners();
    await tester.pump();
    expect(label('l1', 'Bitcoin'), findsOneWidget);
  });

  testWidgets('the selected chain has a filled tile and the main text colour, the others neither', (tester) async {
    await pumpRail(tester);
    final colors = SailTheme.of(tester.element(item('l1'))).colors;
    final thunder = Thunder().registryKey;

    BoxDecoration fill(String key) => tester.widget<Container>(tile(key)).decoration! as BoxDecoration;
    Color? textColor(String key, String text) => tester.widget<Text>(label(key, text)).style!.color;

    expect(fill('l1').color, colors.backgroundSecondary);
    expect(fill('l1').border, Border.all(color: colors.border));
    expect(textColor('l1', 'eCash'), colors.text);
    expect(fill(thunder).color, isNull);
    expect(fill(thunder).border, isNull);
    expect(textColor(thunder, 'Thunder'), colors.textSecondary);

    await tester.tap(item(thunder));
    await tester.pumpAndSettle();
    expect(fill(thunder).color, colors.backgroundSecondary);
    expect(textColor(thunder, 'Thunder'), colors.text);
    expect(fill('l1').color, isNull);
  });

  testWidgets('the rail holds only chains: no pickers, soft forks, deposit or run buttons', (tester) async {
    await pumpRail(tester);
    final rail = find.byKey(const ValueKey('chain_rail'));

    expect(find.descendant(of: rail, matching: find.byType(SailDropdownButton<String>)), findsNothing);
    expect(find.descendant(of: rail, matching: find.byType(SailButton)), findsNothing);
    expect(find.descendant(of: rail, matching: find.text('Soft forks')), findsNothing);
    expect(find.descendant(of: rail, matching: find.text('Network')), findsNothing);
    final keys = [
      for (final widget in tester.widgetList(find.descendant(of: rail, matching: find.byWidgetPredicate((_) => true))))
        if (widget.key case ValueKey<String>(:final value)) value,
    ];
    expect(keys.where((k) => k.contains('deposit') || k.contains('run') || k.contains('soft_fork')), isEmpty);
  });

  testWidgets('installed chains come after L1, and the chains that are not installed come last', (tester) async {
    await pumpRail(tester);

    double top(String key) => tester.getTopLeft(item(key)).dy;
    final installed = [Thunder().registryKey, BitNames().registryKey];
    final others = [BitAssets().registryKey, Truthcoin().registryKey, ZSide().registryKey];
    for (final key in installed) {
      expect(top(key), greaterThan(top('l1')));
      for (final other in others) {
        expect(top(key), lessThan(top(other)));
      }
    }
  });

  test('each sidechain has its own colour', () {
    final types = [
      for (final chain in [Thunder(), BitNames(), BitAssets(), Truthcoin(), ZSide(), Photon(), CoinShift(), Sidepot()])
        chain.type,
    ];
    final colours = types.map(chainColor).toList();
    expect(colours, everyElement(isNotNull));
    expect(colours.toSet(), hasLength(types.length));
    expect(chainColor(BinaryType.BINARY_TYPE_UNSPECIFIED), isNull);
  });

  testWidgets('a chain icon in the rail has the chain colour, and a chain that is not installed is dimmed', (
    tester,
  ) async {
    await pumpRail(tester);

    ColorFilter? iconFilter(Sidechain chain) {
      final picture = tester.widget(
        find
            .descendant(
              of: item(chain.registryKey),
              matching: find.byWidgetPredicate((w) => w.runtimeType.toString() == 'SvgPicture'),
            )
            .first,
      );
      return (picture as dynamic).colorFilter as ColorFilter?;
    }

    for (final chain in [Thunder(), BitNames(), BitAssets()]) {
      expect(iconFilter(chain), ColorFilter.mode(chainColor(chain.type)!, BlendMode.srcIn));
    }
    double opacity(Sidechain chain) =>
        tester.widget<Opacity>(find.descendant(of: item(chain.registryKey), matching: find.byType(Opacity))).opacity;
    expect(opacity(Thunder()), 1);
    expect(opacity(BitAssets()), 0.45);
  });

  List<SailStatusTone> tones(WidgetTester tester, String key) => [
    for (final dot in tester.widgetList<SailStatusDot>(
      find.descendant(of: item(key), matching: find.byType(SailStatusDot)),
    ))
      dot.tone,
  ];

  testWidgets('a status dot shows a running chain, a chain with a problem, and none on a chain not installed', (
    tester,
  ) async {
    await pumpRail(tester);

    expect(tones(tester, Thunder().registryKey), [SailStatusTone.success]);
    expect(tones(tester, BitNames().registryKey), [SailStatusTone.error]);
    expect(tones(tester, BitAssets().registryKey), isEmpty);
  });

  testWidgets('the status dot sits in the top right corner of the tile', (tester) async {
    await pumpRail(tester);
    final thunder = Thunder().registryKey;

    final tileRect = tester.getRect(tile(thunder));
    final dot = tester.getRect(find.descendant(of: item(thunder), matching: find.byType(SailStatusDot)));
    expect(dot.top - tileRect.top, 4);
    expect(tileRect.right - dot.right, 4);
  });

  testWidgets('a chain with no build for the network shows a neutral dot', (tester) async {
    binaries.failed.clear();
    final backend = _Backend()
      ..binaries['bitnames'] = BinaryStatusMsg(name: 'bitnames', unavailable: 'BitNames has no build for eCash yet.');
    GetIt.I.registerSingleton<BackendStateProvider>(backend);
    await pumpRail(tester);

    expect(tones(tester, BitNames().registryKey), [SailStatusTone.neutral]);
  });

  testWidgets('a chain that starts shows a warning dot', (tester) async {
    binaries.failed.clear();
    binaries.starting.add(BinaryType.BINARY_TYPE_BITNAMES);
    await pumpRail(tester);

    expect(tones(tester, BitNames().registryKey), [SailStatusTone.warning]);
  });

  testWidgets('a chain that crashed shows an error dot, and the error in the tooltip of the chain', (tester) async {
    const error = "error: invalid value 'mainnet' for '--network'";
    binaries.failed.clear();
    binaries.crashed[BinaryType.BINARY_TYPE_BITNAMES] = error;
    await pumpRail(tester);

    expect(tones(tester, BitNames().registryKey), [SailStatusTone.error]);
    expect(
      find.descendant(
        of: item(BitNames().registryKey),
        matching: find.byWidgetPredicate((w) => w is SailTooltip && w.message == 'Not running · $error'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a tap on a chain selects it, and a tap on L1 goes back', (tester) async {
    await pumpRail(tester);

    await tester.tap(find.text('Thunder'));
    await tester.pumpAndSettle();
    expect(rail.chain, Thunder().registryKey);

    await tester.tap(find.text('eCash'));
    await tester.pumpAndSettle();
    expect(rail.chain, isNull);
  });

  testWidgets('a network with no sidechains shows L1 alone', (tester) async {
    await pumpRail(tester, sidechains: false);

    expect(item('l1'), findsOneWidget);
    expect(item(Thunder().registryKey), findsNothing);
    expect(item(BitAssets().registryKey), findsNothing);
  });

  testWidgets('the L1 top bar holds the wallet picker at the start, and the network picker before the end', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const routes = [TopNavRoute(label: 'Overview', icon: SailSVGAsset.house)];
    final router = RootStackRouter.build(
      routes: [
        NamedRouteDef(
          name: 'HomeRoute',
          initial: true,
          builder: (context, data) => AutoTabsRouter(
            routes: const [NamedRoute('OverviewRoute')],
            builder: (context, child) => Scaffold(
              body: Column(
                children: [
                  const RailL1TopNav(
                    routes: routes,
                    locked: false,
                    wallet: Text('wallet picker'),
                    network: Text('network picker'),
                    end: Text('end'),
                  ),
                  Expanded(child: child),
                ],
              ),
            ),
          ),
          children: [NamedRouteDef(name: 'OverviewRoute', builder: (_, _) => const SizedBox())],
        ),
      ],
    );
    await tester.pumpWidget(
      SailTheme(
        data: _theme(SailThemeStyle.bitwindowV2),
        child: MaterialApp.router(routerConfig: router.config()),
      ),
    );
    await tester.pump();

    double left(String text) => tester.getTopLeft(find.text(text)).dx;
    expect(left('wallet picker'), lessThan(left('Overview')));
    expect(left('Overview'), lessThan(left('network picker')));
    expect(left('network picker'), lessThan(left('end')));
  });

  double rowTop(WidgetTester tester, Sidechain chain) => tester.getTopLeft(item(chain.registryKey)).dy;

  testWidgets('regtest shows every sidechain, active or not', (tester) async {
    conf.network = BitcoinNetwork.BITCOIN_NETWORK_REGTEST;
    activation.loaded = true;
    await pumpRail(tester);

    expect(rowTop(tester, BitNames()), lessThan(rowTop(tester, BitAssets())));
    for (final chain in [Truthcoin(), ZSide()]) {
      expect(item(chain.registryKey), findsOneWidget);
    }
  });

  testWidgets('signet leaves an inactive chain out of the rail', (tester) async {
    activation
      ..loaded = true
      ..activate(Thunder().slot)
      ..activate(BitAssets().slot);
    await pumpRail(tester);

    expect(rowTop(tester, Thunder()), lessThan(rowTop(tester, BitAssets())));
    for (final chain in [BitNames(), Truthcoin(), ZSide()]) {
      expect(item(chain.registryKey), findsNothing);
    }
  });

  test('a rail that goes out of use drops its chain, so L1 shows when it comes back', () async {
    rail.inUse = true;
    await rail.show({'chain': 'thunder'});

    rail.inUse = false;
    expect(rail.chain, isNull);

    rail.inUse = true;
    expect(rail.chain, isNull);
  });

  test('the rail tells its listeners only when the chain changes', () async {
    var changes = 0;
    rail.addListener(() => changes++);

    await rail.show({'chain': 'thunder'});
    await rail.show({'chain': 'thunder'});
    rail.showL1();
    rail.showL1();

    expect(changes, 2);
    expect(rail.chain, isNull);
  });

  for (final (style, shown) in [(SailThemeStyle.bitwindowV2, true), (SailThemeStyle.classic, false)]) {
    testWidgets('the ${style.name} look ${shown ? 'shows' : 'does not show'} the rail on a desktop', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      late bool result;
      await tester.pumpWidget(
        MaterialApp(
          home: SailTheme(
            data: _theme(style),
            child: Builder(
              builder: (context) {
                result = chainRailShown(context);
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      expect(result, shown);
    });
  }

  testWidgets('a phone does not show the rail', (tester) async {
    SailStyleValues.phoneLayoutOverride = true;
    addTearDown(() => SailStyleValues.phoneLayoutOverride = null);
    late bool result;
    await tester.pumpWidget(
      MaterialApp(
        home: SailTheme(
          data: _theme(SailThemeStyle.bitwindowV2),
          child: Builder(
            builder: (context) {
              result = chainRailShown(context);
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    expect(result, isFalse);
  });
}
