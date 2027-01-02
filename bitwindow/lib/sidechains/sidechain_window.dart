import 'dart:async';
import 'dart:convert';

import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/pages/sidechain_host_page.dart';
import 'package:bitwindow/pages/sidechains_page.dart' show DrivechainRequest;
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/sidechains/parent_chain_moves.dart';
import 'package:bitwindow/sidechains/chain_apps.dart';
import 'package:bitwindow/sidechains/hosted_chains.dart';
import 'package:bitwindow/sidechains/hosted_modules.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:collection/collection.dart';
import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/pages/router.gr.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';
import 'package:window_manager/window_manager.dart';

/// The window type of a sidechain window.
const sidechainWindowId = 'sidechain';

/// A sub-window asks the main window to open a sidechain window.
const openSidechainWindowMethod = 'open_sidechain_window';

/// A sub-window asks the main window to show its Sidechains tab.
const showSidechainsMethod = 'show_sidechains';

/// The main window asks an open sidechain window to show a route.
const showSidechainRouteMethod = 'show_sidechain_route';

/// The window of [module].
SailWindow sidechainWindow(SidechainModule module) => SailWindow(
  identifier: sidechainWindowId,
  name: module.appName,
  defaultSize: const Size(1200, 800),
  defaultPosition: const Offset(140, 120),
);

/// [route] as JSON, for a route that another window shows. Typed args that are no path params drop out.
Map<String, dynamic> encodeRoute(PageRouteInfo route) => {
  'name': route.routeName,
  if (route.rawPathParams.isNotEmpty) 'path': route.rawPathParams,
  if (route.rawQueryParams.isNotEmpty) 'query': route.rawQueryParams,
  if (route.initialChildren?.isNotEmpty ?? false) 'children': [for (final c in route.initialChildren!) encodeRoute(c)],
};

PageRouteInfo decodeRoute(Map<String, dynamic> json) => PageRouteInfo(
  json['name'] as String,
  rawPathParams: (json['path'] as Map<String, dynamic>?) ?? const {},
  rawQueryParams: (json['query'] as Map<String, dynamic>?) ?? const {},
  initialChildren: [
    for (final child in (json['children'] as List<dynamic>?) ?? const []) decodeRoute(child as Map<String, dynamic>),
  ],
);

/// Opens each sidechain in a window of its own, one window per chain. With [launch] each chain is an app of its own,
/// in its own process; else the main window owns the windows.
class SidechainWindows {
  final WindowProvider windows;

  /// Shows the Sidechains tab of the main window. Null in a sub-window or a chain app, which ask the main window.
  final Future<void> Function()? showMain;

  /// Starts a BitWindow process with the given command line. Null opens chains in sub-windows of this process.
  final Future<void> Function(List<String> args)? launch;

  /// The chain of this chain app, whose pages open in this window.
  final String? ownChain;

  /// The chain rail of the main window. While it shows, a chain opens in the main window.
  final ChainRail? rail;

  SidechainWindows({required this.windows, this.showMain, this.launch, this.ownChain, this.rail});

  /// True in the main window.
  bool get isMain => showMain != null;

  /// Opens the window of [chain], or shows it when it is open. [tab] opens a tab of the chain, [page] a page on top.
  Future<void> open(Binary chain, {PageRouteInfo? tab, PageRouteInfo? page}) async {
    final module = hostedModuleFor(chain);
    if (module == null) {
      throw StateError('BitWindow has no window for ${chain.name}');
    }
    final request = {
      'chain': module.chain.registryKey,
      if (tab != null) 'tab': encodeRoute(tab),
      if (page != null) 'page': encodeRoute(page),
    };
    if (request['chain'] == ownChain) {
      return showSidechainRoute(jsonEncode(request));
    }
    if (!isMain && launch == null) {
      await windows.sendMessageToMain(openSidechainWindowMethod, jsonEncode(request));
      return;
    }
    await _open(module, request);
  }

  Future<void> _open(SidechainModule module, Map<String, dynamic> request) async {
    final rail = this.rail;
    if (rail != null && rail.inUse) {
      return rail.show(request);
    }
    await _openWindow(module, request);
  }

  /// Moves the sidechain of the rail to its own window, and shows L1 in the main window.
  Future<void> openRailChainInWindow() async {
    final rail = this.rail;
    final chain = rail?.chain;
    if (rail == null || chain == null) {
      return;
    }
    final module = hostedModuleByKey(chain);
    if (module == null) {
      throw StateError('BitWindow has no window for $chain');
    }
    rail.showL1();
    await _openWindow(module, {'chain': chain});
  }

  Future<void> _openWindow(SidechainModule module, Map<String, dynamic> request) async {
    final launch = this.launch;
    if (launch != null) {
      return launch(chainAppArgs(request, windows.appDir));
    }
    final open = (await windows.openWindows()).firstWhereOrNull(
      (w) => w.windowType.identifier == sidechainWindowId && w.arguments['chain'] == request['chain'],
    );
    if (open == null) {
      await windows.open(sidechainWindow(module), arguments: request);
      return;
    }
    await open.controller.show();
    if (request.containsKey('tab') || request.containsKey('page')) {
      await open.controller.invokeMethod(showSidechainRouteMethod, jsonEncode(request));
    }
  }

  /// Shows the Sidechains tab of the main window, at the chain and the bundle of [request].
  Future<void> showSidechains([DrivechainRequest? request]) async {
    if (isMain) {
      request?.apply();
      rail?.showL1();
      return showMain!();
    }
    final launch = this.launch;
    if (launch != null) {
      return launch(showSidechainsArgs(request?.toJson()));
    }
    await windows.sendMessageToMain(showSidechainsMethod, request == null ? null : jsonEncode(request));
  }

  static DrivechainRequest? _drivechainRequest(Map<String, dynamic>? json) =>
      json == null ? null : DrivechainRequest.fromJson(json);

  /// Closes the window of this engine, as its close button does.
  Future<void> closeWindow() async {
    if (ownChain != null) {
      return windowManager.close();
    }
    await (await WindowController.fromCurrentEngine()).close();
  }

  /// Takes the command line of a later launch of this app.
  Future<void> onLaunch(LaunchArgs args) async {
    if (args.show == showSidechainsPage) {
      return showSidechains(_drivechainRequest(args.open));
    }
    if (args.chain != null && args.chain == ownChain && args.open != null) {
      return showSidechainRoute(jsonEncode(args.request));
    }
  }

  /// Answers the sidechain calls of sub-windows. Runs in the main window.
  void serve() {
    windows.onMethod(openSidechainWindowMethod, (arguments) async {
      final request = jsonDecode(arguments as String) as Map<String, dynamic>;
      final module = hostedModuleByKey(request['chain'] as String);
      if (module != null) {
        await _open(module, request);
      }
    });
    windows.onMethod(showSidechainsMethod, (arguments) {
      final json = arguments == null ? null : jsonDecode(arguments as String) as Map<String, dynamic>;
      return showSidechains(_drivechainRequest(json));
    });
  }
}

/// Opens the pages of [chain] in its window, from outside the window.
class ChainWindowNavigator implements ChainNavigator {
  final Binary chain;

  const ChainWindowNavigator(this.chain);

  SidechainWindows get _windows => GetIt.I.get<SidechainWindows>();

  String? get _key => hostedModuleFor(chain)?.chain.registryKey;

  /// The router of the chain view in the main window, while the rail shows this chain.
  StackRouter? get _inMain {
    final rail = _windows.rail;
    return rail != null && rail.inUse && rail.chain == _key ? _windowRouter : null;
  }

  @override
  Future<void> openTab(PageRouteInfo tab) {
    final router = _inMain;
    if (router != null) {
      return router.navigate(SidechainHostRoute(chain: _key!, children: [tab]));
    }
    return _windows.open(chain, tab: tab);
  }

  @override
  Future<void> push(PageRouteInfo route) {
    final router = _inMain;
    if (router != null) {
      return router.push(route);
    }
    return _windows.open(chain, page: route);
  }

  @override
  Future<void> pop() async {
    await _inMain?.maybePop();
  }
}

/// The router of a sidechain window: the view of the chain, and the pages that open on top of it.
class SidechainWindowRouter extends RootStackRouter {
  @override
  RouteType get defaultRouteType => const RouteType.adaptive();

  @override
  List<AutoRoute> get routes => [
    AutoRoute(path: '/sidechain-config', page: SidechainConfEditorRoute.page),
    ...hostedPageRoutes(),
    AutoRoute(path: '/:chain', page: SidechainHostRoute.page, children: hostedTabRoutes()),
  ];
}

/// The router of the sidechain window of this engine.
StackRouter? _windowRouter;

/// The routes that [request] asks a sidechain window to show: the chain at a tab, and a page on top.
List<PageRouteInfo> sidechainWindowRoutes(Map<String, dynamic> request) {
  final tab = request['tab'] as Map<String, dynamic>?;
  final page = request['page'] as Map<String, dynamic>?;
  return [
    SidechainHostRoute(chain: request['chain'] as String, children: tab == null ? null : [decodeRoute(tab)]),
    if (page != null) decodeRoute(page),
  ];
}

/// Readies this sub-window engine to show a sidechain window.
void prepareSidechainWindow() {
  if (!GetIt.I.isRegistered<HostedChains>()) {
    GetIt.I.registerSingleton<HostedChains>(
      HostedChains(
        binaries: GetIt.I.get<BinaryProvider>(),
        modules: const [],
        applicationDir: GetIt.I.get<WindowProvider>().appDir,
        log: GetIt.I.get<Logger>(),
        navigatorFor: (module) => HostChainNavigator(module.chain, () => _windowRouter!),
        chainEvents: false,
      ),
    );
    GetIt.I.registerLazySingleton<AccountsProvider>(AccountsProvider.new);
    GetIt.I.registerLazySingleton<ParentChainMoves>(BitwindowParentChainMoves.new);
  }
  GetIt.I.get<BackendStateProvider>().startWatching();
}

/// Shows the route that the main window asks for, in the sidechain window of this engine.
Future<void> showSidechainRoute(String request) async {
  final router = _windowRouter;
  if (router == null) {
    return;
  }
  final routes = sidechainWindowRoutes(jsonDecode(request) as Map<String, dynamic>);
  await router.navigate(routes.first);
  if (routes.length > 1) {
    await router.push(routes.last);
  }
}

/// A sidechain window: the view of one chain, on a router of its own.
class SidechainWindowApp extends StatefulWidget {
  /// The window arguments: the chain, and an optional tab and page.
  final Map<String, dynamic> arguments;
  final Logger log;

  /// Null uses a [SidechainWindowRouter].
  @visibleForTesting
  final RootStackRouter? router;

  /// The look to start with. Null loads the saved look.
  final SailAppLook? look;

  const SidechainWindowApp({super.key, required this.arguments, required this.log, this.router, this.look});

  @override
  State<SidechainWindowApp> createState() => _SidechainWindowAppState();
}

class _SidechainWindowAppState extends State<SidechainWindowApp> {
  late final RootStackRouter _router = widget.router ?? SidechainWindowRouter();
  late final _config = _router.config(deepLinkBuilder: (_) => DeepLink(sidechainWindowRoutes(widget.arguments)));

  @override
  void initState() {
    super.initState();
    _windowRouter = _router;
  }

  @override
  void didUpdateWidget(SidechainWindowApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!const DeepCollectionEquality().equals(oldWidget.arguments, widget.arguments)) {
      unawaited(_router.replaceAll(sidechainWindowRoutes(widget.arguments)));
    }
  }

  @override
  void dispose() {
    if (_windowRouter == _router) {
      _windowRouter = null;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final module = hostedModuleByKey(widget.arguments['chain'] as String? ?? '');
    return SailApp(
      log: widget.log,
      look: widget.look,
      dense: true,
      accentColor: module?.chain.color ?? SailColorScheme.orange,
      windowColor: module?.chain.windowColor,
      builder: (context) {
        final theme = SailTheme.of(context);
        return MaterialApp.router(
          routerConfig: _config,
          title: module?.appName ?? 'Sidechain',
          theme: ThemeData(
            visualDensity: VisualDensity.compact,
            fontFamily: theme.chrome.textFamily(monospace: theme.font == SailFontValues.ibmMono),
            scaffoldBackgroundColor: theme.colors.background,
            dialogTheme: sailDialogTheme(theme),
          ),
          builder: (context, child) => Scaffold(body: child ?? const SizedBox.shrink()),
        );
      },
    );
  }
}
