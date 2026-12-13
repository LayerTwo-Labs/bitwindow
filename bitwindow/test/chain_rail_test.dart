import 'dart:io';

import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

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

  final List<String> calls = [];

  @override
  Future<void> start(Binary binary, {bool background = false}) async => calls.add('start ${binary.name} $background');

  @override
  Future<void> stop(Binary binary, {bool skipDownstream = false}) async => calls.add('stop ${binary.name}');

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

class _NodeMode extends ChangeNotifier implements NodeModeProvider {
  @override
  wmpb.NodeMode mode = wmpb.NodeMode.NODE_MODE_FULL;

  @override
  bool remoteEnforcerAvailable = false;

  @override
  bool get isFull => mode == wmpb.NodeMode.NODE_MODE_FULL;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Binaries binaries;
  late ChainRail rail;
  late _Conf conf;
  late _Sidechains activation;
  late List<String> deposits;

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
    GetIt.I.registerSingleton<NodeModeProvider>(_NodeMode());
    rail = ChainRail();
    deposits = [];
  });

  tearDown(() => GetIt.I.reset());

  Future<void> pumpRail(WidgetTester tester, {bool sidechains = true, VoidCallback? onSoftForks}) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: SailTheme(
          data: _theme(SailThemeStyle.bitwindowV2),
          child: Scaffold(
            body: ChainRailLayout(
              rail: rail,
              wallet: const Text('wallet picker'),
              network: const Text('network picker'),
              sidechains: sidechains,
              onDeposit: (_, chain) => deposits.add(chain.name),
              onSoftForks: onSoftForks,
              child: const Center(child: Text('page')),
            ),
          ),
        ),
      ),
    );
  }

  double railWidth(WidgetTester tester) => tester.getSize(find.byKey(const ValueKey('chain_rail'))).width;

  Future<TestGesture> hover(WidgetTester tester, [TestGesture? reuse]) async {
    final mouse = reuse ?? await tester.createGesture(kind: PointerDeviceKind.mouse);
    if (reuse == null) {
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: const Offset(1100, 450));
    } else {
      await mouse.moveTo(const Offset(1100, 450));
    }
    await tester.pumpAndSettle();
    await mouse.moveTo(const Offset(30, 450));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    return mouse;
  }

  testWidgets('the rail is closed to icons, and the pickers show as icons', (tester) async {
    await pumpRail(tester);

    expect(railWidth(tester), chainRailClosedWidth);
    expect(find.text('wallet picker'), findsNothing);
    expect(find.text('network picker'), findsNothing);
    expect(find.text('page'), findsOneWidget);
  });

  testWidgets('the rail opens over the page on hover, and closes when the pointer leaves', (tester) async {
    await pumpRail(tester);
    final pageLeft = tester.getTopLeft(find.text('page')).dx;

    final mouse = await hover(tester);
    expect(railWidth(tester), chainRailOpenWidth);
    expect(find.text('wallet picker'), findsOneWidget);
    expect(find.text('network picker'), findsOneWidget);
    expect(tester.getTopLeft(find.text('page')).dx, pageLeft);

    await mouse.moveTo(const Offset(1100, 450));
    await tester.pumpAndSettle();
    expect(railWidth(tester), chainRailClosedWidth);
  });

  testWidgets('the open rail puts the wallet and network pickers on the form-field fill', (tester) async {
    await pumpRail(tester);
    await hover(tester);
    await tester.pumpAndSettle();

    final fields = tester.widgetList<DecoratedBox>(find.byKey(const Key('chain_rail_field')));
    final surface = SailTheme.of(tester.element(find.text('wallet picker'))).colors.formField;
    expect(fields, hasLength(2));
    for (final field in fields) {
      expect((field.decoration as BoxDecoration).color, surface);
    }
  });

  testWidgets('the rail stays open while one of its menus is open', (tester) async {
    await pumpRail(tester);
    final mouse = await hover(tester);
    final openMenus = HoverHold.maybeOf(tester.element(find.byKey(const ValueKey('chain_rail_l1'))))!;

    openMenus.value += 1;
    await mouse.moveTo(const Offset(1100, 450));
    await tester.pumpAndSettle();
    expect(railWidth(tester), chainRailOpenWidth);

    openMenus.value -= 1;
    await tester.pumpAndSettle();
    expect(railWidth(tester), chainRailClosedWidth);
  });

  testWidgets('installed chains are under Your Sidechains, the others under Available Sidechains', (tester) async {
    await pumpRail(tester);

    final yours = tester.getTopLeft(find.text('Your Sidechains')).dy;
    final available = tester.getTopLeft(find.text('Available Sidechains')).dy;
    double rowTop(String key) => tester.getTopLeft(find.byKey(ValueKey('chain_rail_$key'))).dy;

    for (final key in [Thunder().registryKey, BitNames().registryKey]) {
      expect(rowTop(key), inInclusiveRange(yours, available));
    }
    for (final key in [BitAssets().registryKey, Truthcoin().registryKey, ZSide().registryKey]) {
      expect(rowTop(key), greaterThan(available));
    }
    expect(rowTop('l1'), lessThan(yours));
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

  testWidgets('a chain icon in the rail has the chain colour', (tester) async {
    await pumpRail(tester);

    ColorFilter? iconFilter(Sidechain chain) {
      final picture = tester.widget(
        find
            .descendant(
              of: find.byKey(ValueKey('chain_rail_${chain.registryKey}')),
              matching: find.byWidgetPredicate((w) => w.runtimeType.toString() == 'SvgPicture'),
            )
            .first,
      );
      return (picture as dynamic).colorFilter as ColorFilter?;
    }

    for (final chain in [Thunder(), BitNames(), BitAssets()]) {
      expect(iconFilter(chain), ColorFilter.mode(chainColor(chain.type)!, BlendMode.srcIn));
    }
  });

  testWidgets('a status dot shows a running chain, a chain with a problem, and none on an available chain', (
    tester,
  ) async {
    await pumpRail(tester);

    List<SailStatusTone> tones(String key) => [
      for (final dot in tester.widgetList<SailStatusDot>(
        find.descendant(of: find.byKey(ValueKey('chain_rail_$key')), matching: find.byType(SailStatusDot)),
      ))
        dot.tone,
    ];

    expect(tones(Thunder().registryKey).toSet(), {SailStatusTone.success});
    expect(tones(BitNames().registryKey).toSet(), {SailStatusTone.error});
    expect(tones(BitAssets().registryKey), isEmpty);
  });

  testWidgets('the rail opens on the first frame of a hover', (tester) async {
    await pumpRail(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(1100, 450));
    await tester.pump();

    await mouse.moveTo(const Offset(30, 450));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));

    expect(railWidth(tester), greaterThan(chainRailClosedWidth));
  });

  testWidgets('the rail stays open after a tap while the pointer is on it', (tester) async {
    await pumpRail(tester);
    await hover(tester);

    await tester.tap(find.text('Thunder'));
    await tester.pumpAndSettle();

    expect(railWidth(tester), chainRailOpenWidth);
  });

  testWidgets(
    'the closed wallet box is as high as a top nav tab, with the form-field fill, in a band as high as the nav',
    (
      tester,
    ) async {
      await pumpRail(tester);
      final context = tester.element(find.byKey(const ValueKey('chain_rail_head')));
      final theme = SailTheme.of(context);

      expect(tester.getSize(find.byKey(const ValueKey('chain_rail_head'))).height, theme.chrome.density.topNavHeight);
      final box = find
          .descendant(of: find.byKey(const ValueKey('chain_rail_head')), matching: find.byType(Container))
          .first;
      expect(tester.getSize(box).height, qtTabHeight(context));
      expect((tester.widget<Container>(box).decoration! as BoxDecoration).color, theme.colors.formField);
    },
  );

  testWidgets('a running chain has a stop button, a stopped chain a play button, and neither selects the chain', (
    tester,
  ) async {
    await pumpRail(tester);
    await hover(tester);
    final thunder = find.byKey(ValueKey('chain_rail_run_${Thunder().registryKey}'));
    final bitnames = find.byKey(ValueKey('chain_rail_run_${BitNames().registryKey}'));

    Finder tip(Finder button, String message) =>
        find.ancestor(of: button, matching: find.byWidgetPredicate((w) => w is SailTooltip && w.message == message));
    expect(tip(thunder, 'Stop'), findsOneWidget);
    expect(tip(bitnames, 'Start'), findsOneWidget);
    expect(find.byKey(ValueKey('chain_rail_run_${BitAssets().registryKey}')), findsNothing);

    await tester.tap(thunder);
    await tester.tap(bitnames);
    await tester.pumpAndSettle();

    expect(binaries.calls, ['stop ${Thunder().name}', 'start ${BitNames().name} true']);
    expect(rail.chain, isNull);
  });

  testWidgets('each installed chain has a deposit button, running or not, and it does not select the chain', (
    tester,
  ) async {
    await pumpRail(tester);
    await hover(tester);
    Finder deposit(Sidechain chain) => find.byKey(ValueKey('chain_rail_deposit_${chain.registryKey}'));
    expect(find.byKey(ValueKey('chain_rail_deposit_${BitAssets().registryKey}')), findsNothing);
    expect(
      tester.getTopLeft(deposit(Thunder())).dx,
      lessThan(tester.getTopLeft(find.byKey(ValueKey('chain_rail_run_${Thunder().registryKey}'))).dx),
    );

    await tester.tap(deposit(Thunder()));
    await tester.tap(deposit(BitNames()));
    await tester.pumpAndSettle();

    expect(deposits, [Thunder().name, BitNames().name]);
    expect(binaries.calls, isEmpty);
    expect(rail.chain, isNull);
  });

  testWidgets('the closed rail hides the deposit button', (tester) async {
    await pumpRail(tester);
    await tester.tap(find.byKey(ValueKey('chain_rail_deposit_${Thunder().registryKey}')), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(deposits, isEmpty);
  });

  List<SailStatusTone> tones(WidgetTester tester, String key) => [
    for (final dot in tester.widgetList<SailStatusDot>(
      find.descendant(of: find.byKey(ValueKey('chain_rail_$key')), matching: find.byType(SailStatusDot)),
    ))
      dot.tone,
  ];

  Finder busy(Sidechain chain) => find.byKey(ValueKey('chain_rail_busy_${chain.registryKey}'));
  Finder run(Sidechain chain) => find.byKey(ValueKey('chain_rail_run_${chain.registryKey}'));

  testWidgets('a chain with no build for the network has no run button', (tester) async {
    binaries.failed.clear();
    final backend = _Backend()
      ..binaries['bitnames'] = BinaryStatusMsg(name: 'bitnames', unavailable: 'BitNames has no build for eCash yet.');
    GetIt.I.registerSingleton<BackendStateProvider>(backend);
    await pumpRail(tester);
    await hover(tester);

    expect(run(BitNames()), findsNothing);
    expect(run(Thunder()), findsOneWidget);
    expect(tones(tester, BitNames().registryKey).toSet(), {SailStatusTone.neutral});
  });

  testWidgets('a chain that starts shows a spinner and a warning dot', (tester) async {
    binaries.failed.clear();
    binaries.starting.add(BinaryType.BINARY_TYPE_BITNAMES);
    await pumpRail(tester);
    await tester.pump();

    expect(busy(BitNames()), findsOneWidget);
    expect(tones(tester, BitNames().registryKey).toSet(), {SailStatusTone.warning});
    expect(busy(Thunder()), findsNothing);
  });

  testWidgets('a chain that crashed shows an error dot with the error in its tooltip', (tester) async {
    const error = "error: invalid value 'mainnet' for '--network'";
    binaries.failed.clear();
    binaries.crashed[BinaryType.BINARY_TYPE_BITNAMES] = error;
    await pumpRail(tester);
    await hover(tester);

    expect(tones(tester, BitNames().registryKey).toSet(), {SailStatusTone.error});
    expect(find.byWidgetPredicate((w) => w is SailTooltip && w.message == 'Not running · $error'), findsOneWidget);
  });

  testWidgets('a tap on play shows a spinner until the orchestrator reports a change', (tester) async {
    await pumpRail(tester);
    await hover(tester);

    await tester.tap(run(BitNames()));
    await tester.pump();
    expect(busy(BitNames()), findsOneWidget);

    binaries.failed.clear();
    binaries.up.add(BinaryType.BINARY_TYPE_BITNAMES);
    binaries.notifyListeners();
    await tester.pump();
    expect(busy(BitNames()), findsNothing);
  });

  testWidgets('the spinner of a click stops when the orchestrator reports no change in time', (tester) async {
    await pumpRail(tester);
    await hover(tester);

    await tester.tap(run(BitNames()));
    await tester.pump();
    expect(busy(BitNames()), findsOneWidget);

    await tester.pump(chainRunPendingLimit);
    expect(busy(BitNames()), findsNothing);
  });

  testWidgets('a tap on a chain selects it, and a tap on L1 goes back', (tester) async {
    await pumpRail(tester);
    final mouse = await hover(tester);

    await tester.tap(find.text('Thunder'));
    await tester.pumpAndSettle();
    expect(rail.chain, Thunder().registryKey);

    await hover(tester, mouse);
    await tester.tap(find.text('L1'));
    await tester.pumpAndSettle();
    expect(rail.chain, isNull);
  });

  testWidgets('the rail shows no soft forks when nothing opens them', (tester) async {
    await pumpRail(tester);
    await hover(tester);

    expect(find.text('Soft forks'), findsNothing);
    expect(find.byKey(const ValueKey('chain_rail_soft_fork_BIP300301')), findsNothing);
  });

  testWidgets('the rail lists the soft forks above Network, and a tap on one opens them', (tester) async {
    binaries.binaries = [...binaries.binaries, Enforcer()];
    binaries.up.add(BinaryType.BINARY_TYPE_ENFORCER);
    var opened = 0;
    await pumpRail(tester, onSoftForks: () => opened++);
    await hover(tester);

    final bip300301 = find.byKey(const ValueKey('chain_rail_soft_fork_BIP300301'));
    final bip360 = find.byKey(const ValueKey('chain_rail_soft_fork_BIP360+'));
    expect(find.text('Soft forks'), findsOneWidget);
    expect(bip300301, findsOneWidget);
    expect(bip360, findsOneWidget);
    expect(tester.getTopLeft(bip360).dy, lessThan(tester.getTopLeft(find.text('Network')).dy));

    final dots = tester.widgetList<SailStatusDot>(find.descendant(of: bip300301, matching: find.byType(SailStatusDot)));
    expect(dots.map((d) => d.tone).toSet(), {SailStatusTone.success});
    expect(find.descendant(of: bip360, matching: find.byType(SailStatusDot)), findsNothing);
    expect(find.descendant(of: bip360, matching: find.text('Coming soon')), findsOneWidget);

    await tester.tap(find.text('BIP300301'));
    await tester.pumpAndSettle();
    expect(opened, 1);
    expect(rail.chain, isNull);
  });

  testWidgets('a network with no sidechains shows L1 alone', (tester) async {
    await pumpRail(tester, sidechains: false);

    expect(find.text('Your Sidechains'), findsNothing);
    expect(find.text('Available Sidechains'), findsNothing);
    expect(find.text('Coming Soon'), findsNothing);
    expect(find.byKey(const ValueKey('chain_rail_l1')), findsOneWidget);
  });

  double rowTop(WidgetTester tester, Sidechain chain) =>
      tester.getTopLeft(find.byKey(ValueKey('chain_rail_${chain.registryKey}'))).dy;

  testWidgets('regtest shows every sidechain, active or not', (tester) async {
    conf.network = BitcoinNetwork.BITCOIN_NETWORK_REGTEST;
    activation.loaded = true;
    await pumpRail(tester);

    expect(find.text('Coming Soon'), findsNothing);
    final available = tester.getTopLeft(find.text('Available Sidechains')).dy;
    expect(rowTop(tester, BitNames()), lessThan(available));
    expect(rowTop(tester, BitAssets()), greaterThan(available));
  });

  testWidgets('signet lists an inactive chain under Coming Soon, below the other groups, with its votes', (
    tester,
  ) async {
    activation
      ..loaded = true
      ..activate(Thunder().slot)
      ..activate(BitAssets().slot)
      ..sidechainProposals = [
        SidechainProposal(slot: BitNames().slot, voteCount: 812, activationThreshold: 2016),
        SidechainProposal(slot: BitNames().slot, voteCount: 3, activationThreshold: 2016),
      ];
    await pumpRail(tester);
    await hover(tester);

    final yours = tester.getTopLeft(find.text('Your Sidechains')).dy;
    final available = tester.getTopLeft(find.text('Available Sidechains')).dy;
    final comingSoon = tester.getTopLeft(find.text('Coming Soon')).dy;
    expect(yours, lessThan(available));
    expect(available, lessThan(comingSoon));
    expect(rowTop(tester, Thunder()), inInclusiveRange(yours, available));
    expect(rowTop(tester, BitAssets()), inInclusiveRange(available, comingSoon));
    for (final chain in [BitNames(), Truthcoin(), ZSide()]) {
      expect(rowTop(tester, chain), greaterThan(comingSoon));
    }
    expect(find.text('Activation: 1 204 votes left'), findsOneWidget);
    expect(find.text('Not proposed'), findsWidgets);
    expect(find.byKey(ValueKey('chain_rail_run_${BitNames().registryKey}')), findsNothing);

    await tester.tap(find.text('BitNames'));
    await tester.pumpAndSettle();
    expect(rail.chain, isNull);
  });

  test('a proposal at its threshold has no votes left', () {
    expect(
      sidechainActivationText(4, [SidechainProposal(slot: 4, voteCount: 2100, activationThreshold: 2016)]),
      'Activation: 0 votes left',
    );
    expect(
      sidechainActivationText(4, [SidechainProposal(slot: 4, voteCount: 2015, activationThreshold: 2016)]),
      'Activation: 1 vote left',
    );
    expect(
      sidechainActivationText(4, [SidechainProposal(slot: 5, voteCount: 1, activationThreshold: 2016)]),
      'Not proposed',
    );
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
