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
      constraints: const BoxConstraints(maxWidth: 800, maxHeight: 700),
      child: SailCard(
        title: 'Proof of Funds',
        subtitle: 'Generate or verify cryptographically signed reports proving ownership of UTXOs',
        child: SingleChildScrollView(
          child: SizedBox(
            height: 600,
            child: InlineTabBar(
              tabs: const [
                TabItem(
                  label: 'Generate Report',
                  icon: SailSVGAsset.iconPen,
                  child: GenerateReportTab(),
                ),
                TabItem(
                  label: 'Verify Report',
                  icon: SailSVGAsset.iconCheck,
                  child: VerifyReportTab(),
                ),
              ],
              initialIndex: 0,
            ),
          ),
        ),
      ),
    );
  }
}

class GenerateReportTab extends StatefulWidget {
  const GenerateReportTab({super.key});

  @override
  State<GenerateReportTab> createState() => _GenerateReportTabState();
}

class _GenerateReportTabState extends State<GenerateReportTab> {
  final TextEditingController _messageController = TextEditingController();
  final TextEditingController _filePathController = TextEditingController();
  bool _useRandomMessage = true;
  bool _isGenerating = false;
  String? _error;
  String? _success;
  double _progress = 0.0;
  String _progressText = '';

  @override
  void initState() {
    super.initState();
    _messageController.addListener(() {
      setState(() {
        // Update character count
      });
    });
  }

  @override
  void dispose() {
    _messageController.dispose();
    _filePathController.dispose();
    super.dispose();
  }

  Future<void> _selectFile() async {
    final directory = await pickDirectoryPath(dialogTitle: 'Save Proof of Funds Report');

    if (directory != null) {
      final fileName = 'proof_of_funds_${DateTime.now().millisecondsSinceEpoch}.csv';
      setState(() {
        _filePathController.text = '$directory${Platform.pathSeparator}$fileName';
      });
    }
  }

  Future<void> _generateReport() async {
    if (_filePathController.text.isEmpty) {
      setState(() {
        _error = 'Please select a file location';
      });
      return;
    }

    // Validate message length
    final message = _useRandomMessage ? _generateRandomHex() : _messageController.text;
    if (message.length > 1000) {
      setState(() {
        _error = 'Message must be less than 1000 characters';
      });
      return;
    }

    setState(() {
      _isGenerating = true;
      _error = null;
      _success = null;
      _progress = 0.0;
      _progressText = 'Starting proof generation...';
    });

    try {
      final viewModel = ProofOfFundsViewModel();
      await viewModel.generateProofOfFunds(
        _filePathController.text,
        message,
        onProgress: (progress, text) {
          setState(() {
            _progress = progress;
            _progressText = text;
          });
        },
      );

      setState(() {
        _success = 'Proof of funds report generated successfully at ${_filePathController.text}';
        _progress = 1.0;
        _progressText = 'Complete!';
      });
    } catch (e) {
      setState(() {
        _error = 'Error generating report: $e';
      });
    } finally {
      setState(() {
        _isGenerating = false;
      });
    }
  }

  String _generateRandomHex() {
    final random = Random.secure();
    const chars = '0123456789ABCDEF';
    return List.generate(16, (index) => chars[random.nextInt(16)]).join();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.sailTheme;

    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(SailStyleValues.padding16),
        child: SailColumn(
          spacing: SailStyleValues.padding20,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SailColumn(
              spacing: SailStyleValues.padding12,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SailText.primary15('Message Configuration', bold: true),
                SailCard(
                  child: SailColumn(
                    spacing: SailStyleValues.padding16,
                    children: [
                      Row(
                        children: [
                          SailSwitch(
                            value: _useRandomMessage,
                            onChanged: (value) {
                              setState(() {
                                _useRandomMessage = value;
                              });
                            },
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SailText.primary13('Use random message'),
                                const SizedBox(height: 4),
                                SailText.secondary12(
                                  'Generates a secure 16-character hex string for signing',
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (!_useRandomMessage) ...[
                        SailTextField(
                          controller: _messageController,
                          label: 'Custom Message',
                          hintText: 'Enter your message to sign with each UTXO (max 1000 chars)',
                          maxLines: 3,
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            SailText.secondary12(
                              '${_messageController.text.length}/1000',
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            SailColumn(
              spacing: SailStyleValues.padding12,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SailText.primary15('Output Configuration', bold: true),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: SailTextField(
                        controller: _filePathController,
                        label: 'Output File Location',
                        hintText: 'Choose where to save the proof of funds report',
                        readOnly: true,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: SailButton(
                        onPressed: _selectFile,
                        label: 'Browse',
                        icon: SailSVGAsset.iconSearch,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            if (_isGenerating) ...[
              SailColumn(
                spacing: SailStyleValues.padding12,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SailText.primary15('Progress', bold: true),
                  SailCard(
                    child: SailColumn(
                      spacing: SailStyleValues.padding12,
                      children: [
                        ProgressBar(
                          current: _progress,
                          goal: 1.0,
                          justPercent: true,
                        ),
                        SailText.secondary12(_progressText),
                        SailText.secondary12('${(_progress * 100).toStringAsFixed(1)}%'),
                      ],
                    ),
                  ),
                ],
              ),
            ],
            Center(
              child: SailButton(
                onPressed: _isGenerating ? null : _generateReport,
                label: 'Generate Proof of Funds Report',
                loadingLabel: 'Generating report',
                icon: SailSVGAsset.iconPen,
                loading: _isGenerating,
              ),
            ),
            if (_error != null) ...[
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
                        _error!,
                        color: theme.colors.error,
                        overflow: TextOverflow.visible,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (_success != null) ...[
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
                        _success!,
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

class VerifyReportTab extends StatefulWidget {
  const VerifyReportTab({super.key});

  @override
  State<VerifyReportTab> createState() => _VerifyReportTabState();
}

class _VerifyReportTabState extends State<VerifyReportTab> {
  final TextEditingController _filePathController = TextEditingController();
  bool _isVerifying = false;
  String? _error;
  VerificationResult? _result;
  double _progress = 0.0;
  String _progressText = '';

  @override
  void dispose() {
    _filePathController.dispose();
    super.dispose();
  }

  Future<void> _selectFile() async {
    final result = await FilePicker.pickFile(
      dialogTitle: 'Select Proof of Funds Report',
      type: FileType.custom,
      allowedExtensions: ['csv'],
    );

    final path = result?.path;
    if (path != null) {
      setState(() {
        _filePathController.text = path;
      });
    }
  }

  Future<void> _verifyReport() async {
    if (_filePathController.text.isEmpty) {
      setState(() {
        _error = 'Please select a file to verify';
      });
      return;
    }

    setState(() {
      _isVerifying = true;
      _error = null;
      _result = null;
      _progress = 0.0;
      _progressText = 'Starting verification...';
    });

    try {
      final viewModel = ProofOfFundsViewModel();
      final result = await viewModel.verifyProofOfFunds(
        _filePathController.text,
        onProgress: (progress, text) {
          setState(() {
            _progress = progress;
            _progressText = text;
          });
        },
      );

      setState(() {
        _result = result;
        _progress = 1.0;
        _progressText = 'Verification complete!';
      });
    } catch (e) {
      setState(() {
        _error = 'Error verifying report: $e';
      });
    } finally {
      setState(() {
        _isVerifying = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.sailTheme;
    final formatter = GetIt.I<FormatterProvider>();

    return ListenableBuilder(
      listenable: formatter,
      builder: (context, child) => SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(SailStyleValues.padding16),
          child: SailColumn(
            spacing: SailStyleValues.padding20,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SailColumn(
                spacing: SailStyleValues.padding12,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SailText.primary15('Input Configuration', bold: true),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: SailTextField(
                          controller: _filePathController,
                          label: 'Input File',
                          hintText: 'Select CSV file to verify signatures',
                          readOnly: true,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: SailButton(
                          onPressed: _selectFile,
                          label: 'Browse',
                          icon: SailSVGAsset.iconSearch,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              if (_isVerifying) ...[
                SailColumn(
                  spacing: SailStyleValues.padding12,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SailText.primary15('Progress', bold: true),
                    SailCard(
                      child: SailColumn(
                        spacing: SailStyleValues.padding12,
                        children: [
                          ProgressBar(
                            current: _progress,
                            goal: 1.0,
                            justPercent: true,
                          ),
                          SailText.secondary12(_progressText),
                          SailText.secondary12('${(_progress * 100).toStringAsFixed(1)}%'),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
              Center(
                child: SailButton(
                  onPressed: _isVerifying ? null : _verifyReport,
                  label: 'Verify Proof of Funds Report',
                  loadingLabel: 'Verifying Signatures',
                  icon: SailSVGAsset.iconCheck,
                  loading: _isVerifying,
                ),
              ),
              if (_error != null) ...[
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
                          _error!,
                          color: theme.colors.error,
                          overflow: TextOverflow.visible,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_result != null) ...[
                Builder(
                  builder: (context) {
                    final result = _result!;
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
                                      label: 'Total BTC',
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
                                      SailText.secondary12('Amount (BTC)', bold: true),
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
