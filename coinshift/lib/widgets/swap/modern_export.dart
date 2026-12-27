import 'package:coinshift/pages/tabs/sell_ecx_page.dart';
import 'package:coinshift/widgets/swap/export_descriptor_dialog.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// Reads the descriptor of the offer [id], and shows it with the commands that import it.
class ExportPanel extends StatefulWidget {
  final SellEcxViewModel model;
  final String id;
  final Future<void> Function() close;

  const ExportPanel({super.key, required this.model, required this.id, required this.close});

  @override
  State<ExportPanel> createState() => _ExportPanelState();
}

class _ExportPanelState extends State<ExportPanel> {
  SwapDescriptorExport? _export;
  bool _loading = true;
  bool _shown = false;
  String? _sweep;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    final export = await widget.model.exportDescriptor(widget.id);
    if (mounted) {
      setState(() {
        _export = export;
        _loading = false;
      });
    }
  }

  Future<void> _runSweep(Future<String> Function() sweep) async {
    String result;
    try {
      result = 'Swept into the BTC guest wallet: ${await sweep()}';
    } catch (e) {
      result = 'Sweep failed: $e';
    }
    if (mounted) {
      setState(() => _sweep = result);
    }
  }

  Widget _secret(BuildContext context, String label, String value) => ModernLabelled(
    label: label,
    child: SailTappable(
      onTap: _shown ? () => copyValue(context, label, value) : null,
      child: ModernText(_shown ? value : '•' * 24, size: 14, maxLines: 40),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final export = _export;
    if (export == null) {
      return ModernPanel(
        title: 'Export Descriptor',
        close: widget.close,
        children: [
          if (_loading)
            const ModernSkeletonRows(description: 'Loading the descriptor')
          else
            ModernFormError(widget.model.actionError ?? 'No descriptor'),
        ],
      );
    }
    final sweep = widget.model.sweepOf(widget.id, export);
    final commands = swapCoreSequence(export);
    return ModernPanel(
      title: 'Export Descriptor',
      close: widget.close,
      footer: sweep == null
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_sweep case final result?) ModernNote(result),
                ModernTaskButton('Sweep Into BTC Guest Wallet', onPressed: () => _runSweep(sweep)),
              ],
            ),
      children: [
        if (export.warning.isNotEmpty) ModernFormError(export.warning),
        ModernFields(
          children: [
            _secret(context, 'Descriptor', export.descriptor),
            _secret(context, 'Core Import', export.coreImport),
          ],
        ),
        const SizedBox(height: 12),
        ModernButton(
          _shown ? 'Hide' : 'Show',
          secondary: true,
          onPressed: () async => setState(() => _shown = !_shown),
        ),
        const SizedBox(height: 12),
        ModernSumRow('Offer Account', '${export.accountIndex} (${export.network})'),
        ModernSumRow('Range', '[${export.rangeStart}, ${export.rangeEnd}]'),
        ModernSumRow('Timestamp', '${export.timestamp}'),
        if (export.addresses.isNotEmpty) const ModernGroupTitle('Addresses'),
        for (final child in export.addresses)
          ModernValueRow(
            'Child ${child.child}',
            '${child.address}\n${swapPaidText(child.paidSats)}',
            onTap: () => copyValue(context, 'Address', child.address),
          ),
        const ModernGroupTitle('Bitcoin Core'),
        SailTappable(
          onTap: () => copyValue(context, 'Commands', commands),
          child: ModernText(commands, size: 14, maxLines: 12),
        ),
        const SizedBox(height: 12),
        ModernNote(swapSparrowText(export)),
      ],
    );
  }
}
