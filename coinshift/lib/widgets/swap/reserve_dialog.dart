import 'dart:math';

import 'package:coinshift/pages/tabs/buy_ecx_page.dart';
import 'package:coinshift/widgets/swap/swap_view.dart';
import 'package:flutter/material.dart';
import 'package:sail_ui/sail_ui.dart';

/// What a Reserve of [offer] costs and what blocks it now.
class ReserveCheck {
  final SwapOffer offer;
  final SwapParams params;
  final int? tip;
  final int? guest;
  final int availableSats;
  final bool rush;
  final bool acceptDust;

  const ReserveCheck({
    required this.offer,
    required this.params,
    required this.tip,
    required this.guest,
    required this.availableSats,
    required this.rush,
    required this.acceptDust,
  });

  int get bondSats => offer.terms.bondSats;
  int get feeSats => swapFeeSats;
  int get payDeadline => (tip ?? 0) + offer.terms.window;
  int get timeoutAt => payDeadline + 1;
  int get maxProveFeeSats => [1000, offer.escrowSats, params.maxProveFeeCapSats].reduce(min);
  int get burialsMissing => max(0, params.l2Burials - offer.l2Burials);

  /// BTC blocks CoinShift is behind the guest.
  int get lag => guest == null || tip == null ? 0 : max(0, guest! - tip!);
  bool get lowAfterReserve => availableSats - bondSats - feeSats < swapRelayReserveSats;

  /// Why Reserve is off; empty when it is on.
  List<String> get blockers => [
    if (tip == null) 'The BTC tip of CoinShift is unknown',
    if (offer.state == SwapOfferState.expired) 'The offer has expired',
    if (availableSats < bondSats + feeSats)
      'Not enough free ECX: the bond and fee need ${swapAmount(bondSats + feeSats)} ECX',
    if (offer.addressInUse) 'The next address of this offer is already reserved by someone else',
    if (burialsMissing > 0 && !rush) 'Offer too new: wait $burialsMissing more L2 blocks',
    if (lag > params.maxTipLag) 'CoinShift is $lag BTC blocks behind',
    if (offer.dustWarning && !acceptDust) 'Confirm that you understand the dust warning',
  ];
}

Future<void> showReserveDialog(BuildContext context, BuyEcxViewModel model, SwapOffer offer) => widgetDialog<void>(
  context: context,
  title: 'Reserve Offer ${offer.shortId}',
  subtitle: 'Lock this offer for you; you then pay the BTC to the address the Pay panel shows',
  maxWidth: 560,
  child: ReserveDialogBody(model: model, offer: offer),
);

class ReserveDialogBody extends StatefulWidget {
  final BuyEcxViewModel model;
  final SwapOffer offer;

  const ReserveDialogBody({super.key, required this.model, required this.offer});

  @override
  State<ReserveDialogBody> createState() => _ReserveDialogBodyState();
}

class _ReserveDialogBodyState extends State<ReserveDialogBody> {
  bool _rush = false;
  bool _acceptDust = false;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.model,
      builder: (context, _) {
        final m = widget.model;
        final theme = SailTheme.of(context);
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
        return SailColumn(
          spacing: SailStyleValues.padding12,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SailDetailGroup(
              children: [
                SailDetailLine(
                  label: 'Offer',
                  value: o.mine ? '${o.id} (mine)' : o.id,
                  monospace: true,
                  wrap: true,
                  copyable: true,
                ),
                SailDetailLine(
                  label: 'Lifetime',
                  value: 'reservable until BTC block ${swapHeightLeft(o.terms.reserveUntil, c.tip)}',
                ),
                SailDetailLine(label: 'L2 Burials', value: '${o.l2Burials} of ${c.params.l2Burials}'),
                SailDetailLine(label: 'Available ECX', value: swapAmount(c.availableSats)),
                SailDetailLine(
                  label: 'Bond',
                  value: '${swapAmount(c.bondSats)} ECX (${swapBondPercent(c.bondSats, o.bondPercent)})',
                ),
                SailDetailLine(label: 'Fee', value: '${swapAmount(c.feeSats)} ECX'),
                SailDetailLine(label: 'You Pay', value: '${swapAmount(o.terms.btcSats)} BTC'),
                SailDetailLine(label: 'You Get', value: '${swapAmount(o.escrowSats)} ECX'),
                SailDetailLine(
                  label: 'Pay Deadline',
                  value: 'BTC block ${c.payDeadline} (${o.terms.window} blocks from tip ${c.tip ?? '—'})',
                ),
                SailDetailLine(label: 'Timeout', value: 'BTC block ${c.timeoutAt}'),
                SailDetailLine(label: 'Max Prove Fee', value: '${c.maxProveFeeSats} sats'),
              ],
            ),
            SailText.secondary13(
              'The maker may reclaim as soon as CoinShift sees BTC block ${c.timeoutAt} without your proof',
            ),
            SailCheckbox(
              label: 'Rush',
              value: _rush,
              onChanged: (v) => setState(() => _rush = v),
            ),
            if (_rush) SailText.secondary13(swapRushWarning, color: theme.colors.error),
            if (o.dustWarning) ...[
              SailText.secondary13(swapDustText, color: theme.colors.orange),
              SailCheckbox(
                label: 'I Understand',
                value: _acceptDust,
                onChanged: (v) => setState(() => _acceptDust = v),
              ),
            ],
            if (c.lowAfterReserve) SailText.secondary13(swapRelayReserveWarning, color: theme.colors.orange),
            if (c.lag > 0)
              SailRow(
                spacing: SailStyleValues.padding08,
                children: [
                  Flexible(child: SailText.secondary13('CoinShift is ${c.lag} BTC blocks behind')),
                  SailButton(label: 'Relay First', variant: ButtonVariant.outline, onPressed: () => m.relay()),
                ],
              ),
            for (final b in blockers) SailText.secondary13(b, color: theme.colors.error),
            if (m.actionError != null) SailText.secondary13(m.actionError!, color: theme.colors.error),
            SailButton(
              label: 'Confirm Reserve',
              disabled: blockers.isNotEmpty,
              onPressed: () async {
                final ok = await m.reserve(o, rush: _rush, acceptDust: _acceptDust);
                if (ok && context.mounted) Navigator.of(context, rootNavigator: true).pop();
              },
            ),
          ],
        );
      },
    );
  }
}
