import 'dart:math';

import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/widgets/proof_of_funds_modal.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// Opens the proof of funds panel.
Future<void> showProofOfFunds(BuildContext context) => ModernColumns.show(
  context,
  id: 'proof_of_funds',
  phonePage: true,
  (context, close) => ProofOfFundsPanel(close: close),
);

/// Writes a report that proves the coins of the wallet, or verifies one.
class ProofOfFundsPanel extends StatefulWidget {
  final Future<void> Function() close;

  const ProofOfFundsPanel({super.key, required this.close});

  @override
  State<ProofOfFundsPanel> createState() => _ProofOfFundsPanelState();
}

class _ProofOfFundsPanelState extends State<ProofOfFundsPanel> {
  final GenerateReportModel _generate = GenerateReportModel();
  final VerifyReportModel _verify = VerifyReportModel();
  int _tab = 0;

  @override
  void dispose() {
    _generate.dispose();
    _verify.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_generate, _verify]),
    builder: (context, _) => ModernPanel(
      key: const ValueKey('proof_of_funds_panel'),
      title: 'Proof of Funds',
      close: widget.close,
      footer: _tab == 0
          ? _footer(_generate.failure, 'Generate Report', _generate.running, _generate.generate)
          : _footer(_verify.failure, 'Verify Report', _verify.running, _verify.verify),
      children: [
        ModernPillTabs(
          labels: const ['Generate', 'Verify'],
          selected: _tab,
          onChanged: (tab) => setState(() => _tab = tab),
        ),
        const SizedBox(height: 8),
        if (_tab == 0) ..._generateForm(context) else ..._verifyForm(context),
      ],
    ),
  );

  Widget _footer(String? failure, String label, bool running, Future<void> Function() run) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (failure != null) ModernFormError(failure),
      ModernButton(label, loading: running, onPressed: running ? null : run),
    ],
  );

  List<Widget> _generateForm(BuildContext context) => [
    ModernSwitchRow(
      key: const ValueKey('proof_random'),
      title: 'Random Message',
      subtitle: 'A new 16-character text',
      value: _generate.useRandomMessage,
      onChanged: (value) => _generate.useRandomMessage = value,
    ),
    const SizedBox(height: 12),
    if (!_generate.useRandomMessage) ...[
      ModernField(
        key: const ValueKey('proof_message'),
        controller: _generate.message,
        label: 'Message',
        lines: 3,
        detail: '${_generate.message.text.length}/1000',
      ),
      const SizedBox(height: 12),
    ],
    _FileField(label: 'Save To', controller: _generate.pathController, onTap: _generate.selectFile),
    if (_generate.running) _Progress(_generate.progress, _generate.progressText),
    if (_generate.success case final success?)
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: ModernFactRow(
          icon: SailSVGAsset.check,
          title: 'Report Saved',
          detail: ModernText(success, size: 14, maxLines: 6, color: SailTheme.of(context).colors.textSecondary),
        ),
      ),
  ];

  List<Widget> _verifyForm(BuildContext context) => [
    _FileField(label: 'Report', controller: _verify.pathController, onTap: _verify.selectFile),
    if (_verify.running) _Progress(_verify.progress, _verify.progressText),
    if (_verify.result case final result?) ..._result(context, result),
  ];

  List<Widget> _result(BuildContext context, VerificationResult result) {
    final formatter = GetIt.I.get<FormatterProvider>();
    final coinHeight = _coinPadding + MediaQuery.textScalerOf(context).scale(_coinLines);
    final valid = result.validCount == result.totalCount;
    return [
      const SizedBox(height: 8),
      ModernFactRow(
        icon: valid ? SailSVGAsset.check : SailSVGAsset.triangleAlert,
        title: valid ? 'All Signatures Valid' : 'Some Signatures Failed',
        subtitle: '${result.validCount} of ${result.totalCount} signatures verified',
      ),
      if (result.failedCount > 0) ModernValueRow('Failed', '${result.failedCount}'),
      ModernValueRow('Total', formatter.formatBTC(result.totalBTC)),
      if (result.details.isNotEmpty) ...[
        const ModernGroupTitle('Transaction Details'),
        // A report can hold many coins, so the list builds only the rows on screen.
        SizedBox(
          height: min(result.details.length, 5) * coinHeight,
          child: ListView.builder(
            itemExtent: coinHeight,
            itemCount: result.details.length,
            itemBuilder: (context, index) {
              final coin = result.details[index];
              return ModernFactRow(
                icon: coin.isValid ? SailSVGAsset.check : SailSVGAsset.x,
                title: middleEllipsis(coin.address, keep: 6),
                subtitle: coin.isValid ? 'Valid' : 'Invalid',
                subtitleLines: 1,
                trailing: ModernText(formatter.formatBTC(coin.amount)),
              );
            },
          ),
        ),
      ],
    ];
  }

  /// The vertical padding of a row, and the room of its two lines at a text scale of 1.
  static const double _coinPadding = 20;
  static const double _coinLines = 44;
}

/// A box with the path of a file. A tap selects the file.
class _FileField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final Future<void> Function() onTap;

  const _FileField({required this.label, required this.controller, required this.onTap});

  @override
  Widget build(BuildContext context) => SailTappable(
    key: ValueKey('proof_file_$label'),
    onTap: () => tryOrToast(context, 'Could not select a file', onTap),
    child: IgnorePointer(
      child: ExcludeFocus(
        child: ModernField(
          controller: controller,
          label: label,
          hint: 'Choose a file',
          readOnly: true,
          trailing: SailSVG.fromAsset(
            SailSVGAsset.folderOpen,
            width: 18,
            height: 18,
            color: SailTheme.of(context).colors.text,
          ),
        ),
      ),
    ),
  );
}

class _Progress extends StatelessWidget {
  final double progress;
  final String text;

  const _Progress(this.progress, this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        ProgressBar(current: progress, goal: 1, justPercent: true),
        ModernText(text, size: 14, color: SailTheme.of(context).colors.textSecondary),
      ],
    ),
  );
}
