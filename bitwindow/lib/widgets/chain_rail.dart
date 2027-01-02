import 'dart:async';
import 'dart:convert';

import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/providers/solana_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/sidechains/hosted_modules.dart';
import 'package:bitwindow/sidechains/sidechain_window.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/pages/router.gr.dart';
import 'package:sail_ui/sail_ui.dart' hide SidechainStatus;
import 'package:sail_ui/shell/shell.dart';

/// The pages that every chain has.
enum ShellPage {
  home('Home', SailSVGAsset.house),
  activity('Activity', SailSVGAsset.clock),
  more('More', SailSVGAsset.ellipsis);

  final String label;
  final SailSVGAsset icon;

  const ShellPage(this.label, this.icon);

  /// The route of the page in the view of a sidechain.
  PageRouteInfo get chainRoute => switch (this) {
    home => const SidechainHomepageRoute(),
    activity => const ChainActivityRoute(),
    more => const ChainMoreRoute(),
  };

  /// The page that holds the sidechain tab [routeName]. Every tab with no page of its own is under More.
  static ShellPage ofChainRoute(String routeName) =>
      values.firstWhere((p) => p.chainRoute.routeName == routeName, orElse: () => more);
}

/// The chain that the main window shows: L1, or a sidechain from the side nav.
class ChainRail extends ChangeNotifier {
  bool _inUse = false;

  /// True while the main window has the side nav or the phone tab bar. Then a sidechain opens in the main window.
  bool get inUse => _inUse;

  /// Set during a build, so it changes the selection without a notice. Off drops the selected chain.
  set inUse(bool value) {
    _inUse = value;
    if (!value) {
      _request = null;
      _over = null;
    }
  }

  /// True while the side nav stands beside the page.
  bool sideNav = false;

  Widget? _over;

  /// The page that covers the page of the selected chain.
  Widget? get over => _over;

  void showOver(Widget page) {
    _over = page;
    notifyListeners();
  }

  void closeOver() {
    if (_over == null) {
      return;
    }
    _over = null;
    notifyListeners();
  }

  Map<String, dynamic>? _request;

  /// What the main window shows of the selected sidechain: the chain, and an optional tab and page. Null for L1.
  Map<String, dynamic>? get request => _request;

  /// The registry key of the selected sidechain, or null for L1.
  String? get chain => _request?['chain'] as String?;

  ShellPage _chainPage = ShellPage.home;

  /// The page that the view of the selected sidechain shows.
  ShellPage get chainPage => _chainPage;

  set chainPage(ShellPage value) {
    if (value == _chainPage) {
      return;
    }
    _chainPage = value;
    notifyListeners();
  }

  bool _walletUnderMore = false;

  /// True while the wallet page shows a tool that More opened.
  bool get walletUnderMore => _walletUnderMore;

  set walletUnderMore(bool value) {
    if (value == _walletUnderMore) {
      return;
    }
    _walletUnderMore = value;
    notifyListeners();
  }

  /// Shows [page] of the sidechain [chain].
  Future<void> openPage(String chain, ShellPage page) => show({'chain': chain, 'tab': encodeRoute(page.chainRoute)});

  /// Shows the chain of [request] in the main window, at its tab and page.
  Future<void> show(Map<String, dynamic> request) async {
    closeOver();
    if (request['chain'] == chain) {
      if (request.containsKey('tab') || request.containsKey('page')) {
        await showSidechainRoute(jsonEncode(request));
      }
      return;
    }
    _request = request;
    final tab = request['tab'] as Map<String, dynamic>?;
    _chainPage = tab == null ? ShellPage.home : ShellPage.ofChainRoute(tab['name'] as String);
    notifyListeners();
  }

  void showL1() {
    closeOver();
    if (_request == null) {
      return;
    }
    _request = null;
    notifyListeners();
  }
}

/// True where the main window shows the phone tab bar: the modern look, on a phone layout.
bool phoneShellShown(BuildContext context) =>
    SailStyleValues.phoneLayout(context) && !SailTheme.of(context).chrome.folderTabs;

/// The chains of the main window, and what a tap on one does.
class ChainNavActions {
  final ChainRail rail;

  /// Reads the page that L1 shows. Null for Drivechain.
  final ShellPage? Function() l1Page;

  final void Function(ShellPage page) openL1;
  final VoidCallback openDrivechain;

  const ChainNavActions({
    required this.rail,
    required this.l1Page,
    required this.openL1,
    required this.openDrivechain,
  });

  bool get onDrivechain => rail.chain == null && l1Page() == null;

  /// The chain that the phone header names. On Drivechain it is the chain that the page shows alone.
  String? get headerChain => onDrivechain
      ? hostedModules.firstWhereOrNull((m) => m.chain.slot == drivechainFilter.value)?.chain.registryKey
      : rail.chain;

  /// Opens Drivechain with the events of the chain in the phone header.
  void openHeaderDrivechain() {
    drivechainFilter.value = chainSlot(headerChain);
    openDrivechain();
  }

  /// Selects [chain] in the phone header, and keeps the tab.
  void openHeaderChain(String? chain) {
    if (onDrivechain) {
      drivechainFilter.value = chainSlot(chain);
    } else {
      open(chain);
    }
  }

  /// The page on screen. Null for Drivechain.
  ShellPage? get page => rail.chain == null ? l1Page() : rail.chainPage;

  /// Opens [chain], or L1 for null, at [page]. Null keeps the page on screen.
  void open(String? chain, [ShellPage? page]) {
    final target = page ?? this.page ?? ShellPage.home;
    if (chain == null) {
      openL1(target);
    } else {
      unawaited(rail.openPage(chain, target));
    }
  }
}

/// The slot of the chain with the registry key [chain], or null for L1.
int? chainSlot(String? chain) => hostedModules.firstWhereOrNull((m) => m.chain.registryKey == chain)?.chain.slot;

/// The name of the chain in [slot].
String chainName(int slot) =>
    hostedModules.firstWhereOrNull((m) => m.chain.slot == slot)?.appName ??
    GetIt.I.get<SidechainProvider>().sidechains.elementAtOrNull(slot)?.info.title ??
    'Slot $slot';

/// What a chain list redraws on.
Listenable chainListSources(ChainRail rail) => Listenable.merge([
  rail,
  drivechainFilter,
  GetIt.I.get<BinaryProvider>(),
  GetIt.I.get<BitcoinConfProvider>(),
  GetIt.I.get<SidechainProvider>(),
  if (GetIt.I.isRegistered<BackendStateProvider>()) GetIt.I.get<BackendStateProvider>(),
  if (GetIt.I.isRegistered<DownloadProvider>()) GetIt.I.get<DownloadProvider>(),
  if (GetIt.I.isRegistered<SyncProvider>()) GetIt.I.get<SyncProvider>(),
  if (GetIt.I.isRegistered<SolanaProvider>()) GetIt.I.get<SolanaProvider>(),
]);

/// The side nav at the left of the main window, with [child] to its right.
class ChainRailLayout extends StatelessWidget {
  final ChainNavActions actions;

  /// False shows L1 alone, for a network with no sidechains.
  final bool sidechains;

  /// Dims the nav and blocks its taps, while the user edits the home page.
  final bool locked;
  final Widget child;

  const ChainRailLayout({
    super.key,
    required this.actions,
    required this.sidechains,
    this.locked = false,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: chainListSources(actions.rail),
    builder: (context, child) => ModernSideNav(
      locked: locked,
      items: _items(context),
      child: child!,
    ),
    child: child,
  );

  List<Widget> _items(BuildContext context) {
    final selected = actions.rail.chain;
    final onDrivechain = actions.onDrivechain;
    final groups = chainGroups();

    List<Widget> pages(String? chain) => [
      for (final page in ShellPage.values)
        ChainPageItem(
          key: ValueKey('chain_page_${page.name}'),
          page: page,
          selected: page == actions.page,
          onTap: () => actions.open(chain, page),
        ),
      const SizedBox(height: 8),
    ];

    List<Widget> chains(List<SidechainModule> modules, {required bool muted}) => [
      if (modules.isNotEmpty) const ModernNavDivider(),
      for (final module in modules) ...[
        ChainRailItem.of(
          module,
          muted: muted,
          selected: selected == module.chain.registryKey,
          onTap: () => actions.open(module.chain.registryKey),
        ),
        if (selected == module.chain.registryKey) ...pages(module.chain.registryKey),
      ],
    ];

    return [
      ChainRailItem.l1(selected: selected == null && !onDrivechain, onTap: () => actions.open(null)),
      if (selected == null && !onDrivechain) ...pages(null),
      if (sidechains) ...[
        const ModernNavDivider(),
        ChainRailItem.drivechain(
          selected: onDrivechain,
          onTap: () {
            drivechainFilter.value = null;
            actions.openDrivechain();
          },
        ),
        ...chains(groups.yours, muted: false),
        if (solanaRow() case final solana?) ...[
          if (groups.yours.isEmpty) const ModernNavDivider(),
          ChainRailItem.solana(onTap: () => unawaited(openSolana(context, solana))),
        ],
        ...chains(groups.available, muted: true),
      ],
    ];
  }
}

/// The Solana row source, or null when the row does not show.
SolanaProvider? solanaRow() {
  if (!GetIt.I.isRegistered<SolanaProvider>()) {
    return null;
  }
  final solana = GetIt.I.get<SolanaProvider>();
  return solana.shown ? solana : null;
}

/// Opens the Solana web site, and shows why when it cannot.
Future<void> openSolana(BuildContext context, SolanaProvider solana) async {
  try {
    await solana.open();
  } on OpenUrlException catch (e) {
    if (context.mounted) {
      showSailToast(context, e.message, variant: SailToastVariant.destructive);
    }
  }
}

/// The current state of the binary of [module].
Sidechain railBinary(SidechainModule module) =>
    (GetIt.I.get<BinaryProvider>().binaries.firstWhereOrNull((b) => b.type == module.chain.type) as Sidechain?) ??
    module.chain;

/// The chains of the network: those that this device can start, then the others.
({List<SidechainModule> yours, List<SidechainModule> available}) chainGroups() {
  final activation = GetIt.I.get<SidechainProvider>();
  final showAll =
      GetIt.I.get<BitcoinConfProvider>().network == BitcoinNetwork.BITCOIN_NETWORK_REGTEST || !activation.loaded;
  final active = hostedModules.where((m) => showAll || activation.sidechains[m.chain.slot] != null);
  bool installed(SidechainModule module) {
    final chain = railBinary(module);
    return chain.isDownloaded || sidechainRunsInApp(chain);
  }

  return (yours: active.where(installed).toList(), available: active.whereNot(installed).toList());
}

/// The icon of [type] in the side nav.
SailSVGAsset chainRailIcon(BinaryType type) => switch (type) {
  BinaryType.BINARY_TYPE_THUNDER => SailSVGAsset.zap,
  BinaryType.BINARY_TYPE_BITNAMES => SailSVGAsset.atSign,
  BinaryType.BINARY_TYPE_BITNAMES2 => SailSVGAsset.atSign,
  BinaryType.BINARY_TYPE_BITASSETS => SailSVGAsset.gem,
  BinaryType.BINARY_TYPE_TRUTHCOIN => SailSVGAsset.scale,
  BinaryType.BINARY_TYPE_ZSIDE => SailSVGAsset.shield,
  BinaryType.BINARY_TYPE_PHOTON => SailSVGAsset.snowflake,
  BinaryType.BINARY_TYPE_COINSHIFT => SailSVGAsset.shuffle,
  BinaryType.BINARY_TYPE_SIDEPOT => SailSVGAsset.spade,
  _ => SailSVGAsset.layers,
};

/// The status of a chain as one line, with its detail after the label.
String chainStatusText(SidechainStatus status) =>
    status.detail == null ? status.label : '${status.label} · ${status.detail}';

/// The sun icon of Solana.
class SolanaIcon extends StatelessWidget {
  const SolanaIcon({super.key});

  @override
  Widget build(BuildContext context) => SailSVG.icon(
    SailSVGAsset.lightMode,
    width: 18,
    height: 18,
    color: iconTint(context, chainColor(BinaryType.BINARY_TYPE_THUNDER)),
  );
}

/// A chain icon on a tile, 40 px by default, with the status dot on its corner.
class ChainTile extends StatelessWidget {
  final Widget icon;
  final bool selected;
  final SailStatusTone? tone;
  final double size;
  final double iconSize;

  const ChainTile({
    super.key,
    required this.icon,
    required this.selected,
    this.tone,
    this.size = 40,
    this.iconSize = 18,
  });

  /// The tile of L1.
  ChainTile.l1({super.key, required this.selected, SailStatusTone this.tone = SailStatusTone.success})
    : size = 40,
      iconSize = 18,
      icon = SailSVG.fromAsset(
        activeTicker == Ticker.bitcoin ? SailSVGAsset.bitcoin : SailSVGAsset.ecashLogo,
        width: 18,
        height: 18,
      );

  /// The tile of [module]. A [muted] tile, for a chain that is not installed, shows a grey icon and no status dot.
  ChainTile.of(SidechainModule module, {super.key, required this.selected, bool muted = false})
    : size = 40,
      iconSize = 18,
      icon = Builder(
        builder: (context) => SailSVG.icon(
          chainRailIcon(module.chain.type),
          width: 18,
          height: 18,
          color: muted ? SailTheme.of(context).colors.textSecondary : iconTint(context, chainColor(module.chain.type)),
        ),
      ),
      tone = muted ? null : sidechainNodeStatus(railBinary(module)).tone;

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final tone = this.tone;
    return Container(
      key: const ValueKey('chain_rail_tile'),
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: selected ? theme.colors.backgroundSecondary : null,
        border: selected ? Border.all(color: theme.colors.border) : null,
        borderRadius: theme.chrome.radiusSmall,
      ),
      child: Stack(
        children: [
          Center(
            child: SizedBox.square(dimension: iconSize, child: icon),
          ),
          if (tone != null)
            Positioned(
              top: 4,
              right: 4,
              child: SailStatusDot(tone: tone),
            ),
        ],
      ),
    );
  }
}

/// One chain in the side nav: its tile, with the name beside it.
class ChainRailItem extends StatelessWidget {
  final ChainTile tile;
  final String label;
  final bool selected;

  /// The tooltip of the item. Null shows no tooltip.
  final String? tooltip;

  final VoidCallback onTap;

  /// The icon at the right of the label, or null for none.
  final SailSVGAsset? trailing;

  const ChainRailItem({
    super.key,
    required this.tile,
    required this.label,
    required this.selected,
    required this.onTap,
    this.tooltip,
    this.trailing,
  });

  ChainRailItem.l1({required this.selected, required this.onTap})
    : tile = ChainTile.l1(selected: selected),
      label = activeTicker.name,
      tooltip = null,
      trailing = null,
      super(key: const ValueKey('chain_rail_l1'));

  ChainRailItem.drivechain({required this.selected, required this.onTap})
    : tile = ChainTile(
        selected: selected,
        icon: SailSVG.icon(SailSVGAsset.arrowRightLeft, width: 18, height: 18),
      ),
      label = 'Drivechain',
      tooltip = null,
      trailing = null,
      super(key: const ValueKey('chain_rail_drivechain'));

  const ChainRailItem.solana({required this.onTap})
    : tile = const ChainTile(selected: false, icon: SolanaIcon()),
      label = 'Solana',
      selected = false,
      tooltip = null,
      trailing = SailSVGAsset.externalLink,
      super(key: const ValueKey('chain_rail_solana'));

  ChainRailItem.of(SidechainModule module, {required bool muted, required this.selected, required this.onTap})
    : tile = ChainTile.of(module, selected: selected, muted: muted),
      label = module.appName,
      tooltip = muted ? null : chainStatusText(sidechainNodeStatus(railBinary(module))),
      trailing = null,
      super(key: ValueKey('chain_rail_${module.chain.registryKey}'));

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final tooltip = this.tooltip;
    final item = SelectionContainer.disabled(
      child: SailTappable(
        onTap: () async => onTap(),
        borderRadius: theme.chrome.radiusSmall,
        child: SizedBox(
          height: 48,
          child: Row(
            children: [
              tile,
              const SizedBox(width: 12),
              Expanded(
                child: ModernText(
                  label,
                  bold: selected,
                  color: selected ? theme.colors.text : theme.colors.textSecondary,
                ),
              ),
              if (trailing case final trailing?)
                SailSVG.fromAsset(trailing, width: 16, height: 16, color: theme.colors.textSecondary),
            ],
          ),
        ),
      ),
    );
    return tooltip == null ? item : SailTooltip(message: tooltip, child: item);
  }
}

/// One page of the open chain in the side nav.
class ChainPageItem extends StatelessWidget {
  final ShellPage page;
  final bool selected;
  final VoidCallback onTap;

  const ChainPageItem({super.key, required this.page, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) =>
      ModernNavPage(label: page.label, icon: page.icon, selected: selected, indent: 40, onTap: onTap);
}
