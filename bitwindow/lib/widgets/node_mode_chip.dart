import 'dart:async';
import 'dart:math';

import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/widgets/modern_node_mode.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

/// The node mode chip in the status bar. A click opens the node mode popover
/// above it.
class NodeModeChip extends StatefulWidget {
  const NodeModeChip({super.key});

  static final SailPopoverController _controller = SailPopoverController();
  static bool _openOnDataDir = false;
  static int _mounted = 0;

  /// True while the popover saves a directory or switches the mode. A click
  /// outside must not drop that work.
  static final ValueNotifier<bool> _busy = ValueNotifier(false);

  /// Opens the popover, or a panel while no chip is on screen. [dataDir] opens it on its data directory page.
  static void open({bool dataDir = false}) {
    if (_mounted == 0) {
      if (GetIt.I.get<AppRouter>().navigatorKey.currentContext case final context? when !context.sailTheme.isClassic) {
        unawaited(showNodeModePanel(context, dataDir: dataDir));
        return;
      }
    }
    _openOnDataDir = dataDir;
    _controller.show();
  }

  @override
  State<NodeModeChip> createState() => _NodeModeChipState();
}

class _NodeModeChipState extends State<NodeModeChip> {
  NodeModeProvider get _nodeMode => GetIt.I.get<NodeModeProvider>();

  @override
  void initState() {
    super.initState();
    NodeModeChip._mounted++;
    _nodeMode.addListener(_onChange);
    // A rebuild on open hands the popover the page [NodeModeChip.open] asked for.
    NodeModeChip._controller.addListener(_onPopover);
    NodeModeChip._busy.addListener(_onChange);
  }

  @override
  void dispose() {
    NodeModeChip._mounted--;
    _nodeMode.removeListener(_onChange);
    NodeModeChip._controller.removeListener(_onPopover);
    NodeModeChip._busy.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (mounted) {
      setState(() {});
    }
  }

  static const double _popoverWidth = 400;
  static const double _windowMargin = 8;

  double _width = _popoverWidth;
  double _shift = 0;

  void _onPopover() {
    if (!NodeModeChip._controller.isOpen) {
      NodeModeChip._openOnDataDir = false;
    } else {
      _fitToWindow();
    }
    _onChange();
  }

  // The popover ends at the chip's right edge. A narrow window shrinks it and
  // moves it right, so it stays inside both edges.
  void _fitToWindow() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) {
      return;
    }
    final window = MediaQuery.sizeOf(context).width;
    final chipRight = box.localToGlobal(Offset(box.size.width, 0)).dx;
    _width = min(_popoverWidth, window - 2 * _windowMargin);
    _shift = max(0, _windowMargin - (chipRight - _width));
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    // The popover's own trigger toggles it, so the whole widget ignores taps while busy.
    return IgnorePointer(
      ignoring: NodeModeChip._busy.value,
      child: SailPopover(
        controller: NodeModeChip._controller,
        side: SailPopoverSide.top,
        alignment: SailPopoverAlignment.end,
        offset: 8,
        barrierDismissible: !NodeModeChip._busy.value,
        borderRadius: theme.chrome.radiusLarge,
        crossOffset: _shift,
        popover: NodeModePopover(
          key: ValueKey(NodeModeChip._openOnDataDir),
          width: _width,
          dataDirFirst: NodeModeChip._openOnDataDir,
          onDone: NodeModeChip._controller.hide,
        ),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: theme.colors.chip,
              borderRadius: theme.chrome.radiusSmall,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SailText.primary12(_nodeMode.isFull ? 'Full Node' : 'Light'),
                const SizedBox(width: 4),
                SailSVG.fromAsset(SailSVGAsset.chevronUp, color: theme.colors.text, width: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the node mode popover on its data directory page while full mode has
/// no data directory. It checks again each time the mode or the config changes.
class FullModeDataDirWatch {
  final NodeModeProvider _mode;
  final BitcoinConfProvider _conf;
  final VoidCallback _open;
  bool _asked = false;

  FullModeDataDirWatch({NodeModeProvider? mode, BitcoinConfProvider? conf, VoidCallback? open})
    : _mode = mode ?? GetIt.I.get<NodeModeProvider>(),
      _conf = conf ?? GetIt.I.get<BitcoinConfProvider>(),
      _open = open ?? (() => NodeModeChip.open(dataDir: true));

  void start() {
    _mode.addListener(_check);
    _conf.addListener(_check);
    _check();
  }

  void dispose() {
    _mode.removeListener(_check);
    _conf.removeListener(_check);
  }

  void _check() {
    if (!_mode.isFull || !fullModeNeedsDataDir(_conf)) {
      _asked = false;
      return;
    }
    if (_asked) {
      return;
    }
    _asked = true;
    _open();
  }
}

const fullNodeText =
    'Runs Bitcoin Core, the enforcer, and sidechain daemons on this machine. '
    'Bitcoin sync takes hours and hundreds of gigabytes of disk.';

String lightNodeText(NodeModeProvider mode) => mode.remoteEnforcerAvailable && mode.localBuildsAvailable
    ? 'Runs sidechain daemons on this machine with a remote enforcer. '
          'Your Bitcoin wallet uses Electrum. No Bitcoin Core download.'
    : 'Your Bitcoin wallet uses Electrum. No Bitcoin Core download.';

String dataDirText(BitcoinNetwork network) =>
    '${network.toDisplayName()} requires a data directory to store blockchain data.\n'
    'This will require significant disk space ($mainnetDiskSpace for mainnet).';

/// Switches the node mode, and saves the data directory that full mode reads.
class NodeModeSwitch extends ChangeNotifier {
  final VoidCallback onDone;
  final DataDirSelection dataDir = DataDirSelection();
  bool _toFull;
  bool _switching = false;
  bool _disposed = false;
  String? error;

  NodeModeSwitch({required this.onDone, bool? toFull}) : _toFull = toFull ?? GetIt.I.get<NodeModeProvider>().isFull {
    dataDir.addListener(notifyListeners);
  }

  NodeModeProvider get mode => GetIt.I.get<NodeModeProvider>();
  BitcoinConfProvider get conf => GetIt.I.get<BitcoinConfProvider>();
  bool get toFull => _toFull;
  bool get switching => _switching;

  /// Full mode has no data directory, so the user must select one first.
  bool get asksDataDir => _toFull && fullModeNeedsDataDir(conf);

  /// The mode of now is not a change.
  bool get canConfirm => asksDataDir || !(_toFull ? mode.isFull : mode.isLight);

  String get action => !_toFull
      ? 'Switch to Light Mode'
      : asksDataDir
      ? 'Confirm Node Mode'
      : 'Switch to Full Node';

  void pick({required bool full}) {
    _toFull = full;
    clearError();
  }

  void clearError() {
    error = null;
    _notify();
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<void> confirm() async {
    // A Bitcoin Core wallet reads its balance from the local node, and light
    // mode stops that node.
    if (!_toFull && !(GetIt.I.get<WalletReaderProvider>().activeWallet?.isElectrum ?? true)) {
      error =
          'Your active wallet is served by Bitcoin Core, which light mode stops. '
          'Switch to an Electrum wallet first.';
      _notify();
      return;
    }
    await _run(_select);
  }

  /// Saves the data directory, then switches.
  Future<void> continueWithDataDir() => _run(() async {
    if (await dataDir.save(conf.network)) {
      await _select();
    }
  });

  Future<void> _run(Future<void> Function() action) async {
    _setSwitching(true);
    try {
      await action();
    } finally {
      _setSwitching(false);
    }
  }

  Future<void> _select() async {
    clearError();
    try {
      await mode.select(_toFull ? wmpb.NodeMode.NODE_MODE_FULL : wmpb.NodeMode.NODE_MODE_LIGHT);
    } catch (e) {
      error = '$e';
      _notify();
      return;
    }
    NodeModeChip._busy.value = false;
    onDone();
  }

  void _setSwitching(bool switching) {
    NodeModeChip._busy.value = switching;
    _switching = switching;
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    dataDir.removeListener(notifyListeners);
    dataDir.dispose();
    super.dispose();
  }
}

/// Picks the node mode, and the data directory full mode needs first.
class NodeModePopover extends StatefulWidget {
  /// Opens on the data directory page, for a full mode install with none.
  final bool dataDirFirst;
  final VoidCallback onDone;
  final double width;

  const NodeModePopover({super.key, required this.onDone, this.dataDirFirst = false, this.width = 400});

  @override
  State<NodeModePopover> createState() => _NodeModePopoverState();
}

class _NodeModePopoverState extends State<NodeModePopover> {
  late final NodeModeSwitch _switch = NodeModeSwitch(
    onDone: () => widget.onDone(),
    toFull: widget.dataDirFirst ? true : null,
  )..addListener(() => setState(() {}));
  late bool _onDataDirPage = widget.dataDirFirst;

  @override
  void dispose() {
    _switch.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    if (_switch.asksDataDir) {
      _switch.clearError();
      setState(() => _onDataDirPage = true);
      return;
    }
    await _switch.confirm();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.width,
      child: Padding(
        padding: const EdgeInsets.all(SailStyleValues.padding16),
        child: _onDataDirPage ? _dataDirPage(context) : _modePage(context),
      ),
    );
  }

  Widget _modePage(BuildContext context) {
    final theme = SailTheme.of(context);
    return SailColumn(
      spacing: SailStyleValues.padding12,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SailText.primary15('Node Mode', bold: true),
        if (_switch.mode.lightModeAvailable)
          NodeModeCard(
            label: 'Light',
            description: lightNodeText(_switch.mode),
            selected: !_switch.toFull,
            onTap: () => _switch.pick(full: false),
          ),
        if (_switch.mode.localBuildsAvailable)
          NodeModeCard(
            label: 'Full Node',
            description: fullNodeText,
            selected: _switch.toFull,
            onTap: () => _switch.pick(full: true),
          ),
        if (_switch.error case final error?) SailText.secondary12(error, color: theme.colors.error),
        _NodeModePrimary(
          button: SailButton(
            label: _switch.action,
            loading: _switch.switching,
            disabled: !_switch.canConfirm,
            onPressed: _confirm,
          ),
        ),
      ],
    );
  }

  Widget _dataDirPage(BuildContext context) {
    final theme = SailTheme.of(context);
    final chosen = _switch.dataDir.selectedPath;
    return SailColumn(
      spacing: SailStyleValues.padding12,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            SailIconBoxButton(
              icon: SailSVGAsset.chevronLeft,
              tooltip: 'Back',
              onPressed: _switch.switching ? null : () async => setState(() => _onDataDirPage = false),
            ),
            const SizedBox(width: 8),
            Expanded(child: SailText.primary15('Configure Data Directory', bold: true)),
          ],
        ),
        SailText.secondary13(dataDirText(_switch.conf.network)),
        DataDirField(
          path: chosen,
          browse: SailButton(
            label: 'Browse',
            variant: ButtonVariant.ghost,
            small: true,
            loading: _switch.dataDir.selecting,
            disabled: _switch.switching,
            onPressed: _switch.dataDir.browse,
          ),
        ),
        if (_switch.dataDir.error case final error?) SailText.secondary12(error, color: theme.colors.error),
        if (_switch.error case final error?) SailText.secondary12(error, color: theme.colors.error),
        _NodeModePrimary(
          button: SailButton(
            label: 'Continue',
            loading: _switch.switching,
            disabled: chosen == null,
            onPressed: _switch.continueWithDataDir,
          ),
        ),
      ],
    );
  }
}

/// The one button of a page, full width.
class _NodeModePrimary extends StatelessWidget {
  final SailButton button;

  const _NodeModePrimary({required this.button});

  @override
  Widget build(BuildContext context) {
    return SizedBox(width: double.infinity, child: button);
  }
}

class NodeModeCard extends StatelessWidget {
  final String label;
  final String description;
  final bool selected;
  final VoidCallback onTap;

  const NodeModeCard({
    super.key,
    required this.label,
    required this.description,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: theme.colors.formField,
          border: Border.all(color: selected ? theme.colors.primary : theme.colors.border),
          borderRadius: theme.chrome.radius,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                _RadioDot(selected: selected),
                const SizedBox(width: 8),
                Flexible(child: SailText.primary15(label, bold: true)),
              ],
            ),
            const SizedBox(height: 4),
            SailText.secondary13(description),
          ],
        ),
      ),
    );
  }
}

class _RadioDot extends StatelessWidget {
  final bool selected;

  const _RadioDot({required this.selected});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? theme.colors.primary : null,
        border: selected ? null : Border.all(color: theme.colors.border, width: 1.5),
      ),
    );
  }
}

/// A chosen data directory in a 40 px field, with [browse] at its right end.
class DataDirField extends StatelessWidget {
  final String? path;
  final Widget? browse;

  const DataDirField({super.key, required this.path, this.browse});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 40),
      padding: EdgeInsets.only(left: 16, right: browse == null ? 16 : 4),
      decoration: BoxDecoration(color: theme.colors.formField, borderRadius: theme.chrome.radius),
      child: Row(
        children: [
          Expanded(
            child: SailText.primary13(path ?? 'No directory selected'),
          ),
          if (browse != null) ...[const SizedBox(width: 8), browse!],
        ],
      ),
    );
  }
}
