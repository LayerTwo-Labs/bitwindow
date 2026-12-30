import 'package:coinshift/pages/tabs/sell_ecx_page.dart';
import 'package:coinshift/widgets/swap/modern_export.dart';
import 'package:coinshift/widgets/swap/modern_swap_page.dart';
import 'package:coinshift/widgets/swap/swap_view.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

String _block(Object height) => 'Block ${formatWithThousandSpacers(height)}';

/// What a reservation of our offer waits for.
String _makerWaits(SwapRowView row) {
  if (row.reclaimable) {
    return '${makerStateLabel(row)} · You can reclaim it';
  }
  return row.status == SwapHistoryStatus.reserved
      ? '${makerStateLabel(row)} · Waits for the BTC payment'
      : makerStateLabel(row);
}

/// The maker side of the swaps: our offers, their reservations and the balance.
class SellEcxView extends StatelessWidget {
  final SellEcxViewModel model;

  const SellEcxView({super.key, required this.model});

  @override
  Widget build(BuildContext context) {
    final open = model.reservations.where((r) => !r.closed).toList();
    final closed = model.reservations.where((r) => r.closed).toList();
    final idle = model.panel == SellPanel.closed;
    final result = SwapActionText(error: model.actionError, message: model.actionMessage);
    return SwapToolPage(
      tab: SwapTab.sell,
      children: (context) => [
        SelectionPanel(
          model: model,
          selected: () => model.panel == SellPanel.closed ? null : '${model.panel.name} ${model.selectedId}',
          clear: model.closePanel,
          panel: _panel,
          child: ModernCard(
            title: 'Your Offers',
            trailing: ModernLink(
              'Create Offer',
              onTap: () async => model.panel == SellPanel.create ? null : model.openCreate(),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (idle) result,
                if (model.params == null && model.failure == null)
                  const ModernSkeletonRows(description: 'Loading your offers')
                else if (model.offers.isEmpty && open.isEmpty)
                  const ModernEmpty('No offers'),
                for (final offer in model.offers) _OfferRow(model: model, offer: offer),
                for (final row in open) _ReservationRow(model: model, row: row),
              ],
            ),
          ),
        ),
        _BalanceCard(model: model),
        if (closed.isNotEmpty)
          ModernListSliver(
            title: 'Closed Reservations',
            emptyText: '',
            itemCount: closed.length,
            itemBuilder: (context, i) => _ReservationRow(model: model, row: closed[i]),
          ),
      ],
    );
  }

  Widget _panel(BuildContext context, Future<void> Function() close) => switch (model.panel) {
    SellPanel.closed => const SizedBox.shrink(),
    SellPanel.create || SellPanel.modify => OfferFormPanel(model: model, close: close),
    SellPanel.offer => OfferPanel(model: model, id: model.selectedId!, close: close),
    SellPanel.reservation => MakerReservationPanel(model: model, id: model.selectedId!, close: close),
  };
}

List<SailMenuEntity> _offerMenu(BuildContext context, SellEcxViewModel model, String id) => [
  SailMenuItem(onSelected: () async => model.cancelOffer(id), child: SailText.primary12('Cancel')),
  SailMenuItem(
    onSelected: () async => model.panel == SellPanel.modify && model.selectedId == id ? null : model.openModify(id),
    child: SailText.primary12('Modify'),
  ),
  SailMenuItem(
    onSelected: () => ModernColumns.show(
      context,
      ofWallet: true,
      id: 'export $id',
      phonePage: true,
      (context, close) => ExportPanel(model: model, id: id, close: close),
    ),
    child: SailText.primary12('Export Descriptor'),
  ),
];

class _OfferRow extends StatelessWidget {
  final SellEcxViewModel model;
  final SwapOffer offer;

  const _OfferRow({required this.model, required this.offer});

  @override
  Widget build(BuildContext context) {
    final expired = offer.state == SwapOfferState.expired;
    return GestureDetector(
      onSecondaryTapUp: (_) => openRowMenu(context, _offerMenu(context, model, offer.id)),
      child: ModernRow(
        key: ValueKey('offer_${offer.id}'),
        icon: SailSVGAsset.arrowRightLeft,
        title: swapTitle(offer.escrowSats, offer.terms.btcSats),
        subtitle: offer.addressInUse
            ? swapAddressInUseText
            : '${expired ? 'Was open' : 'Open'} until block ${formatWithThousandSpacers(offer.terms.reserveUntil)}',
        trailing: SailStyleValues.phoneLayout(context)
            ? null
            : ModernAmount(expired ? 'Expired' : 'Open', '', chevron: true),
        onTap: () async => model.panel == SellPanel.offer && model.selectedId == offer.id
            ? model.closePanel()
            : model.selectOffer(offer.id),
      ),
    );
  }
}

class _ReservationRow extends StatelessWidget {
  final SellEcxViewModel model;
  final SwapRowView row;

  const _ReservationRow({required this.model, required this.row});

  @override
  Widget build(BuildContext context) => ModernRow(
    key: ValueKey('reservation_${row.id}'),
    icon: SailSVGAsset.arrowRightLeft,
    accent: !row.closed,
    title: swapTitle(row.escrowSats, row.terms.btcSats),
    subtitle: _makerWaits(row),
    onTap: () async => model.panel == SellPanel.reservation && model.selectedId == row.id
        ? model.closePanel()
        : model.selectReservation(row.id),
  );
}

class _BalanceCard extends StatelessWidget {
  final SellEcxViewModel model;

  const _BalanceCard({required this.model});

  @override
  Widget build(BuildContext context) {
    final balance = model.balance;
    final btc = model.btcBalance;
    final tip = model.btcTip;
    return ModernCard(
      title: 'Balance',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ModernSumRow('Available', balance == null ? '—' : '${swapAmount(balance.availableSats)} ECX'),
          ModernSumRow('Locked in Swaps', balance == null ? '—' : '${swapAmount(balance.lockedInSwapsSats)} ECX'),
          ModernSumRow('BTC Received', btc == null ? '—' : '${swapAmount(btc.receivedSats)} BTC'),
          if (btc != null && btc.pendingSats > 0) ModernSumRow('BTC Pending', '${swapAmount(btc.pendingSats)} BTC'),
          ModernSumRow('BTC Tip', tip == null ? '—' : formatWithThousandSpacers(tip)),
          if (btc != null && btc.offers.isNotEmpty)
            ModernRow(
              key: const ValueKey('btc_balance'),
              icon: SailSVGAsset.coins,
              title: 'BTC by Offer',
              subtitle: 'Payments and descriptors',
              onTap: () => ModernColumns.show(
                context,
                ofWallet: true,
                id: 'btc_balance',
                phonePage: true,
                (context, close) => BtcBalancePanel(model: model, close: close),
              ),
            ),
          if (model.failure case final failure?) ModernCardError(failure),
        ],
      ),
    );
  }
}

/// The BTC that each offer received. A tap exports its descriptor.
class BtcBalancePanel extends StatelessWidget {
  final SellEcxViewModel model;
  final Future<void> Function() close;

  const BtcBalancePanel({super.key, required this.model, required this.close});

  @override
  Widget build(BuildContext context) => ModernPanelStack(
    home: (context) => ListenableBuilder(
      listenable: model,
      builder: (context, _) => ModernPanel(
        title: 'BTC by Offer',
        close: close,
        children: [for (final offer in model.btcBalance?.offers ?? const <SwapBtcOfferBalance>[]) _row(context, offer)],
      ),
    ),
  );

  Widget _row(BuildContext context, SwapBtcOfferBalance offer) {
    final id = offer.offerIds.firstOrNull ?? offer.payments.firstOrNull?.id;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ModernGroupTitle(btcBalanceLabel(offer)),
        ModernSumRow('Received', '${swapAmount(offer.receivedSats)} BTC'),
        ModernSumRow('Pending', '${swapAmount(offer.pendingSats)} BTC'),
        ModernSumRow('Payments', btcPaymentsLabel(offer.payments)),
        ModernRow(
          key: ValueKey('export_${offer.accountIndex}'),
          icon: SailSVGAsset.key,
          title: 'Export Descriptor',
          subtitle: offer.exported ? 'Exported before' : null,
          onTap: id == null
              ? null
              : () async => ModernPanelStack.of(context).push((_) => ExportPanel(model: model, id: id, close: close)),
        ),
      ],
    );
  }
}

/// The form of a new offer, or of new terms for an offer, and the step that shows the terms before it sends them.
class OfferFormPanel extends StatefulWidget {
  final SellEcxViewModel model;
  final Future<void> Function() close;

  const OfferFormPanel({super.key, required this.model, required this.close});

  @override
  State<OfferFormPanel> createState() => _OfferFormPanelState();
}

class _OfferFormPanelState extends State<OfferFormPanel> {
  late final SellEcxViewModel _model = widget.model;
  late final bool _modify = _model.panel == SellPanel.modify;
  final AmountController _escrow = AmountController();
  late final TextEditingController _btc = TextEditingController(
    text: switch (_model.formBtcSats) {
      final sats? => amountInput(sats, BitcoinUnit.btc),
      null => '',
    },
  );

  String get _label => _modify ? 'Modify Offer' : 'Create Offer';

  @override
  void initState() {
    super.initState();
    _escrow
      ..sats = _model.formEscrowSats
      ..addListener(() => _model.escrowController.text = '${_escrow.sats ?? ''}');
    _btc.addListener(() => _model.btcController.text = '${parseAmount(_btc.text, BitcoinUnit.btc) ?? ''}');
  }

  @override
  void dispose() {
    _escrow.dispose();
    _btc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ModernPanelStack(
    home: (context) => ListenableBuilder(listenable: _model, builder: (context, _) => _form(context)),
  );

  Widget _form(BuildContext context) {
    final params = _model.swapParams;
    final empty = (_model.formEscrowSats ?? 0) <= 0 || (_model.formBtcSats ?? 0) <= 0;
    final error = _model.formError;
    final digits = [FilteringTextInputFormatter.digitsOnly];
    return ModernPanel(
      title: _label,
      close: widget.close,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwapActionText(error: _model.actionError, message: _model.actionMessage),
          ModernButton(
            _label,
            onPressed: error == null ? () async => ModernPanelStack.of(context).push(_review) : null,
          ),
        ],
      ),
      children: [
        if (_modify)
          ModernBigValue('${swapAmount(_model.formEscrowSats ?? 0)} ECX', detail: 'You Sell')
        else
          ModernAmountField(controller: _escrow, label: 'You Sell'),
        ModernField(
          key: const ValueKey('offer_btc'),
          controller: _btc,
          label: 'You Get (BTC)',
          hint: '0',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: const [AmountInputFormatter(BitcoinUnit.btc)],
          detail: _model.formDust ? 'Under ${params.dustSats} sats: $swapDustText' : null,
        ),
        const SizedBox(height: 8),
        ModernEditRow(
          'Bond',
          key: const ValueKey('offer_bond'),
          controller: _model.bondPercentController,
          tooltip: 'Bond in percent of the ECX',
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))],
          shown: (text) => switch (double.tryParse(text)) {
            null => null,
            _ when empty => '$text%',
            _ => '${swapAmount(_model.formBondSats)} ECX ($text%)',
          },
        ),
        if (_model.formZeroBond) const ModernNote(swapZeroBondWarning),
        ModernEditRow(
          'Lifetime',
          key: const ValueKey('offer_lifetime'),
          controller: _model.lifetimeController,
          tooltip: 'Reservable until this BTC height',
          inputFormatters: digits,
          shown: (text) => text.isEmpty ? null : _block(text),
        ),
        ModernEditRow(
          'Window',
          key: const ValueKey('offer_window'),
          controller: _model.windowController,
          tooltip: 'Blocks to pay',
          inputFormatters: digits,
          shown: (text) => text.isEmpty ? null : '$text blocks',
        ),
        ModernEditRow(
          'Confirmations Until Final',
          key: const ValueKey('offer_confs'),
          controller: _model.minConfsController,
          tooltip: 'Min Confs (${params.minConfsMin}..${params.minConfsMax})',
          inputFormatters: digits,
          shown: (text) => text.isEmpty ? null : text,
        ),
        if (!empty && error != null) ...[const SizedBox(height: 8), ModernFormError(error)],
      ],
    );
  }

  Widget _review(BuildContext context) => ListenableBuilder(
    listenable: _model,
    builder: (context, _) => ModernPanel(
      title: _label,
      close: widget.close,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_model.formError ?? _model.actionError case final error?) ModernFormError(error),
          ModernTaskButton('Confirm', onPressed: _model.formError == null ? _model.submitForm : null),
        ],
      ),
      children: [
        ModernBigValue('${swapAmount(_model.formEscrowSats ?? 0)} ECX', detail: 'You Sell'),
        ModernSumRow('You Get', '${swapAmount(_model.formBtcSats ?? 0)} BTC'),
        ModernSumRow('Bond', '${swapAmount(_model.formBondSats)} ECX'),
        ModernSumRow('Lifetime', _block(_model.lifetimeController.text.trim())),
        ModernSumRow('Window', '${_model.windowController.text.trim()} BTC blocks'),
        ModernSumRow('Confirmations Until Final', _model.minConfsController.text.trim()),
        ModernSumRow('BTC Tip', _model.btcTip == null ? '—' : formatWithThousandSpacers(_model.btcTip)),
      ],
    ),
  );
}

/// One of our offers.
class OfferPanel extends StatelessWidget {
  final SellEcxViewModel model;
  final String id;
  final Future<void> Function() close;

  const OfferPanel({super.key, required this.model, required this.id, required this.close});

  @override
  Widget build(BuildContext context) => ModernPanelStack(
    home: (context) => ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final offer = model.offers.where((o) => o.id == id).firstOrNull;
        if (offer == null) {
          return ModernPanel(title: 'Offer', close: close, children: const [ModernEmpty('This offer is gone')]);
        }
        final terms = offer.terms;
        return ModernPanel(
          title: 'Offer',
          close: close,
          footer: ModernButton('Modify', onPressed: () async => model.openModify(id)),
          children: [
            ModernBigValue('${swapAmount(offer.escrowSats)} ECX', detail: 'For ${swapAmount(terms.btcSats)} BTC'),
            if (offer.addressInUse) const ModernNote(swapAddressInUseText),
            ModernSumRow('State', offer.displayState),
            ModernSumRow('Price', '${swapShortPrice(offer.priceBtcPerEcx)} BTC'),
            ModernSumRow('Bond', swapBondEcx(terms.bondSats, offer.bondPercent)),
            ModernSumRow('Lifetime', _block(swapHeightLeft(terms.reserveUntil, model.btcTip))),
            ModernSumRow('Window', '${terms.window} blocks'),
            ModernSumRow('Confirmations Until Final', '${terms.minConfs}'),
            ModernSumRow('L2 Burials', '${offer.l2Burials}'),
            ModernSumRow('Next Child', '${offer.nextChild}'),
            SwapIdRow('Offer', offer.id),
            const ModernGroupTitle('Other Actions'),
            ModernRow(
              key: const ValueKey('offer_export'),
              icon: SailSVGAsset.key,
              title: 'Export Descriptor',
              onTap: () async =>
                  ModernPanelStack.of(context).push((_) => ExportPanel(model: model, id: id, close: close)),
            ),
            const SizedBox(height: 8),
            ModernTaskButton('Cancel Offer', secondary: true, onPressed: () => model.cancelOffer(id)),
            const SizedBox(height: 12),
            SwapActionText(error: model.actionError, message: model.actionMessage),
          ],
        );
      },
    ),
  );
}

/// A reservation of one of our offers.
class MakerReservationPanel extends StatelessWidget {
  final SellEcxViewModel model;
  final String id;
  final Future<void> Function() close;

  const MakerReservationPanel({super.key, required this.model, required this.id, required this.close});

  @override
  Widget build(BuildContext context) => ModernPanelStack(
    home: (context) => ListenableBuilder(listenable: model, builder: _reservation),
  );

  SwapRowView? get _row => model.reservations.where((r) => r.id == id).firstOrNull;

  Widget _reservation(BuildContext context, Widget? _) {
    final row = _row;
    if (row == null) {
      return ModernPanel(title: 'Reservation', close: close, children: const [ModernEmpty('This reservation is gone')]);
    }
    return ModernPanel(
      title: 'Reservation',
      close: close,
      footer: ModernButton(
        'Reclaim',
        onPressed: row.reclaimable
            ? () async => ModernPanelStack.of(context).push((_) => _ReclaimPanel(model: model, id: id, close: close))
            : null,
      ),
      children: [
        ModernBigValue('${swapAmount(row.escrowSats)} ECX', detail: 'For ${swapAmount(row.terms.btcSats)} BTC'),
        ModernValueRow('State', makerStateLabel(row)),
        ModernValueRow('Pay By', 'BTC block ${formatWithThousandSpacers(row.payDeadline)}'),
        ModernValueRow('Timeout', 'BTC block ${formatWithThousandSpacers(row.timeoutAt)}'),
        ModernValueRow(
          'Watch Address',
          row.watchAddress ?? '—',
          onTap: row.watchAddress == null ? null : () => copyValue(context, 'Watch Address', row.watchAddress!),
        ),
        ModernValueRow('ID', row.shortId, onTap: () => copyValue(context, 'ID', row.id)),
        const SizedBox(height: 8),
        if (!row.reclaimable && !row.closed) ModernNote(reclaimDisabledTooltip(row)),
        SwapActionText(error: model.actionError, message: model.actionMessage),
      ],
    );
  }
}

/// Withdraws or offers again the coins of a reservation. The panel holds while one of them runs.
class _ReclaimPanel extends StatefulWidget {
  final SellEcxViewModel model;
  final String id;
  final Future<void> Function() close;

  const _ReclaimPanel({required this.model, required this.id, required this.close});

  @override
  State<_ReclaimPanel> createState() => _ReclaimPanelState();
}

class _ReclaimPanelState extends State<_ReclaimPanel> {
  SwapReclaimMode? _running;

  Future<void> _run(SwapReclaimMode mode) async {
    final stack = ModernPanelStack.of(context);
    setState(() => _running = mode);
    try {
      await widget.model.reclaim(widget.id, mode);
    } finally {
      if (mounted) {
        setState(() => _running = null);
      }
    }
    if (stack.mounted) {
      await stack.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final idle = _running == null;
    return ModernPanel(
      title: 'Reclaim',
      close: widget.close,
      busy: !idle,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          ModernButton(
            'Withdraw',
            loading: _running == SwapReclaimMode.withdraw,
            onPressed: idle ? () => _run(SwapReclaimMode.withdraw) : null,
          ),
          ModernButton(
            'Re-offer',
            secondary: true,
            loading: _running == SwapReclaimMode.reoffer,
            onPressed: idle ? () => _run(SwapReclaimMode.reoffer) : null,
          ),
        ],
      ),
      children: const [ModernNote(swapReclaimText)],
    );
  }
}
