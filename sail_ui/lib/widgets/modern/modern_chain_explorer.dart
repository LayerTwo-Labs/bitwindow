import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/pages/sidechains/bmm_tab.dart';
import 'package:sail_ui/pages/sidechains/explorer/transaction_broadcast.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart' as pb;
import 'package:sidechain_core/utils/explorer_url.dart';

BitcoinNetwork get _network => GetIt.I.get<BitcoinConfProvider>().network;

Future<void> _openMainBlock(String hash) => openUrl(Uri.parse(mempoolBlockUrl(hash, _network)));

Future<void> _openMainTransaction(String txid) => openUrl(Uri.parse(mempoolTxUrl(txid, _network)));

SailSVGAsset _kindIcon(pb.Kind kind) => switch (kind) {
  pb.Kind.KIND_DEPOSIT => SailSVGAsset.arrowDown,
  pb.Kind.KIND_WITHDRAWAL => SailSVGAsset.arrowUp,
  _ => SailSVGAsset.arrowRightLeft,
};

ExplorerTarget _targetOf(pb.Activity row) =>
    row.kind == pb.Kind.KIND_DEPOSIT ? ExplorerTarget.deposit(row) : ExplorerTarget.transaction(row.id);

/// The explorer of a sidechain: its blocks or its recent transactions, with the treasury beside them.
class ChainExplorerView extends StatefulWidget {
  const ChainExplorerView({super.key});

  @override
  State<ChainExplorerView> createState() => _ChainExplorerViewState();
}

class _ChainExplorerViewState extends State<ChainExplorerView> {
  final TextEditingController _query = TextEditingController();
  final ExplorerModel _model = ExplorerModel();
  final BMMProvider _bmm = GetIt.I.get<SidechainBMMProvider>();

  /// Stands inside the page, so that a panel opens beside it.
  final GlobalKey _list = GlobalKey();
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    explorerTransaction.addListener(_onRequest);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onRequest());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _model.setShown(TickerMode.valuesOf(context).enabled);
  }

  @override
  void dispose() {
    explorerTransaction.removeListener(_onRequest);
    _query.dispose();
    super.dispose();
  }

  void _onRequest() {
    if (_list.currentContext == null) {
      return;
    }
    if (takeExplorerRequest() case final target?) {
      unawaited(_open(target, toggle: false));
    }
  }

  Future<void> _search(String query) async {
    if (explorerQuery(query) case final target?) {
      await _open(target, toggle: false);
    }
  }

  Future<void> _open(ExplorerTarget target, {bool toggle = true}) => ModernColumns.show(
    _list.currentContext!,
    id: 'explorer_${target.kind.name}_${target.height ?? target.id}',
    toggle: toggle,
    phonePage: true,
    (context, close) => ModernPanelStack(
      home: (context) => ExplorerPanel(model: _model, target: target, close: close),
    ),
  );

  Future<void> _broadcast() async {
    final txid = await askInPanel<String>(
      _list.currentContext!,
      (context, done) => BroadcastPanel(model: _model, done: done),
    );
    if (txid != null && mounted) {
      await _open(ExplorerTarget.transaction(txid), toggle: false);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = !SailStyleValues.phoneLayout(context) && constraints.maxWidth >= ModernColumns.twoColumnWidth;
      return ViewModelBuilder<ExplorerModel>.reactive(
        viewModelBuilder: () => _model,
        builder: (context, model, _) {
          final overview = model.overview;
          final escrow = overview == null ? null : _Escrow(overview: overview);
          return ModernToolPage(
            title: 'Explorer',
            search: ModernSearch(_query, explorerSearchHint, onSubmitted: _search),
            actions: (context) => [
              if (explorerSupportsBroadcast(model.chain))
                Builder(
                  builder: (context) => ModernRoundButton(
                    key: const ValueKey('explorer_menu'),
                    icon: SailSVGAsset.ellipsis,
                    tooltip: 'More actions',
                    onTap: () => openRowMenu(context, [
                      SailMenuItem(onSelected: _broadcast, child: SailText.primary12('Broadcast Transaction')),
                    ]),
                  ),
                ),
            ],
            tabs: ModernPillTabs(
              labels: const ['Blocks', 'Recent Transactions'],
              selected: _tab,
              onCard: false,
              onChanged: (tab) => setState(() => _tab = tab),
            ),
            side: wide ? escrow : null,
            onNearEnd: _tab == 0 ? () => unawaited(model.loadOlderBlocks()) : null,
            children: (context) => [if (!wide) ?escrow, if (_tab == 0) _blocks(model) else _transactions(model)],
          );
        },
      );
    },
  );

  String? _loading(ExplorerModel model) =>
      model.overview == null && model.readError == null ? 'Reading the chain' : null;

  Widget _blocks(ExplorerModel model) {
    final overview = model.overview;
    final blocks = model.blocks;
    return ModernListSliver(
      key: _list,
      error: model.readError,
      loadingText: _loading(model),
      emptyText: 'No blocks',
      itemCount: overview == null ? 0 : blocks.length + 1,
      itemBuilder: (context, i) => i == 0
          ? _NextBlockRow(bmm: _bmm, mempool: overview!.mempool)
          : _BlockRow(
              block: blocks[i - 1],
              onTap: () => _open(ExplorerTarget.block(hash: blocks[i - 1].hash)),
            ),
    );
  }

  Widget _transactions(ExplorerModel model) {
    final rows = model.overview?.recent ?? const <pb.Activity>[];
    final unconfirmed = rows.where((row) => !row.confirmed).length;
    return ModernListSliver(
      key: _list,
      title: 'Latest ${rows.length} · $unconfirmed Unconfirmed',
      error: model.readError,
      loadingText: _loading(model),
      emptyText: 'No transactions yet',
      itemCount: rows.length,
      itemBuilder: (context, i) => _ActivityRow(row: rows[i], onTap: () => _open(_targetOf(rows[i]))),
    );
  }
}

/// The block that the chain would mine next. A tap opens its bids.
class _NextBlockRow extends StatelessWidget {
  final BMMProvider bmm;
  final pb.Mempool mempool;

  const _NextBlockRow({required this.bmm, required this.mempool});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: bmm,
    builder: (context, _) {
      final bid = nextBlockBidState(bmm.current);
      final attempts = bmm.current?.ourBids.length ?? 0;
      final failed = bid.tone == SailStatusTone.error;
      return ModernRow(
        key: const ValueKey('explorer_next'),
        icon: failed ? SailSVGAsset.x : SailSVGAsset.clock,
        accent: !failed,
        title: 'Next',
        subtitle: [bid.label, if (attempts > 0) attemptCount(attempts)].join(' · '),
        subtitleLines: 2,
        trailing: ModernAmount(
          blockAmount(context, mempool.feesSats.toInt()),
          transactionCount(mempool.txCount),
          chevron: true,
        ),
        onTap: () => showNextBlockBids(context, bmm),
      );
    },
  );
}

class _BlockRow extends StatelessWidget {
  final pb.Block block;
  final Future<void> Function() onTap;

  const _BlockRow({required this.block, required this.onTap});

  @override
  Widget build(BuildContext context) => ModernRow(
    key: ValueKey('explorer_block_${block.height}'),
    icon: SailSVGAsset.layers,
    title: formatWithThousandSpacers(block.height),
    subtitle: [
      if (explorerAge(block.blockTime.toInt()) case final age when age.isNotEmpty) age,
      if (block.depositCount != 0) '+${blockAmount(context, block.depositValueSats.toInt())} deposited',
    ].join(' · '),
    subtitleLines: 3,
    trailing: ModernAmount(blockFigure(context, block), transactionCount(block.txCount), chevron: true),
    onTap: onTap,
  );
}

class _ActivityRow extends StatelessWidget {
  final pb.Activity row;
  final Future<void> Function() onTap;

  const _ActivityRow({required this.row, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onSecondaryTapUp: (_) => openRowMenu(context, [
      SailMenuItem(onSelected: onTap, child: SailText.primary12('Show Details')),
      if (row.kind == pb.Kind.KIND_DEPOSIT)
        SailMenuItem(
          onSelected: () => _openMainTransaction(row.id),
          child: SailText.primary12('View on mempool.space'),
        ),
    ]),
    child: ModernRow(
      key: ValueKey('explorer_tx_${row.id}'),
      icon: _kindIcon(row.kind),
      accent: !row.confirmed,
      title: kindLabel(row.kind),
      subtitle: '${shortId(row.id)} · ${activityStatus(row)}',
      subtitleLines: 2,
      trailing: ModernAmount(
        explorerAmount(context, row.valueSats.toInt()),
        row.feeSats == 0 ? '' : '${explorerAmount(context, row.feeSats.toInt())} fee',
        chevron: true,
      ),
      onTap: onTap,
    ),
  );
}

/// What the mainchain keeps for the chain: the treasury and the pending withdrawals.
class _Escrow extends StatelessWidget {
  final pb.GetOverviewResponse overview;

  const _Escrow({required this.overview});

  @override
  Widget build(BuildContext context) {
    final treasury = overview.hasTreasury() ? overview.treasury : null;
    final bundle = overview.pendingBundle.present ? overview.pendingBundle : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: modernGap,
      children: [
        _EscrowCard(
          title: 'Treasury',
          sats: treasury?.balanceSats.toInt(),
          text: treasury == null ? noTreasury : treasuryText(treasury),
          rows: [
            if (treasury != null)
              ModernValueRow(
                'CTIP',
                '${shortId(treasury.ctipTxid)} : ${treasury.ctipVout}',
                onTap: () => copyValue(context, 'CTIP', '${treasury.ctipTxid}:${treasury.ctipVout}'),
              ),
          ],
        ),
        _EscrowCard(
          title: 'Pending Withdrawals',
          sats: bundle?.totalValueSats.toInt(),
          text: bundle == null ? 'No bundle' : pendingBundleText(bundle),
          rows: [
            if (bundle != null) ...[
              ModernValueRow('Total Mainchain Fees', explorerAmount(context, bundle.totalMainFeesSats.toInt())),
              ModernValueRow('Height Created', formatWithThousandSpacers(bundle.heightCreated)),
            ],
          ],
        ),
      ],
    );
  }
}

class _EscrowCard extends StatelessWidget {
  final String title;
  final int? sats;
  final String text;
  final List<Widget> rows;

  const _EscrowCard({required this.title, required this.sats, required this.text, required this.rows});

  @override
  Widget build(BuildContext context) => ModernCard(
    title: title,
    trailing: sats == null ? null : ModernText(blockAmount(context, sats!)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ModernText(text, size: 14, maxLines: 3, color: SailTheme.of(context).colors.textSecondary),
        if (rows.isNotEmpty) const SizedBox(height: 4),
        ...rows,
      ],
    ),
  );
}

/// One block, transaction, deposit or address of a sidechain, once the node gives it.
class ExplorerPanel extends StatefulWidget {
  final ExplorerModel model;
  final ExplorerTarget target;
  final Future<void> Function() close;

  const ExplorerPanel({super.key, required this.model, required this.target, required this.close});

  @override
  State<ExplorerPanel> createState() => _ExplorerPanelState();
}

class _ExplorerPanelState extends State<ExplorerPanel> {
  late final Future<Object> _result = readExplorerTarget(widget.model, widget.target);

  void _open(ExplorerTarget target) {
    final stack = ModernPanelStack.of(context);
    stack.push((context) => ExplorerPanel(model: widget.model, target: target, close: stack.pop));
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Object>(
    future: _result,
    initialData: widget.target.deposit,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return ModernPanel(title: 'Not Found', close: widget.close, children: [ModernCardError('${snapshot.error}')]);
      }
      return switch (snapshot.data) {
        final pb.GetBlockResponse response => _BlockPanel(response: response, onOpen: _open, close: widget.close),
        final pb.Transaction transaction => _TransactionPanel(
          model: widget.model,
          transaction: transaction,
          onOpen: _open,
          close: widget.close,
        ),
        final pb.Activity deposit => _DepositPanel(deposit: deposit, onOpen: _open, close: widget.close),
        final pb.GetAddressResponse response => _AddressPanel(response: response, onOpen: _open, close: widget.close),
        _ => ModernPanel(
          title: 'Reading',
          close: widget.close,
          children: const [
            Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(child: LoadingIndicator()),
            ),
          ],
        ),
      };
    },
  );
}

/// A long id that a tap copies.
class _IdRow extends StatelessWidget {
  final String label;
  final String id;

  const _IdRow(this.label, this.id);

  @override
  Widget build(BuildContext context) =>
      ModernValueRow(label, shortenId(id), onTap: id.isEmpty ? null : () => copyValue(context, label, id));
}

/// A value that opens a page.
class _LinkRow extends StatelessWidget {
  final String label;
  final String value;
  final Future<void> Function() onTap;

  const _LinkRow(this.label, this.value, this.onTap);

  @override
  Widget build(BuildContext context) => ModernValueRow(label, '$value ›', onTap: onTap);
}

class _BlockPanel extends StatelessWidget {
  final pb.GetBlockResponse response;
  final ValueChanged<ExplorerTarget> onOpen;
  final Future<void> Function() close;

  const _BlockPanel({required this.response, required this.onOpen, required this.close});

  Widget _activity(BuildContext context, pb.Activity row) => ModernRow(
    key: ValueKey('explorer_tx_${row.id}'),
    icon: _kindIcon(row.kind),
    title: shortId(row.id),
    subtitle: row.kind != pb.Kind.KIND_DEPOSIT
        ? kindLabel(row.kind)
        : row.address.isEmpty
        ? null
        : shortId(row.address),
    trailing: ModernAmount(explorerAmount(context, row.valueSats.toInt()), '', chevron: true),
    onTap: () async => onOpen(_targetOf(row)),
  );

  @override
  Widget build(BuildContext context) {
    final block = response.block;
    final bid = block.hasBid() ? block.bid : null;
    final age = explorerAge(block.blockTime.toInt());
    final deposits = response.activity.where((row) => row.kind == pb.Kind.KIND_DEPOSIT);
    final transactions = response.activity.where((row) => row.kind != pb.Kind.KIND_DEPOSIT);
    return ModernPanel(
      key: const ValueKey('explorer_block_panel'),
      title: 'Block ${formatWithThousandSpacers(block.height)}',
      close: close,
      children: [
        _IdRow('Hash', block.hash),
        if (age.isNotEmpty) ModernValueRow('Age', age),
        ModernValueRow('Transactions', formatWithThousandSpacers(block.txCount)),
        ModernValueRow('Deposits', formatWithThousandSpacers(block.depositCount)),
        ModernValueRow('Value', explorerAmount(context, block.valueSats.toInt())),
        if (block.depositCount != 0)
          ModernValueRow('Deposited', explorerAmount(context, block.depositValueSats.toInt())),
        ModernValueRow('Transaction Bytes', block.sizeBytes == 0 ? '—' : formatWithThousandSpacers(block.sizeBytes)),
        if (block.feesKnown) ModernValueRow('Fees', explorerAmount(context, block.feesSats.toInt())),
        _IdRow('Merkle Root', block.merkleRoot),
        const ModernGroupTitle('Blind Merge Mine'),
        if (bid == null)
          ModernText(
            'This install reads no bid for the block',
            size: 14,
            maxLines: 2,
            color: SailTheme.of(context).colors.textSecondary,
          )
        else ...[
          ModernValueRow('Winning Bid', explorerAmount(context, bid.sats.toInt())),
          _LinkRow('Bid Block', formatWithThousandSpacers(bid.blockHeight), () => _openMainBlock(bid.blockHash)),
          _LinkRow('Bid Outpoint', '${shortenId(bid.txid)} : ${bid.vout}', () => _openMainTransaction(bid.txid)),
        ],
        if (block.mainchainHash.isEmpty)
          const ModernValueRow('Parent Block', 'Unknown')
        else
          _LinkRow(
            'Parent Block',
            block.mainchainHeight != 0
                ? formatWithThousandSpacers(block.mainchainHeight)
                : shortenId(block.mainchainHash),
            () => _openMainBlock(block.mainchainHash),
          ),
        if (block.prevHash.isNotEmpty)
          _LinkRow(
            'Previous Block',
            shortenId(block.prevHash),
            () async => onOpen(ExplorerTarget.block(hash: block.prevHash)),
          ),
        const ModernGroupTitle('Transactions'),
        if (transactions.isEmpty) const ModernEmpty('Nothing in this block'),
        for (final row in transactions) _activity(context, row),
        const ModernGroupTitle('Deposits'),
        if (deposits.isEmpty) const ModernEmpty('No deposits yet'),
        for (final row in deposits) _activity(context, row),
      ],
    );
  }
}

class _TransactionPanel extends StatefulWidget {
  final ExplorerModel model;
  final pb.Transaction transaction;
  final ValueChanged<ExplorerTarget> onOpen;
  final Future<void> Function() close;

  const _TransactionPanel({required this.model, required this.transaction, required this.onOpen, required this.close});

  @override
  State<_TransactionPanel> createState() => _TransactionPanelState();
}

class _TransactionPanelState extends State<_TransactionPanel> {
  late final RebroadcastModel _actions = RebroadcastModel(widget.model, widget.transaction.txid);

  @override
  void dispose() {
    _actions.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _actions,
    builder: (context, _) {
      final transaction = widget.transaction;
      final hasActions = explorerTransactionHasActions(widget.model.chain, transaction);
      final response = _actions.response;
      return ModernPanel(
        key: const ValueKey('explorer_transaction_panel'),
        title: 'Transaction',
        close: widget.close,
        menuItems: hasActions
            ? () => [SailMenuItem(onSelected: _actions.copy, child: SailText.primary12('Copy Signed Transaction'))]
            : null,
        footer: !hasActions
            ? null
            : ModernButton('Rebroadcast', loading: _actions.busy, onPressed: _actions.rebroadcast),
        children: [
          ModernBigValue(
            explorerAmount(context, explorerPaidOut(transaction)),
            detail: transaction.confirmed
                ? 'Block ${formatWithThousandSpacers(transaction.blockHeight)}'
                : 'Unconfirmed',
          ),
          if (_actions.error case final error?) ModernFormError(error),
          if (_actions.notice case final notice?) ModernNote(notice),
          if (response != null) _Accepted(peerCount: response.peerCount),
          _IdRow('TXID', transaction.txid),
          ModernValueRow('Kind', kindLabel(transaction.kind)),
          ModernValueRow('Size', '${transaction.sizeBytes} bytes'),
          ModernValueRow('Fee', explorerAmount(context, transaction.feeSats.toInt())),
          ModernGroupTitle('Inputs (${transaction.inputs.length})'),
          for (final coin in transaction.inputs) _CoinRow(coin: coin, onOpen: widget.onOpen),
          ModernGroupTitle('Outputs (${transaction.outputs.length})'),
          for (final coin in transaction.outputs) _CoinRow(coin: coin, onOpen: widget.onOpen),
        ],
      );
    },
  );
}

class _CoinRow extends StatelessWidget {
  final pb.Coin coin;
  final ValueChanged<ExplorerTarget> onOpen;

  const _CoinRow({required this.coin, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final amount = explorerAmount(context, coin.valueSats.toInt());
    final note = coin.mainAddress.isNotEmpty
        ? 'Withdrawal to ${shortId(coin.mainAddress)} · '
              'mainchain fee ${explorerAmount(context, coin.mainFeeSats.toInt())}'
        : coin.outpointKind == 'deposit'
        ? 'Deposit ${shortId(coin.txid)}'
        : null;
    if (coin.address.isEmpty) {
      return ModernFactRow(icon: SailSVGAsset.coins, title: note ?? '—', trailing: ModernText(amount));
    }
    return ModernRow(
      icon: SailSVGAsset.coins,
      title: shortId(coin.address),
      subtitle: note,
      subtitleLines: 4,
      trailing: ModernAmount(amount, '', chevron: true),
      onTap: () async => onOpen(ExplorerTarget.address(coin.address)),
    );
  }
}

class _DepositPanel extends StatelessWidget {
  final pb.Activity deposit;
  final ValueChanged<ExplorerTarget> onOpen;
  final Future<void> Function() close;

  const _DepositPanel({required this.deposit, required this.onOpen, required this.close});

  @override
  Widget build(BuildContext context) {
    final age = explorerAge(deposit.blockTime.toInt());
    return ModernPanel(
      key: const ValueKey('explorer_deposit_panel'),
      title: kindLabel(deposit.kind),
      close: close,
      footer: ModernButton('View on mempool.space', onPressed: () => _openMainTransaction(deposit.id)),
      children: [
        ModernBigValue(
          explorerAmount(context, deposit.valueSats.toInt()),
          detail: deposit.confirmed ? null : 'Unconfirmed',
        ),
        _IdRow('TXID', deposit.id),
        if (deposit.address.isNotEmpty)
          _LinkRow(
            'Sidechain Address',
            shortenId(deposit.address),
            () async => onOpen(ExplorerTarget.address(deposit.address)),
          ),
        if (deposit.confirmed)
          _LinkRow(
            'Block',
            formatWithThousandSpacers(deposit.blockHeight),
            () async => onOpen(ExplorerTarget.block(height: deposit.blockHeight)),
          ),
        if (age.isNotEmpty) ModernValueRow('Age', age),
      ],
    );
  }
}

class _AddressPanel extends StatelessWidget {
  final pb.GetAddressResponse response;
  final ValueChanged<ExplorerTarget> onOpen;
  final Future<void> Function() close;

  const _AddressPanel({required this.response, required this.onOpen, required this.close});

  @override
  Widget build(BuildContext context) {
    final transactions = response.transactions;
    return ModernPanel(
      key: const ValueKey('explorer_address_panel'),
      title: 'Address',
      close: close,
      itemCount: transactions.length,
      itemBuilder: (context, i) => _AddressTransaction(transaction: transactions[i], onOpen: onOpen),
      children: [
        ModernBigValue(explorerAmount(context, response.totalReceivedSats.toInt()), detail: 'Total Received'),
        _IdRow('Address', response.address),
        ModernValueRow('Confirmed', explorerAmount(context, response.confirmedBalanceSats.toInt())),
        ModernValueRow('Confirmed Coins', '${response.confirmedCoinCount}'),
        ModernValueRow('Unconfirmed', explorerAmount(context, response.unconfirmedBalanceSats.toInt())),
        ModernValueRow('Unconfirmed Coins', '${response.unconfirmedCoinCount}'),
        ModernValueRow('Transactions', '${response.txCount}'),
        if (transactions.isNotEmpty) const ModernGroupTitle('Transactions'),
      ],
    );
  }
}

class _AddressTransaction extends StatelessWidget {
  final pb.Transaction transaction;
  final ValueChanged<ExplorerTarget> onOpen;

  const _AddressTransaction({required this.transaction, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final icon = _kindIcon(transaction.kind);
    final where = transaction.confirmed ? 'Block ${formatWithThousandSpacers(transaction.blockHeight)}' : 'Unconfirmed';
    final subtitle = '${kindLabel(transaction.kind)} · $where';
    final end = ModernAmount(
      '${explorerAmount(context, transaction.feeSats.toInt())} fee',
      '${transaction.inputs.length} in · ${transaction.outputs.length} out',
    );
    if (transaction.kind == pb.Kind.KIND_DEPOSIT) {
      return ModernFactRow(icon: icon, title: shortId(transaction.txid), subtitle: subtitle, trailing: end);
    }
    return ModernRow(
      icon: icon,
      accent: !transaction.confirmed,
      title: shortId(transaction.txid),
      subtitle: subtitle,
      trailing: end,
      onTap: () async => onOpen(ExplorerTarget.transaction(transaction.txid)),
    );
  }
}

/// Sends a signed transaction that the user pastes. It answers with the id that the user opens.
class BroadcastPanel extends StatefulWidget {
  final ExplorerModel model;
  final ModernAnswer<String> done;

  const BroadcastPanel({super.key, required this.model, required this.done});

  @override
  State<BroadcastPanel> createState() => _BroadcastPanelState();
}

class _BroadcastPanelState extends State<BroadcastPanel> {
  late final BroadcastModel _model = BroadcastModel(widget.model);

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _model,
    builder: (context, _) {
      final busy = _model.busy;
      final response = _model.response;
      return ModernPanel(
        key: const ValueKey('broadcast_panel'),
        title: 'Broadcast Transaction',
        close: widget.done,
        busy: busy,
        footer: response != null
            ? ModernButton('Open Transaction', onPressed: () => widget.done(response.txid))
            : ModernButton('Broadcast', loading: busy, onPressed: _model.broadcast),
        children: [
          if (response != null) ...[
            _Accepted(peerCount: response.peerCount),
            _IdRow('TXID', response.txid),
          ] else ...[
            ModernField(
              key: const ValueKey('broadcast_json'),
              controller: _model.transaction,
              label: 'Signed Transaction JSON',
              hint: _model.subtitle,
              lines: 8,
              mono: true,
              autofocus: true,
              enabled: !busy,
            ),
            if (_model.error case final error?) ...[const SizedBox(height: 12), ModernFormError(error)],
          ],
        ],
      );
    },
  );
}

/// What the node does with a transaction that it accepted.
class _Accepted extends StatelessWidget {
  final int peerCount;

  const _Accepted({required this.peerCount});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        const ModernText(broadcastAccepted, maxLines: 2),
        ModernText(
          '${broadcastRelay(peerCount)} $broadcastPending',
          size: 14,
          maxLines: 5,
          color: SailTheme.of(context).colors.textSecondary,
        ),
      ],
    ),
  );
}
