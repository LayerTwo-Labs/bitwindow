import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/widgets/modern/modern_transfer.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

@RoutePage()
class ParentChainPage extends StatelessWidget {
  const ParentChainPage({super.key});

  @override
  Widget build(BuildContext context) {
    return QtPage(
      child: ViewModelBuilder.reactive(
        viewModelBuilder: () => ParentChainTabViewModel(),
        builder: (context, model, child) => context.sailTheme.isClassic ? const TransferTab() : const ModernTransfer(),
      ),
    );
  }
}

/// The view Transfer shows: 0 for Withdraw from Sidechain, 1 for Deposit to Sidechain.
final transferView = ValueNotifier<int>(0);

/// Transfer: the balance strip, then Withdraw from Sidechain and Deposit to Sidechain, as folder tabs on a desktop.
class TransferTab extends StatelessWidget {
  const TransferTab({super.key});

  static const labels = ['Withdraw from Sidechain', 'Deposit to Sidechain'];

  @override
  Widget build(BuildContext context) {
    if (SailStyleValues.phoneLayout(context)) {
      return const SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ParentChainStrip(),
            SizedBox(height: SailStyleValues.padding12),
            SailRow(
              spacing: SailStyleValues.padding12,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: DepositTab()),
                Expanded(child: WithdrawTab()),
              ],
            ),
            SizedBox(height: SailStyleValues.padding12),
            YourWithdrawals(),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ParentChainStrip(),
        const SizedBox(height: SailStyleValues.padding12),
        Expanded(
          child: ValueListenableBuilder<int>(
            valueListenable: transferView,
            builder: (context, view, _) => SailFolderTabs(
              labels: labels,
              activeIndex: view,
              onSelect: (index) => transferView.value = index,
              child: SingleChildScrollView(
                child: view == 0
                    ? const Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          WithdrawTab(),
                          SizedBox(height: SailStyleValues.padding12),
                          YourWithdrawals(),
                        ],
                      )
                    : const DepositTab(),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Reads when the sidechain builds its next withdrawal bundle, again and again.
class NextBundleModel extends ChangeNotifier {
  final SidechainRPC _rpc = GetIt.I.get<SidechainRPC>();
  final OrchestratorRPC _orchestrator = GetIt.I.get<OrchestratorRPC>();
  late final Timer _timer;
  bool _reading = false;
  bool _disposed = false;

  /// Null before the first read.
  String? next;
  String? error;

  NextBundleModel() {
    unawaited(_read());
    _timer = Timer.periodic(explorerRefreshInterval, (_) => _read());
  }

  Future<void> _read() async {
    if (_reading) {
      return;
    }
    _reading = true;
    try {
      final state = await _orchestrator.explorer.getWithdrawals(_rpc.chain.registryKey);
      final blockCount = await _rpc.getBlockCount();
      next = nextWithdrawalBundle(
        pending: state.bundle.present,
        heightCreated: state.bundle.heightCreated,
        lastFailedHeight: state.lastFailedHeight,
        blockCount: blockCount,
      );
      error = null;
    } catch (e) {
      error = e.toString();
    } finally {
      _reading = false;
    }
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer.cancel();
    super.dispose();
  }
}

/// ParentChainStrip shows the sidechain balance and when the chain builds its next withdrawal bundle.
class ParentChainStrip extends StatefulWidget {
  const ParentChainStrip({super.key});

  @override
  State<ParentChainStrip> createState() => _ParentChainStripState();
}

class _ParentChainStripState extends State<ParentChainStrip> {
  final SidechainBalanceProvider _balance = GetIt.I.get<SidechainBalanceProvider>();
  final NextBundleModel _bundle = NextBundleModel();

  @override
  void dispose() {
    _bundle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_balance, _bundle]),
    builder: (context, _) => _strip(context),
  );

  Widget _strip(BuildContext context) {
    final theme = SailTheme.of(context);
    final next = _bundle.error != null
        ? Tooltip(
            message: _bundle.error!,
            child: SailStat(label: 'Next Withdrawal Bundle', value: 'Cannot read', valueColor: theme.colors.error),
          )
        : SailStat(label: 'Next Withdrawal Bundle', value: _bundle.next ?? 'Reading');
    return DecoratedBox(
      decoration: theme.chrome.panel(theme.colors),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            SailStat(label: 'Your Sidechain Balance', value: formatBitcoin(_balance.balance)),
            const Spacer(),
            next,
          ],
        ),
      ),
    );
  }
}

class DepositWithdrawHelp extends StatelessWidget {
  SidechainRPC get _rpc => GetIt.I.get<SidechainRPC>();

  const DepositWithdrawHelp({super.key});

  @override
  Widget build(BuildContext context) {
    return QuestionContainer(
      category: 'Deposit & Withdraw Help',
      children: [
        const QuestionTitle(transferHelpTitle),
        for (final text in transferHelp(_rpc.chain.name)) QuestionText(text),
      ],
    );
  }
}

const transferHelpTitle = 'What Are Deposits and Withdrawals?';

/// What deposits to and withdrawals from the sidechain [chain] are.
List<String> transferHelp(String chain) => [
  'You are currently connected to two blockchains. Bitcoin Core with BIP 300+301, and a sidechain called $chain.',
  'Deposits and withdrawals move bitcoin from one chain to the other. A deposit adds bitcoin to the sidechain, and a withdrawal removes bitcoin from the sidechain.',
  'When we use the word deposit or withdraw in this application, we always refer to moving coins across chains.',
  "Only after you have deposited coins to the sidechain, can you start using it's special features! If you're a developer and know your way around a command line, there's a special rpc called createsidechaindeposit that lets you deposit from your parent chain wallet.",
];

class ZSideWidgetTitleViewModel extends BaseViewModel {
  final log = Logger(level: Level.debug);
  SidechainBalanceProvider get _balanceProvider => GetIt.I.get<SidechainBalanceProvider>();

  double get balance => _balanceProvider.balance + _balanceProvider.pendingBalance;

  bool showAll = false;

  ZSideWidgetTitleViewModel() {
    _balanceProvider.addListener(notifyListeners);
  }

  @override
  void dispose() {
    super.dispose();
    _balanceProvider.removeListener(notifyListeners);
  }
}

/// A withdrawal to the parent chain, in BTC.
typedef PegOut = ({String address, double amount, double sidechainFee, double mainchainFee});

class ParentChainTabViewModel extends BaseViewModel with ChangeTrackingMixin {
  @override
  final log = Logger(level: Level.debug);
  SidechainTransactionsProvider get _transactionsProvider => GetIt.I.get<SidechainTransactionsProvider>();
  SidechainRPC get _rpc => GetIt.I.get<SidechainRPC>();
  SidechainBalanceProvider get _balanceProvider => GetIt.I.get<SidechainBalanceProvider>();
  AddressProvider get _addressProvider => GetIt.I.get<AddressProvider>();
  OrchestratorRPC get _orchestrator => GetIt.I.get<OrchestratorRPC>();

  final bitcoinAddressController = TextEditingController();
  final bitcoinAmountController = TextEditingController();
  final mainchainFeeController = TextEditingController(text: '0.0001');
  final labelController = TextEditingController();

  double? sidechainFee;

  /// The sidechain fee rate as text, or null when the sidechain takes a fixed fee.
  String? get sidechainFeeRate => switch (_rpc.feeRateSatPerByte) {
    final rate? => '$rate sat/byte',
    null => null,
  };

  double? get mainchainFee => double.tryParse(mainchainFeeController.text);

  /// Why the parent chain does not take the Pay To address, or null.
  String? addressError;
  String _checkedAddress = '';
  Timer? _addressTimer;
  Future<bool>? _addressCheck;

  String? get depositError => _addressProvider.depositError;
  String? withdrawError;

  double? get pegAmount => double.tryParse(bitcoinAmountController.text);
  double? get maxAmount => max(
    _balanceProvider.balance - (sidechainFee ?? 0) - _rpc.feeRateReserve - (mainchainFee ?? 0),
    0,
  );
  String get sidechainName => _rpc.chain.name;

  String get totalBitcoinAmount => formatBitcoin(
    ((double.tryParse(bitcoinAmountController.text) ?? 0) + (mainchainFee ?? 0) + (sidechainFee ?? 0)),
  );

  String? get depositAddress => _addressProvider.depositAddress;

  Future<void> newDepositAddress() => _addressProvider.newDepositAddress();

  ParentChainTabViewModel() {
    initChangeTracker();
    _initControllers();
    _initFees();
    _transactionsProvider.addListener(_onChange);
    _balanceProvider.addListener(_onChange);
    _addressProvider.addListener(_onChange);
  }

  void _onChange() {
    track('balance', _balanceProvider.balance);
    track('pendingBalance', _balanceProvider.pendingBalance);
    track('transactions', _transactionsProvider.sidechainTransactions);
    track('depositAddress', depositAddress);
    track('depositError', depositError);
    notifyIfChanged();
  }

  void _initControllers() {
    bitcoinAddressController.addListener(_onAddressChanged);
    bitcoinAmountController.addListener(_capAmount);
    mainchainFeeController.addListener(_capAmount);
  }

  Future<void> _initFees() => estimateSidechainFee();

  void _onAddressChanged() {
    final address = nodeAddressOfNode(bitcoinAddressController.text);
    if (address == _checkedAddress) {
      return;
    }
    _checkedAddress = address;
    _addressTimer?.cancel();
    _addressCheck = null;
    addressError = null;
    notifyListeners();
    if (address.isNotEmpty) {
      _addressTimer = Timer(const Duration(milliseconds: 300), () => _addressCheck = _checkAddress(address));
    }
  }

  /// Asks the parent chain node if it takes [address], and shows the answer while the field still holds it.
  Future<bool> _checkAddress(String address) async {
    String? error;
    try {
      final res = await _orchestrator.coreRawCall('validateaddress', paramsJson: jsonEncode([address]));
      error = isValidAddressResult(res.resultJson) ? null : notParentChainAddress;
    } catch (e) {
      error = 'Cannot check the address: $e';
      if (address == _checkedAddress) {
        _addressCheck = null;
      }
    }
    if (address == _checkedAddress) {
      addressError = error;
      notifyListeners();
    }
    return error == null;
  }

  void _capAmount() {
    String currentInput = bitcoinAmountController.text;
    if (maxAmount != null && (double.tryParse(currentInput) != null && double.parse(currentInput) > maxAmount!)) {
      bitcoinAmountController.text = maxAmount.toString();
      bitcoinAmountController.selection = TextSelection.fromPosition(
        TextPosition(offset: bitcoinAmountController.text.length),
      );
    }
    notifyListeners();
  }

  Future<void> estimateSidechainFee() async {
    sidechainFee = await _rpc.sideEstimateFee();
    notifyListeners();
  }

  /// The withdrawal of [amount] with the fields of the form, or null with [withdrawError] or [addressError].
  Future<PegOut?> checkPegOut(double? amount) async {
    PegOut? fail(String error) {
      withdrawError = error;
      notifyListeners();
      return null;
    }

    if (withdrawError != null) {
      withdrawError = null;
      notifyListeners();
    }
    if (amount == null) {
      return fail('Invalid amount or fees not calculated');
    }
    final mainFee = mainchainFee;
    if (mainFee == null || mainFee <= 0) {
      return fail('Enter a mainchain fee');
    }

    if (sidechainFee == null) {
      await estimateSidechainFee();
      if (sidechainFee == null) {
        sidechainFee = 0.0001;
        notifyListeners();
      }
    }

    final address = nodeAddressOfNode(bitcoinAddressController.text);
    if (address.isEmpty) {
      return fail('Bitcoin address is required');
    }

    _addressTimer?.cancel();
    final check = _addressCheck ??= _checkAddress(address);
    return await check ? (address: address, amount: amount, sidechainFee: sidechainFee!, mainchainFee: mainFee) : null;
  }

  /// Sends [pegOut] and returns its TXID, or null with [withdrawError].
  Future<String?> sendPegOut(PegOut pegOut) async {
    setBusy(true);
    withdrawError = null;
    try {
      final txid = await _rpc.withdraw(
        pegOut.address,
        btcToSatoshi(pegOut.amount),
        btcToSatoshi(pegOut.sidechainFee),
        btcToSatoshi(pegOut.mainchainFee),
      );
      unawaited(_balanceProvider.fetch());
      unawaited(_transactionsProvider.fetch());
      return txid;
    } catch (error) {
      log.e('Could not execute withdrawal: ', error: error);
      withdrawError = error.toString();
      return null;
    } finally {
      setBusy(false);
    }
  }

  Future<void> executePegOut(BuildContext context) async {
    final pegOut = await checkPegOut(pegAmount);
    if (pegOut == null || !context.mounted) {
      return;
    }

    final confirmed = await showThemedDialog<bool>(
      context: context,
      builder: (context) => ConfirmWithdrawalDialog(
        address: displayAddress(pegOut.address),
        amount: pegOut.amount,
        sidechainFee: pegOut.sidechainFee,
        sidechainFeeRate: sidechainFeeRate,
        mainchainFee: pegOut.mainchainFee,
      ),
    );
    if (confirmed != true || !context.mounted) {
      return;
    }

    final txid = await sendPegOut(pegOut);
    if (!context.mounted) {
      return;
    }
    if (txid != null) {
      await successDialog(
        context: context,
        action: 'Withdraw to Parent Chain',
        title: 'Submitted withdraw successfully',
        subtitle: 'TXID: $txid',
      );
    } else {
      await errorDialog(
        context: context,
        action: 'Withdraw to Parent Chain',
        title: 'Could not execute withdrawal',
        subtitle: withdrawError ?? '',
      );
    }
  }

  void castHelp(BuildContext context) async {
    await showThemedDialog(
      context: context,
      builder: (BuildContext context) {
        return const DepositWithdrawHelp();
      },
    );
  }

  @override
  void dispose() {
    _addressTimer?.cancel();
    bitcoinAddressController.dispose();
    bitcoinAmountController.dispose();
    mainchainFeeController.dispose();
    labelController.dispose();
    _transactionsProvider.removeListener(_onChange);
    _balanceProvider.removeListener(_onChange);
    _addressProvider.removeListener(_onChange);
    super.dispose();
  }
}

class DepositTab extends StatelessWidget {
  const DepositTab({super.key});

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder.reactive(
      viewModelBuilder: () => ParentChainTabViewModel(),
      builder: (context, model, child) {
        return SailCard(
          title: 'Deposit from Parent Chain',
          subtitle: 'Deposit coins to the sidechain',
          error: model.depositError,
          widgetHeaderEnd: HelpButton(
            onPressed: () async => model.castHelp(context),
          ),
          child: SailColumn(
            spacing: SailStyleValues.padding12,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SailText.secondary13('Deposit to this address from the mainchain.'),
              SailRow(
                spacing: SailStyleValues.padding08,
                children: [
                  Expanded(
                    child: SailTextField(
                      loading: LoadingDetails(
                        enabled: model.depositAddress == null,
                        description: 'Waiting for ${model.sidechainName} to boot...',
                      ),
                      controller: TextEditingController(text: model.depositAddress),
                      hintText: 'Generating deposit address...',
                      readOnly: true,
                      suffixWidget: CopyButton(text: model.depositAddress ?? ''),
                    ),
                  ),
                  SailButton(
                    label: 'New',
                    variant: ButtonVariant.outline,
                    onPressed: model.newDepositAddress,
                  ),
                ],
              ),
              if (model.depositAddress != null) Center(child: _DepositQr(data: model.depositAddress!)),
            ],
          ),
        );
      },
    );
  }
}

class WithdrawTab extends ViewModelWidget<ParentChainTabViewModel> {
  const WithdrawTab({super.key});

  @override
  Widget build(BuildContext context, ParentChainTabViewModel viewModel) {
    final theme = SailTheme.of(context);

    return SailCard(
      title: 'Withdraw to Parent Chain',
      subtitle: 'Withdraw bitcoin from the sidechain to the parent chain',
      error: viewModel.withdrawError,
      widgetHeaderEnd: SailRowMenuButton(
        items: () => [
          SailMenuItem(
            onSelected: () {
              viewModel.bitcoinAddressController.clear();
              viewModel.bitcoinAmountController.clear();
              viewModel.labelController.clear();
            },
            child: SailText.primary13('Clear All'),
          ),
        ],
      ),
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SailTextField(
            label: 'Pay To',
            controller: viewModel.bitcoinAddressController,
            hintText: 'Enter a L1 bitcoin-address (e.g. 1NS17iag9jJgTHD1VXjvLCEnZuQ3rJDE9L)',
            errorText: viewModel.addressError,
            suffixWidget: PasteButton(
              onPaste: (text) {
                viewModel.bitcoinAddressController.text = text;
              },
            ),
          ),
          SailRow(
            spacing: SailStyleValues.padding12,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: NumericField(
                  label: 'Amount',
                  controller: viewModel.bitcoinAmountController,
                  suffixWidget: SailButton(
                    label: 'Max',
                    variant: ButtonVariant.link,
                    onPressed: () async {
                      if (viewModel.maxAmount != null) {
                        viewModel.bitcoinAmountController.text = viewModel.maxAmount.toString();
                      }
                    },
                  ),
                ),
              ),
              Expanded(
                child: NumericField(
                  label: 'Mainchain Fee',
                  controller: viewModel.mainchainFeeController,
                ),
              ),
            ],
          ),
          SailTextField(
            label: 'Label (Optional)',
            controller: viewModel.labelController,
            hintText: 'Enter a label',
          ),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: SailStyleValues.padding12,
              vertical: 10,
            ),
            decoration: BoxDecoration(
              color: theme.colors.background,
              borderRadius: theme.chrome.radius,
            ),
            child: SailColumn(
              spacing: 10,
              children: [
                _FeeRow(
                  label: 'Withdrawal Amount',
                  value: formatBitcoin(viewModel.pegAmount ?? 0),
                ),
                if (viewModel.sidechainFeeRate case final rate?)
                  _FeeRow(label: 'Network Fee', value: rate)
                else
                  _FeeRow(
                    label: 'Sidechain Fee',
                    value: formatBitcoin(viewModel.sidechainFee ?? 0),
                  ),
                _FeeRow(
                  label: 'Mainchain Fee',
                  value: formatBitcoin(viewModel.mainchainFee ?? 0),
                ),
                _FeeRow(
                  label: 'Total Cost',
                  value: formatBitcoin(
                    (viewModel.pegAmount ?? 0) + (viewModel.sidechainFee ?? 0) + (viewModel.mainchainFee ?? 0),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            width: double.infinity,
            child: SailButton(
              label: 'Withdraw',
              onPressed: () => viewModel.executePegOut(context),
              loading: viewModel.isBusy,
              disabled: viewModel.addressError == notParentChainAddress,
            ),
          ),
        ],
      ),
    );
  }
}

/// The error under Pay To when the parent chain does not take the address.
const notParentChainAddress = 'This is not a valid parent chain address.';

/// True when a validateaddress result says the address is valid.
bool isValidAddressResult(String resultJson) {
  final result = jsonDecode(resultJson);
  if (result is! Map<String, dynamic> || result['isvalid'] is! bool) {
    throw const FormatException('validateaddress gave no isvalid');
  }
  return result['isvalid'] as bool;
}

/// Shows a withdrawal before it goes out. Pops true when the user withdraws.
class ConfirmWithdrawalDialog extends StatelessWidget {
  final String address;
  final double amount;
  final double sidechainFee;

  /// Takes the place of [sidechainFee] when the sidechain sets its fee from a rate.
  final String? sidechainFeeRate;
  final double mainchainFee;

  const ConfirmWithdrawalDialog({
    super.key,
    required this.address,
    required this.amount,
    required this.sidechainFee,
    this.sidechainFeeRate,
    required this.mainchainFee,
  });

  @override
  Widget build(BuildContext context) {
    return SailDialog(
      title: 'Confirm Withdrawal',
      subtitle: 'Check the address before you withdraw. You cannot cancel a withdrawal.',
      withCloseButton: true,
      maxWidth: 480,
      action: SailDialogAction(label: 'Withdraw', onPressed: () async => Navigator.of(context).pop(true)),
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SailDetailGroup(
            title: 'Pay To',
            children: [
              SailText.primary13(formatBitcoin(amount), bold: true, monospace: true),
              SailText.secondary12(address, monospace: true),
            ],
          ),
          SailDetailGroup(
            children: [
              if (sidechainFeeRate case final rate?)
                SailDetailLine(label: 'Network Fee', value: rate, monospace: true)
              else
                SailDetailLine(label: 'Sidechain Fee', value: formatBitcoin(sidechainFee), monospace: true),
              SailDetailLine(label: 'Mainchain Fee', value: formatBitcoin(mainchainFee), monospace: true),
              SailDetailLine(
                label: 'Total',
                value: formatBitcoin(amount + sidechainFee + mainchainFee),
                monospace: true,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FeeRow extends StatelessWidget {
  final String label;
  final String value;

  const _FeeRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        SailText.primary13(label, color: theme.colors.textSecondary),
        SailText.primary13(value, monospace: true),
      ],
    );
  }
}

class _DepositQr extends StatelessWidget {
  final String data;

  const _DepositQr({required this.data});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return QrImageView(
      data: data,
      version: QrVersions.auto,
      size: 160,
      padding: const EdgeInsets.all(SailStyleValues.padding08),
      eyeStyle: QrEyeStyle(color: theme.colors.text, eyeShape: QrEyeShape.square),
      dataModuleStyle: QrDataModuleStyle(color: theme.colors.text),
      backgroundColor: theme.colors.backgroundSecondary,
    );
  }
}
