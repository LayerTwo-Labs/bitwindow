import 'dart:math';

import 'package:bitwindow/providers/peers_provider.dart';
import 'package:bitwindow/utils/second_clock.dart';
import 'package:bitwindow/widgets/shown_signal.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sidechain_core/gen/bitcoin/bitcoind/v1alpha/bitcoin.pb.dart';
import 'package:sail_ui/sail_ui.dart';

class PeersTableViewModel extends BaseViewModel {
  final PeersProvider _peersProvider = GetIt.I.get<PeersProvider>();

  String sortColumn = 'addr';
  bool sortAscending = true;

  bool _listening = false;

  /// A hidden tab drops the listener, so the peer list stops its poll.
  void listen(bool shown) {
    if (shown == _listening) {
      return;
    }
    _listening = shown;
    if (shown) {
      _peersProvider.addListener(notifyListeners);
      SecondClock.shared.addListener(notifyListeners);
    } else {
      _peersProvider.removeListener(notifyListeners);
      SecondClock.shared.removeListener(notifyListeners);
    }
  }

  List<Peer> get peers => _peersProvider.peers;
  String? get readError => _peersProvider.error;

  void onSort(String column) {
    if (sortColumn == column) {
      sortAscending = !sortAscending;
    } else {
      sortColumn = column;
      sortAscending = true;
    }
    notifyListeners();
  }

  List<Peer> get sortedPeers {
    final sorted = List<Peer>.from(peers);
    sorted.sort((a, b) {
      final comparison = switch (sortColumn) {
        'direction' => (a.inbound ? 0 : 1).compareTo(b.inbound ? 0 : 1),
        'ping' => _pingMicros(a).compareTo(_pingMicros(b)),
        'sent' => a.bytesSent.compareTo(b.bytesSent),
        'recv' => a.bytesReceived.compareTo(b.bytesReceived),
        'conntime' => a.connectedAt.seconds.compareTo(b.connectedAt.seconds),
        _ => a.addr.compareTo(b.addr),
      };
      return sortAscending ? comparison : -comparison;
    });
    return sorted;
  }

  @override
  void dispose() {
    listen(false);
    super.dispose();
  }
}

class PeersTableWidget extends StatelessWidget {
  const PeersTableWidget({super.key});

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<PeersTableViewModel>.reactive(
      viewModelBuilder: () => PeersTableViewModel(),
      builder: (context, model, child) => ShownSignal(
        onShown: model.listen,
        child: SailCard(
          title: 'Connected Peers',
          subtitle: '${model.peers.length} peer${model.peers.length == 1 ? '' : 's'} connected',
          error: model.readError,
          child: model.peers.isEmpty
              ? (model.readError == null ? const PeersTablePlaceholder() : const SizedBox(height: 200))
              : SizedBox(
                  height: 300,
                  child: PeersTable(
                    peers: model.sortedPeers,
                    sortColumn: model.sortColumn,
                    sortAscending: model.sortAscending,
                    onSort: model.onSort,
                  ),
                ),
        ),
      ),
    );
  }
}

class PeersTablePlaceholder extends StatelessWidget {
  const PeersTablePlaceholder({super.key});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 200,
      child: Center(
        child: SailColumn(
          spacing: SailStyleValues.padding08,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SailSVG.icon(SailSVGAsset.iconPeers, width: 32, color: context.sailTheme.colors.textTertiary),
            SailText.secondary13('No peers connected'),
          ],
        ),
      ),
    );
  }
}

class PeersTable extends StatelessWidget {
  final List<Peer> peers;
  final String sortColumn;
  final bool sortAscending;
  final Function(String) onSort;

  const PeersTable({
    super.key,
    required this.peers,
    required this.sortColumn,
    required this.sortAscending,
    required this.onSort,
  });

  static const _phoneReceivedWidth = 88.0;
  static const _phoneConnectedWidth = 96.0;

  @override
  Widget build(BuildContext context) {
    final columns = ['addr', 'direction', 'ping', 'sent', 'recv', 'conntime'];
    final phone = SailStyleValues.phoneLayout(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final phoneAddressWidth = max(
          defaultMinColumnWidth,
          constraints.maxWidth - _phoneReceivedWidth - _phoneConnectedWidth,
        );
        return SailTable(
          getRowId: (index) => peers[index].addr,
          phoneColumns: const [0, 4, 5],
          headerBuilder: (context) => [
            SailTableHeaderCell(name: 'Address', onSort: () => onSort('addr')),
            SailTableHeaderCell(name: 'Direction', onSort: () => onSort('direction')),
            SailTableHeaderCell(name: 'Ping', onSort: () => onSort('ping')),
            SailTableHeaderCell(name: 'Sent', onSort: () => onSort('sent')),
            SailTableHeaderCell(name: 'Received', onSort: () => onSort('recv')),
            SailTableHeaderCell(name: 'Connected', onSort: () => onSort('conntime')),
          ],
          rowBuilder: (context, row, selected) {
            final peer = peers[row];
            return [
              SailTableCell(
                value: peer.addr,
                width: phone ? phoneAddressWidth : null,
                child: phone ? SailText.primary13(peer.addr) : null,
              ),
              SailTableCell(value: peer.inbound ? 'Inbound' : 'Outbound'),
              SailTableCell(value: _formatPing(_pingMicros(peer))),
              SailTableCell(value: _formatBytes(peer.bytesSent.toInt())),
              SailTableCell(value: _formatBytes(peer.bytesReceived.toInt()), width: phone ? _phoneReceivedWidth : null),
              SailTableCell(value: _formatDuration(peer.connectedAt), width: phone ? _phoneConnectedWidth : null),
            ];
          },
          rowCount: peers.length,
          sortColumnIndex: columns.indexOf(sortColumn),
          sortAscending: sortAscending,
          onSort: (columnIndex, ascending) {
            onSort(columns[columnIndex]);
          },
        );
      },
    );
  }

  String _formatPing(int micros) {
    if (micros <= 0) {
      return '-';
    }
    if (micros < 1000) {
      return '$micros \u00B5s';
    }
    if (micros < 1000000) {
      return '${(micros / 1000).toStringAsFixed(0)} ms';
    }
    return '${(micros / 1000000).toStringAsFixed(2)} s';
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) {
      return '$bytes B';
    }
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String _formatDuration(dynamic connectedAt) {
    if (connectedAt == null) {
      return '-';
    }
    try {
      final int seconds = connectedAt.seconds.toInt();
      final connectedTime = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
      return compactDuration(DateTime.now().difference(connectedTime));
    } catch (e) {
      return '-';
    }
  }
}

int _pingMicros(Peer peer) =>
    peer.pingTime.seconds.toInt() * Duration.microsecondsPerSecond + peer.pingTime.nanos ~/ 1000;
