import 'dart:math';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/pages/sidechains/bmm_tab.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/widgets/modern/modern_bids.dart';

/// A dash stands for an amount that is not known.
String _value(int sats) => sats == 0 ? '—' : bidSatsText(sats);

/// The BMM page: the bid for the next block, the automatic bids and the lists of bids.
class ModernBmm extends StatelessWidget {
  final BMMViewModel model;

  /// What the chain says about its bids, or null.
  final Widget? note;

  const ModernBmm({super.key, required this.model, this.note});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: GetIt.I.get<FormatterProvider>(),
    builder: (context, _) => ModernToolPage(
      title: 'BMM',
      children: (context) => [
        if (model.bmmError case final error?) ModernCardError(error),
        ModernCard(
          title: 'Next Block',
          trailing: _SlotStatus(model: model),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ..._slotRows(model),
              if (note case final note?) Padding(padding: const EdgeInsets.only(top: 8), child: note),
            ],
          ),
        ),
        ModernCard(
          title: 'Auto-Bidding',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ..._bidRows(context, model, note: note),
              const SizedBox(height: 12),
              _BidButtons(model: model),
            ],
          ),
        ),
        ModernCard(
          padding: const EdgeInsets.symmetric(horizontal: modernCardPadding, vertical: 8),
          child: Column(children: _listRows(context, model)),
        ),
      ],
    ),
  );
}

/// The BMM panel of one chain.
class ModernBmmPanel extends StatelessWidget {
  final BMMViewModel model;

  /// The row that selects the chain.
  final Widget chain;

  /// What the chain says about its bids, or null.
  final Widget? note;
  final Future<void> Function() close;

  const ModernBmmPanel({super.key, required this.model, required this.chain, this.note, required this.close});

  @override
  Widget build(BuildContext context) => ModernPanel(
    key: const ValueKey('bmm_panel'),
    title: 'BMM',
    close: close,
    footer: _BidButtons(model: model),
    children: [
      chain,
      if (model.bmmError case final error?) ModernCardError(error),
      Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 4),
        child: ModernCardHead('Next Block', trailing: _SlotStatus(model: model)),
      ),
      ..._slotRows(model),
      ?note,
      const ModernGroupTitle('Auto-Bidding'),
      ..._bidRows(context, model, note: note),
      const SizedBox(height: 8),
      ..._listRows(context, model),
    ],
  );
}

class _SlotStatus extends StatelessWidget {
  final BMMViewModel model;

  const _SlotStatus({required this.model});

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    return ModernText(
      model.slotStatus,
      size: 14,
      color: model.bmmProvider.liveBid == null ? colors.textSecondary : colors.orange,
    );
  }
}

/// What the next block is worth, and what the live bid makes of it.
List<Widget> _slotRows(BMMViewModel model) {
  final live = model.bmmProvider.liveBid;
  return [
    ModernSumRow('Block Worth', _value(model.blockWorthSats)),
    ModernSumRow('Your Bid', live == null ? '—' : _value(live.bidSats.toInt())),
    ModernSumRow('Profit If Won', _value(model.profitIfWon)),
    ModernSumRow('Sidechain Block Ready', live == null ? '—' : shortId(live.criticalHash)),
  ];
}

/// The wallet and the bounds of the automatic bids, and what stops them.
List<Widget> _bidRows(BuildContext context, BMMViewModel model, {required Widget? note}) {
  final colors = SailTheme.of(context).colors;
  Widget hint(String text, Color color) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: ModernText(text, size: 14, maxLines: 5, color: color),
  );
  return [
    _FundingWalletRow(model: model),
    // The note of a chain with a block bonus names the first bid of that chain.
    if (note == null) ModernSumRow('Min Bid', _value(model.bmmProvider.openingBidSats)),
    _MaxBidRow(provider: model.bmmProvider),
    if (model.bidBlockedReason case final reason?) hint(reason, colors.orange),
    if (model.fundingWarning) hint(model.fundingWarningLabel, colors.orange),
    if (model.isLight) hint(bidSourceInLightMode, colors.textSecondary),
  ];
}

List<Widget> _listRows(BuildContext context, BMMViewModel model) => [
  ModernRow(
    icon: SailSVGAsset.layers,
    title: 'Bids on Next Block',
    onTap: () => ModernColumns.step(
      context,
      id: 'next_block_bids',
      phonePage: true,
      (context, close) => ListenableBuilder(
        listenable: model,
        builder: (context, _) => ModernNextBids(model: model, close: close),
      ),
    ),
  ),
  ModernRow(
    icon: SailSVGAsset.clock,
    title: 'Bid History',
    onTap: () => ModernColumns.step(
      context,
      id: 'bid_history',
      phonePage: true,
      (context, close) => ListenableBuilder(
        listenable: model,
        builder: (context, _) => ModernBidHistory(model: model, close: close),
      ),
    ),
  ),
];

class _BidButtons extends StatelessWidget {
  final BMMViewModel model;

  const _BidButtons({required this.model});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      if (model.running)
        ModernButton('Stop Auto-Bidding', onPressed: model.stopBidding)
      else
        ModernButton('Start Auto-Bidding', onPressed: model.canBid ? model.startBidding : null),
      ModernButton(
        'Bid Manually',
        secondary: true,
        onPressed: model.canBid
            ? () => ModernColumns.step(
                context,
                id: 'manual_bid',
                (context, close) => _ManualBid(model: model, close: close),
              )
            : null,
      ),
    ],
  );
}

/// The [wallets] that can pay as menu items, each with its picture and its balance.
List<SailMenuEntity> fundingWalletItems(
  List<WalletData> wallets,
  FundingWalletBalances balances, {
  required String? selected,
  required ValueChanged<String> onSelected,
}) => [
  for (final wallet in wallets)
    SailMenuItem(
      onSelected: () => onSelected(wallet.id),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          WalletBlobAvatar(gradient: wallet.gradient, size: 20),
          Flexible(child: SailText.primary13(wallet.name, bold: wallet.id == selected)),
          if (balances.satsFor(wallet.id) case final sats?)
            SailText.secondary13(GetIt.I.get<FormatterProvider>().formatSats(sats)),
        ],
      ),
    ),
];

/// The wallet that pays for the bids. A tap opens the others.
class _FundingWalletRow extends StatefulWidget {
  final BMMViewModel model;

  const _FundingWalletRow({required this.model});

  @override
  State<_FundingWalletRow> createState() => _FundingWalletRowState();
}

class _FundingWalletRowState extends State<_FundingWalletRow> {
  final WalletReaderProvider _reader = GetIt.I.get<WalletReaderProvider>();
  final FundingWalletBalances _balances = FundingWalletBalances();

  @override
  void initState() {
    super.initState();
    _reader.addListener(_follow);
    _follow();
  }

  @override
  void dispose() {
    _reader.removeListener(_follow);
    _balances.dispose();
    super.dispose();
  }

  void _follow() => _balances.follow(_reader.fundingWallets().map((w) => w.id));

  @override
  Widget build(BuildContext context) {
    final wallets = _reader.fundingWallets();
    final selected = widget.model.fundingWalletId;
    return ModernSumRow(
      'Wallet',
      wallets.firstWhereOrNull((w) => w.id == selected)?.name ?? 'No wallet',
      key: const ValueKey('bmm_wallet'),
      onTap: wallets.length < 2
          ? null
          : () => openRowMenu(
              context,
              fundingWalletItems(wallets, _balances, selected: selected, onSelected: widget.model.setFundingWallet),
            ),
    );
  }
}

/// The highest automatic bid, in sats. A tap opens its field.
class _MaxBidRow extends StatefulWidget {
  final BMMProvider provider;

  const _MaxBidRow({required this.provider});

  @override
  State<_MaxBidRow> createState() => _MaxBidRowState();
}

class _MaxBidRowState extends State<_MaxBidRow> {
  final TextEditingController _text = TextEditingController();
  final FocusNode _focus = FocusNode();
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (!_focus.hasFocus) {
      setState(() => _editing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_editing) {
      return ModernSumRow(
        'Max Bid',
        bidSatsText(widget.provider.maxBidSats),
        key: const ValueKey('bmm_max_bid'),
        chevron: false,
        onTap: () async {
          _text.text = '${widget.provider.maxBidSats}';
          setState(() => _editing = true);
          _focus.requestFocus();
        },
      );
    }
    final theme = SailTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        spacing: 6,
        children: [
          ModernText('Max Bid', color: theme.colors.textSecondary),
          Expanded(
            child: TextField(
              key: const ValueKey('bmm_max_bid_field'),
              controller: _text,
              focusNode: _focus,
              textAlign: TextAlign.end,
              keyboardType: TextInputType.number,
              inputFormatters: const [AmountInputFormatter(BitcoinUnit.sats)],
              onChanged: (text) {
                if (int.tryParse(text) case final sats?) {
                  widget.provider.setMaxBidAmount(satoshiToBTC(sats));
                }
              },
              cursorColor: theme.colors.text,
              style: TextStyle(
                fontSize: 16,
                height: 1.25,
                color: theme.colors.text,
                fontFamily: theme.chrome.textFamily(),
              ),
              decoration: const InputDecoration(isCollapsed: true, border: InputBorder.none),
            ),
          ),
          ModernText(activeTicker.subunit),
        ],
      ),
    );
  }
}

/// One bid for the next block.
class _ManualBid extends StatefulWidget {
  final BMMViewModel model;
  final Future<void> Function() close;

  const _ManualBid({required this.model, required this.close});

  @override
  State<_ManualBid> createState() => _ManualBidState();
}

class _ManualBidState extends State<_ManualBid> {
  /// What the replacement of a live bid costs more, at least.
  static const int _raiseSats = 1000;

  late final AmountController _amount = AmountController()..sats = _firstSats;
  bool _placing = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  int get _firstSats {
    final bmm = widget.model.bmmProvider;
    final live = bmm.liveBid;
    return live == null ? bmm.suggestedBidSats : max(bmm.suggestedBidSats, live.bidSats.toInt() + _raiseSats);
  }

  Future<void> _place(int sats) async {
    setState(() => _placing = true);
    await widget.model.bmmProvider.bidManually(sats, maxBidSats: sats);
    if (mounted) {
      await widget.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_amount, widget.model]),
      builder: (context, _) {
        final worth = widget.model.blockWorthSats;
        final live = widget.model.bmmProvider.liveBid;
        final sats = _amount.sats ?? 0;
        return ModernPanel(
          title: 'Bid Manually',
          close: widget.close,
          locked: _placing,
          footer: ModernButton('Place Bid', loading: _placing, onPressed: sats > 0 ? () => _place(sats) : null),
          children: [
            const ModernText(
              'One bid for the next mainchain block. It costs nothing unless a miner takes it.',
              maxLines: 4,
            ),
            ModernAmountField(key: const ValueKey('bmm_manual_bid'), controller: _amount, label: 'Your Bid'),
            if (live != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ModernText(
                  'This replaces your live bid of ${bidSatsText(live.bidSats.toInt())}. The wallet of that bid pays, '
                  'and the new bid costs at least ${bidSatsText(_raiseSats)} more.',
                  key: const ValueKey('bmm_replaces'),
                  size: 14,
                  maxLines: 5,
                  color: SailTheme.of(context).colors.orange,
                ),
              ),
            if (worth > 0)
              ModernText(
                'This block is worth ${bidSatsText(worth)}. A bid above that loses money.',
                size: 14,
                maxLines: 3,
                color: SailTheme.of(context).colors.orange,
              ),
          ],
        );
      },
    );
  }
}
