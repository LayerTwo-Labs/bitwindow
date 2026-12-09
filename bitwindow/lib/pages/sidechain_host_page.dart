import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/sidechains/hosted_modules.dart';
import 'package:bitwindow/log_window.dart';
import 'package:bitwindow/sidechains/hosted_chains.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/pages/router.gr.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';

/// Opens the view of [chain] inside BitWindow.
Future<void> openSidechainHere(Sidechain chain) {
  return GetIt.I.get<AppRouter>().navigate(SidechainsRoute(children: [SidechainHostRoute(chain: chain.registryKey)]));
}

/// Shows the sidechains tab. A click on the tab while it shows goes back to the slot list.
Future<void> openSidechainsTab(TabsRouter tabs, int index) async {
  if (tabs.activeIndex != index) {
    tabs.setActiveIndex(index);
    return;
  }
  await GetIt.I.get<AppRouter>().navigate(SidechainsRoute(children: [const SidechainSlotsRoute()]));
}

/// The navigator of a chain that BitWindow hosts, on the router of BitWindow.
class HostChainNavigator implements ChainNavigator {
  final Sidechain chain;

  const HostChainNavigator(this.chain);

  AppRouter get _router => GetIt.I.get<AppRouter>();

  @override
  Future<void> openTab(PageRouteInfo tab) => _router.navigate(
    SidechainsRoute(
      children: [
        SidechainHostRoute(chain: chain.registryKey, children: [tab]),
      ],
    ),
  );

  @override
  Future<void> push(PageRouteInfo route) => _router.push(route);

  @override
  Future<void> pop() => _router.maybePop();
}

/// The leading bundle of the chain on screen, for the BitWindow bottom bar.
class HostedLeadingBundle extends StatelessWidget {
  const HostedLeadingBundle({super.key});

  @override
  Widget build(BuildContext context) {
    final hosted = GetIt.I.get<HostedChains>();
    return ListenableBuilder(
      listenable: hosted,
      builder: (context, _) {
        final session = hosted.viewed;
        if (session == null) {
          return const SizedBox.shrink();
        }
        return ListenableBuilder(
          listenable: session.withdrawals,
          builder: (context, _) {
            if (session.withdrawals.leading == null) {
              return const SizedBox.shrink();
            }
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                LeadingBundleStatus(
                  history: session.withdrawals,
                  onOpen: () => unawaited(session.navigator.openTab(const WithdrawalExplorerRoute())),
                ),
                const DividerDot(),
              ],
            );
          },
        );
      },
    );
  }
}

/// One sidechain inside BitWindow.
@RoutePage()
class SidechainHostPage extends StatelessWidget {
  final String chain;

  const SidechainHostPage({super.key, @PathParam('chain') required this.chain});

  @override
  Widget build(BuildContext context) {
    final module = hostedModuleByKey(chain);
    if (module == null) {
      return Center(child: SailText.secondary13('BitWindow cannot open $chain here.'));
    }
    return KeyedSubtree(
      key: ValueKey(module.chain.registryKey),
      child: SidechainScopeHost(
        module: module,
        child: _ShownWithSidechainsTab(child: HostedChainView(module: module)),
      ),
    );
  }
}

/// Stops the tickers and refreshes of the chain view while another BitWindow tab shows.
class _ShownWithSidechainsTab extends StatelessWidget {
  final Widget child;

  const _ShownWithSidechainsTab({required this.child});

  @override
  Widget build(BuildContext context) {
    final tabs = TabsRouterScope.of(context, watch: true)?.controller;
    return TickerMode(enabled: tabs == null || tabs.current.name == SidechainsRoute.name, child: child);
  }
}

/// Puts the view scope of [module] on top while the chain is on screen.
class SidechainScopeHost extends StatefulWidget {
  final SidechainModule module;
  final Widget child;

  const SidechainScopeHost({super.key, required this.module, required this.child});

  @override
  State<SidechainScopeHost> createState() => _SidechainScopeHostState();
}

class _SidechainScopeHostState extends State<SidechainScopeHost> {
  final HostedChains _hosted = GetIt.I.get<HostedChains>();
  late final Future<void> _entered;

  @override
  void initState() {
    super.initState();
    _entered = _hosted.openView(widget.module);
  }

  @override
  void dispose() {
    unawaited(_hosted.closeView(widget.module));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _entered,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: SailText.secondary13('Could not open ${widget.module.appName}: ${snapshot.error}'));
        }
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: LoadingIndicator());
        }
        return widget.child;
      },
    );
  }
}

/// The open chain: the chain rail at the left, the tab row, and the page of the active tab.
class HostedChainView extends StatelessWidget {
  final SidechainModule module;

  const HostedChainView({super.key, required this.module});

  @override
  Widget build(BuildContext context) {
    final phone = SailStyleValues.phoneLayout(context);
    final index = ShellTabIndex.of(module);

    return AutoTabsRouter(
      duration: Duration.zero,
      homeIndex: index.homepage,
      routes: shellTabRoutes(module),
      builder: (context, child) {
        final tabsRouter = AutoTabsRouter.of(context);
        return ViewModelBuilder<HostedChainViewModel>.reactive(
          viewModelBuilder: () => HostedChainViewModel(module),
          builder: (context, model, _) {
            final onParentChain = index.parentChainTabs.contains(tabsRouter.activeIndex);
            final page = !model.running && !onParentChain ? ChainStoppedCard(model: model) : child;
            final view = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (phone)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      SailStyleValues.padding12,
                      SailStyleValues.padding12,
                      SailStyleValues.padding12,
                      0,
                    ),
                    child: HostedChainHeader(model: model, showDeposit: !onParentChain),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    SailStyleValues.padding12,
                    SailStyleValues.padding12,
                    SailStyleValues.padding12,
                    0,
                  ),
                  child: ChainTabs(
                    module: module,
                    activeIndex: tabsRouter.activeIndex,
                    onSelect: tabsRouter.setActiveIndex,
                    chainTabsEnabled: model.running,
                    trailing: phone ? const [] : [SailRowMenuButton(items: () => chainMenuItems(context, model))],
                  ),
                ),
                Expanded(
                  child: ParentChainSection(
                    index: index,
                    activeIndex: tabsRouter.activeIndex,
                    onSelect: tabsRouter.setActiveIndex,
                    trailing: model.slotBalance == null
                        ? null
                        : SailText.secondary13('Total in the ${module.chain.name} slot: ${model.slotBalance}'),
                    child: page,
                  ),
                ),
              ],
            );
            if (phone) {
              return view;
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ChainRail(open: module),
                Expanded(child: view),
              ],
            );
          },
        );
      },
    );
  }
}

/// The sidechain tabs, in the order of the tab row: the fixed tabs, then the tabs of the chain.
List<int> sidechainTabs(ShellTabIndex index) => [
  ...fixedChainTabs(index),
  for (var n = 0; n < index.chainTabCount; n++) index.chainTab(n),
];

/// The labels of the tabs of a chain inside BitWindow, in the order of [shellTabRoutes].
List<String> hostedTabLabels(SidechainModule module) {
  final labels = shellTabLabels(module);
  labels[ShellTabIndex.of(module).homepage] = 'Home';
  return labels;
}

/// Home, Explorer, Console and Settings.
List<int> fixedChainTabs(ShellTabIndex index) => [index.homepage, index.explorer, index.console, index.settings];

/// Parent Chain, the fixed sidechain tabs and the tabs of the chain, with a divider between the groups.
class ChainTabs extends StatelessWidget {
  final SidechainModule module;
  final int activeIndex;
  final void Function(int index) onSelect;

  /// False dims the sidechain tabs, for a chain that does not run.
  final bool chainTabsEnabled;
  final List<Widget> trailing;

  const ChainTabs({
    super.key,
    required this.module,
    required this.activeIndex,
    required this.onSelect,
    this.chainTabsEnabled = true,
    this.trailing = const [],
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final labels = hostedTabLabels(module);
    final index = ShellTabIndex.of(module);
    final onParentChain = index.parentChainTabs.contains(activeIndex);
    final icons = {
      index.homepage: SailSVGAsset.house,
      index.explorer: SailSVGAsset.search,
      index.console: SailSVGAsset.iconTerminal,
      index.settings: SailSVGAsset.settings,
    };
    Widget divider() => Padding(
      padding: const EdgeInsets.only(right: SailStyleValues.padding20, bottom: SailStyleValues.padding08),
      child: SizedBox(height: 18, child: VerticalDivider(width: 1, color: theme.colors.divider)),
    );
    Widget tab(int tab) => Padding(
      padding: const EdgeInsets.only(right: SailStyleValues.padding20),
      child: ChainTab(
        label: labels[tab],
        icon: icons[tab],
        active: activeIndex == tab,
        onTap: chainTabsEnabled ? () => onSelect(tab) : null,
      ),
    );

    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: SailStyleValues.padding20),
                  child: ChainTab(
                    key: const ValueKey('chain_tab_parent_chain'),
                    label: labels[index.parentChain],
                    icon: SailSVGAsset.arrowRightLeft,
                    active: onParentChain,
                    onTap: () => onSelect(onParentChain ? activeIndex : index.parentChain),
                  ),
                ),
                divider(),
                for (final t in fixedChainTabs(index)) tab(t),
                if (index.chainTabCount > 0) divider(),
                for (var n = 0; n < index.chainTabCount; n++) tab(index.chainTab(n)),
              ],
            ),
          ),
        ),
        for (final widget in trailing) ...[const SizedBox(width: SailStyleValues.padding08), widget],
      ],
    );
  }
}

/// One tab of the chain tab rows: an optional icon and a label, underlined while active.
class ChainTab extends StatelessWidget {
  final String label;
  final SailSVGAsset? icon;
  final bool active;

  /// Null shows the tab as disabled.
  final VoidCallback? onTap;

  const ChainTab({super.key, required this.label, this.icon, required this.active, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final color = active ? theme.colors.activeNavText : theme.colors.inactiveNavText;
    return Opacity(
      opacity: onTap == null ? 0.4 : 1,
      child: SailTappable(
        onTap: onTap == null ? null : () async => onTap!(),
        child: Container(
          padding: const EdgeInsets.only(bottom: SailStyleValues.padding08),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: active ? theme.colors.orange : Colors.transparent, width: 2)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                SailSVG.fromAsset(icon!, width: 16, height: 16, color: color),
                const SizedBox(width: 6),
              ],
              SailText.primary13(label, color: color, bold: active),
            ],
          ),
        ),
      ),
    );
  }
}

/// Stands in for a sidechain tab while the chain does not run.
class ChainStoppedCard extends StatelessWidget {
  final HostedChainViewModel model;

  const ChainStoppedCard({super.key, required this.model});

  @override
  Widget build(BuildContext context) {
    final name = model.chain.name;
    final labels = hostedTabLabels(model.module);
    final tabs = [for (final tab in sidechainTabs(ShellTabIndex.of(model.module))) labels[tab]];
    final tabList = '${tabs.sublist(0, tabs.length - 1).join(', ')} and ${tabs.last}';
    final downloaded = model.chain.isDownloaded;
    final update = downloaded && model.chain.updateAvailable;
    final logs = SailButton(label: 'View logs', variant: ButtonVariant.link, onPressed: () async => model.viewLogs());

    if (model.starting) {
      return Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.all(SailStyleValues.padding12),
          child: SailCard(
            key: const ValueKey('chain_starting'),
            title: '$name is starting',
            subtitle: 'You can use $tabList when $name runs.',
            child: Row(
              children: [
                const SizedBox.square(dimension: 16, child: LoadingIndicator()),
                const SizedBox(width: SailStyleValues.padding12),
                logs,
              ],
            ),
          ),
        ),
      );
    }

    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.all(SailStyleValues.padding12),
        child: SailCard(
          title: downloaded ? '$name is stopped' : '$name is not downloaded',
          subtitle: downloaded ? 'Start $name to use $tabList.' : 'Download $name to use $tabList.',
          child: Wrap(
            spacing: SailStyleValues.padding08,
            runSpacing: SailStyleValues.padding08,
            children: [
              if (!downloaded)
                SailButton(
                  key: const ValueKey('chain_stopped_download'),
                  label: 'Download $name',
                  onPressed: _showError(context, 'download', () => model.download(context)),
                ),
              if (update)
                SailButton(
                  key: const ValueKey('chain_stopped_update'),
                  label: 'Update $name',
                  onPressed: _showError(context, 'update', model.update),
                ),
              if (downloaded)
                SailButton(
                  key: const ValueKey('chain_stopped_start'),
                  label: 'Start $name',
                  variant: update ? ButtonVariant.outline : ButtonVariant.primary,
                  onPressed: _showError(context, 'start', model.start),
                ),
              if (downloaded) logs,
            ],
          ),
        ),
      ),
    );
  }

  Future<void> Function() _showError(BuildContext context, String verb, Future<void> Function() action) => () async {
    try {
      await action();
    } catch (error) {
      if (context.mounted) {
        showSailToast(
          context,
          'Could not $verb ${model.chain.name}: $error',
          variant: SailToastVariant.destructive,
        );
      }
    }
  };
}

/// The rail at the left of the open chain: the list icon, then one tile per running chain.
class ChainRail extends StatelessWidget {
  final SidechainModule open;

  const ChainRail({super.key, required this.open});

  static const double width = 56;

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return ViewModelBuilder<ChainRailViewModel>.reactive(
      viewModelBuilder: () => ChainRailViewModel(),
      builder: (context, model, _) {
        return Container(
          width: width,
          decoration: BoxDecoration(
            border: Border(right: BorderSide(color: theme.colors.divider)),
          ),
          padding: const EdgeInsets.symmetric(vertical: SailStyleValues.padding12),
          child: Column(
            children: [
              Tooltip(
                message: 'All sidechains',
                child: SailTappable(
                  key: const ValueKey('chain_rail_list'),
                  borderRadius: theme.chrome.radius,
                  onTap: () async =>
                      GetIt.I.get<AppRouter>().navigate(SidechainsRoute(children: [const SidechainSlotsRoute()])),
                  child: SizedBox(
                    width: 36,
                    height: 36,
                    child: Center(
                      child: SailSVG.fromAsset(SailSVGAsset.menu, width: 18, height: 18, color: theme.colors.text),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: SailStyleValues.padding12,
                  vertical: SailStyleValues.padding08,
                ),
                child: Divider(height: 1, color: theme.colors.divider),
              ),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      for (final entry in model.entries(open: open))
                        Padding(
                          padding: const EdgeInsets.only(bottom: SailStyleValues.padding08),
                          child: ChainRailTile(entry: entry, selected: entry.module == open),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// One chain on the rail. The open chain has a border. The dot is green while the chain runs, red on a problem.
class ChainRailTile extends StatelessWidget {
  final ChainRailEntry entry;
  final bool selected;

  const ChainRailTile({super.key, required this.entry, required this.selected});

  static const double size = 36;

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final chain = entry.module.chain;
    final dot = switch (entry.state) {
      ChainRailState.running => SailColorScheme.green,
      ChainRailState.problem => SailColorScheme.red,
      ChainRailState.stopped => null,
    };
    return Tooltip(
      message: entry.problem == null ? chain.name : '${chain.name}: ${entry.problem}',
      child: SailTappable(
        key: ValueKey('chain_entry_${chain.registryKey}'),
        borderRadius: theme.chrome.radius,
        onTap: selected ? null : () async => openSidechainHere(chain),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: theme.colors.secondaryButtonBackground,
            borderRadius: theme.chrome.radius,
            border: Border.all(color: selected ? theme.colors.text : Colors.transparent, width: 1.5),
          ),
          child: Stack(
            children: [
              Center(
                child: SailSVG.fromAsset(
                  SidechainIconTile.iconFor(chain),
                  width: 18,
                  height: 18,
                  color: selected ? theme.colors.text : theme.colors.textSecondary,
                ),
              ),
              if (dot != null)
                Positioned(
                  key: ValueKey('chain_dot_${chain.registryKey}'),
                  top: 4,
                  right: 4,
                  child: Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The actions of the chain menu.
/// False leaves out the window, Start and Stop items, for a head that shows them as buttons.
List<SailMenuEntity> chainMenuItems(BuildContext context, HostedChainViewModel model, {bool nodeItems = true}) {
  SailMenuItem item(String label, VoidCallback run) => SailMenuItem(onSelected: run, child: SailText.primary13(label));
  return [
    if (nodeItems) ...[
      if (model.hasWindow) item('Open in separate window', () => unawaited(model.openWindow())),
      if (model.running || model.starting)
        item('Stop', () => unawaited(model.stop()))
      else
        item('Start', () => unawaited(model.start())),
      const SailMenuItemDivider(),
    ],
    item('Edit homepage', () {
      AutoTabsRouter.of(context).setActiveIndex(ShellTabIndex.of(model.module).homepage);
      model.editHomepage();
    }),
    if (model.module.hasConfEditor) item('Edit configuration', model.editConf),
    item('View logs', model.viewLogs),
    item('Debug window', () => unawaited(model.openDebugWindow(context))),
    item('Node settings', () => unawaited(model.openNodeSettings(context))),
  ];
}

/// The phone head of the open chain: the title line, and the buttons on a line under it.
class HostedChainHeader extends StatelessWidget {
  final HostedChainViewModel model;
  final bool showDeposit;

  const HostedChainHeader({super.key, required this.model, this.showDeposit = true});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            SailText.primary15(model.chain.name, bold: true),
            const SizedBox(width: SailStyleValues.padding12),
            SailBadge(
              model.stateLabel,
              tone: model.stateTone == SailStatusTone.success
                  ? SailBadgeTone.success
                  : model.stateTone == SailStatusTone.warning
                  ? SailBadgeTone.warning
                  : SailBadgeTone.neutral,
            ),
            const SizedBox(width: SailStyleValues.padding12),
            if (model.running) Flexible(child: SailText.secondary13(model.balance)),
          ],
        ),
        const SizedBox(height: SailStyleValues.padding08),
        Wrap(
          spacing: SailStyleValues.padding08,
          runSpacing: SailStyleValues.padding08,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (showDeposit)
              SailButton(
                label: 'Deposit',
                variant: ButtonVariant.outline,
                onPressed: () => showDepositModal(context, model.chain.slot, model.chain.name),
              ),
            if (model.hasWindow)
              SailButton(label: 'Open in separate window', variant: ButtonVariant.outline, onPressed: model.openWindow),
            if (model.running || model.starting)
              SailButton(label: 'Stop', variant: ButtonVariant.outline, onPressed: model.stop)
            else
              SailButton(label: 'Start', variant: ButtonVariant.primary, onPressed: model.start),
            Builder(
              builder: (context) => SailButton(
                variant: ButtonVariant.icon,
                icon: SailSVGAsset.ellipsisVertical,
                // The icon is tall and thin, so a width alone makes it taller than the buttons beside it.
                iconHeight: 14,
                small: true,
                onPressed: () => _showChainMenu(context),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _showChainMenu(BuildContext context) async {
    final bounds = getGlobalBoundsForContext(context);
    await showSailMenu(
      context: context,
      preferredAnchorPoint: bounds.bottomRight,
      alignment: Alignment.topRight,
      menu: SailMenu(items: chainMenuItems(context, model, nodeItems: false)),
    );
  }
}

class HostedChainViewModel extends BaseViewModel {
  final SidechainModule module;
  final BinaryProvider _binaries = GetIt.I.get<BinaryProvider>();
  final SidechainBalanceProvider _balance = GetIt.I.get<SidechainBalanceProvider>();
  final FormatterProvider _formatter = GetIt.I.get<FormatterProvider>();
  final SidechainProvider _slots = GetIt.I.get<SidechainProvider>();
  final SidechainRPC _rpc = GetIt.I.get<SidechainRPC>();

  HostedChainViewModel(this.module) {
    _binaries.addListener(notifyListeners);
    _rpc.addListener(notifyListeners);
    _balance.addListener(notifyListeners);
    _formatter.addListener(notifyListeners);
    _slots.addListener(notifyListeners);
  }

  Sidechain get chain =>
      (_binaries.binaries.firstWhereOrNull((b) => b.type == module.chain.type) ?? module.chain) as Sidechain;

  bool get running => _binaries.isConnected(chain);
  bool get starting => !running && _binaries.isInitializing(chain);

  /// True while the chain neither runs nor starts.
  bool get idle => !running && !starting;
  bool get hasWindow => _binaries.hasWindow(chain);

  String get stateLabel => running
      ? 'Running'
      : starting
      ? 'Starting'
      : 'Stopped';

  SailStatusTone get stateTone => running
      ? SailStatusTone.success
      : starting
      ? SailStatusTone.warning
      : SailStatusTone.neutral;

  String get balance => _formatter.formatBTC(_balance.balance);

  /// The coins in the slot of the chain, or null before the slot list loads.
  String? get slotBalance {
    final sats = _slots.sidechains[chain.slot]?.info.balanceSatoshi.toInt();
    return sats == null ? null : _formatter.formatSats(sats);
  }

  Future<void> start() => _binaries.start(chain, background: true);
  Future<void> stop() => _binaries.stop(chain);
  Future<void> openWindow() => _binaries.start(chain);
  Future<void> download(BuildContext context) => downloadSidechain(context, _binaries, chain);
  Future<void> update() => _binaries.update(chain);

  AppRouter get _router => GetIt.I.get<AppRouter>();

  void editHomepage() => GetIt.I.get<SidechainHomepageProvider>().startEdit();

  void editConf() => unawaited(_router.push(SidechainConfEditorRoute()));

  void viewLogs() => unawaited(openLogWindow('${module.appName} Logs', chain.logPath(), chain.type));

  Future<void> openDebugWindow(BuildContext context) => showThemedDialog(
    context: context,
    builder: (context) => SailDialog(
      title: '${module.appName} debug window',
      maxWidth: 900,
      maxHeight: 640,
      child: SidechainDebugWindow(rpc: GetIt.I.get<SidechainRPC>(), sidechainName: module.fullName),
    ),
  );

  Future<void> openNodeSettings(BuildContext context) => showThemedDialog(
    context: context,
    builder: (context) => ChainSettingsModal(
      connection: GetIt.I.get<SidechainRPC>(),
      onOpenConfConfigurator: module.hasConfEditor ? editConf : null,
    ),
  );

  @override
  void dispose() {
    _binaries.removeListener(notifyListeners);
    _rpc.removeListener(notifyListeners);
    _balance.removeListener(notifyListeners);
    _formatter.removeListener(notifyListeners);
    _slots.removeListener(notifyListeners);
    super.dispose();
  }
}

enum ChainRailState { running, problem, stopped }

/// One chain on the rail.
class ChainRailEntry {
  final SidechainModule module;
  final ChainRailState state;

  /// Why the last start of the chain failed, or null.
  final String? problem;

  const ChainRailEntry({required this.module, required this.state, this.problem});
}

/// The chains on the rail.
class ChainRailViewModel extends BaseViewModel {
  final BinaryProvider _binaries = GetIt.I.get<BinaryProvider>();

  ChainRailViewModel() {
    _binaries.addListener(notifyListeners);
  }

  Binary _binary(SidechainModule module) =>
      _binaries.binaries.firstWhereOrNull((b) => b.type == module.chain.type) ?? module.chain;

  ChainRailEntry _entry(SidechainModule module) {
    final binary = _binary(module);
    if (_binaries.isConnected(binary)) {
      return ChainRailEntry(module: module, state: ChainRailState.running);
    }
    final problem = _binaries.startupError(binary);
    if (problem != null && !_binaries.isInitializing(binary)) {
      return ChainRailEntry(module: module, state: ChainRailState.problem, problem: problem);
    }
    return ChainRailEntry(module: module, state: ChainRailState.stopped);
  }

  /// The hosted chains that run or have a problem, and [open] in all cases.
  List<ChainRailEntry> entries({SidechainModule? open}) => [
    for (final module in hostedModules)
      if (_entry(module) case final entry when module == open || entry.state != ChainRailState.stopped) entry,
  ];

  @override
  void dispose() {
    _binaries.removeListener(notifyListeners);
    super.dispose();
  }
}
