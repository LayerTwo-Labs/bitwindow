import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/chain_events.dart';

/// Build facts of one app, from its generated `lib/gen/version.dart`.
class SidechainAppVersion {
  final String version;
  final String versionString;
  final String buildDate;
  final String commitFull;
  final String appName;

  const SidechainAppVersion({
    required this.version,
    required this.versionString,
    required this.buildDate,
    required this.commitFull,
    required this.appName,
  });
}

/// One chain tab in the top nav, between the homepage and the console.
class ShellTab {
  final String label;
  final PageRouteInfo route;

  /// The label in the command palette, when it differs from [label].
  final String? commandLabel;

  /// The source files whose code search hits open this tab.
  final List<String> sourceFiles;

  /// The icon in front of the label, null for none.
  final SailSVGAsset? icon;

  /// The icon of the tab in the Modern nav, when [icon] is null.
  final SailSVGAsset? modernIcon;

  /// False for a tab that shows only public data of the chain.
  final bool usesWallet;

  const ShellTab({
    required this.label,
    required this.route,
    this.commandLabel,
    this.sourceFiles = const [],
    this.icon,
    this.modernIcon,
    this.usesWallet = true,
  });
}

/// A main feature of a chain, as a round button on its homepage in BitWindow.
class ChainAction {
  final String label;
  final SailSVGAsset icon;

  /// The index in [SidechainModule.tabs] of the page it opens.
  final int chainTab;

  const ChainAction({required this.label, required this.icon, required this.chainTab});
}

/// A tool of a chain, in the Tools menu of its window.
class ChainTool {
  final String label;
  final SailSVGAsset icon;

  /// Classic shows it in a dialog, Modern as a page.
  final Widget page;

  const ChainTool({required this.label, required this.icon, required this.page});
}

/// Describes one sidechain app that runs on the shared shell.
abstract class SidechainModule {
  Sidechain get chain;

  /// The short name in window titles, menus and labels, e.g. `Thunder`.
  String get appName;

  /// The name in the settings, the debug window and the conf file, e.g. `Big Block Covenant`.
  String get fullName => appName;

  SidechainAppVersion get version;

  /// Registers the router of the app under its own type and returns it.
  RootStackRouter registerRouter(GetIt getIt);

  /// Registers the typed RPC alias of the chain (e.g. `ThunderRPC`) and returns it.
  SidechainRPC registerRPC(GetIt getIt);

  /// Registers the providers that only this chain uses. BitWindow also calls it, in a scope of its own.
  Future<void> registerChainProviders(GetIt getIt, Directory applicationDir, Logger log) async {}

  /// Registers what only the chain on screen may resolve, such as its client under a type another chain shares.
  /// BitWindow calls it in the view scope, on top of every session.
  void registerView(GetIt getIt) {}

  /// Registers the services that only the app of this chain runs, never BitWindow.
  Future<void> registerAppProviders(GetIt getIt, Logger log) async {}

  /// Starts the watchers that report the events of this chain, other than deposits.
  /// The returned function stops them.
  VoidCallback watchChainEvents(GetIt getIt, void Function(ChainEvent event) notify) => () {};

  /// Runs after the first frame of the main window.
  void onFirstFrame() {}

  /// The endpoints of the conf file for `signet`, `regtest` or `mainnet`.
  Map<String, String> confPorts(String network);

  /// The conf file that the app writes when none exists.
  String defaultConf(String network) => standardSidechainConf(appName, network, confPorts(network));

  /// The conf keys that the CLI preview leaves out.
  List<String> get confSkippedCliKeys => const ['network'];

  String confDir() => chain.datadir();

  bool get hasConfEditor => true;

  /// The widget ids of the homepage before the user changes it.
  List<String> get defaultHomepageWidgets;

  Map<String, HomepageWidgetInfo> get widgetCatalog;

  /// True puts the tables of the homepage at the left and the cards in a column at the right.
  bool get homepageCardsRight => false;

  /// The main features of the chain, two at most.
  List<ChainAction> get homeActions => const [];

  /// The cards of the chain under the balance on its Modern Home page. [openTab] opens chain tab n of [tabs].
  List<Widget> homeSections(BuildContext context, {required void Function(int chainTab) openTab}) => const [];

  /// What the history of the chain leaves out, or null.
  String? get historyNote => null;

  String get homeTabLabel => 'Overview';

  /// What the BMM tab shows above its controls about bidding on this chain,
  /// null for nothing. A chain whose blocks pay their producer by the bid
  /// explains that here.
  Widget? bmmNote(BuildContext context) => null;

  /// A segment the chain status bar shows first while the node runs, null for none.
  /// [openChainTab] opens chain tab n of [tabs].
  Widget? statusBarSegment(BuildContext context, {required void Function(int chainTab) openChainTab}) => null;

  /// The source files, other than the homepage, whose code search hits open the homepage.
  List<String> get homepageSourceFiles => const [];

  List<ShellTab> get tabs => const [];

  /// The tools that only this chain has. They work while its node is stopped.
  List<ChainTool> get tools => const [];

  /// The routes of [tabs], and of the other pages that open inside the chain shell.
  List<AutoRoute> get tabRoutes => const [];

  /// The pages of the chain that open on top of the shell.
  List<AutoRoute> get pageRoutes => const [];
}
