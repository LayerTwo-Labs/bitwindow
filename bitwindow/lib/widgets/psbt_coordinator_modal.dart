import 'dart:convert';

import 'package:bitwindow/models/multisig_group.dart';
import 'package:bitwindow/models/multisig_transaction.dart';
import 'package:bitwindow/providers/multisig_provider.dart';
import 'package:crypto/crypto.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/multisiglounge/v1/multisiglounge.pb.dart' as mlpb;
import 'package:sidechain_core/utils/bitcoin_address.dart' as bitcoin_address;

/// What pays the fee of a multisig spend.
const String multisigFeeNote = 'The fee comes from change. If you spend the full balance, it comes from the payment.';

class PSBTCoordinatorModal extends StatelessWidget {
  final MultisigGroup? group;
  final List<MultisigGroup>? availableGroups;

  /// The coins that a new draft can spend. Null reads them from [MultisigStateManager].
  final SpendableCoins? coins;

  const PSBTCoordinatorModal({
    super.key,
    this.group,
    this.availableGroups,
    this.coins,
  });

  @override
  Widget build(BuildContext context) {
    if (group == null) {
      return _GroupSelectionModal(availableGroups: availableGroups);
    }

    return ViewModelBuilder<CreateTransactionViewModel>.reactive(
      viewModelBuilder: () => CreateTransactionViewModel(group: group!, coins: coins),
      builder: (context, viewModel, child) {
        return SailModal(
          constraints: const BoxConstraints(maxWidth: 600, maxHeight: 500),
          child: SailCard(
            title: 'Create Transaction',
            subtitle: 'Spend from ${group!.name} (${group!.m} of ${group!.n})',
            error: viewModel.modalError,
            withCloseButton: true,
            child: SailColumn(
              mainAxisSize: MainAxisSize.min,
              spacing: SailStyleValues.padding16,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SailText.primary13(
                  'Available Balance: ${_btc(viewModel.coins.freeSats)} ${activeTicker.symbol} (${viewModel.coins.freeCount} UTXOs)',
                ),
                if (viewModel.coins.heldSats > 0)
                  SailText.secondary12(
                    'Open drafts hold ${_btc(viewModel.coins.heldSats)} ${activeTicker.symbol}. Void a draft to spend it.',
                  ),
                SailTextField(
                  label: 'Destination Address',
                  controller: viewModel.destinationController,
                  hintText: 'Enter destination address',
                  size: TextFieldSize.small,
                  errorText: viewModel.addressError,
                ),
                NumericField(
                  label: 'Amount (${activeTicker.symbol})',
                  controller: viewModel.amountController,
                  error: viewModel.amountError,
                  suffixWidget: SailButton(
                    label: 'Max',
                    variant: ButtonVariant.link,
                    onPressed: () async => viewModel.useMaxAmount(),
                    padding: EdgeInsets.zero,
                  ),
                ),
                SailText.secondary12(multisigFeeNote),
                SailButton(
                  label: 'Create Transaction',
                  onPressed: viewModel.canCreateTransaction
                      ? () async {
                          if (await viewModel.createTransaction() && context.mounted) {
                            Navigator.of(context).pop(true);
                          }
                        }
                      : null,
                  loading: viewModel.isCreating,
                  variant: ButtonVariant.primary,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

String _btc(int sats) => (sats / 100000000).toStringAsFixed(8);

class _GroupSelectionModal extends StatelessWidget {
  final List<MultisigGroup>? availableGroups;

  const _GroupSelectionModal({this.availableGroups});

  @override
  Widget build(BuildContext context) {
    final fundedGroups = availableGroups?.where((g) => g.balance > 0).toList() ?? [];

    return SailModal(
      constraints: const BoxConstraints(maxWidth: 600, maxHeight: 500),
      child: SailCard(
        title: 'Select Multisig Group',
        subtitle: 'Choose a funded group to create a transaction',
        withCloseButton: true,
        child: SailColumn(
          mainAxisSize: MainAxisSize.min,
          spacing: SailStyleValues.padding16,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (fundedGroups.isEmpty) ...[
              SailText.secondary13('No funded multisig groups available.'),
              SailText.secondary12('Fund a group first to create transactions.'),
            ] else ...[
              SailText.primary13('Funded Groups (${fundedGroups.length})'),
              SailSpacing(SailStyleValues.padding08),
              Expanded(
                child: ListView.builder(
                  itemCount: fundedGroups.length,
                  itemBuilder: (context, index) {
                    final group = fundedGroups[index];
                    return SailCard(
                      shadowSize: ShadowSize.none,
                      child: SailRow(
                        children: [
                          Expanded(
                            child: SailColumn(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: SailStyleValues.padding04,
                              children: [
                                SailText.primary13(group.name),
                                SailText.secondary12('${group.m} of ${group.n} multisig'),
                                SailText.secondary12(
                                  'Balance: ${group.balance.toStringAsFixed(8)} ${activeTicker.symbol}',
                                ),
                                SailText.secondary12('UTXOs: ${group.utxos}'),
                              ],
                            ),
                          ),
                          const SizedBox(width: SailStyleValues.padding16),
                          SailButton(
                            label: 'Select Group',
                            onPressed: () async {
                              Navigator.of(context).pop();
                              await showThemedDialog(
                                context: context,
                                builder: (context) => PSBTCoordinatorModal(group: group),
                              );
                            },
                            variant: ButtonVariant.primary,
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class CreateTransactionViewModel extends BaseViewModel {
  final MultisigGroup group;

  OrchestratorMultisigLoungeRPC get _multisigLounge => GetIt.I.get<OrchestratorRPC>().multisigLounge;
  WalletReaderProvider get _walletReader => GetIt.I<WalletReaderProvider>();

  final TextEditingController destinationController = TextEditingController();
  final TextEditingController amountController = TextEditingController();

  String? _error;
  bool isCreating = false;

  /// The network of the destination address. Null reads the network of the node.
  final BitcoinNetwork? addressNetwork;

  BitcoinNetwork get network => addressNetwork ?? GetIt.I.get<BitcoinConfProvider>().network;

  /// The coins that a new draft can spend.
  final SpendableCoins coins;

  CreateTransactionViewModel({required this.group, this.addressNetwork, SpendableCoins? coins})
    : coins = coins ?? MultisigStateManager().spendable(group) {
    destinationController.addListener(notifyListeners);
    amountController.addListener(notifyListeners);
  }

  String get destination => bitcoin_address.nodeAddress(destinationController.text.trim(), network);

  /// Why the destination is not an address of [network], or null.
  String? get addressError => destination.isEmpty ? null : bitcoin_address.addressError(destination, network);

  /// Why the amount cannot be sent from the group, or null.
  String? get amountError {
    final text = amountController.text.trim();
    if (text.isEmpty) {
      return null;
    }
    final amount = double.tryParse(text);
    if (amount == null || amount <= 0) {
      return 'The amount must be more than zero.';
    }
    if ((amount * 100000000).roundToDouble() > coins.freeSats) {
      return 'The amount is more than the available balance.';
    }
    return null;
  }

  bool get canCreateTransaction =>
      destination.isNotEmpty && amountController.text.trim().isNotEmpty && addressError == null && amountError == null;

  String? get modalError => _error;

  Future<void> useMaxAmount() async {
    amountController.text = _btc(coins.freeSats);
    notifyListeners();
  }

  String _generateTransactionId(String psbt, String destination) {
    try {
      final data = utf8.encode(psbt + destination);
      final hash = sha256.convert(data);
      final doubleHash = sha256.convert(hash.bytes);

      final id = doubleHash.bytes.take(4).map((b) => b.toRadixString(16).padLeft(2, '0')).join().toUpperCase();
      return id;
    } catch (e) {
      return DateTime.now().millisecondsSinceEpoch.toRadixString(16).toUpperCase();
    }
  }

  /// Saves a draft that pays [destination]. False with [modalError] when it fails.
  Future<bool> createTransaction() async {
    if (!canCreateTransaction) {
      return false;
    }

    try {
      _error = null;
      isCreating = true;
      notifyListeners();

      final amount = double.parse(amountController.text.trim());
      final sats = (amount * 100000000).round();
      // A spend of the full balance has no coin left for the fee.
      final subtractFee = sats >= coins.freeSats;
      final walletId = _walletReader.activeWalletId;
      if (walletId == null) {
        throw Exception('No active wallet');
      }

      final resp = await _multisigLounge.createSpendPsbt(
        group: multisigGroupToProto(group),
        walletId: walletId,
        destinations: [
          mlpb.SpendDestination(address: destination, sats: Int64(sats)),
        ],
        subtractFeeFromOutputs: subtractFee,
        heldInputs: heldInputs(await TransactionStorage.getTransactionsForGroup(group.id)).values.toList(),
      );

      final psbt = resp.psbtBase64;
      final fee = resp.feeSats.toInt() / 100000000.0;

      await Clipboard.setData(ClipboardData(text: psbt));

      final txId = _generateTransactionId(psbt, destination);

      final keyPSBTs = group.keys
          .map(
            (key) => KeyPSBTStatus(
              keyId: key.xpub,
              psbt: psbt,
              isSigned: false,
              signedAt: null,
            ),
          )
          .toList();

      final transaction = MultisigTransaction(
        id: txId,
        groupId: group.id,
        initialPSBT: psbt,
        keyPSBTs: keyPSBTs,
        inputs: resp.inputs
            .map((i) => UtxoInfo(txid: i.txid, vout: i.vout, amount: 0.0, confirmations: 0, address: ''))
            .toList(),
        destination: destination,
        amount: subtractFee ? (sats - resp.feeSats.toInt()) / 100000000.0 : amount,
        status: TxStatus.needsSignatures,
        type: TxType.withdrawal,
        created: DateTime.now(),
        fee: fee,
        confirmations: 0,
        requiredSignatures: group.m,
      );

      await TransactionStorage.saveTransaction(transaction);
      return true;
    } catch (e) {
      _error = 'Failed to create transaction: $e';
      return false;
    } finally {
      isCreating = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    destinationController.removeListener(notifyListeners);
    amountController.removeListener(notifyListeners);
    destinationController.dispose();
    amountController.dispose();
    super.dispose();
  }
}
