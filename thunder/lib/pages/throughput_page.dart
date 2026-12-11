import 'dart:async';
import 'dart:math';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The Throughput sub-tab shown, kept across visits.
final throughputView = ValueNotifier<int>(0);

/// Thunder's capacity, one sub-tab each: block size, validation speed, UTreeXO and fraud proofs.
@RoutePage()
class ThroughputPage extends StatelessWidget {
  const ThroughputPage({super.key});

  static const labels = ['Block Size', 'Validation Speed', 'UTreeXO', 'Fraud Proofs'];

  @override
  Widget build(BuildContext context) {
    return QtPage(
      child: ViewModelBuilder<ThroughputViewModel>.reactive(
        viewModelBuilder: () => ThroughputViewModel(),
        builder: (context, model, _) => ValueListenableBuilder<int>(
          valueListenable: throughputView,
          builder: (context, view, _) => InlineTabBar(
            selectedIndex: view,
            onTabChanged: (index) => throughputView.value = index,
            tabs: [
              SingleTabItem(
                label: labels[0],
                child: _BlockSizeTab(height: model.height),
              ),
              SingleTabItem(
                label: labels[1],
                child: _ValidationTab(height: model.height),
              ),
              SingleTabItem(
                label: labels[2],
                child: _UtreexoTab(height: model.height, roots: model.roots, failure: model.failure),
              ),
              SingleTabItem(label: labels[3], child: const _FraudProofTab()),
            ],
          ),
        ),
      ),
    );
  }
}

/// Blocks in one step of the limit schedule: about a month at 10 minutes a block.
const thunderBlocksPerStep = 6 * 24 * 30;

/// Steps the limit grows for, ten years.
const thunderGrowthSteps = 120;

const _startLimit = 8 * 1024 * 1024;

/// Thunder's block body size limit in bytes at [height], as the node computes it.
int thunderBodySizeLimit(int height) {
  final step = height ~/ thunderBlocksPerStep;
  if (step >= thunderGrowthSteps) return _startLimit * 111;
  return (_startLimit * pow(1.04, step)).floor();
}

/// The first height of the step after the one [height] is in, null once the limit stops growing.
int? nextLimitStep(int height) {
  final step = height ~/ thunderBlocksPerStep;
  return step >= thunderGrowthSteps ? null : (step + 1) * thunderBlocksPerStep;
}

/// The first height of year [years] of the schedule.
int yearHeight(int years) => years * 12 * thunderBlocksPerStep;

/// Bytes of the smallest Thunder transaction, from the 2025 benchmark.
const minimalTxBytes = 138;

/// Seconds between blocks.
const blockIntervalSeconds = 600;

/// Measured seconds to verify one 960 MB block: 10 blocks in 303.5 s, 2025 benchmark.
const measuredSecondsPer960MB = 30.35;

/// Transactions per second that blocks of [bytes] carry, at the smallest transaction size.
double txPerSecond(int bytes) => bytes / minimalTxBytes / blockIntervalSeconds;

/// Projected seconds to verify a full block of [bytes], scaled from the benchmark.
double projectedSeconds(int bytes) => bytes / 960e6 * measuredSecondsPer960MB;

/// Megabits per second to download blocks of [bytes].
double megabitsPerSecond(int bytes) => bytes * 8 / blockIntervalSeconds / 1e6;

/// [bytes] in MiB, with two decimals below 100.
String formatMiB(int bytes) {
  final mib = bytes / (1024 * 1024);
  return '${mib < 100 ? mib.toStringAsFixed(2) : mib.toStringAsFixed(0)} MiB';
}

String _count(num n) => n.round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

String _seconds(double s) => s < 10 ? '${s.toStringAsFixed(2)} s' : '${s.toStringAsFixed(1)} s';

/// The years the schedule tables show.
const _years = [0, 1, 2, 3, 5, 7, 10];

class _BlockSizeTab extends StatelessWidget {
  final int? height;

  const _BlockSizeTab({required this.height});

  @override
  Widget build(BuildContext context) {
    final h = height;
    final next = h == null ? null : nextLimitStep(h);
    return _Tab(
      facts: SailCard(
        title: 'Now',
        child: SailColumn(
          spacing: SailStyleValues.padding08,
          children: [
            _Row('Limit now', h == null ? '—' : '${formatMiB(thunderBodySizeLimit(h))} at block ${_count(h)}'),
            _Row(
              'Next step',
              h == null
                  ? '—'
                  : next == null
                  ? 'None, the limit is final'
                  : '${formatMiB(thunderBodySizeLimit(next))} at block ${_count(next)} (in ${_count(next - h)} blocks)',
            ),
            _Row(
              'Capacity now',
              h == null ? '—' : '${_count(txPerSecond(thunderBodySizeLimit(h)))} tx/s',
            ),
            const _Row('Bitcoin layer 1', 'about 1 to 4 MB, fixed'),
          ],
        ),
      ),
      table: _Schedule(
        title: 'Schedule',
        columns: const ['Year', 'From block', 'Limit', 'Capacity'],
        rows: [
          for (final y in _years)
            [
              '$y',
              _count(yearHeight(y)),
              formatMiB(thunderBodySizeLimit(yearHeight(y))),
              '${_count(txPerSecond(thunderBodySizeLimit(yearHeight(y))))} tx/s',
            ],
        ],
      ),
      how:
          'The limit starts at 8 MiB and grows 4% every ${_count(thunderBlocksPerStep)} blocks (about a month) for '
          'ten years, then stays at 888 MiB. Capacity assumes $minimalTxBytes-byte transactions and one block every '
          '10 minutes.',
      helps:
          'Layer 1 keeps small blocks, so anyone can check it on a laptop. Thunder carries the bulk of payments beside '
          'it, pegged to the same BTC, and its limit grows as hardware gets cheaper instead of in one jump. When fees '
          'rise, another Thunder chain can be added; with 13 chains of 960 MB blocks the 2025 benchmark projects about '
          '150,000 tx/s.',
      sources: const [_Link('Sidechains for Scaling: Thunder Network', 'https://www.truthcoin.info/blog/thunder/')],
    );
  }
}

class _ValidationTab extends StatelessWidget {
  final int? height;

  const _ValidationTab({required this.height});

  @override
  Widget build(BuildContext context) {
    final h = height;
    return _Tab(
      facts: SailCard(
        title: 'Measured',
        child: SailColumn(
          spacing: SailStyleValues.padding08,
          children: [
            const _Row('Benchmark', '10 blocks of 960 MB in 303.5 s, about 30 s a block'),
            const _Row('Machine', '16 cores, 64 GB RAM'),
            const _Row('Contest start', '5 blocks of 160 MB in 60.3 s'),
            _Row(
              'Full block now',
              h == null
                  ? '—'
                  : '${_seconds(projectedSeconds(thunderBodySizeLimit(h)))} (${formatMiB(thunderBodySizeLimit(h))})',
            ),
          ],
        ),
      ),
      table: _Schedule(
        title: 'Projected for a full block',
        columns: const ['Year', 'Limit', 'Validation', 'Share of 600 s', 'Download'],
        rows: [
          for (final y in _years)
            () {
              final bytes = thunderBodySizeLimit(yearHeight(y));
              final s = projectedSeconds(bytes);
              return [
                '$y',
                formatMiB(bytes),
                _seconds(s),
                '${(s / blockIntervalSeconds * 100).toStringAsFixed(1)}%',
                '${megabitsPerSecond(bytes).toStringAsFixed(1)} Mbit/s',
              ];
            }(),
        ],
      ),
      how:
          'The numbers come from the 2025 thunder-rust performance contest. Entrants cut allocations and moved work '
          'onto parallel cores, and the last winner ran on a GPU. Projections scale the measured time to the block '
          'size.',
      helps:
          'A node has 600 seconds to check each block. Even at the final 888 MiB limit, the measured speed uses about a '
          'twentieth of that, so blocks can grow without nodes falling behind. Faster validation means bigger blocks '
          'on the same hardware.',
      sources: const [_Link('The Thunder performance contest', 'https://drivechain.info/blog/perf-contest/')],
    );
  }
}

class _UtreexoTab extends StatelessWidget {
  final int? height;
  final int? roots;
  final String? failure;

  const _UtreexoTab({required this.height, required this.roots, required this.failure});

  @override
  Widget build(BuildContext context) {
    return _Tab(
      facts: SailCard(
        title: 'Now',
        error: failure,
        child: SailColumn(
          spacing: SailStyleValues.padding08,
          children: [
            const _Row('Status', 'In every Thunder block'),
            _Row(
              'Roots in the tip header',
              roots == 0
                  ? '0, no coins on the chain yet'
                  : roots != null
                  ? '$roots (${_count(roots! * 32)} bytes)'
                  : height == 0
                  ? 'No blocks yet'
                  : '—',
            ),
            const _Row('Each transaction carries', 'a proof that its inputs are unspent'),
          ],
        ),
      ),
      how:
          'Each block header commits to the roots of a UTreeXO accumulator: a forest of Merkle trees over every unspent '
          'coin. A transaction carries a proof that its inputs are leaves of that forest, and a node checks the proof '
          'against a few 32-byte roots instead of looking the coins up in a database.',
      helps:
          'The roots stay tiny however many coins exist, so the state a node needs does not grow with every user. '
          'Checks need no disk lookups, so they run in parallel across cores. And a block that spends a coin that does '
          'not exist can be shown with one short proof against the roots, which is what fraud proofs need.',
      sources: const [_Link('Sidechains for Scaling: Thunder Network', 'https://www.truthcoin.info/blog/thunder/')],
    );
  }
}

class _FraudProofTab extends StatelessWidget {
  const _FraudProofTab();

  @override
  Widget build(BuildContext context) {
    return _Tab(
      facts: const SailCard(
        title: 'In every Thunder block',
        child: SailColumn(
          spacing: SailStyleValues.padding08,
          children: [
            _Row('Block Merkle root', 'each node commits to the total fees and total size below it'),
            _Row('Transaction leaf', 'its fee, its size, and its own tree of inputs and outputs'),
            _Row('Output tree', 'each node commits to the total value and size below it'),
            _Row('Header', 'the UTreeXO roots of the coins after the block'),
            _Row('Not built yet', 'proof messages, and light nodes that act on them'),
          ],
        ),
      ),
      table: const _Schedule(
        title: 'What one short proof can show',
        columns: ['Flaw', 'The proof'],
        rows: [
          ['A block over the size limit', 'the size total in the Merkle root'],
          ['A coinbase that pays more than the fees', 'the fee total in the Merkle root'],
          ['A total that lies', 'one node, its two children and the branch to the root'],
          ['A transaction that pays out more than it spends', 'its leaf, output total and input proofs'],
          ['A spend of a coin that does not exist', 'its input proof against the UTreeXO roots'],
        ],
      ),
      how:
          'Bitcoin\'s Merkle root commits to transactions only, so proving a block too big or a coinbase too greedy '
          'takes the whole block. Thunder\'s Merkle tree is a sum tree: every node also adds up the fees and sizes '
          'beneath it. Any full node that finds a bad block can prove it in a few kilobytes.',
      helps:
          'With big blocks, most users run light nodes that download headers only. A light node that hears no proof '
          'is safe as long as one honest full node is watching, so it gets close to full-node security without '
          'downloading 888 MiB every 10 minutes.',
      sources: const [_Link('Meditations on Fraud Proofs', 'https://www.truthcoin.info/blog/fraud-proofs/')],
      stacked: true,
    );
  }
}

/// One sub-tab: the facts, an optional table, how it works, how it helps scaling, and the sources.
class _Tab extends StatelessWidget {
  final Widget facts;
  final Widget? table;
  final String how;
  final String helps;
  final List<Widget> sources;

  /// True puts [table] under [facts] instead of beside it.
  final bool stacked;

  const _Tab({
    required this.facts,
    this.table,
    required this.how,
    required this.helps,
    required this.sources,
    this.stacked = false,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        children: [
          if (stacked) ...[
            facts,
            ?table,
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: facts),
                if (table != null) ...[
                  const SizedBox(width: SailStyleValues.padding12),
                  Expanded(child: table!),
                ],
              ],
            ),
          SailCard(title: 'How it works', child: SailText.secondary13(how)),
          SailCard(title: 'How this helps scaling', child: SailText.secondary13(helps)),
          SailCard(
            title: 'Read more',
            child: SailColumn(spacing: SailStyleValues.padding08, children: sources),
          ),
        ],
      ),
    );
  }
}

/// A small titled table of text.
class _Schedule extends StatelessWidget {
  final String title;
  final List<String> columns;
  final List<List<String>> rows;

  const _Schedule({required this.title, required this.columns, required this.rows});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    Widget cell(String text, {bool head = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 4),
      child: head ? SailText.secondary12(text) : SailText.primary13(text, maxLines: 4),
    );
    return SailCard(
      title: title,
      child: Table(
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        border: TableBorder(horizontalInside: BorderSide(color: theme.colors.divider)),
        children: [
          TableRow(children: [for (final c in columns) cell(c, head: true)]),
          for (final r in rows) TableRow(children: [for (final c in r) cell(c)]),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final String label;
  final String value;

  const _Row(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 210, child: SailText.secondary13(label)),
        Expanded(child: SailText.primary13(value, maxLines: 4)),
      ],
    );
  }
}

class _Link extends StatelessWidget {
  final String label;
  final String url;

  const _Link(this.label, this.url);

  @override
  Widget build(BuildContext context) {
    final tone = SailTheme.of(context).colors.info;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => unawaited(openUrl(Uri.parse(url))),
        child: SailRow(
          spacing: SailStyleValues.padding08,
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            SailText.primary13(label, color: tone),
            SailSVG.icon(SailSVGAsset.externalLink, color: tone, width: 12, height: 12),
          ],
        ),
      ),
    );
  }
}

class ThroughputViewModel extends BaseViewModel {
  ThroughputViewModel() {
    unawaited(refresh());
    _timer = Timer.periodic(const Duration(seconds: 10), (_) => unawaited(refresh()));
  }

  ThunderRPC get _rpc => GetIt.I.get<ThunderRPC>();
  late final Timer _timer;
  bool _disposed = false;

  int? height;
  int? roots;
  String? failure;

  Future<void> refresh() async {
    try {
      final count = await _rpc.getBlockCount();
      final tip = await _rpc.getBestSidechainBlockHash();
      final block = tip == null ? null : await _rpc.getBlock(tip);
      final header = block?['header'];
      final list = header is Map ? header['roots'] : null;
      height = count;
      roots = list is List ? list.length : null;
      failure = null;
    } catch (e) {
      failure = 'Could not read the Thunder node: $e';
    }
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer.cancel();
    super.dispose();
  }
}
