import 'dart:async';

import 'package:bitwindow/models/move_model.dart' show moveChainOf;
import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/utils/deposit_address.dart';
import 'package:bitwindow/utils/deposit_fee.dart';
import 'package:bitwindow/widgets/modern_move.dart';
import 'package:collection/collection.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';

/// Opens the deposit form of [slot]: a dialog in Classic, the Move panel in Modern.
Future<void> showDepositModal(BuildContext context, int slot, String sidechainName) {
  if (!context.sailTheme.isClassic) {
    return showMove(context, chain: moveChainOf(slot, sidechainName), deposit: true);
  }
  return showThemedDialog<void>(
    barrierDismissible: true,
    context: context,
    builder: (context) => DepositModal(slot: slot, sidechainName: sidechainName),
  );
}

/// The deposit form in a dialog.
class DepositModal extends StatelessWidget {
  final int slot;
  final String sidechainName;

  const DepositModal({super.key, required this.slot, required this.sidechainName});

  @override
  Widget build(BuildContext context) {
    final sheet = SailSheetScope.of(context);
    return SailDialogFrame(
      child: Padding(
        padding: sheet
            ? EdgeInsets.zero
            : EdgeInsets.symmetric(
                horizontal: MediaQuery.of(context).size.width * 0.25,
                vertical: SailStyleValues.padding25,
              ),
        child: ClipRRect(
          borderRadius: sheet
              ? BorderRadius.vertical(top: context.sailTheme.chrome.radius.topLeft)
              : context.sailTheme.chrome.radius,
          child: SailCard(
            title: 'Deposit to $sidechainName',
            subtitle: 'Slot $slot',
            withCloseButton: true,
            child: SingleChildScrollView(
              child: DepositForm(
                slot: slot,
                name: sidechainName,
                onDeposited: () => Navigator.of(context).pop(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The smallest output that is not dust, in sats.
const int _dustSats = 546;

/// The error of a deposit to [slot] of [name], or null when the fields are fine.
String? depositFieldsError({
  required String address,
  required String amount,
  required String fee,
  required int slot,
  required String name,
}) {
  if (address.isEmpty) {
    return 'Enter a deposit address';
  }
  if (!depositAddressPattern.hasMatch(address)) {
    return 'Invalid deposit address, use only letters, digits and _ (80 characters max)';
  }
  final parsed = parseDepositAddress(address);
  if (parsed == null) {
    return 'Invalid sidechain deposit address';
  }
  if (parsed.slot case final other? when other != slot) {
    return 'This address is for sidechain $other, not $name (slot $slot)';
  }
  final amountBTC = double.tryParse(amount);
  if (amountBTC == null || btcToSatoshi(amountBTC) - sidechainDepositFeeSats < _dustSats) {
    return 'Deposit must be more than 0.00001 ${activeTicker.symbol}, and not dust after that sidechain fee';
  }
  final feeBTC = double.tryParse(fee);
  if (feeBTC == null || feeBTC <= 0) {
    return 'Fee must be greater than 0';
  }
  return null;
}

/// The text of the "Visible on sidechain?" column for [deposit].
String depositVisibleText(ListSidechainDepositsResponse_SidechainDeposit deposit) {
  if (deposit.dropped) {
    return 'Dropped — Deposit Again';
  }
  return deposit.confirmations < 2 ? 'Not yet. Waiting for confirmations.' : 'Ready for sidechain processing';
}

/// The RPC of the chain in [slot], or null while it does not run.
SidechainRPC? connectedSidechainRPC(int slot) {
  final rpc = sidechainRPC(slot);
  return rpc != null && rpc.connected ? rpc : null;
}

/// The RPC of the chain in [slot], also while it does not run. Null for a chain that the app does not know.
SidechainRPC? sidechainRPC(int slot) {
  final sidechain = GetIt.I<BinaryProvider>().binaries.firstWhereOrNull(
    (b) => b is Sidechain && b.slot == slot,
  );
  return switch (sidechain) {
    Truthcoin() => GetIt.I.isRegistered<TruthcoinRPC>() ? GetIt.I.get<TruthcoinRPC>() : null,
    Photon() => GetIt.I.isRegistered<PhotonRPC>() ? GetIt.I.get<PhotonRPC>() : null,
    BitNames() => GetIt.I.isRegistered<BitnamesRPC>() ? GetIt.I.get<BitnamesRPC>() : null,
    BitNamesII() => GetIt.I.isRegistered<Bitnames2Live>() ? GetIt.I.get<Bitnames2Live>() : null,
    BitAssets() => GetIt.I.isRegistered<BitAssetsRPC>() ? GetIt.I.get<BitAssetsRPC>() : null,
    ZSide() => GetIt.I.isRegistered<ZSideRPC>() ? GetIt.I.get<ZSideRPC>() : null,
    CoinShift() => GetIt.I.isRegistered<CoinShiftRPC>() ? GetIt.I.get<CoinShiftRPC>() : null,
    Sidepot() => GetIt.I.isRegistered<SidepotRPC>() ? GetIt.I.get<SidepotRPC>() : null,
    Thunder() => GetIt.I.isRegistered<ThunderRPC>() ? GetIt.I.get<ThunderRPC>() : null,
    _ => null,
  };
}

/// A deposit to one sidechain slot: address, amount, fee, and the recent deposits to the slot.
class DepositForm extends StatefulWidget {
  final int slot;
  final String name;

  /// Runs after the deposit transaction was created.
  final VoidCallback? onDeposited;

  const DepositForm({super.key, required this.slot, required this.name, this.onDeposited});

  @override
  State<DepositForm> createState() => _DepositFormState();
}

class _DepositFormState extends State<DepositForm> {
  final TextEditingController addressController = TextEditingController();
  final TextEditingController amountController = TextEditingController();
  final TextEditingController feeController = TextEditingController();
  late final DepositFeeEstimate depositFee = DepositFeeEstimate(feeController);
  final FundingWalletBalances fundingBalances = FundingWalletBalances();

  bool isLoading = false;
  bool isFetchingAddress = true;
  String? fetchError;
  String? depositError;
  String? selectedWalletId;
  bool amountFollowsMax = false;

  String? get fromWalletId => GetIt.I<WalletReaderProvider>().resolveFundingWalletId(selectedWalletId);

  /// The spendable balance of the funding wallet, or null while unknown.
  int? get availableSats {
    final walletId = fromWalletId;
    return walletId == null ? null : fundingBalances.satsFor(walletId);
  }

  /// The largest amount the funding wallet can deposit at the current fee.
  int? get maxAmountSats {
    final available = availableSats;
    final fee = double.tryParse(feeController.text);
    if (available == null || fee == null || available <= btcToSatoshi(fee)) {
      return null;
    }
    return available - btcToSatoshi(fee);
  }

  /// True when the amount and the fee need more than the funding wallet holds.
  bool get overBalance {
    final available = availableSats;
    final amount = double.tryParse(amountController.text);
    if (available == null || amount == null) {
      return false;
    }
    final fee = double.tryParse(feeController.text) ?? 0;
    return btcToSatoshi(amount) + btcToSatoshi(fee) > available;
  }

  String get _maxAmountText {
    final sats = maxAmountSats;
    return sats == null ? '' : satoshiToBTC(sats).toStringAsFixed(8);
  }

  void _useMaxAmount() {
    amountFollowsMax = true;
    amountController.text = _maxAmountText;
  }

  void _followMax() {
    if (amountFollowsMax) {
      amountController.text = _maxAmountText;
    }
  }

  void _onAmountChanged() {
    if (amountFollowsMax && amountController.text != _maxAmountText) {
      amountFollowsMax = false;
    }
  }

  @override
  void initState() {
    super.initState();
    _fetchDepositAddress();
    unawaited(_setFeeTarget(depositFee.confTarget, keepEdits: true));
    addressController.addListener(_onTextChanged);
    amountController.addListener(_onTextChanged);
    amountController.addListener(_onAmountChanged);
    feeController.addListener(_onTextChanged);
    feeController.addListener(_followMax);
    fundingBalances.addListener(_followMax);
    GetIt.I<WalletReaderProvider>().addListener(_followMax);
  }

  /// Spends from [walletId], and asks its backend for the fee rate.
  void _selectWallet(String? walletId) {
    setState(() {
      selectedWalletId = walletId;
      depositError = null;
    });
    _followMax();
    unawaited(_setFeeTarget(depositFee.confTarget, keepEdits: true));
  }

  Future<void> _setFeeTarget(int confTarget, {bool keepEdits = false}) async {
    await depositFee.refresh(confTarget, walletId: fromWalletId, keepEdits: keepEdits);
    if (mounted) {
      setState(() {});
    }
  }

  void _onTextChanged() {
    setState(() => depositError = null);
  }

  @override
  void dispose() {
    addressController.removeListener(_onTextChanged);
    amountController.removeListener(_onTextChanged);
    amountController.removeListener(_onAmountChanged);
    feeController.removeListener(_onTextChanged);
    feeController.removeListener(_followMax);
    fundingBalances.removeListener(_followMax);
    GetIt.I<WalletReaderProvider>().removeListener(_followMax);
    fundingBalances.dispose();
    addressController.dispose();
    amountController.dispose();
    feeController.dispose();
    super.dispose();
  }

  /// Reads an address from the sidechain. An address the user pastes while the
  /// read is in flight wins: the paste is the later action.
  Future<void> _fetchDepositAddress() async {
    final before = addressController.text;
    setState(() {
      isFetchingAddress = true;
      fetchError = null;
    });

    final sidechainRPC = connectedSidechainRPC(widget.slot);
    if (sidechainRPC == null) {
      setState(() {
        fetchError = '${widget.name} is not running. Paste a deposit address.';
        isFetchingAddress = false;
      });
      return;
    }

    try {
      final address = await sidechainRPC.getDepositAddress();
      if (mounted) {
        setState(() {
          if (addressController.text == before) {
            addressController.text = address;
          }
          isFetchingAddress = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          fetchError = e.toString();
          isFetchingAddress = false;
        });
      }
    }
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text != null && text.isNotEmpty) {
      addressController.text = text;
    }
  }

  bool get _ready =>
      addressController.text.isNotEmpty &&
      fromWalletId != null &&
      amountController.text.isNotEmpty &&
      feeController.text.isNotEmpty &&
      !overBalance;

  Future<void> _deposit() async {
    final error = depositFieldsError(
      address: addressController.text,
      amount: amountController.text,
      fee: feeController.text,
      slot: widget.slot,
      name: widget.name,
    );
    if (error != null) {
      setState(() => depositError = error);
      return;
    }
    setState(() => depositError = null);

    try {
      final walletId = fromWalletId;
      if (walletId == null) {
        throw Exception('No wallet selected to fund the deposit');
      }

      setState(() => isLoading = true);

      final txid = await GetIt.I<BitwindowRPC>().wallet.createSidechainDeposit(
        walletId,
        widget.slot,
        addressController.text,
        double.parse(amountController.text),
        double.parse(feeController.text),
      );

      if (mounted) {
        showSailToast(context, 'Deposited in txid: $txid');
        amountFollowsMax = false;
        amountController.clear();
        widget.onDeposited?.call();
      }

      await GetIt.I<TransactionProvider>().fetch();
      await GetIt.I<BalanceProvider>().fetch();
      await GetIt.I<SidechainProvider>().fetch();
    } catch (e) {
      if (mounted) {
        setState(() => depositError = 'Could not create deposit: $e');
      }
    } finally {
      if (mounted) {
        setState(() => isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // fromWalletId resolves against the live wallet list, so rebuild with it.
    return ListenableBuilder(
      listenable: Listenable.merge([
        GetIt.I<WalletReaderProvider>(),
        fundingBalances,
        GetIt.I<FormatterProvider>(),
        GetIt.I<SidechainProvider>(),
      ]),
      builder: (context, _) => _buildForm(context),
    );
  }

  Widget _buildForm(BuildContext context) {
    final colors = context.sailTheme.colors;
    final formatter = GetIt.I<FormatterProvider>();
    final available = availableSats;
    final phone = SailStyleValues.phoneLayout(context);
    final connected = connectedSidechainRPC(widget.slot) != null;
    Future<void> submit(String _) async {
      if (_ready && !isLoading) {
        await _deposit();
      }
    }

    final maxButton = SailButton(
      label: 'Max',
      variant: ButtonVariant.link,
      disabled: maxAmountSats == null,
      onPressed: () async => _useMaxAmount(),
      padding: phone ? null : EdgeInsets.zero,
    );
    final amountField = NumericField(
      label: 'Deposit Amount',
      controller: amountController,
      hintText: '0.00',
      onSubmitted: submit,
      suffixWidget: phone || available == null ? null : maxButton,
    );
    final fromWallet = FromWalletField(
      selectedWalletId: fromWalletId,
      balances: fundingBalances,
      onChanged: _selectWallet,
    );
    final fetchError = this.fetchError;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SailText.primary13('An address you own on the sidechain you are depositing to:'),
        const SailSpacing(SailStyleValues.padding08),
        SailRow(
          spacing: SailStyleValues.padding04,
          children: [
            Expanded(
              child: SailTextField(
                loading: LoadingDetails(
                  enabled: isFetchingAddress,
                  description: 'Fetching deposit address from ${widget.name}...',
                ),
                controller: addressController,
                monospace: true,
                hintText: 's${widget.slot}_xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx_xxxxxx',
                minLines: phone ? 1 : null,
                maxLines: phone ? 3 : null,
                alignSuffixTop: phone,
                onSubmitted: submit,
              ),
            ),
            SailButton(label: 'Paste', variant: ButtonVariant.secondary, small: true, onPressed: _paste),
            SailButton(
              label: 'Clear',
              variant: ButtonVariant.secondary,
              small: true,
              onPressed: () async => addressController.clear(),
            ),
            if (connected)
              SailTooltip(
                message: 'Generate new address',
                child: SailButton(
                  variant: ButtonVariant.icon,
                  icon: SailSVGAsset.iconRestart,
                  onPressed: isFetchingAddress ? null : _fetchDepositAddress,
                ),
              ),
          ],
        ),
        if (fetchError != null) ...[
          const SailSpacing(SailStyleValues.padding04),
          SailText.secondary12(fetchError, color: colors.textTertiary),
        ],
        const SailSpacing(SailStyleValues.padding12),
        if (phone) ...[
          amountField,
          if (available != null) Center(child: maxButton),
          const SailSpacing(SailStyleValues.padding08),
          SizedBox(
            width: double.infinity,
            child: UnitDropdown(value: Unit.BTC, onChanged: (_) {}, enabled: false),
          ),
          const SailSpacing(SailStyleValues.padding16),
          SizedBox(width: double.infinity, child: fromWallet),
        ] else
          SailRow(
            spacing: SailStyleValues.padding08,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(flex: 2, child: amountField),
              UnitDropdown(value: Unit.BTC, onChanged: (_) {}, enabled: false),
              Expanded(flex: 2, child: fromWallet),
            ],
          ),
        if (available != null) ...[
          const SailSpacing(SailStyleValues.padding08),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              SailText.primary13('Available'),
              SailText.primary13(formatter.formatSats(available), bold: true),
            ],
          ),
          if (overBalance) ...[
            const SailSpacing(SailStyleValues.padding08),
            const SailInlineError(
              'The amount and the fee are more than the available balance',
              key: ValueKey('deposit_over_balance'),
            ),
          ],
        ],
        const SailSpacing(SailStyleValues.padding08),
        DepositFeeFields(estimate: depositFee, onTargetChanged: _setFeeTarget, stacked: phone),
        const SailSpacing(SailStyleValues.padding08),
        _LeavesWalletRow(amount: amountController.text, fee: feeController.text),
        const SailSpacing(SailStyleValues.padding08),
        SailText.secondary12('The sidechain may also deduct a fee from your deposit.', color: colors.textTertiary),
        const SailSpacing(SailStyleValues.padding12),
        SizedBox(
          width: double.infinity,
          child: SailButton(
            label: 'Deposit',
            loading: isLoading,
            disabled: !_ready,
            onPressed: _deposit,
          ),
        ),
        if (depositError != null) ...[
          const SailSpacing(SailStyleValues.padding08),
          SailInlineError(depositError!),
        ],
        const SailSpacing(SailStyleValues.padding16),
        Container(height: 1, color: colors.divider),
        const SailSpacing(SailStyleValues.padding08),
        SailText.primary13('Your Recent Deposits', bold: true),
        const SailSpacing(SailStyleValues.padding08),
        RecentDepositsTable(
          deposits: GetIt.I<SidechainProvider>().sidechains.elementAtOrNull(widget.slot)?.deposits ?? const [],
        ),
        const SailSpacing(SailStyleValues.padding08),
        Row(
          children: [
            Flexible(
              child: SailText.secondary12(
                'We have no way of knowing when, or if, your deposit will show up on the sidechain.',
                color: colors.textTertiary,
              ),
            ),
            SailButton(
              key: const ValueKey('deposit_help'),
              variant: ButtonVariant.icon,
              icon: SailSVGAsset.iconQuestion,
              skipLoading: true,
              onPressed: () => _showDepositHelp(context),
            ),
          ],
        ),
      ],
    );
  }
}

Future<void> _showDepositHelp(BuildContext context) => widgetDialog(
  context: context,
  title: 'When Does a Deposit Show Up?',
  maxWidth: 480,
  child: SailColumn(
    spacing: SailStyleValues.padding08,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SailText.secondary13(
        'The sidechain runs its own software, which BitWindow does not control. '
        'Your coins may show up on the sidechain at once, later, or never.',
      ),
      SailText.secondary13(
        'Most sidechains credit a deposit after one mainchain and one sidechain confirmation, '
        'which takes about two mainchain blocks.',
      ),
    ],
  ),
);

/// The deposits of the active wallet to one sidechain, fewest confirmations first.
class RecentDepositsTable extends StatelessWidget {
  final List<ListSidechainDepositsResponse_SidechainDeposit> deposits;

  const RecentDepositsTable({super.key, required this.deposits});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I<FormatterProvider>();
    final rows = deposits.sortedBy<num>((d) => d.confirmations);
    return SailTable(
      key: const ValueKey('recent_deposits'),
      getRowId: (index) => rows[index].txid,
      shrinkWrap: true,
      resizableColumns: false,
      phoneColumns: const [0, 1, 4],
      headerBuilder: (context) => const [
        SailTableHeaderCell(name: 'TXID', sortable: false),
        SailTableHeaderCell(name: 'Amount', sortable: false),
        SailTableHeaderCell(name: 'Fee', sortable: false),
        SailTableHeaderCell(name: 'Conf', sortable: false),
        SailTableHeaderCell(name: 'Visible on Sidechain?', sortable: false),
      ],
      rowBuilder: (context, row, selected) {
        final deposit = rows[row];
        return [
          SailTableCell(
            value: '${deposit.txid.substring(0, deposit.txid.length < 10 ? deposit.txid.length : 10)}..',
            copyValue: deposit.txid,
            monospace: true,
          ),
          SailTableCell(value: formatter.formatSats(deposit.amount.toInt())),
          SailTableCell(value: formatter.formatSats(deposit.fee.toInt())),
          SailTableCell(value: '${deposit.confirmations}'),
          SailTableCell(value: depositVisibleText(deposit)),
        ];
      },
      rowCount: rows.length,
      emptyPlaceholder: 'No deposits yet',
      onDoubleTap: (rowId) => showTransactionDetails(context, rowId),
      contextMenuItems: (rowId) => [
        SailMenuItem(
          onSelected: () => showTransactionDetails(context, rowId),
          child: SailText.primary12('Show Transaction Details'),
        ),
      ],
    );
  }
}

/// The deposit fee, on a rate the backend estimated for a block target.
class DepositFeeFields extends StatelessWidget {
  final DepositFeeEstimate estimate;
  final ValueChanged<int> onTargetChanged;

  /// True puts each field on its own line, for a phone.
  final bool stacked;

  const DepositFeeFields({
    super.key,
    required this.estimate,
    required this.onTargetChanged,
    this.stacked = false,
  });

  Widget _targetDropdown() => SailDropdownButton<int>(
    value: estimate.confTarget,
    items: depositFeeTargets
        .map((target) => SailDropdownItem<int>(value: target, label: depositFeeTargetLabel(target)))
        .toList(),
    onChanged: (target) {
      if (target != null) {
        onTargetChanged(target);
      }
    },
  );

  @override
  Widget build(BuildContext context) {
    final hint = SailText.secondary12(estimate.hint, color: context.sailTheme.colors.textTertiary);
    if (stacked) {
      return SailColumn(
        spacing: SailStyleValues.padding08,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NumericField(label: 'Fee', controller: estimate.controller, hintText: '0.00000000'),
          UnitDropdown(value: Unit.BTC, onChanged: (_) => {}, enabled: false),
          const SailSpacing(SailStyleValues.padding08),
          SailText.primary13('Fee Target', bold: true),
          _targetDropdown(),
          hint,
        ],
      );
    }
    return SailColumn(
      spacing: SailStyleValues.padding08,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SailRow(
          spacing: SailStyleValues.padding08,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              flex: 2,
              child: NumericField(label: 'Fee', controller: estimate.controller, hintText: '0.00000000'),
            ),
            UnitDropdown(value: Unit.BTC, onChanged: (_) => {}, enabled: false),
            Expanded(
              flex: 2,
              child: SailColumn(
                spacing: SailStyleValues.padding08,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SailText.primary13('Fee Target', bold: true),
                  SizedBox(width: double.infinity, child: _targetDropdown()),
                ],
              ),
            ),
          ],
        ),
        hint,
      ],
    );
  }
}

/// The deposit amount plus the L1 fee. Hidden until both parse.
class _LeavesWalletRow extends StatelessWidget {
  final String amount;
  final String fee;

  const _LeavesWalletRow({required this.amount, required this.fee});

  @override
  Widget build(BuildContext context) {
    final amountBTC = double.tryParse(amount);
    final feeBTC = double.tryParse(fee);
    if (amountBTC == null || feeBTC == null) {
      return const SizedBox.shrink();
    }

    final totalSats = btcToSatoshi(amountBTC) + btcToSatoshi(feeBTC);

    return Container(
      padding: const EdgeInsets.only(top: SailStyleValues.padding12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.sailTheme.colors.divider)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          SailText.primary13('Leaves Your Wallet'),
          SailText.primary13(GetIt.I<FormatterProvider>().formatSats(totalSats), bold: true),
        ],
      ),
    );
  }
}
