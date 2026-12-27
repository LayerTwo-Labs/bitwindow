import 'dart:io';
import 'dart:math';

import 'package:bitwindow/models/proof_of_funds_report.dart';
import 'package:connectrpc/connect.dart' show Code;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' show SignMessageResponse;

class ProofOfFundsModal extends StatelessWidget {
  const ProofOfFundsModal({super.key});

  @override
  Widget build(BuildContext context) {
    return SailModal(
      constraints: const BoxConstraints(maxWidth: 760, maxHeight: 700),
      child: SailCard(
        withCloseButton: true,
        title: 'Proof of Funds',
        subtitle: 'Generate or verify cryptographically signed reports proving ownership of UTXOs',
        child: SingleChildScrollView(
          child: SizedBox(
            height: 600,
            child: InlineTabBar(
              tabs: const [
                TabItem(label: 'Generate Report', child: GenerateReportTab()),
                TabItem(label: 'Verify Report', child: VerifyReportTab()),
              ],
              initialIndex: 0,
            ),
          ),
        ),
      ),
    );
  }
}

/// What the reports show while they run and when they end.
abstract class _ReportModel extends BaseViewModel {
  final TextEditingController pathController = TextEditingController();
  bool running = false;
  String? failure;
  double progress = 0.0;
  String progressText = '';

  @override
  void dispose() {
    pathController.dispose();
    super.dispose();
  }

  void _fail(String message) {
    failure = message;
    notifyListeners();
  }

  void _progress(double value, String text) {
    progress = value;
    progressText = text;
    notifyListeners();
  }
}

/// Writes a report that signs one message with the key of each wallet coin.
class GenerateReportModel extends _ReportModel {
  final TextEditingController message = TextEditingController();
  bool _useRandomMessage = true;
  String? success;

  GenerateReportModel() {
    message.addListener(notifyListeners);
  }

  bool get useRandomMessage => _useRandomMessage;

  set useRandomMessage(bool value) {
    _useRandomMessage = value;
    notifyListeners();
  }

  @override
  void dispose() {
    message.dispose();
    super.dispose();
  }

  Future<void> selectFile() async {
    final directory = await pickDirectoryPath(dialogTitle: 'Save Proof of Funds Report');
    if (directory != null && !disposed) {
      final fileName = 'proof_of_funds_${DateTime.now().millisecondsSinceEpoch}.csv';
      pathController.text = '$directory${Platform.pathSeparator}$fileName';
      notifyListeners();
    }
  }

  Future<void> generate() async {
    final path = pathController.text;
    if (path.isEmpty) {
      _fail('Please select a file location');
      return;
    }

    final message = _useRandomMessage ? _generateRandomHex() : this.message.text;
    if (message.length > 1000) {
      _fail('Message must be 1000 characters or fewer');
      return;
    }

    running = true;
    failure = null;
    success = null;
    _progress(0.0, 'Starting proof generation...');

    try {
      await ProofOfFundsViewModel().generateProofOfFunds(path, message, onProgress: _progress);
      success = 'Proof of funds report generated successfully at $path';
    } catch (e) {
      failure = 'Error generating report: $e';
    } finally {
      running = false;
      notifyListeners();
    }
  }

  String _generateRandomHex() {
    final random = Random.secure();
    const chars = '0123456789ABCDEF';
    return List.generate(16, (index) => chars[random.nextInt(16)]).join();
  }
}

/// Checks the signatures of a report file.
class VerifyReportModel extends _ReportModel {
  VerificationResult? result;

  Future<void> selectFile() async {
    final file = await FilePicker.pickFile(
      dialogTitle: 'Select Proof of Funds Report',
      type: FileType.custom,
      allowedExtensions: ['csv'],
    );
    final path = file?.path;
    if (path != null && !disposed) {
      pathController.text = path;
      notifyListeners();
    }
  }

  Future<void> verify() async {
    if (pathController.text.isEmpty) {
      _fail('Please select a file to verify');
      return;
    }

    running = true;
    failure = null;
    result = null;
    _progress(0.0, 'Starting verification...');

    try {
      result = await ProofOfFundsViewModel().verifyProofOfFunds(pathController.text, onProgress: _progress);
    } catch (e) {
      failure = 'Error verifying report: $e';
    } finally {
      running = false;
      notifyListeners();
    }
  }
}

class GenerateReportTab extends StatelessWidget {
  const GenerateReportTab({super.key});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<GenerateReportModel>.reactive(
    viewModelBuilder: GenerateReportModel.new,
    builder: (context, model, _) => _content(context, model),
  );

  Widget _content(BuildContext context, GenerateReportModel model) {
    final theme = context.sailTheme;

    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.only(top: SailStyleValues.padding12),
        child: SailColumn(
          spacing: SailStyleValues.padding16,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SailColumn(
              spacing: SailStyleValues.padding12,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SailText.primary13('Message Configuration', bold: true),
                SailColumn(
                  spacing: SailStyleValues.padding12,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SailCheckbox(
                          value: model.useRandomMessage,
                          label: 'Use Random Message',
                          onChanged: (value) => model.useRandomMessage = value,
                        ),
                        Padding(
                          padding: const EdgeInsets.only(left: 32, top: 2),
                          child: SailText.secondary12('Generates a secure 16-character hex string for signing'),
                        ),
                      ],
                    ),
                    if (!model.useRandomMessage) ...[
                      SailTextField(
                        controller: model.message,
                        label: 'Custom Message',
                        hintText: 'Enter your message to sign with each UTXO (max 1000 chars)',
                        maxLines: 3,
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          SailText.secondary12(
                            '${model.message.text.length}/1000',
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ],
            ),
            SailColumn(
              spacing: SailStyleValues.padding12,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SailText.primary13('Output Configuration', bold: true),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: SailTextField(
                        controller: model.pathController,
                        label: 'Output File Location',
                        hintText: 'Choose where to save the proof of funds report',
                        readOnly: true,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: SailButton(
                        onPressed: model.selectFile,
                        label: 'Browse',
                        variant: ButtonVariant.secondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            if (model.running) ...[
              SailColumn(
                spacing: SailStyleValues.padding12,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SailText.primary13('Progress', bold: true),
                  SailCard(
                    child: SailColumn(
                      spacing: SailStyleValues.padding12,
                      children: [
                        ProgressBar(
                          current: model.progress,
                          goal: 1.0,
                          justPercent: true,
                        ),
                        SailText.secondary12(model.progressText),
                        SailText.secondary12('${(model.progress * 100).toStringAsFixed(1)}%'),
                      ],
                    ),
                  ),
                ],
              ),
            ],
            SizedBox(
              width: double.infinity,
              child: SailButton(
                onPressed: model.running ? null : model.generate,
                label: 'Generate Proof of Funds Report',
                loadingLabel: 'Generating Report',
                loading: model.running,
              ),
            ),
            if (model.failure != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colors.error.withValues(alpha: 0.1),
                  borderRadius: context.sailTheme.chrome.radius,
                ),
                child: Row(
                  children: [
                    SailSVG.fromAsset(SailSVGAsset.circleAlert, width: 20, color: theme.colors.error),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SailText.primary13(
                        model.failure!,
                        color: theme.colors.error,
                        overflow: TextOverflow.visible,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (model.success != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colors.success.withValues(alpha: 0.1),
                  borderRadius: context.sailTheme.chrome.radius,
                ),
                child: Row(
                  children: [
                    SailSVG.fromAsset(SailSVGAsset.circleCheck, width: 20, color: theme.colors.success),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SailText.primary13(
                        model.success!,
                        color: theme.colors.success,
                        overflow: TextOverflow.visible,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class VerifyReportTab extends StatelessWidget {
  const VerifyReportTab({super.key});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<VerifyReportModel>.reactive(
    viewModelBuilder: VerifyReportModel.new,
    builder: (context, model, _) => _content(context, model),
  );

  Widget _content(BuildContext context, VerifyReportModel model) {
    final theme = context.sailTheme;
    final formatter = GetIt.I<FormatterProvider>();

    return ListenableBuilder(
      listenable: formatter,
      builder: (context, child) => SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.only(top: SailStyleValues.padding12),
          child: SailColumn(
            spacing: SailStyleValues.padding16,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SailColumn(
                spacing: SailStyleValues.padding12,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SailText.primary13('Input Configuration', bold: true),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: SailTextField(
                          controller: model.pathController,
                          label: 'Input File',
                          hintText: 'Select CSV file to verify signatures',
                          readOnly: true,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: SailButton(
                          onPressed: model.selectFile,
                          label: 'Browse',
                          variant: ButtonVariant.secondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              if (model.running) ...[
                SailColumn(
                  spacing: SailStyleValues.padding12,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SailText.primary13('Progress', bold: true),
                    SailCard(
                      child: SailColumn(
                        spacing: SailStyleValues.padding12,
                        children: [
                          ProgressBar(
                            current: model.progress,
                            goal: 1.0,
                            justPercent: true,
                          ),
                          SailText.secondary12(model.progressText),
                          SailText.secondary12('${(model.progress * 100).toStringAsFixed(1)}%'),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
              SizedBox(
                width: double.infinity,
                child: SailButton(
                  onPressed: model.running ? null : model.verify,
                  label: 'Verify Proof of Funds Report',
                  loadingLabel: 'Verifying Signatures',
                  loading: model.running,
                ),
              ),
              if (model.failure != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colors.error.withValues(alpha: 0.1),
                    borderRadius: context.sailTheme.chrome.radius,
                  ),
                  child: Row(
                    children: [
                      SailSVG.fromAsset(SailSVGAsset.circleAlert, width: 20, color: theme.colors.error),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SailText.primary13(
                          model.failure!,
                          color: theme.colors.error,
                          overflow: TextOverflow.visible,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (model.result != null) ...[
                Builder(
                  builder: (context) {
                    final result = model.result!;
                    final isValid = result.validCount == result.totalCount;
                    final color = isValid ? theme.colors.success : theme.colors.error;

                    return SailColumn(
                      spacing: SailStyleValues.padding16,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SailText.primary15('Verification Results', bold: true),
                        SailCard(
                          child: SailColumn(
                            spacing: SailStyleValues.padding20,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  SailSVG.fromAsset(
                                    isValid ? SailSVGAsset.badgeCheck : SailSVGAsset.triangleAlert,
                                    width: 28,
                                    color: color,
                                  ),
                                  const SizedBox(width: 12),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      SailText.primary15(
                                        isValid ? 'All Signatures Valid' : 'Some Signatures Failed',
                                        bold: true,
                                        color: color,
                                      ),
                                      SailText.secondary13(
                                        '${result.validCount} of ${result.totalCount} signatures verified successfully',
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              Row(
                                children: [
                                  Expanded(
                                    child: _StatCard(
                                      label: 'Valid Signatures',
                                      value: '${result.validCount}',
                                      color: theme.colors.success,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: _StatCard(
                                      label: 'Total ${activeTicker.symbol}',
                                      value: formatter
                                          .formatBTC(result.totalBTC)
                                          .replaceAll(' ${formatter.currentUnit.symbol}', ''),
                                      color: theme.colors.primary,
                                    ),
                                  ),
                                  if (result.failedCount > 0) ...[
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: _StatCard(
                                        label: 'Failed',
                                        value: '${result.failedCount}',
                                        color: theme.colors.error,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                        if (result.details.isNotEmpty) ...[
                          SailText.primary15('Transaction Details', bold: true),
                          SailCard(
                            child: SizedBox(
                              height: 240,
                              child: SailColumn(
                                spacing: SailStyleValues.padding08,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      SailText.secondary12('Address', bold: true),
                                      const Spacer(),
                                      SailText.secondary12('Amount (${activeTicker.symbol})', bold: true),
                                      const SizedBox(width: 60),
                                      SailText.secondary12('Status', bold: true),
                                    ],
                                  ),
                                  Expanded(
                                    child: ListView.builder(
                                      itemCount: result.details.length,
                                      itemBuilder: (context, index) {
                                        final detail = result.details[index];
                                        return Padding(
                                          padding: const EdgeInsets.symmetric(vertical: 6),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                flex: 3,
                                                child: SailText.primary12(
                                                  '${detail.address.substring(0, 12)}...${detail.address.substring(detail.address.length - 6)}',
                                                ),
                                              ),
                                              Expanded(
                                                flex: 2,
                                                child: SailText.primary12(
                                                  formatter
                                                      .formatBTC(detail.amount)
                                                      .replaceAll(' ${formatter.currentUnit.symbol}', ''),
                                                  textAlign: TextAlign.right,
                                                ),
                                              ),
                                              const SizedBox(width: 12),
                                              SizedBox(
                                                width: 60,
                                                child: Row(
                                                  mainAxisAlignment: MainAxisAlignment.end,
                                                  children: [
                                                    SailSVG.fromAsset(
                                                      detail.isValid ? SailSVGAsset.circleCheck : SailSVGAsset.circleX,
                                                      width: 16,
                                                      color: detail.isValid ? theme.colors.success : theme.colors.error,
                                                    ),
                                                    const SizedBox(width: 4),
                                                    SailText.secondary12(
                                                      detail.isValid ? 'Valid' : 'Invalid',
                                                      color: detail.isValid ? theme.colors.success : theme.colors.error,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _StatCard({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: context.sailTheme.chrome.radius,
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SailText.primary20(value, bold: true, color: color),
          const SizedBox(height: 4),
          SailText.secondary12(label, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}

class ProofOfFundsViewModel extends BaseViewModel {
  final Logger log = GetIt.I.get<Logger>();
  final BitwindowRPC bitwindowd = GetIt.I.get<BitwindowRPC>();
  OrchestratorWalletRPC get orchestratorWallet => GetIt.I.get<OrchestratorRPC>().wallet;
  WalletReaderProvider get _walletReader => GetIt.I<WalletReaderProvider>();

  /// Signs [message] with the key of each wallet coin, and writes the report
  /// only when each coin signs.
  Future<void> generateProofOfFunds(
    String filename,
    String message, {
    Function(double, String)? onProgress,
  }) async {
    final walletId = _walletReader.activeWalletId;
    if (walletId == null) {
      throw ProofOfFundsException('No active wallet');
    }

    onProgress?.call(0.1, 'Retrieving wallet UTXOs...');
    final utxos = (await orchestratorWallet.listUnspent(walletId)).utxos;
    if (utxos.isEmpty) {
      throw ProofOfFundsException('The wallet has no coins to sign');
    }

    final entries = <ProofOfFundsEntry>[];
    for (int i = 0; i < utxos.length; i++) {
      final utxo = utxos[i];
      onProgress?.call(0.2 + 0.7 * (i / utxos.length), 'Signing UTXO ${i + 1} of ${utxos.length}...');

      final SignMessageResponse signed;
      try {
        signed = await bitwindowd.wallet.signMessage(walletId, message, utxo.address);
      } on WalletException catch (e) {
        throw ProofOfFundsException('Could not sign coin ${utxo.txid}:${utxo.vout} at ${utxo.address}: ${e.message}');
      }
      entries.add(
        ProofOfFundsEntry(
          txid: utxo.txid,
          vout: utxo.vout,
          address: utxo.address,
          message: message,
          signature: signed.signature,
          amountSats: utxo.amountSats.toInt(),
          publicKey: signed.publicKey,
        ),
      );
    }

    onProgress?.call(0.9, 'Writing CSV file...');
    await File(filename).writeAsString(ProofOfFundsReport.encode(entries));
    onProgress?.call(1.0, 'Complete!');
    log.i('Proof of funds: signed ${entries.length} coins to $filename');
  }

  /// Checks the signature of each coin in the report. A signature that does
  /// not match is invalid; an RPC failure stops the check.
  Future<VerificationResult> verifyProofOfFunds(
    String filename, {
    Function(double, String)? onProgress,
  }) async {
    onProgress?.call(0.1, 'Reading file...');
    final file = File(filename);
    if (!await file.exists()) {
      throw ProofOfFundsException('File does not exist: $filename');
    }

    onProgress?.call(0.2, 'Parsing CSV data...');
    final entries = ProofOfFundsReport.decode(await file.readAsString());

    int validSats = 0;
    final details = <VerificationDetail>[];
    for (int i = 0; i < entries.length; i++) {
      final entry = entries[i];
      onProgress?.call(0.2 + 0.7 * (i / entries.length), 'Verifying signature ${i + 1} of ${entries.length}...');

      final isValid = await _verifyEntry(entry);
      if (isValid) {
        validSats += entry.amountSats;
      }
      details.add(VerificationDetail(address: entry.address, amount: satoshiToBTC(entry.amountSats), isValid: isValid));
    }

    onProgress?.call(1.0, 'Verification complete!');
    final validCount = details.where((d) => d.isValid).length;
    return VerificationResult(
      totalCount: details.length,
      validCount: validCount,
      failedCount: details.length - validCount,
      totalBTC: satoshiToBTC(validSats),
      details: details,
    );
  }

  Future<bool> _verifyEntry(ProofOfFundsEntry entry) async {
    if (entry.signature.isEmpty || entry.publicKey.isEmpty) {
      return false;
    }
    try {
      return await bitwindowd.wallet.verifyMessage(
        _walletReader.activeWalletId ?? '',
        entry.message,
        entry.signature,
        entry.address,
        signerPublicKey: entry.publicKey,
      );
    } on WalletException catch (e) {
      if (e.code == Code.invalidArgument) {
        return false;
      }
      throw ProofOfFundsException('Could not check coin ${entry.txid}:${entry.vout}: ${e.message}');
    }
  }
}

class VerificationResult {
  final int totalCount;
  final int validCount;
  final int failedCount;
  final double totalBTC;
  final List<VerificationDetail> details;

  VerificationResult({
    required this.totalCount,
    required this.validCount,
    required this.failedCount,
    required this.totalBTC,
    required this.details,
  });
}

class VerificationDetail {
  final String address;
  final double amount;
  final bool isValid;

  VerificationDetail({
    required this.address,
    required this.amount,
    required this.isValid,
  });
}
