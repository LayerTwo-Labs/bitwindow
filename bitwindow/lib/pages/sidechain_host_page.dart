import 'dart:async';
import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/pages/sidechains/make_deposit_tab.dart';
import 'package:bitwindow/pages/sidechains/parent_chain_header.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/sidechains/hosted_modules.dart';
import 'package:bitwindow/log_window.dart';
import 'package:bitwindow/sidechains/chain_menu_bar.dart';
import 'package:bitwindow/sidechains/chain_status_bar.dart';
import 'package:bitwindow/sidechains/hosted_chains.dart';
import 'package:bitwindow/sidechains/sidechain_window.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/pages/router.gr.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';

/// The navigator of a chain inside its window, on the router of the window.
class HostChainNavigator implements ChainNavigator {
  final Sidechain chain;
  final StackRouter Function() router;

  const HostChainNavigator(this.chain, this.router);

  @override
  Future<void> openTab(PageRouteInfo tab) =>
      router().navigate(SidechainHostRoute(chain: chain.registryKey, children: [tab]));

  @override
  Future<void> push(PageRouteInfo route) => router().push(route);

  @override
  Future<void> pop() => router().maybePop();
}

/// The view of one sidechain, in its own window.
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
        child: HostedChainView(module: module),
      ),
    );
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

/// The open chain: the menu bar, the big tabs, the page of the active tab and the status bar.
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
            final section = ParentChainSection(
              index: index,
              activeIndex: tabsRouter.activeIndex,
              onSelect: tabsRouter.setActiveIndex,
              trailing: model.slotBalance == null
                  ? null
                  : SailText.secondary13('Total sidechain wealth: ${model.slotBalance}'),
              child: page,
            );
            if (phone) {
              return _PhoneChainView(
                model: model,
                tabsRouter: tabsRouter,
                onParentChain: onParentChain,
                child: section,
              );
            }
            return _DesktopChainView(model: model, tabsRouter: tabsRouter, child: section);
          },
        );
      },
    );
  }
}

/// The phone view: the head, the tab row, then the page.
class _PhoneChainView extends StatelessWidget {
  final HostedChainViewModel model;
  final TabsRouter tabsRouter;
  final bool onParentChain;
  final Widget child;

  const _PhoneChainView({
    required this.model,
    required this.tabsRouter,
    required this.onParentChain,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    const padding = EdgeInsets.fromLTRB(
      SailStyleValues.padding12,
      SailStyleValues.padding12,
      SailStyleValues.padding12,
      0,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: padding,
          child: HostedChainHeader(model: model, showDeposit: !onParentChain),
        ),
        Padding(
          padding: padding,
          child: ChainTabs(
            module: model.module,
            activeIndex: tabsRouter.activeIndex,
            onSelect: tabsRouter.setActiveIndex,
            chainTabsEnabled: model.running,
          ),
        ),
        Expanded(child: child),
      ],
    );
  }
}

/// The desktop view: the menu bar, the big tabs, the page and the status bar. The tabs answer Ctrl+Left/Right and
/// Alt+1..9.
class _DesktopChainView extends StatelessWidget {
  final HostedChainViewModel model;
  final TabsRouter tabsRouter;
  final Widget child;

  const _DesktopChainView({required this.model, required this.tabsRouter, required this.child});

  @override
  Widget build(BuildContext context) {
    final homepage = GetIt.I.get<SidechainHomepageProvider>();
    final index = ShellTabIndex.of(model.module);
    final tabs = hostedTabs(model.module);
    final enabled = [for (final tab in tabs) tab.parentChain || model.running];
    return ListenableBuilder(
      listenable: homepage,
      builder: (context, _) {
        final nav = TopNav(
          height: SailTheme.of(context).chrome.density.topNavHeight,
          showBell: false,
          locked: homepage.editing,
          routes: [
            for (final (n, tab) in tabs.indexed)
              TopNavRoute(
                label: tab.label,
                icon: tab.icon,
                optionalKey: tab.group.first,
                alsoActiveFor: tab.group,
                enabled: enabled[n],
                separatorBefore:
                    n > 0 && (tab.parentChain || tabs[n - 1].parentChain || (tab.chainTab && !tabs[n - 1].chainTab)),
                onTap: () {
                  final active = tabsRouter.activeIndex;
                  tabsRouter.setActiveIndex(tab.group.contains(active) ? active : tab.group.first);
                },
              ),
          ],
          endWidget: _navEnd(context),
        );
        final onParentChain = index.parentChainTabs.contains(tabsRouter.activeIndex);
        final pad = SailTheme.of(context).chrome.density.pagePadding;
        final header = model.running && !onParentChain && !SailTheme.of(context).isClassic;
        final view = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: nav.preferredSize.height, child: nav),
            if (header)
              Padding(
                padding: EdgeInsets.fromLTRB(pad, pad, pad, 0),
                child: ParentChainHeader(
                  chain: model.chain,
                  balance: model.balance,
                  pending: model.pending,
                  deposits: model.depositsWaiting,
                  onWithdraw: () async {
                    transferView.value = 0;
                    tabsRouter.setActiveIndex(index.parentChain);
                  },
                ),
              ),
            Expanded(
              child: HomepageHidden(ids: header ? model.module.headerCovers : const {}, child: child),
            ),
            ChainStatusBar(
              chain: () => model.chain,
              leading: [
                ?model.module.statusBarSegment(
                  context,
                  openChainTab: (n) => tabsRouter.setActiveIndex(index.chainTab(n)),
                ),
              ],
              onOpenBundles: () {
                withdrawalExplorerView.value = 0;
                tabsRouter.setActiveIndex(index.withdrawalExplorer);
              },
            ),
          ],
        );
        return TopTabKeys(
          tabs: tabsRouter,
          groups: [for (final tab in tabs) tab.group],
          enabled: enabled,
          active: !homepage.editing,
          // The macOS menu bar is the one of the whole app, so the chain menu stays a button.
          child: Platform.isMacOS ? view : ChainMenuBar(model: model, tabs: tabsRouter, child: view),
        );
      },
    );
  }

  Widget? _navEnd(BuildContext context) {
    final menu = Platform.isMacOS
        ? SailRowMenuButton(items: () => chainMenuItems(context, model, windowItems: true))
        : null;
    final embedded = ChainNavEnd.maybeOf(context);
    if (embedded == null) {
      return menu;
    }
    return SailRow(spacing: SailStyleValues.padding08, children: [?menu, embedded]);
  }
}

/// The widget at the end of the chain top nav, for a chain view inside the main window.
class ChainNavEnd extends InheritedWidget {
  final Widget end;

  const ChainNavEnd({super.key, required this.end, required super.child});

  static Widget? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ChainNavEnd>()?.end;

  @override
  bool updateShouldNotify(ChainNavEnd oldWidget) => end != oldWidget.end;
}

/// One big tab of a chain window: the router indexes it shows, landing on the first.
class HostedTab {
  final String label;
  final SailSVGAsset? icon;
  final List<int> group;

  /// True for a tab of the chain module.
  final bool chainTab;

  const HostedTab({required this.label, this.icon, required this.group, this.chainTab = false});

  /// True for Parent Chain, which works while the chain does not run.
  bool get parentChain => group.length > 1;
}

/// Whether Parent Chain is the first chain window tab, as in Classic; otherwise it is last.
bool get parentChainFirst => SailApp.activeStyle == SailThemeStyle.classic;

/// The big tabs of a chain window in on-screen order: the fixed sidechain tabs, the chain tabs, then Parent Chain.
/// A chain tab that shares a label with another tab takes its command label, or the chain name in front.
List<HostedTab> hostedTabs(SidechainModule module) {
  final index = ShellTabIndex.of(module);
  final labels = hostedTabLabels(module);
  final icons = {
    index.homepage: SailSVGAsset.house,
    index.explorer: SailSVGAsset.search,
    index.console: SailSVGAsset.iconTerminal,
    index.settings: SailSVGAsset.settings,
  };
  final taken = {
    labels[index.parentChain],
    ...ParentChainSubTabs.labels,
    for (final tab in fixedChainTabs(index)) labels[tab],
  };
  final parent = HostedTab(
    label: labels[index.parentChain],
    icon: SailSVGAsset.arrowRightLeft,
    group: index.parentChainTabs,
  );
  return [
    if (parentChainFirst) parent,
    for (final tab in fixedChainTabs(index)) HostedTab(label: labels[tab], icon: icons[tab], group: [tab]),
    for (final (n, tab) in module.tabs.indexed)
      HostedTab(
        label: taken.contains(tab.label) ? tab.commandLabel ?? '${module.chain.name} ${tab.label}' : tab.label,
        icon: tab.icon,
        group: [index.chainTab(n)],
        chainTab: true,
      ),
    if (!parentChainFirst) parent,
  ];
}

/// The labels of the tabs of a chain inside BitWindow, in the order of [shellTabRoutes].
List<String> hostedTabLabels(SidechainModule module) {
  final labels = shellTabLabels(module);
  labels[ShellTabIndex.of(module).homepage] = 'Home';
  return labels;
}

/// Home, Explorer, Console and Settings.
List<int> fixedChainTabs(ShellTabIndex index) => [index.homepage, index.explorer, index.console, index.settings];

/// The fixed sidechain tabs, the tabs of the chain and Parent Chain, with a divider between the groups.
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
      child: theme.isClassic
          ? const TopNavSeparator(height: 18)
          : SizedBox(height: 18, child: VerticalDivider(width: 1, color: theme.colors.divider)),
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

    final parent = Padding(
      padding: const EdgeInsets.only(right: SailStyleValues.padding20),
      child: ChainTab(
        key: const ValueKey('chain_tab_parent_chain'),
        label: labels[index.parentChain],
        icon: SailSVGAsset.arrowRightLeft,
        active: onParentChain,
        onTap: () => onSelect(onParentChain ? activeIndex : index.parentChain),
      ),
    );

    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                if (parentChainFirst) ...[parent, divider()],
                for (final t in fixedChainTabs(index)) tab(t),
                if (index.chainTabCount > 0) divider(),
                for (var n = 0; n < index.chainTabCount; n++) tab(index.chainTab(n)),
                if (!parentChainFirst) ...[divider(), parent],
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
    final tabs = [for (final tab in hostedTabs(model.module).where((t) => !t.parentChain)) tab.label];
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

/// The actions of the chain menu. [nodeItems] false leaves out Start and Stop, for a head that shows them as
/// buttons; [windowItems] adds the Sidechains tab of the main window and the other chains.
List<SailMenuEntity> chainMenuItems(
  BuildContext context,
  HostedChainViewModel model, {
  bool nodeItems = true,
  bool windowItems = false,
}) {
  SailMenuItem item(String label, VoidCallback run) => SailMenuItem(onSelected: run, child: SailText.primary13(label));
  final windows = GetIt.I.get<SidechainWindows>;
  return [
    if (nodeItems) ...[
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
    if (windowItems) ...[
      const SailMenuItemDivider(),
      item('All sidechains', () => unawaited(windows().showSidechains())),
      for (final entry in chainEntries())
        if (entry.module != model.module)
          item(entry.module.chain.name, () => unawaited(windows().open(entry.module.chain))),
    ],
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

  /// The pending balance, or null when it is zero.
  String? get pending => _balance.pendingBalance == 0 ? null : _formatter.formatBTC(_balance.pendingBalance);

  /// The deposits of this wallet that the chain has yet to read, worded for the header.
  String get depositsWaiting {
    final overview = _slots.sidechains[chain.slot];
    return overview == null ? unknownFigure : depositsOnTheWay(overview.deposits) ?? 'None';
  }

  /// The coins in the slot of the chain, or null before the slot list loads.
  String? get slotBalance {
    final sats = _slots.sidechains[chain.slot]?.info.balanceSatoshi.toInt();
    return sats == null ? null : _formatter.formatSats(sats);
  }

  Future<void> start() => _binaries.start(chain, background: true);
  Future<void> stop() => _binaries.stop(chain);
  Future<void> download(BuildContext context) => downloadSidechain(context, _binaries, chain);
  Future<void> update() => _binaries.update(chain);

  void editHomepage() => GetIt.I.get<SidechainHomepageProvider>().startEdit();

  void editConf() => unawaited(GetIt.I.get<ChainNavigator>().push(SidechainConfEditorRoute()));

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

enum ChainEntryState { running, problem, stopped }

/// One hosted chain in the File menu of a chain window.
class ChainEntry {
  final SidechainModule module;
  final ChainEntryState state;

  /// Why the last start of the chain failed, or null.
  final String? problem;

  const ChainEntry({required this.module, required this.state, this.problem});
}

/// The state of the node of [module].
ChainEntry chainEntry(SidechainModule module) {
  final binaries = GetIt.I.get<BinaryProvider>();
  final binary = binaries.binaries.firstWhereOrNull((b) => b.type == module.chain.type) ?? module.chain;
  if (binaries.isConnected(binary)) {
    return ChainEntry(module: module, state: ChainEntryState.running);
  }
  final problem = binaries.startupError(binary);
  if (problem != null && !binaries.isInitializing(binary)) {
    return ChainEntry(module: module, state: ChainEntryState.problem, problem: problem);
  }
  return ChainEntry(module: module, state: ChainEntryState.stopped);
}

/// The hosted chains that run or have a problem, and [open] in all cases.
List<ChainEntry> chainEntries({SidechainModule? open}) => [
  for (final module in hostedModules)
    if (chainEntry(module) case final e when module == open || e.state != ChainEntryState.stopped) e,
];

/// The hosted chains that run or failed to start, for a widget that redraws when they change.
class ChainEntriesViewModel extends BaseViewModel {
  final BinaryProvider _binaries = GetIt.I.get<BinaryProvider>();

  ChainEntriesViewModel() {
    _binaries.addListener(notifyListeners);
  }

  List<ChainEntry> entries({SidechainModule? open}) => chainEntries(open: open);

  @override
  void dispose() {
    _binaries.removeListener(notifyListeners);
    super.dispose();
  }
}
