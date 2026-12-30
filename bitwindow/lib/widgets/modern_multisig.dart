import 'package:bitwindow/models/multisig_group.dart';
import 'package:bitwindow/models/multisig_transaction.dart';
import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/pages/wallet/wallet_multisig_lounge.dart';
import 'package:bitwindow/widgets/combine_broadcast_modal.dart';
import 'package:bitwindow/widgets/create_multisig_modal.dart';
import 'package:bitwindow/widgets/modern_multisig_forms.dart';
import 'package:bitwindow/widgets/sign_preview_modal.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

/// The sort columns of [sortGroups], with the label of each.
const _groupSortLabels = {
  'name': 'Name',
  'required': 'Keys Required',
  'total': 'Total Keys',
  'utxos': 'UTXOs',
  'txid': 'TXID',
  'balance': 'Balance',
  'pending': 'Pending',
};

/// The sort columns of [sortTransactionRows], with the label of each.
const _transactionSortLabels = {
  'date': 'Date',
  'status': 'Status',
  'signatures': 'Signatures',
  'type': 'Type',
  'confirmations': 'Confirmations',
  'amount': 'Amount',
};

String _formatBtc(double amount) => GetIt.I.get<FormatterProvider>().formatSats(btcToSatoshi(amount));

ModernAmount _rowAmount(double amount) =>
    ModernAmount(walletAmountText(btcToSatoshi(amount)), walletUnitText(), chevron: true);

String _keysText(MultisigGroup group) => '${group.m} of ${group.n}';

String _utxosText(MultisigGroup group) => '${group.utxos} UTXO${group.utxos == 1 ? '' : 's'}';

String _signaturesText(MultisigTransaction tx) => '${tx.signatureCount} of ${tx.requiredSignatures} signatures';

String _keyOwner(MultisigGroup group, String keyId) =>
    group.keys.firstWhereOrNull((key) => key.xpub == keyId)?.owner ?? 'Unknown';

String _statusText(MultisigTransaction tx) => switch (tx.status) {
  _ when tx.type == TxType.deposit => '${tx.type.displayName} · ${tx.status.displayName}',
  TxStatus.needsSignatures || TxStatus.awaitingSignedPSBTs => _signaturesText(tx),
  TxStatus.confirmed || TxStatus.completed => '${tx.status.displayName} · ${formatDay(tx.broadcastTime ?? tx.created)}',
  _ => tx.status.displayName,
};

SailSVGAsset _statusIcon(MultisigTransaction tx) => switch (tx.status) {
  TxStatus.confirmed || TxStatus.completed => SailSVGAsset.check,
  TxStatus.voided => SailSVGAsset.x,
  _ when tx.type == TxType.deposit => SailSVGAsset.arrowDown,
  TxStatus.needsSignatures || TxStatus.awaitingSignedPSBTs => SailSVGAsset.iconPen,
  _ => SailSVGAsset.arrowUp,
};

bool _waits(TxStatus status) => switch (status) {
  TxStatus.confirmed || TxStatus.completed || TxStatus.voided => false,
  _ => true,
};

SailMenuItem _menuItem(String label, VoidCallback run) =>
    SailMenuItem(onSelected: run, child: SailText.primary12(label));

/// The Multisig Lounge page of the L1 wallet.
class MultisigLoungeView extends StatefulWidget {
  const MultisigLoungeView({super.key});

  @override
  State<MultisigLoungeView> createState() => _MultisigLoungeViewState();
}

class _MultisigLoungeViewState extends State<MultisigLoungeView> {
  String _groupSort = 'name';
  bool _groupsUp = true;
  String _transactionSort = 'date';
  bool _transactionsUp = false;

  void _sortGroupsBy(String column) => setState(() {
    _groupsUp = column != _groupSort || !_groupsUp;
    _groupSort = column;
  });

  void _sortTransactionsBy(String column) => setState(() {
    _transactionsUp = column != _transactionSort || !_transactionsUp;
    _transactionSort = column;
  });

  List<SailMenuEntity> _sortMenu(BuildContext context) => [
    SailMenuItem(onSelected: null, child: SailText.secondary12('Groups')),
    ...sortMenuItems(_groupSortLabels, selected: _groupSort, ascending: _groupsUp, onSelected: _sortGroupsBy),
    const SailMenuItemDivider(),
    SailMenuItem(onSelected: null, child: SailText.secondary12('Transactions')),
    ...sortMenuItems(
      _transactionSortLabels,
      selected: _transactionSort,
      ascending: _transactionsUp,
      onSelected: _sortTransactionsBy,
    ),
  ];

  @override
  Widget build(BuildContext context) => ViewModelBuilder<MultisigLoungeViewModel>.reactive(
    viewModelBuilder: MultisigLoungeViewModel.new,
    onViewModelReady: (model) => model.initialize(),
    builder: (context, model, _) => ListenableBuilder(
      listenable: GetIt.I.get<FormatterProvider>(),
      builder: (context, _) => ModernToolPage(
        title: 'Multisig Lounge',
        menuItems: _sortMenu,
        children: (context) => model.errorMessage == null
            ? _cards(context, model)
            : [
                ModernCard(
                  title: 'Error Loading Multisig Data',
                  trailing: ModernLink('Retry', onTap: model.refreshData),
                  child: ModernCardError(model.errorMessage!),
                ),
              ],
      ),
    ),
  );

  List<Widget> _cards(BuildContext context, MultisigLoungeViewModel model) {
    final groups = sortGroups(model.multisigGroups, column: _groupSort, ascending: _groupsUp);
    final rows = sortTransactionRows(
      model.transactionRows,
      model.multisigGroups,
      column: _transactionSort,
      ascending: _transactionsUp,
    );
    return [
      ModernActionRow(
        children: [
          ModernAction(icon: SailSVGAsset.plus, label: 'New Group', onTap: () => showNewMultisigGroup(context)),
          ModernAction(
            icon: SailSVGAsset.arrowDown,
            label: 'Fund',
            onTap: groups.isEmpty ? null : () => showFundGroup(context, model),
          ),
          ModernAction(
            icon: SailSVGAsset.arrowUp,
            label: 'Spend',
            onTap: groups.any((group) => group.balance > 0) ? () => showMultisigSpend(context, model) : null,
          ),
          ModernAction(icon: SailSVGAsset.shield, label: 'Get Key', onTap: () => showMultisigKey(context)),
        ],
      ),
      ModernListSliver(
        title: 'Groups',
        loadingText: model.isLoadingGroups && groups.isEmpty ? 'Loading multisig groups...' : null,
        emptyText: 'No multisig groups yet',
        itemCount: groups.length,
        itemBuilder: (context, i) => _GroupRow(group: groups[i], model: model),
      ),
      ModernListSliver(
        title: 'Transactions',
        error: model.transactionsError,
        loadingText: model.isLoadingTransactions && rows.isEmpty ? 'Loading multisig transactions...' : null,
        emptyText: 'No transactions yet',
        itemCount: rows.length,
        itemBuilder: (context, i) => _TransactionRow(row: rows[i], model: model),
      ),
      ModernCard(
        title: 'Other Actions',
        child: Column(
          children: [
            ModernRow(
              icon: SailSVGAsset.qrCode,
              title: 'Import from TXID',
              subtitle: 'Get a group that a transaction stores',
              onTap: () => showImportTxid(context, model),
            ),
            ModernRow(
              icon: SailSVGAsset.arrowDown,
              title: 'Import PSBT',
              onTap: () => showImportPsbt(context, model),
            ),
            ModernRow(
              icon: SailSVGAsset.layers,
              title: 'Combine & Broadcast',
              onTap: () => showCombineBroadcast(context, model),
            ),
          ],
        ),
      ),
    ];
  }
}

class _GroupRow extends StatelessWidget {
  final MultisigGroup group;
  final MultisigLoungeViewModel model;

  const _GroupRow({required this.group, required this.model});

  Future<void> _open(BuildContext context, {bool toggle = true}) => ModernColumns.show(
    context,
    id: 'multisig_group:${group.id}',
    toggle: toggle,
    ofWallet: true,
    phonePage: true,
    (context, close) => MultisigGroupPanel(model: model, groupId: group.id, close: close),
  );

  @override
  Widget build(BuildContext context) {
    final txid = group.txid;
    return GestureDetector(
      onSecondaryTapUp: (_) => openRowMenu(context, [
        _menuItem('Fund This Group', () => showFundGroup(context, model, group: group)),
        if (txid != null && txid.isNotEmpty) _menuItem('Copy TXID', () => copyGroupTxid(context, txid)),
        _menuItem('Show Details', () => _open(context, toggle: false)),
      ]),
      child: ModernRow(
        key: ValueKey('multisig_group_${group.id}'),
        icon: SailSVGAsset.shield,
        accent: group.pendingBalance != 0,
        title: group.name,
        subtitle: [
          _keysText(group),
          _utxosText(group),
          if (group.pendingBalance != 0) 'Pending',
        ].join(' · '),
        trailing: _rowAmount(group.balance),
        onTap: () => _open(context),
      ),
    );
  }
}

class _TransactionRow extends StatelessWidget {
  final TransactionRow row;
  final MultisigLoungeViewModel model;

  const _TransactionRow({required this.row, required this.model});

  Future<void> _open(BuildContext context, {bool toggle = true, WidgetBuilder? first}) => ModernColumns.show(
    context,
    id: 'multisig_transaction:${row.transaction.id}${first == null ? '' : ':sign'}',
    toggle: toggle,
    ofWallet: true,
    phonePage: true,
    (context, close) => MultisigTransactionPanel(
      model: model,
      transactionId: row.transaction.id,
      first: first,
      close: close,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final tx = row.transaction;
    final group = groupOrUnknown(model.multisigGroups, tx.groupId);
    return GestureDetector(
      onSecondaryTapUp: (_) => openRowMenu(context, [
        if (model.canSign(tx, group))
          _menuItem(
            'Sign',
            () => _open(
              context,
              first: (_) => _SignStep(model: model, transactionId: tx.id),
            ),
          ),
        if (tx.status == TxStatus.readyForBroadcast)
          _menuItem('Broadcast', () => showCombineBroadcast(context, model, transactionId: tx.id)),
        _menuItem('Show Details', () => _open(context, toggle: false)),
        if (tx.isDraft) _menuItem('Void Draft', () => model.voidDraft(tx)),
      ]),
      child: ModernRow(
        key: ValueKey('multisig_transaction_${tx.id}'),
        icon: _statusIcon(tx),
        accent: _waits(tx.status),
        title: group.name,
        subtitle: _statusText(tx),
        trailing: _rowAmount(tx.amount),
        onTap: () => _open(context),
      ),
    );
  }
}

/// One group: its balance, its details, and the steps that fund it and spend from it.
class MultisigGroupPanel extends StatelessWidget {
  final MultisigLoungeViewModel model;
  final String groupId;
  final Future<void> Function() close;

  const MultisigGroupPanel({super.key, required this.model, required this.groupId, required this.close});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([model, GetIt.I.get<FormatterProvider>()]),
    builder: (context, _) {
      final group = model.multisigGroups.firstWhereOrNull((group) => group.id == groupId);
      if (group == null) {
        return ModernPanel(title: 'Group', close: close, children: const [ModernEmpty('Not in this wallet')]);
      }
      return ModernPanelStack(home: (context) => _home(context, group));
    },
  );

  Widget _home(BuildContext context, MultisigGroup group) {
    final txid = group.txid;
    final id = group.id.toUpperCase();
    return ModernPanel(
      key: const ValueKey('multisig_group_panel'),
      title: group.name,
      close: close,
      footer: ModernButton(
        'Fund This Group',
        onPressed: () async => ModernPanelStack.of(context).push(
          (_) => FundGroupPanel(model: model, group: group, close: close),
        ),
      ),
      children: [
        ModernBigValue(_formatBtc(group.balance), detail: '${_keysText(group)} · ${_utxosText(group)}'),
        ModernValueRow('Pending', _formatBtc(group.pendingBalance)),
        ModernValueRow('ID', id, onTap: () => copyValue(context, 'ID', id)),
        const ModernValueRow('Type', 'xPub'),
        if (txid != null && txid.isNotEmpty)
          ModernValueRow('TXID', shortId(txid, keep: 6), onTap: () => copyGroupTxid(context, txid)),
        const ModernGroupTitle('Keys'),
        for (final key in group.keys)
          ModernFactRow(
            icon: SailSVGAsset.shield,
            title: key.owner,
            subtitle: key.isWallet ? 'Wallet key' : 'External key',
          ),
        const ModernGroupTitle('Other Actions'),
        ModernRow(
          key: const ValueKey('multisig_group_spend'),
          icon: SailSVGAsset.arrowUp,
          title: 'Create Transaction',
          onTap: group.balance > 0
              ? () async {
                  final stack = ModernPanelStack.of(context);
                  stack.push((_) => SpendPanel(group: group, close: close, onDone: stack.pop));
                }
              : null,
        ),
      ],
    );
  }
}

/// One transaction: its amount, its signatures, and the steps that sign, export and broadcast it.
class MultisigTransactionPanel extends StatefulWidget {
  final MultisigLoungeViewModel model;
  final String transactionId;

  /// The step that shows over the details at the start.
  final WidgetBuilder? first;
  final Future<void> Function() close;

  const MultisigTransactionPanel({
    super.key,
    required this.model,
    required this.transactionId,
    this.first,
    required this.close,
  });

  @override
  State<MultisigTransactionPanel> createState() => _MultisigTransactionPanelState();
}

class _MultisigTransactionPanelState extends State<MultisigTransactionPanel> {
  String? _error;
  bool _voiding = false;

  MultisigLoungeViewModel get _model => widget.model;

  @override
  void initState() {
    super.initState();
    _model.exportError = null;
  }

  Future<void> _void(MultisigTransaction tx) async {
    setState(() {
      _error = null;
      _voiding = true;
    });
    await _model.voidDraft(tx);
    final error = _model.takeTransactionsError();
    if (mounted) {
      setState(() {
        _error = error;
        _voiding = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_model, GetIt.I.get<FormatterProvider>()]),
    builder: (context, _) {
      final tx = _model.transactions.firstWhereOrNull((tx) => tx.id == widget.transactionId);
      if (tx == null) {
        return ModernPanel(
          title: 'Transaction',
          close: widget.close,
          children: const [ModernEmpty('Not in this wallet')],
        );
      }
      return ModernPanelStack(
        first: widget.first,
        home: (context) => _home(context, tx, groupOrUnknown(_model.multisigGroups, tx.groupId)),
      );
    },
  );

  Widget _home(BuildContext context, MultisigTransaction tx, MultisigGroup group) {
    final stack = ModernPanelStack.of(context);
    final signs = _model.canSign(tx, group);
    final signed = tx.signatureCount;
    final txid = tx.txid;
    void broadcast() => stack.push(
      (_) => CombineBroadcastPanel(model: _model, transactionId: tx.id, close: widget.close, onDone: stack.pop),
    );
    final ready = tx.status == TxStatus.readyForBroadcast || tx.status == TxStatus.readyToCombine;
    return ModernPanel(
      key: const ValueKey('multisig_transaction_panel'),
      title: group.name,
      close: widget.close,
      busy: _voiding,
      menuItems: () => [
        _menuItem('Copy ID', () => copyValue(context, 'ID', tx.id)),
        if (txid != null) _menuItem('Copy TXID', () => copyValue(context, 'TXID', txid)),
      ],
      footer: signs || ready || _error != null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error case final error?) ModernFormError(error),
                if (signs)
                  ModernButton(
                    'Sign',
                    onPressed: () async => stack.push((_) => _SignStep(model: _model, transactionId: tx.id)),
                  )
                else if (ready)
                  ModernButton(
                    tx.status == TxStatus.readyToCombine ? 'Combine & Broadcast' : 'Broadcast',
                    onPressed: () async => broadcast(),
                  ),
              ],
            )
          : null,
      children: [
        ModernBigValue(_formatBtc(tx.amount), detail: _statusText(tx)),
        if (tx.payees.length < 2)
          ModernValueRow(
            'To',
            middleEllipsis(displayAddress(tx.destination), keep: 8),
            onTap: () => copyValue(context, 'Address', displayAddress(tx.destination)),
          )
        else
          for (final (label, value) in recipientLines(tx)) ModernValueRow(label, value),
        ModernValueRow('Fee', _formatBtc(tx.fee)),
        ModernValueRow('Created', formatTime(tx.created)),
        if (tx.broadcastTime case final time?) ModernValueRow('Broadcasted', formatTime(time)),
        if (tx.confirmations > 0) ModernValueRow('Confirmations', '${tx.confirmations}'),
        if (txid != null)
          ModernValueRow(
            'Transaction ID',
            shortId(txid, keep: 6),
            onTap: () => copyValue(context, 'TXID', txid),
          ),
        ModernValueRow('ID', tx.id, onTap: () => copyValue(context, 'ID', tx.id)),
        ModernValueRow('Type', tx.type.displayName),
        if (tx.keyPSBTs.isNotEmpty) ...[
          const ModernGroupTitle('Signatures'),
          for (final key in tx.keyPSBTs)
            ModernFactRow(
              icon: key.isSigned
                  ? SailSVGAsset.check
                  : signed < tx.requiredSignatures
                  ? SailSVGAsset.iconPen
                  : SailSVGAsset.shield,
              title: _keyOwner(group, key.keyId),
              subtitle: key.isSigned
                  ? 'Signed'
                  : signed < tx.requiredSignatures
                  ? 'Waits for a signature'
                  : 'Not necessary',
            ),
        ],
        const ModernGroupTitle('Other Actions'),
        ModernRow(
          key: const ValueKey('multisig_export'),
          icon: SailSVGAsset.externalLink,
          title: 'Export PSBTs',
          onTap: () async => stack.push(
            (_) => _ExportStep(model: _model, transactionId: tx.id, close: widget.close),
          ),
        ),
        if (tx.isDraft)
          ModernRow(
            key: const ValueKey('multisig_void'),
            icon: SailSVGAsset.trash,
            title: 'Void Draft',
            onTap: _voiding ? null : () => _void(tx),
          ),
      ],
    );
  }
}

/// The review of a transaction before the keys of this wallet sign it.
class _SignStep extends StatefulWidget {
  final MultisigLoungeViewModel model;
  final String transactionId;

  const _SignStep({required this.model, required this.transactionId});

  @override
  State<_SignStep> createState() => _SignStepState();
}

class _SignStepState extends State<_SignStep> {
  bool _signing = false;
  String? _error;

  Future<void> _sign(MultisigTransaction tx, MultisigGroup group) async {
    final stack = ModernPanelStack.of(context);
    setState(() {
      _signing = true;
      _error = null;
    });
    await widget.model.signTransaction(context, tx, group);
    final error = widget.model.takeTransactionsError();
    if (!mounted) {
      return;
    }
    setState(() {
      _signing = false;
      _error = error;
    });
    if (error == null) {
      await stack.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tx = widget.model.transactions.firstWhereOrNull((tx) => tx.id == widget.transactionId);
    final back = ModernPanelStack.of(context).pop;
    if (tx == null) {
      return ModernPanel(title: 'Sign', close: back, children: const [ModernEmpty('Not in this wallet')]);
    }
    final group = groupOrUnknown(widget.model.multisigGroups, tx.groupId);
    final unsigned = unsignedWalletKeys(tx, group);
    return ModernPanel(
      key: const ValueKey('multisig_sign_panel'),
      title: 'Sign Transaction Preview',
      close: back,
      busy: _signing,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error case final error?) ModernFormError(error),
          ModernButton(
            'Sign Transaction',
            loading: _signing,
            onPressed: _signing || unsigned.isEmpty ? null : () => _sign(tx, group),
          ),
        ],
      ),
      children: [
        ModernBigValue(_formatBtc(tx.amount), detail: group.name),
        ModernFields(
          children: [
            ModernLabelled(label: 'Destination', child: ModernAddress(displayAddress(tx.destination))),
            const SizedBox.shrink(),
          ],
        ),
        ModernValueRow('Fee', _formatBtc(tx.fee)),
        ModernValueRow('Transaction ID', tx.shortId),
        ModernValueRow('Current Signatures', '${tx.signatureCount}/${group.m}'),
        ModernValueRow('Wallet Keys Available', '${unsigned.length}'),
        if (unsigned.isNotEmpty) ModernValueRow('Keys to Be Signed', unsigned.map((key) => key.owner).join(', ')),
        const ModernGroupTitle('Key Status'),
        for (final key in group.keys) _KeyStatusRow(transaction: tx, signer: key),
      ],
    );
  }
}

class _KeyStatusRow extends StatelessWidget {
  final MultisigTransaction transaction;
  final MultisigKey signer;

  const _KeyStatusRow({required this.transaction, required this.signer});

  @override
  Widget build(BuildContext context) {
    final status = keyStatus(transaction, signer);
    return ModernFactRow(
      icon: status.tone == SailStatusTone.success ? SailSVGAsset.check : SailSVGAsset.iconPen,
      title: signer.owner,
      subtitle: signer.isWallet
          ? 'Wallet key · ${status.label[0].toLowerCase()}${status.label.substring(1)}'
          : status.label,
    );
  }
}

/// Writes the PSBTs of a transaction to files, one for each key.
class _ExportStep extends StatelessWidget {
  final MultisigLoungeViewModel model;
  final String transactionId;
  final Future<void> Function() close;

  const _ExportStep({required this.model, required this.transactionId, required this.close});

  @override
  Widget build(BuildContext context) {
    final tx = model.transactions.firstWhereOrNull((tx) => tx.id == transactionId);
    if (tx == null) {
      return ModernPanel(title: 'Export PSBTs', close: close, children: const [ModernEmpty('Not in this wallet')]);
    }
    final group = groupOrUnknown(model.multisigGroups, tx.groupId);
    return ModernPanel(
      key: const ValueKey('multisig_export_panel'),
      title: 'Export PSBTs',
      close: close,
      footer: model.exportError == null ? null : ModernFormError(model.exportError!),
      children: [
        ModernRow(
          icon: SailSVGAsset.fileText,
          title: 'Initial PSBT',
          subtitle: 'Unsigned',
          trailing: const _ExportIcon(),
          onTap: () => model.exportPsbt(context, tx.initialPSBT, tx, group, 'Initial', false, isInitial: true),
        ),
        for (final key in tx.keyPSBTs)
          ModernRow(
            key: ValueKey('multisig_export_${key.keyId}'),
            icon: SailSVGAsset.fileText,
            title: '${_keyOwner(group, key.keyId)} PSBT',
            subtitle: key.isSigned ? 'Signed' : 'Unsigned',
            trailing: const _ExportIcon(),
            onTap: switch (key.psbt) {
              final psbt? when psbt.isNotEmpty => () => model.exportPsbt(
                context,
                psbt,
                tx,
                group,
                _keyOwner(group, key.keyId),
                key.isSigned,
              ),
              _ => null,
            },
          ),
      ],
    );
  }
}

class _ExportIcon extends StatelessWidget {
  const _ExportIcon();

  @override
  Widget build(BuildContext context) => SailSVG.fromAsset(
    SailSVGAsset.download,
    width: 16,
    height: 16,
    color: SailTheme.of(context).colors.text,
  );
}

/// Opens the combine and broadcast panel. [transactionId] selects the transaction, else the user selects one.
Future<void> showCombineBroadcast(BuildContext context, MultisigLoungeViewModel model, {String? transactionId}) =>
    ModernColumns.show(
      context,
      id: 'multisig_combine:$transactionId',
      ofWallet: true,
      phonePage: true,
      (context, close) =>
          CombineBroadcastPanel(model: model, transactionId: transactionId, close: close, onDone: close),
    );

/// Combines the PSBTs of a signed transaction and broadcasts it.
class CombineBroadcastPanel extends StatelessWidget {
  final MultisigLoungeViewModel model;
  final String? transactionId;
  final Future<void> Function() close;
  final Future<void> Function() onDone;

  const CombineBroadcastPanel({
    super.key,
    required this.model,
    this.transactionId,
    required this.close,
    required this.onDone,
  });

  Future<void> _broadcast(CombineBroadcastModel combine) async {
    if (await combine.combineAndBroadcast()) {
      await onDone();
      await model.refreshData();
    }
  }

  @override
  Widget build(BuildContext context) => ViewModelBuilder<CombineBroadcastModel>.reactive(
    viewModelBuilder: () => CombineBroadcastModel(transactionId: transactionId),
    onViewModelReady: (combine) => combine.load(),
    builder: (context, combine, _) {
      final selected = combine.selected;
      final all = combine.transactions;
      return ModernPanel(
        key: const ValueKey('multisig_combine_panel'),
        title: 'Combine & Broadcast',
        close: close,
        busy: combine.isProcessing,
        menuItems: () => [_menuItem('Refresh Transactions', combine.load)],
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (combine.failure case final failure?) ModernFormError(failure),
            if (selected != null)
              ModernButton(
                combine.actionLabel,
                loading: combine.isProcessing,
                onPressed: combine.isProcessing || combine.isLoading ? null : () => _broadcast(combine),
              ),
          ],
        ),
        children: [
          if (combine.isLoading && all.isEmpty)
            const ModernSkeletonRows(description: 'Loading transactions...')
          else if (selected == null) ...[
            const ModernEmpty('No transactions ready for processing found.'),
            const ModernNote('Complete signing for transactions before processing.'),
          ] else ...[
            if (all.length > 1) ...[
              ModernGroupTitle('Available Transactions (${all.length})'),
              for (final tx in all)
                ModernChoiceRow(
                  key: ValueKey('multisig_combine_${tx.id}'),
                  icon: SailSVGAsset.arrowUp,
                  title: combine.groupName(tx),
                  subtitle: '${_formatBtc(tx.amount)} · ${tx.id}',
                  selected: tx.id == selected.id,
                  onTap: () async => combine.select(tx),
                ),
              const ModernGroupTitle('Transaction Details'),
            ] else ...[
              ModernBigValue(_formatBtc(selected.amount), detail: combine.groupName(selected)),
              ModernValueRow('ID', selected.id),
            ],
            ModernValueRow('Signatures', _signaturesText(selected).replaceAll(' signatures', '')),
            ModernValueRow('Status', selected.status.displayName),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: ModernLabelled(
                label: 'Destination',
                child: ModernAddress(displayAddress(selected.destination)),
              ),
            ),
          ],
        ],
      );
    },
  );
}
