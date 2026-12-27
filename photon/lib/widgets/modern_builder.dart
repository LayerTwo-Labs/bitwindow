import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:photon/pages/tabs/transaction_builder_page.dart';
import 'package:sail_ui/sail_ui.dart';

/// The coins of the wallet beside the form of a transaction.
class PhotonBuilderView extends StatelessWidget {
  final TransactionBuilderViewModel model;

  const PhotonBuilderView({super.key, required this.model});

  Widget _coins(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();
    final coins = model.walletUtxos;
    final loading = model.isLoadingUtxos && coins.isEmpty;
    return ModernListSliver(
      title: 'Wallet UTXOs',
      top: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ModernSumRow('Total Available', loading ? '—' : formatter.formatSats(model.totalAvailable)),
          ModernSumRow('Selected', formatter.formatSats(model.selectedValue)),
        ],
      ),
      error: model.utxoError,
      loadingText: loading ? 'Loading UTXOs...' : null,
      emptyText: 'No UTXOs in wallet',
      itemCount: coins.length,
      itemBuilder: (context, i) => ModernChoiceRow(
        key: ValueKey('wallet_${coins[i].outpoint}'),
        icon: SailSVGAsset.coins,
        title: formatter.formatSats(coins[i].valueSats),
        subtitle: shortOutput(coins[i].outpoint),
        selected: model.selectedUtxos.contains(coins[i].outpoint),
        onTap: () async => model.toggleUtxo(coins[i].outpoint),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => ListenableBuilder(
      listenable: GetIt.I.get<FormatterProvider>(),
      builder: (context, _) {
        final beside = !SailStyleValues.phoneLayout(context) && constraints.maxWidth >= ModernColumns.twoColumnWidth;
        final form = _TransactionForm(model: model);
        return ModernToolPage(
          title: 'Transaction Builder',
          actions: (context) => [
            ModernRoundButton(icon: SailSVGAsset.refreshCw, tooltip: 'Refresh', onTap: model.refreshUtxos),
          ],
          side: beside ? form : null,
          children: (context) => [if (!beside) form, _coins(context)],
        );
      },
    ),
  );
}

/// The output of the transaction, its fee, and the button that sends it.
class _TransactionForm extends StatefulWidget {
  final TransactionBuilderViewModel model;

  const _TransactionForm({required this.model});

  @override
  State<_TransactionForm> createState() => _TransactionFormState();
}

class _TransactionFormState extends State<_TransactionForm> {
  final AmountController _amount = AmountController();

  TransactionBuilderViewModel get _model => widget.model;

  @override
  void initState() {
    super.initState();
    if (_model.amountBtc case final btc?) {
      _amount.sats = btcToSatoshi(btc);
    }
    _amount.addListener(_write);
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  // The model reads its amount in BTC.
  void _write() {
    final sats = _amount.sats;
    _model.amountController.text = sats == null ? '' : amountInput(sats, BitcoinUnit.btc);
  }

  Future<void> _clear() async {
    await _model.clear();
    _amount.sats = null;
  }

  @override
  Widget build(BuildContext context) {
    final txid = _model.txid;
    return ModernCard(
      title: 'Create Transaction',
      trailing: ModernLink('Clear', onTap: _clear),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ModernAmountField(controller: _amount),
          ModernFieldRow(
            icon: SailSVGAsset.arrowUp,
            label: 'Destination Address',
            hint: 'Enter recipient address',
            controller: _model.addressController,
          ),
          ModernSumRow('Fee', formatBitcoinWithUnit(_model.feeBtc, BitcoinUnit.btc)),
          ModernSumRow(
            'Total',
            _model.amountBtc == null ? '—' : formatBitcoinWithUnit(_model.amountBtc! + _model.feeBtc, BitcoinUnit.btc),
          ),
          const ModernNote(utxoSelectionNote),
          if (_model.sendError case final error?) ModernFormError(error),
          if (txid != null)
            ModernRow(
              key: const ValueKey('sent_txid'),
              icon: SailSVGAsset.check,
              title: 'Transaction Sent!',
              subtitle: 'TXID: ${shortId(txid, keep: 8)}',
              trailing: SailSVG.fromAsset(
                SailSVGAsset.iconCopy,
                width: 16,
                height: 16,
                color: SailTheme.of(context).colors.textSecondary,
              ),
              onTap: () => copyValue(context, 'TXID', txid),
            ),
          ModernTaskButton('Sign & Broadcast', onPressed: _model.canSend ? _model.send : null),
        ],
      ),
    );
  }
}
