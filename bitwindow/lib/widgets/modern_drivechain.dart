import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/widgets/drivechain_activity.dart';
import 'package:bitwindow/widgets/modern_receipt.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

DateTime? _eventTime(DrivechainEvent e) =>
    e.blockTime == 0 ? null : DateTime.fromMillisecondsSinceEpoch(e.blockTime.toInt() * 1000);

/// The votes of [e], such as "1 506 of 6 048 votes".
String drivechainVotes(DrivechainEvent e) =>
    '${formatWithThousandSpacers(e.acks)} of ${formatWithThousandSpacers(e.ackThreshold)} votes';

String _blocks(int count) => '${formatWithThousandSpacers(count)} block${count == 1 ? '' : 's'}';

/// The value of [e] and the line under it, at the end of its row. A [narrow] row splits the votes over two lines.
(String, String) drivechainRowValue(DrivechainEvent e, FormatterProvider formatter, {bool narrow = false}) {
  final payouts = '${e.payoutCount} payout${e.payoutCount == 1 ? '' : 's'}';
  final amount = drivechainAmount(e, formatter);
  return switch (e.kind) {
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_DEPOSIT =>
      amount == null ? ('—', '') : (walletAmountText(e.amountSatoshi.toInt()), walletUnitText()),
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_VOTE when narrow => (
      '${formatWithThousandSpacers(e.acks)} votes',
      'of ${formatWithThousandSpacers(e.ackThreshold)}',
    ),
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_VOTE => (drivechainVotes(e), '${_blocks(e.blocksLeft)} left'),
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PAID =>
      amount == null
          ? (shortId(txidOrder(e.m6id)), payouts)
          : (walletAmountText(e.amountSatoshi.toInt()), '${walletUnitText()} · $payouts'),
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PROPOSED ||
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_FAILED => (shortId(txidOrder(e.m6id)), 'bundle'),
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_BMM_BLOCK =>
      e.hasBmmFeeSats()
          ? (walletAmountText(e.bmmFeeSats.toInt()), '${walletUnitText()} fee')
          : (shortId(e.bmmCommitment), 'h*'),
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_SIDECHAIN_PROPOSAL => ('Slot ${e.slot}', '${_blocks(e.age)} old'),
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_SIDECHAIN_ACTIVATED => ('Slot ${e.slot}', ''),
    _ => ('', ''),
  };
}

/// The name of the sidechain of [e]. A new sidechain has the name of its proposal.
String drivechainEventName(DrivechainEvent e) => switch (e.kind) {
  DrivechainEventKind.DRIVECHAIN_EVENT_KIND_SIDECHAIN_PROPOSAL ||
  DrivechainEventKind.DRIVECHAIN_EVENT_KIND_SIDECHAIN_ACTIVATED when e.title.isNotEmpty => e.title,
  _ => e.sidechainName,
};

/// One event of the drivechain. A tap opens its receipt beside the page.
class DrivechainEventRow extends StatelessWidget {
  final DrivechainEvent event;

  /// False leaves out the name of the chain, on a page of one chain.
  final bool showChain;

  const DrivechainEventRow({super.key, required this.event, this.showChain = true});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();
    return ListenableBuilder(
      listenable: formatter,
      builder: (context, _) {
        final (value, detail) = drivechainRowValue(
          event,
          formatter,
          narrow: SailStyleValues.phoneLayout(context),
        );
        final time = _eventTime(event);
        return ModernRow(
          icon: drivechainEventIcon(event),
          iconColor: chainColor(drivechainEventChain(event)),
          title: drivechainEventTitle(event.kind),
          subtitle: [
            if (showChain) drivechainEventName(event),
            if (time != null) eventTime(time),
          ].join(' · '),
          trailing: ModernAmount(value, detail),
          onTap: () => ModernColumns.show(
            context,
            id: 'event:${drivechainEventId(event)}',
            (context, close) => DrivechainEventReceipt(event: event, close: close),
          ),
        );
      },
    );
  }
}

/// The newest drivechain events of every chain, or of the chain in [slot].
class DrivechainActivitySection extends StatelessWidget {
  static const int maxRows = 3;

  final int? slot;

  /// Null leaves out "See all".
  final Future<void> Function()? onSeeAll;

  const DrivechainActivitySection({super.key, this.slot, required this.onSeeAll});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<DrivechainActivityViewModel>.reactive(
    viewModelBuilder: () => DrivechainActivityViewModel(),
    builder: (context, model, _) {
      final events = [
        for (final event in model.events)
          if (slot == null || event.slot == slot) event,
      ].take(maxRows);
      return Column(
        key: const ValueKey('home_drivechain'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ModernSectionHead(
            'Drivechain Activity',
            actions: [if (onSeeAll != null) ModernLink.seeAll(onTap: onSeeAll)],
          ),
          const SizedBox(height: 12),
          ModernCard(
            padding: const EdgeInsets.symmetric(horizontal: modernCardPadding, vertical: 10),
            child: DrivechainEventList(model: model, events: events.toList(), showChain: slot == null),
          ),
        ],
      );
    },
  );
}

/// The rows of [events], with the loading, empty and error state of [model].
class DrivechainEventList extends StatelessWidget {
  final DrivechainActivityViewModel model;
  final List<DrivechainEvent> events;
  final bool showChain;
  final String emptyText;

  const DrivechainEventList({
    super.key,
    required this.model,
    required this.events,
    this.showChain = true,
    this.emptyText = 'No drivechain events in the last blocks',
  });

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (model.loading)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 32),
          child: Center(child: LoadingIndicator()),
        )
      else if (events.isEmpty && model.readError == null)
        ModernEmpty(emptyText),
      for (final event in events)
        DrivechainEventRow(key: ValueKey(drivechainEventId(event)), event: event, showChain: showChain),
      if (model.readError case final error?)
        Padding(padding: const EdgeInsets.only(bottom: 10), child: ModernCardError(error)),
    ],
  );
}

/// The large title of the receipt of [e].
String drivechainReceiptTitle(DrivechainEvent e, FormatterProvider formatter) {
  final name = drivechainEventName(e);
  final amount = drivechainAmount(e, formatter);
  return switch (e.kind) {
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_DEPOSIT =>
      'Deposit${amount == null ? '' : ' of $amount'}${e.address.isEmpty ? '' : ' to'}',
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_VOTE => '${drivechainVotes(e)} for $name',
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PAID when amount != null => 'Withdrawal of $amount paid',
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_SIDECHAIN_PROPOSAL => '$name in slot ${e.slot}',
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_SIDECHAIN_ACTIVATED => '$name activated in slot ${e.slot}',
    _ => drivechainEventTitle(e.kind),
  };
}

/// What happened to a bundle or a proposal until [e], and what comes next.
List<ReceiptStep> drivechainReceiptSteps(DrivechainEvent e) {
  final time = _eventTime(e);
  final at = time == null ? '' : receiptTime(time);
  final l1 = activeTicker.name;
  final progress = voteProgress(e.acks, e.ackThreshold);
  return switch (e.kind) {
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PROPOSED => [
      ReceiptStep('Bundle Proposed', at, ReceiptStepState.done),
      const ReceiptStep('Miners Vote', '', ReceiptStepState.current),
      ReceiptStep('Paid Out on $l1', '', ReceiptStepState.next),
    ],
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_VOTE => [
      const ReceiptStep('Bundle Proposed', '', ReceiptStepState.done),
      ReceiptStep('Miners Vote', drivechainVotes(e), ReceiptStepState.current, progress: progress),
      ReceiptStep(
        'Paid Out on $l1',
        e.ackThreshold + 1 - e.acks > e.blocksLeft
            ? 'Too few blocks left for the votes'
            : payoutEstimate(e.acks, e.ackThreshold),
        ReceiptStepState.next,
      ),
    ],
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PAID => [
      const ReceiptStep('Bundle Proposed', '', ReceiptStepState.done),
      const ReceiptStep('Miners Voted', '', ReceiptStepState.done),
      ReceiptStep('Paid Out on $l1', at, ReceiptStepState.done),
    ],
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_FAILED => [
      const ReceiptStep('Bundle Proposed', '', ReceiptStepState.done),
      ReceiptStep('The Bundle Failed', at, ReceiptStepState.failed),
    ],
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_SIDECHAIN_PROPOSAL => [
      ReceiptStep('Sidechain Proposed', '${_blocks(e.age)} ago', ReceiptStepState.done),
      ReceiptStep('Miners Vote', drivechainVotes(e), ReceiptStepState.current, progress: progress),
      const ReceiptStep('Sidechain Active', '', ReceiptStepState.next),
    ],
    _ => const [],
  };
}

/// The receipt of one drivechain event, with every field the chain gives.
class DrivechainEventReceipt extends StatelessWidget {
  final DrivechainEvent event;
  final Future<void> Function() close;

  const DrivechainEventReceipt({super.key, required this.event, required this.close});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();
    return ListenableBuilder(listenable: formatter, builder: (context, _) => _receipt(context, formatter));
  }

  Widget _receipt(BuildContext context, FormatterProvider formatter) {
    final e = event;
    final time = _eventTime(e);
    Widget copy(String label, String value) => ModernValueRow(
      label,
      shortId(value),
      onTap: () => copyValue(context, label, value),
    );
    return ModernReceipt(
      key: const Key('drivechain_event_receipt'),
      close: close,
      icon: drivechainEventIcon(e),
      color: chainColor(drivechainEventChain(e)) ?? SailTheme.of(context).colors.orange,
      title: drivechainReceiptTitle(e, formatter),
      address: e.address,
      amountSats: switch (e.kind) {
        DrivechainEventKind.DRIVECHAIN_EVENT_KIND_DEPOSIT ||
        DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PAID when e.amountSatoshi > 0 => e.amountSatoshi.toInt(),
        _ => null,
      },
      rows: [
        ModernValueRow('Sidechain', '${drivechainEventName(e)} · Slot ${e.slot}'),
        if (time != null) ModernValueRow('Date', receiptTime(time)),
        if (e.kind == DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PAID)
          ModernValueRow('Payouts', '${e.payoutCount}'),
        if (e.kind == DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_VOTE)
          ModernValueRow('Blocks Left', formatWithThousandSpacers(e.blocksLeft)),
        if (drivechainBmmFee(e, formatter) case final fee?) ModernValueRow('Fee', fee),
        if (e.m6id.isNotEmpty) copy('Bundle', txidOrder(e.m6id)),
        if (e.bmmCommitment.isNotEmpty) copy('h*', e.bmmCommitment),
        if (e.txid.isNotEmpty) copy('TXID', e.txid),
        ModernValueRow('Block', formatWithThousandSpacers(e.blockHeight)),
      ],
      steps: drivechainReceiptSteps(e),
      buttons: [
        if (e.blockHash.isNotEmpty)
          ModernButton('View in Explorer', onPressed: () async => openBlockInExplorer(e.blockHash)),
      ],
    );
  }
}
