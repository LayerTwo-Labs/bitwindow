import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/chain_navigator.dart';
import 'package:zside/providers/cast_provider.dart';
import 'package:zside/providers/zside_provider.dart';
import 'package:zside/widgets/containers/dashboard_action_modal.dart';
import 'package:zside/widgets/v2_parts.dart';

/// What an action did: one line, and its operation or what happens next.
typedef ZSideDone = ({String title, String detail});

/// The time in which a melt shields all its coins.
const meltMinutes = 0.10;

/// Reads the balance and the coins again. No action waits for it.
void refreshZSideWallet() {
  unawaited(GetIt.I.get<SidechainBalanceProvider>().fetch());
  unawaited(GetIt.I.get<ZSideProvider>().fetch());
  unawaited(GetIt.I.get<SidechainTransactionsProvider>().fetch());
}

/// Moves [amount] of a transparent coin to the Z-address of the wallet.
Future<ZSideDone> shieldCoins(UnshieldedUTXO utxo, double amount) async {
  final rpc = GetIt.I.get<ZSideRPC>();
  final id = await rpc.shield(utxo, amount);
  refreshZSideWallet();
  final text = GetIt.I.get<FormatterProvider>().formatBTC(amount);
  return (title: 'Initiated shield of $text to your Z\u2011address', detail: 'OPID: $id');
}

/// Moves [amount] of a private coin to a transparent address.
Future<ZSideDone> deshieldCoins(ShieldedUTXO utxo, double amount) async {
  final rpc = GetIt.I.get<ZSideRPC>();
  final id = await rpc.deshield(utxo, amount);
  refreshZSideWallet();
  final text = GetIt.I.get<FormatterProvider>().formatBTC(amount);
  return (title: 'Initiated deshield of $text to ${utxo.address}', detail: 'OPID: $id');
}

class ShieldUTXOAction extends StatelessWidget {
  final UnshieldedUTXO utxo;

  const ShieldUTXOAction({super.key, required this.utxo});

  @override
  Widget build(BuildContext context) {
    return SailModal(
      constraints: const BoxConstraints(maxWidth: 540),
      child: SailCard(
        title: 'Shield Coins',
        withCloseButton: true,
        child: ShieldUTXOForm(utxo: utxo),
      ),
    );
  }
}

/// The Shield coins form, for a dialog or a side panel.
class ShieldUTXOForm extends StatelessWidget {
  final UnshieldedUTXO utxo;

  const ShieldUTXOForm({super.key, required this.utxo});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I<FormatterProvider>();

    return ViewModelBuilder.reactive(
      key: ValueKey(utxo.txid),
      viewModelBuilder: () => ShieldUTXOActionViewModel(utxo),
      builder: ((context, model, child) {
        return ListenableBuilder(
          listenable: formatter,
          builder: (context, child) => ActionForm(
            action: SailButton(
              label: 'Execute Shield',
              disabled: model.bitcoinAmountController.text.isEmpty,
              loading: model.isBusy,
              onPressed: () async {
                await model.executeShield(context, utxo);
              },
            ),
            children: [
              ZSideField(
                controller: model.bitcoinAmountController,
                hintText: 'How much do you want to shield?',
                suffixText: model.ticker,
                disabled: utxo.generated,
                bitcoinInput: true,
                autofocus: true,
              ),
              StaticActionField(
                label: 'Shield From',
                value: utxo.address,
              ),
              const StaticActionField(
                label: 'Shield To',
                value: 'Your Z-address',
              ),
              StaticActionField(
                label: 'Shield Fee',
                value: formatter.formatBTC(model.shieldFee),
              ),
              StaticActionField(
                label: 'Total Amount',
                value: model.totalBitcoinAmount,
              ),
              if (utxo.generated)
                const StaticActionInfo(
                  text: 'This is a coinbase output, and you must shield 100% of the amount',
                ),
            ],
          ),
        );
      }),
    );
  }
}

class ShieldUTXOActionViewModel extends BaseViewModel {
  final log = Logger(level: Level.debug);
  ZSideRPC get _rpc => GetIt.I.get<ZSideRPC>();
  ZSideProvider get _zsideProvider => GetIt.I.get<ZSideProvider>();
  ChainNavigator get _navigator => GetIt.I.get<ChainNavigator>();

  final bitcoinAmountController = TextEditingController();
  String get totalBitcoinAmount {
    final formatter = GetIt.I<FormatterProvider>();
    return formatter.formatBTC((double.tryParse(bitcoinAmountController.text) ?? 0) + shieldFee);
  }

  double get shieldFee => _zsideProvider.sideFee;
  String get ticker => _rpc.chain.ticker;
  double? get amount => double.tryParse(bitcoinAmountController.text);
  late double maxAmount;

  ShieldUTXOActionViewModel(UnshieldedUTXO utxo) {
    maxAmount = max(0, utxo.amount - shieldFee);
    bitcoinAmountController.addListener(_withMaxAmount);

    if (utxo.generated) {
      bitcoinAmountController.text = utxo.amount.toString();
    }
  }

  void _withMaxAmount() {
    String currentInput = bitcoinAmountController.text;

    if (double.tryParse(currentInput) != null && double.parse(currentInput) > maxAmount) {
      bitcoinAmountController.text = maxAmount.toString();
      bitcoinAmountController.selection = TextSelection.fromPosition(
        TextPosition(offset: bitcoinAmountController.text.length),
      );
    } else {
      notifyListeners();
    }
  }

  void shield(BuildContext context, UnshieldedUTXO utxo) async {
    setBusy(true);
    await executeShield(context, utxo);
    setBusy(false);
  }

  Future<void> executeShield(BuildContext context, UnshieldedUTXO utxo) async {
    if (amount == null) {
      log.e('shield amount was empty');
      return;
    }

    // Because the function is async, the view might disappear/unmount
    // by the time it's used. The linter doesn't like that, and wants
    // you to check whether the view is mounted before using it
    if (!context.mounted) {
      return;
    }

    log.i(
      'shielding utxo: $amount $ticker to ${utxo.address} with $shieldFee shield fee',
    );

    try {
      final done = await shieldCoins(utxo, amount!);

      if (!context.mounted) {
        return;
      }

      await successDialog(
        context: context,
        action: 'Initiated shield',
        title: done.title,
        subtitle: done.detail,
      );
      await _navigator.pop();
    } catch (error) {
      if (!context.mounted) {
        return;
      }

      await errorDialog(
        context: context,
        action: 'Shield Coins',
        title: 'Could not shield coins',
        subtitle: error.toString(),
      );
    }
  }

  @override
  void dispose() {
    super.dispose();
    bitcoinAmountController.removeListener(_withMaxAmount);
  }
}

class DeshieldUTXOAction extends StatelessWidget {
  final ShieldedUTXO utxo;

  const DeshieldUTXOAction({super.key, required this.utxo});

  @override
  Widget build(BuildContext context) {
    return SailModal(
      constraints: const BoxConstraints(maxWidth: 540),
      child: SailCard(
        title: 'Deshield Coins',
        withCloseButton: true,
        child: DeshieldUTXOForm(utxo: utxo),
      ),
    );
  }
}

/// The Deshield coins form, for a dialog or a side panel.
class DeshieldUTXOForm extends StatelessWidget {
  final ShieldedUTXO utxo;

  const DeshieldUTXOForm({super.key, required this.utxo});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I<FormatterProvider>();

    return ViewModelBuilder.reactive(
      key: ValueKey(utxo.txid),
      viewModelBuilder: () => DeshieldUTXOActionViewModel(utxo),
      builder: ((context, model, child) {
        return ListenableBuilder(
          listenable: formatter,
          builder: (context, child) => ActionForm(
            action: SailButton(
              label: 'Execute Deshield',
              disabled: model.bitcoinAmountController.text.isEmpty,
              loading: model.isBusy,
              onPressed: () async {
                await model.executeDeshield(context, utxo);
              },
            ),
            children: [
              ZSideField(
                controller: model.bitcoinAmountController,
                hintText: 'How much do you want to deshield?',
                suffixText: model.ticker,
                bitcoinInput: true,
                autofocus: true,
              ),
              const StaticActionField(
                label: 'Deshield From',
                value: 'Your Z-address',
              ),
              StaticActionField(
                label: 'Deshield To',
                value: model.deshieldAddress,
              ),
              StaticActionField(
                label: 'Deshield Fee',
                value: formatter.formatBTC(model.deshieldFee),
              ),
              StaticActionField(
                label: 'Total Amount',
                value: model.totalBitcoinAmount,
              ),
            ],
          ),
        );
      }),
    );
  }
}

class DeshieldUTXOActionViewModel extends BaseViewModel {
  final log = Logger(level: Level.debug);
  ZSideProvider get _zsideProvider => GetIt.I.get<ZSideProvider>();
  ChainNavigator get _navigator => GetIt.I.get<ChainNavigator>();
  ZSideRPC get _rpc => GetIt.I.get<ZSideRPC>();

  final bitcoinAmountController = TextEditingController();
  String get totalBitcoinAmount {
    final formatter = GetIt.I<FormatterProvider>();
    return formatter.formatBTC((double.tryParse(bitcoinAmountController.text) ?? 0) + deshieldFee);
  }

  double get deshieldFee => _zsideProvider.sideFee;
  String get ticker => _rpc.chain.ticker;
  double? get amount => double.tryParse(bitcoinAmountController.text);

  String deshieldAddress = '';
  late double maxAmount;

  DeshieldUTXOActionViewModel(ShieldedUTXO utxo) {
    maxAmount = max(0, utxo.amount - deshieldFee);
    bitcoinAmountController.addListener(_withMaxAmount);

    init();
  }

  void _withMaxAmount() {
    String currentInput = bitcoinAmountController.text;

    if (double.tryParse(currentInput) != null && double.parse(currentInput) > maxAmount) {
      bitcoinAmountController.text = maxAmount.toString();
      bitcoinAmountController.selection = TextSelection.fromPosition(
        TextPosition(offset: bitcoinAmountController.text.length),
      );
    } else {
      notifyListeners();
    }
  }

  void init() async {
    deshieldAddress = await _rpc.getSideAddress();
    notifyListeners();
  }

  void deshield(BuildContext context, ShieldedUTXO utxo) async {
    setBusy(true);
    await executeDeshield(context, utxo);
    setBusy(false);
  }

  Future<void> executeDeshield(BuildContext context, ShieldedUTXO utxo) async {
    if (amount == null) {
      log.e('deshield amount was empty');
      return;
    }

    // Because the function is async, the view might disappear/unmount
    // by the time it's used. The linter doesn't like that, and wants
    // you to check whether the view is mounted before using it
    if (!context.mounted) {
      return;
    }

    log.i(
      'deshielding utxo: $amount $ticker to ${utxo.address} with $deshieldFee deshield fee',
    );

    try {
      final done = await deshieldCoins(utxo, amount!);

      if (!context.mounted) {
        return;
      }

      await successDialog(
        context: context,
        action: 'Initiated deshield',
        title: done.title,
        subtitle: done.detail,
      );
      await _navigator.pop();
    } catch (error) {
      if (!context.mounted) {
        return;
      }

      await errorDialog(
        context: context,
        action: 'Deshield Coins',
        title: 'Could not deshield coins',
        subtitle: error.toString(),
      );
    }
  }

  @override
  void dispose() {
    super.dispose();
    bitcoinAmountController.removeListener(_withMaxAmount);
  }
}

class MeltAction extends StatelessWidget {
  final bool doEverythingMode;

  const MeltAction({
    super.key,
    required this.doEverythingMode,
  });

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I<FormatterProvider>();

    return ViewModelBuilder.reactive(
      viewModelBuilder: () => MeltActionViewModel(),
      builder: ((context, model, child) {
        return ListenableBuilder(
          listenable: formatter,
          builder: (context, child) => SingleChildScrollView(
            child: DashboardActionModal(
              doEverythingMode ? 'Do Everything for Me' : 'Melt UTXOs',
              endActionButton: SailButton(
                label: doEverythingMode ? 'Execute Melt, Then Cast' : 'Execute Melt',
                loading: model.isBusy,
                onPressed: () async {
                  model.melt(
                    context,
                    castAfterCompletion: doEverythingMode,
                  );
                },
              ),
              children: [
                if (doEverythingMode)
                  const DetailNote(
                    '"Do Everything for Me" will first melt all your coins, then cast them. The entire process can take up to 7 days.',
                  ),
                const StaticActionField(
                  label: 'Melt To',
                  value: 'Your Z-address',
                ),
                StaticActionField(
                  label: 'Melt From',
                  value:
                      // extract address, then join on a newline
                      model.meltableUTXOs.map((utxo) => utxo.address).join('\n'),
                ),
                StaticActionField(
                  label: 'Melt Fee',
                  value: formatter.formatBTC(model.meltFee),
                ),
                StaticActionField(
                  label: 'Melt Amount',
                  value: formatter.formatBTC(model.meltAmount),
                ),
                StaticActionField(
                  label: 'Total Amount',
                  value: formatter.formatBTC(model.totalBitcoinAmount),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }
}

class MeltActionViewModel extends BaseViewModel {
  final log = Logger(level: Level.debug);
  ChainNavigator get _navigator => GetIt.I.get<ChainNavigator>();
  ZSideRPC get _rpc => GetIt.I.get<ZSideRPC>();
  ZSideProvider get _zsideProvider => GetIt.I.get<ZSideProvider>();
  CastProvider get _castProvider => GetIt.I.get<CastProvider>();

  final bitcoinAmountController = TextEditingController();

  double get shieldFee => _zsideProvider.sideFee;
  String get ticker => _rpc.chain.ticker;
  double get totalBitcoinAmount => (meltAmount + meltFee);
  List<UnshieldedUTXO> get meltableUTXOs =>
      _zsideProvider.unshieldedUTXOs.where((utxo) => utxo.amount > zsideFee).toList();
  double get meltAmount =>
      _zsideProvider.unshieldedUTXOs.map((entry) => entry.amount).fold(0.0, (value, element) => value + element) -
      meltFee;
  double get meltFee => (_zsideProvider.sideFee * meltableUTXOs.length);

  MeltActionViewModel() {
    bitcoinAmountController.addListener(notifyListeners);
  }

  /// Schedules a shield of each meltable coin.
  Future<ZSideDone> start() async {
    log.i(
      'melting ${meltableUTXOs.length} utxos: $meltAmount $ticker to with $shieldFee shield fee',
    );
    final willMeltAt = await _zsideProvider.melt(meltableUTXOs, meltMinutes);
    refreshZSideWallet();
    return (
      title:
          'You will shield ${meltableUTXOs.length} coins for a total of ${GetIt.I<FormatterProvider>().formatBTC(totalBitcoinAmount)} to your Z-address',
      detail: 'Will complete melt in ${willMeltAt.join(', ')} seconds.',
    );
  }

  /// Schedules the melt, then casts its coins when it ends.
  Future<ZSideDone> startEverything() async {
    final amount = meltAmount;
    final done = await start();
    _castProvider.castWhenMeltCompleted(amount);
    return done;
  }

  void melt(BuildContext context, {bool castAfterCompletion = false}) async {
    setBusy(true);
    await _initiateMelt(context, castAfterCompletion: castAfterCompletion);
    setBusy(false);
  }

  Future<void> _initiateMelt(BuildContext context, {bool castAfterCompletion = false}) async {
    // Because the function is async, the view might disappear/unmount
    // by the time it's used. The linter doesn't like that, and wants
    // you to check whether the view is mounted before using it
    if (!context.mounted) {
      return;
    }

    try {
      final done = await start();

      if (!context.mounted) {
        return;
      }

      await successDialog(
        context: context,
        action: 'Initiated melt',
        title: done.title,
        subtitle: done.detail,
      );
      // also pop the info modal
      await _navigator.pop();
      if (castAfterCompletion) {
        _castProvider.castWhenMeltCompleted(meltAmount);
      }
    } catch (error) {
      if (!context.mounted) {
        return;
      }

      await errorDialog(
        context: context,
        action: 'Melt coins',
        title: 'Could not melt coins',
        subtitle: error.toString(),
      );
    }
  }

  @override
  void dispose() {
    super.dispose();
    bitcoinAmountController.removeListener(notifyListeners);
  }
}

class MeltSingleUTXOAction extends StatelessWidget {
  final UnshieldedUTXO utxo;

  const MeltSingleUTXOAction({
    super.key,
    required this.utxo,
  });

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I<FormatterProvider>();

    return ViewModelBuilder.reactive(
      viewModelBuilder: () => MeltSingleUTXOActionViewModel(utxo: utxo),
      builder: ((context, model, child) {
        return ListenableBuilder(
          listenable: formatter,
          builder: (context, child) => DashboardActionModal(
            'Melt Single UTXO',
            endActionButton: SailButton(
              label: 'Execute Melt',
              loading: model.isBusy,
              onPressed: () async {
                model.melt(context, utxo);
              },
            ),
            children: [
              StaticActionField(
                label: 'Shield From',
                value: utxo.address,
              ),
              const StaticActionField(
                label: 'Shield To',
                value: 'Your Z-address',
              ),
              StaticActionField(
                label: 'Cast Amount',
                value: formatter.formatBTC(model.castAmount),
              ),
              StaticActionField(
                label: 'Cast Fee',
                value: formatter.formatBTC(model.shieldFee),
              ),
              StaticActionField(
                label: 'Total Amount',
                value: model.totalBitcoinAmount,
              ),
            ],
          ),
        );
      }),
    );
  }
}

class MeltSingleUTXOActionViewModel extends BaseViewModel {
  final log = Logger(level: Level.debug);
  ZSideProvider get _zsideProvider => GetIt.I.get<ZSideProvider>();
  ChainNavigator get _navigator => GetIt.I.get<ChainNavigator>();
  ZSideRPC get _rpc => GetIt.I.get<ZSideRPC>();

  final UnshieldedUTXO utxo;

  String get totalBitcoinAmount {
    final formatter = GetIt.I<FormatterProvider>();
    return formatter.formatBTC(castAmount + shieldFee);
  }

  String get ticker => _rpc.chain.ticker;
  double get shieldFee => _zsideProvider.sideFee;
  double get castAmount => utxo.amount - shieldFee;

  MeltSingleUTXOActionViewModel({required this.utxo});

  void melt(BuildContext context, UnshieldedUTXO utxo) async {
    if (!context.mounted) {
      return;
    }

    log.i(
      'melting utxo: $castAmount $ticker to ${utxo.address} with $shieldFee shield fee',
    );

    try {
      setBusy(true);

      final shieldID = await _rpc.shield(
        utxo,
        castAmount,
      );
      log.i('melt operation ID: $shieldID');

      refreshZSideWallet();

      if (!context.mounted) {
        return;
      }

      await successDialog(
        context: context,
        action: 'Initiated melt',
        title: 'Initiated melt of $castAmount $ticker to your Z-address',
        subtitle: 'OPID: $shieldID',
      );
      // also pop the info modal
      await _navigator.pop();
    } catch (error) {
      if (!context.mounted) {
        return;
      }

      await errorDialog(
        context: context,
        action: 'Cast coins',
        title: 'Could not cast coins',
        subtitle: error.toString(),
      );
    } finally {
      setBusy(false);
    }
  }
}

class CastAction extends StatelessWidget {
  const CastAction({super.key});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I<FormatterProvider>();

    return ViewModelBuilder.reactive(
      viewModelBuilder: () => CastActionViewModel(),
      builder: ((context, model, child) {
        return ListenableBuilder(
          listenable: formatter,
          builder: (context, child) => SingleChildScrollView(
            child: DashboardActionModal(
              'Cast UTXOs',
              endActionButton: SailButton(
                label: 'Execute Cast',
                loading: model.isBusy,
                onPressed: () async {
                  model.cast(context);
                },
              ),
              children: [
                const StaticActionField(
                  label: 'Deshield To',
                  value: 'Various transparent addresses',
                ),
                StaticActionField(
                  label: 'Deshield from (txid)',
                  value:
                      // extract address, then join on a newline
                      model.castableUTXOs.map((utxo) => utxo.txid).join('\n'),
                ),
                StaticActionField(
                  label: 'Cast Fee',
                  value: formatter.formatBTC(model.castAllFee.toDouble()),
                ),
                StaticActionField(
                  label: 'Cast Amount',
                  value: formatter.formatBTC(model.castAmount.toDouble()),
                ),
                StaticActionField(
                  label: 'Total Amount',
                  value: formatter.formatBTC(model.totalBitcoinAmount),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }
}

class CastActionViewModel extends BaseViewModel {
  final log = Logger(level: Level.debug);
  CastProvider get _castProvider => GetIt.I.get<CastProvider>();
  ChainNavigator get _navigator => GetIt.I.get<ChainNavigator>();
  ZSideRPC get _rpc => GetIt.I.get<ZSideRPC>();
  ZSideProvider get _zsideProvider => GetIt.I.get<ZSideProvider>();

  String get ticker => _rpc.chain.ticker;
  double get shieldFee => _zsideProvider.sideFee;
  List<PendingDeshield> get includedInBundle {
    final List<PendingDeshield> bundles = [];

    for (final utxo in _zsideProvider.shieldedUTXOs) {
      final utxoBundle = _castProvider.findBillsForAmount(utxo);
      if (utxoBundle != null) {
        bundles.addAll(utxoBundle);
      }
    }

    return bundles;
  }

  // cant cast utxo with less than cast fee
  List<ShieldedUTXO> get castableUTXOs =>
      _zsideProvider.shieldedUTXOs.where((element) => element.amount > castFee).toList();
  num get castFee => _rpc.numUTXOsPerCast * shieldFee;
  num get castAllFee => castFee * castableUTXOs.length;
  num get castAmount => includedInBundle.map((e) => e.amount).fold(0.0, (sum, fee) => sum + fee);
  double get totalBitcoinAmount => (castAmount + castFee).toDouble();

  CastActionViewModel();

  /// Adds each castable coin to the next bills.
  ZSideDone start() {
    log.i(
      'casting ${_zsideProvider.shieldedUTXOs.length} utxos: $castAmount $ticker to with $castFee cast fee',
    );
    final bundles = <PendingDeshield>[];
    for (final utxo in _zsideProvider.shieldedUTXOs) {
      final utxoBundle = _castProvider.findBillsForAmount(utxo);
      if (utxoBundle == null) {
        continue;
      }
      bundles.addAll(utxoBundle);
      log.i(
        'casting utxo to bills of power ${utxoBundle.map((e) => e.amount).join(' $ticker, ')}',
      );
      _castProvider.addPendingUTXO(utxoBundle, utxo: utxo);
    }
    refreshZSideWallet();
    return (
      title:
          'You will cast ${_zsideProvider.shieldedUTXOs.length} coins for a total of ${GetIt.I<FormatterProvider>().formatBTC(totalBitcoinAmount)} to your Z-address',
      detail:
          'Will cast to ${bundles.length} new unique UTXOs.\n\nDont close the application until you have no shielded coins left in your wallet.',
    );
  }

  void cast(BuildContext context) async {
    setBusy(true);
    await _initiateCast(context);
    setBusy(false);
  }

  Future<void> _initiateCast(BuildContext context) async {
    // Because the function is async, the view might disappear/unmount
    // by the time it's used. The linter doesn't like that, and wants
    // you to check whether the view is mounted before using it
    if (!context.mounted) {
      return;
    }

    try {
      final done = start();

      if (!context.mounted) {
        return;
      }

      await successDialog(
        context: context,
        action: 'Cast UTXOs',
        title: done.title,
        subtitle: done.detail,
      );
      // also pop the info modal
      await _navigator.pop();
    } catch (error) {
      if (!context.mounted) {
        return;
      }

      await errorDialog(
        context: context,
        action: 'Cast coins',
        title: 'Could not cast coins',
        subtitle: error.toString(),
      );
    }
  }
}

/// What melting is: the question, then the answer.
const meltHelpTexts = [
  'What Is Melting?',
  'Melting shields your transparent UTXOs, but does it in a way to preserve your privacy.',
  'It does this by making sure there is no change when you shield coins to your z-address.',
  'Just like cast, melting gives you ultra-secure ultra-user-friendly “click button”-level coin anonymization.',
  'You can melt per-UTXO, or all UTXOs at once. Both strategies makes sure to spend the full amount of the UTXO, leaving you with no change, or dust.',
  "Together with cast, it's a great way to anonymize your coins.",
  'When melting all your coins, you set the max time that you want the melt to take. The application automatically selects a timeout per UTXO, and makes sure to shield at that specific time. This furthers your privacy by not pegging you to a specific timezone.',
  'Because this version uses test money, the melting frequency is much faster than in a real-world scenario. Here, it takes minutes, while with real money it would take days.',
  'Read more here: https://www.truthcoin.info/blog/zside-meltcast/',
];

/// What casting is: the question, then the answer.
List<String> get castHelpTexts {
  String coins(double amount) => formatBitcoin(amount);
  return [
    'What Is Casting?',
    'Casting gives you ultra-secure ultra-user-friendly “click button”-level coin anonymization.',
    'Casting lets you deshield your coins in predefined amounts, at predefined times. The amounts are the same as everyone else that uses ZSide, making it impossible to match your inputs & outputs when moving coins from shielded to non-shielded.',
    'The amounts are powers of two, starting at 1, e.g: ${coins(0.00000001)}, ${coins(0.00000002)}, ${coins(0.00000004)}, ${coins(0.00000008)} etc.',
    'For example, ${coins(0.75)} will be withdrawn in 4 UTXOs. 1x${coins(0.67108864)}, 1x${coins(0.04194304)}, 1x${coins(0.02097152)} and 1x${coins(0.01048576)}. That sums to ${coins(0.74448896)}, which is 99.26% of ${coins(0.75)}.',
    'The residual ${coins(0.00551104)} will stay un-withdrawn, in your z-address on the sidechain, to be withdrawn later.',
    'Read more here: https://www.truthcoin.info/blog/zside-meltcast/',
  ];
}

List<Widget> _helpParts(List<String> texts) => [
  QuestionTitle(texts.first),
  for (final text in texts.skip(1)) QuestionText(text),
];

class CastHelp extends StatelessWidget {
  const CastHelp({super.key});

  @override
  Widget build(BuildContext context) => ZSideHelpDialog(title: 'Cast Help', children: _helpParts(castHelpTexts));
}

class MeltHelp extends StatelessWidget {
  const MeltHelp({super.key});

  @override
  Widget build(BuildContext context) => ZSideHelpDialog(title: 'Melt Help', children: _helpParts(meltHelpTexts));
}

class MeltAndCastHelp extends StatelessWidget {
  const MeltAndCastHelp({super.key});

  @override
  Widget build(BuildContext context) {
    return ZSideHelpDialog(
      title: "What's going on?",
      children: [
        const QuestionText(
          'On this page, you can "melt" and "cast" your UTXOs. The diagram below explains the process.',
        ),
        const SailSpacing(SailStyleValues.padding20),
        SailSVG.png(
          SailPNGAsset.meltCastDiagram,
          width: MediaQuery.of(context).size.width,
        ),
        const SailSpacing(SailStyleValues.padding20),
        ..._helpParts(meltHelpTexts),
        const SailSpacing(SailStyleValues.padding20),
        ..._helpParts(castHelpTexts),
      ],
    );
  }
}

bool isCastAmount(double amount) {
  if (amount > 21990.2325) {
    return false;
  }

  final satAmount = btcToSatoshi(amount);
  if (satAmount <= 0) return false;

  // This checks if satAmount is a power of 2.
  // It does this by using a bitwise operation:
  // If satAmount is a power of 2, it will have only one '1' bit.
  // Subtracting 1 from it will flip all lower bits to '1'.
  // The bitwise AND of these two numbers will be 0 only for powers of 2.
  return (satAmount & (satAmount - 1)) == 0;
}

Color? getCastColor(double amount, SailColor colors) {
  final isCasted = isCastAmount(amount);

  return isCasted ? colors.success : null;
}

const consolidateTransparentText =
    'This sends all transparent coins to a new address in your wallet, merging them into a single UTXO.';
const consolidateShieldedText =
    'This sends all private coins to a new shielded address in your wallet, merging them into a single note.';

/// Merges all coins of one kind into one.
abstract class ConsolidateViewModel extends BaseViewModel {
  double get fee => zsideFee;
  int get utxoCount;
  double get totalAmount;
  double get sendAmount => max(0, totalAmount - fee);

  /// Sends all the coins to a new address of the wallet.
  Future<ZSideDone> start();
}

/// Consolidates all transparent UTXOs to a single new transparent address
class ConsolidateTransparentAction extends StatelessWidget {
  const ConsolidateTransparentAction({super.key});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I<FormatterProvider>();

    return ViewModelBuilder.reactive(
      viewModelBuilder: () => ConsolidateTransparentViewModel(),
      builder: ((context, model, child) {
        return ListenableBuilder(
          listenable: formatter,
          builder: (context, child) => DashboardActionModal(
            'Consolidate Transparent UTXOs',
            endActionButton: SailButton(
              label: 'Consolidate',
              loading: model.isBusy,
              disabled: model.utxoCount == 0 || model.sendAmount <= 0,
              onPressed: () async => model.consolidate(context),
            ),
            children: [
              StaticActionField(
                label: 'UTXOs to Merge',
                value: '${model.utxoCount}',
              ),
              StaticActionField(
                label: 'Total Amount',
                value: formatter.formatBTC(model.totalAmount),
              ),
              StaticActionField(
                label: 'Fee',
                value: formatter.formatBTC(model.fee),
              ),
              StaticActionField(
                label: 'You Will Receive',
                value: formatter.formatBTC(model.sendAmount),
              ),
              const StaticActionInfo(text: consolidateTransparentText),
            ],
          ),
        );
      }),
    );
  }
}

class ConsolidateTransparentViewModel extends ConsolidateViewModel {
  final log = Logger(level: Level.debug);
  ZSideRPC get _rpc => GetIt.I.get<ZSideRPC>();
  ZSideProvider get _zsideProvider => GetIt.I.get<ZSideProvider>();
  ChainNavigator get _navigator => GetIt.I.get<ChainNavigator>();

  String get ticker => _rpc.chain.ticker;
  List<UnshieldedUTXO> get utxos => _zsideProvider.unshieldedUTXOs;
  @override
  int get utxoCount => utxos.length;
  @override
  double get totalAmount => utxos.fold(0.0, (sum, u) => sum + u.amount);

  ConsolidateTransparentViewModel() {
    _zsideProvider.addListener(notifyListeners);
  }

  @override
  Future<ZSideDone> start() async {
    final address = await _rpc.getNewTransparentAddress();
    final txid = await _rpc.sendTransparent(
      address,
      btcToSatoshi(sendAmount).toDouble(),
      btcToSatoshi(fee).toDouble(),
    );
    log.i('Consolidated transparent UTXOs: $txid');
    refreshZSideWallet();
    return (title: 'Consolidated $utxoCount transparent UTXOs', detail: 'TXID: $txid');
  }

  Future<void> consolidate(BuildContext context) async {
    if (sendAmount <= 0) return;
    if (!context.mounted) return;

    setBusy(true);

    try {
      final done = await start();

      if (!context.mounted) return;

      await successDialog(
        context: context,
        action: 'Consolidate',
        title: done.title,
        subtitle: done.detail,
      );

      await _navigator.pop();
    } catch (e) {
      if (!context.mounted) return;
      await errorDialog(
        context: context,
        action: 'Consolidate',
        title: 'Could not consolidate',
        subtitle: e.toString(),
      );
    } finally {
      setBusy(false);
    }
  }

  @override
  void dispose() {
    _zsideProvider.removeListener(notifyListeners);
    super.dispose();
  }
}

/// Consolidates all shielded UTXOs to a single new shielded address
class ConsolidateShieldedAction extends StatelessWidget {
  const ConsolidateShieldedAction({super.key});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I<FormatterProvider>();

    return ViewModelBuilder.reactive(
      viewModelBuilder: () => ConsolidateShieldedViewModel(),
      builder: ((context, model, child) {
        return ListenableBuilder(
          listenable: formatter,
          builder: (context, child) => DashboardActionModal(
            'Consolidate Private UTXOs',
            endActionButton: SailButton(
              label: 'Consolidate',
              loading: model.isBusy,
              disabled: model.utxoCount == 0 || model.sendAmount <= 0,
              onPressed: () async => model.consolidate(context),
            ),
            children: [
              StaticActionField(
                label: 'Notes to Merge',
                value: '${model.utxoCount}',
              ),
              StaticActionField(
                label: 'Total Amount',
                value: formatter.formatBTC(model.totalAmount),
              ),
              StaticActionField(
                label: 'Fee',
                value: formatter.formatBTC(model.fee),
              ),
              StaticActionField(
                label: 'You Will Receive',
                value: formatter.formatBTC(model.sendAmount),
              ),
              const StaticActionInfo(text: consolidateShieldedText),
            ],
          ),
        );
      }),
    );
  }
}

class ConsolidateShieldedViewModel extends ConsolidateViewModel {
  final log = Logger(level: Level.debug);
  ZSideRPC get _rpc => GetIt.I.get<ZSideRPC>();
  ZSideProvider get _zsideProvider => GetIt.I.get<ZSideProvider>();
  ChainNavigator get _navigator => GetIt.I.get<ChainNavigator>();

  String get ticker => _rpc.chain.ticker;
  List<ShieldedUTXO> get utxos => _zsideProvider.shieldedUTXOs;
  @override
  int get utxoCount => utxos.length;
  @override
  double get totalAmount => utxos.fold(0.0, (sum, u) => sum + u.amount);

  ConsolidateShieldedViewModel() {
    _zsideProvider.addListener(notifyListeners);
  }

  @override
  Future<ZSideDone> start() async {
    final address = await _rpc.getNewShieldedAddress();
    final txid = await _rpc.sendShielded(
      address,
      btcToSatoshi(sendAmount).toDouble(),
      btcToSatoshi(fee).toDouble(),
    );
    log.i('Consolidated shielded UTXOs: $txid');
    refreshZSideWallet();
    return (title: 'Consolidated $utxoCount private notes', detail: 'TXID: $txid');
  }

  Future<void> consolidate(BuildContext context) async {
    if (sendAmount <= 0) return;
    if (!context.mounted) return;

    setBusy(true);

    try {
      final done = await start();

      if (!context.mounted) return;

      await successDialog(
        context: context,
        action: 'Consolidate',
        title: done.title,
        subtitle: done.detail,
      );

      await _navigator.pop();
    } catch (e) {
      if (!context.mounted) return;
      await errorDialog(
        context: context,
        action: 'Consolidate',
        title: 'Could not consolidate',
        subtitle: e.toString(),
      );
    } finally {
      setBusy(false);
    }
  }

  @override
  void dispose() {
    _zsideProvider.removeListener(notifyListeners);
    super.dispose();
  }
}
