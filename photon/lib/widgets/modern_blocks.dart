import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:photon/pages/tabs/block_explorer_page.dart';
import 'package:photon/routing/router.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart' as pb;

/// The newest blocks of Photon, a search by height, and the ways to its other pages.
class PhotonBlocksView extends StatefulWidget {
  const PhotonBlocksView({super.key});

  @override
  State<PhotonBlocksView> createState() => _PhotonBlocksViewState();
}

class _PhotonBlocksViewState extends State<PhotonBlocksView> {
  final ExplorerModel _model = ExplorerModel();
  final TextEditingController _height = TextEditingController();
  late Future<List<SidechainUTXO>> _coins;
  late Future<PendingWithdrawalBundle?> _bundle;

  PhotonRPC get _rpc => GetIt.I.get<PhotonRPC>();

  @override
  void initState() {
    super.initState();
    _readChain();
  }

  void _readChain() {
    _coins = _rpc.listAllUTXOs()..ignore();
    _bundle = _rpc.getPendingWithdrawalBundle()..ignore();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _model.setShown(TickerMode.valuesOf(context).enabled);
  }

  @override
  void dispose() {
    _model.dispose();
    _height.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(_readChain);
    await _model.refresh();
  }

  Future<void> _open(BuildContext context, {pb.Block? block, int? height}) => ModernColumns.show(
    context,
    phonePage: true,
    (context, close) => PhotonBlockPanel(model: _model, block: block, height: height, close: close),
  );

  /// The blocks of the list: all, or the one that the search names.
  List<(int, pb.Block?)> get _rows {
    final blocks = _model.blocks;
    if (_height.text.isEmpty) {
      return [for (final block in blocks) (block.height, block)];
    }
    final height = int.tryParse(_height.text);
    if (height == null || height < 0 || blocks.isEmpty || height > blocks.first.height) {
      return const [];
    }
    return [(height, blocks.where((block) => block.height == height).firstOrNull)];
  }

  Widget _blockRow(BuildContext context, int height, pb.Block? block) => ModernRow(
    key: ValueKey('block_$height'),
    icon: SailSVGAsset.layers,
    title: formatWithThousandSpacers(height),
    subtitle: block == null || block.blockTime == 0
        ? null
        : formatAgo(DateTime.fromMillisecondsSinceEpoch(block.blockTime.toInt() * 1000), DateTime.now()),
    trailing: block == null
        ? null
        : ModernAmount('${block.txCount}', block.txCount == 1 ? 'transaction' : 'transactions', chevron: true),
    onTap: () => _open(context, block: block, height: height),
  );

  Widget _link<T>({
    required SailSVGAsset icon,
    required String title,
    Future<T>? value,
    required String Function(T? value) subtitle,
    required PageRouteInfo route,
  }) => FutureBuilder<T>(
    future: value,
    builder: (context, read) => ModernRow(
      icon: icon,
      title: title,
      subtitle: read.hasError
          ? '${read.error}'
          : value != null && read.connectionState != ConnectionState.done
          ? 'Loading'
          : subtitle(read.data),
      onTap: () => GetIt.I.get<ChainNavigator>().openTab(route),
    ),
  );

  @override
  Widget build(BuildContext context) => QtPage(
    child: ListenableBuilder(
      listenable: Listenable.merge([_model, _height]),
      builder: (context, _) {
        final rows = _rows;
        final loading = _model.overview == null && _model.readError == null;
        final more = _height.text.isEmpty && _model.blocks.isNotEmpty && !_model.reachedGenesis;
        return ModernToolPage(
          title: 'Block Explorer',
          search: ModernSearch(_height, 'Height'),
          actions: (context) => [ModernRoundButton(icon: SailSVGAsset.refreshCw, tooltip: 'Refresh', onTap: _refresh)],
          children: (context) => [
            ModernListSliver(
              title: 'Blocks',
              error: _model.readError,
              loadingText: loading ? 'Loading the blocks' : null,
              emptyText: _height.text.isEmpty ? 'No blocks' : 'No block at this height',
              itemCount: rows.length + (more ? 1 : 0),
              itemBuilder: (context, i) => i == rows.length
                  ? Align(
                      alignment: Alignment.centerLeft,
                      child: ModernLink('Show More', onTap: _model.loadOlderBlocks),
                    )
                  : _blockRow(context, rows[i].$1, rows[i].$2),
            ),
            ModernCard(
              title: 'Other Actions',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _link(
                    icon: SailSVGAsset.coins,
                    title: 'UTXOs',
                    value: _coins,
                    subtitle: (coins) => '${coins?.length ?? 0} on the chain',
                    route: const MempoolExplorerRoute(),
                  ),
                  _link(
                    icon: SailSVGAsset.arrowUp,
                    title: 'Withdrawals',
                    value: _bundle,
                    subtitle: (bundle) =>
                        bundle == null ? 'No pending bundle' : '${bundle.spendUtxos.length} UTXOs pending',
                    route: const WithdrawalsRoute(),
                  ),
                  _link<void>(
                    icon: SailSVGAsset.iconPen,
                    title: 'Transaction Builder',
                    subtitle: (_) => 'Select UTXOs and outputs',
                    route: const TransactionBuilderRoute(),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// What the node and the explorer know of one block.
class _BlockFacts {
  final pb.Block block;
  final Map<String, dynamic> json;

  const _BlockFacts(this.block, this.json);

  /// Photon nests the header of a block.
  dynamic field(String name) => json[name] ?? (json['header'] as Map<String, dynamic>?)?[name];
}

/// One block, with a way to the blocks beside it.
class PhotonBlockPanel extends StatefulWidget {
  final ExplorerModel model;
  final pb.Block? block;
  final int? height;
  final Future<void> Function() close;

  const PhotonBlockPanel({super.key, required this.model, this.block, this.height, required this.close});

  @override
  State<PhotonBlockPanel> createState() => _PhotonBlockPanelState();
}

class _PhotonBlockPanelState extends State<PhotonBlockPanel> {
  late int _height = widget.block?.height ?? widget.height!;
  _BlockFacts? _facts;
  String? _error;

  int? get _tip => widget.model.blocks.firstOrNull?.height;

  @override
  void initState() {
    super.initState();
    unawaited(_read(_height, hash: widget.block?.hash));
  }

  /// Reads the block of [height], and keeps the block on screen until the new one is here.
  Future<void> _read(int height, {String? hash}) async {
    setState(() => _error = null);
    try {
      final block = (await widget.model.block(hash: hash, height: hash == null ? height : null)).block;
      final json = await GetIt.I.get<PhotonRPC>().getBlock(block.hash);
      if (mounted) {
        setState(() {
          _height = height;
          _facts = _BlockFacts(block, json ?? const {});
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = '$error');
      }
    }
  }

  Widget _hash(String label, String? hash) => hash == null || hash.isEmpty
      ? ModernSumRow(label, '—')
      : ModernSumRow(label, shortId(hash), chevron: false, onTap: () => copyValue(context, label, hash));

  List<Widget> _rows(_BlockFacts facts) {
    final block = facts.block;
    final size = facts.field('body_size') as int? ?? (block.sizeBytes > 0 ? block.sizeBytes.toInt() : null);
    final sizeLimit = facts.field('body_size_limit') as int?;
    final sigops = facts.field('num_sigops');
    final sigopsLimit = facts.field('body_sigops_limit') as int?;
    final accumulator = facts.field('utreexo_accumulator')?.toString();
    String of(String value, String? limit) => limit == null ? value : '$value of $limit';
    return [
      _hash('Hash', block.hash),
      _hash('Merkle Root', facts.field('merkle_root')?.toString() ?? block.merkleRoot),
      _hash('Previous Side Hash', facts.field('prev_side_hash')?.toString() ?? block.prevHash),
      _hash('Previous Main Hash', facts.field('prev_main_hash')?.toString() ?? block.mainchainHash),
      ModernSumRow('Transactions', '${facts.field('num_transactions') ?? block.txCount}'),
      ModernSumRow(
        'Coinbase Value',
        formatCoinbaseValue(facts.field('coinbase_value'), GetIt.I.get<FormatterProvider>()),
      ),
      ModernSumRow('Body Size', of(formatBlockSize(size), sizeLimit == null ? null : formatBlockSize(sizeLimit))),
      ModernSumRow(
        'Sigops',
        of('${sigops ?? '-'}', sigopsLimit == null ? null : formatWithThousandSpacers(sigopsLimit)),
      ),
      if (accumulator != null)
        ModernValueRow(
          'Utreexo Accumulator',
          accumulator,
          onTap: () => copyValue(context, 'Utreexo Accumulator', accumulator),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.model, GetIt.I.get<FormatterProvider>()]),
    builder: (context, _) {
      final facts = _facts;
      final tip = _tip;
      return ModernPanel(
        title: 'Block ${formatWithThousandSpacers(_height)}',
        close: widget.close,
        menuItems: tip == null || _height >= tip
            ? null
            : () => [
                SailMenuItem(onSelected: () => _read(_height + 1), child: SailText.primary12('Next Block')),
                SailMenuItem(onSelected: () => _read(tip), child: SailText.primary12('Latest Block')),
              ],
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error case final error?) ModernFormError(error),
            ModernTaskButton(
              'Previous Block',
              secondary: true,
              onPressed: facts == null || facts.block.prevHash.isEmpty || _height == 0
                  ? null
                  : () => _read(_height - 1, hash: facts.block.prevHash),
            ),
          ],
        ),
        children: facts != null
            ? _rows(facts)
            : [if (_error == null) const ModernSkeletonRows(description: 'Loading the block', count: 4)],
      );
    },
  );
}
