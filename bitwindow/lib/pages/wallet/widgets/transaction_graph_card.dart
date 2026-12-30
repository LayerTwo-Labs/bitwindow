import 'dart:math';

import 'package:bitwindow/widgets/tx_flow_diagram.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

/// One coin or output in the transaction graph. [address] is empty for the
/// fee, and for change whose address the wallet picks at send time.
class GraphLine {
  final int sats;
  final String address;
  final FlowKind kind;

  const GraphLine({required this.sats, required this.address, required this.kind});
}

const double graphLabelRowHeight = 22;
const double _narrowRowHeight = 62;
const double _minPlotHeight = 220;

/// The top of each label row, so that each row sits at its band center
/// and no two rows overlap. Rows that do not fit move up from the bottom.
List<double> graphLabelTops(List<double> centers, double rowHeight, double height) {
  final tops = <double>[];
  for (final center in centers) {
    final wanted = max(center - rowHeight / 2, 0.0);
    tops.add(tops.isEmpty ? wanted : max(wanted, tops.last + rowHeight));
  }
  var limit = height - rowHeight;
  for (var i = tops.length - 1; i >= 0; i--) {
    tops[i] = max(min(tops[i], limit), 0.0);
    limit = tops[i] - rowHeight;
  }
  return tops;
}

/// [address] in the form shown, cut to its first 9 and last 4 characters.
String shortGraphAddress(String address) {
  final shown = displayAddress(address);
  if (shown.length <= 14) {
    return shown;
  }
  return '${shown.substring(0, 9)}…${shown.substring(shown.length - 4)}';
}

/// The coins a send spends, its outputs and its fee, as a sankey with a
/// label at each band.
class TransactionGraphCard extends StatelessWidget {
  final List<GraphLine> spends;
  final List<GraphLine> creates;
  final String walletName;

  /// True when each recipient has an address and an amount.
  final bool hasSend;

  /// True for a first BIP47 payment, which selects its coins when it sends.
  final bool coinsAtSend;

  /// The unit of each amount.
  final BitcoinUnit unit;

  const TransactionGraphCard({
    super.key,
    required this.spends,
    required this.creates,
    required this.walletName,
    required this.hasSend,
    this.coinsAtSend = false,
    required this.unit,
  });

  @override
  Widget build(BuildContext context) => SailCard(
    title: 'Transaction Graph',
    child: TransactionGraph(
      spends: spends,
      creates: creates,
      walletName: walletName,
      hasSend: hasSend,
      coinsAtSend: coinsAtSend,
      unit: unit,
    ),
  );
}

/// The graph of [TransactionGraphCard] with no card, or why it does not show yet.
class TransactionGraph extends StatelessWidget {
  final List<GraphLine> spends;
  final List<GraphLine> creates;
  final String walletName;
  final bool hasSend;
  final bool coinsAtSend;
  final BitcoinUnit unit;

  /// True to put the parts of each label under each other.
  final bool narrow;

  const TransactionGraph({
    super.key,
    required this.spends,
    required this.creates,
    required this.walletName,
    required this.hasSend,
    this.coinsAtSend = false,
    required this.unit,
    this.narrow = false,
  });

  @override
  Widget build(BuildContext context) => spends.isEmpty || creates.isEmpty
      ? SailText.secondary13(switch ((hasSend, coinsAtSend)) {
          (false, _) => 'Enter an address and an amount to see the graph.',
          (true, true) =>
            'A first BIP47 payment selects its coins when it sends. The graph cannot show them before the send.',
          (true, false) => 'The graph shows when the fee is known.',
        })
      : _GraphBody(spends: spends, creates: creates, walletName: walletName, unit: unit, narrow: narrow);
}

class _GraphBody extends StatelessWidget {
  final List<GraphLine> spends;
  final List<GraphLine> creates;
  final String walletName;
  final BitcoinUnit unit;
  final bool narrow;

  const _GraphBody({
    required this.spends,
    required this.creates,
    required this.walletName,
    required this.unit,
    required this.narrow,
  });

  @override
  Widget build(BuildContext context) {
    String fmt(int sats) => formatBitcoinWithUnit(satoshiToBTC(sats), unit);
    final rows = max(spends.length, creates.length);
    final rowHeight = narrow ? _narrowRowHeight : graphLabelRowHeight;
    final plotHeight = max(_minPlotHeight, rows * (rowHeight + 6));
    final (labels, plot) = narrow ? (4, 3) : (3, 3);
    const outputLabels = 4;
    final spendsTotal = spends.fold<int>(0, (sum, l) => sum + l.sats);
    final outputs = creates.where((l) => l.kind != FlowKind.fee).length;
    final hasFee = creates.any((l) => l.kind == FlowKind.fee);
    final createSlots = [for (final l in creates) FlowSlot(sats: l.sats, kind: l.kind)];
    final createCenters = _labelCenters(createSlots, rowHeight, plotHeight);
    final createsMoved = _labelCenters(createSlots, 0, plotHeight).indexed.any(
      (band) => (band.$2 - createCenters[band.$1]).abs() > 0.5,
    );

    return SailColumn(
      spacing: SailStyleValues.padding12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              flex: labels,
              child: SailText.secondary12(
                'Spends · ${spends.length} ${spends.length == 1 ? 'coin' : 'coins'} · ${fmt(spendsTotal)}',
                bold: true,
              ),
            ),
            if (narrow) const SizedBox(width: SailStyleValues.padding08),
            Spacer(flex: plot),
            const SizedBox(width: SailStyleValues.padding16),
            Expanded(
              flex: outputLabels,
              child: SailText.secondary12(
                'Creates · $outputs ${outputs == 1 ? 'output' : 'outputs'}${hasFee ? ' +\u00A0fee' : ''}',
                bold: true,
              ),
            ),
          ],
        ),
        SizedBox(
          height: plotHeight,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: labels,
                child: _LabelStack(
                  lines: spends,
                  height: plotHeight,
                  rowHeight: rowHeight,
                  row: (l) => _SpendLabel(line: l, amount: fmt(l.sats), narrow: narrow),
                ),
              ),
              if (narrow) const SizedBox(width: SailStyleValues.padding08),
              Expanded(
                flex: plot,
                child: TxFlowPlot(
                  inputs: [for (final l in spends) FlowSlot(sats: l.sats, kind: l.kind)],
                  outputs: createSlots,
                  // A label that moved off its band takes the end of its band with it.
                  outputCenters: createsMoved ? createCenters : null,
                  maxCap: rowHeight - SankeyPainter.gap,
                ),
              ),
              const SizedBox(width: SailStyleValues.padding16),
              Expanded(
                flex: outputLabels,
                child: _LabelStack(
                  lines: creates,
                  height: plotHeight,
                  rowHeight: rowHeight,
                  row: (l) => _CreateLabel(line: l, amount: fmt(l.sats), walletName: walletName, narrow: narrow),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The center of the label row of each band of [slots], [rowHeight] tall, in a plot of [height].
List<double> _labelCenters(List<FlowSlot> slots, double rowHeight, double height) {
  final bands = flowBandLayout(slots, height);
  final tops = graphLabelTops([for (final b in bands) b.top + b.height / 2], rowHeight, height);
  return [for (final top in tops) top + rowHeight / 2];
}

/// One label row at the center of each band of [lines].
class _LabelStack extends StatelessWidget {
  final List<GraphLine> lines;
  final double height;
  final double rowHeight;
  final Widget Function(GraphLine) row;

  const _LabelStack({required this.lines, required this.height, required this.rowHeight, required this.row});

  @override
  Widget build(BuildContext context) {
    final centers = _labelCenters([for (final l in lines) FlowSlot(sats: l.sats, kind: l.kind)], rowHeight, height);
    return Stack(
      children: [
        for (var i = 0; i < lines.length; i++)
          Positioned(
            top: centers[i] - rowHeight / 2,
            left: 0,
            right: 0,
            height: rowHeight,
            child: Align(alignment: Alignment.centerLeft, child: row(lines[i])),
          ),
      ],
    );
  }
}

/// The parts of one label, side by side or [narrow].
class _GraphLabel extends StatelessWidget {
  final bool narrow;
  final List<Widget> children;

  const _GraphLabel({required this.narrow, required this.children});

  @override
  Widget build(BuildContext context) => narrow
      ? FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: children,
          ),
        )
      : SailRow(
          spacing: SailStyleValues.padding12,
          children: [
            children.first,
            Flexible(child: children[1]),
            ...children.skip(2),
          ],
        );
}

class _SpendLabel extends StatelessWidget {
  final GraphLine line;
  final String amount;
  final bool narrow;

  const _SpendLabel({required this.line, required this.amount, required this.narrow});

  @override
  Widget build(BuildContext context) {
    return _GraphLabel(
      narrow: narrow,
      children: [
        SailText.primary13(amount, monospace: true),
        SailText.secondary13(shortGraphAddress(line.address), monospace: true),
      ],
    );
  }
}

class _CreateLabel extends StatelessWidget {
  final GraphLine line;
  final String amount;
  final String walletName;
  final bool narrow;

  const _CreateLabel({required this.line, required this.amount, required this.walletName, required this.narrow});

  @override
  Widget build(BuildContext context) {
    final theme = context.sailTheme;
    if (line.kind == FlowKind.fee) {
      return _GraphLabel(
        narrow: narrow,
        children: [
          SailText.secondary13(amount, monospace: true),
          SailText.secondary13('fee, paid to the miner', color: theme.colors.textTertiary),
        ],
      );
    }
    final isChange = line.kind == FlowKind.change;
    final where = line.address.isEmpty ? 'back to $walletName' : shortGraphAddress(line.address);
    return _GraphLabel(
      narrow: narrow,
      children: [
        SailText.primary13(amount, monospace: true),
        SailText.secondary13(where, monospace: true),
        FlowChip(
          label: isChange ? 'Change' : 'Payment',
          color: isChange ? theme.colors.success : theme.colors.orange,
        ),
      ],
    );
  }
}
