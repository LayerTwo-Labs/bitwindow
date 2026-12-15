import 'package:sidechain_core/utils/bitcoin_address.dart';

import 'dart:async';

import 'dart:convert';

import 'package:path/path.dart' as path;
import 'package:bitwindow/widgets/create_multisig_modal.dart';
import 'package:bitwindow/models/multisig_group.dart';
import 'package:bitwindow/models/multisig_transaction.dart';
import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart' show middleEllipsis;
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/providers/multisig_provider.dart';
import 'package:bitwindow/widgets/combine_broadcast_modal.dart';
import 'package:bitwindow/widgets/fund_group_modal.dart';
import 'package:bitwindow/widgets/import_psbt_modal.dart';
import 'package:bitwindow/widgets/import_txid_modal.dart';
import 'package:bitwindow/widgets/multisig_key_modal.dart';
import 'package:bitwindow/widgets/psbt_coordinator_modal.dart';
import 'package:bitwindow/widgets/sign_preview_modal.dart';
import 'package:bitwindow/widgets/v2_details.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';

const int kDescriptorAddressRange = 999;
const double kTableHeight = 300.0;

class TransactionRow {
  final MultisigTransaction transaction;
  final bool hasWalletKeys;
  final bool walletHasSigned;

  TransactionRow({
    required this.transaction,
    required this.hasWalletKeys,
    required this.walletHasSigned,
  });
}

/// The detail lines that name where [tx] pays: one Pays line per payee of a
/// spend to many addresses, else one Destination line.
List<(String, String)> recipientLines(MultisigTransaction tx) {
  if (tx.payees.length < 2) {
    return [('Destination:', displayAddress(tx.destination))];
  }
  return [
    for (final p in tx.payees)
      (
        'Pays ${middleEllipsis(displayAddress(p.address), keep: 8)}',
        '${satoshiToBTC(p.amountSats).toStringAsFixed(8)} ${activeTicker.symbol}',
      ),
  ];
}

class MultisigLoungeTab extends StatefulWidget {
  const MultisigLoungeTab({super.key});

  @override
  State<MultisigLoungeTab> createState() => _MultisigLoungeTabState();
}

class _MultisigLoungeTabState extends State<MultisigLoungeTab> with WidgetsBindingObserver {
  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<MultisigLoungeViewModel>.reactive(
      viewModelBuilder: () => MultisigLoungeViewModel(),
      onViewModelReady: (model) => model.initialize(),
      builder: (context, viewModel, child) {
        if (viewModel.errorMessage != null) {
          return SailPage(
            body: Center(
              child: SailColumn(
                spacing: SailStyleValues.padding16,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SailText.primary13('Error loading multisig data'),
                  SailText.secondary12(viewModel.errorMessage!),
                  SailButton(
                    label: 'Retry',
                    onPressed: () => viewModel.refreshData(),
                  ),
                ],
              ),
            ),
          );
        }

        if (!SailStyleValues.phoneLayout(context)) {
          return SailPageWithPanel(
            panel: viewModel.hasPanel ? _MultisigPanel(viewModel: viewModel) : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _GroupsSection(viewModel: viewModel)),
                const SizedBox(height: SailStyleValues.padding12),
                Expanded(child: _TransactionsSection(viewModel: viewModel)),
              ],
            ),
          );
        }

        return SailPage(
          body: SingleChildScrollView(
            child: SailColumn(
              spacing: SailStyleValues.padding16,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _GroupsSection(viewModel: viewModel),
                _TransactionsSection(viewModel: viewModel),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _GroupsSection extends StatelessWidget {
  final MultisigLoungeViewModel viewModel;

  const _GroupsSection({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    if (SailStyleValues.phoneLayout(context)) {
      return SailColumn(
        spacing: SailStyleValues.padding16,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          SailCard(
            title: 'Multisig Groups',
            subtitle: '${viewModel.multisigGroups.length} group(s)',
            child: MultisigGroupsTable(
              groups: viewModel.multisigGroups,
              selectedGroup: viewModel.selectedGroup,
              onSelectGroup: viewModel._stateManager.setSelectedGroup,
              isLoading: viewModel.isLoadingGroups,
            ),
          ),
          SailCard(
            title: 'Group Tools',
            subtitle: 'Manage multisig groups',
            error: viewModel.groupToolsError,
            child: _ToolGrid(
              rows: [
                [
                  SailButton(
                    label: 'Create New Group',
                    onPressed: () => viewModel.createNewGroup(context),
                    variant: ButtonVariant.primary,
                  ),
                  SailButton(
                    label: 'Fund Group',
                    onPressed: viewModel.multisigGroups.isNotEmpty
                        ? () => viewModel.fundGroupWithSelection(context)
                        : null,
                    variant: ButtonVariant.secondary,
                  ),
                ],
                [
                  SailButton(
                    label: 'Import from TXID',
                    onPressed: () => viewModel.importFromTxid(context),
                    variant: ButtonVariant.secondary,
                  ),
                  SailButton(
                    label: 'Get Key',
                    onPressed: () => viewModel.getMultisigKey(context),
                    variant: ButtonVariant.secondary,
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    }
    return SailCard(
      title: 'Multisig Groups',
      subtitle: '${viewModel.multisigGroups.length} group(s)',
      error: viewModel.groupToolsError,
      bottomPadding: false,
      widgetHeaderEnd: SailRow(
        spacing: SailStyleValues.padding08,
        children: [
          SailButton(
            label: 'Create New Group',
            onPressed: () => viewModel.createNewGroup(context),
            variant: ButtonVariant.primary,
          ),
          SailRowMenuButton(items: () => viewModel.groupToolsMenu(context)),
        ],
      ),
      child: MultisigGroupsTable(
        groups: viewModel.multisigGroups,
        selectedGroup: viewModel.panelGroup,
        onSelectGroup: viewModel.selectGroupPanel,
        isLoading: viewModel.isLoadingGroups,
        rowMenu: (group) => viewModel.groupRowMenu(context, group),
      ),
    );
  }
}

class _TransactionsSection extends StatelessWidget {
  final MultisigLoungeViewModel viewModel;

  const _TransactionsSection({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    if (SailStyleValues.phoneLayout(context)) {
      return SailColumn(
        spacing: SailStyleValues.padding16,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          SailCard(
            title: 'Multisig Transactions',
            subtitle: '${viewModel.transactionRows.length} transaction(s)',
            error: viewModel.transactionsError,
            child: MultisigTransactionsTable(
              transactionRows: viewModel.transactionRows,
              groups: viewModel.multisigGroups,
              onAction: (tx, group) => viewModel.handleTransactionAction(context, tx, group),
              onBroadcast: () => viewModel.openCombineAndBroadcastModal(context),
              onView: (tx) => viewModel.openTransactionModal(context, tx),
              onSign: (tx, group) => viewModel.showSignPreview(context, tx, group),
              isLoading: viewModel.isLoadingTransactions,
            ),
          ),
          SailCard(
            title: 'Transaction Tools',
            subtitle: 'Create and manage transactions',
            error: viewModel.transactionToolsError,
            child: _ToolGrid(
              rows: [
                [
                  SailButton(
                    label: 'Create Transaction',
                    onPressed: viewModel.multisigGroups.any((g) => g.balance > 0)
                        ? () => viewModel.createTransaction(context, null)
                        : null,
                    variant: ButtonVariant.primary,
                  ),
                ],
                [
                  SailButton(
                    label: 'Import PSBT',
                    onPressed: () => viewModel.importPSBT(context),
                    variant: ButtonVariant.secondary,
                  ),
                  SailButton(
                    label: 'Combine & Broadcast',
                    onPressed: () => viewModel.openCombineAndBroadcastModal(context),
                    variant: ButtonVariant.secondary,
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    }
    return SailCard(
      title: 'Multisig Transactions',
      subtitle: '${viewModel.transactionRows.length} transaction(s)',
      error: viewModel.transactionsError ?? viewModel.transactionToolsError,
      bottomPadding: false,
      widgetHeaderEnd: SailRow(
        spacing: SailStyleValues.padding08,
        children: [
          SailButton(
            label: 'Create Transaction',
            onPressed: viewModel.multisigGroups.any((g) => g.balance > 0)
                ? () => viewModel.createTransaction(context, null)
                : null,
            variant: ButtonVariant.primary,
          ),
          SailRowMenuButton(items: () => viewModel.transactionToolsMenu(context)),
        ],
      ),
      child: MultisigTransactionsTable(
        transactionRows: viewModel.transactionRows,
        groups: viewModel.multisigGroups,
        onAction: (tx, group) => viewModel.handleTransactionAction(context, tx, group),
        onBroadcast: () => viewModel.openCombineAndBroadcastModal(context),
        onView: (tx) => viewModel.openTransactionModal(context, tx),
        onSign: (tx, group) => viewModel.showSignPreview(context, tx, group),
        isLoading: viewModel.isLoadingTransactions,
        selectedTransactionId: viewModel.panelTransactionId,
        onSelectTransaction: viewModel.selectTransactionPanel,
        rowMenu: (txRow, group) => viewModel.transactionRowMenu(context, txRow, group),
      ),
    );
  }
}

/// Tool buttons in rows of equal width.
class _ToolGrid extends StatelessWidget {
  final List<List<Widget>> rows;

  const _ToolGrid({required this.rows});

  @override
  Widget build(BuildContext context) {
    return SailColumn(
      spacing: SailStyleValues.padding08,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final row in rows)
          SailRow(
            spacing: SailStyleValues.padding08,
            mainAxisSize: MainAxisSize.max,
            children: [for (final button in row) Expanded(child: button)],
          ),
      ],
    );
  }
}

class MultisigGroupsTable extends StatefulWidget {
  final List<MultisigGroup> groups;
  final MultisigGroup? selectedGroup;
  final Function(MultisigGroup?) onSelectGroup;
  final bool isLoading;

  /// The row "…" of a group. Null keeps the phone row with its Copy button.
  final List<SailMenuEntity> Function(MultisigGroup group)? rowMenu;

  const MultisigGroupsTable({
    super.key,
    required this.groups,
    required this.selectedGroup,
    required this.onSelectGroup,
    this.isLoading = false,
    this.rowMenu,
  });

  @override
  State<MultisigGroupsTable> createState() => _MultisigGroupsTableState();
}

const _groupColumns = ['name', 'id', 'required', 'total', 'type', 'utxos', 'txid', 'balance', 'pending'];

class _MultisigGroupsTableState extends State<MultisigGroupsTable> {
  String sortColumn = 'name';
  bool sortAscending = true;
  List<MultisigGroup> _sortedGroups = [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateSortedGroups();
  }

  @override
  void didUpdateWidget(MultisigGroupsTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.groups != widget.groups) {
      _updateSortedGroups();
    }
  }

  void onSort(String column) {
    if (sortColumn == column) {
      sortAscending = !sortAscending;
    } else {
      sortColumn = column;
      sortAscending = true;
    }
    _updateSortedGroups();
  }

  MultisigGroup _byId(String id) => _sortedGroups.firstWhere((g) => g.id == id, orElse: () => _sortedGroups.first);

  void _updateSortedGroups() {
    _sortedGroups = List<MultisigGroup>.from(widget.groups);
    _sortedGroups.sort((a, b) {
      dynamic aValue = '';
      dynamic bValue = '';

      switch (sortColumn) {
        case 'name':
          aValue = a.name;
          bValue = b.name;
          break;
        case 'balance':
          aValue = a.balance;
          bValue = b.balance;
          break;
        case 'pending':
          aValue = a.pendingBalance;
          bValue = b.pendingBalance;
          break;
        case 'utxos':
          aValue = a.utxos;
          bValue = b.utxos;
          break;
        case 'total':
          aValue = a.n;
          bValue = b.n;
          break;
        case 'required':
          aValue = a.m;
          bValue = b.m;
          break;
        case 'txid':
          aValue = a.txid ?? '';
          bValue = b.txid ?? '';
          break;
      }

      return sortAscending ? aValue.compareTo(bValue) : bValue.compareTo(aValue);
    });
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isLoading) {
      return SailSkeletonizer(
        enabled: true,
        description: 'Loading multisig groups...',
        child: SailTable(
          phoneColumns: const [0, 7, 4],
          shrinkWrap: SailStyleValues.phoneLayout(context),
          getRowId: (index) => 'skeleton$index',
          headerBuilder: (context) => [
            SailTableHeaderCell(name: 'Name', onSort: () => onSort('name')),
            const SailTableHeaderCell(name: 'ID'),
            SailTableHeaderCell(name: 'Keys Required', onSort: () => onSort('required')),
            SailTableHeaderCell(name: 'Total Keys', onSort: () => onSort('total')),
            const SailTableHeaderCell(name: 'Type'),
            SailTableHeaderCell(name: 'UTXOs', onSort: () => onSort('utxos')),
            const SailTableHeaderCell(name: 'TXID (If Broadcasted)'),
            SailTableHeaderCell(
              name: 'Balance (${activeTicker.symbol})',
              alignment: Alignment.centerRight,
              onSort: () => onSort('balance'),
            ),
            SailTableHeaderCell(
              name: 'Pending (${activeTicker.symbol})',
              alignment: Alignment.centerRight,
              onSort: () => onSort('pending'),
            ),
          ],
          rowBuilder: (context, row, selected) => [
            const SailTableCell(value: 'Loading Group Name'),
            const SailTableCell(value: 'LOADING123'),
            const SailTableCell(value: '2'),
            const SailTableCell(value: '3'),
            const SailTableCell(value: 'xPub'),
            const SailTableCell(value: '0'),
            const SailTableCell(value: 'Loading...'),
            const SailTableCell(value: '0.00000000', alignment: Alignment.centerRight),
            const SailTableCell(value: '0.00000000', alignment: Alignment.centerRight),
          ],
          rowCount: 3,
          sortColumnIndex: _groupColumns.indexOf(sortColumn),
          sortAscending: sortAscending,
          onSort: (columnIndex, ascending) {
            onSort(
              _groupColumns[columnIndex],
            );
          },
        ),
      );
    }

    return SailTable(
      phoneColumns: const [0, 7, 4],
      shrinkWrap: SailStyleValues.phoneLayout(context),
      getRowId: (index) => _sortedGroups.isNotEmpty ? _sortedGroups[index].id : 'empty$index',
      selectedRowId: widget.rowMenu == null ? null : widget.selectedGroup?.id,
      onSelectedRow: (rowId) {
        if (widget.rowMenu != null) {
          widget.onSelectGroup(rowId == null ? null : _byId(rowId));
          return;
        }
        if (rowId != null && _sortedGroups.isNotEmpty) {
          widget.onSelectGroup(_byId(rowId));
        }
      },
      contextMenuItems: widget.rowMenu == null ? null : (rowId) => widget.rowMenu!(_byId(rowId)),
      headerBuilder: (context) => [
        SailTableHeaderCell(name: 'Name', onSort: () => onSort('name')),
        const SailTableHeaderCell(name: 'ID'),
        SailTableHeaderCell(name: 'Keys Required', onSort: () => onSort('required')),
        SailTableHeaderCell(name: 'Total Keys', onSort: () => onSort('total')),
        const SailTableHeaderCell(name: 'Type'),
        SailTableHeaderCell(name: 'UTXOs', onSort: () => onSort('utxos')),
        const SailTableHeaderCell(name: 'TXID (If Broadcasted)'),
        SailTableHeaderCell(
          name: 'Balance (${activeTicker.symbol})',
          alignment: Alignment.centerRight,
          onSort: () => onSort('balance'),
        ),
        SailTableHeaderCell(
          name: 'Pending (${activeTicker.symbol})',
          alignment: Alignment.centerRight,
          onSort: () => onSort('pending'),
        ),
      ],
      rowBuilder: (context, row, selected) {
        final group = _sortedGroups[row];
        final txid = group.txid;
        final hasTxid = txid != null && txid.isNotEmpty;
        return [
          SailTableCell(value: group.name),
          SailTableCell(value: group.id.toUpperCase()),
          SailTableCell(value: group.m.toString()),
          SailTableCell(value: group.n.toString()),
          SailTableCell(value: 'xPub'),
          SailTableCell(value: group.utxos.toString()),
          if (widget.rowMenu != null)
            SailTableCell(value: hasTxid ? shortHash(txid) : '-')
          else if (hasTxid)
            SailTableCell(
              value: 'Copy TXID',
              alignment: Alignment.center,
              child: Center(
                child: SailButton(
                  label: 'Copy',
                  variant: ButtonVariant.secondary,
                  insideTable: true,
                  onPressed: () async => copyGroupTxid(context, txid),
                ),
              ),
            )
          else
            const SailTableCell(value: ''),
          SailTableCell(value: group.balance.toStringAsFixed(8), alignment: Alignment.centerRight),
          SailTableCell(value: group.pendingBalance.toStringAsFixed(8), alignment: Alignment.centerRight),
        ];
      },
      rowCount: _sortedGroups.length,
      emptyPlaceholder: 'No multisig groups yet',
      sortColumnIndex: _groupColumns.indexOf(sortColumn),
      sortAscending: sortAscending,
      onSort: (columnIndex, ascending) {
        onSort(
          _groupColumns[columnIndex],
        );
      },
    );
  }
}

class MultisigTransactionsTable extends StatefulWidget {
  final List<TransactionRow> transactionRows;
  final List<MultisigGroup> groups;
  final Function(MultisigTransaction, MultisigGroup) onAction;
  final VoidCallback onBroadcast;
  final Function(MultisigTransaction) onView;
  final Function(MultisigTransaction, MultisigGroup) onSign;
  final bool isLoading;

  /// The transaction in the side panel.
  final String? selectedTransactionId;
  final ValueChanged<String?>? onSelectTransaction;

  /// The row "…" of a transaction. Null keeps the phone Action column.
  final List<SailMenuEntity> Function(TransactionRow row, MultisigGroup group)? rowMenu;

  const MultisigTransactionsTable({
    super.key,
    required this.transactionRows,
    required this.groups,
    required this.onAction,
    required this.onBroadcast,
    required this.onView,
    required this.onSign,
    this.isLoading = false,
    this.selectedTransactionId,
    this.onSelectTransaction,
    this.rowMenu,
  });

  @override
  State<MultisigTransactionsTable> createState() => _MultisigTransactionsTableState();
}

const _transactionColumns = [
  'group',
  'id',
  'status',
  'signatures',
  'type',
  'txid',
  'confirmations',
  'amount',
  'action',
];

class _MultisigTransactionsTableState extends State<MultisigTransactionsTable> {
  SailTableCell _phoneAction(TransactionRow txRow, MultisigTransaction tx, MultisigGroup group) {
    if (txRow.hasWalletKeys &&
        !txRow.walletHasSigned &&
        (tx.status == TxStatus.needsSignatures || tx.status == TxStatus.awaitingSignedPSBTs)) {
      return SailTableCell(
        value: 'Sign Button',
        alignment: Alignment.center,
        child: Center(
          child: SailButton(
            label: 'Sign',
            variant: ButtonVariant.primary,
            insideTable: true,
            onPressed: () => widget.onSign(tx, group),
          ),
        ),
      );
    }
    if (tx.status == TxStatus.readyForBroadcast) {
      return SailTableCell(
        value: 'Broadcast Button',
        alignment: Alignment.center,
        child: Center(
          child: SailButton(
            label: 'Broadcast',
            variant: ButtonVariant.secondary,
            insideTable: true,
            onPressed: () async => widget.onBroadcast(),
          ),
        ),
      );
    }
    return SailTableCell(
      value: 'View Button',
      alignment: Alignment.center,
      child: Center(
        child: SailButton(
          label: 'View',
          variant: ButtonVariant.secondary,
          insideTable: true,
          onPressed: () => widget.onView(tx),
        ),
      ),
    );
  }

  List<Widget> _headers() => [
    SailTableHeaderCell(name: 'Group', onSort: () => onSort('group')),
    const SailTableHeaderCell(name: 'MuSIG ID'),
    SailTableHeaderCell(name: 'Status', onSort: () => onSort('status')),
    SailTableHeaderCell(name: 'Signatures', onSort: () => onSort('signatures')),
    SailTableHeaderCell(name: 'Type', onSort: () => onSort('type')),
    const SailTableHeaderCell(name: 'TXID'),
    SailTableHeaderCell(name: 'Confirmations', onSort: () => onSort('confirmations')),
    SailTableHeaderCell(
      name: 'Amount (${activeTicker.symbol})',
      alignment: Alignment.centerRight,
      onSort: () => onSort('amount'),
    ),
  ];

  MultisigGroup _groupOf(MultisigTransaction tx) => widget.groups.firstWhere(
    (g) => g.id == tx.groupId,
    orElse: () => MultisigGroup(id: tx.groupId, name: 'Unknown', n: 0, m: 0, keys: [], created: 0),
  );

  String sortColumn = 'group';
  bool sortAscending = true;
  List<TransactionRow> _sortedTransactionRows = [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateSortedTransactions();
  }

  @override
  void didUpdateWidget(MultisigTransactionsTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.transactionRows != widget.transactionRows) {
      _updateSortedTransactions();
    }
  }

  void onSort(String column) {
    if (sortColumn == column) {
      sortAscending = !sortAscending;
    } else {
      sortColumn = column;
      sortAscending = true;
    }
    _updateSortedTransactions();
  }

  void _updateSortedTransactions() {
    _sortedTransactionRows = List<TransactionRow>.from(widget.transactionRows);

    _sortedTransactionRows.sort((a, b) {
      final aNeedsSignatures =
          (a.transaction.status == TxStatus.needsSignatures || a.transaction.status == TxStatus.awaitingSignedPSBTs) &&
          a.transaction.type != TxType.deposit;
      final bNeedsSignatures =
          (b.transaction.status == TxStatus.needsSignatures || b.transaction.status == TxStatus.awaitingSignedPSBTs) &&
          b.transaction.type != TxType.deposit;

      if (aNeedsSignatures && !bNeedsSignatures) {
        return -1;
      }
      if (!aNeedsSignatures && bNeedsSignatures) {
        return 1;
      }

      if (sortColumn != 'group') {
        dynamic aValue = '';
        dynamic bValue = '';

        final aGroup = widget.groups.firstWhere(
          (g) => g.id == a.transaction.groupId,
          orElse: () => MultisigGroup(
            id: a.transaction.groupId,
            name: 'Unknown',
            n: 0,
            m: 0,
            keys: [],
            created: 0,
          ),
        );

        final bGroup = widget.groups.firstWhere(
          (g) => g.id == b.transaction.groupId,
          orElse: () => MultisigGroup(
            id: b.transaction.groupId,
            name: 'Unknown',
            n: 0,
            m: 0,
            keys: [],
            created: 0,
          ),
        );

        switch (sortColumn) {
          case 'amount':
            aValue = a.transaction.amount;
            bValue = b.transaction.amount;
            break;
          case 'signatures':
            aValue = a.transaction.signatureCount;
            bValue = b.transaction.signatureCount;
            break;
          case 'status':
            aValue = a.transaction.status.index;
            bValue = b.transaction.status.index;
            break;
          case 'type':
            aValue = a.transaction.type.index;
            bValue = b.transaction.type.index;
            break;
          case 'confirmations':
            aValue = a.transaction.confirmations;
            bValue = b.transaction.confirmations;
            break;
          default:
            aValue = aGroup.name;
            bValue = bGroup.name;
        }

        return sortAscending ? aValue.compareTo(bValue) : bValue.compareTo(aValue);
      }

      return b.transaction.created.compareTo(a.transaction.created);
    });
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isLoading) {
      return SailSkeletonizer(
        enabled: true,
        description: 'Loading multisig transactions...',
        child: SailTable(
          phoneColumns: const [0, 7, 8],
          shrinkWrap: SailStyleValues.phoneLayout(context),
          getRowId: (index) => 'skeleton$index',
          headerBuilder: (context) => [
            ..._headers(),
            if (widget.rowMenu == null) const SailTableHeaderCell(name: 'Action'),
          ],
          rowBuilder: (context, row, selected) => [
            const SailTableCell(value: 'Loading Group'),
            const SailTableCell(value: 'abc123'),
            const SailTableCell(value: 'Needs Signatures'),
            const SailTableCell(value: '1/2'),
            const SailTableCell(value: 'Withdrawal'),
            const SailTableCell(value: 'abc123...'),
            const SailTableCell(value: '-'),
            const SailTableCell(value: '0.00100000', alignment: Alignment.centerRight),
            if (widget.rowMenu == null)
              SailTableCell(
                value: 'Action Button',
                alignment: Alignment.center,
                child: Center(
                  child: SailButton(
                    label: 'Loading',
                    variant: ButtonVariant.secondary,
                    insideTable: true,
                    onPressed: null,
                  ),
                ),
              ),
          ],
          rowCount: 3,
          sortColumnIndex: _transactionColumns.indexOf(sortColumn),
          sortAscending: sortAscending,
          onSort: (columnIndex, ascending) {
            onSort(
              _transactionColumns[columnIndex],
            );
          },
        ),
      );
    }

    return SailTable(
      phoneColumns: const [0, 7, 8],
      shrinkWrap: SailStyleValues.phoneLayout(context),
      getRowId: (index) =>
          _sortedTransactionRows.isNotEmpty ? _sortedTransactionRows[index].transaction.id : 'empty$index',
      selectedRowId: widget.selectedTransactionId,
      onSelectedRow: widget.onSelectTransaction,
      contextMenuItems: widget.rowMenu == null
          ? null
          : (rowId) {
              final txRow = _sortedTransactionRows.firstWhere((r) => r.transaction.id == rowId);
              return widget.rowMenu!(txRow, _groupOf(txRow.transaction));
            },
      headerBuilder: (context) => [
        ..._headers(),
        if (widget.rowMenu == null) const SailTableHeaderCell(name: 'Action'),
      ],
      rowBuilder: (context, row, selected) {
        final txRow = _sortedTransactionRows[row];
        final tx = txRow.transaction;
        final group = widget.groups.firstWhere(
          (g) => g.id == tx.groupId,
          orElse: () => MultisigGroup(
            id: tx.groupId,
            name: 'Unknown',
            n: 0,
            m: 0,
            keys: [],
            created: 0,
          ),
        );

        return [
          SailTableCell(value: group.name),
          SailTableCell(value: tx.shortId),
          SailTableCell(
            value: tx.status.displayName,
            leadingWidth: StatusDotLabel.leadingWidth,
            child: StatusDotLabel(label: tx.status.displayName, tone: multisigStatusTone(tx.status)),
          ),
          SailTableCell(
            value: tx.type == TxType.deposit ? '-' : tx.signatureProgress(group.m),
          ),
          SailTableCell(value: tx.type.displayName),
          SailTableCell(value: tx.shortTxid ?? '-'),
          SailTableCell(
            value: tx.confirmations > 0 ? tx.confirmations.toString() : '-',
          ),
          SailTableCell(value: tx.amount.toStringAsFixed(8), alignment: Alignment.centerRight),
          if (widget.rowMenu == null) _phoneAction(txRow, tx, group),
        ];
      },
      rowCount: _sortedTransactionRows.length,
      emptyPlaceholder: 'No transactions yet',
      sortColumnIndex: _transactionColumns.indexOf(sortColumn),
      sortAscending: sortAscending,
      onSort: (columnIndex, ascending) {
        onSort(
          _transactionColumns[columnIndex],
        );
      },
    );
  }
}

class MultisigLoungeViewModel extends BaseViewModel {
  final BlockchainProvider _blockchainProvider = GetIt.I.get<BlockchainProvider>();
  final _walletManager = WalletRPCManager();
  final _logger = GetIt.I.get<Logger>();

  final MultisigStateManager _stateManager = MultisigStateManager();

  List<MultisigGroup> get multisigGroups => _stateManager.groups;
  List<MultisigTransaction> get transactions => _stateManager.transactions;
  MultisigGroup? get selectedGroup => _stateManager.selectedGroup;

  set selectedGroup(MultisigGroup? group) {
    _stateManager.setSelectedGroup(group);
  }

  late final VoidCallback _storeListener;
  late final VoidCallback _blockchainListener;
  WalletReaderProvider get _walletReader => GetIt.I.get<WalletReaderProvider>();
  String? _walletId;

  bool isLoadingGroups = false;
  bool isLoadingTransactions = false;
  String? errorMessage;
  String? groupToolsError;
  String? transactionToolsError;
  String? transactionsError;
  String? exportError;
  bool _disposed = false;

  MultisigLoungeViewModel();

  Future<void> initialize() async {
    _storeListener = _readState;
    multisigStoreChanges.addListener(_storeListener);

    _blockchainListener = _readState;
    _blockchainProvider.addListener(_blockchainListener);
    _blockchainProvider.recentChanged.addListener(_blockchainListener);

    _walletId = _walletReader.activeWalletId;
    _walletReader.addListener(_onWalletChange);

    await refreshData();
  }

  /// The keys of a group that a wallet owns differ per wallet.
  void _onWalletChange() {
    if (_walletReader.activeWalletId == _walletId) {
      return;
    }
    _walletId = _walletReader.activeWalletId;
    unawaited(refreshData());
  }

  Future<void> refreshData() async {
    if (_disposed) {
      return;
    }
    isLoadingGroups = true;
    isLoadingTransactions = true;
    notifyListeners();

    await _readState();
    if (_disposed) {
      return;
    }

    isLoadingGroups = false;
    isLoadingTransactions = false;
    notifyListeners();
  }

  /// Reads groups and transactions again, and shows the error of the read.
  Future<void> _readState() async {
    if (_disposed) {
      return;
    }
    await _stateManager.refreshData();
    if (_disposed) {
      return;
    }
    errorMessage = _stateManager.errorMessage;
    notifyListeners();
  }

  List<TransactionRow> get transactionRows {
    final rows = <TransactionRow>[];

    for (final tx in transactions) {
      final group = _stateManager.findGroupById(tx.groupId);
      if (group == null) {
        continue;
      }

      final walletKeys = group.keys.where((k) => k.isWallet).toList();
      final hasWalletKeys = walletKeys.isNotEmpty;

      final walletHasSigned = tx.keyPSBTs.any(
        (kp) => walletKeys.any((wk) => wk.xpub == kp.keyId) && kp.isSigned,
      );

      rows.add(
        TransactionRow(
          transaction: tx,
          hasWalletKeys: hasWalletKeys,
          walletHasSigned: walletHasSigned,
        ),
      );
    }

    return rows;
  }

  /// The group in the side panel. Null when a transaction or nothing is open.
  MultisigGroup? get panelGroup {
    final id = _panelGroupId;
    return id == null ? null : _stateManager.findGroupById(id);
  }

  String? _panelGroupId;

  /// The id of the transaction in the side panel.
  String? panelTransactionId;

  MultisigTransaction? get panelTransaction {
    final id = panelTransactionId;
    if (id == null) {
      return null;
    }
    for (final tx in transactions) {
      if (tx.id == id) {
        return tx;
      }
    }
    return null;
  }

  bool get hasPanel {
    if (panelGroup != null) {
      return true;
    }
    final tx = panelTransaction;
    return tx != null && _stateManager.findGroupById(tx.groupId) != null;
  }

  void selectGroupPanel(MultisigGroup? group) {
    _stateManager.setSelectedGroup(group);
    _panelGroupId = group?.id;
    panelTransactionId = null;
    notifyListeners();
  }

  void selectTransactionPanel(String? id) {
    panelTransactionId = id;
    _panelGroupId = null;
    exportError = null;
    notifyListeners();
  }

  void closePanel() {
    _panelGroupId = null;
    panelTransactionId = null;
    notifyListeners();
  }

  /// True when a key of this wallet can still sign [tx].
  bool canSign(MultisigTransaction tx, MultisigGroup group) {
    if (tx.status != TxStatus.needsSignatures && tx.status != TxStatus.awaitingSignedPSBTs) {
      return false;
    }
    final walletKeys = group.keys.where((k) => k.isWallet).toList();
    return walletKeys.isNotEmpty &&
        tx.keyPSBTs.any((kp) => !kp.isSigned && kp.psbt != null && walletKeys.any((wk) => wk.xpub == kp.keyId));
  }

  /// Sets a draft that is not broadcast to Voided.
  Future<void> voidDraft(MultisigTransaction tx) async {
    transactionsError = null;
    notifyListeners();
    try {
      await TransactionStatusManager.updateTransactionStatus(transactionId: tx.id, newStatus: TxStatus.voided);
    } catch (e) {
      if (_disposed) {
        return;
      }
      transactionsError = 'Failed to void draft: $e';
    }
    if (_disposed) {
      return;
    }
    await _readState();
  }

  List<SailMenuEntity> groupToolsMenu(BuildContext context) => [
    if (multisigGroups.isNotEmpty)
      SailMenuItem(onSelected: () => fundGroupWithSelection(context), child: SailText.primary12('Fund Group')),
    SailMenuItem(onSelected: () => importFromTxid(context), child: SailText.primary12('Import from TXID')),
    SailMenuItem(onSelected: () => getMultisigKey(context), child: SailText.primary12('Get Key')),
  ];

  List<SailMenuEntity> transactionToolsMenu(BuildContext context) => [
    SailMenuItem(onSelected: () => importPSBT(context), child: SailText.primary12('Import PSBT')),
    SailMenuItem(
      onSelected: () => openCombineAndBroadcastModal(context),
      child: SailText.primary12('Combine & Broadcast'),
    ),
  ];

  List<SailMenuEntity> groupRowMenu(BuildContext context, MultisigGroup group) {
    final txid = group.txid;
    return [
      SailMenuItem(onSelected: () => fundGroup(context, group), child: SailText.primary12('Fund This Group')),
      if (txid != null && txid.isNotEmpty)
        SailMenuItem(onSelected: () => copyGroupTxid(context, txid), child: SailText.primary12('Copy TXID')),
      SailMenuItem(onSelected: () => selectGroupPanel(group), child: SailText.primary12('Show Details')),
    ];
  }

  List<SailMenuEntity> transactionRowMenu(BuildContext context, TransactionRow txRow, MultisigGroup group) {
    final tx = txRow.transaction;
    final sign =
        txRow.hasWalletKeys &&
        !txRow.walletHasSigned &&
        (tx.status == TxStatus.needsSignatures || tx.status == TxStatus.awaitingSignedPSBTs);
    return [
      if (sign) SailMenuItem(onSelected: () => showSignPreview(context, tx, group), child: SailText.primary12('Sign')),
      if (tx.status == TxStatus.readyForBroadcast)
        SailMenuItem(
          onSelected: () => openCombineAndBroadcastModal(context),
          child: SailText.primary12('Broadcast'),
        ),
      SailMenuItem(onSelected: () => selectTransactionPanel(tx.id), child: SailText.primary12('Show Details')),
      if (tx.isDraft) SailMenuItem(onSelected: () => voidDraft(tx), child: SailText.primary12('Void Draft')),
    ];
  }

  bool get hasReadyTransactions => transactions.any((tx) => tx.status == TxStatus.readyForBroadcast);

  Future<void> createNewGroup(BuildContext context) async {
    await showThemedDialog(
      context: context,
      builder: (context) => const CreateMultisigModal(),
    );
  }

  Future<void> importFromTxid(BuildContext context) async {
    final result = await showThemedDialog<bool>(
      context: context,
      builder: (context) => const ImportTxidModal(),
    );

    if (result == true) {
      await refreshData();
    }
  }

  Future<void> getMultisigKey(BuildContext context) async {
    await showThemedDialog<void>(
      context: context,
      builder: (context) => const MultisigKeyModal(),
    );
  }

  Future<void> importPSBT(BuildContext context) async {
    await showThemedDialog<bool>(
      context: context,
      builder: (context) => ImportPSBTModal(
        availableGroups: multisigGroups,
        onImportSuccess: () {},
      ),
    );
  }

  Future<void> fundGroup(BuildContext context, MultisigGroup group) async {
    groupToolsError = null;
    notifyListeners();
    try {
      // Make sure the watch wallet is loaded. The modal asks it for the
      // address, so taking one here would consume a second one and leave a
      // gap in the group's recorded addresses.
      await _ensureWatchWalletLoaded(group);

      if (context.mounted) {
        await showThemedDialog<bool>(
          context: context,
          builder: (context) => FundGroupModal(
            groups: [group],
          ),
        );
      }
    } catch (e) {
      groupToolsError = 'Failed to get funding address: $e';
      notifyListeners();
    }
  }

  Future<void> fundGroupWithSelection(BuildContext context) async {
    groupToolsError = null;
    notifyListeners();
    try {
      await showThemedDialog<bool>(
        context: context,
        builder: (context) => FundGroupModal(
          groups: multisigGroups,
        ),
      );
    } catch (e) {
      groupToolsError = 'Failed to open funding modal: $e';
      notifyListeners();
    }
  }

  Future<void> _ensureWatchWalletLoaded(MultisigGroup group) async {
    final walletName = group.watchWalletName ?? 'multisig_${group.id}';

    try {
      await _walletManager.getWalletInfo(walletName);
    } catch (e) {
      await BalanceManager.updateGroupBalance(group);
    }
  }

  Future<void> createTransaction(
    BuildContext context,
    MultisigGroup? group,
  ) async {
    transactionToolsError = null;
    notifyListeners();
    try {
      await showThemedDialog<bool>(
        context: context,
        builder: (context) => PSBTCoordinatorModal(
          group: group,
          availableGroups: multisigGroups.where((g) => g.balance > 0).toList(),
        ),
      );
    } catch (e) {
      transactionToolsError = 'Failed to create transaction: $e';
      notifyListeners();
    }
  }

  Future<void> openCombineAndBroadcastModal(BuildContext context) async {
    await showThemedDialog<bool>(
      context: context,
      builder: (context) => CombineBroadcastModal(
        onSuccess: () async {
          if (_disposed) {
            return;
          }
          await _stateManager.refreshData();
          if (_disposed) {
            return;
          }
          notifyListeners();
        },
      ),
    );
  }

  Future<void> openTransactionModal(
    BuildContext context,
    MultisigTransaction transaction,
  ) async {
    final group = multisigGroups.firstWhere(
      (g) => g.id == transaction.groupId,
      orElse: () => throw Exception('Group not found for transaction'),
    );

    exportError = null;
    await showThemedDialog<void>(
      context: context,
      builder: (context) => SailModal(
        constraints: const BoxConstraints(maxWidth: 800, maxHeight: 600),
        child: SailCard(
          title: 'Transaction Details',
          subtitle: 'ID: ${transaction.id}',
          child: SingleChildScrollView(
            child: SailColumn(
              mainAxisSize: MainAxisSize.min,
              spacing: SailStyleValues.padding16,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SailRow(
                  children: [
                    SailText.primary15('Status:'),
                    const SizedBox(width: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: _getStatusColor(transaction.status, SailTheme.of(context).colors),
                        borderRadius: context.sailTheme.chrome.radiusSmall,
                      ),
                      child: SailText.primary12(
                        _getStatusText(transaction.status),
                        color: SailTheme.of(context).colors.primaryButtonText,
                      ),
                    ),
                  ],
                ),
                DetailRow(label: 'Group:', value: group.name),
                DetailRow(
                  label: 'Amount:',
                  value: '${transaction.amount.toStringAsFixed(8)} ${activeTicker.symbol}',
                ),
                DetailRow(
                  label: 'Fee:',
                  value: '${transaction.fee.toStringAsFixed(8)} ${activeTicker.symbol}',
                ),
                for (final (label, value) in recipientLines(transaction)) DetailRow(label: label, value: value),
                DetailRow(
                  label: 'Created:',
                  value: _formatDateTime(transaction.created),
                ),
                if (transaction.txid != null) DetailRow(label: 'Transaction ID:', value: transaction.txid!),
                if (transaction.confirmations > 0)
                  DetailRow(
                    label: 'Confirmations:',
                    value: transaction.confirmations.toString(),
                  ),
                if (transaction.broadcastTime != null)
                  DetailRow(
                    label: 'Broadcasted:',
                    value: _formatDateTime(transaction.broadcastTime!),
                  ),
                const SizedBox(height: 32),
                SailText.primary15('Signing Status:'),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    border: Border.all(color: SailTheme.of(context).colors.border),
                    borderRadius: context.sailTheme.chrome.radius,
                  ),
                  child: SailColumn(
                    spacing: SailStyleValues.padding08,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SailText.secondary12(
                        'Required signatures: ${transaction.requiredSignatures}',
                      ),
                      SailText.secondary12(
                        'Current signatures: ${transaction.keyPSBTs.where((k) => k.isSigned).length}',
                      ),
                      const SizedBox(height: 8),
                      ...transaction.keyPSBTs.map((keyPSBT) {
                        final keyName = group.keys
                            .firstWhere(
                              (k) => k.xpub == keyPSBT.keyId,
                              orElse: () => MultisigKey(
                                xpub: keyPSBT.keyId,
                                owner: 'Unknown',
                                derivationPath: '',
                                isWallet: false,
                              ),
                            )
                            .owner;

                        return SailRow(
                          children: [
                            SailText.secondary12(keyName),
                            const SizedBox(width: 16),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: keyPSBT.isSigned
                                    ? SailTheme.of(context).colors.success
                                    : SailTheme.of(context).colors.textSecondary,
                                borderRadius: context.sailTheme.chrome.radiusSmall,
                              ),
                              child: SailText.primary10(
                                keyPSBT.isSigned ? 'Signed' : 'Pending',
                                color: SailTheme.of(context).colors.primaryButtonText,
                              ),
                            ),
                          ],
                        );
                      }),
                    ],
                  ),
                ),
                const SizedBox(height: 32),
                SailText.primary15('Export PSBTs:'),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    border: Border.all(color: SailTheme.of(context).colors.border),
                    borderRadius: context.sailTheme.chrome.radius,
                  ),
                  child: SailColumn(
                    spacing: SailStyleValues.padding08,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SailRow(
                        children: [
                          Expanded(
                            child: SailText.secondary12('Initial PSBT (unsigned)'),
                          ),
                          const SizedBox(width: 16),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: SailTheme.of(context).colors.textSecondary,
                              borderRadius: context.sailTheme.chrome.radiusSmall,
                            ),
                            child: SailText.primary10(
                              'Unsigned',
                              color: SailTheme.of(context).colors.primaryButtonText,
                            ),
                          ),
                          const SizedBox(width: 8),
                          SailButton(
                            label: 'Export',
                            variant: ButtonVariant.ghost,
                            small: true,
                            onPressed: () async => _exportPSBTToFile(
                              context,
                              transaction.initialPSBT,
                              transaction,
                              group,
                              'Initial',
                              false,
                              isInitial: true,
                            ),
                          ),
                        ],
                      ),
                      ...transaction.keyPSBTs.map((keyPSBT) {
                        final keyName = group.keys
                            .firstWhere(
                              (k) => k.xpub == keyPSBT.keyId,
                              orElse: () => MultisigKey(
                                xpub: keyPSBT.keyId,
                                owner: 'Unknown',
                                derivationPath: '',
                                isWallet: false,
                              ),
                            )
                            .owner;

                        return SailRow(
                          children: [
                            Expanded(
                              child: SailText.secondary12('$keyName PSBT'),
                            ),
                            const SizedBox(width: 16),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: keyPSBT.isSigned
                                    ? SailTheme.of(context).colors.success
                                    : SailTheme.of(context).colors.textSecondary,
                                borderRadius: context.sailTheme.chrome.radiusSmall,
                              ),
                              child: SailText.primary10(
                                keyPSBT.isSigned ? 'Signed' : 'Unsigned',
                                color: SailTheme.of(context).colors.primaryButtonText,
                              ),
                            ),
                            const SizedBox(width: 8),
                            SailButton(
                              label: 'Export',
                              variant: ButtonVariant.ghost,
                              small: true,
                              onPressed: (keyPSBT.psbt?.isNotEmpty ?? false)
                                  ? () async => _exportPSBTToFile(
                                      context,
                                      keyPSBT.psbt!,
                                      transaction,
                                      group,
                                      keyName,
                                      keyPSBT.isSigned,
                                    )
                                  : null,
                            ),
                          ],
                        );
                      }),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                ListenableBuilder(
                  listenable: this,
                  builder: (context, _) => SailColumn(
                    spacing: SailStyleValues.padding16,
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (exportError != null) SailInlineError(exportError!),
                      SailRow(
                        spacing: SailStyleValues.padding08,
                        children: [
                          if (transaction.isDraft)
                            SailButton(
                              label: 'Void Draft',
                              variant: ButtonVariant.destructive,
                              onPressed: () async {
                                Navigator.of(context).pop();
                                await voidDraft(transaction);
                              },
                            ),
                          SailButton(
                            label: 'Close',
                            onPressed: () async => Navigator.of(context).pop(),
                            variant: ButtonVariant.secondary,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Color _getStatusColor(TxStatus status, SailColor colors) {
    switch (status) {
      case TxStatus.needsSignatures:
        return colors.warning;
      case TxStatus.awaitingSignedPSBTs:
        return colors.chartPalette[3];
      case TxStatus.readyToCombine:
        return colors.chartPalette[1];
      case TxStatus.readyForBroadcast:
        return colors.info;
      case TxStatus.broadcasted:
        return colors.chartPalette[0];
      case TxStatus.confirmed:
        return colors.success;
      case TxStatus.completed:
        return colors.chartPalette[2];
      case TxStatus.voided:
        return colors.error;
    }
  }

  String _getStatusText(TxStatus status) {
    switch (status) {
      case TxStatus.needsSignatures:
        return 'Needs Signatures';
      case TxStatus.awaitingSignedPSBTs:
        return 'Awaiting Signed PSBTs';
      case TxStatus.readyToCombine:
        return 'Ready to Combine';
      case TxStatus.readyForBroadcast:
        return 'Ready to Broadcast';
      case TxStatus.broadcasted:
        return 'Broadcasted';
      case TxStatus.confirmed:
        return 'Confirmed';
      case TxStatus.completed:
        return 'Completed';
      case TxStatus.voided:
        return 'Voided';
    }
  }

  String _formatDateTime(DateTime dateTime) {
    return '${dateTime.year}-${dateTime.month.toString().padLeft(2, '0')}-${dateTime.day.toString().padLeft(2, '0')} '
        '${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}';
  }

  Future<void> handleTransactionAction(
    BuildContext context,
    MultisigTransaction tx,
    MultisigGroup group,
  ) async {
    switch (tx.status) {
      case TxStatus.needsSignatures:
      case TxStatus.awaitingSignedPSBTs:
        final walletKeys = group.keys.where((k) => k.isWallet).toList();
        final canSign =
            walletKeys.isNotEmpty &&
            tx.keyPSBTs.any(
              (kp) => !kp.isSigned && kp.psbt != null && walletKeys.any((wk) => wk.xpub == kp.keyId),
            );

        if (canSign) {
          await showSignPreview(context, tx, group);
        } else {
          await openTransactionModal(context, tx);
        }
        break;
      case TxStatus.readyToCombine:
      case TxStatus.readyForBroadcast:
      case TxStatus.broadcasted:
      case TxStatus.confirmed:
      case TxStatus.completed:
      case TxStatus.voided:
        await openTransactionModal(context, tx);
        break;
    }
  }

  Future<void> showSignPreview(
    BuildContext context,
    MultisigTransaction tx,
    MultisigGroup group,
  ) async {
    if (!context.mounted) {
      return;
    }

    await showThemedDialog(
      context: context,
      builder: (context) => SignPreviewModal(
        transaction: tx,
        group: group,
        onSignConfirm: () => signTransaction(context, tx, group),
      ),
    );
  }

  Future<void> signTransaction(
    BuildContext context,
    MultisigTransaction tx,
    MultisigGroup group,
  ) async {
    transactionsError = null;
    notifyListeners();
    try {
      final rpcSigner = MultisigRPCSigner();

      final initialSignedCount = tx.keyPSBTs.where((kp) => kp.isSigned).length;

      final walletKeys = group.keys.where((k) => k.isWallet).toList();
      if (walletKeys.isEmpty) {
        throw Exception('No wallet keys found in group');
      }

      final canSign =
          walletKeys.isNotEmpty &&
          tx.keyPSBTs.any(
            (kp) => !kp.isSigned && kp.psbt != null && walletKeys.any((wk) => wk.xpub == kp.keyId),
          );

      if (!canSign) {
        if (context.mounted) {
          showSailToast(context, 'No unsigned PSBTs available to sign');
        }
        return;
      }

      final signingResult = await rpcSigner.signPSBT(
        psbtBase64: tx.initialPSBT,
        group: group,
      );

      await TransactionStorage.recordPSBT(tx.id, signingResult.signedPsbt);

      if (context.mounted) {
        final updatedTx = await TransactionStorage.getTransaction(tx.id);
        final signedCount = updatedTx?.keyPSBTs.where((kp) => kp.isSigned).length ?? 0;
        final wasSuccessful = signedCount > initialSignedCount;

        if (!context.mounted) {
          return;
        }

        if (wasSuccessful) {
          final message = signingResult.isComplete
              ? 'Transaction signed and completed successfully!'
              : 'Transaction signed successfully ($signedCount/${group.m} signatures)';

          showSailToast(
            context,
            message,
            variant: SailToastVariant.success,
          );
        } else {
          transactionsError = 'Failed to add signatures to transaction';
        }
      }

      await _stateManager.refreshData();
      if (_disposed) {
        return;
      }
      notifyListeners();
    } catch (e) {
      MultisigLogger.error('Error in transaction signing: $e');

      if (_disposed) {
        return;
      }
      transactionsError = 'Failed to sign transaction: $e';
      await _stateManager.refreshData();
      notifyListeners();
    }
  }

  Future<void> _exportPSBTToFile(
    BuildContext context,
    String psbtData,
    MultisigTransaction transaction,
    MultisigGroup group,
    String keyOwner,
    bool isSigned, {
    bool isInitial = false,
  }) async {
    exportError = null;
    notifyListeners();
    try {
      if (psbtData.isEmpty) {
        exportError = 'PSBT data is empty';
        notifyListeners();
        return;
      }

      try {
        await bitcoindRpcCall('decodepsbt', params: [psbtData]);
      } catch (e) {
        exportError = 'Invalid PSBT format: $e';
        notifyListeners();
        return;
      }

      final exportData = {
        'transaction_id': transaction.id,
        'psbt': psbtData,
        'is_signed': isSigned,
        'key_owner': keyOwner,
        if (isInitial) 'is_initial': true,
        'exported_at': DateTime.now().toIso8601String(),
      };

      final jsonString = const JsonEncoder.withIndent('  ').convert(exportData);

      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final fileName =
          'psbt_${isSigned ? 'signed' : 'unsigned'}_${transaction.id.substring(0, 4)}_${timestamp}_$keyOwner.json';

      final result = await FilePicker.saveFile(
        dialogTitle: 'Save PSBT Export',
        fileName: fileName,
        bytes: Uint8List.fromList(utf8.encode(jsonString)),
      );

      if (result != null) {
        if (context.mounted) {
          showSailToast(
            context,
            'PSBT exported successfully to ${path.basename(result.toFilePath())}',
            variant: SailToastVariant.success,
            duration: const Duration(seconds: 3),
          );
        }
      }
    } catch (e) {
      _logger.e('Failed to export PSBT to file: $e');
      exportError = 'Failed to export PSBT: $e';
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    multisigStoreChanges.removeListener(_storeListener);
    _blockchainProvider.removeListener(_blockchainListener);
    _blockchainProvider.recentChanged.removeListener(_blockchainListener);
    _walletReader.removeListener(_onWalletChange);

    super.dispose();
  }
}

/// Copies the funding txid of a group.
Future<void> copyGroupTxid(BuildContext context, String txid) async {
  await Clipboard.setData(ClipboardData(text: txid));
  if (context.mounted) {
    showSailToast(
      context,
      'TXID copied to clipboard',
      variant: SailToastVariant.success,
      duration: const Duration(seconds: 2),
    );
  }
}

SailStatusTone multisigStatusTone(TxStatus status) => switch (status) {
  TxStatus.needsSignatures || TxStatus.awaitingSignedPSBTs => SailStatusTone.warning,
  TxStatus.readyToCombine || TxStatus.readyForBroadcast || TxStatus.broadcasted => SailStatusTone.info,
  TxStatus.confirmed || TxStatus.completed => SailStatusTone.success,
  TxStatus.voided => SailStatusTone.error,
};

/// The side panel of the selected group or transaction.
class _MultisigPanel extends StatelessWidget {
  final MultisigLoungeViewModel viewModel;

  const _MultisigPanel({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final group = viewModel.panelGroup;
    if (group != null) {
      final txid = group.txid;
      return SailSidePanel(
        title: group.name,
        onClose: () async => viewModel.closePanel(),
        menuItems: () => [
          if (group.balance > 0)
            SailMenuItem(
              onSelected: () => viewModel.createTransaction(context, group),
              child: SailText.primary12('Create Transaction'),
            ),
          if (txid != null && txid.isNotEmpty)
            SailMenuItem(onSelected: () => copyGroupTxid(context, txid), child: SailText.primary12('Copy TXID')),
        ],
        child: SailColumn(
          spacing: SailStyleValues.padding12,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PanelHeadline(value: group.balance.toStringAsFixed(8), caption: 'Balance (${activeTicker.symbol})'),
            SailButton(label: 'Fund This Group', onPressed: () => viewModel.fundGroup(context, group)),
            if (viewModel.groupToolsError != null) SailInlineError(viewModel.groupToolsError!),
            const SailDetailHeading('Details'),
            SailDetailGroup(
              fill: SailDetailFill.canvas,
              children: [
                SailDetailLine(wrap: true, label: 'Name', value: group.name),
                SailDetailLine(wrap: true, label: 'ID', value: group.id.toUpperCase()),
                SailDetailLine(
                  wrap: true,
                  label: 'Balance (${activeTicker.symbol})',
                  value: group.balance.toStringAsFixed(8),
                ),
                SailDetailLine(
                  wrap: true,
                  label: 'Pending (${activeTicker.symbol})',
                  value: group.pendingBalance.toStringAsFixed(8),
                ),
                SailDetailLine(wrap: true, label: 'UTXOs', value: group.utxos.toString()),
                SailDetailLine(wrap: true, label: 'Total Keys', value: group.n.toString()),
                SailDetailLine(wrap: true, label: 'Keys Required', value: group.m.toString()),
                const SailDetailLine(wrap: true, label: 'Type', value: 'xPub'),
                if (txid != null && txid.isNotEmpty)
                  SailStackedDetail(monospace: false, label: 'TXID (If Broadcasted)', value: txid),
              ],
            ),
          ],
        ),
      );
    }
    final tx = viewModel.panelTransaction!;
    final txGroup = viewModel._stateManager.findGroupById(tx.groupId)!;
    String keyName(String keyId) => txGroup.keys
        .firstWhere(
          (k) => k.xpub == keyId,
          orElse: () => MultisigKey(xpub: keyId, owner: 'Unknown', derivationPath: '', isWallet: false),
        )
        .owner;
    final canSign = viewModel.canSign(tx, txGroup);
    return SailSidePanel(
      title: 'Transaction Details',
      onClose: () async => viewModel.closePanel(),
      menuItems: () => [
        SailMenuItem(
          onSelected: () => viewModel._exportPSBTToFile(
            context,
            tx.initialPSBT,
            tx,
            txGroup,
            'Initial',
            false,
            isInitial: true,
          ),
          child: SailText.primary12('Export Initial PSBT'),
        ),
        for (final keyPSBT in tx.keyPSBTs)
          if (keyPSBT.psbt?.isNotEmpty ?? false)
            SailMenuItem(
              onSelected: () => viewModel._exportPSBTToFile(
                context,
                keyPSBT.psbt!,
                tx,
                txGroup,
                keyName(keyPSBT.keyId),
                keyPSBT.isSigned,
              ),
              child: SailText.primary12('Export ${keyName(keyPSBT.keyId)} PSBT'),
            ),
        if (tx.isDraft)
          SailMenuItem(onSelected: () => viewModel.voidDraft(tx), child: SailText.primary12('Void Draft')),
      ],
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeadline(
            value: '${tx.amount.toStringAsFixed(8)} ${activeTicker.symbol}',
            caption: 'ID: ${tx.id}',
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: SailStatusPill(label: tx.status.displayName, tone: multisigStatusTone(tx.status)),
          ),
          if (canSign)
            SailButton(label: 'Sign', onPressed: () => viewModel.showSignPreview(context, tx, txGroup))
          else if (tx.status == TxStatus.readyForBroadcast)
            SailButton(label: 'Broadcast', onPressed: () => viewModel.openCombineAndBroadcastModal(context)),
          if (viewModel.exportError != null) SailInlineError(viewModel.exportError!),
          SailDetailGroup(
            fill: SailDetailFill.canvas,
            children: [
              SailDetailLine(wrap: true, label: 'Status:', value: tx.status.displayName),
              SailDetailLine(wrap: true, label: 'Group:', value: txGroup.name),
              SailDetailLine(
                wrap: true,
                label: 'Amount:',
                value: '${tx.amount.toStringAsFixed(8)} ${activeTicker.symbol}',
              ),
              SailDetailLine(wrap: true, label: 'Fee:', value: '${tx.fee.toStringAsFixed(8)} ${activeTicker.symbol}'),
              for (final (label, value) in recipientLines(tx)) SailDetailLine(wrap: true, label: label, value: value),
              SailDetailLine(wrap: true, label: 'Created:', value: viewModel._formatDateTime(tx.created)),
              if (tx.txid != null) SailStackedDetail(monospace: false, label: 'Transaction ID:', value: tx.txid!),
              if (tx.confirmations > 0)
                SailDetailLine(wrap: true, label: 'Confirmations:', value: tx.confirmations.toString()),
              if (tx.broadcastTime != null)
                SailDetailLine(wrap: true, label: 'Broadcasted:', value: viewModel._formatDateTime(tx.broadcastTime!)),
            ],
          ),
          const SailDetailHeading('Signing Status:'),
          SailDetailGroup(
            fill: SailDetailFill.canvas,
            children: [
              SailDetailLine(wrap: true, label: 'Required signatures:', value: '${tx.requiredSignatures}'),
              SailDetailLine(
                wrap: true,
                label: 'Current signatures:',
                value: '${tx.keyPSBTs.where((k) => k.isSigned).length}',
              ),
              for (final keyPSBT in tx.keyPSBTs)
                SailDetailLine(
                  wrap: true,
                  label: keyName(keyPSBT.keyId),
                  value: keyPSBT.isSigned ? 'Signed' : 'Pending',
                ),
            ],
          ),
          const SailDetailHeading('Export PSBTs:'),
          SailDetailGroup(
            fill: SailDetailFill.canvas,
            children: [
              const SailDetailLine(wrap: true, label: 'Initial PSBT (unsigned)', value: 'Unsigned'),
              for (final keyPSBT in tx.keyPSBTs)
                SailDetailLine(
                  wrap: true,
                  label: '${keyName(keyPSBT.keyId)} PSBT',
                  value: keyPSBT.isSigned ? 'Signed' : 'Unsigned',
                ),
            ],
          ),
        ],
      ),
    );
  }
}
