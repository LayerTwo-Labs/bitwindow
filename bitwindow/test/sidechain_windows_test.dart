import 'dart:convert';
import 'dart:io';

import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/sidechains/chain_apps.dart';
import 'package:bitwindow/sidechains/sidechain_window.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/pages/router.gr.dart';
import 'package:sail_ui/sail_ui.dart';

class _Controller extends Fake implements WindowController {
  int shows = 0;
  final invoked = <(String, dynamic)>[];

  @override
  Future<void> show() async => shows++;

  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) async {
    invoked.add((method, arguments));
    return null;
  }
}

/// Records the windows that open, and the calls to the main window.
class _Windows extends Fake implements WindowProvider {
  final live = <WindowInfo>[];
  final opened = <(SailWindow, Map<String, dynamic>)>[];
  final toMain = <(String, dynamic)>[];
  final handlers = <String, Future<dynamic> Function(dynamic)>{};

  @override
  Directory get appDir => Directory('/data');

  WindowInfo add(String chain) {
    final info = WindowInfo(
      id: '${live.length + 1}',
      windowType: SailWindow(identifier: sidechainWindowId, name: chain),
      controller: _Controller(),
      createdAt: DateTime(2026),
      arguments: {'chain': chain},
    );
    live.add(info);
    return info;
  }

  @override
  Future<List<WindowInfo>> openWindows() async => live;

  @override
  Future<WindowInfo?> open(SailWindow windowType, {Map<String, dynamic> arguments = const {}}) async {
    opened.add((windowType, arguments));
    return null;
  }

  @override
  Future<dynamic> sendMessageToMain(String method, dynamic arguments) async => toMain.add((method, arguments));

  @override
  void onMethod(String method, Future<dynamic> Function(dynamic arguments) handler) => handlers[method] = handler;
}

void main() {
  late _Windows windows;
  late int mainShown;
  late SidechainWindows main;

  setUp(() {
    drivechainFilter.value = null;
    bundleRequest.value = null;
    windows = _Windows();
    mainShown = 0;
    main = SidechainWindows(windows: windows, showMain: () async => mainShown++);
  });

  test('while the main window shows the rail, a chain opens in the main window and no window opens', () async {
    final rail = ChainRail()..inUse = true;
    main = SidechainWindows(windows: windows, showMain: () async => mainShown++, rail: rail);

    await main.open(Thunder());

    expect(rail.chain, Thunder().registryKey);
    expect(windows.opened, isEmpty);
  });

  test('a sub-window that opens a chain also selects it in the rail', () async {
    final rail = ChainRail()..inUse = true;
    main = SidechainWindows(windows: windows, showMain: () async => mainShown++, rail: rail)..serve();

    await windows.handlers[openSidechainWindowMethod]!(jsonEncode({'chain': BitNamesII().registryKey}));

    expect(rail.chain, BitNamesII().registryKey);
    expect(windows.opened, isEmpty);
  });

  test('All Sidechains in the main window leaves the chain in the rail and shows L1', () async {
    final rail = ChainRail()..inUse = true;
    await rail.show({'chain': Thunder().registryKey});
    main = SidechainWindows(windows: windows, showMain: () async => mainShown++, rail: rail);

    await main.showSidechains();

    expect(rail.chain, isNull);
    expect(mainShown, 1);
  });

  test('Open in a new window moves the chain of the rail to its own window and shows L1', () async {
    final rail = ChainRail()..inUse = true;
    main = SidechainWindows(windows: windows, showMain: () async => mainShown++, rail: rail);
    await main.open(Thunder(), tab: const SidechainOverviewTabRoute());

    await main.openRailChainInWindow();

    expect(rail.chain, isNull);
    expect(windows.opened, hasLength(1));
    final (window, arguments) = windows.opened.single;
    expect(window.identifier, sidechainWindowId);
    expect(arguments, {'chain': 'thunder'});
  });

  test('Open in a new window with L1 in the rail opens no window', () async {
    final rail = ChainRail()..inUse = true;
    main = SidechainWindows(windows: windows, showMain: () async => mainShown++, rail: rail);

    await main.openRailChainInWindow();

    expect(windows.opened, isEmpty);
  });

  test('while the rail does not show, a chain opens in its own window', () async {
    final rail = ChainRail();
    main = SidechainWindows(windows: windows, showMain: () async => mainShown++, rail: rail);

    await main.open(Thunder());

    expect(rail.chain, isNull);
    expect(windows.opened, hasLength(1));
  });

  test('a chain with no window opens one window named after it', () async {
    await main.open(Thunder());

    expect(windows.opened, hasLength(1));
    final (window, arguments) = windows.opened.single;
    expect(window.identifier, sidechainWindowId);
    expect(window.name, 'Thunder');
    expect(arguments, {'chain': 'thunder'});
  });

  test('a chain with a window shows that window and opens no other', () async {
    final thunder = windows.add('thunder');
    await main.open(Thunder());

    expect(windows.opened, isEmpty);
    expect((thunder.controller as _Controller).shows, 1);
    expect((thunder.controller as _Controller).invoked, isEmpty, reason: 'no tab asked for');
  });

  test('a tab for an open window goes to that window', () async {
    final thunder = windows.add('thunder');
    await main.open(Thunder(), tab: const ConsoleTabRoute());

    final (method, arguments) = (thunder.controller as _Controller).invoked.single;
    expect(method, showSidechainRouteMethod);
    final request = jsonDecode(arguments as String) as Map<String, dynamic>;
    expect(request['chain'], 'thunder');
    expect((request['tab'] as Map<String, dynamic>)['name'], ConsoleTabRoute.name);
  });

  test('the window of one chain does not stand in for another', () async {
    windows.add('thunder');
    await main.open(CoinShift());

    expect(windows.opened.single.$2, {'chain': 'coinshift'});
  });

  test('a sub-window asks the main window, which opens the window', () async {
    final sub = SidechainWindows(windows: _Windows());
    final subWindows = sub.windows as _Windows;
    await sub.open(Thunder(), tab: const ConsoleTabRoute());
    await sub.showSidechains();

    expect(subWindows.opened, isEmpty);
    expect([for (final (method, _) in subWindows.toMain) method], [openSidechainWindowMethod, showSidechainsMethod]);

    main.serve();
    await windows.handlers[openSidechainWindowMethod]!(subWindows.toMain.first.$2);
    expect(windows.opened.single.$1.name, 'Thunder');
    expect((windows.opened.single.$2['tab'] as Map<String, dynamic>)['name'], ConsoleTabRoute.name);

    await windows.handlers[showSidechainsMethod]!(null);
    expect(mainShown, 1);
  });

  test('a sub-window that asks for a bundle opens it on the Drivechain page of the main window', () async {
    final sub = _Windows();
    await SidechainWindows(
      windows: sub,
    ).showSidechains(const DrivechainRequest(slot: 9, bundleSlot: 9, m6id: 'ab'));
    expect(bundleRequest.value, isNull);

    main.serve();
    await windows.handlers[showSidechainsMethod]!(sub.toMain.single.$2);

    expect(mainShown, 1);
    expect(drivechainFilter.value, 9);
    expect(bundleRequest.value, (slot: 9, m6id: 'ab'));
  });

  test('a binary with no chain view has no window', () async {
    await expectLater(main.open(BitcoinCore()), throwsStateError);
    expect(windows.opened, isEmpty);
  });

  group('chain apps', () {
    late List<List<String>> launched;
    late SidechainWindows bitwindow;

    Future<void> launch(List<String> args) async => launched.add(args);

    setUp(() {
      launched = [];
      bitwindow = SidechainWindows(windows: windows, showMain: () async => mainShown++, launch: launch);
    });

    test('BitWindow starts the app of a chain and opens no sub-window', () async {
      windows.add('thunder');
      await bitwindow.open(Thunder(), tab: const ConsoleTabRoute());

      expect(windows.opened, isEmpty);
      final args = LaunchArgs.parse(launched.single);
      expect(args.chain, 'thunder');
      expect((args.request['tab'] as Map<String, dynamic>)['name'], ConsoleTabRoute.name);
      expect(launched.single, contains('--log=/data/chains/thunder.log'));
    });

    test('a chain app starts the app of another chain, and asks BitWindow for its Sidechains tab', () async {
      final thunder = SidechainWindows(windows: windows, launch: launch, ownChain: 'thunder');
      await thunder.open(CoinShift());
      await thunder.showSidechains();

      expect(LaunchArgs.parse(launched.first).chain, 'coinshift');
      expect(launched.last, showSidechainsArgs());
      expect(windows.toMain, isEmpty);
      expect(windows.opened, isEmpty);
    });

    test('a chain app that asks for the events of its chain opens them in BitWindow', () async {
      final thunder = SidechainWindows(windows: windows, launch: launch, ownChain: 'thunder');
      await thunder.showSidechains(const DrivechainRequest(slot: 9));
      expect(drivechainFilter.value, isNull);

      await bitwindow.onLaunch(LaunchArgs.parse(launched.single));
      expect(mainShown, 1);
      expect(drivechainFilter.value, 9);
      expect(bundleRequest.value, isNull);
    });

    test('a chain app opens its own chain in its own window', () async {
      final thunder = SidechainWindows(windows: windows, launch: launch, ownChain: 'thunder');
      await thunder.open(Thunder(), tab: const ConsoleTabRoute());

      expect(launched, isEmpty);
    });

    test('a later launch of BitWindow with --show=sidechains shows the Sidechains tab', () async {
      await bitwindow.onLaunch(LaunchArgs.parse(showSidechainsArgs()));
      await bitwindow.onLaunch(LaunchArgs.parse(['truthcoin://market/1']));

      expect(mainShown, 1);
      expect(launched, isEmpty);
    });

    test('a sub-window of BitWindow asks it, and it starts the chain app', () async {
      bitwindow.serve();
      await windows.handlers[openSidechainWindowMethod]!(jsonEncode({'chain': 'thunder'}));

      expect(windows.opened, isEmpty);
      expect(LaunchArgs.parse(launched.single).chain, 'thunder');
    });

    test('a sub-window of a chain app asks it, and it starts the other chain app or BitWindow', () async {
      SidechainWindows(windows: windows, launch: launch, ownChain: 'thunder').serve();
      await windows.handlers[openSidechainWindowMethod]!(jsonEncode({'chain': 'coinshift'}));
      await windows.handlers[showSidechainsMethod]!(null);

      expect(LaunchArgs.parse(launched.first).chain, 'coinshift');
      expect(launched.last, showSidechainsArgs());
    });
  });

  test('the open windows leave out the ones the OS closed', () async {
    final provider = await WindowProvider.newInstance(File('/tmp/none.log'), Directory.systemTemp);
    provider.desktopWindows = true;
    provider.liveWindowIds = () async => {'2'};
    for (final id in ['1', '2']) {
      provider.windows.add(
        WindowInfo(
          id: id,
          windowType: SailWindow(identifier: sidechainWindowId, name: id),
          controller: _Controller(),
          createdAt: DateTime(2026),
        ),
      );
    }

    expect([for (final w in await provider.openWindows()) w.id], ['2']);
  });
}
