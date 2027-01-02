import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/providers/solana_provider.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:bitwindow/widgets/open_tool.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'modern_harness.dart';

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

SailThemeData _theme(SailThemeStyle style, {bool dark = false}) => dark
    ? SailThemeData.darkTheme(SailColorScheme.orange, true, SailFontValues.inter, style)
    : SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter, style);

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

class _Solana extends ChangeNotifier implements SolanaProvider {
  int opened = 0;

  @override
  bool get shown => true;

  @override
  Future<void> open() async => opened++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Binaries binaries;
  late ChainRail rail;
  late ShellPage? l1Page;
  late _Conf conf;
  late _Sidechains activation;

  setUp(() async {
    await GetIt.I.reset();
    binaries = _Binaries()..binaries = [_installed(Thunder()), _installed(BitNamesII())];
    binaries.up.add(BinaryType.BINARY_TYPE_THUNDER);
    binaries.failed[BinaryType.BINARY_TYPE_BITNAMES2] = 'port in use';
    GetIt.I.registerSingleton<BinaryProvider>(binaries);
    conf = _Conf();
    GetIt.I.registerSingleton<BitcoinConfProvider>(conf);
    activation = _Sidechains();
    GetIt.I.registerSingleton<SidechainProvider>(activation);
    rail = ChainRail();
    GetIt.I.registerSingleton<ChainRail>(rail);
    l1Page = ShellPage.home;
  });

  tearDown(() => GetIt.I.reset());

  Future<void> pumpRail(WidgetTester tester, {bool sidechains = true, bool locked = false, bool dark = false}) async {
    final actions = ChainNavActions(
      rail: rail,
      l1Page: () => l1Page,
      openL1: (page) {
        l1Page = page;
        rail.showL1();
      },
      openDrivechain: () {
        l1Page = null;
        rail.showL1();
      },
    );
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: SailTheme(
          data: _theme(SailThemeStyle.bitwindowV2, dark: dark),
          child: Scaffold(
            body: ChainRailLayout(
              actions: actions,
              sidechains: sidechains,
              locked: locked,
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

  double rowTop(WidgetTester tester, Sidechain chain) => tester.getTopLeft(item(chain.registryKey)).dy;

  testWidgets('the rail has a fixed width, and the page fills the rest', (tester) async {
    await pumpRail(tester);

    final railSize = tester.getSize(find.byKey(const ValueKey('modern_side_nav')));
    expect(railSize.width, modernNavWidth);
    expect(tester.getCenter(find.text('page')).dx, closeTo(modernNavWidth + (1200 - modernNavWidth) / 2, 1));
  });

  testWidgets('each chain shows its name beside a 40 px tile, on its centre line', (tester) async {
    await pumpRail(tester);
    final thunder = Thunder().registryKey;

    expect(tester.getSize(tile(thunder)), const Size(40, 40));
    final tileRect = tester.getRect(tile(thunder));
    final labelRect = tester.getRect(label(thunder, 'Thunder'));
    expect(labelRect.left, greaterThanOrEqualTo(tileRect.right));
    expect(labelRect.center.dy, closeTo(tileRect.center.dy, 1));
    expect(tester.widget<Text>(label(thunder, 'Thunder')).style!.fontSize, 16);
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
    final rail = find.byKey(const ValueKey('modern_side_nav'));

    expect(find.descendant(of: rail, matching: find.byType(SailDropdownButton<String>)), findsNothing);
    expect(find.descendant(of: rail, matching: find.byType(SailButton)), findsNothing);
    expect(find.descendant(of: rail, matching: find.text('Soft Forks')), findsNothing);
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
    final installed = [Thunder().registryKey, BitNamesII().registryKey];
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
      for (final chain in [
        Thunder(),
        BitNamesII(),
        BitAssets(),
        Truthcoin(),
        ZSide(),
        Photon(),
        CoinShift(),
        Sidepot(),
      ])
        chain.type,
    ];
    final colours = types.map(chainColor).toList();
    expect(colours, everyElement(isNotNull));
    expect(colours.toSet(), hasLength(types.length));
    expect(chainColor(BinaryType.BINARY_TYPE_UNSPECIFIED), isNull);
  });

  for (final dark in [false, true]) {
    testWidgets('a chain icon in the rail has the chain colour, and a chain that is not installed is grey, '
        '${dark ? 'dark' : 'light'}', (tester) async {
      await pumpRail(tester, dark: dark);
      final colors = _theme(SailThemeStyle.bitwindowV2, dark: dark).colors;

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

      final context = tester.element(item(Thunder().registryKey));
      for (final chain in [Thunder(), BitNamesII()]) {
        expect(iconFilter(chain), ColorFilter.mode(iconTint(context, chainColor(chain.type))!, BlendMode.srcIn));
      }
      expect(iconFilter(BitAssets()), ColorFilter.mode(colors.textSecondary, BlendMode.srcIn));
      double luminance(Color c) => c.computeLuminance() + 0.05;
      final (icon, back) = (luminance(colors.textSecondary), luminance(colors.background));
      expect(max(icon, back) / min(icon, back), greaterThanOrEqualTo(3));
      expect(find.descendant(of: item(BitAssets().registryKey), matching: find.byType(Opacity)), findsNothing);
    });
  }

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
    expect(tones(tester, BitNamesII().registryKey), [SailStatusTone.error]);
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
      ..binaries['bitnames2'] = BinaryStatusMsg(
        name: 'bitnames2',
        unavailable: 'BitNames II has no build for eCash yet.',
      );
    GetIt.I.registerSingleton<BackendStateProvider>(backend);
    await pumpRail(tester);

    expect(tones(tester, BitNamesII().registryKey), [SailStatusTone.neutral]);
  });

  testWidgets('a chain that starts shows a warning dot', (tester) async {
    binaries.failed.clear();
    binaries.starting.add(BinaryType.BINARY_TYPE_BITNAMES2);
    await pumpRail(tester);

    expect(tones(tester, BitNamesII().registryKey), [SailStatusTone.warning]);
  });

  testWidgets('a chain that crashed shows an error dot, and the error in the tooltip of the chain', (tester) async {
    const error = "error: invalid value 'mainnet' for '--network'";
    binaries.failed.clear();
    binaries.crashed[BinaryType.BINARY_TYPE_BITNAMES2] = error;
    await pumpRail(tester);

    expect(tones(tester, BitNamesII().registryKey), [SailStatusTone.error]);
    expect(
      find.descendant(
        of: item(BitNamesII().registryKey),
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

  Finder page(ShellPage page) => find.byKey(ValueKey('chain_page_${page.name}'));

  ShellPage selectedPage(WidgetTester tester) =>
      tester.widgetList<ChainPageItem>(find.byType(ChainPageItem)).singleWhere((item) => item.selected).page;

  testWidgets('the open chain alone shows its pages, under its row', (tester) async {
    await pumpRail(tester);
    expect(find.byType(ChainPageItem), findsNWidgets(ShellPage.values.length));
    expect(selectedPage(tester), ShellPage.home);
    expect(tester.getTopLeft(page(ShellPage.more)).dy, lessThan(tester.getTopLeft(item('drivechain')).dy));

    await tester.tap(find.text('Thunder'));
    await tester.pumpAndSettle();
    expect(find.byType(ChainPageItem), findsNWidgets(ShellPage.values.length));
    expect(tester.getTopLeft(page(ShellPage.home)).dy, greaterThan(rowTop(tester, Thunder())));
    expect(tester.getTopLeft(page(ShellPage.more)).dy, lessThan(rowTop(tester, BitNamesII())));
  });

  testWidgets('a change of chain keeps the page', (tester) async {
    await pumpRail(tester);

    await tester.tap(page(ShellPage.activity));
    await tester.tap(find.text('Thunder'));
    await tester.pumpAndSettle();
    expect(rail.chainPage, ShellPage.activity);
    expect(selectedPage(tester), ShellPage.activity);

    await tester.tap(find.text('eCash'));
    await tester.pumpAndSettle();
    expect(l1Page, ShellPage.activity);
  });

  testWidgets('Drivechain has no pages, and a chain opened from it starts at Home', (tester) async {
    await pumpRail(tester);

    await tester.tap(find.text('Drivechain'));
    rail.chainPage = ShellPage.more;
    await tester.pumpAndSettle();
    expect(find.byType(ChainPageItem), findsNothing);

    await tester.tap(find.text('Thunder'));
    await tester.pumpAndSettle();
    expect(rail.chainPage, ShellPage.home);
  });

  testWidgets('a locked nav ignores a tap', (tester) async {
    await pumpRail(tester, locked: true);

    await tester.tap(find.text('Thunder'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(rail.chain, isNull);
  });

  testWidgets('regtest shows every sidechain, active or not', (tester) async {
    conf.network = BitcoinNetwork.BITCOIN_NETWORK_REGTEST;
    activation.loaded = true;
    await pumpRail(tester);

    expect(rowTop(tester, BitNamesII()), lessThan(rowTop(tester, BitAssets())));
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
    for (final chain in [BitNamesII(), Truthcoin(), ZSide()]) {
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

  test('a move to another page closes the page over it', () async {
    rail.inUse = true;
    for (final move in [
      () async => rail.showL1(),
      () => rail.show({'chain': 'thunder'}),
      () async => rail.closeOver(),
    ]) {
      rail.showOver(const SizedBox());
      expect(rail.over, isNotNull);
      await move();
      expect(rail.over, isNull);
    }
  });

  testWidgets('a tool page shows beside the side nav, and over the window without it', (tester) async {
    late BuildContext context;
    await pumpModern(
      tester,
      Builder(
        builder: (c) {
          context = c;
          return const SizedBox();
        },
      ),
    );
    rail
      ..inUse = true
      ..sideNav = true;
    const tool = SizedBox(key: ValueKey('tool'));
    unawaited(pushModernTool(context, tool));
    await tester.pumpAndSettle();
    expect(rail.over, tool);
    expect(find.byWidget(tool), findsNothing);

    rail
      ..closeOver()
      ..sideNav = false;
    unawaited(pushModernTool(context, tool));
    await tester.pumpAndSettle();
    expect(find.byWidget(tool), findsOneWidget);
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

  group('Solana', () {
    late _Solana solana;

    setUp(() {
      solana = _Solana();
      GetIt.I.registerSingleton<SolanaProvider>(solana);
    });

    testWidgets('the Solana row comes after the installed chains, and before the chains that are not installed', (
      tester,
    ) async {
      await pumpRail(tester);

      double top(String key) => tester.getTopLeft(item(key)).dy;
      expect(top('solana'), greaterThan(top(BitNamesII().registryKey)));
      expect(top('solana'), lessThan(top(BitAssets().registryKey)));
      expect(label('solana', 'Solana'), findsOneWidget);
    });

    for (final dark in [false, true]) {
      testWidgets('the Solana row has a sun with the Thunder tint, no status dot, and a grey open-in-new-tab icon, '
          '${dark ? 'dark' : 'light'}', (tester) async {
        await pumpRail(tester, dark: dark);
        final colors = _theme(SailThemeStyle.bitwindowV2, dark: dark).colors;

        final pictures = tester
            .widgetList(
              find.descendant(
                of: item('solana'),
                matching: find.byWidgetPredicate((w) => w.runtimeType.toString() == 'SvgPicture'),
              ),
            )
            .map((p) => (p as dynamic).colorFilter as ColorFilter?)
            .toList();
        final context = tester.element(item('solana'));
        expect(pictures, [
          ColorFilter.mode(iconTint(context, chainColor(BinaryType.BINARY_TYPE_THUNDER))!, BlendMode.srcIn),
          ColorFilter.mode(colors.textSecondary, BlendMode.srcIn),
        ]);
        expect(find.descendant(of: item('solana'), matching: find.byType(SailStatusDot)), findsNothing);
      });
    }

    testWidgets('a tap on the Solana row opens the site', (tester) async {
      await pumpRail(tester);

      await tester.tap(item('solana'));
      await tester.pump();

      expect(solana.opened, 1);
    });
  });
}
