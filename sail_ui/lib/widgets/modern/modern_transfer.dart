import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

String _amount(double btc) => GetIt.I.get<FormatterProvider>().formatBTC(btc);

/// The Transfer page of a sidechain: deposits, withdrawals and the withdrawals of this wallet.
class ModernTransfer extends StatefulWidget {
  const ModernTransfer({super.key});

  @override
  State<ModernTransfer> createState() => _ModernTransferState();
}

class _ModernTransferState extends State<ModernTransfer> {
  final SidechainBalanceProvider _balance = GetIt.I.get<SidechainBalanceProvider>();
  final YourWithdrawalsModel _withdrawals = YourWithdrawalsModel(unconfirmed: true);
  final NextBundleModel _bundle = NextBundleModel();
  final SidechainRPC _rpc = GetIt.I.get<SidechainRPC>();

  @override
  void dispose() {
    _withdrawals.dispose();
    _bundle.dispose();
    super.dispose();
  }

  Future<void> _show(BuildContext context, String id, ModernPanelBuilder panel) =>
      ModernColumns.step(context, id: id, phonePage: true, panel);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_withdrawals, _bundle, _balance, _rpc, GetIt.I.get<FormatterProvider>()]),
    builder: (context, _) {
      final rows = [..._withdrawals.unconfirmedRows, ..._withdrawals.orderedRows];
      return ModernToolPage(
        title: 'Transfer',
        children: (context) => [
          ModernActionRow(
            children: [
              ModernAction(
                key: const ValueKey('transfer_deposit'),
                icon: SailSVGAsset.arrowDown,
                label: 'Deposit',
                onTap: () => _show(context, 'deposit', (context, close) => DepositPanel(close: close)),
              ),
              ModernAction(
                key: const ValueKey('transfer_withdraw'),
                icon: SailSVGAsset.arrowUp,
                label: 'Withdraw',
                onTap: () => _show(context, 'withdraw', (context, close) => WithdrawPanel(close: close)),
              ),
            ],
          ),
          ModernCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ModernValueRow('Your Sidechain Balance', _amount(_balance.balance)),
                ModernValueRow('Next Withdrawal Bundle', _bundle.next ?? (_bundle.error == null ? 'Reading' : '—')),
                if (_bundle.error case final error? when _rpc.connected) ModernCardError(error),
              ],
            ),
          ),
          ModernListSliver(
            title: 'Your Withdrawals',
            error: _rpc.connected ? _withdrawals.readError : null,
            loadingText: _withdrawals.loaded || _withdrawals.readError != null ? null : 'Reading your withdrawals',
            emptyText: _withdrawals.loaded ? 'No withdrawals yet.' : 'Cannot read your withdrawals',
            itemCount: rows.length,
            itemBuilder: (context, i) =>
                _WithdrawalRow(rows[i], onTap: rows[i].bundle == null ? null : () => _withdrawals.open(rows[i])),
          ),
        ],
      );
    },
  );
}

class _WithdrawalRow extends StatelessWidget {
  final YourWithdrawalRow row;

  /// Opens the bundle of the row. Null for a row with no bundle yet.
  final Future<void> Function()? onTap;

  const _WithdrawalRow(this.row, {this.onTap});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();
    final withdrawal = row.withdrawal;
    final unit = formatter.currentUnit.symbol;
    final ink = onTap == null ? SailTheme.of(context).colors.textSecondary : null;
    return ModernRow(
      key: ValueKey('withdrawal_${withdrawal.outpoint}'),
      icon: SailSVGAsset.arrowRightLeft,
      accent: row.unconfirmed,
      title: shortId(withdrawal.mainAddress),
      titleColor: ink,
      subtitle: '${row.status} · Fee ${formatter.formatSats(withdrawal.mainFeeSats)}',
      subtitleLines: 2,
      trailing: ModernAmount(
        formatter.formatSats(withdrawal.valueSats).replaceAll(' $unit', ''),
        unit,
        color: ink,
        chevron: onTap != null,
      ),
      onTap: onTap,
      dim: false,
    );
  }
}

/// The address that takes a deposit from the parent chain.
class DepositPanel extends StatelessWidget {
  final Future<void> Function() close;

  const DepositPanel({super.key, required this.close});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<ParentChainTabViewModel>.reactive(
    viewModelBuilder: ParentChainTabViewModel.new,
    builder: (context, model, _) {
      final address = model.depositAddress;
      return ModernPanel(
        title: 'Deposit',
        close: close,
        menuItems: () => [
          SailMenuItem(
            onSelected: () => ModernColumns.step(
              context,
              (context, close) => ModernPanel(
                title: 'Help',
                close: close,
                children: [
                  const ModernText(transferHelpTitle, bold: true, maxLines: 3),
                  for (final text in transferHelp(model.sidechainName))
                    Padding(padding: const EdgeInsets.only(top: 12), child: ModernText(text, maxLines: 20)),
                ],
              ),
            ),
            child: SailText.primary13('Help'),
          ),
        ],
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            ModernButton('Copy', onPressed: address == null ? null : () => copyValue(context, 'Address', address)),
            ModernButton('New Address', secondary: true, onPressed: model.newDepositAddress),
          ],
        ),
        children: [
          ModernQr(data: address, address: address, error: model.depositError),
          if (address != null && model.depositError != null) ModernFormError(model.depositError!),
          const ModernText(
            'Deposit to this address from the mainchain.',
            size: 14,
            maxLines: 3,
            align: TextAlign.center,
          ),
        ],
      );
    },
  );
}

/// The form of a withdrawal to an address of the parent chain, its check, and the end of it.
class WithdrawPanel extends StatefulWidget {
  final Future<void> Function() close;

  const WithdrawPanel({super.key, required this.close});

  @override
  State<WithdrawPanel> createState() => _WithdrawPanelState();
}

class _WithdrawPanelState extends State<WithdrawPanel> {
  final AmountController _amountField = AmountController();
  bool _checking = false;
  ({PegOut pegOut, String txid})? _sent;

  @override
  void dispose() {
    _amountField.dispose();
    super.dispose();
  }

  int _maxSats(ParentChainTabViewModel model) => btcToSatoshi(model.maxAmount ?? 0);

  void _clear(ParentChainTabViewModel model) {
    _amountField.sats = null;
    model.bitcoinAddressController.clear();
    model.labelController.clear();
  }

  Future<void> _withdraw(BuildContext context, ParentChainTabViewModel model) async {
    setState(() => _checking = true);
    final pegOut = await model.checkPegOut(satoshiToBTC(_amountField.sats!));
    if (!mounted || !context.mounted) {
      return;
    }
    setState(() => _checking = false);
    if (pegOut == null) {
      return;
    }
    final confirmed = await askInPanel<bool>(
      context,
      (context, done) => ModernPanel(
        key: const ValueKey('withdraw_check'),
        title: 'Confirm Withdrawal',
        close: done,
        footer: ModernButton('Withdraw', key: const ValueKey('withdraw_confirm'), onPressed: () => done(true)),
        children: [
          ModernBigValue(_amount(pegOut.amount)),
          ModernAddress(displayAddress(pegOut.address), align: TextAlign.center),
          const SizedBox(height: 16),
          ..._feeRows(model, pegOut.amount, pegOut.sidechainFee, pegOut.mainchainFee),
          const SizedBox(height: 12),
          const ModernText(
            'Check the address before you withdraw. You cannot cancel a withdrawal.',
            size: 14,
            maxLines: 4,
            align: TextAlign.center,
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    final wallet = GetIt.I.get<WalletReaderProvider>().activeWalletId;
    final txid = await model.sendPegOut(pegOut);
    if (txid != null && wallet != null) {
      await followWithdrawal(SentWithdrawals(GetIt.I.get<SidechainRPC>(), wallet), txid);
    }
    if (mounted && txid != null) {
      setState(() => _sent = (pegOut: pegOut, txid: txid));
    }
  }

  static List<Widget> _feeRows(ParentChainTabViewModel model, double amount, double sideFee, double mainFee) => [
    if (model.sidechainFeeRate case final rate?)
      ModernSumRow('Network Fee', rate)
    else
      ModernSumRow('Sidechain Fee', _amount(sideFee)),
    ModernSumRow('Mainchain Fee', _amount(mainFee)),
    ModernSumRow('Total', _amount(amount + sideFee + mainFee)),
  ];

  @override
  Widget build(BuildContext context) => ViewModelBuilder<ParentChainTabViewModel>.reactive(
    viewModelBuilder: ParentChainTabViewModel.new,
    onViewModelReady: (model) => model.addListener(() => _amountField.followMax(_maxSats(model))),
    builder: (context, model, _) => ListenableBuilder(
      listenable: Listenable.merge([_amountField, GetIt.I.get<FormatterProvider>()]),
      builder: (context, _) => _sent == null ? _form(context, model) : _done(context, _sent!),
    ),
  );

  Widget _done(BuildContext context, ({PegOut pegOut, String txid}) sent) => ModernPanel(
    close: widget.close,
    footer: ModernButton('Done', onPressed: widget.close),
    children: [
      ModernDone(
        title: 'Withdrew ${_amount(sent.pegOut.amount)} to',
        address: displayAddress(sent.pegOut.address),
        rows: [ModernValueRow('TXID', shortId(sent.txid), onTap: () => copyValue(context, 'TXID', sent.txid))],
      ),
    ],
  );

  Widget _form(BuildContext context, ParentChainTabViewModel model) {
    final max = _maxSats(model);
    final sats = _amountField.sats ?? 0;
    final over = sats > max;
    final valid =
        sats > 0 &&
        !over &&
        model.bitcoinAddressController.text.trim().isNotEmpty &&
        model.addressError != notParentChainAddress;
    return ModernPanel(
      title: 'Withdraw',
      close: widget.close,
      busy: model.isBusy,
      locked: _checking,
      menuItems: () => [SailMenuItem(onSelected: () => _clear(model), child: SailText.primary13('Clear All'))],
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (over)
            ModernFormError('You can withdraw ${_amount(satoshiToBTC(max))} at most.')
          else if (model.withdrawError case final error?)
            ModernFormError(error),
          ModernButton(
            'Withdraw',
            loading: _checking || model.isBusy,
            onPressed: valid ? () => _withdraw(context, model) : null,
          ),
        ],
      ),
      children: [
        ModernAmountField(controller: _amountField, maxSats: max, onMax: () async => _amountField.fillMax(max)),
        ModernFieldRow(
          key: const ValueKey('withdraw_to'),
          icon: SailSVGAsset.arrowUp,
          label: 'Pay To',
          hint: 'Enter a L1 bitcoin-address',
          controller: model.bitcoinAddressController,
          error: model.addressError,
        ),
        ModernFieldRow(
          key: const ValueKey('withdraw_label'),
          icon: SailSVGAsset.iconPen,
          label: 'Label (Optional)',
          hint: 'Enter a label',
          controller: model.labelController,
        ),
        const SizedBox(height: 8),
        if (model.sidechainFeeRate case final rate?)
          ModernSumRow('Network Fee', rate)
        else
          ModernSumRow('Sidechain Fee', _amount(model.sidechainFee ?? 0)),
        ModernFeeRow('Mainchain Fee', controller: model.mainchainFeeController),
        ModernSumRow('Total', _amount(satoshiToBTC(sats) + (model.sidechainFee ?? 0) + (model.mainchainFee ?? 0))),
      ],
    );
  }
}
