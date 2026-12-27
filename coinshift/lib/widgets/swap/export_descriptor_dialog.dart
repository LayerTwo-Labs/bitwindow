import 'package:flutter/material.dart';
import 'package:sail_ui/sail_ui.dart';

/// The Bitcoin Core commands that import [export] into wallet `coinshift-offer-<i>` and send its BTC.
String swapCoreSequence(SwapDescriptorExport export) {
  final wallet = 'coinshift-offer-${export.accountIndex}';
  return [
    'bitcoin-cli createwallet $wallet false true',
    "bitcoin-cli -rpcwallet=$wallet importdescriptors '<Core Import>'",
    'bitcoin-cli -rpcwallet=$wallet getbalances',
    "bitcoin-cli -rpcwallet=$wallet sendall '[\"<your address>\"]'",
  ].join('\n');
}

/// How to import [export] into Sparrow.
String swapSparrowText(SwapDescriptorExport export) =>
    'Sparrow: import the descriptor as an output descriptor, then set the gap limit to at least '
    '${export.rangeEnd + 1}, or later payments may be missed.';

/// The payment state of a child address of an export.
String swapPaidText(int? paidSats) => paidSats == null ? 'Unpaid' : 'Paid ${formatWithThousandSpacers(paidSats)} sats';

/// Shows the descriptor of one offer account; [onSweep] (regtest) sweeps it into the BTC guest wallet.
Future<void> showExportDescriptorDialog(
  BuildContext context,
  SwapDescriptorExport export, {
  Future<String> Function()? onSweep,
}) => widgetDialog<void>(
  context: context,
  title: 'Export Descriptor',
  subtitle: 'Offer account ${export.accountIndex} (${export.network})',
  maxWidth: 760,
  child: ExportDescriptorBody(export: export, onSweep: onSweep),
);

class ExportDescriptorBody extends StatefulWidget {
  final SwapDescriptorExport export;
  final Future<String> Function()? onSweep;

  const ExportDescriptorBody({super.key, required this.export, this.onSweep});

  @override
  State<ExportDescriptorBody> createState() => _ExportDescriptorBodyState();
}

class _ExportDescriptorBodyState extends State<ExportDescriptorBody> {
  bool _shown = false;
  String? _sweep;

  Future<void> _runSweep() async {
    try {
      final txid = await widget.onSweep!();
      setState(() => _sweep = 'Swept into the BTC guest wallet: $txid');
    } catch (e) {
      setState(() => _sweep = 'Sweep failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.export;
    final theme = SailTheme.of(context);
    final sequence = swapCoreSequence(e);
    return SailColumn(
      spacing: SailStyleValues.padding12,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (e.warning.isNotEmpty) SailText.secondary13(e.warning, color: theme.colors.error),
        SailDetailGroup(
          children: [
            SailDetailLine(
              label: 'Descriptor',
              value: _shown ? e.descriptor : '•' * 24,
              monospace: true,
              wrap: true,
              trailing: SailButton(
                label: _shown ? 'Hide' : 'Show',
                small: true,
                variant: ButtonVariant.outline,
                onPressed: () async => setState(() => _shown = !_shown),
              ),
            ),
            SailDetailLine(label: 'Core Import', value: _shown ? e.coreImport : '•' * 24, monospace: true, wrap: true),
            SailDetailLine(label: 'Range', value: '[${e.rangeStart}, ${e.rangeEnd}]', monospace: true),
            SailDetailLine(label: 'Timestamp', value: '${e.timestamp}', monospace: true),
            for (final a in e.addresses)
              SailDetailLine(
                label: 'Child ${a.child}',
                value: '${a.address}  ${swapPaidText(a.paidSats)}',
                monospace: true,
                copyable: true,
              ),
          ],
        ),
        SailText.primary13('Bitcoin Core', bold: true),
        SailText.secondary13(sequence, monospace: true),
        SailText.secondary13(swapSparrowText(e)),
        if (widget.onSweep != null)
          Align(
            alignment: Alignment.centerLeft,
            child: SailButton(label: 'Sweep Into BTC Guest Wallet', onPressed: _runSweep),
          ),
        if (_sweep != null) SailText.secondary13(_sweep!),
      ],
    );
  }
}
