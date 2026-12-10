import 'dart:async';

import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/pages/accounts/account_parts.dart';
import 'package:bitwindow/pages/accounts/accounts_page.dart';
import 'package:bitwindow/pages/accounts/activity_page.dart';
import 'package:bitwindow/pages/accounts/activity_table.dart';
import 'package:bitwindow/pages/accounts/move_panel.dart';
import 'package:bitwindow/pages/accounts/utxo_table.dart';
import 'package:bitwindow/pages/sidechain_host_page.dart';
import 'package:bitwindow/pages/wallet/widgets/wallet_v2_parts.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/sidechains/hosted_chains.dart';
import 'package:bitwindow/sidechains/hosted_modules.dart';
import 'package:collection/collection.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart' as pb;

/// One sidechain account: Overview with its activity and coins, and Explorer with the blocks of its chain.
class SidechainAccountPage extends StatelessWidget {
  final String accountKey;
  final DateTime Function() now;

  const SidechainAccountPage({super.key, required this.accountKey, this.now = DateTime.now});

  @override
  Widget build(BuildContext context) {
    final module = hostedModuleByKey(accountKey);
    return InlineTabBar(
      tabs: [
        SingleTabItem(
          label: 'Overview',
          child: SidechainAccountOverview(accountKey: accountKey, now: now),
        ),
        SingleTabItem(
          label: 'Explorer',
          child: module == null
              ? Center(child: SailText.secondary13('BitWindow cannot open $accountKey here.'))
              : SidechainScopeHost(module: module, child: const SidechainExplorerTab()),
        ),
      ],
    );
  }
}

enum _Panel { none, move, send, receive }

/// The Overview of a sidechain account: its total, its activity and its coins.
class SidechainAccountOverview extends StatefulWidget {
  final String accountKey;
  final DateTime Function() now;

  const SidechainAccountOverview({super.key, required this.accountKey, this.now = DateTime.now});

  @override
  State<SidechainAccountOverview> createState() => _SidechainAccountOverviewState();
}

class _SidechainAccountOverviewState extends State<SidechainAccountOverview> {
  final TextEditingController _search = TextEditingController();
  ({DateTime start, DateTime end})? _range;
  String? _selected;
  _Panel _panel = _Panel.none;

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

  void _open(_Panel panel) => setState(() {
    _panel = panel;
    _selected = null;
  });

  Future<void> _close() async => setState(() => _panel = _Panel.none);

  @override
  Widget build(BuildContext context) {
    final accounts = GetIt.I<AccountsProvider>();
    return ListenableBuilder(
      listenable: Listenable.merge([accounts, GetIt.I<FormatterProvider>()]),
      builder: (context, _) {
        final account = accounts.account(widget.accountKey);
        if (account == null) {
          return Center(child: SailText.secondary13('${widget.accountKey} does not run. Start it in Sidechains.'));
        }
        final now = widget.now();
        final range = _range;
        final items = accounts.activity
            .where((i) => i.touches(account.key))
            .where((i) => activityMatches(i, _search.text))
            .where((i) => range == null || (i.time != null && isInDateRange(i.time!, range)))
            .toList();
        final utxos = accounts.utxos.where((u) => u.account == account.key).toList();
        final selected = items.firstWhereOrNull((i) => i.id == _selected);
        final Widget? panel = switch (_panel) {
          _Panel.move => MovePanel(from: account.key, onClose: _close),
          _Panel.send => SidechainSendPanel(account: account, onClose: _close),
          _Panel.receive => SidechainReceivePanel(account: account, onClose: _close),
          _Panel.none =>
            selected == null
                ? null
                : ActivityReceiptPanel(
                    item: selected,
                    accountKey: account.key,
                    onClose: () async => setState(() => _selected = null),
                  ),
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AccountStrip(
              label: account.kindLabel.replaceFirst('Sidechain', account.name),
              totalSats: account.balanceSats,
              loading: !account.loaded,
              failed: account.balanceError != null,
              stats: [
                SailStat(label: 'Pending', value: pendingText(account.pendingSats)),
                SailStat(label: 'In withdrawal bundle', value: walletAmountText(account.inBundleSats)),
                SailStat(label: 'Node', value: account.nodeText),
                SailStat(label: 'Last activity', value: lastActivityText(accounts.lastActivity(account.key), now)),
              ],
              onSend: () => _open(_Panel.send),
              onReceive: () => _open(_Panel.receive),
              onMove: () => _open(_Panel.move),
            ),
            const SizedBox(height: walletGap),
            Expanded(
              child: SailPageWithPanel(
                narrowWidth: walletNarrowWidth,
                panel: panel,
                child: CustomScrollView(
                  slivers: [
                    SliverSailTable(
                      minHeight: 0,
                      child: AccountsCard(
                        title: '${account.name} activity',
                        error: accounts.readError,
                        actions: [
                          WalletSearchField(controller: _search, hintText: 'Search txid, address, note'),
                          WalletDateRangeButton(range: _range, onChanged: (r) => setState(() => _range = r)),
                          SailButton(
                            label: 'Export CSV',
                            variant: ButtonVariant.ghost,
                            small: true,
                            onPressed: () async => exportActivityCsv(context, items, accountKey: account.key),
                          ),
                        ],
                        child: ActivityTable(
                          items: items,
                          accountKey: account.key,
                          now: now,
                          shrinkWrap: true,
                          selectedId: selected?.id,
                          emptyText: items.isEmpty ? 'No activity yet' : null,
                          onTap: (item) => setState(() {
                            _panel = _Panel.none;
                            _selected = item.id == _selected ? null : item.id;
                          }),
                        ),
                      ),
                    ),
                    const SliverToBoxAdapter(child: SizedBox(height: walletGap)),
                    SliverSailTable(
                      minHeight: 0,
                      child: AccountsCard(
                        key: const Key('chain_utxos_card'),
                        title: '${account.name} UTXOs',
                        child: AccountUtxoTable(
                          utxos: utxos,
                          accountKey: account.key,
                          now: now,
                          emptyText: 'No coins yet',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The session of [account], or null while its node does not run.
SidechainSession? _session(AccountInfo account) => GetIt.I<AccountsProvider>().session(account.key);

/// The Send panel of a sidechain account: a send to an address on the same chain.
class SidechainSendPanel extends StatefulWidget {
  final AccountInfo account;
  final Future<void> Function() onClose;

  const SidechainSendPanel({super.key, required this.account, required this.onClose});

  @override
  State<SidechainSendPanel> createState() => _SidechainSendPanelState();
}

class _SidechainSendPanelState extends State<SidechainSendPanel> {
  final TextEditingController _address = TextEditingController();
  final TextEditingController _amount = TextEditingController();
  int? _fee;
  String? _error;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _address.addListener(_onChange);
    _amount.addListener(_onChange);
    unawaited(_readFee());
  }

  void _onChange() => setState(() => _error = null);

  Future<void> _readFee() async {
    final session = _session(widget.account);
    if (session == null) {
      setState(() => _error = '${widget.account.name} does not run');
      return;
    }
    try {
      final fee = btcToSatoshi(await session.rpc.sideEstimateFee());
      if (mounted) {
        setState(() => _fee = fee);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Could not read the sidechain fee: $e');
      }
    }
  }

  int get _amountSats {
    final amount = double.tryParse(_amount.text.trim());
    return amount == null ? 0 : btcToSatoshi(amount);
  }

  Future<void> _send() async {
    final session = _session(widget.account);
    if (session == null) {
      setState(() => _error = '${widget.account.name} does not run');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final txid = await session.rpc.sideSend(_address.text.trim(), satoshiToBTC(_amountSats), false);
      unawaited(session.balance.fetch());
      unawaited(session.transactions.fetch());
      if (!mounted) {
        return;
      }
      showSailToast(context, 'Sent ${GetIt.I<FormatterProvider>().formatSats(_amountSats)}. TXID: $txid');
      await widget.onClose();
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Could not send: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _sending = false);
      }
    }
  }

  @override
  void dispose() {
    _address.dispose();
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final formatter = GetIt.I<FormatterProvider>();
    final account = widget.account;
    final amount = _amountSats;
    final fee = _fee;
    final after = fee == null ? null : account.balanceSats - amount - fee;
    final ready = _address.text.trim().isNotEmpty && amount > 0 && after != null && after >= 0;
    return SailSidePanel(
      title: 'Send',
      onClose: widget.onClose,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SailText.primary13('Pay to', bold: true),
          ),
          SailTextField(
            key: const Key('send_address'),
            controller: _address,
            hintText: 'Enter a ${account.name} address',
          ),
          const SizedBox(height: 16),
          NumericField(label: 'Amount', controller: _amount, hintText: '0.00'),
          const SizedBox(height: 16),
          SailDetailGroup(
            fill: SailDetailFill.canvas,
            children: [
              SailDetailLine(label: 'Type', value: 'Send on ${account.name}'),
              SailDetailLine(label: 'Sidechain fee', value: fee == null ? '—' : formatter.formatSats(fee)),
              SailDetailLine(label: '${account.name} after', value: after == null ? '—' : formatter.formatSats(after)),
              SailDetailLine(label: 'Arrives', value: 'After the next ${account.name} block'),
              const SailDetailLine(label: 'Can you cancel?', value: 'No'),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            SailText.primary13(_error!, color: theme.colors.error, overflow: TextOverflow.visible),
          ],
          const SizedBox(height: 16),
          SailButton(
            key: const Key('send_button'),
            label: amount <= 0 ? 'Send' : 'Send ${formatter.formatSats(amount)}',
            loading: _sending,
            disabled: !ready,
            onPressed: _send,
          ),
        ],
      ),
    );
  }
}

/// The Receive panel of a sidechain account: an address on the chain, or a deposit address for a send from Bitcoin.
class SidechainReceivePanel extends StatefulWidget {
  final AccountInfo account;
  final Future<void> Function() onClose;

  const SidechainReceivePanel({super.key, required this.account, required this.onClose});

  @override
  State<SidechainReceivePanel> createState() => _SidechainReceivePanelState();
}

class _SidechainReceivePanelState extends State<SidechainReceivePanel> {
  final TextEditingController _shown = TextEditingController();
  int _view = 0;
  String? _deposit;
  String? _depositError;

  @override
  void dispose() {
    _shown.dispose();
    super.dispose();
  }

  Future<void> _readDeposit() async {
    final session = _session(widget.account);
    if (session == null) {
      setState(() => _depositError = '${widget.account.name} does not run');
      return;
    }
    try {
      final address = await session.rpc.getDepositAddress();
      if (mounted) {
        setState(() => _deposit = address);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _depositError = 'Could not read the deposit address: $e');
      }
    }
  }

  void _select(int view) {
    setState(() => _view = view);
    if (view == 1 && _deposit == null) {
      unawaited(_readDeposit());
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = widget.account;
    final addresses = _session(account)?.addresses;
    return ListenableBuilder(
      listenable: Listenable.merge([?addresses]),
      builder: (context, _) {
        final theme = SailTheme.of(context);
        final fromBitcoin = _view == 1;
        final address = fromBitcoin ? _deposit : addresses?.receiveAddress;
        final error = fromBitcoin
            ? _depositError
            : addresses == null
            ? '${account.name} does not run'
            : addresses.error;
        if (_shown.text != (address ?? '')) {
          _shown.text = address ?? '';
        }
        return SailSidePanel(
          title: 'Receive',
          onClose: widget.onClose,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SailSegments(
                labels: ['${account.name} address', 'From Bitcoin'],
                activeIndex: _view,
                onSelect: _select,
              ),
              const SizedBox(height: 16),
              Center(
                child: SizedBox(
                  width: 180,
                  height: 180,
                  child: address == null
                      ? const Center(child: LoadingIndicator())
                      : QrImageView(
                          padding: EdgeInsets.zero,
                          eyeStyle: QrEyeStyle(color: theme.colors.text, eyeShape: QrEyeShape.square),
                          dataModuleStyle: QrDataModuleStyle(color: theme.colors.text),
                          data: address,
                          version: QrVersions.auto,
                        ),
                ),
              ),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SailText.primary13(fromBitcoin ? 'Deposit address' : 'Address', bold: true),
              ),
              SailTextField(
                key: const Key('receive_address'),
                controller: _shown,
                hintText: 'Reading the address',
                readOnly: true,
              ),
              const SizedBox(height: 8),
              SailText.primary12(
                fromBitcoin
                    ? 'Only BitWindow or another drivechain wallet can pay this address. '
                          'A normal Bitcoin wallet cannot. '
                          'The coins show in ${account.name} after the next ${account.name} block.'
                    : 'Send ${account.name} coins to this address. They show after the next ${account.name} block.',
                color: theme.colors.textSecondary,
                overflow: TextOverflow.visible,
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                SailText.primary13(error, color: theme.colors.error, overflow: TextOverflow.visible),
              ],
              const SizedBox(height: 16),
              SailButton(
                key: const Key('copy_address'),
                label: 'Copy address',
                disabled: address == null,
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: address!));
                  if (context.mounted) {
                    showSailToast(context, 'Address copied to clipboard');
                  }
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The Explorer of a sidechain account: the blocks of the chain, and a search for a block, a transaction or an
/// address. It reads the chain of the view scope.
class SidechainExplorerTab extends StatefulWidget {
  const SidechainExplorerTab({super.key});

  @override
  State<SidechainExplorerTab> createState() => _SidechainExplorerTabState();
}

class _SidechainExplorerTabState extends State<SidechainExplorerTab> {
  final TextEditingController _search = TextEditingController();
  final ExplorerModel _model = ExplorerModel();
  ExplorerTarget? _target;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _model.setShown(TickerMode.valuesOf(context).enabled);
  }

  @override
  void dispose() {
    _search.dispose();
    _model.dispose();
    super.dispose();
  }

  void _open(ExplorerTarget target) => setState(() => _target = target);

  void _submit(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return;
    }
    final height = int.tryParse(trimmed);
    _open(height == null ? ExplorerTarget.search(trimmed) : ExplorerTarget.block(height: height));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_model, GetIt.I<FormatterProvider>()]),
      builder: (context, _) {
        final target = _target;
        return SailPageWithPanel(
          narrowWidth: walletNarrowWidth,
          panel: target == null
              ? null
              : ExplorerDetail(
                  model: _model,
                  target: target,
                  onClose: () => setState(() => _target = null),
                  onOpen: _open,
                ),
          child: WalletTableCard(
            title: 'Explorer',
            error: _model.readError,
            toolbar: [
              WalletSearchField(
                controller: _search,
                hintText: 'Search a block, transaction or address',
                width: 320,
                onSubmitted: _submit,
              ),
            ],
            child: NotificationListener<ScrollNotification>(
              onNotification: (note) {
                if (note.metrics.extentAfter < 200) {
                  unawaited(_model.loadOlderBlocks());
                }
                return false;
              },
              child: ChainBlocksTable(
                blocks: _model.blocks,
                now: DateTime.now(),
                loading: _model.overview == null && _model.readError == null,
                selectedHeight: target?.kind == ExplorerTargetKind.block ? target!.height : null,
                onTap: (block) => _open(ExplorerTarget.block(hash: block.hash, height: block.height)),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The blocks of one chain, newest first: height, transactions, the mainchain block that carried it, time and
/// fees.
class ChainBlocksTable extends StatelessWidget {
  final List<pb.Block> blocks;
  final DateTime now;
  final bool loading;
  final int? selectedHeight;
  final ValueChanged<pb.Block> onTap;

  const ChainBlocksTable({
    super.key,
    required this.blocks,
    required this.now,
    required this.onTap,
    this.loading = false,
    this.selectedHeight,
  });

  @override
  Widget build(BuildContext context) {
    pb.Block? blockOf(String id) => blocks.firstWhereOrNull((b) => '${b.height}' == id);
    return SailTable(
      getRowId: (i) => '${blocks[i].height}',
      rowCount: blocks.length,
      cellHeight: activityRowHeight,
      selectedRowId: selectedHeight == null ? null : '$selectedHeight',
      selectableRows: false,
      resizableColumns: false,
      emptyPlaceholder: loading ? 'Reading the chain' : 'No blocks yet',
      onRowTap: (id) {
        if (blockOf(id) case final block?) {
          onTap(block);
        }
      },
      headerBuilder: (context) => const [
        SailTableHeaderCell(name: 'Block', padding: accountCellPadding, sortable: false),
        SailTableHeaderCell(name: 'Mined by', padding: accountCellPadding, sortable: false),
        SailTableHeaderCell(name: 'Time', padding: accountCellPadding, sortable: false),
        SailTableHeaderCell(
          name: 'Fees',
          padding: accountCellPadding,
          alignment: Alignment.centerRight,
          sortable: false,
        ),
      ],
      rowBuilder: (context, index, selected) {
        final block = blocks[index];
        final time = block.blockTime > 0 ? DateTime.fromMillisecondsSinceEpoch(block.blockTime.toInt() * 1000) : null;
        return [
          chainTitleCell(
            name: 'Block ${formatWithThousandSpacers(block.height)}',
            detail: transactionCount(block.txCount),
            copyValue: block.hash,
          ),
          statusTableCell(
            tone: SailStatusTone.success,
            status: 'BMM bid won',
            detail: block.mainchainHeight > 0
                ? 'Mainchain block ${formatWithThousandSpacers(block.mainchainHeight)}'
                : null,
            padding: accountCellPadding,
          ),
          SailTableCell(
            value: time == null ? '—' : activityRowDate(time, now),
            secondaryValue: time == null ? null : walletRowTime(time),
            padding: accountCellPadding,
          ),
          SailTableCell(
            value: block.feesKnown ? walletAmountText(block.feesSats.toInt()) : '—',
            secondaryValue: block.feesKnown ? walletUnitText() : null,
            alignment: Alignment.centerRight,
            padding: accountCellPadding,
          ),
        ];
      },
      contextMenuItems: (id) {
        final block = blockOf(id);
        if (block == null) {
          return const [];
        }
        return [
          SailMenuItem(
            onSelected: () async {
              await Clipboard.setData(ClipboardData(text: block.hash));
              if (context.mounted) {
                showSailToast(context, 'Block hash copied to clipboard');
              }
            },
            child: SailText.primary12('Copy block hash'),
          ),
        ];
      },
    );
  }
}
