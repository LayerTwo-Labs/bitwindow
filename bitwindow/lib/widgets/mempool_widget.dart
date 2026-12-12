import 'dart:math';

import 'package:bitwindow/providers/mempool_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

class MempoolWidget extends StatelessWidget {
  const MempoolWidget({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = GetIt.I.get<MempoolProvider>();
    return ListenableBuilder(
      listenable: Listenable.merge([provider, GetIt.I.get<FormatterProvider>()]),
      builder: (context, child) {
        final stats = provider.stats;
        // The mempool error above already covers a failed estimate read.
        final estimatesError = provider.statsError == null ? provider.estimatesError : null;

        return SailCard(
          title: 'Mempool',
          error: provider.statsError == null ? null : 'Could not read the mempool: ${provider.statsError}',
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Use column layout for narrow widgets, row for wide
              final isWide = constraints.maxWidth > 600;

              return SailColumn(
                spacing: SailStyleValues.padding16,
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  MempoolStatsRow(stats: stats),
                  if (isWide)
                    SizedBox(
                      height: 200,
                      child: SailRow(
                        spacing: SailStyleValues.padding16,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 2,
                            child: FeeDistributionChart(buckets: stats?.feeBuckets),
                          ),
                          Expanded(
                            child: FeeEstimatesPanel(estimates: stats?.feeEstimates, error: estimatesError),
                          ),
                        ],
                      ),
                    )
                  else ...[
                    SizedBox(
                      height: 150,
                      child: FeeDistributionChart(buckets: stats?.feeBuckets),
                    ),
                    SizedBox(
                      height: 150,
                      child: FeeEstimatesPanel(estimates: stats?.feeEstimates, error: estimatesError),
                    ),
                  ],
                ],
              );
            },
          ),
        );
      },
    );
  }
}

/// A virtual size in vB, kvB or MvB.
String formatVsize(int vbytes) {
  if (vbytes < 1000) {
    return '$vbytes vB';
  }
  if (vbytes < 999995) {
    return '${(vbytes / 1000).toStringAsFixed(2)} kvB';
  }
  return '${(vbytes / 1000000).toStringAsFixed(2)} MvB';
}

/// The figure for a mempool value not read yet.
const unreadFigure = '—';

class MempoolStatsRow extends StatelessWidget {
  /// The mempool read, or null before the first good read.
  final MempoolStats? stats;

  const MempoolStatsRow({super.key, required this.stats});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final stats = this.stats;
    final count = stats?.txCount.toString() ?? unreadFigure;
    final size = stats == null ? unreadFigure : formatVsize(stats.totalVsize);
    final median = stats == null ? unreadFigure : '${stats.medianFeeRate.toStringAsFixed(1)} ${activeTicker.feeRate}';
    final fees = stats == null ? unreadFigure : GetIt.I.get<FormatterProvider>().formatSats(stats.totalFees.toInt());

    if (SailStyleValues.phoneLayout(context)) {
      return SailColumn(
        spacing: SailStyleValues.padding08,
        mainAxisSize: MainAxisSize.min,
        children: [
          _StatLine(label: 'Transactions', value: count),
          _StatLine(label: 'Size', value: size),
          _StatLine(label: 'Median Fee', value: median),
          _StatLine(label: 'Total Fees', value: fees),
        ],
      );
    }

    return Wrap(
      spacing: SailStyleValues.padding16,
      runSpacing: SailStyleValues.padding08,
      children: [
        _StatCard(
          label: 'Transactions',
          value: count,
          icon: SailSVGAsset.iconTransactions,
          theme: theme,
        ),
        _StatCard(
          label: 'Size',
          value: size,
          icon: SailSVGAsset.blocks,
          theme: theme,
        ),
        _StatCard(
          label: 'Median Fee',
          value: median,
          icon: SailSVGAsset.dollarSign,
          theme: theme,
        ),
        _StatCard(
          label: 'Total Fees',
          value: fees,
          icon: SailSVGAsset.iconWallet,
          theme: theme,
        ),
      ],
    );
  }
}

/// One mempool stat on a phone, in the label-left, value-right form of a fee estimate row.
class _StatLine extends StatelessWidget {
  final String label;
  final String value;

  const _StatLine({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: SailText.secondary12(label, overflow: TextOverflow.ellipsis)),
        SailText.primary12(value),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final String value;
  final SailSVGAsset icon;
  final SailThemeData theme;

  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colors.backgroundSecondary,
        borderRadius: context.sailTheme.chrome.radius,
      ),
      child: SailRow(
        spacing: SailStyleValues.padding08,
        mainAxisSize: MainAxisSize.min,
        children: [
          SailSVG.fromAsset(icon, color: theme.colors.textTertiary, width: 16),
          SailColumn(
            spacing: 2,
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              SailText.secondary12(label),
              SailText.primary13(value),
            ],
          ),
        ],
      ),
    );
  }
}

class FeeDistributionChart extends StatelessWidget {
  /// The buckets with transactions, or null before the first good read.
  final List<FeeBucket>? buckets;

  const FeeDistributionChart({super.key, required this.buckets});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final buckets = this.buckets;

    if (buckets == null || buckets.isEmpty) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colors.backgroundSecondary,
          borderRadius: context.sailTheme.chrome.radius,
        ),
        child: buckets == null ? const SizedBox.expand() : Center(child: SailText.secondary12('No mempool data')),
      );
    }

    // Find max for scaling
    final maxVsize = buckets.map((b) => b.totalVsize).reduce(max);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colors.backgroundSecondary,
        borderRadius: context.sailTheme.chrome.radius,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SailText.secondary12('Fee Distribution (${activeTicker.feeRate})'),
          const SizedBox(height: 8),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: buckets.map((bucket) {
                final heightRatio = maxVsize > 0 ? bucket.totalVsize / maxVsize : 0.0;
                final color = _getColorForFeeRate(bucket.minFeeRate, theme);

                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        SailTooltip(
                          message:
                              '${bucket.txCount} txs\n${(bucket.totalVsize / 1000).toStringAsFixed(1)} kB\n${bucket.totalFees.toStringAsFixed(0)} ${activeTicker.subunit}',
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 300),
                            height: max(4, heightRatio * 100),
                            decoration: BoxDecoration(
                              color: color,
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        SailText.secondary12(
                          bucket.label,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Color _getColorForFeeRate(double feeRate, SailThemeData theme) {
    // Color gradient from green (low fee) to red (high fee)
    if (feeRate < 2) {
      return theme.colors.success;
    }
    if (feeRate < 5) {
      return theme.colors.success.withValues(alpha: 0.7);
    }
    if (feeRate < 10) {
      return theme.colors.orangeLight;
    }
    if (feeRate < 20) {
      return theme.colors.orange;
    }
    if (feeRate < 50) {
      return theme.colors.error.withValues(alpha: 0.7);
    }
    return theme.colors.error;
  }
}

class FeeEstimatesPanel extends StatelessWidget {
  /// The estimates, or null before the first good mempool read.
  final List<FeeEstimate>? estimates;

  /// The reason of a failed estimate read.
  final String? error;

  const FeeEstimatesPanel({super.key, required this.estimates, this.error});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final estimates = this.estimates;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colors.backgroundSecondary,
        borderRadius: context.sailTheme.chrome.radius,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SailText.secondary12('Fee Estimates'),
          const SizedBox(height: 8),
          Expanded(
            child: switch ((error, estimates)) {
              (final error?, _) => Center(
                child: SailText.secondary12(
                  'Could not read the fee estimates: $error',
                  color: theme.colors.error,
                  textAlign: TextAlign.center,
                ),
              ),
              (null, null) => const SizedBox.shrink(),
              (null, final estimates?) when estimates.isEmpty => Center(
                child: SailText.secondary12('No estimates available'),
              ),
              (null, final estimates?) => ListView.separated(
                shrinkWrap: true,
                itemCount: estimates.length,
                separatorBuilder: (context, index) => const SizedBox(height: 4),
                itemBuilder: (context, index) {
                  final estimate = estimates[index];
                  return _FeeEstimateRow(estimate: estimate, theme: theme);
                },
              ),
            },
          ),
        ],
      ),
    );
  }
}

class _FeeEstimateRow extends StatelessWidget {
  final FeeEstimate estimate;
  final SailThemeData theme;

  const _FeeEstimateRow({
    required this.estimate,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: SailText.secondary12(
            estimate.label,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        SailText.primary12(
          '${estimate.feeRate.toStringAsFixed(1)} ${activeTicker.feeRate}',
        ),
      ],
    );
  }
}
