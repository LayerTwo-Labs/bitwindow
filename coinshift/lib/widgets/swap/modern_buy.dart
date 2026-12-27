import 'dart:async';
import 'dart:math';

import 'package:coinshift/pages/tabs/buy_ecx_page.dart';
import 'package:coinshift/widgets/swap/modern_swap_page.dart';
import 'package:coinshift/widgets/swap/reserve_dialog.dart';
import 'package:coinshift/widgets/swap/swap_view.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

String _btcBlock(int height) => 'BTC block ${formatWithThousandSpacers(height)}';

/// The taker side of the swaps: our reservations and the order book.
class BuyEcxView extends StatelessWidget {
  final BuyEcxViewModel model;

  const BuyEcxView({super.key, required this.model});

  @override
  Widget build(BuildContext context) {
    final offers = model.offers;
    final rows = model.reservations;
    final tip = model.btcTip;
    final guest = model.guestTip;
    final loading = model.params == null && model.failure == null;
    return SwapToolPage(
      tab: SwapTab.buy,
      menuItems: (context) => [
        for (final (filter, label) in const [(BuyFilter.all, 'All'), (BuyFilter.notMine, 'Not Mine')])
          SailMenuItem(
            onSelected: () => model.setFilter(filter),
            child: SailText.primary12(label, bold: model.filter == filter),
          ),
      ],
      pills: [
        if (model.filter == BuyFilter.notMine)
          ModernFilterPill('Not Mine', onClear: () => model.setFilter(BuyFilter.all)),
      ],
      actions: (context) => [ModernRoundButton(icon: SailSVGAsset.refreshCw, tooltip: 'Refresh', onTap: model.refresh)],
      children: (context) => [
        SelectionPanel(
          model: model,
          selected: () => model.selected?.id,
          clear: () => unawaited(model.select(null)),
          panel: (context, close) => PayReservationPanel(model: model, id: model.selectedId!, close: close),
          child: ModernCard(
            title: 'My Reservations',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (loading)
                  const ModernSkeletonRows(description: 'Loading your reservations', count: 1)
                else if (rows.isEmpty)
                  const ModernEmpty('No reservations'),
                for (final row in rows) _ReservationRow(model: model, row: row),
              ],
            ),
          ),
        ),
        ModernListSliver(
          title: 'Offers',
          trailing: ModernText(
            'BTC tip ${tip == null ? '—' : formatWithThousandSpacers(tip)}'
            '${guest == null ? '' : ' (guest ${formatWithThousandSpacers(guest)})'}',
            size: 14,
            color: SailTheme.of(context).colors.textSecondary,
          ),
          error: model.failure,
          loadingText: loading ? 'Loading the offers' : null,
          emptyText: 'No offers',
          itemCount: offers.length,
          itemBuilder: (context, i) => _OfferRow(model: model, offer: offers[i]),
        ),
      ],
    );
  }
}

class _ReservationRow extends StatelessWidget {
  final BuyEcxViewModel model;
  final SwapRowView row;

  const _ReservationRow({required this.model, required this.row});

  @override
  Widget build(BuildContext context) {
    final tip = model.btcTip;
    return ModernRow(
      key: ValueKey('reservation_${row.id}'),
      icon: SailSVGAsset.arrowRightLeft,
      accent: !row.closed,
      title: swapTitle(row.escrowSats, row.terms.btcSats),
      subtitle: [
        if (row.status != SwapHistoryStatus.reserved) row.displayState,
        if (row.awaitsProof) 'Pay by block ${formatWithThousandSpacers(row.payDeadline)}',
      ].join(' · '),
      trailing: tip == null || !row.awaitsProof
          ? null
          : ModernAmount('${max(0, row.payDeadline - tip)}', 'blocks left', chevron: true),
      onTap: () => model.select(model.selectedId == row.id ? null : row.id),
    );
  }
}

class _OfferRow extends StatelessWidget {
  final BuyEcxViewModel model;
  final SwapOffer offer;

  const _OfferRow({required this.model, required this.offer});

  @override
  Widget build(BuildContext context) {
    final price = swapShortPrice(offer.priceBtcPerEcx);
    final phone = SailStyleValues.phoneLayout(context);
    return ModernRow(
      key: ValueKey('offer_${offer.id}'),
      icon: SailSVGAsset.arrowRightLeft,
      title: swapTitle(offer.escrowSats, offer.terms.btcSats),
      subtitle: [
        if (offer.state == SwapOfferState.expired) 'Expired',
        if (offer.mine) 'Mine',
        '${swapBondPercent(offer.terms.bondSats, offer.bondPercent)} bond',
        if (phone) '$price BTC/ECX' else '${offer.terms.window} blocks',
      ].join(' · '),
      trailing: phone ? null : ModernAmount(price, 'BTC per ECX', chevron: true),
      onTap: () => ModernColumns.show(
        context,
        ofWallet: true,
        id: 'offer ${offer.id}',
        phonePage: true,
        (context, close) => ReservePanel(model: model, offer: offer, close: close),
      ),
    );
  }
}

/// An offer of the order book: its terms, what a Reserve costs, and what blocks it.
class ReservePanel extends StatefulWidget {
  final BuyEcxViewModel model;
  final SwapOffer offer;
  final Future<void> Function() close;

  const ReservePanel({super.key, required this.model, required this.offer, required this.close});

  @override
  State<ReservePanel> createState() => _ReservePanelState();
}

class _ReservePanelState extends State<ReservePanel> {
  bool _rush = false;
  bool _acceptDust = false;

  Future<void> _reserve(SwapOffer offer) async {
    final ok = await widget.model.reserve(offer, rush: _rush, acceptDust: _acceptDust);
    if (ok && mounted) {
      await widget.close();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.model,
    builder: (context, _) {
      final m = widget.model;
      final o = m.allOffers.where((x) => x.id == widget.offer.id).firstOrNull ?? widget.offer;
      final c = ReserveCheck(
        offer: o,
        params: m.swapParams,
        tip: m.btcTip,
        guest: m.guestTip,
        availableSats: m.balance?.availableSats ?? 0,
        rush: _rush,
        acceptDust: _acceptDust,
      );
      final blockers = c.blockers;
      return ModernPanel(
        title: 'Offer',
        close: widget.close,
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final blocker in blockers) ModernFormError(blocker),
            if (m.actionError case final error?) ModernFormError(error),
            ModernTaskButton('Reserve', onPressed: blockers.isEmpty ? () => _reserve(o) : null),
          ],
        ),
        children: [
          ModernBigValue('${swapAmount(o.escrowSats)} ECX', detail: 'For ${swapAmount(o.terms.btcSats)} BTC'),
          ModernSumRow('Price', '${swapShortPrice(o.priceBtcPerEcx)} BTC'),
          ModernSumRow('Bond', swapBondEcx(c.bondSats, o.bondPercent)),
          ModernSumRow('Fee', '${swapAmount(c.feeSats)} ECX'),
          ModernSumRow('Available', '${swapAmount(c.availableSats)} ECX'),
          ModernSumRow('Window', '${o.terms.window} blocks'),
          ModernSumRow('Confirmations Until Final', '${o.terms.minConfs}'),
          SwapIdRow('Offer', o.id, note: o.mine ? ' (mine)' : ''),
          const ModernGroupTitle('Deadlines'),
          ModernSumRow(
            'Lifetime',
            'BTC block ${formatWithThousandSpacers(swapHeightLeft(o.terms.reserveUntil, c.tip))}',
          ),
          ModernSumRow('Pay Deadline', _btcBlock(c.payDeadline)),
          ModernSumRow('Timeout', _btcBlock(c.timeoutAt)),
          ModernSumRow('L2 Burials', '${o.l2Burials} of ${c.params.l2Burials}'),
          ModernSumRow('Max Prove Fee', '${formatWithThousandSpacers(c.maxProveFeeSats)} sats'),
          ModernNote(
            'The maker may reclaim as soon as CoinShift sees BTC block ${formatWithThousandSpacers(c.timeoutAt)} without your proof',
          ),
          if (c.lag > 0)
            ModernTaskRow(
              key: const ValueKey('relay_first'),
              icon: SailSVGAsset.refreshCw,
              title: 'Relay First',
              subtitle: 'CoinShift is ${c.lag} BTC blocks behind',
              onTap: m.relay,
            ),
          ModernSwitchRow(
            key: const ValueKey('rush'),
            icon: SailSVGAsset.clock,
            title: 'Rush',
            value: _rush,
            onChanged: (v) => setState(() => _rush = v),
          ),
          if (_rush) ModernCardError(swapRushWarning),
          if (o.dustWarning) ...[
            const ModernNote(swapDustText),
            ModernSwitchRow(
              key: const ValueKey('accept_dust'),
              icon: SailSVGAsset.info,
              title: 'I Understand',
              value: _acceptDust,
              onChanged: (v) => setState(() => _acceptDust = v),
            ),
          ],
          if (c.lowAfterReserve) const ModernNote(swapRelayReserveWarning),
        ],
      );
    },
  );
}

/// Where and how to pay one reservation, what happens next, and the payment actions.
class PayReservationPanel extends StatelessWidget {
  final BuyEcxViewModel model;
  final String id;
  final Future<void> Function() close;

  const PayReservationPanel({super.key, required this.model, required this.id, required this.close});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final row = model.reservations.where((r) => r.id == id).firstOrNull;
      if (row == null) {
        return ModernPanel(title: 'Pay', close: close, children: const [ModernEmpty('This reservation is gone')]);
      }
      final i = model.instructions?.id == row.id ? model.instructions : null;
      final address = i != null && i.safeToPay ? i.address : null;
      final action = swapNextAction(row, i, regtest: model.isRegtest, manualTip: model.realBtcTip != null);
      final open = row.awaitsProof;
      final unpaidReserved = row.status == SwapHistoryStatus.reserved && (i?.paid ?? row.paid) == null;
      final asksTip = (i?.reason?.startsWith(swapUnknownTipReason) ?? false) || model.realBtcTip != null;
      return ModernPanel(
        key: ValueKey('pay_${row.id}'),
        title: 'Pay',
        close: close,
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwapActionText(error: model.actionError, message: model.actionMessage),
            if (open) ModernTaskButton('Prove', onPressed: model.prove),
          ],
        ),
        children: [
          ModernBigValue(
            '${swapAmount(row.terms.btcSats)} BTC',
            detail: 'For ${swapAmount(row.escrowSats)} ECX · ${row.displayState}',
          ),
          if (action.isNotEmpty) ModernText(action, bold: true, align: TextAlign.center, maxLines: 8),
          const SizedBox(height: 12),
          if (address != null) ...[
            ModernLabelled(
              label: 'Pay Exactly This Address',
              child: SailTappable(
                key: const ValueKey('pay_address'),
                onTap: () => copyValue(context, 'Address', address),
                child: ModernAddress(address),
              ),
            ),
            const SizedBox(height: 8),
            ModernSumRow(
              'Amount',
              '${formatWithThousandSpacers(i!.btcSats)} sats',
              chevron: false,
              onTap: () => copyValue(context, 'Amount', '${i.btcSats}'),
            ),
          ] else if (i?.reason case final reason? when !reason.startsWith(swapAlreadyPaidReason))
            ModernNote(reason),
          if (asksTip) ...[
            ModernField(
              key: const ValueKey('real_btc_tip'),
              controller: model.realBtcTipController,
              label: 'Real BTC Tip',
              hint: 'BTC block height',
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onSubmitted: (_) => model.setRealBtcTip(),
              trailing: ModernLink('Use Tip', onTap: model.setRealBtcTip),
            ),
            const SizedBox(height: 12),
          ],
          if (model.instructionsError case final error?) ModernFormError(error),
          if (open) ModernNote(formatWithThousandSpacers(swapPayByLine(row.payDeadline))),
          if (open) ...[
            const SizedBox(height: 4),
            ModernField(
              key: const ValueKey('pay_txid'),
              controller: model.txidController,
              label: 'Paste Your BTC TxID',
              hint: '<txid>[:vout]',
              trailing: ModernLink('Save TxID', onTap: model.markPaid),
            ),
            const SizedBox(height: 8),
          ],
          if (unpaidReserved)
            ModernSwitchRow(
              key: const ValueKey('pay_rush'),
              icon: SailSVGAsset.clock,
              title: 'Rush',
              value: model.rush,
              onChanged: model.setRush,
            ),
          if (i?.warning case final warning?) ModernCardError(warning),
          if (i != null) ...[
            const ModernGroupTitle('Details'),
            ModernSumRow('Pay Deadline', _btcBlock(i.payDeadline)),
            ModernSumRow('Blocks Left', '${i.blocksLeft}'),
            ModernSumRow('BTC Tip in CoinShift', formatWithThousandSpacers(i.btcTipL2)),
            ModernSumRow(
              'BTC Tip of the Guest',
              i.btcTipGuest == null ? '—' : formatWithThousandSpacers(i.btcTipGuest),
            ),
            ModernSumRow('L2 Burials', '${i.l2Burials} of ${i.l2BurialsNeeded}'),
          ],
          SwapIdRow('Reservation', row.id),
          if (!row.closed) ...[
            const ModernGroupTitle('Other Actions'),
            if (model.isRegtest && address != null)
              ModernTaskRow(
                key: const ValueKey('pay_from_guest'),
                icon: SailSVGAsset.arrowUp,
                title: 'Pay from BTC Guest Wallet',
                onTap: model.payFromGuest,
              ),
            ModernTaskRow(
              key: const ValueKey('relay'),
              icon: SailSVGAsset.refreshCw,
              title: 'Relay BTC Headers',
              onTap: model.relay,
            ),
            if (model.isRegtest)
              ModernTaskRow(
                key: const ValueKey('mine_and_relay'),
                icon: SailSVGAsset.pickaxe,
                title: 'Mine 1 BTC Block and Relay',
                onTap: model.mineAndRelay,
              ),
          ],
          if (open) ...[
            const SizedBox(height: 8),
            for (final text in const [
              'One output for this reservation: $swapOneOutputText',
              swapLatePayText,
              swapPayEarlyText,
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ModernText(text, size: 14, maxLines: 8, color: SailTheme.of(context).colors.textSecondary),
              ),
          ],
        ],
      );
    },
  );
}
