import 'package:auto_route/auto_route.dart';
import 'package:flutter/foundation.dart' as foundation;
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:zside/pages/tabs/zside/modern_zside.dart';
import 'package:zside/pages/tabs/zside/zside_bill_page.dart';
import 'package:zside/pages/tabs/zside/zside_melt_cast_classic.dart';
import 'package:zside/providers/cast_provider.dart';
import 'package:zside/providers/zside_provider.dart';
import 'package:zside/widgets/containers/tabs/zside_tab_widgets.dart';

@RoutePage()
class ZSideMeltCastTabPage extends StatelessWidget {
  const ZSideMeltCastTabPage({super.key});

  @override
  Widget build(BuildContext context) {
    if (!SailTheme.of(context).isClassic) {
      return const ZSideView(lead: ZSideLead.meltCast);
    }
    if (!SailStyleValues.phoneLayout(context)) {
      return const ClassicMeltCastPage();
    }
    return ViewModelBuilder.reactive(
      viewModelBuilder: () => ZSideMeltCastViewModel(),
      builder: ((context, model, child) {
        final melts = MeltCastCard(
          title: 'Pending Melts',
          subtitle: 'See list of ongoing melts and their status',
          menuItems: () => [
            SailMenuItem(onSelected: () => model.meltHelp(context), child: SailText.primary12('Melt Help')),
            SailMenuItem(
              onSelected: () => model.doEverything(context),
              child: SailText.primary12('Do Everything for Me'),
            ),
            SailMenuItem(
              onSelected: () => model.consolidateTransparent(context),
              child: SailText.primary12('Consolidate Transparent'),
            ),
          ],
          table: PendingMeltTable(entries: model.pendingMelts, onMelt: () => model.melt(context)),
        );
        final casts = MeltCastCard(
          title: 'Pending Casts',
          subtitle: 'See list of ongoing casts and their status',
          menuItems: () => [
            SailMenuItem(onSelected: () => model.castHelp(context), child: SailText.primary12('Cast Help')),
            SailMenuItem(onSelected: () => model.viewBills(context), child: SailText.primary12('Bill Amounts')),
            SailMenuItem(
              onSelected: () => model.consolidateShielded(context),
              child: SailText.primary12('Consolidate Private'),
            ),
          ],
          table: PendingCastsTable(entries: model.pendingNonEmptyBills, chain: model.chain),
        );

        return QtPage(
          child: SingleChildScrollView(
            child: SailColumn(
              spacing: SailStyleValues.padding12,
              children: [
                MeltButton(onPressed: () async => model.melt(context)),
                SizedBox(height: 360, child: melts),
                CastButton(onPressed: () async => model.cast(context)),
                SizedBox(height: 360, child: casts),
              ],
            ),
          ),
        );
      }),
    );
  }
}

/// A phone card of pending melts or casts: the title, a "…" menu, a help line and the table.
class MeltCastCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<SailMenuEntity> Function() menuItems;
  final Widget table;

  const MeltCastCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.menuItems,
    required this.table,
  });

  @override
  Widget build(BuildContext context) {
    return SailCard(
      bottomPadding: false,
      title: title,
      widgetHeaderEnd: SailRowMenuButton(items: menuItems),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SailText.secondary13(subtitle),
          const SizedBox(height: SailStyleValues.padding08),
          Expanded(child: table),
        ],
      ),
    );
  }
}

class ZSideMeltCastViewModel extends BaseViewModel {
  final log = Logger(level: Level.debug);
  ZSideProvider get _zsideProvider => GetIt.I.get<ZSideProvider>();
  CastProvider get _castProvider => GetIt.I.get<CastProvider>();
  SidechainBalanceProvider get _balanceProvider => GetIt.I.get<SidechainBalanceProvider>();
  ZSideRPC get _rpc => GetIt.I.get<ZSideRPC>();

  Binary get chain => _rpc.chain;
  String get zsideAddress => _zsideProvider.zsideAddress;
  List<PendingShield> get pendingMelts =>
      _zsideProvider.utxosToMelt.where((element) => element.executeTime.isAfter(DateTime.now())).toList();
  List<PendingCastBill> get pendingNonEmptyBills =>
      _castProvider.futureCasts.where((element) => element.pendingShields.isNotEmpty).toList();

  List<CoreTransaction> get transparentTransactions => _zsideProvider.transparentTransactions;
  List<ShieldedUTXO> get privateTransactions => _zsideProvider.privateTransactions;

  double get balance => _balanceProvider.balance + _balanceProvider.pendingBalance;

  bool castMode = true;

  void setCastMode(bool to) {
    castMode = to;
    notifyListeners();
  }

  ZSideMeltCastViewModel() {
    _zsideProvider.addListener(notifyListeners);
    _castProvider.addListener(notifyListeners);
    _balanceProvider.addListener(notifyListeners);
  }

  void melt(BuildContext context) async {
    await showThemedDialog(
      context: context,
      builder: (BuildContext context) {
        return const MeltAction(
          doEverythingMode: false,
        );
      },
    );
  }

  void cast(BuildContext context) async {
    await showThemedDialog(
      context: context,
      builder: (BuildContext context) {
        return const CastAction();
      },
    );
  }

  void meltSingle(BuildContext context, UnshieldedUTXO unshieldedUTXO) async {
    await showThemedDialog(
      context: context,
      builder: (BuildContext context) {
        return MeltSingleUTXOAction(utxo: unshieldedUTXO);
      },
    );
  }

  Future<void> meltHelp(BuildContext context) async {
    await showThemedDialog(
      context: context,
      builder: (BuildContext context) {
        return const MeltHelp();
      },
    );
  }

  Future<void> castHelp(BuildContext context) async {
    await showThemedDialog(
      context: context,
      builder: (BuildContext context) {
        return const CastHelp();
      },
    );
  }

  Future<void> meltAndCastHelp(BuildContext context) async {
    await showThemedDialog(
      context: context,
      builder: (BuildContext context) {
        return const MeltAndCastHelp();
      },
    );
  }

  Future<void> doEverything(BuildContext context) async {
    await showThemedDialog(
      context: context,
      builder: (BuildContext context) {
        return const MeltAction(
          doEverythingMode: true,
        );
      },
    );
  }

  Future<void> viewBills(BuildContext context) async {
    await showBillAmounts(context);
  }

  void consolidateTransparent(BuildContext context) async {
    await showThemedDialog(
      context: context,
      builder: (BuildContext context) {
        return const ConsolidateTransparentAction();
      },
    );
  }

  void consolidateShielded(BuildContext context) async {
    await showThemedDialog(
      context: context,
      builder: (BuildContext context) {
        return const ConsolidateShieldedAction();
      },
    );
  }

  @override
  void dispose() {
    super.dispose();
    _zsideProvider.removeListener(notifyListeners);
    _castProvider.removeListener(notifyListeners);
    _balanceProvider.removeListener(notifyListeners);
  }
}

class PendingMeltTable extends StatefulWidget {
  final List<PendingShield> entries;
  final VoidCallback onMelt;

  const PendingMeltTable({
    super.key,
    required this.entries,
    required this.onMelt,
  });

  @override
  State<PendingMeltTable> createState() => _PendingMeltTableState();
}

class _PendingMeltTableState extends State<PendingMeltTable> {
  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I<FormatterProvider>();

    return ListenableBuilder(
      listenable: formatter,
      builder: (context, child) => SailTable(
        getRowId: (index) => widget.entries[index].utxo.raw,
        headerBuilder: (context) => const [
          SailTableHeaderCell(name: 'Amount'),
          SailTableHeaderCell(name: 'Address'),
          SailTableHeaderCell(name: 'Date'),
          SailTableHeaderCell(name: '# Conf'),
        ],
        contextMenuItems: (rowId) => [
          SailMenuItem(
            child: Row(
              children: [
                SailSVG.icon(SailSVGAsset.iconSearch, width: 16),
                const SizedBox(width: 8),
                SailText.primary13('View Details'),
              ],
            ),
            onSelected: () {
              final entry = widget.entries.firstWhere((e) => e.utxo.raw == rowId);
              showThemedDialog(
                context: context,
                builder: (context) => PendingMeltView(tx: entry),
              );
            },
          ),
        ],
        rowBuilder: (context, row, selected) {
          final entry = widget.entries[row];
          return [
            SailTableCell(
              value: formatter.formatBTC(entry.utxo.amount),
            ),
            SailTableCell(value: entry.utxo.address),
            SailTableCell(value: formatTime(entry.executeTime)),
            SailTableCell(value: entry.utxo.confirmations.toString()),
          ];
        },
        rowCount: widget.entries.length,
      ),
    );
  }
}

class PendingCastsTable extends StatefulWidget {
  final List<PendingCastBill> entries;
  final Binary chain;

  const PendingCastsTable({
    super.key,
    required this.entries,
    required this.chain,
  });

  @override
  State<PendingCastsTable> createState() => _PendingCastsTableState();
}

class _PendingCastsTableState extends State<PendingCastsTable> {
  String sortColumn = 'executeTime';
  bool sortAscending = true;
  List<PendingCastBill> entries = [];

  @override
  void initState() {
    super.initState();
    entries = widget.entries;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!foundation.listEquals(entries, widget.entries)) {
      entries = List.from(widget.entries);
      sortEntries();
    }
  }

  void onSort(String column) {
    setState(() {
      if (sortColumn == column) {
        sortAscending = !sortAscending;
      } else {
        sortColumn = column;
        sortAscending = true;
      }
      sortEntries();
    });
  }

  void sortEntries() {
    entries.sort((a, b) {
      dynamic aValue;
      dynamic bValue;

      switch (sortColumn) {
        case 'amount':
          aValue = a.castAmount;
          bValue = b.castAmount;
          break;
        case 'executeTime':
          aValue = a.executeTime.millisecondsSinceEpoch;
          bValue = b.executeTime.millisecondsSinceEpoch;
          break;
        case 'powerOf':
          aValue = a.powerOf;
          bValue = b.powerOf;
          break;
      }

      return sortAscending ? aValue.compareTo(bValue) : bValue.compareTo(aValue);
    });
  }

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I<FormatterProvider>();

    return ListenableBuilder(
      listenable: formatter,
      builder: (context, child) => SailTable(
        getRowId: (index) => entries[index].powerOf.toString(),
        headerBuilder: (context) => [
          SailTableHeaderCell(
            name: 'Bill Amount',
            onSort: () => onSort('amount'),
          ),
          SailTableHeaderCell(
            name: 'Broadcast Day',
            onSort: () => onSort('executeTime'),
          ),
          SailTableHeaderCell(
            name: 'Power',
            onSort: () => onSort('powerOf'),
          ),
          const SailTableHeaderCell(name: 'ETA'),
        ],
        rowBuilder: (context, row, selected) {
          final entry = entries[row];
          return [
            SailTableCell(
              value: formatter.formatBTC(entry.castAmount.toDouble()),
              monospace: true,
            ),
            SailTableCell(
              value: formatTime(entry.executeTime),
            ),
            SailTableCell(
              value: entry.powerOf.toString(),
            ),
            SailTableCell(
              value: formatExecuteIn(entry.executeIn),
            ),
          ];
        },
        rowCount: entries.length,
        sortColumnIndex: [
          'amount',
          'executeTime',
          'powerOf',
        ].indexOf(sortColumn),
        sortAscending: sortAscending,
        onDoubleTap: (rowId) {
          final bill = entries.firstWhere(
            (b) => b.powerOf.toString() == rowId,
          );
          _showBillDetails(context, bill);
        },
      ),
    );
  }

  void _showBillDetails(BuildContext context, PendingCastBill bill) {
    final formatter = GetIt.I<FormatterProvider>();
    showThemedDialog(
      context: context,
      builder: (context) => SailModal(
        constraints: const BoxConstraints(maxWidth: 800),
        child: SailCard(
          title: 'Cast Bill Details',
          withCloseButton: true,
          subtitle: 'Details of the selected cast bill',
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DetailRow(label: 'Amount', value: formatter.formatBTC(bill.castAmount.toDouble())),
                DetailRow(label: 'Execute Time', value: formatTime(bill.executeTime)),
                DetailRow(label: 'Power', value: bill.powerOf.toString()),
                DetailRow(label: 'ETA', value: formatExecuteIn(bill.executeIn)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The time left before a cast runs, such as "3 days". A time in the past is "0 minutes".
String formatExecuteIn(Duration left) {
  final duration = left.isNegative ? Duration.zero : left;
  if (duration.inDays > 1) {
    return _count(duration.inDays, 'day');
  }

  final hours = duration.inHours;
  final minutes = duration.inMinutes % 60;

  if (duration.inDays == 1) {
    return '1 day ${_count(hours % 24, 'hour')}';
  }

  if (hours == 0) {
    return _count(minutes, 'minute');
  }

  return minutes > 0 ? '${_count(hours, 'hour')} ${_count(minutes, 'minute')}' : _count(hours, 'hour');
}

String _count(int n, String unit) => n == 1 ? '$n $unit' : '$n ${unit}s';

/// The Melt action card above the pending melts on a phone.
class MeltButton extends StatelessWidget {
  final Future<void> Function() onPressed;

  const MeltButton({
    super.key,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return _PhoneActionCard(
      icon: SailSVGAsset.iconMelt,
      title: 'Melt',
      line: 'Click here to Melt ALL of your transparent Coins',
      onPressed: onPressed,
    );
  }
}

/// The Cast action card above the pending casts on a phone.
class CastButton extends StatelessWidget {
  final Future<void> Function() onPressed;

  const CastButton({
    super.key,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return _PhoneActionCard(
      icon: SailSVGAsset.iconCast,
      title: 'Cast',
      line: 'Click here to Cast 95-100% of your z-value as 4 new Coins',
      onPressed: onPressed,
    );
  }
}

class _PhoneActionCard extends StatelessWidget {
  final SailSVGAsset icon;
  final String title;
  final String line;
  final Future<void> Function() onPressed;

  const _PhoneActionCard({required this.icon, required this.title, required this.line, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);

    return SailTappable(
      onTap: onPressed,
      borderRadius: theme.chrome.radiusLarge,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(SailStyleValues.padding16),
        decoration: BoxDecoration(
          borderRadius: theme.chrome.radiusLarge,
          color: theme.chrome.panel(theme.colors).color,
          border: Border.all(color: theme.colors.border),
        ),
        child: SailColumn(
          spacing: SailStyleValues.padding04,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SailRow(
              spacing: SailStyleValues.padding08,
              children: [
                SailSVG.icon(icon, color: theme.colors.text, height: 18),
                SailText.primary16(title, bold: true),
              ],
            ),
            SailText.secondary12(line),
          ],
        ),
      ),
    );
  }
}

class PendingMeltView extends StatelessWidget {
  final PendingShield tx;

  const PendingMeltView({
    super.key,
    required this.tx,
  });

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I<FormatterProvider>();

    return SailModal(
      constraints: const BoxConstraints(maxWidth: 800),
      child: SailCard(
        title: 'Pending Melt Details',
        withCloseButton: true,
        subtitle: 'Details of the selected pending melt',
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DetailRow(
                label: 'Amount',
                value: formatter.formatBTC(tx.utxo.amount),
              ),
              DetailRow(
                label: 'From Address',
                value: tx.utxo.address,
              ),
              DetailRow(
                label: 'Execute Time',
                value: formatTime(tx.executeTime),
              ),
              DetailRow(
                label: 'Confirmations',
                value: tx.utxo.confirmations.toString(),
              ),
              DetailRow(
                label: 'Raw Transaction',
                value: tx.utxo.raw,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
