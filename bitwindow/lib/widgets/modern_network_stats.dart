import 'package:bitwindow/dialogs/network_statistics_dialog.dart';
import 'package:bitwindow/models/bandwidth_data.dart';
import 'package:bitwindow/providers/network_provider.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

const String _none = 'N/A';

/// The hashrate of a network, in ZH/s from 1000 EH/s.
String networkHashrateText(double hashesPerSecond) => hashesPerSecond < 999.5e18
    ? formatHashrate(hashesPerSecond)
    : '${(hashesPerSecond / 1e21).toStringAsPrecision(3)} ZH/s';

/// The Network Statistics page: the bandwidth, the chain, the peers and the processes.
class NetworkStatsView extends StatelessWidget {
  final NetworkProvider network;

  const NetworkStatsView({super.key, required this.network});

  @override
  Widget build(BuildContext context) {
    final stats = network.stats;
    final error = network.error;
    return ModernToolPage(
      title: 'Network Statistics',
      children: (context) => [
        if (error != null)
          ModernCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: modernGap,
              children: [
                ModernCardError('Error loading network statistics. ${plainError(error)}'),
                Align(
                  alignment: Alignment.centerLeft,
                  child: ModernButton('Retry', secondary: true, onPressed: network.fetch),
                ),
              ],
            ),
          ),
        if (stats == null && error == null)
          const ModernCard(child: ModernSkeletonRows(description: 'Loading network statistics')),
        if (stats != null) ...[
          _BandwidthCard(stats: stats, history: network.bandwidthHistory),
          _FactsCard('Blockchain', [
            ('Block Height', formatWithThousandSpacers(stats.blockHeight)),
            ('Average Block Time', compactDuration(Duration(milliseconds: (stats.avgBlockTime * 1000).round()))),
            ('Difficulty', stats.difficulty > 0 ? formatDifficulty(stats.difficulty) : _none),
            ('Network Hashrate', stats.networkHashrate > 0 ? networkHashrateText(stats.networkHashrate) : _none),
          ]),
          _FactsCard('Network', [
            ('Peers', '${stats.connectionsOut} out, ${stats.connectionsIn} in'),
            ('Network Version', stats.networkVersion > 0 ? '${stats.networkVersion}' : _none),
            if (stats.subversion.isNotEmpty) ('Subversion', stats.subversion),
          ]),
          if (stats.hasBitcoindBandwidth() || stats.hasEnforcerBandwidth())
            _FactsCard('Processes', [
              if (stats.hasBitcoindBandwidth()) ('Bitcoin Core', _process(stats.bitcoindBandwidth)),
              if (stats.hasEnforcerBandwidth()) ('Enforcer', _process(stats.enforcerBandwidth)),
            ]),
        ],
      ],
    );
  }

  static String _process(ProcessBandwidth process) => 'PID ${process.pid} · ${process.connectionCount} connections';
}

class _FactsCard extends StatelessWidget {
  final String title;
  final List<(String, String)> facts;

  const _FactsCard(this.title, this.facts);

  @override
  Widget build(BuildContext context) => ModernCard(
    title: title,
    child: Column(children: [for (final (label, value) in facts) ModernSumRow(label, value)]),
  );
}

/// The traffic rate as bars, and the totals since the node started.
class _BandwidthCard extends StatelessWidget {
  final GetNetworkStatsResponse stats;
  final List<BandwidthDataPoint> history;

  const _BandwidthCard({required this.stats, required this.history});

  static ModernBar _bar(List<BandwidthDataPoint> rates) {
    final received = rates.map((rate) => rate.rxBytesPerSec).average;
    final sent = rates.map((rate) => rate.txBytesPerSec).average;
    return ModernBar(received + sent, 'Received ${formatBandwidth(received)}\nSent ${formatBandwidth(sent)}');
  }

  @override
  Widget build(BuildContext context) {
    final rates = history.skip(1).toList();
    String total(double bytes) => bytes > 0 ? formatTraffic(bytes.toInt()) : _none;
    return ModernCard(
      title: 'Bandwidth',
      trailing: ModernText(
        rates.isEmpty
            ? 'Auto-refreshing every 5s'
            : 'Last ${compactDuration(history.last.time.difference(history.first.time))}',
        size: 14,
        color: SailTheme.of(context).colors.textSecondary,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (rates.isNotEmpty) ...[
            const SizedBox(height: 8),
            ModernBars(bars: [for (final group in barGroups(rates)) _bar(group)]),
            const SizedBox(height: 12),
          ],
          ModernSumRow('Received', total(stats.totalBytesReceived.toDouble())),
          ModernSumRow('Sent', total(stats.totalBytesSent.toDouble())),
        ],
      ),
    );
  }
}
