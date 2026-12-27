import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/widgets/node_mode_chip.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/pages/router.gr.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

class SettingsNodeMode extends StatefulWidget {
  const SettingsNodeMode({super.key});

  @override
  State<SettingsNodeMode> createState() => _SettingsNodeModeState();
}

class _SettingsNodeModeState extends State<SettingsNodeMode> {
  NodeModeProvider get _nodeMode => GetIt.I.get<NodeModeProvider>();
  bool _switching = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nodeMode.addListener(setstate);
  }

  @override
  void dispose() {
    _nodeMode.removeListener(setstate);
    super.dispose();
  }

  void setstate() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _switchTo(wmpb.NodeMode next) async {
    // A Bitcoin Core wallet reads its balance from the local node. Light mode
    // stops that node, so the wallet would go dark with no way to spend.
    if (next == wmpb.NodeMode.NODE_MODE_LIGHT && _activeWalletNeedsCore) {
      setState(() {
        _error =
            'Your active wallet is served by Bitcoin Core, which light mode stops. '
            'Switch to an Electrum wallet first.';
      });
      return;
    }

    // The router stays valid if the user leaves this page.
    final router = context.router;

    final confirmed = await _confirm(next);
    if (!confirmed) {
      return;
    }

    setState(() {
      _switching = true;
      _error = null;
    });
    try {
      if (next == wmpb.NodeMode.NODE_MODE_FULL) {
        final conf = GetIt.I.get<BitcoinConfProvider>();
        await conf.loadConfig();
        if (fullModeNeedsDataDir(conf)) {
          final selected = mounted
              ? await showDataDirDialog(context, conf.network)
              : await router.push<bool>(DataDirSetupRoute(network: conf.network));
          await conf.loadConfig();
          if (selected != true || !conf.hasDataDirFor(conf.network)) {
            return;
          }
        }
      }
      await _nodeMode.select(next);
    } catch (e) {
      _showError('$e');
    } finally {
      if (mounted) {
        setState(() => _switching = false);
      }
    }
  }

  void _showError(String message) {
    if (!mounted) {
      return;
    }
    setState(() => _error = message);
  }

  /// True when the active wallet reads its chain from the local node.
  bool get _activeWalletNeedsCore {
    final active = GetIt.I.get<WalletReaderProvider>().activeWallet;
    return active != null && !active.isElectrum;
  }

  Future<bool> _confirm(wmpb.NodeMode next) async {
    final toFull = next == wmpb.NodeMode.NODE_MODE_FULL;
    final title = toFull ? 'Switch to Full Node' : 'Switch to Light Mode';
    final text = toFull
        ? 'BitWindow downloads Bitcoin Core and the enforcer, then syncs the chain. '
              'That takes hours and hundreds of gigabytes. You can leave this page while it runs.'
        : _nodeMode.remoteEnforcerAvailable
        ? 'BitWindow stops Bitcoin Core and the local enforcer. Local sidechains use the remote enforcer. '
              'Your Bitcoin wallet uses Electrum. Your chain data stays on disk.'
        : 'BitWindow stops Bitcoin Core and the local enforcer. '
              'Your Bitcoin wallet uses Electrum. Your chain data stays on disk.';
    const keeps = 'No wallet and no key is deleted.';
    const action = 'Switch';
    if (!context.sailTheme.isClassic) {
      return confirmInPanel(
        context,
        title: title,
        text: text,
        action: action,
        children: const [ModernText(keeps, maxLines: 2)],
      );
    }
    return await widgetDialog<bool>(
          context: context,
          title: title,
          child: Builder(
            builder: (ctx) => SailColumn(
              spacing: SailStyleValues.padding16,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SailText.secondary13(text),
                SailText.secondary13(keeps),
                SizedBox(
                  width: double.infinity,
                  child: SailButton(label: action, onPressed: () async => Navigator.of(ctx).pop(true)),
                ),
              ],
            ),
          ),
        ) ??
        false;
  }

  @override
  Widget build(BuildContext context) {
    final isFull = _nodeMode.isFull;

    return SailColumn(
      spacing: SailStyleValues.padding16,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SailSettingsGroup(
          title: 'Node Mode',
          description: _nodeMode.remoteEnforcerAvailable
              ? 'Both modes run local sidechains. Light mode uses a remote enforcer and an Electrum Bitcoin wallet.'
              : 'Light mode uses an Electrum Bitcoin wallet.',
          children: [
            SailSettingsSwitch(
              label: 'Full Node',
              description: 'Runs Bitcoin Core and the enforcer locally. Uses $mainnetDiskSpace of disk.',
              value: isFull,
              // The row below says light mode is unavailable here, so the
              // toggle must not offer a switch the backend refuses.
              enabled: _nodeMode.lightModeAvailable && (_nodeMode.localBuildsAvailable || isFull) && !_switching,
              onChanged: (on) => _switchTo(on ? wmpb.NodeMode.NODE_MODE_FULL : wmpb.NodeMode.NODE_MODE_LIGHT),
            ),
            if (!_nodeMode.lightModeAvailable)
              SailSettingsRow(
                label: 'Light Mode Is Unavailable Here',
                description: 'This network has no remote enforcer or Bitcoin wallet server, so it uses full mode.',
              ),
            if (!_nodeMode.localBuildsAvailable)
              SailSettingsRow(
                label: 'Full Node Is Unavailable Here',
                description: noLocalBuildsLine,
              ),
            if (_error != null)
              SailSettingsRow(
                label: 'Could not switch',
                description: _error,
                descriptionColor: SailTheme.of(context).colors.error,
              ),
          ],
        ),
      ],
    );
  }
}

const _dataDirTitle = 'Configure Data Directory';

/// Asks for the data directory of [network]: in a dialog in Classic, in a panel in Modern. True once it is saved.
Future<bool?> showDataDirDialog(BuildContext context, BitcoinNetwork network) => context.sailTheme.isClassic
    ? widgetDialog<bool>(
        context: context,
        title: _dataDirTitle,
        maxWidth: 440,
        child: DataDirDialogBody(network: network),
      )
    : askInPanel<bool>(context, (context, done) => DataDirDialogBody(network: network, done: done));

/// The body of [showDataDirDialog]: the field, Browse, and Continue.
class DataDirDialogBody extends StatefulWidget {
  final BitcoinNetwork network;

  /// Closes the Modern panel with the answer. Null in the Classic dialog.
  final ModernAnswer<bool>? done;

  const DataDirDialogBody({super.key, required this.network, this.done});

  @override
  State<DataDirDialogBody> createState() => _DataDirDialogBodyState();
}

class _DataDirDialogBodyState extends State<DataDirDialogBody> {
  final DataDirSelection _selection = DataDirSelection();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _selection.addListener(_onChange);
  }

  @override
  void dispose() {
    _selection.removeListener(_onChange);
    _selection.dispose();
    super.dispose();
  }

  void _onChange() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _continue() async {
    setState(() => _saving = true);
    final saved = await _selection.save(widget.network);
    if (!mounted) {
      return;
    }
    setState(() => _saving = false);
    if (saved) {
      if (widget.done case final done?) {
        await done(true);
      } else {
        Navigator.of(context).pop(true);
      }
    }
  }

  Widget _panel(BuildContext context, ModernAnswer<bool> done, String text) => ModernPanel(
    key: const ValueKey('data_dir_panel'),
    title: _dataDirTitle,
    close: done,
    busy: _saving,
    footer: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_selection.error case final error?) ModernFormError(error),
        ModernButton('Continue', loading: _saving, onPressed: _continue),
      ],
    ),
    children: [
      ModernText(text, maxLines: 8),
      const SizedBox(height: 12),
      ModernRow(
        key: const ValueKey('data_dir_browse'),
        icon: SailSVGAsset.folderOpen,
        title: 'Browse',
        subtitle: _selection.selectedPath ?? 'No directory selected',
        subtitleLines: 4,
        onTap: _selection.selecting ? null : _selection.browse,
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final text =
        '${widget.network.toDisplayName()} requires a data directory to store blockchain data.\n'
        'This will require significant disk space ($mainnetDiskSpace for mainnet).';
    if (widget.done case final done?) {
      return _panel(context, done, text);
    }
    return SailColumn(
      spacing: SailStyleValues.padding16,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SailText.secondary13(text),
        SailColumn(
          spacing: SailStyleValues.padding12,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: DataDirField(path: _selection.selectedPath)),
                const SizedBox(width: 8),
                SailButton(
                  label: 'Browse',
                  variant: ButtonVariant.secondary,
                  loading: _selection.selecting,
                  disabled: _saving,
                  onPressed: _selection.browse,
                ),
              ],
            ),
            if (_selection.error != null) SailText.secondary12(_selection.error!, color: theme.colors.error),
          ],
        ),
        SailButton(
          label: 'Continue',
          loading: _saving,
          onPressed: _continue,
        ),
      ],
    );
  }
}
