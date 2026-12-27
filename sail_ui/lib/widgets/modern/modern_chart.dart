import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// One bar of [ModernBars]. [tip] shows under the pointer.
class ModernBar {
  final double value;
  final String tip;

  const ModernBar(this.value, this.tip);
}

/// [items] in at most [count] groups of about the same size, in order.
List<List<T>> barGroups<T>(List<T> items, {int count = 16}) {
  final groups = min(count, items.length);
  return [
    for (var i = 0; i < groups; i++) items.sublist(i * items.length ~/ groups, (i + 1) * items.length ~/ groups),
  ];
}

/// Bars from the oldest to the newest value. The newest one is orange.
class ModernBars extends StatelessWidget {
  final List<ModernBar> bars;
  final double height;

  /// Texts under the bars, from the first to the last bar.
  final List<String> labels;

  const ModernBars({super.key, required this.bars, this.height = 96, this.labels = const []});

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final most = bars.fold(0.0, (most, bar) => max(most, bar.value));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 6,
            children: [
              for (final (i, bar) in bars.indexed)
                Expanded(
                  child: SailTooltip(
                    message: bar.tip,
                    child: Container(
                      height: most == 0 ? 2 : max(2, height * bar.value / most),
                      decoration: BoxDecoration(
                        color: i == bars.length - 1 ? colors.orange : colors.border,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (labels.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [for (final label in labels) ModernText(label, size: 12, color: colors.textSecondary)],
            ),
          ),
      ],
    );
  }
}
