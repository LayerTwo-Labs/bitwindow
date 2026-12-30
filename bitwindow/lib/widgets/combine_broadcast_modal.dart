import 'dart:async';

import 'package:bitwindow/models/multisig_group.dart';
import 'package:bitwindow/models/multisig_transaction.dart';
import 'package:bitwindow/providers/multisig_provider.dart';
import 'package:bitwindow/utils/explorer_url.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// Selects a transaction with sufficient signatures, combines its PSBTs and broadcasts it.
class CombineBroadcastModel extends BaseViewModel {
  /// The only transaction that [load] gives. Null gives all that are ready.
  final String? transactionId;

  CombineBroadcastModel({this.transactionId});

  MultisigTransaction? selected;
  bool isProcessing = false;
  bool isLoading = true;
  String? failure;
  List<MultisigTransaction> transactions = [];
  List<MultisigGroup> _groups = [];

  OrchestratorMultisigLoungeRPC get _multisigLounge => GetIt.I.get<OrchestratorRPC>().multisigLounge;

  String groupName(MultisigTransaction tx) =>
      _groups.where((group) => group.id == tx.groupId).firstOrNull?.name ?? 'Unknown';

  MultisigGroup groupOf(MultisigTransaction tx) =>
      _groups.firstWhere((g) => g.id == tx.groupId, orElse: () => throw Exception('Group not found'));

  Future<void> load() async {
    isLoading = true;
    failure = null;
    notifyListeners();
    try {
      final allTransactions = await TransactionStorage.loadTransactions();
      transactions = allTransactions
          .where((tx) => tx.status == TxStatus.readyToCombine || tx.status == TxStatus.readyForBroadcast)
          .where((tx) => transactionId == null || tx.id == transactionId)
          .toList();

      _groups = await MultisigStorage.loadGroups();

      selected = transactions.firstOrNull;
    } catch (e) {
      failure = 'Failed to load transactions: $e';
    }
    isLoading = false;
    notifyListeners();
  }

  void select(MultisigTransaction tx) {
    selected = tx;
    notifyListeners();
  }

  String get actionLabel => switch (selected?.status) {
    TxStatus.readyToCombine => 'Combine & Broadcast',
    TxStatus.readyForBroadcast => 'Broadcast',
    _ => 'Process',
  };

  /// Broadcasts the selected transaction. False with [failure] when it fails.
  Future<bool> combineAndBroadcast() async {
    final tx = selected;
    if (tx == null || (tx.status != TxStatus.readyToCombine && tx.status != TxStatus.readyForBroadcast)) {
      return false;
    }

    isProcessing = true;
    notifyListeners();

    try {
      final group = groupOf(tx);

      final signedPSBTs = <String>[];
      for (final kp in tx.keyPSBTs) {
        if (kp.isSigned && kp.psbt != null) {
          signedPSBTs.add(kp.psbt!);
        }
      }
      if (signedPSBTs.isEmpty) {
        throw Exception('No signed PSBTs found');
      }
      if (tx.signatureCount < group.m) {
        throw Exception('Insufficient signatures: ${tx.signatureCount}/${group.m} required');
      }

      // The orchestrator combines, finalizes, and broadcasts — and only
      // broadcasts when the combined PSBT reaches the threshold.
      final resp = await _multisigLounge.combineAndBroadcast(
        psbts: signedPSBTs.toSet().toList(),
        group: multisigGroupToProto(group),
      );
      final txid = resp.txid;

      await TransactionStatusManager.updateTransactionStatus(
        transactionId: tx.id,
        newStatus: TxStatus.broadcasted,
        txid: txid,
        broadcastTime: DateTime.now(),
        reason: 'Transaction combined and broadcast',
      );

      await TransactionStorage.cleanupPSBTFromGroup(tx.id);

      final network = GetIt.I.get<BitcoinConfProvider>().network;
      GetIt.I.get<NotificationProvider>().add(
        title: 'Transaction Broadcast',
        content: txid,
        dialogType: DialogType.success,
        links: [NotificationLink(text: 'View Transaction', url: mempoolTxUrl(txid, network))],
      );
      isProcessing = false;
      return true;
    } catch (e) {
      failure = e.toString();
      isProcessing = false;
      return false;
    } finally {
      notifyListeners();
    }
  }
}

class CombineBroadcastModal extends StatefulWidget {
  final Function() onSuccess;

  const CombineBroadcastModal({super.key, required this.onSuccess});

  @override
  State<CombineBroadcastModal> createState() => _CombineBroadcastModalState();
}

class _CombineBroadcastModalState extends State<CombineBroadcastModal> {
  final CombineBroadcastModel _model = CombineBroadcastModel();

  @override
  void initState() {
    super.initState();
    unawaited(_model.load());
  }

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  Future<void> _processTransaction() async {
    if (!await _model.combineAndBroadcast()) {
      return;
    }
    widget.onSuccess();
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: _model, builder: (context, _) => _dialog(context));

  Widget _dialog(BuildContext context) {
    return SailModal(
      constraints: const BoxConstraints(maxWidth: 600, maxHeight: 500),
      child: SailCard(
        withCloseButton: true,
        title: 'Combine & Broadcast',
        subtitle: _model.isLoading
            ? 'Loading transactions...'
            : _model.transactions.isEmpty
            ? 'No transactions ready for processing'
            : 'Select transaction to combine PSBTs and broadcast',
        error: _model.failure,
        widgetHeaderEnd: !_model.isLoading
            ? SailTooltip(
                message: 'Refresh transactions',
                child: SailButton(variant: ButtonVariant.icon, icon: SailSVGAsset.refreshCw, onPressed: _model.load),
              )
            : null,
        child: _model.isLoading
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(48.0),
                  child: LoadingIndicator(),
                ),
              )
            : SailColumn(
                mainAxisSize: MainAxisSize.min,
                spacing: SailStyleValues.padding16,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_model.transactions.isEmpty) ...[
                    SailText.secondary13('No transactions ready for processing found.'),
                    SailText.secondary12('Complete signing for transactions before processing.'),
                  ] else if (_model.transactions.length == 1) ...[
                    _TransactionDetails(transaction: _model.selected!, group: _model.groupOf(_model.selected!)),
                  ] else ...[
                    SailText.primary13('Available Transactions (${_model.transactions.length})'),
                    SailSpacing(SailStyleValues.padding08),
                    Expanded(
                      child: ListView.builder(
                        itemCount: _model.transactions.length,
                        itemBuilder: (context, index) {
                          final tx = _model.transactions[index];
                          final group = _model.groupOf(tx);

                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: GestureDetector(
                              onTap: () => _model.select(tx),
                              child: SailCard(
                                shadowSize: ShadowSize.none,
                                child: SailRow(
                                  children: [
                                    SailRadioButton<String>(
                                      value: tx.id,
                                      groupValue: _model.selected?.id ?? '',
                                      onChanged: (String value) {
                                        if (_model.isProcessing) {
                                          return;
                                        }
                                        final tx = _model.transactions.firstWhere((t) => t.id == value);
                                        _model.select(tx);
                                      },
                                    ),
                                    Expanded(
                                      child: SailColumn(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        spacing: SailStyleValues.padding04,
                                        children: [
                                          SailText.primary13('${tx.id} (${group.name})'),
                                          SailText.secondary12(
                                            '${tx.signatureProgress(group.m)} signatures •${tx.amount.toStringAsFixed(8)} ${activeTicker.symbol}',
                                          ),
                                          SailText.secondary12('To: ${tx.destination}'),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    if (_model.selected != null)
                      _TransactionDetails(transaction: _model.selected!, group: _model.groupOf(_model.selected!)),
                  ],
                  SailRow(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      if (_model.transactions.isNotEmpty)
                        SailButton(
                          label: _model.actionLabel,
                          onPressed: _model.isProcessing || _model.selected == null ? null : _processTransaction,
                          loading: _model.isProcessing,
                          variant: ButtonVariant.primary,
                        ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}

class _TransactionDetails extends StatelessWidget {
  final MultisigTransaction transaction;
  final MultisigGroup group;

  const _TransactionDetails({
    required this.transaction,
    required this.group,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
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
          SailText.primary12('Transaction Details:'),
          SailText.secondary12('ID: ${transaction.id}'),
          SailText.secondary12('Group: ${group.name} (${group.m} of ${group.n})'),
          SailText.secondary12('Amount: ${transaction.amount.toStringAsFixed(8)} ${activeTicker.symbol}'),
          SailText.secondary12('Destination: ${transaction.destination}'),
          SailText.secondary12('Signatures: ${transaction.signatureProgress(group.m)} required'),
          SailText.secondary12('Status: ${transaction.status.displayName}'),
        ],
      ),
    );
  }
}
