import 'dart:convert';

import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/pages/sidechains/activity_table.dart';
import 'package:bitwindow/pages/wallet/widgets/wallet_v2_parts.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/utils/csv.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:intl/intl.dart';
import 'package:sail_ui/sail_ui.dart';

/// Saves [items] as a CSV file the user picks.
Future<void> exportActivityCsv(BuildContext context, List<ActivityItem> items) async {
  if (items.isEmpty) {
    showSailToast(context, 'No activity to export');
    return;
  }
  final result = await FilePicker.saveFile(
    dialogTitle: 'Export activity to CSV',
    fileName: 'bitwindow-sidechain-activity-${DateFormat('yyyy-MM-dd').format(DateTime.now())}.csv',
    bytes: Uint8List.fromList(utf8.encode(encodeCsv(activityCsvRows(items)))),
  );
  if (result != null && context.mounted) {
    showSailToast(context, 'Activity exported to ${result.toFilePath()}');
  }
}

/// The items that pass the slot, type, date and search filters.
List<ActivityItem> filterActivity(
  List<ActivityItem> items, {
  int? slot,
  ActivityKind? kind,
  ({DateTime start, DateTime end})? range,
  String query = '',
}) => [
  for (final item in items)
    if ((slot == null || item.slot == slot) &&
        (kind == null || item.kind == kind) &&
        (range == null || (item.time != null && isInDateRange(item.time!, range))) &&
        activityMatches(item, query))
      item,
];

/// The deposits and withdrawals of every sidechain, with filters and the receipt of the picked row.
class SidechainActivityTab extends StatefulWidget {
  /// The clock of the date lines.
  static DateTime Function() clock = DateTime.now;

  const SidechainActivityTab({super.key});

  @override
  State<SidechainActivityTab> createState() => _SidechainActivityTabState();
}

class _SidechainActivityTabState extends State<SidechainActivityTab> {
  final TextEditingController _search = TextEditingController();
  int? _slot;
  ActivityKind? _kind;
  ({DateTime start, DateTime end})? _range;
  String? _selected;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accounts = GetIt.I<AccountsProvider>();
    final sidechains = GetIt.I<SidechainProvider>();
    return ListenableBuilder(
      listenable: Listenable.merge([accounts, sidechains, GetIt.I<FormatterProvider>()]),
      builder: (context, _) {
        final moves = accounts.activity;
        final items = filterActivity(moves, slot: _slot, kind: _kind, range: _range, query: _search.text);
        final selected = moves.where((i) => i.id == _selected).firstOrNull;
        final error = accounts.readError;
        return SailPageWithPanel(
          narrowWidth: walletNarrowWidth,
          panel: selected == null
              ? null
              : ActivityReceiptPanel(item: selected, onClose: () async => setState(() => _selected = null)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: SailStyleValues.padding08,
                runSpacing: SailStyleValues.padding08,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 260,
                    child: WalletSearchField(controller: _search, hintText: 'Search txid, address, note, name'),
                  ),
                  SailDropdownButton<int?>(
                    key: const Key('activity_chain_filter'),
                    value: _slot,
                    variant: ButtonVariant.secondary,
                    items: [
                      const SailDropdownItem<int?>(value: null, label: 'All sidechains'),
                      for (final (slot, chain) in sidechains.sidechains.indexed)
                        if (chain != null || slot == _slot)
                          SailDropdownItem<int?>(value: slot, label: chain?.info.title ?? 'Slot $slot'),
                    ],
                    onChanged: (v) => setState(() => _slot = v),
                  ),
                  SailDropdownButton<ActivityKind?>(
                    key: const Key('activity_type_filter'),
                    value: _kind,
                    variant: ButtonVariant.secondary,
                    items: const [
                      SailDropdownItem<ActivityKind?>(value: null, label: 'All types'),
                      SailDropdownItem<ActivityKind?>(value: ActivityKind.deposit, label: 'Deposits'),
                      SailDropdownItem<ActivityKind?>(value: ActivityKind.withdrawal, label: 'Withdrawals'),
                    ],
                    onChanged: (v) => setState(() => _kind = v),
                  ),
                  WalletDateRangeButton(range: _range, onChanged: (r) => setState(() => _range = r)),
                  SailButton(
                    label: 'Export CSV',
                    variant: ButtonVariant.ghost,
                    small: true,
                    onPressed: () async => exportActivityCsv(context, items),
                  ),
                ],
              ),
              if (error != null) ...[
                const SailSpacing(SailStyleValues.padding08),
                SailInlineError(error),
              ],
              const SailSpacing(SailStyleValues.padding08),
              Expanded(
                child: SailSkeletonizer(
                  description: 'Waiting for the wallet history',
                  enabled: !accounts.activityLoaded,
                  child: ActivityTable(
                    items: items,
                    now: SidechainActivityTab.clock(),
                    selectedId: selected?.id,
                    emptyText: accounts.activityLoaded
                        ? (items.length == moves.length ? 'No sidechain activity yet' : 'No activity matches')
                        : null,
                    onTap: (item) => setState(() => _selected = item.id == _selected ? null : item.id),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
