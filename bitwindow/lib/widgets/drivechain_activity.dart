import 'dart:async';

import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/pages/wallet/widgets/wallet_v2_parts.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:bitwindow/widgets/modern_drivechain.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';

/// The tabs of the Drivechain Activity card.
enum DrivechainActivityTab {
  overview('Overview'),
  deposits('Deposits'),
  withdrawals('Withdrawals'),
  bmm('BMM'),
  proposals('Proposals');

  final String label;

  const DrivechainActivityTab(this.label);
}

/// The tab that shows [kind] next to the Overview.
DrivechainActivityTab drivechainEventTab(DrivechainEventKind kind) => switch (kind) {
  DrivechainEventKind.DRIVECHAIN_EVENT_KIND_DEPOSIT => DrivechainActivityTab.deposits,
  DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PROPOSED ||
  DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_VOTE ||
  DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PAID ||
  DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_FAILED => DrivechainActivityTab.withdrawals,
  DrivechainEventKind.DRIVECHAIN_EVENT_KIND_BMM_BLOCK => DrivechainActivityTab.bmm,
  _ => DrivechainActivityTab.proposals,
};

/// The events of [tab], in the order of [events].
List<DrivechainEvent> drivechainEventsOf(
  List<DrivechainEvent> events,
  DrivechainActivityTab tab,
) => tab == DrivechainActivityTab.overview
    ? events
    : [
        for (final e in events)
          if (drivechainEventTab(e.kind) == tab) e,
      ];

/// The name of the event of [kind].
String drivechainEventTitle(DrivechainEventKind kind) => switch (kind) {
  DrivechainEventKind.DRIVECHAIN_EVENT_KIND_DEPOSIT => 'Deposit',
  DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PROPOSED => 'Withdrawal Proposed',
  DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_VOTE => 'Withdrawal Vote',
  DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PAID => 'Withdrawal Paid',
  DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_FAILED => 'Withdrawal Failed',
  DrivechainEventKind.DRIVECHAIN_EVENT_KIND_BMM_BLOCK => 'BMM Block',
  DrivechainEventKind.DRIVECHAIN_EVENT_KIND_SIDECHAIN_PROPOSAL => 'Sidechain Proposal',
  DrivechainEventKind.DRIVECHAIN_EVENT_KIND_SIDECHAIN_ACTIVATED => 'Sidechain Activated',
  _ => 'Event',
};

/// "1 412 / 13 150 acks".
String drivechainAcks(DrivechainEvent e) =>
    '${formatWithThousandSpacers(e.acks)} / ${formatWithThousandSpacers(e.ackThreshold)} acks';

/// The amount of [e], or null when the event moves no known amount.
String? drivechainAmount(DrivechainEvent e, FormatterProvider formatter) =>
    e.amountSatoshi == 0 ? null : formatter.formatSats(e.amountSatoshi.toInt());

/// The fee the M8 of a BMM block paid the miner, or null when it is unknown.
String? drivechainBmmFee(DrivechainEvent e, FormatterProvider formatter) =>
    e.hasBmmFeeSats() ? formatter.formatSats(e.bmmFeeSats.toInt()) : null;

/// The one-line detail of [e] in the Overview.
String drivechainEventDetail(DrivechainEvent e, FormatterProvider formatter) {
  final bundle = 'Bundle ${shortId(e.m6id)}';
  return switch (e.kind) {
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_DEPOSIT => drivechainAmount(e, formatter) ?? '',
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PROPOSED => bundle,
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_VOTE => '$bundle · ${drivechainAcks(e)}',
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PAID => [
      drivechainAmount(e, formatter) ?? bundle,
      _payouts(e),
    ].join(' · '),
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_FAILED => bundle,
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_BMM_BLOCK => [
      'h* ${shortId(e.bmmCommitment)}',
      if (drivechainBmmFee(e, formatter) case final fee?) 'fee $fee',
    ].join(' · '),
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_SIDECHAIN_PROPOSAL =>
      '${e.title} · Slot ${e.slot} · ${drivechainAcks(e)}',
    DrivechainEventKind.DRIVECHAIN_EVENT_KIND_SIDECHAIN_ACTIVATED => '${e.title} · Slot ${e.slot}',
    _ => '',
  };
}

String _payouts(DrivechainEvent e) => '${e.payoutCount} ${e.payoutCount == 1 ? 'payout' : 'payouts'}';

/// The status of [e] in its side panel.
(String, SailStatusTone) drivechainEventStatus(DrivechainEvent e) => switch (e.kind) {
  DrivechainEventKind.DRIVECHAIN_EVENT_KIND_DEPOSIT => (
    'Deposited · Block ${formatWithThousandSpacers(e.blockHeight)}',
    SailStatusTone.success,
  ),
  DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PROPOSED => (
    'Proposed · Block ${formatWithThousandSpacers(e.blockHeight)}',
    SailStatusTone.info,
  ),
  DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_VOTE => (
    drivechainAcks(e),
    SailStatusTone.warning,
  ),
  DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PAID => (
    'Paid · Block ${formatWithThousandSpacers(e.blockHeight)}',
    SailStatusTone.success,
  ),
  DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_FAILED => (
    'Failed · Block ${formatWithThousandSpacers(e.blockHeight)}',
    SailStatusTone.error,
  ),
  DrivechainEventKind.DRIVECHAIN_EVENT_KIND_BMM_BLOCK => (
    'BMM · Block ${formatWithThousandSpacers(e.blockHeight)}',
    SailStatusTone.info,
  ),
  DrivechainEventKind.DRIVECHAIN_EVENT_KIND_SIDECHAIN_PROPOSAL => (
    drivechainAcks(e),
    SailStatusTone.warning,
  ),
  DrivechainEventKind.DRIVECHAIN_EVENT_KIND_SIDECHAIN_ACTIVATED => (
    'Active · Block ${formatWithThousandSpacers(e.blockHeight)}',
    SailStatusTone.success,
  ),
  _ => ('', SailStatusTone.neutral),
};

/// The icon of the sidechain of [e], as the chain rail shows it.
SailSVGAsset drivechainEventIcon(DrivechainEvent e) => chainRailIcon(drivechainEventChain(e));

/// The chain type of the slot of [e].
BinaryType drivechainEventChain(DrivechainEvent e) =>
    Sidechain.fromSlot(e.slot)?.type ?? BinaryType.BINARY_TYPE_UNSPECIFIED;

/// A square with the icon of the chain of [e], tinted in the chain colour.
class DrivechainEventIcon extends StatelessWidget {
  final DrivechainEvent event;

  const DrivechainEventIcon({super.key, required this.event});

  static const double size = 24;

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final color = chainColor(drivechainEventChain(event)) ?? theme.colors.icon;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: theme.chrome.radiusSmall,
      ),
      child: SailSVG.icon(
        drivechainEventIcon(event),
        width: 14,
        height: 14,
        color: color,
      ),
    );
  }
}

/// The table row id of [e].
String drivechainEventId(DrivechainEvent e) =>
    '${e.kind.value}:${e.slot}:${e.blockHeight}:${e.m6id}:${e.txid}:${e.bmmCommitment}';

String _time(DrivechainEvent e) => e.blockTime == 0 ? '—' : formatTime(Timestamp(seconds: e.blockTime).toDateTime());

/// The Drivechain Activity data, read on each new mainchain tip. The server reads the chain once per tip, and
/// the BMM fees a few blocks per read, so the data is also read every 30 seconds.
class DrivechainActivityViewModel extends BaseViewModel {
  static const refreshInterval = Duration(seconds: 30);

  BitwindowRPC get _rpc => GetIt.I.get<BitwindowRPC>();
  SyncProvider get _sync => GetIt.I.get<SyncProvider>();

  List<DrivechainEvent> events = const [];
  String? readError;
  bool loading = true;
  Timer? _timer;
  bool _reading = false;
  bool _readAgain = false;

  DrivechainActivityViewModel() {
    _sync.onNewBlock(_onNewBlock);
    unawaited(fetch());
    _timer = Timer.periodic(refreshInterval, (_) => unawaited(fetch()));
  }

  void _onNewBlock(int _) => unawaited(fetch());

  /// Reads the events. A call during a read starts one more read after it, so an older answer never
  /// replaces a newer one.
  Future<void> fetch() async {
    if (_reading) {
      _readAgain = true;
      return;
    }
    _reading = true;
    try {
      do {
        _readAgain = false;
        await _read();
      } while (_readAgain && !disposed);
    } finally {
      _reading = false;
    }
  }

  Future<void> _read() async {
    try {
      final response = await _rpc.drivechain.listDrivechainActivity();
      events = response.events;
      readError = response.bmmFeeError.isEmpty ? null : 'Could not read the BMM fees: ${response.bmmFeeError}';
    } catch (e) {
      readError = e.toString();
    }
    loading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _sync.offNewBlock(_onNewBlock);
    super.dispose();
  }
}

/// The Drivechain Activity card: every BIP300/301 event of the last blocks, with a tab for each kind.
class DrivechainActivityCard extends StatelessWidget {
  const DrivechainActivityCard({super.key});

  static const double tableHeight = 400;

  @override
  Widget build(BuildContext context) {
    if (!SailTheme.of(context).isClassic) {
      final conf = GetIt.I.get<BitcoinConfProvider>();
      return ListenableBuilder(
        listenable: conf,
        builder: (context, _) =>
            DrivechainActivitySection(onSeeAll: conf.drivechainFeaturesAvailable ? showDrivechain : null),
      );
    }
    return ViewModelBuilder<DrivechainActivityViewModel>.reactive(
      viewModelBuilder: () => DrivechainActivityViewModel(),
      builder: (context, model, child) => DrivechainActivityView(
        events: model.events,
        error: model.readError,
        loading: model.loading,
      ),
    );
  }
}

class DrivechainActivityView extends StatelessWidget {
  /// The narrowest card content that holds the title and every tab on one line.
  static const double inlineTabsMinWidth = 840;

  final List<DrivechainEvent> events;
  final String? error;
  final bool loading;

  const DrivechainActivityView({
    super.key,
    required this.events,
    this.error,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    final error = this.error;
    final title = SailText.primary15('Drivechain Activity', bold: true);
    Widget tabs(bool inline) => InlineTabBar(
      leading: inline ? title : null,
      tabs: [
        for (final tab in DrivechainActivityTab.values)
          SingleTabItem(
            label: tab.label,
            child: SailSkeletonizer(
              description: 'Waiting for the enforcer to read the drivechain events..',
              enabled: loading,
              child: DrivechainEventTable(
                tab: tab,
                events: drivechainEventsOf(events, tab),
              ),
            ),
          ),
      ],
    );
    return SailCard(
      key: const Key('drivechain_activity'),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final inline = constraints.maxWidth >= inlineTabsMinWidth;
          return SailColumn(
            spacing: SailStyleValues.padding04,
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: constraints.hasBoundedHeight ? MainAxisSize.max : MainAxisSize.min,
            children: [
              if (!inline)
                SizedBox(
                  height: 36,
                  child: Align(alignment: Alignment.centerLeft, child: title),
                ),
              if (constraints.hasBoundedHeight)
                Expanded(child: tabs(inline))
              else
                SizedBox(height: DrivechainActivityCard.tableHeight, child: tabs(inline)),
              if (error != null) SailText.secondary12(error),
            ],
          );
        },
      ),
    );
  }
}

/// The events of one tab. A click on a row opens the event in the side panel.
class DrivechainEventTable extends StatelessWidget {
  final DrivechainActivityTab tab;
  final List<DrivechainEvent> events;

  const DrivechainEventTable({
    super.key,
    required this.tab,
    required this.events,
  });

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I<FormatterProvider>();
    final columns = _columns(tab);
    return ListenableBuilder(
      listenable: formatter,
      builder: (context, _) => SailTable(
        getRowId: (index) => drivechainEventId(events[index]),
        headerBuilder: (context) => [
          const SailTableHeaderCell(name: ''),
          for (final column in columns) SailTableHeaderCell(name: column),
        ],
        rowBuilder: (context, row, selected) {
          final e = events[row];
          return [
            SailTableCell(
              value: e.sidechainName,
              width: DrivechainEventIcon.size + SailStyleValues.padding12,
              padding: const EdgeInsets.only(left: SailStyleValues.padding12),
              child: DrivechainEventIcon(
                key: const Key('drivechain_event_icon'),
                event: e,
              ),
            ),
            for (final (i, value) in _values(tab, e, formatter).indexed)
              i == columns.length - 1 || tab == DrivechainActivityTab.overview && i == 2
                  ? SailTableCell(
                      value: value,
                      fill: i != columns.length - 1,
                      hugContent: i == columns.length - 1,
                    )
                  : SailTableCell(value: value, hugContent: true),
          ];
        },
        onRowTap: (id) {
          final event = events.where((e) => drivechainEventId(e) == id).firstOrNull;
          if (event != null) {
            unawaited(showDrivechainEvent(context, event));
          }
        },
        rowMenuButton: false,
        rowCount: events.length,
        emptyPlaceholder:
            'No ${tab == DrivechainActivityTab.overview ? 'drivechain events' : tab.label} in the last blocks',
      ),
    );
  }

  static List<String> _columns(DrivechainActivityTab tab) => switch (tab) {
    DrivechainActivityTab.overview => const [
      'Time',
      'Event',
      'Detail',
      'Block',
    ],
    DrivechainActivityTab.deposits => const [
      'Time',
      'Amount',
      'Address',
      'Block',
    ],
    DrivechainActivityTab.withdrawals => const [
      'Time',
      'Event',
      'Bundle',
      'Acks',
      'Amount',
      'Payouts',
      'Blocks Left',
      'Block',
    ],
    DrivechainActivityTab.bmm => const [
      'Time',
      'Sidechain',
      'h*',
      'Fee',
      'Block',
    ],
    DrivechainActivityTab.proposals => const [
      'Time',
      'Slot',
      'Title',
      'Acks',
      'Age',
      'Block',
    ],
  };

  static List<String> _values(
    DrivechainActivityTab tab,
    DrivechainEvent e,
    FormatterProvider formatter,
  ) {
    final block = formatWithThousandSpacers(e.blockHeight);
    final pending = e.kind == DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_VOTE;
    return switch (tab) {
      DrivechainActivityTab.overview => [
        _time(e),
        drivechainEventTitle(e.kind),
        drivechainEventDetail(e, formatter),
        block,
      ],
      DrivechainActivityTab.deposits => [
        _time(e),
        drivechainAmount(e, formatter) ?? '—',
        e.address,
        block,
      ],
      DrivechainActivityTab.withdrawals => [
        _time(e),
        drivechainEventTitle(e.kind),
        shortId(e.m6id),
        e.ackThreshold == 0 ? '—' : drivechainAcks(e),
        drivechainAmount(e, formatter) ?? '—',
        e.kind == DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PAID ? '${e.payoutCount}' : '—',
        pending ? formatWithThousandSpacers(e.blocksLeft) : '—',
        block,
      ],
      DrivechainActivityTab.bmm => [
        _time(e),
        e.sidechainName,
        shortId(e.bmmCommitment),
        drivechainBmmFee(e, formatter) ?? '—',
        block,
      ],
      DrivechainActivityTab.proposals => [
        _time(e),
        '${e.slot}',
        e.title,
        e.kind == DrivechainEventKind.DRIVECHAIN_EVENT_KIND_SIDECHAIN_PROPOSAL ? drivechainAcks(e) : 'Active',
        e.kind == DrivechainEventKind.DRIVECHAIN_EVENT_KIND_SIDECHAIN_PROPOSAL
            ? '${formatWithThousandSpacers(e.age)} blocks'
            : '—',
        block,
      ],
    };
  }
}

/// Opens [event] in the side panel at the right of the window.
Future<void> showDrivechainEvent(BuildContext context, DrivechainEvent event) => showSailSidePanel(
  context,
  (context, close) => DrivechainEventPanel(event: event, onClose: close),
);

/// The receipt of one drivechain event: amount, status and the details.
class DrivechainEventPanel extends StatelessWidget {
  final DrivechainEvent event;
  final Future<void> Function() onClose;

  const DrivechainEventPanel({
    super.key,
    required this.event,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final e = event;
    final formatter = GetIt.I<FormatterProvider>();
    final amount = drivechainAmount(e, formatter);
    final (status, tone) = drivechainEventStatus(e);

    SailDetailLine copyLine(String label, String value) => SailDetailLine(
      label: label,
      value: shortId(value),
      onTap: () async {
        await Clipboard.setData(ClipboardData(text: value));
        if (context.mounted) {
          showSnackBar(context, 'Copied $value');
        }
      },
    );

    return SailSidePanel(
      key: const Key('drivechain_event_panel'),
      title: drivechainEventTitle(e.kind),
      onClose: onClose,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (amount != null) ...[
            WalletAmountBlock(
              amount: amount,
              sats: '${formatWithThousandSpacers(e.amountSatoshi.toInt())} sats',
            ),
            const SizedBox(height: 12),
          ],
          Align(
            alignment: Alignment.centerLeft,
            child: SailStatusPill(label: status, tone: tone),
          ),
          const SizedBox(height: 16),
          SailDetailGroup(
            title: 'Details',
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            children: [
              if (e.blockTime != 0)
                SailDetailLine(
                  label: 'Date',
                  value: formatTime(
                    DateTime.fromMillisecondsSinceEpoch(
                      e.blockTime.toInt() * 1000,
                    ),
                  ),
                ),
              SailDetailLine(
                label: 'Sidechain',
                value: '${e.sidechainName} · Slot ${e.slot}',
              ),
              if (e.m6id.isNotEmpty) copyLine('Bundle', e.m6id),
              if (e.ackThreshold != 0) SailDetailLine(label: 'Acks', value: drivechainAcks(e)),
              if (e.kind == DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PAID)
                SailDetailLine(label: 'Payouts', value: '${e.payoutCount}'),
              if (e.kind == DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_VOTE)
                SailDetailLine(
                  label: 'Blocks Left',
                  value: formatWithThousandSpacers(e.blocksLeft),
                ),
              if (e.kind == DrivechainEventKind.DRIVECHAIN_EVENT_KIND_SIDECHAIN_PROPOSAL)
                SailDetailLine(
                  label: 'Age',
                  value: '${formatWithThousandSpacers(e.age)} blocks',
                ),
              if (e.address.isNotEmpty) copyLine('Address', e.address),
              if (e.bmmCommitment.isNotEmpty) copyLine('h*', e.bmmCommitment),
              if (drivechainBmmFee(e, formatter) case final fee?) SailDetailLine(label: 'Fee', value: fee),
              if (e.txid.isNotEmpty) copyLine('TXID', e.txid),
              SailDetailLine(
                label: 'Block',
                value: formatWithThousandSpacers(e.blockHeight),
                onTap: e.blockHash.isEmpty ? null : () async => openBlockInExplorer(e.blockHash),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
