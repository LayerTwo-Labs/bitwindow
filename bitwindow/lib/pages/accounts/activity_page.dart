import 'dart:convert';

import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/pages/accounts/activity_table.dart';
import 'package:bitwindow/pages/wallet/widgets/wallet_v2_parts.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/utils/csv.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:intl/intl.dart';
import 'package:sail_ui/sail_ui.dart';

/// Saves [items] as a CSV file the user picks.
Future<void> exportActivityCsv(BuildContext context, List<ActivityItem> items, {String? accountKey}) async {
  if (items.isEmpty) {
    showSailToast(context, 'No activity to export');
    return;
  }
  final result = await FilePicker.saveFile(
    dialogTitle: 'Export activity to CSV',
    fileName: 'bitwindow-activity-${DateFormat('yyyy-MM-dd').format(DateTime.now())}.csv',
    bytes: Uint8List.fromList(utf8.encode(encodeCsv(activityCsvRows(items, accountKey: accountKey)))),
  );
  if (result != null && context.mounted) {
    showSailToast(context, 'Activity exported to ${result.toFilePath()}');
  }
}

/// [items] that pass the account, type, date and search filters.
List<ActivityItem> filterActivity(
  List<ActivityItem> items, {
  String? account,
  ActivityKind? kind,
  ({DateTime start, DateTime end})? range,
  String query = '',
}) => [
  for (final item in items)
    if ((account == null || item.touches(account)) &&
        (kind == null || item.kind == kind) &&
        (range == null || (item.time != null && isInDateRange(item.time!, range))) &&
        activityMatches(item, query))
      item,
];

/// The merged activity of every account, with filters and the receipt of the picked row.
@RoutePage()
class ActivityPage extends StatefulWidget {
  const ActivityPage({super.key});

  /// The clock of the date lines.
  static DateTime Function() clock = DateTime.now;

  static String? _pending;

  /// Shows the receipt of the row [itemId] when the page opens.
  static void select(String? itemId) => _pending = itemId;

  @override
  State<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage> {
  final TextEditingController _search = TextEditingController();
  String? _account;
  ActivityKind? _kind;
  ({DateTime start, DateTime end})? _range;
  String? _selected;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    _takePending();
  }

  void _takePending() {
    if (ActivityPage._pending case final id?) {
      ActivityPage._pending = null;
      _selected = id;
    }
  }

  @override
  void didUpdateWidget(ActivityPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _takePending();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accounts = GetIt.I<AccountsProvider>();
    return QtPage(
      child: ListenableBuilder(
        listenable: Listenable.merge([accounts, GetIt.I<FormatterProvider>()]),
        builder: (context, _) {
          _takePending();
          final items = filterActivity(
            accounts.activity,
            account: _account,
            kind: _kind,
            range: _range,
            query: _search.text,
          );
          final selected = accounts.activity.where((i) => i.id == _selected).firstOrNull;
          return SailPageWithPanel(
            narrowWidth: walletNarrowWidth,
            panel: selected == null
                ? null
                : ActivityReceiptPanel(item: selected, onClose: () async => setState(() => _selected = null)),
            child: WalletTableCard(
              title: 'Activity',
              error: accounts.readError,
              toolbar: [
                WalletSearchField(controller: _search, hintText: 'Search txid, address, note, name'),
                SailDropdownButton<String?>(
                  key: const Key('activity_account_filter'),
                  value: _account,
                  variant: ButtonVariant.secondary,
                  items: [
                    const SailDropdownItem<String?>(value: null, label: 'All chains'),
                    for (final a in accounts.accounts) SailDropdownItem<String?>(value: a.key, label: a.name),
                  ],
                  onChanged: (v) => setState(() => _account = v),
                ),
                SailDropdownButton<ActivityKind?>(
                  key: const Key('activity_type_filter'),
                  value: _kind,
                  variant: ButtonVariant.secondary,
                  items: [
                    const SailDropdownItem<ActivityKind?>(value: null, label: 'All types'),
                    for (final kind in ActivityKind.values)
                      SailDropdownItem<ActivityKind?>(value: kind, label: kind.filterLabel),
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
              child: SailSkeletonizer(
                description: 'Waiting for the wallet history',
                enabled: !accounts.activityLoaded,
                child: ActivityTable(
                  items: items,
                  now: ActivityPage.clock(),
                  selectedId: selected?.id,
                  emptyText: accounts.activityLoaded
                      ? (items.length == accounts.activity.length ? 'No activity yet' : 'No activity matches')
                      : null,
                  onTap: (item) => setState(() => _selected = item.id == _selected ? null : item.id),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
