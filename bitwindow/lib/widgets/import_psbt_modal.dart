import 'dart:convert';
import 'dart:io';

import 'package:bitwindow/models/multisig_group.dart';
import 'package:bitwindow/models/multisig_transaction.dart';
import 'package:bitwindow/providers/multisig_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// Reads a PSBT export file, and imports it to a multisig group.
class ImportPsbtModel extends BaseViewModel {
  String? _groupId;
  String? failure;
  String? fileName;

  /// The content of the selected file.
  Map<String, dynamic>? data;
  String _txId = '';
  String _psbt = '';

  String? get groupId => _groupId;

  set groupId(String? value) {
    _groupId = value;
    failure = null;
    notifyListeners();
  }

  Future<void> pickFile() async {
    try {
      failure = null;
      notifyListeners();

      final result = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['json'],
        dialogTitle: 'Select PSBT Export File',
      );

      if (result?.path != null) {
        final file = File(result!.path!);
        final jsonString = await file.readAsString();

        try {
          final decoded = json.decode(jsonString) as Map<String, dynamic>;

          if (!decoded.containsKey('transaction_id') || !decoded.containsKey('psbt')) {
            throw Exception('Invalid PSBT export format');
          }

          final String txId = decoded['transaction_id'] ?? '';
          final String psbt = decoded['psbt'] ?? '';
          _txId = txId.trim();
          _psbt = psbt;
          data = decoded;
          fileName = result.name;
        } catch (e) {
          failure = 'Invalid JSON format: $e';
        }
      }
    } catch (e) {
      failure = 'Failed to load file: $e';
    }
    notifyListeners();
  }

  Future<bool> _isGroupChange(
    String address,
    Map<String, dynamic> output,
    String watchWallet,
    Set<String> changeDescriptors,
  ) async {
    final info = await bitcoindRpcCall('getaddressinfo', params: [address], wallet: watchWallet);
    final parentDescriptor = info['parent_desc'] as String?;
    if (parentDescriptor != null) {
      return changeDescriptors.contains(parentDescriptor);
    }

    final derivations = output['bip32_derivs'] as List<dynamic>? ?? [];
    final indexes = derivations
        .map((item) => RegExp(r'/1/(\d+)$').firstMatch(item['path'] as String)?.group(1))
        .whereType<String>()
        .map(int.parse)
        .toSet();
    for (final descriptor in changeDescriptors) {
      for (final index in indexes) {
        final addresses = await bitcoindRpcCall(
          'deriveaddresses',
          params: [
            descriptor,
            [index, index],
          ],
        );
        if ((addresses as List<dynamic>).contains(address)) {
          return true;
        }
      }
    }
    return false;
  }

  /// Imports the file to the group. Returns what it did, or null with [failure] when it fails.
  Future<String?> importPsbt() async {
    final groupId = _groupId;
    final txId = _txId;
    final psbt = _psbt;
    if (groupId == null || txId.isEmpty || psbt.isEmpty) {
      failure = 'Please select a file and choose a group';
      notifyListeners();
      return null;
    }

    failure = null;
    setBusy(true);

    try {
      final cleanPsbt = psbt.replaceAll(RegExp(r'\s'), '');

      // decodepsbt is load-bearing here, not just a format gate: its result is
      // consumed below to reconstruct the transaction record (outputs/amounts,
      // destinations, inputs, fee). The is! Map check doubles as the format gate.
      final decodedPsbt = await bitcoindRpcCall('decodepsbt', params: [cleanPsbt]);
      if (decodedPsbt is! Map) {
        throw Exception('Invalid PSBT format');
      }

      final groups = await MultisigStorage.loadGroups();
      final group = groups.firstWhere((g) => g.id == groupId, orElse: () => throw Exception('Group not found'));

      final existingTx = await TransactionStorage.getTransaction(txId);
      if (existingTx != null && existingTx.groupId != groupId) {
        throw Exception('PSBT targets a transaction in another group');
      }

      if (existingTx == null) {
        await PSBTValidator.signedKeys(cleanPsbt, group);
        final tx = decodedPsbt['tx'] as Map<String, dynamic>;
        final outputs = tx['vout'] as List<dynamic>;
        final inputs = tx['vin'] as List<dynamic>? ?? [];

        final watchWallet = group.watchWalletName ?? 'multisig_${group.id}';
        await WalletRPCManager().loadWallet(watchWallet);
        final walletDescriptors = await bitcoindRpcCall('listdescriptors', wallet: watchWallet);
        final changeDescriptors = (walletDescriptors['descriptors'] as List<dynamic>)
            .where((descriptor) => descriptor['active'] == true && descriptor['internal'] == true)
            .map((descriptor) => descriptor['desc'] as String)
            .toSet();
        final outputMetadata = decodedPsbt['outputs'] as List<dynamic>;
        var amountSats = 0;
        final destinations = <String>[];
        for (var index = 0; index < outputs.length; index++) {
          final out = outputs[index] as Map<String, dynamic>;
          final scriptPubKey = out['scriptPubKey'] as Map<String, dynamic>?;
          final address = scriptPubKey?['address'] as String?;
          if (address != null && await _isGroupChange(address, outputMetadata[index], watchWallet, changeDescriptors)) {
            continue;
          }
          amountSats += ((out['value'] as num) * 100000000).round();
          destinations.add(address ?? 'Unknown');
        }
        final destination = destinations.isEmpty ? 'Unknown' : destinations.join(', ');

        final keyPSBTs = group.keys
            .map(
              (key) => KeyPSBTStatus(
                keyId: key.xpub,
                psbt: null,
                isSigned: false,
                signedAt: null,
              ),
            )
            .toList();

        final newTx = MultisigTransaction(
          id: txId,
          groupId: groupId,
          initialPSBT: cleanPsbt,
          status: TxStatus.needsSignatures,
          type: TxType.withdrawal,
          created: DateTime.now(),
          amount: amountSats / 100000000,
          destination: destination,
          fee: (decodedPsbt['fee'] as num?)?.toDouble() ?? 0.0,
          inputs: inputs
              .map(
                (input) => UtxoInfo(
                  txid: input['txid'] ?? '',
                  vout: input['vout'] ?? 0,
                  amount: 0.0,
                  confirmations: 0,
                  address: '',
                ),
              )
              .toList(),
          keyPSBTs: keyPSBTs,
          requiredSignatures: group.m,
        );

        await TransactionStorage.saveTransaction(newTx);
      }

      final signers = await TransactionStorage.recordPSBT(txId, cleanPsbt);

      return 'PSBT imported successfully${signers.isEmpty ? ' (unsigned)' : ' (signed)'}';
    } catch (e) {
      failure = 'Failed to import PSBT: $e';
      return null;
    } finally {
      setBusy(false);
    }
  }
}

class ImportPSBTModal extends StatefulWidget {
  final List<MultisigGroup> availableGroups;
  final Function() onImportSuccess;

  const ImportPSBTModal({super.key, required this.availableGroups, required this.onImportSuccess});

  @override
  State<ImportPSBTModal> createState() => _ImportPSBTModalState();
}

class _ImportPSBTModalState extends State<ImportPSBTModal> {
  final ImportPsbtModel _model = ImportPsbtModel();

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  Future<void> _importPSBT() async {
    final done = await _model.importPsbt();
    if (done == null) {
      return;
    }
    widget.onImportSuccess();
    if (mounted) {
      showSailToast(context, done, variant: SailToastVariant.success);
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: _model, builder: (context, _) => _dialog(context));

  Widget _dialog(BuildContext context) {
    if (_model.groupId != null) {
      final selectedGroup = widget.availableGroups.firstWhere((g) => g.id == _model.groupId);
      return SailModal(
        constraints: const BoxConstraints(maxWidth: 600, maxHeight: 600),
        child: SailCard(
          withCloseButton: true,
          title: 'Import PSBT',
          subtitle: 'Import a partially signed Bitcoin transaction for ${selectedGroup.name}',
          error: _model.failure,
          child: SingleChildScrollView(
            child: SailColumn(
              mainAxisSize: MainAxisSize.min,
              spacing: SailStyleValues.padding16,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: context.sailTheme.colors.info.withValues(alpha: 0.1),
                    borderRadius: context.sailTheme.chrome.radius,
                    border: Border.all(color: context.sailTheme.colors.info.withValues(alpha: 0.3)),
                  ),
                  child: SailRow(
                    children: [
                      Expanded(
                        child: SailColumn(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: SailStyleValues.padding04,
                          children: [
                            SailText.primary13(
                              'Selected Group: ${selectedGroup.name}',
                            ),
                            SailText.secondary12(
                              '${selectedGroup.m} of ${selectedGroup.n} multisig',
                            ),
                          ],
                        ),
                      ),
                      SailButton(
                        label: 'Change',
                        onPressed: () async {
                          _model.groupId = null;
                        },
                        variant: ButtonVariant.ghost,
                        small: true,
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: _model.fileName != null
                          ? context.sailTheme.colors.success.withValues(alpha: 0.5)
                          : context.sailTheme.colors.textSecondary.withValues(alpha: 0.3),
                    ),
                    borderRadius: context.sailTheme.chrome.radius,
                    color: _model.fileName != null ? context.sailTheme.colors.success.withValues(alpha: 0.05) : null,
                  ),
                  child: SailColumn(
                    spacing: SailStyleValues.padding12,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SailRow(
                        children: [
                          SailSVG.fromAsset(
                            _model.fileName != null ? SailSVGAsset.circleCheck : SailSVGAsset.upload,
                            width: 24,
                            color: _model.fileName != null
                                ? context.sailTheme.colors.success
                                : context.sailTheme.colors.textSecondary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: SailColumn(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: SailStyleValues.padding04,
                              children: [
                                SailText.primary13(_model.fileName ?? 'No file selected'),
                                if (_model.fileName == null)
                                  SailText.secondary12('Select a JSON file containing the PSBT export')
                                else if (_model.data != null) ...[
                                  SailText.secondary12('Transaction: ${_model.data!['transaction_id']}'),
                                  SailText.secondary12(
                                    'Status: ${_model.data!['is_signed'] == true ? 'Signed' : 'Unsigned'}',
                                  ),
                                  if (_model.data!['key_owner'] != null)
                                    SailText.secondary12('Key: ${_model.data!['key_owner']}'),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                      SailButton(
                        label: _model.fileName != null ? 'Choose Different File' : 'Choose File',
                        onPressed: _model.isBusy ? null : _model.pickFile,
                        variant: _model.fileName != null ? ButtonVariant.secondary : ButtonVariant.primary,
                      ),
                    ],
                  ),
                ),
                if (_model.data != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: context.sailTheme.colors.info.withValues(alpha: 0.05),
                      borderRadius: context.sailTheme.chrome.radius,
                      border: Border.all(color: context.sailTheme.colors.info.withValues(alpha: 0.2)),
                    ),
                    child: SailColumn(
                      spacing: SailStyleValues.padding08,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SailText.primary12('Import Details:'),
                        if (_model.data!['exported_at'] != null)
                          SailText.secondary12('Exported: ${_model.data!['exported_at']}'),
                      ],
                    ),
                  ),
                ],
                SailRow(
                  mainAxisAlignment: MainAxisAlignment.end,
                  spacing: SailStyleValues.padding08,
                  children: [
                    SailButton(
                      label: 'Import',
                      onPressed: _model.isBusy || _model.data == null ? null : _importPSBT,
                      loading: _model.isBusy,
                      disabled: _model.data == null,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    return SailModal(
      constraints: const BoxConstraints(maxWidth: 600, maxHeight: 500),
      child: SailCard(
        withCloseButton: true,
        title: 'Select Multisig Group',
        subtitle: 'Choose which group this PSBT belongs to',
        error: _model.failure,
        child: SingleChildScrollView(
          child: SailColumn(
            mainAxisSize: MainAxisSize.min,
            spacing: SailStyleValues.padding16,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.availableGroups.isEmpty)
                SailText.secondary12('No multisig groups available')
              else
                ...widget.availableGroups.map(
                  (group) => SailCard(
                    shadowSize: ShadowSize.none,
                    child: SailRow(
                      children: [
                        Expanded(
                          child: SailColumn(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: SailStyleValues.padding04,
                            children: [
                              SailText.primary13(group.name),
                              SailText.secondary12(
                                '${group.m} of ${group.n} multisig',
                              ),
                              SailText.secondary12(
                                'Balance: ${group.balance.toStringAsFixed(8)} ${activeTicker.symbol}',
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: SailStyleValues.padding16),
                        SailButton(
                          label: 'Select Group',
                          onPressed: () async => _model.groupId = group.id,
                          variant: ButtonVariant.primary,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
