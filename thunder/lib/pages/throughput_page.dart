import 'dart:async';
import 'dart:math';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:thunder/widgets/modern_throughput.dart';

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
          builder: (context, view, _) {
            final topics = throughputTopics(model);
            if (!SailTheme.of(context).isClassic) {
              return ThroughputView(topic: topics[view]);
            }
            return InlineTabBar(
              selectedIndex: view,
              onTabChanged: (index) => throughputView.value = index,
              tabs: [
                for (final (i, topic) in topics.indexed)
                  SingleTabItem(
                    label: labels[i],
                    child: _Tab(topic, stacked: i == labels.length - 1),
                  ),
              ],
            );
          },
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

/// One row of a schedule in the Modern look: a title over a detail, and a value over its detail.
typedef ThroughputStep = ({String title, String detail, String value, String valueDetail});

/// What one sub-tab says: its facts, a table, how it works, how it helps scaling, and a source.
class ThroughputTopic {
  final String factsTitle;
  final List<(String label, String value)> facts;
  final String? failure;
  final String tableTitle;
  final List<String> columns;
  final List<List<String>> table;

  /// The rows of [table] in the Modern look.
  final List<ThroughputStep> steps;
  final String how;
  final String helps;
  final (String label, String url) source;

  const ThroughputTopic({
    required this.factsTitle,
    required this.facts,
    this.failure,
    this.tableTitle = '',
    this.columns = const [],
    this.table = const [],
    this.steps = const [],
    required this.how,
    required this.helps,
    required this.source,
  });
}

const _thunderSource = ('Sidechains for Scaling: Thunder Network', 'https://www.truthcoin.info/blog/thunder/');

ThroughputTopic _blockSizeTopic(int? h) {
  final next = h == null ? null : nextLimitStep(h);
  final years = [
    for (final y in _years)
      (
        year: y,
        from: _count(yearHeight(y)),
        limit: formatMiB(thunderBodySizeLimit(yearHeight(y))),
        capacity: '${_count(txPerSecond(thunderBodySizeLimit(yearHeight(y))))} tx/s',
      ),
  ];
  return ThroughputTopic(
    factsTitle: 'Now',
    facts: [
      ('Limit Now', h == null ? '—' : '${formatMiB(thunderBodySizeLimit(h))} at block ${_count(h)}'),
      (
        'Next Step',
        h == null
            ? '—'
            : next == null
            ? 'None, the limit is final'
            : '${formatMiB(thunderBodySizeLimit(next))} at block ${_count(next)} (in ${_count(next - h)} blocks)',
      ),
      ('Capacity Now', h == null ? '—' : '${_count(txPerSecond(thunderBodySizeLimit(h)))} tx/s'),
      const ('Bitcoin Layer 1', 'About 1 to 4 MB, fixed'),
    ],
    tableTitle: 'Schedule',
    columns: const ['Year', 'From Block', 'Limit', 'Capacity'],
    table: [
      for (final y in years) ['${y.year}', y.from, y.limit, y.capacity],
    ],
    steps: [
      for (final y in years)
        (title: 'Year ${y.year}', detail: 'From block ${y.from}', value: y.limit, valueDetail: y.capacity),
    ],
    how:
        'The limit starts at 8 MiB and grows 4% every ${_count(thunderBlocksPerStep)} blocks (about a month) for '
        'ten years, then stays at 888 MiB. Capacity assumes $minimalTxBytes-byte transactions and one block every '
        '10 minutes.',
    helps:
        'Layer 1 keeps small blocks, so anyone can check it on a laptop. Thunder carries the bulk of payments beside '
        'it, pegged to the same BTC, and its limit grows as hardware gets cheaper instead of in one jump. When fees '
        'rise, another Thunder chain can be added; with 13 chains of 960 MB blocks the 2025 benchmark projects about '
        '150,000 tx/s.',
    source: _thunderSource,
  );
}

ThroughputTopic _validationTopic(int? h) {
  final years = [
    for (final y in _years)
      () {
        final bytes = thunderBodySizeLimit(yearHeight(y));
        final s = projectedSeconds(bytes);
        return (
          year: y,
          limit: formatMiB(bytes),
          time: _seconds(s),
          share: '${(s / blockIntervalSeconds * 100).toStringAsFixed(1)}%',
          download: '${megabitsPerSecond(bytes).toStringAsFixed(1)} Mbit/s',
        );
      }(),
  ];
  return ThroughputTopic(
    factsTitle: 'Measured',
    facts: [
      const ('Benchmark', '10 blocks of 960 MB in 303.5 s, about 30 s a block'),
      const ('Machine', '16 cores, 64 GB RAM'),
      const ('Contest Start', '5 blocks of 160 MB in 60.3 s'),
      (
        'Full Block Now',
        h == null
            ? '—'
            : '${_seconds(projectedSeconds(thunderBodySizeLimit(h)))} (${formatMiB(thunderBodySizeLimit(h))})',
      ),
    ],
    tableTitle: 'Projected for a Full Block',
    columns: const ['Year', 'Limit', 'Validation', 'Share of 600 s', 'Download'],
    table: [
      for (final y in years) ['${y.year}', y.limit, y.time, y.share, y.download],
    ],
    steps: [
      for (final y in years)
        (
          title: 'Year ${y.year}',
          detail: '${y.limit} · ${y.download}',
          value: y.time,
          valueDetail: '${y.share} of 600 s',
        ),
    ],
    how:
        'The numbers come from the 2025 thunder-rust performance contest. Entrants cut allocations and moved work '
        'onto parallel cores, and the last winner ran on a GPU. Projections scale the measured time to the block '
        'size.',
    helps:
        'A node has 600 seconds to check each block. Even at the final 888 MiB limit, the measured speed uses about a '
        'twentieth of that, so blocks can grow without nodes falling behind. Faster validation means bigger blocks '
        'on the same hardware.',
    source: const ('The Thunder Performance Contest', 'https://drivechain.info/blog/perf-contest/'),
  );
}

ThroughputTopic _utreexoTopic(int? height, int? roots, String? failure) => ThroughputTopic(
  factsTitle: 'Now',
  failure: failure,
  facts: [
    const ('Status', 'In every Thunder block'),
    (
      'Roots in the Tip Header',
      roots == 0
          ? '0, no coins on the chain yet'
          : roots != null
          ? '$roots (${_count(roots * 32)} bytes)'
          : height == 0
          ? 'No blocks yet'
          : '—',
    ),
    const ('Each Transaction Carries', 'A proof that its inputs are unspent'),
  ],
  how:
      'Each block header commits to the roots of a UTreeXO accumulator: a forest of Merkle trees over every unspent '
      'coin. A transaction carries a proof that its inputs are leaves of that forest, and a node checks the proof '
      'against a few 32-byte roots instead of looking the coins up in a database.',
  helps:
      'The roots stay tiny however many coins exist, so the state a node needs does not grow with every user. '
      'Checks need no disk lookups, so they run in parallel across cores. And a block that spends a coin that does '
      'not exist can be shown with one short proof against the roots, which is what fraud proofs need.',
  source: _thunderSource,
);

const _flaws = [
  ('A Block Over the Size Limit', 'The size total in the Merkle root'),
  ('A Coinbase That Pays More Than the Fees', 'The fee total in the Merkle root'),
  ('A Total That Lies', 'One node, its two children and the branch to the root'),
  ('A Transaction That Pays Out More Than It Spends', 'Its leaf, output total and input proofs'),
  ('A Spend of a Coin That Does Not Exist', 'Its input proof against the UTreeXO roots'),
];

final _fraudProofTopic = ThroughputTopic(
  factsTitle: 'In Every Thunder Block',
  facts: const [
    ('Block Merkle Root', 'Each node commits to the total fees and total size below it'),
    ('Transaction Leaf', 'Its fee, its size, and its own tree of inputs and outputs'),
    ('Output Tree', 'Each node commits to the total value and size below it'),
    ('Header', 'The UTreeXO roots of the coins after the block'),
    ('Not Built Yet', 'Proof messages, and light nodes that act on them'),
  ],
  tableTitle: 'What One Short Proof Can Show',
  columns: const ['Flaw', 'The Proof'],
  table: [
    for (final (flaw, proof) in _flaws) [flaw, proof],
  ],
  steps: [for (final (flaw, proof) in _flaws) (title: flaw, detail: proof, value: '', valueDetail: '')],
  how:
      'Bitcoin\'s Merkle root commits to transactions only, so proving a block too big or a coinbase too greedy '
      'takes the whole block. Thunder\'s Merkle tree is a sum tree: every node also adds up the fees and sizes '
      'beneath it. Any full node that finds a bad block can prove it in a few kilobytes.',
  helps:
      'With big blocks, most users run light nodes that download headers only. A light node that hears no proof '
      'is safe as long as one honest full node is watching, so it gets close to full-node security without '
      'downloading 888 MiB every 10 minutes.',
  source: const ('Meditations on Fraud Proofs', 'https://www.truthcoin.info/blog/fraud-proofs/'),
);

/// The topic of each sub-tab of [ThroughputPage.labels].
List<ThroughputTopic> throughputTopics(ThroughputViewModel model) => [
  _blockSizeTopic(model.height),
  _validationTopic(model.height),
  _utreexoTopic(model.height, model.roots, model.failure),
  _fraudProofTopic,
];

/// One sub-tab of the Classic look.
class _Tab extends StatelessWidget {
  final ThroughputTopic topic;

  /// True puts the table under the facts instead of beside them.
  final bool stacked;

  const _Tab(this.topic, {this.stacked = false});

  @override
  Widget build(BuildContext context) {
    final facts = SailCard(
      title: topic.factsTitle,
      error: topic.failure,
      child: SailColumn(
        spacing: SailStyleValues.padding08,
        children: [for (final (label, value) in topic.facts) _Row(label, value)],
      ),
    );
    final table = topic.table.isEmpty
        ? null
        : _Schedule(title: topic.tableTitle, columns: topic.columns, rows: topic.table);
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
                  Expanded(child: table),
                ],
              ],
            ),
          SailCard(title: 'How It Works', child: SailText.secondary13(topic.how)),
          SailCard(title: 'How This Helps Scaling', child: SailText.secondary13(topic.helps)),
          SailCard(
            title: 'Read More',
            child: SailColumn(
              spacing: SailStyleValues.padding08,
              children: [_Link(topic.source.$1, topic.source.$2)],
            ),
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
