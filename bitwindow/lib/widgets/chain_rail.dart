import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:bitwindow/pages/sidechains/make_deposit_tab.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/sidechains/hosted_modules.dart';
import 'package:bitwindow/sidechains/sidechain_window.dart';
import 'package:bitwindow/soft_forks/soft_forks.dart';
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

const double chainRailClosedWidth = 60;
const double chainRailOpenWidth = 240;
const Duration _slide = Duration(milliseconds: 220);

/// The rail at the left of the main window, closed to icons. It opens over [child] while the pointer is on it.
class ChainRailLayout extends StatefulWidget {
  final ChainRail rail;
  final Widget wallet;
  final Widget network;

  /// False shows L1 alone, for a network with no sidechains.
  final bool sidechains;
  final Widget child;

  /// Opens the deposit form of a chain.
  final void Function(BuildContext context, Sidechain chain) onDeposit;

  /// Opens the soft forks settings. Null hides the soft forks.
  final VoidCallback? onSoftForks;

  const ChainRailLayout({
    super.key,
    required this.rail,
    required this.wallet,
    required this.network,
    required this.sidechains,
    required this.child,
    this.onDeposit = openDeposit,
    this.onSoftForks,
  });

  static void openDeposit(BuildContext context, Sidechain chain) =>
      unawaited(showDepositModal(context, chain.slot, chain.name));

  @override
  State<ChainRailLayout> createState() => _ChainRailLayoutState();
}

class _ChainRailLayoutState extends State<ChainRailLayout> {
  final ValueNotifier<int> _openMenus = ValueNotifier(0);
  bool _hover = false;

  bool get _open => _hover || _openMenus.value > 0;

  @override
  void initState() {
    super.initState();
    _openMenus.addListener(_redraw);
  }

  void _redraw() {
    if (mounted) {
      setState(() {});
    }
  }

  void _enter() => setState(() => _hover = true);

  void _exit() => setState(() => _hover = false);

  void _select(String? chain) {
    if (chain == null) {
      widget.rail.showL1();
    } else {
      unawaited(widget.rail.show({'chain': chain}));
    }
  }

  @override
  void dispose() {
    _openMenus.removeListener(_redraw);
    _openMenus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final open = _open;
    return Stack(
      children: [
        Padding(
          padding: const EdgeInsets.only(left: chainRailClosedWidth),
          child: widget.child,
        ),
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          child: HoverHold(
            openMenus: _openMenus,
            child: MouseRegion(
              onEnter: (_) => _enter(),
              onExit: (_) => _exit(),
              child: AnimatedContainer(
                key: const ValueKey('chain_rail'),
                duration: _slide,
                curve: Curves.easeOutCubic,
                width: open ? chainRailOpenWidth : chainRailClosedWidth,
                decoration: BoxDecoration(
                  color: theme.colors.background,
                  border: Border(
                    right: BorderSide(color: theme.colors.divider),
                  ),
                  boxShadow: open
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.14),
                            blurRadius: 20,
                            offset: const Offset(6, 0),
                          ),
                        ]
                      : const [],
                ),
                child: ClipRect(
                  child: ListenableBuilder(
                    listenable: Listenable.merge([
                      widget.rail,
                      GetIt.I.get<BinaryProvider>(),
                      GetIt.I.get<BitcoinConfProvider>(),
                      GetIt.I.get<SidechainProvider>(),
                      if (GetIt.I.isRegistered<BackendStateProvider>()) GetIt.I.get<BackendStateProvider>(),
                      if (GetIt.I.isRegistered<DownloadProvider>()) GetIt.I.get<DownloadProvider>(),
                      if (GetIt.I.isRegistered<SyncProvider>()) GetIt.I.get<SyncProvider>(),
                      if (widget.onSoftForks != null) GetIt.I.get<NodeModeProvider>(),
                    ]),
                    builder: (context, _) => _RailBody(
                      open: open,
                      selected: widget.rail.chain,
                      sidechains: widget.sidechains,
                      wallet: widget.wallet,
                      network: widget.network,
                      onSelect: _select,
                      onDeposit: widget.onDeposit,
                      onSoftForks: widget.onSoftForks,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _RailBody extends StatelessWidget {
  final bool open;
  final String? selected;
  final bool sidechains;
  final Widget wallet;
  final Widget network;
  final void Function(String? chain) onSelect;
  final void Function(BuildContext context, Sidechain chain) onDeposit;
  final VoidCallback? onSoftForks;

  const _RailBody({
    required this.open,
    required this.selected,
    required this.sidechains,
    required this.wallet,
    required this.network,
    required this.onSelect,
    required this.onDeposit,
    required this.onSoftForks,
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
    final comingSoon = hostedModules.whereNot(active).toList();

    Widget chainRow(SidechainModule module, {required bool muted}) {
      final binary = binaryOf(module);
      final status = muted ? null : sidechainNodeStatus(binary);
      return ChainRailRow(
        key: ValueKey('chain_rail_${module.chain.registryKey}'),
        icon: SailSVG.icon(
          chainRailIcon(module.chain.type),
          width: 18,
          height: 18,
          color: chainColor(module.chain.type),
        ),
        label: module.appName,
        open: open,
        selected: selected == module.chain.registryKey,
        muted: muted,
        tone: status?.tone,
        toneMessage: status == null ? null : chainStatusText(status),
        actions: [
          if (!muted) ChainDepositButton(chain: module.chain, onPressed: () => onDeposit(context, module.chain)),
          if (status != null && sidechainStartable(binary))
            ChainRunButton(
              module: module,
              status: status,
              running: provider.isSidechainUp(binary) && !provider.isStopping(binary),
            ),
        ],
        onTap: () => onSelect(module.chain.registryKey),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 160;
        return Padding(
          padding: const EdgeInsets.fromLTRB(
            SailStyleValues.padding12,
            0,
            SailStyleValues.padding12,
            SailStyleValues.padding12,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                key: const ValueKey('chain_rail_head'),
                height: SailTheme.of(context).chrome.density.topNavHeight,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: wide
                          ? _RailField(wallet)
                          : _RailIcon(
                              SailSVGAsset.wallet,
                              height: qtTabHeight(context),
                            ),
                    ),
                    const SizedBox(height: 1),
                  ],
                ),
              ),
              const _RailDivider(),
              ChainRailRow(
                key: const ValueKey('chain_rail_l1'),
                icon: SailSVG.fromAsset(
                  SailSVGAsset.ecashLogo,
                  width: 18,
                  height: 18,
                ),
                label: 'L1',
                open: open,
                selected: selected == null,
                tone: SailStatusTone.success,
                onTap: () => onSelect(null),
              ),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (sidechains && yours.isNotEmpty) ...[
                        const _RailDivider(),
                        _RailTitle('Your Sidechains', open: open),
                        for (final module in yours) chainRow(module, muted: false),
                      ],
                      if (sidechains && available.isNotEmpty) ...[
                        const _RailDivider(),
                        _RailTitle('Available Sidechains', open: open),
                        for (final module in available) chainRow(module, muted: true),
                      ],
                      if (sidechains && comingSoon.isNotEmpty) ...[
                        const _RailDivider(),
                        _RailTitle('Coming Soon', open: open),
                        for (final module in comingSoon)
                          ChainRailRow(
                            key: ValueKey(
                              'chain_rail_${module.chain.registryKey}',
                            ),
                            icon: SailSVG.icon(
                              chainRailIcon(module.chain.type),
                              width: 18,
                              height: 18,
                              color: chainColor(module.chain.type),
                            ),
                            label: module.appName,
                            detail: sidechainActivationText(
                              module.chain.slot,
                              activation.sidechainProposals,
                            ),
                            open: open,
                            selected: false,
                            muted: true,
                          ),
                      ],
                    ],
                  ),
                ),
              ),
              if (onSoftForks case final openSoftForks?) ...[
                const _RailDivider(),
                _RailTitle('Soft forks', open: open),
                for (final fork in softForks) _softForkRow(fork, openSoftForks),
              ],
              const _RailDivider(),
              _RailTitle('Network', open: open),
              wide ? _RailField(network) : const _RailIcon(SailSVGAsset.iconNetwork),
            ],
          ),
        );
      },
    );
  }
}

extension on _RailBody {
  Widget _softForkRow(SoftFork fork, VoidCallback onTap) {
    final status = softForkStatus(fork);
    return ChainRailRow(
      key: ValueKey('chain_rail_soft_fork_${fork.name}'),
      icon: SailSVG.icon(SailSVGAsset.badgeCheck, width: 18, height: 18),
      label: fork.name,
      detail: fork.comingSoon ? status.label : null,
      open: open,
      selected: false,
      muted: fork.comingSoon,
      tone: fork.comingSoon ? null : status.tone,
      toneMessage: fork.comingSoon ? null : chainStatusText(status),
      onTap: onTap,
    );
  }
}

/// The activation state of a sidechain [slot] that is not active.
String sidechainActivationText(int slot, List<SidechainProposal> proposals) {
  final proposal = maxBy(
    proposals.where((p) => p.slot == slot),
    (p) => p.voteCount,
  );
  if (proposal == null) {
    return 'Not proposed';
  }
  final left = max(proposal.activationThreshold - proposal.voteCount, 0);
  return 'Activation: ${formatWithThousandSpacers(left)} ${left == 1 ? 'vote' : 'votes'} left';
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

const double _actionSize = 22;
const double _actionStep = 32;

/// Opens the deposit form of a chain.
class ChainDepositButton extends StatelessWidget {
  final Sidechain chain;
  final VoidCallback onPressed;

  const ChainDepositButton({super.key, required this.chain, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return SailTooltip(
      message: 'Deposit',
      child: InkWell(
        key: ValueKey('chain_rail_deposit_${chain.registryKey}'),
        onTap: onPressed,
        borderRadius: SailTheme.of(context).chrome.radiusSmall,
        child: SizedBox.square(
          dimension: _actionSize,
          child: Center(child: SailSVG.icon(SailSVGAsset.arrowDown, width: 12, height: 12)),
        ),
      ),
    );
  }
}

/// Starts a stopped chain in the background, or stops a running chain.
class ChainRunButton extends StatefulWidget {
  final SidechainModule module;
  final SidechainStatus status;
  final bool running;

  const ChainRunButton({
    super.key,
    required this.module,
    required this.status,
    required this.running,
  });

  @override
  State<ChainRunButton> createState() => _ChainRunButtonState();
}

/// The time a click shows the spinner when the orchestrator reports no change.
const Duration chainRunPendingLimit = Duration(seconds: 30);

class _ChainRunButtonState extends State<ChainRunButton> {
  /// The status at the click, until the orchestrator reports a different one.
  String? _pendingFrom;
  Timer? _pendingTimer;

  bool get _busy => _pendingFrom != null || chainStatusBusy(widget.status);

  @override
  void didUpdateWidget(ChainRunButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_pendingFrom != null && chainStatusText(widget.status) != _pendingFrom) {
      _clearPending();
    }
  }

  @override
  void dispose() {
    _pendingTimer?.cancel();
    super.dispose();
  }

  void _clearPending() {
    _pendingTimer?.cancel();
    _pendingTimer = null;
    _pendingFrom = null;
  }

  Future<void> _press() async {
    final binaries = GetIt.I.get<BinaryProvider>();
    final binary =
        binaries.binaries.firstWhereOrNull(
          (b) => b.type == widget.module.chain.type,
        ) ??
        widget.module.chain;
    setState(() {
      _pendingFrom = chainStatusText(widget.status);
      _pendingTimer = Timer(chainRunPendingLimit, () {
        if (mounted) {
          setState(_clearPending);
        }
      });
    });
    try {
      if (widget.running) {
        await binaries.stop(binary);
      } else {
        await binaries.start(binary, background: true);
      }
    } catch (_) {
      if (mounted) {
        setState(_clearPending);
      }
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final busy = _busy;
    return SailTooltip(
      message: busy ? widget.status.label : (widget.running ? 'Stop' : 'Start'),
      child: InkWell(
        key: ValueKey('chain_rail_run_${widget.module.chain.registryKey}'),
        onTap: busy ? null : _press,
        mouseCursor: busy ? SystemMouseCursors.basic : SystemMouseCursors.click,
        borderRadius: theme.chrome.radiusSmall,
        child: SizedBox.square(
          dimension: _actionSize,
          child: Center(
            child: busy
                ? SizedBox.square(
                    key: ValueKey(
                      'chain_rail_busy_${widget.module.chain.registryKey}',
                    ),
                    dimension: 12,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.5,
                      color: theme.colors.text,
                    ),
                  )
                : SailSVG.icon(
                    widget.running ? SailSVGAsset.stop : SailSVGAsset.play,
                    width: 12,
                    height: 12,
                  ),
          ),
        ),
      ),
    );
  }
}

/// True while a chain downloads, starts or stops.
bool chainStatusBusy(SidechainStatus status) => const {
  'Downloading',
  'Updating',
  'Starting',
  'Stopping',
}.contains(status.label);

/// The status of a chain as one line, with its detail after the label.
String chainStatusText(SidechainStatus status) =>
    status.detail == null ? status.label : '${status.label} · ${status.detail}';

/// One chain in the rail: the icon, and the name and status dot while the rail is open.
class ChainRailRow extends StatelessWidget {
  final Widget icon;
  final String label;
  final bool open;
  final bool selected;

  /// True for a chain that is not installed: no dot, and grey.
  final bool muted;

  /// Null shows no status dot.
  final SailStatusTone? tone;

  /// The tooltip of the status dot.
  final String? toneMessage;

  /// Small buttons left of the status dot, shown while the rail is open.
  final List<Widget> actions;

  /// A second line under the name.
  final String? detail;

  /// Null makes the row inert.
  final VoidCallback? onTap;

  const ChainRailRow({
    super.key,
    required this.icon,
    required this.label,
    required this.open,
    required this.selected,
    this.muted = false,
    this.tone,
    this.toneMessage,
    this.actions = const [],
    this.detail,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final tone = this.tone;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: SelectionContainer.disabled(
        child: InkWell(
          onTap: onTap,
          mouseCursor: onTap == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
          borderRadius: theme.chrome.radiusSmall,
          child: Container(
            height: detail == null ? 36 : 48,
            clipBehavior: Clip.hardEdge,
            decoration: BoxDecoration(
              color: selected ? theme.colors.backgroundSecondary : null,
              border: selected ? Border.all(color: theme.colors.border) : null,
              borderRadius: theme.chrome.radiusSmall,
            ),
            child: Stack(
              children: [
                Positioned(
                  left: 9,
                  top: detail == null ? 9 : 15,
                  child: Opacity(
                    opacity: muted ? 0.45 : 1,
                    child: SizedBox.square(dimension: 18, child: icon),
                  ),
                ),
                Positioned(
                  left: 37,
                  top: 0,
                  bottom: 0,
                  width: 150 - _actionStep * actions.length,
                  child: AnimatedOpacity(
                    opacity: open ? 1 : 0,
                    duration: _slide,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        muted ? SailText.secondary13(label) : SailText.primary13(label, maxLines: 1),
                        if (detail case final detail?)
                          SailText.secondary12(
                            detail,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                  ),
                ),
                if (actions.isNotEmpty)
                  Positioned(
                    right: 24,
                    top: 7,
                    child: IgnorePointer(
                      ignoring: !open,
                      child: AnimatedOpacity(
                        opacity: open ? 1 : 0,
                        duration: _slide,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: _actionStep - _actionSize,
                          children: actions,
                        ),
                      ),
                    ),
                  ),
                if (tone != null) ...[
                  Positioned(
                    right: 10,
                    top: 14,
                    child: AnimatedOpacity(
                      opacity: open ? 1 : 0,
                      duration: _slide,
                      child: SailTooltip(
                        message: toneMessage ?? '',
                        child: SailStatusDot(tone: tone),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 25,
                    top: 4,
                    child: AnimatedOpacity(
                      opacity: open ? 0 : 1,
                      duration: _slide,
                      child: SailStatusDot(tone: tone),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A picker of the rail on the form-field fill, so it stands out from the rail.
class _RailField extends StatelessWidget {
  final Widget child;

  const _RailField(this.child);

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return DecoratedBox(
      key: const Key('chain_rail_field'),
      decoration: BoxDecoration(
        color: theme.colors.formField,
        borderRadius: theme.chrome.radius,
      ),
      child: child,
    );
  }
}

class _RailIcon extends StatelessWidget {
  final SailSVGAsset asset;
  final double height;

  const _RailIcon(this.asset, {this.height = 32});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        width: 36,
        height: height,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: theme.colors.formField,
          border: Border.all(color: theme.colors.border),
          borderRadius: theme.chrome.radius,
        ),
        child: SailSVG.icon(asset, width: 16, height: 16),
      ),
    );
  }
}

class _RailTitle extends StatelessWidget {
  final String title;
  final bool open;

  const _RailTitle(this.title, {required this.open});

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: open ? 1 : 0,
      duration: _slide,
      child: SizedBox(
        height: 20,
        child: OverflowBox(
          alignment: Alignment.centerLeft,
          maxWidth: double.infinity,
          child: Padding(
            padding: const EdgeInsets.only(left: 9),
            child: SailText.secondary12(title),
          ),
        ),
      ),
    );
  }
}

class _RailDivider extends StatelessWidget {
  const _RailDivider();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Divider(
        height: 1,
        thickness: 1,
        color: SailTheme.of(context).colors.divider,
      ),
    );
  }
}
