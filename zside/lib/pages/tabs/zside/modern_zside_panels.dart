import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:zside/pages/tabs/zside/zside_bill_page.dart';
import 'package:zside/pages/tabs/zside/zside_melt_cast_page.dart';
import 'package:zside/providers/cast_provider.dart';
import 'package:zside/providers/zside_provider.dart';
import 'package:zside/widgets/containers/tabs/zside_tab_widgets.dart';

/// Closes the panel that got it.
typedef ClosePanel = Future<void> Function();

const _toZAddress = 'Your Z-address';

/// [btc] in the unit of the app.
String zsideAmount(double btc) => GetIt.I.get<FormatterProvider>().formatBTC(btc);

/// The local day and clock of a step that waits, such as "Tomorrow 04:10". [inSentence] writes "tomorrow 04:10".
String zsideRunTime(DateTime time, {bool inSentence = false}) {
  final now = DateTime.now();
  final local = time.toLocal();
  final tomorrow = DateTime(local.year, local.month, local.day) == DateTime(now.year, now.month, now.day + 1);
  final day = tomorrow ? 'Tomorrow' : formatDay(local);
  final word = inSentence && const {'Today', 'Tomorrow', 'Yesterday'}.contains(day) ? day.toLowerCase() : day;
  return '$word ${formatClock(local)}';
}

/// A panel that does one thing: its rows, its button, then the error or what it did.
class ZSideTaskPanel extends StatefulWidget {
  final String title;
  final ClosePanel close;
  final List<SailMenuEntity> Function(BuildContext context)? menuItems;
  final String action;

  /// Rebuilds the rows, next to the coins and the unit of the app.
  final Listenable? listenable;

  /// Says why the button is dim. Null shows nothing.
  final String? Function()? problem;

  /// Null dims the button.
  final Future<ZSideDone> Function()? Function() run;
  final List<Widget> Function(BuildContext context) children;

  const ZSideTaskPanel({
    super.key,
    required this.title,
    required this.close,
    this.menuItems,
    required this.action,
    this.listenable,
    this.problem,
    required this.run,
    required this.children,
  });

  @override
  State<ZSideTaskPanel> createState() => _ZSideTaskPanelState();
}

class _ZSideTaskPanelState extends State<ZSideTaskPanel> {
  ZSideDone? _done;
  String? _error;
  bool _busy = false;

  Future<void> _run(Future<ZSideDone> Function() run) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final done = await run();
      if (mounted) {
        setState(() => _done = done);
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = '$error');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_done case final done?) {
      return ModernPanel(
        title: widget.title,
        close: widget.close,
        footer: ModernButton('Done', onPressed: widget.close),
        children: [
          ModernDone(
            title: done.title,
            rows: [
              SailTappable(
                key: const ValueKey('done_detail'),
                onTap: () => copyValue(context, 'Details', done.detail),
                child: ModernText(done.detail, maxLines: 8, color: SailTheme.of(context).colors.textSecondary),
              ),
            ],
          ),
        ],
      );
    }
    return ListenableBuilder(
      listenable: Listenable.merge([
        GetIt.I.get<ZSideProvider>(),
        GetIt.I.get<FormatterProvider>(),
        widget.listenable,
      ]),
      builder: (context, _) {
        final run = widget.run();
        final problem = widget.problem?.call();
        return ModernPanel(
          title: widget.title,
          close: widget.close,
          locked: _busy,
          menuItems: widget.menuItems == null ? null : () => widget.menuItems!(context),
          footer: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (problem ?? _error case final error?) ModernFormError(error),
              ModernTaskButton(widget.action, onPressed: run == null ? null : () => _run(run)),
            ],
          ),
          children: widget.children(context),
        );
      },
    );
  }
}

/// The form for an amount of one coin: how much, from where, to where, and the fee.
class _CoinForm extends StatefulWidget {
  final String title;
  final ClosePanel close;
  final double coin;
  final String amountLabel;

  /// The coin moves as a whole.
  final bool whole;
  final String wholeNote;
  final Future<ZSideDone> Function(double amount) move;
  final List<Widget> Function(double fee) rows;

  const _CoinForm({
    super.key,
    required this.title,
    required this.close,
    required this.coin,
    required this.amountLabel,
    this.whole = false,
    this.wholeNote = '',
    required this.move,
    required this.rows,
  });

  @override
  State<_CoinForm> createState() => _CoinFormState();
}

class _CoinFormState extends State<_CoinForm> {
  final AmountController _amount = AmountController();

  double get _fee => GetIt.I.get<ZSideProvider>().sideFee;
  int get _maxSats => btcToSatoshi(max(0, widget.coin - _fee));
  int? get _sats => widget.whole ? _maxSats : _amount.sats;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ZSideTaskPanel(
    title: widget.title,
    close: widget.close,
    action: widget.title,
    listenable: _amount,
    problem: () => (_sats ?? 0) > _maxSats ? 'The most is ${zsideAmount(satoshiToBTC(_maxSats))}' : null,
    run: () {
      final sats = _sats ?? 0;
      return sats <= 0 || sats > _maxSats ? null : () => widget.move(satoshiToBTC(sats));
    },
    children: (context) => [
      if (widget.whole) ...[
        ModernBigValue(zsideAmount(satoshiToBTC(_maxSats))),
        ModernNote(widget.wholeNote),
      ] else
        ModernAmountField(controller: _amount, maxSats: _maxSats, label: widget.amountLabel),
      ...widget.rows(_fee),
      ModernSumRow('Total Amount', zsideAmount(satoshiToBTC(_sats ?? 0) + _fee)),
    ],
  );
}

/// The list of coins that an action can start with.
class _CoinPicker<T> extends StatelessWidget {
  final String title;
  final String emptyText;
  final SailSVGAsset icon;
  final ClosePanel close;
  final List<T> Function() coins;
  final (double amount, String address) Function(T coin) of;
  final Widget Function(T coin) form;

  const _CoinPicker({
    required this.title,
    required this.emptyText,
    required this.icon,
    required this.close,
    required this.coins,
    required this.of,
    required this.form,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([GetIt.I.get<ZSideProvider>(), GetIt.I.get<FormatterProvider>()]),
    builder: (context, _) {
      final coins = this.coins();
      return ModernPanel(
        title: title,
        close: close,
        children: [
          if (coins.isEmpty) ModernEmpty(emptyText) else const ModernNote('Select a coin'),
          for (final coin in coins)
            ModernRow(
              icon: icon,
              title: zsideAmount(of(coin).$1),
              subtitle: shortId(of(coin).$2),
              onTap: () async => ModernPanelStack.of(context).push((_) => form(coin)),
            ),
        ],
      );
    },
  );
}

/// Moves a transparent coin to the Z-address. No [coin] shows the coins first.
class ShieldPanel extends StatelessWidget {
  final UnshieldedUTXO? coin;
  final ClosePanel close;

  const ShieldPanel({super.key, this.coin, required this.close});

  Widget _form(UnshieldedUTXO coin) => _CoinForm(
    key: ValueKey(coin.txid),
    title: 'Shield',
    close: close,
    coin: coin.amount,
    amountLabel: 'To Shield',
    whole: coin.generated,
    wholeNote: 'This is a coinbase output, and you must shield 100% of the amount',
    move: (amount) => shieldCoins(coin, amount),
    rows: (fee) => [
      _CopyRow('Shield From', coin.address),
      const ModernSumRow('Shield To', _toZAddress),
      _CopyRow('TXID', coin.txid),
      ModernSumRow('Confirmations', '${coin.confirmations}'),
      ModernSumRow('Shield Fee', zsideAmount(fee)),
    ],
  );

  @override
  Widget build(BuildContext context) => switch (coin) {
    final coin? => _form(coin),
    null => ModernPanelStack(
      home: (_) => _CoinPicker<UnshieldedUTXO>(
        title: 'Shield',
        emptyText: 'No transparent UTXOs',
        icon: SailSVGAsset.coins,
        close: close,
        coins: () => GetIt.I.get<ZSideProvider>().unshieldedUTXOs,
        of: (coin) => (coin.amount, coin.address),
        form: _form,
      ),
    ),
  };
}

/// Moves a private coin to a transparent address. No [coin] shows the coins first.
class DeshieldPanel extends StatefulWidget {
  final ShieldedUTXO? coin;
  final ClosePanel close;

  const DeshieldPanel({super.key, this.coin, required this.close});

  @override
  State<DeshieldPanel> createState() => _DeshieldPanelState();
}

class _DeshieldPanelState extends State<DeshieldPanel> {
  late final Future<String> _address = GetIt.I.get<ZSideRPC>().getSideAddress();

  Widget _form(ShieldedUTXO coin) => _CoinForm(
    key: ValueKey(coin.txid),
    title: 'Deshield',
    close: widget.close,
    coin: coin.amount,
    amountLabel: 'To Deshield',
    move: (amount) => deshieldCoins(coin, amount),
    rows: (fee) => [
      const ModernSumRow('Deshield From', _toZAddress),
      FutureBuilder(
        future: _address,
        builder: (context, address) => switch ((address.error, address.data)) {
          (final error?, _) => ModernCardError('$error'),
          (_, final address?) => _CopyRow('Deshield To', address),
          _ => const ModernSumRow('Deshield To', '…'),
        },
      ),
      _CopyRow('TXID', coin.txid),
      ModernSumRow('Confirmations', '${coin.confirmations}'),
      ModernSumRow('Deshield Fee', zsideAmount(fee)),
    ],
  );

  @override
  Widget build(BuildContext context) => switch (widget.coin) {
    final coin? => _form(coin),
    null => ModernPanelStack(
      home: (_) => _CoinPicker<ShieldedUTXO>(
        title: 'Deshield',
        emptyText: 'No private UTXOs',
        icon: SailSVGAsset.shield,
        close: widget.close,
        coins: () => GetIt.I.get<ZSideProvider>().shieldedUTXOs,
        of: (coin) => (coin.amount, coin.address),
        form: _form,
      ),
    ),
  };
}

/// A row with a long id or address, which a tap copies.
class _CopyRow extends StatelessWidget {
  final String label;
  final String value;

  const _CopyRow(this.label, this.value);

  @override
  Widget build(BuildContext context) =>
      ModernSumRow(label, shortId(value, keep: 6), chevron: false, onTap: () => copyValue(context, label, value));
}

/// A sum row with one value line for each item of [lines].
class _LinesRow extends StatelessWidget {
  final String label;
  final List<String> lines;

  const _LinesRow(this.label, this.lines);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ModernText(label, color: SailTheme.of(context).colors.textSecondary),
        const SizedBox(width: 16),
        Expanded(
          child: ModernText(lines.join('\n'), align: TextAlign.end, maxLines: lines.length),
        ),
      ],
    ),
  );
}

/// All coins of one kind, with their number and sum.
class _AllCoins extends StatelessWidget {
  final SailSVGAsset icon;
  final String title;
  final int count;
  final double sum;

  const _AllCoins({required this.icon, required this.title, required this.count, required this.sum});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();
    final unit = formatter.currentUnit.symbol;
    return ModernFactRow(
      icon: icon,
      title: title,
      subtitle: '$count UTXO${count == 1 ? '' : 's'}',
      trailing: ModernAmount(formatter.formatBTC(sum).replaceAll(' $unit', ''), unit),
    );
  }
}

/// A row that opens the next step of its panel.
class _StepRow extends StatelessWidget {
  final SailSVGAsset icon;
  final String title;
  final WidgetBuilder step;

  const _StepRow({required this.icon, required this.title, required this.step});

  @override
  Widget build(BuildContext context) => ModernRow(
    icon: icon,
    title: title,
    onTap: () async => ModernPanelStack.of(context).push(step),
  );
}

List<SailMenuEntity> _help(BuildContext context, String title, List<String> texts, ClosePanel close) => [
  SailMenuItem(
    onSelected: () =>
        ModernPanelStack.of(context).push((_) => ZSideHelpPanel(title: title, texts: texts, close: close)),
    child: SailText.primary12(title),
  ),
];

/// Shields every transparent coin at a random time.
class MeltPanel extends StatelessWidget {
  final ClosePanel close;

  const MeltPanel({super.key, required this.close});

  @override
  Widget build(BuildContext context) => ModernPanelStack(
    home: (_) => _MeltForm(everything: false, close: close),
  );
}

class _MeltForm extends StatefulWidget {
  /// Casts the coins after the melt.
  final bool everything;
  final ClosePanel close;

  const _MeltForm({required this.everything, required this.close});

  @override
  State<_MeltForm> createState() => _MeltFormState();
}

class _MeltFormState extends State<_MeltForm> {
  final MeltActionViewModel _model = MeltActionViewModel();

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ZSideTaskPanel(
    title: widget.everything ? 'Do Everything for Me' : 'Melt',
    close: widget.close,
    menuItems: (context) => _help(context, 'Melt Help', meltHelpTexts, widget.close),
    action: widget.everything ? 'Melt, Then Cast' : 'Melt',
    run: () => _model.meltableUTXOs.isEmpty ? null : (widget.everything ? _model.startEverything : _model.start),
    children: (context) {
      final coins = _model.meltableUTXOs;
      return [
        ModernNote(
          widget.everything
              ? '"Do Everything for Me" will first melt all your coins, then cast them. The entire process can take up to 7 days.'
              : 'A melt moves your transparent coins to your private address in random steps.',
        ),
        _AllCoins(
          icon: SailSVGAsset.coins,
          title: 'All Transparent Coins',
          count: coins.length,
          sum: coins.isEmpty ? 0 : _model.totalBitcoinAmount,
        ),
        ModernSumRow('Steps', '${coins.length}'),
        ModernSumRow('Ready In', widget.everything ? 'Up to 7 days' : 'Up to ${(meltMinutes * 60).round()} seconds'),
        const ModernSumRow('Melt To', _toZAddress),
        ModernSumRow('Melt Fee', zsideAmount(_model.meltFee)),
        ModernSumRow('Melt Amount', zsideAmount(coins.isEmpty ? 0 : _model.meltAmount)),
        if (coins.isNotEmpty) _LinesRow('Melt From', [for (final coin in coins) shortId(coin.address, keep: 8)]),
        if (!widget.everything) ...[
          const ModernGroupTitle('Other Actions'),
          _StepRow(
            icon: SailSVGAsset.layers,
            title: 'Consolidate Transparent',
            step: (_) => ConsolidatePanel(private: false, close: widget.close),
          ),
          _StepRow(
            icon: SailSVGAsset.refreshCw,
            title: 'Do Everything for Me',
            step: (_) => _MeltForm(everything: true, close: widget.close),
          ),
        ],
      ];
    },
  );
}

/// Deshields the private coins as bills, each at the time of its bill.
class CastPanel extends StatelessWidget {
  final ClosePanel close;

  const CastPanel({super.key, required this.close});

  @override
  Widget build(BuildContext context) => ModernPanelStack(home: (_) => _CastForm(close: close));
}

class _CastForm extends StatefulWidget {
  final ClosePanel close;

  const _CastForm({required this.close});

  @override
  State<_CastForm> createState() => _CastFormState();
}

class _CastFormState extends State<_CastForm> {
  final CastActionViewModel _model = CastActionViewModel();

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ZSideTaskPanel(
    title: 'Cast',
    close: widget.close,
    menuItems: (context) => _help(context, 'Cast Help', castHelpTexts, widget.close),
    action: 'Cast',
    listenable: GetIt.I.get<CastProvider>(),
    run: () => _model.castableUTXOs.isEmpty ? null : () async => _model.start(),
    children: (context) {
      final coins = _model.castableUTXOs;
      return [
        const ModernNote(
          'A cast moves 95-100% of your private coins to new transparent addresses, as 4 new coins each.',
        ),
        _AllCoins(
          icon: SailSVGAsset.shield,
          title: 'All Private Coins',
          count: coins.length,
          sum: coins.fold(0, (sum, coin) => sum + coin.amount),
        ),
        ModernSumRow('Bills', '${_model.includedInBundle.length}'),
        const ModernSumRow('Deshield To', 'Various transparent addresses'),
        ModernSumRow('Cast Fee', zsideAmount(_model.castAllFee.toDouble())),
        ModernSumRow('Cast Amount', zsideAmount(_model.castAmount.toDouble())),
        if (coins.isNotEmpty)
          _LinesRow('Deshield from (TXID)', [for (final coin in coins) shortId(coin.txid, keep: 8)]),
        const ModernGroupTitle('Other Actions'),
        _StepRow(
          icon: SailSVGAsset.layers,
          title: 'Consolidate Private',
          step: (_) => ConsolidatePanel(private: true, close: widget.close),
        ),
        _StepRow(
          icon: SailSVGAsset.calendar,
          title: 'Bill Amounts',
          step: (_) => BillAmountsPanel(close: widget.close),
        ),
      ];
    },
  );
}

/// Merges all transparent or all private coins into one.
class ConsolidatePanel extends StatefulWidget {
  final bool private;
  final ClosePanel close;

  const ConsolidatePanel({super.key, required this.private, required this.close});

  @override
  State<ConsolidatePanel> createState() => _ConsolidatePanelState();
}

class _ConsolidatePanelState extends State<ConsolidatePanel> {
  late final ConsolidateViewModel _model = widget.private
      ? ConsolidateShieldedViewModel()
      : ConsolidateTransparentViewModel();

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ZSideTaskPanel(
    title: widget.private ? 'Consolidate Private' : 'Consolidate Transparent',
    close: widget.close,
    action: 'Consolidate',
    run: () => _model.utxoCount == 0 || _model.sendAmount <= 0 ? null : _model.start,
    children: (context) => [
      ModernNote(widget.private ? consolidateShieldedText : consolidateTransparentText),
      _AllCoins(
        icon: widget.private ? SailSVGAsset.shield : SailSVGAsset.coins,
        title: widget.private ? 'Notes to Merge' : 'UTXOs to Merge',
        count: _model.utxoCount,
        sum: _model.totalAmount,
      ),
      ModernSumRow('Fee', zsideAmount(_model.fee)),
      ModernSumRow('You Will Receive', zsideAmount(_model.sendAmount)),
    ],
  );
}

/// Pays an address from the transparent or the private coins.
class ZSideSendPanel extends StatefulWidget {
  final String title;

  /// The most that the coins can pay now, in BTC.
  final double Function() max;
  final Future<String> Function(String address, double amount) pay;
  final ClosePanel close;

  const ZSideSendPanel({super.key, required this.title, required this.max, required this.pay, required this.close});

  @override
  State<ZSideSendPanel> createState() => _ZSideSendPanelState();
}

class _ZSideSendPanelState extends State<ZSideSendPanel> {
  final AmountController _amount = AmountController();
  final TextEditingController _address = TextEditingController();

  @override
  void dispose() {
    _amount.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<ZSideDone> _send() async {
    final address = _address.text.trim();
    final sats = _amount.sats!;
    final txid = await widget.pay(address, satoshiToBTC(sats));
    refreshZSideWallet();
    return (title: 'You sent ${zsideAmount(satoshiToBTC(sats))} to $address', detail: 'TXID: $txid');
  }

  int get _maxSats => btcToSatoshi(widget.max());

  @override
  Widget build(BuildContext context) {
    return ZSideTaskPanel(
      title: widget.title,
      close: widget.close,
      action: 'Send',
      listenable: Listenable.merge([_amount, _address]),
      problem: () => (_amount.sats ?? 0) > _maxSats ? 'The most is ${zsideAmount(widget.max())}' : null,
      run: () {
        final sats = _amount.sats ?? 0;
        return sats <= 0 || sats > _maxSats || _address.text.trim().isEmpty ? null : _send;
      },
      children: (context) {
        final fee = GetIt.I.get<ZSideProvider>().sideFee;
        return [
          ModernAmountField(controller: _amount, maxSats: _maxSats),
          ModernFieldRow(
            icon: SailSVGAsset.arrowUp,
            label: 'To',
            hint: 'Enter a sidechain-address',
            controller: _address,
            inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'\s'))],
          ),
          ModernSumRow('Fee', zsideAmount(fee)),
          ModernSumRow('Total Amount', zsideAmount(satoshiToBTC(_amount.sats ?? 0) + fee)),
        ];
      },
    );
  }
}

/// An address that receives transparent or private coins.
class ZSideReceivePanel extends StatefulWidget {
  final String title;

  /// The address to show first. Null makes a new one.
  final String? address;
  final Future<String> Function() newAddress;
  final ClosePanel close;

  const ZSideReceivePanel({
    super.key,
    required this.title,
    this.address,
    required this.newAddress,
    required this.close,
  });

  @override
  State<ZSideReceivePanel> createState() => _ZSideReceivePanelState();
}

class _ZSideReceivePanelState extends State<ZSideReceivePanel> {
  late String? _address = widget.address;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (_address == null) {
      _generate();
    }
  }

  Future<void> _generate() async {
    try {
      final address = await widget.newAddress();
      if (mounted) {
        setState(() {
          _address = address;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = '$error');
      }
    }
  }

  @override
  Widget build(BuildContext context) => ModernPanel(
    title: widget.title,
    close: widget.close,
    footer: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_address != null && _error != null) ModernFormError(_error!),
        ModernTaskButton('Generate New Address', onPressed: _generate),
      ],
    ),
    children: [ModernQr(data: _address, address: _address ?? '', error: _error)],
  );
}

/// The details of a coin that waits for its melt.
class PendingMeltPanel extends StatelessWidget {
  final PendingShield melt;
  final ClosePanel close;

  const PendingMeltPanel({super.key, required this.melt, required this.close});

  @override
  Widget build(BuildContext context) => ModernPanel(
    title: 'Pending Melt',
    close: close,
    children: [
      ModernBigValue(
        zsideAmount(melt.utxo.amount),
        detail: 'Melts ${zsideRunTime(melt.executeTime, inSentence: true)}',
      ),
      ModernSumRow('Confirmations', '${melt.utxo.confirmations}'),
      _CopyRow('From Address', melt.utxo.address),
      _CopyRow('Raw Transaction', melt.utxo.raw),
    ],
  );
}

/// The details of a bill that waits for its cast.
class PendingCastPanel extends StatelessWidget {
  final PendingCastBill bill;
  final ClosePanel close;

  const PendingCastPanel({super.key, required this.bill, required this.close});

  @override
  Widget build(BuildContext context) => EachMinute(
    builder: (context) => ModernPanel(
      title: 'Pending Cast',
      close: close,
      children: [
        ModernBigValue(
          zsideAmount(bill.castAmount.toDouble()),
          detail: 'Casts ${zsideRunTime(bill.executeTime, inSentence: true)}',
        ),
        ModernSumRow('ETA', formatExecuteIn(bill.executeTime.difference(DateTime.now()))),
        ModernSumRow('Power', '${bill.powerOf}'),
      ],
    ),
  );
}

/// A question about ZSide with its answer.
class ZSideHelpPanel extends StatelessWidget {
  final String title;

  /// The question, then the paragraphs of the answer.
  final List<String> texts;
  final ClosePanel close;

  const ZSideHelpPanel({super.key, required this.title, required this.texts, required this.close});

  @override
  Widget build(BuildContext context) => ModernPanel(
    title: title,
    close: close,
    children: [
      ModernGroupTitle(texts.first),
      for (final text in texts.skip(1))
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: ModernText(text, size: 14, maxLines: 20),
        ),
    ],
  );
}

/// The bill amounts in a panel.
class BillAmountsPanel extends StatelessWidget {
  final ClosePanel close;

  const BillAmountsPanel({super.key, required this.close});

  @override
  Widget build(BuildContext context) => ModernPanel(title: 'Bill Amounts', close: close, children: const [BillDays()]);
}
