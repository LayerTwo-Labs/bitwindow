import 'dart:async';
import 'dart:convert';

import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/sidechains/hosted_modules.dart';
import 'package:bitwindow/sidechains/sidechain_window.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart' hide SidechainStatus;
import 'package:sail_ui/shell/shell.dart';

/// The chain that the main window shows: L1, or a sidechain from the chain rail.
class ChainRail extends ChangeNotifier {
  bool _inUse = false;

  /// True while the main window shows the rail. Then a sidechain opens in the main window.
  bool get inUse => _inUse;

  /// Set during a build, so it changes the selection without a notice. Off drops the selected chain.
  set inUse(bool value) {
    _inUse = value;
    if (!value) {
      _request = null;
    }
  }

  Map<String, dynamic>? _request;

  /// What the main window shows of the selected sidechain: the chain, and an optional tab and page. Null for L1.
  Map<String, dynamic>? get request => _request;

  /// The registry key of the selected sidechain, or null for L1.
  String? get chain => _request?['chain'] as String?;

  /// Shows the chain of [request] in the main window, at its tab and page.
  Future<void> show(Map<String, dynamic> request) async {
    if (request['chain'] == chain) {
      if (request.containsKey('tab') || request.containsKey('page')) {
        await showSidechainRoute(jsonEncode(request));
      }
      return;
    }
    _request = request;
    notifyListeners();
  }

  void showL1() {
    if (_request == null) {
      return;
    }
    _request = null;
    notifyListeners();
  }
}

/// True where the main window shows the chain rail: the modern look, on a desktop layout.
bool chainRailShown(BuildContext context) =>
    !SailStyleValues.phoneLayout(context) && !SailTheme.of(context).chrome.folderTabs;

const double chainRailWidth = 68;

/// The fixed rail of chains at the left of the main window, with [child] to its right.
class ChainRailLayout extends StatelessWidget {
  final ChainRail rail;

  /// False shows L1 alone, for a network with no sidechains.
  final bool sidechains;
  final Widget child;

  const ChainRailLayout({
    super.key,
    required this.rail,
    required this.sidechains,
    required this.child,
  });

  void _select(String? chain) {
    if (chain == null) {
      rail.showL1();
    } else {
      unawaited(rail.show({'chain': chain}));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: const ValueKey('chain_rail'),
          width: chainRailWidth,
          decoration: BoxDecoration(
            color: theme.colors.background,
            border: Border(right: BorderSide(color: theme.colors.divider)),
          ),
          child: ListenableBuilder(
            listenable: Listenable.merge([
              rail,
              GetIt.I.get<BinaryProvider>(),
              GetIt.I.get<BitcoinConfProvider>(),
              GetIt.I.get<SidechainProvider>(),
              if (GetIt.I.isRegistered<BackendStateProvider>()) GetIt.I.get<BackendStateProvider>(),
              if (GetIt.I.isRegistered<DownloadProvider>()) GetIt.I.get<DownloadProvider>(),
              if (GetIt.I.isRegistered<SyncProvider>()) GetIt.I.get<SyncProvider>(),
            ]),
            builder: (context, _) => _RailBody(
              selected: rail.chain,
              sidechains: sidechains,
              onSelect: _select,
            ),
          ),
        ),
        Expanded(child: child),
      ],
    );
  }
}

class _RailBody extends StatelessWidget {
  final String? selected;
  final bool sidechains;
  final void Function(String? chain) onSelect;

  const _RailBody({
    required this.selected,
    required this.sidechains,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final provider = GetIt.I.get<BinaryProvider>();
    Sidechain binaryOf(SidechainModule module) =>
        (provider.binaries.firstWhereOrNull((b) => b.type == module.chain.type) as Sidechain?) ?? module.chain;
    bool installed(SidechainModule module) => binaryOf(module).isDownloaded;
    final activation = GetIt.I.get<SidechainProvider>();
    final showAll =
        GetIt.I.get<BitcoinConfProvider>().network == BitcoinNetwork.BITCOIN_NETWORK_REGTEST || !activation.loaded;
    bool active(SidechainModule module) => showAll || activation.sidechains[module.chain.slot] != null;
    final activeModules = hostedModules.where(active);
    final yours = activeModules.where(installed).toList();
    final available = activeModules.whereNot(installed).toList();
    final ticker = activeTicker;

    Widget chainItem(SidechainModule module, {required bool muted}) {
      final status = muted ? null : sidechainNodeStatus(binaryOf(module));
      return ChainRailItem(
        key: ValueKey('chain_rail_${module.chain.registryKey}'),
        icon: SailSVG.icon(
          chainRailIcon(module.chain.type),
          width: 18,
          height: 18,
          color: chainColor(module.chain.type),
        ),
        label: module.appName,
        selected: selected == module.chain.registryKey,
        muted: muted,
        tone: status?.tone,
        toneMessage: status == null ? null : chainStatusText(status),
        onTap: () => onSelect(module.chain.registryKey),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: SailStyleValues.padding08),
      child: Column(
        children: [
          ChainRailItem(
            key: const ValueKey('chain_rail_l1'),
            icon: SailSVG.fromAsset(
              ticker == Ticker.bitcoin ? SailSVGAsset.bitcoin : SailSVGAsset.ecashLogo,
              width: 18,
              height: 18,
            ),
            label: ticker.name,
            selected: selected == null,
            tone: SailStatusTone.success,
            onTap: () => onSelect(null),
          ),
          if (sidechains && yours.isNotEmpty) ...[
            const _RailDivider(),
            for (final module in yours) chainItem(module, muted: false),
          ],
          if (sidechains && available.isNotEmpty) ...[
            const _RailDivider(),
            for (final module in available) chainItem(module, muted: true),
          ],
        ],
      ),
    );
  }
}

/// The icon of [type] in the chain rail.
SailSVGAsset chainRailIcon(BinaryType type) => switch (type) {
  BinaryType.BINARY_TYPE_THUNDER => SailSVGAsset.zap,
  BinaryType.BINARY_TYPE_BITNAMES => SailSVGAsset.atSign,
  BinaryType.BINARY_TYPE_BITASSETS => SailSVGAsset.gem,
  BinaryType.BINARY_TYPE_TRUTHCOIN => SailSVGAsset.scale,
  BinaryType.BINARY_TYPE_ZSIDE => SailSVGAsset.shield,
  BinaryType.BINARY_TYPE_PHOTON => SailSVGAsset.snowflake,
  BinaryType.BINARY_TYPE_COINSHIFT => SailSVGAsset.shuffle,
  BinaryType.BINARY_TYPE_SIDEPOT => SailSVGAsset.spade,
  _ => SailSVGAsset.layers,
};

/// The colour of [type], or null for the theme icon colour.
Color? chainColor(BinaryType type) => switch (type) {
  BinaryType.BINARY_TYPE_THUNDER => const Color(0xFF5C25AB),
  BinaryType.BINARY_TYPE_BITNAMES => const Color(0xFFBA9131),
  BinaryType.BINARY_TYPE_BITASSETS => const Color(0xFFA52201),
  BinaryType.BINARY_TYPE_TRUTHCOIN => const Color(0xFF6D7D8C),
  BinaryType.BINARY_TYPE_ZSIDE => const Color(0xFF3DBCAF),
  BinaryType.BINARY_TYPE_PHOTON => const Color(0xFF64C6F1),
  BinaryType.BINARY_TYPE_COINSHIFT => const Color(0xFFE11D48),
  BinaryType.BINARY_TYPE_SIDEPOT => const Color(0xFF16A34A),
  _ => null,
};

/// The status of a chain as one line, with its detail after the label.
String chainStatusText(SidechainStatus status) =>
    status.detail == null ? status.label : '${status.label} · ${status.detail}';

/// One chain in the rail: the icon on a tile, the status dot on the tile corner, and the name under the tile.
class ChainRailItem extends StatelessWidget {
  final Widget icon;
  final String label;
  final bool selected;

  /// True for a chain that is not installed: no dot, and grey.
  final bool muted;

  /// Null shows no status dot.
  final SailStatusTone? tone;

  /// The tooltip of the item. Null shows no tooltip.
  final String? toneMessage;

  final VoidCallback onTap;

  const ChainRailItem({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.muted = false,
    this.tone,
    this.toneMessage,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final tone = this.tone;
    final item = SelectionContainer.disabled(
      child: InkWell(
        onTap: onTap,
        borderRadius: theme.chrome.radiusSmall,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                key: const ValueKey('chain_rail_tile'),
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: selected ? theme.colors.backgroundSecondary : null,
                  border: selected ? Border.all(color: theme.colors.border) : null,
                  borderRadius: theme.chrome.radiusSmall,
                ),
                child: Stack(
                  children: [
                    Center(
                      child: Opacity(
                        opacity: muted ? 0.45 : 1,
                        child: SizedBox.square(dimension: 18, child: icon),
                      ),
                    ),
                    if (tone != null)
                      Positioned(
                        top: 4,
                        right: 4,
                        child: SailStatusDot(tone: tone),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: SailStyleValues.eleven.copyWith(
                  color: selected ? theme.colors.text : theme.colors.textSecondary,
                  fontFamily: theme.chrome.textFamily(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: toneMessage == null ? item : SailTooltip(message: toneMessage!, child: item),
    );
  }
}

class _RailDivider extends StatelessWidget {
  const _RailDivider();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Divider(
        height: 1,
        thickness: 1,
        color: SailTheme.of(context).colors.divider,
      ),
    );
  }
}

/// The top bar of the L1 view beside the rail: the wallet picker, the L1 tabs, the network picker and [end].
class RailL1TopNav extends StatelessWidget {
  final List<TopNavRoute> routes;
  final bool locked;
  final Widget wallet;
  final Widget network;
  final Widget end;

  const RailL1TopNav({
    super.key,
    required this.routes,
    required this.locked,
    required this.wallet,
    required this.network,
    required this.end,
  });

  @override
  Widget build(BuildContext context) {
    final height = SailTheme.of(context).chrome.density.topNavHeight;
    return SizedBox(
      height: height,
      child: TopNav(
        height: height,
        locked: locked,
        showBell: false,
        routes: routes,
        leadingWidget: wallet,
        endWidget: SailRow(spacing: SailStyleValues.padding08, children: [network, end]),
      ),
    );
  }
}
