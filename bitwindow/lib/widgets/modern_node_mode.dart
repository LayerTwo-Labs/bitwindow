import 'package:bitwindow/widgets/node_mode_chip.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// Opens the node mode in a panel. [dataDir] opens it on its data directory page.
Future<void> showNodeModePanel(BuildContext context, {bool dataDir = false}) => ModernColumns.show(
  context,
  id: 'node_mode',
  (context, close) => NodeModePanel(dataDirFirst: dataDir, close: close),
);

/// Picks the node mode, and the data directory that full mode reads. It stays open while a switch runs.
class NodeModePanel extends StatefulWidget {
  final bool dataDirFirst;
  final Future<void> Function() close;

  const NodeModePanel({super.key, this.dataDirFirst = false, required this.close});

  @override
  State<NodeModePanel> createState() => _NodeModePanelState();
}

class _NodeModePanelState extends State<NodeModePanel> {
  late final NodeModeSwitch _switch = NodeModeSwitch(
    onDone: widget.close,
    toFull: widget.dataDirFirst ? true : null,
  );

  @override
  void dispose() {
    _switch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ModernPanelStack(
    home: (context) => _page(_modes),
    first: widget.dataDirFirst ? (context) => _page(_dataDir) : null,
  );

  Widget _page(Widget Function(BuildContext context) page) =>
      ListenableBuilder(listenable: _switch, builder: (context, _) => page(context));

  Widget _modes(BuildContext context) => ModernPanel(
    key: const ValueKey('node_mode_panel'),
    title: 'Node Mode',
    close: widget.close,
    busy: _switch.switching,
    footer: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_switch.error case final error?) ModernFormError(error),
        ModernButton(
          _switch.action,
          loading: _switch.switching,
          onPressed: !_switch.canConfirm
              ? null
              : () async {
                  if (_switch.asksDataDir) {
                    _switch.clearError();
                    ModernPanelStack.of(context).push((context) => _page(_dataDir));
                    return;
                  }
                  await _switch.confirm();
                },
        ),
      ],
    ),
    children: [
      if (_switch.mode.lightModeAvailable)
        ModernChoiceRow(
          key: const ValueKey('node_mode_light'),
          icon: SailSVGAsset.iconNetwork,
          title: 'Light',
          subtitle: lightNodeText(_switch.mode),
          subtitleLines: 6,
          selected: !_switch.toFull,
          onTap: () async => _switch.pick(full: false),
        ),
      if (_switch.mode.localBuildsAvailable)
        ModernChoiceRow(
          key: const ValueKey('node_mode_full'),
          icon: SailSVGAsset.layers,
          title: 'Full Node',
          subtitle: fullNodeText,
          subtitleLines: 6,
          selected: _switch.toFull,
          onTap: () async => _switch.pick(full: true),
        ),
    ],
  );

  Widget _dataDir(BuildContext context) {
    final chosen = _switch.dataDir.selectedPath;
    return ModernPanel(
      key: const ValueKey('node_mode_datadir'),
      title: 'Configure Data Directory',
      close: widget.close,
      busy: _switch.switching,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_switch.dataDir.error case final error?) ModernFormError(error),
          if (_switch.error case final error?) ModernFormError(error),
          ModernButton(
            'Continue',
            loading: _switch.switching,
            onPressed: chosen == null ? null : _switch.continueWithDataDir,
          ),
        ],
      ),
      children: [
        ModernText(
          dataDirText(_switch.conf.network),
          size: 14,
          maxLines: 5,
          color: SailTheme.of(context).colors.textSecondary,
        ),
        const SizedBox(height: 8),
        ModernRow(
          icon: SailSVGAsset.folderOpen,
          title: 'Data Directory',
          subtitle: chosen ?? 'No directory selected',
          subtitleLines: 3,
          onTap: _switch.dataDir.selecting ? null : _switch.dataDir.browse,
        ),
      ],
    );
  }
}
