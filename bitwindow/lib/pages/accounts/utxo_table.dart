import 'dart:async';

import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/models/account_utxos.dart';
import 'package:bitwindow/pages/accounts/account_parts.dart';
import 'package:bitwindow/pages/accounts/activity_table.dart';
import 'package:bitwindow/pages/wallet/widgets/wallet_v2_parts.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:collection/collection.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// The unspent outputs of the accounts. With [accountKey] the table shows one account and an Address column;
/// without it each row shows its chain icon.
class AccountUtxoTable extends StatelessWidget {
  final List<AccountUtxo> utxos;
  final String? accountKey;
  final DateTime now;
  final String? emptyText;

  const AccountUtxoTable({super.key, required this.utxos, required this.now, this.accountKey, this.emptyText});

  @override
  Widget build(BuildContext context) {
    final mixed = accountKey == null;
    AccountUtxo? utxoOf(String id) => utxos.firstWhereOrNull((u) => u.id == id);
    return SailTable(
      getRowId: (i) => utxos[i].id,
      rowCount: utxos.length,
      cellHeight: activityRowHeight,
      shrinkWrap: true,
      selectableRows: false,
      resizableColumns: false,
      emptyPlaceholder: emptyText,
      headerBuilder: (context) => [
        SailTableHeaderCell(name: 'Output', padding: mixed ? chainHeaderPadding : accountCellPadding, sortable: false),
        const SailTableHeaderCell(name: 'Status', padding: accountCellPadding, sortable: false),
        if (!mixed) const SailTableHeaderCell(name: 'Address', padding: accountCellPadding, sortable: false),
        const SailTableHeaderCell(name: 'Date', padding: accountCellPadding, sortable: false),
        const SailTableHeaderCell(
          name: 'Amount',
          padding: accountCellPadding,
          alignment: Alignment.centerRight,
          sortable: false,
        ),
      ],
      rowBuilder: (context, row, selected) {
        final utxo = utxos[row];
        final time = utxo.time;
        return [
          chainTitleCell(
            icon: mixed ? accountIconByKey(utxo.account) : null,
            name: shortOutput(utxo.output),
            detail: utxo.origin,
            copyValue: utxo.output,
          ),
          statusTableCell(
            tone: utxo.tone,
            status: utxo.status,
            detail: utxo.statusDetail.isEmpty ? null : utxo.statusDetail,
            padding: accountCellPadding,
          ),
          if (!mixed) SailTableCell(value: shortAddress(utxo.address), padding: accountCellPadding),
          SailTableCell(
            value: time == null ? '—' : activityRowDate(time, now),
            secondaryValue: time == null ? null : walletRowTime(time),
            padding: accountCellPadding,
          ),
          SailTableCell(
            value: walletAmountText(utxo.valueSats),
            secondaryValue: walletUnitText(),
            alignment: Alignment.centerRight,
            padding: accountCellPadding,
          ),
        ];
      },
      contextMenuItems: (id) {
        final utxo = utxoOf(id);
        if (utxo == null) {
          return const [];
        }
        Future<void> copy(String text, String what) async {
          await Clipboard.setData(ClipboardData(text: text));
          if (context.mounted) {
            showSailToast(context, '$what copied to clipboard');
          }
        }

        return [
          SailMenuItem(
            onSelected: () => unawaited(copy(utxo.output, 'Output')),
            child: SailText.primary12('Copy output'),
          ),
          if (utxo.address.isNotEmpty)
            SailMenuItem(
              onSelected: () => unawaited(copy(utxo.address, 'Address')),
              child: SailText.primary12('Copy address'),
            ),
        ];
      },
    );
  }
}

/// "9c1e…44d2:0".
String shortOutput(String output) {
  final at = output.lastIndexOf(':');
  if (at < 0) {
    return walletShortId(output);
  }
  return '${walletShortId(output.substring(0, at))}${output.substring(at)}';
}
